#!/usr/bin/env python3
"""静态扫描 ArkUI 图标尺寸，守住华为评审「图标占位 ≥ 8vp」硬指标。

检查规则：
  1. Image 组件：链式 .width()/.height() 解析出具体 vp 值，任一 < 8vp 即失败；
     支持数字（vp）、'12vp'、Ds.fs(12)/Ds.vp(12) 这类可静态求值的写法；
     百分比、this.xxx 等无法静态求值的记为「未知」，不判失败但会列出。
  2. SymbolGlyph 组件：.fontSize() < 12vp 即失败（字体图标占位通常约为字号的
     0.5~1 倍，chevron 类字形在 12vp 时实际占位可能不足 8vp，故额外给出提醒）。

用法：
  python3 scripts/audit-icon-size.py [工程根目录] [--min-icon 8] [--min-symbol 12]
  # 工程根目录省略时取脚本上级目录
退出码：0 全部通过；1 存在低于强制线的图标。
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

DEFAULT_MIN_ICON = 8.0
DEFAULT_MIN_SYMBOL = 12.0


def strip_comments(src: str) -> str:
    """去掉 // 与 /* */ 注释，保留换行以维持行号。"""
    src = re.sub(r"/\*.*?\*/", lambda m: "\n" * m.group(0).count("\n"), src, flags=re.S)
    src = re.sub(r"//[^\n]*", "", src)
    return src


def line_of(src: str, pos: int) -> int:
    return src.count("\n", 0, pos) + 1


def match_block(src: str, start: int, max_len: int = 700) -> str:
    """取组件调用后的一段源码，遇到空行或下一个组件声明即停止。"""
    tail = src[start:start + max_len]
    blank = re.search(r"\n\s*\n", tail)
    if blank:
        tail = tail[: blank.start()]
    nxt = re.search(r"\n\s*(Image|SymbolGlyph)\s*\(", tail)
    if nxt:
        tail = tail[: nxt.start()]
    return tail


def resolve_number(expr: str) -> float | None:
    """把 .width() 里的简单表达式解析为 vp 数值；无法解析返回 None。"""
    expr = expr.strip()
    if not expr:
        return None
    # 数字：24 / 24.0
    m = re.fullmatch(r"(\d+(?:\.\d+)?)", expr)
    if m:
        return float(m.group(1))
    # 字符串：'24vp' / "24"
    m = re.fullmatch(r"['\"](\d+(?:\.\d+)?)(?:vp)?['\"]", expr)
    if m:
        return float(m.group(1))
    # Ds.fs(14) / Ds.vp(14) / Math.round(14)
    m = re.fullmatch(r"(?:Ds\.(?:fs|vp)|Math\.round)\(\s*(\d+(?:\.\d+)?)\s*\)", expr)
    if m:
        return float(m.group(1))
    # 简单算术：12 + 4
    if re.fullmatch(r"[\d+\-*/().\s]+", expr):
        try:
            return float(eval(expr, {"__builtins__": {}}, {}))  # noqa: S307 - 仅数字表达式
        except Exception:
            return None
    return None


def find_modifier_value(block: str, prop: str) -> tuple[float | None, str | None]:
    """返回 (解析值, 原始表达式)。"""
    m = re.search(rf"\.{prop}\(\s*([^)]*(?:\([^)]*\)[^)]*)*)\s*\)", block)
    if not m:
        return None, None
    raw = m.group(1).strip()
    return resolve_number(raw), raw


