import SwiftUI

// MARK: - Things 风格的确认与输入弹层（3.4.0）
//
// 任务书 §5.1：「删完要有确认（防止误删），确认样式也要符合 Things 风格，
// 不要用系统默认的红色 action sheet 就算了。」
//
// 所以这里不用 `.alert` / `.confirmationDialog`，而是自己画一层：
// 白底、无圆角卡片堆叠、一条 1pt 分隔线、主按钮蓝、危险按钮红字。
// 三种形态：
//   `ThingsConfirmSheet` —— 纯确认（删除 / 归档 / 平仓 / 复位）；
//   `ThingsPromptSheet`  —— 一个多行输入 + 确认（归档原因、平仓理由、备注）；
//   `ThingsChoiceSheet`  —— 一组单选（长按菜单里挑要做什么）。
//
// 全部是 `.sheet` 呈现，不用系统 alert：alert 在 13pt 字下按钮挤成一排，
// 而且红色 destructive 的默认样式和这套白底蓝线冲突。

// MARK: - 确认

struct ThingsConfirmSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let title: String
    let message: String
    /// 主按钮文案。
    var confirmTitle: String = "删除"
    /// 主按钮是否危险（红字 + 红描边）。
    var destructive: Bool = true
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(ThingsTheme.sheetTitleFont())
                    .foregroundColor(ThingsTheme.title)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 28)

                Text(message)
                    .font(ThingsTheme.itemFont())
                    .foregroundColor(ThingsTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 10)

                Spacer(minLength: 0)

                VStack(spacing: 10) {
                    Button {
                        Haptics.commit()
                        presentationMode.wrappedValue.dismiss()
                        // 等 sheet 收起再执行：删除会触发列表刷新，
                        // 在 sheet 还盖着时改数据源会看到一次跳动。
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            onConfirm()
                        }
                    } label: {
                        Text(confirmTitle)
                            .font(ThingsTheme.actionFont())
                            .foregroundColor(destructive ? ThingsTheme.up : .white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(destructive ? ThingsTheme.up.opacity(0.08) : ThingsTheme.accent)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(destructive ? ThingsTheme.up.opacity(0.45) : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    Button("取消") {
                        Haptics.select()
                        presentationMode.wrappedValue.dismiss()
                    }
                    .font(ThingsTheme.actionFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.bottom, 20)
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
    }
}

// MARK: - 输入 + 确认

struct ThingsPromptSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let title: String
    let message: String
    let placeholder: String
    var confirmTitle: String = "确定"
    var destructive: Bool = false
    var required: Bool = false
    let onConfirm: (String) -> Void

    @State private var text = ""
    @State private var errorText: String?

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(ThingsTheme.sheetTitleFont())
                    .foregroundColor(ThingsTheme.title)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 28)

                if !message.isEmpty {
                    Text(message)
                        .font(ThingsTheme.smallFont())
                        .foregroundColor(ThingsTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, ThingsMetric.hPad)
                        .padding(.top, 8)
                }

                // 文字输入用统一的多行组件（白底 + 一条细线），不是系统 TextField。
                ThingsTextArea(label: "说明", placeholder: placeholder, text: $text, minHeight: 120)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 20)

                if let errorText = errorText {
                    Text(errorText)
                        .font(ThingsTheme.tinyFont())
                        .foregroundColor(ThingsTheme.up)
                        .padding(.horizontal, ThingsMetric.hPad)
                        .padding(.top, 8)
                }

                Spacer(minLength: 0)

                VStack(spacing: 10) {
                    Button {
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if required && trimmed.isEmpty {
                            errorText = "这一项不能为空"
                            Haptics.warning()
                            return
                        }
                        Haptics.commit()
                        presentationMode.wrappedValue.dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            onConfirm(trimmed)
                        }
                    } label: {
                        Text(confirmTitle)
                            .font(ThingsTheme.actionFont())
                            .foregroundColor(destructive ? ThingsTheme.up : .white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(destructive ? ThingsTheme.up.opacity(0.08) : ThingsTheme.accent)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(destructive ? ThingsTheme.up.opacity(0.45) : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    Button("取消") {
                        Haptics.select()
                        presentationMode.wrappedValue.dismiss()
                    }
                    .font(ThingsTheme.actionFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.bottom, 20)
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
    }
}

// MARK: - 长按悬浮菜单（3.5.0）
//
// 老板：「长按，现在是先出来一个更多操作，然后才有其他的一些操作选项……
// 中间这个更多操作没必要。直接长按就出来一个小的悬浮框，就对应的你转为计划
// 也好，删除或者编辑也好，这些都有。」
//
// 所以 3.5.0 不再走「contextMenu → 更多操作 → ThingsActionSheet」三步，
// 而是长按直接在行旁边浮出一张**小卡片**：白底、细圆角、细分隔线、
// 蓝字常规动作 / 红字危险动作。点卡片外面任意处收起。
//
// 为什么不用 `ThingsActionSheet`：那是整页 sheet，从底部升起、铺满屏幕，
// 正是老板说的「中间这个更多操作」那一层。这里要的是「就地一个小框」。
struct ThingsFloatingMenu: View {
    let title: String
    let items: [ThingsActionSheet.Item]
    let onDismiss: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 点空白收起。透明度很低：不要抢掉列表本身的可见度。
            Color.black.opacity(0.08)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    // 3.6.0：收起悬浮框是改状态，不是纯装饰层。
                    Haptics.select()
                    onDismiss()
                }

            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 6)

                ForEach(items) { item in
                    Button {
                        Haptics.tap()
                        // 先收起，再执行：删除会弹确认层，两层同时呈现会互相抢。
                        onDismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            item.action()
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if !item.icon.isEmpty {
                                Image(systemName: item.icon)
                                    // 3.6.0（N-3）：回到基线 14pt regular。
                                    // 归并时写成 iconFont(15)，图标 +1pt 后和
                                    // 只有 44pt 的行高挤在一起，观感被改坏。
                                    .font(ThingsTheme.iconFont(14))
                                    .foregroundColor(item.destructive ? ThingsTheme.up : ThingsTheme.accent)
                                    .frame(width: 18)
                            }
                            Text(item.title)
                                // 3.6.0（N-3）：回到基线 15pt regular。
                                // 原来归并成 `itemFont()`（17 medium）——
                                // 浮层菜单行不是正文条目，见 `menuRowFont()`。
                                .font(ThingsTheme.menuRowFont())
                                .foregroundColor(item.destructive ? ThingsTheme.up : ThingsTheme.text)
                            Spacer(minLength: 0)
                        }
                        .frame(height: 44)
                        .padding(.horizontal, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if item.id != items.last?.id {
                        Rectangle()
                            .fill(ThingsTheme.divider)
                            .frame(height: 1)
                            .padding(.leading, 14)
                    }
                }
            }
            .frame(width: 208)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(ThingsTheme.background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(ThingsTheme.divider, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.12), radius: 10, x: 0, y: 4)
            .padding(.leading, ThingsMetric.hPad + 8)
        }
    }
}

