import SwiftUI
import UIKit

/// Centralised haptics.
///
/// The whole app had zero tactile feedback: tapping a search hit, saving a form,
/// or watching a save fail all felt identical. Every feedback point now goes
/// through this one type so the strength stays consistent.
///
/// 1.15.0：设置里的「操作震动反馈」开关删掉了，`isEnabled` 恒为 true。
/// 之所以**保留**每处方法开头的 `guard isEnabled else { return }`：
///   - 改动面最小（只改这一处 getter），20 处调用一行不动，零漏改风险；
///   - 将来若要恢复开关，把 getter 改回读 UserDefaults 就够，调用点不用碰。
/// 代价是每次调用多一次 Bool 判断，与一次震动反馈本身的开销相比可忽略。
enum Haptics {
    /// 恒为 true：震动是产品行为，不再提供用户开关。
    ///
    /// 只有 getter，没有 setter——留着 setter 却没有入口，是给以后
    /// 留一个「谁改了它」的悬案。
    static var isEnabled: Bool {
        return true
    }

    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let notifier = UINotificationFeedbackGenerator()
    private static let selector = UISelectionFeedbackGenerator()

    /// Tapping a control that has no side effect yet: list rows, chips, tabs.
    static func tap() {
        guard isEnabled else { return }
        light.impactOccurred()
    }

    /// Committing something: save, delete, submit.
    static func commit() {
        guard isEnabled else { return }
        medium.impactOccurred()
    }

    /// A discrete choice changing value: segment switch, stepper, toggle.
    static func select() {
        guard isEnabled else { return }
        selector.selectionChanged()
    }

    /// A symbol search came back with hits — the "it found it" tick.
    static func found() {
        guard isEnabled else { return }
        soft.impactOccurred()
    }

    /// An autocomplete hit was applied to the form.
    static func picked() {
        guard isEnabled else { return }
        rigid.impactOccurred()
    }

    /// Something worked. Only for actions the user was waiting on, never for
    /// every successful load (that would turn the phone into a rattle).
    static func success() {
        guard isEnabled else { return }
        notifier.notificationOccurred(.success)
    }

    /// Something failed and the user has to act.
    static func warning() {
        guard isEnabled else { return }
        notifier.notificationOccurred(.warning)
    }

    static func error() {
        guard isEnabled else { return }
        notifier.notificationOccurred(.error)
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
