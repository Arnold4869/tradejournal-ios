import SwiftUI
import UIKit

// MARK: - 栏目展开（H3）
//
// 多条栏目从这里看批次台账 / 观察日志 / 平仓成交。
// 批次行长按用 .contextMenu 就地弹菜单，不进详情页。

struct ColumnDetail: View {
    let symbol: String
    let name: String
    let dayTrade: Bool
    let roundSeq: Int
    let key: ColumnKey
    let columns: DossierColumns
    let api: APIClient

    @State private var rows: [ColumnItem] = []
    @State private var page = 1
    @State private var total = 0
    @State private var seeded = false
    @State private var noteTarget: ColumnItem?
    @State private var noteDraft = ""

    var body: some View {
        ScrollView {
            header

            DossierSectionTitle(title: sectionTitle, note: sectionNote)

            VStack(spacing: 0) {
                switch key {
                case .adds:
                    batchTable
                    positionFields
                case .entry, .close:
                    batchTable
                case .observe:
                    observeList
                case .review:
                    reviewFields
                case .thesis:
                    thesisFields
                }
            }
            .padding(.horizontal, 20)

            if total > 50 {
                pager
            }

            emptyColumnsBlock
        }
        .background(DossierTheme.paper)
        .onAppear {
            if !seeded {
                rows = columns.items(for: key)
                total = rows.count
                seeded = true
                Task { await load(page) }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("COLUMN \(key.index) · \(symbol)")
                .font(DossierTheme.kicker())
                .foregroundColor(DossierTheme.faint)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(key.title)
                    .font(DossierTheme.title())
                    .foregroundColor(DossierTheme.ink)
                HStack(spacing: 5) {
                    Text(name)
                        .font(.system(size: 15, design: .serif))
                        .foregroundColor(DossierTheme.ink)
                    DossierMarketBadge(dayTrade: dayTrade)
                }
            }
            .padding(.top, 5)

            Text(subtitle)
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

    private var subtitle: String {
        switch key {
        case .thesis:
            return "立项原文 · 失效条件 · 快照"
        case .entry:
            return "轮次 \(DossierPager.two(roundSeq)) · \(rows.count) 笔首建"
        case .adds:
            return "轮次 \(DossierPager.two(roundSeq)) · \(rows.count) 批 · 累计 \(TJFormat.qty(sumQty)) 股 · 均价 \(TJFormat.price(avgPrice))"
        case .observe:
            return "\(rows.count) 条 · 按时间倒序"
        case .close:
            return "轮次 \(DossierPager.two(roundSeq)) · 已实现 \(TJFormat.signedMoney(columns.close.realized))"
        case .review:
            return "轮次 \(DossierPager.two(roundSeq)) · \(TJFormat.r(columns.review.rMultiple))"
        }
    }

    private var sectionTitle: String {
        switch key {
        case .thesis: return "立项原文"
        case .entry: return "建仓明细"
        case .adds: return "批次台账"
        case .observe: return "观察日志"
        case .close: return "平仓成交"
        case .review: return "复盘正文"
        }
    }

    private var sectionNote: String {
        switch key {
        case .adds: return "多条 · 按批次序号"
        case .observe: return "\(rows.count) 条 · 长按复制"
        default: return "\(rows.count) 条"
        }
    }

    // MARK: 批次台账

    private var sumQty: Double { return rows.compactMap { $0.qty }.reduce(0, +) }
    private var sumNotional: Double { return rows.compactMap { $0.notional }.reduce(0, +) }
    private var avgPrice: Double { return sumQty > 0 ? sumNotional / sumQty : 0 }

    private var batchTable: some View {
        VStack(spacing: 0) {
            batchHeader
            ForEach(rows) { item in
                batchRow(item)
            }
            batchSummaryRow
        }
    }

    private var batchHeader: some View {
        HStack(spacing: 6) {
            Text("批").font(DossierTheme.number(9)).frame(width: 20, alignment: .leading)
            Text("方向").font(.system(size: 9)).frame(maxWidth: .infinity, alignment: .leading)
            Text("数量").font(DossierTheme.number(9)).frame(width: 54, alignment: .trailing)
            Text("价格").font(DossierTheme.number(9)).frame(width: 68, alignment: .trailing)
            Text("名义").font(DossierTheme.number(9)).frame(width: 62, alignment: .trailing)
        }
        .foregroundColor(DossierTheme.faint)
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1)
        }
    }

