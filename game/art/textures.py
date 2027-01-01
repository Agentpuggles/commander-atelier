#!/usr/bin/env python3
"""Draws every picture the room and the table use. Usage: textures.py <folder>. All made here, nothing borrowed."""
import sys, pathlib
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
out = pathlib.Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
rng = np.random.default_rng(5)

def noise(w, h, cells_x, cells_y, seed=None):
    """Soft noise that repeats at its edges, 0 to 1."""
    r = np.random.default_rng(seed) if seed is not None else rng
    g = r.random((cells_y, cells_x))
    x, y = np.arange(w) * cells_x / w, np.arange(h) * cells_y / h
    xi, yi = x.astype(int), y.astype(int)
    fx, fy = x - xi, y - yi
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a, b = g[yi % cells_y][:, xi % cells_x], g[yi % cells_y][:, (xi + 1) % cells_x]
    c, d = g[(yi + 1) % cells_y][:, xi % cells_x], g[(yi + 1) % cells_y][:, (xi + 1) % cells_x]
    fy = fy[:, None]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy

def layers(w, h, cx, cy, n=5, seed=0):
    return sum(noise(w, h, cx << i, cy << i, seed + i) / 2 ** i for i in range(n)) / sum(1 / 2 ** i for i in range(n))

def save(name, rgb, height=None, strength=2.0):
    Image.fromarray(np.clip(rgb * 255, 0, 255).astype("uint8")).save(out / f"{name}.png")
    if height is not None:
        dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
        dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength
        n = np.dstack([-dx, dy, np.ones_like(dx)])
        n /= np.linalg.norm(n, axis=2, keepdims=True)
        Image.fromarray(((n * .5 + .5) * 255).astype("uint8")).save(out / f"{name}_n.png")

def tint(v, dark, light):
    return np.array(dark) + (np.array(light) - np.array(dark)) * v[..., None]

S = 1024
# Wood: long streaks along x. Planks: the same in boards.
grain = layers(S, S, 2, 32, 5, 10)
rings = .5 + .5 * np.sin((layers(S, S, 1, 5, 3, 40) * 9 + np.linspace(0, 1, S)[:, None] * 4) * 2 * np.pi)
wood = .65 * grain + .35 * rings
save("wood", tint(wood, (.13, .055, .025), (.40, .20, .095)), wood, 3)
planks, h = np.zeros((S, S)), np.ones((S, S))
for i in range(8):
    a, b = i * 128, (i + 1) * 128
    planks[a:b] = np.roll(wood, 211 * i, 1)[a:b] * (.75 + .5 * rng.random())
    cut = int(rng.random() * S)
    h[a:a + 4] = 0; h[a:b, cut:cut + 4] = 0
save("planks", tint(np.clip(planks, 0, 1), (.10, .05, .028), (.36, .20, .11)) * (.35 + .65 * h[..., None]), planks * .4 + h, 3)
# Stone blocks.
h, tone = np.zeros((S, S)), np.zeros((S, S))
for r in range(8):
    x = -int(rng.random() * 120)
    first = x
    while x < S + first:
        w = min(int(rng.integers(130, 260)), S + first - x)
        if S + first - x - w < 90: w = S + first - x
        cols = np.arange(x + 5, x + w - 5) % S
        h[np.ix_(np.arange(r * 128 + 5, (r + 1) * 128 - 5), cols)] = 1
        tone[np.ix_(np.arange(r * 128, (r + 1) * 128), np.arange(x, x + w) % S)] = rng.random()
        x += w
h = np.asarray(Image.fromarray((h * 255).astype("uint8")).filter(ImageFilter.GaussianBlur(4))) / 255
rough = layers(S, S, 8, 8, 6, 70)
stone = np.clip(.25 + .5 * rough + .35 * (tone - .5), 0, 1)
save("stone", tint(stone, (.10, .095, .10), (.40, .37, .35)) * (.35 + .65 * h[..., None]), h * .8 + rough * .7, 5)
# Rug: a calm dark field with a pattern tone on tone, and gold only along its border, well away from the table.
yy, xx = np.mgrid[0:S, 0:S] / S - .5
edge = np.maximum(abs(xx), abs(yy))
rug = tint(layers(S, S, 64, 64, 2, 90), (.085, .020, .030), (.135, .032, .044))
u, v = xx * 22, yy * 15 # the rug is 92 x 62, so these cells are square on the floor
cell = np.hypot(u - np.round(u), v - np.round(v)); turn = np.arctan2(v - np.round(v), u - np.round(u))
rug *= (1 + .30 * (abs(cell - .34 - .06 * np.cos(4 * turn)) < .022) + .22 * (abs(cell - .13 - .03 * np.cos(4 * turn + np.pi)) < .018))[..., None]
for a, b, c in ((.476, .482, (.46, .32, .14)), (.424, .428, (.40, .28, .12)), (.488, .5, (.05, .012, .018))):
    rug[(edge > a) & (edge < b)] = c
