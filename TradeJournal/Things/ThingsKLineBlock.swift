import SwiftUI

// MARK: - 详情页里的 K 线区块（3.4.0）
//
// 老板：「点进去之后，详情可以带上K线的，简单的K线……风格要符合现在的版本。」
//
// 复用已有的 `KLineChart`（画布、缩放、光标、指标全在里面），不重写一套 K 线。
// 这一层只做三件 Things 侧的事：
//   1. **换色**：`KLineChart` 读的是旧 `Theme`（账簿暖灰 0xE7E6E0 / 0xFAF9F5）。
//      这里用 `.environment(\.theme, ...)` 注入一套「白底 + 蓝线」的 Theme，
//      组件内部所有 `theme.xxx` 一次全变，不需要给组件加参数、也不动它一行代码。
//   2. **限高**：卡片态 220pt（任务书给的量级），点右上角放大进全屏。
//   3. **取数**：周期切换 + 指标偏好都在这里，`KLineChart` 只管画。

/// 详情页的 K 线区块：周期切换条 + 图 + 指标图例 + 全屏。
struct ThingsKLineBlock: View {
    /// 由详情页传入（`store.api`），和 Things 其余页面一样走显式依赖，
    /// 不引入任何全局单例——上一版那 11 处 `cannot find 'api'` 就是隐式依赖的代价。
    let api: APIClient
    let symbol: String
    let name: String
    let market: String
    // 3.5.0：删掉了 `caption`。老板：「K 线下方也是，我记观察就行了……
    // 不要在后边显示说记端上什么的。」原来它只放「T+0 标的，当日可平」
    // 这类解释文字，图上方的 T+0 小标记已经表达过，这里纯属重复。

    /// 卡片高度。220 是任务书给的量级：详情页的一个区块，不是全屏图表。
    static let cardHeight: CGFloat = 220

    @State private var period: KPeriod = .day
    @State private var series: BarsSeries?
    @State private var state: ThingsKLineState = .loading
    @State private var prefs: ChartPrefs?
    @State private var slotWidth: CGFloat = KLineChart.defaultSlot
    @State private var cursor: Int?
    @State private var fullscreen = false
    @State private var showSettings = false
    /// 指标面板的保存态与错误：面板自己会写这两个 Binding。
    ///
    /// 3.6.0（P1-5）：从 `String?` 换成按槽位分别记录的集合。
    /// 原来「任一槽在保存」会写成 `savingSlot != nil`，三个 chip 全被禁用，
    /// 用户点完 ma 想接着点 boll 要等 1~2 秒 PUT 回来。现在每个 chip 只禁
    /// 自己（`savingSlots.contains(slot)`），参数面板仍按「有没有槽在保存」
    /// 统一禁用它的保存按钮（避免同一个槽被并发覆盖）。
    @State private var savingSlots: Set<String> = []
    @State private var prefsError: String?
    /// 换周期时自增，让 `.task(id:)` 重新取数并丢弃迟到的旧响应。
    @State private var token = 0

    /// 参数面板要的是「当前正在保存的槽名」，这里按槽位顺序折算成第一个
    /// 仍在保存的槽——面板只关心「有没有槽在保存」，签名保持不变。
    ///
    /// 3.6.0（N-4）：`set(nil)` **只折算移除一个槽**，不许再写 `removeAll()`。
    ///
    /// 为什么这样写：这个 Binding 的签名是 `Binding<String?>`，是给旧面板
    /// `IndicatorSettingsSheet` 用的，它只读不写（面板的保存只经 `onSave`）。
    /// 但 `KLineCard` / `KLinePanel` 的旧实现里确实写过 `savingSlot = nil`——
    /// 一旦有人在 Things 这边照着旧写法补一句，`removeAll()` 会**一次清空
    /// 所有在飞槽位**：其它槽的转圈消失、并发保护失效，而它们的 PUT 还在路上。
    /// 所以 nil 只折算成「移除 getter 会返回的那一个槽」，与 getter 严格对称：
    /// 写 nil = 把当前显示的那个槽标记为结束，其余槽的保存态原样保留。
    /// 如果哪天面板需要真正表达「全部结束」，请改成显式的 `clearAll()` 调用点，
    /// **不要**把这里退回 `removeAll()`。
    private var savingSlotBinding: Binding<String?> {
        Binding(
            get: {
                ChartPrefs.slotOrder.first(where: { savingSlots.contains($0) })
            },
            set: { newValue in
                if let slot = newValue {
                    savingSlots.insert(slot)
                } else if let slot = ChartPrefs.slotOrder.first(where: { savingSlots.contains($0) }) {
                    // 只移除折算出的那一个，见上面的说明。
                    savingSlots.remove(slot)
                }
            })
    }

