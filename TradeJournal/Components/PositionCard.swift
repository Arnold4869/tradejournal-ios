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

    /// 1.18.0：缺本金时给的入口。nil = 调用方没有「就地改本金」的能力
    /// （例如只读场景），此时只显示一句说明、不显示按钮。
    ///
    /// 老板原话「现在你必须输入全部本金，本金我在哪里输入？你也没说，
    /// 也不知道在哪输入现在」——原来这里只有一句「填写账户本金后才能算
    /// 数量」，没有入口。现在提示行旁边直接给一个「填本金」按钮，
    /// 点开的就是详情页那一格用的**同一个**输入框（`AccountSizeSheet`）。
    var onEditAccountSize: (() -> Void)? = nil

    var body: some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 10) {
                // 1.18.0：原来这里右侧还有一个「12,300 股」的胶囊，而下面
                // 大字又是同一个数字——同一张卡里同一个数出现两次，眼睛会
                // 先怀疑它们是不是两个不同的量。股数只留在下面的大字里，
                // 这一行回到纯标题。
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("仓位")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(theme.ink3)
                    Spacer(minLength: 0)
                }

                if size.ok {
                    // 1.18.0 层次重排（老板「仓位那部分就是可以优化一下」）：
                    //   第一行  买 12,300 股（大字）+ 占本金 41.2%
                    //   第二行  买入约 73,800 元 · 按 6.00 元
                    //   第三行  风险明细（最多亏 … · 每股风险 …）
                    // 原来股数 26pt + 股数/占比/金额挤在同一句 12pt 里，
                    // 三个数字一样重，一眼抓不到「买多少」。
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("买")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(theme.ink2)
                        Text(TJFormat.qty(size.qty))
                            .font(.system(size: 20, weight: .semibold, design: .monospaced))
                            .foregroundColor(theme.ink)
                        Text("股")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(theme.ink2)
                        Spacer(minLength: 8)
                        accountPctLabel
                    }
                    Text("买入约 \(TJFormat.money(size.notional)) 元 · 按 \(TJFormat.price(size.entry)) 元")
                        .font(.system(size: 13))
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
                    missingBlock
                }
            }
        }
    }

    /// 第一行右侧的「占本金 41.2%」。
    ///
    /// `overAccount` 时改用 `theme.up`（涨红 = 警示）并追加「超出本金」——
    /// 这是风险提示，不能只靠下面那段灰字。数值本身仍用等宽体，
    /// 与旁边的大字股数对齐同一套字形。
    private var accountPctLabel: some View {
        let color: Color = size.overAccount ? theme.up : theme.ink2
        return HStack(spacing: 4) {
            // 用 pct 而不是 num：占比要固定一位小数（41.2%），
            // num 会把 41.0 印成「41」、把 41.25 印成「41.25」，宽度会跳。
            Text("占本金 \(TJFormat.pct(size.accountPct))")
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(color)
            if size.overAccount {
                Text("超出本金")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(theme.up)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(theme.up.opacity(0.12)))
            }
        }
        .lineLimit(1)
    }

    /// 缺数据时的提示 + 「填本金」入口。
    ///
    /// 文案分两种：
    /// - 服务端明确说缺本金（`accountSize == nil`）：说明要填什么；
    /// - 缺的是别的东西（风险 / 止损 / 买点）：原样显示服务端给的原因，
    ///   但**仍然给「填本金」按钮**——老板在这一块里找不到入口是主线问题，
    ///   不该因为当前缺的是止损就又把入口藏起来。
    ///
    /// VStack 的子视图数量在两种状态下都是「提示行 + 按钮」两项（没有回调
    /// 时是「提示行」一项），不会出现 1.16.0 那种因为条件渲染而高度跳变。
    private var missingBlock: some View {
        let missingAccount = accountSize == nil || (accountSize ?? 0) <= 0
        return VStack(alignment: .leading, spacing: 8) {
            Text(missingAccount
                 ? "填写账户本金后才能算数量。"
                 : size.reason)
                .font(.system(size: 12))
                .foregroundColor(theme.ink3)
                .fixedSize(horizontal: false, vertical: true)
            if missingAccount, let onEditAccountSize = onEditAccountSize {
                Button(action: {
                    Haptics.tap()
                    onEditAccountSize()
                }) {
                    Text("填本金")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(theme.accent)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityLabel("填写账户本金")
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

// MARK: - 账户本金输入（1.18.0）

/// 账户本金的小输入框。**一个组件、三处复用**：详情页「计划参数」那一格、
/// 仓位卡缺本金时的「填本金」按钮、以及关注详情的同一格。
///
/// 为什么用 sheet 而不是 Alert + TextField：
/// - iOS 16 的 `Alert` 支持 `TextField`，但**数字键盘在 Alert 里会被系统
///   的按钮条挤掉一截**，而且输入错误（负数 / 0 / 非数字 / 超大值）时
///   没有地方显示原因——只能把 Alert 关掉再弹一个，体验很糟；
/// - sheet 里可以放一行说明 + 一行错误提示 + 取消/保存两个明确出口，
///   四种错误（空、非数字、≤0、≥1e13）都在原地给出原因，不静默失败。
///
/// 校验规则与 `PlanEditView.save()` 里那条**完全一致**（必须 > 0，
/// 留空表示「这个计划不填本金」），避免同一个数字在两个入口里结论不同。
///
/// 写回走 `PATCH /api/v1/plans/{id}`，只带 `account_size` 一个字段：
/// 服务端 `apiPlanBody` 的指针字段语义是「没传就不动」，所以这次写入
/// 不会顺手改掉买点 / 止损 / 理由——这正是「不进编辑页直接改本金」能成立的
/// 前提（`PlanPatchBody` 的 thesis / invalidation / worst_case 是必填的
/// 非可选字段，这里原样回传计划里已有的值，保证语义仍是「不改」）。
struct AccountSizeSheet: View {
    @Environment(\.theme) private var theme

    /// 当前计划的本金。nil = 还没填。
    var current: Double?
    /// 保存：参数是要写入的值（> 0，已校验），**等请求结束才返回**。
    ///
    /// 返回 nil = 成功（本视图自己关掉），返回字符串 = 失败原因（原地显示，
    /// 不关视图，用户可以直接改数字重试）。
    ///
    /// 为什么做成 async 而不是「同步回调 + 立刻关掉」：同步版会在请求
    /// 还在飞的时候就关掉 sheet，`onDismiss` 里的 `reload()` 于是和 PATCH
    /// 抢同一个计划——如果 reload 的响应在 PATCH 之后到达，它带回来的是
    /// **改之前**的旧值，刚填的本金会被界面覆盖回「未填」。让视图等到
    /// 请求结束再关，这条竞争就不存在了。
    var onSave: (Double) async -> String?

    /// 显式写出来，理由与 `WatchBody.init` 相同：`text` / `error` / `didSeed`
    /// 是内部状态，成员初始化器会把它们也算进参数表（private 不影响），
    /// 那样每个调用点都得传三个 `State(...)`，纯属噪音。
    init(current: Double?, onSave: @escaping (Double) async -> String?) {
        self.current = current
        self.onSave = onSave
    }

    @Environment(\.presentationMode) private var presentationMode
    @State private var text = ""
    @State private var error: String?
    @State private var didSeed = false
    @State private var isSaving = false

    var body: some View {
        NavigationView {
            PageScroll {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("账户本金")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(theme.ink)
                        Text("填了才能算「买多少股」。这是整个账户的总资金，不是这一笔要投的钱。")
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("例如 300000", text: $text)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 15, design: .monospaced))
                            .foregroundColor(theme.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(theme.ground)
                            )
                        // 错误提示只在这一处出现：四种失败原因都落到这里，
                        // 绝不只写 log、也不静默把非法值当成 0。
                        if let error = error {
                            Text(error)
                                .font(.system(size: 12))
                                .foregroundColor(theme.up)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .navigationBarTitle("填写账户本金", displayMode: .inline)
            .navigationBarItems(
                leading: Button("取消") {
                    presentationMode.wrappedValue.dismiss()
                },
                trailing: Button(action: save) {
                    // 请求在飞时按钮不可点，避免连发两个 PATCH。
                    Text(isSaving ? "保存中…" : "保存").fontWeight(.semibold)
                }
                .disabled(isSaving)
            )
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            // 只在第一次出现时灌一次初值：onAppear 可能被重复调用，
            // 重复灌值会把用户正在输入的内容冲掉。
            if !didSeed {
                didSeed = true
                text = TJFormat.inputText(current)
            }
        }
    }

    private func save() {
        guard !isSaving else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            error = "本金不能为空。如果这个计划暂时不算数量，点「取消」即可。"
            return
        }
        guard let value = TJFormat.parseNumber(trimmed), value.isFinite else {
            error = "「\(trimmed)」不是有效数字，请只填数字（例如 300000）。"
            return
        }
        guard value > 0 else {
            error = "本金必须大于 0。"
            return
        }
        // 1e13 是服务端 REAL 列 + 界面「万/亿」显示的共同上限：
        // 再大的数字在界面上已经没有意义，多半是多打了几个 0。
        guard value < 1e13 else {
            error = "本金太大了，请检查是不是多打了几个 0。"
            return
        }
        error = nil
        isSaving = true
        // 请求期间保持 sheet 打开：成功才关，失败把原因显示在原地。
        //
        // `@MainActor in`：改 `@State` 与读 `presentationMode` 都必须在主线程。
        // 捕获的 `self` 是 View 结构体（非 Sendable），Swift 5 模式下这是
        // 一条可接受的 warning（1.17.0 的 OrientationLock 补发同款写法），
        // 比「后台 Task + MainActor.run」少一层，行为完全一样。
        Task { @MainActor in
            let failure = await onSave(value)
            isSaving = false
            if let failure = failure {
                error = failure
                Haptics.error()
            } else {
                Haptics.success()
                presentationMode.wrappedValue.dismiss()
            }
        }
    }
}
