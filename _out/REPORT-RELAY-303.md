# RELAY-303 交付报告：App 3.2.0 × 服务端 0.19.0

任务来源：老板原话逐字转达（第三轮真机试用 3.1.0 反馈）。验收标准：**把所有功能都实现。**

老板原话反馈三条：
1. 主页面那几个按钮点了有反应了，但**他正常保存的东西没有加载出来**；
2. **设置页面不对**；
3. **还有一些隐藏的入口啥的也不对**。

---

## 一、结论

| 端 | 分支 | 版本 | 提交 | 可核验产物 |
|---|---|---|---|---|
| 服务端 | `master` | **0.19.0** | `abde3c4` | `tradejournal:0.19.0`，`GET /healthz` → `{"status":"ok","version":"0.19.0"}`，容器 healthy |
| App | `dossier` | **3.2.0**（build 53） | `0c77d75` + `01d611b` + `3b4ffeb` + `4275dae` | CI run `50946410647` 成功，`_out/ipa303/TradeJournal-unsigned.ipa` 实测 `CFBundleShortVersionString=3.2.0` |

线上逐动作实测脚本 `_out/relay303_verify.py`，原始输出 `_out/relay303_verify.log`：**46 项 `[PASS]` 断言全部通过，0 失败**，探针数据全部清理（剩余探针档案 `total=0`，本金恢复 0）。

---

## 二、根因：为什么老板「正常保存的东西没有加载出来」

**这是服务端的口径硬伤，不是 App 的显示问题。**

老板在真机上点了空态「建关注」，App 真实地把关注写进了服务端（`POST /api/v1/watches` 返回 201）——但服务端 `ListDossiers` **只按 plan 聚合档案**，只有关注、还没有计划的标的根本不生成档案。结果：

- 线上库里实际躺着老板保存的 **3 条关注**（`sz161725` 白酒基金LOF、`sz159985` 豆粉ETF华夏、`sz159206` 卫星ETF永赢，最早 12-20 就存了）；
- 而 `GET /api/v1/dossiers` 一直回 `total: 0`，App 打开永远是「档案为空」；
- 更糟的是档案明细接口还会对这类标的回 **404**（`dossierExists` 只数 plan），就算列表能显示也点不进去。

「建关注」成功 → 档案列表刷新 → 还是空 → 用户看到的就是「我保存的东西没加载出来」。

### 修复（服务端 0.19.0）

- `internal/store/dossier.go`：
  - `ListDossiers` 纳入纯关注标的：轮次 0、活跃 = 还在看、name/market 来自关注记录、最后活动时间含关注与观察日志时间；检索按标的/名称同样命中；
  - `DossierRounds` / `DossierColumns` 对纯关注标的从 watchlist 补 name/market，**关注理由进栏目 01 立项**，观察栏照常聚合真实日志；
  - `dossierWatches` / `dossierWatch` 批量/单个读关注，同 symbol 取最新一条；
  - `DossierSummary` 的标的总数把纯关注标的算进去；
  - `CountDossierWatches` 新增；`dossierExists`（web 层）同时数 plan 与 watch，明细接口不再 404。
- 部署后实测：老板的 3 条关注**全部出现在档案列表**，`sz161725` 的六栏聚合正常（name=白酒基金LOF、market=fund）。

### 回归

`internal/web/dossier_api_test.go` 新增 `TestDossierWatchOnlySymbol`：建关注 + 写观察日志 → 列表必含该标的 → 明细三接口 200 → thesis 带关注理由 → observe 带主键 → summary 计入 → 不存在的标的仍 404。`go test ./...` 全量 PASS（`_out/relay303_gotest.log`）。

---

## 三、设置页面：哪里不对，改成了什么

对照唯一视觉基准 `_out/design/mockups-H.html` 的 **H9 设置 档案规则**，3.1.0 的设置页缺了设计稿里的行（轮次编号 / 默认风险比例 / 单笔风险额上限 / 仓位口径 / 离线保留 / 待同步 / 提醒时间），还多了设计稿没有的行（服务端地址 / 服务端版本）。本轮 `DossierSettings.swift` 按 H9 逐行重排，且**每个值都是真的，没有一个写死的假数字**：

| H9 行 | 3.2.0 实现 |
|---|---|
| 档案结构 6 行（栏目模板/空栏标记/栏目顺序/轮次判定/**轮次编号**/归档字段） | App 行为的事实陈述，与实现一一对应 |
| 本金 | `GET/PUT /api/v1/account` 真实读写，可修改 |
| 默认风险比例（1.0%，accent） | 本地持久化设置（UserDefaults），**会真的预填进「建关注 / 建计划」的 risk_pct**（服务端 position.Calc 的百分比口径，1.0 = 1%） |
| 单笔风险额上限（5,000） | 本地持久化设置，可修改 |
| 仓位口径（服务端字段） | 事实陈述：仓位数量由服务端 `internal/position` 计算 |
| 缓存时间 | `OfflineStatus` 真实缓存命中时间，无缓存显示「实时」 |
| 离线保留 | 设计稿写「30 日」但实现里不存在按天回收——**如实显示真实口径「20 MB 容量」**（ResponseCache 超 20MB 按 mtime 回收到 15MB），不照抄假数字 |
| 待同步 | 记成交页退出时留在本地的草稿数（`tj.dossier.draft.*`），这些草稿确实还没提交到服务端 |
| 提醒时间（09:25 · 15:30） | **真实本地通知**：开启后每天 09:25「开盘前」、15:30「收盘后」各一条（UNUserNotificationCenter，开启时才申请权限，关闭即全部撤销）；未开启显示「未开启 · 点此开启」 |
| 退出登录 | 保留（设计稿之外但功能必需） |

