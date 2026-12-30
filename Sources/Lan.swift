import Foundation
import Darwin

struct LanDevice: Identifiable, Equatable {
    var ip: String
    var name: String = ""
    var type: String = "tv"     // tv / phone / pc
    var mac: String = ""
    var port: Int = 8765
    var caps: [String] = []
    var ports: [Int] = []
    var online: Bool = false

    var id: String { ip }

    /// 名字按 MAC 绑，没 MAC 才退回 IP（同安卓 Device.key()）
    var key: String { mac.isEmpty ? "ip:\(ip)" : "mac:\(mac.uppercased())" }

    var macText: String { mac.isEmpty ? "未上报" : mac.uppercased() }

    var typeIcon: String {
        switch type {
        case "tv": return "tv"
        case "phone": return "iphone"
        default: return "desktopcomputer"
        }
    }

    var typeLabel: String {
        switch type {
        case "tv": return "电视"
        case "phone": return "手机"
        default: return "电脑"
        }
    }

    var title: String { name.isEmpty ? "未知设备" : name }

    var canPower: Bool { caps.contains("shutdown") || caps.contains("reboot") }
}

enum Lan {
    static let udpPort: UInt16 = 8767
    static let magic = "TVREMOTE_DISCOVER v1"

    /// UDP 8767 广播发现（对应 LanDevices.discover）
    static func discover(timeout: TimeInterval) -> [LanDevice] {
        var found: [String: LanDevice] = [:]
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return [] }
        defer { close(fd) }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))

        var local = sockaddr_in()
        local.sin_family = sa_family_t(AF_INET)
        local.sin_port = 0
        local.sin_addr.s_addr = INADDR_ANY
        let bound = withUnsafePointer(to: &local) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else { return [] }

        var targets = ["255.255.255.255"]
        if let subnet = Discovery.subnetBroadcast() {
            targets.append(subnet)
        }
        let payload = Array(magic.utf8)
        for target in targets {
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = in_port_t(bigEndian: udpPort)
            guard inet_pton(AF_INET, target, &address.sin_addr) == 1 else { continue }
            _ = payload.withUnsafeBufferPointer { buffer in
                withUnsafePointer(to: &address) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, buffer.baseAddress, buffer.count, 0, $0,
                               socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }

        var timeoutValue = timeval(tv_sec: 0, tv_usec: 250_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeoutValue, socklen_t(MemoryLayout<timeval>.size))

        let deadline = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 2048)
        while Date() < deadline {
            var from = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(fd, &buffer, buffer.count, 0, $0, &length)
                }
            }
            if count <= 0 { continue }
            let text = String(decoding: buffer[0..<count], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let device = parse(text) else { continue }
            var result = device
            if result.ip.isEmpty {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                withUnsafePointer(to: &from) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        _ = getnameinfo($0, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                    }
                }
                result.ip = String(cString: host)
            }
            if !result.ip.isEmpty { found[result.ip] = result }
        }
        return Array(found.values)
    }

    private static func parse(_ text: String) -> LanDevice? {
        guard text.hasPrefix("{"), let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        guard let svc = object["svc"] as? String, svc.hasPrefix("tvremote") else { return nil }
        var device = LanDevice(ip: (object["ip"] as? String) ?? "")
        device.name = (object["name"] as? String) ?? "未知设备"
        device.type = (object["type"] as? String) ?? "pc"
        device.port = (object["port"] as? Int) ?? 8765
        device.mac = ((object["mac"] as? String) ?? "").uppercased()
        device.caps = (object["caps"] as? [String]) ?? []
        device.online = true
        return device
    }

    /// HTTP GET（对应 TvRemoteIndex.getBytes）
    static func get(_ path: String, host: String, port: Int, timeout: TimeInterval) -> Data? {
        guard let url = URL(string: "http://\(host):\(port)\(path)") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue("close", forHTTPHeaderField: "Connection")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let semaphore = DispatchSemaphore(value: 0)
        var result: Data?
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                result = data
            }
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + timeout + 1)
        return result
    }

    static func text(_ path: String, host: String, port: Int, timeout: TimeInterval = 4) -> String? {
        guard let data = get(path, host: host, port: port, timeout: timeout) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// /power?action=shutdown|reboot
    static func power(host: String, port: Int, action: String) -> String {
        guard let data = get("/power?action=\(action)", host: host, port: port, timeout: 12) else {
            return "fail:no-response"
        }
        let text = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "ok" : text
    }
}

// MARK: - 电视助手接口（对应 TvRemoteIndex）

struct AgentInfo {
    var model: String = ""
    var ver: Int = 0
    var mac: String = ""
    var ok: Bool = false
    var overlay: Bool = false
    var type: String = ""
}

struct AgentApp: Identifiable, Equatable {
    var pkg: String
    var label: String
    var id: String { pkg }
}

enum Agent {
    static let port = 8765

    static func ping(host: String) -> AgentInfo {
        var info = AgentInfo()
        guard let text = Lan.text("/ping", host: host, port: port, timeout: 3),
              let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return info
        }
        info.ok = (object["ok"] as? Bool) ?? false
        info.overlay = (object["overlay"] as? Bool) ?? false
        info.model = (object["model"] as? String) ?? ""
        info.mac = (object["mac"] as? String) ?? ""
        info.ver = (object["ver"] as? Int) ?? 0
        info.type = (object["type"] as? String) ?? ""
        return info
    }

    /// /apps：电视端回裸数组，电脑端回 {"apps":[...]}
    static func apps(host: String) throws -> [AgentApp] {
        guard let text = Lan.text("/apps", host: host, port: port, timeout: 8) else {
            throw NSError(domain: "agent", code: 1, userInfo: [NSLocalizedDescriptionKey: "对方没有返回数据"])
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var array: [[String: Any]] = []
        if let data = trimmed.data(using: .utf8) {
            if trimmed.hasPrefix("[") {
                array = (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
            } else if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                array = (object["apps"] as? [[String: Any]]) ?? []
            }
        }
        let list = array.compactMap { item -> AgentApp? in
            let pkg = (item["pkg"] as? String) ?? ""
            if pkg.isEmpty { return nil }
            return AgentApp(pkg: pkg, label: (item["label"] as? String) ?? pkg)
        }
        return list
    }

    static func icon(host: String, pkg: String) -> Data? {
        let encoded = pkg.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? pkg
        return Lan.get("/icon?pkg=\(encoded)", host: host, port: port, timeout: 4)
    }

    static func launch(host: String, pkg: String) -> Bool {
        let encoded = pkg.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? pkg
        guard let text = Lan.text("/launch?pkg=\(encoded)", host: host, port: port, timeout: 4) else { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("ok")
    }
}

