import Foundation
import SwiftUI
import UIKit
import AudioToolbox

@MainActor
final class TVStore: ObservableObject {
    // 界面状态
    @Published var tab = 0
    @Published var devices: [LanDevice] = []
    @Published var scanning = false
    @Published var scanText = ""
    @Published var selected: LanDevice?
    @Published var statusText = "未连接"
    @Published var statusReady = false
    @Published var deviceModel = ""
    @Published var tvOnline = false
    @Published var apps: [AgentApp] = []
    @Published var icons: [String: UIImage] = [:]
    @Published var appsLoading = false
    @Published var appsTip: String?
    @Published var info: AgentInfo?
    @Published var logs: [String] = []
    @Published var codePrompt = false
    @Published var codeInput = ""
    @Published var textPrompt = false
    @Published var textInput = ""
    @Published var toast: String?
    @Published var soundOn = true
    @Published var showManual = false
    @Published var manualIP = ""

    private var client: RemoteClient?
    private var pairing: PairingClient?
    private var identity: SecIdentity?
    private var connecting = false
    private var retry = 0
    private var probeRetry = 0
    private let maxRetry = 3

    private var savedIP: String { UserDefaults.standard.string(forKey: "lastIp") ?? "" }
    private var savedName: String { UserDefaults.standard.string(forKey: "lastName") ?? "" }
    private var savedType: String { UserDefaults.standard.string(forKey: "lastType") ?? "tv" }

    init() {
        soundOn = UserDefaults.standard.object(forKey: "sound") as? Bool ?? true
        if !savedIP.isEmpty {
            selected = LanDevice(ip: savedIP, name: savedName, type: savedType)
        }
        log("启动，本机网段候选 \(Discovery.candidates().count) 个地址")
    }

    // MARK: - 日志 / 提示

    func log(_ text: String) {
        let stamp = Self.formatter.string(from: Date())
        logs.append("[\(stamp)] \(text)")
        if logs.count > 500 { logs.removeFirst(logs.count - 500) }
    }

