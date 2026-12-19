import SwiftUI

/// Review entry: result, deviation tags, three notes, followed-the-plan.
///
/// Deliberately absent: an R-multiple field. The system R comes from the fills
/// (`pnl.r_multiple`) and the hand-typed review R is never shown or sent.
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
            PageScroll {
                TJSectionGroup {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(plan.symbol)
                                    .font(.system(size: 18, weight: .semibold, design: .monospaced))
                                    .foregroundColor(theme.ink)
                                Text(plan.name)
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.ink2)
                                Spacer(minLength: 0)
                                StatusPill(status: plan.status)
                            }
                            if plan.pnl.hasR {
                                KeyValueRow("系统 R（按成交计算）",
                                            TJFormat.r(plan.pnl.rMultiple),
                                            mono: true,
                                            color: theme.pnlColor(plan.pnl.rMultiple))
                            } else {
                                KeyValueRow("系统 R", "—（无止损或无成交）", mono: false, color: theme.ink3)
                            }
                            if plan.pnl.hasTrades {
                                KeyValueRow("总盈亏",
                                            TJFormat.signedMoney(plan.pnl.totalPnl),
                                            mono: true,
                                            color: theme.pnlColor(plan.pnl.totalPnl))
                            }
                        }
                    }
                }

                TJSection(SectionHeader(1, "结果")) {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Picker("结果", selection: $result) {
                                ForEach(ReviewResult.allCases) { item in
                                    Text(item.label).tag(item)
                                }
                            }
                            .pickerStyle(SegmentedPickerStyle())
                            .onChange(of: result) { _ in Haptics.select() }
                            Text("「未结束」表示这笔交易还没走完，不会计入胜率。")
                                .font(.system(size: 11))
                                .foregroundColor(theme.ink3)
                        }
                    }
                }

                TJSection(SectionHeader(2, "偏差标签", subtitle: "多选，用于统计")) {
                    FloatingCard {
                        TagPicker(tags: DeviationVocabulary.all, selection: tags, onToggle: { tag in
                            Haptics.select()
                            if let index = tags.firstIndex(of: tag) {
                                tags.remove(at: index)
                            } else {
                                tags.append(tag)
                            }
                        })
                    }
                }

                TJSection(SectionHeader(3, "写下三件事")) {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 14) {
                            FormField("执行说明", placeholder: "实际怎么进的、怎么出的", text: $executionNote, multiline: true)
                            FormField("心理说明", placeholder: "当时在想什么，情绪有没有影响操作", text: $psychNote, multiline: true)
                            FormField("教训", placeholder: "下次遇到同样情况怎么做", text: $lesson, multiline: true)
                        }
                    }
                }

                TJSection(SectionHeader(4, "是否按计划")) {
                    FloatingCard {
                        HStack(spacing: 8) {
                            followButton("按计划", value: true)
                            followButton("没按计划", value: false)
                            followButton("未记录", value: nil)
                        }
                    }
                }

                if let errorMessage = errorMessage {
                    TJSectionGroup {
                        InlineNotice(errorMessage, isError: true)
                            .padding(.horizontal, 4)
                    }
                }

                TJSectionGroup {
                    Button(action: save) {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: theme.card))
                            }
                            Text(isSaving ? "保存中…" : "保存复盘")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isSaving)

                    Button(action: {
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        Text("取消")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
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
            followedPlan = value
        }) {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? theme.card : theme.ink2)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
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
