import SwiftUI

/// 2.0.0 仓位块：只展示服务端返回的 `PlanSize`（`ok/reason/qty/notional/
/// account_pct/batches`）。App 不在客户端重算公式，编辑时也不做本地估算，
/// 保存后由服务端给出唯一口径的数量。
struct TJPositionView: View {
    @Environment(\.theme) private var theme
    var size: PlanSize
    var batches: [PlanBatch]
    var accountSize: Double?
    var riskPct: Double?
    var onEditAccountSize: (() -> Void)?

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.sm) {
            Text("仓位（服务端按本金 × 风险 ÷ 每股风险计算）")
                .font(TJType.captionMedium())
                .foregroundColor(theme.ink3)

            if size.ok {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("买")
                        .font(TJType.subheadMedium())
                        .foregroundColor(theme.ink2)
                    TJNum(TJFormat.qty(size.qty), size: 22, weight: .bold, color: theme.ink)
                    Text("股")
                        .font(TJType.subheadMedium())
                        .foregroundColor(theme.ink2)
                    Spacer(minLength: TJSpace.sm)
                    accountPctLabel
                }
                Text("买入约 \(TJFormat.money(size.notional)) 元 · 按 \(TJFormat.price(size.entry)) 元")
                    .font(TJType.subhead())
                    .foregroundColor(theme.ink2)
                if let accountSize = accountSize, let riskPct = riskPct {
                    Text("最多亏 \(TJFormat.money(size.riskAmount)) 元（本金 \(TJFormat.money(accountSize)) × \(TJFormat.num(riskPct))%）· 每股风险 \(TJFormat.price(size.perShareRisk)) 元（\(TJFormat.price(size.entry)) − \(TJFormat.price(size.stop))）")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if size.overAccount {
                    Text("建仓金额超过账户本金。期货这类带杠杆的是正常的；现货请检查本金或止损是否填错。")
                        .font(TJType.caption())
                        .foregroundColor(theme.up)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !batches.isEmpty {
                    TJDivider()
                    Text("分批建仓")
                        .font(TJType.captionMedium())
                        .foregroundColor(theme.ink3)
                    ForEach(Array(batches.enumerated()), id: \.offset) { pair in
                        batchLine(pair.element)
                    }
                }
            } else if !size.reason.isEmpty {
                missingBlock
            }
        }
    }

    private var accountPctLabel: some View {
        let color: Color = size.overAccount ? theme.up : theme.ink2
        return HStack(spacing: TJSpace.xs) {
            Text("占本金 \(TJFormat.pct(size.accountPct))")
                .font(TJType.number(13, weight: .regular))
                .foregroundColor(color)
            if size.overAccount {
                TJPill("超出本金", tint: theme.up)
            }
        }
        .lineLimit(1)
    }

    private var missingBlock: some View {
        let missingAccount = accountSize == nil || (accountSize ?? 0) <= 0
        return VStack(alignment: .leading, spacing: TJSpace.sm) {
            Text(missingAccount
                 ? "填写账户本金后才能算数量。"
                 : size.reason)
                .font(TJType.subhead())
                .foregroundColor(theme.ink3)
                .fixedSize(horizontal: false, vertical: true)
            if missingAccount, let onEditAccountSize = onEditAccountSize {
                Button(action: {
                    Haptics.tap()
                    onEditAccountSize()
                }) {
                    Text("填写本金")
                        .font(TJType.subheadMedium())
                        .foregroundColor(theme.accent)
                        .padding(.horizontal, TJSpace.md)
                        .frame(height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }

    private func batchLine(_ b: PlanBatch) -> some View {
        return HStack(spacing: TJSpace.sm) {
            TJNum(TJFormat.price(b.price), size: 12, weight: .medium)
                .frame(width: 68, alignment: .leading)
            Text("\(TJFormat.num(b.ratio))%")
                .font(TJType.number(11, weight: .regular))
                .foregroundColor(theme.ink3)
                .frame(width: 44, alignment: .leading)
            Text("\(TJFormat.qty(b.qty)) 股")
                .font(TJType.number(12, weight: .medium))
                .foregroundColor(theme.ink)
            Spacer(minLength: 0)
            TJNum(TJFormat.money(b.amount), size: 11, weight: .regular, color: theme.ink3)
        }
    }
}

/// 账户本金输入框（计划 / 关注共用）。保存等请求结束才关，失败原因原地显示。
struct TJAccountSizeSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var current: Double?
    var onSave: (Double) async -> String?

    @State private var text = ""
    @State private var error: String?
    @State private var didSeed = false
    @State private var isSaving = false

    init(current: Double?, onSave: @escaping (Double) async -> String?) {
        self.current = current
        self.onSave = onSave
    }

    var body: some View {
        NavigationView {
            TJPage {
                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        Text("账户本金")
                            .font(TJType.headline())
                            .foregroundColor(theme.ink)
                        Text("填了才能算「买多少股」。这是整个账户的总资金，不是这一笔要投的钱。")
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("例如 300000", text: $text)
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
                text = TJFormat.inputText(current)
            }
        }
    }

    private func save() {
        guard !isSaving else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            error = "本金不能为空。如果这个计划暂时不算数量，点「取消」即可。"
            return
        }
        guard let value = TJFormat.parseNumber(trimmed), value.isFinite else {
            error = "「\(trimmed)」不是有效数字，请只填数字（例如 300000）。"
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
