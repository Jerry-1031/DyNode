"""DyNode's private Dynaria worker. Run by DyCore with a trusted Dynaria cwd."""

import hashlib
import json
import math
import os
import shutil
import sys
import tempfile
import time
from pathlib import Path
from zipfile import BadZipFile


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
    for field in ("enable_midi", "enable_critic", "enable_chain_relief", "crash_only", "auto_fold_extreme_bpm"):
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


def valid_features(cache):
    if not cache.ready:
        return False
    import numpy as np
    import soundfile as sf

    try:
        for stem in cache.stems.values():
            with sf.SoundFile(stem) as f:
                if not f.frames:
                    return False
                f.seek(f.frames - 1)
                if len(f.read(1)) != 1:
                    return False
        with np.load(cache.mert_path, allow_pickle=False) as data:
            features = data["mert"]
            return (features.ndim == 2 and features.shape[1] == 768 and features.shape[0] > 0
                    and float(data["fps"]) > 0)
    except (OSError, ValueError, KeyError, RuntimeError, EOFError, BadZipFile):
        return False


def valid_midi(path):
    if not path.is_file():
        return False
    import numpy as np

    try:
        with np.load(path, allow_pickle=False) as data:
            return all(data[key].ndim == 2 and data[key].shape[1] == 4
                       for key in ("other", "bass", "vocals"))
    except (OSError, ValueError, KeyError, EOFError, BadZipFile):
        return False


class SongCache:
    """Use Dynaria's song key and filenames. Keep in-progress files private."""

    def __init__(self, engine, audio, api, midi):
        digest = hashlib.md5(usedforsecurity=False)
        with audio.open("rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                digest.update(chunk)
        key = digest.hexdigest()[:12]
        self.folder = engine.cache_root / f"song_{key}"
        self.shared = api.AudioCache(self.folder / "stems", self.folder / "mert_v2.npz",
                                     self.folder / "midi.npz")
        self.hit = valid_features(self.shared)
        self.add_midi = midi and not valid_midi(self.shared.midi_path)
        local = engine.session / key
        local.mkdir(exist_ok=True)
        # Dynaria may upgrade old MIDI bundles in place. Isolate all MIDI writes.
        bundle = local / "midi.npz"
        if midi and not self.add_midi:
            shutil.copyfile(self.shared.midi_path, bundle)
        if self.hit:
            self.work = api.AudioCache(self.shared.stem_dir, self.shared.mert_path, bundle)
        else:
            self.work = api.AudioCache(local / "stems", local / "mert_v2.npz", bundle)

    def commit(self):
        if self.hit and not self.add_midi:
            return
        if not self.hit and not valid_features(self.work):
            raise ValueError("Invalid generated audio features.")
        if self.add_midi and not valid_midi(self.work.midi_path):
            raise ValueError("Invalid generated MIDI cache.")
        # Stage on the destination volume so renames work across drive letters.
        # A new song becomes visible in one rename. On repair only replace
        # known generated files, never the user's folder or unrelated files.
        root = self.folder.parent
        root.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=".dynode-", dir=root) as tmp:
            staging = Path(tmp) / "song"
            staging.mkdir()
            if not self.hit:
                (staging / "stems").mkdir()
                for stem in self.work.stems.values():
                    shutil.copyfile(stem, staging / "stems" / stem.name)
                shutil.copyfile(self.work.mert_path, staging / "mert_v2.npz")
            if self.add_midi:
                shutil.copyfile(self.work.midi_path, staging / "midi.npz")
            if not self.hit and not self.folder.exists():
                try:
                    staging.rename(self.folder)
                    return
                except FileExistsError:
                    pass  # Another worker published this song first.
            if not self.hit and not valid_features(self.shared):
                self.shared.stem_dir.mkdir(parents=True, exist_ok=True)
                for dest in self.shared.stems.values():
                    (staging / "stems" / dest.name).replace(dest)
                (staging / "mert_v2.npz").replace(self.shared.mert_path)
            if self.add_midi and not valid_midi(self.shared.midi_path):
                (staging / "midi.npz").replace(self.shared.midi_path)


def supports_bpm_fold(api):
    return hasattr(api.GenerationConfig, "auto_fold_extreme_bpm")


def environment_info(engine):
    from src import inference as api

    torch = api.torch
    gpu = torch.cuda.get_device_name(0) if torch.cuda.is_available() else "CPU"
    engine.cache_root.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=engine.cache_root):
        pass
    weights = ("v11_unified_best.pt", "v11_unified_giga1415.pt", "v11_layout_best.pt",
               "v11_hitsound_critic.pt")
    missing = [name for name in weights if not (api.MODELS_DIR / name).is_file()]
    if engine.device == "cuda" and not torch.cuda.is_available():
        gpu = "CUDA unavailable"
    try:
        version = (Path(api.__file__).resolve().parents[1] / "VERSION.txt").read_text(encoding="utf-8-sig").strip()
    except (OSError, UnicodeError):
        version = ""
    return dict(dynariaVersion=version or None, supportsBpmFold=supports_bpm_fold(api),
                python=sys.version.split()[0], torch=str(torch.__version__), hardware=gpu,
                device=engine.device, cudaAvailable=torch.cuda.is_available(),
                missingWeights=missing, cacheWritable=True, modelLoaded=engine.models is not None)


