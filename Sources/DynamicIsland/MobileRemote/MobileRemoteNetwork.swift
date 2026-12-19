import Darwin
import Foundation

struct MobileRemoteNetworkSnapshot: Equatable, Sendable {
    let hostName: String
    let ipv4Addresses: [String]

    var certificateNames: [String] {
        var values = ["localhost", "127.0.0.1", "\(hostName).local"]
        values.append(contentsOf: ipv4Addresses)
        var seen = Set<String>()
        return values.filter { seen.insert($0.lowercased()).inserted }
    }

    func pairingURL(port: Int, code: String) -> URL? {
        guard let address = ipv4Addresses.first else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = address
        components.port = port
        components.queryItems = [URLQueryItem(name: "pair", value: code)]
        return components.url
    }

    func setupURL(port: Int, code: String) -> URL? {
        guard let address = ipv4Addresses.first else { return nil }
        var components = URLComponents()
        components.scheme = "http"
        components.host = address
        components.port = port
        components.queryItems = [URLQueryItem(name: "pair", value: code)]
        return components.url
    }

    func setupCertificateURL(port: Int) -> URL? {
        guard let address = ipv4Addresses.first else { return nil }
        var components = URLComponents()
        components.scheme = "http"
        components.host = address
        components.port = port
        components.path = "/ca.cer"
        return components.url
    }

    func baseURL(port: Int) -> URL? {
        guard let address = ipv4Addresses.first else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = address
        components.port = port
        return components.url
    }
}

enum MobileRemoteNetwork {
    private static let ignoredInterfacePrefixes = [
        "utun", "awdl", "llw", "bridge", "vmnet", "vnic",
        "ipsec", "gif", "stf", "anpi"
    ]

    static func current() -> MobileRemoteNetworkSnapshot {
        let rawHost = ProcessInfo.processInfo.hostName
            .replacingOccurrences(of: ".local", with: "", options: [.caseInsensitive])
        let hostName = rawHost
            .replacingOccurrences(of: " ", with: "-")
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).inverted)
            .joined()
            .lowercased()
        return MobileRemoteNetworkSnapshot(
            hostName: hostName.isEmpty ? "mac" : hostName,
            ipv4Addresses: localIPv4Addresses()
        )
    }

    private static func localIPv4Addresses() -> [String] {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return [] }
        defer { freeifaddrs(pointer) }

        var results: [(priority: Int, address: String)] = []
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let item = current {
            defer { current = item.pointee.ifa_next }
            guard let sockaddr = item.pointee.ifa_addr,
                  sockaddr.pointee.sa_family == UInt8(AF_INET) else { continue }

            let flags = Int32(item.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let interface = String(cString: item.pointee.ifa_name)
            guard !ignoredInterfacePrefixes.contains(where: { interface.hasPrefix($0) }) else { continue }

            var address = sockaddr_in()
            withUnsafeMutableBytes(of: &address) { destination in
                guard let baseAddress = destination.baseAddress else { return }
                memcpy(baseAddress, sockaddr, MemoryLayout<sockaddr_in>.size)
            }
            var raw = address.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &raw, &buffer, socklen_t(buffer.count)) != nil else { continue }
            let value = String(cString: buffer)
            guard value != "0.0.0.0" else { continue }

            let priority: Int
            switch interface {
            case "en0": priority = 0
            case "en1": priority = 1
            default: priority = 2
            }
            results.append((priority, value))
        }

        var seen = Set<String>()
        return results
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
                return lhs.address < rhs.address
            }
            .map(\.address)
            .filter { seen.insert($0).inserted }
    }
}
