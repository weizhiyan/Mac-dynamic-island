import AppKit
import ApplicationServices
import Combine
import Foundation
import Network
import SwiftUI

struct AINotificationEvent: Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case confirm
        case question
        case done
        case info
        case running // 兼容旧版外部脚本字段，不再弹出打扰
    }

    let id: String
    let kind: Kind
    let title: String
    let body: String
    let appName: String?
    let conversationId: String?
    let conversationTitle: String?
    let projectName: String?
    let workspacePath: String?
    let timestamp: TimeInterval

    init(
        id: String = UUID().uuidString,
        kind: Kind,
        title: String,
        body: String,
        appName: String? = nil,
        conversationId: String? = nil,
        conversationTitle: String? = nil,
        projectName: String? = nil,
        workspacePath: String? = nil,
        timestamp: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.body = body
        self.appName = appName
        self.conversationId = conversationId
        self.conversationTitle = conversationTitle
        self.projectName = projectName
        self.workspacePath = workspacePath
        self.timestamp = timestamp
    }
}

@MainActor
private final class AINotificationBannerModel: ObservableObject {
    enum ConfirmProgress: Equatable {
        case idle
        case approving
        case approved
        case warning(String)
    }

    @Published var event: AINotificationEvent?
    @Published var isVisible = false
    @Published var contentVisible = false
    @Published var confirmProgress: ConfirmProgress = .idle
}

@MainActor
final class AINotificationManager: ObservableObject {
    static let shared = AINotificationManager()
    static let localPort: UInt16 = 47892
    static let distributedNotificationName = Notification.Name("com.zhiyan.dynamicisland.aiNotify")
    private static let antigravityHookKey = "dynamic-island-notify"
    private static let hookScriptVersionMarker = "# dynamic-island-hook-v3"

    @Published private(set) var activeEvent: AINotificationEvent?
    @Published private(set) var isListening = false
    @Published private(set) var isAntigravityHookInstalled = false
    @Published private(set) var isClaudeCodeHookInstalled = false
    @Published private(set) var isCodexHookInstalled = false
    @Published private(set) var hookStatusMessage: String?

    private let bannerModel = AINotificationBannerModel()
    private var recentEvents: [String: AINotificationEvent] = [:]
    private var pendingQueue: [AINotificationEvent] = []
    private var dismissedKeys: [String: TimeInterval] = [:]
    private var recentFingerprints: [String: TimeInterval] = [:]
    private var listener: NWListener?
    private var listenerRestartWorkItem: DispatchWorkItem?
    private let listenerQueue = DispatchQueue(label: "com.zhiyan.dynamicisland.ai-notify.listener", qos: .utility)
    private var panel: NSPanel?
    private var dismissTimer: Timer?
    private var confirmWatchTimer: Timer?
    private var confirmWatchEventId: String?
    private var confirmWatchSeenButton = false
    private var confirmWatchMissCount = 0
    private var confirmWatchInFlight = false
    private var hidePanelWorkItem: DispatchWorkItem?
    private var contentRevealWorkItem: DispatchWorkItem?
    private var distributedObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()
    private var isIslandExpanded = false
    private var islandExpandedBottomY: CGFloat?

    private init() {
        refreshAllHookStatuses()

        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.distributedNotificationName,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            let rawKind = (info?["type"] as? String) ?? (info?["kind"] as? String) ?? "info"
            let kind = AINotificationEvent.Kind(rawValue: rawKind.lowercased()) ?? .info
            let title = (info?["title"] as? String) ?? Self.defaultTitle(for: kind)
            let body = (info?["body"] as? String) ?? ""
            let app = info?["app"] as? String
            let conversationId = (info?["conversationId"] as? String) ?? (info?["conversation_id"] as? String)
            let conversationTitle = (info?["conversationTitle"] as? String) ?? (info?["conversation_title"] as? String)
            let projectName = (info?["projectName"] as? String) ?? (info?["project"] as? String)
            let workspacePath = (info?["workspacePath"] as? String) ?? (info?["cwd"] as? String)
            Task { @MainActor [weak self] in
                self?.post(AINotificationEvent(
                    kind: kind,
                    title: title,
                    body: body,
                    appName: app,
                    conversationId: conversationId,
                    conversationTitle: conversationTitle,
                    projectName: projectName,
                    workspacePath: workspacePath
                ))
            }
        }

