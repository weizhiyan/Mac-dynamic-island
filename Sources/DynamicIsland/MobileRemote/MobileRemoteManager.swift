import AppKit
import Combine
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import UniformTypeIdentifiers

enum MobileRemoteServerState: Equatable {
    case stopped
    case starting
    case running
    case failed(String)
}

@MainActor
final class MobileRemoteManager: ObservableObject {
    static let shared = MobileRemoteManager()

    @Published private(set) var state: MobileRemoteServerState = .stopped
    @Published private(set) var pairingCode = "------"
    @Published private(set) var pairingURL: URL?
    @Published private(set) var certificateURL: URL?
    @Published private(set) var qrImage: NSImage?
    @Published private(set) var connectedDeviceID: String?
    @Published private(set) var connectedDeviceName: String?
    @Published private(set) var trustedDevices: [MobileRemoteTrustedDevice] = []
    @Published private(set) var trustedDeviceCount = 0
    @Published private(set) var port: Int?
    @Published private(set) var setupPort: Int?
    @Published private(set) var setupAvailable = false

    private let pairing = MobileRemotePairingStore()
    private var startTask: Task<Void, Never>?
    private var serverTask: Task<Void, Never>?
    private var setupServerTask: Task<Void, Never>?
    private var networkSnapshot: MobileRemoteNetworkSnapshot?
    private var certificateAuthorityDER: Data?
    private var isRunning = false
    private var pairingCodeRefreshTimer: Timer?
    private var networkRefreshTimer: Timer?
    private var bonjourService: NetService?

    private static let persistentMacIDKey = "mobileRemotePersistentMacIdV1"
    private var persistentMacID: String {
        if let existing = UserDefaults.standard.string(forKey: Self.persistentMacIDKey), !existing.isEmpty {
            return existing
        }
        let created = UUID().uuidString
        UserDefaults.standard.set(created, forKey: Self.persistentMacIDKey)
        return created
    }

    private init() {}

    func startIfEnabled() {
        guard SettingsStore.shared.remoteControlEnabled else { return }
        start()
    }

    func start() {
        guard !isRunning, startTask == nil else { return }
        scheduleNetworkRefresh()
        state = .starting
        setupAvailable = false
        connectedDeviceID = nil
        connectedDeviceName = nil
        startTask = Task { [weak self] in
            guard let self else { return }
            do {
                let snapshot = MobileRemoteNetwork.current()
                self.networkSnapshot = snapshot
                guard !snapshot.ipv4Addresses.isEmpty else {
                    throw MobileRemoteStartupError.noLocalAddress
                }
                let tls = try await Task.detached(priority: .userInitiated) {
                    try MobileRemoteTLSStore().loadOrCreate(names: snapshot.certificateNames)
                }.value
                try Task.checkCancellation()
                self.certificateAuthorityDER = tls.certificateAuthorityDER

                let code = MobileRemotePairingCode.generate()
                await self.pairing.updatePairingCode(code)
                let storedDevices = await self.pairing.trustedDevices()
                self.trustedDevices = storedDevices
                self.trustedDeviceCount = storedDevices.count
                self.pairingCode = code

                let pairing = self.pairing
                let hostInfo = MobileRemoteHostInfo(
                    name: snapshot.hostName,
                    version: AppInstallation.version,
                    os: ProcessInfo.processInfo.operatingSystemVersionString
                )
                let runtimeFactory: @Sendable (Int) -> MobileRemoteServerRuntime = { [weak self] port in
                    return MobileRemoteServerRuntime(
                        port: port,
                        tls: tls,
                        policy: MobileRemoteRequestPolicy(
                            port: port,
                            hostName: snapshot.hostName,
                            addresses: snapshot.ipv4Addresses
                        ),
                        pairing: pairing,
                        hostInfo: hostInfo,
                        onConnectionState: { [weak self] deviceID, deviceName in
                            Task { @MainActor in
                                self?.connectedDeviceID = deviceID
                                self?.connectedDeviceName = deviceName
                                if let self {
                                    let updated = await pairing.trustedDevices()
                                    self.trustedDevices = updated
                                    self.trustedDeviceCount = updated.count
                                }
                            }
                        }
                    )
                }
                let result = try await self.startServer(
                    snapshot: snapshot,
                    code: code,
                    runtimeFactory: runtimeFactory
                )
                try Task.checkCancellation()
                self.port = result.port
                self.serverTask = result.task
                let setupResult = try? await self.startSetupServer(
                    snapshot: snapshot,
                    tls: tls,
                    remotePort: result.port
                )
                try Task.checkCancellation()
                self.setupPort = setupResult?.port
                self.setupServerTask = setupResult?.task
                self.setupAvailable = setupResult != nil
                self.pairingURL = setupResult.flatMap {
                    snapshot.setupURL(port: $0.port, code: code)
                } ?? snapshot.pairingURL(port: result.port, code: code)
                self.certificateURL = setupResult.flatMap {
                    snapshot.setupCertificateURL(port: $0.port)
                } ?? snapshot.baseURL(port: result.port)?.appendingPathComponent("ca.cer")
                self.qrImage = self.makeQRCode(from: self.pairingURL)
                self.publishBonjourService(
                    hostName: snapshot.hostName,
                    port: result.port,
                    fingerprint: tls.leafCertificateSHA256
                )
                self.state = .running
                self.isRunning = true
                self.schedulePairingCodeRefresh()
                self.startTask = nil
            } catch is CancellationError {
                self.startTask = nil
                self.stopBonjourService()
                self.invalidatePairingCodeRefreshTimer()
                self.state = .stopped
            } catch {
                self.startTask = nil
                self.serverTask?.cancel()
                self.serverTask = nil
                self.setupServerTask?.cancel()
                self.setupServerTask = nil
                self.stopBonjourService()
                self.setupAvailable = false
                self.invalidatePairingCodeRefreshTimer()
                self.state = .failed(error.localizedDescription)
                self.isRunning = false
            }
        }
    }

