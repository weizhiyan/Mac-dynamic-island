import Foundation
import Hummingbird
import HummingbirdCore
import HummingbirdTLS
import HummingbirdWebSocket
import HTTPTypes
import ApplicationServices
import NIOCore
import NIOWebSocket

actor MobileRemoteConnectionCoordinator {
    private var activeSession: UUID?
    private var activeDeviceName: String?

    func acquire(session: UUID, deviceName: String) -> Bool {
        guard activeSession == nil else { return false }
        activeSession = session
        activeDeviceName = deviceName
        return true
    }

    func release(session: UUID) {
        guard activeSession == session else { return }
        activeSession = nil
        activeDeviceName = nil
    }
}

private actor MobileRemoteConnectionActivity {
    private var lastActivity = Date()
    private var authenticated = false

    func touch() {
        lastActivity = Date()
    }

    func markAuthenticated() {
        authenticated = true
        touch()
    }

    func isAuthenticated() -> Bool {
        authenticated
    }

    func isStale() -> Bool {
        Date().timeIntervalSince(lastActivity) > MobileRemoteProtocol.connectionTimeout
    }
}

final class MobileRemoteServerRuntime: @unchecked Sendable {
    typealias ConnectionStateHandler = @Sendable (String?) async -> Void

    private let port: Int
    private let tls: MobileRemoteTLSMaterial
    private let policy: MobileRemoteRequestPolicy
    private let pairing: MobileRemotePairingStore
    private let coordinator = MobileRemoteConnectionCoordinator()
    private let input = MobileRemoteInputController.shared
    private let onConnectionState: ConnectionStateHandler
    private let hostInfo: MobileRemoteHostInfo

    init(
        port: Int,
        tls: MobileRemoteTLSMaterial,
        policy: MobileRemoteRequestPolicy,
        pairing: MobileRemotePairingStore,
        hostInfo: MobileRemoteHostInfo,
        onConnectionState: @escaping ConnectionStateHandler
    ) {
        self.port = port
        self.tls = tls
        self.policy = policy
        self.pairing = pairing
        self.hostInfo = hostInfo
        self.onConnectionState = onConnectionState
    }

    func run(onReady: @escaping @Sendable () async -> Void) async throws {
        let router = makeRouter()
        let server = try HTTPServerBuilder.tls(
            .http1WebSocketUpgrade { [weak self] request, channel, _ in
                guard let self,
                      request.path == "/ws",
                      self.policy.allowsHostHeader(request.authority),
                      self.policy.allowsOrigin(
                        request.headerFields[.origin],
                        hostHeader: request.authority
                      ) else {
                    return .dontUpgrade
                }
                let remoteAddress = channel.remoteAddress?.ipAddress ?? "unknown"
                return .upgrade([:]) { [weak self] inbound, outbound, _ in
                    guard let self else { return }
                    await self.handleConnection(
                        inbound: inbound,
                        outbound: outbound,
                        remoteAddress: remoteAddress
                    )
                }
            },
            tlsConfiguration: tls.configuration
        )

        let app = Application(
            router: router,
            server: server,
            configuration: .init(
                address: .hostname("0.0.0.0", port: port),
                serverName: nil
            ),
            onServerRunning: { _ in
                await onReady()
            }
        )
        try await app.run()
    }

