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
    private var activeDeviceID: String?
    private var activeDeviceName: String?
    private var activeCloseHandler: (@Sendable () async -> Void)?

    func acquire(
        session: UUID,
        deviceID: String,
        deviceName: String,
        onPreempt: @escaping @Sendable () async -> Void
    ) -> (acquired: Bool, preemptedClose: (@Sendable () async -> Void)?) {
        if let currentSession = activeSession, currentSession != session {
            guard activeDeviceID == deviceID else {
                return (false, nil)
            }
            let previousClose = activeCloseHandler
            activeSession = session
            activeDeviceID = deviceID
            activeDeviceName = deviceName
            activeCloseHandler = onPreempt
            return (true, previousClose)
        }
        activeSession = session
        activeDeviceID = deviceID
        activeDeviceName = deviceName
        activeCloseHandler = onPreempt
        return (true, nil)
    }

    func release(session: UUID) -> Bool {
        guard activeSession == session else { return false }
        activeSession = nil
        activeDeviceID = nil
        activeDeviceName = nil
        activeCloseHandler = nil
        return true
    }
}

final class MobileRemoteBootstrapRuntime: @unchecked Sendable {
    private let port: Int
    private let remoteBaseURL: URL
    private let policy: MobileRemoteRequestPolicy
    private let certificateAuthorityDER: Data

    init(
        port: Int,
        remoteBaseURL: URL,
        policy: MobileRemoteRequestPolicy,
        certificateAuthorityDER: Data
    ) {
        self.port = port
        self.remoteBaseURL = remoteBaseURL
        self.policy = policy
        self.certificateAuthorityDER = certificateAuthorityDER
    }

    func run(onReady: @escaping @Sendable () async -> Void) async throws {
        let router = Router<BasicRequestContext>()

        router.get("/") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            return htmlResponse(setupPage(pairCode: pairingCode(from: request.uri.query)))
        }

