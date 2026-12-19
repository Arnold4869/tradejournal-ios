import SwiftUI

/// Add one observation log to a watch record, or edit an existing one.
/// Passing `editing` switches the sheet to update mode: the same form, seeded
/// from the stored entry, saving through PATCH instead of POST.
struct WatchLogEntryView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var watchID: Int
    /// nil = 新增；非 nil = 改这条。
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
            PageScroll {
                TJSectionGroup {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("日期")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(theme.ink3)
                                DatePicker("", selection: $date, displayedComponents: [.date])
                                    .labelsHidden()
                                    .datePickerStyle(CompactDatePickerStyle())
                            }
                            FormField("当日价格", placeholder: "182.5（可留空）", text: $price, keyboard: .decimalPad)
                            FormField("观察记录", placeholder: "缩量横盘，等待突破", text: $note, multiline: true)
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
                            Text(isSaving ? "保存中…" : (isEditing ? "保存修改" : "保存日志"))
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
