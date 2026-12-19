import SwiftUI

/// Add one observation log to a watch record. The server defaults the date to
/// today when it is empty, but the app always sends an explicit day.
struct WatchLogEntryView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var watchID: Int

    @State private var date = Date()
    @State private var price = ""
    @State private var note = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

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
                            Text(isSaving ? "保存中…" : "保存日志")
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
            .navigationBarTitle("加日志", displayMode: .inline)
            .navigationBarItems(trailing: Button("取消") {
                presentationMode.wrappedValue.dismiss()
            })
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func save() {
        guard !isSaving else { return }
        errorMessage = nil

        var priceValue: Double?
        if !price.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseNumber(price), parsed > 0 else {
                errorMessage = "价格必须大于 0，或留空"
                return
            }
            priceValue = parsed
        }

        let body = WatchLogBody(date: TJDate.day(date), price: priceValue, note: note)
        isSaving = true
        Task {
            do {
                _ = try await session.api.addWatchLog(id: watchID, body: body)
                await MainActor.run {
                    isSaving = false
                    presentationMode.wrappedValue.dismiss()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isSaving = false
                    errorMessage = message
                }
            }
        }
    }
}
