#!/usr/bin/env python3
"""生成 App 图标：纸色铺满 + K 线 + 两条标注横线。

设计约束（照 theme.swift 里的实际配色取色，图标和界面必须同一套）：
  - 纸色铺满整块画布：iOS 会再按自己的圆角裁一次，图里若再画一块带留白的
    方卡，主屏上就是「黑方块里浮着一张纸」。深色只出现在内容里；
  - 纸面 + 书签丝带 = 日志本，唯一的「本子」暗示，不用文字；
  - 红涨绿跌：和网页 --pos/--neg、App theme.up/down 一致；
  - 琥珀色虚线 = 图上那条标注线（止损/关注区间），是这次新加的核心交互。

不放文字、不用渐变、不描边：iOS 主屏会缩到 60px、Spotlight 到 40px，
细线和字在那个尺寸只会糊成一团色块。40px 下唯一还能认出的东西是
「四根柱 + 一条横虚线」，所以几何全部围绕这两样，且必须留出安全区：
装订带与丝带都往里收，绝不碰四边中点——那四个点由 iOS 的圆角裁切保不住，
一旦被深色覆盖，主屏上就又变回「黑方块」。

用法：python3 tools/make_icon.py [输出路径]
默认写到 TradeJournal/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
"""

import os
import sys

from PIL import Image, ImageDraw

S = 4  # 超采样倍数：按 4096 画再缩到 1024，圆角与虚线边缘才不毛刺
N = 1024
W = N * S

# 纸面板直接铺满整块画布：iOS 会把图标按自己的圆角裁一次，如果图里再画一块
# 有留白的方卡，主屏上看到的就是「小黑方块里浮着一张纸」，显得没铺满。
# 所以 1024×1024 全是纸，深色只出现在内容里（书签丝带、影线）。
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
    img = Image.new("RGB", (W, W), PAPER)
    d = ImageDraw.Draw(img)

    # ---- 装订带 ----------------------------------------------------------
    # 通到画布边缘：图标被裁圆角后，这条竖带仍在左边，像一叠纸的侧脊。
    # 只往里收 40px：自检要求四角与四边中点都还是纸色，而 iOS 的圆角会先
    # 吃掉最外一圈，深色一旦压到边上，主屏上就又回到「黑方块」。
    # 这条带刻意做得浅（只比纸深一档），缩到 40px 后是背景而不是内容。
    d.rectangle([p(40), p(150), p(150), p(874)], fill=BIND)

    # ---- 蜡烛 ------------------------------------------------------------
    # (中心x, 上影y, 下影y, 实体上y, 实体下y, 是否上涨)
    # 40px 预览下 1 像素 ≈ 25.6 设计单位。实体宽 100（≈4px）、间距 160
    # （≈6px）：再细就糊成一条竖线，数不出是几根。四根都落在圆角安全区
    # （x 250–830、y 230–810）内，缩到 40px 后仍完整可见。
    candles = [
        (300, 480, 810, 530, 760, True),
        (460, 390, 700, 440, 620, False),
        (620, 300, 560, 350, 500, True),
        (780, 230, 430, 280, 370, True),
    ]
    for cx, wy1, wy2, by1, by2, up in candles:
        d.rounded_rectangle([p(cx - 10), p(wy1), p(cx + 10), p(wy2)], radius=p(10), fill=INK)
        d.rounded_rectangle([p(cx - 50), p(by1), p(cx + 50), p(by2)], radius=p(18),
                            fill=UP if up else DOWN)

    # ---- 标注横线 --------------------------------------------------------
    # 虚线而非实线：实线会把图切成两半，读起来像分割线，不像标注。
    # 只留一条（支撑/止损那条）：40px 下两条横虚线加四根柱子会挤成网格，
    # 看不出是行情图；一条压在蜡烛下方，读起来就是「跌到这里该走」。
    # 线宽 56（≈2.2px@40）：细过这个数，缩小后会被纸色平均掉。
    y = 850
    x = p(190)
    while x < p(880):
        d.rounded_rectangle([x, y * S - p(28), min(x + p(52), p(880 * S)), y * S + p(28)],
                            radius=p(12), fill=LEVEL)
        x += p(52) + p(30)

    # ---- 书签丝带 --------------------------------------------------------
    # 贴顶边的一条宽书签（下缘 V 缺口），宽 220、高 130。
    # v3 里它又窄又高（110×190），缩到 40px 后被数成了第五根柱子；
    # 压扁成「宽而矮」之后，它读起来是右上角的一个标签，不会跟蜡烛抢形状。
    d.polygon([(p(780), p(0)), (p(1000), p(0)), (p(1000), p(130)),
               (p(890), p(92)), (p(780), p(130))], fill=RIBBON)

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
