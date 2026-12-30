import Foundation
import Security

/// 遥控会话（端口 6466），逻辑对齐 TvRemoteClient.java
final class RemoteClient {
    enum Status: Equatable {
        case idle, connecting, connected, ready, failed(String)
    }

    static let port: UInt16 = 6466
    // PING 1 | KEY 2 | IME 4 | POWER 32 | VOLUME 64 | APP_LINK 512
    static let features = 615

    static let dirShort = 3

    private let host: String
    private let identity: SecIdentity
    private var channel: TLSChannel?
    private var connecting = false

    private(set) var ready = false
    private(set) var tvStarted = true
    private var featuresNow = features
    private var imeCounter = 0
    private var fieldCounter = 0

    var onStatus: ((Status) -> Void)?
    var onDevice: ((String, String) -> Void)?
    var onStarted: ((Bool) -> Void)?
    var onLog: ((String) -> Void)?

    init(host: String, identity: SecIdentity) {
        self.host = host
        self.identity = identity
    }

    var isConnected: Bool { channel != nil }

    func connect() {
        guard !connecting else { return }
        if let old = channel { old.close(); channel = nil }
        connecting = true
        ready = false
        onStatus?(.connecting)
        onLog?("连接 \(host):6466 …")

        let channel = TLSChannel(host: host, port: RemoteClient.port, identity: identity)
        channel.onLog = { [weak self] text in self?.onLog?("· \(text)") }
        channel.onReady = { [weak self] in
            guard let self = self else { return }
            self.connecting = false
            self.onStatus?(.connected)
            self.onLog?("TLS 已建立，等待电视握手")
        }
        channel.onFrame = { [weak self] frame in self?.handle(frame) }
        channel.onClosed = { [weak self] reason in
            guard let self = self else { return }
            self.connecting = false
            self.channel = nil
            self.ready = false
            self.onStatus?(.failed(reason))
        }
        self.channel = channel
        channel.start()
    }

    func disconnect() {
        channel?.close()
        channel = nil
        ready = false
        connecting = false
        onStatus?(.idle)
    }

    func sendKey(_ keyCode: Int) {
        guard let channel = channel else {
            onLog?("按键 \(keyCode) 未发送：连接未建立")
            return
        }
        var inject = ProtoWriter()
        inject.uint(1, keyCode)
        inject.uint(2, RemoteClient.dirShort)
        var message = ProtoWriter()
        message.raw(10, inject.data)
        channel.send(message.data)
        onLog?("→ key \(keyCode)")
    }

    /// 打开应用：app_link 填 market://launch?id=<包名>
    func launchApp(_ pkg: String) {
        guard let channel = channel else { return }
        var request = ProtoWriter()
        request.string(1, "market://launch?id=\(pkg)")
        var message = ProtoWriter()
        message.raw(90, request.data)
        channel.send(message.data)
        onLog?("→ launch \(pkg)")
    }

    /// 文字注入：remote_ime_batch_edit(21)，ime/field 计数器从电视下发里取
    func sendText(_ text: String) {
        guard let channel = channel else { return }
        let length = text.unicodeScalars.count
        var obj = ProtoWriter()
        obj.uint(1, length)
        obj.uint(2, length)
        obj.string(3, text)

        var edit = ProtoWriter()
        edit.uint(1, 1)
        edit.raw(2, obj.data)

        var batch = ProtoWriter()
        batch.uint(1, imeCounter)
        batch.uint(2, fieldCounter)
        batch.raw(3, edit.data)

        var message = ProtoWriter()
        message.raw(21, batch.data)
        channel.send(message.data)
        imeCounter += 1
        onLog?("→ text \(length) 字 ime=\(imeCounter) field=\(fieldCounter)")
    }

    private func handle(_ frame: Data) {
        let fields = ProtoReader.parse(frame)
        let numbers = fields.map { String($0.number) }.joined(separator: ",")
        onLog?("← [\(numbers)] (\(frame.count)B)")

        for field in fields where field.wire == 2 {
            switch field.number {
            case 1:
                let deviceFeatures = ProtoReader.intValue(ProtoReader.parse(field.bytes), 1) ?? 0
                featuresNow = RemoteClient.features & deviceFeatures
                var model = ""
                var vendor = ""
                if let infoBytes = ProtoReader.first(ProtoReader.parse(field.bytes), 2) {
                    let info = ProtoReader.parse(infoBytes.bytes)
                    model = ProtoReader.stringValue(info, 1) ?? ""
                    vendor = ProtoReader.stringValue(info, 2) ?? ""
                }
                onLog?("电视特性 code1=\(deviceFeatures) 生效=\(featuresNow)")
                onDevice?(model, vendor)

                var info = ProtoWriter()
                info.uint(3, 1)
                info.string(4, "1")
                info.string(5, "atvremote")
                info.string(6, "1.0.0")
                var configure = ProtoWriter()
                configure.uint(1, featuresNow)
                configure.raw(2, info.data)
                var reply = ProtoWriter()
                reply.raw(1, configure.data)
                channel?.send(reply.data)
                onLog?("→ remote_configure code1=\(featuresNow)")

            case 2:
                var active = ProtoWriter()
                active.uint(1, featuresNow)
                var reply = ProtoWriter()
                reply.raw(2, active.data)
                channel?.send(reply.data)
                onLog?("→ remote_set_active active=\(featuresNow)")

            case 8:
                let nested = ProtoReader.parse(field.bytes)
                let value = ProtoReader.intValue(nested, 1) ?? 0
                var pong = ProtoWriter()
                pong.uint(1, value)
                var reply = ProtoWriter()
                reply.raw(9, pong.data)
                channel?.send(reply.data)
                onLog?("→ ping_response \(value)")

            case 9:
                onLog?("← pong \(ProtoReader.intValue(ProtoReader.parse(field.bytes), 1) ?? 0)")

            case 20:
                let nested = ProtoReader.parse(field.bytes)
                if let appField = ProtoReader.first(nested, 1) {
                    let counter = ProtoReader.intValue(ProtoReader.parse(appField.bytes), 1) ?? 0
                    if counter > 0 { imeCounter = counter }
                }
                if let statusField = ProtoReader.first(nested, 2) {
                    let counter = ProtoReader.intValue(ProtoReader.parse(statusField.bytes), 1) ?? 0
                    if counter > 0 { fieldCounter = counter }
                }

            case 22:
                let nested = ProtoReader.parse(field.bytes)
                if let statusField = ProtoReader.first(nested, 2) {
                    let counter = ProtoReader.intValue(ProtoReader.parse(statusField.bytes), 1) ?? 0
                    if counter > 0 { fieldCounter = counter }
                }

            case 40:
                tvStarted = (ProtoReader.intValue(ProtoReader.parse(field.bytes), 1) ?? 0) != 0
                ready = true
                onLog?("电视就绪 started=\(tvStarted)")
                onStarted?(tvStarted)
                onStatus?(.ready)

            case 3:
                let hex = field.bytes.prefix(64).map { String(format: "%02x", $0) }.joined()
                onLog?("电视返回错误：\(hex)")

            default:
                break
            }
        }
    }
}
