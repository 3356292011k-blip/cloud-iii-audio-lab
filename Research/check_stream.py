"""Validate the real DSP streaming protocol against the offline impulse run."""
from pathlib import Path
import json
import math
import os
import struct
import subprocess

root = Path(__file__).resolve().parent
frames, block = 16384, 1024
left = [0.1 if i == 2048 else 0.0 for i in range(frames)]
right = [0.0] * frames
payload = b"".join(struct.pack("<" + "f" * block, *left[i:i+block])
                   + struct.pack("<" + "f" * block, *right[i:i+block])
                   for i in range(0, frames, block))
environment = dict(os.environ, WINEPREFIX=str(root / "Tools/wine-prefix"),
                   WINEDEBUG="-all", WINEDLLOVERRIDES="mscoree,mshtml=")
binary = root / "Tools/wine/Wine Devel.app/Contents/Resources/wine/bin/wine"
process = subprocess.Popen([str(binary), str(root / "Tools/dts-stream.exe")],
                           env=environment, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
stdout, stderr = process.communicate(payload, timeout=40)
result = {"exit_code": process.returncode, "output_bytes": len(stdout),
          "expected_bytes": frames * 8, "worker_ready": b"ready=1" in stderr,
          "parameters_accepted": b"accepted=0" not in stderr}
if len(stdout) == frames * 8:
    l, r = [], []
    for offset in range(0, len(stdout), block * 8):
        l.extend(struct.unpack("<" + "f" * block, stdout[offset:offset + block * 4]))
        r.extend(struct.unpack("<" + "f" * block, stdout[offset + block * 4:offset + block * 8]))
    values = l + r
    reference = struct.unpack("<" + "f" * (frames * 2), (root / "Evidence/render-on.f32-planar").read_bytes())
    result["finite"] = all(math.isfinite(x) for x in values)
    result["offline_stream_rms_error"] = math.sqrt(sum((x-y)**2 for x,y in zip(values, reference)) / len(values))
    result["left_peak"] = max(map(abs, l))
    result["right_peak"] = max(map(abs, r))
result["passed"] = (result["exit_code"] == 0 and result["output_bytes"] == result["expected_bytes"]
                    and result.get("finite", False) and result.get("offline_stream_rms_error", 1) < 1e-6
                    and result["worker_ready"] and result["parameters_accepted"])
(root / "Evidence/stream-check.json").write_text(json.dumps(result, indent=2))
print(json.dumps(result, indent=2))
if not result["passed"]:
    raise SystemExit(1)
