import AppKit

@MainActor
final class MobileRemoteApplicationCatalog {
    static let shared = MobileRemoteApplicationCatalog()

    private var recentIDs: [String] = []
    private var iconCache: [String: String] = [:]
    private var observer: NSObjectProtocol?
    private var installedApps: [InstalledApp] = []
    private var installedUpdatedAt = Date.distantPast

    private struct InstalledApp: Sendable {
        let id: String
        let name: String
        let url: URL
    }

    private init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            Task { @MainActor [weak self] in
                self?.remember(app)
            }
        }
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    func snapshot() -> [MobileRemoteAppInfo] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let frontmost = NSWorkspace.shared.frontmostApplication
        if let frontmost {
            remember(frontmost)
        }

        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular
                && !$0.isTerminated
                && $0.processIdentifier != ownPID
        }
        var byID: [String: NSRunningApplication] = [:]
        for app in apps {
            let appID = id(for: app)
            if byID[appID] == nil || app.isActive {
                byID[appID] = app
            }
        }
        var orderedIDs = recentIDs.filter { byID[$0] != nil }
        orderedIDs.append(contentsOf: byID.keys.filter { !orderedIDs.contains($0) }.sorted())

        return orderedIDs.prefix(64).enumerated().compactMap { index, appID in
            guard let app = byID[appID] else { return nil }
            let name = app.localizedName ?? app.bundleIdentifier ?? "应用"
            return MobileRemoteAppInfo(
                id: appID,
                name: name,
                icon: index < 48 ? iconPNG(for: app, id: appID) : nil,
                active: app.isActive,
                hidden: app.isHidden
            )
        }
    }

    @discardableResult
    func activate(id: String) async -> Bool {
        if let app = NSWorkspace.shared.runningApplications.first(where: {
            self.id(for: $0) == id && !$0.isTerminated
        }) {
            if app.isHidden { app.unhide() }
            let activated = app.activate(options: [.activateAllWindows])
            if activated { remember(app) }
            return activated
        }
        await refreshInstalledApps()
        guard let installed = installedApps.first(where: { $0.id == id }) else { return false }
        do {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            let app = try await NSWorkspace.shared.openApplication(at: installed.url, configuration: configuration)
            remember(app)
            return true
        } catch {
            return false
        }
    }

    func allSnapshot() async -> [MobileRemoteAppInfo] {
        await refreshInstalledApps()
        let running = snapshot()
        let byID = Dictionary(uniqueKeysWithValues: running.map { ($0.id, $0) })
        var result = running
        for installed in installedApps where byID[installed.id] == nil {
            result.append(MobileRemoteAppInfo(
                id: installed.id,
                name: installed.name,
                icon: iconPNG(source: NSWorkspace.shared.icon(forFile: installed.url.path), id: installed.id),
                active: false,
                hidden: false,
                running: false
            ))
        }
        return result
    }

    private func refreshInstalledApps() async {
        guard Date().timeIntervalSince(installedUpdatedAt) > 60 else { return }
        installedUpdatedAt = Date()
        installedApps = await Task.detached(priority: .utility) {
            let manager = FileManager.default
            let roots = [
                URL(fileURLWithPath: "/Applications"),
                manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
                URL(fileURLWithPath: "/System/Applications"),
                URL(fileURLWithPath: "/System/Library/CoreServices/Applications")
            ]
            var found: [String: InstalledApp] = [:]
            for root in roots {
                guard let enumerator = manager.enumerator(
                    at: root, includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) else { continue }
                while let url = enumerator.nextObject() as? URL {
                    if enumerator.level > 3 { enumerator.skipDescendants(); continue }
                    guard url.pathExtension.lowercased() == "app" else { continue }
                    enumerator.skipDescendants()
                    guard let bundle = Bundle(url: url),
                          bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true,
                          bundle.object(forInfoDictionaryKey: "LSUIElement") as? Bool != true else { continue }
                    let id = bundle.bundleIdentifier ?? "app:\(url.path)"
                    guard id != Bundle.main.bundleIdentifier, found[id] == nil else { continue }
                    let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                        ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                        ?? url.deletingPathExtension().lastPathComponent
                    found[id] = InstalledApp(id: id, name: name, url: url)
                }
            }
            return found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }.value
    }

    func focusInput(id: String) async -> Bool {
        guard AXIsProcessTrusted() else { return false }
        if let app = NSWorkspace.shared.frontmostApplication, self.id(for: app) == id {
            let root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 0.06)
            if let value = attribute(root, kAXFocusedUIElementAttribute) {
                let focused = value as! AXUIElement
                if isEditableTextElement(focused) { return true }
            }
        }
        guard await activate(id: id) else { return false }
        try? await Task.sleep(for: .milliseconds(650))
        guard let app = NSWorkspace.shared.frontmostApplication, self.id(for: app) == id else { return false }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.06)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        let windows = attribute(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
        var stack = windows.reversed().map { ($0, 0) }
        if let value = attribute(root, kAXFocusedUIElementAttribute) {
            let focused = value as! AXUIElement
            stack.append((focused, 0))
        }
        var candidates: [(AXUIElement, Int)] = []
        var visited = 0
        while let (element, depth) = stack.popLast(), visited < 240 {
            visited += 1
            let role = attribute(element, kAXRoleAttribute) as? String ?? ""
            let labels = [
                attribute(element, kAXTitleAttribute) as? String,
                attribute(element, kAXDescriptionAttribute) as? String,
                attribute(element, kAXPlaceholderValueAttribute) as? String,
                attribute(element, "AXHelp") as? String,
                attribute(element, "AXIdentifier") as? String
            ]
            .compactMap { $0?.lowercased() }
            let isSearchField = labels.contains {
                $0.contains("search") || $0.contains("address") || $0.contains("location")
                    || $0.contains("url") || $0.contains("find") || $0.contains("搜索")
                    || $0.contains("地址") || $0.contains("网址")
            }
            let hasConversationHint = labels.contains {
                $0.contains("message") || $0.contains("prompt") || $0.contains("chat")
                    || $0.contains("ask") || $0.contains("composer") || $0.contains("reply")
                    || $0.contains("comment") || $0.contains("输入") || $0.contains("消息")
                    || $0.contains("对话") || $0.contains("回复") || $0.contains("提问")
            }
            if isEditableTextElement(element), !isSearchField {
                var settable: DarwinBoolean = false
                AXUIElementIsAttributeSettable(element, kAXFocusedAttribute as CFString, &settable)
                if settable.boolValue {
                    let focused = attribute(element, kAXFocusedAttribute) as? Bool == true
                    let fieldWeight = role == kAXTextAreaRole ? 100 : 30
                    let semanticWeight = hasConversationHint ? 160 : 0
                    candidates.append((element, fieldWeight + semanticWeight + (focused ? 75 : 0)))
                }
            }
            if depth < 14 {
                let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
                stack.append(contentsOf: children.reversed().map { ($0, depth + 1) })
            }
        }
        guard let best = candidates.max(by: { $0.1 < $1.1 })?.0 else { return false }
        return AXUIElementSetAttributeValue(best, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
    }

    private func isEditableTextElement(_ element: AXUIElement) -> Bool {
        let role = attribute(element, kAXRoleAttribute) as? String ?? ""
        let subrole = (attribute(element, kAXSubroleAttribute) as? String ?? "").lowercased()
        let labels = [
            attribute(element, kAXTitleAttribute) as? String,
            attribute(element, kAXDescriptionAttribute) as? String,
            attribute(element, kAXPlaceholderValueAttribute) as? String,
            attribute(element, "AXHelp") as? String,
            attribute(element, "AXIdentifier") as? String
        ].compactMap { $0?.lowercased() }
        let isSearchField = labels.contains {
            $0.contains("search") || $0.contains("address") || $0.contains("location")
                || $0.contains("url") || $0.contains("find") || $0.contains("搜索")
                || $0.contains("地址") || $0.contains("网址")
        }
        return (role == kAXTextAreaRole || role == kAXTextFieldRole)
            && !subrole.contains("secure")
            && !subrole.contains("search")
            && !isSearchField
            && attribute(element, kAXEnabledAttribute) as? Bool != false
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private func remember(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular else { return }
        let appID = id(for: app)
        recentIDs.removeAll { $0 == appID }
        recentIDs.insert(appID, at: 0)
        if recentIDs.count > 32 {
            recentIDs.removeLast(recentIDs.count - 32)
        }
    }

    private func id(for app: NSRunningApplication) -> String {
        app.bundleIdentifier ?? "pid:\(app.processIdentifier)"
    }

    private func iconPNG(for app: NSRunningApplication, id: String) -> String? {
        if let cached = iconCache[id] { return cached.isEmpty ? nil : cached }
        guard let source = app.icon ?? app.bundleURL.map({ NSWorkspace.shared.icon(forFile: $0.path) }) else {
            iconCache[id] = ""
            return nil
        }

        return iconPNG(source: source, id: id)
    }

    private func iconPNG(source: NSImage, id: String) -> String? {
        if let cached = iconCache[id] { return cached.isEmpty ? nil : cached }
        let size = NSSize(width: 48, height: 48)
        let image = NSImage(size: size)
        image.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(in: NSRect(origin: .zero, size: size))
        image.unlockFocus()

        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            iconCache[id] = ""
            return nil
        }
        let encoded = png.base64EncodedString()
        iconCache[id] = encoded
        return encoded
    }
}
