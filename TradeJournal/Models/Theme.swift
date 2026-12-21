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

    /// 2.0.0 设计语言：六套预设。id 沿用旧值，老用户的主题选择在升级后不丢。
    /// 所有正文/次要/弱化文字在 card 与 ground 上的对比度都经过计算（见 REPORT-200.md），
    /// 最低一套 ink3 也 ≥ 4.5:1。
    static let all: [Theme] = [
        Theme(id: "cool-blue", name: "纸墨",
              ground: Color(hex: 0xF3F4F2), card: Color(hex: 0xFFFFFF),
              ink: Color(hex: 0x14171C), ink2: Color(hex: 0x4C5563), ink3: Color(hex: 0x667080),
              accent: Color(hex: 0x2456C7), up: Color(hex: 0xB0233A), down: Color(hex: 0x1C6B4E),
              snapshot: Color(hex: 0xE9EEF8), snapInk: Color(hex: 0x1B2640), snapInk2: Color(hex: 0x4B5872),
              divider: Color(hex: 0xE1E4EA), isDark: false),
        Theme(id: "warm-paper", name: "暖沙",
              ground: Color(hex: 0xF4F0E8), card: Color(hex: 0xFFFDF8),
              ink: Color(hex: 0x221D16), ink2: Color(hex: 0x574E42), ink3: Color(hex: 0x74695B),
              accent: Color(hex: 0x8A5523), up: Color(hex: 0xA32B2B), down: Color(hex: 0x2C6646),
              snapshot: Color(hex: 0xF1E8D9), snapInk: Color(hex: 0x31271A), snapInk2: Color(hex: 0x665949),
              divider: Color(hex: 0xE3DBCC), isDark: false),
        Theme(id: "night", name: "深夜",
              ground: Color(hex: 0x0E1116), card: Color(hex: 0x161A21),
              ink: Color(hex: 0xEEF0F4), ink2: Color(hex: 0xB6BEC9), ink3: Color(hex: 0x8C96A6),
              accent: Color(hex: 0x8CB0FF), up: Color(hex: 0xF27B90), down: Color(hex: 0x5EC594),
              snapshot: Color(hex: 0x1D2330), snapInk: Color(hex: 0xE8ECF4), snapInk2: Color(hex: 0xA5AEBD),
              divider: Color(hex: 0x272C36), isDark: true),
        Theme(id: "ledger-green", name: "墨绿",
              ground: Color(hex: 0xEDF1EC), card: Color(hex: 0xFFFFFF),
              ink: Color(hex: 0x152119), ink2: Color(hex: 0x415548), ink3: Color(hex: 0x5C7062),
              accent: Color(hex: 0x236E4D), up: Color(hex: 0xA22E31), down: Color(hex: 0x1F6F4C),
              snapshot: Color(hex: 0xE4EFE6), snapInk: Color(hex: 0x19352A), snapInk2: Color(hex: 0x486757),
              divider: Color(hex: 0xDAE3DB), isDark: false),
        Theme(id: "graphite", name: "石墨",
              ground: Color(hex: 0xF2F2F0), card: Color(hex: 0xFFFFFF),
              ink: Color(hex: 0x141414), ink2: Color(hex: 0x474747), ink3: Color(hex: 0x646464),
              accent: Color(hex: 0x1B1B1B), up: Color(hex: 0xA42828), down: Color(hex: 0x22603D),
              snapshot: Color(hex: 0xE8E8E6), snapInk: Color(hex: 0x141414), snapInk2: Color(hex: 0x4A4A4A),
              divider: Color(hex: 0xDFDFDD), isDark: false),
        Theme(id: "indigo-night", name: "靛夜",
              ground: Color(hex: 0xF0F0F7), card: Color(hex: 0xFFFFFF),
              ink: Color(hex: 0x19172B), ink2: Color(hex: 0x4E4A70), ink3: Color(hex: 0x67638A),
              accent: Color(hex: 0x4A3BA8), up: Color(hex: 0xA22C42), down: Color(hex: 0x27665F),
              snapshot: Color(hex: 0xE9E8F6), snapInk: Color(hex: 0x211B48), snapInk2: Color(hex: 0x4E4A75),
              divider: Color(hex: 0xDFDEF0), isDark: false)
    ]

    static func theme(id: String) -> Theme {
        return all.first(where: { $0.id == id }) ?? all[0]
    }

    /// Applies the optional custom ground / accent colours. Text tokens are
    /// derived from luminance (not mixed down into low-contrast greys) so the
    /// custom-colour path keeps primary/secondary/tertiary text readable.
    static func resolved(id: String, ground: Color?, accent: Color?) -> Theme {
        let base = theme(id: id)
        guard ground != nil || accent != nil else {
            return base
        }
        let g = RGB(ground ?? base.ground)
        let a = RGB(accent ?? base.accent)
        let dark = g.luminance < 0.42
        let white = RGB(hex: 0xFFFFFF)
        let ink = dark ? RGB(hex: 0xEEF0F4) : RGB(hex: 0x14171C)
        let ink2 = dark ? RGB(hex: 0xB6BEC9) : RGB(hex: 0x4C5563)
        let ink3 = dark ? RGB(hex: 0x8C96A6) : RGB(hex: 0x667080)
        let card = dark ? g.mixed(with: white, 0.06) : g.mixed(with: white, 0.88)
        let snapshot = g.mixed(with: a, dark ? 0.14 : 0.08)
        let divider = g.mixed(with: ink, 0.12)
        let snapInk = dark ? RGB(hex: 0xEEF0F4) : ink.mixed(with: a, 0.18)
        let snapInk2 = dark ? RGB(hex: 0xA5AEBD) : RGB(hex: 0x4B5872)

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
