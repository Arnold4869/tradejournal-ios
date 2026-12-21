# 设计稿 v2 交付报告

仓库：`/volume1/docker/dev/repos/tradejournal-ios`，分支 `rebuild`。  
修订基准：v1 commit `275fe7d`（`_out/design/`）。  
变更范围：仅 `_out/design/mockups-A.html`、`mockups-B.html`、`mockups-C.html`、`README.md`；未修改任何 `.swift`，未改 `main`、未 push/tag/release、未联网。

## 1. 完成内容

### §2 删多余容器
- A：`.targets` 外框改为上下分隔线；设置页离线提示去掉底色块；A5「成交回放」标题删除；A2 观察日志标题降级为小标签；A2/A3 标的头部的方框徽标移除。
- B：设置页网络提示框、空态 `START HERE` 框去掉四边框，改为终端分隔线/竖线带；数据网格与分栏表格保留。
- C：离线提示去掉底色块；T+0 胶囊边框移除；结果/遵守计划/偏差选择框与核对清单整块删除。

### §3 删提问
- 「是否遵守计划」全删：A1 元信息、A5 整节、A6 整块；B5 整节、B6 整表；C4「这笔偏离计划了吗？」、C5「你按计划做了吗？」、C6 遵守/偏离句子、图例项与统计块。
- 偏差标签选择区：A5、B5、C5 删除；B3 说明中的「偏差标签」字样删除。
- 核对清单/二次确认：C3「执行前，确认三件事」整块删除；A2/A3/B3/B5 中「清单 5/5」清掉；B7 `[ CONFIRM ]` 改为 `[ 退出 ]`。
- 改陈述式：C2「到区间后决定是否买」改为「已到区间 …」；C3「继续观察 · 不买」改为「继续观察」；C4「刚做成了一笔？」改为「记一笔成交」。
- 表单只留心理/情绪与复盘叙述：B5 增加情绪点选；C5 收敛为「1 情绪与过程 → 2 教训」，结果由顶部数据直接展示，并增加情绪点选。
- 统计页替代维度：A6/B6/C6 增加「按情绪」；A6 另将偏差频率替换为「持有天数分布」；C6 月历热力图改为按盈利日/亏损日着色。

### §4 T+0 只做标记
- 全站统一 `T+0` / `T+1` 纯字符标记，紧跟标的名，字号更小、次要色、无背景、无边框、无 tooltip。
- 已删除 A2「不支持当日卖出」、A3「不支持 T+0 · 当日买入不可卖」、A4 T+1 解释行、A7 `T+0 判定` 设置行、B3「不支持 T+0」、B4 `T+1：…` 检查行、B7 `show_daytrade` 设置行、C7 `T+0 判定` 设置行。
- C2/C3/C4 原本夹在说明句里的 `T+0` / `T+1` 已移到标的名后。

### §5 其他顺手清理
- 列表去掉「关注度 ★★★」星级与重复的「系统 R」。
- C8 空态改为事实陈述「今日无待办」，删除「不操作，也是一种执行」；A8 改为事实描述。
- README 新增 `## 6. v2 修订：删了什么`，并同步修正旧的 T+0 / 统计描述。

## 2. 自检命令与实际输出

执行目录：`_out/design`

### 1. 遵守计划必须清零

命令（原始任务书写法，分文件执行）：

```bash
grep -c "遵守计划\|是否遵守\|FOLLOWED PLAN\|遵守 vs 偏离" mockups-*.html
```

实际输出：

```
mockups-A.html:0
mockups-B.html:0
mockups-C.html:0
```

### 2. T+0 解释性文案必须清零

```bash
grep -c "不支持 T+0\|服务端判定\|服务端自动判断\|当日买入不可卖" mockups-*.html
```

实际输出：

```
mockups-A.html:0
mockups-B.html:0
mockups-C.html:0
```

### 3. 询问类必须清零

```bash
grep -c "确认三件事\|是否买\|是否卖\|请确认" mockups-*.html
```

实际输出：

```
mockups-A.html:0
mockups-B.html:0
mockups-C.html:0
```

### 4. 无外部依赖

```bash
grep -c "http\|cdn\|googleapis" mockups-*.html
```

实际输出：

```
mockups-A.html:0
mockups-B.html:0
mockups-C.html:0
```

### 5. 三个文件仍各 8 屏

```bash
grep -c 'class="phone"' mockups-*.html
```

实际输出：

```
mockups-A.html:8
mockups-B.html:8
mockups-C.html:8
```

## 3. 未做的部分 / 说明

- 当前环境没有可用的无头浏览器（未安装 chromium/firefox/playwright 等），因此未在本地生成 PNG 截图；交付物为可直接打开的三个 HTML 设计稿。
- 未触碰任何 `.swift` 文件；未执行 CI。
