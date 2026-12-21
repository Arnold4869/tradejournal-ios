import SwiftUI

// MARK: - Frozen snapshot card
//
// 产品存在的理由：立项时冻结的原文，逐字节只读。任何视图都不得在内部提供
// 编辑入口——编辑只能改当前计划，不能改这份快照。

struct SnapshotCard: View {
    @Environment(\.theme) private var theme
    var plan: Plan

    var body: some View {
        return TJCard(padding: TJSpace.lg, background: theme.snapshot) {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                header
                if let snap = plan.snapshot {
                    frozenBody(snap)
                } else if !plan.planSnapshot.isEmpty {
                    // 旧数据 / 未知形态：原样展示冻结字节。
                    Text(plan.planSnapshot)
                        .font(TJType.serif())
                        .foregroundColor(theme.snapInk)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("这份计划没有快照（旧数据）。")
                        .font(TJType.serif())
                        .foregroundColor(theme.snapInk2)
                }
            }
        }
    }

    private var header: some View {
        return HStack(alignment: .center, spacing: TJSpace.sm) {
            Text("立项时写的")
                .font(TJType.headline())
                .foregroundColor(theme.snapInk)
            Spacer(minLength: TJSpace.xs)
            Text("已冻结")
                .font(TJType.captionMedium())
                .foregroundColor(theme.snapInk2)
                .padding(.horizontal, TJSpace.sm)
                .padding(.vertical, 3)
                .background(Capsule(style: .continuous).fill(theme.snapInk.opacity(0.10)))
        }
    }

    private func frozenBody(_ snap: PlanSnapshot) -> some View {
        return VStack(alignment: .leading, spacing: TJSpace.md) {
            if let snapshotAt = plan.snapshotAt, !snapshotAt.isEmpty {
                Text("锁定于 \(TJFormat.dateTime(snapshotAt))，此后编辑不会改变这份原文")
                    .font(TJType.caption())
                    .foregroundColor(theme.snapInk2)
            }

            VStack(alignment: .leading, spacing: TJSpace.sm) {
                SnapshotField("交易逻辑", snap.thesis)
                SnapshotField("判断错误的条件", snap.invalidation)
                SnapshotField("最坏情况预案", snap.worstCase)
            }

            Rectangle()
                .fill(theme.snapInk.opacity(0.12))
                .frame(height: 0.5)

            VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
                SnapshotRow("策略", snap.strategyName.isEmpty ? "—" : snap.strategyName, mono: false)
                SnapshotRow("方向 / 周期",
                            "\(snap.directionLabel) / \(snap.timeframe.isEmpty ? "—" : snap.timeframe)",
                            mono: false)
                SnapshotRow("买点", snap.planEntry.isEmpty ? "—" : snap.planEntry, mono: false)
                SnapshotRow("止损", TJFormat.price(snap.planStop), mono: true)
                if snap.planTargets.isEmpty {
                    SnapshotRow("止盈", "—", mono: false)
                } else {
                    ForEach(Array(snap.planTargets.enumerated()), id: \.offset) { pair in
                        let target = pair.element
                        SnapshotRow("止盈 \(pair.offset + 1)",
                                    "\(TJFormat.price(target.price)) · \(TJFormat.pct(target.ratio))"
                                    + (target.note.isEmpty ? "" : " · \(target.note)"),
                                    mono: true)
                    }
                }
                SnapshotRow("仓位 / 风险",
                            (snap.planSize.isEmpty ? "—" : snap.planSize)
                            + " / " + (snap.riskPct == nil ? "—" : TJFormat.pct(snap.riskPct)),
                            mono: false)
                SnapshotRow("信心", snap.psychScore == nil ? "—" : "\(snap.psychScore ?? 0) / 5", mono: true)
                SnapshotRow("情绪", snap.mood.isEmpty ? "—" : snap.mood.joined(separator: "、"), mono: false)
            }

            if !snap.psychAnswers.isEmpty || !snap.checklistAnswers.isEmpty {
                Rectangle()
                    .fill(theme.snapInk.opacity(0.12))
                    .frame(height: 0.5)
                SnapshotChecks(snap: snap)
            }
        }
    }
}

private struct SnapshotField: View {
    @Environment(\.theme) private var theme
    var label: String
    var text: String

