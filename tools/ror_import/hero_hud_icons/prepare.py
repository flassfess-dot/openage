"""Build 50 px HUD textures and the eight player-colour frames from RGBA masters."""

import argparse
import json
from pathlib import Path

from PIL import Image, ImageEnhance


ROOT = Path(__file__).resolve().parents[3]
ART = ROOT / "prototype/assets/expedition/hero_icons"
MASTERS = Path(__file__).with_name("masters")
SIZE = 50
PORTRAITS = ("archer", "swordsman", "priest")


def hud_icon(path):
    with Image.open(path) as source:
        if "A" not in source.getbands():
            raise ValueError(f"{path.name} has no transparency")
        source = source.convert("RGBA")
    alpha = source.getchannel("A")
    if alpha.getextrema() != (0, 255):
        raise ValueError(f"{path.name} needs both transparent and opaque pixels")
    bounds = alpha.point(lambda v: 255 if v >= 18 else 0).getbbox()
    x0, y0, x1, y1 = bounds
    # A little extra space retains wisps and antialiased edges around the solid art.
    extra = max(2, round(max(x1 - x0, y1 - y0) * 0.012))
    subject = source.crop((x0 - extra, y0 - extra, x1 + extra, y1 + extra))
    subject = subject.convert("RGBa")
    subject.thumbnail((48, 48), Image.Resampling.LANCZOS)
    subject = subject.convert("RGBA")
    rgb = ImageEnhance.Sharpness(subject.convert("RGB")).enhance(1.18)
    # The painted masters carry their own RoR colours. Use them again after
    # resampling so a two-pixel iron highlight stays within the same ramp.
    colors = source.convert("RGB").getcolors(256)
    if colors is not None:
        palette = Image.new("P", (1, 1))
        palette.putpalette([value for _, color in sorted(colors) for value in color])
        rgb = rgb.quantize(palette=palette, dither=Image.Dither.NONE).convert("RGB")
    rgb.putalpha(subject.getchannel("A"))
    result = Image.new("RGBA", (SIZE, SIZE))
    result.paste(rgb, ((SIZE - rgb.width) // 2, (SIZE - rgb.height) // 2))
    return result


def player_ramps():
    script = (ROOT / "prototype/scripts/player_palette.gd").read_text(encoding="utf-8")
    declaration = next(line for line in script.splitlines() if line.startswith("const RAMPS :="))
    ramps = json.loads(declaration.split(":=", 1)[1])
    if len(ramps) != 8 or any(len(row) != 10 for row in ramps):
        raise ValueError("Unexpected player palette")
    return ramps


def team_frames(portrait, ramps):
    frames = [portrait.copy() for _ in ramps]
    marked = 0
    for y in range(portrait.height):
        for x in range(portrait.width):
            r, g, b, a = portrait.getpixel((x, y))
            # Only the deliberately blue garment is player-coloured.
            if a < 12 or b - r < 20 or b - g < 11 or b < r * 1.2:
                continue
            index = min(range(10), key=lambda i: sum((u - v) ** 2 for u, v in zip((r, g, b), ramps[0][i])))
            for frame, ramp in zip(frames, ramps):
                frame.putpixel((x, y), (*ramp[index], a))
            marked += 1
    if marked < 25:
        raise ValueError(f"Player cloth too small ({marked} pixels)")
    return frames


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--masters", type=Path, default=MASTERS)
    parser.add_argument("--out", type=Path, default=ART)
    args = parser.parse_args()
    spec = json.loads(Path(__file__).with_name("prompts.json").read_text(encoding="utf-8"))
    icons = {name: hud_icon(args.masters / f"{name}.png") for name in spec["subjects"]}
    ramps = player_ramps()
    atlas = Image.new("RGBA", (SIZE * len(ramps), SIZE * len(PORTRAITS)))
    for row, name in enumerate(PORTRAITS):
        frames = team_frames(icons[name], ramps)
        for column, frame in enumerate(frames):
            atlas.paste(frame, (column * SIZE, row * SIZE))
        icons[name] = frames[0]
    args.out.mkdir(parents=True, exist_ok=True)
    for name, icon in icons.items():
        icon.save(args.out / f"{name}.png", optimize=True)
    atlas.save(args.out / "portraits_by_player.png", optimize=True)
    print(f"{len(icons)} icons, {len(ramps)} player colours, {SIZE} × {SIZE} px")


if __name__ == "__main__":
    main()
