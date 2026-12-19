import SwiftUI
import UIKit

/// Centralised haptics.
///
/// The whole app had zero tactile feedback: tapping a search hit, saving a form,
/// or watching a save fail all felt identical. Every feedback point now goes
/// through this one type so the strength stays consistent and a single switch
/// (`isEnabled`) can turn the whole thing off — the Settings toggle binds to it,
/// because some people hate haptics and there is no system-level opt-out the app
/// can read.
enum Haptics {
    /// Persisted so the choice survives relaunch. Defaults to on.
    private static let enabledKey = "tj.haptics.enabled"

    static var isEnabled: Bool {
        get {
            // A missing key means "never touched": default on.
            UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
        }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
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
