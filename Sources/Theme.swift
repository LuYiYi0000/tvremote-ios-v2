import SwiftUI
import UIKit

/// 背景 + 字色主题，和安卓 2.6 的 Theme.java 是一套东西：
/// 纯色 / 渐变两种背景，12 色板 + 12 字色板，改完立刻生效并记住。
final class AppTheme: ObservableObject {
    enum Mode: Int {
        case solid = 0
        case gradient = 1
    }

    static let bgPalette: [UInt32] = [
        0x000000, 0x0B0D14, 0x101722, 0x16181C, 0x1B2A3A, 0x12261F,
        0x241826, 0x2A1020, 0x0A1A2A, 0x20232B, 0x2B1B12, 0x0F0F12,
    ]

    static let fontPalette: [UInt32] = [
        0xF2F6FF, 0xFFFFFF, 0xD7E3F5, 0xA9BBD6, 0x8FE3C9, 0xFFD9A3,
        0xFFB3C7, 0xB9C6FF, 0x7FE0FF, 0x9BE38F, 0xFF8A8A, 0x7E8798,
    ]

    static let defaultBg1: UInt32 = 0x000000
    static let defaultBg2: UInt32 = 0x121A26
    static let defaultFont: UInt32 = 0xF2F6FF

    @Published private(set) var mode: Mode
    @Published private(set) var bg1Raw: UInt32
    @Published private(set) var bg2Raw: UInt32
    @Published private(set) var fontRaw: UInt32

    private let defaults = UserDefaults.standard

    init() {
        let raw = defaults.object(forKey: "theme.mode") as? Int ?? Mode.solid.rawValue
        mode = Mode(rawValue: raw) ?? .solid
        bg1Raw = UInt32(defaults.object(forKey: "theme.c1") as? Int ?? Int(AppTheme.defaultBg1))
        bg2Raw = UInt32(defaults.object(forKey: "theme.c2") as? Int ?? Int(AppTheme.defaultBg2))
        fontRaw = UInt32(defaults.object(forKey: "theme.font") as? Int ?? Int(AppTheme.defaultFont))
    }

    var bg1: Color { Color(hex: bg1Raw) }
    var bg2: Color { Color(hex: bg2Raw) }
    var font: Color { Color(hex: fontRaw) }

    /// 主文字 / 次文字 / 说明文字：都是主题字色按亮度降透明度，层次不会丢
    var text: Color { font.opacity(0.88) }
    var sub: Color { Color(hex: 0x8E9AB0).blended(with: font) }
    var faint: Color { Color(hex: 0x6B7386).blended(with: font) }

    var bgSummary: String {
        if mode == .gradient {
            return "渐变 " + AppTheme.hex(bg1Raw) + " → " + AppTheme.hex(bg2Raw)
        }
        return "纯色 " + AppTheme.hex(bg1Raw)
    }

    var fontSummary: String { AppTheme.hex(fontRaw) }

    func setMode(_ value: Mode) {
        mode = value
        defaults.set(value.rawValue, forKey: "theme.mode")
        objectWillChange.send()
    }

    func setBg1(_ value: UInt32) {
        bg1Raw = value
        defaults.set(Int(value), forKey: "theme.c1")
    }

    func setBg2(_ value: UInt32) {
        bg2Raw = value
        defaults.set(Int(value), forKey: "theme.c2")
    }

    func setFont(_ value: UInt32) {
        fontRaw = value
        defaults.set(Int(value), forKey: "theme.font")
    }

    static func hex(_ value: UInt32) -> String {
        String(format: "#%06X", value & 0xFFFFFF)
    }
}

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    /// 把灰调颜色往主题字色偏一点，保留原有亮度感
    func blended(with tint: Color) -> Color {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        let ti = UIColor(tint)
        var tr: CGFloat = 0, tg: CGFloat = 0, tb: CGFloat = 0, ta: CGFloat = 0
        ti.getRed(&tr, green: &tg, blue: &tb, alpha: &ta)
        let k: CGFloat = 0.55
        return Color(red: Double(r * (1 - k) + tr * k),
                     green: Double(g * (1 - k) + tg * k),
                     blue: Double(b * (1 - k) + tb * k))
            .opacity(Double(a))
    }
}

struct AppBackground: View {
    @ObservedObject var theme: AppTheme

    var body: some View {
        Group {
            if theme.mode == .gradient {
                LinearGradient(colors: [theme.bg1, theme.bg2], startPoint: .top, endPoint: .bottom)
            } else {
                theme.bg1
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.25), value: theme.bg1Raw)
    }
}