---

## 四、隐藏的入口：哪里不对，改成了什么

逐个排查了 App 里所有非显性入口（右上 … 菜单、六栏点击、栏目长按菜单、空栏点击、档案脊边界），两处真问题：

1. **记成交（无进行中轮次时）**：`planID == nil` 时表单要求用户**对着一份已选中的档案再手输一遍标的代码**——「记成交」这个入口不认当前档案。3.2.0：标的/名称/市场从当前档案预填（`dossierMarket` 参数，非法市场值回退 stock），有草稿时草稿优先。
2. **复盘（未选中档案时）**：空态下进复盘会显示残缺文案「为 新建一轮计划」。3.2.0：改为明确指引「请回到主屏，用档案脊选中一份档案，再从右上菜单进复盘」，不给没有 symbol 的「建计划」按钮。
3. 顺带把「建关注 / 建计划」的 `risk_pct` 接上设置页的默认风险比例，设置页不再是一个摆设。

其余隐藏入口经线上实测全部可用（见下表）。

---

## 五、逐个用户动作：线上验证

以下每一项在 `_out/relay303_verify.log` 都有真实状态码与回读断言（46 项全过）：

### 反馈一：保存的东西能加载
| 用户动作 | 能不能用 | 接口 | 验证 |
|---|---|---|---|
| 空态建关注 → 档案列表立刻出现 | ✅（原来永远不出现） | `POST /api/v1/watches` → `GET /api/v1/dossiers?search=` | 201 → total=1，轮次 0、活跃（log:反馈一段） |
| 老板已存的 3 条关注 | ✅（原来 0 条可见） | `GET /api/v1/dossiers` | `sz161725` 等 3 条全部在列 |
| 打开纯关注档案 | ✅（原来 404） | `GET /dossiers/{sym}/columns`、`/rounds`、`/columns/observe` | 200；name 来自关注记录；关注理由进立项栏 |
| 档案柜汇总 | ✅ | `GET /dossiers/summary` | total 计入纯关注标的 |

### 反馈三：隐藏入口
| 用户动作 | 能不能用 | 接口 | 验证 |
|---|---|---|---|
| 无轮次记成交（先建轮次） | ✅ | `POST /plans` → `POST /plans/{id}/trades` | 轮次 0 → 1，栏目 02 带真实主键 |
| 长按批次「改备注 / 删除」 | ✅ | `PATCH/DELETE /plans/{id}/trades/{tid}` | 回读备注变化、删除后为空 |
| 观察栏「＋ 新增观察」/ 长按改备注 / 删除 | ✅ | `POST/PATCH/DELETE /watches/{id}/logs…` | 主键齐全、回读一致 |
| 复盘两类（轮次内 open / 结案 result+R） | ✅ | `PUT /plans/{id}/review` | 结案后六栏保留、R=-0.5 回读一致 |
| 右上 … 菜单（档案柜/复盘/设置） | ✅ | 路由与接口同上 | 各自数据源 200 |

### 反馈二：设置页
| 用户动作 | 能不能用 | 接口 | 验证 |
|---|---|---|---|
| 查/改本金 | ✅ | `GET/PUT /api/v1/account` | 读写一致，探针后恢复 |
| 行情联想（建关注/建计划） | ✅ | `GET /api/v1/quote/search?q=茅台` | 200 |
| 净值曲线 | ✅ | `GET /api/v1/account/equity?days=30` | 200 |
| 登出后令牌失效 | ✅ | `POST /api/v1/logout` → `/me` 401 | 如实失效 |

---

## 六、合规与备注

- 未改 `main` / `rebuild` / `redesign` 分支；未读 `TradeJournal/Views/` 下任何文件；产物只写 `_out/`。
- 服务端 `go test ./...` 全量 PASS（`_out/relay303_gotest.log`，golang:1.24-alpine + goproxy.cn）；镜像构建日志 `_out/relay303_dockerbuild.log`。
- App 本地 `bash _out/typecheck.sh` RESULT: PASS（`_out/relay303_typecheck.log`）；真实编译以 CI run `50946410647` 成功为准。
- 本轮踩坑记录：docker 内 Go 模块默认代理不可达，需 `GOPROXY=https://goproxy.cn,direct`；`go.mod` 要求 go ≥ 1.23。
- 已知设计取舍：H9「离线保留 30 日」按真实口径显示为「20 MB 容量」（实现里没有按天回收，不照抄假数字）。
