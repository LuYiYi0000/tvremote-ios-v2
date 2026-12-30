import Foundation
import Security
import CryptoKit

/// PIN 配对（端口 6467），逻辑对齐 PairingClient.java
final class PairingClient {
    private enum State {
        case idle, requesting, configured, awaitingSecret, finished
    }

    static let port: UInt16 = 6467

    private let host: String
    private let clientName: String
    private let identity: SecIdentity
    private var channel: TLSChannel?
    private var serverCertificate: SecCertificate?
    private var state: State = .idle

    var onLog: ((String) -> Void)?
    var onNeedCode: (() -> Void)?
    var onResult: ((Bool, String) -> Void)?

    init(host: String, clientName: String, identity: SecIdentity) {
        self.host = host
        self.clientName = clientName
        self.identity = identity
    }

    func start() {
        let channel = TLSChannel(host: host, port: PairingClient.port, identity: identity)
        channel.onLog = { [weak self] text in self?.onLog?("· \(text)") }
        channel.onReady = { [weak self] in
            guard let self = self else { return }
            self.serverCertificate = channel.peerCertificate
            if channel.peerCertificate == nil { self.onLog?("没拿到电视证书，配对可能失败") }
            self.sendPairingRequest()
        }
        channel.onFrame = { [weak self] frame in self?.handle(frame) }
        channel.onClosed = { [weak self] reason in
            guard let self = self else { return }
            if self.state != .finished {
                self.state = .finished
                self.onResult?(false, reason)
            }
        }
        self.channel = channel
        state = .requesting
        onLog?("连接 \(host):6467 配对端口")
        channel.start()
    }

    private var outerHeader: ProtoWriter {
        var writer = ProtoWriter()
        writer.uint(1, 2)
        writer.uint(2, 200)
        return writer
    }

    private func sendPairingRequest() {
        var request = ProtoWriter()
        request.string(1, "atvremote")
        request.string(2, clientName)
        var outer = outerHeader
        outer.raw(10, request.data)
        channel?.send(outer.data)
        onLog?("已发送配对请求，电视上应出现 6 位配对码")
    }

    private func sendOptions() {
        var encoding = ProtoWriter()
        encoding.uint(1, 3)
        encoding.uint(2, 6)
        var options = ProtoWriter()
        options.raw(1, encoding.data)
        options.uint(3, 1)
        var outer = outerHeader
        outer.raw(20, options.data)
        channel?.send(outer.data)
        onLog?("已回复加密方式（十六进制 6 位）")
    }

    private func sendConfiguration() {
        var encoding = ProtoWriter()
        encoding.uint(1, 3)
        encoding.uint(2, 6)
        var configuration = ProtoWriter()
        configuration.raw(1, encoding.data)
        configuration.uint(2, 1)
        var outer = outerHeader
        outer.raw(30, configuration.data)
        channel?.send(outer.data)
        state = .configured
        onLog?("已回复配对配置")
    }

    private func handle(_ frame: Data) {
        let fields = ProtoReader.parse(frame)
        if let status = ProtoReader.intValue(fields, 2), status != 200 {
            fail(statusText(status))
            return
        }
        let present = fields.filter { $0.number >= 10 && $0.wire == 2 }.map { $0.number }.last ?? 0
        onLog?("配对方消息字段 \(present)")

        switch present {
        case 11:
            sendOptions()
        case 20:
            sendConfiguration()
        case 31:
            onLog?("电视已显示配对码")
            onNeedCode?()
        case 41:
            state = .finished
            onLog?("配对成功")
            channel?.close()
            onResult?(true, "配对成功")
        default:
            onLog?("未处理的配对消息：\(fields.map { $0.number })")
        }
    }

    func submit(code rawCode: String) {
        guard state == .configured || state == .awaitingSecret else {
            onResult?(false, "当前状态不能提交配对码")
            return
        }
        let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count == 6, let tail = UInt32(code.suffix(4), radix: 16) else {
            onResult?(false, "配对码应为 6 位十六进制")
            return
        }
        guard let serverCertificate = serverCertificate,
              let (serverModulus, serverExponent) = RSAKeyInfo.modulusAndExponent(serverCertificate) else {
            fail("读不到电视证书里的公钥")
            return
        }
        var certificate: SecCertificate?
        SecIdentityCopyCertificate(identity, &certificate)
        guard let clientCertificate = certificate,
              let (clientModulus, clientExponent) = RSAKeyInfo.modulusAndExponent(clientCertificate) else {
            fail("读不到本机客户端证书")
            return
        }

        var material = Data()
        material.append(clientModulus)
        material.append(clientExponent)
        material.append(serverModulus)
        material.append(serverExponent)
        material.append(UInt8((tail >> 8) & 0xFF))
        material.append(UInt8(tail & 0xFF))

        let digest = Data(SHA256.hash(data: material))
        let expected = UInt8(code.prefix(2), radix: 16) ?? 0
        guard digest[0] == expected else {
            fail("配对码不正确，请重新核对电视上显示的 6 位")
            return
        }

        var secret = ProtoWriter()
        secret.raw(1, digest)
        var outer = outerHeader
        outer.raw(40, secret.data)
        channel?.send(outer.data)
        state = .awaitingSecret
        onLog?("已提交配对密钥，等电视确认")
    }

    private func statusText(_ status: Int) -> String {
        if status == 401 { return "电视拒绝了配对配置" }
        if status == 402 { return "配对码不正确" }
        return "电视返回错误状态 \(status)"
    }

    private func fail(_ reason: String) {
        state = .finished
        onLog?("配对失败：\(reason)")
        channel?.close()
        onResult?(false, reason)
    }
}
