import AppKit

@MainActor
final class MobileRemoteApplicationCatalog {
    static let shared = MobileRemoteApplicationCatalog()

    private var recentIDs: [String] = []
    private var iconCache: [String: String] = [:]
    private var observer: NSObjectProtocol?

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
    func activate(id: String) -> Bool {
        guard let app = NSWorkspace.shared.runningApplications.first(where: {
            self.id(for: $0) == id && !$0.isTerminated
        }) else { return false }
        if app.isHidden {
            app.unhide()
        }
        let activated = app.activate(options: [.activateAllWindows])
        if activated {
            remember(app)
        }
        return activated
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

        let size = NSSize(width: 56, height: 56)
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
