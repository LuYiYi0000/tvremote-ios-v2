import Foundation
import SwiftUI
import UIKit
import AudioToolbox

enum PanelDialog: String, Identifiable, Equatable {
    case picker, pair, text, info, about, logs, background, font, shutdown, rename, timer
    var id: String { rawValue }
}

@MainActor
final class TVStore: ObservableObject {
    // MARK: 界面状态
    @Published var tab = 0
    @Published var dialog: PanelDialog?
    @Published var devices: [LanDevice] = []
    @Published var scanning = false
    @Published var scanText = "正在搜索同一 Wi-Fi 下的设备…"
    @Published var selected: LanDevice?
    @Published var statusText = "未连接 · 点右上角选设备"
    @Published var statusReady = false
    @Published var tvOnline = false
    @Published var apps: [AgentApp] = []
    @Published var icons: [String: UIImage] = [:]
    @Published var appsLoading = false
    @Published var appsTip: String?
    @Published var info: AgentInfo?
    @Published var logs: [String] = []
    @Published var toast: String?

    // 弹窗输入
    @Published var codePrompt = false
    @Published var codeInput = ""
    @Published var textInput = ""
    @Published var manualIP = ""
    @Published var manualMode = false
    @Published var renameText = ""
    @Published var renameTarget: LanDevice?

