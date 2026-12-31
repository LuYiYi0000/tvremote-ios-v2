import SwiftUI
import UIKit

// 键码（同安卓 TvRemoteClient 的常量）
enum Key {
    static let up = 19, down = 20, left = 21, right = 22, ok = 23
    static let back = 4, home = 3, menu = 82
    static let volUp = 24, volDown = 25, mute = 91, power = 26
    static let playPause = 85, rewind = 89, forward = 90
    static let sleep = 223
}

@MainActor
struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = TVStore()
    @StateObject private var theme = AppTheme()
    @Namespace private var navSpace

    var body: some View {
        ZStack {
            AppBackground(theme: theme)

            VStack(spacing: 0) {
                header
                pageArea
                navBar
            }

            if let toast = store.toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(theme.text)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color(hex: 0x101620).opacity(0.92)))
                        .overlay(Capsule().strokeBorder(glassW(0.18), lineWidth: 1))
                        .padding(.bottom, 110)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }

            DialogLayer(store: store)
        }
        .environmentObject(theme)
        .preferredColorScheme(.dark)
        .onAppear { store.bootstrap() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Diag.endSession() }
        }
    }

    // 顶栏：左「遥控器 + 设备名」，右状态胶囊（点开选设备）
    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("遥控器")
                    .font(.system(size: 26, weight: .bold))
                    .kerning(0.5)
                    .foregroundColor(theme.font)
                Text(store.deviceName)
                    .font(.system(size: 11))
                    .foregroundColor(theme.faint)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                store.openPicker()
            } label: {
                HStack(spacing: 6) {
                    Text(store.statusText)
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: 0xD8E1F0).blended(with: theme.font))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: 0x9BA7BC))
                }
                .padding(.horizontal, 14)
                .frame(height: 34)
                .frame(maxWidth: 190)
                .background(LightPill())
            }
            .buttonStyle(SoftPress())
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var pageArea: some View {
        Group {
            switch store.tab {
            case 0: RemotePage(store: store)
            case 1: AppsPage(store: store)
            case 2: DevicesPage(store: store)
            default: SettingsPage(store: store)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
        .animation(.easeOut(duration: 0.2), value: store.tab)
    }

    // 底部导航：66 高底板 + 会滑动的选中药丸
    private var navBar: some View {
        HStack(spacing: 0) {
            navItem(0, "遥控器", "av.remote")
            navItem(1, "应用", "square.grid.2x2")
            navItem(2, "设备", "tv")
            navItem(3, "设置", "gearshape")
        }
        .padding(8)
        .frame(height: 66)
        .background(NavBackground())
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private func navItem(_ index: Int, _ title: String, _ icon: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                store.go(index)
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .medium))
                Text(title)
                    .font(.system(size: 11))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundColor(store.tab == index ? .white : Color(hex: 0x9BA7BC))
            .background {
                if store.tab == index {
                    Capsule(style: .continuous)
                        .fill(LinearGradient(colors: [glassW(0.28), glassW(0.18), glassW(0.13)],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay(Capsule(style: .continuous).strokeBorder(glassW(0.35), lineWidth: 1))
                        .matchedGeometryEffect(id: "navSel", in: navSpace)
                        .padding(.horizontal, 4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SoftPress())
    }
}

// MARK: - 第 1 页：遥控

struct RemotePage: View {
    @EnvironmentObject var theme: AppTheme
    @ObservedObject var store: TVStore

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                DPad(store: store)

                HStack(spacing: 14) {
                    MiniCircle(icon: "arrow.clockwise") { store.reconnect() }
                    MiniCircle(icon: "keyboard") { store.openText() }
                }

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        WideKey(title: "返回") { store.sendKey(Key.back, label: "返回") }
                        WideKey(title: "主页") { store.sendKey(Key.home, label: "主页") }
                    }
                    HStack(spacing: 8) {
                        WideKey(title: "音量−") { store.sendKey(Key.volDown, label: "音量-") }
                        WideKey(title: "静音") { store.sendKey(Key.mute, label: "静音") }
                        WideKey(title: "音量＋") { store.sendKey(Key.volUp, label: "音量+") }
                    }
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 22)
            .padding(.top, 6)
            .padding(.bottom, 26)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

struct DPad: View {
    @EnvironmentObject var theme: AppTheme
    @ObservedObject var store: TVStore
    private let size: CGFloat = 246

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [glassW(0.22), glassW(0.10), glassW(0.04)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(LinearGradient(colors: [glassW(0.28), glassW(0.06), .clear],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            Circle().strokeBorder(glassW(0.10), lineWidth: 1).padding(2)

            arrow("chevron.up", code: Key.up, label: "上", dx: 0, dy: -(size / 2 - 38))
            arrow("chevron.down", code: Key.down, label: "下", dx: 0, dy: size / 2 - 38)
            arrow("chevron.left", code: Key.left, label: "左", dx: -(size / 2 - 38), dy: 0)
            arrow("chevron.right", code: Key.right, label: "右", dx: size / 2 - 38, dy: 0)

            Button {
                store.sendKey(Key.ok, label: "确定")
            } label: {
                ZStack {
                    Circle().fill(LinearGradient(colors: [glassW(0.33), glassW(0.18), glassW(0.10)],
                                                 startPoint: .top, endPoint: .bottom))
                    Circle().strokeBorder(glassW(0.30), lineWidth: 1)
                    Circle().stroke(LinearGradient(colors: [glassW(0.20), .clear], startPoint: .top, endPoint: .center),
                                    lineWidth: 1)
                        .padding(3)
                    Circle()
                        .fill(glassW(0.05))
                        .frame(width: 52, height: 52)
                }
                .frame(width: 104, height: 104)
                .contentShape(Circle())
            }
            .buttonStyle(SoftPress())
        }
        .frame(width: size, height: size)
    }

    private func arrow(_ icon: String, code: Int, label: String, dx: CGFloat, dy: CGFloat) -> some View {
        Button {
            store.sendKey(code, label: label)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .semibold))
                .foregroundColor(theme.text)
                .frame(width: 52, height: 52)
                .contentShape(Circle())
        }
        .buttonStyle(SoftPress())
        .offset(x: dx, y: dy)
    }
}

struct MiniCircle: View {
    @EnvironmentObject var theme: AppTheme
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(LinearGradient(colors: [glassW(0.20), glassW(0.08)],
                                             startPoint: .top, endPoint: .bottom))
                Circle().strokeBorder(glassW(0.24), lineWidth: 1)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(theme.text)
            }
            .frame(width: 46, height: 46)
            .contentShape(Circle())
        }
        .buttonStyle(SoftPress())
    }
}

