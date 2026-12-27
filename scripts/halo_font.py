#!/usr/bin/env python3
"""Halo's text font: a TrueType face rasterised to glyph bitmaps, which the
phone sends to the glasses and they draw with display.bitmap()
(glaz/glaz.halo.lua, "fonts"; docs/HALO.md, "Fonts").

    python scripts/halo_font.py                 # Noto Sans, 15 px
    python scripts/halo_font.py --ttf F.ttf --px 14 --bits 1

Writes flutter-glaz/assets/fonts/halo_text.bin: printable ASCII, a box
each as wide as the glyph's advance and as high as the tallest ink of all
of them, rows of pixels one after another with no padding between them
(the firmware's bitmap layout), first pixel in the high bits:

    version (1), height, bits a pixel (1 or 2), first code, count
    then per glyph: advance in px, data length, data

A glyph with no ink (the space) has no data. 2 bits are four levels of
grey, drawn with a palette of the text's colour at 0, 1/3, 2/3 and full.
"""
import argparse
import pathlib

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "flutter-glaz" / "assets" / "fonts" / "halo_text.bin"
TTF_CANDIDATES = (
    "/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf",
    "/usr/share/fonts/google-noto-vf/NotoSans[wght].ttf",
)
TTF = next((p for p in TTF_CANDIDATES if pathlib.Path(p).is_file()), TTF_CANDIDATES[0])
FIRST, LAST = 32, 126


def rasterise(ttf: str, px: int, bits: int) -> bytes:
    font = ImageFont.truetype(ttf, px)
    try:
        font.set_variation_by_name("Regular")
    except (OSError, ValueError):
        pass
    ascent, descent = font.getmetrics()
    tall = ascent + descent
    glyphs = []
    for c in range(FIRST, LAST + 1):
        ch = chr(c)
        adv = max(1, round(font.getlength(ch)))
        img = Image.new("L", (adv, tall), 0)
        d = ImageDraw.Draw(img)
        if bits == 1:
            d.fontmode = "1"
        d.text((0, ascent), ch, fill=255, font=font, anchor="ls")
        glyphs.append((adv, img))
    # the rows any glyph inks: the box is cut to them
    top = min((g.getbbox() or (0, tall, 0, tall))[1] for _, g in glyphs)
    bottom = max((g.getbbox() or (0, 0, 0, 0))[3] for _, g in glyphs)
    height = bottom - top
    levels = (1 << bits) - 1
    out = bytearray([1, height, bits, FIRST, LAST - FIRST + 1])
    for adv, img in glyphs:
        box = img.crop((0, top, adv, bottom))
        if box.getbbox() is None:
            out += bytes([adv, 0])
            continue
        acc, n, data = 0, 0, bytearray()
        for v in box.getdata():
            acc = acc << bits | round(v * levels / 255)
            n += bits
            if n == 8:
                data.append(acc)
                acc, n = 0, 0
        if n:
            data.append(acc << (8 - n))
        assert len(data) < 256, (adv, len(data))
        out += bytes([adv, len(data)]) + data
    return bytes(out)


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--ttf", default=TTF)
    p.add_argument("--px", type=int, default=15)
    p.add_argument("--bits", type=int, choices=(1, 2), default=2)
    p.add_argument("-o", "--out", default=str(OUT))
    p.add_argument("--all", action="store_true",
                   help="write all three Halo clean font sizes (12, 15, 18 px)")
    a = p.parse_args()
    if not pathlib.Path(a.ttf).is_file():
        p.error(f"no {a.ttf}: give a NotoSans-Regular.ttf with --ttf")
    targets = (
        [(12, OUT.with_name("halo_text_12.bin")),
         (15, OUT),
         (18, OUT.with_name("halo_text_18.bin"))]
        if a.all else [(a.px, pathlib.Path(a.out))]
    )
    for px, path in targets:
        blob = rasterise(a.ttf, px, a.bits)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(blob)
        print(f"{path}: {len(blob)} B, {blob[1]} px high, {blob[2]} bit")


if __name__ == "__main__":
    main()