    init(_ label: String, _ text: String) {
        self.label = label
        self.text = text
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.xxs + 1) {
            Text(label)
                .font(TJType.captionMedium())
                .foregroundColor(theme.snapInk2)
            Text(text.isEmpty ? "未填写" : text)
                .font(TJType.serif())
                .foregroundColor(text.isEmpty ? theme.snapInk2 : theme.snapInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SnapshotRow: View {
    @Environment(\.theme) private var theme
    var key: String
    var value: String
    var mono: Bool

    init(_ key: String, _ value: String, mono: Bool) {
        self.key = key
        self.value = value
        self.mono = mono
    }

    var body: some View {
        return HStack(alignment: .firstTextBaseline, spacing: TJSpace.md) {
            Text(key)
                .font(TJType.caption())
                .foregroundColor(theme.snapInk2)
            Spacer(minLength: TJSpace.sm)
            if mono {
                Text(value)
                    .font(TJType.number(12, weight: .regular))
                    .foregroundColor(theme.snapInk)
                    .multilineTextAlignment(.trailing)
            } else {
                Text(value)
                    .font(TJType.serifSmall())
                    .foregroundColor(theme.snapInk)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}

private struct SnapshotChecks: View {
    @Environment(\.theme) private var theme
    var snap: PlanSnapshot

    private var answerKeys: [String] {
        return snap.psychAnswers.keys.sorted()
    }

    private var checklistKeys: [String] {
        return snap.checklistAnswers.keys.sorted()
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.sm) {
            if !answerKeys.isEmpty {
                Text("当时心理自检")
                    .font(TJType.captionMedium())
                    .foregroundColor(theme.snapInk2)
                ForEach(answerKeys, id: \.self) { key in
                    let answer = snap.psychAnswers[key] ?? PsychAnswer(checked: false, note: "")
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(answer.checked ? "✓" : "✗")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(answer.checked ? theme.down : theme.up)
                        Text(key)
                            .font(TJType.number(12, weight: .regular))
                            .foregroundColor(theme.snapInk)
                        if !answer.note.isEmpty {
                            Text("— \(answer.note)")
                                .font(TJType.serifSmall())
                                .foregroundColor(theme.snapInk2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            if !checklistKeys.isEmpty {
                Text("当时入场条件")
                    .font(TJType.captionMedium())
                    .foregroundColor(theme.snapInk2)
                ForEach(checklistKeys, id: \.self) { key in
                    let checked = snap.checklistAnswers[key] ?? false
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(checked ? "✓" : "✗")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(checked ? theme.down : theme.up)
                        Text(key)
                            .font(TJType.number(12, weight: .regular))
                            .foregroundColor(theme.snapInk2)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}

// MARK: - Diff

struct DiffRow: View {
    @Environment(\.theme) private var theme
    var label: String
    var old: String
    var new: String

    private var changed: Bool {
        return old != new
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.xs) {
            HStack(spacing: 6) {
                Text(label)
                    .font(TJType.captionMedium())
                    .foregroundColor(theme.ink3)
                if changed {
                    Text("已改")
                        .font(TJType.micro())
                        .foregroundColor(theme.accent)
                        .padding(.horizontal, TJSpace.xs)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(theme.accent.opacity(0.12)))
                }
            }
            if changed {
                Text(old.isEmpty ? "（空）" : old)
                    .font(TJType.serifSmall())
                    .foregroundColor(theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(new.isEmpty ? "（空）" : new)
                    .font(TJType.serifSmall())
                    .foregroundColor(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(new.isEmpty ? "（空）" : new)
                    .font(TJType.serifSmall())
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SnapshotDiffCard: View {
    @Environment(\.theme) private var theme
    var plan: Plan

    private var rows: [DiffRow] {
        var list: [DiffRow] = []
        guard let snap = plan.snapshot else { return list }
        list.append(DiffRow(label: "交易逻辑", old: snap.thesis, new: plan.thesis))
        list.append(DiffRow(label: "判断错误的条件", old: snap.invalidation, new: plan.invalidation))
        list.append(DiffRow(label: "最坏情况预案", old: snap.worstCase, new: plan.worstCase))
        list.append(DiffRow(label: "买点", old: snap.planEntry, new: plan.planEntry))
        list.append(DiffRow(label: "止损", old: TJFormat.price(snap.planStop), new: TJFormat.price(plan.planStop)))
        list.append(DiffRow(label: "止盈", old: targetText(snap.planTargets), new: targetText(plan.planTargets)))
        list.append(DiffRow(label: "仓位", old: snap.planSize, new: plan.planSize))
        list.append(DiffRow(label: "风险", old: snap.riskPct == nil ? "—" : TJFormat.pct(snap.riskPct),
                            new: plan.riskPct == nil ? "—" : TJFormat.pct(plan.riskPct)))
        list.append(DiffRow(label: "信心", old: snap.psychScore == nil ? "—" : "\(snap.psychScore ?? 0) / 5",
                            new: plan.psychScore == nil ? "—" : "\(plan.psychScore ?? 0) / 5"))
        list.append(DiffRow(label: "情绪", old: snap.mood.joined(separator: "、"), new: plan.mood.joined(separator: "、")))
        return list
    }

    private var changedCount: Int {
        return rows.filter { $0.old != $0.new }.count
    }

    private func targetText(_ targets: [PlanTarget]) -> String {
        if targets.isEmpty { return "—" }
        return targets.map { "\(TJFormat.price($0.price))×\(TJFormat.pct($0.ratio))" }
            .joined(separator: " / ")
    }

    var body: some View {
        return TJCard {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                TJCardTitle("原文 vs 现在", trailing: changedCount == 0 ? "完全一致" : "\(changedCount) 处改动")
                if plan.snapshot == nil {
                    Text("这份计划没有快照（旧数据），无法对比。")
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink3)
                } else if changedCount == 0 {
                    Text("从立项到现在，这份计划一个字都没改。")
                        .font(TJType.serif())
                        .foregroundColor(theme.ink2)
                } else {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { pair in
                            let row = pair.element
                            if row.old != row.new {
                                DiffRow(label: row.label, old: row.old, new: row.new)
                            }
                        }
                    }
                }
            }
        }
    }
}
