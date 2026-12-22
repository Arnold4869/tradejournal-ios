import Foundation

// MARK: - 主页分组口径（3.6.0 第 7.2 / 7.3 / 7.4 / 7.5 条）
//
// 3.6.0（N-2 / N-5）：原来这一整段住在 `ThingsHomeEditSheet.swift` 里，
// 那是个 `import SwiftUI` 的 View 文件——`visible(...)` 这样的纯逻辑被
// 钉在 View 文件里，本机就只能用 grep 查它，查不出「隐藏组又被 append 回来」
// 这种语义坏法。搬到独立文件后它是纯 `Foundation` 值类型：
//   - 可以真编真跑（`_out/r2/main.swift`，`swiftc` + 运行期断言）；
//   - 主页与编辑 sheet 共用同一份实现，不各写一份。
//
// 这一段不碰 SwiftUI / @AppStorage，改它不会影响任何观感。

/// 主页「我的标的」的固定分组。`rawValue` 就是 `@AppStorage` 里存的 key，
/// 也是 `ThingsStore.mySymbolGroups` 里 `ThingsSymbolGroup.key` 的取值。
enum ThingsHomeGroup: String, CaseIterable, Identifiable {
    case watch
    case plan
    case closed

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .watch: return "已关注"
        case .plan: return "已计划"
        case .closed: return "已关闭计划"
        }
    }

    var icon: String {
        switch self {
        case .watch: return "eye"
        case .plan: return "list.bullet.rectangle"
        case .closed: return "archivebox"
        }
    }

    /// 缺省顺序。和 3.5.0 以来主页的实际顺序一致（watch → plan → closed），
    /// 所以升级后不配置的用户看到的主页和以前完全一样。
    static let defaultOrder: [ThingsHomeGroup] = [.watch, .plan, .closed]

    static func title(of key: String) -> String {
        return ThingsHomeGroup(rawValue: key)?.title ?? key
    }
}

/// 两个 `@AppStorage` key 的解析与回写。纯值类型，方便单测和负向自证。
enum ThingsHomeGroupConfig {
    static let orderKey = "tj.home.groupOrder"
    static let hiddenKey = "tj.home.groupHidden"
    static let defaultOrderText = "watch,plan,closed"

    /// 把逗号分隔的脏字符串解析成「完整、去重、固定长度」的分组顺序。
    ///
    /// 规则（对应任务书「不能崩、不能少组」）：
    ///   1. 未知 key 丢掉；
    ///   2. 重复 key 只保留第一次出现的位置；
    ///   3. 缺的组按 `defaultOrder` 的顺序补在后面——宁可多一组，不能少一组；
    ///   4. 全空（空串 / 全是脏数据）时整体回落默认顺序。
    static func normalizedOrder(_ raw: String) -> [ThingsHomeGroup] {
        var result: [ThingsHomeGroup] = []
        for part in raw.split(separator: ",") {
            let key = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let group = ThingsHomeGroup(rawValue: key) else { continue }
            if result.contains(group) { continue }
            result.append(group)
        }
        for group in ThingsHomeGroup.defaultOrder where !result.contains(group) {
            result.append(group)
        }
        return result
    }

    /// 隐藏集合。未知 key 丢掉，不认识的字符串不会让任何一组消失。
    static func normalizedHidden(_ raw: String) -> Set<ThingsHomeGroup> {
        var result: Set<ThingsHomeGroup> = []
        for part in raw.split(separator: ",") {
            let key = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let group = ThingsHomeGroup(rawValue: key) {
                result.insert(group)
            }
        }
        return result
    }

    static func encode(_ groups: [ThingsHomeGroup]) -> String {
        return groups.map { $0.rawValue }.joined(separator: ",")
    }

    static func encode(_ groups: Set<ThingsHomeGroup>) -> String {
        // 集合没有顺序，写回时按默认顺序排，保证同一份状态只有一种写法。
        return ThingsHomeGroup.defaultOrder
            .filter { groups.contains($0) }
            .map { $0.rawValue }
            .joined(separator: ",")
    }

    /// 主页「我的标的」区块的**唯一**过滤口径：按 `order` 遍历、跳过 `hidden`、
    /// 只保留 `groups` 里真实存在的组。
    ///
    /// 3.6.0（N-2）：原来是 `ThingsHome.swift` 里 `visibleSymbolGroups` 的一段
    /// 内联循环，`check.sh` 只能 grep 到 `hidden.contains(` 就判绿——审计的假实现
    /// 探针（循环后把隐藏组全量 append 回去）照样过。抽成纯函数以后，它可以用
    /// **真实 Swift 跑单测**（`_out/r2/main.swift`），「全 hidden → 空」这种
    /// 语义后果是运行期断言，grep 骗不过去。
    ///
    /// 三个参数都是显式传入，不读 `@AppStorage`，所以主页和编辑 sheet 用的是
    /// 同一份逻辑，单测也不需要起 View。
    ///
    /// - Parameters:
    ///   - groups: 主页真实持有的分组（`store.mySymbolGroups`），顺序无关。
    ///   - order: 已归一化的分组顺序（`normalizedOrder` 的输出）。
    ///   - hidden: 已归一化的隐藏集合（`normalizedHidden` 的输出）。
    static func visible(groups: [ThingsSymbolGroup],
                        order: [ThingsHomeGroup],
                        hidden: Set<ThingsHomeGroup>) -> [ThingsSymbolGroup] {
        var byKey: [String: ThingsSymbolGroup] = [:]
        for group in groups {
            // 同 key 重复只留第一份：`store.mySymbolGroups` 正常不会重复，
            // 但这里不 crash、不产生两行同名分组。
            if byKey[group.key] == nil { byKey[group.key] = group }
        }
        var result: [ThingsSymbolGroup] = []
        for group in order {
            if hidden.contains(group) { continue }
            guard let value = byKey[group.rawValue] else { continue }
            result.append(value)
        }
        return result
    }

    /// 7.4 兜底入口的判据：**有分组，但三个分组全被关掉**。
    ///
    /// 3.6.0（N-5 现象 1）：原来 `ThingsHome.swift` 只判 `visible.isEmpty`，
    /// 于是「还没有标的」「加载中」「加载失败」也会渲染 `homeEditRow`，
    /// 首页空态凭空多出一条「编辑主页」整行。这里把「有组」也作为前置条件：
    /// 没有组的时候（空态/加载中/加载失败）用户本来就没有分组可编辑，
    /// 入口不该出现；有组且全关时入口必须出现（7.4 硬要求）。
    static func showsFallbackEditEntry(allGroupsEmpty: Bool, visibleEmpty: Bool) -> Bool {
        return !allGroupsEmpty && visibleEmpty
    }
}
