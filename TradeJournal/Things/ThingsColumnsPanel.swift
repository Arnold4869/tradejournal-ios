import SwiftUI
import UIKit

// MARK: - 六栏展开面板（真实读取 + 改备注 / 删除 / 新增观察）

struct ThingsColumnsPanel: View {
    let symbol: String
    let name: String
    let market: String
    let dayTrade: Bool
    let roundSeq: Int
    let planID: Int?
    let columns: DossierColumns
    let api: APIClient
    let onChanged: () -> Void

    @State private var expanded: ColumnKey?
    @State private var rows: [ColumnItem] = []
    @State private var page = 1
    @State private var total = 0
    @State private var loading = false
    @State private var errorText: String?
    @State private var noteTarget: ColumnItem?
    @State private var noteDraft = ""
    @State private var addingObserve = false
    @State private var observeNote = ""
    @State private var observePrice = ""

    var body: some View {
        VStack(spacing: 0) {
            ForEach(ColumnKey.allCases) { key in
                columnRow(key)
                if expanded == key {
                    expandedContent(key)
                        .padding(.horizontal, ThingsMetric.hPad)
                        .padding(.bottom, 10)
                }
            }
        }
    }

    // MARK: 栏目行

    private func columnRow(_ key: ColumnKey) -> some View {
        Button {
            // 3.6.0：展开/收起是改状态。
            Haptics.select()
            if expanded == key {
                expanded = nil
            } else {
                expanded = key
                errorText = nil
                noteTarget = nil
                addingObserve = false
                rows = []
                page = 1
                total = 0
                if key == .entry || key == .adds || key == .observe || key == .close {
                    Task { await load(key, page: 1) }
                }
            }
        } label: {
            HStack(spacing: ThingsMetric.gap) {
                Circle()
                    .fill(ThingsTheme.accent)
                    .frame(width: 8, height: 8)
                    .frame(width: ThingsMetric.icon, height: ThingsMetric.icon)
                Text("\(key.index) \(key.title)")
                    .font(ThingsTheme.itemFont())
                    .foregroundColor(ThingsTheme.text)
                Spacer(minLength: 8)
                Text(ThingsColumnSummary.text(key: key, columns: columns))
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .lineLimit(1)
                Image(systemName: expanded == key ? "chevron.up" : "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(ThingsTheme.secondary)
            }
            .frame(minHeight: ThingsMetric.rowHeight)
            .padding(.horizontal, ThingsMetric.hPad)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func expandedContent(_ key: ColumnKey) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let errorText = errorText {
                Text(errorText)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.up)
            }
            switch key {
            case .thesis:
                thesisFields
            case .review:
                reviewFields
            case .observe:
                observeSection
            case .entry, .adds, .close:
                batchSection
            }
        }
        .padding(.top, 6)
    }

    // MARK: 立项 / 复盘