    func stop() {
        startTask?.cancel()
        startTask = nil
        serverTask?.cancel()
        serverTask = nil
        setupServerTask?.cancel()
        setupServerTask = nil
        stopBonjourService()
        invalidatePairingCodeRefreshTimer()
        networkRefreshTimer?.invalidate()
        networkRefreshTimer = nil
        isRunning = false
        setupPort = nil
        setupAvailable = false
        connectedDeviceID = nil
        connectedDeviceName = nil
        state = .stopped
        MobileRemoteInputController.shared.releaseAll()
    }

    func retry() {
        stop()
        start()
    }

    func broadcastAINotification(_ event: AINotificationEvent) {
        let message = MobileRemoteAINotificationMessage(
            id: event.id,
            kind: event.kind.rawValue,
            title: event.title,
            body: event.body,
            appName: event.appName,
            timestamp: event.timestamp
        )
        Task {
            await MobileRemoteActiveSessionHub.shared.sendJSON(message)
        }
    }

    func broadcastAINotificationDismiss(id: String?) {
        let message = MobileRemoteAINotificationDismissMessage(id: id)
        Task {
            await MobileRemoteActiveSessionHub.shared.sendJSON(message)
        }
    }

    func refreshPairingCode() {
        guard isRunning, let snapshot = networkSnapshot, let port else { return }
        let code = MobileRemotePairingCode.generate()
        pairingCode = code
        pairingURL = setupPort.flatMap {
            snapshot.setupURL(port: $0, code: code)
        } ?? snapshot.pairingURL(port: port, code: code)
        qrImage = makeQRCode(from: pairingURL)
        Task {
            await pairing.updatePairingCode(code)
        }
        schedulePairingCodeRefresh()
    }

    func forgetDevice(id: String) {
        Task {
            let wasConnected = connectedDeviceID == id
            await pairing.forgetDevice(id: id)
            let updated = await pairing.trustedDevices()
            trustedDevices = updated
            trustedDeviceCount = updated.count
            if wasConnected {
                await MainActor.run {
                    self.stop()
                    self.start()
                }
            }
        }
    }

    func forgetAllDevices() {
        Task {
            await pairing.forgetAllDevices()
            trustedDevices = []
            trustedDeviceCount = 0
            await MainActor.run {
                self.stop()
                self.start()
            }
        }
    }

    func refreshTrustedDeviceCount() {
        Task {
            let updated = await pairing.trustedDevices()
            trustedDevices = updated
            trustedDeviceCount = updated.count
        }
    }

    func requestAccessibility() {
        AccessibilityPermission.shared.request()
    }

    func copyPairingLink() {
        guard let pairingURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(pairingURL.absoluteString, forType: .string)
    }

    func copyCertificateLink() {
        guard let certificateURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(certificateURL.absoluteString, forType: .string)
    }

    func exportCertificate() {
        guard let certificateAuthorityDER else {
            presentCertificateError("证书尚未生成，请先启动手机遥控。")
            return
        }
        let panel = NSSavePanel()
        panel.title = "导出局域网证书"
        panel.prompt = "导出"
        panel.nameFieldStringValue = "DynamicIsland-CA.crt"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [UTType(filenameExtension: "crt") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try certificateAuthorityDER.write(to: url, options: .atomic)
        } catch {
            presentCertificateError("证书导出失败：\(error.localizedDescription)")
        }
    }

