import SwiftUI
import Foundation
import UIKit

// MARK: - RGB helper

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

/// 2.1.0 三套主题：账簿（默认浅色）/ 高对比 / 夜盘。
/// 旧的六套纸感主题 id 不再保留；ThemeStore 会把它们回落到新默认值。
struct Theme: Identifiable, Equatable {
    let id: String
    let name: String
    let ground: Color        // page canvas
    let card: Color          // continuous content surface / row
    let band: Color          // section band / header strip
    let ink: Color           // primary text
    let ink2: Color          // secondary text
    let ink3: Color          // tertiary text / placeholder
    let accent: Color        // selection / links / region marker
    let up: Color            // gain (red)
    let down: Color          // loss (green)
    let snapshot: Color      // frozen snapshot block
    let snapInk: Color       // snapshot primary text
    let snapInk2: Color      // snapshot secondary text
    let divider: Color
    let isDark: Bool
}

enum ThemeCatalog {
    static let defaultID = "ledger"

    /// 对比度（WCAG，card / band 上）：
    /// 账簿 ink3 6.24/4.81，高对比 ink3 6.90/5.13，夜盘 ink3 6.18/5.43；
    /// 其余 ink/ink2/accent/up/down 均在 4.5 以上。
    static let all: [Theme] = [
        Theme(id: "ledger", name: "账簿",
              ground: Color(hex: 0xE7E6E0), card: Color(hex: 0xFAF9F5),
              band: Color(hex: 0xD9D8D0),
              ink: Color(hex: 0x121417), ink2: Color(hex: 0x42474C), ink3: Color(hex: 0x555B60),
              accent: Color(hex: 0x14505C), up: Color(hex: 0xB42318), down: Color(hex: 0x176B45),
              snapshot: Color(hex: 0xE3ECEE), snapInk: Color(hex: 0x102A31),
              snapInk2: Color(hex: 0x3F5B63),
              divider: Color(hex: 0xC9C9C1), isDark: false),
        Theme(id: "contrast", name: "高对比",
              ground: Color(hex: 0xECECEC), card: Color(hex: 0xFFFFFF),
              band: Color(hex: 0xDEDEDE),
              ink: Color(hex: 0x0A0A0A), ink2: Color(hex: 0x3A3A3A), ink3: Color(hex: 0x5A5A5A),
              accent: Color(hex: 0xA62B0C), up: Color(hex: 0xB00020), down: Color(hex: 0x0B6B3A),
              snapshot: Color(hex: 0xF2EAE4), snapInk: Color(hex: 0x1A100C),
              snapInk2: Color(hex: 0x5C4A40),
              divider: Color(hex: 0xCFCFCF), isDark: false),
        Theme(id: "night", name: "夜盘",
              ground: Color(hex: 0x07090C), card: Color(hex: 0x0F1318),
              band: Color(hex: 0x1A2028),
              ink: Color(hex: 0xF2F4F6), ink2: Color(hex: 0xB7C0C8), ink3: Color(hex: 0x8A96A1),
              accent: Color(hex: 0xF0A83A), up: Color(hex: 0xFF6B6B), down: Color(hex: 0x45D68A),
              snapshot: Color(hex: 0x141C22), snapInk: Color(hex: 0xE9EEF2),
              snapInk2: Color(hex: 0xA2B0BC),
              divider: Color(hex: 0x252C34), isDark: true)
    ]

    static func theme(id: String) -> Theme {
        return all.first(where: { $0.id == id }) ?? all[0]
    }

    /// Custom ground / accent still derive a complete coherent palette.
    static func resolved(id: String, ground: Color?, accent: Color?) -> Theme {
        let base = theme(id: id)
        guard ground != nil || accent != nil else {
            return base
        }
        let g = RGB(ground ?? base.ground)
        let a = RGB(accent ?? base.accent)
        let dark = g.luminance < 0.42
        let white = RGB(hex: 0xFFFFFF)
        let ink = dark ? RGB(hex: 0xF2F4F6) : RGB(hex: 0x0A0A0A)
        let ink2 = dark ? RGB(hex: 0xB7C0C8) : RGB(hex: 0x3A3A3A)
        let ink3 = dark ? RGB(hex: 0x8A96A1) : RGB(hex: 0x555B60)
        let card = dark ? g.mixed(with: white, 0.06) : g.mixed(with: white, 0.88)
        let band = dark ? g.mixed(with: white, 0.12) : g.mixed(with: ink, 0.10)
        let snapshot = g.mixed(with: a, dark ? 0.14 : 0.08)
        let divider = g.mixed(with: ink, 0.14)
        let snapInk = dark ? RGB(hex: 0xE9EEF2) : ink.mixed(with: a, 0.18)
        let snapInk2 = dark ? RGB(hex: 0xA2B0BC) : RGB(hex: 0x3F5B63)

        return Theme(id: base.id, name: base.name,
                     ground: g.color, card: card.color, band: band.color,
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