        SettingsStore.shared.$aiNotificationsEnabled
            .removeDuplicates()
            .sink { [weak self] enabled in
                if enabled {
                    self?.startListener()
                } else {
                    self?.dismissCurrent()
                    self?.stopListener()
                }
            }
            .store(in: &cancellables)
    }

    func startIfEnabled() {
        upgradeInstalledHooksIfNeeded()
        if SettingsStore.shared.aiNotificationsEnabled {
            startListener()
        }
    }

    func stop() {
        dismissCurrent()
        stopListener()
    }

    /// 联动主灵动岛展开/收起：主岛展开时通知胶囊同步顺滑下移避让至岛屿正下方，收起时自动弹回刘海下方，绝不互相遮挡。
    func setIslandExpanded(_ expanded: Bool, expandedBottomY: CGFloat?, duration: TimeInterval) {
        isIslandExpanded = expanded
        islandExpandedBottomY = expanded ? expandedBottomY : nil
        guard let panel, panel.isVisible, activeEvent != nil else { return }
        let targetFrame = bannerPanelFrame()
        let animDuration = duration > 0 ? min(max(duration * 0.85, 0.24), 0.48) : 0
        if animDuration > 0 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = animDuration
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.14, 0.36, 1.0)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }

    func sendTest(kind: AINotificationEvent.Kind) {
        let event: AINotificationEvent
        switch kind {
        case .confirm:
            event = AINotificationEvent(
                kind: .confirm,
                title: "Antigravity 请求执行授权",
                body: "编译并安装更新包 · 点「同意」切至对应对话自动授权，绝不误发输入。",
                appName: "Antigravity",
                projectName: "灵动岛"
            )
        case .question:
            event = AINotificationEvent(
                kind: .question,
                title: "Antigravity 向你提问",
                body: "你更偏向炭黑铂金光还是冰蓝边缘光？点击前往对应对话回复。",
                appName: "Antigravity",
                projectName: "灵动岛"
            )
        case .done:
            event = AINotificationEvent(
                kind: .done,
                title: "Antigravity 已完成",
                body: "灵动岛 · 本轮修改与构建已全部完成，点击前往查看。",
                appName: "Antigravity",
                projectName: "灵动岛"
            )
        case .info, .running:
            event = AINotificationEvent(
                kind: .info,
                title: "AI 提醒",
                body: "有新的 AI 状态更新，点击卡片查看详情。",
                appName: "Antigravity"
            )
        }
        post(event, force: true)
    }

    func post(_ event: AINotificationEvent, force: Bool = false) {
        // 已移除「正在运行」低价值提示，避免反复打扰
        guard event.kind != .running else { return }

        let settings = SettingsStore.shared
        guard force || settings.aiNotificationsEnabled else { return }

        // 智能免打扰：若用户此刻正坐在电脑前、且前台正看着触发通知的同一个对话页面，则不弹打扰；
        // 若用户在别的应用、或在同一应用的另一个对话/窗口、或已离开电脑超过 45 秒，则照常弹出并同步手机。
        if !force,
           settings.aiNotificationsSuppressInActivePage,
           let targetApp = findRunningApp(named: event.appName),
           let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.processIdentifier == targetApp.processIdentifier,
           !targetApp.isHidden {
            let idleSeconds = min(
                CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved),
                min(
                    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown),
                    min(
                        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown),
                        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .scrollWheel)
                    )
                )
            )
            if idleSeconds < 45 {
                let pid = targetApp.processIdentifier
                DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                    let viewingSame = Self.isUserViewingTargetConversation(pid: pid, event: event)
                    guard !viewingSame else { return }
                    Task { @MainActor [weak self] in
                        self?.presentEvent(event)
                    }
                }
                return
            }
        }

        presentEvent(event)
    }

    private func eventDismissKeys(for event: AINotificationEvent) -> [String] {
        var keys: [String] = []
        if let cid = event.conversationId?.trimmingCharacters(in: .whitespacesAndNewlines), !cid.isEmpty {
            keys.append("cid:\(cid)")
        }
        if let app = event.appName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !app.isEmpty {
            keys.append("app:\(app)")
        }
        return keys
    }

    private func isEventAlreadyDismissed(_ event: AINotificationEvent) -> Bool {
        for key in eventDismissKeys(for: event) {
            if let dismissedAt = dismissedKeys[key], event.timestamp <= dismissedAt + 0.05 {
                return true
            }
        }
        return false
    }

    private func isDuplicateBurst(_ event: AINotificationEvent) -> Bool {
        let now = Date().timeIntervalSince1970
        recentFingerprints = recentFingerprints.filter { now - $0.value < 6.0 }
        let fp = [
            event.kind.rawValue,
            event.appName?.lowercased() ?? "",
            event.conversationId ?? "",
            event.title,
            event.body
        ].joined(separator: "|")
        if let last = recentFingerprints[fp], now - last < 2.0 {
            return true
        }
        recentFingerprints[fp] = now
        return false
    }

    private func enqueuePending(_ event: AINotificationEvent) {
        pendingQueue.removeAll { existing in
            if let a = existing.conversationId, let b = event.conversationId, !a.isEmpty, a == b {
                return true
            }
            return existing.id == event.id
        }
        pendingQueue.append(event)
        if pendingQueue.count > 4 {
            pendingQueue.removeFirst(pendingQueue.count - 4)
        }
    }

    private func popNextPendingEvent() -> AINotificationEvent? {
        let now = Date().timeIntervalSince1970
        while !pendingQueue.isEmpty {
            let next = pendingQueue.removeFirst()
            if now - next.timestamp > 60 { continue }
            if isEventAlreadyDismissed(next) { continue }
            return next
        }
        return nil
    }

    private func presentEvent(_ event: AINotificationEvent, bypassDedup: Bool = false) {
        let settings = SettingsStore.shared

        // 防止异步前台检测返回前该对话已被 /dismiss 消除而复活幽灵弹窗
        guard !isEventAlreadyDismissed(event) else { return }

        // 防止同一事件在 2 秒内重复刷屏（如 Claude Code 同时触发 PermissionRequest + Notification）
        if !bypassDedup && isDuplicateBurst(event) {
            return
        }

        // 优先级保护：当前已有待处理的「授权」或「询问」弹窗时，绝不被低优先级的「已完成」顶掉；
        // 若另一条对话同时发来「授权/询问」，自动排入待处理队列，当前条处理完立刻顺滑顶上。
        if let current = activeEvent, current.kind == .confirm || current.kind == .question {
            let sameConversation: Bool = {
                if let a = current.conversationId, let b = event.conversationId, !a.isEmpty, !b.isEmpty {
                    return a == b
                }
                return false
            }()
            if !sameConversation {
                if event.kind == .done || event.kind == .info {
                    return
                }
                if event.kind == .confirm || event.kind == .question {
                    enqueuePending(event)
                    return
                }
            }
        }

        recentEvents[event.id] = event
        if recentEvents.count > 12 {
            let sortedKeys = recentEvents.values.sorted { $0.timestamp < $1.timestamp }.map(\.id)
            for key in sortedKeys.prefix(recentEvents.count - 12) {
                recentEvents.removeValue(forKey: key)
            }
        }

        stopConfirmResolutionWatcher()
        bannerModel.confirmProgress = .idle
        activeEvent = event
        showBanner(for: event)

        if settings.aiNotificationsPlaySound {
            let soundName: String = switch event.kind {
            case .confirm: "Glass"
            case .question: "Tink"
            default: "Pop"
            }
            NSSound(named: soundName)?.play()
        }

        if settings.aiNotificationsSyncToMobile {
            MobileRemoteManager.shared.broadcastAINotification(event)
        }

        dismissTimer?.invalidate()
        let duration: TimeInterval = switch event.kind {
        case .confirm: 24.0
        case .question: 24.0
        case .done: 5.5
        case .info, .running: 5.5
        }
        dismissTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismissCurrent()
            }
        }

        if event.kind == .confirm {
            startConfirmResolutionWatcher(for: event)
        }
    }

    /// 交互规则：
    /// - `focus`（点击卡片本身 /「回复」/「查看」）：激活应用并精准定位切换到对应的那个对话；
    /// - `confirm`（点击「同意」按钮）：优先在后台静默开启 Electron 无障碍树并精准点击授权按钮并校验是否生效（不跳转、不打断当前工作，绝不盲发 Return 回车键）；
    ///   仅当后台无法触达或 React 按钮只响应真实鼠标点击时，才切过去用真实坐标点击兜底。
    func handleAction(
        _ action: String,
        noticeId: String?,
        appName: String?,
        completion: (@MainActor @Sendable (Bool, String) -> Void)? = nil
    ) {
        let matchedEvent = (noticeId.flatMap { recentEvents[$0] }) ?? activeEvent
        let resolvedApp = appName ?? matchedEvent?.appName
        switch action {
        case "focus":
            focusConversation(event: matchedEvent, fallbackAppName: resolvedApp)
            dismissCurrent(syncMobile: true)
            completion?(true, "已切换到对应对话")
        case "confirm":
            confirmInTargetConversation(event: matchedEvent, fallbackAppName: resolvedApp, completion: completion)
        case "dismiss":
            if noticeId == nil || activeEvent?.id == noticeId {
                dismissCurrent(syncMobile: true)
            }
            completion?(true, "已关闭通知")
        default:
            completion?(false, "未知操作")
        }
    }

    /// 供手机端「同意」按钮调用：
    /// 1) 若当前有待处理的授权弹窗，直接走精准授权点击；
    /// 2) 否则在目标 AI 应用（或正在运行的 AI 应用 / 当前前台应用）中查找真实授权按钮并点击校验；
    /// 3) 绝不盲发 Return 回车键，找不到按钮或无辅助功能权限时返回明确诊断提示。
    func tryApproveActiveOrTargetApp(
        bundleOrAppName: String?,
        completion: @escaping @MainActor @Sendable (Bool, String) -> Void
    ) {
        let axTrusted = AXIsProcessTrusted()
        let cgPost = CGPreflightPostEventAccess()
        let frontName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "nil"
        let activeSummary = activeEvent.map { "\($0.kind.rawValue):\($0.appName ?? "nil")" } ?? "nil"
        let resolvedTarget = findRunningApp(named: bundleOrAppName)
            ?? findFallbackRunningAIApp()
            ?? NSWorkspace.shared.frontmostApplication
        Self.writeApproveDiagnostic([
            "entry=tryApproveActiveOrTargetApp",
            "axTrusted=\(axTrusted)",
            "cgPost=\(cgPost)",
            "reqApp=\(bundleOrAppName ?? "nil")",
            "activeEvent=\(activeSummary)",
            "frontmost=\(frontName)",
            "resolvedApp=\(resolvedTarget?.localizedName ?? "nil")(\((resolvedTarget?.bundleIdentifier) ?? "nil"))"
        ])

        if let active = activeEvent, active.kind == .confirm {
            confirmInTargetConversation(event: active, fallbackAppName: active.appName ?? bundleOrAppName, completion: completion)
            return
        }

        guard axTrusted else {
            let msg = "请在「系统设置 → 辅助功能」中重新勾选灵动岛"
            Self.writeApproveDiagnostic(["tryApprove:abort=axUntrusted"])
            completion(false, msg)
            return
        }

        guard let targetApp = resolvedTarget else {
            Self.writeApproveDiagnostic(["tryApprove:abort=noTargetApp"])
            completion(false, "未找到运行中的目标 AI 应用")
            return
        }
        let pid = targetApp.processIdentifier
        let appLabel = targetApp.localizedName ?? bundleOrAppName ?? "Unknown"
        let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid

        DispatchQueue.global(qos: .userInteractive).async {
            var diag: [String] = ["tryApprove:app=\(appLabel) pid=\(pid) frontmost=\(isFrontmost) cgPost=\(cgPost)"]
            Self.enableElectronAccessibility(pid: pid)
            let winTitles = Self.orderedWindows(pid: pid, hints: []).prefix(4).map { Self.axText($0) }
            diag.append("wins=[\(winTitles.joined(separator: ","))]")

            var result = Self.pressAndVerifyApprovalButton(pid: pid, hints: [], allowCoordinateFallback: isFrontmost, diag: &diag)
            if result == .notFound {
                usleep(180_000)
                result = Self.pressAndVerifyApprovalButton(pid: pid, hints: [], allowCoordinateFallback: isFrontmost, diag: &diag)
            }
            if result == .needsForegroundClick {
                Task { @MainActor in
                    targetApp.activate(options: [.activateAllWindows])
                    DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.16) {
                        let fg = Self.pressAndVerifyApprovalButton(pid: pid, hints: [], allowCoordinateFallback: true, diag: &diag)
                        Self.writeApproveDiagnostic(diag + ["tryApprove:fgResult=\(fg)"])
                        Task { @MainActor in
                            if fg == .approved {
                                completion(true, "已自动点击同意")
                            } else {
                                completion(false, "未在 \(appLabel) 中识别到授权按钮")
                            }
                        }
                    }
                }
                return
            }
            Self.writeApproveDiagnostic(diag + ["tryApprove:bgResult=\(result)"])
            Task { @MainActor in
                if result == .approved {
                    completion(true, "已自动点击同意")
                } else {
                    completion(false, "未在 \(appLabel) 中识别到授权按钮")
                }
            }
        }
    }

    private func findFallbackRunningAIApp() -> NSRunningApplication? {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let hints = ["antigravity", "cursor", "claude", "codex", "windsurf", "trae", "chatgpt", "warp", "iterm", "terminal"]
        for hint in hints {
            if let match = apps.first(where: {
                $0.localizedName?.lowercased().contains(hint) == true
                || $0.bundleIdentifier?.lowercased().contains(hint) == true
            }) {
                return match
            }
        }
        return nil
    }

    func dismissMatchingNotification(appName: String?, conversationId: String?) {
        let now = Date().timeIntervalSince1970
        let cleanCid = conversationId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanApp = appName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // 清理过期记录并写入消弹时间戳，防止在途异步通知复活幽灵弹窗
        dismissedKeys = dismissedKeys.filter { now - $0.value < 60.0 }
        if let cleanCid, !cleanCid.isEmpty {
            dismissedKeys["cid:\(cleanCid)"] = now
            pendingQueue.removeAll { $0.conversationId == cleanCid }
        } else if let cleanApp, !cleanApp.isEmpty {
            dismissedKeys["app:\(cleanApp)"] = now
            pendingQueue.removeAll {
                guard let app = $0.appName?.lowercased() else { return false }
                return app.contains(cleanApp) || cleanApp.contains(app)
            }
        }

        guard let current = activeEvent else { return }
        guard current.kind == .confirm || current.kind == .question else { return }
        if let cid = cleanCid, !cid.isEmpty,
           let currentCid = current.conversationId?.trimmingCharacters(in: .whitespacesAndNewlines), !currentCid.isEmpty {
            guard cid == currentCid else { return }
            dismissCurrent(syncMobile: true)
            return
        }
        if let app = cleanApp, !app.isEmpty,
           let currentApp = current.appName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !currentApp.isEmpty {
            if currentApp.contains(app) || app.contains(currentApp) {
                dismissCurrent(syncMobile: true)
            }
        }
    }

    func dismissCurrent(syncMobile: Bool = false) {
        let dismissedId = activeEvent?.id
        dismissTimer?.invalidate()
        dismissTimer = nil
        stopConfirmResolutionWatcher()
        contentRevealWorkItem?.cancel()
        contentRevealWorkItem = nil
        hidePanelWorkItem?.cancel()
        activeEvent = nil

        if syncMobile, SettingsStore.shared.aiNotificationsSyncToMobile {
            MobileRemoteManager.shared.broadcastAINotificationDismiss(id: dismissedId)
        }

        // 若队列里还有其他 AI 对话在等待授权/回复，直接无缝切换到下一条，不丢失任何并发提醒
        if let nextPending = popNextPendingEvent() {
            presentEvent(nextPending, bypassDedup: true)
            return
        }

        guard panel != nil else { return }
        withAnimation(.easeIn(duration: 0.13)) {
            bannerModel.contentVisible = false
        }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
            bannerModel.isVisible = false
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.activeEvent == nil else { return }
            self.panel?.orderOut(nil)
            self.bannerModel.event = nil
            self.bannerModel.confirmProgress = .idle
        }
        hidePanelWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: work)
    }

    /// 仅在 `.confirm` 弹窗展示期间运行极轻量监视器（每 0.65s 检查一次，弹窗消失立即销毁，平时 0 占用）：
    /// 若用户直接在 AI 页面里手动点了同意，检测到该授权按钮消失后立即自动收起顶部灵动岛弹窗并同步消除手机端提示。
    private func startConfirmResolutionWatcher(for event: AINotificationEvent) {
        stopConfirmResolutionWatcher()
        guard AXIsProcessTrusted(), let targetApp = findRunningApp(named: event.appName) else { return }
        let pid = targetApp.processIdentifier
        let hints = Self.matchHints(for: event)
        let watchedId = event.id
        confirmWatchEventId = watchedId
        confirmWatchSeenButton = false
        confirmWatchMissCount = 0
        confirmWatchInFlight = false

        confirmWatchTimer = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.activeEvent?.id == watchedId,
                      self.bannerModel.confirmProgress == .idle,
                      !self.confirmWatchInFlight else { return }
                self.confirmWatchInFlight = true
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    let hasButton = Self.hasExplicitApprovalButton(pid: pid, hints: hints)
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.confirmWatchInFlight = false
                        guard self.activeEvent?.id == watchedId,
                              self.bannerModel.confirmProgress == .idle else { return }
                        if hasButton {
                            self.confirmWatchSeenButton = true
                            self.confirmWatchMissCount = 0
                        } else if self.confirmWatchSeenButton {
                            self.confirmWatchMissCount += 1
                            if self.confirmWatchMissCount >= 2 {
                                self.dismissCurrent(syncMobile: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private func stopConfirmResolutionWatcher() {
        confirmWatchTimer?.invalidate()
        confirmWatchTimer = nil
        confirmWatchEventId = nil
        confirmWatchSeenButton = false
        confirmWatchMissCount = 0
        confirmWatchInFlight = false
    }

    // MARK: - 精准切至目标对话 & 安全点击授权按钮（绝不盲发回车）

    private func findRunningApp(named appName: String?) -> NSRunningApplication? {
        guard let raw = appName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let query = raw.lowercased()
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        if let exact = apps.first(where: {
            $0.localizedName?.lowercased() == query || $0.bundleIdentifier?.lowercased() == query
        }) {
            return exact
        }
        if let partial = apps.first(where: {
            $0.localizedName?.lowercased().contains(query) == true
            || $0.bundleIdentifier?.lowercased().contains(query) == true
        }) {
            return partial
        }
        // Codex CLI / Claude Code 常见宿主终端兜底
        if query == "codex" || query == "claude code" {
            let terminalHints = ["chatgpt", "codex", "cursor", "antigravity", "iterm", "warp", "terminal", "ghostty", "wezterm"]
            for hint in terminalHints {
                if let host = apps.first(where: { $0.localizedName?.lowercased().contains(hint) == true }) {
                    return host
                }
            }
        }
        return nil
    }

    private func focusConversation(event: AINotificationEvent?, fallbackAppName: String?) {
        guard let targetApp = findRunningApp(named: event?.appName ?? fallbackAppName) else { return }
        let pid = targetApp.processIdentifier
        let winHints = Self.windowHints(for: event)
        let convHints = Self.conversationHints(for: event)
        targetApp.activate(options: [.activateAllWindows])

        guard AXIsProcessTrusted(), (!winHints.isEmpty || !convHints.isEmpty) else { return }
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.10) {
            Self.enableElectronAccessibility(pid: pid)
            _ = Self.focusMatchingWindowAndConversation(pid: pid, windowHints: winHints, conversationHints: convHints, raiseWindow: true, allowCoordinateFallback: true)
        }
    }

    private enum ApprovalPressResult {
        case approved
        case needsForegroundClick
        case notFound
    }

    private func confirmInTargetConversation(
        event: AINotificationEvent?,
        fallbackAppName: String?,
        completion: (@MainActor @Sendable (Bool, String) -> Void)? = nil
    ) {
        let axTrusted = AXIsProcessTrusted()
        let cgPost = CGPreflightPostEventAccess()
        let requestedName = event?.appName ?? fallbackAppName
        let matchedApp = findRunningApp(named: requestedName) ?? findFallbackRunningAIApp()
        Self.writeApproveDiagnostic([
            "entry=confirmInTargetConversation",
            "progress=\(bannerModel.confirmProgress)",
            "axTrusted=\(axTrusted)",
            "cgPost=\(cgPost)",
            "reqApp=\(requestedName ?? "nil")",
            "matchedApp=\(matchedApp?.localizedName ?? "nil")(\((matchedApp?.bundleIdentifier) ?? "nil"))",
            "eventId=\(event?.id ?? "nil")"
        ])

        // 防连点重入保护
        guard bannerModel.confirmProgress == .idle else {
            Self.writeApproveDiagnostic(["confirm:abort=reentrant"])
            completion?(false, "正在处理中…")
            return
        }

        guard let targetApp = matchedApp else {
            Self.writeApproveDiagnostic(["confirm:abort=noRunningApp"])
            dismissCurrent(syncMobile: true)
            completion?(false, "未找到运行中的目标 AI 应用")
            return
        }
        let pid = targetApp.processIdentifier
        let winHints = Self.windowHints(for: event)
        let convHints = Self.conversationHints(for: event)
        let eventId = event?.id
        let expectedConvTitle = event?.conversationTitle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        stopConfirmResolutionWatcher()

        guard axTrusted else {
            let msg = "请在「系统设置 → 辅助功能」中重新勾选灵动岛"
            Self.writeApproveDiagnostic(["confirm:abort=axUntrusted"])
            withAnimation(.easeInOut(duration: 0.16)) {
                bannerModel.confirmProgress = .warning(msg)
            }
            dismissTimer?.invalidate()
            dismissTimer = Timer.scheduledTimer(withTimeInterval: 3.2, repeats: false) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.dismissCurrent(syncMobile: true)
                }
            }
            completion?(false, msg)
            return
        }

        withAnimation(.easeInOut(duration: 0.14)) {
            bannerModel.confirmProgress = .approving
        }
        dismissTimer?.invalidate()

        let alreadyFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        let appLabel = targetApp.localizedName ?? (event?.appName ?? fallbackAppName ?? "Unknown")

        // 阶段 1：全程在后台静默开启 Electron 无障碍树并精准点击授权按钮并验证消失（绝不主动抢夺前台焦点、绝不盲发 Return 回车）
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            var diag: [String] = ["app=\(appLabel) pid=\(pid) frontmost=\(alreadyFrontmost) cgPost=\(CGPreflightPostEventAccess()) convHints=\(convHints)"]
            Self.enableElectronAccessibility(pid: pid)

            var switchedConversationFirst = false
            // 多对话并发防错点保护：若能明确读出当前窗口停在「另一条对话」，先在后台切到目标对话再点授权按钮
            if let expectedTitle = expectedConvTitle, expectedTitle.count >= 2, !convHints.isEmpty {
                let windows = Self.orderedWindows(pid: pid, hints: winHints)
                if let win = windows.first {
                    let activeLabels = Self.collectActiveConversationLabels(in: win, windowFrame: Self.axFrame(win))
                    let prefixHint = expectedTitle.count > 14 ? String(expectedTitle.prefix(14)) : expectedTitle
                    if !activeLabels.isEmpty && !activeLabels.contains(where: { $0 == expectedTitle || $0.contains(prefixHint) || expectedTitle.contains($0) }) {
                        if Self.focusMatchingWindowAndConversation(pid: pid, windowHints: winHints, conversationHints: convHints, raiseWindow: false, allowCoordinateFallback: alreadyFrontmost) {
                            switchedConversationFirst = true
                            diag.append("phase1:switchedConvBeforePress")
                            usleep(320_000)
                        }
                    }
                }
            }

            // 第一次尝试：若目标窗口已有无障碍树，直接命中并校验消失
            var outcome = Self.pressAndVerifyApprovalButton(pid: pid, hints: winHints, allowCoordinateFallback: alreadyFrontmost, diag: &diag)

            // 第二次尝试：Electron 首次开启 AXManualAccessibility 需 ~220ms 渲染 DOM 无障碍树
            if outcome == .notFound {
                usleep(220_000)
                outcome = Self.pressAndVerifyApprovalButton(pid: pid, hints: winHints, allowCoordinateFallback: alreadyFrontmost, diag: &diag)
            }

            // 第三次尝试：若此前未切换过且尚未找到按钮，尝试在后台静默切换左侧栏/标签页到对应对话，再点授权按钮
            if outcome == .notFound && !switchedConversationFirst && !convHints.isEmpty {
                let switched = Self.focusMatchingWindowAndConversation(pid: pid, windowHints: winHints, conversationHints: convHints, raiseWindow: false, allowCoordinateFallback: alreadyFrontmost)
                if switched {
                    diag.append("phase1:switchedConvAfterMiss")
                    usleep(320_000)
                    outcome = Self.pressAndVerifyApprovalButton(pid: pid, hints: winHints, allowCoordinateFallback: alreadyFrontmost, diag: &diag)
                }
            }

            if outcome == .approved {
                Self.writeApproveDiagnostic(diag + ["result=phase1_approved"])
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if eventId == nil || self.activeEvent?.id == eventId {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.72)) {
                            self.bannerModel.confirmProgress = .approved
                        }
                        if SettingsStore.shared.aiNotificationsPlaySound {
                            NSSound(named: "Pop")?.play()
                        }
                        if SettingsStore.shared.aiNotificationsSyncToMobile {
                            MobileRemoteManager.shared.broadcastAINotificationDismiss(id: eventId)
                        }
                        self.dismissTimer?.invalidate()
                        self.dismissTimer = Timer.scheduledTimer(withTimeInterval: 0.85, repeats: false) { [weak self] _ in
                            Task { @MainActor [weak self] in
                                self?.dismissCurrent(syncMobile: false)
                            }
                        }
                    }
                    completion?(true, "已自动点击同意")
                }
                return
            }

            // 阶段 2（兜底）：当后台 AXPress 被 React 忽略、或窗口被最小化/在另一空间时，短暂切至目标窗口并使用真实坐标点击授权按钮（并恢复鼠标位置）
            Task { @MainActor [weak self] in
                guard let self else { return }
                targetApp.activate(options: [.activateAllWindows])
                DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                    // 等待目标应用真正切到前台（最多 400ms），避免坐标点击落到旧窗口
                    let activateStart = CFAbsoluteTimeGetCurrent()
                    while CFAbsoluteTimeGetCurrent() - activateStart < 0.40 {
                        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid {
                            break
                        }
                        usleep(30_000)
                    }
                    usleep(120_000)

                    Self.enableElectronAccessibility(pid: pid)
                    if !convHints.isEmpty || !winHints.isEmpty {
                        let focused = Self.focusMatchingWindowAndConversation(pid: pid, windowHints: winHints, conversationHints: convHints, raiseWindow: true, allowCoordinateFallback: true)
                        if focused {
                            diag.append("phase2:focusedTarget")
                            usleep(260_000)
                        }
                    }

                    var fgOutcome = Self.pressAndVerifyApprovalButton(pid: pid, hints: winHints, allowCoordinateFallback: true, diag: &diag)
                    if fgOutcome != .approved {
                        usleep(320_000)
                        fgOutcome = Self.pressAndVerifyApprovalButton(pid: pid, hints: winHints, allowCoordinateFallback: true, diag: &diag)
                    }

                    Self.writeApproveDiagnostic(diag + ["result=phase2_\(fgOutcome)"])
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if fgOutcome == .approved {
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.72)) {
                                self.bannerModel.confirmProgress = .approved
                            }
                            if SettingsStore.shared.aiNotificationsPlaySound {
                                NSSound(named: "Pop")?.play()
                            }
                            self.dismissTimer?.invalidate()
                            self.dismissTimer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: false) { [weak self] _ in
                                Task { @MainActor [weak self] in
                                    self?.dismissCurrent(syncMobile: true)
                                }
                            }
                            completion?(true, "已自动点击同意")
                        } else {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                self.bannerModel.confirmProgress = .warning("未识别到授权按钮，已为你打开页面")
                            }
                            self.dismissTimer?.invalidate()
                            self.dismissTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { [weak self] _ in
                                Task { @MainActor [weak self] in
                                    self?.dismissCurrent(syncMobile: true)
                                }
                            }
                            completion?(false, "未找到授权按钮，已切至对应对话")
                        }
                    }
                }
            }
        }
    }

    private nonisolated static func enableElectronAccessibility(pid: pid_t) {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.35)
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }

    /// 判断用户此刻是否正盯着触发本次通知的同一个对话页面（用于前台免打扰）：
    /// - 不同项目窗口 -> 返回 false（应弹窗）
    /// - 同一窗口但激活的对话/标签标题与本次事件不一致 -> 返回 false（后台其他对话应弹窗）
    /// - 同一对话页面（或授权按钮此刻正直接展示在用户眼前的聚焦窗口中）-> 返回 true（免打扰）
    private nonisolated static func isUserViewingTargetConversation(pid: pid_t, event: AINotificationEvent) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        enableElectronAccessibility(pid: pid)

        let appElement = AXUIElementCreateApplication(pid)
        var focusedWinRef: CFTypeRef?
        var focusedWindow: AXUIElement?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedWinRef) == .success,
           let win = focusedWinRef {
            focusedWindow = (win as! AXUIElement)
        }

        var windowsRef: CFTypeRef?
        let windows = (AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success)
            ? (windowsRef as? [AXUIElement] ?? []) : []
        if focusedWindow == nil {
            focusedWindow = windows.first
        }
        guard let targetFocusedWin = focusedWindow else { return false }

        // 1) 多窗口项目区分：若存在另一个明确匹配 projectName 的窗口，而当前聚焦窗口不是它 -> 正在看别的项目 -> 应弹窗
        if let project = event.projectName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), project.count >= 2 {
            let focusedTitle = axText(targetFocusedWin).lowercased()
            if !focusedTitle.isEmpty, !focusedTitle.contains(project) {
                let anotherMatches = windows.contains { win in
                    axText(win).lowercased().contains(project)
                }
                if anotherMatches {
                    return false
                }
            }
        }

        // 2) 检查当前聚焦窗口里，选中/活跃的对话标题是否与本次事件匹配
        let convTitleHint = event.conversationTitle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let focusedWinFrame = axFrame(targetFocusedWin)
        let selectedConvTitles = collectActiveConversationLabels(in: targetFocusedWin, windowFrame: focusedWinFrame)

        if let convHint = convTitleHint, convHint.count >= 2, !selectedConvTitles.isEmpty {
            let prefixHint = convHint.count > 14 ? String(convHint.prefix(14)) : convHint
            let matched = selectedConvTitles.contains { label in
                label == convHint || label.contains(prefixHint) || convHint.contains(label)
            }
            if matched {
                return true
            }
            // 聚焦窗口能明确读出当前选中对话名，且与触发事件的对话不同 -> 后台其他对话 -> 必须弹出！
            return false
        }

        // 3) 若是授权事件且尚未通过标题区分：短等 120ms 看授权按钮是否就展现在当前聚焦窗口里
        if event.kind == .confirm {
            if findBestApprovalButton(in: targetFocusedWin, windowFrame: focusedWinFrame) != nil {
                return true
            }
            usleep(120_000)
            return findBestApprovalButton(in: targetFocusedWin, windowFrame: focusedWinFrame) != nil
        }

        // 4) 提问或完成事件：若应用已在前台且只有一个同项目窗口（无法再细读标签时），保守认为用户正在当前页，避免打扰
        if let project = event.projectName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), project.count >= 2 {
            let focusedTitle = axText(targetFocusedWin).lowercased()
            if !focusedTitle.isEmpty, focusedTitle.contains(project) {
                return true
            }
        }
        return false
    }

    private nonisolated static func collectActiveConversationLabels(in window: AXUIElement, windowFrame: CGRect?) -> [String] {
        var results: [String] = []
        var visited = 0
        let deadline = CFAbsoluteTimeGetCurrent() + 0.40
        func walk(_ element: AXUIElement, depth: Int) {
            guard depth < 32, visited < 1600, results.count < 8, CFAbsoluteTimeGetCurrent() < deadline else { return }
            visited += 1

            var roleRef: CFTypeRef?
            let role = (AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success)
                ? (roleRef as? String ?? "") : ""
            if role == kAXMenuBarRole as String || role == kAXTextAreaRole as String || role == kAXTextFieldRole as String {
                return
            }

            var isSelected = false
            var selRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXSelectedAttribute as CFString, &selRef) == .success,
               let sel = selRef as? Bool, sel {
                isSelected = true
            }
            if !isSelected {
                var valRef: CFTypeRef?
                if role == kAXRadioButtonRole as String || role == "AXTab",
                   AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valRef) == .success,
                   let num = valRef as? Int, num == 1 {
                    isSelected = true
                }
            }

            if isSelected, let wf = windowFrame, let ef = axFrame(element), ef.height > 0, ef.height <= 90 {
                let inSidebar = ef.minX <= wf.minX + 440 && ef.maxX <= wf.minX + 540
                let inTopTabs = ef.minY <= wf.minY + 130
                if inSidebar || inTopTabs {
                    let label = axDeepText(element, maxDepth: 3).lowercased()
                    if label.count >= 2, label.count <= 120, !results.contains(label) {
                        results.append(label)
                    }
                }
            }

            var childrenRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
                  let children = childrenRef as? [AXUIElement] else { return }
            for child in children.prefix(80) {
                walk(child, depth: depth + 1)
                if results.count >= 8 || visited >= 1600 { return }
            }
        }
        walk(window, depth: 0)
        return results
    }

    /// 仅用于排序/定位窗口（允许包含项目名、工作区名、对话标题）。
    private nonisolated static func windowHints(for event: AINotificationEvent?) -> [String] {
        guard let event else { return [] }
        var hints: [String] = []
        if let project = event.projectName?.trimmingCharacters(in: .whitespacesAndNewlines), project.count >= 2 {
            hints.append(project)
        }
        if let workspace = event.workspacePath?.trimmingCharacters(in: .whitespacesAndNewlines), !workspace.isEmpty {
            let base = URL(fileURLWithPath: workspace).lastPathComponent
            if base.count >= 2, !hints.contains(base) {
                hints.append(base)
            }
        }
        if let title = event.conversationTitle?.trimmingCharacters(in: .whitespacesAndNewlines), title.count >= 2, !hints.contains(title) {
            hints.append(title)
        }
        return hints
    }

    /// 仅用于侧边栏/标签栏切换具体对话（严格排除 projectName，避免误点项目工作区文件夹）。
    private nonisolated static func conversationHints(for event: AINotificationEvent?) -> [String] {
        guard let event else { return [] }
        let projectLower = event.projectName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let workspaceLower = event.workspacePath.map { URL(fileURLWithPath: $0).lastPathComponent.lowercased() } ?? ""
        var hints: [String] = []
        if let title = event.conversationTitle?.trimmingCharacters(in: .whitespacesAndNewlines), title.count >= 2 {
            let lower = title.lowercased()
            if lower != projectLower && lower != workspaceLower {
                hints.append(title)
                if title.count > 16 {
                    hints.append(String(title.prefix(16)))
                }
            }
        }
        if let cid = event.conversationId?.trimmingCharacters(in: .whitespacesAndNewlines), cid.count >= 8 {
            hints.append(String(cid.prefix(8)))
        }
        return hints
    }

    private nonisolated static func matchHints(for event: AINotificationEvent?) -> [String] {
        windowHints(for: event)
    }

    private nonisolated static func orderedWindows(pid: pid_t, hints: [String]) -> [AXUIElement] {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.35)
        var windowsRef: CFTypeRef?
        var windows = (AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success)
            ? (windowsRef as? [AXUIElement] ?? []) : []

        // 同步把聚焦窗口放到候选表（部分 Electron/面板弹窗只在 focusedWindow 暴露）
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
           let fw = focusedRef {
            let focusedWin = (fw as! AXUIElement)
            if !windows.contains(where: { CFEqual($0, focusedWin) }) {
                windows.insert(focusedWin, at: 0)
            }
        }

        // 同时收集窗口上的 Sheet 弹窗（原生确认对话框常挂在 kAXSheetsAttribute）
        var expanded: [AXUIElement] = []
        for win in windows.prefix(8) {
            var sheetsRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(win, "AXSheets" as CFString, &sheetsRef) == .success,
               let sheets = sheetsRef as? [AXUIElement], !sheets.isEmpty {
                expanded.append(contentsOf: sheets)
            }
            expanded.append(win)
        }
        guard !expanded.isEmpty else { return [] }

        let loweredHints = hints.map { $0.lowercased() }
        if loweredHints.isEmpty {
            return Array(expanded.prefix(8))
        }
        var matched: [AXUIElement] = []
        var others: [AXUIElement] = []
        for win in expanded.prefix(10) {
            let winTitle = axText(win).lowercased()
            if !winTitle.isEmpty, loweredHints.contains(where: { winTitle.contains($0) }) {
                matched.append(win)
            } else {
                others.append(win)
            }
        }
        return matched + others
    }

    /// 先尝试把标题匹配的多窗口排前（仅当 raiseWindow == true 时抬升前台）；随后在左侧会话栏或顶部标签栏定位对应对话并点击切换。
    private nonisolated static func focusMatchingWindowAndConversation(
        pid: pid_t,
        windowHints: [String],
        conversationHints: [String],
        raiseWindow: Bool,
        allowCoordinateFallback: Bool = false
    ) -> Bool {
        let windows = orderedWindows(pid: pid, hints: windowHints)
        guard let targetWindow = windows.first else { return false }

        let loweredWinHints = windowHints.map { $0.lowercased() }
        var raisedSpecificWindow = false

        let winTitle = axText(targetWindow).lowercased()
        if raiseWindow {
            AXUIElementPerformAction(targetWindow, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(targetWindow, kAXMainAttribute as CFString, kCFBooleanTrue)
            if !winTitle.isEmpty, loweredWinHints.contains(where: { winTitle.contains($0) }) {
                raisedSpecificWindow = true
            }
        }

        let loweredConvHints = conversationHints.map { $0.lowercased() }
        guard !loweredConvHints.isEmpty else { return raisedSpecificWindow }

        let winFrame = axFrame(targetWindow)
        var visited = 0
        let deadline = CFAbsoluteTimeGetCurrent() + 0.85
        // 仅在左侧会话列表（窗口左 460pt）或顶部标签栏（窗口顶 140pt）内查找对应对话，绝不误触聊天消息区与输入框
        if let navTarget = findSidebarConversationMatch(
            in: targetWindow,
            hints: loweredConvHints,
            windowFrame: winFrame,
            depth: 0,
            visited: &visited,
            deadline: deadline
        ) {
            if pressElementOrAncestor(navTarget) {
                return true
            }
            if allowCoordinateFallback, let ef = axFrame(navTarget), ef.width >= 12, ef.height >= 10 {
                if clickScreenPointPreservingCursor(CGPoint(x: ef.midX, y: ef.midY)) {
                    return true
                }
            }
        }

        return raisedSpecificWindow
    }

    private nonisolated static func findSidebarConversationMatch(
        in element: AXUIElement,
        hints: [String],
        windowFrame: CGRect?,
        depth: Int,
        visited: inout Int,
        deadline: CFAbsoluteTime
    ) -> AXUIElement? {
        guard depth < 52, visited < 4500, CFAbsoluteTimeGetCurrent() < deadline else { return nil }
        visited += 1

        let batch = axBatchNode(element)
        let role = batch.role

        // 跳过输入控件与菜单栏
        if role == kAXTextAreaRole as String || role == kAXTextFieldRole as String || role == kAXMenuBarRole as String || role == kAXScrollBarRole as String {
            return nil
        }

        let children = batch.children
        let isSmallOrLeaf = children.count <= 4
        if isSmallOrLeaf, let winFrame = windowFrame, let elFrame = axFrame(element), elFrame.width > 0, elFrame.height > 0 {
            let inLeftSidebar = elFrame.minX <= winFrame.minX + 460 && elFrame.maxX <= winFrame.minX + 560
            let inTopTabBar = elFrame.minY <= winFrame.minY + 140 && elFrame.height <= 68
            if (inLeftSidebar || inTopTabBar) && elFrame.height <= 96 {
                let text = axReadableLabel(element, directTitle: batch.title, directDesc: batch.description, children: children, maxDepth: 2).lowercased()
                if !text.isEmpty, text.count <= 140 {
                    for hint in hints {
                        if text == hint || (hint.count >= 4 && text.contains(hint)) {
                            return element
                        }
                    }
                }
            }
        }

        for child in children.prefix(90) {
            if let found = findSidebarConversationMatch(in: child, hints: hints, windowFrame: windowFrame, depth: depth + 1, visited: &visited, deadline: deadline) {
                return found
            }
        }
        return nil
    }

    private nonisolated static func pressElementOrAncestor(_ element: AXUIElement) -> Bool {
        var current: AXUIElement? = element
        for _ in 0..<6 {
            guard let node = current else { break }
            var actionsRef: CFArray?
            if AXUIElementCopyActionNames(node, &actionsRef) == .success,
               let actions = actionsRef as? [String],
               actions.contains(kAXPressAction as String) {
                if AXUIElementPerformAction(node, kAXPressAction as CFString) == .success {
                    return true
                }
            }
            var parentRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(node, kAXParentAttribute as CFString, &parentRef) == .success,
               let parent = parentRef {
                current = (parent as! AXUIElement)
            } else {
                break
            }
        }
        return false
    }

    private nonisolated static func hasExplicitApprovalButton(pid: pid_t, hints: [String]) -> Bool {
        enableElectronAccessibility(pid: pid)
        let windows = orderedWindows(pid: pid, hints: hints)
        for window in windows.prefix(3) {
            if findBestApprovalButton(in: window, windowFrame: axFrame(window)) != nil {
                return true
            }
        }
        return false
    }

    private nonisolated static func pressAndVerifyApprovalButton(
        pid: pid_t,
        hints: [String],
        allowCoordinateFallback: Bool
    ) -> ApprovalPressResult {
        var ignored: [String] = []
        return pressAndVerifyApprovalButton(pid: pid, hints: hints, allowCoordinateFallback: allowCoordinateFallback, diag: &ignored)
    }

    /// 精准点击授权按钮并验证是否真正触发（兼容 React 忽略 AXPress、仅响应 pointerdown 及 Electron 首次点击只聚焦的场景）：
    /// 1) 先在后台调用 AXPress，等待 200ms 校验该授权按钮是否已消失；
    /// 2) 若 AXPress 未能让按钮消失：
    ///    - 当窗口已在前台（allowCoordinateFallback == true）时，自动读取按钮中心坐标执行真实 CGEvent 点击并还原鼠标原位，
    ///      并校验按钮是否真正消失；若仍在原位（Electron acceptsFirstMouse=false），补发第二下点击再校验；
    ///    - 当窗口在后台时，返回 `.needsForegroundClick`，由调用方激活目标窗口后再执行真实点击兜底。
    private nonisolated static func pressAndVerifyApprovalButton(
        pid: pid_t,
        hints: [String],
        allowCoordinateFallback: Bool,
        diag: inout [String]
    ) -> ApprovalPressResult {
        let windows = orderedWindows(pid: pid, hints: hints)
        diag.append("scan(fg=\(allowCoordinateFallback),wins=\(windows.count))")
        for (idx, window) in windows.prefix(6).enumerated() {
            let wf = axFrame(window)
            guard let found = findBestApprovalButtonMatch(in: window, windowFrame: wf, diag: &diag) else { continue }
            let btn = found.element
            let beforeFrame = axFrame(btn)
            diag.append("hit[w\(idx)]=\(found.label)@score\(found.score) frame=\(beforeFrame.map { "\(Int($0.midX)),\(Int($0.midY)),\(Int($0.width))x\(Int($0.height))" } ?? "nil")")

            let pressed = (AXUIElementPerformAction(btn, kAXPressAction as CFString) == .success)
                || pressElementOrAncestor(btn)

            if pressed {
                usleep(200_000)
                if !isSameApprovalButtonStillPresent(in: window, beforeFrame: beforeFrame) {
                    diag.append("axPress=verified")
                    return .approved
                }
                diag.append("axPress=ignoredByUI")
            } else {
                diag.append("axPress=failed")
            }

            if allowCoordinateFallback,
               let targetFrame = axFrame(btn) ?? beforeFrame,
               targetFrame.width >= 8, targetFrame.height >= 8 {
                let point = CGPoint(x: targetFrame.midX, y: targetFrame.midY)
                if clickScreenPointPreservingCursor(point) {
                    usleep(200_000)
                    if !isSameApprovalButtonStillPresent(in: window, beforeFrame: targetFrame) {
                        diag.append("cgClick1=verified")
                        return .approved
                    }
                    // Electron 首次点击常仅用于激活 WebView 焦点，补发第二下确认点击
                    usleep(50_000)
                    if clickScreenPointPreservingCursor(point) {
                        usleep(220_000)
                        if !isSameApprovalButtonStillPresent(in: window, beforeFrame: targetFrame) {
                            diag.append("cgClick2=verified")
                            return .approved
                        }
                        diag.append("cgClick2=stillPresent")
                    }
                } else {
                    diag.append("cgClick=unavailable")
                }
            }
            return .needsForegroundClick
        }
        return .notFound
    }

    private nonisolated static func isSameApprovalButtonStillPresent(in window: AXUIElement, beforeFrame: CGRect?) -> Bool {
        var ignored: [String] = []
        guard let stillThere = findBestApprovalButtonMatch(in: window, windowFrame: axFrame(window), diag: &ignored) else {
            return false
        }
        guard let bf = beforeFrame, let af = axFrame(stillThere.element) else {
            return true
        }
        return abs(af.midX - bf.midX) < 16 && abs(af.midY - bf.midY) < 16
    }

    private nonisolated static func writeApproveDiagnostic(_ lines: [String]) {
        let ts = ISO8601DateFormatter().string(from: Date())
        let entry = "[\(ts)] " + lines.joined(separator: " | ") + "\n"
        let path = "/tmp/dynamic-island-ai-approve.log"
        if let data = entry.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: path),
               let fh = FileHandle(forWritingAtPath: path) {
                fh.seekToEndOfFile()
                fh.write(data)
                try? fh.close()
            } else {
                try? data.write(to: URL(fileURLWithPath: path))
            }
        }
    }

    private nonisolated static func clickScreenPointPreservingCursor(_ point: CGPoint) -> Bool {
        guard CGPreflightPostEventAccess(),
              let source = CGEventSource(stateID: .hidSystemState) else { return false }
        let previousLocation = CGEvent(source: nil)?.location
        guard let move = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left),
              let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else {
            return false
        }
        move.post(tap: .cghidEventTap)
        usleep(18_000)
        down.post(tap: .cghidEventTap)
        usleep(22_000)
        up.post(tap: .cghidEventTap)
        if let prev = previousLocation {
            usleep(20_000)
            if let restore = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: prev, mouseButton: .left) {
                restore.post(tap: .cghidEventTap)
            }
        }
        return true
    }

    private struct ApprovalButtonMatch {
        let element: AXUIElement
        let label: String
        let score: Int
    }

    private nonisolated static func findBestApprovalButton(in window: AXUIElement, windowFrame: CGRect?) -> AXUIElement? {
        var ignored: [String] = []
        return findBestApprovalButtonMatch(in: window, windowFrame: windowFrame, diag: &ignored)?.element
    }

    private nonisolated static func findBestApprovalButtonMatch(
        in window: AXUIElement,
        windowFrame: CGRect?,
        diag: inout [String]
    ) -> ApprovalButtonMatch? {
        let primaryAllow = [
            "allow once", "allow", "allow this conversation", "allow for this conversation",
            "allow this session", "allow for this session", "always allow", "allow all",
            "allow command", "allow & run", "approve", "approve all", "proceed",
            "accept", "accept all", "accept changes", "confirm", "yes, allow", "yes, proceed",
            "允许一次", "仅允许一次", "允许本次", "允许此会话", "允许此对话", "允许", "始终允许",
            "全部允许", "允许全部", "同意", "同意并执行", "批准", "确认执行", "继续执行", "接受", "全部接受"
        ]
        let secondaryAllow = [
            "run command", "execute command", "run tool", "confirm run", "keep all", "allow and run",
            "执行命令", "运行命令", "确认"
        ]
        let contextualAllow = [
            "run", "continue", "yes", "ok", "运行", "执行", "继续", "好", "好的"
        ]
        // 严格只拦截负面/无关操作词，绝不把 terminal/build/debug 等可能出现在按钮 tooltip 里的词误杀
        let denyExactOrPrefix = [
            "send", "submit", "cancel", "deny", "reject", "stop", "close", "dismiss", "decline",
            "don't", "do not", "never", "skip", "edit", "copy", "retry", "new chat", "settings",
            "run test", "run all", "run task", "run file", "run code", "run without",
            "发送", "提交", "取消", "拒绝", "不允许", "停止", "关闭", "忽略", "跳过", "编辑",
            "复制", "重试", "设置", "新建", "全部运行", "运行测试", "运行项目"
        ]
        let denyContains = [
            "deny", "reject", "cancel", "decline", "don't allow", "do not allow", "never allow",
            "拒绝", "取消", "不允许", "忽略", "停止"
        ]

        var bestElement: AXUIElement?
        var bestLabel = ""
        var bestScore = 0
        var visited = 0
        var sampleButtons: [String] = []
        let t0 = CFAbsoluteTimeGetCurrent()
        let deadline = t0 + 1.40

        func normalizeLabel(_ raw: String) -> String {
            var s = raw.lowercased()
            // 去除括号内快捷键提示，例如 (⌘↵) / (alt+enter) / (cmd+enter)
            if let regex = try? NSRegularExpression(pattern: #"\s*[\(（][^\)）]{1,20}(?:⌘|⌃|⌥|⇧|↵|⏎|↩|cmd|alt|ctrl|shift|option|enter|return|esc)[^\)）]{0,12}[\)）]"#, options: .caseInsensitive) {
                s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
            }
            let noiseTokens = [
                "⌘", "⌃", "⌥", "⇧", "↵", "⏎", "↩", "▾", "▼", "›", "→",
                "cmd+enter", "alt+enter", "ctrl+enter", "opt+enter",
                "cmd+return", "alt+return", "ctrl+return",
                "cmd+", "alt+", "ctrl+", "shift+", "option+",
                "\n", "\r", "\t"
            ]
            for tok in noiseTokens {
                s = s.replacingOccurrences(of: tok, with: " ")
            }
            while s.contains("  ") {
                s = s.replacingOccurrences(of: "  ", with: " ")
            }
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func matchesKeyword(_ label: String, keyword: String) -> Bool {
            if label == keyword { return true }
            if label.hasPrefix(keyword + " ") || label.hasPrefix(keyword + "(") || label.hasPrefix(keyword + "（") {
                return true
            }
            return false
        }

        func isDenied(_ label: String) -> Bool {
            if denyContains.contains(where: { label.contains($0) }) { return true }
            return denyExactOrPrefix.contains(where: { matchesKeyword(label, keyword: $0) })
        }

        func walk(_ element: AXUIElement, depth: Int, insideWebArea: Bool) {
            guard depth < 64, visited < 10_000, CFAbsoluteTimeGetCurrent() < deadline else { return }
            visited += 1

            let batch = axBatchNode(element)
            let role = batch.role

            if role == kAXMenuBarRole as String
                || role == kAXToolbarRole as String
                || role == kAXTextAreaRole as String
                || role == kAXTextFieldRole as String
                || role == kAXComboBoxRole as String
                || role == kAXScrollBarRole as String {
                return
            }

            let inWeb = insideWebArea || role == "AXWebArea"
            let subrole = batch.subrole
            let children = batch.children

            let isStrictButton = role == kAXButtonRole as String
                || role == kAXMenuButtonRole as String
                || subrole == "AXButton"

            // 兼容 Electron React `<div role="button">`：只对叶节点或极小容器（<=4 子节点）做轻量检测，避免对成千上万包装 div 发额外 IPC
            var isClickableWebGroup = false
            if !isStrictButton && inWeb && role == kAXGroupRole as String && children.count <= 4 {
                let quickText = !batch.title.isEmpty || !batch.description.isEmpty || !children.isEmpty
                if quickText {
                    var actionsRef: CFArray?
                    if AXUIElementCopyActionNames(element, &actionsRef) == .success,
                       let actions = actionsRef as? [String],
                       actions.contains(kAXPressAction as String) {
                        isClickableWebGroup = true
                    }
                }
            }

            if isStrictButton || isClickableWebGroup {
                if batch.enabled {
                    let rawLabel = axReadableLabel(element, directTitle: batch.title, directDesc: batch.description, children: children, maxDepth: 3)
                    let label = normalizeLabel(rawLabel)
                    if !label.isEmpty, sampleButtons.count < 14, !sampleButtons.contains(label) {
                        sampleButtons.append(label)
                    }
                    if !label.isEmpty, label.count <= 48, !isDenied(label) {
                        var score = 0
                        if primaryAllow.contains(where: { matchesKeyword(label, keyword: $0) }) {
                            score = isStrictButton ? 100 : 94
                        } else if secondaryAllow.contains(where: { matchesKeyword(label, keyword: $0) }) {
                            score = isStrictButton ? 86 : 80
                        } else if inWeb && contextualAllow.contains(where: { matchesKeyword(label, keyword: $0) }) {
                            score = isStrictButton ? 70 : 62
                        }

                        if score > 0 {
                            let elFrame = axFrame(element)
                            let inTopChrome: Bool
                            if let wf = windowFrame, let ef = elFrame {
                                inTopChrome = ef.minY < wf.minY + 48 || ef.width <= 1 || ef.height <= 1
                            } else {
                                inTopChrome = false
                            }
                            if !inTopChrome {
                                if role == kAXButtonRole as String { score += 6 }
                                // 避开分体按钮右侧极窄下拉箭头（宽 < 28pt）
                                if let ef = elFrame, ef.width >= 32 { score += 4 }
                                if let wf = windowFrame, let ef = elFrame, ef.midY > wf.minY + wf.height * 0.30 {
                                    score += 6
                                }
                                if score > bestScore {
                                    bestScore = score
                                    bestElement = element
                                    bestLabel = label
                                    if bestScore >= 116 { return }
                                }
                            }
                        }
                    }
                }
                if isStrictButton { return }
            }

            guard !children.isEmpty else { return }
            // 倒序遍历：AI 聊天审批栏永远在会话流最底部，倒序可第一时间命中且不被长对话历史淹没
            for child in children.reversed().prefix(160) {
                walk(child, depth: depth + 1, insideWebArea: inWeb)
                if bestScore >= 116 || visited >= 10_000 || CFAbsoluteTimeGetCurrent() >= deadline { return }
            }
        }

        walk(window, depth: 0, insideWebArea: false)
        let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
        if bestElement == nil {
            diag.append("miss(visited=\(visited),ms=\(elapsedMs),btns=[\(sampleButtons.prefix(8).joined(separator: ","))])")
        }
        guard let matched = bestElement else { return nil }
        return ApprovalButtonMatch(element: matched, label: bestLabel, score: bestScore)
    }

    private struct AXBatchNode {
        let role: String
        let subrole: String
        let title: String
        let description: String
        let enabled: Bool
        let children: [AXUIElement]
    }

    /// 单次批量 IPC 读取节点的 6 个高频属性，比逐个属性读取快 4–5 倍。
    private nonisolated static func axBatchNode(_ element: AXUIElement) -> AXBatchNode {
        let attrs: [CFString] = [
            kAXRoleAttribute as CFString,
            kAXSubroleAttribute as CFString,
            kAXTitleAttribute as CFString,
            kAXDescriptionAttribute as CFString,
            kAXEnabledAttribute as CFString,
            kAXChildrenAttribute as CFString
        ]
        var valuesRef: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, attrs as CFArray, [], &valuesRef) == .success,
              let values = valuesRef as? [Any], values.count == 6 else {
            var rRef: CFTypeRef?
            let role = (AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &rRef) == .success) ? (rRef as? String ?? "") : ""
            var cRef: CFTypeRef?
            let children = (AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &cRef) == .success) ? (cRef as? [AXUIElement] ?? []) : []
            return AXBatchNode(role: role, subrole: "", title: "", description: "", enabled: true, children: children)
        }
        let role = (values[0] as? String) ?? ""
        let subrole = (values[1] as? String) ?? ""
        let title = ((values[2] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let desc = ((values[3] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let enabled = (values[4] as? Bool) ?? true
        let children = (values[5] as? [AXUIElement]) ?? []
        return AXBatchNode(role: role, subrole: subrole, title: title, description: desc, enabled: enabled, children: children)
    }

    /// 优先取 AXTitle 和直接子级静态文字，再回退到 AXDescription/AXHelp，避免长 tooltip 覆盖真实按钮文案。
    private nonisolated static func axReadableLabel(
        _ element: AXUIElement,
        directTitle: String,
        directDesc: String,
        children: [AXUIElement],
        maxDepth: Int
    ) -> String {
        if !directTitle.isEmpty { return directTitle }
        if maxDepth > 0 && !children.isEmpty {
            var parts: [String] = []
            for child in children.prefix(6) {
                let sub = axDeepText(child, maxDepth: maxDepth - 1)
                if !sub.isEmpty { parts.append(sub) }
            }
            let joined = parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { return joined }
        }
        if !directDesc.isEmpty { return directDesc }
        return axText(element)
    }

    private nonisolated static func axFrame(_ element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, let sizeVal = sizeRef else {
            return nil
        }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    private nonisolated static func axText(_ element: AXUIElement) -> String {
        for attr in [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXValueAttribute] {
            var ref: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success,
               let text = ref as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }

    /// 兼容 Electron/React `<button><span>Allow</span></button>`：当按钮本身 AXTitle 为空时，向内提取子级 AXStaticText 文案。
    private nonisolated static func axDeepText(_ element: AXUIElement, maxDepth: Int) -> String {
        let direct = axText(element)
        if !direct.isEmpty { return direct }
        guard maxDepth > 0 else { return "" }
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return ""
        }
        var parts: [String] = []
        for child in children.prefix(8) {
            let sub = axDeepText(child, maxDepth: maxDepth - 1)
            if !sub.isEmpty {
                parts.append(sub)
            }
        }
        return parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 多 AI 工具一键全局通知适配（Antigravity / Claude Code / Codex）

    func refreshAllHookStatuses() {
        refreshAntigravityHookStatus()
        refreshClaudeCodeHookStatus()
        refreshCodexHookStatus()
    }

    /// 若用户之前已接入钩子，启动新版灵动岛时自动将旧脚本平滑升级为 v2（拆分授权/询问、移除运行中、强化提问识别与对话定位）
    private func upgradeInstalledHooksIfNeeded() {
        if isAntigravityHookInstalled,
           let content = try? String(contentsOf: antigravityHookScriptURL, encoding: .utf8),
           !content.contains(Self.hookScriptVersionMarker) {
            _ = installAntigravityHook()
        }
        if isClaudeCodeHookInstalled,
           let content = try? String(contentsOf: claudeHookScriptURL, encoding: .utf8),
           !content.contains(Self.hookScriptVersionMarker) {
            _ = installClaudeCodeHook()
        }
        if isCodexHookInstalled,
           let content = try? String(contentsOf: codexHookScriptURL, encoding: .utf8),
           !content.contains(Self.hookScriptVersionMarker) {
            _ = installCodexHook()
        }
    }

    private var homeDir: URL { FileManager.default.homeDirectoryForCurrentUser }

    // 1) Antigravity
    private var antigravityConfigDir: URL { homeDir.appendingPathComponent(".gemini/config", isDirectory: true) }
    private var antigravityHooksJSONURL: URL { antigravityConfigDir.appendingPathComponent("hooks.json") }
    private var antigravityHookScriptURL: URL {
        antigravityConfigDir.appendingPathComponent("hooks/dynamic-island-notify.sh")
    }

    func refreshAntigravityHookStatus() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: antigravityHookScriptURL.path),
              let data = try? Data(contentsOf: antigravityHooksJSONURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = json[Self.antigravityHookKey] as? [String: Any] else {
            isAntigravityHookInstalled = false
            return
        }
        isAntigravityHookInstalled = (entry["enabled"] as? Bool) ?? true
    }

    @discardableResult
    func installAntigravityHook() -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: antigravityHookScriptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.antigravityHookScriptContent.write(to: antigravityHookScriptURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: antigravityHookScriptURL.path)

            var root: [String: Any] = [:]
            if let existingData = try? Data(contentsOf: antigravityHooksJSONURL),
               let existingObj = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any] {
                root = existingObj
            }

            let commandPath = "~/.gemini/config/hooks/dynamic-island-notify.sh"
            // PreToolUse 捕获授权/提问/方案确认；PostToolUse & PreInvocation 仅用于用户在页面内操作后自动静默消除旧弹窗（绝不弹「正在运行」打扰）
            root[Self.antigravityHookKey] = [
                "enabled": true,
                "PreInvocation": [
                    ["type": "command", "command": commandPath, "timeout": 5]
                ],
                "PreToolUse": [
                    [
                        "matcher": "ask_question|run_command|write_file|edit_file",
                        "hooks": [
                            ["type": "command", "command": commandPath, "timeout": 5]
                        ]
                    ]
                ],
                "PostToolUse": [
                    [
                        "matcher": "ask_question|run_command|write_file|edit_file",
                        "hooks": [
                            ["type": "command", "command": commandPath, "timeout": 5]
                        ]
                    ]
                ],
                "Stop": [
                    ["type": "command", "command": commandPath, "timeout": 5]
                ]
            ]

            let encoded = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
            try encoded.write(to: antigravityHooksJSONURL, options: .atomic)
            refreshAntigravityHookStatus()
            hookStatusMessage = "已接入 Antigravity 通知钩子（已拆分授权与询问，强化提问识别并关闭运行中打扰）。"
            return true
        } catch {
            hookStatusMessage = "写入 Antigravity 配置失败：\(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func uninstallAntigravityHook() -> Bool {
        let fm = FileManager.default
        do {
            if let existingData = try? Data(contentsOf: antigravityHooksJSONURL),
               var root = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any] {
                root.removeValue(forKey: Self.antigravityHookKey)
                let encoded = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
                try encoded.write(to: antigravityHooksJSONURL, options: .atomic)
            }
            try? fm.removeItem(at: antigravityHookScriptURL)
            refreshAntigravityHookStatus()
            hookStatusMessage = "已移除 Antigravity 通知钩子。"
            return true
        } catch {
            hookStatusMessage = "移除 Antigravity 钩子失败：\(error.localizedDescription)"
            return false
        }
    }

    // 2) Claude Code（同时覆盖通过 Claude Code 调用 DeepSeek / Claude 等模型）
    private var claudeSettingsURL: URL { homeDir.appendingPathComponent(".claude/settings.json") }
    private var claudeHookScriptURL: URL { homeDir.appendingPathComponent(".claude/hooks/dynamic-island-claude-notify.sh") }

    func refreshClaudeCodeHookStatus() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: claudeHookScriptURL.path),
              let raw = try? String(contentsOf: claudeSettingsURL, encoding: .utf8) else {
            isClaudeCodeHookInstalled = false
            return
        }
        isClaudeCodeHookInstalled = raw.contains("dynamic-island-claude-notify.sh")
    }

    @discardableResult
    func installClaudeCodeHook() -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: claudeHookScriptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.claudeHookScriptContent.write(to: claudeHookScriptURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claudeHookScriptURL.path)

            var root: [String: Any] = [:]
            if let existingData = try? Data(contentsOf: claudeSettingsURL),
               let existingObj = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any] {
                root = existingObj
            }
            var hooks = (root["hooks"] as? [String: Any]) ?? [:]
            let cmd = claudeHookScriptURL.path

            // 清理旧配置，注册授权/询问/完成与页面操作后自动消弹钩子（UserPromptSubmit & PostToolUse 仅消弹，不弹「正在运行」）
            for oldEvent in ["UserPromptSubmit", "PostToolUse", "Notification", "PermissionRequest", "Stop"] {
                if var groups = hooks[oldEvent] as? [[String: Any]] {
                    groups.removeAll { group in
                        guard let list = group["hooks"] as? [[String: Any]] else { return false }
                        return list.contains { ($0["command"] as? String)?.contains("dynamic-island-claude-notify.sh") == true }
                    }
                    if groups.isEmpty { hooks.removeValue(forKey: oldEvent) }
                    else { hooks[oldEvent] = groups }
                }
            }

            let events = ["UserPromptSubmit", "PostToolUse", "Notification", "PermissionRequest", "Stop"]
            for eventName in events {
                var groups = (hooks[eventName] as? [[String: Any]]) ?? []
                let entry: [String: Any] = [
                    "matcher": "",
                    "hooks": [
                        ["type": "command", "command": cmd, "timeout": 5]
                    ]
                ]
                groups.append(entry)
                hooks[eventName] = groups
            }
            root["hooks"] = hooks
            let encoded = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
            try encoded.write(to: claudeSettingsURL, options: .atomic)
            refreshClaudeCodeHookStatus()
            hookStatusMessage = "已接入 Claude Code 通知钩子（已拆分授权与询问，使用 DeepSeek / Claude 模型自动生效）。"
            return true
        } catch {
            hookStatusMessage = "写入 Claude Code 配置失败：\(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func uninstallClaudeCodeHook() -> Bool {
        let fm = FileManager.default
        do {
            if let existingData = try? Data(contentsOf: claudeSettingsURL),
               var root = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any],
               var hooks = root["hooks"] as? [String: Any] {
                for key in Array(hooks.keys) {
                    if var groups = hooks[key] as? [[String: Any]] {
                        groups.removeAll { group in
                            guard let list = group["hooks"] as? [[String: Any]] else { return false }
                            return list.contains { ($0["command"] as? String)?.contains("dynamic-island-claude-notify.sh") == true }
                        }
                        if groups.isEmpty { hooks.removeValue(forKey: key) }
                        else { hooks[key] = groups }
                    }
                }
                if hooks.isEmpty { root.removeValue(forKey: "hooks") }
                else { root["hooks"] = hooks }
                let encoded = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
                try encoded.write(to: claudeSettingsURL, options: .atomic)
            }
            try? fm.removeItem(at: claudeHookScriptURL)
            refreshClaudeCodeHookStatus()
            hookStatusMessage = "已移除 Claude Code 通知钩子。"
            return true
        } catch {
            hookStatusMessage = "移除 Claude Code 钩子失败：\(error.localizedDescription)"
            return false
        }
    }

    // 3) Codex（安全链式包装：保留原有 SkyComputerUseClient 等 notify 命令，同时覆盖 DeepSeek / GPT 模型）
    private var codexConfigURL: URL { homeDir.appendingPathComponent(".codex/config.toml") }
    private var codexHookScriptURL: URL { homeDir.appendingPathComponent(".codex/hooks/dynamic-island-codex-notify.sh") }
    private var codexBackupNotifyURL: URL { homeDir.appendingPathComponent(".codex/hooks/dynamic-island-codex-prev-notify.txt") }

    func refreshCodexHookStatus() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: codexHookScriptURL.path),
              let raw = try? String(contentsOf: codexConfigURL, encoding: .utf8) else {
            isCodexHookInstalled = false
            return
        }
        isCodexHookInstalled = raw.contains("dynamic-island-codex-notify.sh")
    }

    @discardableResult
    func installCodexHook() -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: codexHookScriptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let existingConfig = (try? String(contentsOf: codexConfigURL, encoding: .utf8)) ?? ""
            var lines = existingConfig.components(separatedBy: "\n")
            var existingNotifyLine: String?
            var notifyLineIndex: Int?
            for (idx, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("notify =") || trimmed.hasPrefix("notify=") {
                    notifyLineIndex = idx
                    if !trimmed.contains("dynamic-island-codex-notify.sh") {
                        existingNotifyLine = line
                    }
                    break
                }
            }
            if let prev = existingNotifyLine {
                try prev.write(to: codexBackupNotifyURL, atomically: true, encoding: .utf8)
            }

            try Self.codexHookScriptContent.write(to: codexHookScriptURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: codexHookScriptURL.path)

            let newLine = #"notify = ["\#(codexHookScriptURL.path)"]"#
            if let idx = notifyLineIndex {
                lines[idx] = newLine
            } else {
                lines.insert(newLine, at: 0)
            }
            try lines.joined(separator: "\n").write(to: codexConfigURL, atomically: true, encoding: .utf8)
            refreshCodexHookStatus()
            hookStatusMessage = "已接入 Codex 通知（保留原有系统通知链，自动区分授权、提问与完成）。"
            return true
        } catch {
            hookStatusMessage = "写入 Codex 配置失败：\(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func uninstallCodexHook() -> Bool {
        let fm = FileManager.default
        do {
            if let existingConfig = try? String(contentsOf: codexConfigURL, encoding: .utf8) {
                var lines = existingConfig.components(separatedBy: "\n")
                let restored = (try? String(contentsOf: codexBackupNotifyURL, encoding: .utf8))?.trimmingCharacters(in: .newlines)
                if let idx = lines.firstIndex(where: { $0.contains("dynamic-island-codex-notify.sh") }) {
                    if let restored, !restored.isEmpty {
                        lines[idx] = restored
                    } else {
                        lines.remove(at: idx)
                    }
                }
                try lines.joined(separator: "\n").write(to: codexConfigURL, atomically: true, encoding: .utf8)
            }
            try? fm.removeItem(at: codexHookScriptURL)
            try? fm.removeItem(at: codexBackupNotifyURL)
            refreshCodexHookStatus()
            hookStatusMessage = "已移除 Codex 通知钩子并恢复原配置。"
            return true
        } catch {
            hookStatusMessage = "移除 Codex 钩子失败：\(error.localizedDescription)"
            return false
        }
    }

    private static let antigravityHookScriptContent = """
    #!/usr/bin/python3
    # dynamic-island-hook-v3
    import json, os, re, sys, urllib.request

    raw = sys.stdin.read()
    try:
        data = json.loads(raw) if raw.strip() else {}
    except Exception:
        data = {}

    event = data.get("hookEventName") or ""
    cwd = data.get("cwd") or ""
    ws_paths = data.get("workspacePaths") or []
    if not cwd and isinstance(ws_paths, list) and ws_paths:
        cwd = str(ws_paths[0] or "")
    project = os.path.basename(cwd.rstrip("/")) if cwd else ""
    conv_id = str(data.get("conversationId") or "")
    transcript_path = str(data.get("transcriptPath") or "")

    def extract_text_from_obj(obj):
        if isinstance(obj, str):
            return obj
        if isinstance(obj, list):
            parts = [extract_text_from_obj(x) for x in obj]
            return "\\n".join([p for p in parts if p])
        if isinstance(obj, dict):
            for key in ("text", "markdown", "message", "response", "content", "parts", "output"):
                if key in obj and obj[key]:
                    val = extract_text_from_obj(obj[key])
                    if val:
                        return val
        return ""

    def read_transcript_info(path):
        title = ""
        last_assistant = ""
        if not path or not os.path.exists(path):
            return title, last_assistant
        try:
            with open(path, "rb") as f:
                head = f.read(8192).decode("utf-8", errors="ignore")
                f.seek(0, os.SEEK_END)
                size = f.tell()
                f.seek(max(0, size - 49152))
                tail = f.read().decode("utf-8", errors="ignore")
            for line in head.splitlines():
                line = line.strip()
                if not line.startswith("{"):
                    continue
                try:
                    rec = json.loads(line)
                except Exception:
                    continue
                for k in ("title", "summary", "conversationTitle"):
                    v = rec.get(k)
                    if isinstance(v, str) and v.strip():
                        title = v.strip()
                        break
                if title:
                    break
                role = str(rec.get("role") or rec.get("sender") or rec.get("type") or "").lower()
                if "user" in role:
                    utext = extract_text_from_obj(rec).strip().replace("\\n", " ")
                    if utext:
                        title = utext[:24]
                        break
            for line in reversed(tail.splitlines()):
                line = line.strip()
                if not line.startswith("{"):
                    continue
                try:
                    rec = json.loads(line)
                except Exception:
                    continue
                role = str(rec.get("role") or rec.get("sender") or rec.get("type") or "").lower()
                if any(tag in role for tag in ("assistant", "model", "agent", "planner", "response")):
                    atext = extract_text_from_obj(rec).strip()
                    if atext:
                        last_assistant = atext
                        break
        except Exception:
            pass
        return title, last_assistant

    def detect_question_snippet(text):
        if not text:
            return ""
        # 去掉代码块，避免把代码里的 ? 误判为提问
        cleaned = re.sub(r"```[\\s\\S]*?```", "", text).strip()
        if not cleaned:
            return ""
        lines = [ln.strip(" >-*•\\t") for ln in cleaned.splitlines() if ln.strip()]
        if not lines:
            return ""
        tail_lines = lines[-4:]
        tail_block = "\\n".join(tail_lines)
        polite_endings = (
            "随时告诉我", "直接告诉我即可", "告诉我即可", "有问题随时", "有需要随时",
            "欢迎随时", "如果需要调整", "如需微调", "有细节想继续微调"
        )
        # 逐句检查最后几行是否含明确提问或决策请求
        for ln in reversed(tail_lines):
            stripped = ln.rstrip("」』）)]\\"'。.!！")
            if any(p in ln for p in polite_endings) and not stripped.endswith(("?", "？")):
                continue
            if stripped.endswith(("?", "？")) or "？" in ln or ("?" in ln and "http" not in ln.lower()):
                return ln[:48] + ("…" if len(ln) > 48 else "")

        decision_phrases = (
            "你希望", "你更偏向", "你觉得", "要不要", "是否需要", "请确认", "请选择",
            "请告诉我", "怎么选", "哪一种", "哪个方案", "可以吗", "行吗", "好吗",
            "需要先", "先确认", "确认一下", "等你确认", "等待你的", "请回复", "需要我继续",
            "would you like", "do you want", "which option", "please confirm", "should i"
        )
        tail_lower = tail_block.lower()
        for phrase in decision_phrases:
            if phrase in tail_lower:
                for ln in reversed(tail_lines):
                    if phrase in ln.lower() and not any(p in ln for p in polite_endings):
                        return ln[:48] + ("…" if len(ln) > 48 else "")
        return ""

    conv_title, last_assistant = read_transcript_info(transcript_path)
    if not conv_title:
        lui = (data.get("lastUserInput") or "").strip().replace("\\n", " ")
        conv_title = lui[:24] if lui else project

    meta = {
        "app": "Antigravity",
        "conversationId": conv_id or None,
        "conversationTitle": conv_title or None,
        "projectName": project or None,
        "workspacePath": cwd or None,
    }
    payload = None
    dismiss_payload = None

    if event in ("PostToolUse", "PreInvocation"):
        dismiss_payload = {
            "app": "Antigravity",
            "conversationId": conv_id or None,
        }
    elif event == "PreToolUse":
        tc = data.get("toolCall") or {}
        name = tc.get("name") or ""
        args = tc.get("args") or {}
        if name == "ask_question":
            qs = args.get("questions") or []
            qtext = ""
            if isinstance(qs, list) and qs and isinstance(qs[0], dict):
                qtext = (qs[0].get("question") or "").strip()
            if len(qtext) > 48:
                qtext = qtext[:48] + "…"
            payload = {
                **meta,
                "type": "question",
                "title": "Antigravity 向你提问",
                "body": qtext or "AI 向你提出了问题，点击前往对应对话回复。",
            }
        elif name in ("write_file", "edit_file") and isinstance(args.get("ArtifactMetadata"), dict) and args["ArtifactMetadata"].get("RequestFeedback") is True:
            summary = (args["ArtifactMetadata"].get("Summary") or "已生成方案文档，等待你审阅并确认。").strip().splitlines()[0]
            if len(summary) > 48:
                summary = summary[:48] + "…"
            payload = {
                **meta,
                "type": "question",
                "title": "Antigravity 等待方案确认",
                "body": summary,
            }
        elif name == "run_command" and args.get("BypassSandbox") is True:
            summary = (args.get("toolSummary") or args.get("CommandLine") or "请求执行终端命令").strip()
            if len(summary) > 48:
                summary = summary[:48] + "…"
            payload = {
                **meta,
                "type": "confirm",
                "title": "Antigravity 请求执行授权",
                "body": summary,
            }
    elif event == "Stop":
        reason = data.get("terminationReason") or ""
        if reason != "USER_CANCELED":
            if reason == "ERROR":
                err = (data.get("error") or "执行遇到异常，请查看详情").strip()
                payload = {
                    **meta,
                    "type": "question",
                    "title": "Antigravity 执行中断",
                    "body": err[:48],
                }
            else:
                q_snippet = detect_question_snippet(last_assistant)
                if q_snippet:
                    payload = {
                        **meta,
                        "type": "question",
                        "title": "Antigravity 向你提问",
                        "body": q_snippet,
                    }
                else:
                    body = f"{project} · 本轮任务已完成" if project else "本轮任务已完成，点击前往查看。"
                    payload = {
                        **meta,
                        "type": "done",
                        "title": "Antigravity 已完成",
                        "body": body,
                    }

    if dismiss_payload:
        try:
            req = urllib.request.Request(
                "http://127.0.0.1:47892/dismiss",
                data=json.dumps(dismiss_payload, ensure_ascii=False).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            urllib.request.urlopen(req, timeout=0.25).read()
        except Exception:
            pass

    if payload:
        try:
            req = urllib.request.Request(
                "http://127.0.0.1:47892/notify",
                data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            urllib.request.urlopen(req, timeout=0.35).read()
        except Exception:
            pass

    if event == "Stop":
        sys.stdout.write('{"decision":"allow"}\\n')
    else:
        sys.stdout.write("{}\\n")
    """

    private static let claudeHookScriptContent = """
    #!/usr/bin/python3
    # dynamic-island-hook-v3
    import json, os, re, sys, urllib.request

    raw = sys.stdin.read()
    try:
        data = json.loads(raw) if raw.strip() else {}
    except Exception:
        data = {}

    event = data.get("hook_event_name") or ""
    cwd = data.get("cwd") or ""
    project = os.path.basename(cwd.rstrip("/")) if cwd else ""
    session_id = str(data.get("session_id") or "")
    transcript_path = str(data.get("transcript_path") or "")

    def last_question_from_claude_transcript(path):
        if not path or not os.path.exists(path):
            return ""
        try:
            with open(path, "rb") as f:
                f.seek(0, os.SEEK_END)
                size = f.tell()
                f.seek(max(0, size - 32768))
                tail = f.read().decode("utf-8", errors="ignore")
            for line in reversed(tail.splitlines()):
                line = line.strip()
                if not line.startswith("{"):
                    continue
                rec = json.loads(line)
                msg = rec.get("message") if isinstance(rec.get("message"), dict) else rec
                if msg.get("role") == "assistant":
                    content = msg.get("content")
                    text = ""
                    if isinstance(content, str):
                        text = content
                    elif isinstance(content, list):
                        text = "\\n".join([str(c.get("text") or "") for c in content if isinstance(c, dict) and c.get("type") == "text"])
                    cleaned = re.sub(r"```[\\s\\S]*?```", "", text).strip()
                    lines = [ln.strip(" >-*•\\t") for ln in cleaned.splitlines() if ln.strip()]
                    for ln in reversed(lines[-3:]):
                        if ln.rstrip("」』）)]\\"'。.!！").endswith(("?", "？")) or "？" in ln:
                            return ln[:48] + ("…" if len(ln) > 48 else "")
                    break
        except Exception:
            pass
        return ""

    meta = {
        "app": "Claude Code",
        "conversationId": session_id or None,
        "projectName": project or None,
        "workspacePath": cwd or None,
    }
    payload = None
    dismiss_payload = None

    if event in ("PostToolUse", "UserPromptSubmit"):
        dismiss_payload = {"app": "Claude Code", "conversationId": session_id or None}
    elif event == "PermissionRequest":
        msg = (data.get("message") or data.get("tool_name") or "请求执行权限确认").strip()
        if len(msg) > 48:
            msg = msg[:48] + "…"
        payload = {**meta, "type": "confirm", "title": "Claude Code 请求授权", "body": msg}
    elif event == "Notification":
        ntype = str(data.get("notification_type") or "").lower()
        msg = (data.get("message") or "需要你查看或回复").strip()
        if len(msg) > 48:
            msg = msg[:48] + "…"
        if "permission" in ntype:
            payload = {**meta, "type": "confirm", "title": "Claude Code 请求授权", "body": msg}
        else:
            payload = {**meta, "type": "question", "title": "Claude Code 等待回复", "body": msg}
    elif event == "Stop":
        q_snippet = last_question_from_claude_transcript(transcript_path)
        if q_snippet:
            payload = {**meta, "type": "question", "title": "Claude Code 向你提问", "body": q_snippet}
        else:
            body = f"{project} · 本轮任务已完成" if project else "本轮任务已完成，点击前往查看。"
            payload = {**meta, "type": "done", "title": "Claude Code 已完成", "body": body}

    if dismiss_payload:
        try:
            req = urllib.request.Request(
                "http://127.0.0.1:47892/dismiss",
                data=json.dumps(dismiss_payload, ensure_ascii=False).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            urllib.request.urlopen(req, timeout=0.25).read()
        except Exception:
            pass

    if payload:
        try:
            req = urllib.request.Request(
                "http://127.0.0.1:47892/notify",
                data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            urllib.request.urlopen(req, timeout=0.35).read()
        except Exception:
            pass
    """

    private static let codexHookScriptContent = """
    #!/usr/bin/python3
    # dynamic-island-hook-v3
    import ast, json, os, subprocess, sys, urllib.request

    args = sys.argv[1:]
    data = {}
    if args:
        try:
            data = json.loads(args[-1])
        except Exception:
            data = {}

    event_type = str(data.get("type") or "agent-turn-complete").lower()
    cwd = data.get("cwd") or ""
    project = os.path.basename(cwd.rstrip("/")) if cwd else ""
    raw_msg = (data.get("last-assistant-message") or "").strip()
    msg = raw_msg.replace("\\n", " ")
    if len(msg) > 46:
        msg = msg[:46] + "…"

    is_confirm = "approval" in event_type or "permission" in event_type
    is_question = (not is_confirm) and (
        "input" in event_type
        or "ask" in event_type
        or raw_msg.rstrip("」』）)]\\"'。.!！").endswith(("?", "？"))
    )

    if is_confirm:
        kind = "confirm"
        title = "Codex 请求执行授权"
    elif is_question:
        kind = "question"
        title = "Codex 向你提问"
    else:
        kind = "done"
        title = "Codex 已完成"

    body = f"{project} · {msg}" if (project and msg) else (msg or (f"{project} · 本轮任务已完成" if project else "本轮任务已完成"))

    try:
        req = urllib.request.Request(
            "http://127.0.0.1:47892/notify",
            data=json.dumps({
                "type": kind,
                "title": title,
                "body": body,
                "app": "Codex",
                "projectName": project or None,
                "workspacePath": cwd or None,
            }, ensure_ascii=False).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        urllib.request.urlopen(req, timeout=0.35).read()
    except Exception:
        pass

    # 链式转发给用户原本配置的 Codex notify（如 SkyComputerUseClient），绝不破坏原有功能
    backup_path = os.path.expanduser("~/.codex/hooks/dynamic-island-codex-prev-notify.txt")
    if os.path.exists(backup_path):
        try:
            line = open(backup_path, "r", encoding="utf-8").read().strip()
            if "=" in line:
                rhs = line.split("=", 1)[1].strip()
                prev_cmd = ast.literal_eval(rhs)
                if isinstance(prev_cmd, list) and prev_cmd:
                    subprocess.Popen(prev_cmd + args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass
    """

    // MARK: - 原生弹性灵动岛弹窗（超大透明画布，阴影四周 50pt+ 留白，彻底杜绝投影裁切）

    private func showBanner(for event: AINotificationEvent) {
        hidePanelWorkItem?.cancel()
        hidePanelWorkItem = nil
        contentRevealWorkItem?.cancel()
        contentRevealWorkItem = nil

        let panelFrame = bannerPanelFrame()
        let panel = ensurePanel(frame: panelFrame)
        panel.setFrame(panelFrame, display: false)
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        let alreadyVisible = bannerModel.isVisible
        if alreadyVisible {
            withAnimation(.spring(response: 0.48, dampingFraction: 0.64)) {
                bannerModel.event = event
                bannerModel.contentVisible = true
            }
        } else {
            bannerModel.event = event
            bannerModel.contentVisible = false
            bannerModel.isVisible = false
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                withAnimation(.spring(response: 0.52, dampingFraction: 0.62, blendDuration: 0.12)) {
                    self.bannerModel.isVisible = true
                }
                let reveal = DispatchWorkItem { [weak self] in
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) {
                        self?.bannerModel.contentVisible = true
                    }
                }
                self.contentRevealWorkItem = reveal
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: reveal)
            }
        }
    }

    private func ensurePanel(frame: NSRect) -> NSPanel {
        if let existing = panel {
            return existing
        }
        let created = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.level = .statusBar
        created.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        created.animationBehavior = .none
        created.isReleasedWhenClosed = false

        let hostView = AINotificationHostView(
            model: bannerModel,
            onFocus: { [weak self] event in
                self?.handleAction("focus", noticeId: event.id, appName: event.appName)
            },
            onConfirm: { [weak self] event in
                self?.handleAction("confirm", noticeId: event.id, appName: event.appName)
            },
            onDismiss: { [weak self] in
                self?.dismissCurrent()
            }
        )
        created.contentView = NSHostingView(rootView: hostView)
        panel = created
        return created
    }

    private func bannerPanelFrame() -> NSRect {
        let notch = NotchDetector.current()
        let screenFrame = notch.screenFrame
        let panelWidth: CGFloat = 540
        let panelHeight: CGFloat = 216
        let topShadowInset: CGFloat = 36
        let desiredPillTopFromScreenTop: CGFloat
        if isIslandExpanded, let bottomY = islandExpandedBottomY {
            desiredPillTopFromScreenTop = max(0, (screenFrame.maxY - bottomY) + 14)
        } else {
            desiredPillTopFromScreenTop = notch.isNotched ? max(notch.frame.height + 10, 42) : 32
        }
        let panelTopFromScreenTop = max(0, desiredPillTopFromScreenTop - topShadowInset)
        let x = screenFrame.midX - panelWidth / 2
        let y = screenFrame.maxY - panelTopFromScreenTop - panelHeight
        return NSRect(x: round(x), y: round(y), width: panelWidth, height: panelHeight)
    }

    // MARK: - 仅限本机 127.0.0.1 的轻量 Webhook 监听

    private func startListener() {
        listenerRestartWorkItem?.cancel()
        listenerRestartWorkItem = nil
        guard listener == nil else { return }
        guard let port = NWEndpoint.Port(rawValue: Self.localPort) else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)

        do {
            let newListener = try NWListener(using: params)
            newListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isListening = true
                    case .failed:
                        self.isListening = false
                        self.listener?.cancel()
                        self.listener = nil
                        self.scheduleListenerRestart()
                    case .cancelled:
                        self.isListening = false
                    default:
                        break
                    }
                }
            }
            newListener.newConnectionHandler = { [weak self] conn in
                self?.handleIncomingConnection(conn)
            }
            newListener.start(queue: listenerQueue)
            listener = newListener
        } catch {
            isListening = false
            scheduleListenerRestart()
        }
    }

    private func scheduleListenerRestart() {
        listenerRestartWorkItem?.cancel()
        guard SettingsStore.shared.aiNotificationsEnabled else { return }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, SettingsStore.shared.aiNotificationsEnabled, self.listener == nil else { return }
                self.startListener()
            }
        }
        listenerRestartWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    private func stopListener() {
        listenerRestartWorkItem?.cancel()
        listenerRestartWorkItem = nil
        listener?.cancel()
        listener = nil
        isListening = false
    }

    private nonisolated func handleIncomingConnection(_ connection: NWConnection) {
        connection.start(queue: listenerQueue)
        receiveHTTPRequest(on: connection, buffer: Data())
    }

    /// 完整读取 HTTP 头 + Content-Length 对应的 Body，防止本机 TCP 分包截断 JSON。
    private nonisolated func receiveHTTPRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data, !data.isEmpty {
                accumulated.append(data)
            }
            if error != nil || accumulated.count > 32_768 {
                if !accumulated.isEmpty {
                    self.finishHTTPRequest(accumulated, on: connection)
                } else {
                    connection.cancel()
                }
                return
            }
            if isComplete || Self.isHTTPRequestComplete(accumulated) {
                self.finishHTTPRequest(accumulated, on: connection)
            } else {
                self.receiveHTTPRequest(on: connection, buffer: accumulated)
            }
        }
    }

    private nonisolated static func isHTTPRequestComplete(_ data: Data) -> Bool {
        let separator = Data("\r\n\r\n".utf8)
        guard let range = data.range(of: separator) else { return false }
        let headData = data[..<range.lowerBound]
        guard let head = String(data: headData, encoding: .utf8) else { return true }
        var expectedLength = 0
        for line in head.components(separatedBy: "\r\n") {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let value = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                expectedLength = Int(value) ?? 0
                break
            }
        }
        let bodyBytes = data.count - range.upperBound
        return bodyBytes >= expectedLength
    }

    private nonisolated func finishHTTPRequest(_ data: Data, on connection: NWConnection) {
        guard let raw = String(data: data, encoding: .utf8) else {
            connection.cancel()
            return
        }
        if let dismiss = Self.parseHTTPDismiss(raw) {
            Task { @MainActor [weak self] in
                self?.dismissMatchingNotification(appName: dismiss.appName, conversationId: dismiss.conversationId)
            }
            let body = #"{"ok":true,"dismissed":true}"#
            let response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
            return
        }
        let event = Self.parseHTTPNotification(raw)
        let ok = event != nil
        if let event {
            Task { @MainActor [weak self] in
                self?.post(event)
            }
        }
        let body = ok ? #"{"ok":true}"# : #"{"ok":false,"error":"invalid payload"}"#
        let status = ok ? "200 OK" : "400 Bad Request"
        let response = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private nonisolated static func defaultTitle(for kind: AINotificationEvent.Kind) -> String {
        switch kind {
        case .confirm: return "AI 请求执行授权"
        case .question: return "AI 向你提问"
        case .done: return "AI 任务已完成"
        case .info, .running: return "AI 提醒"
        }
    }

    private nonisolated static func parseHTTPDismiss(_ raw: String) -> (appName: String?, conversationId: String?)? {
        let parts = raw.components(separatedBy: "\r\n\r\n")
        let head = parts.first ?? ""
        let bodyPart = parts.count > 1 ? parts.dropFirst().joined(separator: "\r\n\r\n") : ""
        let requestLine = head.components(separatedBy: "\r\n").first ?? ""
        let tokens = requestLine.split(separator: " ")
        guard tokens.count >= 2 else { return nil }
        let target = String(tokens[1])
        guard target.hasPrefix("/dismiss") else { return nil }

        var appName: String?
        var conversationId: String?
        if let comps = URLComponents(string: "http://127.0.0.1\(target)"),
           let items = comps.queryItems {
            for item in items {
                switch item.name {
                case "app", "appName": appName = item.value
                case "conversationId", "conversation_id": conversationId = item.value
                default: break
                }
            }
        }
        let trimmedBody = bodyPart.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBody.isEmpty,
           let jsonData = trimmedBody.data(using: .utf8),
           let dict = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
            if let a = (dict["app"] as? String) ?? (dict["appName"] as? String) { appName = a }
            if let cid = (dict["conversationId"] as? String) ?? (dict["conversation_id"] as? String) { conversationId = cid }
        }
        return (appName, conversationId)
    }

    private nonisolated static func parseHTTPNotification(_ raw: String) -> AINotificationEvent? {
        let parts = raw.components(separatedBy: "\r\n\r\n")
        let head = parts.first ?? ""
        let bodyPart = parts.count > 1 ? parts.dropFirst().joined(separator: "\r\n\r\n") : ""
        let requestLine = head.components(separatedBy: "\r\n").first ?? ""
        let tokens = requestLine.split(separator: " ")
        guard tokens.count >= 2 else { return nil }
        let target = String(tokens[1])
        guard target.hasPrefix("/notify") else { return nil }

        var kindStr = "info"
        var title = ""
        var body = ""
        var appName: String?
        var conversationId: String?
        var conversationTitle: String?
        var projectName: String?
        var workspacePath: String?

        if let comps = URLComponents(string: "http://127.0.0.1\(target)"),
           let items = comps.queryItems {
            for item in items {
                switch item.name {
                case "type", "kind": kindStr = item.value ?? kindStr
                case "title": title = item.value ?? title
                case "body", "message": body = item.value ?? body
                case "app", "appName": appName = item.value
                case "conversationId", "conversation_id": conversationId = item.value
                case "conversationTitle", "conversation_title": conversationTitle = item.value
                case "projectName", "project": projectName = item.value
                case "workspacePath", "cwd": workspacePath = item.value
                default: break
                }
            }
        }

        let trimmedBody = bodyPart.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBody.isEmpty,
           let jsonData = trimmedBody.data(using: .utf8),
           let dict = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
            if let t = (dict["type"] as? String) ?? (dict["kind"] as? String) { kindStr = t }
            if let t = dict["title"] as? String { title = t }
            if let b = (dict["body"] as? String) ?? (dict["message"] as? String) { body = b }
            if let a = (dict["app"] as? String) ?? (dict["appName"] as? String) { appName = a }
            if let cid = (dict["conversationId"] as? String) ?? (dict["conversation_id"] as? String) { conversationId = cid }
            if let ct = (dict["conversationTitle"] as? String) ?? (dict["conversation_title"] as? String) { conversationTitle = ct }
            if let pn = (dict["projectName"] as? String) ?? (dict["project"] as? String) { projectName = pn }
            if let wp = (dict["workspacePath"] as? String) ?? (dict["cwd"] as? String) { workspacePath = wp }
        }

        let kind = AINotificationEvent.Kind(rawValue: kindStr.lowercased()) ?? .info
        if title.isEmpty {
            title = defaultTitle(for: kind)
        }
        return AINotificationEvent(
            kind: kind,
            title: title,
            body: body,
            appName: appName,
            conversationId: conversationId,
            conversationTitle: conversationTitle,
            projectName: projectName,
            workspacePath: workspacePath
        )
    }

    static var hookExampleCommand: String {
        #"curl -s -X POST http://127.0.0.1:47892/notify -H "Content-Type: application/json" -d '{"type":"question","title":"AI 向你提问","body":"请前往确认下一步方案","app":"Antigravity"}'"#
    }
}

