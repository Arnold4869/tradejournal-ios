import SwiftUI

/// 编辑页里「可以直接跳过去」的六个区块（1.18.0 就地编辑）。
///
/// 用途只有一个：详情页某张卡片的小笔点进来时，编辑页开在**那一块**
/// 而不是从头开始滚。`rawValue` 只是给 `Identifiable` / `.id()` 用的稳定
/// 标识，不参与任何文案。
///
/// 六块和详情页卡片的对应关系：
///   - `.basics`  → 标的与策略（目前没有小笔，保留给「右上角编辑」从头看）
///   - `.thesis`  → 立项理由那块（详情页「当时写的理由」的小笔）
///   - `.levels`  → 价位与仓位（详情页「计划参数」卡的小笔：买点/止损/
///                  仓位/风险/本金都在这块）
///   - `.sizing`  → 仓位预览那一段（跟着 `.levels` 一起出现，单独保留是因为
///                  它是「算出来多少股」，和输入框不是同一类东西）
///   - `.batches` → 分批建仓 + 止盈档位
///   - `.psych`   → 交易心理自检
enum PlanField: String, Identifiable {
    case basics
    case thesis
    case levels
    case sizing
    case batches
    case psych

    var id: String { return rawValue }
}

/// Create / edit a plan.
///
/// Product rules enforced here:
/// - the snapshot is never part of any payload (`PlanBody` / `PlanPatchBody`
///   simply have no such field);
/// - once the plan is closed/reviewed, trade logic (entry/stop/targets/size/
///   risk/strategy) is not editable, only the note-like fields are;
/// - the checklist comes from the selected strategy template, and the psych
///   self-check is rendered in full.
struct PlanEditView: View {
    enum Mode {
        case create
        case edit(Plan)
        /// Create a plan from a watch record (`POST /watches/{id}/convert`).
        case convert(Watch)

        var title: String {
            switch self {
            case .create: return "新建计划"
            case .edit: return "编辑计划"
            case .convert: return "转为计划"
            }
        }
    }

    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var mode: Mode

    /// 打开就滚到哪一块（1.18.0）。nil = 从头开始（右上角「编辑」那条路）。
    ///
    /// 用「定位」而不是「就地内联编辑」：内联要把整张长表单重写成
    /// 每字段一个编辑态，风险不成比例；老板要的是「点了笔直接到那个字段」，
    /// 滚过去就满足。
    ///
    /// 滚动延迟 0.35s 再发（见 `form` 的 `.onAppear`）：sheet 的呈现动画
    /// 没结束时 `scrollTo` 会被系统吃掉——和 1.17.0 `OrientationLock` 的
    /// 0.35s 补发是同一个原因。
    var scrollTo: PlanField? = nil

    // Form state
    @State private var symbol = ""
    @State private var name = ""
    @State private var market = "stock"
    @State private var direction = "long"
    // 1.20.0：T+0 开关删掉（同 WatchEditView）——由标的决定，服务端计算下发。
    @State private var strategyID: Int?
    @State private var timeframe = "日线"
    @State private var planEntry = ""
    @State private var planStop = ""
    @State private var planSize = ""
    @State private var riskPct = ""
    /// Optional on purpose — see Plan.accountSize. Blank means "no capital
    /// figure for this plan", which shows a reason instead of a share count.
    @State private var accountSize = ""
    @State private var batches: [PlanTargetDraft] = []
    @State private var thesis = ""
    @State private var invalidation = ""
    @State private var worstCase = ""
    @State private var psychScore: Int?
    @State private var mood: [String] = []
    @State private var psychAnswers: [String: PsychAnswer] = [:]
    @State private var checklistAnswers: [String: Bool] = [:]
    @State private var targets: [PlanTargetDraft] = []

    @State private var templates: [StrategyTemplate] = []
    @State private var moodTags: [String] = MoodVocabulary.fallback
    @State private var loadState: LoadState = .loading
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var loaded = false
    /// 1.18.0：仓位预览里「填本金」按钮弹出的输入框。
    ///
    /// 编辑页里这个按钮**不写服务端**：它只是把值填进 `accountSize` 这个
    /// 输入框，用户仍要点「保存」才提交——和详情页「点格即改」那条路
    /// 刻意不同。理由：编辑页里所有字段都遵循「改完点保存」这一套，
    /// 单独让本金立刻落库会让「我刚改的止损保存了吗」变成新的困惑。
    @State private var showAccountSizeSheet = false
    /// `.convert` 模式下的来源关注记录，仅用于渲染「继承」标记。
    /// 其它模式恒为 nil，标记自然不出现。
    @State private var convertSource: Watch?