    /// Things 版配色。`KLineChart` 只认 `Theme` 的这七个字段，
    /// 其余（band/snapshot/snapInk）填成同一族中性色即可，图里用不到。
    private static let whiteTheme = Theme(
        id: "things",
        name: "Things",
        ground: ThingsTheme.background,
        card: ThingsTheme.background,
        band: ThingsTheme.field,
        ink: ThingsTheme.title,
        ink2: ThingsTheme.text,
        ink3: ThingsTheme.secondary,
        accent: ThingsTheme.accent,
        up: ThingsTheme.up,
        down: ThingsTheme.down,
        snapshot: ThingsTheme.field,
        snapInk: ThingsTheme.title,
        snapInk2: ThingsTheme.text,
        divider: ThingsTheme.divider,
        isDark: false)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            periodBar
            slotBar
            chartArea
            if let prefsError = prefsError {
                Text(prefsError)
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.up)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, ThingsMetric.hPad)
        .padding(.top, 12)
        .task(id: token) {
            await load()
        }
        .task {
            await loadPrefs()
        }
        .sheet(isPresented: $showSettings) {
            // 指标设置复用旧组件，同样注白底 Theme，否则它会画出旧的暖灰底。
            IndicatorSettingsSheet(prefs: prefs, savingSlot: savingSlotBinding,
                                   error: $prefsError,
                                   onSave: { slot, on, config in
                                       // 参数面板保存期间也占住该槽：
                                       // 面板据此禁用其它块的保存按钮，避免并发 PUT。
                                       savingSlots.insert(slot)
                                       Task { await saveSlot(slot, on: on, config: config) }
                                   })
                .environment(\.theme, Self.whiteTheme)
        }
        .fullScreenCover(isPresented: $fullscreen, onDismiss: {
            // 退出全屏一定回竖屏。放在 onDismiss 而不是按钮回调里：
            // 手势下滑、系统打断等任何退出路径都会走到这里。
            OrientationLock.shared.exitLandscape()
        }) {
            fullscreenBody
        }
    }

    // MARK: 头部

    private var header: some View {
        HStack(spacing: 8) {
            Text("K 线")
                .font(ThingsTheme.smallFont())
                .foregroundColor(ThingsTheme.secondary)
            if let series = series, series.stale {
                Text("旧数据")
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
            }
            Spacer(minLength: 8)
            Button {
                Haptics.tap()
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(ThingsTheme.iconFont(15))
                    .foregroundColor(ThingsTheme.accent)
                    // 3.6.0：命中区 32×28 → 34×32（下限 30×30）。
                    .frame(width: 34, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("指标设置")

            Button {
                Haptics.tap()
                token += 1
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(ThingsTheme.iconFont(15))
                    .foregroundColor(ThingsTheme.accent)
                    .frame(width: 34, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("刷新 K 线")

            Button {
                Haptics.tap()
                fullscreen = true
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(ThingsTheme.iconFont(14, weight: .medium))
                    .foregroundColor(ThingsTheme.accent)
                    .frame(width: 34, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("全屏查看 K 线")
        }
    }

    /// 周期切换：八个周期一行横滑。分钟组和日线组之间留一道竖线，
    /// 和服务端选择器同一套分组（`KPeriod.group`）。
    private var periodBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(KPeriod.allCases) { option in
                    if option == .day {
                        Rectangle()
                            .fill(ThingsTheme.divider)
                            .frame(width: 1, height: 18)
                            .padding(.horizontal, 2)
                    }
                    Button {
                        Haptics.select()
                        if period != option {
                            period = option
                            token += 1
                        }
                    } label: {
                        Text(option.label)
                            .font(ThingsTheme.chipFont(period == option))
                            .foregroundColor(period == option ? ThingsTheme.accent : ThingsTheme.secondary)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(period == option ? ThingsTheme.accent.opacity(0.10) : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: 槽位开关条（3.6.0）
    //
    // 老板：「K线上边没有那个布林还有均线，这两个可以加上，可以显示一个，
    // 也可以显示两个，加个开关，就像原来最初的版本，2 点多的版本时候那样。」
    //
    // 2.1.0 的 `KLinePanel.kindBar` 就是三个 chip 横排，点一下切换 on/off；
    // 这里按 Things 的视觉重画，交互和口径保持一致：
    //   - 状态**只读服务端 `ChartPrefs`**，不新建本地 @AppStorage
    //     （多端一致是这套设计的核心）；
    //   - 点 chip 先改本地 `prefs` 让图立刻变（乐观更新），请求失败再回滚；
    //   - 三个槽任意组合：只开均线 / 只开布林 / 两个都开 / 都不开；
    //   - 保存中转圈用 `.overlay` 叠在右侧，**不占布局宽度**，否则整行会横向抖；
    //   - `prefs == nil`（还没取到）时三个 chip 全部按关闭态渲染且禁用，
    //     不闪一片空白。
    //
    // ⚙ 按钮保留：它进的是参数（均线周期勾选、布林 N/倍数、副图指标），
    // 和这里的开关是两个入口，分工不同。
    private var slotBar: some View {
        HStack(spacing: 6) {
            slotChip("ma")
            slotChip("boll")
            slotChip("sub")
            Spacer(minLength: 0)
        }
    }

    /// 槽位名 → chip 文案。`sub` 取当前副图种类（MACD / RSI / 均线 / 布林），
    /// 这样老板一眼知道副图里现在是哪一个。
    private func slotLabel(_ slot: String) -> String {
        guard let prefs = prefs else {
            // 布局还没取到时给默认名字，别闪一片空白。
            switch slot {
            case "ma": return "均线"
            case "boll": return "布林带"
            default: return "MACD"
            }
        }
        return prefs.kind(of: slot).label
    }

    private func slotChip(_ slot: String) -> some View {
        let on = prefs?.isOn(slot) ?? false
        let busy = savingSlots.contains(slot)
        // 视觉对齐 Things：圆角 7 和 periodBar 的周期按钮同一套，
        // 高度 28、命中区补到 30。
        return Button {
            Haptics.select()
            toggleSlot(slot)
        } label: {
            Text(slotLabel(slot))
                // 3.6.0（P2-2）：chip 与同屏 periodBar 统一到 14pt 一档。
                .font(ThingsTheme.chipFont(on))
                .foregroundColor(on ? ThingsTheme.accent : ThingsTheme.secondary)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(on ? ThingsTheme.accent.opacity(0.12) : ThingsTheme.field)
                )
                // 转圈叠在 chip 右侧的内边距里：不改 chip 宽度，
                // 三个 chip 不会因为「保存中」横向抖。
                .overlay(alignment: .trailing) {
                    if busy {
                        ProgressView()
                            .scaleEffect(0.6)
                            .frame(width: 8, height: 8)
                            .padding(.trailing, 2)
                    }
                }
                .frame(minHeight: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 3.6.0（P1-5）：只禁**自己**这一个槽——原来 `savingSlot != nil`
        // 会把三个 chip 一起灰掉，用户连着点第二个 chip 没反应。
        // 并发保护仍然保留：同一个槽在保存中时它的 chip 是禁用的，
        // 另外 `toggleSlot()` 里对同一槽还有一道 `savingSlots.contains` 兜底。
        .disabled(prefs == nil || busy)
        .accessibilityLabel("\(slotLabel(slot))开关")
        .accessibilityValue(on ? "开" : "关")
    }

    /// 点 chip：乐观更新 → 发 PUT → 成功用服务端回的全量替换，
    /// 失败回滚到点击前那份并显示 `prefsError`。
    private func toggleSlot(_ slot: String) {
        guard let current = prefs, !savingSlots.contains(slot) else { return }
        let target = !current.isOn(slot)
        // 参数原样带回：开关不动配置，关掉的指标参数还在服务端。
        let config = current.config(of: slot)
        // 快照只活在这个函数 + 那个 Task 里：不落 @State，
        // 免得又长出第二份「本地开关状态」。
        let snapshot = current
        prefs = current.replacing(slot, on: target, config: config)
        savingSlots.insert(slot)
        prefsError = nil
        Task { await saveSlot(slot, on: target, config: config, rollback: snapshot) }
    }

    // MARK: 图

    @ViewBuilder
    private var chartArea: some View {
        switch state {
        case .loading:
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .frame(height: Self.cardHeight)
        case .failed(let message):
            VStack(spacing: 8) {
                Text(message)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Haptics.tap()
                    token += 1
                }
                .font(ThingsTheme.actionFont())
                .foregroundColor(ThingsTheme.accent)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.cardHeight)
        case .loaded:
            if let series = series, !series.bars.isEmpty {
                let layout = ChartLayout.resolve(prefs, bars: series.bars)
                KLineChart(bars: series.bars,
                           period: period,
                           overlays: KOverlays(),
                           layout: layout,
                           compact: false,
                           showVolume: true,
                           slotWidth: $slotWidth,
                           cursor: $cursor)
                    .environment(\.theme, Self.whiteTheme)
                    .frame(height: Self.cardHeight)
                if !layout.legendGroups.isEmpty {
                    legend(layout)
                }
                footnote(series)
            } else {
                Text("该周期暂无数据")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.cardHeight)
            }
        }
    }

    /// 图例：每个指标一组，组名后面跟最新值。没算出来的线不出现。
    private func legend(_ layout: ChartLayout) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(layout.legendGroups) { group in
                HStack(spacing: 10) {
                    ForEach(group.chips) { chip in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(hex: UInt32(truncatingIfNeeded: chip.color)))
                                .frame(width: 6, height: 6)
                            Text(chip.text)
                                .font(ThingsTheme.tinyFont())
                                .foregroundColor(ThingsTheme.secondary)
                        }
                    }
                }
            }
        }
    }

    private func footnote(_ series: BarsSeries) -> some View {
        let source = KLinePanel.sourceText(series.source)
        var parts: [String] = []
        if !source.isEmpty { parts.append(source) }
        if !series.fetchedText.isEmpty { parts.append(series.fetchedText) }
        if !series.note.isEmpty { parts.append(series.note) }
        let text = parts.joined(separator: " · ")
        return Group {
            if !text.isEmpty {
                Text(text)
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .lineLimit(2)
            }
        }
    }

    // MARK: 全屏

    private var fullscreenBody: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(name.isEmpty ? symbol : name)
                        .font(ThingsTheme.titleFont())
                        .foregroundColor(ThingsTheme.title)
                    Text(symbol)
                        .font(ThingsTheme.tinyFont())
                        .foregroundColor(ThingsTheme.secondary)
                    Spacer(minLength: 8)
                    Button {
                        Haptics.tap()
                        fullscreen = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(ThingsTheme.actionFont())
                            .foregroundColor(ThingsTheme.secondary)
                            .frame(width: 40, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("退出全屏")
                }
                periodBar
                slotBar
                if let series = series, !series.bars.isEmpty {
                    let layout = ChartLayout.resolve(prefs, bars: series.bars)
                    KLineChart(bars: series.bars,
                               period: period,
                               overlays: KOverlays(),
                               layout: layout,
                               compact: false,
                               showVolume: true,
                               slotWidth: $slotWidth,
                               cursor: $cursor)
                        .environment(\.theme, Self.whiteTheme)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    legend(layout)
                    footnote(series)
                } else {
                    Text("该周期暂无数据")
                        .font(ThingsTheme.smallFont())
                        .foregroundColor(ThingsTheme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 12)
            .padding(.bottom, 8)
        }
        // 3.5.0：方向改由 `OrientationLock` 全权负责重试，这里**不再**自己
        // 等 0.35s 再补一发。原来那层的两个毛病：
        //   1. 闭包捕获的是 `onAppear` 当时那个 View 结构体副本，`guard fullscreen`
        //      读到的永远是 `true` 的旧值——用户 0.35s 内退出全屏也照样转；
        //   2. 它只在呈现**之后**发请求，而 UIKit 在这之前就因为
        //      `supportedInterfaceOrientations` 还是旧的而拒绝了。
        // 现在：`onAppear` 里立刻抬闸门（同步改 mask + 通知控制器），
        // 真正的几何请求由 `OrientationLock` 在下一轮 runloop 发出并自动重试。
        .onAppear {
            OrientationLock.shared.enterLandscape()
        }
        .statusBarHidden(true)
    }

    // MARK: 数据

    private func load() async {
        await MainActor.run { state = .loading }
        let wanted = period
        do {
            let loaded = try await api.bars(symbol: symbol,
                                            market: ThingsMarket.normal(market),
                                            period: wanted,
                                            limit: wanted.detailLimit,
                                            refresh: false)
            await MainActor.run {
                guard wanted == period else { return }
                series = loaded
                state = loaded.bars.isEmpty ? .failed("该周期暂无数据") : .loaded
            }
        } catch {
            let message = thingsErrorText(error)
            await MainActor.run {
                guard wanted == period else { return }
                series = nil
                state = .failed(message)
            }
        }
    }

    private func loadPrefs() async {
        do {
            let loaded = try await api.chartPrefs()
            await MainActor.run { prefs = loaded }
        } catch {
            // 指标偏好取不到就只画蜡烛，不把整块打成错误态。
            await MainActor.run { prefs = nil }
        }
    }

    /// 写一个槽。3.6.0 起 `rollback` 是「点击前那份布局」：
    /// 参数面板（⚙）调用时传 nil，失败就保持原样（它本来就没做乐观更新）；
    /// 开关 chip 调用时传快照，失败回滚并显示错误。
    private func saveSlot(_ slot: String, on: Bool, config: IndConfig,
                          rollback: ChartPrefs? = nil) async {
        do {
            let updated = try await api.saveChartSlot(slot: slot, on: on, config: config)
            await MainActor.run {
                // 3.6.0（N-1）：**不许** `prefs = updated`。`savingSlots` 允许
                // 两个槽同时发 PUT，而 `updated` 是服务端处理这次 PUT 那一刻
                // 的全量快照：先发的请求后回时，快照里另一个槽还是旧值，
                // 整份覆盖会把刚打开的 chip 弹回去（服务端其实两个都开）。
                // 所以成功也只合并本槽，与失败分支同一口径。
                //
                // ⚙ 面板路径（rollback == nil）同样走这里：面板没做乐观更新，
                // 它这一槽的权威值仍然取自服务端（`updated.slot(slot)`），
                // 只是不再顺手把别的槽一起改掉。
                prefs = ChartPrefs.afterSave(current: prefs, slot: slot, server: updated)
                savingSlots.remove(slot)
                prefsError = nil
            }
        } catch {
            let message = thingsErrorText(error)
            await MainActor.run {
                // 3.6.0（P1-5）：回滚只回滚**自己这一槽**。
                // 快照是点击前那份全量布局；如果期间别的槽也在保存，
                // 整份覆盖会把那个槽的乐观更新一起打回去。所以只从快照里
                // 取本槽的 on/config，其余槽沿用当前 `prefs`。
                if let rollback = rollback {
                    let state = rollback.slot(slot)
                    // 本槽的 config 原样取自快照（`kind` 也在里面），
                    // 不在这里重新推导，免得把副图的种类写坏。
                    let merged = (prefs ?? rollback).replacing(
                        slot, on: state.on, config: state.config ?? IndConfig())
                    prefs = merged
                }
                savingSlots.remove(slot)
                prefsError = message
            }
        }
    }
}

enum ThingsKLineState: Equatable {
    case loading
    case loaded
    case failed(String)
}
