import SwiftUI

/// Record one fill, or edit an existing one. The server accepts `traded_at` as
/// "yyyy-MM-ddTHH:mm" or RFC3339, so the form sends the compact local form.
/// Passing `editing` seeds the form and saves through PATCH; without it the
/// sheet is a plain "new fill" form.
struct TradeEntryView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var planID: Int
    var defaultSide: TradeSide
    /// nil = 新增成交；非 nil = 改这条。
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
            PageScroll {
                TJSectionGroup {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 14) {
                            CardTitle("买卖方向")
                            Picker("方向", selection: $side) {
                                ForEach(TradeSide.allCases) { item in
                                    Text(item.label).tag(item)
                                }
                            }
                            .pickerStyle(SegmentedPickerStyle())

                            FormField("数量", placeholder: "100", text: $qty, keyboard: .decimalPad)
                            FormField("成交价", placeholder: "1575.00", text: $price, keyboard: .decimalPad)
                            FormField("手续费", placeholder: "0", text: $fee, keyboard: .decimalPad)

                            VStack(alignment: .leading, spacing: 6) {
                                Text("成交时间")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(theme.ink3)
                                DatePicker("", selection: $tradedAt, displayedComponents: [.date, .hourAndMinute])
                                    .labelsHidden()
                                    .datePickerStyle(CompactDatePickerStyle())
                            }

                            FormField("备注", placeholder: "可选", text: $note, multiline: true)
                        }
                    }
                }

                if let errorMessage = errorMessage {
                    TJSectionGroup {
                        InlineNotice(errorMessage, isError: true)
                            .padding(.horizontal, 4)
                    }
                }

                TJSectionGroup {
                    Button(action: save) {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: theme.card))
                            }
                            Text(isSaving ? "保存中…" : (isEditing ? "保存修改" : "保存成交"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isSaving)

                    Button(action: {
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        Text("取消")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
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

    /// Existing rows fill the form; a new row starts on the suggested side.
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