def audit(root: Path, min_icon: float, min_symbol: float) -> int:
    ets_dir = root / "entry" / "src" / "main" / "ets"
    if not ets_dir.is_dir():
        print(f"❌ 找不到 ArkTS 源码目录：{ets_dir}")
        return 1

    files = sorted(ets_dir.rglob("*.ets"))
    if not files:
        print(f"❌ {ets_dir} 下没有 .ets 文件")
        return 1

    icon_fails: list[str] = []
    symbol_fails: list[str] = []
    symbol_warns: list[str] = []
    unknown: list[str] = []
    image_count = 0
    symbol_count = 0

    for path in files:
        rel = path.relative_to(root)
        src = strip_comments(path.read_text(encoding="utf-8", errors="replace"))

        for m in re.finditer(r"\bImage\s*\(", src):
            image_count += 1
            block = match_block(src, m.start())
            line = line_of(src, m.start())
            sizes: dict[str, tuple[float | None, str | None]] = {
                "width": find_modifier_value(block, "width"),
                "height": find_modifier_value(block, "height"),
            }
            for prop, (value, raw) in sizes.items():
                if raw is None:
                    continue
                # 百分比/this./$r() 等动态值：无法静态判定
                if value is None:
                    if "%" not in raw:
                        unknown.append(f"{rel}:{line} Image .{prop}({raw}) 无法静态求值")
                    continue
                if value < min_icon:
                    icon_fails.append(
                        f"{rel}:{line} Image .{prop}={value:g}vp < {min_icon:g}vp（图标占位低于评审强制线）"
                    )

        for m in re.finditer(r"\bSymbolGlyph\s*\(", src):
            symbol_count += 1
            block = match_block(src, m.start())
            line = line_of(src, m.start())
            value, raw = find_modifier_value(block, "fontSize")
            if raw is None:
                unknown.append(f"{rel}:{line} SymbolGlyph 未显式设置 fontSize")
                continue
            if value is None:
                unknown.append(f"{rel}:{line} SymbolGlyph .fontSize({raw}) 无法静态求值")
                continue
            if value < min_symbol:
                symbol_fails.append(
                    f"{rel}:{line} SymbolGlyph fontSize={value:g}vp < {min_symbol:g}vp（字形占位可能不足 8vp）"
                )
            elif value < 16:
                symbol_warns.append(
                    f"{rel}:{line} SymbolGlyph fontSize={value:g}vp：chevron/箭头类字形实际占位约为 0.5×字号，"
                    f"建议改用 16vp Image 资源"
                )

    print("== 图标尺寸静态扫描 ==")
    print(f"工程：{root}")
    print(f"扫描文件：{len(files)} 个 .ets｜Image {image_count} 处｜SymbolGlyph {symbol_count} 处")
    print(f"强制线：Image ≥ {min_icon:g}vp；SymbolGlyph fontSize ≥ {min_symbol:g}vp")
    print("")

    if icon_fails:
        print(f"❌ Image 低于强制线（{len(icon_fails)} 处）")
        for item in icon_fails:
            print(f"   - {item}")
    else:
        print("✅ Image 尺寸全部 ≥ 强制线")

    if symbol_fails:
        print(f"❌ SymbolGlyph 字号低于强制线（{len(symbol_fails)} 处）")
        for item in symbol_fails:
            print(f"   - {item}")
    else:
        print("✅ SymbolGlyph 字号全部达标" if symbol_count else "✅ 未使用 SymbolGlyph（无字号风险）")

    if symbol_warns:
        print("")
        print(f"⚠️  SymbolGlyph 占位提醒（{len(symbol_warns)} 处，不阻断）")
        for item in symbol_warns:
            print(f"   - {item}")

    if unknown:
        print("")
        print(f"ℹ️  无法静态判定（{len(unknown)} 处，需真机/截图复核）")
        for item in unknown[:20]:
            print(f"   - {item}")
        if len(unknown) > 20:
            print(f"   ... 其余 {len(unknown) - 20} 处省略")

    print("")
    if icon_fails or symbol_fails:
        print("结论：FAIL——按华为评审口径修掉上面的尺寸后再提审。")
        return 1
    print("结论：PASS——图标静态尺寸满足评审硬指标。")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="静态扫描 ArkUI 图标尺寸（≥8vp 硬指标）")
    parser.add_argument("root", nargs="?", default=None, help="工程根目录（默认脚本上级目录）")
    parser.add_argument("--min-icon", type=float, default=DEFAULT_MIN_ICON, help="Image 最小 vp（默认 8）")
    parser.add_argument("--min-symbol", type=float, default=DEFAULT_MIN_SYMBOL, help="SymbolGlyph 最小字号（默认 12）")
    args = parser.parse_args()

    root = Path(args.root).resolve() if args.root else Path(__file__).resolve().parent.parent
    return audit(root, args.min_icon, args.min_symbol)


if __name__ == "__main__":
    sys.exit(main())