    private var thesisFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            ThingsFieldBlock(label: "立项原文", value: columns.thesis.text)
            ThingsFieldBlock(label: "失效条件", value: columns.thesis.invalidation)
            ThingsFieldBlock(label: "原文快照", value: columns.thesis.snapshot)
            if let at = columns.thesis.snapshotAt {
                ThingsFieldBlock(label: "快照时间", value: ThingsColumnSummary.shortTime(at))
            }
        }
    }

    private var reviewFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            ThingsFieldBlock(label: "执行记录", value: columns.review.executionNote)
            ThingsFieldBlock(label: "心理记录", value: columns.review.psychNote)
            ThingsFieldBlock(label: "复盘教训", value: columns.review.lesson)
            ThingsFieldBlock(label: "R 倍数", value: TJFormat.r(columns.review.rMultiple))
        }
    }

    // MARK: 成交批次

    private var sumQty: Double { return rows.compactMap { $0.qty }.reduce(0, +) }
    private var sumNotional: Double { return rows.compactMap { $0.notional }.reduce(0, +) }
    private var avgPrice: Double { return sumQty > 0 ? sumNotional / sumQty : 0 }

    private var batchSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            if loading {
                ProgressView()
                    .font(ThingsTheme.smallFont())
                    .padding(.vertical, 8)
            } else if rows.isEmpty {
                Text(ThingsTheme.dash)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(rows) { item in
                    batchRow(item)
                }
                if expanded == .adds {
                    HStack(spacing: 8) {
                        Text("累计")
                            .font(ThingsTheme.smallFont())
                            .foregroundColor(ThingsTheme.accent)
                        Spacer(minLength: 4)
                        Text("\(TJFormat.qty(sumQty)) 股 · 均价 \(TJFormat.price(avgPrice)) · 名义 \(TJFormat.num(sumNotional))")
                            .font(ThingsTheme.numberFont(12))
                            .foregroundColor(ThingsTheme.accent)
                    }
                    .padding(.vertical, 6)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(ThingsTheme.divider).frame(height: 1)
                    }
                }
            }
            noteEditor
            pager
        }
    }

    private func batchRow(_ item: ColumnItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(item.seq.map { ThingsRoundFormat.two($0) } ?? ThingsTheme.dash)
                .font(ThingsTheme.numberFont(11))
                .foregroundColor(ThingsTheme.secondary)
                .frame(width: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.sideLabel(item))
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.text)
                if let note = item.note, !note.isEmpty {
                    Text(note)
                        .font(ThingsTheme.tinyFont())
                        .foregroundColor(ThingsTheme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(TJFormat.qty(item.qty)) @ \(TJFormat.price(item.price))")
                    .font(ThingsTheme.numberFont(12))
                    .foregroundColor(ThingsTheme.text)
                Text(TJFormat.num(item.notional))
                    .font(ThingsTheme.numberFont(11))
                    .foregroundColor(ThingsTheme.secondary)
            }
            rowMenu(item, deleteLabel: "删除批次")
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            Rectangle().fill(ThingsTheme.divider).frame(height: 1)
        }
    }

    // MARK: 观察日志

    private var observeSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(addingObserve ? "收起" : "＋ 新增观察") {
                Haptics.select()
                addingObserve.toggle()
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(ThingsTheme.accent)
            .padding(.vertical, 6)

            if addingObserve {
                VStack(alignment: .leading, spacing: 10) {
                    ThingsTextFieldRow(label: "现价（可留空）", placeholder: "0",
                                       text: $observePrice, keyboard: .decimalPad)
                    ThingsTextFieldRow(label: "观察内容", placeholder: "写点什么", text: $observeNote)
                    Button("保存观察") {
                        Haptics.commit()
                        Task { await addObserve() }
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(ThingsTheme.accent)
                }
                .padding(.bottom, 10)
            }

            if loading {
                ProgressView()
                    .padding(.vertical, 8)
            } else if rows.isEmpty {
                Text(ThingsTheme.dash)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(rows) { item in
                    observeRow(item)
                }
            }
            noteEditor
            pager
        }
    }

    private func observeRow(_ item: ColumnItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(ThingsColumnSummary.shortTime(item.at)) · 现价 \(TJFormat.price(item.price))")
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
                Text(item.note?.isEmpty == false ? (item.note ?? ThingsTheme.dash) : ThingsTheme.dash)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            rowMenu(item, deleteLabel: "删除观察")
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            Rectangle().fill(ThingsTheme.divider).frame(height: 1)
        }
    }

    private func rowMenu(_ item: ColumnItem, deleteLabel: String) -> some View {
        Menu {
            Button("复制价格") {
                Haptics.tap()
                if let price = item.price {
                    UIPasteboard.general.string = TJFormat.price(price)
                }
            }
            Button("改备注") {
                Haptics.tap()
                noteTarget = item
                noteDraft = item.note ?? ""
            }
            Button(role: .destructive) {
                Haptics.commit()
                Task { await delete(item) }
            } label: {
                Text(deleteLabel)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(ThingsTheme.secondary)
                // 3.6.0：命中区 28→32（下限 30）。
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private var noteEditor: some View {
        if let target = noteTarget {
            VStack(alignment: .leading, spacing: 8) {
                // 3.4.0：统一的单行输入（白底 + 一条细线），不再是灰底圆角块。
                ThingsTextFieldRow(label: "备注", placeholder: "给这一条写备注", text: $noteDraft)
                HStack(spacing: 14) {
                    Button("保存") {
                        Haptics.commit()
                        Task { await saveNote(target, noteDraft) }
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(ThingsTheme.accent)
                    Button("取消") {
                        Haptics.select()
                        noteTarget = nil
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(ThingsTheme.secondary)
                }
            }
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private var pager: some View {
        if total > 50 {
            let pageCount = max(1, (total + 49) / 50)
            HStack(spacing: 14) {
                Button("‹ 上一页") {
                    Haptics.select()
                    Task { await load(expanded ?? .entry, page: max(1, page - 1)) }
                }
                .disabled(page <= 1)
                Text("\(page) / \(pageCount)")
                    .font(ThingsTheme.numberFont(12))
                    .foregroundColor(ThingsTheme.secondary)
                Button("下一页 ›") {
                    Haptics.select()
                    Task { await load(expanded ?? .entry, page: min(pageCount, page + 1)) }
                }
                .disabled(page >= pageCount)
            }
            .font(ThingsTheme.smallFont())
            .foregroundColor(ThingsTheme.accent)
            .padding(.vertical, 8)
        }
    }

    private static func sideLabel(_ item: ColumnItem) -> String {
        if let seq = item.seq, seq == 1 { return "建仓" }
        if item.side == "sell" { return "减仓" }
        return "加仓"
    }

    // MARK: 读取与写入

    private func load(_ key: ColumnKey, page targetPage: Int) async {
        guard key == .entry || key == .adds || key == .observe || key == .close else { return }
        await MainActor.run {
            loading = true
            errorText = nil
        }
        do {
            let response = try await api.dossierColumnItems(
                symbol: symbol, name: key.rawValue, page: targetPage, pageSize: 50)
            await MainActor.run {
                rows = response.items
                total = response.total
                page = response.page
                loading = false
            }
        } catch {
            await MainActor.run {
                loading = false
                errorText = thingsErrorText(error)
            }
        }
    }

    private func resolveWatchID() async throws -> Int {
        let list = try await api.watches()
        if let found = list.first(where: { $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame }) {
            return found.id
        }
        let body = WatchBody(
            symbol: symbol, name: name, market: ThingsMarket.normal(market), direction: "long",
            thesis: "", watchLow: nil, watchHigh: nil, triggerCondition: "",
            priority: 1, notes: "", strategyID: nil, dayTrade: false
        )
        let created = try await api.createWatch(body)
        return created.id
    }

    private func addObserve() async {
        let text = observeNote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            errorText = "请填写观察内容"
            return
        }
        do {
            let watchID = try await resolveWatchID()
            let price = TJFormat.parseNumber(observePrice)
            let body = WatchLogBody(date: TJDate.day(Date()), price: price, note: text)
            _ = try await api.addWatchLog(id: watchID, body: body)
            await MainActor.run {
                observeNote = ""
                observePrice = ""
                addingObserve = false
            }
            onChanged()
            await load(.observe, page: page)
        } catch {
            await MainActor.run {
                errorText = thingsErrorText(error)
            }
        }
    }

    private func saveNote(_ item: ColumnItem, _ text: String) async {
        guard let key = expanded else { return }
        do {
            switch key {
            case .observe:
                guard let watchID = item.watchID, let recordID = item.recordID else {
                    await MainActor.run { errorText = "这条观察缺少记录 ID，请刷新后重试" }
                    return
                }
                let date = item.at.map { String($0.prefix(10)) } ?? TJDate.day(Date())
                let body = WatchLogBody(date: date, price: item.price, note: text)
                _ = try await api.updateWatchLog(watchID: Int(watchID), logID: Int(recordID), body: body)
            case .entry, .adds, .close:
                guard let planID = planID, let recordID = item.recordID else {
                    await MainActor.run { errorText = "这笔成交缺少记录 ID，请刷新后重试" }
                    return
                }
                let body = TradeBody(
                    side: item.side ?? "buy", qty: item.qty ?? 0, price: item.price ?? 0,
                    fee: 0, tradedAt: item.at ?? TJDate.minute(Date()), note: text
                )
                _ = try await api.updateTrade(planID: planID, tradeID: Int(recordID), body: body)
            default:
                return
            }
            await MainActor.run { noteTarget = nil }
            onChanged()
            await load(key, page: page)
        } catch {
            await MainActor.run {
                errorText = thingsErrorText(error)
            }
        }
    }

    private func delete(_ item: ColumnItem) async {
        guard let key = expanded else { return }
        do {
            switch key {
            case .observe:
                guard let watchID = item.watchID, let recordID = item.recordID else {
                    await MainActor.run { errorText = "这条观察缺少记录 ID，请刷新后重试" }
                    return
                }
                _ = try await api.deleteWatchLog(watchID: Int(watchID), logID: Int(recordID))
            case .entry, .adds, .close:
                guard let planID = planID, let recordID = item.recordID else {
                    await MainActor.run { errorText = "这笔成交缺少记录 ID，请刷新后重试" }
                    return
                }
                _ = try await api.deleteTrade(planID: planID, tradeID: Int(recordID))
            default:
                return
            }
            onChanged()
            await load(key, page: page)
        } catch {
            await MainActor.run {
                errorText = thingsErrorText(error)
            }
        }
    }
}
