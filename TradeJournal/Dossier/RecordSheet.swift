import SwiftUI

// MARK: - 记成交（H5 / H6）
//
// 成交写入档案对应栏目，不生成独立流水。
// 六态：默认 / 保存中 / 成功 / 失败 / 超长截断 / 字段缺失。

struct RecordSheet: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.presentationMode) private var presentationMode

    let api: APIClient
    let symbol: String
    let name: String
    let dayTrade: Bool
    let roundSeq: Int
    let planID: Int?

    enum RecordKind: String, CaseIterable, Identifiable {
        case entry, add, reduce, close

        var id: String { return rawValue }

        var label: String {
            switch self {
            case .entry: return "建仓"
            case .add: return "加仓"
            case .reduce: return "减仓"
            case .close: return "平仓"
            }
        }

        var side: String {
            switch self {
            case .close: return "sell"
            default: return "buy"
            }
        }

        var isBuy: Bool { return self != .close }
    }

    enum RecordPhase: String, CaseIterable, Identifiable {
        case normal, saving, success, failure, truncation, missing

        var id: String { return rawValue }

        var label: String {
            switch self {
            case .normal: return "默认"
            case .saving: return "保存中"
            case .success: return "成功"
            case .failure: return "失败"
            case .truncation: return "超长截断"
            case .missing: return "字段缺失"
            }
        }
    }

    @State private var kind: RecordKind = .add
    @State private var phase: RecordPhase = .normal
    @State private var qty = ""
    @State private var price = ""
    @State private var time = ""
    @State private var note = ""

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                header
                segmented
                ScrollView {
                    form
                    stateBlock
                    attributionBlock
                    inputHint
                }
                if phase != .success {
                    DossierPrimaryButton(
                        title: phase == .saving ? "保存中…" : "保存成交",
                        disabled: phase == .saving
                    ) {
                        save()
                    }
                    .padding(.bottom, 20)
                }
            }
            .background(DossierTheme.paper)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundColor(DossierTheme.accent)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu("状态自检") {
                        ForEach(RecordPhase.allCases) { option in
                            Button(option.label) { phase = option }
                        }
                    }
                    .font(DossierTheme.number(11))
                    .foregroundColor(DossierTheme.accent)
                }
            }
            .onAppear { loadDraft() }
            .onDisappear {
                if phase != .success { saveDraft() }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("归档 · 记成交")
                .font(DossierTheme.kicker())
                .foregroundColor(DossierTheme.faint)
            Text("记成交")
                .font(.system(size: 27, weight: .semibold, design: .serif))
                .foregroundColor(DossierTheme.ink)
                .padding(.top, 5)
            Text("成交写入档案对应栏目，不生成独立流水")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink2)
                .padding(.top, 7)
                .padding(.bottom, 11)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .overlay(alignment: .bottom) {
            DossierTheme.ink.frame(height: 1.5)
        }
    }

    private var segmented: some View {
        HStack(spacing: 18) {
            ForEach(RecordKind.allCases) { option in
                Button {
                    kind = option
                    phase = .normal
                } label: {
                    Text(option.label)
                        .font(DossierTheme.body())
                        .foregroundColor(kind == option ? DossierTheme.accent : DossierTheme.faint)
                        .overlay(alignment: .bottom) {
                            if kind == option {
                                DossierTheme.accent.frame(height: 2)
                                    .offset(y: 6)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1)
        }
    }

    // MARK: 表单

    private var form: some View {
        VStack(spacing: 0) {
            fieldRow("档案") {
                HStack(spacing: 5) {
                    Text(phase == .truncation ? "科创50ETF基金A" : name)
                        .font(.system(size: 13))
                        .foregroundColor(DossierTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    DossierMarketBadge(dayTrade: dayTrade)
                }
            }

            fieldRow("轮次") {
                HStack(spacing: 6) {
                    Text(DossierPager.two(roundSeq))
                        .font(DossierTheme.number(14))
                        .foregroundColor(DossierTheme.ink)
                    Text("进行中")
                        .font(DossierTheme.bodySmall())
                        .foregroundColor(DossierTheme.faint)
                }
            }

            fieldRow("方向") {
                Text(kind.isBuy ? "买入" : "卖出")
                    .font(.system(size: 14))
                    .foregroundColor(DossierTheme.ink)
            }

            fieldRow("数量") {
                HStack(spacing: 6) {
                    quantityValue
                    Text("股")
                        .font(DossierTheme.bodySmall())
                        .foregroundColor(DossierTheme.faint)
                        .fixedSize()
                }
            }

            fieldRow("价格") {
                textValue($price, numeric: true)
            }

            fieldRow("时间") {
                textValue($time, numeric: false)
            }

            fieldRow("备注") {
                textValue($note, numeric: false)
            }
        }
        .padding(.horizontal, 20)
    }

    private func fieldRow<Content: View>(_ label: String,
                                         @ViewBuilder value: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(DossierTheme.label())
                .foregroundColor(DossierTheme.faint)
                .frame(width: 66, alignment: .leading)
            value()
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1)
        }
    }

    /// 超长数量右对齐、单行不换行；缺失显示「—」；保存中锁定输入。
    @ViewBuilder
    private var quantityValue: some View {
        if phase == .missing {
            Text(DossierTheme.dash)
                .font(DossierTheme.number(14))
                .foregroundColor(DossierTheme.faint)
                .frame(maxWidth: .infinity, alignment: .trailing)
        } else if phase == .truncation {
            Text("1,234,567.89")
                .font(DossierTheme.number(14))
                .foregroundColor(DossierTheme.ink)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .lineLimit(1)
        } else {
            TextField("0", text: $qty)
                .font(DossierTheme.number(14))
                .foregroundColor(DossierTheme.ink)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .disabled(phase == .saving)
        }
    }

    @ViewBuilder
    private func textValue(_ binding: Binding<String>, numeric: Bool) -> some View {
        if phase == .missing {
            Text(DossierTheme.dash)
                .font(numeric ? DossierTheme.number(14) : .system(size: 13))
                .foregroundColor(DossierTheme.faint)
        } else {
            TextField(numeric ? "0" : "—", text: binding)
                .font(numeric ? DossierTheme.number(14) : .system(size: 13))
                .foregroundColor(DossierTheme.ink)
                .keyboardType(numeric ? .decimalPad : .default)
                .disabled(phase == .saving)
        }
    }

    // MARK: 六态说明

    @ViewBuilder
    private var stateBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            switch phase {
            case .normal:
                EmptyView()
            case .saving:
                Text("按钮 保存中… · 本地 已暂存草稿 · 输入 锁定")
                    .font(DossierTheme.bodySmall())
                    .foregroundColor(DossierTheme.ink2)
                Text("提交期间重复点击无效；退出页面草稿保留。")
                    .font(DossierTheme.number(9))
                    .foregroundColor(DossierTheme.faint)
            case .success:
                Text("归档 栏目 03 批次 02 · 时间 \(time.isEmpty ? DossierTheme.dash : time) · 同步 待同步 1")
                    .font(DossierTheme.bodySmall())
                    .foregroundColor(DossierTheme.ink2)
                Text("成功后回到所属栏目，不跳到独立流水页；轮次仍为 \(DossierPager.two(roundSeq))。")
                    .font(DossierTheme.number(9))
                    .foregroundColor(DossierTheme.faint)
                Color.clear.onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        dismiss()
                    }
                }
            case .failure:
                Text("网络不可用 · 已保留 · 队列待重试 1")
                    .font(DossierTheme.bodySmall())
                    .foregroundColor(DossierTheme.up)
                HStack(spacing: 18) {
                    Button("重试") { save() }
                    Button("留在表单") { phase = .normal }
                }
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.accent)
            case .truncation:
                Text("长数字右对齐不换行；长名称单行省略，T+0 标记仍紧跟其后不被截断吞掉。")
                    .font(DossierTheme.number(9))
                    .foregroundColor(DossierTheme.faint)
            case .missing:
                Text("字段缺失显示「—」，不填空字符串、不显示占位文案。")
                    .font(DossierTheme.number(9))
                    .foregroundColor(DossierTheme.faint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }

    // MARK: 归属

    private var attributionBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("归属 A · 买入 / 加仓 → 追加当前轮次")
                    .font(DossierTheme.label())
                    .foregroundColor(DossierTheme.accent)
                Text("归档位置 栏目 03 加减仓 · 批次 02 · 轮次 \(DossierPager.two(roundSeq)) · 进行中")
                    .font(DossierTheme.bodySmall())
                    .foregroundColor(DossierTheme.ink2)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("归属 B · 卖出 / 平仓 → 结案后自然进入下一轮")
                    .font(DossierTheme.label())
                    .foregroundColor(DossierTheme.accent)
                Text("归档位置 栏目 05 平仓 → 栏目 06 复盘结案 → 生成轮次 04")
                    .font(DossierTheme.bodySmall())
                    .foregroundColor(DossierTheme.ink2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }

    private var inputHint: some View {
        Text("数量 / 价格唤起数字键盘；时间唤起日期滚轮；备注为纯文本行。")
            .font(DossierTheme.number(9))
            .foregroundColor(DossierTheme.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 12)
    }

    // MARK: 动作与草稿

    private func save() {
        phase = .saving
        guard let planID = planID, planID > 0 else {
            phase = .failure
            return
        }
        let body = TradeBody(
            side: kind.side,
            qty: TJFormat.parseNumber(qty) ?? 0,
            price: TJFormat.parseNumber(price) ?? 0,
            fee: 0,
            tradedAt: time.isEmpty ? TJDate.minute(Date()) : time,
            note: note
        )
        Task {
            do {
                _ = try await api.addTrade(planID: planID, body: body)
                await MainActor.run {
                    clearDraft()
                    phase = .success
                }
            } catch {
                await MainActor.run { phase = .failure }
            }
        }
    }

    private var draftKey: String { return "tj.dossier.draft.\(symbol)" }

    private func loadDraft() {
        guard let raw = UserDefaults.standard.string(forKey: draftKey) else {
            qty = "100"
            price = "1492.00"
            time = "12-21 09:42"
            note = ""
            return
        }
        let parts = raw.components(separatedBy: "|")
        if parts.count >= 5 {
            qty = parts[0]
            price = parts[1]
            time = parts[2]
            note = parts[3]
            kind = RecordKind(rawValue: parts[4]) ?? .add
        }
    }

    private func saveDraft() {
        let raw = [qty, price, time, note, kind.rawValue].joined(separator: "|")
        UserDefaults.standard.set(raw, forKey: draftKey)
    }

    private func clearDraft() {
        UserDefaults.standard.removeObject(forKey: draftKey)
    }

    private func dismiss() {
        presentationMode.wrappedValue.dismiss()
    }
}
