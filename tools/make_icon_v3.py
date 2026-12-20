#!/usr/bin/env python3
"""生成 App 图标：深底 + 三根抬高蜡烛。

## 为什么换掉 v1.12.0 那版

v1.12.0 = 纸色铺满 + 一条墨色台阶折线 + 涨跌两端点。问题：

  - 纸色铺满整块发白，主屏上跟「文件」「备忘录」挤在一起，没有存在感；
  - 折线是「趋势线符号」，不是 K 线。交易 App 的图标语言就是蜡烛图；
  - 主体只有一根线，太单薄。

## 这一版

  - 深底 #0E1218 铺满：亮主屏上跳出来，红绿才够亮；
  - 三根粗蜡烛依次抬高：跌绿 → 中性纸色 → 涨红，读法就是「往上走」；
  - 带上下影线（wick）——这是蜡烛图区别于柱状图的关键特征；
  - 深底上专用的提亮版涨跌色：原色 #C6362C / #167658 在深底上对比度只有
    3.5，缩到 40px 会糊成一团；提亮后到 6 以上才立得住；
  - 只用 3 根：40px 下每根身宽约 7px、间隙 3.5px，再多就糊成一片。

## 用法

    python3 tools/make_icon_v3.py                    # 候选 -> _out/
    python3 tools/make_icon_v3.py --install A        # 装进 appiconset
"""

import os
import sys

from PIL import Image, ImageDraw

PAPER = (245, 240, 230)    # #F5F0E6
UP = (198, 54, 44)         # #C6362C 界面里的涨（留档，深底上不用）
DOWN = (22, 118, 88)       # #167658 界面里的跌（留档）
UP_LIT = (240, 92, 78)     # 深底提亮版涨
DOWN_LIT = (60, 186, 138)  # 深底提亮版跌
GROUND = (14, 18, 24)      # #0E1218 深底
BASE = (92, 104, 120)      # 基线灰（要比深底亮得多，40px 下才看得见）

N = 1024
S = 4
W = N * S
RESAMPLE = getattr(getattr(Image, "Resampling", Image), "LANCZOS")


def p(v):
    """1024 设计坐标 -> 超采样画布坐标。"""
    return int(round(v * S))


# ---- 几何 ---------------------------------------------------------------
# 身宽 190 / 间隙 110 -> 总宽 790，居中后 x 117–907。
# iOS 圆角半径约 229，安全区 x/y 约 230–794，所以左右两根会略微超出，
# 但超出部分只在 x<230 与 x>794 的角落——圆角裁切只切四角，中间是满的，
# 所以没问题。垂直方向内容落在 190–834，也留出了上下呼吸。
BODY_W = 190
GAP = 110
X0 = (N - (3 * BODY_W + 2 * GAP)) // 2   # 117

# (body_top, body_bottom, wick_top, wick_bottom, color)
CANDLES = [
    (600, 770, 552, 806, DOWN_LIT),   # 第一根：短、绿
    (400, 660, 352, 700, PAPER),      # 第二根：中、纸色
    (196, 500, 150, 548, UP_LIT),     # 第三根：高、红
]
WICK_W = 46
BODY_R = 20

BASE_Y = 852
BASE_H = 20
BASE_X0 = 117
BASE_X1 = 907


def draw(img, d, baseline):
    if baseline:
        d.rounded_rectangle([p(BASE_X0), p(BASE_Y), p(BASE_X1),
                             p(BASE_Y + BASE_H)], radius=p(8), fill=BASE)
    for i, (bt, bb, wt, wb, color) in enumerate(CANDLES):
        cx = X0 + i * (BODY_W + GAP) + BODY_W // 2
        # 影线：细竖条，比身宽窄很多
        d.rectangle([p(cx) - p(WICK_W // 2), p(wt),
                     p(cx) + p(WICK_W // 2), p(wb)], fill=color)
        # 蜡烛身：小圆角，避免边缘像色块
        d.rounded_rectangle([p(cx) - p(BODY_W // 2), p(bt),
                             p(cx) + p(BODY_W // 2), p(bb)],
                            radius=p(BODY_R), fill=color)


def build(baseline=False):
    img = Image.new("RGB", (W, W), GROUND)
    draw(img, ImageDraw.Draw(img), baseline)
    return img.resize((N, N), RESAMPLE)


def squircle_mask(size, ratio=0.2237):
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle(
        [0, 0, size - 1, size - 1], radius=int(size * ratio), fill=255)
    return m


def ascii40(img, w=40):
    small = img.convert("L").resize((w, w), RESAMPLE)
    chars = " .:-=+*#%@"
    px = small.load()
    return "\n".join(
        "".join(chars[min(px[x, y] * len(chars) // 256, len(chars) - 1)]
                for x in range(w)) for y in range(w))


def contrast(fg, bg):
    def lum(c):
        def ch(v):
            v /= 255.0
            return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
        return 0.2126 * ch(c[0]) + 0.7152 * ch(c[1]) + 0.0722 * ch(c[2])
    a, b = lum(fg), lum(bg)
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)


VARIANTS = {"A": False, "B": True}


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = os.path.join(root, "_out")
    os.makedirs(out_dir, exist_ok=True)

    for key, baseline in VARIANTS.items():
        img = build(baseline)
        full = os.path.join(out_dir, "icon-v3-%s.png" % key)
        img.save(full, "PNG", optimize=True)
        # 圆角裁切版，模拟主屏上的样子（白底垫衬，看得出圆角）
        masked = Image.new("RGB", (40, 40), (255, 255, 255))
        masked.paste(img.resize((40, 40), RESAMPLE), (0, 0), squircle_mask(40))
        masked.save(os.path.join(out_dir, "icon-v3-%s-40.png" % key))
        print("=== %s === %d bytes" % (key, os.path.getsize(full)))
        print(ascii40(img))
        print("  contrast: paper=%.2f up_lit=%.2f down_lit=%.2f" % (
            contrast(PAPER, GROUND), contrast(UP_LIT, GROUND),
            contrast(DOWN_LIT, GROUND)))

    if "--install" in sys.argv:
        pick = sys.argv[sys.argv.index("--install") + 1]
        dst = os.path.join(root,
                           "TradeJournal/Assets.xcassets/AppIcon.appiconset/"
                           "AppIcon-1024.png")
        build(VARIANTS[pick]).save(dst, "PNG", optimize=True)
        print("installed", pick, "->", dst)


if __name__ == "__main__":
    main()
