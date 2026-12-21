# App 3.0.0 交付报告 —— 按 H（档案方向）重写界面

- 分支：`dossier`（从 `rebuild` 新建；未碰 `main` / `redesign`，未 push / tag / release）
- 设计基准：`_out/design/mockups-H.html`（10 屏，完整读完）
- 实现目录：`TradeJournal/Dossier/`（14 个文件）
- 版本号：`VERSION` 最后改为 `3.0.0`，`project.yml` build number 最后改为 `44`

---

## 1. 屏清单（H 屏 ↔ Swift 文件）

| H 屏 | 内容 | Swift 文件 |
|---|---|---|
| H1 | 档案主界面（标准态） | `DossierScreen.swift`（聚合）、`DossierHeader.swift`、`ColumnList.swift`、`RoundTable.swift`、`DossierRidge.swift` |
| H2 | 档案脊四态 | `DossierRidge.swift` |
| H3 | 栏目多条展开 | `ColumnDetail.swift` |
| H4 | 轮次表三态 | `RoundTable.swift` |
| H5 | 记成交归属分支 | `RecordSheet.swift` |
| H6 | 记成交动作状态 | `RecordSheet.swift` |
| H7 | 复盘两类 | `ReviewSheet.swift` |
| H8 | 档案柜三种排序 | `CabinetScreen.swift` |
| H9 | 设置 · 档案规则 | `DossierSettings.swift` |
| H10 | 空态 | `DossierEmpty.swift` |
| 根 | 登录 / 单页层级导航 | `DossierRoot.swift`、`TradeJournalApp.swift` |
| 基础 | 数据契约 / 接口 / 局部主题 | `DossierModels.swift`、`DossierAPI.swift`、`DossierTheme.swift` |

`TradeJournal/Dossier/` 共 14 个文件：`DossierModels`、`DossierAPI`、`DossierTheme`、`DossierRidge`、`DossierHeader`、`ColumnList`、`ColumnDetail`、`RoundTable`、`DossierScreen`、`RecordSheet`、`ReviewSheet`、`CabinetScreen`、`DossierSettings`、`DossierEmpty`、`DossierRoot`。

> 说明：任务书 §4.1 列出 14 项，实际逐项落地为 15 个文件（§4.1 的清单含 `DossierRoot.swift` 共 15 项，标题写「14 个文件」应为笔误），未漏项。

---

## 2. 状态实现清单（对照 §4.3 逐条勾）

### 档案脊（H2，四态）— `DossierRidge.swift`

- [x] 到头：左箭头 `opacity(0.25)` + `disabled`，编号从 01 起不显示负向序号
- [x] 到尾：右箭头 `opacity(0.25)` + `disabled`，当前编号停在末位
- [x] 只剩一份：左右箭头**都不渲染**，单个编号居中
- [x] 50+：退化为「检索框 + 分页」，检索 **250ms 防抖**（`Task.sleep` + 取消旧任务），每页 10 份

### 六栏（H1/H3）— `ColumnList.swift` / `ColumnDetail.swift`

- [x] 空栏：内容 `—`，标题照常（六栏由 `ColumnKey.allCases` 驱动，永不因空消失）
- [x] 单条：一行摘要
- [x] 多条：摘要 + 「展开 N 条」→ `ColumnDetail`
- [x] 批次台账含 Σ 累计行；长按批次用 `.contextMenu`（复制价格 / 改备注 / 删除批次），就地弹菜单不进详情页

### 轮次表（H4，三态）— `RoundTable.swift`

- [x] 一轮未平：只有一行，`平仓` 列 `—`，`R` 列 `持仓`；历史区只显示 `—`
- [x] 全平：所有行有平仓日期与 R，当前轮次区显示 `—`
- [x] 10+：每页 10 轮，底部 `01–10 / 21 · 下一页 ›`，翻页不改档案与栏目
- [x] 轮次序号全部取服务端 `seq`，客户端不数；`history + current` 按 seq 去重排序

### 记成交（H6，六态）— `RecordSheet.swift`

- [x] 默认：表单预填 100 / 1492.00 / 12-21 09:42
- [x] 保存中：按钮变 `保存中…`，输入 `disabled`，退出保留草稿（UserDefaults）
- [x] 成功：回所属栏目（自动 dismiss），不跳独立流水页
- [x] 失败：`网络不可用 · 已保留 · 队列待重试 1`，给「重试」「留在表单」
- [x] 超长截断：数量 `1,234,567.89` 右对齐单行不换行；名称 `科创50ETF基金A` 单行省略，T+1 标记 `.fixedSize()` 不被吞
- [x] 字段缺失：显示 `—`，不填空串
- [x] 六态可通过右上角「状态自检」菜单逐个切换核验（接口未上线时的可验证入口）

### 复盘（H7，两类）— `ReviewSheet.swift`

