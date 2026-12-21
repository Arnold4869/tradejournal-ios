import SwiftUI

/// 复盘表单：结果、偏差标签、三段记录、是否按计划。
/// 故意没有手填 R：系统 R 来自实际成交（`pnl.r_multiple`）。
struct ReviewEditView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var plan: Plan

    @State private var result: ReviewResult = .open
    @State private var tags: [String] = []
    @State private var executionNote = ""
    @State private var psychNote = ""
    @State private var lesson = ""
    @State private var followedPlan: Bool?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var didSeed = false

    var body: some View {
        NavigationView {
            TJPage {
                TJBand("这笔交易", subtitle: "系统口径，由成交计算")
                TJSpan(padding: TJSpace.page, bottomRule: true) {
                    VStack(alignment: .leading, spacing: TJSpace.sm) {
                        HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
                            Text(plan.symbol)
                                .font(TJType.number(17, weight: .semibold))
                                .foregroundColor(theme.ink)
                            Text(plan.name)
                                .font(TJType.subhead())
                                .foregroundColor(theme.ink2)
                            Spacer(minLength: 0)
                            TJStatusBadge(status: plan.status)
                        }
                        if plan.pnl.hasR {
                            TJKVRow("系统 R（按成交计算）",
                                    TJFormat.r(plan.pnl.rMultiple),
                                    mono: true,
                                    color: theme.pnlColor(plan.pnl.rMultiple))
                        } else {
                            TJKVRow("系统 R", "—（无止损或无成交）", mono: false, color: theme.ink3)
                        }
                        if plan.pnl.hasTrades {
                            TJKVRow("总盈亏",
                                    TJFormat.signedMoney(plan.pnl.totalPnl),
                                    mono: true,
                                    color: theme.pnlColor(plan.pnl.totalPnl))
                        }
                    }
                }

                TJBand("结果")
                TJSpan(padding: TJSpace.page, bottomRule: true) {

                        VStack(alignment: .leading, spacing: TJSpace.sm) {
                            TJSegmented(items: ReviewResult.allCases,
                                        label: { $0.label },
                                        selection: $result)
                            Text("「未结束」表示这笔交易还没走完，不会计入胜率。")
                                .font(TJType.caption())
                                .foregroundColor(theme.ink3)
                        }
                    
                }

                TJBand("偏差标签", subtitle: "多选，用于统计")
                TJSpan(padding: TJSpace.page, bottomRule: true) {

                        TJChipPicker(tags: DeviationVocabulary.all, selection: tags, onToggle: { tag in
                            Haptics.select()
                            if let index = tags.firstIndex(of: tag) {
                                tags.remove(at: index)
                            } else {
                                tags.append(tag)
                            }
                        })
                    
                }

                TJBand("写下三件事")
                TJSpan(padding: TJSpace.page, bottomRule: true) {

                        VStack(alignment: .leading, spacing: TJSpace.md) {
                            TJField("执行说明", placeholder: "实际怎么进的、怎么出的", text: $executionNote, multiline: true)
                            TJField("心理说明", placeholder: "当时在想什么，情绪有没有影响操作", text: $psychNote, multiline: true)
                            TJField("教训", placeholder: "下次遇到同样情况怎么做", text: $lesson, multiline: true)
                        }
                    
                }

                TJBand("是否按计划")
                TJSpan(padding: TJSpace.page, bottomRule: true) {

                        HStack(spacing: TJSpace.sm) {
                            followButton("按计划", value: true)
                            followButton("没按计划", value: false)
                            followButton("未记录", value: nil)
                        }
                    
                }

                if let errorMessage = errorMessage {
                    TJNotice(errorMessage, isError: true)
                }

                VStack(alignment: .leading, spacing: TJSpace.sm) {
                    Button(action: save) {
                        HStack(spacing: TJSpace.sm) {
                            if isSaving {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: theme.card))
                            }
                            Text(isSaving ? "保存中…" : "保存复盘")
                        }
                    }
                    .buttonStyle(TJPrimaryButtonStyle())
                    .disabled(isSaving)

                    Button(action: {
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        Text("取消")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                }
                .padding(.horizontal, TJSpace.page)
                .padding(.top, TJSpace.sm)
            }
            .navigationBarTitle("复盘", displayMode: .inline)
            .navigationBarItems(trailing: Button("取消") {
                presentationMode.wrappedValue.dismiss()
            })
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            if !didSeed {
                seed()
                didSeed = true
            }
        }
    }

    private func followButton(_ title: String, value: Bool?) -> some View {
        let selected = followedPlan == value
        return Button(action: {
            Haptics.select()
            followedPlan = value
        }) {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? theme.card : theme.ink2)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: TJRadius.control, style: .continuous)
                        .fill(selected ? theme.accent : theme.ground)
                )
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func seed() {
        guard let review = plan.review else {
            result = .open
            return
        }
        result = ReviewResult(rawValue: review.result) ?? .open
        tags = review.deviationTags
        executionNote = review.executionNote
        psychNote = review.psychNote
        lesson = review.lesson
        followedPlan = review.followedPlan
    }

    private func save() {
        guard !isSaving else { return }
        errorMessage = nil
        let body = ReviewBody(result: result.rawValue,
                              deviationTags: tags,
                              executionNote: executionNote,
                              psychNote: psychNote,
                              lesson: lesson,
                              followedPlan: followedPlan)
        isSaving = true
        Haptics.commit()
        Task {
            do {
                _ = try await session.api.saveReview(planID: plan.id, body: body)
                await MainActor.run {
                    isSaving = false
                    Haptics.success()
                    presentationMode.wrappedValue.dismiss()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isSaving = false
                    errorMessage = message
                    Haptics.error()
                }
            }
        }
    }
}
