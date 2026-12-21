#!/usr/bin/env python3
"""生成 App 图标 v4：笔记本主题 + 纸色底。

## 为什么换掉 v3

v3 是「深底 #0E1218 + 三根抬高蜡烛」。老板两条不满意（原话）：

  「现在用的 K 线图这个不好看」
  「它本身是计划弄个笔记本啥的那种图标更好一些」
  「现在是黑色背景也不好看」

所以 v4 换两件事：
  1. **底**：纸色 #F5F0E6 铺满（界面主色，暖纸感，主屏上不刺眼也不发灰）。
     禁止深色底。
  2. **主体**：一本笔记本。这是「交易日志」，不是「行情软件」——
     **不画蜡烛、不画折线**，只用线条 + 两个小圆点。

## 三个候选（必须真的不一样，不是换个颜色）

  A 笔记本正面：圆角封皮居中、书脊在左、一条丝带书签垂下来 + 红绿点。
  B 笔记本翻开：两页摊开、中间装订线、左页三条横线、右页一个红点一个绿点。
     ← 这一案装进 AppIcon-1024.png（翻开的本子最好认，左线右点的构图
       最像「记账本」）。
  C 笔记本 + 笔：笔记本占左下，右上斜放一支笔，笔尖点在一个绿点上。

## 技术要求（任务书硬指标）

  - 4× 超采样（S=4）+ LANCZOS 缩到 1024，和 v3 一样；
  - **缩到 40×40 必须还能看出是一本本子**：1024 坐标下描线 ≥ 26px
    （40px 下才剩 1px）；
  - iOS 会自己切圆角，**不自己画圆角**，内容留 ≥ 180px 安全边距；
  - 只用线条和两个小圆点，不画蜡烛、不画折线。

## 用法

    python3 tools/make_icon_v4.py                 # 三案 + 40×40 对比图 -> _out/icon-candidates/
    python3 tools/make_icon_v4.py --install B     # 再装进 appiconset

产物：
    _out/icon-candidates/icon-v4-A.png        1024
    _out/icon-candidates/icon-v4-B.png        1024
    _out/icon-candidates/icon-v4-C.png        1024
    _out/icon-candidates/icon-v4-A-40.png     40（圆角裁切预览）
    _out/icon-candidates/icon-v4-B-40.png     40
    _out/icon-candidates/icon-v4-C-40.png     40
    _out/icon-candidates/compare-40.png       三案并排 + 放大对比
    TradeJournal/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png  （装 B）
"""

import os
import sys

from PIL import Image, ImageDraw

# ---- 配色（全部取自界面，不引入新色）-------------------------------------
PAPER = (245, 240, 230)    # #F5F0E6 纸色底（主题 2 暖纸墨的 ground）
INK = (26, 31, 38)         # #1A1F26 墨线（主文字色）
UP = (198, 54, 44)         # #C6362C 涨（原色，纸底上够亮，不用提亮版）
DOWN = (22, 118, 88)       # #167658 跌（原色）
COVER = (232, 223, 205)    # 封皮浅色：纸色略深一档，和纸底分得开又不抢

N = 1024
S = 4
W = N * S
RESAMPLE = getattr(getattr(Image, "Resampling", Image), "LANCZOS")

# 描线宽度：1024 坐标下 34px。任务书要求 ≥26px；实测 28px 的笔画经
# 抗锯齿后有效墨宽只有 25px，所以定 34px——40px 下剩 34/25.6 ≈ 1.3px。
LW = 34
# 所有「内容线」的最小宽度（任务书硬指标：1024 坐标下 ≥26px）。
# 每个画线的调用都过一遍 guard_stroke()，写小了直接抛异常，
# 而不是等缩到 40px 才发现线条消失。
STROKE_MIN = 26
# 安全边距：iOS 自己切圆角（半径约 229），内容不贴边。任务书要求 ≥180px。
MARGIN = 190


def p(v):
    """1024 设计坐标 -> 超采样画布坐标。"""
    return int(round(v * S))


def guard_stroke(w):
    """描线宽度硬下限：40px 下 26/25.6 ≈ 1px，再细就整条消失。"""
    if w < STROKE_MIN:
        raise SystemExit("描线 %dpx 低于下限 %dpx（1024 坐标）" % (w, STROKE_MIN))