petal = (np.sin(xx * 2 * np.pi * 28) * np.sin(yy * 2 * np.pi * 19) > .62) & (edge > .432) & (edge < .470)
rug[petal] = (.40, .28, .12)
save("rug", rug * (.85 + .3 * layers(S, S, 128, 128, 2, 95)[..., None]))

# ---- The cloth of the table: one calm felt that repeats, 7 table units wide. The colours of the players come at run time ----
fibre = np.asarray(Image.fromarray((rng.random((S, S)) * 255).astype("uint8")).filter(ImageFilter.GaussianBlur(1.1))).astype(float)
fibre = np.clip((fibre - fibre.mean()) / (fibre.std() * 5) + .5, 0, 1)
hair = np.zeros((S, S)); hi = Image.new("L", (S, S), 0); d = ImageDraw.Draw(hi)
for _ in range(9000):
    x, y, a, l = rng.random() * S, rng.random() * S, rng.random() * np.pi, rng.uniform(5, 17)
    d.line([x, y, x + l * np.cos(a), y + l * np.sin(a)], fill=int(rng.uniform(60, 200)))
hair = np.asarray(hi.filter(ImageFilter.GaussianBlur(.7))) / 255
cloud = layers(S, S, 3, 3, 4, 120)
v = np.clip(.42 * cloud + .38 * fibre + .35 * hair, 0, 1)
save("cloth", tint(v, (.105, .150, .158), (.205, .265, .272)), fibre * .5 + hair * .8, 1.2)
save("felt", tint(cloud, (.14, .20, .21), (.16, .23, .24)))

# ---- The night outside the window, and a picture over the fireplace ----
def hills(w, h, base, rough, seed): # the height of a ridge along x
    return base * h + (layers(w, 2, 3, 2, 6, seed)[0] - .5) * rough * h
w, h = 1024, 1024
yy, xx = np.mgrid[0:h, 0:w]
sky = tint(np.clip(yy / h * 1.2, 0, 1), (.018, .03, .10), (.10, .17, .34))
sky += (layers(w, h, 3, 6, 5, 300) ** 3)[..., None] * np.array((.16, .19, .28))
stars = (rng.random((h, w)) > .9991) * rng.random((h, w)); sky += np.asarray(Image.fromarray((stars * 255).astype("uint8")).filter(ImageFilter.GaussianBlur(.8)))[..., None] / 255 * 3
r = np.hypot(xx - 690, yy - 270); moon = np.clip((66 - r) / 2, 0, 1)
sky = sky * (1 - moon[..., None]) + moon[..., None] * np.array((.95, .93, .82)) * (.82 + .25 * layers(w, h, 24, 24, 3, 310))[..., None] + (np.exp(-r / 130) * .30)[..., None] * np.array((.6, .7, 1))
for base, rough, c, seed in ((.72, .30, (.055, .085, .17), 320), (.82, .22, (.03, .05, .10), 330)): sky[yy > hills(w, h, base, rough, seed)] = c
trees = hills(w, h, .93, .06, 340) - 60 * np.abs(((np.arange(w) * 17 / w) % 1) * 2 - 1) ** .8 * (.5 + noise(w, 1, 17, 1, 350)[0]); sky[yy > trees] = (.008, .014, .03)
save("night", sky)
w, h = 1200, 840
yy, xx = np.mgrid[0:h, 0:w]; t = yy / h
art = tint(np.clip(t * 1.5, 0, 1), (.20, .22, .38), (.98, .62, .30))
sun = np.hypot(xx - 420, yy - 400); art += (np.exp(-sun / 160) * .55)[..., None] * np.array((1, .75, .4)); art[sun < 46] = (1, .93, .72)
art += ((layers(w, h, 4, 14, 5, 400) ** 2 - .2) * .5)[..., None] * np.array((1, .6, .5))
for base, rough, c, seed in ((.60, .34, (.44, .33, .42), 410), (.70, .28, (.27, .24, .33), 420), (.80, .16, (.13, .17, .19), 430)):
    m = yy > hills(w, h, base, rough, seed); art[m] = (np.array(c) * (1.15 - .5 * (t - base)[..., None]))[m]