def check_environment(engine):
    info = environment_info(engine)
    missing = info["missingWeights"]
    status = "Missing: " + ", ".join(missing) if missing else "Weights: 4/4"
    prefix = f"Dynaria {info['dynariaVersion']}  /  " if info["dynariaVersion"] else ""
    return (f"{prefix}Python {info['python']}  /  PyTorch {info['torch']}  /  {info['hardware']}\n"
            f"{status}  /  Cache OK")


def cache_info(cache, *, committed=False):
    return dict(songKey=cache.folder.name, featuresReady=cache.hit or committed,
                midiReady=valid_midi(cache.shared.midi_path),
                stems=[key for key, path in cache.shared.stems.items() if path.is_file()])


def midi_events(cache, request):
    import numpy as np

    if not valid_midi(cache.shared.midi_path):
        raise ValueError("Run dynode_dynaria_prepare_audio with enable_midi=true first.")
    opts = request["options"]
    track = opts.get("track", "all")
    start, end = request["range"]["startMs"], request["range"]["endMs"]
    offset = int(number(opts.get("offset", 0), "offset", 0, 10000000))
    limit = int(number(opts.get("limit", 50), "limit", 1, 200))
    tracks = ("other", "bass", "vocals")
    if track != "all" and track not in tracks:
        raise ValueError("Invalid MIDI track.")
    events = []
    with np.load(cache.shared.midi_path, allow_pickle=False) as data:
        for name in tracks:
            if track not in ("all", name):
                continue
            for s, e, pitch, amp in data[name]:
                head = float(s) * 1000
                if start <= head < end:
                    events.append(dict(track=name, startMs=head, endMs=float(e) * 1000,
                                       pitch=float(pitch), amplitude=round(float(amp), 5)))
    events.sort(key=lambda row: (row["startMs"], row["track"], row["pitch"]))
    next_offset = offset + limit
    return dict(range=request["range"], events=events[offset:next_offset], total=len(events),
                nextOffset=next_offset if next_offset < len(events) else None)


def estimate_timing(api, audio, request, cache):
    bpm = float(api.estimate_accurate_bpm(str(audio)))
    if not math.isfinite(bpm) or bpm <= 0:
        raise ValueError("No usable BPM estimate.")
    beat_ms = 60000 / bpm
    project = request.get("firstTiming")
    result = dict(bpm=bpm, beatMs=beat_ms, firstTiming=project, timingCount=request["timingCount"],
                  scope="single global tempo", applied=False)
    # Preserve the upstream estimate. Related tempos are hypotheses, not votes.
    ratios = [(1, 2), (2, 3), (3, 4), (4, 3), (3, 2), (2, 1)]
    result["relatedTempos"] = [dict(ratio=f"{n}/{d}", bpm=round(bpm * n / d, 3))
                               for n, d in ratios]
    if project and project["bpm"] > 0:
        current = project["bpm"]
        result["bpmDelta"] = round(bpm - current, 3)
        result["tempoConflict"] = abs(bpm - current) / current > 0.005
        if result["tempoConflict"]:
            for alternative in result["relatedTempos"]:
                if abs(alternative["bpm"] - current) / current <= 0.005:
                    result["possibleProjectRatio"] = alternative["ratio"]
                    break
    if cache is not None:
        phase = float(api.estimate_inference_offset_sec(cache.shared.stems, bpm)) * 1000
        result.update(phaseMs=phase, firstGridBeatMs=phase % beat_ms,
                      interpretation="Beat phase only. Verify the musical downbeat and measure before editing Timing.")
        if project and 30 <= project["bpm"] <= 500:
            anchor = project["offsetMs"]
            period = 60000 / current
            project_phase = phase if bpm == current else float(
                api.estimate_inference_offset_sec(cache.shared.stems, current)) * 1000
            nearest = project_phase + round((anchor - project_phase) / period) * period
            result["projectGrid"] = dict(bpm=current, phaseMs=project_phase,
                                         nearestToProjectMs=nearest, offsetDeltaMs=nearest - anchor)
    return result


