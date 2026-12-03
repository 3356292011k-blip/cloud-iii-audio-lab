"""Bounded integration test of the built app. Stores counters, never captured audio."""
from pathlib import Path
import json
import os
import signal
import subprocess
import time

root = Path(__file__).resolve().parent
executable = str(root.parent / "NativeBuild/CloudIIIAudioLab.app/Contents/MacOS/CloudIIIAudioLab")
processes = subprocess.check_output(["ps", "-axo", "pid=,command="], text=True)
for line in processes.splitlines():
    pieces = line.strip().split(None, 1)
    if len(pieces) == 2 and (pieces[1] == executable or pieces[1].startswith(executable + " ")):
        os.kill(int(pieces[0]), signal.SIGTERM)
time.sleep(0.5)
log = (root / "Evidence/app-console.log").open("wb")
app = subprocess.Popen([executable, "--smoke-live"], stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
result = {"pid": app.pid, "active": False, "stable": False, "returned_to_idle": False}
deadline = time.monotonic() + 30
while time.monotonic() < deadline and app.poll() is None:
    try:
        state = json.loads((root / "Evidence/app-state.json").read_text())
        if state.get("pid") == app.pid:
            if state["state"] == "active":
                result["active"] = True
                break
            if state["state"] == "error":
                result["error"] = state.get("message")
                break
    except (FileNotFoundError, json.JSONDecodeError):
        pass
    time.sleep(0.25)
if result["active"]:
    playback = subprocess.run(["/usr/bin/afplay", "-v", "0.12", str(root / "Outputs/stereo-source.wav")],
                              capture_output=True, timeout=20)
    result["test_playback_exit"] = playback.returncode
    time.sleep(2)
    try:
        stats = json.loads((root / "Evidence/app-live-stats.json").read_text())
        result["stats"] = stats
        result["stable"] = app.poll() is None and stats["processed_frames"] > 48000 and stats["captured_frames"] > 48000
    except (FileNotFoundError, KeyError, json.JSONDecodeError):
        pass
    deadline = time.monotonic() + 25
    while time.monotonic() < deadline and app.poll() is None:
        try:
            state = json.loads((root / "Evidence/app-state.json").read_text())
            if state.get("pid") == app.pid and state["state"] == "idle":
                result["returned_to_idle"] = True
                break
        except (FileNotFoundError, json.JSONDecodeError):
            pass
        time.sleep(0.25)
result["app_exit"] = app.poll()
result["passed"] = result["active"] and result["stable"] and result["returned_to_idle"]
(root / "Evidence/live-check.json").write_text(json.dumps(result, indent=2))
print(json.dumps(result, indent=2))
# Leave the app open in the normal idle state for the user.
if not result["passed"]:
    raise SystemExit(1)
