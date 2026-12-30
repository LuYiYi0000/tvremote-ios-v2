import SwiftUI
import UIKit

// 常用键码
enum Key {
    static let up = 19, down = 20, left = 21, right = 22, ok = 23
    static let back = 4, home = 3, menu = 82
    static let volUp = 24, volDown = 25, mute = 91, power = 26
    static let playPause = 85, rewind = 89, forward = 90
}

struct RootView: View {
    @StateObject private var store = TVStore()
    @State private var showLogs = false
    @Namespace private var navNamespace

    var body: some View {
        ZStack {
            Background()
            VStack(spacing: 0) {
                header
                Group {
                    switch store.tab {
                    case 0: RemotePage(store: store)
                    case 1: AppsPage(store: store)
                    case 2: DevicesPage(store: store)
                    default: SettingsPage(store: store, showLogs: $showLogs)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomNav
            }
            if let toast = store.toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 108)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { store.bootstrap() }
        .sheet(isPresented: $store.codePrompt) { CodeSheet(store: store) }
        .sheet(isPresented: $store.textPrompt) { TextSheet(store: store) }
        .sheet(isPresented: $showLogs) { LogSheet(store: store) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { store.tab = 2 }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: store.selected?.typeIcon ?? "tv")
                        .font(.system(size: 13, weight: .semibold))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(store.selected?.title ?? "未连接 · 点这里选设备")
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                        Text(store.statusText)
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.5))
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.4))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule().stroke(store.statusReady ? Color.green.opacity(0.5) : Color.white.opacity(0.08), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                store.reconnect()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(9)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var bottomNav: some View {
        HStack(spacing: 4) {
            navItem(0, "遥控", "av.remote")
            navItem(1, "应用", "square.grid.2x2")
            navItem(2, "设备", "tv")
            navItem(3, "设置", "gearshape")
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 1))
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
    }

    private func navItem(_ index: Int, _ title: String, _ icon: String) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.22)) { store.tab = index }
            if index == 1 { store.loadApps() }
            if index == 2 { store.scanDevices() }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background {
                if store.tab == index {
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                        .matchedGeometryEffect(id: "navPill", in: navNamespace)
                }
            }
            .foregroundColor(store.tab == index ? .white : .white.opacity(0.45))
        }
        .buttonStyle(.plain)
    }
}

struct Background: View {
    @State private var breathe = false

    var body: some View {
        ZStack {
            Color.black
            Circle()
                .fill(RadialGradient(colors: [Color.blue.opacity(0.42), .clear],
                                     center: .center, startRadius: 4, endRadius: 300))
                .frame(width: 560, height: 560)
                .offset(x: -140, y: -300)
                .blur(radius: 60)
                .scaleEffect(breathe ? 1.1 : 0.9)
            Circle()
                .fill(RadialGradient(colors: [Color.purple.opacity(0.38), .clear],
                                     center: .center, startRadius: 4, endRadius: 280))
                .frame(width: 520, height: 520)
                .offset(x: 150, y: 320)
                .blur(radius: 70)
                .scaleEffect(breathe ? 0.92 : 1.08)
        }
        .animation(.easeInOut(duration: 6).repeatForever(autoreverses: true), value: breathe)
        .onAppear { breathe = true }
        .ignoresSafeArea()
    }
}

// MARK: - 第 1 页：遥控

struct RemotePage: View {
    @ObservedObject var store: TVStore

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 4)

            VStack(spacing: 8) {
                CircleKey(icon: "chevron.up", size: 72) { store.sendKey(Key.up, label: "上") }
                HStack(spacing: 8) {
                    CircleKey(icon: "chevron.left", size: 72) { store.sendKey(Key.left, label: "左") }
                    CircleKey(icon: "circle.fill", size: 90, primary: true) { store.sendKey(Key.ok, label: "确定") }
                    CircleKey(icon: "chevron.right", size: 72) { store.sendKey(Key.right, label: "右") }
                }
                CircleKey(icon: "chevron.down", size: 72) { store.sendKey(Key.down, label: "下") }
            }

            Spacer(minLength: 12)

            HStack(spacing: 16) {
                RoundKey(title: "返回", icon: "arrow.uturn.backward") { store.sendKey(Key.back, label: "返回") }
                RoundKey(title: "主页", icon: "house") { store.sendKey(Key.home, label: "主页") }
                RoundKey(title: "菜单", icon: "line.3.horizontal") { store.sendKey(Key.menu, label: "菜单") }
                RoundKey(title: "文字", icon: "keyboard") { store.textPrompt = true }
            }

            HStack(spacing: 16) {
                RoundKey(title: "音量-", icon: "speaker.minus") { store.sendKey(Key.volDown, label: "音量-") }
                RoundKey(title: "静音", icon: "speaker.slash") { store.sendKey(Key.mute, label: "静音") }
                RoundKey(title: "音量+", icon: "speaker.plus") { store.sendKey(Key.volUp, label: "音量+") }
                RoundKey(title: "播放", icon: "playpause") { store.sendKey(Key.playPause, label: "播放/暂停") }
            }
            .padding(.top, 12)

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
    }
}

