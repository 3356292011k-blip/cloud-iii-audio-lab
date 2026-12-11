"""Build a minimal x64 PE smoke test, without a Windows compiler or CRT.

Loads only the pinned local DTS DLL, creates an object, sets its format and
destroys it. This is not an audio renderer and does not establish DTS activation.
The factory and vtable calls are hypotheses from the retained static evidence.
"""
from pathlib import Path
import struct
import argparse
import math
import wave
import re
import hashlib
import os
import tempfile

ROOT = Path(__file__).resolve().parent
# The vendor API accepts ANSI paths. Keep paths below an ASCII Wine drive,
# with a relative link so moving the project (including into 中文 folders) works.
drive = ROOT / "Tools/wine-prefix/dosdevices/r:"
drive.parent.mkdir(parents=True, exist_ok=True)
if drive.is_symlink():
    if drive.resolve() != ROOT:
        raise ValueError("Wine R: drive already points outside this project's Research directory")
elif drive.exists():
    raise ValueError("Wine R: drive is already occupied")
else:
    drive.symlink_to("../../..", target_is_directory=True)


def windows_path(path):
    return "R:" + chr(92) + str(path.relative_to(ROOT)).replace("/", chr(92))

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--mode", choices=["smoke", "controls", "render-off", "render-on", "stream"], default="smoke")
parser.add_argument("--input-wave", type=Path)
parser.add_argument("--label", default="")
parser.add_argument("--spatial", choices=["on", "off"], default="on")
parser.add_argument("--room", choices=["game", "entertainment", "sports"], default="game")
options = parser.parse_args()
mode = options.mode
if options.label and not re.fullmatch("[a-z0-9_-]+", options.label):
    raise ValueError("Invalid output label")
streaming = mode == "stream"
render = mode.startswith("render-") or streaming
TEXT_RVA, DATA_RVA = 0x1000, 0x2000
data = bytearray(40)  # one import descriptor plus terminator
labels = {}


def blob(name, content, alignment=1):
    data.extend(b"\0" * ((-len(data)) % alignment))
    labels[name] = DATA_RVA + len(data)
    data.extend(content)
    return len(data) - len(content)


functions = ["GetStdHandle", "LoadLibraryA", "GetProcAddress", "WriteFile", "ExitProcess", "lstrlenA", "CreateFileA", "CloseHandle", "ReadFile"]
ilt = blob("ilt", bytes(8 * (len(functions) + 1)), 8)
iat = blob("iat", bytes(8 * (len(functions) + 1)), 8)
blob("kernel", b"KERNEL32.dll\0")
for index, function in enumerate(functions):
    blob("hint_" + function, b"\0\0" + function.encode() + b"\0", 2)
    for base in (ilt, iat):
        struct.pack_into("<Q", data, base + 8 * index, labels["hint_" + function])
    labels["iat_" + function] = DATA_RVA + iat + index * 8
struct.pack_into("<IIIII", data, 0, DATA_RVA + ilt, 0, 0, labels["kernel"], DATA_RVA + iat)
dll = ROOT / "Extracted/DTS/AudioDTS/dtstech64.dll"
if hashlib.sha256(dll.read_bytes()).hexdigest() != "fea3cf4011f73beeecfb98e6dbd87bcdd365d9f0e2f3a647f1e7149c143fb1b1":
    raise ValueError("DTS DLL version differs from the ABI investigated in this project")
blob("dll_path", windows_path(dll).encode() + b"\0")
blob("create_name", b"DTSTechCreateProcess\0")
blob("destroy_name", b"DTSTechDestroyProcess\0")
blob("process_name", b"DTS Eagle\0")
blob("object", bytes(8), 8)
blob("controls", bytes(8), 8)
blob("written", bytes(4), 4)
blob("read_count", bytes(4), 4)
messages = {
    "loading": b"stage=load_library\r\n",
    "creating": b"stage=create_dts_object\r\n",
    "formatting": b"stage=set_format_2ch_48000\r\n",
    "success": b"object_created=1 format_accepted=1 audio_rendered=0 dts_activation_verified=0\r\n",
    "load_failed": b"error=load_library\r\n",
    "export_failed": b"error=missing_export\r\n",
    "create_failed": b"error=create_object\r\n",
    "format_failed": b"error=set_format\r\n",
    "controls_failed": b"error=control_inventory\r\n",
    "newline": b"\r\n",
    "ready": b"ready=1\r\n",
}
for name, content in messages.items():
    blob(name, content)