class Engine:
    def __init__(self, session, settings):
        self.session = session
        self.cache_root = Path(settings["cache"])
        self.device = settings["device"]
        self.route = self.models = None

    def analyze(self, request, progress):
        kind = request["kind"]
        if kind == "environment":
            return environment_info(self)
        audio = Path(request["audioPath"])
        if not audio.is_absolute() or not audio.is_file():
            raise ValueError("Attach a readable local audio file.")
        options = request["options"]
        progress(0.01, "Loading Dynaria")
        from src import inference as api

        if kind == "timing":
            if request["durationMs"] < 4000:
                raise ValueError("BPM estimation requires at least four seconds of audio.")
            if options.get("bpmOnly", False):
                return estimate_timing(api, audio, request, None)
        midi = kind == "prepare" and options.get("enable_midi", False)
        cache = SongCache(self, audio, api, midi)
        if kind == "cache":
            return cache_info(cache)
        if kind == "midi":
            return midi_events(cache, request)
        if kind == "stem":
            name = options["stem"]
            if name not in cache.shared.stems or not cache.hit:
                raise ValueError("Run dynode_dynaria_prepare_audio before requesting a stem.")
            return dict(stem=name, path=str(cache.shared.stems[name]), range=request["range"])
        if kind not in ("prepare", "timing"):
            raise ValueError("Unknown audio analysis operation.")
        if not cache.hit:
            device = None if self.device == "auto" else api.torch.device(self.device)
            api.prepare_audio(audio, cache.work, device=device, progress=progress)
        if cache.add_midi:
            progress(0.72, "Extracting MIDI")
            api.extract_song_midi_bundle(cache.work.stems, cache_npz_path=cache.work.midi_path)
        cache.commit()
        if kind == "timing":
            progress(0.8, "Estimating tempo and beat phase")
            return estimate_timing(api, audio, request, cache)
        return dict(**cache_info(cache, committed=True), cacheHit=cache.hit, midiExtracted=cache.add_midi)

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

        # The shared API owns BPM folding and restores the original bar coordinates.
        # Omit this keyword on earlier API builds, which have no folding layer.
        if "auto_fold_extreme_bpm" in options and not supports_bpm_fold(api):
            if options.pop("auto_fold_extreme_bpm"):
                raise ValueError("BPM folding requires Dynaria v1.2.1 or later.")
        cache = SongCache(self, audio, api, options.get("enable_midi", False))
        route = (model, options.get("enable_critic", True))
        model_hit = route == self.route
        if not model_hit:
            progress(0.05, "Loading model")
            device = None if self.device == "auto" else api.torch.device(self.device)
            self.models = api.load_models(14.5 if model == "giga" else 12, device=device,
                                          enable_critic=route[1])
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

            result = api.generate_chart(audio, config, models=self.models, cache=cache.work, progress=report)
            notes.extend(section_notes(result, start, end))
        cache.commit()
        if not notes:
            raise ValueError("No notes generated in this range. Original notes kept.")
        return dict(notes=notes, model=model, modelHit=model_hit, cacheHit=cache.hit)


class Superseded(Exception):
    """A cancel marker or the next job is waiting in the single-slot mailbox."""


def serve(session):
    settings = json.loads((session / "settings.json").read_bytes())
    engine = Engine(session, settings)
    if settings["probe"]:
        try:
            message = check_environment(engine)
        except Exception as exc:
            message = f"{type(exc).__name__}: {exc}"[:360]
        publish(session, dict(message=message))
        return
    source = session / "request.json"
    claimed = session / "active.json"
    while True:
        if not source.is_file():
            time.sleep(0.08)
            continue
        job_id = None
        try:
            # Claim atomically so a concurrent cancel/resubmit cannot be unlinked here.
            source.replace(claimed)
            request = json.loads(claimed.read_bytes())
            job_id = request["jobId"]
            if request.get("kind") == "cancel":
                continue

            def report(value, message):
                if source.exists():
                    raise Superseded
                publish(session, dict(jobId=job_id, status="running", progress=value, message=message))

            if request.get("kind", "generate") == "generate":
                result = engine.generate(request, report)
            else:
                result = dict(analysis=engine.analyze(request, report))
            if not source.exists():
                publish(session, dict(jobId=job_id, status="ready", **result))
        except Superseded:
            continue
        except Exception as exc:
            publish(session, dict(jobId=job_id, status="failed", error=f"{type(exc).__name__}: {exc}"[:500]))
        finally:
            claimed.unlink(missing_ok=True)


if __name__ == "__main__":
    # -I disables implicit import paths, including the editor's data directory.
    sys.path.insert(0, str(Path.cwd()))
    if Path("tools").is_dir():
        os.environ["PATH"] = str(Path.cwd() / "tools") + os.pathsep + os.environ.get("PATH", "")
    if Path("hf_cache/hub/models--m-a-p--MERT-v1-95M").exists():
        os.environ.setdefault("HF_HOME", str(Path.cwd() / "hf_cache"))
    os.environ.setdefault("HF_HUB_OFFLINE", "1")
    serve(Path(sys.argv[1]))