struct CircleKey: View {
    let icon: String
    let size: CGFloat
    var primary: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(primary
                          ? AnyShapeStyle(LinearGradient(colors: [.blue.opacity(0.9), .purple.opacity(0.9)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(.ultraThinMaterial))
                    .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 0.8))
                Image(systemName: icon)
                    .font(.system(size: primary ? 26 : 22, weight: .semibold))
                    .foregroundColor(.white.opacity(primary ? 0.95 : 0.85))
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
    }
}

struct RoundKey: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                Text(title)
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.5))
            }
            .frame(width: 66, height: 66)
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 0.8))
            .foregroundColor(.white.opacity(0.9))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 第 2 页：电视应用

struct AppsPage: View {
    @ObservedObject var store: TVStore
    private let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(store.selected.map { "\($0.title) 的应用" } ?? "未连接设备")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.6))
                Spacer()
                Button {
                    store.loadApps()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text("刷新")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)

            if store.appsLoading {
                Spacer()
                ProgressView().tint(.white)
                Text("正在读取设备上的应用…")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.5))
                    .padding(.top, 8)
                Spacer()
            } else if let tip = store.appsTip {
                Spacer()
                Text(tip)
                    .font(.system(size: 13))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white.opacity(0.55))
                    .padding(.horizontal, 36)
                Spacer()
            } else if store.apps.isEmpty {
                Spacer()
                Text("这里会列出设备上真实安装的应用\n图标直接取自设备本机")
                    .font(.system(size: 13))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white.opacity(0.4))
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(store.apps) { app in
                            AppTile(app: app, image: store.icons[app.pkg]) {
                                store.launch(app)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                }
            }
        }
        .onAppear { store.loadApps() }
    }
}

struct AppTile: View {
    let app: AgentApp
    let image: UIImage?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(.ultraThinMaterial)
                    if let image = image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(8)
                    } else {
                        Text(String(app.label.prefix(1)))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.white.opacity(0.6))
                    }
                }
                .frame(width: 66, height: 66)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.1), lineWidth: 0.8))

                Text(app.label)
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.7))
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 第 3 页：设备

struct DevicesPage: View {
    @ObservedObject var store: TVStore

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        store.scanDevices()
                    } label: {
                        Label(store.scanning ? "扫描中…" : "扫描局域网", systemImage: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.scanning)

                    Button {
                        store.showManual = true
                    } label: {
                        Label("手填 IP", systemImage: "keyboard")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.vertical, 12)
                            .padding(.horizontal, 14)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                if !store.scanText.isEmpty {
                    Text(store.scanText)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.45))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                }

                ForEach(store.devices) { device in
                    DeviceRow(device: device, selected: store.selected?.ip == device.ip) {
                        store.select(device)
                    }
                    .padding(.horizontal, 16)
                }

                if store.devices.isEmpty && !store.scanning {
                    Text("还没发现设备\n确认电视和手机在同一 Wi-Fi，然后点扫描")
                        .font(.system(size: 13))
                        .multilineTextAlignment(.center)
                        .foregroundColor(.white.opacity(0.4))
                        .padding(.top, 30)
                }

                if let device = store.selected {
                    VStack(spacing: 10) {
                        Text("「\(device.title)」的控制")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.5))
                        HStack(spacing: 12) {
                            powerButton("关机", "power", danger: true) { store.power("shutdown") }
                            powerButton("重启", "arrow.triangle.2.circlepath", danger: false) { store.power("reboot") }
                        }
                    }
                    .padding(.top, 16)
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .sheet(isPresented: $store.showManual) {
            ManualIPSheet(store: store)
        }
    }

    private func powerButton(_ title: String, _ icon: String, danger: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.system(size: 13, weight: .semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .foregroundColor(danger ? Color(red: 1, green: 0.45, blue: 0.45) : .white.opacity(0.85))
        }
        .buttonStyle(.plain)
    }
}

