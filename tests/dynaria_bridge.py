"""Exercise the native bridge against a separate Windows VM build and scratch charts."""

import argparse
import json
import os
import shutil
import subprocess
import tempfile
import time
from pathlib import Path


class Bridge:
    def __init__(self, folder, executable):
        self.root = folder
        self.sequence = 0
        self.process = subprocess.Popen(
            [executable], cwd=executable.parent,
            env={**os.environ, "DYNODE_MCP_BRIDGE": str(folder)},
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )

    def call(self, action, **args):
        self.sequence += 1
        packet = dict(protocol=1, id=str(self.sequence), action=action, args=args)
        request = self.root / "request.tmp"
        request.write_text(json.dumps(packet, ensure_ascii=False), encoding="utf-8")
        request.rename(request.with_suffix(".json"))
        response = self.root / f"response-{self.sequence}.json"
        deadline = time.monotonic() + 40
        while not response.exists():
            if self.process.poll() is not None or time.monotonic() >= deadline:
                raise RuntimeError(f"Editor stopped responding to {action}.")
            time.sleep(0.04)
        data = json.loads(response.read_bytes())
        if not data["ok"]:
            raise ValueError(data["error"])
        return data["data"]

    def notes(self):
        return sorted(self.call("list", offset=0, limit=50000)["notes"], key=lambda n: n["id"])

    def reject(self, action, **args):
        before = self.notes()
        try:
            self.call(action, **args)
        except ValueError as exc:
            reason = str(exc)
            print("Rejected:", reason)
        else:
            raise AssertionError(f"Unexpected success: {action}")
        assert self.notes() == before
        return reason

    def wait(self, job):
        deadline = time.monotonic() + 240
        last = None
        while time.monotonic() < deadline:
            state = self.call("dynaria_status", jobId=job["jobId"])
            if state["status"] != "running":
                print(state)
                return state
            if state["progress"] != last:
                last = state["progress"]
                print(last, state["message"])
            time.sleep(0.3)
        raise TimeoutError("Generation timed out.")


def test_patch(editor):
    call = editor.call
    call("create", replaceCurrent=False, timing=dict(offset=0, bpm=120, meter=4),
         metadata=dict(title="Range", artist="", charter="", difficulty=4, sideType=["MIXER", "PAD"]))
    call("notes", op="add", notes=[
        dict(type=2, side=0, at=1.5, until=2.25, position=1, width=0.5),
        dict(type=0, side=0, at=2, position=2, width=1),
        dict(type=2, side=2, at=2.5, until=3.25, position=3, width=1),
        dict(type=2, side=0, at=3.5, until=4.25, position=4, width=0.5),
        dict(type=1, side=1, at=4, position=2.5, width=1),
    ])
    help_lines = call("command", name="dynaria", values=["help"])["messages"]
    assert any(line.startswith(".dynaria repeat [<options>]") for line in help_lines)
    assert not any("[[" in line for line in help_lines)
    old = editor.notes()
    assert len(old) == 5
    tap = dict(face="front", type="NORMAL", pos=2, width=1, time_ms=2000, duration_ms=0)
    hold = dict(face="left", type="HOLD", pos=3, width=1.5, time_ms=3000, duration_ms=3000)
    bounds = {"from": 2, "to": 4}
    for invalid in [[], [tap, dict(hold, duration_ms=3001)], [tap, dict(tap, time_ms=6000)],
                    [tap, dict(tap, face="unknown")], [tap, dict(tap, width=-1)]]:
        editor.reject("replace_range", notes=invalid, **bounds)
    edit = call("replace_range", notes=[tap, hold, dict(tap, pos=1)], **bounds)
    print("Patch", edit)
    assert edit == dict(added=2, removed=2, protectedHolds=2, skipped=1)
    after = editor.notes()
    assert len(after) == 5
    assert sum(n in after for n in old) == 3
    assert any(n.get("endMs") == 6000 and n["width"] == 1.5 for n in after)
    for _ in range(2):
        assert call("undo")["changed"] and editor.notes() == old
        assert call("redo")["changed"] and editor.notes() == after
    assert call("undo")["changed"]
    assert call("undo")["changed"] and not editor.notes()
    assert call("redo")["changed"] and editor.notes() == old
    call("replace_range", fromMs=2000, toMs=6000, notes=[tap])
    assert not call("redo")["changed"]
    assert call("undo")["changed"] and editor.notes() == old
    print("PASS: protected holds, half-open boundaries, undo/redo and history isolation.")