struct WideKey: View {
    @EnvironmentObject var theme: AppTheme
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(theme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 60)
                .background(LightPill())
        }
        .buttonStyle(SoftPress())
    }
}

// MARK: - 第 2 页：应用

struct AppsPage: View {
    @EnvironmentObject var theme: AppTheme
    @ObservedObject var store: TVStore
    private let columns = [GridItem(.flexible(), spacing: 10),
                           GridItem(.flexible(), spacing: 10),
                           GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("应用")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(theme.font)
                Spacer()
                Button {
                    store.toastNow("正在刷新…")
                    store.loadApps()
                } label: {
                    Text("刷新")
                        .font(.system(size: 13))
                        .foregroundColor(theme.text)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(LightPill())
                }
                .buttonStyle(SoftPress())
            }

            Text(store.appsSubtitle)
                .font(.system(size: 11))
                .foregroundColor(theme.faint)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    if let tip = store.appsTip {
                        Text(tip)
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .foregroundColor(Color(hex: 0xFFC98A))
                            .padding(.top, 24)
                            .padding(.horizontal, 4)
                    } else if store.appsLoading {
                        Text("正在读取\(store.typeWord)上的应用…")
                            .font(.system(size: 13))
                            .foregroundColor(Color(hex: 0x9AA6BB).blended(with: theme.font))
                            .padding(.top, 18)
                            .padding(.horizontal, 4)
                    } else if store.apps.isEmpty {
                        Text("这里会列出\(store.typeWord)上真实安装的应用\n图标直接取自对方本机")
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .foregroundColor(theme.faint)
                            .padding(.top, 26)
                            .padding(.horizontal, 4)
                    } else {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(store.apps) { app in
                                AppTile(app: app, image: store.icons[app.pkg]) {
                                    store.launch(app)
                                }
                            }
                        }
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }
}

