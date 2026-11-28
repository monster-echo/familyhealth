#!/usr/bin/env python3
"""静态对比度审计：读取 base/dark 两套 color.json，按实际用途配对计算 WCAG 对比度。

阈值：
  正文小字（normal text）            ≥ 4.5:1
  大字号（≥18pt/24px 或 14pt 粗体）   ≥ 3.0:1
  图标/非文本（graphical objects）    ≥ 3.0:1

用法：
  python3 scripts/audit-contrast.py [工程根目录] [--warn-only]
工程根目录省略时取脚本上级目录。
退出码：0 全部通过（或 --warn-only）；1 存在不达标配对。
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

TEXT = 4.5
LARGE = 3.0
ICON = 3.0

# (前景, 背景, 阈值, 用途说明)
PAIRS: list[tuple[str, str, float, str]] = [
    ("text_primary", "bg_page", TEXT, "正文/大标题落在页面底色"),
    ("text_primary", "bg_card", TEXT, "正文落在卡片"),
    ("text_primary", "bg_sheet", TEXT, "正文落在半模态"),
    ("text_secondary", "bg_page", TEXT, "次要文字落在页面底色"),
    ("text_secondary", "bg_card", TEXT, "次要文字落在卡片"),
    ("text_secondary", "bg_sheet", TEXT, "次要文字落在半模态"),
    ("text_tertiary", "bg_card", TEXT, "占位符/小字（11–12fp）"),
    ("text_tertiary", "bg_page", ICON, "辅助图标/装饰点"),
    ("brand_primary", "bg_card", TEXT, "主色小字/链接（13–15fp）"),
    ("brand_primary", "bg_page", LARGE, "主色图标/数值"),
    ("brand_deep", "bg_card", TEXT, "深主色强调文字"),
    ("brand_deep", "bg_page", TEXT, "深主色强调文字落在页面底色"),
    ("on_brand", "brand_primary", TEXT, "主按钮反色文字"),
    ("danger", "bg_card", TEXT, "危险/删除文字"),
    ("on_danger", "danger", TEXT, "危险按钮反色文字"),
    ("warn", "bg_card", LARGE, "异常数值（大号/加粗）"),
    ("success", "bg_card", LARGE, "成功/达标数值（大号/加粗）"),
]

THEMES = [
    ("light", Path("entry/src/main/resources/base/element/color.json")),
    ("dark", Path("entry/src/main/resources/dark/element/color.json")),
]

SUGGESTIONS = {
    "brand_primary": "小字改用 brand_deep；浅色 brand_primary 已加深到 ≈#0B7C72（白字对比度约 5.1:1），深色用 on_brand 反色",
    "on_brand": "主色按钮文字必须用 on_brand（浅色白字/深色深字），不要写死 #FFFFFF",
    "danger": "正文红字建议 ≈#C62828（白底约 5.6:1），#FF3B30 只用于图标/大字；危险按钮白字需同步加深底色",
    "warn": "浅色下 #FF9500 对白底仅 2.2:1，异常数值文字建议 ≈#B45309（白底约 5.0:1），#FF9500 仅用于图标/大色块",
    "text_tertiary": "正文/占位符建议 ≈#6C6C70（白底约 5.2:1）；图标可放宽到 ≈#85858A（≥3.0）",
}


def parse_color(value: str) -> tuple[int, int, int, float]:
    """支持 #RGB / #RRGGBB / #AARRGGBB（ArkUI 资源常见写法），返回 (r,g,b,alpha)。"""
    v = value.strip().lstrip("#")
    if len(v) == 3:
        r, g, b = (int(c * 2, 16) for c in v)
        return r, g, b, 1.0
    if len(v) == 6:
        return int(v[0:2], 16), int(v[2:4], 16), int(v[4:6], 16), 1.0
    if len(v) == 8:
        a = int(v[0:2], 16) / 255.0
        return int(v[2:4], 16), int(v[4:6], 16), int(v[6:8], 16), a
    raise ValueError(f"无法解析颜色：{value}")


def composite(fg: tuple[int, int, int, float], bg: tuple[int, int, int, float]) -> tuple[float, float, float]:
    """半透明前景叠到背景上的实际颜色（sRGB 空间线性混合）。"""
    a = fg[3]
    out = []
    for i in range(3):
        out.append(fg[i] * a + bg[i] * (1 - a))
    return out[0], out[1], out[2]