    var body: some View {
        NavigationView {
            Group {
                switch loadState {
                case .loading:
                    ScrollView {
                        LoadingCards(count: 2, height: 140)
                            .padding(.horizontal, TJLayout.cardMargin)
                    }
                    .background(theme.ground.ignoresSafeArea())
                case .failed(let message):
                    ScrollView {
                        ErrorBanner(message: message, retry: {
                            Task { await load() }
                        })
                        .padding(.horizontal, TJLayout.cardMargin)
                    }
                    .background(theme.ground.ignoresSafeArea())
                case .loaded:
                    form
                }
            }
            .navigationBarTitle(mode.title, displayMode: .inline)
            .navigationBarItems(
                leading: Button("取消") {
                    presentationMode.wrappedValue.dismiss()
                },
                trailing: Button(action: save) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Text("保存").fontWeight(.semibold)
                    }
                }
                .disabled(isSaving || loadState.isFailed || symbol.isEmpty)
            )
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .task {
            if !loaded {
                await load()
            }
        }
    }

    private var locked: Bool {
        if case .edit(let plan) = mode {
            return plan.isLocked
        }
        return false
    }

    /// 编辑/立项时来源记录的服务端 T+0 值（权威）；新建为 nil，
    /// 由 DayTradeStatusRow 走 meta / 本地兜底。
    private var recordedDayTrade: Bool? {
        switch mode {
        case .create: return nil
        case .edit(let plan): return plan.dayTrade
        case .convert(let watch): return watch.dayTrade
        }
    }

    /// 价位与仓位那一段的副标题。显式标注 `String?`：
    /// 直接写 `cond ? nil : "…"` 会让编译器在 `String` 与 `String?` 之间
    /// 猜类型，v1.12.0 已经因为这类三元表达式在 CI 上翻过一次车。
    private var convertSubtitle: String? {
        guard convertSource != nil else { return nil }
        return "从关注记录带过来，可直接改"
    }

    /// 「继承」标记的文案：带过来了才显示，否则空串（FormField 不画标签）。
    private func inheritedTag(_ inherited: Bool) -> String {
        return inherited ? "继承" : ""
    }

    private var selectedTemplate: StrategyTemplate? {
        guard let strategyID = strategyID else { return nil }
        return templates.first(where: { $0.id == strategyID })
    }

    /// 表单本体。外面包一层 `ScrollViewReader`，只为 `.onAppear` 那一次
    /// 定位滚动（1.18.0）——`PageScroll` 内部是 `ScrollView`，
    /// `ScrollViewReader` 必须包在它**外面**才能拿到 proxy。
    ///
    /// `scrollTo == nil` 时**一次都不滚**：`scrollTarget` 直接返回，
    /// 连 `DispatchQueue` 都不排。这条是任务书自查清单里的一条，
    /// 写成单点判断（而不是「滚到 nil 也无害」），以后改这段不会悄悄
    /// 变成「每次打开编辑页都跳一下」。
    private var form: some View {
        ScrollViewReader { proxy in
            formContent
                .onAppear {
                    guard let target = scrollTo else { return }
                    // 0.35s：sheet 呈现动画期间滚动会被吃掉。
                    // 用 DispatchQueue 而不是 Task { @MainActor in }：
                    // 后者是 @Sendable 闭包，捕获 self（View 结构体非 Sendable）
                    // 在 Swift 5.9 严格并发下会告警。这里只延后一次主线程回调。
                    //
                    // 闭包里重新读 self.scrollTo 而不是捕获 target：
                    // 若用户在 0.35s 内已经手动滚走，视图重建后这个闭包
                    // 仍会执行一次——但 target 是本次出现的固定值，
                    // 重读 self 结果一样。用 target 更明确「只滚一次」。
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(target, anchor: .top)
                        }
                    }
                }
        }
    }

    private var formContent: some View {
        PageScroll {
            if locked {
                TJSectionGroup {
                    FloatingCard {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 13))
                                .foregroundColor(theme.ink2)
                            Text("已平仓：买点、止损、止盈、仓位和策略已锁定，只能改理由、失效条件、最坏情况与自检记录。")
                                .font(.system(size: 12))
                                .foregroundColor(theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            // 只在「转为计划」时出现：告诉老板这几栏不是空白待填，
            // 而是观察阶段已经填过的值被带了过来。
            if convertSource != nil {
                TJSectionGroup {
                    FloatingCard {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.system(size: 12))
                                .foregroundColor(theme.accent)
                            Text("止损、风险、本金、分批已从关注记录带过来，可直接改。")
                                .font(.system(size: 12))
                                .foregroundColor(theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            TJSection(SectionHeader(1, "标的与策略")) {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 14) {
                        // Typing a name or contract code offers real symbols and
                        // fills code + name + market on tap.
                        SymbolSearchField(symbol: $symbol, name: $name, market: $market)
                            .environmentObject(session)
                            .disabled(locked)
                        FormField("名称", placeholder: "贵州茅台", text: $name)
                            .disabled(locked)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("市场")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(theme.ink3)
                            // A menu rather than a segmented control: five markets
                            // (A股/期货/港股/美股/其它) squeeze a segmented row to
                            // unreadable widths on a 6.1" screen.
                            Picker("市场", selection: $market) {
                                ForEach(Market.allCases) { item in
                                    Text(item.label).tag(item.rawValue)
                                }
                            }
                            .pickerStyle(MenuPickerStyle())
                            .disabled(locked)
                            .onChange(of: market) { _ in Haptics.select() }
                        }

                        // 1.21.0：只读 T+0 状态行（不可勾选）。判定优先级与
                        // 降级规则见 DayTradeStatusRow 注释；locked 时身份字段
                        // 反正不能改，这行只读展示，不需要 disabled。
                        DayTradeStatusRow(symbol: symbol, market: market,
                                          recordedDayTrade: recordedDayTrade)
                            .environmentObject(session)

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
                            .disabled(locked)
                            .onChange(of: direction) { _ in Haptics.select() }
                        }

                        // 1.19.0：T+0（当天可平）。老板：「在这再加上一个，
                        // 如果是 T 加 0 的话，标注上 T 加 0。」
                        //
                        // 放在「方向」下面而不是另起一区：它描述的是「这只票
                        // 怎么交易」，和方向/市场是同一层的信息。
                        // 平仓/复盘后 `locked` 为真，服务端会静默忽略这个字段，
                        // 这里也必须禁掉——否则就是「点了没用」。
                        // 1.20.0：T+0 开关删掉——由标的决定（服务端 day_trade
                        // 计算下发，缺失时 isDayTrade 兜底），不是用户偏好。

                        VStack(alignment: .leading, spacing: 6) {
                            Text("策略模板")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(theme.ink3)
                            if templates.isEmpty {
                                Text("没有可用模板")
                                    .font(.system(size: 12))
                                    .foregroundColor(theme.ink3)
                            } else {
                                Picker("策略模板", selection: Binding(
                                    get: { strategyID ?? 0 },
                                    set: { newValue in
                                        selectStrategy(newValue == 0 ? nil : newValue)
                                    })) {
                                    Text("不选策略").tag(0)
                                    ForEach(templates) { template in
                                        Text(template.pickerLabel).tag(template.id)
                                    }
                                }
                                .pickerStyle(MenuPickerStyle())
                                .disabled(locked)
                            }
                            if let template = selectedTemplate, !template.description.isEmpty {
                                Text(template.description)
                                    .font(.system(size: 12))
                                    .foregroundColor(theme.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        FormField("周期", placeholder: "日线 / 60分钟", text: $timeframe)
                            .disabled(locked)
                    }
                }
            }
            // 1.18.0：标的与策略的定位锚点。
            .id(PlanField.basics)

            TJSection(SectionHeader(2, "交易逻辑", subtitle: "这几栏会冻结进快照，之后不再变")) {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 14) {
                        FormField("立项理由", placeholder: "为什么现在关注它", text: $thesis, multiline: true)
                        FormField("什么情况证明我错了", placeholder: "跌破 1500 就走", text: $invalidation, multiline: true)
                        FormField("最坏情况", placeholder: "亏 1.5%，可以接受", text: $worstCase, multiline: true)
                    }
                }
            }
            // 1.18.0：详情页「当时写的理由」的小笔滚到这里。
            .id(PlanField.thesis)

            TJSection(SectionHeader(3, "价位与仓位", subtitle: convertSubtitle)) {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 14) {
                        FormField("买点（文本）", placeholder: "1560-1580", text: $planEntry)
                            .disabled(locked)
                        HStack(spacing: 12) {
                            FormField("止损价", placeholder: "1500", text: $planStop,
                                      keyboard: .decimalPad,
                                      tag: inheritedTag(convertSource?.watchStop != nil))
                                .disabled(locked)
                            FormField("单笔风险 %", placeholder: "2.5", text: $riskPct,
                                      keyboard: .decimalPad,
                                      tag: inheritedTag(convertSource?.riskPct != nil))
                                .disabled(locked)
                        }
                        // 1.18.0：老板「本金我在哪里输入？你也没说」。原来这里只有
                        // 一行「账户本金（可选）」+ 占位符「留空就不算数量」，
                        // 既没说为什么填、也没说这是哪一笔钱。现在标题就叫
                        // 「账户本金」，「可选」语义改由下面那行说明承担
                        // （留空仍然合法，服务端就是这么设计的）。
                        FormField("账户本金", placeholder: "例如 300000", text: $accountSize,
                                  keyboard: .decimalPad,
                                  tag: inheritedTag(convertSource?.accountSize != nil))
                            .disabled(locked)
                        Text("填了才能算「买多少股」。这是整个账户的总资金，不是这一笔要投的钱。")
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                        FormField("仓位", placeholder: "10%", text: $planSize)
                            .disabled(locked)

                        if !locked {
                            PositionCard(size: previewSize, batches: previewBatches,
                                         accountSize: TJFormat.parseOptional(accountSize),
                                         riskPct: TJFormat.parseOptional(riskPct),
                                         // 1.18.0：预览卡缺本金时也给入口。
                                         // 这里只填进表单，保存时才提交。
                                         onEditAccountSize: { showAccountSizeSheet = true })
                                // 1.18.0：仓位预览的定位锚点（算出多少股）。
                                // `.id` 在条件渲染里也没问题：不渲染时
                                // scrollTo 找不到它，SwiftUI 只是不滚，不报错。
                                .id(PlanField.sizing)
                        }

                        Hairline()
                        HStack {
                            Text("止盈档位")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(theme.ink3)
                            Spacer()
                            if !locked {
                                Button(action: {
                                    if targets.count < 5 {
                                        targets.append(PlanTargetDraft())
                                    }
                                }) {
                                    Text("＋ 添加")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(theme.accent)
                                }
                                .disabled(targets.count >= 5)
                            }
                        }
                        if targets.isEmpty {
                            Text("可以不分批，也可以最多设 5 档。")
                                .font(.system(size: 12))
                                .foregroundColor(theme.ink3)
                        }
                        ForEach(Array(targets.enumerated()), id: \.element.id) { pair in
                            targetRow(index: pair.offset)
                        }
                        if targets.count >= 5 {
                            Text("服务端限制：分批止盈最多 5 条。")
                                .font(.system(size: 11))
                                .foregroundColor(theme.ink3)
                        }

                        Hairline()
                        // 1.18.0：分批建仓 + 止盈档位这一段的定位锚点。
                        // 挂在标题所在的 HStack 上：滚到这里时标题正好在顶部，
                        // 不会滚过标题只剩半截表格。
                        HStack {
                            Text("分批建仓")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(theme.ink3)
                            if let source = convertSource, !source.watchBatches.isEmpty {
                                Text("继承")
                                    .font(.system(size: 10))
                                    .foregroundColor(theme.ink3.opacity(0.75))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(theme.ground)
                                    )
                            }
                            Spacer()
                            if !locked {
                                Button(action: {
                                    if batches.count < 5 {
                                        batches.append(PlanTargetDraft())
                                    }
                                }) {
                                    Text("＋ 添加")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(theme.accent)
                                }
                                .disabled(batches.count >= 5)
                            }
                        }
                        .id(PlanField.batches)
                        if batches.isEmpty {
                            Text("不分批就一次买。分了批，每档显示该买多少股。")
                                .font(.system(size: 12))
                                .foregroundColor(theme.ink3)
                        }
                        ForEach(Array(batches.enumerated()), id: \.element.id) { pair in
                            batchRow(index: pair.offset, qty: batchQtyAt(pair.offset))
                        }
                        if !batches.isEmpty {
                            Text("比例合计不用凑满 100%——没分掉的部分就是留着不动的子弹。")
                                .font(.system(size: 11))
                                .foregroundColor(theme.ink3)
                        }
                    }
                }
            }
            // 1.18.0：详情页「计划参数」卡的小笔滚到这里（买点/止损/仓位/风险/本金）。
            .id(PlanField.levels)

            if let template = selectedTemplate {
                TJSection(SectionHeader(4, "入场条件", subtitle: template.name)) {
                    FloatingCard {
                        ChecklistEditor(items: template.entryCriteria,
                                        values: checklistAnswers,
                                        onChange: { key, value in
                                            checklistAnswers[key] = value
                                        })
                        if !template.exitRules.isEmpty || !template.stopRules.isEmpty {
                            Hairline()
                            if !template.stopRules.isEmpty {
                                ruleList("止损规则", template.stopRules)
                            }
                            if !template.exitRules.isEmpty {
                                ruleList("离场规则", template.exitRules)
                            }
                        }
                    }
                }
            }

            TJSection(SectionHeader(selectedTemplate == nil ? 4 : 5, "交易心理自检",
                                  subtitle: "对照《交易心理学》逐条确认")) {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 14) {
                        if let template = selectedTemplate, !template.psychChecks.isEmpty {
                            PsychCheckList(checks: template.psychChecks,
                                           answers: psychAnswers,
                                           onChange: { key, checked, note in
                                               psychAnswers[key] = PsychAnswer(checked: checked, note: note)
                                           })
                        } else {
                            Text("选择策略模板后，这里会列出该策略的心理自检项。")
                                .font(.system(size: 12))
                                .foregroundColor(theme.ink3)
                        }

                        Hairline()

                        Text("信心评分")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.ink3)
                        HStack(spacing: 8) {
                            ForEach(1...5, id: \.self) { score in
                                Button(action: {
                                    psychScore = (psychScore == score) ? nil : score
                                }) {
                                    Text("\(score)")
                                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                                        .foregroundColor(psychScore == score ? theme.card : theme.ink2)
                                        .frame(width: 40, height: 36)
                                        .background(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(psychScore == score ? theme.accent : theme.ground)
                                        )
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                            Spacer(minLength: 0)
                        }

                        Hairline()

                        Text("当前情绪")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.ink3)
                        TagPicker(tags: moodTags, selection: mood, onToggle: { tag in
                            if let index = mood.firstIndex(of: tag) {
                                mood.remove(at: index)
                            } else {
                                mood.append(tag)
                            }
                        })
                    }
                }
            }
            // 1.18.0：心理自检的定位锚点（目前没有卡片小笔指向它，
            // 保留给「从头编辑」之外的将来入口；有 id 不等于会滚动，
            // 滚动只由 scrollTo 触发）。
            .id(PlanField.psych)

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
            }
        }
        .background(theme.ground.ignoresSafeArea())
        // 1.18.0：预览卡的「填本金」。独立 sheet 没问题——本页只有这一个。
        .sheet(isPresented: $showAccountSizeSheet) {
            AccountSizeSheet(current: TJFormat.parseOptional(accountSize), onSave: { value in
                // 只更新本地草稿，真正的写入在点「保存」时随整张表单提交；
                // 所以这里永远不会失败，返回 nil 表示「没有错误要显示」。
                showAccountSizeSheet = false
                accountSize = TJFormat.inputText(value)
                return nil
            })
        }
    }

    private func ruleList(_ title: String, _ rules: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(theme.ink3)
            ForEach(Array(rules.enumerated()), id: \.offset) { pair in
                Text("· \(pair.element)")
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func targetRow(index: Int) -> some View {
        HStack(spacing: 8) {
            TextField("价格", text: Binding(
                get: { index < targets.count ? targets[index].price : "" },
                set: { newValue in
                    if index < targets.count { targets[index].price = newValue }
                }))
                .keyboardType(.decimalPad)
                .font(.system(size: 13, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.ground))
                .disabled(locked)

            TextField("比例%", text: Binding(
                get: { index < targets.count ? targets[index].ratio : "" },
                set: { newValue in
                    if index < targets.count { targets[index].ratio = newValue }
                }))
                .keyboardType(.decimalPad)
                .font(.system(size: 13, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.ground))
                .frame(width: 84)
                .disabled(locked)

            if !locked {
                Button(action: {
                    if index < targets.count {
                        targets.remove(at: index)
                    }
                }) {
                    Image(systemName: "minus.circle")
                        .font(.system(size: 15))
                        .foregroundColor(theme.ink3)
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }

    /// A staged-entry row: price, share of the position, and the shares it buys.
    private func batchRow(index: Int, qty: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("买入价", text: Binding(
                    get: { index < batches.count ? batches[index].price : "" },
                    set: { if index < batches.count { batches[index].price = $0 } }))
                    .keyboardType(.decimalPad)
                    .font(.system(size: 13, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.ground))
                    .disabled(locked)

                TextField("比例%", text: Binding(
                    get: { index < batches.count ? batches[index].ratio : "" },
                    set: { if index < batches.count { batches[index].ratio = $0 } }))
                    .keyboardType(.decimalPad)
                    .font(.system(size: 13, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.ground))
                    .frame(width: 84)
                    .disabled(locked)

                if !locked {
                    Button(action: {
                        if index < batches.count { batches.remove(at: index) }
                    }) {
                        Image(systemName: "minus.circle")
                            .font(.system(size: 15))
                            .foregroundColor(theme.ink3)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            if qty > 0 {
                Text("\(TJFormat.qty(qty)) 股")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(theme.accent)
                    .padding(.leading, 2)
            }
        }
    }

    /// Live position preview. Only used while the form is open — the number the
    /// journal records comes back from the server after save.
    private var previewSize: PositionMath.Result {
        PositionMath.calc(PositionMath.Input(
            accountSize: TJFormat.parseOptional(accountSize),
            riskPct: TJFormat.parseOptional(riskPct),
            entry: PositionMath.parseEntry(planEntry),
            stop: TJFormat.parseOptional(planStop)))
    }

    private var previewBatches: [PlanBatch] {
        let valid = batches.compactMap { draft -> (Double, Double, String)? in
            guard let price = TJFormat.parseOptional(draft.price), price > 0 else { return nil }
            return (price, TJFormat.parseOptional(draft.ratio) ?? 0, draft.note)
        }
        guard !valid.isEmpty else { return [] }
        let qtys = PositionMath.batchQty(total: previewSize.qty, ratios: valid.map { $0.1 })
        return valid.enumerated().map { pair in
            let (price, ratio, note) = pair.element
            return PlanBatch(price: price, ratio: ratio, note: note, qty: qtys[pair.offset], amount: qtys[pair.offset] * price)
        }
    }

    /// Shares for one row, matched by its position among the rows that have a
    /// price — a half-filled row must not shift the counts of the rows below it.
    private func batchQtyAt(_ index: Int) -> Double {
        guard index < batches.count else { return 0 }
        guard let price = TJFormat.parseOptional(batches[index].price), price > 0 else { return 0 }
        var prices: [Double] = []
        var ratios: [Double] = []
        var slot = -1
        for (i, draft) in batches.enumerated() {
            guard let p = TJFormat.parseOptional(draft.price), p > 0 else { continue }
            if i == index { slot = prices.count }
            prices.append(p)
            ratios.append(TJFormat.parseOptional(draft.ratio) ?? 0)
        }
        guard slot >= 0 else { return 0 }
        let qtys = PositionMath.batchQty(total: previewSize.qty, ratios: ratios)
        return slot < qtys.count ? qtys[slot] : 0
    }

    // MARK: Loading / seeding

    private func load() async {
        await MainActor.run {
            loadState = .loading
        }
        do {
            async let templatesTask = session.api.templates()
            let templateResponse = try await templatesTask
            let loadedTemplates = templateResponse.templates
            let loadedMood = templateResponse.moodTags

            var existing: Plan?
            if case .edit(let plan) = mode {
                existing = plan
            }

            await MainActor.run {
                templates = loadedTemplates
                moodTags = loadedMood.isEmpty ? MoodVocabulary.fallback : loadedMood
                seed(existing: existing, templates: loadedTemplates)
                loadState = .loaded
                loaded = true
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                loadState = .failed(message)
            }
        }
    }

    private func seed(existing: Plan?, templates: [StrategyTemplate]) {
        switch mode {
        case .create:
            if strategyID == nil, let first = templates.first {
                selectStrategy(first.id)
            }
        case .edit(let plan):
            symbol = plan.symbol
            name = plan.name
            market = plan.market
            direction = plan.direction
            timeframe = plan.timeframe
            planEntry = plan.planEntry
            planStop = TJFormat.inputText(plan.planStop)
            planSize = plan.planSize
            riskPct = TJFormat.inputText(plan.riskPct)
            accountSize = TJFormat.inputText(plan.accountSize)
            thesis = plan.thesis
            invalidation = plan.invalidation
            worstCase = plan.worstCase
            psychScore = plan.psychScore
            mood = plan.mood
            psychAnswers = plan.psychAnswers
            checklistAnswers = plan.checklistAnswers
            targets = plan.planTargets.map { PlanTargetDraft(price: TJFormat.inputText($0.price),
                                                             ratio: TJFormat.inputText($0.ratio),
                                                             note: $0.note) }
            batches = plan.planBatches.map { PlanTargetDraft(price: TJFormat.inputText($0.price),
                                                             ratio: TJFormat.inputText($0.ratio),
                                                             note: $0.note) }
            selectStrategy(plan.strategyID)
        case .convert(let watch):
            symbol = watch.symbol
            name = watch.name
            market = watch.market
            direction = watch.direction
            thesis = watch.thesis
            // 观察阶段填的仓位四项一并带过来：服务端已经保证「不传就继承」，
            // 不预填数据也不会丢，但老板会以为还要重填一遍——这是体验问题。
            // 格式化完全照上面 .edit(plan) 的写法（TJFormat.inputText），
            // 不另发明一套数字格式，否则「2.5」和「2.50」会在两个入口长得不一样。
            planStop = TJFormat.inputText(watch.watchStop)
            riskPct = TJFormat.inputText(watch.riskPct)
            accountSize = TJFormat.inputText(watch.accountSize)
            batches = watch.watchBatches.map { PlanTargetDraft(price: TJFormat.inputText($0.price),
                                                               ratio: TJFormat.inputText($0.ratio),
                                                               note: $0.note) }
            // 记下来源，用来决定每个字段是否打「继承」标记：只有真的带过来了
            // 值才打，否则一个空字段上挂着「继承」会让人以为里面原本有数。
            // 存整个 Watch 而不是四个 Bool：四个布尔就是四份可以各自走样的
            // 状态，而来源只有一个。
            convertSource = watch
            if strategyID == nil, let first = templates.first {
                selectStrategy(first.id)
            }
        }
    }

    /// Keeps template-derived answer dictionaries in sync with the template.
    private func selectStrategy(_ id: Int?) {
        if strategyID != id { Haptics.select() }
        strategyID = id
        guard let id = id, let template = templates.first(where: { $0.id == id }) else {
            return
        }
        for item in template.entryCriteria where checklistAnswers[item.key] == nil {
            checklistAnswers[item.key] = false
        }
        for item in template.psychChecks where psychAnswers[item.key] == nil {
            psychAnswers[item.key] = PsychAnswer(checked: false, note: "")
        }
    }

    // MARK: Save

    private func save() {
        guard !isSaving else { return }
        errorMessage = nil

        let trimmedSymbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSymbol.isEmpty else {
            errorMessage = "代码不能为空"
            return
        }

        // A locked plan sends neither of these, so validating them would only
        // block saving the notes: a user fixing a review line would be stopped
        // by a number the form no longer lets them edit.
        var stopValue: Double?
        var riskValue: Double?
        var capitalValue: Double?
        if !locked {
            if !planStop.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let parsed = TJFormat.parseOptional(planStop), parsed > 0 else {
                    errorMessage = "止损价必须大于 0，或留空"
                    return
                }
                stopValue = parsed
            }
            if !riskPct.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let parsed = TJFormat.parseOptional(riskPct), parsed >= 0, parsed <= 100 else {
                    errorMessage = "单笔风险必须在 0~100 之间"
                    return
                }
                riskValue = parsed
            }
            // Optional: blank stays nil, which is a valid answer ("no capital
            // for this plan"), not a validation failure.
            if !accountSize.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let parsed = TJFormat.parseOptional(accountSize), parsed > 0 else {
                    errorMessage = "账户本金必须大于 0，或留空"
                    return
                }
                capitalValue = parsed
            }
        }

        var targetValues: [PlanTarget] = []
        if !locked {
            for (index, draft) in targets.enumerated() {
                let priceText = draft.price.trimmingCharacters(in: .whitespacesAndNewlines)
                let ratioText = draft.ratio.trimmingCharacters(in: .whitespacesAndNewlines)
                // Only a completely empty row is skipped. A row with a note or a
                // ratio but no price used to vanish without a word, which reads
                // as "I filled this in and the app threw it away".
                let noteText = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
                if priceText.isEmpty && ratioText.isEmpty && noteText.isEmpty {
                    continue
                }
                guard let price = TJFormat.parseNumber(priceText), price > 0 else {
                    errorMessage = "第 \(index + 1) 档止盈价必须大于 0"
                    return
                }
                var ratio = 0.0
                if !ratioText.isEmpty {
                    // Silently falling back to 0 turned a typo into "this tier
                    // takes 0% of the position", which looks like a real choice.
                    guard let parsed = TJFormat.parseNumber(ratioText) else {
                        errorMessage = "第 \(index + 1) 档止盈比例不是有效数字"
                        return
                    }
                    ratio = parsed
                }
                guard ratio >= 0, ratio <= 100 else {
                    errorMessage = "第 \(index + 1) 档止盈比例必须在 0~100 之间"
                    return
                }
                targetValues.append(PlanTarget(price: price, ratio: ratio, note: draft.note))
            }
        }

        // Same rules as the take-profit tiers: a fully empty row is skipped,
        // a half-filled one is an error rather than silently dropped.
        var batchValues: [PlanTarget] = []
        if !locked {
            for (index, draft) in batches.enumerated() {
                let priceText = draft.price.trimmingCharacters(in: .whitespacesAndNewlines)
                let ratioText = draft.ratio.trimmingCharacters(in: .whitespacesAndNewlines)
                if priceText.isEmpty && ratioText.isEmpty {
                    continue
                }
                guard let price = TJFormat.parseNumber(priceText), price > 0 else {
                    errorMessage = "第 \(index + 1) 批建仓价必须大于 0"
                    return
                }
                var ratio = 0.0
                if !ratioText.isEmpty {
                    guard let parsed = TJFormat.parseNumber(ratioText) else {
                        errorMessage = "第 \(index + 1) 批建仓比例不是有效数字"
                        return
                    }
                    ratio = parsed
                }
                guard ratio >= 0, ratio <= 100 else {
                    errorMessage = "第 \(index + 1) 批建仓比例必须在 0~100 之间"
                    return
                }
                batchValues.append(PlanTarget(price: price, ratio: ratio, note: draft.note))
            }
        }

        isSaving = true
        let payloadSymbol = trimmedSymbol
        let payloadName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let payloadThesis = thesis
        let payloadInvalidation = invalidation
        let payloadWorst = worstCase
        let payloadAnswers = psychAnswers
        let payloadChecklist = checklistAnswers
        let payloadMood = mood
        let payloadScore = psychScore
        let payloadTargets = targetValues
        let payloadBatches = batchValues
        let payloadStrategy = strategyID
        let payloadMarket = market
        let payloadDirection = direction
        let payloadTimeframe = timeframe
        let payloadEntry = planEntry
        let payloadSize = planSize

        Task {
            do {
                switch mode {
                case .create:
                    let body = PlanBody(symbol: payloadSymbol, name: payloadName,
                                        market: payloadMarket, direction: payloadDirection,
                                        strategyID: payloadStrategy, timeframe: payloadTimeframe,
                                        planEntry: payloadEntry, planStop: stopValue,
                                        planTargets: payloadTargets, planSize: payloadSize,
                                        riskPct: riskValue,
                                        accountSize: capitalValue, planBatches: payloadBatches,
                                        // 1.20.0：T+0 由标的决定（服务端计算下发），
                                        // 表单不再编辑，nil → 请求体不带 day_trade。
                                        dayTrade: nil,
                                        thesis: payloadThesis,
                                        invalidation: payloadInvalidation, worstCase: payloadWorst,
                                        psychScore: payloadScore, mood: payloadMood,
                                        psychAnswers: payloadAnswers, checklistAnswers: payloadChecklist)
                    _ = try await session.api.createPlan(body)
                case .edit(let plan):
                    let body = PlanPatchBody(
                        symbol: locked ? nil : payloadSymbol,
                        name: locked ? nil : payloadName,
                        market: locked ? nil : payloadMarket,
                        direction: locked ? nil : payloadDirection,
                        strategyID: locked ? nil : payloadStrategy,
                        timeframe: locked ? nil : payloadTimeframe,
                        planEntry: locked ? nil : payloadEntry,
                        planStop: locked ? nil : stopValue,
                        planTargets: locked ? nil : payloadTargets,
                        planSize: locked ? nil : payloadSize,
                        riskPct: locked ? nil : riskValue,
                        accountSize: locked ? nil : capitalValue,
                        planBatches: locked ? nil : payloadBatches,
                        thesis: payloadThesis,
                        invalidation: payloadInvalidation,
                        worstCase: payloadWorst,
                        psychScore: payloadScore,
                        mood: payloadMood,
                        psychAnswers: payloadAnswers,
                        checklistAnswers: payloadChecklist)
                    _ = try await session.api.updatePlan(id: plan.id, body: body)
                case .convert(let watch):
                    let body = PlanBody(symbol: payloadSymbol, name: payloadName,
                                        market: payloadMarket, direction: payloadDirection,
                                        strategyID: payloadStrategy, timeframe: payloadTimeframe,
                                        planEntry: payloadEntry, planStop: stopValue,
                                        planTargets: payloadTargets, planSize: payloadSize,
                                        riskPct: riskValue,
                                        accountSize: capitalValue, planBatches: payloadBatches,
                                        dayTrade: nil,
                                        thesis: payloadThesis,
                                        invalidation: payloadInvalidation, worstCase: payloadWorst,
                                        psychScore: payloadScore, mood: payloadMood,
                                        psychAnswers: payloadAnswers, checklistAnswers: payloadChecklist)
                    _ = try await session.api.convertWatch(id: watch.id, body: body)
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

/// Editable target row: text inputs, converted on save.
struct PlanTargetDraft: Identifiable {
    let id = UUID()
    var price: String = ""
    var ratio: String = ""
    var note: String = ""
}
