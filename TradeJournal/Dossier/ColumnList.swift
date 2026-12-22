import SwiftUI

// MARK: - 六栏列表（H1 / H3）
//
// 六栏永远存在。空栏内容显示「—」，标题照常；单条一行摘要；
// 多条给摘要 + 「展开 N 条」进入 ColumnDetail。

struct ColumnRowVM: Identifiable {
    let key: ColumnKey
    let summary: String
    let note: String?
    let count: Int

    var id: String { return key.rawValue }
    var isEmpty: Bool { return count == 0 }
}

struct ColumnList: View {
    let columns: DossierColumns
    var onOpen: (ColumnKey) -> Void

    private var rows: [ColumnRowVM] {
        return Self.viewModels(from: columns)
    }

    var body: some View {
        VStack(spacing: 0) {
            DossierSectionTitle(title: "档案栏目", note: "6 栏固定 · 空栏以 — 标记")

            VStack(spacing: 0) {
                ForEach(rows) { row in
                    rowView(row)
                        .overlay(alignment: .bottom) {
                            DossierTheme.line.frame(height: 1)
                        }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func rowView(_ row: ColumnRowVM) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(row.key.index)
                .font(DossierTheme.number(9))
                .foregroundColor(DossierTheme.faint)
                .frame(width: 24, alignment: .leading)

            Text(row.key.title)
                .font(.system(size: 11))
                .foregroundColor(DossierTheme.ink2)
                .frame(width: 62, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.summary)
                    .font(row.isEmpty ? DossierTheme.number(12) : DossierTheme.bodySmall())
                    .foregroundColor(row.isEmpty ? DossierTheme.faint : DossierTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let note = row.note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundColor(DossierTheme.faint)
                        .lineLimit(1)
                }

                if row.count >= 2 {
                    Button("展开 \(row.count) 条") { onOpen(row.key) }
                        .font(DossierTheme.number(10))
                        .foregroundColor(DossierTheme.accent)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture {
            // 六栏固定，空栏（—）点进去也要能看到栏目页，不能「点下去没反应」。
            onOpen(row.key)
        }
    }

    // MARK: 摘要计算

    static func viewModels(from c: DossierColumns) -> [ColumnRowVM] {
        return ColumnKey.allCases.map { key in
            let count = c.itemCount(key)
            var summary = DossierTheme.dash
            var note: String? = nil

            switch key {
            case .thesis:
                if !c.thesis.text.isEmpty {
                    summary = c.thesis.text
                    if !c.thesis.invalidation.isEmpty {
                        note = "失效 \(c.thesis.invalidation)"
                    }
                }

            case .entry:
                if let t = c.entry.trades.first {
                    summary = "\(shortTime(t.at)) · \(TJFormat.qty(t.qty)) 股 @ \(TJFormat.price(t.price))"
                    if c.entry.trades.count > 1 {
                        note = "展开 \(c.entry.trades.count) 条"
                    }
                }

            case .adds:
                if !c.adds.batches.isEmpty {
                    summary = "\(c.adds.batches.count) 批 · 累计 \(TJFormat.qty(c.adds.totalQty)) 股"
                    var parts: [String] = []
                    parts.append("均价 \(TJFormat.price(c.adds.avgPrice))")
                    if c.adds.batches.count >= 2 {
                        parts.append("展开 \(c.adds.batches.count) 条")
                    }
                    note = parts.joined(separator: " · ")
                }

            case .observe:
                if let log = c.observe.logs.first {
                    summary = "\(c.observe.logs.count) 条 · 最近 \(shortTime(log.at)) · 现价 \(TJFormat.price(log.price))"
                    if c.observe.logs.count > 1 {
                        note = "展开 \(c.observe.logs.count) 条"
                    }
                }

            case .close:
                if let at = c.close.closedAt, !at.isEmpty {
                    summary = "\(shortTime(at)) · 已实现 \(TJFormat.signedMoney(c.close.realized))"
                    if c.close.trades.count > 1 {
                        note = "展开 \(c.close.trades.count) 条"
                    }
                }

            case .review:
                if c.review.rMultiple != nil || !c.review.lesson.isEmpty {
                    summary = c.review.lesson.isEmpty
                        ? TJFormat.r(c.review.rMultiple)
                        : c.review.lesson
                    if c.review.rMultiple != nil {
                        note = TJFormat.r(c.review.rMultiple)
                    }
                }
            }

            return ColumnRowVM(key: key, summary: summary, note: note, count: count)
        }
    }

    /// "2026-12-19T09:42:00" → "12-19 09:42"；读不出来就给「—」。
    static func shortTime(_ text: String?) -> String {
        guard let text = text, !text.isEmpty else { return DossierTheme.dash }
        if text.count >= 16 {
            let head = String(text.prefix(16))
            let parts = head.split(separator: "T")
            if parts.count == 2 {
                let day = parts[0].dropFirst(5)
                return "\(day) \(parts[1])"
            }
        }
        if text.count >= 5 {
            return String(text.suffix(5))
        }
        return text
    }
}