def test_generation(editor, chart, bounds, cache=None):
    call = editor.call
    scratch = editor.root / "source.dyn"
    shutil.copyfile(chart, scratch)
    info = call("open", path=str(scratch), replaceCurrent=True)
    print("Timing", info["timing"], "audio duration", info["audioDurationMs"])
    original = editor.notes()
    args = dict(**bounds, options=dict(difficulty=14.5, model="giga", side_density=1,
                                      chord_bias=-0.05, triple_bias=-0.10, enable_midi=True))
    failed = call("dynaria_submit", **bounds, options={"model": "invalid"})
    assert editor.wait(failed)["status"] == "failed"
    assert original == editor.notes()
    start, end = failed["range"]["startMs"], failed["range"]["endMs"]
    command = call("command", name="dynaria", values=["ms", str(start), str(end), "14.5", "giga", "midi"])
    job_id = command["messages"][-1].split()[-1]
    state = call("dynaria_status", jobId=job_id)
    assert state["status"] == "running" and abs(state["range"]["startMs"] - start) < 1e-6
    editor.reject("dynaria_submit", **args)
    cancelled = call("command", name="dynaria", values=["cancel"])
    assert cancelled["messages"] == ["Dynaria job cancelled."]
    assert call("dynaria_status", jobId=job_id)["status"] == "cancelled"
    assert original == editor.notes()
    for iteration in range(2):
        if iteration == 0:
            cmd = [str(bounds["from"]), str(bounds["to"]), "14.5", "giga", "midi"]
            messages = call("command", name="dynaria", values=cmd)["messages"]
            job = call("dynaria_status", jobId=messages[-1].split()[-1])
        else:
            job = call("dynaria_submit", **args)
        outcome = editor.wait(job)
        assert outcome["status"] == "completed"
        if iteration:
            assert outcome["modelHit"] and outcome["cacheHit"]
        elif cache is not None:
            assert not outcome["cacheHit"]
        replacement = editor.notes()
        lo, hi = job["range"]["startMs"], job["range"]["endMs"]
        kept = [n for n in original if not lo <= n["timeMs"] < hi or (n.get("endMs") or n["timeMs"]) > hi]
        assert all(n in replacement for n in kept)
        assert len(replacement) == len(kept) + outcome["edit"]["added"]
        assert call("undo")["changed"]
        restored = editor.notes()
        if restored != original:
            print("Changed after undo", next((pair for pair in zip(original, restored) if pair[0] != pair[1]), None))
        assert restored == original
        assert call("redo")["changed"] and editor.notes() == replacement
        assert call("undo")["changed"] and editor.notes() == original
    # A cancelled job must not write back, even when immediately superseded.
    warm = call("dynaria_submit", **args)
    assert call("dynaria_cancel", jobId=warm["jobId"])["status"] == "cancelled"
    again = editor.wait(call("dynaria_submit", **args))
    assert again["status"] == "completed" and again["modelHit"]
    assert call("undo")["changed"] and editor.notes() == original
    call("command", name="dynaria", values=["stop"])
    print("PASS: cancellation, error, warm inference, outside notes and exact single-step undo/redo.")
    if cache is not None:
        def inventory():
            return {p.relative_to(cache): (p.stat().st_size, p.stat().st_mtime_ns)
                    for p in cache.rglob("*") if p.is_file()}

        before = inventory()
        assert len(before) == 6 and all(p.parts[0].startswith("song_") for p in before)
        assert {p.name for p in before} == {
            "bass.wav", "drums.wav", "other.wav", "vocals.wav", "mert_v2.npz", "midi.npz",
        }
        outcome = editor.wait(call("dynaria_submit", **args))
        assert outcome["status"] == "completed" and outcome["cacheHit"] and not outcome["modelHit"]
        assert call("undo")["changed"] and editor.notes() == original
        call("command", name="dynaria", values=["stop"])
        assert inventory() == before
        print("PASS: persistent custom cache reused after worker restart without rewriting files.")


