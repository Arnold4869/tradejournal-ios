# 设计稿阶段代码核对报告（与任务书第 3 节的差异）

阅读范围：iOS 仓库 `TradeJournal/Models/*.swift`、`TradeJournal/Services/*.swift`（未打开 `TradeJournal/Views/` 任何文件）、服务端仓库 `internal/store/models.go` 及 `plans.go`、`watch.go`、`daytrade.go`、`validate.go`、`internal/web/api.go`、`account_api.go`、`timeline_api.go`、`reviews_pending_api.go`、`equity_api.go`。

## 1. 字段 / 枚举与任务书描述不一致或更细的地方

1. **复盘结果取值**：服务端与 iOS 使用 `win` / `loss` / `breakeven` / `open`，不是任务书写的 `be`；`open` 表示未结束（模型展示为「未结束」）。`Review` 除结果、系统 R、偏差标签、执行教训、是否遵守计划外，还包含 `pnl` 和 `psych_note`。
2. **计划状态**：服务端 `plans.go` 只允许 `planned` / `entered` / `closed` / `reviewed` / `cancelled`（`watching` 是 watch-only）。iOS 的 `PlanStatus` 枚举多了一个 `watching`（显示「关注中」），但服务端拒绝写入该状态；「关注中」是 `Watch` 的状态。`Watch` 状态为 `watching` / `converted` / `dropped`。
3. **关注「关注度」不是独立分数**：`Watch.priority` 是整数 1/2/3（高/中/低），界面按 3/2/1 颗星展示；没有单独的 attention 字段。`Watch` 还带有 `market`、`direction`、`strategy_id`、`strategy_name`、`notes`、`trigger_condition`、`dropped_reason`、`plan_id`、`source` 关联，以及服务端计算的 `signal`（`state` = in_range/below/above/no_range、`text` 中文短语、`gap_pct`）。
4. **watch 也携带完整仓位信息**：`Watch` 有 `account_size` / `risk_pct` / `watch_stop` / `watch_batches` 和只读 `size`，并会继承到由它转换出的计划；任务书只把仓位参数列在 Plan 下。
5. **T+0 有三态信息**：服务端在每个 Plan / Watch / Holding / AccountFill 上下发 `day_trade`、`day_trade_certain`、`day_trade_reason`。部分场内基金名称不足以分类时 `day_trade_certain=false`，界面应显示「待确认」而不是直接 T+1（原因文案为 `day_trade_reason`，如「无法判断该基金是否支持 T+0，请在交易软件确认」）。iOS 模型里的 `DayTrade.swift` 只是旧服务端缺字段时的本地兜底，不是业务口径。
6. **账户 / 持仓字段多于任务书**：
   - 账户级：`cash`、`market_value`、`total_assets`、`realized`、`unrealized`、`total_pnl`、`pnl_pct`（本金为 0 时为 null）、`day_pnl`（无行情时为 JSON null，不能当 0）、`prices_missing`、`quote_note`、`initial_capital`。
   - 持仓级：`weight`（占总资产 %，无价时为 null，服务端算）、`realized`（已实现）、`chg` / `chg_pct`（当日涨跌，可为 null）、`quote_note`、`day_trade_certain` / `day_trade_reason`。
   - 任务书说账户有「净值曲线」：曲线不在 `GET /account`，而由独立端点 `GET /api/v1/account/equity?days=` 返回（含 `total` / `cash` / `market_value` / `pnl` / `pnl_pct` / `priced` / `missing`）。
