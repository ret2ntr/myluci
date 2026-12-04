"""Build 2-bpp console faces from Noto Sans CJK SC Medium with lv_font_conv."""
import argparse
from pathlib import Path
import struct
import subprocess
from tempfile import TemporaryDirectory

parser = argparse.ArgumentParser()
parser.add_argument("font")
parser.add_argument("sizes", nargs="*", type=int, default=[14, 17, 21, 27])
args = parser.parse_args()
folder = Path(__file__).resolve().parents[1] / 'app' / 'fonts'
ui = "".join(p.read_text() for p in folder.parent.rglob("*.uc"))
points = {ord(ch) for ch in ui if ord(ch) >= 128}
for first, last in [(0x20, 0x7e), (0xa0, 0xff), (0x2000, 0x206f),
                    (0x2190, 0x21ff), (0x3000, 0x303f), (0xff01, 0xffef)]:
    points.update(range(first, last + 1))
for high in range(0xb0, 0xd8):
    for low in range(0xa1, 0xff):
        try:
            points.add(ord(bytes([high, low]).decode("gb2312")))
        except UnicodeDecodeError:
            pass


def ranges(points):
    groups = []
    for cp in sorted(points):
        if groups and groups[-1][1] + 1 == cp:
            groups[-1][1] = cp
        else:
            groups.append([cp, cp])
    return ",".join(f"0x{a:x}-0x{b:x}" if a != b else f"0x{a:x}" for a, b in groups)


def validate(data):
    tables = {}
    offset = 0
    while offset < len(data):
        size, tag = struct.unpack_from("<I4s", data, offset)
        if size < 8 or offset + size > len(data):
            raise ValueError("Invalid LVGL font table size")
        tables[tag] = data[offset:offset + size]
        offset += size
    if data[4:8] != b"head" or data[37] != 2:
        raise ValueError("Expected a 2-bpp LVGL font")
    # OpenWrt uses 20-bit glyph bitmap offsets. The glyf table contains every
    # bitmap plus its descriptor and padding, giving a conservative upper bound.
    if len(tables[b"glyf"]) >= 1 << 20:
        raise ValueError("Font exceeds the panel's 20-bit glyph bitmap address space")

    cmap = tables[b"cmap"]
    count, = struct.unpack_from("<I", cmap, 8)
    supported = set()
    for i in range(count):
        offset, start, span, _, n, fmt = struct.unpack_from("<IIHHHB", cmap, 12 + 16*i)
        if fmt == 2:
            supported.update(range(start, start + span))
        elif fmt == 0:
            supported.update(start + j for j in range(n) if j == 0 or cmap[offset+j])
        elif fmt in (1, 3):
            supported.update(start + j for j in struct.unpack_from(f"<{n}H", cmap, offset))
        else:
            raise ValueError(f"Unknown font character mapping {fmt}")
    return supported


with TemporaryDirectory() as tmp:
    coverage = None
    for size in args.sizes:
        target = Path(tmp) / f"console-{size}.bin"
        subprocess.run(["lv_font_conv", "--font", args.font, "--size", str(size), "--bpp", "2",
                        "--format", "bin", "--no-compress", "--no-kerning", "-r", ranges(points),
                        "-o", str(target)], check=True)
        data = bytearray(target.read_bytes())
        glyphs = validate(data)
        if coverage is not None and coverage != glyphs:
            raise ValueError("Console fonts have different character maps")
        coverage = glyphs
        struct.pack_into("<Hh", data, 16, size, -3 if size < 20 else -4)
        target.write_bytes(data)
    for size in args.sizes:
        name = f"console-{size}.bin"
        (folder / name).write_bytes((Path(tmp) / name).read_bytes())
    (folder / "console-coverage.txt").write_text(
        "".join(chr(cp) for cp in sorted(coverage) if cp >= 128), encoding="utf-8")
