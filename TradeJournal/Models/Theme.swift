import SwiftUI
import Foundation
import UIKit

// MARK: - RGB helper
//
// The six palettes are specified as hex values. Keeping an RGB representation
// around lets the settings screen derive a coherent palette from the user's
// custom ground/accent colours without guessing at translucent layers.

struct RGB: Equatable {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(hex: UInt32) {
        self.r = Double((hex >> 16) & 0xFF) / 255.0
        self.g = Double((hex >> 8) & 0xFF) / 255.0
        self.b = Double(hex & 0xFF) / 255.0
    }

    init(_ color: Color) {
        let ui = UIColor(color)
        var red: CGFloat = 0.5
        var green: CGFloat = 0.5
        var blue: CGFloat = 0.5
        var alpha: CGFloat = 1.0
        if ui.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            self.r = Double(red)
            self.g = Double(green)
            self.b = Double(blue)
        } else {
            // Non-RGB colours (pattern colours) are not selectable here; a
            // neutral grey keeps the derived palette readable if one appears.
            self.r = 0.5
            self.g = 0.5
            self.b = 0.5
        }
    }

    var color: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    /// Relative luminance (WCAG formula). Used to decide light vs dark ink.
    var luminance: Double {
        func lin(_ v: Double) -> Double {
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    func mixed(with other: RGB, _ amount: Double) -> RGB {
        let t = min(max(amount, 0.0), 1.0)
        return RGB(r: r + (other.r - r) * t,
                   g: g + (other.g - g) * t,
                   b: b + (other.b - b) * t)
    }

    var hexString: String {
        func channel(_ v: Double) -> Int {
            return Int((min(max(v, 0.0), 1.0) * 255.0).rounded())
        }
        return String(format: "#%02X%02X%02X", channel(r), channel(g), channel(b))
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let rgb = RGB(hex: hex)
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: alpha)
    }

    init?(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.hasPrefix("#") {
            s.removeFirst()
        }
        if s.count == 8 {
            s = String(s.suffix(6))
        }
        guard s.count == 6, let value = UInt32(s, radix: 16) else {
            return nil
        }
        self.init(hex: value)
    }
}

// MARK: - Theme

/// The exact token list fixed by the design spec. Colours are copied from the
/// six approved palettes; `isDark` only drives status-bar / contrast decisions,
/// never a different layout.
struct Theme: Identifiable, Equatable {
    let id: String
    let name: String
    let ground: Color        // page background
    let card: Color          // card background
    let ink: Color           // primary text
    let ink2: Color          // secondary text
    let ink3: Color          // tertiary text / placeholder
    let accent: Color        // buttons / selection / links
    let up: Color            // gain (red)
    let down: Color          // loss (green)
    let snapshot: Color      // frozen snapshot card
    let snapInk: Color       // snapshot primary text
    let snapInk2: Color      // snapshot secondary text
    let divider: Color
    let isDark: Bool
}

enum ThemeCatalog {
    static let defaultID = "cool-blue"

    static let all: [Theme] = [
        Theme(id: "cool-blue", name: "冷灰蓝",
              ground: Color(hex: 0xF5F6F9), card: Color(hex: 0xFFFFFF),
              ink: Color(hex: 0x1B1E27), ink2: Color(hex: 0x5A6070), ink3: Color(hex: 0x8C92A3),
              accent: Color(hex: 0x3C60CC), up: Color(hex: 0xA83048), down: Color(hex: 0x306C48),
              snapshot: Color(hex: 0xEEF1F9), snapInk: Color(hex: 0x1F2A44), snapInk2: Color(hex: 0x5A6478),
              divider: Color(hex: 0xE3E5EC), isDark: false),
        Theme(id: "warm-paper", name: "暖纸墨",
              ground: Color(hex: 0xF2F0EA), card: Color(hex: 0xFFFDF9),
              ink: Color(hex: 0x2A241C), ink2: Color(hex: 0x6B6153), ink3: Color(hex: 0x9A8F7E),
              accent: Color(hex: 0x6B5B3E), up: Color(hex: 0x9E3A2E), down: Color(hex: 0x3C6B4A),
              snapshot: Color(hex: 0xF0EADC), snapInk: Color(hex: 0x3A2F22), snapInk2: Color(hex: 0x6B5B47),
              divider: Color(hex: 0xE2DCCE), isDark: false),
        Theme(id: "night", name: "夜间",
              ground: Color(hex: 0x14161B), card: Color(hex: 0x1C1F26),
              ink: Color(hex: 0xECEEF3), ink2: Color(hex: 0xA7AEBD), ink3: Color(hex: 0x6E7686),
              accent: Color(hex: 0x7B93F5), up: Color(hex: 0xE0708A), down: Color(hex: 0x5FAE85),
              snapshot: Color(hex: 0x232733), snapInk: Color(hex: 0xE6EAF2), snapInk2: Color(hex: 0x9AA3B4),
              divider: Color(hex: 0x2A2E37), isDark: true),
        Theme(id: "ledger-green", name: "墨绿账本",
              ground: Color(hex: 0xEFF2EE), card: Color(hex: 0xFFFFFF),
              ink: Color(hex: 0x1C2620), ink2: Color(hex: 0x4F5D53), ink3: Color(hex: 0x86938A),
              accent: Color(hex: 0x2F6B4F), up: Color(hex: 0xA03A3A), down: Color(hex: 0x2F6B4F),
              snapshot: Color(hex: 0xE7EFE7), snapInk: Color(hex: 0x1F3A2C), snapInk2: Color(hex: 0x4E6A5A),
              divider: Color(hex: 0xDCE4DD), isDark: false),
        Theme(id: "graphite", name: "石墨单色",
              ground: Color(hex: 0xF2F2F1), card: Color(hex: 0xFFFFFF),
              ink: Color(hex: 0x1A1A1A), ink2: Color(hex: 0x555555), ink3: Color(hex: 0x8C8C8C),
              accent: Color(hex: 0x1F1F1F), up: Color(hex: 0xA83232), down: Color(hex: 0x2C6644),
              snapshot: Color(hex: 0xEAEAE8), snapInk: Color(hex: 0x1A1A1A), snapInk2: Color(hex: 0x555555),
              divider: Color(hex: 0xE0E0DE), isDark: false),
        Theme(id: "indigo-night", name: "靛蓝夜色",
              ground: Color(hex: 0xEEEFF5), card: Color(hex: 0xFFFFFF),
              ink: Color(hex: 0x1E1B33), ink2: Color(hex: 0x56527A), ink3: Color(hex: 0x8B88A8),
              accent: Color(hex: 0x4B3FA8), up: Color(hex: 0xA53048), down: Color(hex: 0x2F6B6B),
              snapshot: Color(hex: 0xECEBF7), snapInk: Color(hex: 0x241F4D), snapInk2: Color(hex: 0x565080),
              divider: Color(hex: 0xE1E0EE), isDark: false)
    ]

