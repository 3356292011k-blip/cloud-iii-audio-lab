"""Resume this investigation's fixed official Ghidra download in bounded ranges."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import math
import hashlib
import subprocess
import zipfile

URL = "https://github.com/NationalSecurityAgency/ghidra/releases/download/Ghidra_12.1.4_build/ghidra_12.1.4_PUBLIC_20260921.zip"
SIZE = 569649598
ROOT = Path(__file__).resolve().parent / "Tools"
TARGET = ROOT / "ghidra_12.1.4.zip"
PREFIX = ROOT / "ghidra_12.1.4.part0"

if TARGET.exists() and not PREFIX.exists():
    TARGET.rename(PREFIX)
start = PREFIX.stat().st_size
if not 0 < start < SIZE:
    raise ValueError("Unexpected partial download size")
width = math.ceil((SIZE - start) / 8)
ranges = [(index + 1, low, min(SIZE - 1, low + width - 1))
          for index, low in enumerate(range(start, SIZE, width))]


def download(item):
    index, low, high = item
    target = ROOT / f"ghidra_12.1.4.part{index}"
    header = ROOT / f"ghidra_12.1.4.part{index}.headers"
    if target.exists() and target.stat().st_size == high - low + 1:
        return target
    subprocess.run(["curl", "--fail", "--location", "--silent", "--show-error",
                    "--max-time", "180", "--retry", "1", "--range", f"{low}-{high}",
                    "--dump-header", str(header), "--output", str(target), URL], check=True)
    expected = f"content-range: bytes {low}-{high}/{SIZE}"
    if expected not in header.read_text().lower() or target.stat().st_size != high - low + 1:
        raise ValueError(f"Unexpected byte range {index}")
    print(f"Verified range {index}: {target.stat().st_size} bytes", flush=True)
    return target


with ThreadPoolExecutor(max_workers=8) as pool:
    parts = [PREFIX, *pool.map(download, ranges)]
with TARGET.open("xb") as output:
    for part in parts:
        with part.open("rb") as source:
            while block := source.read(1024 * 1024):
                output.write(block)
if TARGET.stat().st_size != SIZE:
    raise ValueError("Unexpected combined size")
with TARGET.open("rb") as source:
    digest = hashlib.file_digest(source, "sha256").hexdigest()
if digest != "ddac49f903da9d5bac833e5cc79395098b9c33cfd3279be5f31bd00387d2d4db":
    raise ValueError("Ghidra SHA-256 differs from official GitHub release metadata")
with zipfile.ZipFile(TARGET) as archive:
    bad = archive.testzip()
    if bad:
        raise ValueError(f"ZIP checksum failed: {bad}")
print("Official Ghidra archive complete; SHA-256 and ZIP checksums passed.", flush=True)
