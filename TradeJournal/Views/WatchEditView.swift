import SwiftUI

/// Create or edit a watch record (symbol, trigger, range, priority, notes).
struct WatchEditView: View {
    enum Mode {
        case create
        case edit(Watch)

        var title: String {
            switch self {
            case .create: return "新增关注"
            case .edit: return "编辑关注"
            }
        }
    }

    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var mode: Mode

    @State private var symbol = ""
    @State private var name = ""
    @State private var market = "stock"
    @State private var direction = "long"
    @State private var thesis = ""
    @State private var low = ""
    @State private var high = ""
    @State private var trigger = ""
    @State private var priority = 1
    @State private var notes = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var didSeed = false

    var body: some View {
        NavigationView {
            PageScroll {
                TJSectionGroup {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 14) {
                            SymbolSearchField(symbol: $symbol, name: $name, market: $market)
                                .environmentObject(session)
                            FormField("名称", placeholder: "宁德时代", text: $name)

                            VStack(alignment: .leading, spacing: 6) {
                                Text("市场")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(theme.ink3)
                                // Menu style: five markets don't fit a segmented row.
                                Picker("市场", selection: $market) {
                                    ForEach(Market.allCases) { item in
                                        Text(item.label).tag(item.rawValue)
                                    }
                                }
                                .pickerStyle(MenuPickerStyle())
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("方向")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(theme.ink3)
                                Picker("方向", selection: $direction) {
                                    ForEach(TradeDirection.allCases) { item in
                                        Text(item.label).tag(item.rawValue)
                                    }
                                }
                                .pickerStyle(SegmentedPickerStyle())
                            }
                        }
                    }
                }

                TJSection(SectionHeader(1, "观察什么")) {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 14) {
                            FormField("关注理由", placeholder: "等右侧确认", text: $thesis, multiline: true)
                            FormField("触发条件", placeholder: "放量突破 185", text: $trigger, multiline: true)
                            HStack(spacing: 12) {
                                FormField("区间下沿", placeholder: "180", text: $low, keyboard: .decimalPad)
                                FormField("区间上沿", placeholder: "190", text: $high, keyboard: .decimalPad)
                            }
                        }
                    }
                }

                TJSection(SectionHeader(2, "优先级", subtitle: "数字越大越急")) {
                    FloatingCard {
                        HStack(spacing: 8) {
                            ForEach(0...3, id: \.self) { level in
                                Button(action: {
                                    priority = level
                                }) {
                                    VStack(spacing: 3) {
                                        Text("\(level)")
                                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                                        Text(priorityLabel(level))
                                            .font(.system(size: 10))
                                    }
                                    .foregroundColor(priority == level ? theme.card : theme.ink2)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(priority == level ? theme.accent : theme.ground)
                                    )
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                }

                TJSectionGroup {
                    FloatingCard {
                        FormField("备注", placeholder: "可选", text: $notes, multiline: true)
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
                            Text(isSaving ? "保存中…" : "保存")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isSaving || symbol.isEmpty)
                    .opacity(isSaving || symbol.isEmpty ? 0.6 : 1.0)

                    Button(action: {
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        Text("取消")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
            .navigationBarTitle(mode.title, displayMode: .inline)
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

    private func priorityLabel(_ level: Int) -> String {
        switch level {
        case 3: return "急"
        case 2: return "高"
        case 1: return "中"
        default: return "低"
        }
    }

    private func seed() {
        guard case .edit(let watch) = mode else { return }
        symbol = watch.symbol
        name = watch.name
        market = watch.market
        direction = watch.direction
        thesis = watch.thesis
        low = TJFormat.inputText(watch.watchLow)
        high = TJFormat.inputText(watch.watchHigh)
        trigger = watch.triggerCondition
        priority = watch.priority
        notes = watch.notes
    }

    private func save() {
        guard !isSaving else { return }
        errorMessage = nil
        let trimmed = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "代码不能为空"
            return
        }

        var lowValue: Double?
        var highValue: Double?
        if !low.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseOptional(low), parsed > 0 else {
                errorMessage = "区间下沿必须大于 0"
                return
            }
            lowValue = parsed
        }
        if !high.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseOptional(high), parsed > 0 else {
                errorMessage = "区间上沿必须大于 0"
                return
            }
            highValue = parsed
        }
        if let l = lowValue, let h = highValue, l > h {
            errorMessage = "区间下沿不能高于上沿"
            return
        }

        let body = WatchBody(symbol: trimmed,
                             name: name,
                             market: market,
                             direction: direction,
                             thesis: thesis,
                             watchLow: lowValue,
                             watchHigh: highValue,
                             triggerCondition: trigger,
                             priority: priority,
                             notes: notes)
        isSaving = true
        Task {
            do {
                switch mode {
                case .create:
                    _ = try await session.api.createWatch(body)
                case .edit(let watch):
                    _ = try await session.api.updateWatch(id: watch.id, body: body)
                }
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
