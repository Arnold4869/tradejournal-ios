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

    static func titleFont() -> Font { return .system(size: 16, weight: .medium) }
    static func itemFont() -> Font { return .system(size: 16, weight: .regular) }
    static func smallFont() -> Font { return .system(size: 13, weight: .regular) }
    static func tinyFont() -> Font { return .system(size: 12, weight: .regular) }
    static func numberFont(_ size: CGFloat = 14) -> Font {
        return .system(size: size, weight: .regular).monospacedDigit()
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
    static let rowHeight: CGFloat = 48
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
                .font(.system(size: 14, weight: .regular))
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
                        .font(.system(size: 15))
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
                .font(.system(size: 15, weight: .semibold))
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
                .font(.system(size: 10, weight: .semibold))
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
                .font(.system(size: 18, weight: .semibold))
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
                .font(.system(size: 16, weight: .medium))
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
            .font(.system(size: 13, weight: bold ? .semibold : .regular))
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
                Button(action: {
                    Haptics.tap()
                    onPrimary()
                }) {
                    Text(primary)
                        .font(.system(size: 15, weight: .medium))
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
                        .font(.system(size: 15, weight: .medium))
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
