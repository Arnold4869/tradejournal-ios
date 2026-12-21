import SwiftUI

/// 持仓「记一笔成交 / 改一笔成交」的表单 sheet（1.19.0）。
///
/// 两个模式共用一张表单：`editing == nil` 是新增（POST），非 nil 是
/// 改一笔旧的（PATCH，服务端按「这笔就是这些数」整笔重写）。
///
/// **校验是硬规则**（任务书第 11.5 条）：数量/价格为空或 ≤ 0 就报中文错，
/// 绝不做 `parse ?? 0`——手滑少打一位变成 0.00 的成交，比不成交糟糕得多。
/// 卖出超持仓这种**业务**错误由服务端判（它有全量流水），App 原样显示
/// 服务端 400 的中文句，不猜、不翻译。
struct AccountFillEditView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    /// 打开时账户的快照：只为「卖出超持仓」这类提示里引用当前数量。
    /// 提交时用的是服务端返回的新账户，不依赖这份。
    var account: Account?
    /// nil = 新增；非 nil = 改这一笔。
    var editing: AccountFill?
    /// 1.22.0：从持仓详情页「＋ 记一笔」进来时的预填（symbol/name/market）。
    /// 只在**新建**模式生效；`editing` 非 nil 时以 editing 为准。
    /// 只灌表单的标的三个字段——数量/价格/方向绝不预填（猜一个值比空着危险）。
    var prefill: Holding?
    /// 保存：参数是已经通过本地校验的完整体，**等请求结束才返回**。
    /// nil = 成功（本视图自己关），字符串 = 失败原因（原地显示，
    /// 让用户改完数字再试，和 `AccountSizeSheet` 同一个协议）。
    var onSave: (AccountFillBody) async -> String?

    @State private var symbol = ""
    @State private var name = ""
    @State private var market = "stock"
    @State private var side = "buy"
    @State private var qtyText = ""
    @State private var priceText = ""
    @State private var feeText = ""
    @State private var tradedAt = Date()
    @State private var note = ""

    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var didSeed = false

    private var isEditing: Bool {
        return editing != nil
    }

    var body: some View {
        NavigationView {
            PageScroll {
                // 标的：复用计划/关注表单那个搜索框，选中回填
                // symbol / name / market 三个字段。
                TJSectionGroup {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 12) {
                            SymbolSearchField(symbol: $symbol, name: $name, market: $market)
                                .environmentObject(session)
                            FormField("名称", placeholder: "贵州茅台", text: $name)
                        }
                    }
                }

                TJSection(SectionHeader(1, "成交")) {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("方向")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(theme.ink3)
                                Picker("方向", selection: $side) {
                                    Text("买入").tag("buy")
                                    Text("卖出").tag("sell")
                                }
                                .pickerStyle(SegmentedPickerStyle())
                                .onChange(of: side) { _ in Haptics.select() }
                            }

                            // 卖出时给一句「现在有多少」：这是本地能给的唯一
                            // 有用提示。**超卖判定仍然交给服务端**——它手里
                            // 有全量流水（含今天刚记、还没合并的），
                            // App 拿打开页面时的那份快照判断会误报。
                            if side == "sell", let hint = sellHint() {
                                Text(hint)
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.ink3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            FormField("数量", placeholder: "1000", text: $qtyText, keyboard: .decimalPad)
                            FormField("成交价", placeholder: "0.613", text: $priceText, keyboard: .decimalPad)
                            FormField("手续费", placeholder: "0（可空）", text: $feeText, keyboard: .decimalPad)

                            VStack(alignment: .leading, spacing: 6) {
                                Text("日期")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(theme.ink3)
                                DatePicker("", selection: $tradedAt, displayedComponents: [.date])
                                    .labelsHidden()
                                    .datePickerStyle(CompactDatePickerStyle())
                            }

                            // 1.20.0：T+0 开关删除——T+0 是标的的固有属性
                            //（场内基金 / 港美股 / 可转债等），不由用户勾选。
                            // `AccountFill.dayTrade` 仍由服务端下发，展示处照常读。

                            FormField("备注", placeholder: "为什么买 / 为什么卖", text: $note, multiline: true)
                        }
                    }
                }

                // 服务端的业务错误（卖出超持仓等）与本地校验错误都显示在这里，
                // 位置固定在按钮上方——不写 log、不静默吞掉。
                if let errorMessage = errorMessage {
                    TJSectionGroup {
                        InlineNotice(errorMessage, isError: true)
                    }
                }

                TJSectionGroup {
                    Button(action: save) {
                        Text(isSaving ? "保存中…" : "保存")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isSaving)
                }
            }
            .navigationBarTitle(isEditing ? "改一笔成交" : "记一笔成交", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") {
                presentationMode.wrappedValue.dismiss()
            })
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            // 只在第一次出现时灌值：onAppear 可能被重复调用，
            // 重复灌会把用户正在输入的内容冲掉（AccountSizeSheet 同一条规则）。
            if !didSeed {
                didSeed = true
                seed()
            }
        }
    }

    /// 卖出方向下，当前账户里这只标的的持仓提示。找不到就返回 nil（不猜）。
    private func sellHint() -> String? {
        let code = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty, let account = account else { return nil }
        guard let holding = account.holdings.first(where: { $0.symbol == code }) else {
            return "账户里现在没有 \(code) 的持仓。"
        }
        return "账户里现在有 \(TJFormat.qty(holding.qty))，成本 \(TJFormat.price(holding.avgCost))。"
    }

    private func seed() {
        guard let fill = editing else {
            // 新建：1.22.0 起支持从持仓详情页预填标的（symbol/name/market）。
            // 数量/价格/日期保持默认——不做任何「猜一个值」。
            if let prefill = prefill {
                symbol = prefill.symbol
                name = prefill.name
                market = prefill.market.isEmpty ? "stock" : prefill.market
            }
            // 价格默认空，日期默认今天。
            return
        }
        symbol = fill.symbol
        name = fill.name
        market = fill.market.isEmpty ? "stock" : fill.market
        side = fill.side == "sell" ? "sell" : "buy"
        qtyText = TJFormat.inputText(fill.qty)
        priceText = TJFormat.inputText(fill.price)
        feeText = fill.fee > 0 ? TJFormat.inputText(fill.fee) : ""
        note = fill.note
        if let date = TJDate.parse(fill.tradedAt) {
            tradedAt = date
        }
    }

    private func save() {
        guard !isSaving else { return }
        let trimmedSymbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSymbol.isEmpty else {
            errorMessage = "请先填代码（或从搜索建议里选一个）。"
            return
        }
        let trimmedQty = qtyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQty.isEmpty else {
            errorMessage = "数量不能为空。"
            return
        }
        guard let qty = TJFormat.parseNumber(trimmedQty), qty.isFinite, qty > 0 else {
            errorMessage = "数量「\(trimmedQty)」不是有效数字，必须大于 0。"
            return
        }
        let trimmedPrice = priceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrice.isEmpty else {
            errorMessage = "成交价不能为空。"
            return
        }
        guard let price = TJFormat.parseNumber(trimmedPrice), price.isFinite, price > 0 else {
            errorMessage = "成交价「\(trimmedPrice)」不是有效数字，必须大于 0。"
            return
        }
        // 手续费可以空（= 0），但填了就必须是有效数字：填了「abc」
        // 当 0 处理等于悄悄吞掉用户输入。
        let trimmedFee = feeText.trimmingCharacters(in: .whitespacesAndNewlines)
        var fee: Double = 0
        if !trimmedFee.isEmpty {
            guard let parsedFee = TJFormat.parseNumber(trimmedFee), parsedFee.isFinite, parsedFee >= 0 else {
                errorMessage = "手续费「\(trimmedFee)」不是有效数字（不填就是 0）。"
                return
            }
            fee = parsedFee
        }

        // 服务端 `traded_at` 的日线口径是 `yyyy-MM-dd`，与 `TJDate.day` 一致。
        let body = AccountFillBody(symbol: trimmedSymbol,
                                   name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                   market: market,
                                   side: side,
                                   qty: qty,
                                   price: price,
                                   fee: fee,
                                   tradedAt: TJDate.day(tradedAt),
                                   note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        errorMessage = nil
        isSaving = true
        // 请求期间保持 sheet 打开：成功才关，失败把原因显示在原地。
        Task { @MainActor in
            let failure = await onSave(body)
            isSaving = false
            if let failure = failure {
                errorMessage = failure
                Haptics.error()
            } else {
                Haptics.success()
                presentationMode.wrappedValue.dismiss()
            }
        }
    }
}
