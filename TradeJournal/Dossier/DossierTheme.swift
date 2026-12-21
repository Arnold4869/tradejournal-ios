import SwiftUI

// MARK: - 局部纸本主题
//
// 只服务档案模块，不新建全局主题系统、不改 Design/Tokens.swift。
// 全局主题继续管旧界面；档案屏用这一套固定纸本配色。

enum DossierTheme {
    static let paper = Color(hex: 0xF7F3EA)
    static let ink = Color(hex: 0x202922)
    static let ink2 = Color(hex: 0x5A6159)
    static let faint = Color(hex: 0x8A8F86)
    static let line = Color(hex: 0xD8D2C4)
    static let accent = Color(hex: 0xB8472A)
    static let up = Color(hex: 0xA83E2C)
    static let down = Color(hex: 0x2E6B4D)

    /// 空栏 / 缺失字段统一用这个，绝不用空字符串。
    static let dash = "—"

    static func body() -> Font { return .system(size: 15, design: .serif) }
    static func bodySmall() -> Font { return .system(size: 12, design: .serif) }
    static func display() -> Font { return .system(size: 29, weight: .semibold, design: .serif) }
    static func title() -> Font { return .system(size: 19, weight: .semibold, design: .serif) }

    /// 表格数字：monospacedDigit 保证列对齐。
    static func number(_ size: CGFloat = 14) -> Font {
        return Font.system(size: size, design: .monospaced).monospacedDigit()
    }

    /// 小字号 + 大写 + 字距。字距不是 Font 的能力，tracking 是 View/Text 的
    /// 修饰符，所以字体和字距分两处给：label() 给字体，labelTracking 给字距。
    static func label() -> Font {
        return Font.system(size: 10, weight: .semibold)
    }

    static func kicker() -> Font {
        return Font.system(size: 9, design: .monospaced)
    }

    static let labelTracking: CGFloat = 1.2
    static let kickerTracking: CGFloat = 1.6

    static func pnlColor(_ value: Double?) -> Color {
        guard let value = value, value.isFinite else { return faint }
        if value > 0 { return up }
        if value < 0 { return down }
        return ink
    }
}

// MARK: - 共用小组件

struct DossierSectionTitle: View {
    let title: String
    var note: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(DossierTheme.label())
                .foregroundColor(DossierTheme.ink2)
            Spacer(minLength: 8)
            if let note = note, !note.isEmpty {
                Text(note)
                    .font(DossierTheme.number(9))
                    .foregroundColor(DossierTheme.faint)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }
}

struct DossierHairline: View {
    var body: some View {
        DossierTheme.line.frame(height: 1).padding(.horizontal, 20)
    }
}

struct DossierPrimaryButton: View {
    let title: String
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(DossierTheme.label())
                .foregroundColor(DossierTheme.paper)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(disabled ? DossierTheme.faint : DossierTheme.ink)
        }
        .disabled(disabled)
        .padding(.horizontal, 20)
    }
}

/// T+1 / T+0 标记：fixedSize 保证长名称省略时标记不会被一起吞掉。
struct DossierMarketBadge: View {
    let dayTrade: Bool

    var body: some View {
        Text(dayTrade ? "T+0" : "T+1")
            .font(DossierTheme.number(9))
            .foregroundColor(DossierTheme.faint)
            .fixedSize()
    }
}

enum DossierPager {
    static func two(_ value: Int) -> String {
        return String(format: "%02d", value)
    }

    /// "01–10 / 21 · 下一页 ›"
    static func label(page: Int, pageSize: Int, total: Int) -> String {
        guard total > 0 else { return DossierTheme.dash }
        let from = (page - 1) * pageSize + 1
        let to = min(page * pageSize, total)
        return "\(two(from))–\(two(to)) / \(total)"
    }

    static func pageCount(total: Int, pageSize: Int) -> Int {
        guard pageSize > 0, total > 0 else { return 1 }
        return (total + pageSize - 1) / pageSize
    }
}
