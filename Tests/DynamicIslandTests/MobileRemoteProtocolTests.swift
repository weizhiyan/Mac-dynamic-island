import Foundation
import Testing
@testable import DynamicIsland

@Suite
struct MobileRemoteProtocolTests {
    @Test
    func decodesMoveFrame() {
        let message = MobileRemoteBinaryMessage.decode(frame(type: 0x01, x: 12.5, y: -4.25))
        #expect(message == .move(dx: 12.5, dy: -4.25))
    }

    @Test
    func decodesScrollFrame() {
        let message = MobileRemoteBinaryMessage.decode(frame(type: 0x02, x: -2, y: 18))
        #expect(message == .scroll(dx: -2, dy: 18))
    }

    @Test
    func rejectsMalformedFrames() {
        #expect(MobileRemoteBinaryMessage.decode(Data([0x01, 0, 0, 0])) == nil)
        #expect(MobileRemoteBinaryMessage.decode(frame(type: 0x03, x: 1, y: 1)) == nil)
        #expect(MobileRemoteBinaryMessage.decode(frame(type: 0x01, x: .nan, y: 1)) == nil)
        #expect(MobileRemoteBinaryMessage.decode(frame(type: 0x01, x: 10_001, y: 1)) == nil)
    }

    @Test
    func acceptsCommittedTextAndOnlySupportedKeys() throws {
        func decode(_ fields: [String: String]) throws -> MobileRemoteKeyboardInput? {
            let data = try JSONSerialization.data(withJSONObject: fields)
            return try MobileRemoteJSON.decoder.decode(MobileRemoteClientCommand.self, from: data).keyboardInput
        }

        #expect(try decode(["t": "text", "text": "中文 abc 👩‍💻\n"]) == .text("中文 abc 👩‍💻\n"))
        #expect(try decode(["t": "text", "text": String(repeating: "😀", count: 1_025)]) == nil)
        #expect(try decode(["t": "text", "text": "\u{001B}"]) == nil)
        #expect(try decode(["t": "key", "key": "backspace"]) == .key(.backspace))
        #expect(try decode(["t": "key", "key": "enter"]) == .key(.enter))
        #expect(try decode(["t": "key", "key": "escape"]) == .key(.escape))
        #expect(try decode(["t": "key", "key": "left"]) == .key(.left))
        #expect(try decode(["t": "key", "key": "command"]) == nil)
        #expect(try decode(["t": "button", "button": "left", "op": "click"]) == nil)
    }

    @Test
    func acceptsWhitelistedShortcutsAndRejectsUnknownActions() throws {
        func decodeShortcut(_ fields: [String: String]) throws -> MobileRemoteShortcutAction? {
            let data = try JSONSerialization.data(withJSONObject: fields)
            return try MobileRemoteJSON.decoder.decode(MobileRemoteClientCommand.self, from: data).shortcutAction
        }

        #expect(try decodeShortcut(["t": "shortcut", "action": "missionControl"]) == .missionControl)
        #expect(try decodeShortcut(["t": "shortcut", "action": "playPause"]) == .playPause)
        #expect(try decodeShortcut(["t": "shortcut", "action": "copy"]) == .copy)
        #expect(try decodeShortcut(["t": "shortcut", "action": "ctrlC"]) == .ctrlC)
        #expect(try decodeShortcut(["t": "shortcut", "action": "clearTerminal"]) == .clearTerminal)
        #expect(try decodeShortcut(["t": "shortcut", "action": "newSession"]) == .newSession)
        #expect(try decodeShortcut(["t": "shortcut", "action": "toggleVibeGallery"]) == .toggleVibeGallery)
        #expect(try decodeShortcut(["t": "shortcut", "action": "shell"]) == nil)
        #expect(try decodeShortcut(["t": "key", "action": "copy"]) == nil)
    }