settings = []
frames = 16384
if render:
    if streaming:
        frames = 1024
    if options.input_wave:
        with wave.open(str(options.input_wave), "rb") as source:
            if (source.getnchannels(), source.getsampwidth(), source.getframerate()) != (2, 2, 48000):
                raise ValueError("Expected a stereo 48 kHz 16-bit PCM WAV")
            if source.getnframes() > 48000 * 60:
                raise ValueError("Research renderer currently limits input to 60 seconds")
            count = source.getnframes()
            pcm = struct.unpack("<" + "h" * (count * 2), source.readframes(count))
            frames = ((count + 4096 + 1023) // 1024) * 1024
            left = [pcm[i * 2] / 32768 for i in range(count)] + [0.0] * (frames - count)
            right = [pcm[i * 2 + 1] / 32768 for i in range(count)] + [0.0] * (frames - count)
    else:
        left = [0.1 if i == 2048 else 0.0 for i in range(frames)]
        right = [0.0] * frames
    directory = ROOT / "Extracted/DTS/AudioDTS/HyperX03F0089D"
    settings = [
        ("Eagle-Product Name", "Eagle-DTS:X Ultra"),
        ("Eagle-DSEC File", windows_path(directory / "dts-postprocessing_03F0089D.lic")),
        ("Eagle-Apo Mode Speaker string", "SFX:APO4-Game1:APO4-Headphone"),
        ("Eagle-Output Device", 1),
        ("Eagle-Bypass Enable", 0),
        ("Eagle-I3DA Room Index", "Eagle-I3DA Room " + options.room.title()),
        ("Eagle-I3DA Enable", 1 if mode in ("render-on", "stream") and options.spatial == "on" else 0),
    ]
    for index, (key, value) in enumerate(settings):
        blob(f"key{index}", key.encode() + b"\0")
        if isinstance(value, str):
            blob(f"value{index}", value.encode() + b"\0")
        for accepted in (0, 1):
            message = f"parameter={key} accepted={accepted}\r\n".encode()
            messages[f"setting{index}_{accepted}"] = message
            blob(f"setting{index}_{accepted}", message)
    messages["processed"] = b"audio_buffers_written=1 dts_activation_verified=0\r\n"
    blob("processed", messages["processed"])
    messages["render_failed"] = b"error=render_or_output_file\r\n"
    blob("render_failed", messages["render_failed"])
    blob("input_left", struct.pack("<" + "f" * frames, *left), 16)
    blob("input_right", struct.pack("<" + "f" * frames, *right), 16)
    blob("output_left", bytes(frames * 4), 16)
    blob("output_right", bytes(frames * 4), 16)
    for node in ["in_left_node", "in_right_node", "out_left_node", "out_right_node"]:
        blob(node, bytes(24), 8)
    for node, buffer, channel, next_node in [
        ("in_left_node", "input_left", 0, "in_right_node"),
        ("in_right_node", "input_right", 1, None),
        ("out_left_node", "output_left", 0, "out_right_node"),
        ("out_right_node", "output_right", 1, None),
    ]:
        struct.pack_into("<QIIQ", data, labels[node] - DATA_RVA,
                         0x140000000 + labels[buffer], channel, 0,
                         0 if next_node is None else 0x140000000 + labels[next_node])
    output_path = ROOT / "Evidence" / ((options.label or mode) + ".f32-planar")
    blob("output_path", windows_path(output_path).encode() + b"\0")

code = bytearray()
fixups = []


def emit(hexcode):
    code.extend(bytes.fromhex(hexcode))


def rip(opcode, target):
    emit(opcode)
    fixups.append((len(code), target))
    code.extend(bytes(4))


def mark(name):
    labels[name] = TEXT_RVA + len(code)


def call(function):
    rip("FF15", "iat_" + function)


def write_message(name):
    emit("4C89E1")  # rcx = saved stdout (r12)
    rip("488D15", name)
    emit("41B8")
    code.extend(struct.pack("<I", len(messages[name])))
    rip("4C8D0D", "written")
    emit("48C744242000000000")
    call("WriteFile")


def fail_if_zero(target, test="4885C0"):
    emit(test)
    rip("0F84", target)


def exit_with(status):
    emit("B9")
    code.extend(struct.pack("<I", status))
    call("ExitProcess")
    emit("CC")


emit("4883EC38 B9" + ("F4FFFFFF" if streaming else "F5FFFFFF"))
call("GetStdHandle")
emit("4989C4")  # preserve stdout in r12
write_message("loading")
rip("488D0D", "dll_path")
call("LoadLibraryA")
fail_if_zero("on_load_failure")
emit("4889C3")  # preserve module in rbx
emit("4889D9")
rip("488D15", "create_name")
call("GetProcAddress")
fail_if_zero("on_export_failure")
emit("4989C5 4889D9")  # create = r13, rcx = module
rip("488D15", "destroy_name")
call("GetProcAddress")
fail_if_zero("on_export_failure")
emit("4989C6")  # destroy = r14
write_message("creating")
rip("488D0D", "process_name")
rip("488D15", "object")
emit("4531C0 41FFD5")  # null host context, call r13
fail_if_zero("on_create_failure", "84C0")
rip("488B0D", "object")
fail_if_zero("on_create_failure", "4885C9")
write_message("formatting")
rip("488B0D", "object")
emit("488B01 BA02000000 41B880BB0000 FF9098000000")
fail_if_zero("on_format_failure", "84C0")
write_message("success")
if render:
    for index, (_, value) in enumerate(settings):
        rip("488B0D", "object")
        rip("488D15", f"key{index}")
        if isinstance(value, str):
            rip("4C8D05", f"value{index}")
            emit("488B01 FF5048")  # slot 9: string/enum parameter
        else:
            emit("41B8")
            code.extend(struct.pack("<I", value))
            emit("488B01 FF5040")  # slot 8: integer parameter (R8D, verified in assembly)
        fail_if_zero(f"setting{index}_failed", "84C0")
        write_message(f"setting{index}_1")
        rip("E9", f"setting{index}_done")
        mark(f"setting{index}_failed")
        write_message(f"setting{index}_0")
        if streaming:
            rip("E9", "on_render_failure")
        mark(f"setting{index}_done")
    if streaming:
        emit("B9F6FFFFFF")
        call("GetStdHandle")
        emit("4989C7 B9F5FFFFFF")  # r15 = stdin
        call("GetStdHandle")
        emit("4989C5")  # r13 = stdout PCM
        write_message("ready")
        mark("stream_loop")
        for channel in ("input_left", "input_right"):
            rip("488D3D", channel)  # rdi = destination
            emit("BE00100000")  # esi = 4096 bytes remaining
            mark("read_" + channel)
            emit("4C89F9 4889FA 4189F0")
            rip("4C8D0D", "read_count")
            emit("48C744242000000000")
            call("ReadFile")
            fail_if_zero("stream_finished", "85C0")
            rip("8B05", "read_count")
            fail_if_zero("stream_finished", "85C0")
            emit("4801C7 29C6")
            rip("0F85", "read_" + channel)
    rip("488B0D", "object")
    rip("488D15", "in_left_node")
    rip("4C8D05", "out_left_node")
    emit("41B9")
    code.extend(struct.pack("<I", frames))
    emit("488B01 FF90A0000000")  # slot 20: process planar channel descriptors
    fail_if_zero("on_render_failure", "84C0")
    if not streaming:
        rip("488D0D", "output_path")
        emit("BA00000040 4531C0 4531C9 48C744242002000000 48C744242880000000 48C744243000000000")
        call("CreateFileA")
        emit("4883F8FF")
        rip("0F84", "on_render_failure")
        emit("4989C5")
    for channel in ("output_left", "output_right"):
        emit("4C89E9")
        rip("488D15", channel)
        emit("41B8")
        code.extend(struct.pack("<I", frames * 4))
        rip("4C8D0D", "written")
        emit("48C744242000000000")
        call("WriteFile")
        fail_if_zero("on_render_failure", "85C0")
    if streaming:
        rip("E9", "stream_loop")
        mark("stream_finished")
    else:
        emit("4C89E9")
        call("CloseHandle")
        write_message("processed")
if mode == "controls":
    rip("488B0D", "object")
    rip("488D15", "controls")
    emit("488B01 FF5030")  # slot 6: enumerate control descriptors
    fail_if_zero("on_controls_failure")
    emit("483D00040000")
    rip("0F87", "on_controls_failure")
    emit("4989C7")  # r15 = descriptor count
    rip("488B1D", "controls")  # rbx = first 48-byte descriptor
    mark("control_loop")
    emit("488B0B")
    call("lstrlenA")
    emit("3D00040000")
    rip("0F87", "on_controls_failure")
    emit("4189C0 488B13 4C89E1")
    rip("4C8D0D", "written")
    emit("48C744242000000000")
    call("WriteFile")
    write_message("newline")
    emit("4883C330 49FFCF")
    rip("0F85", "control_loop")
rip("488B0D", "object")
emit("41FFD6")
exit_with(0)
for label, message, status in [
    ("on_load_failure", "load_failed", 101),
    ("on_export_failure", "export_failed", 102),
    ("on_create_failure", "create_failed", 103),
    ("on_format_failure", "format_failed", 104),
    ("on_controls_failure", "controls_failed", 105),
]:
    mark(label)
    write_message(message)
    exit_with(status)
if render:
    mark("on_render_failure")
    write_message("render_failed")
    exit_with(106)
for position, target in fixups:
    struct.pack_into("<i", code, position, labels[target] - (TEXT_RVA + position + 4))
if len(code) > 0x1000:
    raise ValueError("Smoke-test image exceeds its section layout")


def aligned(size):
    return (size + 511) & ~511


dos = bytearray(128)
dos[:2] = b"MZ"
struct.pack_into("<I", dos, 60, 128)
coff = struct.pack("<HHIIIHH", 0x8664, 2, 0, 0, 0, 240, 0x22)
optional = bytearray(240)
for offset, fmt, value in [
    (0, "H", 0x20b), (4, "I", aligned(len(code))), (8, "I", aligned(len(data))),
    (16, "I", TEXT_RVA), (20, "I", TEXT_RVA), (24, "Q", 0x140000000),
    (32, "I", 0x1000), (36, "I", 0x200), (40, "H", 6), (48, "H", 6),
    (56, "I", (DATA_RVA + len(data) + 4095) & ~4095), (60, "I", 512), (68, "H", 3), (70, "H", 0x8100),
    (72, "Q", 0x100000), (80, "Q", 0x1000), (88, "Q", 0x100000),
    (96, "Q", 0x1000), (108, "I", 16),
]:
    struct.pack_into("<" + fmt, optional, offset, value)
struct.pack_into("<II", optional, 120, DATA_RVA, 40)
struct.pack_into("<II", optional, 112 + 12 * 8, labels["iat"], 8 * (len(functions) + 1))


def section(name, size, rva, raw_size, raw_pointer, flags):
    return struct.pack("<8sIIIIIIHHI", name, size, rva, raw_size, raw_pointer, 0, 0, 0, 0, flags)


headers = dos + b"PE\0\0" + coff + optional
headers += section(b".text", len(code), TEXT_RVA, aligned(len(code)), 512, 0x60000020)
headers += section(b".data", len(data), DATA_RVA, aligned(len(data)), 512 + aligned(len(code)), 0xc0000040)
image = headers.ljust(512, b"\0") + code.ljust(aligned(len(code)), b"\0") + data.ljust(aligned(len(data)), b"\0")
target = ROOT / ("Tools/dts-probe.exe" if mode == "smoke" else f"Tools/dts-{options.label or mode}.exe")
with tempfile.NamedTemporaryFile(dir=target.parent, prefix=".dts-probe-", delete=False) as staged:
    staged.write(image)
os.replace(staged.name, target)
print(target)
