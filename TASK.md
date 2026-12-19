# 任务书：TradeJournal 原生 iOS App（SwiftUI）

## 一、背景

服务端已完成并在生产运行：Go + SQLite 单二进制，Docker 部署，局域网 `http://192.168.1.28:4900`。

本次任务是**从零写一个原生 iOS App**（SwiftUI，不是网页壳），对接服务端的 JSON API。

### 已就绪的服务端

仓库 `/volume1/docker/dev/repos/tradejournal`，已实现完整 JSON API（`internal/web/api.go`），**51 项断言实测全过**。API 契约见第二节，不要改服务端代码。

### 你要交付的

新仓库 `/volume1/docker/dev/repos/tradejournal-ios`（目录已建好，`project.yml` 已写好，`VERSION` 还没建）。产出 = GitHub Actions 能编出 `TradeJournal-unsigned.ipa`。

---

## 二、服务端 API 契约（已实测，照此实现客户端）

Base URL 由用户在 App 里填（默认 `http://192.168.1.28:4900`），所有路径前缀 `/api/v1`。

### 认证

```
POST /api/v1/login
Body: {"password": "..."}
200: {"token": "64位hex", "expires_at": "RFC3339"}
401: {"error": "口令不正确"}
429: {"error": "尝试次数过多，请稍后再试"}
```

之后每个请求带 `Authorization: Bearer <token>`。token 有效期 7 天。
401 表示过期，需重新登录。

```
POST /api/v1/logout     200: {"ok": true}
GET  /api/v1/me         200: {"ok": true}    ← 用来校验 token 是否还有效
```

### 计划（Plan）

`GET /api/v1/plans?status=&market=&symbol=&strategy_id=&limit=`
→ `{"plans": [Plan...]}`

`GET /api/v1/plans/{id}` → Plan
`POST /api/v1/plans` → 201 + Plan
`PATCH /api/v1/plans/{id}` → 200 + Plan
`DELETE /api/v1/plans/{id}` → 200 `{"ok":true}`
`POST /api/v1/plans/{id}/status` body `{"status":"closed"}` → 200 + Plan
`POST /api/v1/plans/{id}/trades` body Trade → 201 + Plan（返回更新后的整个计划）
`DELETE /api/v1/plans/{id}/trades/{tid}` → 200 + Plan
`PUT /api/v1/plans/{id}/review` body Review → 200 + Plan
`GET /api/v1/plans/{id}/review` → Review | null

**Plan 结构（JSON 字段名，注意都是 snake_case）：**

```json
{
  "id": 1,
  "symbol": "600519", "name": "贵州茅台",
  "market": "stock",              // stock | futures | other
  "direction": "long",            // long | short
  "strategy_id": 1,               // 可 null
  "strategy_name": "趋势跟随",
  "strategy_kind": "trend",       // trend | swing | bottom | arbitrage
  "timeframe": "日线",
  "status": "planned",            // watching|planned|entered|closed|reviewed|dropped
  "plan_entry": "1560-1580",      // 文本，不是数字
  "plan_stop": 1500.0,            // 可 null
  "plan_targets": [{"price":1650.0,"ratio":50.0,"note":"第一档"}],
  "plan_size": "10%",
  "risk_pct": 2.5,                // 可 null

  "thesis": "缩量回踩200日线",      // 立项理由
  "invalidation": "跌破1500",      // 什么情况证明我错了
  "worst_case": "亏1.5%",         // 最坏情况

  "psych_score": 4,               // 1-5，可 null
  "mood": ["平静"],               // 已选的情绪标签（服务端只回已选的）
  "psych_answers": {"calm": {"checked": true, "note": "呼吸平稳"}},
  "checklist_answers": {"trend_above_ma": true},

  "plan_snapshot": "【冻结原文】...",  // ⚠️ 核心字段，见下
  "snapshot_at": "RFC3339",       // 可 null
  "current_price": 1680.0,        // 可 null

  "created_at": "RFC3339",
  "planned_at": "RFC3339",        // 可 null
  "entered_at": "RFC3339",        // 可 null
  "closed_at": "RFC3339",         // 可 null
  "source_watch_id": null,

  "trades": [
    {"id":1,"side":"buy","qty":50.0,"price":1575.0,"fee":0.0,
     "traded_at":"RFC3339","note":""}
  ],
  "review": {
    "id":1, "result":"win",        // win|loss|breakeven|open
    "r_multiple": null,            // 手填备注，客户端不要用它算统计
    "pnl": null,
    "deviation_tags": ["过早止盈"],
    "execution_note":"...", "psych_note":"...", "lesson":"...",
    "followed_plan": false,
    "reviewed_at":"RFC3339"
  },
  "pnl": {
    "bought_qty":100.0, "sold_qty":100.0, "open_qty":0.0,
    "avg_cost":1567.5,
    "realized":10850.0, "unrealized":0.0, "total_fees":0.0,
    "mark_price":1676.0,
    "total_pnl":10850.0,
    "r_multiple":1.6074,          // ⚠️ 系统算的 R，UI 显示用这个
    "has_r": true,                // false 时显示 "—" 不要显示 0
    "has_trades": true            // false 时所有金额显示 "—" 不要显示 0
  }
}
```

