#!/usr/bin/env python3
"""Subset NotoSansSC-Medium.otf from E:\\Dev\\Assets\\noto-sans-sc-medium
to include only characters used in shelf-era scripts/data/project + ASCII.

Run using project .venv:
  .\\.venv\\Scripts\\python.exe tools\\subset_font.py
"""

from __future__ import annotations

import glob
import os
import string
from pathlib import Path
from fontTools.subset import Subsetter, Options, load_font, save_font

PROJECT_ROOT = Path(__file__).resolve().parent.parent
SRC_FONT = Path(r"E:\Dev\Assets\noto-sans-sc-medium\NotoSansSC-Medium.otf")
OUT_FONT = PROJECT_ROOT / "assets" / "fonts" / "NotoSansSC-Subset.otf"

EXTRA_CHARS = (
    "货架纪元自动化仓储调度模拟规划拣货站充电桩入库出库码头机器人订单交付超时破产信誉金币"
    "库存容量上限补货上架打包待取货送拣货待发运送出库排队作业空闲繁忙混合储位筛选检视拆除"
    "建造暂停继续重开重置班次失败游戏结束速度静音音效展开折叠左键右键中键滚轮平移缩放快捷"
    "电子日用零件医药新手分拨仓通道地板无法超出范围已有建筑阻挡固定已达上限不足需要退还"
    "提示详情状态进度单秒个辆格元·—：，。！？（）【】《》、％×＋－／｜"
)


def collect_chars() -> set[str]:
    chars: set[str] = set(string.printable)
    chars.update(EXTRA_CHARS)
    patterns = [
        str(PROJECT_ROOT / "scripts" / "*.gd"),
        str(PROJECT_ROOT / "data" / "*.json"),
        str(PROJECT_ROOT / "data" / "maps" / "*.json"),
        str(PROJECT_ROOT / "project.godot"),
    ]
    for pat in patterns:
        for path in glob.glob(pat):
            text = Path(path).read_text(encoding="utf-8", errors="ignore")
            for ch in text:
                if ord(ch) >= 32:
                    chars.add(ch)
    return chars


def main() -> int:
    if not SRC_FONT.is_file():
        raise FileNotFoundError(f"Source font missing: {SRC_FONT}")
    OUT_FONT.parent.mkdir(parents=True, exist_ok=True)
    chars = collect_chars()
    unicodes = sorted(ord(c) for c in chars)
    print(f"Collected {len(unicodes)} unique characters ({sum(1 for u in unicodes if u > 127)} non-ASCII)")

    font = load_font(str(SRC_FONT), Options())
    opts = Options()
    opts.layout_features = ["*"]
    opts.hinting = False
    opts.desubroutinize = True
    subsetter = Subsetter(options=opts)
    subsetter.populate(unicodes=unicodes)
    subsetter.subset(font)
    save_font(font, str(OUT_FONT), opts)
    font.close()

    sz = OUT_FONT.stat().st_size
    print(f"Saved subset font: {OUT_FONT} ({sz} bytes, {sz / 1024:.1f} KB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
