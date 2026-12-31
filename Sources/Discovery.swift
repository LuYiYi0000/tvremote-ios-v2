import Foundation
import Darwin

/// 网段探测（对应 Scanner.portScan）：6466 遥控 / 6467 配对 / 8009 投屏
enum Discovery {
    static let ports: [UInt16] = [6466, 6467, 8009]

    static func localAddress() -> (ip: String, mask: UInt32)? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }

        var fallback: (String, UInt32)?
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = current {
            let flags = Int32(interface.pointee.ifa_flags)
            if (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0,
               let address = interface.pointee.ifa_addr,
               address.pointee.sa_family == UInt8(AF_INET),
               let mask = interface.pointee.ifa_netmask {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    let maskPointer = UnsafeRawPointer(mask).assumingMemoryBound(to: sockaddr_in.self)
                    let maskValue = UInt32(bigEndian: maskPointer.pointee.sin_addr.s_addr)
                    let result = (String(cString: host), maskValue)
                    if String(cString: interface.pointee.ifa_name).hasPrefix("en") { return result }
                    if fallback == nil { fallback = result }
                }
            }
            current = interface.pointee.ifa_next
        }
        return fallback
    }

    static func subnetBroadcast() -> String? {
        guard let (ip, mask) = localAddress(), let value = ipValue(ip) else { return nil }
        let broadcast = value | ~mask
        return "\((broadcast >> 24) & 0xFF).\((broadcast >> 16) & 0xFF).\((broadcast >> 8) & 0xFF).\(broadcast & 0xFF)"
    }

    private static func ipValue(_ ip: String) -> UInt32? {
        var address = in_addr()
        guard inet_pton(AF_INET, ip, &address) == 1 else { return nil }
        return UInt32(bigEndian: address.s_addr)
    }

    static func candidates() -> [(ip: String, lastOctet: Int)] {
        guard let (ip, mask) = localAddress(), let value = ipValue(ip) else { return [] }
        let network = value & mask
        let base = network & 0xFFFFFF00
        let prefix = "\((base >> 24) & 0xFF).\((base >> 16) & 0xFF).\((base >> 8) & 0xFF)"
        var hosts: [(String, Int)] = []
        for offset in 1...254 where base + UInt32(offset) != value {
            hosts.append(("\(prefix).\(offset)", offset))
        }
        return hosts
    }

    static func probe(host: String, port: UInt16, timeout: Double) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(bigEndian: port)
        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { return false }

        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if result == 0 { return true }
        if errno != EINPROGRESS { return false }

        var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        guard poll(&descriptor, 1, Int32(timeout * 1000)) > 0 else { return false }

        var error: Int32 = 0
        var length = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length)
        return error == 0
    }

    /// 扫 /24 网段，返回 ip -> 开放端口（单线程 poll，不开子线程、不用信号量）
    static func scanPorts(timeout: Double = 0.35) -> [String: [Int]] {
        let hosts = candidates()
        guard !hosts.isEmpty else { return [:] }

        var pending: [(fd: Int32, host: String, port: UInt16)] = []
        var result: [String: [Int]] = [:]

        for host in hosts {
            for port in ports {
                let fd = socket(AF_INET, SOCK_STREAM, 0)
                if fd < 0 { continue }
                let flags = fcntl(fd, F_GETFL, 0)
                _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

                var address = sockaddr_in()
                address.sin_family = sa_family_t(AF_INET)
                address.sin_port = in_port_t(bigEndian: port)
                guard inet_pton(AF_INET, host.ip, &address.sin_addr) == 1 else {
                    close(fd)
                    continue
                }
                let rc = withUnsafePointer(to: &address) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
                if rc == 0 {
                    result[host.ip, default: []].append(Int(port))
                    close(fd)
                } else if errno == EINPROGRESS {
                    pending.append((fd: fd, host: host.ip, port: port))
                } else {
                    close(fd)
                }
            }
        }

        let waitMs = Int32(max(10.0, timeout * 1000))
        let deadline = Date().addingTimeInterval(timeout + 0.3)

        while !pending.isEmpty && Date() < deadline {
            var pollfds = pending.map { pollfd(fd: $0.fd, events: Int16(POLLOUT), revents: 0) }
            let ready = pollfds.withUnsafeMutableBufferPointer { buffer in
                poll(buffer.baseAddress, nfds_t(buffer.count), waitMs)
            }
            if ready <= 0 { break }

            var keep: [(fd: Int32, host: String, port: UInt16)] = []
            var index = 0
            while index < pending.count {
                let revents = pollfds[index].revents
                if revents == 0 {
                    keep.append(pending[index])
                } else {
                    var error: Int32 = 0
                    var length = socklen_t(MemoryLayout<Int32>.size)
                    getsockopt(pending[index].fd, SOL_SOCKET, SO_ERROR, &error, &length)
                    if error == 0 {
                        result[pending[index].host, default: []].append(Int(pending[index].port))
                    }
                    close(pending[index].fd)
                }
                index += 1
            }
            pending = keep
        }

        for item in pending { close(item.fd) }
        return result
    }
}