        router.get("/ca.cer") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            var response = dataResponse(
                certificateAuthorityDER,
                contentType: "application/x-x509-ca-cert"
            )
            response.headers[.contentDisposition] = "attachment; filename=\"DynamicIsland-CA.crt\""
            return response
        }

        router.get("/health") { [self] request, _ in
            guard policy.allowsHostHeader(request.head.authority) else {
                return Response(status: .misdirectedRequest)
            }
            return dataResponse(
                Data(#"{"name":"灵动岛安装向导","secure":false}"#.utf8),
                contentType: "application/json; charset=utf-8"
            )
        }

        let app = Application(
            router: router,
            server: .http1(),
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

    private func pairingCode(from query: String?) -> String? {
        guard let query, !query.isEmpty else { return nil }
        var components = URLComponents()
        components.query = query
        guard let value = components.queryItems?
            .first(where: { $0.name == "pair" })?
            .value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased(),
            value.count == 6,
            value.unicodeScalars.allSatisfy({
                CharacterSet.alphanumerics.contains($0) && $0.isASCII
            }) else {
            return nil
        }
        return value
    }

    private func remoteURL(pairCode: String?) -> URL {
        guard let pairCode,
              var components = URLComponents(url: remoteBaseURL, resolvingAgainstBaseURL: false) else {
            return remoteBaseURL
        }
        components.queryItems = [URLQueryItem(name: "pair", value: pairCode)]
        return components.url ?? remoteBaseURL
    }

    private func setupPage(pairCode: String?) -> String {
        let remote = htmlEscape(remoteURL(pairCode: pairCode).absoluteString)
        let certificate = htmlEscape(remoteBaseURL.host ?? "这台 Mac")
        return """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
          <meta name="theme-color" content="#080808">
          <title>连接灵动岛</title>
          <style>
            :root {
              color-scheme: dark;
              --bg: #080808;
              --surface: #141414;
              --ink: #f3f4f0;
              --muted: #ababab;
              --line: #2a2a2a;
              --accent: #c9f58c;
              --accent-soft: #222d17;
              --warm: #f3bc79;
            }
            * { box-sizing: border-box; }
            body {
              min-height: 100vh;
              margin: 0;
              padding: max(24px, env(safe-area-inset-top)) 18px max(28px, env(safe-area-inset-bottom));
              display: grid;
              place-items: center;
              background: var(--bg);
              color: var(--ink);
              font-family: -apple-system, BlinkMacSystemFont, "MiSans", "Noto Sans SC", sans-serif;
            }
            main { width: min(100%, 430px); }
            .mark {
              width: 54px;
              height: 38px;
              margin: 0 auto 20px;
              border-radius: 22px;
              border: 1px solid var(--line);
              background: var(--surface);
              position: relative;
            }
            .mark::after {
              content: "";
              position: absolute;
              top: 12px;
              right: 12px;
              width: 10px;
              height: 10px;
              border-radius: 50%;
              background: var(--accent);
            }
            h1 { margin: 0; text-align: center; font-size: 30px; line-height: 1.15; }
            .lead {
              margin: 10px auto 24px;
              max-width: 360px;
              color: var(--muted);
              font-size: 15px;
              line-height: 1.55;
              text-align: center;
            }
            .card {
              padding: 18px;
              border: 1px solid var(--line);
              border-radius: 8px;
              background: var(--surface);
            }
            .step {
              display: grid;
              grid-template-columns: 28px 1fr;
              gap: 10px;
              align-items: start;
            }
            .step + .step { margin-top: 18px; padding-top: 18px; border-top: 1px solid var(--line); }
            .number {
              width: 28px;
              height: 28px;
              display: grid;
              place-items: center;
              border-radius: 50%;
              background: var(--accent-soft);
              color: var(--accent);
              font-weight: 750;
            }
            h2 { margin: 2px 0 5px; font-size: 16px; }
            p { margin: 0; color: var(--muted); font-size: 13px; line-height: 1.5; }
            .button {
              min-height: 46px;
              margin-top: 13px;
              display: flex;
              align-items: center;
              justify-content: center;
              border-radius: 8px;
              background: var(--surface);
              color: var(--accent);
              border: 1px solid var(--line);
              font-weight: 700;
              text-decoration: none;
            }
            .button.primary {
              background: var(--accent);
              border-color: var(--accent);
              color: var(--bg);
            }
            details {
              margin-top: 14px;
              padding: 12px 14px;
              border-radius: 8px;
              background: var(--surface);
              color: var(--muted);
              font-size: 12px;
              line-height: 1.55;
            }
            summary { color: var(--ink); font-weight: 650; cursor: pointer; }
            details ol { margin: 10px 0 0; padding-left: 20px; }
            .note { margin-top: 16px; font-size: 12px; text-align: center; }
            code { color: var(--warm); }
          </style>
        </head>
        <body>
          <main>
            <div class="mark" aria-hidden="true"></div>
            <h1>连接灵动岛</h1>
            <p class="lead">先让手机信任这台 Mac 的局域网证书，再打开遥控器。控制数据仍只在本机局域网内传输。</p>
            <section class="card">
              <div class="step">
                <span class="number">1</span>
                <div>
                  <h2>安装局域网证书</h2>
                  <p>证书由 <code>\(certificate)</code> 生成，只用于识别这台 Mac，不会授权访问其他网站。</p>
                  <a class="button" href="/ca.cer" download="DynamicIsland-CA.crt">下载证书</a>
                </div>
              </div>
              <div class="step">
                <span class="number">2</span>
                <div>
                  <h2>打开遥控器</h2>
                  <p>安装并信任证书后，点下方按钮。若配对码已更新，请重新扫描 Mac 上的二维码。</p>
                  <a class="button primary" href="\(remote)">打开遥控器</a>
                </div>
              </div>
            </section>
            <details>
              <summary>小米 HyperOS / MIUI 安装步骤</summary>
              <ol>
                <li>下载证书后，打开“设置 > 密码与安全 > 系统安全 > 加密与凭据”。</li>
                <li>进入“安装证书 > CA 证书”，选择刚下载的 DynamicIsland-CA.crt。</li>
                <li>返回这里，点“打开遥控器”，并在浏览器中允许局域网访问。</li>
              </ol>
            </details>
            <p class="note">只安装自己这台 Mac 导出的证书。若系统入口名称不同，可查找“凭据存储”或“安装证书”。</p>
          </main>
        </body>
        </html>
        """
    }

    private func htmlEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private func htmlResponse(_ html: String) -> Response {
        var response = dataResponse(
            Data(html.utf8),
            contentType: "text/html; charset=utf-8"
        )
        response.headers[HTTPField.Name("Content-Security-Policy")!] = [
            "default-src 'none'",
            "style-src 'unsafe-inline'",
            "img-src 'self' data:",
            "base-uri 'none'",
            "frame-ancestors 'none'",
            "form-action 'none'"
        ].joined(separator: "; ")
        return response
    }

    private func dataResponse(_ data: Data, contentType: String) -> Response {
        var headers = HTTPFields()
        headers[.contentType] = contentType
        headers[.cacheControl] = "no-store"
        headers[.xContentTypeOptions] = "nosniff"
        headers[HTTPField.Name("Referrer-Policy")!] = "no-referrer"
        headers[HTTPField.Name("X-Robots-Tag")!] = "noindex"
        return Response(
            status: .ok,
            headers: headers,
            body: .init(byteBuffer: ByteBuffer(bytes: data))
        )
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

actor MobileRemoteActiveSessionHub {
    static let shared = MobileRemoteActiveSessionHub()

    private var activeSession: UUID?
    private var activeOutbound: WebSocketOutboundWriter?

    func register(session: UUID, outbound: WebSocketOutboundWriter) {
        activeSession = session
        activeOutbound = outbound
    }

    func unregister(session: UUID) {
        if activeSession == session {
            activeSession = nil
            activeOutbound = nil
        }
    }

    func sendJSON<T: Encodable & Sendable>(_ message: T) async {
        guard let outbound = activeOutbound,
              let text = MobileRemoteJSON.text(message) else { return }
        try? await outbound.write(.text(text))
    }
}

private actor MobileRemoteScreenStreamGate {
    private var active = false
    private var inFlight = false
    private var lastSentAt: CFAbsoluteTime = 0

    func begin() {
        active = true
        inFlight = false
        lastSentAt = 0
    }

    func stop() {
        active = false
        inFlight = false
    }

    func ack() {
        inFlight = false
    }

    func tryAcquireSendSlot() -> Bool {
        guard active else { return false }
        let now = CFAbsoluteTimeGetCurrent()
        // 若上一帧尚未收到 ACK 且距发送不足 160ms，先跳过本帧防止网络队列堆积
        if inFlight && (now - lastSentAt) < 0.16 {
            return false
        }
        inFlight = true
        lastSentAt = now
        return true
    }
}

final class MobileRemoteServerRuntime: @unchecked Sendable {
    typealias ConnectionStateHandler = @Sendable (String?, String?) async -> Void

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
                _ = channel.setOption(ChannelOptions.tcpOption(.tcp_nodelay), value: 1)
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
        let screenGate = MobileRemoteScreenStreamGate()
        let session = UUID()
        let mediaConsumer = "mobile-remote-\(session.uuidString)"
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
            Task {
                await screenGate.stop()
                await MobileRemoteActiveSessionHub.shared.unregister(session: session)
            }
            Task { @MainActor in
                MobileRemoteScreenCapture.shared.stop()
            }
            if acquired {
                Task {
                    let released = await self.coordinator.release(session: session)
                    if released {
                        await self.onConnectionState(nil, nil)
                    }
                    await MainActor.run {
                        MediaPlayerStore.shared.setActive(false, consumer: mediaConsumer)
                    }
                }
            }
        }

        do {
            var lastTouchAt: CFAbsoluteTime = 0
            for try await packet in inbound.messages(maxSize: MobileRemoteProtocol.maximumMessageBytes) {
                let nowTouch = CFAbsoluteTimeGetCurrent()
                if nowTouch - lastTouchAt >= 1.0 {
                    lastTouchAt = nowTouch
                    await activity.touch()
                }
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
                            let acquisition = await coordinator.acquire(
                                session: session,
                                deviceID: result.deviceID,
                                deviceName: result.deviceName,
                                onPreempt: {
                                    try? await outbound.close(.goingAway, reason: "Replaced by reconnect")
                                }
                            )
                            guard acquisition.acquired else {
                                throw MobileRemoteInputError.busy
                            }
                            if let previousClose = acquisition.preemptedClose {
                                input.releaseAll()
                                await previousClose()
                            }
                            acquired = true
                            authenticated = true
                            await activity.markAuthenticated()
                            await MobileRemoteActiveSessionHub.shared.register(session: session, outbound: outbound)
                            let welcome = MobileRemoteWelcome(
                                v: MobileRemoteProtocol.version,
                                host: hostInfo,
                                features: MobileRemoteFeatures(
                                    secure: true,
                                    accessibility: AXIsProcessTrusted(),
                                    pointer: true,
                                    gyroscope: false,
                                    appSwitching: true,
                                    keyboard: true,
                                    shortcuts: true,
                                    media: true
                                ),
                                deviceName: result.deviceName,
                                token: result.token,
                                prefs: Self.loadClientPrefs()
                            )
                            try await send(welcome, outbound: outbound)
                            await sendApps(outbound: outbound)
                            await sendSystemState(outbound: outbound)
                            await onConnectionState(result.deviceID, result.deviceName)
                            await MainActor.run {
                                MediaPlayerStore.shared.setActive(true, consumer: mediaConsumer)
                            }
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
                    await handleCommand(command, outbound: outbound, screenGate: screenGate)
                }
            }
        } catch {
            // The connection is already closing; defer releases all held input.
        }
    }

    private func handleCommand(
        _ command: MobileRemoteClientCommand,
        outbound: WebSocketOutboundWriter,
        screenGate: MobileRemoteScreenStreamGate
    ) async {
        switch command.t {
        case "ping":
            try? await send(MobileRemotePong(id: command.id), outbound: outbound)
        case "apps":
            await sendApps(outbound: outbound, all: command.scope == "all")
        case "focusInput":
            guard let appID = command.appId else { return }
            let focused = await MobileRemoteApplicationCatalog.shared.focusInput(id: appID)
            try? await send(
                MobileRemoteFocusResult(id: command.id, appId: appID, focused: focused,
                    message: focused ? "输入框已就绪" : "已尝试切换应用，请在 Mac 选中对话输入框后重试。"),
                outbound: outbound
            )
        case "screen":
            await screenGate.begin()
            let zoomed = command.zoomed ?? false
            let errorMessage = await MobileRemoteScreenCapture.shared.startStreaming(zoomed: zoomed) { jpegData in
                Task {
                    guard await screenGate.tryAcquireSendSlot() else { return }
                    var packet = Data(capacity: jpegData.count + 1)
                    packet.append(0x10)
                    packet.append(jpegData)
                    try? await outbound.write(.binary(ByteBuffer(bytes: packet)))
                }
            }
            if let errorMessage {
                await screenGate.stop()
                try? await send(
                    MobileRemoteScreenMessage(image: nil, width: nil, height: nil, message: errorMessage),
                    outbound: outbound
                )
            }
        case "screenAck":
            await screenGate.ack()
        case "screenStop":
            await screenGate.stop()
            await MainActor.run {
                MobileRemoteScreenCapture.shared.stop()
            }
        case "aiNoticeAction":
            let act = command.action ?? "dismiss"
            let noticeId = command.noticeId
            let appName = command.appId
            await MainActor.run {
                AINotificationManager.shared.handleAction(act, noticeId: noticeId, appName: appName) { _, message in
                    guard act == "confirm" else { return }
                    Task {
                        try? await self.send(MobileRemoteNotice(code: "aiNotice", message: message), outbound: outbound)
                    }
                }
            }
        case "aiApproveOrEnter":
            let targetAppId = command.appId
            let result: (Bool, String) = await withCheckedContinuation { continuation in
                Task { @MainActor in
                    AINotificationManager.shared.tryApproveActiveOrTargetApp(bundleOrAppName: targetAppId) { ok, msg in
                        continuation.resume(returning: (ok, msg))
                    }
                }
            }
            try? await send(MobileRemoteNotice(code: "aiApprove", message: result.1), outbound: outbound)
        case "systemState":
            await sendSystemState(outbound: outbound)
        case "setLevel":
            guard let levelCommand = command.levelCommand else { return }
            let updated = await input.setLevel(levelCommand)
            try? await send(updated, outbound: outbound)
        case "appAction":
            guard let appID = command.appId else { return }
            let activated = await MobileRemoteApplicationCatalog.shared.activate(id: appID)
            if !activated {
                try? await send(
                    MobileRemoteNotice(code: "app", message: "无法打开这个应用，请刷新应用列表后重试。"),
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
        case "scroll":
            guard let operation = command.op.flatMap(MobileRemoteScrollOperation.init(rawValue:)) else { return }
            input.scrollPhase(operation)
        case "syncEdit":
            guard let edit = command.syncEdit else { return }
            let accepted = await input.syncEdit(edit)
            if !accepted {
                try? await send(
                    MobileRemoteNotice(code: "accessibility", message: "请在 Mac 的辅助功能设置中允许灵动岛。"),
                    outbound: outbound
                )
            }
        case "macVoice":
            guard let preset = command.macVoicePreset else { return }
            guard AXIsProcessTrusted() else {
                try? await send(
                    MobileRemoteNotice(code: "accessibility", message: "请在 Mac 的辅助功能设置中允许灵动岛。"),
                    outbound: outbound
                )
                return
            }
            if let appID = command.appId {
                _ = await MobileRemoteApplicationCatalog.shared.focusInput(id: appID)
            }
            input.triggerMacVoice(preset: preset, operation: command.op ?? "tap")
        case "savePrefs":
            if let prefs = command.prefs {
                Self.saveClientPrefs(prefs)
            }
        case "text", "key":
            var accepted = false
            var targetReady = true
            if command.t == "text", let appID = command.appId {
                targetReady = await MobileRemoteApplicationCatalog.shared.focusInput(id: appID)
            }
            if targetReady, let keyboardInput = command.keyboardInput {
                accepted = await input.type(keyboardInput)
                if accepted, command.t == "text", command.appId != nil, command.action == "submit" {
                    accepted = await input.type(.key(.enter))
                }
            }
            if command.t == "text", let id = command.id {
                try? await send(
                    MobileRemoteTextResult(
                        id: id,
                        accepted: accepted,
                        message: accepted ? nil : (targetReady
                            ? "Mac 未能输入文字，请检查辅助功能权限或文字长度。"
                            : "未找到应用的输入框，草稿已保留。请先在 Mac 选中对话输入框。")
                    ),
                    outbound: outbound
                )
            } else if !accepted {
                try? await send(
                    MobileRemoteNotice(code: "accessibility", message: "请在 Mac 的辅助功能设置中允许灵动岛。"),
                    outbound: outbound
                )
            }
        case "shortcut":
            guard let action = command.shortcutAction else { return }
            switch action {
            case .playPause, .prevTrack, .nextTrack:
                await MainActor.run {
                    let player = MediaPlayerStore.shared
                    switch action {
                    case .playPause: player.togglePlayPause()
                    case .prevTrack: player.previousTrack()
                    case .nextTrack: player.nextTrack()
                    default: break
                    }
                }
            case .toggleVibeGallery:
                await MainActor.run {
                    VibeCodingWindowController.shared.toggle()
                }
            case .mute:
                input.performShortcut(.mute)
                try? await Task.sleep(for: .milliseconds(45))
                await sendSystemState(outbound: outbound)
            default:
                guard AXIsProcessTrusted() else {
                    try? await send(
                        MobileRemoteNotice(code: "accessibility", message: "请在 Mac 的辅助功能设置中允许灵动岛。"),
                        outbound: outbound
                    )
                    return
                }
                input.performShortcut(action)
            }
        default:
            break
        }
    }

    private static let clientPrefsDefaultsKey = "mobileRemoteClientPrefsV1"
    private static let didMigrateMacVoiceFnSpaceKey = "mobileRemoteDidMigrateFnSpaceV1"

    private static func loadClientPrefs() -> MobileRemoteClientPrefs? {
        guard let data = UserDefaults.standard.data(forKey: clientPrefsDefaultsKey),
              var decoded = try? MobileRemoteJSON.decoder.decode(MobileRemoteClientPrefs.self, from: data) else {
            return nil
        }
        if !UserDefaults.standard.bool(forKey: didMigrateMacVoiceFnSpaceKey) {
            if decoded.macVoicePreset == nil || decoded.macVoicePreset == "rightOptionHold" {
                decoded.macVoicePreset = "fnSpace"
                saveClientPrefs(decoded)
            }
            UserDefaults.standard.set(true, forKey: didMigrateMacVoiceFnSpaceKey)
        }
        return decoded
    }

    private static func saveClientPrefs(_ prefs: MobileRemoteClientPrefs) {
        guard let data = try? MobileRemoteJSON.encoder.encode(prefs) else { return }
        UserDefaults.standard.set(data, forKey: clientPrefsDefaultsKey)
    }

    private func sendApps(outbound: WebSocketOutboundWriter, all: Bool = false) async {
        let apps = if all {
            await MobileRemoteApplicationCatalog.shared.allSnapshot()
        } else {
            await MobileRemoteApplicationCatalog.shared.snapshot()
        }
        try? await send(MobileRemoteAppsMessage(apps: apps, scope: all ? "all" : "running"), outbound: outbound)
    }

    private func sendSystemState(outbound: WebSocketOutboundWriter) async {
        let state = await input.systemState()
        try? await send(state, outbound: outbound)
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
        headers[HTTPField.Name("Permissions-Policy")!] = "accelerometer=(), gyroscope=()"
        if includeCSP {
            headers[HTTPField.Name("Content-Security-Policy")!] = [
                "default-src 'self'",
                "script-src 'self'",
                "style-src 'self'",
                "img-src 'self' data: blob:",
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