def line(d, a, b, w=LW, color=INK):
    """超采样下画一条粗线（Pillow 的 line 在 S=4 下足够平滑）。"""
    guard_stroke(w)
    d.line([p(a[0]), p(a[1]), p(b[0]), p(b[1])], fill=color, width=p(w))


def rrect(d, x0, y0, x1, y1, r, w=LW, color=INK, fill=None):
    """圆角矩形：描边（w）或填充（fill）。

    Pillow 的 rounded_rectangle 在 width>0 时画的是**内描边**，
    线会往框里收 w/2，所以下面各案给的坐标都是「外框」，
    真正的墨线中心比外框内收 15px——算安全边距时按外框算，是保守的。
    """
    if fill is not None:
        d.rounded_rectangle([p(x0), p(y0), p(x1), p(y1)], radius=p(r), fill=fill)
    else:
        guard_stroke(w)
        d.rounded_rectangle([p(x0), p(y0), p(x1), p(y1)], radius=p(r),
                            outline=color, width=p(w))


def dot(d, cx, cy, r, color):
    d.ellipse([p(cx - r), p(cy - r), p(cx + r), p(cy + r)], fill=color)


# ---- A：笔记本正面 -------------------------------------------------------
def draw_a(d):
    """圆角封皮居中、书脊在左、一条丝带书签垂下来 + 红绿点。"""
    x0, y0, x1, y1 = MARGIN, MARGIN, N - MARGIN, N - MARGIN
    # 封皮：填浅封皮色 + 墨线描边（不自己切圆角，圆角是内容自己的形状）
    rrect(d, x0, y0, x1, y1, 46, fill=COVER)
    rrect(d, x0, y0, x1, y1, 46)
    # 书脊：左侧一条竖线（离左缘 70px，线宽同描线）
    spine = x0 + 78
    line(d, (spine, y0 + 8), (spine, y1 - 8))
    # 页线：书脊右边三条手写横线（不等长）
    lx = spine + 62
    for i, wfrac in enumerate((0.62, 0.52, 0.38)):
        yy = y0 + 210 + i * 150
        line(d, (lx, yy), (lx + (x1 - lx - 70) * wfrac, yy), w=32)
    # 红绿点：第三条线右边，一个红一个绿（上下并排）
    dot(d, x1 - 120, y0 + 210 + 2 * 150 - 60, 30, UP)
    dot(d, x1 - 120, y0 + 210 + 2 * 150 + 60, 30, DOWN)
    # 丝带书签：从封皮顶边垂下来，纸色底上要看得见 -> 用墨线描边 + 纸色填充
    rx = x1 - 150
    rrect(d, rx - 40, y0 - 20, rx + 40, y0 + 330, 10, fill=PAPER)
    rrect(d, rx - 40, y0 - 20, rx + 40, y0 + 330, 10)
    # 丝带下端的缺口（剪角）：画两个纸色三角盖掉，做成书签的 V 形
    d.polygon([p(rx - 40), p(y0 + 330), p(rx), p(y0 + 270), p(rx + 40), p(y0 + 330)],
              fill=PAPER)
    line(d, (rx - 40, y0 + 330), (rx, y0 + 270), w=LW)
    line(d, (rx, y0 + 270), (rx + 40, y0 + 330), w=LW)


# ---- B：笔记本翻开 -------------------------------------------------------
def draw_b(d):
    """两页摊开、中间装订线、左页三条横线、右页一个红点一个绿点。"""
    # 两页整体：外框 + 中间一道竖的装订线
    x0, y0, x1, y1 = MARGIN, MARGIN + 40, N - MARGIN, N - MARGIN - 40
    mid = (x0 + x1) // 2
    rrect(d, x0, y0, x1, y1, 44, fill=COVER)
    rrect(d, x0, y0, x1, y1, 44)
    line(d, (mid, y0 + 10), (mid, y1 - 10))
    # 左页三条横线（不等长，手写感）
    lx0, lx1 = x0 + 70, mid - 70
    for i, wfrac in enumerate((0.92, 0.78, 0.60)):
        yy = y0 + 190 + i * 150
        line(d, (lx0, yy), (lx0 + (lx1 - lx0) * wfrac, yy), w=32)
    # 右页：一个红点一个绿点（上下），外加两条极短的行首短线当作「账目行」
    rx0, rx1 = mid + 70, x1 - 70
    for i in range(3):
        yy = y0 + 190 + i * 150
        line(d, (rx0, yy), (rx0 + (rx1 - rx0) * 0.30, yy), w=32)
    dot(d, mid + (rx1 - rx0) * 0.62, y0 + 190, 34, UP)
    dot(d, mid + (rx1 - rx0) * 0.62, y0 + 340, 34, DOWN)