    @Test
    func decodesAndClampsSetLevelCommands() throws {
        func decodeLevel(_ fields: [String: Any]) throws -> MobileRemoteLevelCommand? {
            let data = try JSONSerialization.data(withJSONObject: fields)
            return try MobileRemoteJSON.decoder.decode(MobileRemoteClientCommand.self, from: data).levelCommand
        }

        #expect(try decodeLevel(["t": "setLevel", "target": "volume", "value": 0.62]) == MobileRemoteLevelCommand(target: .volume, value: 0.62))
        #expect(try decodeLevel(["t": "setLevel", "target": "brightness", "value": 1.4]) == MobileRemoteLevelCommand(target: .brightness, value: 1.0))
        #expect(try decodeLevel(["t": "setLevel", "target": "volume", "value": -0.2]) == MobileRemoteLevelCommand(target: .volume, value: 0.0))
        #expect(try decodeLevel(["t": "setLevel", "target": "fan", "value": 0.5]) == nil)
        #expect(try decodeLevel(["t": "shortcut", "target": "volume", "value": 0.5]) == nil)
    }

    private func frame(type: UInt8, x: Float, y: Float) -> Data {
        var data = Data([type])
        appendLittleEndian(x.bitPattern, to: &data)
        appendLittleEndian(y.bitPattern, to: &data)
        return data
    }

    private func appendLittleEndian(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value & 0xff))
        data.append(UInt8((value >> 8) & 0xff))
        data.append(UInt8((value >> 16) & 0xff))
        data.append(UInt8((value >> 24) & 0xff))
    }
}

@Suite
struct MobileRemoteRequestPolicyTests {
    private let policy = MobileRemoteRequestPolicy(
        port: 17_890,
        hostName: "MacBook-Pro",
        addresses: ["192.168.1.10"]
    )

    @Test
    func acceptsLocalHostAndMatchingHTTPSOrigin() {
        #expect(policy.allowsHostHeader("192.168.1.10:17890"))
        #expect(policy.allowsHostHeader("MacBook-Pro.local:17890"))
        #expect(
            policy.allowsOrigin(
                "https://192.168.1.10:17890",
                hostHeader: "192.168.1.10:17890"
            )
        )
    }

    @Test
    func rejectsInsecureOrMismatchedOrigins() {
        #expect(
            !policy.allowsOrigin(
                "http://192.168.1.10:17890",
                hostHeader: "192.168.1.10:17890"
            )
        )
        #expect(
            !policy.allowsOrigin(
                "https://192.168.1.10:17891",
                hostHeader: "192.168.1.10:17890"
            )
        )
        #expect(
            !policy.allowsOrigin(
                "https://example.com:17890",
                hostHeader: "192.168.1.10:17890"
            )
        )
    }

    @Test
    func rejectsUnknownHostHeader() {
        #expect(!policy.allowsHostHeader("example.com:17890"))
        #expect(!policy.allowsHostHeader("attacker.local:17890"))
        #expect(!policy.allowsHostHeader("192.168.1.10:17891"))
        #expect(!policy.allowsHostHeader(nil))
    }
}

@Suite
struct MobileRemoteNetworkTests {
    private let snapshot = MobileRemoteNetworkSnapshot(
        hostName: "MacBook-Pro",
        ipv4Addresses: ["192.168.1.10"]
    )

    @Test
    func buildsHTTPOnboardingURLForFirstConnection() {
        let url = snapshot.setupURL(port: 17_880, code: "ABC234")
        #expect(url?.scheme == "http")
        #expect(url?.host == "192.168.1.10")
        #expect(url?.port == 17_880)
        #expect(url?.query == "pair=ABC234")
    }

    @Test
    func buildsHTTPCertificateURLWithoutPairingCode() {
        let url = snapshot.setupCertificateURL(port: 17_880)
        #expect(url?.absoluteString == "http://192.168.1.10:17880/ca.cer")
    }

    @Test
    func keepsControlURLOnHTTPS() {
        let url = snapshot.pairingURL(port: 17_890, code: "ABC234")
        #expect(url?.scheme == "https")
        #expect(url?.port == 17_890)
        #expect(url?.query == "pair=ABC234")
    }
}

