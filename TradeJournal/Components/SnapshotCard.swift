import SwiftUI

// MARK: - Snapshot card
//
// The product's core screen element: the plan exactly as it was written at
// creation time. It uses the `snapshot` background (visibly different from a
// white card), serif body text for the "ledger" feel, and a frozen badge.
// It is read-only: there is no edit affordance anywhere inside it.

struct SnapshotCard: View {
    @Environment(\.theme) private var theme

    var plan: Plan

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let snap = plan.snapshot {
                frozenBody(snap)
            } else if !plan.planSnapshot.isEmpty {
                // Legacy / unknown shape: show the frozen bytes verbatim.
                Text(plan.planSnapshot)
                    .font(.system(size: 13, design: .serif))
                    .foregroundColor(theme.snapInk)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("这份计划没有快照（旧数据）。")
                    .font(.system(size: 13, design: .serif))
                    .foregroundColor(theme.snapInk2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(TJLayout.cardPadding)
        // Same geometry and shadow as FloatingCard, but filled with the
        // dedicated snapshot colour so it never reads as a normal white card.
        // Still no stroke.
        .background(
            RoundedRectangle(cornerRadius: TJLayout.cardRadius, style: .continuous)
                .fill(theme.snapshot)
        )
        .shadow(color: Color(.sRGB, red: 22.0 / 255.0, green: 25.0 / 255.0, blue: 34.0 / 255.0,
                             opacity: 0.055), radius: 5, x: 0, y: 2)
        .shadow(color: Color(.sRGB, red: 22.0 / 255.0, green: 25.0 / 255.0, blue: 34.0 / 255.0,
                             opacity: 0.035), radius: 1, x: 0, y: 1)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("立项时写的")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(theme.snapInk)
            Spacer(minLength: 4)
            Text("已冻结")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(theme.snapInk2)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(theme.snapInk.opacity(0.10))
                )
        }
    }

    private func frozenBody(_ snap: PlanSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let snapshotAt = plan.snapshotAt, !snapshotAt.isEmpty {
                Text("锁定于 \(TJFormat.dateTime(snapshotAt))，此后编辑不会改变这份原文")
                    .font(.system(size: 11))
                    .foregroundColor(theme.snapInk2)
            }

            VStack(alignment: .leading, spacing: 8) {
                SnapshotField("交易逻辑", snap.thesis)
                SnapshotField("判断错误的条件", snap.invalidation)
                SnapshotField("最坏情况预案", snap.worstCase)
            }

            Hairline()
                .background(theme.snapInk.opacity(0.12))

            VStack(alignment: .leading, spacing: 6) {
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
                Hairline()
                    .background(theme.snapInk.opacity(0.12))
                SnapshotChecks(snap: snap)
            }
        }
    }
}

/// One labelled paragraph of frozen text, in serif.
private struct SnapshotField: View {
    @Environment(\.theme) private var theme

    var label: String
    var text: String

    init(_ label: String, _ text: String) {
        self.label = label
        self.text = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(theme.snapInk2)
            Text(text.isEmpty ? "未填写" : text)
                .font(.system(size: 13, design: .serif))
                .foregroundColor(text.isEmpty ? theme.snapInk2.opacity(0.7) : theme.snapInk)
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
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(key)
                .font(.system(size: 11))
                .foregroundColor(theme.snapInk2)
            Spacer(minLength: 8)
            if mono {
                Text(value)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(theme.snapInk)
                    .multilineTextAlignment(.trailing)
            } else {
                Text(value)
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(theme.snapInk)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}

/// Frozen self-check answers. Keys are shown verbatim because the snapshot
/// stores only keys (the template labels can change over time).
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
        VStack(alignment: .leading, spacing: 8) {
            if !answerKeys.isEmpty {
                Text("当时心理自检")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.snapInk2)
                ForEach(answerKeys, id: \.self) { key in
                    let answer = snap.psychAnswers[key] ?? PsychAnswer(checked: false, note: "")
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(answer.checked ? "✓" : "✗")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(answer.checked ? theme.down : theme.up)
                        Text(key)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(theme.snapInk)
                        if !answer.note.isEmpty {
                            Text("— \(answer.note)")
                                .font(.system(size: 12, design: .serif))
                                .foregroundColor(theme.snapInk2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            if !checklistKeys.isEmpty {
                Text("当时入场条件")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.snapInk2)
                ForEach(checklistKeys, id: \.self) { key in
                    let checked = snap.checklistAnswers[key] ?? false
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(checked ? "✓" : "✗")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(checked ? theme.down : theme.up)
                        Text(key)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(theme.snapInk2)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}

// MARK: - Diff

/// One "then vs now" row for the comparison card.
struct DiffRow: View {
    @Environment(\.theme) private var theme

    var label: String
    var old: String
    var new: String

    private var changed: Bool {
        return old != new
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.ink3)
                if changed {
                    Text("已改")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(theme.accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(theme.accent.opacity(0.12)))
                }
            }
            if changed {
                Text(old.isEmpty ? "（空）" : old)
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(theme.ink3)
                    .strikethrough(false)
                    .fixedSize(horizontal: false, vertical: true)
                Text(new.isEmpty ? "（空）" : new)
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(new.isEmpty ? "（空）" : new)
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Compares the frozen original with the current plan. Read-only; purely a
/// hindsight aid so the user can see what they moved and why.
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
        FloatingCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle("原文 vs 现在", trailing: changedCount == 0 ? "完全一致" : "\(changedCount) 处改动")
                if plan.snapshot == nil {
                    Text("这份计划没有快照（旧数据），无法对比。")
                        .font(.system(size: 12))
                        .foregroundColor(theme.ink3)
                } else if changedCount == 0 {
                    Text("从立项到现在，这份计划一个字都没改。")
                        .font(.system(size: 12, design: .serif))
                        .foregroundColor(theme.ink2)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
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
