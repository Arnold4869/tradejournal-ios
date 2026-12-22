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

/// 二级条目行：[彩色小圆点] 标题 [右侧辅助信息]
struct ThingsDotRow: View {
    let title: String
    var detail: String = ""
    var dotColor: Color = ThingsTheme.accent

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
        Button(action: action) {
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
        Button(action: action) {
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

    var body: some View {
        Text(title)
            .font(ThingsTheme.smallFont())
            .foregroundColor(ThingsTheme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 16)
            .padding(.bottom, 6)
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

struct ThingsTextFieldRow: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(ThingsTheme.tinyFont())
                .foregroundColor(ThingsTheme.secondary)
            TextField(placeholder, text: $text)
                .font(ThingsTheme.itemFont())
                .foregroundColor(ThingsTheme.title)
                .keyboardType(keyboard)
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(ThingsTheme.field))
        }
    }
}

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
                Button(action: onPrimary) {
                    Text(primary)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ThingsTheme.accent))
                }
                .buttonStyle(.plain)
                Button(action: onSecondary) {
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
