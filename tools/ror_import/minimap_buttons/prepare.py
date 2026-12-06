"""Bake the five button states from three transparent illustrations at HUD resolution."""

from math import ceil, hypot
from pathlib import Path

from PIL import Image, ImageEnhance, ImageOps


HERE = Path(__file__).resolve().parent
OUT = HERE.parents[2] / "prototype/assets/ui/hud/minimap-buttons.png"
ICONS = ("heroes", "idle", "scores")
STATES = ("normal", "hover", "pressed", "hover_pressed", "disabled")
SIZE = 32
SCALE = 4


def blend(shade, light, t):
    return tuple(round(a + (b - a) * t) for a, b in zip(shade, light))


def setting(state):
    """An outer bronze lip and inset bevel around the black icon face."""
    side = SIZE * SCALE
    image = Image.new("RGBA", (side, side))
    pixels = image.load()
    down = state in ("pressed", "hover_pressed")
    hover = state in ("hover", "hover_pressed")
    for y in range(side):
        for x in range(side):
            dx, dy = (x + 0.5) / SCALE - SIZE / 2, (y + 0.5) / SCALE - SIZE / 2
            radius = hypot(dx, dy)
            if radius > 15.7:
                continue
            if radius <= 11.95:
                pixels[x, y] = (0, 0, 0, 255)
                continue
            light = 0.5 - (0.59 * dx + 0.8 * dy) / (2 * max(radius, 0.01))
            if radius > 15.03:
                rgb = (28, 23, 17)
            elif radius > 13.55:
                rgb = blend((60, 49, 38), (197, 181, 146), light)
            elif radius > 12.8:
                rgb = (194, 170, 120) if down else (54, 47, 37)
            else:
                rgb = blend((42, 38, 32), (142, 127, 99), 1 - light)
            if hover:
                rgb = blend(rgb, (255, 237, 196), 0.14)
            pixels[x, y] = (*rgb, 255)
    return image


def illustration(name):
    with Image.open(HERE / "masters" / (name + ".png")) as master:
        art = master.convert("RGBA")
    alpha = art.getchannel("A")
    if alpha.getextrema() != (0, 255):
        raise ValueError(f"{name} needs a transparent background")
    art = art.crop(alpha.point(lambda a: 255 if a >= 18 else 0).getbbox())
    # Fit the visible contour to the circular face, even for diagonal subjects.
    art.thumbnail((SIZE * SCALE, SIZE * SCALE), Image.Resampling.LANCZOS)
    cx, cy = art.width / 2, art.height / 2
    alpha = art.getchannel("A")
    radius = max(hypot(x + 0.5 - cx, y + 0.5 - cy)
                 for y in range(art.height) for x in range(art.width) if alpha.getpixel((x, y)) > 100)
    ratio = 11.65 * SCALE / radius
    return art.resize((ceil(art.width * ratio), ceil(art.height * ratio)), Image.Resampling.LANCZOS)


def main():
    atlas = Image.new("RGBA", (SIZE * len(ICONS), SIZE * len(STATES)))
    emblems = [illustration(name) for name in ICONS]
    for row, state in enumerate(STATES):
        base = setting(state)
        shift = 2 if state in ("pressed", "hover_pressed") else 0
        for col, emblem in enumerate(emblems):
            frame = base.copy()
            origin = ((frame.width - emblem.width) // 2 + shift, (frame.height - emblem.height) // 2 + shift)
            frame.alpha_composite(emblem, origin)
            if state == "disabled":
                muted = ImageOps.colorize(ImageOps.grayscale(frame), "#000000", "#998d77")
                muted.putalpha(frame.getchannel("A"))
                frame = muted
            frame = frame.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
            frame = ImageEnhance.Sharpness(frame).enhance(1.24)
            atlas.paste(frame, (col * SIZE, row * SIZE))
    atlas.save(OUT, optimize=True)


if __name__ == "__main__":
    main()
