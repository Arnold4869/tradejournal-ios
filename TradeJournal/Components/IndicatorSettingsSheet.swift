import SwiftUI

/// 指标参数面板。
///
/// 三块，各存各的：均线的周期勾选、布林带的 N/倍数、副图里放哪个指标。
/// 每块一个「保存」，改一个不会顺手把另一个也覆盖掉——和网页端 ⚙ 面板里
/// 每槽一个独立 form 是同一个道理。
///
/// 关掉的指标也会显示它记住的参数：`on=false` 只是不画，`config` 还在服务端，
/// 打开 ⚙ 看到的是用户上次选的值，不是默认值。
struct IndicatorSettingsSheet: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var prefs: ChartPrefs?
    @Binding var savingSlot: String?
    @Binding var error: String?
    var onSave: (String, Bool, IndConfig) -> Void

    /// 网页端工具栏上的七个预设周期，一字不差（`chart.MAChoices`）。
    private let maChoices = [5, 10, 20, 30, 60, 120, 250]

    @State private var maSelected: Set<Int> = []
    @State private var maCustom = ""
    @State private var bollN = "20"
    @State private var bollK = "2"
    @State private var subKind: IndKind = .macd
    @State private var subRSIN = "14"
    @State private var subMA = "5 10 20"
    @State private var loaded = false

    var body: some View {
        NavigationView {
            TJPage {
                TJBand("均线", subtitle: "勾选要画的周期")
                TJSpan(padding: TJSpace.page, bottomRule: true) {
                    maSection
                }
                TJBand("布林带", subtitle: "周期与倍数")
                TJSpan(padding: TJSpace.page, bottomRule: true) {
                    bollSection
                }
                TJBand("副图", subtitle: "MACD / RSI / 均线 / 布林")
                TJSpan(padding: TJSpace.page, bottomRule: true) {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        subSection
                        if let message = error {
                            Text(message)
                                .font(TJType.caption())
                                .foregroundColor(theme.ink3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .navigationTitle("指标设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .foregroundColor(theme.accent)
                }
            }
        }
        .onAppear(perform: fillFromPrefs)
    }

    // MARK: 均线

    private var maSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("均线", on: prefs?.isOn("ma") ?? false)
            // 勾选框：勾了就是画，取消就是隐藏。服务端把列表当权威值，
            // 所以不勾的那条不会「偷偷留着」。
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 8)],
                      alignment: .leading, spacing: 8) {
                ForEach(maChoices, id: \.self) { p in
                    Button(action: {
                        Haptics.select()
                        if maSelected.contains(p) {
                            maSelected.remove(p)
                        } else {
                            maSelected.insert(p)
                        }
                    }) {
                        Text("\(p)")
                            .font(.system(size: 12, weight: maSelected.contains(p) ? .semibold : .regular))
                            .foregroundColor(maSelected.contains(p) ? theme.ink : theme.ink3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: TJRadius.control, style: .continuous)
                                    .fill(maSelected.contains(p) ? theme.accent.opacity(0.16) : theme.ground)
                            )
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            HStack(spacing: 8) {
                Text("自定义")
                    .font(TJType.caption())
                    .foregroundColor(theme.ink3)
                TextField("如 200,250", text: $maCustom)
                    .font(.system(size: 12, design: .monospaced))
                    .textFieldStyle(PlainTextFieldStyle())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: TJRadius.control, style: .continuous)
                            .fill(theme.ground)
                    )
                    .keyboardType(.numbersAndPunctuation)
            }
            saveButton("保存均线", slot: "ma") {
                var periods = Array(maSelected).sorted()
                periods.append(contentsOf: parsePeriods(maCustom))
                var cfg = IndConfig()
                cfg.kind = IndKind.ma.rawValue
                cfg.maPeriods = periods
                return (prefs?.isOn("ma") ?? false, cfg.normalized())
            }
        }
    }

    // MARK: 布林带

    private var bollSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("布林带", on: prefs?.isOn("boll") ?? false)
            HStack(spacing: 10) {
                labeledField("周期", text: $bollN)
                labeledField("倍数", text: $bollK)
            }
            saveButton("保存布林带", slot: "boll") {
                var cfg = IndConfig()
                cfg.kind = IndKind.boll.rawValue
                cfg.bollN = Int(bollN.trimmingCharacters(in: .whitespaces)) ?? 0
                cfg.bollK = Double(bollK.trimmingCharacters(in: .whitespaces)) ?? 0
                return (prefs?.isOn("boll") ?? false, cfg.normalized())
            }
        }
    }

    // MARK: 副图

    private var subSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("副图", on: prefs?.isOn("sub") ?? false)
            HStack(spacing: 6) {
                ForEach(IndKind.allCases) { kind in
                    Button(action: {
                        Haptics.select()
                        subKind = kind
                    }) {
                        Text(kind.label)
                            .font(.system(size: 12, weight: subKind == kind ? .semibold : .regular))
                            .foregroundColor(subKind == kind ? theme.ink : theme.ink3)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: TJRadius.control, style: .continuous)
                                    .fill(subKind == kind ? theme.accent.opacity(0.16) : theme.ground)
                            )
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                Spacer(minLength: 0)
            }
            // 副图放均线/布林时也要有自己的参数，否则只能用默认值。
            if subKind == .rsi {
                labeledField("周期", text: $subRSIN)
            } else if subKind == .ma {
                HStack(spacing: 8) {
                    Text("周期")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                    TextField("如 5 10 20", text: $subMA)
                        .font(.system(size: 12, design: .monospaced))
                        .textFieldStyle(PlainTextFieldStyle())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: TJRadius.control, style: .continuous)
                                .fill(theme.ground)
                        )
                        .keyboardType(.numbersAndPunctuation)
                }
            }
            saveButton("保存副图", slot: "sub") {
                var cfg = IndConfig()
                cfg.kind = subKind.rawValue
                switch subKind {
                case .rsi:
                    cfg.rsiN = Int(subRSIN.trimmingCharacters(in: .whitespaces)) ?? 0
                case .ma:
                    cfg.maPeriods = parsePeriods(subMA)
                case .boll:
                    cfg.bollN = Int(bollN.trimmingCharacters(in: .whitespaces)) ?? 0
                    cfg.bollK = Double(bollK.trimmingCharacters(in: .whitespaces)) ?? 0
                case .macd:
                    break
                }
                return (prefs?.isOn("sub") ?? false, cfg.normalized())
            }
        }
    }

    // MARK: 零件

    private func sectionTitle(_ text: String, on: Bool) -> some View {
        HStack(spacing: 6) {
            Text(text)
                .font(TJType.subheadMedium())
                .foregroundColor(theme.ink)
            if on {
                Text("已开")
                    .font(TJType.micro())
                    .foregroundColor(theme.accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: TJRadius.control, style: .continuous)
                            .fill(theme.accent.opacity(0.14))
                    )
            }
            Spacer(minLength: 0)
        }
    }

    private func labeledField(_ title: String, text: Binding<String>) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(TJType.caption())
                .foregroundColor(theme.ink3)
            TextField("", text: text)
                .font(.system(size: 12, design: .monospaced))
                .textFieldStyle(PlainTextFieldStyle())
                .frame(width: 60)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: TJRadius.control, style: .continuous)
                        .fill(theme.ground)
                )
                .keyboardType(.decimalPad)
        }
    }

    /// 每块自己的保存。`on` 保持原状：参数面板不改开关，
    /// 关掉的指标改完参数还是关着的，用户下次点开关就用上了。
    private func saveButton(_ title: String, slot: String,
                            build: @escaping () -> (Bool, IndConfig)) -> some View {
        let busy = savingSlot == slot
        return Button(action: {
            Haptics.tap()
            let (on, cfg) = build()
            onSave(slot, on, cfg)
        }) {
            HStack(spacing: 5) {
                if busy {
                    ProgressView()
                        .scaleEffect(0.6)
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundColor(theme.card)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: TJRadius.control, style: .continuous)
                    .fill(busy ? theme.ink3 : theme.accent)
            )
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(savingSlot != nil)
    }

    /// 逗号、中文逗号、空格、斜杠都当分隔符——用户不会只打一种。
    private func parsePeriods(_ text: String) -> [Int] {
        let parts = text.split { ch in
            ch == "," || ch == "，" || ch == " " || ch == "/"
        }
        return parts.compactMap { Int($0) }
    }

    private func fillFromPrefs() {
        guard !loaded, let prefs = prefs else { return }
        let maCfg = prefs.config(of: "ma")
        maSelected = Set(maCfg.maPeriods.filter { maChoices.contains($0) })
        let custom = maCfg.maPeriods.filter { !maChoices.contains($0) }
        maCustom = custom.map { String($0) }.joined(separator: ",")

        let bollCfg = prefs.config(of: "boll")
        bollN = String(bollCfg.bollN)
        bollK = bollCfg.bollK == bollCfg.bollK.rounded()
            ? String(Int(bollCfg.bollK))
            : String(format: "%g", bollCfg.bollK)

        subKind = prefs.kind(of: "sub")
        let subCfg = prefs.config(of: "sub")
        if subCfg.rsiN > 0 { subRSIN = String(subCfg.rsiN) }
        if !subCfg.maPeriods.isEmpty {
            subMA = subCfg.maPeriods.map { String($0) }.joined(separator: " ")
        }
        loaded = true
    }
}