struct AppTile: View {
    let app: AgentApp
    let image: UIImage?
    let action: () -> Void

    private static let palette: [Color] = [
        Color(hex: 0x5B8DEF), Color(hex: 0xEF6C6C), Color(hex: 0x39B54A),
        Color(hex: 0xF09A3E), Color(hex: 0x8E6CEF), Color(hex: 0x29B6C6),
    ]

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                if let image = image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 46, height: 46)
                } else {
                    ZStack {
                        Circle().fill(Self.palette[abs(app.label.hashValue) % Self.palette.count])
                        Text(String(app.label.prefix(1)))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .frame(width: 46, height: 46)
                }

                Text(app.label)
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: 0xDCE6F8))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 6)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
            .background(AppTileBackground())
        }
        .buttonStyle(SoftPress())
    }
}

// MARK: - 第 3 页：设备

struct DevicesPage: View {
    @EnvironmentObject var theme: AppTheme
    @ObservedObject var store: TVStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("局域网设备")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(theme.font)
                Spacer()
                Button {
                    store.scanDevices()
                } label: {
                    Text(store.scanning ? "搜索中…" : "重新搜索")
                        .font(.system(size: 13))
                        .foregroundColor(theme.text)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(LightPill())
                }
                .buttonStyle(SoftPress())
                .disabled(store.scanning)
            }

            Text(store.scanText)
                .font(.system(size: 11))
                .foregroundColor(theme.faint)

            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 10) {
                    ForEach(store.devices) { device in
                        DeviceCard(store: store, device: device)
                    }

                    if store.devices.isEmpty && !store.scanning {
                        Text("没搜到设备：确认手机和其它设备连的是同一个 Wi-Fi")
                            .font(.system(size: 13))
                            .foregroundColor(theme.faint)
                            .padding(.top, 30)
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }
}

struct DeviceCard: View {
    @EnvironmentObject var theme: AppTheme
    @ObservedObject var store: TVStore
    let device: LanDevice

    private var isSelected: Bool { store.selected?.ip == device.ip }

    private var addrText: String {
        var out = device.typeLabel + " · IP " + device.ip
        if device.port > 0 { out += ":" + String(device.port) }
        if !device.online { out += "  ·  离线" }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: device.typeIcon)
                    .font(.system(size: 19, weight: .regular))
                    .foregroundColor(theme.text)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 2) {
                    Text(store.displayName(device))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(device.online ? theme.font : theme.faint)
                    Text(addrText)
                        .font(.system(size: 11))
                        .foregroundColor(theme.faint)
                    Text("MAC " + device.macText)
                        .font(.system(size: 11))
                        .foregroundColor(theme.faint)
                        .padding(.top, 2)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if device.online {
                        store.select(device)
                    } else {
                        store.toastNow(store.displayName(device) + " 现在不在线")
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)

            TimelineView(.periodic(from: .now, by: 1)) { _ in
                HStack(spacing: 10) {
                    SmallPill(title: "改名") { store.openRename(device) }
                    SmallPill(title: "重启") { store.power(device, action: "reboot") }
                    SmallPill(title: "关机", danger: true) { store.power(device, action: "shutdown") }
                    TimerPill(store: store, device: device)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 14)
            }
        }
        .background(GlassPanel())
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(glassW(isSelected ? 0.38 : 0), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

struct SmallPill: View {
    @EnvironmentObject var theme: AppTheme
    let title: String
    var danger: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(danger ? Color(hex: 0xFFB4B4) : theme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(danger ? AnyView(DangerPill()) : AnyView(LightPill()))
        }
        .buttonStyle(SoftPress())
    }
}

struct TimerPill: View {
    @ObservedObject var store: TVStore
    let device: LanDevice

    var body: some View {
        let at = store.fireDate(for: device)
        let active = at != nil && at! > Date()
        let label = active ? "取消定时" : "定时"
        Button {
            store.openTimer(device)
        } label: {
            Text(label)
                .font(.system(size: 13))
                .foregroundColor(active ? Color(hex: 0xFFD9A3) : Color(hex: 0xDCE6F8))
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(LightPill())
                .opacity(device.online ? 1 : 0.35)
        }
        .buttonStyle(SoftPress())
    }
}

// MARK: - 第 4 页：设置