@Suite
struct MobileRemotePairingTests {
    @Test
    func rejectsUnsupportedProtocolVersion() async {
        let store = makeStore()
        await expectPairingError(.unsupportedVersion) {
            try await store.authenticate(
                hello: hello(version: 99, method: "pair", code: "ABC234"),
                remoteAddress: "test"
            )
        }
    }

    @Test
    func rejectsUnknownToken() async {
        let store = makeStore()
        await expectPairingError(.unknownToken) {
            try await store.authenticate(
                hello: hello(method: "token", token: "not-a-token"),
                remoteAddress: "test"
            )
        }
    }

    @Test
    func rejectsInvalidDeviceIdentifier() async {
        let store = makeStore()
        await expectPairingError(.invalidDevice) {
            try await store.authenticate(
                hello: hello(deviceID: "bad device id", method: "pair", code: "ABC234"),
                remoteAddress: "test"
            )
        }
    }

    @Test
    func pairingCodeStartsConsumed() async {
        let store = makeStore()
        await expectPairingError(.pairingConsumed) {
            try await store.authenticate(
                hello: hello(method: "pair", code: "ABC234"),
                remoteAddress: "test"
            )
        }
    }

    @Test
    func repeatedFailuresAreRateLimited() async {
        let store = makeStore()
        await store.updatePairingCode("ABC234")

        for attempt in 0..<5 {
            await expectPairingError(.pairingExpired) {
                try await store.authenticate(
                    hello: hello(deviceID: "device-\(attempt)", method: "pair", code: "ZZZZZZ"),
                    remoteAddress: "192.168.1.20"
                )
            }
        }

        await expectPairingError(.rateLimited) {
            try await store.authenticate(
                hello: hello(deviceID: "device-6", method: "pair", code: "ZZZZZZ"),
                remoteAddress: "192.168.1.20"
            )
        }
    }

    @Test
    func pairingPersistsOnlyTheTokenHash() async throws {
        let storageURL = temporaryStorageURL()
        defer { try? FileManager.default.removeItem(at: storageURL.deletingLastPathComponent()) }
        let store = MobileRemotePairingStore(storageURL: storageURL)
        await store.updatePairingCode("ABC234")

        let result = try await store.authenticate(
            hello: hello(deviceID: "xiaomi-paired", method: "pair", code: "ABC234"),
            remoteAddress: "192.168.1.20"
        )
        let token = try #require(result.token)
        #expect(result.isNewPairing)

        let storedText = try String(contentsOf: storageURL, encoding: .utf8)
        #expect(!storedText.contains(token))
        let attributes = try FileManager.default.attributesOfItem(atPath: storageURL.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)

        let reopened = MobileRemotePairingStore(storageURL: storageURL)
        let authenticated = try await reopened.authenticate(
            hello: hello(deviceID: "xiaomi-paired", method: "token", token: token),
            remoteAddress: "192.168.1.20"
        )
        #expect(authenticated.token == nil)
        #expect(authenticated.deviceName == "Xiaomi 15")
    }

    private func hello(
        version: Int = MobileRemoteProtocol.version,
        deviceID: String = "xiaomi-test-device",
        method: String,
        token: String? = nil,
        code: String? = nil
    ) -> MobileRemoteHello {
        MobileRemoteHello(
            t: "hello",
            v: version,
            device: MobileRemoteDeviceInfo(id: deviceID, name: "Xiaomi 15", model: "Xiaomi 15"),
            auth: MobileRemoteAuthRequest(method: method, token: token, code: code)
        )
    }

    private func makeStore() -> MobileRemotePairingStore {
        MobileRemotePairingStore(storageURL: temporaryStorageURL())
    }

    private func temporaryStorageURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("DynamicIslandTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("trusted-devices.json")
    }

    private func expectPairingError(
        _ expected: MobileRemoteInputError,
        operation: () async throws -> MobileRemotePairingResult
    ) async {
        do {
            _ = try await operation()
            Issue.record("Expected pairing error \(expected.denialReason)")
        } catch let error as MobileRemoteInputError {
            #expect(error.denialReason == expected.denialReason)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
