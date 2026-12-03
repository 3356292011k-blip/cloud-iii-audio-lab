"""Run the bounded DTS object smoke test in a project-local Wine prefix."""
import json
import os
from pathlib import Path
import subprocess
import time
import argparse
import hashlib
import re

root = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--mode", choices=["smoke", "controls", "render-off", "render-on"], default="smoke")
parser.add_argument("--label", default="")
options = parser.parse_args()
mode = options.mode
if options.label and not re.fullmatch("[a-z0-9_-]+", options.label):
    raise ValueError("Invalid evidence label")
executable = root / ("Tools/dts-probe.exe" if mode == "smoke" else f"Tools/dts-{options.label or mode}.exe")
wine_root = root / "Tools/wine/Wine Devel.app/Contents/Resources/wine/bin"
environment = dict(os.environ)
environment.update(
    WINEPREFIX=str(root / "Tools/wine-prefix"),
    WINEDEBUG="-all",
    WINEDLLOVERRIDES="mscoree,mshtml=",
)
start = time.monotonic()
result = {"test": "object-creation-and-format-only", "audio_rendered": False,
          "dts_activation_verified": False, "mode": mode,
          "probe_sha256": hashlib.sha256(executable.read_bytes()).hexdigest()}
try:
    completed = subprocess.run(
        [str(wine_root / "wine"), str(executable)],
        env=environment, capture_output=True, timeout=90,
    )
    result.update(exit_code=completed.returncode,
                  stdout=completed.stdout.decode(errors="replace"),
                  stderr=completed.stderr.decode(errors="replace"))
except subprocess.TimeoutExpired as error:
    result.update(timed_out=True, stdout=(error.stdout or b"").decode(errors="replace"),
                  stderr=(error.stderr or b"").decode(errors="replace"))
finally:
    # This server is scoped by WINEPREFIX; other Wine environments are unaffected.
    cleanup = subprocess.run([str(wine_root / "wineserver"), "-k"],
                             env=environment, capture_output=True, timeout=15)
    result["wine_prefix_cleanup_exit"] = cleanup.returncode
result["elapsed_seconds"] = round(time.monotonic() - start, 2)
if mode.startswith("render-"):
    result["test"] = "offline-audio-buffer-processing"
    result["audio_buffers_written"] = "audio_buffers_written=1" in result.get("stdout", "")
output = root / ("Evidence/dts-runtime-probe.json" if mode == "smoke" else f"Evidence/dts-runtime-{options.label or mode}.json")
output.write_text(json.dumps(result, indent=2))
print(json.dumps({k: v for k, v in result.items() if k != "stderr"}, indent=2))
