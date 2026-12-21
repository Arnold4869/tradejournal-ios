import SwiftUI

/// 计划成交流水的新增 / 修改表单。服务端接受 `traded_at` 为
/// `yyyy-MM-ddTHH:mm` 或 RFC3339，这里发本地紧凑格式。
struct TradeEntryView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var planID: Int
    var defaultSide: TradeSide
    var editing: Trade? = nil

    @State private var side: TradeSide = .buy
    @State private var qty = ""
    @State private var price = ""
    @State private var fee = ""
    @State private var tradedAt = Date()
    @State private var note = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var didSeed = false

    private var isEditing: Bool { editing != nil }

    var body: some View {
        NavigationView {
            TJPage {
                TJBand("成交明细", subtitle: "方向、数量、价格与时间")
                TJSpan(padding: TJSpace.page, bottomRule: true) {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        Text("买卖方向")
                            .font(TJType.captionMedium())
                            .foregroundColor(theme.ink2)
                        TJSegmented(items: TradeSide.allCases,
                                    label: { $0.label },
                                    selection: $side)

                        TJField("数量", placeholder: "100", text: $qty, keyboard: .decimalPad)
                        TJField("成交价", placeholder: "1575.00", text: $price, keyboard: .decimalPad)
                        TJField("手续费", placeholder: "0", text: $fee, keyboard: .decimalPad)

                        VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
                            Text("成交时间")
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.ink2)
                            DatePicker("", selection: $tradedAt, displayedComponents: [.date, .hourAndMinute])
                                .labelsHidden()
                                .datePickerStyle(CompactDatePickerStyle())
                        }

                        TJField("备注", placeholder: "可选", text: $note, multiline: true)
                    }
                }

                if let errorMessage = errorMessage {
                    TJNotice(errorMessage, isError: true)
                }

                VStack(alignment: .leading, spacing: TJSpace.sm) {
                    Button(action: save) {
                        HStack(spacing: TJSpace.sm) {
                            if isSaving {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: theme.card))
                            }
                            Text(isSaving ? "保存中…" : (isEditing ? "保存修改" : "保存成交"))
                        }
                    }
                    .buttonStyle(TJPrimaryButtonStyle())
                    .disabled(isSaving)

                    Button(action: {
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        Text("取消")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                }
                .padding(.horizontal, TJSpace.page)
            }
            .navigationBarTitle(isEditing ? "改成交" : "录入成交", displayMode: .inline)
            .navigationBarItems(trailing: Button("取消") {
                presentationMode.wrappedValue.dismiss()
            })
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            if !didSeed {
                seed()
                didSeed = true
            }
        }
    }

    private func seed() {
        guard let trade = editing else {
            side = defaultSide
            return
        }
        if let parsedSide = TradeSide(rawValue: trade.side) {
            side = parsedSide
        } else {
            side = defaultSide
        }
        qty = TJFormat.inputText(trade.qty)
        price = TJFormat.inputText(trade.price)
        fee = trade.fee == 0 ? "" : TJFormat.inputText(trade.fee)
        if let parsedDate = TJDate.parse(trade.tradedAt) {
            tradedAt = parsedDate
        }
        note = trade.note
    }

    private func save() {
        guard !isSaving else { return }
        errorMessage = nil

        guard let quantity = TJFormat.parseNumber(qty), quantity > 0 else {
            errorMessage = "数量必须大于 0"
            Haptics.warning()
            return
        }
        guard let priceValue = TJFormat.parseNumber(price), priceValue > 0 else {
            errorMessage = "成交价必须大于 0"
            Haptics.warning()
            return
        }
        var feeValue = 0.0
        if !fee.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseNumber(fee), parsed >= 0 else {
                errorMessage = "手续费不能为负"
                Haptics.warning()
                return
            }
            feeValue = parsed
        }

        let body = TradeBody(side: side.rawValue,
                             qty: quantity,
                             price: priceValue,
                             fee: feeValue,
                             tradedAt: TJDate.minute(tradedAt),
                             note: note)
        isSaving = true
        Haptics.commit()
        Task {
            do {
                if let trade = editing {
                    _ = try await session.api.updateTrade(planID: planID, tradeID: trade.id, body: body)
                } else {
                    _ = try await session.api.addTrade(planID: planID, body: body)
                }
                await MainActor.run {
                    isSaving = false
                    Haptics.success()
                    presentationMode.wrappedValue.dismiss()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isSaving = false
                    errorMessage = message
                    Haptics.error()
                }
            }
        }
    }
}
