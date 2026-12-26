"""生成 Android 的位图图标：旧版（Android 7.x）启动图标、自适应图标前景层和电视桌面横幅。

设计基准（与全平台一致，C 档）：
  - 金色玻璃环（Qhand 母版：client/src-tauri/AppIcon.icon/Assets/glyph.png）
  - 主体占画布 80%
  - 电视横幅：米白底 #F7F5EE + 金色环 + 深色「Qhand」字样

用法（在仓库根目录）：python android/scripts/gen_icons.py
"""

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / "android/app/src/main/res"
ICON = ROOT / "client/src-tauri/icons/icon.png"
GLYPH = ROOT / "client/src-tauri/AppIcon.icon/Assets/glyph.png"

SIZES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
FOREGROUND_SIZES = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}

# 自适应图标 108dp 画布里的内容占比（安全区 66/108 = 61%，放大到 68% 仍完整落在遮罩内）
FOREGROUND_RATIO = 0.68

PAPER = (0xF7, 0xF5, 0xEE)
INK = (0x1A, 0x1A, 0x1A)

FONT_CANDIDATES = (
    "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
    "segoeuib.ttf",
    "arialbd.ttf",
    "DejaVuSans-Bold.ttf",
    "/System/Library/Fonts/Helvetica.ttc",
)


def load_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for name in FONT_CANDIDATES:
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def tight_glyph(img: Image.Image) -> Image.Image:
    """从透明底的 glyph 母版里裁出金色环本体（按 alpha 通道）。"""
    a = np.array(img)[..., 3]
    ys, xs = np.where(a > 16)
    return img.crop((xs.min(), ys.min(), xs.max() + 1, ys.max() + 1))


def build_legacy(icon: Image.Image) -> None:
    for density, px in SIZES.items():
        out = RES / f"mipmap-{density}"
        out.mkdir(parents=True, exist_ok=True)
        icon.resize((px, px), Image.LANCZOS).save(out / "ic_launcher.png")


def build_foreground(glyph: Image.Image) -> None:
    for density, px in FOREGROUND_SIZES.items():
        out = RES / f"mipmap-{density}"
        out.mkdir(parents=True, exist_ok=True)
        w = round(px * FOREGROUND_RATIO)
        h = round(w * glyph.height / glyph.width)
        canvas = Image.new("RGBA", (px, px), (0, 0, 0, 0))
        canvas.alpha_composite(glyph.resize((w, h), Image.LANCZOS),
                               ((px - w) // 2, (px - h) // 2))
        canvas.save(out / "ic_launcher_foreground.png")


def build_banner(glyph: Image.Image) -> None:
    # (密度, 宽, 高, 标志占高比例, 字号, 左内边距, 图文间距)
    specs = [
        ("xhdpi", 320, 180, 0.72, 40, 20, 16),
        ("xxhdpi", 640, 360, 0.72, 80, 40, 32),
    ]
    for density, w, h, ratio, font_px, pad, gap in specs:
        mh = round(h * ratio)
        mw = round(mh * glyph.width / glyph.height)
        banner = Image.new("RGBA", (w, h), (*PAPER, 255))
        banner.alpha_composite(glyph.resize((mw, mh), Image.LANCZOS), (pad, (h - mh) // 2))
        d = ImageDraw.Draw(banner)
        font = load_font(font_px)
        text = "Qhand"
        tw = d.textlength(text, font=font)
        x = min(pad + mw + gap, w - int(tw) - 12)
        d.text((x, h // 2), text, font=font, fill=(*INK, 255), anchor="lm")
        out = RES / f"drawable-{density}"
        out.mkdir(parents=True, exist_ok=True)
        banner.convert("RGB").save(out / "tv_banner.png")


def main() -> None:
    icon = Image.open(ICON).convert("RGBA")
    glyph = tight_glyph(Image.open(GLYPH).convert("RGBA"))
    build_legacy(icon)
    build_foreground(glyph)
    build_banner(glyph)
    print("ok")


if __name__ == "__main__":
    main()