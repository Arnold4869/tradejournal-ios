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
                    .font(.system(size: 20, weight: .semibold))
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
                            .font(.system(size: 16, weight: .medium))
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
                        presentationMode.wrappedValue.dismiss()
                    }
                    .font(.system(size: 16, weight: .regular))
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
                    .font(.system(size: 20, weight: .semibold))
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
                            .font(.system(size: 16, weight: .medium))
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
                        presentationMode.wrappedValue.dismiss()
                    }
                    .font(.system(size: 16, weight: .regular))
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

// MARK: - 长按菜单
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
                        .font(.system(size: 20, weight: .semibold))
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
                                    .font(.system(size: 15, weight: .regular))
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
                    presentationMode.wrappedValue.dismiss()
                }
                .font(.system(size: 16, weight: .regular))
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