struct DeviceRow: View {
    let device: LanDevice
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(.ultraThinMaterial)
                    Image(systemName: device.typeIcon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(device.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white.opacity(0.92))
                        Text(device.typeLabel)
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.1), in: Capsule())
                            .foregroundColor(.white.opacity(0.6))
                    }
                    Text("\(device.ip)\(device.mac.isEmpty ? "" : "   \(device.mac)")")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white.opacity(0.45))
                    if !device.ports.isEmpty {
                        Text("端口 " + device.ports.map { String($0) }.joined(separator: "/"))
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.35))
                    }
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(selected ? .green : .white.opacity(0.3))
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(selected ? 0.25 : 0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct ManualIPSheet: View {
    @ObservedObject var store: TVStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Text("手动指定设备 IP")
                .font(.system(size: 18, weight: .semibold))
            TextField("192.168.1.10", text: $store.manualIP)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .font(.system(size: 20, design: .monospaced))
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            Button {
                store.selectManual()
                dismiss()
            } label: {
                Text("用这台")
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing),
                                in: RoundedRectangle(cornerRadius: 14))
            }
            .tint(.white)
        }
        .padding(20)
        .presentationDetents([.height(260)])
    }
}

// MARK: - 第 4 页：设置

struct SettingsPage: View {
    @ObservedObject var store: TVStore
    @Binding var showLogs: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let device = store.selected {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(device.title)
                            .font(.system(size: 16, weight: .semibold))
                        Text("\(device.ip)\(device.mac.isEmpty ? "" : "  ·  \(device.mac)")")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.white.opacity(0.45))
                        if let info = store.info, info.ok {
                            Text("助手 v\(info.ver)  ·  overlay=\(info.overlay ? "已授权" : "未授权")")
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.45))
                        }
                        if !store.deviceModel.isEmpty {
                            Text(store.deviceModel)
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.45))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 16)
                }

                SettingRow(title: "按键声音", value: store.soundOn ? "开" : "关") {
                    store.toggleSound()
                }
                SettingRow(title: "刷新设备名片", value: "读取 /ping") {
                    store.refreshInfo()
                }
                SettingRow(title: "诊断日志", value: "\(store.logs.count) 行") {
                    showLogs = true
                }
                SettingRow(title: "关机（断电）", value: "→", danger: true) {
                    store.power("shutdown")
                }

                Text("电视遥控器 v0.2 · 协议同 Android 版（6467 配对 / 6466 遥控 / 8765 助手 / 8767 发现）")
                    .font(.system(size: 10))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white.opacity(0.3))
                    .padding(.top, 18)
                    .padding(.horizontal, 24)
            }
            .padding(.top, 6)
            .padding(.bottom, 20)
        }
    }
}

struct SettingRow: View {
    let title: String
    let value: String
    var danger: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(danger ? Color(red: 1, green: 0.45, blue: 0.45) : .white.opacity(0.9))
                Spacer()
                Text(value)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.4))
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.25))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 弹窗

struct CodeSheet: View {
    @ObservedObject var store: TVStore

    var body: some View {
        VStack(spacing: 16) {
            Text("输入电视上的配对码")
                .font(.system(size: 19, weight: .semibold))
            Text("电视屏幕会显示 6 位十六进制码，例如 A1B2C3")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            TextField("A1B2C3", text: $store.codeInput)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .multilineTextAlignment(.center)
                .font(.system(size: 28, weight: .bold, design: .monospaced))
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            HStack(spacing: 10) {
                Button("取消") { store.cancelPairing() }
                    .font(.system(size: 14, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .tint(.white)
                Button("提交") { store.submitCode() }
                    .font(.system(size: 14, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing),
                                in: RoundedRectangle(cornerRadius: 12))
                    .tint(.white)
            }
        }
        .padding(20)
        .presentationDetents([.height(310)])
    }
}

struct TextSheet: View {
    @ObservedObject var store: TVStore

    var body: some View {
        VStack(spacing: 14) {
            Text("文字输入")
                .font(.system(size: 18, weight: .semibold))
            Text("内容会直接送进电视的输入框")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            TextField("要输入到电视的文字", text: $store.textInput)
                .padding(13)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 10) {
                Button("取消") { store.textPrompt = false }
                    .font(.system(size: 14, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .tint(.white)
                Button("发送") { store.sendText() }
                    .font(.system(size: 14, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing),
                                in: RoundedRectangle(cornerRadius: 12))
                    .tint(.white)
            }
        }
        .padding(20)
        .presentationDetents([.height(250)])
    }
}

struct LogSheet: View {
    @ObservedObject var store: TVStore
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(store.logText)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .textSelection(.enabled)
            }
            .background(Color.black)
            .navigationTitle("诊断日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(copied ? "已复制" : "复制全部") {
                        UIPasteboard.general.string = store.logText
                        copied = true
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