struct SettingsPage: View {
    @EnvironmentObject var theme: AppTheme
    @ObservedObject var store: TVStore

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                Text("设置")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(theme.font)

                VStack(spacing: 0) {
                    soundRow
                    separator
                    valueRow("页面背景", value: theme.bgSummary) { store.openBackground() }
                    separator
                    valueRow("字体颜色", value: theme.fontSummary) { store.openFont() }
                    separator
                    valueRow("查看日志", value: "") { store.openLogs() }
                    separator
                    valueRow("导出日志", value: "文件 App") { store.exportLogs() }
                    separator
                    valueRow("设备信息", value: "重新配对") { store.openInfo() }
                    separator
                    valueRow("关于", value: "v2.6") { store.openAbout() }
                }
                .background(GlassPanel())

                Text("电源")
                    .font(.system(size: 12))
                    .foregroundColor(theme.faint)
                    .padding(.top, 4)

                Button {
                    store.openShutdownConfirm()
                } label: {
                    Text("关机")
                        .font(.system(size: 15))
                        .foregroundColor(Color(hex: 0xFFB4B4))
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(DangerPill())
                }
                .buttonStyle(SoftPress())
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 26)
        }
    }

    private var separator: some View {
        Rectangle()
            .fill(glassW(0.06))
            .frame(height: 1)
            .padding(.leading, 16)
    }

    private var soundRow: some View {
        HStack {
            Text("按键声音")
                .font(.system(size: 15))
                .foregroundColor(theme.text)
            Spacer()
            Button {
                store.toggleSound()
            } label: {
                Text(store.soundOn ? "开" : "关")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(store.soundOn ? .white : Color(hex: 0x9BA7BC))
                    .frame(width: 62, height: 34)
                    .background(store.soundOn ? AnyView(DarkPill()) : AnyView(LightPill()))
            }
            .buttonStyle(SoftPress())
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
    }

    private func valueRow(_ title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(theme.text)
                Spacer(minLength: 8)
                if !value.isEmpty {
                    Text(value)
                        .font(.system(size: 14))
                        .foregroundColor(theme.faint)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(hex: 0x8E9AB0))
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(SoftPress())
    }
}

// MARK: - 弹窗层

struct DialogLayer: View {
    @ObservedObject var store: TVStore

    var body: some View {
        ZStack {
            if let kind = store.dialog {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .onTapGesture { store.closeDialog() }

                ScrollView(showsIndicators: false) {
                    dialogBody(kind)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 34)
                }
                .scrollBounceBehavior(.basedOnSize)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: store.dialog)
    }

    @ViewBuilder
    private func dialogBody(_ kind: PanelDialog) -> some View {
        switch kind {
        case .pair: PairDialog(store: store)
        case .text: TextDialog(store: store)
        case .info: InfoDialog(store: store)
        case .about: AboutDialog(store: store)
        case .logs: LogsDialog(store: store)
        case .background: BackgroundDialog(store: store)
        case .font: FontDialog(store: store)
        case .shutdown: ShutdownDialog(store: store)
        case .rename: RenameDialog(store: store)
        case .timer: TimerDialog(store: store)
        case .picker: PickerDialog(store: store)
        }
    }
}

// 连接设备
struct PickerDialog: View {
    @EnvironmentObject var theme: AppTheme
    @ObservedObject var store: TVStore

    private var statusText: String {
        guard let sel = store.selected else { return "还没连设备 · 下面选一台，或手动输入 IP" }
        let head = store.tvOnline ? "已连接：" : "未连接："
        return head + store.deviceName + "（" + sel.ip + "）"
    }