    private func makeRouter() -> Router<BasicRequestContext> {
        let router = Router()

        router.get("/") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            return webResourceResponse(
                named: "index",
                extension: "html",
                contentType: "text/html; charset=utf-8",
                cacheControl: "no-store",
                includeCSP: true
            )
        }
        router.get("/app.js") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            return webResourceResponse(
                named: "app",
                extension: "js",
                contentType: "text/javascript; charset=utf-8"
            )
        }
        router.get("/styles.css") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            return webResourceResponse(
                named: "styles",
                extension: "css",
                contentType: "text/css; charset=utf-8"
            )
        }
        router.get("/icons.svg") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            return webResourceResponse(
                named: "icons",
                extension: "svg",
                contentType: "image/svg+xml"
            )
        }
        router.get("/manifest.webmanifest") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            return webResourceResponse(
                named: "manifest",
                extension: "webmanifest",
                contentType: "application/manifest+json"
            )
        }
        router.get("/sw.js") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            return webResourceResponse(
                named: "sw",
                extension: "js",
                contentType: "text/javascript; charset=utf-8",
                cacheControl: "no-store"
            )
        }
        router.get("/icon.png") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            guard let url = Bundle.module.url(forResource: "AppIcon", withExtension: "png"),
                  let data = try? Data(contentsOf: url) else {
                return Response(status: .notFound)
            }
            return dataResponse(data, contentType: "image/png", cacheControl: "public, max-age=86400")
        }
        router.get("/ca.cer") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            var response = dataResponse(
                tls.certificateAuthorityDER,
                contentType: "application/x-x509-ca-cert",
                cacheControl: "no-store"
            )
            response.headers[.contentDisposition] = "attachment; filename=\"DynamicIsland-CA.cer\""
            return response
        }
        router.get("/health") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            let payload = #"{"name":"灵动岛","version":1,"secure":true}"#
            return dataResponse(Data(payload.utf8), contentType: "application/json; charset=utf-8")
        }
        return router
    }

    private func handleConnection(
        inbound: WebSocketInboundStream,
        outbound: WebSocketOutboundWriter,
        remoteAddress: String
    ) async {
        let activity = MobileRemoteConnectionActivity()
        let session = UUID()
        var authenticated = false
        var acquired = false

        let timeoutTask = Task {
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled, await !activity.isAuthenticated() {
                await self.sendDenied(
                    MobileRemoteInputError.invalidMessage,
                    outbound: outbound
                )
                try? await outbound.close(.policyViolation, reason: "Authentication timeout")
            }
        }
        let watchdogTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                if await activity.isStale() {
                    self.input.releaseAll()
                    try? await outbound.close(.goingAway, reason: "Heartbeat timeout")
                    return
                }
            }
        }

        defer {
            timeoutTask.cancel()
            watchdogTask.cancel()
            input.releaseAll()
            if acquired {
                Task {
                    await self.coordinator.release(session: session)
                    await self.onConnectionState(nil)
                }
            }
        }

        do {
            for try await packet in inbound.messages(maxSize: MobileRemoteProtocol.maximumMessageBytes) {
                await activity.touch()
                switch packet {
                case .binary(let buffer):
                    guard authenticated,
                          let message = MobileRemoteBinaryMessage.decode(Data(buffer.readableBytesView)) else {
                        continue
                    }
                    switch message {
                    case .move(let dx, let dy):
                        input.move(dx: dx, dy: dy)
                    case .scroll(let dx, let dy):
                        input.scroll(dx: dx, dy: dy)
                    }

                case .text(let text):
                    if !authenticated {
                        guard let hello = try? MobileRemoteJSON.decoder.decode(
                            MobileRemoteHello.self,
                            from: Data(text.utf8)
                        ) else {
                            await sendDenied(.invalidMessage, outbound: outbound)
                            try? await outbound.close(.policyViolation, reason: "Invalid hello")
                            return
                        }
                        do {
                            let result = try await pairing.authenticate(
                                hello: hello,
                                remoteAddress: remoteAddress
                            )
                            guard await coordinator.acquire(session: session, deviceName: result.deviceName) else {
                                throw MobileRemoteInputError.busy
                            }
                            acquired = true
                            authenticated = true
                            await activity.markAuthenticated()
                            let welcome = MobileRemoteWelcome(
                                v: MobileRemoteProtocol.version,
                                host: hostInfo,
                                features: MobileRemoteFeatures(
                                    secure: true,
                                    accessibility: AXIsProcessTrusted(),
                                    pointer: true,
                                    gyroscope: true,
                                    appSwitching: true
                                ),
                                deviceName: result.deviceName,
                                token: result.token
                            )
                            try await send(welcome, outbound: outbound)
                            await sendApps(outbound: outbound)
                            await onConnectionState(result.deviceName)
                        } catch let error as MobileRemoteInputError {
                            await sendDenied(error, outbound: outbound)
                            try? await outbound.close(.policyViolation, reason: error.denialReason)
                            return
                        } catch {
                            await sendDenied(.invalidMessage, outbound: outbound)
                            try? await outbound.close(.unexpectedServerError, reason: "Authentication failed")
                            return
                        }
                        continue
                    }

                    guard let command = try? MobileRemoteJSON.decoder.decode(
                        MobileRemoteClientCommand.self,
                        from: Data(text.utf8)
                    ) else {
                        continue
                    }
                    await handleCommand(command, outbound: outbound)
                }
            }
        } catch {
            // The connection is already closing; defer releases all held input.
        }
    }

    private func handleCommand(
        _ command: MobileRemoteClientCommand,
        outbound: WebSocketOutboundWriter
    ) async {
        switch command.t {
        case "ping":
            try? await send(MobileRemotePong(id: command.id), outbound: outbound)
        case "apps":
            await sendApps(outbound: outbound)
        case "appAction":
            guard let appID = command.appId else { return }
            let activated = await MobileRemoteApplicationCatalog.shared.activate(id: appID)
            if !activated {
                try? await send(
                    MobileRemoteNotice(code: "app", message: "应用已退出，无法切换。"),
                    outbound: outbound
                )
            }
            await sendApps(outbound: outbound)
        case "button":
            guard let button = command.button, let operation = command.op else { return }
            switch operation {
            case "down": input.button(button, down: true)
            case "up": input.button(button, down: false)
            case "click": input.click(button, clicks: command.clicks ?? 1)
            default: break
            }
        case "release":
            input.releaseAll()
        default:
            break
        }
    }

    private func sendApps(outbound: WebSocketOutboundWriter) async {
        let apps = await MobileRemoteApplicationCatalog.shared.snapshot()
        try? await send(MobileRemoteAppsMessage(apps: apps), outbound: outbound)
    }

    private func sendDenied(
        _ error: MobileRemoteInputError,
        outbound: WebSocketOutboundWriter
    ) async {
        try? await send(
            MobileRemoteDenied(reason: error.denialReason, message: error.message),
            outbound: outbound
        )
    }

    private func send<T: Encodable>(
        _ message: T,
        outbound: WebSocketOutboundWriter
    ) async throws {
        guard let text = MobileRemoteJSON.text(message) else { return }
        try await outbound.write(.text(text))
    }

    private func webResourceResponse(
        named name: String,
        extension fileExtension: String,
        contentType: String,
        cacheControl: String = "no-store",
        includeCSP: Bool = false
    ) -> Response {
        let candidates = [
            Bundle.module.url(forResource: name, withExtension: fileExtension, subdirectory: "MobileRemote"),
            Bundle.module.url(forResource: name, withExtension: fileExtension)
        ]
        guard let url = candidates.compactMap({ $0 }).first,
              let data = try? Data(contentsOf: url) else {
            return Response(status: .internalServerError)
        }
        return dataResponse(
            data,
            contentType: contentType,
            cacheControl: cacheControl,
            includeCSP: includeCSP
        )
    }

    private func dataResponse(
        _ data: Data,
        contentType: String,
        cacheControl: String = "no-store",
        includeCSP: Bool = false
    ) -> Response {
        var headers = HTTPFields()
        headers[.contentType] = contentType
        headers[.cacheControl] = cacheControl
        headers[.xContentTypeOptions] = "nosniff"
        headers[HTTPField.Name("Referrer-Policy")!] = "no-referrer"
        headers[HTTPField.Name("Permissions-Policy")!] = "accelerometer=(self), gyroscope=(self)"
        if includeCSP {
            headers[HTTPField.Name("Content-Security-Policy")!] = [
                "default-src 'self'",
                "script-src 'self'",
                "style-src 'self'",
                "img-src 'self' data:",
                "connect-src 'self' wss:",
                "font-src 'self'",
                "manifest-src 'self'",
                "worker-src 'self'",
                "object-src 'none'",
                "base-uri 'none'",
                "frame-ancestors 'none'",
                "form-action 'none'"
            ].joined(separator: "; ")
        }
        return Response(
            status: .ok,
            headers: headers,
            body: .init(byteBuffer: ByteBuffer(bytes: data))
        )
    }
}