/// 长按行的位置。`ThingsCategoryScreen` 用它把悬浮框放到被按的那一行旁边。
struct ThingsRowAnchorKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

// MARK: - 长按菜单（整页 sheet 版，保留给策略编辑等仍然需要的入口）
//
// `contextMenu` 只能放系统样式的按钮（它没有「自定义外观」的入口）。
// 所以长按先弹出这个 Things 风格的选择面板：一行一个动作，蓝字常规动作、
// 红字危险动作，点哪一项再进对应的确认 / 输入层。这样「删除」永远要经过
// 两次确认，而且两层都是我们自己的白底蓝线样式。

struct ThingsActionSheet: View {
    struct Item: Identifiable {
        let id: String
        let title: String
        var detail: String = ""
        var icon: String = ""
        var destructive: Bool = false
        var action: () -> Void
    }

    @Environment(\.presentationMode) private var presentationMode

    let title: String
    let subtitle: String
    let items: [Item]

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(ThingsTheme.sheetTitleFont())
                        .foregroundColor(ThingsTheme.title)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(ThingsTheme.smallFont())
                            .foregroundColor(ThingsTheme.secondary)
                    }
                }
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.top, 28)
                .padding(.bottom, 12)

                ForEach(items) { item in
                    Button {
                        Haptics.tap()
                        presentationMode.wrappedValue.dismiss()
                        // 等这一层收起，再由调用方打开下一层，
                        // 否则两层 sheet 会互相抢呈现、只出一个。
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            item.action()
                        }
                    } label: {
                        HStack(spacing: ThingsMetric.gap) {
                            if !item.icon.isEmpty {
                                Image(systemName: item.icon)
                                    .font(ThingsTheme.iconFont(16))
                                    .foregroundColor(item.destructive ? ThingsTheme.up : ThingsTheme.accent)
                                    .frame(width: ThingsMetric.icon)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(ThingsTheme.itemFont())
                                    .foregroundColor(item.destructive ? ThingsTheme.up : ThingsTheme.text)
                                if !item.detail.isEmpty {
                                    Text(item.detail)
                                        .font(ThingsTheme.tinyFont())
                                        .foregroundColor(ThingsTheme.secondary)
                                }
                            }
                            Spacer(minLength: 8)
                        }
                        .frame(minHeight: ThingsMetric.rowHeight)
                        .padding(.horizontal, ThingsMetric.hPad)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    ThingsDivider()
                }

                Spacer(minLength: 0)

                Button("取消") {
                    Haptics.select()
                    presentationMode.wrappedValue.dismiss()
                }
                .font(ThingsTheme.actionFont())
                .foregroundColor(ThingsTheme.secondary)
                .frame(maxWidth: .infinity, minHeight: 46)
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.bottom, 20)
                .buttonStyle(.plain)
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
    }
}
