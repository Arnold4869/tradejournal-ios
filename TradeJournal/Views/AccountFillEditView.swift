import SwiftUI

/// 持仓「记一笔成交 / 改一笔成交」。校验与旧版一致：数量/价格为空或 ≤0
/// 报中文错；卖出超持仓由服务端判定，客户端只显示服务端给出的原因。
struct AccountFillEditView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var account: Account?
    var editing: AccountFill?
    var prefill: Holding?
    var onSave: (AccountFillBody) async -> String?

    @State private var symbol = ""
    @State private var name = ""
    @State private var market = "stock"
    @State private var side = "buy"
    @State private var qtyText = ""
    @State private var priceText = ""
    @State private var feeText = ""
    @State private var tradedAt = Date()
    @State private var note = ""

    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var didSeed = false

    private var isEditing: Bool {
        return editing != nil
    }

    var body: some View {
        NavigationView {
            TJPage {
                TJBand("标的", subtitle: "代码 / 名称 / 市场")
                TJSpan(padding: TJSpace.page, bottomRule: true) {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        SymbolSearchField(symbol: $symbol, name: $name, market: $market)
                            .environmentObject(session)
                        TJField("名称", placeholder: "贵州茅台", text: $name)
                    }
                }

                TJBand("成交")
                TJSpan(padding: TJSpace.page, bottomRule: true) {

                        VStack(alignment: .leading, spacing: TJSpace.md) {
                            Text("方向")
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.ink2)
                            TJSegmented(items: ["buy", "sell"],
                                        label: { $0 == "sell" ? "卖出" : "买入" },
                                        selection: Binding<String>(
                                            get: { side },
                                            set: { newValue in
                                                if side != newValue { Haptics.select() }
                                                side = newValue
                                            }))

                            if side == "sell", let hint = sellHint() {
                                Text(hint)
                                    .font(TJType.caption())
                                    .foregroundColor(theme.ink3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            TJField("数量", placeholder: "1000", text: $qtyText, keyboard: .decimalPad)
                            TJField("成交价", placeholder: "0.613", text: $priceText, keyboard: .decimalPad)
                            TJField("手续费", placeholder: "0（可空）", text: $feeText, keyboard: .decimalPad)

                            VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
                                Text("日期")
                                    .font(TJType.captionMedium())
                                    .foregroundColor(theme.ink2)
                                DatePicker("", selection: $tradedAt, displayedComponents: [.date])
                                    .labelsHidden()
                                    .datePickerStyle(CompactDatePickerStyle())
                            }

                            TJField("备注", placeholder: "为什么买 / 为什么卖", text: $note, multiline: true)
                        }
                    
                }

                if let errorMessage = errorMessage {
                    TJNotice(errorMessage, isError: true)
                }

                Button(action: save) {
                    Text(isSaving ? "保存中…" : "保存")
                }
                .buttonStyle(TJPrimaryButtonStyle())
                .disabled(isSaving)
                .padding(.horizontal, TJSpace.page)
                .padding(.top, TJSpace.sm)
            }
            .navigationBarTitle(isEditing ? "改一笔成交" : "记一笔成交", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") {
                presentationMode.wrappedValue.dismiss()
            })
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            if !didSeed {
                didSeed = true
                seed()
            }
        }
    }

    private func sellHint() -> String? {
        let code = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty, let account = account else { return nil }
        guard let holding = account.holdings.first(where: { $0.symbol == code }) else {
            return "账户里现在没有 \(code) 的持仓。"
        }
        return "账户里现在有 \(TJFormat.qty(holding.qty))，成本 \(TJFormat.price(holding.avgCost))。"
    }

    private func seed() {
        guard let fill = editing else {
            if let prefill = prefill {
                symbol = prefill.symbol
                name = prefill.name
                market = prefill.market.isEmpty ? "stock" : prefill.market
            }
            return
        }
        symbol = fill.symbol
        name = fill.name
        market = fill.market.isEmpty ? "stock" : fill.market
        side = fill.side == "sell" ? "sell" : "buy"
        qtyText = TJFormat.inputText(fill.qty)
        priceText = TJFormat.inputText(fill.price)
        feeText = fill.fee > 0 ? TJFormat.inputText(fill.fee) : ""
        note = fill.note
        if let date = TJDate.parse(fill.tradedAt) {
            tradedAt = date
        }
    }

    private func save() {
        guard !isSaving else { return }
        let trimmedSymbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSymbol.isEmpty else {
            errorMessage = "请先填代码（或从搜索建议里选一个）。"
            return
        }
        let trimmedQty = qtyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQty.isEmpty else {
            errorMessage = "数量不能为空。"
            return
        }
        guard let qty = TJFormat.parseNumber(trimmedQty), qty.isFinite, qty > 0 else {
            errorMessage = "数量「\(trimmedQty)」不是有效数字，必须大于 0。"
            return
        }
        let trimmedPrice = priceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrice.isEmpty else {
            errorMessage = "成交价不能为空。"
            return
        }
        guard let price = TJFormat.parseNumber(trimmedPrice), price.isFinite, price > 0 else {
            errorMessage = "成交价「\(trimmedPrice)」不是有效数字，必须大于 0。"
            return
        }
        let trimmedFee = feeText.trimmingCharacters(in: .whitespacesAndNewlines)
        var fee: Double = 0
        if !trimmedFee.isEmpty {
            guard let parsedFee = TJFormat.parseNumber(trimmedFee), parsedFee.isFinite, parsedFee >= 0 else {
                errorMessage = "手续费「\(trimmedFee)」不是有效数字（不填就是 0）。"
                return
            }
            fee = parsedFee
        }

        let body = AccountFillBody(symbol: trimmedSymbol,
                                   name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                   market: market,
                                   side: side,
                                   qty: qty,
                                   price: price,
                                   fee: fee,
                                   tradedAt: TJDate.day(tradedAt),
                                   note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        errorMessage = nil
        isSaving = true
        Task { @MainActor in
            let failure = await onSave(body)
            isSaving = false
            if let failure = failure {
                errorMessage = failure
                Haptics.error()
            } else {
                Haptics.success()
                presentationMode.wrappedValue.dismiss()
            }
        }
    }
}
