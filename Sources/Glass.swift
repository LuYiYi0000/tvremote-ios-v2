import SwiftUI
import UIKit

// 安卓 2.6 drawable 里那套液态玻璃，按 dp 原值搬过来

func glassW(_ alpha: Double) -> Color { Color.white.opacity(alpha) }

/// 玻璃面板：glass_panel 圆角 28、白 15%→7%，1px 30% 描边 + 顶部高光
struct GlassPanel: View {
    var radius: CGFloat = 28

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: [glassW(0.16), glassW(0.09), glassW(0.05)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(glassW(0.18), lineWidth: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: max(radius - 1, 1), style: .continuous)
                    .stroke(LinearGradient(colors: [glassW(0.26), .clear], startPoint: .top, endPoint: .center),
                            lineWidth: 1)
                    .padding(1)
            )
    }
}

/// 浅色胶囊 pill_light：白 20%→11%→7%，1px 24% 描边
struct LightPill: View {
    var body: some View {
        Capsule(style: .continuous)
            .fill(LinearGradient(colors: [glassW(0.20), glassW(0.11), glassW(0.07)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(Capsule(style: .continuous).strokeBorder(glassW(0.24), lineWidth: 1))
    }
}

/// 深色胶囊 pill_dark：蓝紫渐变 + 冷光描边（选中态）
struct DarkPill: View {
    var body: some View {
        Capsule(style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0x663B6BF0), Color(hex: 0x4D5B7BF5), Color(hex: 0x33496BE0)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(Capsule(style: .continuous).strokeBorder(Color(hex: 0xA8C0FF).opacity(0.40), lineWidth: 1))
    }
}

/// 关机胶囊 pill_shutdown：红 24%→13%→8%，1px 35% 描边
struct DangerPill: View {
    var body: some View {
        Capsule(style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0xFF6B6B).opacity(0.24),
                                          Color(hex: 0xFF6B6B).opacity(0.13),
                                          Color(hex: 0xFF6B6B).opacity(0.08)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(Capsule(style: .continuous).strokeBorder(Color(hex: 0xFF8A8A).opacity(0.35), lineWidth: 1))
            .overlay(
                Capsule(style: .continuous)
                    .stroke(LinearGradient(colors: [glassW(0.20), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
                    .padding(2)
            )
    }
}

/// 底部导航底板 nav_bg：圆角 34、白 19%→10%→5%
struct NavBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 34, style: .continuous)
            .fill(LinearGradient(colors: [glassW(0.19), glassW(0.10), glassW(0.05)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous)
                .strokeBorder(glassW(0.20), lineWidth: 1))
    }
}

/// 应用图块 bg_app_tile：圆角 24、白 18%→10%→7%
struct AppTileBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(LinearGradient(colors: [glassW(0.18), glassW(0.11), glassW(0.07)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(glassW(0.22), lineWidth: 1))
    }
}

/// 按下去缩到 0.955 再弹回，玻璃的“软”手感
struct SoftPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.955 : 1)
            .animation(.easeOut(duration: configuration.isPressed ? 0.09 : 0.18), value: configuration.isPressed)
    }
}

// MARK: - 玻璃弹窗

struct GlassDialogBox<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x101620).opacity(0.97), Color(hex: 0x05080D).opacity(0.97)],
                                         startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous)
                .strokeBorder(glassW(0.30), lineWidth: 1))
            .overlay(
                RoundedRectangle(cornerRadius: 31, style: .continuous)
                    .stroke(LinearGradient(colors: [glassW(0.18), glassW(0.05), .clear], startPoint: .top, endPoint: .bottom),
                            lineWidth: 1)
                    .padding(1)
                    .allowsHitTesting(false)
            )
            .shadow(color: .black.opacity(0.55), radius: 20, x: 0, y: 12)
    }
}

struct DialogTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 19, weight: .bold))
            .kerning(0.2)
            .foregroundColor(Color(hex: 0xF7F9FF))
    }
}

struct DialogMessage: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13.5))
            .lineSpacing(3)
            .foregroundColor(Color(hex: 0xDCE6F8))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)
    }
}

/// 弹窗按钮行：次要按钮蓝字，主要按钮深胶囊
struct DialogButtons: View {
    struct Item: Identifiable {
        let id = UUID()
        let title: String
        var primary: Bool = false
        var action: (() -> Void)?
    }

    let items: [Item]

    var body: some View {
        HStack(spacing: 2) {
            Spacer(minLength: 0)
            ForEach(items) { item in
                Button {
                    item.action?()
                } label: {
                    if item.primary {
                        Text(item.title)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(DarkPill())
                    } else {
                        Text(item.title)
                            .font(.system(size: 14))
                            .foregroundColor(Color(hex: 0x8FB5FF))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                    }
                }
                .buttonStyle(SoftPress())
            }
        }
        .padding(.top, 16)
    }
}

/// 弹窗里的输入框 glass_input
struct GlassInput: View {
    var placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var mono: Bool = false
    var center: Bool = false

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundColor(Color(hex: 0x7C879B)))
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .multilineTextAlignment(center ? .center : .leading)
            .font(.system(size: mono ? 20 : 15, weight: mono ? .bold : .regular, design: mono ? .monospaced : .default))
            .foregroundColor(Color(hex: 0xF7F9FF))
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(glassW(0.10))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(glassW(0.18), lineWidth: 1))
            )
    }
}