    var body: some View {
        GlassDialogBox {
            DialogTitle(text: "连接设备")

            Text(statusText)
                .font(.system(size: 12))
                .foregroundColor(theme.sub)
                .padding(.top, 8)
                .padding(.bottom, 10)

            if store.manualMode {
                GlassInput(placeholder: "例如 192.168.31.177", text: $store.manualIP, keyboard: .decimalPad, mono: true, center: true)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(store.devices) { device in
                            pickerRow(device)
                        }
                        if store.devices.isEmpty {
                            Text(store.scanning ? "正在扫描同一个 Wi-Fi 下的设备…" : "没扫到设备：确认对方开着，手机和它在一个 Wi-Fi")
                                .font(.system(size: 12))
                                .foregroundColor(theme.sub)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }

            DialogButtons(items: buttons)
        }
    }

    private var buttons: [DialogButtons.Item] {
        if store.manualMode {
            return [
                .init(title: "取消", action: { store.manualMode = false }),
                .init(title: "连接", primary: true, action: { store.selectManual() }),
            ]
        }
        return [
            .init(title: "手动输入 IP", action: { store.manualMode = true }),
            .init(title: "重新扫描", action: { store.scanDevices() }),
            .init(title: "关闭", primary: true, action: { store.closeDialog() }),
        ]
    }

    private func pickerRow(_ device: LanDevice) -> some View {
        let live = store.selected?.ip == device.ip && (device.online || store.tvOnline)
        return Button {
            if !device.online {
                store.toastNow(store.displayName(device) + " 现在不在线")
                return
            }
            store.select(device)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: device.typeIcon)
                    .font(.system(size: 17))
                    .foregroundColor(theme.text)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.displayName(device))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color(hex: 0xF7F9FF))
                    Text(device.typeLabel + " · " + device.ip)
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: 0x8E9AB0))
                }
                Spacer(minLength: 4)
                Text(live ? "已连接" : (device.online ? "连接" : "离线"))
                    .font(.system(size: 12))
                    .foregroundColor(live ? Color(hex: 0x8FE3C9) : (device.online ? Color(hex: 0xDCE6F8) : Color(hex: 0x8A93A6)))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(LightPill())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(GlassPanel())
        }
        .buttonStyle(SoftPress())
    }
}

struct PairDialog: View {
    @ObservedObject var store: TVStore

    var body: some View {
        GlassDialogBox {
            DialogTitle(text: "输入电视上的配对码")
            DialogMessage(text: "电视屏幕会显示 6 位十六进制码，例如 A1B2C3")
            GlassInput(placeholder: "A1B2C3", text: $store.codeInput, mono: true, center: true)
                .padding(.top, 12)
            DialogButtons(items: [
                .init(title: "取消", action: { store.cancelPairing() }),
                .init(title: "提交", primary: true, action: { store.submitCode() }),
            ])
        }
    }
}

struct TextDialog: View {
    @ObservedObject var store: TVStore

    var body: some View {
        GlassDialogBox {
            DialogTitle(text: "文字输入")
            DialogMessage(text: "内容会直接送进电视的输入框")
            GlassInput(placeholder: "要输入到电视的文字", text: $store.textInput)
                .padding(.top, 12)
            DialogButtons(items: [
                .init(title: "取消", action: { store.closeDialog() }),
                .init(title: "发送", primary: true, action: { store.sendText() }),
            ])
        }
    }
}

struct InfoDialog: View {
    @ObservedObject var store: TVStore

    var body: some View {
        GlassDialogBox {
            DialogTitle(text: "设备信息")
            DialogMessage(text: store.infoText)
            DialogButtons(items: [
                .init(title: "改名", action: {
                    if let device = store.selected { store.openRename(device) }
                }),
                .init(title: "重新配对", action: { store.repaire() }),
                .init(title: "重新连接", primary: true, action: {
                    store.closeDialog()
                    store.reconnect()
                }),
            ])
        }
    }
}

struct AboutDialog: View {
    @ObservedObject var store: TVStore

    var body: some View {
        GlassDialogBox {
            DialogTitle(text: "关于")
            DialogMessage(text: store.aboutText)
            DialogButtons(items: [
                .init(title: "复制信息", action: {
                    UIPasteboard.general.string = store.aboutText
                    store.toastNow("已复制版本信息")
                }),
                .init(title: "关闭", primary: true, action: { store.closeDialog() }),
            ])
        }
    }
}

struct LogsDialog: View {
    @EnvironmentObject var theme: AppTheme
    @ObservedObject var store: TVStore

    var body: some View {
        GlassDialogBox {
            DialogTitle(text: "诊断日志 v2.6")
            DialogMessage(text: "最近 \(min(store.logs.count, 400)) 条事件，可复制或分享")

            ScrollView(showsIndicators: true) {
                Text(store.logText.isEmpty ? "暂无日志" : store.logText)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(Color(hex: 0xB6C1D4))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(4)
            }
            .frame(height: 300)
            .padding(.top, 12)

            DialogButtons(items: [
                .init(title: "复制全部", action: {
                    UIPasteboard.general.string = store.logText
                    store.toastNow("日志已复制")
                }),
                .init(title: "重连", action: {
                    store.closeDialog()
                    store.reconnect()
                }),
                .init(title: "关闭", primary: true, action: { store.closeDialog() }),
            ])
        }
    }
}

