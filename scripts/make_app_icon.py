"""Draws the Offload app icon (light, dark, tinted) at 1024x1024.

A cloud with a play button cut out and an upload badge (variant "c", the default).
Variants "a" and "b" are earlier explorations kept for reference.

Usage: python3 scripts/make_app_icon.py StorageManager/Resources/Assets.xcassets/AppIcon.appiconset [variant]
Needs Pillow (pip3 install pillow)."""
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops

OUT = sys.argv[1]
VARIANT = sys.argv[2] if len(sys.argv) > 2 else "c"
S = 4096  # supersampled canvas
F = S / 1024


def gradient(top, bottom):
    """Diagonal gradient from top-left to bottom-right."""
    small = Image.new("RGB", (256, 256))
    px = small.load()
    for y in range(256):
        for x in range(256):
            t = (x * 0.35 + y * 0.65) / 255
            px[x, y] = tuple(round(a + (b - a) * t) for a, b in zip(top, bottom))
    return small.resize((S, S), Image.BICUBIC)


class Pen:
    """Draws on an L mask in 1024-space, scaled by `s` around the shape origin and moved to (ox, oy)."""

    def __init__(self, s=1.0, ox=0.0, oy=0.0):
        self.m = Image.new("L", (S, S), 0)
        self.d = ImageDraw.Draw(self.m)
        self.s, self.ox, self.oy = s, ox, oy

    def p(self, x, y):
        return ((self.ox + x * self.s) * F, (self.oy + y * self.s) * F)

    def circle(self, cx, cy, r, fill=255):
        x, y = self.p(cx, cy)
        r *= self.s * F
        self.d.ellipse([x - r, y - r, x + r, y + r], fill=fill)

    def rect(self, x0, y0, x1, y1, radius=0, fill=255):
        a, b = self.p(x0, y0), self.p(x1, y1)
        self.d.rounded_rectangle([a, b], radius=radius * self.s * F, fill=fill)

    def seg(self, a, b, w, fill=255):
        self.d.line([self.p(*a), self.p(*b)], fill=fill, width=int(w * self.s * F))
        self.circle(*a, w / 2, fill)
        self.circle(*b, w / 2, fill)

    def poly(self, pts, fill=255):
        self.d.polygon([self.p(*q) for q in pts], fill=fill)


# Shapes are authored around (0, 0) so they can be placed and scaled freely.

def cloud(pen):
    # spans x -303..304, y -245..183
    pen.circle(-163, 43, 140)
    pen.circle(22, -32, 215)
    pen.circle(179, 58, 125)
    pen.rect(-163, -12, 179, 183)


def arrow(pen, w=84):
    tip = (2, -122)
    pen.seg(tip, (2, 123), w)
    pen.seg(tip, (-130, 13), w)
    pen.seg(tip, (134, 13), w)


def video_tile(pen):
    # spans x -190..190, y -130..130
    pen.rect(-190, -130, 190, 130, radius=62)


def play(pen, r=20):
    """Rounded play triangle: a shrunk triangle grown by a disk of radius r (stroked edges)."""
    pts = [(-40, -66), (-40, 66), (72, 0)]
    pen.poly(pts)
    for i in range(3):
        pen.seg(pts[i], pts[(i + 1) % 3], 2 * r)


def masks():
    if VARIANT == "a":
        # cloud up top with arrow cut out, video tile below, separated by a gap
        c = Pen(0.85, 512, 400); cloud(c)
        a = Pen(0.85, 512, 400); arrow(a)
        t = Pen(1.0, 512, 690); video_tile(t)
        gap = Pen(1.0, 512, 690); gap.rect(-190 - 26, -130 - 26, 190 + 26, 130 + 26, radius=62 + 26)
        pl = Pen(1.0, 512, 690); play(pl)
        shape = ImageChops.subtract(c.m, gap.m)
        shape = ImageChops.add(shape, t.m)
        holes = ImageChops.add(ImageChops.multiply(a.m, c.m), pl.m)
        return shape, holes
    if VARIANT == "c":
        # cloud with a play button cut out, plus an upload badge on its bottom-right
        c = Pen(0.95, 472, 505); cloud(c)
        pl = Pen(1.42, 478, 521); play(pl)
        bx, by, br = 752, 682, 118
        badge = Pen(); badge.circle(bx, by, br)
        gap = Pen(); gap.circle(bx, by, br + 24)
        up = Pen(0.40, bx - 1, by + 4); arrow(up)
        shape = ImageChops.add(ImageChops.subtract(c.m, gap.m), badge.m)
        holes = ImageChops.add(ImageChops.multiply(pl.m, c.m), up.m)
        return shape, holes
    # variant b: one cloud with a play button cut out
    c = Pen(1.0, 512, 528); cloud(c)
    pl = Pen(1.5, 518, 545); play(pl)
    return c.m, ImageChops.multiply(pl.m, c.m)


def compose(bg, fill, hole_fill, shadow_alpha):
    img = bg.convert("RGBA")
    shape, holes = masks()
    if shadow_alpha:
        sh = shape.filter(ImageFilter.GaussianBlur(40 * F)).point(lambda v: v * shadow_alpha // 255)
        shadow = Image.new("RGBA", (S, S), (0, 20, 60, 0))
        shadow.putalpha(sh)
        img.alpha_composite(shadow, (0, int(22 * F)))
    img.paste(fill, (0, 0), shape)
    img.paste(hole_fill, (0, 0), ImageChops.multiply(holes, shape))
    return img.convert("RGB").resize((1024, 1024), Image.LANCZOS)


light_bg = gradient((40, 120, 255), (20, 200, 190))
compose(light_bg, (255, 255, 255), light_bg, 70).save(f"{OUT}/AppIcon.png")

dark_bg = gradient((18, 24, 38), (6, 10, 18))
accent = gradient((80, 150, 255), (40, 215, 200))
compose(dark_bg, accent, dark_bg, 0).save(f"{OUT}/AppIcon-Dark.png")

black = Image.new("RGB", (S, S), (0, 0, 0))
compose(black, (255, 255, 255), black, 0).convert("L").save(f"{OUT}/AppIcon-Tinted.png")
