import SwiftUI
import UIKit

// MARK: - Things 风格视觉参数
//
// 纯白底 + 蓝紫 accent + 无衬线；数值按参考截图 3x 换算成 pt：
// 行高 48、左右边距 22、图标 17、图标与文字间距 14、搜索框高 35、FAB 40。

enum ThingsTheme {
    static let background = Color(hex: 0xFFFFFF)
    static let accent = Color(hex: 0x5E8EF2)
    static let title = Color(hex: 0x222224)
    static let text = Color(hex: 0x2B2B2D)
    static let secondary = Color(hex: 0x8E8E93)
    static let divider = Color(hex: 0xE7E8EC)
    static let field = Color(hex: 0xE7E8EC)
    static let up = Color(hex: 0xC0453E)
    static let down = Color(hex: 0x2E8B57)
    static let dash = "—"

    // MARK: 字体（3.6.0 整体加粗一档、放大一档）
    //
    // 老板 3.5.0 追加的第 9 条：「那个UI上的字体稍微再粗点、大点。」
    // 3.5.0 没做完，这一轮把口径落在这一处——全项目跟着变。
    //
    // 前后对照（字号 +1、字重升一档）：
    //   titleFont  16 medium   → 17 semibold
    //   itemFont   16 regular  → 17 medium
    //   smallFont  13 regular  → 14 medium
    //   tinyFont   12 regular  → 13 regular（最小一档保持 regular，不再抢层次）
    //   numberFont 14 regular  → 15 medium（等宽数字仍用 monospacedDigit）
    //
    // 层次没有变：title(17 semibold) > item(17 medium) > small(14 medium)
    // > tiny(13 regular)，T+0 标记单独一档 11 semibold（见 ThingsDayTradeMark），
    // 仍明显小于主标题。
    static func titleFont() -> Font { return .system(size: 17, weight: .semibold) }
    static func itemFont() -> Font { return .system(size: 17, weight: .medium) }
    static func smallFont() -> Font { return .system(size: 14, weight: .medium) }
    static func tinyFont() -> Font { return .system(size: 13, weight: .regular) }
    static func numberFont(_ size: CGFloat = 15) -> Font {
        return .system(size: size, weight: .medium).monospacedDigit()
    }

    /// 行内动作文字（「重试」「编辑」「改备注」「保存」「取消」这类）。
    /// 3.5.0 之前它们各自写 `.system(size: 15, weight: .medium)` 散在 8 个文件里，
    /// 3.6.0 统一到这里：16 semibold。
    static func actionFont() -> Font { return .system(size: 16, weight: .semibold) }

    /// 详情页标的名（关注 / 计划 / 策略 / 档案标题）。22 semibold → 23 bold。
    static func heroFont() -> Font { return .system(size: 23, weight: .bold) }

    /// 自定义弹层（确认 / 输入 / 长按菜单）的大标题。20 semibold → 21 bold。
    static func sheetTitleFont() -> Font { return .system(size: 21, weight: .bold) }

    /// 分组标题。13 → 14，bold 时 semibold（老板「已关闭计划这种标题记得加粗」）。
    static func sectionFont(_ bold: Bool) -> Font {
        return .system(size: 14, weight: bold ? .semibold : .regular)
    }

    /// 轻量文字按钮（主页「展开其余 N 个」/ 分组标题行右侧「编辑」）。
    /// 12pt，比 tinyFont(13) 再小一档，只做辅助动作，不参与正文层次。
    static func captionFont() -> Font { return .system(size: 12, weight: .medium) }

    /// 浮层小菜单（`ThingsFloatingMenu`，长按行弹出来的那张小卡片）的行标题。
    ///
    /// 3.6.0（N-3）：这一档**故意不跟随**「整体加粗一档、放大一档」。
    /// P2-1 归并时把它并进了 `itemFont()`（15 regular → 17 medium），
    /// 但浮层菜单的行高只有 44pt（基线 40pt），标题 +2pt 又加粗一档会明显挤，
    /// 观感被改坏。这里保留基线的 15pt regular，归并只归并到 Theme、
    /// 不改观感——这是 P2-1「不要为了归并把观感改坏」的例外口径。
    ///
    /// 只给 `ThingsFloatingMenu` 用；正文条目仍走 `itemFont()`。
    static func menuRowFont() -> Font { return .system(size: 15, weight: .regular) }

    /// 图标字号。3.6.0 之前这些 `.system(size: N, weight:)` 散在 9 个文件里
    /// （13/14/15/16 四种），同一个屏幕上的图标粗细不齐。
    /// 默认 15 regular；需要更实的地方（省略号、chevron）传 semibold；
    /// 行首分类图标 16 semibold。
    static func iconFont(_ size: CGFloat = 15, weight: Font.Weight = .regular) -> Font {
        return .system(size: size, weight: weight)
    }