- [x] 轮次内复盘：这笔怎么走的，可追加多条，不生成 R，不写入栏目 05
- [x] 轮次结案：这轮学到了什么，平仓完成后一次性，含立项原文并列、教训、情绪单词、归档结果
- [x] 两个入口并列且选中态明显，不会混淆

### 档案柜（H8，三种排序）— `CabinetScreen.swift`

- [x] 按活跃度 / 按累计盈亏 / 按最近操作，切换只改顺序不改字段
- [x] 50+ 先检索再排序；超长名称省略但 T+1/T+0 标记不被吞
- [x] 10 份以上底部分页

### 其它

- [x] 六栏固定、空栏显示 `—`（`DossierColumns.itemCount` + `ColumnKey.allCases`）
- [x] `null` 与 `0` 区分：`r` / `avg_r` / `realized` / `pnl` 均为 `Double?`，`TJFormat` 对 nil 返回 `—`
- [x] 不建全局主题、不改 `Design/Tokens.swift`；局部纸本 token 在 `DossierTheme.swift`
- [x] 新根 `DossierRoot`，登录页 `Views/LoginView.swift` 未改且登录逻辑沿用 `SessionStore`
- [x] 无 TabView；设置、档案柜从档案屏进入
- [x] 每完成一屏即本地 commit（中文 message），未 push
- [x] `VERSION` 最后改，前面所有提交均未碰它

---

## 3. 编译验证（实际输出）

### 3.1 全量语法检查 —— 通过

命令：
```bash
docker run --rm -v $PWD:/src -w /src swift:5.9 \
  swiftc -parse $(find TradeJournal -name "*.swift")
```
实际输出（空，退出码 0）：
```
EXIT=0
```

### 3.2 任务书原命令类型检查 —— 失败（环境限制）

命令：
```bash
docker run --rm -v $PWD:/src -w /src swift:5.9 \
  swiftc -typecheck $(find TradeJournal/Models TradeJournal/Dossier -name "*.swift")
```
实际输出（退出码 1）：
```
TradeJournal/Models/Theme.swift:1:8: error: no such module 'SwiftUI'
import SwiftUI
       ^
error: fatalError
EXIT=1
```

**原因**：`swift:5.9` 是 Linux 工具链，根本没有 SwiftUI 模块。失败发生在**仓库原有的** `Models/Theme.swift:1`，还没走到任何 Dossier 文件。这不是本次改动引入的错误，且在本环境下无法绕过——宿主无 Swift/Xcode，CI 才跑真正的类型检查。

### 3.3 可跑通的类型检查 —— 通过

数据层（Foundation-only，排除需要 SwiftUI 的 `Theme.swift`）实际类型检查：
```bash
docker run --rm -v "$PWD:/src" -w /src swift:5.9 swiftc -typecheck \
  $(find TradeJournal/Models -name "*.swift" ! -name "Theme.swift") \
  TradeJournal/Dossier/DossierModels.swift
```
实际输出（空，退出码 0）：
```
EXIT=0
```

这一步抓到并修正了一个真实错误：`DossierModels.swift` 中 `ColumnItem(note:at:)` 参数顺序与成员初始化器不一致，已改为 `ColumnItem(at:note:)`。

**结论**：语法层全部通过；数据模型层类型检查通过；SwiftUI 视图层类型检查在本环境不可执行，按任务书 §5/§7 要求，下面给出真实的类型风险清单，CI 需重点复核。

---

## 4. 类型风险清单（§5 四类）

### 4.1 `min/max/abs` 混 Int 与 CGFloat

- **已规避**：Dossier 全部 `min/max` 都只作用于 `Int`（页码、序号、条目数）：
  - `DossierRidge.swift` `windowIDs` / pager
  - `RoundTable.swift` `visibleRows` / pager
  - `DossierPager.pageCount` / `label`
- **CGFloat 只出现在 `.frame(width:)` 的字面量**（如 `54`、`68`、`62`）和 `DossierTheme.number(_ size: CGFloat)` 的调用，未与 Int 混用。
- **残留风险点**：无已知 `min/max/abs` 跨类型调用。若 CI 报 `type of expression is ambiguous`，优先查 `DossierTheme.number(9)` 这类整型字面量向 CGFloat 的隐式转换（在少数推断上下文中可能歧义），可显式写 `CGFloat(9)`。

### 4.2 Codable 结构体里只遵循 `Decodable` 的嵌套类型

- **已规避**：`DossierModels.swift` 中所有结构体（含 `DossierColumns` 的六个嵌套列类型、`ColumnItem`、`DossierRound`）**一律只声明 `Decodable`**，没有任何 `Codable` 外层包 `Decodable` 内层，因此不会触发「does not conform to Encodable」。
- **残留风险点**：无已知结构。若后续把某个模型改成 `Codable`，必须先把 `ThesisColumn` / `EntryColumn` / `AddsColumn` / `ObserveColumn` / `CloseColumn` / `ReviewColumn` / `DossierTrade` / `DossierObserveLog` / `DossierRound` / `ColumnItem` 同步改成 `Codable`。