**`plan_snapshot` 是产品的命门**：立项时把整份计划冻结成文本，之后逐字节不变。
- 详情页必须把快照单独、显眼地展示（这是"当时的我"）
- 编辑页**绝对不能**把快照回传（服务端会忽略，但客户端不该发）
- 平仓后交易逻辑锁定（entry/stop/targets 不可改），只有 thesis/invalidation/worst_case 等备注类可编辑

**`pnl.r_multiple` 与 `review.r_multiple` 是两回事**：
- `pnl.r_multiple` = 系统从实际成交算出来的 → **所有统计、所有显示都用它**
- `review.r_multiple` = 用户手填的备注 → 客户端**不显示、不参与计算**

### 关注（Watch）

`GET /api/v1/watches?status=watching&market=` → `{"watches": [Watch...]}`
`GET /api/v1/watches/{id}` → Watch
`POST /api/v1/watches` → 201 + Watch
`PATCH /api/v1/watches/{id}` → 200 + Watch
`DELETE /api/v1/watches/{id}` → 200
`POST /api/v1/watches/{id}/drop` body `{"reason":"..."}` → 200 + Watch
`POST /api/v1/watches/{id}/restore` → 200 + Watch
`POST /api/v1/watches/{id}/logs` body `{"date":"2026-12-19","price":182.5,"note":"..."}` → 201 + Watch
`POST /api/v1/watches/{id}/convert` body 同 Plan 创建体 → 201 + Plan

**Watch 结构：**

```json
{
  "id": 1, "symbol": "300750", "name": "宁德时代",
  "market": "stock", "direction": "long",
  "thesis": "等右侧确认",
  "watch_low": 180.0, "watch_high": 190.0,   // 可 null，观察区间
  "trigger_condition": "放量突破185",          // 触发条件（文本）
  "status": "watching",                       // watching | converted | dropped
  "priority": 2,                              // 0-3，数字越大越急
  "created_at": "RFC3339",
  "dropped_reason": "",
  "notes": "",
  "plan_id": null,                            // converted 后指向生成的计划
  "logs": [{"id":1,"date":"2026-12-19","price":182.5,"note":"缩量横盘"}]
}
```

### 模板

`GET /api/v1/templates` → `{"templates": [Template...], "mood_tags": ["平静","急躁","FOMO","焦虑","亢奋","报复性","疲惫"]}`

```json
{
  "id":1, "name":"趋势跟随", "kind":"trend",
  "description":"顺着中期趋势做右侧",
  "entry_criteria": [{"key":"trend_above_ma","label":"价格站上20日线"}],
  "exit_rules": ["跌破10日线离场"],
  "stop_rules": ["跌破前低止损"],
  "psych_checks": [{"key":"calm","label":"我现在心跳平稳吗"}],
  "is_builtin": true
}
```

内置 4 套：`trend` 趋势 / `swing` 波段 / `bottom` 抓底 / `arbitrage` 套利。
`psych_checks` 是**交易心理自检**，用户要求「对照《交易心理学》的自检」，这是核心功能，必须完整支持。

### 首页与统计

`GET /api/v1/dashboard` →
```json
{
  "active_plans": [Plan...],   // status=planned 和 entered
  "watch_todos": [Watch...],   // status=watching
  "month_count": 3, "month_wins": 2, "month_win_rate": 66.7,
  "month_avg_r": 0.74,         // 可 null
  "month_pnl": 14270.0,
  "top_tags": [{"tag":"过早止盈","count":3}],
  "pending_count": 1,          // 已平仓未复盘
  "open_watch": 2,
  "position_count": 1
}
```