struct ShutdownDialog: View {
    @ObservedObject var store: TVStore

    var body: some View {
        GlassDialogBox {
            DialogTitle(text: "关机")
            DialogMessage(text: "会给「\(store.deviceName)」发关机指令。")
            DialogButtons(items: [
                .init(title: "取消", action: { store.closeDialog() }),
                .init(title: "关机", primary: true, action: { store.shutdownSelected() }),
            ])
        }
    }
}

struct RenameDialog: View {
    @ObservedObject var store: TVStore

    var body: some View {
        GlassDialogBox {
            DialogTitle(text: "修改设备名字")
            DialogMessage(text: (store.renameTarget?.mac.isEmpty == false)
                          ? "名字绑定 MAC：这台设备以后换了 IP，名字还是这个。"
                          : "这台设备没报 MAC，只能先按 IP 记住（换 IP 名字会丢）。")
            GlassInput(placeholder: "给这台设备起个名字，比如 客厅电视", text: $store.renameText)
                .padding(.top, 12)
            DialogButtons(items: [
                .init(title: "恢复默认", action: { store.resetName() }),
                .init(title: "取消", action: { store.closeDialog() }),
                .init(title: "保存", primary: true, action: { store.saveRename() }),
            ])
        }
    }
}

struct BackgroundDialog: View {
    @EnvironmentObject var theme: AppTheme
    @ObservedObject var store: TVStore

    var body: some View {
        GlassDialogBox {
            DialogTitle(text: "页面背景")

            HStack(spacing: 10) {
                modePill("纯色", selected: theme.mode == .solid) {
                    theme.setMode(.solid)
                }
                modePill("渐变", selected: theme.mode == .gradient) {
                    theme.setMode(.gradient)
                }
                Spacer()
            }
            .padding(.top, 12)

            sectionLabel(theme.mode == .gradient ? "上边颜色" : "背景颜色（默认纯黑）")
            swatches(AppTheme.bgPalette, current: theme.bg1Raw) { theme.setBg1($0) }

            if theme.mode == .gradient {
                sectionLabel("下边颜色")
                swatches(AppTheme.bgPalette, current: theme.bg2Raw) { theme.setBg2($0) }
            }

            DialogButtons(items: [
                .init(title: "完成", primary: true, action: { store.closeDialog() }),
            ])
        }
    }

    private func modePill(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(selected ? .white : Color(hex: 0x9BA7BC))
                .frame(width: 84, height: 38)
                .background(selected ? AnyView(DarkPill()) : AnyView(LightPill()))
        }
        .buttonStyle(SoftPress())
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundColor(Color(hex: 0x8E9AB0))
            .padding(.top, 14)
            .padding(.bottom, 10)
    }

    private func swatches(_ colors: [UInt32], current: UInt32, onPick: @escaping (UInt32) -> Void) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(38), spacing: 10), count: 6), spacing: 10) {
            ForEach(colors, id: \.self) { color in
                Button { onPick(color) } label: {
                    Circle()
                        .fill(Color(hex: color))
                        .frame(width: 38, height: 38)
                        .overlay(Circle().strokeBorder(ringColor(color, selected: color == current),
                                                       lineWidth: color == current ? 3 : 1))
                }
                .buttonStyle(SoftPress())
            }
        }
    }

    private func ringColor(_ color: UInt32, selected: Bool) -> Color {
        let r = Double((color >> 16) & 0xFF) / 255
        let g = Double((color >> 8) & 0xFF) / 255
        let b = Double(color & 0xFF) / 255
        let luma = 0.299 * r + 0.587 * g + 0.114 * b
        if selected { return luma > 0.62 ? Color(hex: 0x3D6BFF) : .white }
        return .white.opacity(luma > 0.62 ? 0.40 : 0.20)
    }
}

struct FontDialog: View {
    @EnvironmentObject var theme: AppTheme
    @ObservedObject var store: TVStore