    /// 按位编辑面板的大数字（40pt 主数字 / 26pt 键盘键 / 22pt 后缀与退格图标）。
    ///
    /// 3.6.0（P2-1）：这三档**保留独立**，不并入 title/item/small——它们不是
    /// 文字层次，而是「一位一个可点区域」的尺寸约束：40pt 是手指能准确点中
    /// 某一位的下限，键盘键 26pt 与面板同宽，后缀 22pt 必须明显小于主数字。
    /// 归并进 17/14 会让面板从「点哪一位改哪一位」退化成点不准。
    /// 统一收敛到这里只是为了不再散落硬编码，口径仍由调用点决定。
    static func digitFont(_ size: CGFloat = 40) -> Font {
        return .system(size: size, weight: .medium).monospacedDigit()
    }

    /// K 线周期条与槽位 chip 的同一档字号（14pt，选中态 semibold）。
    /// 3.6.0（P2-2）：chip 原来 13pt，和同屏 `periodBar` 的 14pt 不一致，
    /// 两者统一到这一档——它们本来就是同一种「可点的横向标签」。
    static func chipFont(_ on: Bool) -> Font {
        return .system(size: 14, weight: on ? .semibold : .regular)
    }

    static func pnlColor(_ value: Double?) -> Color {
        guard let value = value, value.isFinite else { return secondary }
        if value > 0 { return up }
        if value < 0 { return down }
        return text
    }
}

enum ThingsMetric {
    static let hPad: CGFloat = 22
    /// 3.6.0：字号涨了一档，48pt 的行会挤，抬到 52。
    /// 其它边距、图标尺寸不动。
    static let rowHeight: CGFloat = 52
    static let icon: CGFloat = 17
    static let gap: CGFloat = 14
    static let searchHeight: CGFloat = 35
    static let fab: CGFloat = 40
}

// MARK: - 共用小组件

struct ThingsSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(ThingsTheme.iconFont(14))
                .foregroundColor(ThingsTheme.secondary)
            TextField("快速查找", text: $text)
                .font(ThingsTheme.itemFont())
                .foregroundColor(ThingsTheme.title)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            if !text.isEmpty {
                Button {
                    // 3.6.0：清空搜索框是「改状态」，用 select 而不是 commit。
                    Haptics.select()
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(ThingsTheme.iconFont(15))
                        .foregroundColor(ThingsTheme.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: ThingsMetric.searchHeight)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ThingsTheme.field))
        .padding(.horizontal, ThingsMetric.hPad)
    }
}

/// 一级分类行：[彩色图标] 标题 [右侧数字]
struct ThingsCategoryRow: View {
    let icon: String
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: ThingsMetric.gap) {
            Image(systemName: icon)
                .font(ThingsTheme.iconFont(15, weight: .semibold))
                .foregroundColor(ThingsTheme.accent)
                .frame(width: ThingsMetric.icon, height: ThingsMetric.icon)
            Text(title)
                .font(ThingsTheme.titleFont())
                .foregroundColor(ThingsTheme.title)
            Spacer(minLength: 8)
            if count > 0 {
                Text("\(count)")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            }
        }
        .frame(minHeight: ThingsMetric.rowHeight)
        .padding(.horizontal, ThingsMetric.hPad)
        .contentShape(Rectangle())
    }
}

/// 二级条目行：[彩色小圆点] 标题 [T+0] [右侧辅助信息]
///
/// 3.5.0：老板「T 加 0 的话，有明显的颜色，小写，更小一些，在后边标注一下，
/// 在标的后边」。所以 T+0 标记紧贴标题后面，字号 10pt（比 tinyFont 12 更小），
/// 用 accent 蓝——不用涨红 `up`：红在这套界面里是「亏损/危险」的语义，
/// 拿来标一个中性属性会读错。`ThingsMarketBadge`（详情页那个灰字）不参与，
/// 列表行只用 `ThingsDayTradeMark`，避免同一行出现两个 T+0。
struct ThingsDayTradeMark: View {
    /// 只在 true 时显示。T+1 不标，避免满屏都是标签。
    let dayTrade: Bool

    var body: some View {
        if dayTrade {
            Text("T+0")
                // 3.6.0：跟着放大一档（10 → 11），但仍远小于 titleFont(17)。
                .font(ThingsTheme.iconFont(11, weight: .semibold))
                .foregroundColor(ThingsTheme.accent)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(ThingsTheme.accent.opacity(0.10))
                )
                .fixedSize()
        }
    }
}

/// 二级条目行：[彩色小圆点] 标题 [T+0] … [右侧辅助信息]
struct ThingsDotRow: View {
    let title: String
    var detail: String = ""
    var dotColor: Color = ThingsTheme.accent
    /// 3.5.0：标的后面那个小 T+0 标记。数据来自服务端 `day_trade`。
    var dayTrade: Bool = false

