import SwiftUI

/// 手写按钮条分段控件（1.21.0 抽公共组件）。
///
/// 背景：同一个 App 的两个主导航列表页，切换方式长得不一样——
/// `PlanListView` 用系统 `SegmentedPickerStyle`（胶囊被压得很窄），
/// `WatchListView` 用手写按钮条（更宽、文字更长、不挤）。1.21.0 统一为
/// 手写按钮条这一套，两处共用本组件，选中态样式与原
/// `WatchListView.segmentButton` 完全一致（accent 实心底），不新造视觉。
///
/// `PlanSegment` / `WatchTab` 保持现有枚举不动；`statuses` 映射是
/// 正确性代码，不在本组件的职责范围内。
struct SegmentedBar<T: Hashable>: View {
    @Environment(\.theme) private var theme

    var items: [T]
    var label: (T) -> String
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                segmentButton(item)
            }
        }
    }

    private func segmentButton(_ item: T) -> some View {
        let selected = selection == item
        return Button(action: {
            if !selected { Haptics.select() }
            selection = item
        }) {
            Text(label(item))
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? theme.card : theme.ink2)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(selected ? theme.accent : Color.clear)
                )
        }
        .buttonStyle(PlainButtonStyle())
    }
}
