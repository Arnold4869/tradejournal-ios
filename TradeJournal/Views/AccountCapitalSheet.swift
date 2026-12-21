import SwiftUI

/// 账户本金输入框（账户级，不是单笔计划本金）。
struct AccountCapitalSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var current: Double
    var onSave: (Double) async -> String?

    @State private var text = ""
    @State private var error: String?
    @State private var didSeed = false
    @State private var isSaving = false

    var body: some View {
        NavigationView {
            TJPage {
                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        Text("账户本金")
                            .font(TJType.headline())
                            .foregroundColor(theme.ink)
                        Text("整个账户的总资金。余额 = 本金 − 买入 + 卖出 − 手续费，总资产 = 余额 + 持仓市值，都按这个数算。")
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("例如 10000", text: $text)
                            .keyboardType(.decimalPad)
                            .font(TJType.number(15, weight: .regular))
                            .foregroundColor(theme.ink)
                            .padding(.horizontal, TJSpace.md)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: TJRadius.sm + 2, style: .continuous)
                                    .fill(theme.ground)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: TJRadius.sm + 2, style: .continuous)
                                    .stroke(theme.divider, lineWidth: 0.5)
                            )
                        if let error = error {
                            Text(error)
                                .font(TJType.subhead())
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