    static func theme(id: String) -> Theme {
        return all.first(where: { $0.id == id }) ?? all[0]
    }

    /// Applies the optional custom ground / accent colours. The remaining
    /// tokens are derived so text contrast stays sane in every palette.
    static func resolved(id: String, ground: Color?, accent: Color?) -> Theme {
        let base = theme(id: id)
        guard ground != nil || accent != nil else {
            return base
        }
        let g = RGB(ground ?? base.ground)
        let a = RGB(accent ?? base.accent)
        let dark = g.luminance < 0.42
        let white = RGB(hex: 0xFFFFFF)
        let ink = dark ? RGB(hex: 0xECEEF3) : RGB(hex: 0x1B1E27)
        let card = dark ? g.mixed(with: white, 0.06) : g.mixed(with: white, 0.86)
        let snapshot = g.mixed(with: a, dark ? 0.12 : 0.08)
        let ink2 = ink.mixed(with: g, 0.40)
        let ink3 = ink.mixed(with: g, 0.62)
        let divider = g.mixed(with: ink, 0.12)
        let snapInk = dark ? RGB(hex: 0xF0F2F7) : ink.mixed(with: a, 0.18)
        let snapInk2 = snapInk.mixed(with: snapshot, 0.35)

        return Theme(id: base.id, name: base.name,
                     ground: g.color, card: card.color,
                     ink: ink.color, ink2: ink2.color, ink3: ink3.color,
                     accent: a.color, up: base.up, down: base.down,
                     snapshot: snapshot.color, snapInk: snapInk.color, snapInk2: snapInk2.color,
                     divider: divider.color, isDark: dark)
    }
}

private struct ThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue: Theme = ThemeCatalog.theme(id: ThemeCatalog.defaultID)
}

extension EnvironmentValues {
    var theme: Theme {
        get { return self[ThemeEnvironmentKey.self] }
        set { self[ThemeEnvironmentKey.self] = newValue }
    }
}

// MARK: - Store

/// Persists the chosen theme id plus the optional custom colours. Theme values
/// themselves are pure, so views only depend on `\.theme`.
final class ThemeStore: ObservableObject {
    private enum Keys {
        static let themeID = "tj.theme.id"
        static let ground = "tj.theme.customGround"
        static let accent = "tj.theme.customAccent"
    }

    private let defaults: UserDefaults

    @Published var themeID: String {
        didSet { defaults.set(themeID, forKey: Keys.themeID) }
    }

    @Published var customGroundHex: String? {
        didSet { defaults.set(customGroundHex, forKey: Keys.ground) }
    }

    @Published var customAccentHex: String? {
        didSet { defaults.set(customAccentHex, forKey: Keys.accent) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedID = defaults.string(forKey: Keys.themeID) ?? ThemeCatalog.defaultID
        self.themeID = ThemeCatalog.theme(id: savedID).id
        self.customGroundHex = defaults.string(forKey: Keys.ground)
        self.customAccentHex = defaults.string(forKey: Keys.accent)
    }

    var theme: Theme {
        return ThemeCatalog.resolved(id: themeID,
                                     ground: customGroundHex.flatMap { Color(hexString: $0) },
                                     accent: customAccentHex.flatMap { Color(hexString: $0) })
    }

    var hasCustomColors: Bool {
        return customGroundHex != nil || customAccentHex != nil
    }

    var customGround: Color {
        get { return customGroundHex.flatMap { Color(hexString: $0) } ?? theme.ground }
        set { customGroundHex = RGB(newValue).hexString }
    }

    var customAccent: Color {
        get { return customAccentHex.flatMap { Color(hexString: $0) } ?? theme.accent }
        set { customAccentHex = RGB(newValue).hexString }
    }

    func resetCustomColors() {
        customGroundHex = nil
        customAccentHex = nil
    }
}
