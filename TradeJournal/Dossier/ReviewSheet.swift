import SwiftUI

// MARK: - 复盘（H7）
//
// 两类入口必须分清：
//   A 轮次内复盘 —— 这笔怎么走的，只记过程，不生成 R，可追加多条
//   B 轮次结案 —— 这轮学到了什么，平仓完成后一次性，生成 R

struct ReviewSheet: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.presentationMode) private var presentationMode

    let api: APIClient
    let symbol: String
    let name: String
    let dayTrade: Bool
    let roundSeq: Int
    let planID: Int?

    enum ReviewType: String, CaseIterable, Identifiable {
        case inRound, closeOut

        var id: String { return rawValue }

        var label: String {
            switch self {
            case .inRound: return "轮次内复盘"
            case .closeOut: return "轮次结案"
            }
        }

        var caption: String {
            switch self {
            case .inRound: return "这笔怎么走的"
            case .closeOut: return "这轮学到了什么"
            }
        }
    }

    @State private var type: ReviewType = .inRound
    @State private var lesson = ""
    @State private var executionNote = ""
    @State private var psychNote = ""
    @State private var emotion = "平静"
    @State private var saving = false
    @State private var errorItem: DossierAlert?

    private let emotions = ["平静", "犹豫", "追涨", "焦虑"]

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                header
                entrySwitch
                ScrollView {
                    content
                }
                DossierPrimaryButton(
                    title: type == .inRound ? "追加复盘" : "完成复盘",
                    disabled: saving
                ) {
                    save()
                }
                .padding(.bottom, 20)
            }
            .background(DossierTheme.paper)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                        .foregroundColor(DossierTheme.accent)
                }
            }
            .alert(item: $errorItem) { item in
                Alert(title: Text("复盘"), message: Text(item.id))
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("REVIEW · \(symbol)")
                .font(DossierTheme.kicker())
                .foregroundColor(DossierTheme.faint)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("复盘")
                    .font(DossierTheme.title())
                    .foregroundColor(DossierTheme.ink)
                HStack(spacing: 5) {
                    Text(name)
                        .font(.system(size: 15, design: .serif))
                        .foregroundColor(DossierTheme.ink)
                    DossierMarketBadge(dayTrade: dayTrade)
                }
            }
            .padding(.top, 5)
            Text("轮次内复盘：这笔怎么走的 / 轮次结案：这轮学到了什么")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink2)
                .padding(.top, 7)
                .padding(.bottom, 11)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .overlay(alignment: .bottom) {
            DossierTheme.ink.frame(height: 1.5)
        }
    }

    /// 两个入口并列，选中态明显，不会混淆。
    private var entrySwitch: some View {
        HStack(spacing: 10) {
            ForEach(ReviewType.allCases) { option in
                Button {
                    type = option
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(option.label)
                            .font(DossierTheme.body())
                            .foregroundColor(type == option ? DossierTheme.accent : DossierTheme.faint)
                        Text(option.caption)
                            .font(DossierTheme.bodySmall())
                            .foregroundColor(DossierTheme.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) {
                        if type == option {
                            DossierTheme.accent.frame(height: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch type {
        case .inRound:
            inRoundContent
        case .closeOut:
            closeOutContent
        }
    }

    // MARK: A 轮次内复盘

    private var inRoundContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            DossierSectionTitle(
                title: "轮次内复盘",
                note: "轮次 \(DossierPager.two(roundSeq)) 进行中 · 可追加多条"
            )

            VStack(spacing: 0) {
                processNote(date: "12-21 11:05", price: 1512.80,
                            text: "触及区间上沿后量能不足，未加仓；止损未动。")
                processNote(date: "12-20 14:32", price: 1504.20,
                            text: "周线趋势未破，回踩区间内首笔未触发。")
            }
            .padding(.horizontal, 20)

            Text("持仓期间只记过程，不生成 R，不写入栏目 05；结案前可多次追加。")
                .font(DossierTheme.number(9))
                .foregroundColor(DossierTheme.faint)
                .padding(.horizontal, 20)
                .padding(.top, 5)

            DossierSectionTitle(title: "本次追加", note: "过程记录")
            inputBlock
        }
    }

    private func processNote(date: String, price: Double, text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(date) · 现价 \(TJFormat.price(price))")
                .font(DossierTheme.number(9))
                .foregroundColor(DossierTheme.faint)
            Text(text)
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink)
        }
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1)
        }
    }

    // MARK: B 轮次结案

    private var closeOutContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            DossierSectionTitle(title: "轮次结案", note: "平仓完成后一次性")

            VStack(alignment: .leading, spacing: 4) {
                Text("建仓 12-19 09:42 · 200 股 @ 1489.00")
                Text("平仓 12-21 14:06 · 200 股 @ 1509.90")
                Text("结果 +4,180 · +1.05R · 持有 3 日 · 风险额 4,000")
            }
            .font(DossierTheme.bodySmall())
            .foregroundColor(DossierTheme.ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)

            DossierSectionTitle(title: "栏目 01 立项原文", note: "结案时并列显示")
            Text("回踩 1480–1495 分批接，跌破 1452 无条件走。")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)

            DossierSectionTitle(title: "栏目 06 教训", note: "结案正文")
            inputBlock

            DossierSectionTitle(title: "当时情绪", note: "单词")
            HStack(spacing: 14) {
                ForEach(emotions, id: \.self) { item in
                    Button(item) { emotion = item }
                        .font(DossierTheme.bodySmall())
                        .foregroundColor(emotion == item ? DossierTheme.accent : DossierTheme.faint)
                }
            }
            .padding(.horizontal, 20)

            DossierSectionTitle(title: "归档结果", note: "结案后生成轮次 04")
            Text("栏目 05、06 写入本轮 · 档案累计更新为 4 轮 · 平均 +0.79R")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
    }

    private var inputBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            reviewField("执行记录", text: $executionNote)
            reviewField("心理记录", text: $psychNote)
            reviewField("复盘教训", text: $lesson)
        }
        .padding(.horizontal, 20)
    }

    private func reviewField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(DossierTheme.label())
                .foregroundColor(DossierTheme.faint)
            TextEditor(text: text)
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink)
                .frame(minHeight: 56)
                .overlay(Rectangle().stroke(DossierTheme.line, lineWidth: 1))
        }
    }

    // MARK: 保存

    private func save() {
        guard let planID = planID, planID > 0 else {
            errorItem = .message("当前轮次未就绪，复盘未保存")
            return
        }
        saving = true
        let body = ReviewBody(
            result: type == .closeOut ? "win" : "open",
            deviationTags: [],
            executionNote: executionNote,
            psychNote: psychNote.isEmpty ? emotion : psychNote,
            lesson: lesson,
            followedPlan: nil
        )
        Task {
            do {
                _ = try await api.saveReview(planID: planID, body: body)
                await MainActor.run {
                    saving = false
                    presentationMode.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run {
                    saving = false
                    errorItem = .message("保存失败 · 已保留本地草稿，可重试")
                }
            }
        }
    }
}
