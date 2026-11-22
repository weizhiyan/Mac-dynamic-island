import Foundation

struct MobileRemoteRequestPolicy: Sendable {
    let port: Int
    let allowedHosts: Set<String>
    let singleLabelHost: String

    init(port: Int, hostName: String, addresses: [String]) {
        self.port = port
        let normalizedHostName = Self.normalizeHost(hostName)
        let baseName = normalizedHostName
            .replacingOccurrences(of: ".local", with: "")
            .split(separator: ".")
            .first
            .map(String.init) ?? "mac"
        self.singleLabelHost = baseName.lowercased()
        self.allowedHosts = Set(
            [normalizedHostName, "\(baseName).local".lowercased(), "localhost", "127.0.0.1", "::1"]
                + addresses.map(Self.normalizeHost)
        )
    }

    func allowsHostHeader(_ value: String?) -> Bool {
        guard let authority = Self.authorityComponents(from: value),
              authority.port == nil || authority.port == port else {
            return false
        }
        return allowsHost(authority.host)
    }

    func allowsOrigin(_ origin: String?, hostHeader: String?) -> Bool {
        guard let hostHeader,
              let requestHost = Self.hostComponent(from: hostHeader),
              allowsHost(requestHost),
              let origin,
              let components = URLComponents(string: origin),
              components.scheme?.lowercased() == "https",
              let originHost = components.host.map(Self.normalizeHost),
              originHost == requestHost,
              components.port == port else {
            return false
        }
        return allowsHost(originHost)
    }

    private func allowsHost(_ host: String) -> Bool {
        allowedHosts.contains(host) || host == singleLabelHost
    }

    private static func hostComponent(from value: String?) -> String? {
        authorityComponents(from: value)?.host
    }

    private static func authorityComponents(from value: String?) -> (host: String, port: Int?)? {
        guard let value else { return nil }
        let authority = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !authority.isEmpty else { return nil }

        let host: String
        let portText: Substring?
        if authority.hasPrefix("["), let closing = authority.firstIndex(of: "]") {
            host = String(authority[authority.index(after: authority.startIndex)..<closing])
            let remainder = authority[authority.index(after: closing)...]
            if remainder.isEmpty {
                portText = nil
            } else if remainder.first == ":" {
                portText = remainder.dropFirst()
            } else {
                return nil
            }
        } else if authority.filter({ $0 == ":" }).count == 1 {
            let parts = authority.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            host = String(parts[0])
            portText = parts[1]
        } else {
            host = authority
            portText = nil
        }

        let normalizedHost = normalizeHost(host)
        guard !normalizedHost.isEmpty else { return nil }
        let port = portText.flatMap { Int($0) }
        if portText != nil, port == nil { return nil }
        return (normalizedHost, port)
    }

    private static func normalizeHost(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()
    }
}
