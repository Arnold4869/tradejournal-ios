import SwiftUI

/// Position sizing on the client, used only for the live preview while typing.
///
/// The authoritative number comes back from the server on save (`Plan.size`),
/// and this must agree with it — including the rounding and the refusals.
/// The two exist together because a user typing a stop price wants to see the
/// share count move without waiting for a round trip, but the page must never
/// claim a size the journal does not record.
enum PositionMath {
    struct Input {
        var accountSize: Double?
        var riskPct: Double?
        var entry: Double?
        var stop: Double?
    }

    struct Result {
        var ok: Bool
        var reason: String
        var entry: Double
        var stop: Double
        var riskAmount: Double
        var perShareRisk: Double
        var qty: Double
        var notional: Double
        var accountPct: Double
        var overAccount: Bool

        static let empty = Result(ok: false, reason: "", entry: 0, stop: 0, riskAmount: 0,
                                  perShareRisk: 0, qty: 0, notional: 0, accountPct: 0,
                                  overAccount: false)
    }

    /// Mirrors internal/position.Calc: shares = capital × risk% ÷ |entry − stop|,
    /// rounded down, so the whole position can never lose more than the budget.
    static func calc(_ input: Input) -> Result {
        guard let account = input.accountSize, account > 0 else {
            return missing("填写账户本金后才能算数量")
        }
        guard let risk = input.riskPct, risk > 0 else {
            return missing("填写单笔风险（占账户 %）后才能算数量")
        }
        guard let stop = input.stop, stop > 0 else {
            return missing("填写止损价后才能算数量")
        }
        guard let entry = input.entry, entry > 0 else {
            return missing("买点里没有可用的价格，请直接填数字（如 970）")
        }
        let perShare = abs(entry - stop)
        if perShare < 1e-9 {
            return missing("止损价与入场价相同，风险为 0，无法计算数量")
        }
        let budget = account * risk / 100
        let qty = floor(budget / perShare)
        guard qty >= 1 else {
            return missing("单笔风险金额不够买 1 股（每股风险 \(TJFormat.price(perShare)) 元，风险预算 \(TJFormat.price(budget)) 元）")
        }
        let notional = qty * entry
        return Result(ok: true, reason: "", entry: entry, stop: stop,
                      riskAmount: budget, perShareRisk: perShare, qty: qty,
                      notional: notional, accountPct: notional / account * 100,
                      overAccount: notional > account)
    }

    /// Adapter for a server-computed `PlanSize`, so a saved plan renders
    /// through exactly the same view as the live preview.
    static func from(_ size: PlanSize) -> Result {
        return Result(ok: size.ok, reason: size.reason, entry: size.entry, stop: size.stop,
                      riskAmount: size.riskAmount, perShareRisk: size.perShareRisk,
                      qty: size.qty, notional: size.notional, accountPct: size.accountPct,
                      overAccount: size.overAccount)
    }

    private static func missing(_ reason: String) -> Result {
        var r = Result.empty
        r.reason = reason
        return r
    }

    /// Splits a computed size across staged entries.
    ///
    /// A total below 100% is allowed and meaningful — the unsplit part is cash
    /// kept in reserve. Above 100% is not, so the target is capped and the
    /// last batch absorbs only rounding, never a deliberate gap.
    static func batchQty(total: Double, ratios: [Double]) -> [Double] {
        let positive = ratios.map { max(0, $0) }
        let sum = positive.reduce(0, +)
        guard total > 0, !positive.isEmpty, sum > 0 else {
            return positive.map { _ in 0 }
        }
        let target = floor(total * min(sum, 100) / 100)
        var out = [Double](repeating: 0, count: positive.count)
        var used = 0.0
        let lastIndex = positive.indices.filter { positive[$0] > 0 }.last
        for i in positive.indices {
            let r = positive[i]
            if r <= 0 { continue }
            if i == lastIndex {
                out[i] = max(0, target - used)
            } else {
                let q = floor(total * r / 100)
                out[i] = q
                used += q
            }
        }
        return out
    }

    /// Pulls an entry price out of free text.
    ///
    /// Decimals win over integers because prose carries periods as integers
    /// ("20 日线", "3 根阳线") while prices almost always carry a decimal
    /// ("3.05", "4.078") — taking the first integer would size the trade off a
    /// moving-average period.
    static func parseEntry(_ text: String) -> Double? {
        var decimals: [Double] = []
        var integers: [Double] = []
        var current = ""
        for ch in text + " " {
            if ch.isNumber || ch == "." {
                current.append(ch)
                continue
            }
            if !current.isEmpty {
                if let v = Double(current), v > 0 {
                    if current.contains(".") { decimals.append(v) } else { integers.append(v) }
                }
                current = ""
            }
        }
        let pick = decimals.isEmpty ? integers : decimals
        guard let first = pick.first else { return nil }
        if pick.count == 1 { return first }
        // Average the first two so "3.05-3.10" sizes at 3.075 instead of the
        // edge of the band; more than two candidates are trailing notes.
        return (first + pick[1]) / 2
    }
}

/// The position block on a plan: share count, the arithmetic behind it, and the
/// staged entries. Reads `PlanSize` from the server when available and falls
/// back to the local preview for unsaved form state.
struct PositionCard: View {
    @Environment(\.theme) private var theme

    var size: PositionMath.Result
    var batches: [PlanBatch]
    var accountSize: Double?
    var riskPct: Double?
    var compact: Bool = false

    var body: some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("仓位")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(theme.ink3)
                    Spacer(minLength: 0)
                    if size.ok {
                        Text("\(TJFormat.qty(size.qty)) 股")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(theme.accent.opacity(0.12)))
                    }
                }

                if size.ok {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(TJFormat.qty(size.qty))
                            .font(.system(size: 26, weight: .semibold, design: .monospaced))
                            .foregroundColor(theme.ink)
                        Text("股")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(theme.ink2)
                        Spacer(minLength: 0)
                    }
                    Text("按 \(TJFormat.price(size.entry)) 买入约 \(TJFormat.money(size.notional)) 元，占本金 \(TJFormat.num(size.accountPct))%")
                        .font(.system(size: 12))
                        .foregroundColor(theme.ink2)
                    if !compact {
                        Text("最多亏 \(TJFormat.money(size.riskAmount)) 元（本金 \(TJFormat.money(accountSize)) × \(TJFormat.num(riskPct))%）· 每股风险 \(TJFormat.price(size.perShareRisk)) 元（\(TJFormat.price(size.entry)) − \(TJFormat.price(size.stop))）")
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if size.overAccount {
                        Text("建仓金额超过账户本金。期货这类带杠杆的是正常的；现货请检查本金或止损是否填错。")
                            .font(.system(size: 11))
                            .foregroundColor(theme.up)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !batches.isEmpty {
                        Hairline()
                        Text("分批建仓")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.ink3)
                        ForEach(Array(batches.enumerated()), id: \.offset) { pair in
                            batchLine(pair.element)
                        }
                    }
                } else if !size.reason.isEmpty {
                    Text(size.reason)
                        .font(.system(size: 12))
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func batchLine(_ b: PlanBatch) -> some View {
        HStack(spacing: 8) {
            Text(TJFormat.price(b.price))
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(theme.ink)
                .frame(width: 70, alignment: .leading)
            Text("\(TJFormat.num(b.ratio))%")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.ink3)
                .frame(width: 46, alignment: .leading)
            Text("\(TJFormat.qty(b.qty)) 股")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(theme.ink)
            Spacer(minLength: 0)
            Text("\(TJFormat.money(b.amount))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.ink3)
        }
        .contentShape(Rectangle())
    }
}