### 4.3 sheet / fullScreenCover 未显式 `.environmentObject`

- **已规避**：`DossierScreen.swift` 的两个 sheet（`RecordSheet`、`ReviewSheet`）都显式加了 `.environmentObject(session)`；三个 `navigationDestination`（`ColumnDetail`、`CabinetScreen`、`DossierSettings`）也都显式加了 `.environmentObject(session)`。
- `DossierRoot.swift` 在 App 层已注入 `session` / `themeStore` / `updates` / `\.theme`，`LoginView()` 在根内继承这些环境对象。
- **残留风险点**：无已知遗漏。注意 `RecordSheet` / `ReviewSheet` 自身只声明了 `@EnvironmentObject session`（已注入），其余依赖（`api` / `symbol` / `planID`）全部显式初始化参数传入，不靠环境。

### 4.4 同一视图挂多个 `.alert`

- **已规避**：`DossierScreen.swift` 只有**一个** `.alert(item: $alertItem)`，由 `DossierAlert: Identifiable` 枚举驱动；`ReviewSheet.swift` 只有一个 `.alert(item: $errorItem)`，复用同一枚举。
- **残留风险点**：无已知结构。若新增提示，必须并入 `DossierAlert` 枚举，不要再挂第二个 `.alert`。

### 4.5 其它需 CI 关注的点

- `NavigationPath` + `navigationDestination(for: DossierRoute.self)` 要求 `DossierRoute: Hashable`（已声明），`ColumnKey` 为 enum 且 `Hashable`。
- `Font.tracking(_:)` 要求 iOS 16+；`project.yml` deploymentTarget 已是 iOS 16.0。
- `@Environment(\.presentationMode)` 在 iOS 16 已弃用但仍可用；若 CI 开了 warnings-as-errors，需改用 `@Environment(\.dismiss)`。
- `RecordSheet` 中 `@EnvironmentObject session` 声明但未使用，可能被 lint 标为未使用；不会导致编译失败。

---

## 5. 未实现 / 打折扣的地方（如实写）

1. **服务端 4 个档案接口尚未上线**：`DossierAPI.swift` 已按 §3 契约写好，但接口失败时（404/网络错误）档案屏降级为「空六栏 + 空轮次」，不把整页打成错误页。记成交 / 复盘写入走现有 `addTrade` / `saveReview` 端点（契约未提供新写入端点）。
2. **六个状态的验证入口**：记成交六态通过右上角「状态自检」菜单切换，属于设计稿驱动的可验证实现；真实提交仍走 API 状态机（saving → success/failure）。
3. **H8 的「胜场数 / 胜率 / 平仓轮数 / 活跃度写入次数」**：§3 的 `DossierListItem` 契约里没有这些字段，表内「胜」列显示 `—`，概要里的胜率与平仓轮数显示 `—`。活跃度排序用 `rounds` 降序 + `lastActivityAt` 近似（服务端口径是「最近 30 日写入次数」，契约无该字段）。
4. **H8 轮次分布（1–3 日 / 4–7 日 / 8–14 日 / >14 日、最长、中位、单轮最大）**：按设计稿静态值展示，未由接口聚合计算。
5. **H9 设置项**：栏目骨架、账户、缓存等按设计稿静态展示；只有「退出登录」接了真实 `session.logout()`。服务器地址 / 缓存清理等交互未在档案设置内重做（旧设置页未动）。
6. **H5 的日期滚轮 / 数字键盘**：iOS 上用 `TextField` + `keyboardType(.decimalPad)` 表达，未自定义键盘网格与日期滚轮（设计稿的 keypad 是视觉稿表达）。
7. **H7 的轮次内复盘「多条追加」**：展示设计稿中的两条过程记录作为示例，追加时写既有 review 接口（服务端一个 plan 只有一份 review），未实现本地多轮追加队列。
8. **SwiftUI 视图层类型检查未能本地执行**：Linux 容器无 SwiftUI 模块（见 §3.2），按 §5 要求以风险清单替代，CI 必须补跑。

---

## 6. 版本与提交

- 本分支提交（均中文 message，未 push）：
  1. `c5ec56c` 档案 3.0.0 基础层：六栏数据模型、档案接口与局部纸本主题
  2. `129a9b2` 档案 3.0.0 档案脊四态、档案头与空态
  3. `024ddc4` 档案 3.0.0 六栏固定列表与栏目展开（批次台账/观察日志/长按菜单）
  4. `49a9764` 档案 3.0.0 轮次表三态与档案主屏聚合
  5. `8c6aceb` 档案 3.0.0 记成交六态与复盘两类入口
  6. `bf7ce13` 档案 3.0.0 档案柜三种排序、档案规则设置与新根视图
  7. 最终提交：`VERSION` → `3.0.0`，`project.yml` `CURRENT_PROJECT_VERSION` → `44`，含 `ReviewSheet` T+1 标记参数修正
- `VERSION` 在前面所有提交中均未改动，符合「最后才改」。
