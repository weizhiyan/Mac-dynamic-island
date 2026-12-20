import SwiftUI
import AppKit
import Sparkle
import Combine

@main
struct DynamicIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
                .environmentObject(SettingsStore.shared)
                .environmentObject(AppStore.shared)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    private var islandWindow: IslandWindowController?
    private var detectorWindow: HoverDetectorWindowController?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var customizeWindow: NSWindow?
    private var screenObservers: [NSObjectProtocol] = []
    private var screenRefreshWorkItem: DispatchWorkItem?
    private lazy var updaterController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )
    private var isIslandEnabled = true
    private var menuBarPopover: NSPopover?
    private var popoverJustClosed = false
    private var popoverEventMonitors: [Any] = []
    private var popoverWasOpenBeforeMove = false
    private var cancellables = Set<AnyCancellable>()

    deinit {
        screenRefreshWorkItem?.cancel()
        let center = NotificationCenter.default
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        screenObservers.forEach {
            center.removeObserver($0)
            workspaceCenter.removeObserver($0)
        }
        screenObservers.removeAll()
        removePopoverEventMonitors()
        MenuBarIconManager.shared.stop()
    }

    private static let customizeWindowTopMargin: CGFloat = 220

    func applicationWillTerminate(_ notification: Notification) {
        VibeCodingWindowController.shared.shutdown()
        MenuBarIconManager.shared.stop()
        MobileRemoteManager.shared.stop()
        AINotificationManager.shared.stop()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard enforceSingleInstance() else { return }
        Self.shared = self
        print("DynamicIsland: didFinishLaunching")
        NSLog("DynamicIsland installation: version=%@ path=%@ accessibility=%@",
              AppInstallation.version, AppInstallation.path,
              AccessibilityPermission.shared.refresh() ? "granted" : "denied")
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        _ = updaterController

        let island = IslandWindowController()
        islandWindow = island

        let detector = HoverDetectorWindowController(
            islandFrameProvider: { [weak self] in
                guard let island = self?.islandWindow, island.isExpanded,
                      let window = island.window, window.alphaValue > 0.01 else { return nil }
                return window.frame
            },
            onEnter: { [weak self] in
                guard self?.isIslandEnabled == true else { return }
                self?.islandWindow?.showIsland()
            },
            onLeave: { [weak self] in
                guard self?.isIslandEnabled == true else { return }
                self?.islandWindow?.hideIsland()
            },
            onScreenChanged: { [weak self] in
                self?.scheduleRefreshWindowGeometry()
            }
        )
        detectorWindow = detector
        setupScreenObservers()
        setupMenuBarIconManager()
        MobileRemoteManager.shared.startIfEnabled()
        AINotificationManager.shared.startIfEnabled()

        if ProcessInfo.processInfo.environment["DYNAMIC_ISLAND_PREVIEW"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self.islandWindow?.showIsland()
            }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.islandWindow?.playWelcomePeekIfNeeded()
            }
        }

        MenuBarProProbe.runIfRequested()
    }

    private func enforceSingleInstance() -> Bool {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let bundleID = Bundle.main.bundleIdentifier ?? "com.zhiyan.dynamicisland"
        let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first { $0.processIdentifier != currentPID }
        guard let existing else { return true }

        existing.activate()
        NSApp.terminate(nil)
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    private func setupScreenObservers() {
        let center = NotificationCenter.default
        screenObservers.append(
            center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleRefreshWindowGeometry()
            }
        )
        screenObservers.append(
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleRefreshWindowGeometry()
            }
        )
    }

    /// 150ms 防抖刷新窗口几何，避免插拔显示器或合盖唤醒时高频重绘。
    private func scheduleRefreshWindowGeometry() {
        screenRefreshWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.refreshWindowGeometry()
        }
        screenRefreshWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func refreshWindowGeometry() {
        islandWindow?.refreshForCurrentScreen()
        detectorWindow?.refreshScreenGeometry()
    }

    // MARK: - 菜单栏图标收纳管理

    private func setupMenuBarIconManager() {
        MenuBarIconManager.shared.start()

        MenuBarIconManager.shared.onMoveWillBegin = { [weak self] in
            self?.popoverWasOpenBeforeMove = self?.menuBarPopover?.isShown == true
            self?.closeMenuBarPopover()
        }
        MenuBarIconManager.shared.onMoveDidEnd = { [weak self] in
            guard self?.popoverWasOpenBeforeMove == true else { return }
            self?.popoverWasOpenBeforeMove = false
            self?.showMenuBarPopover()
        }

        MenuBarIconManager.shared.$allIcons
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updatePopoverSize() }
            .store(in: &cancellables)

        MenuBarIconManager.shared.$isArranging
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updatePopoverSize() }
            .store(in: &cancellables)
    }

    private func setupStatusItem() {
        MenuBarEntry.prepareDefaults()
        let item = NSStatusBar.system.statusItem(withLength: 0)
        item.autosaveName = MenuBarEntry.autosaveName
        item.behavior = [.removalAllowed]
        statusItem = item
        guard let button = item.button else { return }
        let statusImage = NSImage(systemSymbolName: "capsule.inset.filled", accessibilityDescription: "灵动岛")
            ?? NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "灵动岛")
        statusImage?.isTemplate = true
        statusImage?.size = NSSize(width: 18, height: 18)
        button.image = statusImage
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.target = self
        button.action = #selector(statusItemClicked)
        button.toolTip = "灵动岛 \(AppInstallation.version)"
        button.setAccessibilityLabel("灵动岛菜单")
        button.setAccessibilityIdentifier("DynamicIsland.MainControl")
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.length = NSStatusItem.squareLength
        item.isVisible = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, weak item] in
            guard let item, self?.statusItem === item else { return }
            MenuBarEntry.shared.check(item)
        }
    }

    func restoreMenuBarIcon() {
        guard !MenuBarEntry.shared.isRecovering else { return }
        closeMenuBarPopover()
        MenuBarEntry.shared.beginRecovery()
        if let item = statusItem {
            item.isVisible = false
            NSStatusBar.system.removeStatusItem(item)
            item.autosaveName = nil
        }
        statusItem = nil
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            MenuBarEntry.prepareDefaults(restoring: true)
            self.setupStatusItem()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let item = self?.statusItem else { return }
                MenuBarEntry.shared.check(item, reportRecovery: true)
            }
        }
    }

    // MARK: - 菜单栏气泡弹窗

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            closeMenuBarPopover()
            openSettings()
            return
        }
        if popoverJustClosed {
            popoverJustClosed = false
            return
        }
        if menuBarPopover?.isShown == true {
            closeMenuBarPopover()
        } else {
            menuBarPopover = nil
            MenuBarIconManager.shared.clearMoveMessage()
            showMenuBarPopover()
        }
    }

    private func showMenuBarPopover() {
        MenuBarIconManager.shared.refresh()
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self

        let view = MenuBarPopoverView(
            isIslandEnabled: isIslandEnabled,
            onToggleIsland: { [weak self] in
                self?.closeMenuBarPopover()
                if self?.isIslandEnabled == true {
                    self?.hideIsland()
                } else {
                    self?.showIsland()
                }
            },
            onSettings: { [weak self] in
                self?.closeMenuBarPopover()
                self?.openSettings()
            },
            onQuit: { [weak self] in
                self?.closeMenuBarPopover()
                NSApp.terminate(nil)
            }
        )
        .environmentObject(AppStore.shared)
        .environmentObject(SettingsStore.shared)

        pop.contentViewController = NSHostingController(rootView: AnyView(view))

        if let hostingView = pop.contentViewController?.view {
            hostingView.layoutSubtreeIfNeeded()
            let fittingSize = hostingView.fittingSize
            pop.contentSize = NSSize(width: ceil(fittingSize.width), height: ceil(fittingSize.height))
        }

        if let button = statusItem?.button {
            pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        menuBarPopover = pop
        installPopoverDismissMonitors()
    }

    private func closeMenuBarPopover() {
        removePopoverEventMonitors()
        menuBarPopover?.close()
        menuBarPopover = nil
    }

    private func installPopoverDismissMonitors() {
        removePopoverEventMonitors()
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.dismissPopoverIfClickedOutside(event)
            return event
        }
        let globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.dismissPopoverIfClickedOutside(event)
        }
        if let localMonitor { popoverEventMonitors.append(localMonitor) }
        if let globalMonitor { popoverEventMonitors.append(globalMonitor) }
    }

    private func removePopoverEventMonitors() {
        popoverEventMonitors.forEach { NSEvent.removeMonitor($0) }
        popoverEventMonitors.removeAll()
    }

    private func dismissPopoverIfClickedOutside(_ event: NSEvent) {
        guard let popover = menuBarPopover, popover.isShown,
              let popoverWindow = popover.contentViewController?.view.window else { return }
        let location = event.window?.convertToScreen(
            NSRect(origin: event.locationInWindow, size: .zero)
        ).origin ?? NSEvent.mouseLocation
        guard !popoverWindow.frame.contains(location) else { return }
        if let statusWindow = statusItem?.button?.window,
           statusWindow.frame.contains(location) {
            return
        }
        closeMenuBarPopover()
    }

    private func updatePopoverSize() {
        guard let pop = menuBarPopover,
              let hostingView = pop.contentViewController?.view else { return }
        hostingView.layoutSubtreeIfNeeded()
        let size = hostingView.fittingSize
        pop.contentSize = NSSize(width: ceil(size.width), height: ceil(size.height))
    }

    @objc private func showIsland() {
        isIslandEnabled = true
        islandWindow?.showIsland()
    }

    @objc private func hideIsland() {
        isIslandEnabled = false
        islandWindow?.hideIslandImmediately()
    }

    func showTriggerAreaPreview() { detectorWindow?.showActivationZonePreview() }

    func testIslandAnimation() { islandWindow?.testExpand() }

    @objc func checkForUpdates() {
        updaterController.checkForUpdates(nil)
    }

    @objc func openSettings() {
        openSettings(pane: nil)
    }

    func openSettings(pane: SettingsPane?) {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "灵动岛设置"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.minSize = NSSize(width: 760, height: 560)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            window.center()
            let host = NSHostingView(rootView: AnyView(
                SettingsView(initialPane: pane ?? .island)
                    .environmentObject(SettingsStore.shared)
                    .environmentObject(AppStore.shared)
            ))
            host.translatesAutoresizingMaskIntoConstraints = false
            window.contentView = host
            settingsWindow = window
        } else if let pane {
            NotificationCenter.default.post(name: .selectSettingsPane, object: pane)
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        MediaPlayerStore.shared.setActive(true, consumer: "settings")
    }

    // MARK: - 自定义岛屿面板

    @objc func openCustomizePanel() {
        closeMenuBarPopover()
        if customizeWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 700, height: 780),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "自定义灵动岛"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            let host = NSHostingView(rootView: AnyView(
                IslandCustomizeView(
                    onDone: { [weak self] in
                        self?.closeCustomizePanel()
                    },
                    onPreviewModeChanged: { [weak self] expanded in
                        self?.islandWindow?.setLivePreviewExpanded(expanded)
                    }
                )
                .environmentObject(SettingsStore.shared)
                .environmentObject(AppStore.shared)
                .environmentObject(IslandViewModel.shared)
                .environmentObject(MediaPlayerStore.shared)
                .environmentObject(SystemMetricsStore.shared)
            ))
            window.contentView = host
            customizeWindow = window
        }
        positionCustomizeWindow()
        NSApp.activate(ignoringOtherApps: true)
        customizeWindow?.makeKeyAndOrderFront(nil)
        islandWindow?.beginLivePreview()
    }

    private func positionCustomizeWindow() {
        guard let window = customizeWindow, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = window.frame.size
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: max(visible.minY, visible.maxY - Self.customizeWindowTopMargin - size.height)
        )
        window.setFrameOrigin(origin)
    }

    func closeCustomizePanel() {
        customizeWindow?.close()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

// MARK: - NSWindowDelegate

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === settingsWindow {
            MediaPlayerStore.shared.setActive(false, consumer: "settings")
        }
        guard window === customizeWindow else { return }
        islandWindow?.endLivePreview()
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        MediaPlayerStore.shared.setActive(window.isVisible && window.occlusionState.contains(.visible), consumer: "settings")
    }
}

// MARK: - NSPopoverDelegate

extension AppDelegate: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        removePopoverEventMonitors()
        menuBarPopover = nil
        popoverJustClosed = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.popoverJustClosed = false
        }
    }
}
