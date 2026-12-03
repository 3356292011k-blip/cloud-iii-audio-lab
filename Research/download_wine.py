"""Fetch one pinned WineHQ macOS build into this project's tools directory."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parent
asset = json.loads((ROOT / "runtime_manifest.json").read_text())["wine"]
target = ROOT / "Tools" / asset["name"]
if target.exists():
    with target.open("rb") as source:
        existing = hashlib.file_digest(source, "sha256").hexdigest()
    if existing != asset["sha256"]:
        raise ValueError("Existing Wine archive differs from the pinned hash; left untouched")
    print("Pinned Wine archive already present")
    raise SystemExit(0)
parts = ROOT / "Tools/wine-download"
parts.mkdir(parents=True, exist_ok=True)
size = asset["size"]
width = (size + 5) // 6


def download(index):
    low, high = index * width, min(size - 1, (index + 1) * width - 1)
    path = parts / f"part{index}"
    headers = parts / f"headers{index}"
    subprocess.run(["curl", "-fLsS", "--max-time", "180", "--retry", "1",
                    "--range", f"{low}-{high}", "-D", str(headers),
                    asset["url"], "-o", str(path)], check=True)
    if path.stat().st_size != high - low + 1 or f"content-range: bytes {low}-{high}/{size}" not in headers.read_text().lower():
        raise ValueError("Incorrect download range")
    print(f"Wine range {index + 1}/6 verified", flush=True)
    return path


with ThreadPoolExecutor(max_workers=6) as pool:
    paths = list(pool.map(download, range(6)))
with target.open("xb") as output:
    for path in paths:
        with path.open("rb") as source:
            while block := source.read(1024 * 1024):
                output.write(block)
with target.open("rb") as source:
    digest = hashlib.file_digest(source, "sha256").hexdigest()
if digest != asset["sha256"]:
    raise ValueError("Wine archive hash differs from official release metadata")
print("Wine archive matches official release SHA-256", flush=True)
