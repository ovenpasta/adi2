#  Copyright (C) 2026 Aldo Nicolas Bruno
#  SPDX-License-Identifier: Apache-2.0
#
#  The pictures of image_decoder_test, made with Pillow: make.py DIR
import sys
from PIL import Image
out = sys.argv[1]
def base(w=7, h=5):
    im = Image.new("RGBA", (w, h))
    for y in range(h):
        for x in range(w):
            im.putpixel((x, y), (x * 36, y * 60, (x + y) * 20, 255 if (x + y) % 3 else 96))
    return im
b = base()
b.save(f"{out}/rgba.png")
b.save(f"{out}/rgba_lossless.webp", lossless=True)
b.convert("RGB").save(f"{out}/rgb.bmp")
blocks = Image.new("RGB", (32, 16), (200, 30, 40)); blocks.paste((20, 60, 220), (16, 0, 32, 16))
blocks.save(f"{out}/blocks.jpg", quality=95)
blocks.save(f"{out}/blocks_lossy.webp", quality=95)
open(f"{out}/cut.jpg", "wb").write(open(f"{out}/blocks.jpg", "rb").read()[:-2])  # its end marker
open(f"{out}/headers.jpg", "wb").write((lambda d: d[:d.index(b"\xff\xda")])(open(f"{out}/blocks.jpg", "rb").read()))
b.convert("P", palette=Image.ADAPTIVE).save(f"{out}/palette.gif")
# animations: red, then a green 2x2 patch at (1,1), then a blue patch at (3,2)
def frames():
    f0 = Image.new("RGBA", (6, 4), (255, 0, 0, 255))
    f1 = Image.new("RGBA", (6, 4), (0, 0, 0, 0)); f1.paste((0, 255, 0, 255), (1, 1, 3, 3))
    f2 = Image.new("RGBA", (6, 4), (0, 0, 0, 0)); f2.paste((0, 0, 255, 255), (3, 2, 5, 4))
    return [f0, f1, f2]
fs = frames()
for disposal in (0, 1, 2):
    fs[0].save(f"{out}/anim_d{disposal}.png", save_all=True, append_images=fs[1:], duration=[30, 40, 50], disposal=disposal, blend=1, default_image=False)
fs[0].convert("P").save(f"{out}/anim_d0.gif", save_all=True, append_images=fs[1:], duration=[30, 40, 50], disposal=0, transparency=None, optimize=False)
fs[0].save(f"{out}/anim.webp", save_all=True, append_images=fs[1:], duration=[30, 40, 50], lossless=True)
# by hand, for what Pillow does not write: red, a green patch to be cleared, then a frame of no height to be cleared
def gif(name, w, h, frames):
    def lzw(px):
        bits = "".join(f"{c:03b}"[::-1] for p in px for c in (4, p)) + "101"
        bits += "0" * (-len(bits) % 8); d = bytes(int(bits[i:i + 8][::-1], 2) for i in range(0, len(bits), 8))
        return b"\x02" + b"".join(bytes([len(d[i:i + 255])]) + d[i:i + 255] for i in range(0, len(d), 255)) + b"\0"
    u = lambda v: v.to_bytes(2, "little")
    o = b"GIF89a" + u(w) + u(h) + b"\x91\0\0" + bytes([255, 0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0])
    for x, y, fw, fh, colour, disposal, hundredths in frames:
        o += b"\x21\xf9\x04" + bytes([disposal << 2]) + u(hundredths) + b"\0\0" + b"\x2c" + u(x) + u(y) + u(fw) + u(fh) + b"\0" + lzw([colour] * (fw * fh))
    open(f"{out}/{name}", "wb").write(o + b"\x3b")
gif("anim_empty.gif", 6, 4, [(0, 0, 6, 4, 0, 1, 3), (1, 1, 2, 2, 1, 2, 4), (0, 0, 6, 0, 0, 2, 5)])