    // 开关机 / 定时
    @Published var soundOn = true
    @Published var timerFire: [String: Date] = [:]
    @Published var timerDevice: LanDevice?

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
        Diag.mark("store init")
        soundOn = UserDefaults.standard.object(forKey: "sound") as? Bool ?? true
        if !savedIP.isEmpty {
            selected = LanDevice(ip: savedIP, name: savedName.isEmpty ? savedIP : savedName, type: savedType)
        }
        log("启动，本机网段候选 \(Discovery.candidates().count) 个地址")
    }

    // MARK: - 日志 / 提示 / 声音

    func log(_ text: String) {
        let stamp = Self.formatter.string(from: Date())
        logs.append("[\(stamp)] \(text)")
        if logs.count > 400 { logs.removeFirst(logs.count - 400) }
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

    // MARK: - 设备叫法

    var deviceName: String {
        guard let device = selected, !device.ip.isEmpty else { return "未连接" }
        return displayName(device)
    }

    var typeWord: String {
        switch selected?.type ?? "tv" {
        case "pc": return "电脑"
        case "phone": return "这台手机"
        default: return "电视"
        }
    }

    var appsSubtitle: String {
        switch selected?.type ?? "tv" {
        case "pc": return "点一下直接在电脑上打开"
        case "phone": return "点一下直接在这台手机上打开"
        default: return "点一下直接在电视上打开"
        }
    }

    /// 用户改过的名字存在手机里，MAC 优先（同安卓 displayName）
    func displayName(_ device: LanDevice) -> String {
        let macKey = "dn:" + device.key
        if let custom = UserDefaults.standard.string(forKey: macKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return custom
        }
        if !device.mac.isEmpty {
            let ipKey = "dn:ip:" + device.ip
            if let old = UserDefaults.standard.string(forKey: ipKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !old.isEmpty {
                UserDefaults.standard.set(old, forKey: macKey)
                UserDefaults.standard.removeObject(forKey: ipKey)
                return old
            }
        }
        let name = device.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? device.ip : name
    }

    // MARK: - 启动

    func bootstrap() {
        Diag.mark("bootstrap")
        guard let device = selected, !device.ip.isEmpty else {
            scanDevices()
            autoPickDevice()
            return
        }
        log("打开遥控页 \(displayName(device)) (\(device.ip))")
        probeThenConnect()
        detectType(device.ip)
        rearmTimers()
    }

    func probeThenConnect() {
        guard let device = selected, !device.ip.isEmpty else { return }
        let host = device.ip
        if device.type == "pc" {
            statusText = tvOnline ? "已连接 · 电脑端" : "未连接 · 设备不在线"
            refreshInfo()
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ping = Agent.ping(host: host)
            let tcpOpen = ping.ok ? true : Discovery.probe(host: host, port: RemoteClient.port, timeout: 0.8)
            DispatchQueue.main.async {
                guard let self = self, self.selected?.ip == host else { return }
                self.tvOnline = ping.ok || tcpOpen
                self.markOnline(host, ping.ok || tcpOpen)
                if self.tvOnline {
                    self.log("探测 \(host)：在线\(ping.ok ? "（助手应答）" : "（6466 可达）")")
                    if ping.ok { self.info = ping }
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

    private func markOnline(_ host: String, _ online: Bool) {
        if let index = devices.firstIndex(where: { $0.ip == host }) {
            devices[index].online = online
        }
        if selected?.ip == host, selected?.online != online {
            selected?.online = online
        }
    }

    // MARK: - 连接

    func connect() {
        guard let device = selected, !device.ip.isEmpty else { return }
        if device.type == "pc" {
            statusText = tvOnline ? "已连接 · 电脑端" : "未连接 · 设备不在线"
            return
        }
        if let live = client, live.isConnected { return }
        guard !connecting else { return }
        Diag.mark("connect " + device.ip)
        guard let identity = loadIdentity() else {
            Diag.mark("connect abort: no identity " + ClientCertificate.lastError)
            return
        }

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
                self.markOnline(host, ping.ok)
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
        click()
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
        guard let device = selected, !device.ip.isEmpty, pairing == nil else { return }
        guard let identity = loadIdentity() else { return }
        log("开始 PIN 配对 6467")

        let name = UIDevice.current.name
        let client = PairingClient(host: device.ip, clientName: name, identity: identity)
        client.onLog = { [weak self] text in
            DispatchQueue.main.async { self?.log(text) }
        }
        client.onNeedCode = { [weak self] in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.codeInput = ""
                self.codePrompt = true
                self.dialog = .pair
            }
        }
        client.onResult = { [weak self] ok, message in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.pairing = nil
                if ok {
                    self.codePrompt = false
                    if self.dialog == .pair { self.dialog = nil }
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
        if dialog == .pair { dialog = nil }
    }

    func repaire() {
        closeDialog()
        client?.disconnect()
        client = nil
        startPairing()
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
        log("发送按键 \(label)")
    }

    func openText() {
        click()
        textInput = ""
        dialog = .text
    }

    func sendText() {
        let text = textInput
        textInput = ""
        dialog = nil
        guard !text.isEmpty else { return }
        guard let client = client, client.isConnected else {
            toastNow("还没连上电视")
            return
        }
        client.sendText(text)
        toastNow("文字已发送")
        log("发送文字 \(text.count) 字")
    }

    // MARK: - 扫描

    func scanDevices() {
        guard !scanning else { return }
        scanning = true
        scanText = "正在搜索同一 Wi-Fi 下的设备…"
        log("开始扫描：UDP 8767 + 端口探测 6466/6467/8009")
        Diag.mark("scan begin")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let broadcastDevices = Lan.discover(timeout: 3.0)
            DispatchQueue.main.async {
                guard let self = self else { return }
                for device in broadcastDevices { self.merge(device) }
            }
            Diag.mark("scan broadcast done " + String(broadcastDevices.count))
            let portMap = Discovery.scanPorts()
            Diag.mark("scan ports done " + String(portMap.count))
            DispatchQueue.main.async {
                guard let self = self else { return }
                for (ip, ports) in portMap {
                    var device = self.devices.first(where: { $0.ip == ip }) ?? LanDevice(ip: ip)
                    device.ports = ports.sorted()
                    if device.name.isEmpty {
                        device.type = ports.contains(6467) || ports.contains(6466) ? "tv" : device.type
                    }
                    if ports.contains(6466) || ports.contains(6467) { device.online = true }
                    self.merge(device)
                }
            }
            // 逐台问一句，确认到底在不在线，顺便拿 MAC / 型号（并发，别一台一台等）
            let hosts = Array(portMap.keys)
            var pings: [(String, AgentInfo)] = []
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: max(1, hosts.count)) { index in
                guard index < hosts.count else { return }
                let host = hosts[index]
                let info = Agent.ping(host: host)
                lock.lock()
                pings.append((host, info))
                lock.unlock()
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                for (ip, info) in pings {
                    if let index = self.devices.firstIndex(where: { $0.ip == ip }) {
                        self.devices[index].online = info.ok || self.devices[index].online
                        if info.ok {
                            if !info.mac.isEmpty { self.devices[index].mac = info.mac.uppercased() }
                            if !info.model.isEmpty { self.devices[index].name = info.model }
                            if !info.type.isEmpty { self.devices[index].type = info.type }
                        }
                    }
                }
                self.scanning = false
                Diag.mark("scan finished devices=" + String(self.devices.count))
                let online = self.devices.filter { $0.online }.count
                if self.devices.isEmpty {
                    self.scanText = "没搜到设备：确认手机和其它设备连的是同一个 Wi-Fi"
                } else if online == 0 {
                    self.scanText = "搜到 \(self.devices.count) 台，但都连不上（可能刚关机或服务没起来）"
                } else {
                    self.scanText = "找到 \(online) 台在线"
                        + (self.devices.count > online ? "，\(self.devices.count - online) 台离线" : "")
                }
                self.log(self.scanText)
                if self.selected == nil { self.autoPickIfNeeded() }
                self.refreshSelectedOnline()
            }
        }
    }

    private func autoPickDevice() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self = self else { return }
            if self.selected == nil { self.autoPickIfNeeded() }
        }
    }

    private func autoPickIfNeeded() {
        if let tv = devices.first(where: { $0.type == "tv" && $0.online }) {
            select(tv, silent: true)
        } else if let any = devices.first(where: { $0.online }) {
            select(any, silent: true)
        }
    }

    private func refreshSelectedOnline() {
        guard let selected = selected else { return }
        if let fresh = devices.first(where: { $0.ip == selected.ip }) {
            self.selected = fresh
        }
    }

    private func merge(_ device: LanDevice) {
        if let index = devices.firstIndex(where: { $0.ip == device.ip }) {
            var merged = devices[index]
            if !device.name.isEmpty { merged.name = device.name }
            if !device.mac.isEmpty { merged.mac = device.mac }
            if !device.caps.isEmpty { merged.caps = device.caps }
            if !device.ports.isEmpty { merged.ports = device.ports }
            if device.online { merged.online = true }
            if device.type != "tv" || merged.type.isEmpty { merged.type = device.type }
            merged.port = device.port
            devices[index] = merged
        } else {
            devices.append(device)
        }
    }

    func select(_ device: LanDevice) {
        select(device, silent: false)
    }

    func select(_ device: LanDevice, silent: Bool) {
        var device = device
        if device.online == false { device.online = true }
        selected = device
        UserDefaults.standard.set(device.ip, forKey: "lastIp")
        UserDefaults.standard.set(displayName(device), forKey: "lastName")
        UserDefaults.standard.set(device.type, forKey: "lastType")
        log("切换到 \(displayName(device)) (\(device.ip) · \(device.type))")
        tab = 0
        dialog = nil
        retry = 0
        client?.disconnect()
        client = nil
        if !silent { probeThenConnect() } else { connect() }
        detectType(device.ip)
        refreshInfo()
    }

    func selectManual() {
        let ip = manualIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ip.isEmpty else { return }
        manualMode = false
        manualIP = ""
        var device = LanDevice(ip: ip, name: ip, type: "tv")
        device.online = true
        select(device)
    }

    /// 问一句对方是谁，把应用页叫法对齐（同安卓 detectType）
    private func detectType(_ host: String) {
        guard !host.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ping = Agent.ping(host: host)
            DispatchQueue.main.async {
                guard let self = self, self.selected?.ip == host else { return }
                self.info = ping
                if !ping.type.isEmpty, self.selected?.type != ping.type {
                    self.selected?.type = ping.type
                    UserDefaults.standard.set(ping.type, forKey: "lastType")
                    self.log("识别到设备类型：\(ping.type)")
                    if self.tab == 1 { self.loadApps() }
                }
                if !ping.model.isEmpty, self.selected?.name.isEmpty ?? true {
                    self.selected?.name = ping.model
                }
            }
        }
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
                    self.markOnline(host, true)
                    if !info.mac.isEmpty, let index = self.devices.firstIndex(where: { $0.ip == host }) {
                        self.devices[index].mac = info.mac.uppercased()
                    }
                    if !info.mac.isEmpty { self.selected?.mac = info.mac.uppercased() }
                }
                self.log("名片：ok=\(info.ok) model=\(info.model) ver=\(info.ver) mac=\(info.mac)")
            }
        }
    }

    // MARK: - 应用

    func loadApps() {
        guard !appsLoading else { return }
        guard let device = selected, !device.ip.isEmpty else {
            appsTip = "还没连设备\n点右上角「连接设备」选一台，选好就显示它的应用"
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
                        self.appsTip = "电视助手还缺「显示在其他应用上层」权限，点图标可能没反应。"
                            + "到电视上打开「TV遥控助手」，按提示开启一次即可。"
                    }
                    self.log("已刷新应用列表，共 \(list.count) 个")
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.appsLoading = false
                    self.appsTip = "没连上\(self.typeWord)（\(error.localizedDescription)）\n确认对方在线、在同一个 Wi-Fi，然后点「刷新」"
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
        toastNow("正在\(typeWord)上打开「\(app.label)」")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var done = Agent.launch(host: host, pkg: app.pkg)
            if !done && !isPC {
                DispatchQueue.main.async { self?.client?.launchApp(app.pkg) }
                done = true
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.log("打开\(self.typeWord)应用：\(app.label) (\(app.pkg))")
                if !done { self.toastNow(isPC ? "打开失败：电脑端没响应，确认 TVRemoteAgent.exe 在跑" : "打开失败：电视助手没响应") }
            }
        }
    }

    // MARK: - 开关机

    func openShutdownConfirm() {
        click()
        guard selected != nil else {
            openPicker()
            return
        }
        dialog = .shutdown
    }

    func shutdownSelected() {
        guard let device = selected else { return }
        dialog = nil
        power(device, action: "shutdown")
    }

    func power(_ device: LanDevice, action: String) {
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
                    self.toastNow("电视上弹了「允许调试」，用遥控器点允许后再点一次关机")
                } else {
                    self.toastNow("失败：\(result)（对方助手可能不在线）")
                }
            }
        }
    }

    // MARK: - 定时关机

    func fireDate(for device: LanDevice) -> Date? {
        timerFire[device.key]
    }

    func openTimer(_ device: LanDevice) {
        click()
        timerDevice = device
        dialog = .timer
    }

    func scheduleShutdown(_ device: LanDevice, minutes: Int) {
        let at = Date().addingTimeInterval(Double(minutes) * 60)
        timerFire[device.key] = at
        UserDefaults.standard.set(at.timeIntervalSince1970, forKey: "timed:" + device.key)
        log("定时关机：\(displayName(device)) 定在 \(Self.hhmm(at))（\(minutes) 分钟）")
        toastNow("已定时：\(Self.hhmm(at)) 关机")
        dialog = nil
        armTimer(device, at: at)
    }

    func cancelTimer(_ device: LanDevice) {
        timerFire.removeValue(forKey: device.key)
        UserDefaults.standard.removeObject(forKey: "timed:" + device.key)
        log("取消定时关机：\(displayName(device))")
        toastNow("已取消定时")
        dialog = nil
    }

    private func armTimer(_ device: LanDevice, at: Date) {
        let delay = max(1, at.timeIntervalSinceNow)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self = self else { return }
            guard self.timerFire[device.key] == at else { return }
            self.timerFire.removeValue(forKey: device.key)
            UserDefaults.standard.removeObject(forKey: "timed:" + device.key)
            self.log("定时到点，给 \(self.displayName(device)) 发关机")
            self.power(device, action: "shutdown")
        }
    }

    func rearmTimers() {
        for device in devices {
            let saved = UserDefaults.standard.double(forKey: "timed:" + device.key)
            if saved > Date().timeIntervalSince1970 {
                let at = Date(timeIntervalSince1970: saved)
                timerFire[device.key] = at
                armTimer(device, at: at)
            }
        }
        if let selected = selected { rearmOne(selected) }
    }

    private func rearmOne(_ device: LanDevice) {
        let saved = UserDefaults.standard.double(forKey: "timed:" + device.key)
        guard saved > Date().timeIntervalSince1970 else { return }
        let at = Date(timeIntervalSince1970: saved)
        timerFire[device.key] = at
        armTimer(device, at: at)
    }

    static func hhmm(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    // MARK: - 改名

    func openRename(_ device: LanDevice) {
        click()
        renameText = displayName(device)
        renameTarget = device
        dialog = .rename
    }

    func saveRename() {
        guard let device = renameTarget else { return }
        let value = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = "dn:" + device.key
        if value.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(value, forKey: key)
        }
        log("设备改名 \(device.key) → \(value)")
        toastNow("已保存：\(value.isEmpty ? device.macText : value)")
        renameTarget = nil
        dialog = nil
        updateNamePill()
        scanDevices()
    }

    func resetName() {
        guard let device = renameTarget else { return }
        UserDefaults.standard.removeObject(forKey: "dn:" + device.key)
        log("设备名恢复默认 \(device.key)")
        renameTarget = nil
        dialog = nil
        updateNamePill()
        scanDevices()
    }

    private func updateNamePill() {
        if let device = selected, !device.ip.isEmpty {
            var fresh = device
            fresh.name = displayName(device)
            selected = fresh
        }
    }

    // MARK: - 弹窗开关

    func openPicker() {
        click()
        dialog = .picker
        manualMode = false
        manualIP = ""
        scanDevices()
    }

    func openInfo() {
        click()
        dialog = .info
        refreshInfo()
    }

    func openAbout() {
        click()
        dialog = .about
        refreshInfo()
    }

    func exportLogs() {
        let path = Diag.exportNow("导出")
        log("已导出日志：" + path)
        toastNow("存到「文件」App → 电视遥控器 → 导出日志")
    }

    func openLogs() {
        click()
        dialog = .logs
    }

    func openBackground() {
        click()
        dialog = .background
    }

    func openFont() {
        click()
        dialog = .font
    }

    func closeDialog() {
        if dialog == .pair {
            cancelPairing()
            return
        }
        dialog = nil
        manualMode = false
    }

    /// 切页：进「应用」自动读列表，进「设备」自动扫（同安卓 showPage）
    func go(_ index: Int) {
        if tab != index { click() }
        tab = index
        if index == 1 { loadApps() }
        if index == 2 { scanDevices() }
    }

    var aboutText: String {
        let tvVersion = info.flatMap { $0.ver > 0 ? "\($0.model) · 协议 ver \($0.ver)" : nil }
        return "遥控器 v2.6（版本号 6）\n"
            + "包名：com.luyiyi.tvremote\n\n"
            + "协议：6466 遥控 / 6467 配对 / 8765 控制与投屏 / 8767 局域网发现\n"
            + "电视端助手：" + (tvVersion ?? "未读取（连上电视后自动获取）") + "\n"
            + "电脑端：TVRemoteAgent.exe（同一套发现协议）\n\n"
            + "功能：遥控按键、电视应用、局域网设备开关机、定时关机、背景与字色自定义"
    }

    var infoText: String {
        guard let device = selected else { return "还没连设备" }
        let name = displayName(device)
        let custom = UserDefaults.standard.string(forKey: "dn:" + device.key) != nil
        let mac = device.mac.isEmpty ? (info?.mac.isEmpty == false ? info!.mac.uppercased() : "未上报（电视助手版本较老）") : device.mac.uppercased()
        let model = info?.model.isEmpty == false ? info!.model : "-"
        let ver = info?.ver ?? 0
        let state: String
        if client?.ready == true { state = "已连接" }
        else if client?.isConnected == true { state = "已连接（握手未完成）" }
        else { state = "未连接" }
        return "名称：" + name + (custom ? "（自定义）" : "")
            + "\nIP：" + device.ip
            + "\nMAC：" + mac
            + "\n型号：" + model
            + (ver > 0 ? "\n助手版本：ver \(ver)" : "")
            + "\n端口：6466 遥控 / 6467 配对 / 8765 控制与投屏"
            + "\n状态：" + state
    }
}
