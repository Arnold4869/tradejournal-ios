# 设计稿 v3：界面文案专业化 — 交付报告

- 基准：v2（commit `6b0d363`）
- 范围：仅修改 `_out/design/mockups-A.html`、`mockups-B.html`、`mockups-C.html`、`README.md`
- 未改动：布局、视觉、字号层级、屏幕数量（各 8 屏）、页面结构；未修改任何 `.swift`；未联网、未跑 CI

## 1. 改动统计

按 `git diff --numstat` 的文本行统计（三份 mockup）：

| 方向 | 改动条目（界面文案） | 新增文本行 | 删除文本行 | 说明 |
| --- | --- | --- | --- | --- |
| A 流水 | 18 处 | 19 | 19 | A1/A2/A3 动作入口统一；A4 记成交表单与离线提示；A5 教训标签；A7 离线/刷新；A8 空态 |
| B 盘口 | 10 处 | 10 | 10 | B4 票据/按钮；B5 教训标签；B6 快捷键；B8 空态引导与常见指令 |
| C 今日待办 | 42 处 | 42 | 45 | C1 主界面保留原句字段流化并删装饰；C2/C3 动作；C4 记成交；C5 复盘标签；C6 统计；C7 设置；C8 空态 |
| 合计 | 70 处 | 71 | 74 | C 删除行多 3 行来自合并重复空态文案与删除「冬至」；README 新增 v3 规范 45 行、调整索引 1 行 |

> A 的「放量长阳不追」出现 2 处（A1 流水事件与 A5 教训正文）、其余方向各 1 处，均为老板原文示例，未改动。

## 2. 自检实际输出

在 `_out/design` 下执行任务书 §7 的五组命令，实际输出如下（最后一条 grep 因命中数为 0 返回退出码 1，属预期）：

```text
$ cd _out/design
$ grep -c "看执行单\|去复盘\|翻翻\|记一笔\|落一笔\|写一个计划\|关注一只标的\|等便宜价格" mockups-*.html
mockups-A.html:0
mockups-B.html:0
mockups-C.html:0

$ grep -c "服务器算好\|服务端计算：\|会写进服务器\|会自动写入" mockups-*.html
mockups-A.html:0
mockups-B.html:0
mockups-C.html:0

$ grep -c "还差\|还有 5.9\|没事可做\|冬至\|手感\|我的规则\|发生了什么" mockups-*.html
mockups-A.html:0
mockups-B.html:0
mockups-C.html:0

$ grep -c "周线上升趋势未破" mockups-A.html
1

$ grep -c "放量长阳不追" mockups-A.html mockups-B.html mockups-C.html
mockups-A.html:2
mockups-B.html:1
mockups-C.html:1

$ grep -c "回踩区间内首笔" mockups-A.html
1

$ grep -c 'class="phone"' mockups-*.html
mockups-A.html:8
mockups-B.html:8
mockups-C.html:8

$ grep -c "http\|cdn\|googleapis" mockups-*.html
mockups-A.html:0
mockups-B.html:0
mockups-C.html:0
```

## 3. 关键执行说明

- 严格区分两种文字：程序渲染的按钮/标签/表头/提示条/空态/设置项全部按规范改写；立项原文、复盘正文、备注、观察日志保持原样（包括 A2 的立项原文、A4 备注「回踩区间内首笔，按计划执行」、B4 备注、B5 示例、C3 观察日志、C5 复盘正文与教训）。
- 统一动词：`记成交` / `建计划` / `建关注` / `写复盘`（动作）与 `复盘`（导航标签）；导航标签统一名词，按钮统一动词+对象。
- 空态统一：第一行状态事实、第二行字段流说明、动作沿用统一动词；删除装饰性「冬至」与拟人/承诺语气。
- README 新增「7. v3 修订：文案规范」，写明 §1 两种文字的区分、§3 统一动词表、§4 禁用词表，并同步更新设置屏索引名称。