def test_extreme_timing(editor, audio):
    """The same audio interval spans 2 or 12 bars. Folding must preserve its bounds."""
    call = editor.call
    for bpm, start, end in [(60, 6, 8), (360, 31, 43)]:
        info = call("create", replaceCurrent=True, timing=dict(offset=125, bpm=bpm, meter=4),
                    audioPath=str(audio), metadata=dict(title="BPM", artist="", charter="",
                                                      difficulty=4, sideType=["PAD", "PAD"]))
        env = call("dynaria_query", kind="environment")
        if not env.get("supportsBpmFold"):
            print("SKIP: old Dynaria API does not support folding.")
            return
        if bpm == 60:
            job = call("dynaria_submit", **{"from": start, "to": end},
                       options=dict(difficulty=14.5, auto_fold_extreme_bpm=True))
        else:
            lines = call("command", name="dynaria", values=[str(start), str(end), "14.5"])["messages"]
            job = call("dynaria_status", jobId=lines[-1].split()[-1])
        assert editor.wait(job)["status"] == "completed"
        notes = editor.notes()
        assert notes and all(20125 <= n["timeMs"] < 28125 and (n.get("endMs") or 0) <= 28125 for n in notes)
        assert any(n["timeMs"] < 24125 for n in notes) and any(n["timeMs"] >= 24125 for n in notes)
        assert call("get")["timing"] == info["timing"]
        assert call("undo")["changed"] and not editor.notes()
        print(f"PASS: {bpm} BPM folding, {len(notes)} notes, unchanged Timing and one-step undo.")
    call("command", name="dynaria", values=["stop"])


def test_timing(editor, audio):
    call = editor.call
    call("create", replaceCurrent=True, timing=dict(offset=0, bpm=180, meter=4), audioPath=str(audio),
         metadata=dict(title="Timing", artist="", charter="", difficulty=4, sideType=["PAD", "PAD"]))
    call("timing", op="upsert", offsetMs=25000, bpm=160, meter=3)
    bounds = dict(fromMs=20000, toMs=28000)
    assert "confirmTiming" in editor.reject("dynaria_submit", **bounds)
    command = ["ms", "20000", "28000", "14.5"]
    reason = editor.reject("command", name="dynaria", values=command)
    assert "'confirm'" in reason and "confirmTiming" not in reason
    outcome = editor.wait(call("dynaria_submit", confirmTiming=True, **bounds))
    assert outcome["status"] == "completed"
    notes = editor.notes()
    assert all(20000 <= n["timeMs"] < 28000 for n in notes)
    assert any(n["timeMs"] < 25000 for n in notes)
    assert any(n["timeMs"] >= 25000 for n in notes)
    assert not any(n["timeMs"] < 25000 < (n["endMs"] or 0) for n in notes)
    assert call("undo")["changed"] and not editor.notes()
    call("command", name="dynaria", values=["stop"])
    messages = call("command", name="dynaria", values=command + ["confirm"])["messages"]
    generated = editor.wait(call("dynaria_status", jobId=messages[-1].split()[-1]))
    assert generated["status"] == "completed"
    assert call("undo")["changed"] and not editor.notes()
    assert "'confirm'" in editor.reject("command", name="dynaria", values=["repeat"])
    assert "difficulty=" in editor.reject("command", name="dynaria", values=["repeat", "15.5"])
    assert "preset" in editor.reject("command", name="dynaria", values=["repeat", "@intro"])
    call("command", name="dynaria", values=["stop"])
    print("PASS: multi-Timing confirmation per generation, repeat overrides and one-step undo.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("exe", type=Path)
    parser.add_argument("--chart", type=Path, help="Optional .dyn with attached audio for integration checks.")
    parser.add_argument("--bars", type=float, nargs=2, default=(17, 25))
    parser.add_argument("--test-cache", action="store_true", help="Exercise a fresh cache and restart the worker.")
    parser.add_argument("--timing-audio", type=Path, help="Audio with onsets throughout 20-28s for a meter change.")
    args = parser.parse_args()
    if args.test_cache and not args.chart:
        parser.error("--test-cache requires --chart")
    with tempfile.TemporaryDirectory() as directory:
        cache = None
        if args.test_cache:
            cache = Path(directory).resolve() / "歌曲 缓存"
            os.environ["DYNARIA_CACHE"] = str(cache)
        bridge = Bridge(Path(directory), args.exe.resolve())
        try:
            test_patch(bridge)
            if args.chart:
                test_generation(bridge, args.chart, dict(zip(("from", "to"), args.bars)), cache)
            if args.timing_audio:
                test_timing(bridge, args.timing_audio.resolve())
                test_extreme_timing(bridge, args.timing_audio.resolve())
        finally:
            bridge.process.terminate()
            bridge.process.wait(timeout=10)
