import SwiftUI

// MARK: - 档案脊（H2）
//
// 四态：
//   A 翻到头：左箭头 opacity 0.25 + disabled
//   B 翻到尾：右箭头 opacity 0.25 + disabled
//   C 只剩一份：两个箭头都不渲染，单编号居中
//   D 50+：退化为「检索框 + 分页」，检索 250ms 防抖，每页 10 份

struct DossierRidge: View {
    /// 当前档案序号，从 1 起。
    let current: Int
    let total: Int
    var onMove: (Int) -> Void

    @Binding var search: String
    var onSearch: (String) -> Void

    let page: Int
    let pageCount: Int
    var onPage: (Int) -> Void

    @State private var debounceTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            if total == 0 {
                EmptyView()
            } else if total == 1 {
                singleOnly
            } else {
                spine
            }

            if total >= 50 {
                searchRow
                pagerRow
            }
        }
        .onDisappear {
            debounceTask?.cancel()
        }
    }

    // MARK: 只剩一份

    private var singleOnly: some View {
        HStack {
            Spacer()
            numberText(1, isCurrent: true)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 7)
    }

    // MARK: 常规档案脊

    private var spine: some View {
        HStack(spacing: 0) {
            Text("档案脊")
                .font(DossierTheme.label())
                .foregroundColor(DossierTheme.faint)
                .padding(.trailing, 10)

            arrow(left: true)

            HStack(spacing: 11) {
                ForEach(windowIDs, id: \.self) { n in
                    numberText(n, isCurrent: n == current)
                }
            }
            .padding(.bottom, 7)

            arrow(left: false)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    /// 以当前编号为中心取 5 个；到头/到尾时窗口停止外推，不显示负向或超界编号。
    private var windowIDs: [Int] {
        if total <= 5 {
            return Array(1...total)
        }
        var start = current - 2
        if start < 1 { start = 1 }
        if start > total - 4 { start = total - 4 }
        return (start...(start + 4)).map { $0 }
    }

    private func arrow(left: Bool) -> some View {
        let atLimit = left ? current <= 1 : current >= total
        return Button {
            onMove(left ? current - 1 : current + 1)
        } label: {
            Text(left ? "‹" : "›")
                .font(.system(size: 18))
                .foregroundColor(DossierTheme.ink2)
                .frame(width: 28, alignment: .center)
        }
        .buttonStyle(.plain)
        .disabled(atLimit)
        .opacity(atLimit ? 0.25 : 1)
    }

    private func numberText(_ n: Int, isCurrent: Bool) -> some View {
        Text(DossierPager.two(n))
            .font(DossierTheme.number(isCurrent ? 12 : 10))
            .fontWeight(isCurrent ? .bold : .regular)
            .foregroundColor(isCurrent ? DossierTheme.ink : DossierTheme.faint)
            .padding(.bottom, 2)
            .overlay(alignment: .bottom) {
                if isCurrent {
                    DossierTheme.accent.frame(height: 2)
                }
            }
    }

    // MARK: 50+ 检索与分页

    private var searchRow: some View {
        HStack(spacing: 8) {
            Text("检索")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink2)
            TextField("代码 / 名称", text: $search)
                .font(DossierTheme.number(10))
                .foregroundColor(DossierTheme.ink)
                .onChange(of: search.wrappedValue) { newValue in
                    debounceTask?.cancel()
                    debounceTask = Task {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        guard !Task.isCancelled else { return }
                        onSearch(newValue)
                    }
                }
        }
        .padding(.horizontal, 20)
        .padding(.top, 7)
    }

    private var pagerRow: some View {
        HStack {
            Text("检索优先 · 第 \(page) / \(pageCount) 页 · 每页 10 份")
                .font(DossierTheme.number(9))
                .foregroundColor(DossierTheme.faint)
            Spacer(minLength: 6)
            Button("‹") { onPage(max(1, page - 1)) }
                .disabled(page <= 1)
            Button("下一页 ›") { onPage(min(pageCount, page + 1)) }
                .disabled(page >= pageCount)
        }
        .font(DossierTheme.number(10))
        .foregroundColor(DossierTheme.accent)
        .padding(.horizontal, 20)
        .padding(.top, 5)
    }
}
