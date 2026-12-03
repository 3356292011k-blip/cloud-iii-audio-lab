"""Read embedded .NET ResourceReader v2 byte arrays without executing the PE.

Uses the resource inventory saved by REA; outputs remain in the supplied directory.
Only byte-array and stream resources are extracted. No deserialization is used.
"""
import argparse
import hashlib
import io
import json
from pathlib import Path
import struct


def u32(stream):
    return struct.unpack("<I", stream.read(4))[0]


def seven(stream):
    value = 0
    for shift in range(0, 35, 7):
        byte = stream.read(1)[0]
        value |= (byte & 127) << shift
        if byte < 128:
            return value
    raise ValueError("Invalid 7-bit integer")


def string(stream, encoding="utf-8"):
    return stream.read(seven(stream)).decode(encoding)


def resource_entries(blob):
    stream = io.BytesIO(blob)
    if u32(stream) != 0xBEEFCACE:
        raise ValueError("Not a .NET resource file")
    header_version, skip = u32(stream), u32(stream)
    stream.seek(skip, 1)
    version, count, types = u32(stream), u32(stream), u32(stream)
    if header_version != 1 or version != 2 or count > 100000:
        raise ValueError("Unsupported resource layout")
    for _ in range(types):
        string(stream)
    stream.seek((stream.tell() + 7) & ~7)
    stream.seek(count * 4, 1)  # name hashes
    positions = [u32(stream) for _ in range(count)]
    data_start = u32(stream)
    names_start = stream.tell()
    for position in positions:
        stream.seek(names_start + position)
        name = string(stream, "utf-16-le")
        offset = u32(stream)
        stream.seek(data_start + offset)
        type_code = seven(stream)
        if type_code not in (32, 33):
            yield name, type_code, None
            continue
        size = u32(stream)
        payload = stream.read(size)
        if len(payload) != size:
            raise ValueError("Truncated resource")
        yield name, type_code, payload


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pe", type=Path)
    parser.add_argument("evidence", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    evidence = json.loads(args.evidence.read_text())["normalized_result"]
    data = args.pe.read_bytes()
    if hashlib.sha256(data).hexdigest() != evidence["artifact"]["sha256"]:
        raise ValueError("PE digest differs from REA evidence")
    pe = struct.unpack_from("<I", data, 60)[0]
    count = struct.unpack_from("<H", data, pe + 6)[0]
    section_start = pe + 24 + struct.unpack_from("<H", data, pe + 20)[0]
    rva = evidence["pe"]["cli"]["resources_rva"]
    base = None
    for index in range(count):
        virtual_size, address, raw_size, raw_pointer = struct.unpack_from(
            "<IIII", data, section_start + index * 40 + 8
        )
        if address <= rva < address + min(virtual_size, raw_size):
            base = raw_pointer + rva - address
            break
    if base is None:
        raise ValueError("Resource RVA is not file-backed")
    args.destination.mkdir(parents=True, exist_ok=True)
    inventory = []
    for resource in evidence["resources"]:
        if not resource["embedded"]:
            continue
        start = base + resource["declared_offset"]
        length = struct.unpack_from("<I", data, start)[0]
        blob = data[start + 4:start + 4 + length]
        if hashlib.sha256(blob).hexdigest() != resource["data_sha256"]:
            raise ValueError("Resource digest differs from REA evidence")
        for name, type_code, payload in resource_entries(blob):
            entry = {"resource": resource["name"], "name": name, "type_code": type_code}
            if payload is not None:
                entry.update(size=len(payload), sha256=hashlib.sha256(payload).hexdigest())
                # Resource names are untrusted; retain only a single path component.
                safe_name = name.replace("\\", "/").split("/")[-1]
                if not safe_name or safe_name in (".", ".."):
                    raise ValueError("Invalid resource name")
                target = args.destination / safe_name
                with target.open("xb") as output:
                    output.write(payload)
                entry["path"] = str(target)
            inventory.append(entry)
    print(json.dumps(inventory, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
