import AppKit
import Combine

final class HoverDetectorWindowController: NSWindowController {
    private let onEnter: () -> Void
    private let onLeave: () -> Void
    private let onScreenChanged: (() -> Void)?
    private let onMouseMove: ((CGFloat) -> Void)?
    private let islandFrameProvider: () -> NSRect?

    /// 仅在展开态运行低频兜底计时器（0.5s），收起待机时彻底 0Hz 零轮询。
    private var expandedFallbackTimer: Timer?
    private var isInside = false
    private var enterWorkItem: DispatchWorkItem?
    private var leaveWorkItem: DispatchWorkItem?
    private var followCursorSwitchWorkItem: DispatchWorkItem?
    private var previewWindow: NSWindow?
    private var mouseMonitors: [Any] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var cancellables = Set<AnyCancellable>()
    private var lastMouseCheck: TimeInterval = 0

    // 缓存当前目标屏幕的刘海与触发区几何，避免每次鼠标移动都重复计算
    private var cachedNotch: NotchArea
    private var cachedActivationZone: NSRect
    private var lastScreenFrame: CGRect

    init(
        islandFrameProvider: @escaping () -> NSRect?,
        onEnter: @escaping () -> Void,
        onLeave: @escaping () -> Void,
        onMouseMove: ((CGFloat) -> Void)? = nil,
        onScreenChanged: (() -> Void)? = nil
    ) {
        self.islandFrameProvider = islandFrameProvider
        self.onEnter = onEnter
        self.onLeave = onLeave
        self.onMouseMove = onMouseMove
        self.onScreenChanged = onScreenChanged

        let initialNotch = NotchDetector.current()
        self.cachedNotch = initialNotch
        self.lastScreenFrame = initialNotch.screenFrame
        self.cachedActivationZone = Self.computeActivationZone(notch: initialNotch)

        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.setFrame(initialNotch.frame, display: true)
        super.init(window: window)

        startMonitoring()
        observeSettings()

        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.stopMonitoring()
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshScreenGeometry()
            self?.startMonitoring()
        })
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        stopExpandedFallbackTimer()
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }

    private func observeSettings() {
        let s = SettingsStore.shared
        Publishers.MergeMany([
            s.$islandScreenMode.map { _ in () }.eraseToAnyPublisher(),
            s.$useAutoPositioning.map { _ in () }.eraseToAnyPublisher(),
            s.$hoverZoneWidth.map { _ in () }.eraseToAnyPublisher(),
            s.$hoverZoneHeight.map { _ in () }.eraseToAnyPublisher(),
            s.$hoverZoneYOffset.map { _ in () }.eraseToAnyPublisher()
        ])
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.refreshScreenGeometry()
        }
        .store(in: &cancellables)
    }

    func refreshScreenGeometry() {
        let notch = NotchDetector.current()
        cachedNotch = notch
        lastScreenFrame = notch.screenFrame
        cachedActivationZone = Self.computeActivationZone(notch: notch)
        window?.setFrame(notch.frame, display: true)
        if let previewWindow, previewWindow.isVisible {
            previewWindow.setFrame(cachedActivationZone, display: true)
        }
    }

    func showActivationZonePreview(duration: TimeInterval = 3.0) {
        refreshScreenGeometry()
        let zone = cachedActivationZone
        let preview: NSWindow

        if let previewWindow {
            preview = previewWindow
            preview.setFrame(zone, display: true)
        } else {
            preview = NSWindow(contentRect: zone, styleMask: .borderless, backing: .buffered, defer: false)
            preview.isOpaque = false
            preview.backgroundColor = .clear
            preview.hasShadow = false
            preview.level = .statusBar
            preview.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
            preview.ignoresMouseEvents = true
            preview.isReleasedWhenClosed = false

            if let contentView = preview.contentView {
                contentView.wantsLayer = true
                contentView.layer?.backgroundColor = NSColor.red.withAlphaComponent(0.7).cgColor
                contentView.layer?.cornerRadius = 3
                contentView.layer?.cornerCurve = .continuous
            }

            previewWindow = preview
        }

        preview.alphaValue = 1
        preview.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self, weak preview] in
            guard self?.previewWindow === preview else { return }
            preview?.orderOut(nil)
        }
    }

    private func startMonitoring() {
        stopMonitoring()
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in self?.handleMouseMoved() }) {
            mouseMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handleMouseMoved()
            return event
        }) {
            mouseMonitors.append(monitor)
        }
    }

    private func stopMonitoring() {
        stopExpandedFallbackTimer()
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors.removeAll()
        enterWorkItem?.cancel()
        enterWorkItem = nil
        leaveWorkItem?.cancel()
        leaveWorkItem = nil
        followCursorSwitchWorkItem?.cancel()
        followCursorSwitchWorkItem = nil
        if isInside {
            isInside = false
            onLeave()
        }
    }

    private func startExpandedFallbackTimer() {
        guard expandedFallbackTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.handleMouseMoved()
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        expandedFallbackTimer = timer
    }

    private func stopExpandedFallbackTimer() {
        expandedFallbackTimer?.invalidate()
        expandedFallbackTimer = nil
    }

    private func handleMouseMoved() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastMouseCheck >= 1.0 / 60.0 else { return }
        lastMouseCheck = now
        let location = NSEvent.mouseLocation

        // 跟随鼠标模式：检测跨屏切换（带 350ms 防抖，避免鼠标掠过屏幕边界时窗口频繁跳屏）
        if SettingsStore.shared.islandScreenMode == .followCursor,
           !cachedNotch.screenFrame.contains(location) {
            scheduleFollowCursorScreenSwitch()
            if !isInside { return }
        } else {
            followCursorSwitchWorkItem?.cancel()
            followCursorSwitchWorkItem = nil
        }

        // O(1) 快速短路：收起待机态且鼠标不在顶部 24pt 附近时直接返回，几乎零 CPU 占用
        if !isInside && location.y < cachedActivationZone.minY - 24 {
            enterWorkItem?.cancel()
            enterWorkItem = nil
            return
        }

        let notchFrame = cachedNotch.frame
        let islandFrame = islandFrameProvider()

        if let islandFrame, islandFrame.contains(location) {
            if !isInside {
                isInside = true
                startExpandedFallbackTimer()
                leaveWorkItem?.cancel()
                leaveWorkItem = nil
                onEnter()
            }
            reportMouseMove(location: location, notchFrame: notchFrame)
            return
        }

        if cachedActivationZone.contains(location) {
            leaveWorkItem?.cancel()
            leaveWorkItem = nil
            if enterWorkItem == nil && !isInside {
                let delay = effectiveEnterDelay()
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.enterWorkItem = nil
                    if !self.isInside {
                        self.isInside = true
                        self.startExpandedFallbackTimer()
                        self.onEnter()
                    }
                }
                enterWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            }
            reportMouseMove(location: location, notchFrame: notchFrame)
            return
        }

        enterWorkItem?.cancel()
        enterWorkItem = nil

        if isInside {
            isInside = false
            stopExpandedFallbackTimer()
            let work = DispatchWorkItem { [weak self] in self?.onLeave() }
            leaveWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + SettingsStore.shared.hideDelay, execute: work)
        }
    }

    private func scheduleFollowCursorScreenSwitch() {
        guard followCursorSwitchWorkItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.followCursorSwitchWorkItem = nil
            let nextNotch = NotchDetector.current()
            if nextNotch.screenFrame != self.lastScreenFrame {
                self.refreshScreenGeometry()
                self.onScreenChanged?()
            }
        }
        followCursorSwitchWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    /// 全屏防误触：检测到当前屏幕处于全屏应用（隐藏了菜单栏）时，自动把进入延迟提高到至少 0.38s。
    private func effectiveEnterDelay() -> TimeInterval {
        let base = SettingsStore.shared.hoverEnterDelay
        guard SettingsStore.shared.fullScreenGuardEnabled else { return base }
        if NotchDetector.isFullScreen() {
            return max(base, 0.38)
        }
        return base
    }

    private func reportMouseMove(location: CGPoint, notchFrame: NSRect) {
        guard let callback = onMouseMove else { return }
        let half = max(notchFrame.width / 2, 1)
        let normalized = max(-1, min(1, (location.x - notchFrame.midX) / half))
        callback(normalized)
    }

    private static func computeActivationZone(notch: NotchArea) -> NSRect {
        let settings = SettingsStore.shared
        let width = settings.hoverZoneWidth
        let height = settings.hoverZoneHeight
        let y: CGFloat
        if notch.topInset > 0 {
            if settings.useAutoPositioning {
                y = notch.frame.maxY - height - 1
            } else {
                y = notch.frame.minY - height + settings.hoverZoneYOffset
            }
        } else {
            y = notch.screenFrame.maxY - height - 1
        }
        let zone = NSRect(x: notch.anchor.x - width / 2, y: y, width: width, height: height)
        return clampedToScreen(zone, screenFrame: notch.screenFrame)
    }

    private static func clampedToScreen(_ zone: NSRect, screenFrame: NSRect) -> NSRect {
        let bounds = screenFrame
        guard zone.height <= bounds.height, zone.width <= bounds.width else { return zone }
        var result = zone
        result.origin.y = min(result.origin.y, bounds.maxY - zone.height - 1)
        result.origin.y = max(result.origin.y, bounds.minY)
        result.origin.x = min(max(result.origin.x, bounds.minX), bounds.maxX - zone.width)
        return result
    }
}