def srgb_to_linear(c: float) -> float:
    c = c / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def luminance(rgb: tuple[float, float, float]) -> float:
    r, g, b = (srgb_to_linear(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast_ratio(fg: tuple[int, int, int, float], bg: tuple[int, int, int, float]) -> float:
    # 背景如果是半透明，先与白色/黑色混合会引入歧义；这里要求背景不透明
    if bg[3] < 1.0:
        bg = (bg[0], bg[1], bg[2], 1.0)
    fg_rgb = composite(fg, bg)
    bg_rgb = (float(bg[0]), float(bg[1]), float(bg[2]))
    l1 = luminance(fg_rgb)
    l2 = luminance(bg_rgb)
    hi, lo = max(l1, l2), min(l1, l2)
    return (hi + 0.05) / (lo + 0.05)


def load_colors(path: Path) -> dict[str, str]:
    data = json.loads(path.read_text(encoding="utf-8"))
    return {item["name"]: item["value"] for item in data.get("color", [])}


def main() -> int:
    parser = argparse.ArgumentParser(description="静态对比度审计（WCAG AA）")
    parser.add_argument("root", nargs="?", default=None, help="工程根目录（默认脚本上级目录）")
    parser.add_argument("--warn-only", action="store_true", help="只报警告，始终返回 0")
    args = parser.parse_args()

    root = Path(args.root).resolve() if args.root else Path(__file__).resolve().parent.parent

    rows: list[tuple[str, str, str, str, float, float, bool]] = []
    failures: list[str] = []

    for theme, rel_path in THEMES:
        path = root / rel_path
        if not path.is_file():
            print(f"❌ 找不到颜色资源：{path}")
            return 1 if not args.warn_only else 0
        colors = load_colors(path)
        for fg_name, bg_name, threshold, usage in PAIRS:
            fg_raw = colors.get(fg_name, fg_name if fg_name.startswith("#") else None)
            bg_raw = colors.get(bg_name)
            if bg_raw is None:
                print(f"⚠️  {theme} 缺少背景色 token：{bg_name}，跳过该配对")
                continue
            if fg_raw is None:
                print(f"⚠️  {theme} 缺少前景色 token：{fg_name}，跳过该配对")
                continue
            try:
                ratio = contrast_ratio(parse_color(fg_raw), parse_color(bg_raw))
            except ValueError as err:
                print(f"⚠️  {theme} {fg_name} on {bg_name}：{err}")
                continue
            ok = ratio >= threshold
            rows.append((theme, fg_name, bg_name, usage, threshold, ratio, ok))
            if not ok:
                failures.append(f"{theme}: {fg_name} on {bg_name} = {ratio:.2f} < {threshold}")

    print("== WCAG 对比度审计 ==")
    print(f"工程：{root}")
    print(f"阈值：正文 ≥ {TEXT}，大字号/图标 ≥ {LARGE}")
    print("")
    header = f"{'主题':<6}{'前景':<16}{'背景':<10}{'阈值':<6}{'对比度':<8}{'结果':<6}用途"
    print(header)
    print("-" * 96)
    for theme, fg, bg, usage, threshold, ratio, ok in rows:
        flag = "PASS" if ok else "FAIL"
        print(f"{theme:<6}{fg:<16}{bg:<10}{threshold:<6}{ratio:<8.2f}{flag:<6}{usage}")

    print("")
    if failures:
        print(f"❌ 不达标 {len(failures)} 组：")
        for item in failures:
            print(f"   - {item}")
        titles = {fg for fg, _bg, _th, _u in PAIRS}
        print("")
        print("修复方向（color.json 由 lead 维护，脚本不自动改）：")
        for fg in titles:
            if any(f.startswith(f"{theme}: {fg} ") for theme in ("light", "dark") for f in failures):
                tip = SUGGESTIONS.get(fg)
                if tip:
                    print(f"   · {fg}：{tip}")
        print("")
        print("说明：品牌主色 #0D9488 / Apple 系统红 #FF3B30 在浅色背景下不满足 4.5:1 正文标准，")
        print("      建议小字用 brand_deep，语义色只用于大号数值、图标与边框。")
        if args.warn_only:
            print("（--warn-only：不阻断退出）")
            return 0
        print("结论：FAIL——修 token 或调整用途后复跑。")
        return 1

    print("✅ 全部配对达到 WCAG AA 阈值。")
    print("结论：PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
