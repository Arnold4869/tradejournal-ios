# 设计稿 v7 交付报告（H / I）

执行：CodeBuddy（ACP）· hy4flash · 分支 `rebuild`
基准：H ← `mockups-E.html`（commit `f5c456d`）；I ← `mockups-D.html`（commit `0095a00`）
产物：`_out/design/mockups-H.html`、`_out/design/mockups-I.html`、`_out/design/README.md`（新增 §9–§11）

## 1. 做了什么

这一单不是出新方向，而是把老板选定的 E / D 各自深化成可直接开工的实现级规格。两版都保持原核心交互模型不变，只补真实 App 必须具备、概念稿通常省略的东西：每个动作的完整状态、真实数据边界、iOS 输入方式、导航路径、服务端字段对照。

- H：10 屏。档案脊四态（到头 / 到尾 / 单份 / 50+ 检索分页）、六栏空/单/多条密度与长按菜单、轮次表三形态、记成交归属分支与 6 种动作状态、复盘两类、档案柜三种排序。
- I：10 屏。周历跨周与无数据周、月历下钻三态（有数据 / 无交易 / 未来）、三时段空态与 15:00 后、标的线程长/并发/平仓再建仓、记成交补录与价差、合计小样本抑制百分比、离线队列与冲突。

## 2. 自检实际输出

命令与判定标准来自任务书 §5，实际输出如下（原样粘贴）：

```
=== mockups-H.html ===
竖线(期望0): 0
圆角(期望<=2): 0
投影(期望0): 0
外链(期望0): 0
屏数(期望8-10): 10
口语(期望0): 0
原文1(期望>=1): 2
原文2(期望>=1): 2
=== mockups-I.html ===
竖线(期望0): 0
圆角(期望<=2): 1
投影(期望0): 0
外链(期望0): 0
屏数(期望8-10): 10
口语(期望0): 0
原文1(期望>=1): 2
原文2(期望>=1): 2
```

结果：**全部符合**。说明：I 的 1 处 `border-radius` 是基准 D 原有的圆点样式 `.wdot,.node i{border-radius:50%;}`，非卡片容器；未新增任何圆角盒子。

额外核对（核心特征未丢失）：

```
H 核心词：档案 36 处 / 栏目 21 处 / 轮次 33 处
I 核心词：周历 9 处 / 月历 7 处 / 三时段 4 处 / 纸本 7 处
```

## 3. 两版差异对比

| 维度 | H（基于 E 档案） | I（基于 D 融合） |
| --- | --- | --- |
| 组织坐标 | 标的 × 轮次（对象维度） | 日期 × 时段（时间维度） |
| 屏幕切换方式 | 横向翻档案、同栏展开、轮次游标 | 周历切周、月历选日下钻、线程就地展开 |
| 主视图 | 一份档案的六栏骨架 + 当前轮次 | 周历条 + 三时段议程 + 纸本流水 |
| 空态表达 | 六栏空栏以 `—` 标记；档案 0 份时轮次区显示 `—` | 空时段折叠为一行保留标题与 0；无数据周保留七点空心；无交易日保留下钻区 |
| 边界处理 | 档案脊到头/到尾/单份/50+ 检索分页 | 跨周滑动、未来日不可下钻、15:00 后时段改名 |
| 长内容 | 长数字右对齐不换行，长名单行省略且 T+0 标记保留 | 长名单行截断；线程「更早 19 条向下展开」 |
| 记成交 | 按方向决定写入当前轮次还是结案后生成下一轮；归档式 | 可补录昨天；价差只陈述处理口径不提问 |
| 复盘 | 轮次内复盘（过程，可追加）与轮次结案（教训，一次性）分离 | 单笔复盘（计划原文 + 执行过程 + 情绪 + 教训），纸本横线笔记 |
| 统计 | 档案柜按标的汇总，三种排序 | 合计页按策略汇总，小样本抑制百分比 |
| 离线 | 待同步计数、缓存时间戳 | 待同步队列 + 幂等键 + 同步中 + 冲突并存 + 完成 |
| 共同点 | 均无 Tab Bar、无列表→详情跳转、无竖线装饰、无卡片容器、无提问；T+0/T+1 均为名后纯字符标记 | 同左 |