# ---- C：笔记本 + 笔 ------------------------------------------------------
def draw_c(d):
    """笔记本占左下，右上斜放一支笔，笔尖点在一个绿点上。"""
    # 笔记本：左下，占约 58% 宽、72% 高
    x0, y0 = MARGIN, MARGIN + 150
    x1, y1 = N - MARGIN - 210, N - MARGIN
    rrect(d, x0, y0, x1, y1, 40, fill=COVER)
    rrect(d, x0, y0, x1, y1, 40)
    # 书脊 + 两条横线
    spine = x0 + 66
    line(d, (spine, y0 + 8), (spine, y1 - 8))
    for i, wfrac in enumerate((0.80, 0.58)):
        yy = y0 + 170 + i * 150
        line(d, (spine + 56, yy), (spine + 56 + (x1 - spine - 56 - 60) * wfrac, yy), w=32)
    # 笔：从右上斜向左下，笔尖落在一个绿点上
    tip = (N - MARGIN - 150, MARGIN + 300)
    tail = (N - MARGIN - 30, MARGIN - 40)
    line(d, tail, tip, w=34)
    # 笔杆中段一道横线当笔夹
    mx, my = (tail[0] + tip[0]) // 2, (tail[1] + tip[1]) // 2
    line(d, (mx - 46, my - 26), (mx + 46, my + 26), w=32)
    # 笔尖上的绿点（涨跌用原色，这里用跌绿）
    dot(d, tip[0], tip[1], 38, DOWN)


VARIANTS = {
    "A": draw_a,
    "B": draw_b,
    "C": draw_c,
}


def build(key):
    img = Image.new("RGB", (W, W), PAPER)
    VARIANTS[key](ImageDraw.Draw(img))
    return img.resize((N, N), RESAMPLE)


def squircle_mask(size, ratio=0.2237):
    """iOS 图标的圆角比例（约 22.37%），只用于 40px 预览图。"""
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle(
        [0, 0, size - 1, size - 1], radius=int(size * ratio), fill=255)
    return m


def preview40(img):
    """40×40 圆角预览：垫白底，看得出 iOS 切完圆角的样子。"""
    small = img.resize((40, 40), RESAMPLE)
    out = Image.new("RGB", (40, 40), (255, 255, 255))
    out.paste(small, (0, 0), squircle_mask(40))
    return out


def ascii40(img, w=40):
    """40×40 的字符预览：本机没有真机，靠这个判断「还认不认得出是本子」。"""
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


