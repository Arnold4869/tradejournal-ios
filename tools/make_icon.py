#!/usr/bin/env python3
"""生成 App 图标：深色底 + 纸面 K 线 + 两条标注横线。

设计约束（照 theme.swift 里的实际配色取色，图标和界面必须同一套）：
  - 底色近黑（比 theme.ink 深一档），主屏上不抢眼；
  - 纸面板 + 书签丝带 = 日志本，唯一的「本子」暗示，不用文字；
  - 红涨绿跌：和网页 --pos/--neg、App theme.up/down 一致；
  - 琥珀色虚线 = 图上那条标注线（止损/关注区间），是这次新加的核心交互。

不放文字、不用渐变、不描边：iOS 主屏会缩到 60px、Spotlight 到 40px，
细线和字在那个尺寸只会糊成一团色块。

用法：python3 tools/make_icon.py [输出路径]
默认写到 TradeJournal/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
"""

import os
import sys

from PIL import Image, ImageDraw

S = 4  # 超采样倍数：按 4096 画再缩到 1024，圆角与虚线边缘才不毛刺
N = 1024
W = N * S

BG = (14, 18, 24)        # #0E1218 近黑
PAPER = (245, 240, 230)  # #F5F0E6 米白纸
BIND = (226, 218, 202)   # 装订侧阴影
UP = (198, 54, 44)       # #C6362C 涨（红）
DOWN = (22, 118, 88)     # #167658 跌（绿）
INK = (42, 42, 42)       # #2A2A2A 影线
RIBBON = (198, 54, 44)   # 书签（与涨同色，避免多出一个陌生色）
LEVEL = (214, 138, 42)   # #D68A2A 琥珀，标注线


def p(v):
    """1024 设计坐标 -> 画布坐标"""
    return int(round(v * S))


def main():
    img = Image.new("RGB", (W, W), BG)
    d = ImageDraw.Draw(img)

    # ---- 纸面板 ----------------------------------------------------------
    d.rounded_rectangle([p(140), p(140), p(884), p(884)], radius=p(72), fill=PAPER)
    # 左侧装订带：一条比纸深的竖带，暗示一叠纸而不是一块白板
    d.rounded_rectangle([p(140), p(140), p(200), p(884)], radius=p(72), fill=BIND)
    d.rectangle([p(180), p(150), p(200), p(874)], fill=BIND)

    # ---- 蜡烛 ------------------------------------------------------------
    # (中心x, 上影y, 下影y, 实体上y, 实体下y, 是否上涨)
    # 四根蜡烛占满纸面中线：上影顶 300、下影底 700，横向从 300 铺到 700。
    # 60px 下影线只剩 1px，所以实体一律 ≥ 80 高（1024 下），实体宽 44。
    candles = [
        (300, 452, 706, 500, 660, True),
        (432, 386, 600, 424, 536, False),
        (564, 306, 520, 350, 492, True),
        (696, 300, 452, 316, 404, True),
    ]
    for cx, wy1, wy2, by1, by2, up in candles:
        d.rounded_rectangle([p(cx - 6), p(wy1), p(cx + 6), p(wy2)], radius=p(6), fill=INK)
        d.rounded_rectangle([p(cx - 22), p(by1), p(cx + 22), p(by2)], radius=p(10),
                            fill=UP if up else DOWN)

    # ---- 标注横线 --------------------------------------------------------
    # 虚线而非实线：实线会把图切成两半，读起来像分割线，不像标注。
    # 上沿那条收在书签左边（书签占 706–778），否则虚线会横穿丝带。
    for y, xend in ((232, 690), (762, 800)):
        x = p(230)
        while x < p(xend):
            d.rounded_rectangle([x, y * S - p(9), min(x + p(46), p(xend)), y * S + p(9)],
                                radius=p(9), fill=LEVEL)
            x += p(46) + p(26)

    # ---- 书签丝带 --------------------------------------------------------
    # 从纸面板顶边垂下来，下缘一个 V 缺口。
    d.polygon([(p(706), p(140)), (p(778), p(140)), (p(778), p(336)),
               (p(742), p(304)), (p(706), p(336))], fill=RIBBON)

    resample = getattr(getattr(Image, "Resampling", Image), "LANCZOS")
    img = img.resize((N, N), resample)
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
        "TradeJournal/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    img.save(out, "PNG", optimize=True)
    print(out, os.path.getsize(out), "bytes", img.size)


if __name__ == "__main__":
    main()