private struct AINotificationHostView: View {
    @ObservedObject var model: AINotificationBannerModel
    let onFocus: (AINotificationEvent) -> Void
    let onConfirm: (AINotificationEvent) -> Void
    let onDismiss: () -> Void

    @State private var hovered = false
    @State private var pulse = false

    private var pillWidth: CGFloat {
        model.isVisible ? 408 : 168
    }

    private var pillHeight: CGFloat {
        model.isVisible ? 76 : 28
    }

    private var pillRadius: CGFloat { 24 }

    var body: some View {
        ZStack(alignment: .top) {
            if let event = model.event {
                pillContent(for: event)
                    .frame(width: pillWidth, height: pillHeight)
                    .background(pillBackground(for: event.kind))
                    .clipShape(RoundedRectangle(cornerRadius: pillRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: pillRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        borderTint(for: event.kind).opacity(hovered ? 0.34 : 0.22),
                                        .white.opacity(0.05)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.75
                            )
                    )
                    .shadow(color: .black.opacity(model.isVisible ? 0.44 : 0), radius: 22, x: 0, y: 12)
                    .shadow(color: .black.opacity(model.isVisible ? 0.22 : 0), radius: 6, x: 0, y: 2)
                    .scaleEffect(
                        x: model.isVisible ? (hovered ? 1.016 : 1.0) : 0.66,
                        y: model.isVisible ? (hovered ? 1.016 : 1.0) : 0.46,
                        anchor: .top
                    )
                    .padding(.top, 36)
                    .offset(y: model.isVisible ? 0 : -24)
                    .opacity(model.isVisible ? 1 : 0)
                    .contentShape(RoundedRectangle(cornerRadius: pillRadius, style: .continuous))
                    .onHover { isHovered in
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.64)) {
                            hovered = isHovered
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }

    @ViewBuilder
    private func pillBackground(for kind: AINotificationEvent.Kind) -> some View {
        ZStack {
            Color(red: 0.035, green: 0.035, blue: 0.042).opacity(0.96)
            switch kind {
            case .confirm:
                RadialGradient(
                    colors: [
                        Color.white.opacity(hovered ? 0.16 : 0.11),
                        .clear
                    ],
                    center: .leading,
                    startRadius: 2,
                    endRadius: 150
                )
            case .question:
                RadialGradient(
                    colors: [
                        Color(red: 0.98, green: 0.84, blue: 0.54).opacity(hovered ? 0.22 : 0.15),
                        .clear
                    ],
                    center: .leading,
                    startRadius: 2,
                    endRadius: 155
                )
            case .done:
                RadialGradient(
                    colors: [
                        Color(red: 0.22, green: 0.84, blue: 0.58).opacity(0.14),
                        .clear
                    ],
                    center: .leading,
                    startRadius: 2,
                    endRadius: 135
                )
            case .info, .running:
                Color.clear
            }
        }
    }

    @ViewBuilder
    private func pillContent(for event: AINotificationEvent) -> some View {
        HStack(spacing: 10) {
            // 点击卡片主体（图标+文案区）：精准切至对应的 AI 对话
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(indicatorColor(for: event.kind).opacity(pulse ? 0.26 : 0.12))
                        .frame(width: 34, height: 34)
                        .scaleEffect(pulse ? 1.14 : 0.92)
                    Circle()
                        .fill(indicatorColor(for: event.kind).opacity(0.18))
                        .frame(width: 26, height: 26)
                    Image(systemName: iconName(for: event.kind))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(indicatorColor(for: event.kind))
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if let tag = kindTag(for: event.kind) {
                            Text(tag)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(event.kind == .question ? Color(red: 0.99, green: 0.86, blue: 0.58) : .white.opacity(0.88))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(
                                    (event.kind == .question
                                        ? Color(red: 0.98, green: 0.82, blue: 0.48).opacity(0.18)
                                        : Color.white.opacity(0.14)),
                                    in: Capsule()
                                )
                        }
                        Text(event.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let app = event.appName, !app.isEmpty {
                            Text(app)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.54))
                                .lineLimit(1)
                        }
                    }
                    if case .warning(let warnMsg) = model.confirmProgress {
                        Text(warnMsg)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(red: 0.99, green: 0.86, blue: 0.56))
                            .lineLimit(2)
                    } else if !event.body.isEmpty {
                        Text(event.body)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if event.appName != nil { onFocus(event) }
            }

            // 右侧独立操作区：授权弹窗显示「同意」（切至对应对话安全授权），询问弹窗显示「回复」（跳转对应对话）
            HStack(spacing: 6) {
                if event.kind == .confirm {
                    switch model.confirmProgress {
                    case .approved:
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                            Text("已同意")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(.black)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Color(red: 0.28, green: 0.86, blue: 0.60), in: Capsule())
                    case .approving:
                        Text("同意中…")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.black.opacity(0.75))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.84), in: Capsule())
                    case .idle, .warning:
                        Button { onConfirm(event) } label: {
                            Text("同意")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("后台直接点击对应对话的授权按钮（不跳转、不打断当前页面）")
                    }
                } else if event.kind == .question {
                    Button { onFocus(event) } label: {
                        Text("回复")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color(red: 0.99, green: 0.88, blue: 0.64), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("跳转到对应对话进行回复")
                } else if event.appName != nil {
                    Button { onFocus(event) } label: {
                        Text("查看")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.58))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .opacity(model.contentVisible ? 1 : 0)
        .scaleEffect(model.contentVisible ? 1 : 0.94)
        .offset(y: model.contentVisible ? 0 : -6)
        .blur(radius: model.contentVisible ? 0 : 4)
    }

    private func iconName(for kind: AINotificationEvent.Kind) -> String {
        switch kind {
        case .confirm: return "checkmark.shield.fill"
        case .question: return "questionmark.bubble.fill"
        case .done: return "checkmark"
        case .info, .running: return "sparkles"
        }
    }

    private func kindTag(for kind: AINotificationEvent.Kind) -> String? {
        switch kind {
        case .confirm: return "授权"
        case .question: return "询问"
        default: return nil
        }
    }

    private func indicatorColor(for kind: AINotificationEvent.Kind) -> Color {
        switch kind {
        case .confirm: return .white
        case .question: return Color(red: 0.99, green: 0.86, blue: 0.56)
        case .done: return Color(red: 0.28, green: 0.86, blue: 0.60)
        case .info, .running: return .white
        }
    }

    private func borderTint(for kind: AINotificationEvent.Kind) -> Color {
        switch kind {
        case .question: return Color(red: 0.99, green: 0.86, blue: 0.56)
        case .done: return Color(red: 0.30, green: 0.88, blue: 0.62)
        default: return .white
        }
    }
}
