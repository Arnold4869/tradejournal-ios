import SwiftUI

// MARK: - 编辑主页（3.6.0 第 7.2 / 7.3 / 7.4 / 7.5 条）
//
// 老板 17:16 追加：「然后这两个他下边展示这部分也可以就是不显示，在编辑这个
// 主页，可以只显示已关注，只显示已计划，或者什么的。然后也可以排序，
// 已计划在前，那个别的在后，或者一句话在后，别的在前这种。」
//
// 这一张 sheet 只做一件事：主页「我的标的」区块的显示与顺序。
//   - 三个分组各一个开关（允许全关，全关时主页整个区块消失）；
//   - 每组 ↑ / ↓ 换位，立即写回 `@AppStorage`，主页下一帧就变；
//   - 不用拖拽排序：主页在 ScrollView 里，拖拽排序在滚动容器中命中区域和
//     自动滚动都不可靠，容易做成「拖不动」，上下移按钮是确定性的。
//
// 数据全部是本地偏好，**不进服务端**：
//   `tj.home.groupOrder`  逗号分隔，缺省 "watch,plan,closed"
//   `tj.home.groupHidden` 逗号分隔，缺省空
// 脏数据 / 未知 key / 缺组 / 重复 key 由 `ThingsHomeGroupConfig.normalized`
// 回落到「默认顺序 + 全显示」，主页与这张 sheet 共用同一个解析口径。

// 分组口径（ThingsHomeGroup / ThingsHomeGroupConfig）见 `ThingsHomeGroupConfig.swift`。

// MARK: - 编辑主页 sheet

struct ThingsHomeEditSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    /// 直接读写主页那两个 key：sheet 里的每一次点击都立刻落盘，
    /// 主页读的是同一个 key，所以「立即同步到主页」不需要回调。
    @AppStorage(ThingsHomeGroupConfig.orderKey)
    private var orderText: String = ThingsHomeGroupConfig.defaultOrderText
    @AppStorage(ThingsHomeGroupConfig.hiddenKey)
    private var hiddenText: String = ""

    /// ↑↓ 与开关的命中区（任务书要求 32×32）。
    private static let hit: CGFloat = 32

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()
            VStack(spacing: 0) {
                header

                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(ThingsHomeGroupConfig.normalizedOrder(orderText)) { group in
                            row(group)
                        }

                        // 全关是合法状态（任务书 7.2），这里只说清后果，
                        // 不做任何拦截——拦了就成了「不允许全关」。
                        if ThingsHomeGroupConfig.normalizedHidden(hiddenText).count >= ThingsHomeGroup.allCases.count {
                            Text("三个分组都已关闭，主页不再显示「我的标的」区块。")
                                .font(ThingsTheme.captionFont())
                                .foregroundColor(ThingsTheme.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, ThingsMetric.hPad)
                                .padding(.top, 4)
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.light)
    }

    // MARK: 标题行

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("编辑主页")
                    .font(ThingsTheme.sheetTitleFont())
                    .foregroundColor(ThingsTheme.title)
                Spacer(minLength: 8)
                Button {
                    // 关闭 sheet 是「改状态」，用轻触。
                    Haptics.tap()
                    presentationMode.wrappedValue.dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(ThingsTheme.actionFont())
                        .foregroundColor(ThingsTheme.secondary)
                        .frame(width: 40, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 24)
            .padding(.bottom, 12)

            ThingsDivider()

            Text("开关控制分组是否显示；上下箭头调整顺序。")
                .font(ThingsTheme.captionFont())
                .foregroundColor(ThingsTheme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.top, 8)
        }
    }

    // MARK: 分组行

    private func row(_ group: ThingsHomeGroup) -> some View {
        let order = ThingsHomeGroupConfig.normalizedOrder(orderText)
        let hidden = ThingsHomeGroupConfig.normalizedHidden(hiddenText)
        let index = order.firstIndex(of: group) ?? 0
        let isFirst = index == 0
        let isLast = index == order.count - 1
        let isOn = !hidden.contains(group)

        return HStack(spacing: 10) {
            Image(systemName: group.icon)
                .font(ThingsTheme.iconFont(15))
                .foregroundColor(ThingsTheme.accent)
                .frame(width: ThingsMetric.icon, height: ThingsMetric.icon)
            Text(group.title)
                .font(ThingsTheme.itemFont())
                .foregroundColor(ThingsTheme.text)
            Spacer(minLength: 8)
            arrow("chevron.up", enabled: !isFirst) {
                move(group, by: -1)
            }
            .accessibilityLabel("\(group.title)上移")
            arrow("chevron.down", enabled: !isLast) {
                move(group, by: 1)
            }
            .accessibilityLabel("\(group.title)下移")
            Toggle(isOn: Binding(
                get: { isOn },
                set: { on in
                    Haptics.select()
                    setVisible(group, on)
                })) {
                    Text("")
                }
                .labelsHidden()
                .tint(ThingsTheme.accent)
                .accessibilityLabel(group.title)
        }
        .frame(minHeight: 48)
        .padding(.horizontal, ThingsMetric.hPad)
    }

    /// ↑ / ↓：到边界时 `disabled` 但不隐藏（否则行宽会跳）。
    private func arrow(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            // 排序是选项换位，用 select。
            Haptics.select()
            action()
        } label: {
            Image(systemName: icon)
                .font(ThingsTheme.iconFont(14, weight: .semibold))
                .foregroundColor(enabled ? ThingsTheme.secondary : ThingsTheme.secondary.opacity(0.3))
                .frame(width: Self.hit, height: Self.hit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: 写回

    /// 换一位。隐藏的分组也在 `orderText` 里，所以它「仍参与排序」，
    /// 重新打开时位置不变。
    private func move(_ group: ThingsHomeGroup, by delta: Int) {
        var order = ThingsHomeGroupConfig.normalizedOrder(orderText)
        guard let from = order.firstIndex(of: group) else { return }
        let to = from + delta
        guard to >= 0, to < order.count else { return }
        order.swapAt(from, to)
        orderText = ThingsHomeGroupConfig.encode(order)
    }

    private func setVisible(_ group: ThingsHomeGroup, _ on: Bool) {
        var hidden = ThingsHomeGroupConfig.normalizedHidden(hiddenText)
        if on {
            hidden.remove(group)
        } else {
            hidden.insert(group)
        }
        hiddenText = ThingsHomeGroupConfig.encode(hidden)
    }
}
