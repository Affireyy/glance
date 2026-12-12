#!/usr/bin/env python3
"""Generates Resources/AppIcon.icns (and a preview PNG). Requires Pillow."""
import io, struct, sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 2048          # supersampled canvas; final master is 1024
K = S / 1024

def rr_mask(box, radius):
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).rounded_rectangle([v * K for v in box], radius=radius * K, fill=255)
    return m

def vgrad(top, bottom):
    g = Image.new("RGB", (1, S))
    for y in range(S):
        t = y / (S - 1)
        g.putpixel((0, y), tuple(round(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return g.resize((S, S))

canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
body_box = (100, 100, 924, 924)
body = rr_mask(body_box, 186)

# soft drop shadow
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
shadow.putalpha(body.point(lambda v: int(v * 0.42)))
shadow = shadow.transform(shadow.size, Image.AFFINE, (1, 0, 0, 0, 1, -14 * K))
shadow = shadow.filter(ImageFilter.GaussianBlur(22 * K))
canvas = Image.alpha_composite(canvas, shadow)

# body gradient
base = vgrad((62, 68, 78), (20, 23, 28)).convert("RGBA")
base.putalpha(body)
canvas = Image.alpha_composite(canvas, base)

# gentle top sheen
sheen = Image.new("RGBA", (S, S), (255, 255, 255, 0))
a = Image.new("L", (1, S))
for y in range(S):
    t = y / (S * 0.5)
    a.putpixel((0, y), max(0, int(34 * (1 - t))) if t < 1 else 0)
sheen.putalpha(ImageChops.multiply(a.resize((S, S)), body))
canvas = Image.alpha_composite(canvas, sheen)

# hairline inner border
border = Image.new("RGBA", (S, S), (255, 255, 255, 0))
inner = rr_mask((103, 103, 921, 921), 183)
ring = ImageChops.subtract(body, inner)
border.putalpha(ring.point(lambda v: int(v * 0.14)))
canvas = Image.alpha_composite(canvas, border)

d = ImageDraw.Draw(canvas)
def line(p0, p1, w, fill):
    d.line([(p0[0]*K, p0[1]*K), (p1[0]*K, p1[1]*K)], fill=fill, width=int(w*K))
    for p in (p0, p1):
        r = w * K / 2
        d.ellipse([p[0]*K - r, p[1]*K - r, p[0]*K + r, p[1]*K + r], fill=fill)

# viewfinder corners
ink = (243, 241, 235, 255)
L, T, R, B, arm, w = 262, 262, 762, 762, 118, 44
for (cx, cy, dx, dy) in [(L, T, 1, 1), (R, T, -1, 1), (L, B, 1, -1), (R, B, -1, -1)]:
    line((cx, cy + dy * arm), (cx, cy), w, ink)
    line((cx, cy), (cx + dx * arm, cy), w, ink)

# "text" lines, one picked out in amber
soft = (243, 241, 235, 120)
amber = (242, 168, 66, 255)
bars = [(372, 430, 652, soft), (372, 504, 576, amber), (372, 578, 622, soft)]
for (x0, y, x1, col) in bars:
    line((x0, y), (x1, y), 34, col)

img = canvas.resize((1024, 1024), Image.LANCZOS)
img.save("Resources/AppIcon-preview.png")

def png(size):
    b = io.BytesIO(); img.resize((size, size), Image.LANCZOS).save(b, "PNG"); return b.getvalue()

chunks = [(b"icp4", 16), (b"icp5", 32), (b"icp6", 64), (b"ic07", 128), (b"ic08", 256),
          (b"ic09", 512), (b"ic10", 1024), (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512)]
body_bytes = b"".join(t + struct.pack(">I", 8 + len(p)) + p for t, s in chunks for p in [png(s)])
open("Resources/AppIcon.icns", "wb").write(b"icns" + struct.pack(">I", 8 + len(body_bytes)) + body_bytes)
print("wrote Resources/AppIcon.icns")
