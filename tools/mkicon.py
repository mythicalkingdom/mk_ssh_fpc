#!/usr/bin/env python3
"""Build the application icons: the terminal glyph (tools/icon-terminal.png) on the teal rounded tile
shared with mkeditg and mklistg.  Writes icons/mk_ssh*.png and gui/mk_ssh.ico.   python3 tools/mkicon.py"""
import os
import subprocess
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
N = 1024                      # drawn at 4x of the 256 design, then scaled down
K = N / 256.0
TOP, BOTTOM = (0x2f, 0xa5, 0x95), (0x1c, 0x74, 0x67)     # the tile gradient of mklistg
GLYPH = 170                   # the terminal's size in the 256 design (it was 236 as the whole icon)

def tile():
    grad = Image.new("RGB", (1, N))
    for y in range(N):
        t = y / (N - 1)
        grad.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)))
    grad = grad.resize((N, N))
    mask = Image.new("L", (N, N), 0)
    ImageDraw.Draw(mask).rounded_rectangle((8 * K, 8 * K, 248 * K - 1, 248 * K - 1), radius=54 * K, fill=255)
    out = grad.convert("RGBA")
    out.putalpha(mask)
    return out

def build():
    img = tile()
    g = Image.open(os.path.join(HERE, "icon-terminal.png")).convert("RGBA")
    size = round(GLYPH * K)
    g = g.resize((size, size), Image.LANCZOS)
    x = (N - size) // 2
    y = (N - size) // 2
    # a soft shadow, as under the page of mkeditg
    sh = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    a = g.getchannel("A").point(lambda v: int(v * 0.35))
    sh.paste(Image.new("RGBA", g.size, (0x06, 0x30, 0x2a, 255)), (x, y + round(6 * K)), a)
    sh = sh.filter(ImageFilter.GaussianBlur(6 * K))
    img = Image.alpha_composite(img, sh)
    img.alpha_composite(g, (x, y))
    return img

def main():
    img = build()
    for n in (16, 32, 48, 64, 128, 256):
        img.resize((n, n), Image.LANCZOS).save(os.path.join(ROOT, "icons", "mk_ssh-%d.png" % n))
    img.resize((256, 256), Image.LANCZOS).save(os.path.join(ROOT, "icons", "mk_ssh.png"))
    # the Windows icon through ImageMagick: small sizes as BMP frames, 256 as PNG.  (Pillow writes every frame as PNG,
    # which the Lazarus resource loader refuses for the small sizes: "Bitmap with unknown compression")
    pngs = [os.path.join(ROOT, "icons", "mk_ssh-%d.png" % n) for n in (16, 32, 48, 64, 128, 256)]
    subprocess.check_call(["convert"] + pngs + [os.path.join(ROOT, "gui", "mk_ssh.ico")])

if __name__ == "__main__":
    main()
