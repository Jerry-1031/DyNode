"""DyNode's private Dynaria worker. Run by DyCore with a trusted Dynaria cwd."""

import hashlib
import json
import math
import os
import shutil
import sys
import time
from pathlib import Path


def publish(session, status):
    """The editor can read the previous status while this one is being written."""
    staging = session / "status.tmp"
    staging.write_text(json.dumps(status, ensure_ascii=False, allow_nan=False), encoding="utf-8")
    for attempt in range(20):
        try:
            staging.replace(session / "status.json")
            return
        except PermissionError:  # A Windows reader may briefly deny delete sharing.
            if attempt == 19:
                raise
            time.sleep(0.01)


def number(value, name, low, high):
    if type(value) not in (int, float) or not low <= value <= high:
        raise ValueError(f"Invalid {name} (expected {low}..{high}).")
    return value


def generation_options(options):
    model = options.get("model", "auto")
    if model not in ("auto", "base", "giga"):
        raise ValueError("Choose auto, base or giga.")
    kwargs = {}
    for field, low, high in [
        ("difficulty", 1, 20), ("density", 0, 60), ("side_density", 0, 4),
        ("max_chord", 1, 3), ("max_fingers", 1, 10), ("temperature", 0.01, 5),
        ("chord_bias", -1, 1), ("triple_bias", -1, 1), ("hold_boost", 0, 5),
        ("chain_scale", 0, 5), ("cfg_scale", 0, 10), ("threshold", 0, 1),
    ]:
        if field in options:
            value = number(options[field], field, low, high)
            if field in ("max_chord", "max_fingers"):
                if int(value) != value:
                    raise ValueError(f"{field} must be an integer.")
                value = int(value)
            kwargs[field] = value
    for field in ("enable_midi", "enable_critic", "enable_chain_relief", "crash_only"):
        if field in options:
            if type(options[field]) is not bool:
                raise ValueError(f"{field} must be boolean.")
            kwargs[field] = options[field]
    for field in ("style", "pattern"):
        if field in options:
            if not isinstance(options[field], str) or not 0 < len(options[field]) <= 128:
                raise ValueError(f"Invalid {field}.")
            kwargs[field] = options[field]
    unknown = set(options) - set(kwargs) - {"model"}
    if unknown:
        raise ValueError(f"Unknown generation options: {sorted(unknown)}")
    if model == "auto":
        model = "giga" if kwargs.get("difficulty", 14.5) >= 13.5 else "base"
    return model, kwargs


def section_notes(result, start, end):
    # Keep the engine's double-precision audio times. The JSON format rounds
    # time_ms to hundredths, which could move a downbeat outside the selection.
    bar_ms = 240000.0 / result.bpm
    offset_ms = result.offset_sec * 1000
    faces = result.to_dynode("")["faces"]
    for face, events in result.events.items():
        for event, note in zip(events, faces[face], strict=True):
            head = offset_ms + event["time"] * bar_ms
            if math.isclose(head, start, rel_tol=0, abs_tol=1e-6):
                head = start
            if not start <= head < end or math.isclose(head, end, rel_tol=0, abs_tol=1e-6):
                continue
            duration = 0
            if event["type"] == "HOLD":
                duration = min(end, offset_ms + event["end_time"] * bar_ms) - head
                if duration <= 0:
                    continue
            yield dict(face=face, type=note["type"], pos=note["pos"],
                       width=note["width"], time_ms=head, duration_ms=duration)


class Engine:
    def __init__(self, session):
        self.session = session
        self.route = self.models = None

    def cache_for(self, audio, api):
        # Use complete WebUI features when available. Never write into the
        # WebUI's cache: cancelled tasks can only leave private session files.
        digest = hashlib.md5(usedforsecurity=False)
        with audio.open("rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                digest.update(chunk)
        key = digest.hexdigest()[:12]
        web = Path("workspace_cache") / f"song_{key}"
        local = self.session / key
        local.mkdir(exist_ok=True)
        cache = api.AudioCache(web / "stems", web / "mert_v2.npz")
        if cache.ready:
            if (web / "midi.npz").is_file() and not (local / "midi.npz").exists():
                shutil.copyfile(web / "midi.npz", local / "midi.npz")
            return api.AudioCache(cache.stem_dir, cache.mert_path, local / "midi.npz")
        return api.AudioCache(local / "stems", local / "mert.npz", local / "midi.npz")

    def generate(self, request, progress):
        model, options = generation_options(request["options"])
        audio = Path(request["audioPath"])
        if not audio.is_absolute() or not audio.is_file():
            raise ValueError("Attach a readable local audio file.")
        segments = request["segments"]
        if not segments:
            raise ValueError("No timing segment intersects the selection.")
        progress(0.01, "Loading Dynaria")
        from src import inference as api

        cache = self.cache_for(audio, api)
        cache_hit = cache.ready
        route = (model, options.get("enable_critic", True))
        model_hit = route == self.route
        if not model_hit:
            progress(0.05, "Loading model")
            self.models = api.load_models(14.5 if model == "giga" else 12, enable_critic=route[1])
            self.route = route
        notes = []
        for index, segment in enumerate(segments):
            start, end = segment["startMs"], segment["endMs"]
            bar_ms = number(segment["barMs"], "bar duration", 1, 4_000_000)
            offset = segment["offsetMs"]
            if not offset <= start < end:
                raise ValueError("Invalid timing segment.")
            # Each timing point starts its own measure grid. Equivalent 4/4 BPM
            # preserves the duration of a bar for non-4/4 time signatures.
            config = api.GenerationConfig.from_dynode(
                bpm=240000 / bar_ms, offset_ms=offset,
                start_bar=1 + (start - offset) / bar_ms,
                end_bar=1 + (end - offset) / bar_ms,
                left_region=request["sides"][0], right_region=request["sides"][1],
                **options,
            )

            def report(value, message):
                progress(0.08 + 0.90 * (index + value) / len(segments), message)

            result = api.generate_chart(audio, config, models=self.models, cache=cache, progress=report)
            notes.extend(section_notes(result, start, end))
        if not notes:
            raise ValueError("No notes generated in this range. Original notes kept.")
        return dict(notes=notes, model=model, modelHit=model_hit, cacheHit=cache_hit)


def serve(session):
    engine = Engine(session)
    source = session / "request.json"
    while True:
        if not source.is_file():
            time.sleep(0.08)
            continue
        job_id = None
        try:
            request = json.loads(source.read_bytes())
            source.unlink()
            job_id = request["jobId"]

            def report(value, message):
                publish(session, dict(jobId=job_id, status="running", progress=value, message=message))

            result = engine.generate(request, report)
            publish(session, dict(jobId=job_id, status="ready", **result))
        except Exception as exc:
            source.unlink(missing_ok=True)
            publish(session, dict(jobId=job_id, status="failed", error=f"{type(exc).__name__}: {exc}"[:500]))


if __name__ == "__main__":
    # -I disables implicit import paths, including the editor's data directory.
    sys.path.insert(0, str(Path.cwd()))
    os.environ.setdefault("HF_HUB_OFFLINE", "1")
    serve(Path(sys.argv[1]))