`GET /api/v1/stats` → Stats（字段用 Go 默认命名，**PascalCase**，注意跟其它接口不同）：
```json
{
  "Strategies": [{"StrategyID":1,"StrategyName":"趋势","Kind":"trend","Plans":5,
                  "Reviewed":3,"Open":2,"Wins":2,"Losses":1,"Breakeven":0,
                  "WinRate":66.7,"AvgR":0.74,"SumPnL":14270,"GrossWin":0,
                  "GrossLoss":0,"ProfitFactor":0,"HasProfitFactor":false}],
  "Follow": [{"Group":"yes","Reviewed":2,"Open":0,"Wins":2,"WinRate":100,"AvgR":1.2}],
  "TopTags": [{"Tag":"过早止盈","Count":3}],
  "Months": [{"Month":"2026-12","Reviewed":3,"Wins":2,"WinRate":66.7,"SumPnL":14270,"AvgR":0.74}],
  "Symbols": [{"Symbol":"600519","Name":"贵州茅台","Reviewed":1,"Wins":1,"WinRate":100,"SumPnL":10850}],
  "TotalPlans": 5, "TotalTrades": 12, "TotalReview": 3, "TotalOpen": 2,
  "OverallWin": 66.7, "OverallAvgR": 0.74
}
```

`GET /api/v1/reviews?limit=50` → `{"reviews":[{...}]}`

### 错误约定

非 2xx 一律 `{"error": "中文消息"}`。客户端要把它显示给用户，不要吞掉。
常见：400 参数错误 / 401 未登录或过期 / 404 不存在 / 429 登录太频繁 / 500 服务端错误。

---

## 三、UI 设计规范（老板已拍板，不可改）

视觉方向：**iOS 原生分组卡片**。老板提供的参考截图量出来的精确值：

### 配色（6 套主题，用户在设置里选，可自定义底色+强调色）

```swift
struct Theme {
    let id: String; let name: String
    let ground: Color    // 页面底色
    let card: Color      // 卡片色
    let ink: Color       // 主文字
    let ink2: Color      // 次要文字
    let ink3: Color      // 三级文字/占位
    let accent: Color    // 强调色（按钮/选中/链接）
    let up: Color        // 涨（红）
    let down: Color      // 跌（绿）
    let snapshot: Color  // 快照卡底色（与白卡区分）
    let snapInk: Color   // 快照卡主文字
    let snapInk2: Color  // 快照卡次要文字
    let divider: Color
}
```

| # | 名称 | ground | card | accent | up | down | snapshot |
|---|---|---|---|---|---|---|---|
| 1 | 冷灰蓝 | #F5F6F9 | #FFFFFF | #3C60CC | #A83048 | #306C48 | #EEF1F9 |
| 2 | 暖纸墨 | #F2F0EA | #FFFDF9 | #6B5B3E | #9E3A2E | #3C6B4A | #F0EADC |
| 3 | 夜间 | #14161B | #1C1F26 | #7B93F5 | #E0708A | #5FAE85 | #232733 |
| 4 | 墨绿账本 | #EFF2EE | #FFFFFF | #2F6B4F | #A03A3A | #2F6B4F | #E7EFE7 |
| 5 | 石墨单色 | #F2F2F1 | #FFFFFF | #1F1F1F | #A83232 | #2C6644 | #EAEAE8 |
| 6 | 靛蓝夜色 | #EEEFF5 | #FFFFFF | #4B3FA8 | #A53048 | #2F6B6B | #ECEBF7 |

默认 = 1 冷灰蓝。设置页要有主题选择器：2×3 网格，每格三个色块预览（ground/card/accent），选中打勾；下面两个 `ColorPicker` 自定义底色和强调色。

### 卡片规范（关键，老板三次强调过）

- **禁止左侧色条**（老板原话「卡片前面会多一个颜色的条，没必要」）
- **禁止边框**（不要 `stroke`）
- 靠**极轻的阴影**做悬浮感：`0 2px 10px rgba(22,25,34,.055)` + `0 1px 2px rgba(22,25,34,.035)`
- 圆角 **16pt**
- 卡片左右边距 **21pt**（在 390pt 屏上）
- 卡片间距 **12pt**
- 段落之间留白 24pt 左右

### 层级（老板原话「融为一体了，要层次分明」）

层次靠三样，不靠装饰：
1. 底色与卡片色的差（ground 灰 / card 白）
2. 阶段标题带序号圆圈：「① 立项时写的」「② 实际执行」「③ 复盘」
3. 快照卡用不同的底色（snapshot），与白卡明显区分