    var body: some View {
        HStack(spacing: ThingsMetric.gap) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
                .frame(width: ThingsMetric.icon, height: ThingsMetric.icon)
            Text(title)
                .font(ThingsTheme.itemFont())
                .foregroundColor(ThingsTheme.text)
                .lineLimit(1)
                .truncationMode(.tail)
            ThingsDayTradeMark(dayTrade: dayTrade)
            Spacer(minLength: 8)
            if !detail.isEmpty {
                Text(detail)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .lineLimit(1)
            }
        }
        .frame(minHeight: ThingsMetric.rowHeight)
        .padding(.horizontal, ThingsMetric.hPad)
        .contentShape(Rectangle())
    }
}

struct ThingsDivider: View {
    var body: some View {
        Rectangle()
            .fill(ThingsTheme.divider)
            .frame(height: 1)
            .padding(.horizontal, ThingsMetric.hPad)
    }
}

struct ThingsFAB: View {
    let action: () -> Void

    var body: some View {
        // 3.6.0：FAB 是「新建」入口（会开面板），统一一记轻触。
        Button(action: {
            Haptics.tap()
            action()
        }) {
            Image(systemName: "plus")
                .font(ThingsTheme.iconFont(18, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: ThingsMetric.fab, height: ThingsMetric.fab)
                .background(Circle().fill(ThingsTheme.accent))
        }
        .buttonStyle(.plain)
        .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 2)
    }
}

struct ThingsPrimaryButton: View {
    let title: String
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        // 3.6.0：主按钮全是「保存 / 提交 / 完成」，统一 commit。
        Button(action: {
            Haptics.commit()
            action()
        }) {
            Text(title)
                .font(ThingsTheme.actionFont())
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(disabled ? ThingsTheme.secondary.opacity(0.5) : ThingsTheme.accent))
        }
        .disabled(disabled)
        .buttonStyle(.plain)
    }
}

struct ThingsSectionTitle: View {
    let title: String
    /// 3.5.0：老板「已关闭计划这种标题的话，记得加粗」。
    /// 分组标题（一级/二级页里的「已关注」「已计划」「已关闭计划」）传 true。
    var bold: Bool = false
    /// 3.6.0：设置页要求「该收缩的收缩」，标题上下留白收窄
    /// （16/6 → 12/2）。默认 false，列表页的呼吸感不受影响。
    var compact: Bool = false

    var body: some View {
        Text(title)
            .font(ThingsTheme.sectionFont(bold))
            .foregroundColor(bold ? ThingsTheme.title : ThingsTheme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, compact ? 12 : 16)
            .padding(.bottom, compact ? 2 : 6)
    }
}

struct ThingsFieldBlock: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(ThingsTheme.tinyFont())
                .foregroundColor(ThingsTheme.secondary)
            Text(value.isEmpty ? ThingsTheme.dash : value)
                .font(ThingsTheme.smallFont())
                .foregroundColor(value.isEmpty ? ThingsTheme.secondary : ThingsTheme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// `ThingsTextFieldRow` 定义在 ThingsNumberField.swift：那里是 3.4.0 统一的
// 输入组件集合（数字面板 + 单行 + 多行），三者放一处才不会又长出第二种写法。
// 3.3.0 这里曾经也有一份灰底圆角版，3.4.0 删掉了——同名同签名的两个 struct
// 是编译错误，而两套视觉是老板说的「风格不统一」的直接来源。

struct ThingsInfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = ThingsTheme.text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(ThingsTheme.smallFont())
                .foregroundColor(ThingsTheme.secondary)
                .frame(width: 76, alignment: .leading)
            Text(value)
                .font(ThingsTheme.smallFont())
                .foregroundColor(valueColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, ThingsMetric.hPad)
        .padding(.vertical, 5)
    }
}

struct ThingsMarketBadge: View {
    let dayTrade: Bool

    var body: some View {
        Text(dayTrade ? "T+0" : "T+1")
            .font(ThingsTheme.tinyFont())
            .foregroundColor(ThingsTheme.secondary)
    }
}

/// 详情页底部动作条：白底 + 顶部细线 + 两个等宽按钮。
struct ThingsActionBar: View {
    let primary: String
    let secondary: String
    let onPrimary: () -> Void
    let onSecondary: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ThingsDivider()
            HStack(spacing: 12) {
                // 3.6.0：主按钮位是「记成交 / 编辑」这类提交动作，
                // 和 `ThingsPrimaryButton`（commit）保持一致；
                // 次按钮位（「复盘 / 删除」里的打开面板）仍用 tap。
                Button(action: {
                    Haptics.commit()
                    onPrimary()
                }) {
                    Text(primary)
                        .font(ThingsTheme.actionFont())
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ThingsTheme.accent))
                }
                .buttonStyle(.plain)
                Button(action: {
                    Haptics.tap()
                    onSecondary()
                }) {
                    Text(secondary)
                        .font(ThingsTheme.actionFont())
                        .foregroundColor(ThingsTheme.accent)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(ThingsTheme.accent, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
        .background(ThingsTheme.background)
    }
}