    var body: some View {
        GlassDialogBox {
            DialogTitle(text: "字体颜色")

            Text("示例文字 Aa 123  遥控器 · 应用 · 设备")
                .font(.system(size: 15))
                .foregroundColor(theme.font)
                .padding(.top, 4)
                .padding(.bottom, 12)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(38), spacing: 10), count: 6), spacing: 10) {
                ForEach(AppTheme.fontPalette, id: \.self) { color in
                    Button { theme.setFont(color) } label: {
                        Circle()
                            .fill(Color(hex: color))
                            .frame(width: 38, height: 38)
                            .overlay(Circle().strokeBorder(ring(color, selected: color == theme.fontRaw),
                                                           lineWidth: color == theme.fontRaw ? 3 : 1))
                    }
                    .buttonStyle(SoftPress())
                }
            }

            DialogButtons(items: [
                .init(title: "完成", primary: true, action: { theme.objectWillChange.send() }),
            ])
        }
    }

    private func ring(_ color: UInt32, selected: Bool) -> Color {
        let r = Double((color >> 16) & 0xFF) / 255
        let g = Double((color >> 8) & 0xFF) / 255
        let b = Double(color & 0xFF) / 255
        let luma = 0.299 * r + 0.587 * g + 0.114 * b
        if selected { return luma > 0.62 ? Color(hex: 0x3D6BFF) : .white }
        return .white.opacity(luma > 0.62 ? 0.40 : 0.20)
    }
}

struct TimerDialog: View {
    @EnvironmentObject var theme: AppTheme
    @ObservedObject var store: TVStore
    @State private var progress: Double = 37

    private var device: LanDevice? { store.timerDevice }
    private var minutes: Int { Self.minutesOf(progress) }

    var body: some View {
        GlassDialogBox {
            DialogTitle(text: "定时关机 · " + (device.map { store.displayName($0) } ?? "设备"))

            if let device = device, let at = store.fireDate(for: device), at > Date() {
                DialogMessage(text: "已经定在 " + TVStore.hhmm(at) + " 关机")
            } else {
                DialogMessage(text: "到点自动给这台设备断电关机")
            }

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    preset(15, "15 分钟")
                    preset(30, "30 分钟")
                }
                HStack(spacing: 8) {
                    preset(60, "1 小时")
                    preset(120, "2 小时")
                }
            }
            .padding(.top, 14)

            HStack {
                Text("自定义")
                    .font(.system(size: 13))
                    .foregroundColor(Color(hex: 0xAFBACD))
                Spacer()
                Text(Self.label(minutes))
                    .font(.system(size: 15))
                    .foregroundColor(Color(hex: 0xEAF1FF))
            }
            .padding(.top, 16)

            Slider(value: $progress, in: 0...100)
                .tint(Color(hex: 0x8FB4FF))
                .padding(.top, 4)

            Text("约 " + TVStore.hhmm(Date().addingTimeInterval(Double(minutes) * 60)) + " 关机")
                .font(.system(size: 12))
                .foregroundColor(theme.faint)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let device = device, let at = store.fireDate(for: device), at > Date() {
                Button {
                    store.cancelTimer(device)
                } label: {
                    Text("取消定时")
                        .font(.system(size: 13))
                        .foregroundColor(Color(hex: 0xFFB4B4))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(DangerPill())
                }
                .buttonStyle(SoftPress())
                .padding(.top, 12)
            }

            DialogButtons(items: [
                .init(title: "关闭", primary: true, action: { store.closeDialog() }),
            ])
        }
    }

    private func preset(_ value: Int, _ title: String) -> some View {
        Button {
            if let device = device { store.scheduleShutdown(device, minutes: value) }
        } label: {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(theme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(LightPill())
        }
        .buttonStyle(SoftPress())
    }

    /// 5 分钟起步，指数增长到 12 小时（同安卓 customMinutesOf）
    static func minutesOf(_ progress: Double) -> Int {
        let value = 5 * pow(144.0, max(0, min(100, progress)) / 100.0)
        var rounded = Int(value.rounded())
        if rounded > 60 { rounded = Int((Double(rounded) / 5.0).rounded()) * 5 }
        return min(720, max(5, rounded))
    }

    static func label(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) 分钟" }
        if minutes % 60 == 0 { return "\(minutes / 60) 小时" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分"
    }
}