### 字体

- 中文：系统字体（`Font.system`）
- 数字：**必须等宽** `Font.system(.body, design: .monospaced)` 或 `.monospacedDigit()` —— 账簿感命门，所有价格/金额/R 倍数都对齐
- 快照卡正文：**衬线** `Font.system(.body, design: .serif)`（呼应"账本"）
- 字号：大标题 25pt semibold / 卡片标题 16pt semibold / 正文 13pt / 辅助 11pt

### 页面清单（必须全部实现）

1. **登录页** — 服务器地址 + 口令，首次进显示，登录后存 Keychain（token）+ UserDefaults（地址）
2. **首页** — 月度 KPI 三格（已实现/胜率/平均R）+ 待复盘提醒 + 持仓中列表 + 关注中列表 + 最近复盘
3. **计划列表** — 按状态分段（持仓中/已计划/已平仓），搜索框
4. **计划详情** ← **最重要**，三段结构：
   - 顶部：股票名/代码/状态/策略 + KPI 卡（加权成本 / 已实现 / R倍数）
   - ① 立项时写的：快照卡（衬线字 + 米黄底 + "已冻结"角标）+ 买点/止损/止盈档位/仓位/信心分 网格
   - ② 实际执行：成交流水（买/卖标记 + 价格 + 数量 + 日期）+ 加成交按钮
   - ③ 复盘：执行说明/心理说明/教训 + 偏差标签 + 是否按计划
5. **新建/编辑计划** — 选策略模板 → 动态渲染 entry_criteria 清单 + psych_checks 自检 + 情绪标签多选 + 心理分 1-5
6. **成交录入** — 买/卖、数量、价格、手续费、时间、备注
7. **复盘录入** — 结果（盈/亏/平/未结束）、偏差标签多选、三段文本、是否按计划
8. **关注列表** — 按优先级排序，显示触发条件、观察区间、观察天数
9. **关注详情** — 观察日志时间线 + 加日志 + 转计划按钮
10. **统计页** — 总览 KPI + 按策略/按月份/按标的/偏差标签频次
11. **设置页** — 服务器地址、主题选择、关于、**检查更新**、退出登录

### 交互要求

- 下拉刷新（`.refreshable`）
- 加载态：骨架屏或 `ProgressView`，不要空白
- 空态：有意义的文案（「还没有交易计划」「去关注一只」），不是空白
- 错误态：显示服务端返回的 `error` 消息 + 重试按钮
- 删除/平仓要二次确认
- 平仓后 UI 要提示"交易逻辑已锁定"

---

## 四、版本更新检查（老板明确要求）

「记得要实现可以提示升级，可以从 github 下最新的 ipa」

- GitHub 仓库：`Arnold4869/tradejournal-ios`
- Releases API：`GET https://api.github.com/repos/Arnold4869/tradejournal-ios/releases/latest`
- 取 `tag_name`（如 `v1.2.0`）与 App 内 `VERSION` 文件比对
- 有新版本 → 设置页显示红点 + 弹窗「发现新版本 v1.2.0」→ 按钮「去下载」打开 Safari 到 release 的 `.ipa` asset 直链
- 触发时机：App 启动时静默检查一次（失败不打扰用户）+ 设置页手动检查
- 因为免费签名只有 7 天，App 无法自更新，只能引导用户重新侧载 —— 弹窗文案要说明这一点

---

## 五、工程要求

### 项目结构

```
tradejournal-ios/
├── project.yml                 # 已写好，不用改
├── VERSION                     # 需新建，内容 "1.0.0"
├── Info.plist                  # 由 xcodegen 从 project.yml 生成，不用手写
├── TradeJournal/
│   ├── TradeJournalApp.swift   # @main
│   ├── Models/
│   │   ├── Plan.swift          # Codable，字段与 API 一一对应
│   │   ├── Watch.swift
│   │   ├── Template.swift
│   │   ├── Stats.swift
│   │   ├── Review.swift
│   │   └── Theme.swift         # 6 套主题定义
│   ├── Services/
│   │   ├── APIClient.swift     # 所有网络请求
│   │   ├── SessionStore.swift  # token + 服务器地址持久化（Keychain）
│   │   └── UpdateChecker.swift # GitHub release 检查
│   ├── Views/
│   │   ├── LoginView.swift
│   │   ├── RootView.swift      # TabView 容器
│   │   ├── HomeView.swift
│   │   ├── PlanListView.swift
│   │   ├── PlanDetailView.swift    ← 核心
│   │   ├── PlanEditView.swift
│   │   ├── TradeEntryView.swift
│   │   ├── ReviewEditView.swift
│   │   ├── WatchListView.swift
│   │   ├── WatchDetailView.swift
│   │   ├── StatsView.swift
│   │   └── SettingsView.swift
│   ├── Components/
│   │   ├── FloatingCard.swift  # 统一卡片样式（阴影/圆角，无边框无色条）
│   │   ├── KPIStrip.swift
│   │   ├── SnapshotCard.swift
│   │   └── EmptyStateView.swift
│   └── Assets.xcassets/        # 需建 AppIcon（可以留空占位）
└── .github/workflows/build.yml # 照 launcher 的 workflow 改
```