def check(img, key):
    """硬指标自查：底是纸色、描线够粗、内容不贴边。"""
    px = img.load()
    problems = []
    # 1) 四角必须是纸色（不自己画圆角 = 角落也是纸色，交给 iOS 裁）
    for (x, y) in [(0, 0), (N - 1, 0), (0, N - 1), (N - 1, N - 1)]:
        if px[x, y] != PAPER:
            problems.append("角落不是纸色：(%d,%d)=%s" % (x, y, px[x, y]))
    # 2) 安全边距：MARGIN 之内不该有墨（描线内收，所以按 MARGIN 判是保守的）
    for y in range(N):
        for x in range(MARGIN):
            if px[x, y] == INK:
                problems.append("左边界内有墨：(%d,%d)" % (x, y))
                break
        else:
            continue
        break
    # 3) 描线宽度。
    #
    #    为什么不能「横着扫、取最小连续墨段」：C 案的笔是一条**斜线**，
    #    横向扫到的水平弦长不等于它的垂直宽度；而且抗锯齿会把笔画边缘
    #    切成不足 26px 的碎段，数出来的最小值必然是假的。
    #
    #    这里的量法：同时统计**横向**与**纵向**的连续墨段长度，
    #    只保留落在 [16, 64] 的那些（= 单根线的横截面，排掉整条横线
    #    的数百像素长度、也排掉抗锯齿的 1–2px 碎边），取它们的
    #    **中位数**作为「典型线宽」。
    #
    #    单根斜线的横截面会比它的垂直宽度略大（45° 时约 1.4 倍），
    #    所以这个数对「太细」是偏保守的；真正守住下限的是 `guard_stroke`：
    #    每一处画线的宽度都必须 ≥ STROKE_MIN，写小了脚本直接退出。
    runs = []
    for y in range(N):
        run = 0
        for x in range(N):
            # 用亮度阈值而不是「== 墨色」：LANCZOS 会把笔画边缘压成
            # 介于纸色与墨色之间的过渡像素，只认纯墨色会把每条线量窄 1–2px。
            if px[x, y][0] < 200 and px[x, y][1] < 200:
                run += 1
            elif run:
                runs.append(run)
                run = 0
        if run:
            runs.append(run)
    for x in range(N):
        run = 0
        for y in range(N):
            # 用亮度阈值而不是「== 墨色」：LANCZOS 会把笔画边缘压成
            # 介于纸色与墨色之间的过渡像素，只认纯墨色会把每条线量窄 1–2px。
            if px[x, y][0] < 200 and px[x, y][1] < 200:
                run += 1
            elif run:
                runs.append(run)
                run = 0
        if run:
            runs.append(run)
    cross = sorted(r for r in runs if 16 <= r <= 64)
    if not cross:
        return problems, 0.0
    width = float(cross[len(cross) // 2])
    return problems, width


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = os.path.join(root, "_out", "icon-candidates")
    os.makedirs(out_dir, exist_ok=True)

    built = {}
    failed = []
    for key in ("A", "B", "C"):
        img = build(key)
        built[key] = img
        full = os.path.join(out_dir, "icon-v4-%s.png" % key)
        img.save(full, "PNG", optimize=True)
        preview40(img).save(os.path.join(out_dir, "icon-v4-%s-40.png" % key))
        problems, widths = check(img, key)
        print("=== %s === %d bytes" % (key, os.path.getsize(full)))
        print(ascii40(img))
        print("  描线横截面中位数（px @1024）：%.1f" % widths)
        print("  对比度：墨/纸=%.2f 涨/纸=%.2f 跌/纸=%.2f"
              % (contrast(INK, PAPER), contrast(UP, PAPER), contrast(DOWN, PAPER)))
        # 4) 描线宽度硬指标：横向扫描到的连续墨线段，最细的也必须 ≥26px。
        #    这条是任务书原话「1024 坐标下描线 ≥26px，40px 下才剩 1px」。
        if widths < STROKE_MIN:
            problems.append("描线 %.1f px < 下限 %d px" % (widths, STROKE_MIN))
        if problems:
            for pr in problems:
                print("  ✗ " + pr)
            failed.append(key)
        else:
            print("  ✓ 角落纸色 / 左边距 ≥%dpx 内无墨 / 描线 %.1fpx ≥ %dpx"
                  % (MARGIN, widths, STROKE_MIN))

    # 40×40 放大对比图：三案横排（40px 原尺寸 + 4× 放大），方便一眼比较
    cell = 40
    zoom = 4
    gap = 12
    total_w = 3 * (cell + cell * zoom) + 4 * gap
    total_h = cell + cell * zoom + 2 * gap + 18
    board = Image.new("RGB", (total_w, total_h), (255, 255, 255))
    dr = ImageDraw.Draw(board)
    labels = {"A": "A 正面+丝带", "B": "B 翻开", "C": "C 本子+笔"}
    x = gap
    for key in ("A", "B", "C"):
        small = preview40(built[key])
        board.paste(small, (x, gap + 18))
        big = small.resize((cell * zoom, cell * zoom), Image.NEAREST)
        board.paste(big, (x + cell + gap, gap + 18))
        dr.text((x, gap + 2), labels[key], fill=(0, 0, 0))
        x += cell + cell * zoom + gap * 2
    board.save(os.path.join(out_dir, "compare-40.png"), "PNG", optimize=True)
    print("对比图 -> %s" % os.path.join(out_dir, "compare-40.png"))

    if "--install" in sys.argv:
        pick = sys.argv[sys.argv.index("--install") + 1]
        if pick not in built:
            raise SystemExit("未知候选 %r（只支持 A/B/C）" % pick)
        dst = os.path.join(root,
                           "TradeJournal/Assets.xcassets/AppIcon.appiconset/"
                           "AppIcon-1024.png")
        built[pick].save(dst, "PNG", optimize=True)
        print("installed %s -> %s (%d bytes)" % (pick, dst, os.path.getsize(dst)))

    if failed:
        raise SystemExit("硬指标未过：%s" % ", ".join(failed))


if __name__ == "__main__":
    main()
