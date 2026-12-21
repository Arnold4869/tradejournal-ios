import SwiftUI

/// 实仓「账户本金」输入框（1.19.0）。
///
/// 和 `AccountSizeSheet` 长得几乎一样，但**不复用**：那个是「计划的本金」
/// （只影响这一笔仓位算多少股），这个是「账户本金」（决定余额、总资产、
/// 每只标的的占比）。同一个输入框配两套文案，迟早会有人把账户本金
/// 填到某个计划上。
///
/// 协议沿用 `AccountSizeSheet`：`onSave` 返回 nil = 成功（自己关），
/// 返回字符串 = 失败原因（原地显示，不关，用户改完再试）。请求期间保持
/// sheet 打开，成功才关——避免 `onDismiss` 的 reload 和 PUT 抢同一个账户。
struct AccountCapitalSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    /// 当前账户本金。0 或负数 = 还没填。
    var current: Double
    var onSave: (Double) async -> String?

    @State private var text = ""
    @State private var error: String?
    @State private var didSeed = false
    @State private var isSaving = false

    var body: some View {
        NavigationView {
            PageScroll {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("账户本金")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(theme.ink)
                        Text("整个账户的总资金。余额 = 本金 − 买入 + 卖出 − 手续费，总资产 = 余额 + 持仓市值，都按这个数算。")
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("例如 10000", text: $text)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 15, design: .monospaced))
                            .foregroundColor(theme.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(theme.ground)
                            )
                        if let error = error {
                            Text(error)
                                .font(.system(size: 12))
                                .foregroundColor(theme.up)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .navigationBarTitle("填写账户本金", displayMode: .inline)
            .navigationBarItems(
                leading: Button("取消") {
                    presentationMode.wrappedValue.dismiss()
                },
                trailing: Button(action: save) {
                    Text(isSaving ? "保存中…" : "保存").fontWeight(.semibold)
                }
                .disabled(isSaving)
            )
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            if !didSeed {
                didSeed = true
                // 0 表示「还没填」，输入框留空比显示 0 好。
                text = current > 0 ? TJFormat.inputText(current) : ""
            }
        }
    }

    private func save() {
        guard !isSaving else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            error = "本金不能为空。"
            return
        }
        guard let value = TJFormat.parseNumber(trimmed), value.isFinite else {
            error = "「\(trimmed)」不是有效数字，请只填数字（例如 10000）。"
            return
        }
        guard value > 0 else {
            error = "本金必须大于 0。"
            return
        }
        guard value < 1e13 else {
            error = "本金太大了，请检查是不是多打了几个 0。"
            return
        }
        error = nil
        isSaving = true
        Task { @MainActor in
            let failure = await onSave(value)
            isSaving = false
            if let failure = failure {
                error = failure
                Haptics.error()
            } else {
                Haptics.success()
                presentationMode.wrappedValue.dismiss()
            }
        }
    }
}