**未改动的核心模型**：H 保留 E 的「档案 / 栏目 / 轮次」及六栏骨架；I 保留 D 的「周历 / 月历 / 三时段 / 纸本」及时间轴三时态。深化只加完成度，不替换方向。

## 4. 需新增的接口清单

按实现优先级排列。标「加字段」的是在现有接口上扩展，不是新建端点。

| 优先级 | 接口 / 字段 | 用途 | 归属 |
| --- | --- | --- | --- |
| P0 | `GET /api/v1/calendar?month=` → `days[].pnl`, `days[].count` | 月历按日已实现盈亏着色。现有 `account/equity` 的 `points[].pnl` 是逐日净值变动，口径不符，必须新增，否则会把浮盈波动画成盈利日 | I |
| P0 | `GET /api/v1/dossiers/{symbol}/rounds` | 轮次表（当前/历史、分页）与档案柜轮次计数。服务端目前只有 plan/trade/review，没有 round 实体 | H |
| P0 | `POST /api/v1/sync/batch`（`client_id` 幂等，冲突返回服务端版本） | 离线待同步队列与冲突并存处理 | H / I |
| P0 | `GET /api/v1/today?date=` | 三时段待办（盘前/盘中/盘后 + 15:00 后状态） | I（§3 方向 C 已列） |
| P1 | `GET /api/v1/stream?before=&limit=&type=&symbol=&date=` | 跨标的当日流水、41 条合并流、按游标分页 | I |
| P1 | `GET /api/v1/week?from=&to=` | 周历条按日 has/done 点（可由 calendar 派生） | I |
| P1 | `GET /api/v1/dossiers?search=&page=` | 50+ 档案检索与分页 | H |
| P1 | `GET /api/v1/dossiers/{symbol}/observations` | 跨计划/关注的观察日志合并 | H |
| P2 | `Symbols[].Rounds`, `LastActivityAt`, `Activity30d`（加字段） | 档案柜按活跃度 / 最近操作 / 轮次排序 | H |
| P2 | `batches[].seq`（加字段） | 加减仓批次序号稳定聚合 | H |
| P2 | `GET /api/v1/symbols/{code}/timeline` 增加 `before` / `limit`（加参数） | 标的线程「更早事件」分页；现有接口已返回 `events[]` | I |
| P3 | `GET /api/v1/stats/matrix?group=pattern` | 情形样本数。F 的概念，H/I 当前无情形坐标，仅记录口径供实现单判断 | 无（F 沿用） |

**现成可直接用的接口**：`GET /api/v1/plans`、`GET /api/v1/plans/{id}`、`GET /api/v1/plans/{id}/review`、`PUT /api/v1/plans/{id}/review`、`GET /api/v1/watches`、`GET /api/v1/watches/{id}`、`GET /api/v1/reviews/pending`、`GET /api/v1/stats`（含 `Strategies[].Reviewed` 样本数）、`GET /api/v1/account/equity`（账户净值）、`GET /api/v1/quote`、`GET /api/v1/symbols/{code}/meta`、`GET /api/v1/symbols/{code}/timeline`（单标的线程）、`POST /api/v1/plans/{id}/trades`、`POST /api/v1/account/trades`。

**可裁剪**：`GET /api/v1/dashboard`、`GET /api/v1/bars`、`GET /api/v1/chart/prefs`（H/I 均不使用）。`GET /api/v1/account/equity` 在 I 中仍用于账户净值，不能裁。

## 5. 提交记录

两次中文提交，message 如下（哈希以 `git log` 为准）：

1. `设计稿 v7：H 版基于 E 深化到实现级（档案脊边界/六栏密度/轮次形态/记成交状态/复盘两类/档案柜排序，10 屏）`
2. `设计稿 v7：I 版基于 D 深化到实现级（周历跨周/月历下钻三态/三时段空态/标的线程长并发再建仓/补录价差/合计小样本/离线队列冲突，10 屏）`

未执行 `git push` / `git tag` / `gh release`，未改 remote、未改 `main`、未改任何 `.swift`、未联网、未新增依赖、未跑 CI。产物只写 `_out/design/` 与本报告。
