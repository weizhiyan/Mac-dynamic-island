import CryptoKit
import Foundation
import Security

struct MobileRemoteTrustedDevice: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let pairedAt: Date
}

struct MobileRemotePairingResult: Sendable {
    let deviceID: String
    let deviceName: String
    let token: String?
    let isNewPairing: Bool
}

enum MobileRemotePairingCode {
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    static func generate() -> String {
        var bytes = [UInt8](repeating: 0, count: 6)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return String((0..<6).map { _ in alphabet.randomElement()! })
        }
        return String(bytes.map { alphabet[Int($0) % alphabet.count] })
    }
}

actor MobileRemotePairingStore {
    private struct StoredDevice: Codable {
        let id: String
        let name: String
        let tokenHash: String
        let pairedAt: Date
    }

    private struct FailureState {
        var attempts = 0
        var blockedUntil: Date?
        var lastFailure: Date?
    }

    private static let codeLifetime: TimeInterval = 10 * 60

    private let storageURL: URL
    private var devices: [StoredDevice]
    private var pairingCode = ""
    private var pairingCodeExpiresAt = Date.distantPast
    private var pairingCodeConsumed = true
    private var failures: [String: FailureState] = [:]

    init(storageURL: URL? = nil) {
        self.storageURL = storageURL ?? Self.defaultStorageURL()
        if let data = try? Data(contentsOf: self.storageURL),
           let stored = try? JSONDecoder().decode([StoredDevice].self, from: data) {
            devices = stored
        } else {
            devices = []
        }
    }

    func updatePairingCode(_ code: String) {
        pairingCode = code.uppercased()
        pairingCodeExpiresAt = Date().addingTimeInterval(Self.codeLifetime)
        pairingCodeConsumed = false
    }

    func trustedDeviceCount() -> Int {
        devices.count
    }

    func trustedDevices() -> [MobileRemoteTrustedDevice] {
        devices
            .sorted { $0.pairedAt > $1.pairedAt }
            .map { MobileRemoteTrustedDevice(id: $0.id, name: $0.name, pairedAt: $0.pairedAt) }
    }

    func forgetDevice(id: String) {
        devices.removeAll { $0.id == id }
        save()
    }

    func forgetAllDevices() {
        devices = []
        save()
    }

    func authenticate(
        hello: MobileRemoteHello,
        remoteAddress: String
    ) throws -> MobileRemotePairingResult {
        guard hello.t == "hello", hello.v == MobileRemoteProtocol.version else {
            throw hello.t == "hello" ? MobileRemoteInputError.unsupportedVersion : .invalidMessage
        }
        guard Self.isValidDeviceID(hello.device.id) else {
            throw MobileRemoteInputError.invalidDevice
        }
        let deviceName = Self.cleanDeviceName(hello.device.name)

        switch hello.auth.method {
        case "token":
            guard let token = hello.auth.token, !token.isEmpty else {
                throw MobileRemoteInputError.unknownToken
            }
            let hash = Self.tokenHash(token)
            guard let device = devices.first(where: { $0.id == hello.device.id }),
                  Self.constantTimeEquals(device.tokenHash, hash) else {
                throw MobileRemoteInputError.unknownToken
            }
            return MobileRemotePairingResult(
                deviceID: hello.device.id,
                deviceName: deviceName.isEmpty ? device.name : deviceName,
                token: nil,
                isNewPairing: false
            )

        case "pair":
            try enforceRateLimit(remoteAddress: remoteAddress)
            guard !pairingCodeConsumed,
                  Date() <= pairingCodeExpiresAt,
                  let code = hello.auth.code?.uppercased(),
                  Self.constantTimeEquals(code, pairingCode) else {
                recordFailure(remoteAddress: remoteAddress)
                throw pairingCodeConsumed ? MobileRemoteInputError.pairingConsumed : .pairingExpired
            }

            let token = Self.randomToken()
            devices.removeAll { $0.id == hello.device.id }
            devices.append(
                StoredDevice(
                    id: hello.device.id,
                    name: deviceName,
                    tokenHash: Self.tokenHash(token),
                    pairedAt: Date()
                )
            )
            pairingCodeConsumed = true
            failures.removeValue(forKey: remoteAddress)
            save()
            return MobileRemotePairingResult(
                deviceID: hello.device.id,
                deviceName: deviceName,
                token: token,
                isNewPairing: true
            )

        default:
            recordFailure(remoteAddress: remoteAddress)
            throw MobileRemoteInputError.unknownToken
        }
    }

    private func enforceRateLimit(remoteAddress: String) throws {
        guard let failure = failures[remoteAddress], let blockedUntil = failure.blockedUntil else { return }
        if blockedUntil > Date() {
            throw MobileRemoteInputError.rateLimited
        }
        failures[remoteAddress] = FailureState()
    }

    private func recordFailure(remoteAddress: String) {
        var state = failures[remoteAddress] ?? FailureState()
        if let last = state.lastFailure, Date().timeIntervalSince(last) > 60 {
            state = FailureState()
        }
        state.attempts += 1
        state.lastFailure = Date()
        if state.attempts >= 5 {
            state.blockedUntil = Date().addingTimeInterval(30)
            state.attempts = 0
        }
        failures[remoteAddress] = state
    }

    private func save() {
        do {
            let directory = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            let data = try JSONEncoder().encode(devices)
            try data.write(to: storageURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
        } catch {
            NSLog("Mobile remote pairing store could not be saved: %@", error.localizedDescription)
        }
    }

    private static func randomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return UUID().uuidString + UUID().uuidString
        }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func tokenHash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8)
        let right = Array(rhs.utf8)
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for index in left.indices {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }

    private static func isValidDeviceID(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 128 else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            scalar.value >= 0x21 && scalar.value <= 0x7e
        }
    }

    private static func cleanDeviceName(_ value: String) -> String {
        value.unicodeScalars
            .filter { scalar in
                !CharacterSet.controlCharacters.contains(scalar)
                    && !CharacterSet.illegalCharacters.contains(scalar)
            }
            .prefix(64)
            .map(String.init)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func defaultStorageURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("DynamicIsland", isDirectory: true)
            .appendingPathComponent("MobileRemote", isDirectory: true)
            .appendingPathComponent("trusted-devices.json")
    }
}
