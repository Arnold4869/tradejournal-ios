import SwiftUI

// MARK: - 二级：某一类下面的具体条目

struct ThingsCategoryScreen: View {
    let category: ThingsCategory
    @ObservedObject var store: ThingsStore
    @State private var createMode: ThingsCreateSheet.Mode?

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    let items = store.items(for: category)
                    if items.isEmpty {
                        emptyState
                    } else {
                        ForEach(items) { item in
                            NavigationLink(value: item.route) {
                                ThingsDotRow(title: item.title, detail: item.detail)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.top, 8)
            }
        }
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .tint(ThingsTheme.accent)
        .sheet(item: $createMode) { mode in
            ThingsCreateSheet(mode: mode, api: store.api) {
                Task { await store.load() }
            }
        }
        .task {
            if !store.hasLoaded {
                await store.load()
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("还没有\(category.title)")
                .font(ThingsTheme.titleFont())
                .foregroundColor(ThingsTheme.title)

            switch category {
            case .watch:
                Text("把想跟踪的标的放进关注，之后可以持续记观察。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                Button("新建关注") { createMode = .watch }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(ThingsTheme.accent)
            case .plan:
                Text("计划是还没建仓的想法，写清立项理由和止损。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                Button("新建计划") { createMode = .plan }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(ThingsTheme.accent)
            case .position:
                Text("计划建仓后会进入持仓；在计划详情里点「记成交」即可开始。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            case .review:
                Text("计划平仓后进入复盘；在计划详情里点「复盘」写结案。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ThingsMetric.hPad)
        .padding(.top, 28)
    }
}
