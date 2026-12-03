"""Prepare local runtime dependencies from user-supplied, hash-pinned archives.

Never executes the Windows installer. Vendor binaries and licenses stay in the
ignored local runtime directory; they are not part of this source repository.
"""
import argparse
import hashlib
import io
import json
from pathlib import Path
import struct
import tarfile
import zipfile
from extract_resources import resource_entries

ROOT = Path(__file__).resolve().parent


def verify(path, expected):
    with path.open("rb") as source:
        digest = hashlib.file_digest(source, "sha256").hexdigest()
    if digest != expected:
        raise ValueError(f"Archive version/hash mismatch: {path.name}")


def save(path, payload):
    if path.exists():
        if hashlib.sha256(path.read_bytes()).digest() != hashlib.sha256(payload).digest():
            raise ValueError(f"Existing runtime file differs; left untouched: {path}")
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("xb") as target:
        target.write(payload)


def prepare_installer(installer, manifest):
    verify(installer, manifest["sha256"])
    with installer.open("rb") as source:
        header = source.read(4096)
        pe = struct.unpack_from("<I", header, 60)[0]
        sections = struct.unpack_from("<H", header, pe + 6)[0]
        start = pe + 24 + struct.unpack_from("<H", header, pe + 20)[0]
        resource_rva = manifest["resources_rva"]
        base = None
        for index in range(sections):
            virtual_size, address, raw_size, pointer = struct.unpack_from("<IIII", header, start + index * 40 + 8)
            if address <= resource_rva < address + min(virtual_size, raw_size):
                base = pointer + resource_rva - address
                break
        if base is None:
            raise ValueError("Resource directory has no file-backed section")
        container = manifest["container"]
        source.seek(base + container["declared_offset"])
        length = struct.unpack("<I", source.read(4))[0]
        if length != container["data_length"]:
            raise ValueError("Unexpected managed resource length")
        blob = source.read(length)
    if hashlib.sha256(blob).hexdigest() != container["data_sha256"]:
        raise ValueError("Managed resource hash mismatch")
    setup = next(payload for name, _, payload in resource_entries(blob) if name == "Setup")
    with zipfile.ZipFile(io.BytesIO(setup)) as bundle:
        msix = bundle.read("Setup_2.39.0.0_x64.msix")
    names = [
        "dtstech64.dll",
        "HyperX03F0089D/dts-postprocessing_03F0089D.lic",
        "HyperX03F0089D/dts_apo4_hpxv2_oem_config_03F0089D.xml",
    ]
    with zipfile.ZipFile(io.BytesIO(msix)) as app:
        for name in names:
            save(ROOT / "Extracted/DTS/AudioDTS" / name, app.read("Assets/Native/AudioDTS/" + name))
    print("Prepared unchanged device-matched DTS runtime files locally")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--installer", required=True, type=Path,
                        help="Official NGENUITY Legacy 2.39.0.0 installer, acquired separately")
    parser.add_argument("--wine-archive", type=Path,
                        help="Pinned WineHQ macOS archive; defaults to the local Tools download")
    args = parser.parse_args()
    manifest = json.loads((ROOT / "runtime_manifest.json").read_text())
    wine = args.wine_archive or ROOT / "Tools" / manifest["wine"]["name"]
    if not wine.is_file():
        raise ValueError("Wine archive missing; download it with: python3 Research/download_wine.py")
    verify(wine, manifest["wine"]["sha256"])
    prepare_installer(args.installer, manifest["installer"])
    wine_directory = ROOT / "Tools/wine"
    wine_binary = wine_directory / "Wine Devel.app/Contents/Resources/wine/bin/wine"
    if not wine_binary.is_file():
        wine_directory.mkdir(parents=True, exist_ok=True)
        with tarfile.open(wine, "r:xz") as archive:
            archive.extractall(wine_directory, filter="data")
    (ROOT / "Evidence").mkdir(exist_ok=True)
    (ROOT / "Tools/swift-cache").mkdir(exist_ok=True)
    print("Runtime ready. Build with: zsh build.sh")


if __name__ == "__main__":
    main()
