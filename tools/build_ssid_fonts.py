"""Build the panel SSID fonts from NotoSansCJKsc-Regular.otf with lv_font_conv 1.5.3."""
from pathlib import Path
import struct
import subprocess
import sys

ranges = (
    "0x20-0x7E,0xA0-0xFF,0x2000-0x206F,0x2FF0-0x303F,0x3040-0x312F,"
    "0x31A0-0x31BF,0x3400-0x4DBF,0x4E00-0x9FFF,0xF900-0xFAFF,0xFF01-0xFFEF"
)
folder = Path(__file__).resolve().parents[1] / 'app' / 'fonts'
for size, ascent, descent in ((14, 13, -3), (17, 18, -4)):
    target = folder / f"ssid-{size}.bin"
    subprocess.run([
        "lv_font_conv", "--size", str(size), "--bpp", "1", "--format", "bin",
        "--no-compress", "--no-kerning", "--font", sys.argv[1], "-r", ranges,
        "-o", str(target),
    ], check=True)
    data = bytearray(target.read_bytes())
    if data[4:8] != b"head":
        raise ValueError("Unexpected LVGL font header")
    # Align the CJK baseline with the Inter list/title slots. The converter's
    # default bounds include tall punctuation, leaving a 27px line for 14px text.
    struct.pack_into("<Hh", data, 16, ascent, descent)
    target.write_bytes(data)