    func toastNow(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.toast == text { self?.toast = nil }
        }
    }

    func click() {
        if soundOn { AudioServicesPlaySystemSound(1104) }
    }

    func toggleSound() {
        soundOn.toggle()
        UserDefaults.standard.set(soundOn, forKey: "sound")
        if soundOn { AudioServicesPlaySystemSound(1104) }
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var logText: String { logs.joined(separator: "\n") }

    func loadIdentity() -> SecIdentity? {
        if let identity = identity { return identity }
        identity = ClientCertificate.loadIdentity()
        if identity == nil { log("读取 client.p12 失败：\(ClientCertificate.lastError)") }
        return identity
    }

    // MARK: - 启动 / 探测

    func bootstrap() {
        guard let device = selected, !device.ip.isEmpty else {
            if !savedIP.isEmpty {
                selected = LanDevice(ip: savedIP, name: savedName, type: savedType)
                probeThenConnect()
            } else {
                scanDevices()
            }
            return
        }
        log("打开遥控页 \(device.title) (\(device.ip))")
        probeThenConnect()
    }

    func probeThenConnect() {
        guard let device = selected, !device.ip.isEmpty else { return }
        let host = device.ip
        if device.type == "pc" {
            statusText = "电脑端只支持开关机和应用列表"
            refreshInfo()
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ping = Agent.ping(host: host)
            let tcpOpen = ping.ok ? true : Discovery.probe(host: host, port: RemoteClient.port, timeout: 0.8)
            DispatchQueue.main.async {
                guard let self = self, self.selected?.ip == host else { return }
                self.tvOnline = ping.ok || tcpOpen
                if self.tvOnline {
                    self.log("探测 \(host)：在线\(ping.ok ? "（助手应答）" : "（6466 可达）")")
                    if ping.ok {
                        self.info = ping
                        if !ping.model.isEmpty { self.deviceModel = ping.model }
                    }
                    self.probeRetry = 0
                    self.connect()
                } else {
                    self.log("探测 \(host)：不在线")
                    self.statusText = "未连接 · 设备不在线"
                    self.probeLater()
                }
            }
        }
    }

    private func probeLater() {
        guard probeRetry < maxRetry else { return }
        probeRetry += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self = self, self.client == nil else { return }
            self.probeThenConnect()
        }
    }

    // MARK: - 连接

    func connect() {
        guard let device = selected, !device.ip.isEmpty else { return }
        if device.type == "pc" {
            statusText = "电脑端：只支持开关机与应用列表"
            return
        }
        if let live = client, live.isConnected { return }
        guard !connecting else { return }
        guard let identity = loadIdentity() else { return }

        connecting = true
        statusText = "正在连接…"

        let client = RemoteClient(host: device.ip, identity: identity)
        client.onLog = { [weak self] text in
            DispatchQueue.main.async { self?.log(text) }
        }
        client.onStatus = { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch status {
                case .connecting:
                    self.statusText = "正在连接…"
                    self.statusReady = false
                case .connected:
                    self.statusText = "已连接"
                case .ready:
                    self.statusText = "已连接 · 就绪"
                    self.statusReady = true
                case .failed(let reason):
                    self.statusReady = false
                    self.statusText = "未连接"
                    self.onConnectFailed(reason)
                case .idle:
                    self.statusReady = false
                    self.statusText = "未连接"
                }
            }
        }
        client.onDevice = { [weak self] model, vendor in
            DispatchQueue.main.async {
                let name = [vendor, model].filter { !$0.isEmpty }.joined(separator: " ")
                if !name.isEmpty { self?.deviceModel = name }
            }
        }
        self.client = client
        client.connect()
        connecting = false
    }

    private func onConnectFailed(_ reason: String) {
        log("连接失败：\(reason)")
        client = nil
        statusReady = false
        statusText = "未连接"
        guard let device = selected, !device.ip.isEmpty else { return }
        let host = device.ip
        let paired = UserDefaults.standard.bool(forKey: "paired:" + host)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ping = Agent.ping(host: host)
            DispatchQueue.main.async {
                guard let self = self, self.selected?.ip == host else { return }
                self.tvOnline = ping.ok
                if !ping.ok {
                    self.log("探测 \(host)：不在线")
                    self.statusText = "未连接 · 设备不在线"
                    self.probeLater()
                    return
                }
                self.log("探测 \(host)：在线，但 6466 连不上")
                if !paired && !self.pairingOngoing {
                    self.statusText = "未连接 · 需要配对"
                    self.startPairing()
                } else {
                    self.scheduleReconnect()
                }
            }
        }
    }

    private func scheduleReconnect() {
        guard retry < maxRetry else { return }
        retry += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self = self, self.client == nil else { return }
            self.connect()
        }
    }

    func reconnect() {
        retry = 0
        probeRetry = 0
        client?.disconnect()
        client = nil
        probeThenConnect()
    }

    func disconnect() {
        client?.disconnect()
        client = nil
        statusReady = false
        statusText = "未连接"
    }

    // MARK: - 配对

    var pairingOngoing: Bool { pairing != nil }

    func startPairing() {
        guard let device = selected, !device.ip.isEmpty, pairing == nil, !codePrompt else { return }
        guard let identity = loadIdentity() else { return }
        log("开始 PIN 配对 6467")

        let name = UIDevice.current.name
        let client = PairingClient(host: device.ip, clientName: name, identity: identity)
        client.onLog = { [weak self] text in
            DispatchQueue.main.async { self?.log(text) }
        }
        client.onNeedCode = { [weak self] in
            DispatchQueue.main.async {
                self?.codeInput = ""
                self?.codePrompt = true
            }
        }
        client.onResult = { [weak self] ok, message in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.pairing = nil
                if ok {
                    self.codePrompt = false
                    self.log("配对完成")
                    UserDefaults.standard.set(true, forKey: "paired:" + device.ip)
                    self.retry = 0
                    self.connect()
                } else {
                    self.log("配对失败：\(message)")
                    self.statusText = "配对失败：" + message
                }
            }
        }
        pairing = client
        client.start()
    }

    func submitCode() {
        guard let pairing = pairing else { return }
        let code = codeInput
        codeInput = ""
        pairing.submit(code: code)
    }

    func cancelPairing() {
        pairing = nil
        codePrompt = false
    }

    // MARK: - 按键 / 文字

    func sendKey(_ keyCode: Int, label: String) {
        click()
        guard let client = client, client.isConnected else {
            log("按键「\(label)」未发送：连接未建立")
            toastNow("还没连上电视，正在重连…")
            retry = 0
            reconnect()
            return
        }
        client.sendKey(keyCode)
        toastNow("已发送「\(label)」")
    }

    func sendText() {
        let text = textInput
        textInput = ""
        textPrompt = false
        guard !text.isEmpty else { return }
        guard let client = client, client.isConnected else {
            toastNow("还没连上电视")
            return
        }
        client.sendText(text)
        toastNow("文字已发送")
    }

    // MARK: - 设备扫描

    func scanDevices() {
        guard !scanning else { return }
        scanning = true
        scanText = "正在扫描局域网…（约 10 秒）"
        log("开始扫描：UDP 8767 + 端口探测 6466/6467/8009")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let broadcastDevices = Lan.discover(timeout: 4.0)
            DispatchQueue.main.async {
                guard let self = self else { return }
                for device in broadcastDevices {
                    self.merge(device)
                }
                if !broadcastDevices.isEmpty {
                    self.scanText = "广播找到 \(broadcastDevices.count) 台，继续探测端口…"
                }
            }
            let portMap = Discovery.scanPorts()
            DispatchQueue.main.async {
                guard let self = self else { return }
                for (ip, ports) in portMap {
                    var device = self.devices.first { $0.ip == ip } ?? LanDevice(ip: ip)
                    device.ports = ports.sorted()
                    if device.name.isEmpty {
                        device.type = ports.contains(6467) || ports.contains(6466) ? "tv" : device.type
                    }
                    self.merge(device)
                }
                self.scanning = false
                self.scanText = self.devices.isEmpty
                    ? "没扫到设备：确认电视开机、和手机同一 Wi-Fi"
                    : "共发现 \(self.devices.count) 台设备"
                self.log(self.scanText)
            }
        }
    }

    private func merge(_ device: LanDevice) {
        if let index = devices.firstIndex(where: { $0.ip == device.ip }) {
            var merged = devices[index]
            if !device.name.isEmpty { merged.name = device.name }
            if !device.mac.isEmpty { merged.mac = device.mac }
            if !device.caps.isEmpty { merged.caps = device.caps }
            if !device.ports.isEmpty { merged.ports = device.ports }
            if device.type != "tv" || merged.type.isEmpty { merged.type = device.type }
            merged.port = device.port
            devices[index] = merged
        } else {
            devices.append(device)
        }
    }

    func select(_ device: LanDevice) {
        selected = device
        UserDefaults.standard.set(device.ip, forKey: "lastIp")
        UserDefaults.standard.set(device.name, forKey: "lastName")
        UserDefaults.standard.set(device.type, forKey: "lastType")
        log("选中 \(device.title) (\(device.ip))")
        tab = 0
        retry = 0
        client?.disconnect()
        client = nil
        probeThenConnect()
        refreshInfo()
    }

    func selectManual() {
        let ip = manualIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ip.isEmpty else { return }
        showManual = false
        select(LanDevice(ip: ip, name: ip, type: "tv"))
    }

    func refreshInfo() {
        guard let device = selected, !device.ip.isEmpty else { return }
        let host = device.ip
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let info = Agent.ping(host: host)
            DispatchQueue.main.async {
                guard let self = self, self.selected?.ip == host else { return }
                self.info = info
                if info.ok {
                    self.tvOnline = true
                    if !info.model.isEmpty { self.deviceModel = info.model }
                }
                self.log("名片：ok=\(info.ok) model=\(info.model) ver=\(info.ver) mac=\(info.mac) overlay=\(info.overlay)")
            }
        }
    }

    // MARK: - 应用列表

    func loadApps() {
        guard !appsLoading else { return }
        guard let device = selected, !device.ip.isEmpty else {
            appsTip = "还没连设备\n在「设备」页选一台，选好就显示它的应用"
            apps = []
            return
        }
        appsLoading = true
        appsTip = nil
        apps = []
        icons = [:]
        let host = device.ip
        let isPC = device.type == "pc"
        log("读取 \(host) 的应用列表")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let list = try Agent.apps(host: host)
                var images: [String: UIImage] = [:]
                var overlayOK = true
                if !isPC {
                    overlayOK = Agent.ping(host: host).overlay
                    for app in list {
                        if let data = Agent.icon(host: host, pkg: app.pkg), let image = UIImage(data: data) {
                            images[app.pkg] = image
                        }
                    }
                }
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.appsLoading = false
                    self.apps = list
                    self.icons = images
                    if !isPC && !overlayOK {
                        self.appsTip = "电视助手还缺「显示在其他应用上层」权限，点图标可能没反应。到电视上打开助手按提示开一次即可。"
                    }
                    self.log("应用 \(list.count) 个，图标 \(images.count) 个")
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.appsLoading = false
                    self.appsTip = "没连上设备（\(error.localizedDescription)）\n确认对方在线、同一 Wi-Fi，再点刷新"
                    self.log("读应用失败：\(error.localizedDescription)")
                }
            }
        }
    }

    func launch(_ app: AgentApp) {
        click()
        guard let device = selected, !device.ip.isEmpty else { return }
        let host = device.ip
        let isPC = device.type == "pc"
        toastNow("正在打开「\(app.label)」")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var done = Agent.launch(host: host, pkg: app.pkg)
            if !done && !isPC {
                DispatchQueue.main.async { self?.client?.launchApp(app.pkg) }
                done = true
            }
            DispatchQueue.main.async {
                self?.log("打开 \(app.pkg) → \(done ? "已请求" : "失败")")
                if !done { self?.toastNow("打开失败，试试先开遥控再点") }
            }
        }
    }

    // MARK: - 开关机

    func power(_ action: String) {
        guard let device = selected, !device.ip.isEmpty else {
            toastNow("先在「设备」页选一台设备")
            return
        }
        let host = device.ip
        let port = device.port
        toastNow(action == "shutdown" ? "正在发送关机指令…" : "正在发送重启指令…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Lan.power(host: host, port: port, action: action)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.log("\(action) 返回：\(result)")
                if result.hasPrefix("ok") {
                    self.statusText = action == "shutdown" ? "已关机" : "正在重启"
                    self.toastNow(action == "shutdown" ? "已关机" : "正在重启")
                } else if result.hasPrefix("auth") {
                    self.toastNow("电视上弹了「允许调试」，用遥控点允许后再试一次")
                } else {
                    self.toastNow("失败：\(result)（对方助手可能不在线）")
                }
            }
        }
    }
}
