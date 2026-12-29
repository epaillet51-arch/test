"""Synthesizes the ground textures in ../textures. Needs Python 3, numpy and Pillow.

All of them tile seamlessly. Run:  python3 tools/make_textures.py
"""
import pathlib

import numpy as np
from PIL import Image, ImageDraw

N = 512
OUT = pathlib.Path(__file__).resolve().parent.parent / "textures"
rng = np.random.default_rng(11)
fx = np.fft.fftfreq(N)[None, :] * N
fy = np.fft.fftfreq(N)[:, None] * N


def noise(low, high, falloff=1.0, stretch=(1.0, 1.0)):
    """Periodic noise with details between N/high and N/low pixels, 0..1."""
    f = np.hypot(fx * stretch[0], fy * stretch[1])
    amp = np.where((f >= low) & (f <= high), 1 / np.maximum(f, 1) ** falloff, 0)
    x = np.fft.ifft2(np.fft.fft2(rng.standard_normal((N, N))) * amp).real
    x = (x - x.mean()) / x.std()
    return np.clip(0.5 + x * 0.2, 0, 1)


def slopes(h, strength):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    return dx, dy


def shade(h, strength):
    """Soft light from one corner, so relief shows without a normal map."""
    dx, dy = slopes(h, strength)
    return np.clip(1 - (dx + dy) * 0.5, 0.6, 1.4)


def mix(a, b, t):
    t = t[..., None]
    return np.array(a) * (1 - t) + np.array(b) * t


def save(name, rgb):
    Image.fromarray((np.clip(rgb, 0, 1) * 255).astype(np.uint8)).save(OUT / f"{name}.png", optimize=True)


def sand():
    grain = noise(60, 256, 0.2)
    # Wind ripples, bent so that they don't run in parallel.
    bend = ((noise(1, 5, 1) - 0.5) * 90).astype(int)
    rows, cols = np.mgrid[0:N, 0:N]
    ripple = noise(6, 40, 0.8, (0.35, 1.6))[(rows + bend) % N, (cols + bend.T) % N]
    rgb = mix((0.80, 0.68, 0.47), (0.94, 0.84, 0.63), grain * 0.5 + ripple * 0.5)
    specks = noise(90, 256, 0) > 0.93
    rgb[specks] *= 0.72
    save("sand", rgb * shade(ripple, 1)[..., None])


def grass():
    blades = noise(40, 256, 0.5, (1.0, 0.45))
    clumps = noise(5, 30, 0.9)
    rgb = mix((0.17, 0.27, 0.09), (0.46, 0.55, 0.22), blades * 0.65 + clumps * 0.35)
    dry = np.clip((noise(3, 12, 1) - 0.55) * 3, 0, 1) * blades
    rgb = rgb * (1 - dry[..., None] * 0.6) + np.array((0.62, 0.58, 0.32)) * dry[..., None] * 0.6
    save("grass", rgb * shade(blades, 1.6)[..., None])


def dirt():
    lumps = noise(12, 200, 0.7)
    rgb = mix((0.27, 0.20, 0.13), (0.50, 0.39, 0.27), lumps)
    stones = np.clip((noise(25, 60, 0.3) - 0.68) * 9, 0, 1)
    rgb = rgb * (1 - stones[..., None]) + np.array((0.55, 0.51, 0.45)) * stones[..., None]
    save("dirt", rgb * shade(lumps, 4)[..., None])


def rock():
    # Broken blocks: flat faces at different depths, with dark cracks between.
    count = 70
    seeds = rng.random((count, 2)) * N
    depth = rng.random(count)
    tilt = rng.normal(0, 0.006, (count, 2))
    rows, cols = np.mgrid[0:N, 0:N].astype(float)
    rows += (noise(3, 24, 1) - 0.5) * 70
    cols += (noise(3, 24, 1) - 0.5) * 70
    near = np.full((N, N), 1e9)
    second = near.copy()
    face = np.zeros((N, N))
    for k in range(count):
        dy = (rows - seeds[k, 0] + N / 2) % N - N / 2
        dx = (cols - seeds[k, 1] + N / 2) % N - N / 2
        d = np.hypot(dx * 0.75, dy * 1.4)
        closer = d < near
        second = np.where(closer, near, np.minimum(second, d))
        face = np.where(closer, depth[k] + dx * tilt[k, 0] + dy * tilt[k, 1], face)
        near = np.minimum(near, d)
    crack = 1 - np.clip((second - near) / 7, 0, 1)
    grain = noise(12, 220, 0.9)
    height = face * 0.45 + grain * 0.4 - crack * 0.35 + 0.1
    rgb = mix((0.36, 0.33, 0.29), (0.66, 0.61, 0.53), np.clip(height, 0, 1))
    rgb = rgb * (1 - crack[..., None] * 0.4)
    save("rock", rgb * shade(height, 2)[..., None])
    dx, dy = slopes(height, 6)
    length = np.sqrt(dx ** 2 + dy ** 2 + 1)
    save("rock_normal", np.stack([-dx / length, dy / length, 1 / length], -1) * 0.5 + 0.5)


def variation():
    # Red: large patches. Green: medium. Blue: fine. Breaks up repetition.
    save("variation", np.stack([noise(1, 6, 1), noise(5, 24, 0.8), noise(24, 120, 0.6)], -1))