    private func presentCertificateError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "无法导出证书"
        alert.informativeText = message
        alert.runModal()
    }

    private func startServer(
        snapshot: MobileRemoteNetworkSnapshot,
        code: String,
        runtimeFactory: @escaping @Sendable (Int) -> MobileRemoteServerRuntime
    ) async throws -> (port: Int, task: Task<Void, Never>) {
        var lastError: Error?
        for port in 17_890..<17_900 {
            try Task.checkCancellation()
            let gate = MobileRemoteStartupGate()
            let runtime = runtimeFactory(port)
            let task = Task {
                do {
                    try await runtime.run {
                        await gate.succeed()
                    }
                } catch {
                    await gate.fail(error)
                }
            }
            do {
                try await gate.wait(timeout: 4)
                return (port, task)
            } catch {
                lastError = error
                task.cancel()
            }
        }
        throw lastError ?? MobileRemoteStartupError.noAvailablePort
    }

    private func startSetupServer(
        snapshot: MobileRemoteNetworkSnapshot,
        tls: MobileRemoteTLSMaterial,
        remotePort: Int
    ) async throws -> (port: Int, task: Task<Void, Never>) {
        guard let remoteBaseURL = snapshot.baseURL(port: remotePort) else {
            throw MobileRemoteStartupError.noLocalAddress
        }
        var lastError: Error?
        for port in 17_880..<17_890 {
            try Task.checkCancellation()
            let gate = MobileRemoteStartupGate()
            let policy = MobileRemoteRequestPolicy(
                port: port,
                hostName: snapshot.hostName,
                addresses: snapshot.ipv4Addresses
            )
            let runtime = MobileRemoteBootstrapRuntime(
                port: port,
                remoteBaseURL: remoteBaseURL,
                policy: policy,
                certificateAuthorityDER: tls.certificateAuthorityDER
            )
            let task = Task {
                do {
                    try await runtime.run {
                        await gate.succeed()
                    }
                } catch {
                    await gate.fail(error)
                }
            }
            do {
                try await gate.wait(timeout: 4)
                return (port, task)
            } catch {
                lastError = error
                task.cancel()
            }
        }
        throw lastError ?? MobileRemoteStartupError.noAvailablePort
    }

    private func makeQRCode(from url: URL?) -> NSImage? {
        guard let url else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else {
            return nil
        }
        let context = CIContext()
        guard let image = context.createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: output.extent.width, height: output.extent.height))
    }

    private func schedulePairingCodeRefresh() {
        invalidatePairingCodeRefreshTimer()
        let timer = Timer(timeInterval: 9 * 60, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPairingCode()
            }
        }
        pairingCodeRefreshTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func scheduleNetworkRefresh() {
        guard networkRefreshTimer == nil else { return }
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.startTask == nil,
                      let previous = self.networkSnapshot,
                      MobileRemoteNetwork.current() != previous else { return }
                self.retry()
            }
        }
        networkRefreshTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func invalidatePairingCodeRefreshTimer() {
        pairingCodeRefreshTimer?.invalidate()
        pairingCodeRefreshTimer = nil
    }

    private func publishBonjourService(hostName: String, port: Int, fingerprint: String) {
        stopBonjourService()
        let serviceName = Host.current().localizedName ?? hostName
        let service = NetService(
            domain: "local.",
            type: "_lingdongdao._tcp.",
            name: serviceName,
            port: Int32(port)
        )
        let txtDict: [String: Data] = [
            "v": Data("\(MobileRemoteProtocol.version)".utf8),
            "host": Data(hostName.utf8),
            "fp": Data(fingerprint.utf8),
            "macId": Data(persistentMacID.utf8)
        ]
        service.setTXTRecord(NetService.data(fromTXTRecord: txtDict))
        service.schedule(in: .main, forMode: .common)
        service.publish()
        bonjourService = service
    }

    private func stopBonjourService() {
        guard let service = bonjourService else { return }
        service.stop()
        service.remove(from: .main, forMode: .common)
        bonjourService = nil
    }
}

private enum MobileRemoteStartupError: LocalizedError {
    case timeout
    case noAvailablePort
    case noLocalAddress

    var errorDescription: String? {
        switch self {
        case .timeout: return "启动手机遥控服务超时。"
        case .noAvailablePort: return "没有可用的本地端口。"
        case .noLocalAddress: return "没有找到可供手机访问的局域网 IPv4 地址。"
        }
    }
}

private actor MobileRemoteStartupGate {
    private var result: Result<Void, Error>?
    private var continuation: CheckedContinuation<Void, Error>?

    func succeed() {
        complete(.success(()))
    }

    func fail(_ error: Error) {
        complete(.failure(error))
    }

    func wait(timeout: TimeInterval) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await self.waitForResult()
            }
            group.addTask {
                try await Task.sleep(for: .seconds(timeout))
                throw MobileRemoteStartupError.timeout
            }
            try await group.next()
            group.cancelAll()
        }
    }

    private func waitForResult() async throws {
        if let result {
            return try result.get()
        }
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
        }
    }

    private func complete(_ result: Result<Void, Error>) {
        guard self.result == nil else { return }
        self.result = result
        continuation?.resume(with: result)
        continuation = nil
    }
}
