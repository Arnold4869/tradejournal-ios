#!/usr/bin/env python3
"""生成 App 图标：纸色铺满 + 一条上扬台阶折线 + 涨跌两端点。

## 设计（v1.12.0 整块重做）

老板否掉了 v1.11.0 的「左侧浅色竖带」——那条带子本意是「一叠纸的侧脊」，
但在 40px 下只是一条说不清用途的色块，没有任何一眼能成立的含义。
这一轮把主体换成**一条折线**，理由：

  - 40px 下还能认出的东西只有「粗线 + 端点」；折线在 40px 下依然是一条
    清晰的斜线，比四根柱子（每根 4px，柱子间距也只有 6px）更容易辨认；
  - 折线不需要解释：往右上走 = 涨，配合两端的涨红/跌绿圆点，
    含义一眼成立，没有需要脑补的隐喻；
  - 主体只有一根线 + 两个点，缩到 Spotlight 40px 也不会糊成色块。

三个候选（`_out/icon/cand-A/B/C.png`）都渲染过并做了 40px 圆角 ASCII 预览：

  A 纸底 + 上扬台阶折线（墨色线身 + 涨红跌绿两端）—— 选中
  B 纸底 + 一页墨色账页（页内三道横线）—— 40px 下像一块带横纹的砖，
     分不清是账页还是进度条，且形态是「居中浮一块」，正是老板否掉的样子
  C 深底 + 涨红实心印章 + 纸色对勾 —— 红色实心圆 + 对勾读起来更像
     「报错」或「已通过」的通知角标，不像行情 App

## 硬约束（任务书 2.3）

  - 1024x1024 整块铺满底色，不能是「一块图居中浮在深色底上」；
  - 不放文字、不用渐变、不用细线（主屏 60px、Spotlight 40px 下会糊）；
  - 配色只用界面已有的六色（见 Models/Theme.swift）；
  - 主体落在 iOS 圆角安全区内（半径约 1024×0.2237 ≈ 229），
    四角与四边中点必须保持底色。

## 用法

    python3 tools/make_icon.py [输出路径]

默认写到 TradeJournal/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png。
"""

import os
import sys

from PIL import Image, ImageDraw

# ---- 配色 ---------------------------------------------------------------
# 这六个色值直接来自任务书 2.3 的硬约束（涨红 #C6362C / 跌绿 #167658 /
# 纸色 #F5F0E6 / 琥珀 #D68A2A / 墨 #2A2A2A / 深底 #0E1218）。
#
# 注意一处事实：任务书写「配色与 App 界面同一套（Models/Theme.swift）」，
# 但 Theme.swift 里实际是六套主题、每套各自的 up/down（0xA83048、0xE0708A
# 等等），**这六个十六进制值一个都不在其中**。也就是说「界面已有的六色」
# 这个说法本身不准确。这里选择服从任务书明写的色值——它给了具体数字，
# 而且这组颜色自 v1.11.0 起就是图标的既定配色（上一版已发版）。
# 若要真正与 Theme.swift 的某个主题对齐，得先确定用哪一套主题，那是另一个决定。
PAPER = (245, 240, 230)  # #F5F0E6 纸色，铺满整块画布
UP = (198, 54, 44)       # #C6362C 涨（红）
DOWN = (22, 118, 88)     # #167658 跌（绿）
LEVEL = (214, 138, 42)   # #D68A2A 琥珀（本版未用，留作备用高亮色）
INK = (42, 42, 42)       # #2A2A2A 墨色，折线线身
GROUND = (14, 18, 24)    # #0E1218 深底（本版未用，留作备用底色）

# ---- 画布参数 -----------------------------------------------------------
N = 1024        # 最终边长
S = 4           # 超采样倍数：按 4096 画再缩到 1024，边缘才不毛刺
W = N * S


def p(v):
    """1024 设计坐标 -> 超采样画布坐标。"""
    return int(round(v * S))


# ---- 几何（全部在这里定义，别散落到绘制代码里）--------------------------
# 折线的四个拐点，设计坐标。整体落在 x 250–800 / y 310–780，
# 四角（半径 229 的圆角）裁掉之后仍然完整——安全区大约 x 230–794。
# 台阶式上升（而不是一条直线）：台阶有「一级一级往上」的节奏，
# 更像行情走出来的形状，一条直线只会像图表里的趋势线符号。
LINE_POINTS = [
    (250, 780),   # 起点，最低
    (450, 600),   # 第一级
    (640, 470),   # 第二级
    (800, 310),   # 终点，最高
]
# 线宽 96：1024 下 96 ≈ 40px 下 3.75px。再细（试过 60 ≈ 2.3px）
# 缩小后会被纸色平均掉，40px 预览里几乎看不见。
LINE_WIDTH = 96
# 起点（跌）与终点（涨）的圆点半径。只比线宽大一点：
# 第一版给到 132（占图标 26%），40px 下变成两个大色块，把折线压没了。
START_R = 78
END_R = 92


def main():
    # 纸色铺满整块画布：iOS 会按自己的圆角再裁一次，图里若再画一块
    # 带留白的方卡，主屏上就是「黑方块里浮着一张纸」。
    img = Image.new("RGB", (W, W), PAPER)
    d = ImageDraw.Draw(img)

    # ---- 折线 ----------------------------------------------------------
    # 逐段画粗线，再在每个中间拐点补一个圆：PIL 的 line 端点始终是方口，
    # 不补圆的话拐点会出现「缺角」，缩小后尤其明显。
    for i in range(len(LINE_POINTS) - 1):
        x1, y1 = LINE_POINTS[i]
        x2, y2 = LINE_POINTS[i + 1]
        d.line([p(x1), p(y1), p(x2), p(y2)], fill=INK, width=p(LINE_WIDTH))
    half = LINE_WIDTH // 2
    for (x, y) in LINE_POINTS[1:-1]:
        d.ellipse([p(x) - p(half), p(y) - p(half),
                   p(x) + p(half), p(y) + p(half)], fill=INK)

    # ---- 涨跌两端点 ----------------------------------------------------
    # 涨红跌绿是 App 的全局约定（theme.up / theme.down）。折线本身是墨色的
    # 中性走势，方向靠这两个点交代：起点跌、终点涨。
    sx, sy = LINE_POINTS[0]
    d.ellipse([p(sx) - p(START_R), p(sy) - p(START_R),
               p(sx) + p(START_R), p(sy) + p(START_R)], fill=DOWN)
    ex, ey = LINE_POINTS[-1]
    d.ellipse([p(ex) - p(END_R), p(ey) - p(END_R),
               p(ex) + p(END_R), p(ey) + p(END_R)], fill=UP)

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