def foliage():
    """Atlas with alpha: palm frond, leaves / grass tuft, bark. Drawn at double size."""
    c = 1024
    atlas = Image.new("RGBA", (c * 2, c * 2), (60, 90, 35, 0))

    def leaf(draw, x, y, angle, length, width, color):
        ahead = np.array((np.cos(angle), np.sin(angle)))
        aside = np.array((-ahead[1], ahead[0]))
        outline = [(0, 0), (0.25, 0.8), (0.5, 1), (0.8, 0.55), (1, 0), (0.8, -0.55), (0.5, -1), (0.25, -0.8)]
        points = [np.array((x, y)) + ahead * a * length + aside * b * width / 2 for a, b in outline]
        draw.polygon([tuple(q) for q in points], fill=tuple(int(v) for v in color) + (255,))
        dark = tuple(int(v * 0.8) for v in color) + (255,)
        draw.line([(x, y), tuple(points[4])], fill=dark, width=max(int(width / 12), 1))

    # The frond grows from left to right.
    cell = Image.new("RGBA", (c, c), (60, 90, 35, 0))
    draw = ImageDraw.Draw(cell)
    for i in range(46):
        along = i / 45
        length = 440 * np.sin(np.pi * (0.12 + 0.83 * along)) ** 0.7
        for side in (-1, 1):
            angle = side * (1.25 - 0.85 * along + rng.normal(0, 0.05))
            green = np.array((84, 118, 42)) * rng.uniform(0.75, 1.25)
            leaf(draw, 40 + along * 880, c / 2, angle, length * rng.uniform(0.88, 1), 30, green)
    draw.line([(10, c / 2), (930, c / 2)], fill=(140, 142, 72, 255), width=13)
    atlas.paste(cell, (0, 0))

    # Leaves: dark ones at the back, light ones on top.
    cell = Image.new("RGBA", (c, c), (60, 90, 35, 0))
    draw = ImageDraw.Draw(cell)
    for i in range(520):
        front = i / 520
        out = np.sqrt(rng.random()) * 400
        angle = rng.random() * 2 * np.pi
        x, y = c / 2 + np.cos(angle) * out, c / 2 + np.sin(angle) * out
        green = np.array((44, 70, 24)) * (1 - front) + np.array((112, 146, 56)) * front
        leaf(draw, x, y, angle + rng.normal(0, 0.9), rng.uniform(65, 105), rng.uniform(32, 48), green * rng.uniform(0.85, 1.15))
    atlas.paste(cell, (c, 0))

    # Grass, in greys: the shader gives it the colour of the ground below.
    cell = Image.new("RGBA", (c, c), (110, 110, 110, 0))
    draw = ImageDraw.Draw(cell)
    for i in range(64):
        x = rng.uniform(110, c - 110)
        lean = rng.normal(0, 130) + (x - c / 2) * 0.2
        tall = rng.uniform(0.4, 0.93) * c
        width = rng.uniform(15, 26)
        light = rng.uniform(0.8, 1.15)
        for k in range(14):
            a, b = k / 14, (k + 1) / 14
            xa, xb = x + lean * a * a, x + lean * b * b
            wa, wb = width * (1 - a) / 2, width * (1 - b) / 2
            grey = int(min((75 + 120 * a) * light, 255))
            draw.polygon([(xa - wa, c - a * tall), (xa + wa, c - a * tall), (xb + wb, c - b * tall), (xb - wb, c - b * tall)], fill=(grey, grey, grey, 255))
    atlas.paste(cell, (0, c))

    bark = mix((0.30, 0.23, 0.17), (0.56, 0.47, 0.37), noise(5, 120, 0.7, (0.35, 1.3)))
    bark = Image.fromarray((np.clip(bark, 0, 1) * 255).astype(np.uint8)).resize((c, c)).convert("RGBA")
    atlas.paste(bark, (c, c))
    atlas.resize((1024, 1024), Image.LANCZOS).save(OUT / "foliage.png", optimize=True)


def waves():
    """Slopes of the water surface: red along x, green along y, 0.5 is flat."""
    h = noise(3, 60, 1.7)
    # Sharper crests than troughs.
    h = 1 - np.abs(h * 2 - 1) ** 1.3 * 0.7 + h * 0.4
    dx, dy = slopes(h, 1)
    top = 3.2 * np.std(np.stack([dx, dy]))
    save("waves", np.stack([0.5 - dx / top / 2, 0.5 - dy / top / 2, np.full_like(h, 0.5)], -1))


def clouds():
    # Red: the clouds. Green: their frayed edges.
    save("clouds", np.stack([noise(2, 50, 1.9), 1 - np.abs(noise(4, 120, 1.0) * 2 - 1), np.zeros((N, N))], -1))


def tracks():
    """Two rows of tyre lugs, dark = no mark. Repeats along the trail."""
    rows, cols = np.mgrid[0:256, 0:256] / 256
    mark = np.zeros((256, 256))
    for middle in (0.1, 0.9):
        across = (cols - middle) / 0.085
        lugs = (np.sin((rows * 4 + np.abs(across) * 0.35) * 2 * np.pi) > -0.15) * 0.5 + 0.5
        mark = np.maximum(mark, lugs * np.clip((1 - np.abs(across)) * 5, 0, 1))
    save("tracks", np.repeat(mark[..., None], 3, -1))


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    for make in (sand, grass, dirt, rock, variation, foliage, waves, clouds, tracks):
        make()