lake = yy > h * .86; art[lake] = (art[::-1][lake] * .55 + np.array((.2, .13, .12)) * .4) * (.8 + .4 * noise(w, h, 6, 160, 440))[lake][:, None]
for x0, tall in ((930, 330), (1010, 250), (870, 210), (90, 260), (165, 190)): # dark firs in front
    for i in range(tall):
        half = (i % 34) / 34 * 16 + i * .19; y = h - 60 - tall + i
        art[y, max(0, int(x0 - half)):int(x0 + half)] = (.045, .07, .06)
brush = layers(w, h, 90, 30, 3, 450)
save("painting", np.clip(art, 0, 1) * (.72 + .4 * brush)[..., None], brush, 2)

# ---- The back of our cards: a gold compass on night blue ----
w, h = 744, 1039
v = layers(w, h, 6, 8, 5, 200)
back = Image.fromarray((np.clip(tint(v, (.03, .035, .10), (.12, .10, .27)), 0, 1) * 255).astype("uint8"))
d = ImageDraw.Draw(back); G, g = (206, 162, 84), (122, 96, 62)
d.rounded_rectangle([0, 0, w - 1, h - 1], 36, outline=(12, 10, 18), width=30)
d.rounded_rectangle([44, 44, w - 45, h - 45], 26, outline=G, width=6); d.rounded_rectangle([60, 60, w - 61, h - 61], 20, outline=g, width=2)
cx, cy = w / 2, h / 2
for r, c, k in ((250, G, 5), (236, g, 2), (120, G, 4), (300, g, 2)): d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=c, width=k)
for n, a0, r, c in ((8, np.pi / 8, 190, g), (4, np.pi / 4, 215, (160, 124, 70)), (4, 0, 292, G)):
    for i in range(n):
        a = a0 + i * 2 * np.pi / n
        tip, l, rr = (cx + r * np.cos(a), cy + r * np.sin(a)), (cx + 40 * np.cos(a + .6), cy + 40 * np.sin(a + .6)), (cx + 40 * np.cos(a - .6), cy + 40 * np.sin(a - .6))
        d.polygon([tip, l, (cx, cy)], fill=c); d.polygon([tip, rr, (cx, cy)], fill=tuple(int(x * .62) for x in c))
d.ellipse([cx - 22, cy - 22, cx + 22, cy + 22], fill=(20, 18, 40), outline=G, width=5)
for x, y in ((130, 150), (w - 130, 150), (130, h - 150), (w - 130, h - 150)): d.regular_polygon((x, y, 34), 4, 45, outline=G); d.regular_polygon((x, y, 20), 4, 45, fill=G)
back.save(out / "back.png")
# The same as a mask for the sleeves, which take the colour of their owner: red = shade of the cloth, green = gold, blue = light on it.
flat = np.asarray(back).astype(float) / 255
gold = np.clip((flat[..., 0] - flat[..., 2]) * 4 - .15, 0, 1)
gold = np.asarray(Image.fromarray((gold * 255).astype("uint8")).filter(ImageFilter.GaussianBlur(.8))) / 255
yy, xx = np.mgrid[0:h, 0:w]
lattice = (np.abs(((xx + yy) / 46) % 1 - .5) < .035) | (np.abs(((xx - yy) / 46) % 1 - .5) < .035)
shade = np.clip(.42 + .35 * v + .14 * lattice - .35 * np.hypot(xx / w - .5, yy / h - .5) ** 2, 0, 1)
rim = np.minimum(np.minimum(xx, w - 1 - xx), np.minimum(yy, h - 1 - yy)) < 22; shade[rim] *= .55
save("sleeve", np.dstack([shade, gold, np.clip(flat.max(2) * 1.15, 0, 1)]))
print("drawn", *sorted(p.name for p in out.glob("*.png")))