7. **成交是两条线**：`Plan.Trades` 是挂靠在计划下的成交（`POST /api/v1/plans/{id}/trades`），账户持仓成交是独立接口 `GET/POST/PATCH/DELETE /api/v1/account/trades`，返回裸数组 `[AccountFill]`。账户级建仓不一定带关联计划。`AccountFillBody` 不接收 `day_trade`（T+0 由服务端判定），但响应的 `apiAccountFill` 会带 `day_trade_certain` / `day_trade_reason`（iOS 的 `AccountFill` 模型目前只解 `day_trade`）。
8. **平仓 / 盘后聚合结果由服务端给**：`Plan.PnL` 包含 `bought_qty`、`sold_qty`、`open_qty`、`avg_cost`、`realized`、`unrealized`、`total_fees`、`mark_price`、`mark_source`（current/last_trade/none）、`total_pnl`、`risk_per_unit`、`r_multiple`、`has_r`、`has_trades`（`has_trades=false` 时应显示「—」而不是 0）。
9. **Plan 还有任务书未列的文本与结构**：`timeframe`、`thesis`、`invalidation`、`worst_case`、`plan_snapshot` + `snapshot_at`（立项原文快照）、`source_watch_logs`（改自 watch 后保留的只读观察日志）、`psych_answers`（按模板问题 key 的 `{checked,note}`）与 `checklist_answers`（`map[string]bool`）、`psych_score`、`mood` 多选标签、`strategy_kind`、`current_price`、`quote`。
10. **策略模板与词表**：存在可增删改、复制、重置的 `Template`（`entry_criteria` / `exit_rules` / `stop_rules` / `psych_checks` / `is_builtin` / `has_default` / `sort_order`）；`GET /templates` 同时返回权威 `mood_tags`（默认 7 个：平静/急躁/FOMO/焦虑/亢奋/报复性/疲惫），不是客户端写死。偏差标签是服务端约定的 10 个固定词：提前进场、追高、挪止损、情绪加仓、该走没走、仓位超标、计划外交易、没设止损、频繁交易、其它。
11. **策略类型与市场枚举**：`StrategyKind` 的 API 值是 `trend` / `swing` / `bottom` / `arb` / `custom`（app 显示 趋势/波段/抄底/套利/自定义，兼容旧 `arbitrage`）；`Market` 为 `stock` / `fund` / `futures` / `hk` / `us` / `other`；方向为 `long` / `short`。
12. **仓位字段与口径**：Plan / Watch 都以只读 `size` 对象返回完整计算（`ok`、`reason`、`entry`、`stop`、`risk_amount`、`per_share_risk`、`qty`、`notional`、`account_pct`、`over_account`、`batches`）；`account_size` 是可空（nil = 未填、不产出股数），不是全局设置；`plan_batches` / `watch_batches` 是分批入场目标（与止盈目标 `plan_targets` 同结构 `{price, ratio, note}`、方向相反）；`plan_size` 是文本备注。仓位失败时 `ok=false` + 中文 `reason`，不应显示 0 股。
13. **统计接口比任务书多**：`stats` 还包含按策略的 `open` / `breakeven` / `gross_win` / `gross_loss` / `profit_factor` + `has_profit_factor`、按月的 `sum_pnl`、按标的的 `sum_pnl`、`total_plans` / `total_trades` / `total_review` / `total_open` / `overall_win` / `overall_avg_r`；遵守计划分组用 `follow`（`group` 机器值 + 展示标签）。
14. **以下现有端点 / 能力任务书未提**：
    - `GET /api/v1/dashboard`（旧概览聚合：`active_plans`、`watch_todos`、`month_count`、`top_tags`、`pending_review_count`、`open_watch`、`position_count`）
    - `GET /api/v1/reviews`（复盘 feed）与 `GET /api/v1/reviews/pending`（待复盘列表，含 `entry_avg` / `exit_avg` / `system_r` / `holding_days` / `trades_count`）
    - `GET /api/v1/symbols/{code}/meta`（T+0 静态判定）与 `GET /api/v1/symbols/{code}/timeline`（单标的聚合时间线：position、summary、events）
    - `GET /api/v1/bars`、`GET/PUT /api/v1/chart/prefs`（指标配置），`GET /api/v1/quote`、`GET /api/v1/quote/search`
    - `POST /api/v1/plans/{id}/price/sync`、`POST /api/v1/watches/{id}/logs/sync`（手动同步报价/打点）
    - `POST /api/v1/watches/{id}/convert`（关注转计划，继承 sizing/strategy）
    - `GET /api/v1/keys`、`DELETE /api/v1/keys/{id}`；`POST /api/v1/login` 支持 `long_lived`（永久 API key）与 7 天会话 token。

## 2. 与任务书一致、已确认的部分

- 计划状态核心集合 `planned/entered/closed/reviewed/cancelled`、平仓后（closed/reviewed）交易逻辑锁定。
- 目标可分批（`plan_targets`，`{price, ratio, note}`）。
- 计划心理分、情绪多选、检查清单、立项原文快照、来源关注日志。
- 成交字段：方向 buy/sell、数量、价格、手续费、时间、备注。
- 持有与账户的市值、现价、浮动盈亏、占比、已实现、当日涨跌、T+0 标记均由服务端下发（客户端不自行计算）。
- `size` 与 T+0 为服务端计算/判定；客户端仅展示与转发表单。
