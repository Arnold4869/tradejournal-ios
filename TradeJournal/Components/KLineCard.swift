import SwiftUI

/// 详情页里的 K 线卡片：周期切换 + 指标开关 + 蜡烛图 + 来源与新鲜度说明。
///
/// 周期放在本地 `@State` 而不是导航参数：K 线是同一页里的一个视图，
/// 换周期不该改变页面身份，也不该在返回时重置。
///
/// 指标布局不放在本地：它存在服务端 `chart_prefs`，网页和 App 共用一份。
/// 在手机开的均线，回到电脑上打开就是同一个样子——这才是「多端一致」。
///
/// 卡片和全屏共用这一个状态宿主：全屏只是换了个外壳（`KLinePanel`），
/// 数据、周期、捏合宽度全是同一份，退出全屏后卡片上接着用。
struct KLineCard: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    var symbol: String
    /// 标的名称（「这是哪只票」的主信息）。空串或和代码相同时 header 不渲染，
    /// 避免出现「601988 K线 601988」。标识文字恒用 ink/ink2，不跟涨跌变色。
    var name: String = ""
    var market: String
    var overlays: KOverlays

    @State private var period: KPeriod
    @State private var series: BarsSeries?
    @State private var state: LoadState = .loading
    /// 每次切换/刷新自增，用来让 `task(id:)` 重新取数，
    /// 同时也丢掉上一周期的响应（换周期时旧请求可能后到）。
    @State private var token = 0

    /// 服务端布局。nil 表示还没取到（或取失败），此时只画蜡烛。
    @State private var prefs: ChartPrefs?
    /// 正在写的那一槽，用来禁掉重复点击；写失败要能看见原因。
    @State private var savingSlot: String?
    @State private var prefsError: String?
    @State private var showSettings = false
    /// 蜡烛宽度（双指捏合调整）。提到卡片这一层是因为头部要放复位按钮，
    /// 而这个状态在图里，卡片够不着。全屏与卡片共用同一个值。
    @State private var slotWidth: CGFloat = KLineChart.defaultSlot
    /// 点刷新时置位，让下一次 load 带 `refresh=1` 跳过服务端缓存。
    @State private var forceRefresh = false

    /// 全屏开关。全屏用 `.fullScreenCover`：它铺满整屏、没有卡片圆角与
    /// 内边距，正是「放大看行情」要的样子；sheet 会留一圈圆角和下拉条。
    @State private var fullscreen = false

    /// 光标选中的那根，nil = 未选中。
    ///
    /// 放在这里而不是 KLineChart 内部：图外面包着 ScrollView，缩放或滚动
    /// 都会重建 Canvas，内部 @State 会被冲掉；而读数条要读同一个下标，
    /// 两处各算一遍一定会漂移。卡片态与全屏共用这一份。
    @State private var cursor: Int?

    /// 1.19.0：外部（观察日志行）要求把图定位到某一天。
    ///
    /// 透传给 `KLineChart(scrollToDate:)`，由它找下标、设光标、必要时抬高
    /// `slotWidth`，然后回调 `onConsumeScroll` 把调用方那一份清回 nil——
    /// 不清的话同一个日期再点一次不会触发 `onChange`。
    ///
    /// 为什么是「设光标」而不是「滚动画布」：画布是一整块 `Canvas`，
    /// SwiftUI 没有「滚到画布内某像素」的 API（见 KLineChart 那段注释）。
    var scrollToDate: String? = nil
    var onConsumeScroll: (() -> Void)? = nil

    /// 全屏当前是否横屏。只驱动按钮图标与字号；真正的方向由
    /// OrientationLock 持有，这里只是它的一份界面镜像。
    @State private var isLandscape = true

    init(symbol: String, name: String = "", market: String, overlays: KOverlays = KOverlays(),
         period: KPeriod = .day, scrollToDate: String? = nil,
         onConsumeScroll: (() -> Void)? = nil) {
        self.symbol = symbol
        self.name = name
        self.market = market
        self.overlays = overlays
        self.scrollToDate = scrollToDate
        self.onConsumeScroll = onConsumeScroll
        _period = State(initialValue: period)
    }

    private var layout: ChartLayout {
        return ChartLayout.resolve(prefs, bars: series?.bars ?? [])
    }

    var body: some View {
        TJSpan(padding: TJSpace.page, bottomRule: true) {
            panel(fullscreen: false)
        }
        .task(id: token) {
            await load()
        }
        .task {
            await loadPrefs()
        }
        .sheet(isPresented: $showSettings) {
            settingsSheet
        }
        .fullScreenCover(isPresented: $fullscreen, onDismiss: {
            // 退出全屏一定回竖屏。放在 onDismiss 而不是按钮回调里：
            // 手势下滑、系统打断等任何退出路径都会走到这里。
            OrientationLock.shared.exitLandscape()
        }) {
            fullscreenBody
        }
    }

    // MARK: 面板

    private func panel(fullscreen: Bool) -> KLinePanel {
        // 1.18.0：点图进全屏，**只在卡片态**传回调。
        // 1.19.0：改成**双击**图进全屏（单击容易误碰），全屏态仍传 nil——
        // 全屏里双击只清光标，退出只走右上角 ×。
        //
        // 这里刻意不写 `fullscreen ? nil : { setFullscreen(true) }` 这种内联
        // 三元：闭包字面量在 `(() -> Void)?` 的三元分支里会让类型推断
        // 多一层歧义（CI 报 ambiguous 的常见形态）。拆成一个显式标注的
        // 局部常量，读起来也清楚「全屏态没有这个入口」。
        let onTapChart: (() -> Void)? = fullscreen ? nil : { setFullscreen(true) }
        return KLinePanel(period: $period, series: $series, state: $state,
                          prefs: $prefs, savingSlot: $savingSlot,
                          prefsError: $prefsError, slotWidth: $slotWidth,
                          cursor: $cursor,
                          layout: layout, symbol: symbol, name: name,
                          overlays: overlays,
                          fullscreen: fullscreen, isLandscape: isLandscape,
                          onSelectPeriod: selectPeriod,
                          onRefresh: refresh,
                          onResetSlot: { slotWidth = KLineChart.defaultSlot },
                          onToggleSlot: toggleSlot,
                          onOpenSettings: { showSettings = true },
                          onExpand: { setFullscreen(!fullscreen) },
                          onToggleOrientation: toggleOrientation,
                          onTapChart: onTapChart,
                          scrollToDate: scrollToDate,
                          onConsumeScroll: onConsumeScroll)
    }

    /// 全屏外壳：铺满屏幕、无卡片、无页面内边距，图吃掉剩余高度。
    ///
    /// 横屏下左右安全区（刘海）也要让开，否则日期标签会被挡住。
    private var fullscreenBody: some View {
        ZStack {
            theme.ground.ignoresSafeArea()
            panel(fullscreen: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 4)
        }
        .onAppear {
            // 进全屏就转横屏。设备开着方向锁时转不过去，此时竖屏全屏
            // 照常可用——只是没转，不是坏掉。
            //
            // 为什么延迟 0.35s：`.fullScreenCover` 的 onAppear 在呈现动画
            // 还没结束时就会触发，此时 presented VC 可能尚未 attach 到
            // window，iOS 16 会**静默丢弃** requestGeometryUpdate（不报错、
            // 不回调），表现就是「点了全屏还是竖着」。等动画结束再请求。
            // 所以这里**不再**同步调一次 enterLandscape()：那一次必然被丢弃，
            // 留着只会让「到底哪一次生效」变得不可知。
            //
            // 回调里必须再判一次 fullscreen：用户完全可能在 0.35s 内就
            // 退出了，不能在一个已经关掉的 cover 上转屏。
            //
            // 用 `DispatchQueue.main.asyncAfter` 而不是 `Task { @MainActor in }`：
            // 两者的闭包都跑在主线程，但后者是 @Sendable 闭包，在 Swift 5.9
            // 的严格并发下捕获 self（View 结构体非 Sendable）会产生告警；
            // 这里只是延后一次主线程回调，DispatchQueue 版本零告警、零歧义。
            // 这里也不提前写 isLandscape：@State 的初值 true 表达的就是
            // 「这张全屏要横着看」的意图，0.35s 后拿到真实结果再校正。
            // 提前写成 false 会让按钮在这 0.35s 里闪一下「切到横屏」。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                guard fullscreen else { return }
                OrientationLock.shared.enterLandscape()
                // 1.17.0：这里校正的是「实际朝向」而不是 mask 镜像。
                // `isLandscape` 这个 @State 的初值 true 是「这张全屏要横着
                // 看」的**意图**；0.35s 后拿 `actualIsLandscape`（读
                // windowScene.interfaceOrientation）校正——设备方向锁拦下
                // 转屏时，按钮图标显示的是真实方向，不再停在意图上。
                isLandscape = OrientationLock.shared.actualIsLandscape
            }
        }
        .statusBarHidden(true)
    }

    @ViewBuilder
    private var settingsSheet: some View {
        IndicatorSettingsSheet(prefs: prefs, savingSlot: $savingSlot,
                               error: $prefsError, onSave: saveSlot)
    }

    // MARK: 动作

    /// 只翻转 `fullscreen` 这个开关。
    ///
    /// 方向切换刻意不放在这里，而是放在 `.fullScreenCover` 的 onAppear /
    /// onDismiss：那是唯一能保证「不管从哪条路退出，都回到竖屏」的位置。
    private func setFullscreen(_ on: Bool) {
        fullscreen = on
    }

    /// 全屏里手动切横竖。
    ///
    /// 只读 OrientationLock 的返回值来更新图标，不等系统回调：
    /// 方向锁下 requestGeometryUpdate 会失败，等回调就会永远等不到，
    /// 按钮看起来像卡住。这里选择「立刻有反馈」，代价是图标可能与
    /// 实际方向短暂不一致——比转圈好。
    private func toggleOrientation() {
        isLandscape = OrientationLock.shared.toggle()
    }

    private func selectPeriod(_ item: KPeriod) {
        period = item
        state = .loading
        series = nil
        // 换周期后同一个下标指向的是完全不同的一根，光标必须清掉，
        // 否则读数条会在新数据上继续显示一个错位的值。
        cursor = nil
        token += 1
    }

    private func refresh() {
        state = .loading
        cursor = nil
        token += 1
        forceRefresh = true
    }

    private func toggleSlot(_ slot: String) {
        let on = !(prefs?.isOn(slot) ?? false)
        var cfg = prefs?.config(of: slot) ?? IndConfig()
        cfg.kind = (prefs?.kind(of: slot) ?? .macd).rawValue
        saveSlot(slot, on, cfg)
    }

    // MARK: 布局读写

    private func loadPrefs() async {
        do {
            let loaded = try await session.api.chartPrefs()
            await MainActor.run {
                prefs = loaded
                prefsError = nil
            }
        } catch {
            // 布局取不到不该让 K 线开不了：图照画，只是没有指标。
            // 但要说一句，否则用户会以为是自己没开。
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                prefsError = "指标设置暂不可用：\(message)"
            }
        }
    }

    private func saveSlot(_ slot: String, _ on: Bool, _ config: IndConfig) {
        savingSlot = slot
        Task {
            do {
                let updated = try await session.api.saveChartSlot(slot: slot, on: on, config: config)
                await MainActor.run {
                    prefs = updated
                    prefsError = nil
                    savingSlot = nil
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    prefsError = "保存失败：\(message)"
                    savingSlot = nil
                }
            }
        }
    }

    // MARK: 取数

    private func load() async {
        let wanted = period
        let force = forceRefresh
        forceRefresh = false
        do {
            let loaded = try await session.api.bars(symbol: symbol, market: market,
                                                    period: wanted,
                                                    limit: wanted.detailLimit,
                                                    refresh: force)
            await MainActor.run {
                // 换周期后旧请求可能后到：周期对不上就丢掉。
                guard wanted == period else { return }
                series = loaded
                state = loaded.isEmpty ? LoadState.failed("该周期暂无数据") : LoadState.loaded
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                guard wanted == period else { return }
                series = nil
                state = .failed(message)
            }
        }
    }
}
