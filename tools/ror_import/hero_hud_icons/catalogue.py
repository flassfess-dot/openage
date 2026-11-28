"""Display the shipped 50 px art at exactly 2× on the source Roman command tiles."""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


PROTOTYPE = Path(__file__).resolve().parents[3] / "prototype"
ASSETS = PROTOTYPE / "assets"
REVIEW = PROTOTYPE / "qa/hero-design/icon-art"
GEN = ASSETS / "generated"
ICONS = ASSETS / "expedition/hero_icons"
SECTIONS = (
    (0, 0, "Герои", [
        ("archer", "Лучник"), ("swordsman", "Мечник"), ("priest", "Жрец"),
    ]),
    (3, 0, "Умения и команды", [
        ("scout", "Разведка"), ("medic", "Перевязка"), ("captain", "Щитовой\nстрой"),
        ("inventory", "Инвентарь"), ("pickup", "Подобрать\nтрофей"),
    ]),
    (0, 1, "Оружие и доспехи", [
        ("point", "Бронзовое\nостриё"), ("iron", "Кованое\nостриё"),
        ("shield", "Трофейный\nщит"), ("scales", "Чешуйчатый\nпанцирь"),
    ]),
    (4, 1, "Реликвии и припасы", [
        ("seal", "Печать\nнаставника"), ("fibula", "Крылатая\nфибула"),
        ("balm", "Лечебный\nбальзам"), ("incense", "Благовония"),
    ]),
)
PAD = 16
COL = 122
ROW = 187


def hud_font(size, names):
    for name in names:
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    raise RuntimeError("Install Arial, Liberation Sans or DejaVu Sans to render the Russian HUD labels.")


def catalogue():
    plate = Image.open(GEN / "hud_control_53304_00.png").convert("RGBA")
    # Place the sprite exactly as the source 50 px button does, including the inset.
    plate = plate.resize((50, 50), Image.Resampling.NEAREST)
    stone = Image.open(GEN / "hud_shell_1024_4_01.png").convert("RGBA").crop((416, 5, 792, 121))
    canvas = Image.new("RGBA", (PAD * 2 + 8 * COL, PAD * 2 + 2 * ROW))
    for y in range(0, canvas.height, stone.height):
        for x in range(0, canvas.width, stone.width):
            canvas.paste(stone, (x, y))
    canvas.alpha_composite(Image.new("RGBA", canvas.size, (16, 16, 13, 204)))
    draw = ImageDraw.Draw(canvas)
    heading = hud_font(20, ["arialbd.ttf", "LiberationSans-Bold.ttf", "DejaVuSans-Bold.ttf"])
    label = hud_font(16, ["arial.ttf", "LiberationSans-Regular.ttf", "DejaVuSans.ttf"])
    for col, row, title, entries in SECTIONS:
        x = PAD + col * COL
        y = PAD + row * ROW
        draw.text((x + 8, y), title, fill="#f4e6c7", font=heading, stroke_width=0)
        draw.line((x + 8, y + 28, x + len(entries) * COL - 9, y + 28), fill="#77674a")
        for n, (key, caption) in enumerate(entries):
            sprite = Image.open(ICONS / (key + ".png")).convert("RGBA")
            button = plate.copy()
            button.alpha_composite(sprite.resize((46, 46), Image.Resampling.LANCZOS), (2, 2))
            button = button.resize((100, 100), Image.Resampling.NEAREST)
            cx = x + n * COL + COL // 2
            canvas.alpha_composite(button, (cx - 50, y + 37))
            for line, text in enumerate(caption.splitlines()):
                draw.text((cx, y + 144 + line * 19), text, font=label, fill="#f4e6c7", anchor="mt")
    REVIEW.mkdir(parents=True, exist_ok=True)
    canvas.convert("RGB").save(REVIEW / "hero-icons.png", optimize=True)


if __name__ == "__main__":
    catalogue()
