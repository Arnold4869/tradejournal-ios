import SwiftUI

/// 新增 / 修改一条观察日志。
struct WatchLogEntryView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var watchID: Int
    var editing: WatchLog? = nil

    @State private var date = Date()
    @State private var price = ""
    @State private var note = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var didSeed = false

    private var isEditing: Bool { editing != nil }

    var body: some View {
        NavigationView {
            TJPage {
                TJBand("观察日志", subtitle: "记录日期、价格与当时的判断")
                TJSpan(padding: TJSpace.page, bottomRule: true) {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
                            Text("日期")
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.ink2)
                            DatePicker("", selection: $date, displayedComponents: [.date])
                                .labelsHidden()
                                .datePickerStyle(CompactDatePickerStyle())
                        }
                        TJField("当日价格", placeholder: "182.5（可留空）", text: $price, keyboard: .decimalPad)
                        TJField("观察记录", placeholder: "缩量横盘，等待突破", text: $note, multiline: true)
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
                            Text(isSaving ? "保存中…" : (isEditing ? "保存修改" : "保存日志"))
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
            .navigationBarTitle(isEditing ? "改日志" : "加日志", displayMode: .inline)
            .navigationBarItems(trailing: Button("取消") {
                presentationMode.wrappedValue.dismiss()
            })
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear(perform: seed)
    }

    private func seed() {
        guard !didSeed, let log = editing else { return }
        didSeed = true
        if let parsed = TJDate.parse(log.date) {
            date = parsed
        }
        if let value = log.price {
            price = TJFormat.inputText(value)
        }
        note = log.note
    }

    private func save() {
        guard !isSaving else { return }
        errorMessage = nil

        var priceValue: Double?
        if !price.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseNumber(price), parsed > 0 else {
                errorMessage = "价格必须大于 0，或留空"
                Haptics.warning()
                return
            }
            priceValue = parsed
        }

        let body = WatchLogBody(date: TJDate.day(date), price: priceValue, note: note)
        isSaving = true
        Haptics.commit()
        Task {
            do {
                if let log = editing {
                    _ = try await session.api.updateWatchLog(watchID: watchID, logID: log.id, body: body)
                } else {
                    _ = try await session.api.addWatchLog(id: watchID, body: body)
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
