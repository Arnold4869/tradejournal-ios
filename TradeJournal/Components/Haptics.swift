import SwiftUI
import UIKit

/// Centralised haptics.
///
/// 3.5.0：老板「震动反馈不明显，好像有，好像没有，设置里多个开关，
/// 然后对震动反馈可以调节一下大小」。所以这里恢复**用户可关的开关**，
/// 并新增**四档强度**（关闭 / 弱 / 中 / 强）。
///
/// 两件事都只改本文件：
///   - 开关：`isEnabled` 读 `UserDefaults`（默认开），调用点的
///     `guard isEnabled else { return }` 一行不动；
///   - 强度：每个方法在触发时把档位映射成 `impactOccurred(intensity:)`
///     的 0…1 系数（iOS 13+ API），`UINotificationFeedbackGenerator`
///     没有 intensity 参数，用它自己的 style + `prepare()` 表达轻重。
///
/// 为什么强度要真的改系数而不是「换个 style」：`UIImpactFeedbackStyle`
/// 的 light/medium/heavy 在 Taptic Engine 上的差异比想象中小，老板听到的
/// 就是「好像有好像没有」。`intensity` 是连续的，弱档 0.4 与强档 1.0
/// 的差别在手上是能分出来的。
enum Haptics {
    // MARK: 设置项

    /// UserDefaults key。沿用 `tj.` 前缀，和 `ThingsRules` 同一命名空间。
    static let enabledKey = "tj.haptics.enabled"
    static let strengthKey = "tj.haptics.strength"

    /// 震动强度档位。`off` 与开关关闭等价，保留它是因为老板要的是
    /// 「强度可以调到没有」——两个入口（开关 + 档位）都通向同一个结果。
    enum Strength: Int, CaseIterable, Identifiable {
        case off = 0
        case weak = 1
        case medium = 2
        case strong = 3

        var id: Int { return rawValue }

        var label: String {
            switch self {
            case .off: return "关闭"
            case .weak: return "弱"
            case .medium: return "中"
            case .strong: return "强"
            }
        }

        /// 映射到 `impactOccurred(intensity:)` 的系数。
        /// 中档 0.7 是 iOS 默认 impact 的观感，弱档要明显更轻、强档要顶满。
        var intensity: CGFloat {
            switch self {
            case .off: return 0
            case .weak: return 0.4
            case .medium: return 0.7
            case .strong: return 1.0
            }
        }


    }

    /// 开关（默认开）。关闭时所有方法直接返回。
    static var isEnabled: Bool {
        // object(forKey:) 而不是 bool(forKey:)：后者在 key 不存在时给 false，
        // 会把「从没设置过」误判成「用户关了」。默认必须是开。
        if let value = UserDefaults.standard.object(forKey: enabledKey) as? Bool {
            return value
        }
        return true
    }

    static var strength: Strength {
        let raw = UserDefaults.standard.integer(forKey: strengthKey)
        // integer(forKey:) 在 key 不存在时给 0，而 0 恰好是 `.off`——
        // 同样要区分「没设置」和「设成了关闭」。
        guard UserDefaults.standard.object(forKey: strengthKey) != nil else {
            return .medium
        }
        return Strength(rawValue: raw) ?? .medium
    }

    static func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: enabledKey)
    }

    static func setStrength(_ value: Strength) {
        UserDefaults.standard.set(value.rawValue, forKey: strengthKey)
    }

    /// 实际要不要震：开关打开 **且** 档位不是 `.off`。
    private static var active: Bool {
        return isEnabled && strength != .off
    }

    // MARK: 生成器

    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let notifier = UINotificationFeedbackGenerator()
    private static let selector = UISelectionFeedbackGenerator()

    /// 触觉引擎在「空闲」后会休眠，唤醒要几十毫秒——老板感觉到的
    /// 「好像有好像没有」有一半是这个：第一次点击没来得及震。
    /// 每个入口先 `prepare()` 把引擎叫醒。
    private static func fire(_ generator: UIImpactFeedbackGenerator) {
        guard active else { return }
        let level = strength.intensity
        generator.prepare()
        generator.impactOccurred(intensity: level)
    }

    // MARK: 反馈点

    /// Tapping a control that has no side effect yet: list rows, chips, tabs.
    static func tap() {
        fire(light)
    }

    /// Committing something: save, delete, submit.
    static func commit() {
        fire(medium)
    }

    /// A discrete choice changing value: segment switch, stepper, toggle.
    static func select() {
        guard active else { return }
        selector.prepare()
        selector.selectionChanged()
    }

    /// A symbol search came back with hits — the "it found it" tick.
    static func found() {
        fire(soft)
    }

    /// An autocomplete hit was applied to the form.
    static func picked() {
        fire(rigid)
    }

    /// Something worked. Only for actions the user was waiting on, never for
    /// every successful load (that would turn the phone into a rattle).
    static func success() {
        notification(.success)
    }

    /// Something failed and the user has to act.
    static func warning() {
        notification(.warning)
    }

    static func error() {
        notification(.error)
    }

    /// 通知类反馈按档位表达轻重：`UINotificationFeedbackGenerator` 本身
    /// 没有 intensity 参数，所以：
    ///   - 弱档：只发通知，不补冲击（通知本身比 impact 轻）；
    ///   - 中档：通知 + 一次中等冲击（0.7）；
    ///   - 强档：通知 + 一次顶满冲击（1.0）+ 一次 rigid 补强。
    /// 这样三档在手上是能分出来的，不是同一个「嗡」。
    private static func notification(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard active else { return }
        let level = strength
        notifier.prepare()
        notifier.notificationOccurred(type)
        switch level {
        case .off:
            return
        case .weak:
            return
        case .medium:
            UIImpactFeedbackGenerator(style: .medium)
                .impactOccurred(intensity: Strength.medium.intensity)
        case .strong:
            UIImpactFeedbackGenerator(style: .heavy)
                .impactOccurred(intensity: Strength.strong.intensity)
            rigid.prepare()
            rigid.impactOccurred(intensity: Strength.strong.intensity)
        }
    }
}

extension View {
    /// A light tick for rows that navigate. `NavigationLink` has no action
    /// closure to hook, so the gesture is attached alongside instead of
    /// replacing the navigation.
    func hapticTap() -> some View {
        simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
    }
}