### CI（照 `/volume1/docker/dev/repos/launcher/.github/workflows/` 抄）

- runner `macos-15`，`xcode-select` 切 `Xcode_26.3.app`
- `xcodegen generate` → `xcodebuild -sdk iphoneos CODE_SIGNING_ALLOWED=NO`
- 打 `Payload/` → `zip` 成 `TradeJournal-unsigned.ipa`
- PlistBuddy 写 `CFBundleShortVersionString`（读 VERSION 文件）
- `actions/upload-artifact@v4`，artifact 名 `TradeJournal-unsigned-ipa`
- 注意：Launcher 用 Xcode 26.3 是因为要 Liquid Glass API；本项目**不需要** Liquid Glass，但用同一个 Xcode 版本最省事

### 硬性约束

1. **iOS 16.0 最低**（project.yml 已定）。不要用 iOS 17+ 独有 API：
   - ❌ `Observable` 宏（iOS 17+）→ 用 `ObservableObject` + `@Published`
   - ❌ `ContentUnavailableView`（iOS 17+）→ 自己写空态
   - ❌ `.scrollTargetBehavior` / `.scrollPosition`（iOS 17+）
   - ❌ `Chart` 框架的部分 API（`SectorMark` 等）
   - ❌ `.onChange(of:) { oldValue, newValue in }` 两参版本（iOS 17+）→ 用单参版本
   - ❌ `NavigationStack(path:)` 的 `NavigationPath` 在 iOS 16 可用，OK
   - ✅ 用 `@StateObject` / `@ObservedObject` / `@EnvironmentObject`
2. **零第三方依赖**（不加 SPM 包）。网络用 `URLSession` + `async/await`，JSON 用 `Codable`。
3. **Swift 5 语法**，不用 Swift 6 严格并发（避免 `Sendable` 报错堆）。
4. **无 `git commit` / `git push`** —— 你只写代码，提交由我审完后自己做。
5. 所有临时产物写进 `_out/`（gitignored）。
6. **NAS 是 Linux，没有 Swift 工具链，你无法本地编译验证**。所以：
   - 代码要写得保守，宁可啰嗦不要花哨
   - 括号/大括号必须配平（用脚本自查）
   - 所有 `Codable` 字段必须与 API 契约逐字对应（大小写、snake_case）
   - **必须**写一份 `_out/SELF-REVIEW.md`：逐文件列出你检查了什么、发现了什么问题、怎么修的

---

## 六、验收标准

你交付时必须在 `_out/REPORT.md` 里给出：

1. **文件清单** — 每个文件的行数
2. **自查结果** — 括号配平脚本输出、Codable 字段与 API 契约对照表
3. **iOS 16 兼容性核查** — 列出所有用到的 API，标注最低版本，确认没有 iOS 17+ 的
4. **UI 规范核查** — 确认无左侧色条、无边框、阴影值正确、圆角 16、边距 21
5. **未完成项** — 如果有，明确说是什么、为什么

**不要**在报告里说"应该能编译"——你无法验证就说无法验证，把风险点列出来。

---

## 七、禁止清单

- ❌ 不改服务端仓库 `/volume1/docker/dev/repos/tradejournal`
- ❌ 不 `git commit` / `git push` / 不建 GitHub 仓库
- ❌ 不引入第三方依赖
- ❌ 不用 iOS 17+ API
- ❌ 不写左侧色条/卡片边框（老板明确否决过）
- ❌ 不把 `plan_snapshot` 回传给服务端
- ❌ 不用 `review.r_multiple` 做任何显示或计算
- ❌ 不在任务中途停下问问题 —— 拿不准就选保守方案并在报告里说明