    private func batchRow(_ item: ColumnItem) -> some View {
        HStack(spacing: 6) {
            Text(item.seq.map { DossierPager.two($0) } ?? DossierTheme.dash)
                .font(DossierTheme.number(9))
                .frame(width: 20, alignment: .leading)
            Text(Self.sideLabel(item))
                .font(.system(size: 11))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(TJFormat.qty(item.qty))
                .font(DossierTheme.number(10.5))
                .frame(width: 54, alignment: .trailing)
            Text(TJFormat.price(item.price))
                .font(DossierTheme.number(10.5))
                .frame(width: 68, alignment: .trailing)
            Text(TJFormat.num(item.notional))
                .font(DossierTheme.number(10.5))
                .frame(width: 62, alignment: .trailing)
        }
        .foregroundColor(DossierTheme.ink)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1)
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button("复制价格") {
                if let price = item.price {
                    UIPasteboard.general.string = TJFormat.price(price)
                }
            }
            Button("改备注") {
                noteTarget = item
                noteDraft = item.note ?? ""
            }
            Button("删除批次") {
                rows.removeAll { $0.id == item.id }
            }
        }
    }

    private var batchSummaryRow: some View {
        HStack(spacing: 6) {
            Text("Σ").font(DossierTheme.number(9)).frame(width: 20, alignment: .leading)
            Text("累计").font(.system(size: 11)).frame(maxWidth: .infinity, alignment: .leading)
            Text(TJFormat.qty(sumQty)).font(DossierTheme.number(10.5)).frame(width: 54, alignment: .trailing)
            Text(TJFormat.price(avgPrice)).font(DossierTheme.number(10.5)).frame(width: 68, alignment: .trailing)
            Text(TJFormat.num(sumNotional)).font(DossierTheme.number(10.5)).frame(width: 62, alignment: .trailing)
        }
        .foregroundColor(DossierTheme.accent)
        .fontWeight(.semibold)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1)
        }
    }

    private static func sideLabel(_ item: ColumnItem) -> String {
        if let seq = item.seq, seq == 1 { return "建仓" }
        if item.side == "sell" { return "减仓" }
        return "加仓"
    }

    @ViewBuilder
    private var noteEditor: some View {
        if let target = noteTarget {
            HStack(spacing: 8) {
                TextField("备注", text: $noteDraft)
                    .font(DossierTheme.bodySmall())
                    .textFieldStyle(.plain)
                Button("保存") {
                    if let idx = rows.firstIndex(where: { $0.id == target.id }) {
                        rows[idx].note = noteDraft
                    }
                    noteTarget = nil
                }
                .font(DossierTheme.number(11))
                .foregroundColor(DossierTheme.accent)
            }
            .padding(.vertical, 8)
        }
    }

    private var positionFields: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("仓位").font(DossierTheme.number(10)).foregroundColor(DossierTheme.faint)
                Text("\(TJFormat.qty(sumQty)) 股 · 名义 \(TJFormat.num(sumNotional)) · 风险额 \(DossierTheme.dash) / 上限 \(DossierTheme.dash)")
                    .font(DossierTheme.bodySmall())
                    .foregroundColor(DossierTheme.ink2)
            }
            noteEditor
        }
        .padding(.top, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 观察日志

    private var observeList: some View {
        VStack(spacing: 0) {
            ForEach(rows) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ColumnList.shortTime(item.at)) · 现价 \(TJFormat.price(item.price))")
                        .font(DossierTheme.number(9))
                        .foregroundColor(DossierTheme.faint)
                    Text(item.note ?? DossierTheme.dash)
                        .font(DossierTheme.bodySmall())
                        .foregroundColor(DossierTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) {
                    DossierTheme.line.frame(height: 1)
                }
            }
        }
    }

    // MARK: 立项 / 复盘

    private var thesisFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            fieldBlock(label: "立项原文", value: columns.thesis.text)
            fieldBlock(label: "失效条件", value: columns.thesis.invalidation)
            fieldBlock(label: "原文快照", value: columns.thesis.snapshot)
            if let at = columns.thesis.snapshotAt {
                fieldBlock(label: "快照时间", value: ColumnList.shortTime(at))
            }
        }
        .padding(.top, 6)
    }

    private var reviewFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            fieldBlock(label: "执行记录", value: columns.review.executionNote)
            fieldBlock(label: "心理记录", value: columns.review.psychNote)
            fieldBlock(label: "复盘教训", value: columns.review.lesson)
            fieldBlock(label: "R 倍数", value: TJFormat.r(columns.review.rMultiple))
        }
        .padding(.top, 6)
    }

    private func fieldBlock(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(DossierTheme.label())
                .foregroundColor(DossierTheme.faint)
            Text(value.isEmpty ? DossierTheme.dash : value)
                .font(DossierTheme.bodySmall())
                .foregroundColor(value.isEmpty ? DossierTheme.faint : DossierTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 空栏并列

    private var emptyColumnsBlock: some View {
        VStack(spacing: 0) {
            DossierSectionTitle(title: "空栏并列", note: "不以空白消失")
            VStack(spacing: 0) {
                ForEach(ColumnKey.allCases) { k in
                    HStack(spacing: 8) {
                        Text(k.index).font(DossierTheme.number(9)).foregroundColor(DossierTheme.faint).frame(width: 24, alignment: .leading)
                        Text(k.title).font(.system(size: 11)).foregroundColor(DossierTheme.ink2).frame(width: 62, alignment: .leading)
                        Text(columns.itemCount(k) == 0 ? DossierTheme.dash : "有内容")
                            .font(DossierTheme.number(11))
                            .foregroundColor(columns.itemCount(k) == 0 ? DossierTheme.faint : DossierTheme.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8)
                    .overlay(alignment: .bottom) {
                        DossierTheme.line.frame(height: 1)
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    // MARK: 分页 / 加载

    private var pager: some View {
        HStack {
            Text("\(DossierPager.label(page: page, pageSize: 50, total: total)) · 下一页 ›")
                .font(DossierTheme.number(9))
                .foregroundColor(DossierTheme.faint)
            Spacer(minLength: 6)
            Button("‹") { Task { await load(page - 1) } }
                .disabled(page <= 1)
            Button("下一页 ›") { Task { await load(page + 1) } }
                .disabled(page >= DossierPager.pageCount(total: total, pageSize: 50))
        }
        .font(DossierTheme.number(10))
        .foregroundColor(DossierTheme.accent)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func load(_ targetPage: Int) async {
        let capped = max(1, min(DossierPager.pageCount(total: max(total, 1), pageSize: 50), targetPage))
        do {
            let response = try await api.dossierColumnItems(
                symbol: symbol, name: key.rawValue, page: capped, pageSize: 50)
            if !response.items.isEmpty {
                rows = response.items
                total = response.total
                page = response.page
            }
        } catch {
            // 接口尚未上线时保留 columns 接口带回来的数据，不把页面打成错误页。
        }
    }
}
