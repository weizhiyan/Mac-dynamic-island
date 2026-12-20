import AppKit
import Combine
import QuartzCore
import UniformTypeIdentifiers
import WebKit

/// Vibe Coding 展柜窗口控制器：
/// - 默认使用零依赖的「本地文件夹」模式（WKURLSchemeHandler `vibe-local://`），开箱即用、零后台进程
/// - 兼容「外部服务」模式（如灵枢独立展柜服务），通过用户在设置中指定的脚本与端口按需启动
/// - 原生毛玻璃背景（NSVisualEffectView + 连续圆角 maskImage）+ 镂空 GPU 投影 + CASpringAnimation 弹性缩放
/// - 关闭窗口立即销毁 WKWebView、遮罩图与动画释放内存，做到零残留
final class VibeCodingWindowController: NSWindowController, NSWindowDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = VibeCodingWindowController()

    private var serverProcess: Process?
    private var webView: WKWebView?
    private var visualEffectView: NSVisualEffectView?
    private var stageView: NSView?
    private var shadowHostLayer: CALayer?
    private var ambientShadowLayer: CALayer?
    private var contactShadowLayer: CALayer?
    private var outerRimLayer: CALayer?
    private var innerRimLayer: CALayer?
    private var localSchemeHandler: VibeLocalSchemeHandler?
    private var themeObservation: AnyCancellable?
    private var folderObservation: AnyCancellable?
    private var systemAppearanceObservation: NSKeyValueObservation?
    private var isLaunching = false
    private var isDismissing = false
    private var didPlayEntrance = false
    private var entranceFallbackWorkItem: DispatchWorkItem?
    private var lastWindowMoveTime: CFTimeInterval = 0
    private var currentCardSize = NSSize.zero
    private var activeSourceMode: VibeGallerySourceMode = .localFolder

    private static let cornerRadius: CGFloat = 24
    private static let shadowInset: CGFloat = 44
    private static let entranceScale: CGFloat = 0.88
    private static let entranceOffsetY: CGFloat = 18
    private static let dismissScale: CGFloat = 0.93
    private static let dismissOffsetY: CGFloat = 10

    private var externalPort: Int { SettingsStore.shared.vibeGalleryExternalPort }
    private var healthURL: URL { URL(string: "http://127.0.0.1:\(externalPort)/api/health")! }
    private var statusURL: URL { URL(string: "http://127.0.0.1:\(externalPort)/api/vibe-library/status")! }
    private var externalGalleryURL: URL { URL(string: "http://127.0.0.1:\(externalPort)/vibe-gallery")! }
    private var localGalleryURL: URL { URL(string: "vibe-local://app/index.html")! }

    private init() {
        super.init(window: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func toggle() {
        if let window, window.isVisible {
            if window.isKeyWindow {
                dismiss()
            } else if !isDismissing {
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
            }
            return
        }
        present()
    }

    func present() {
        guard !isDismissing else { return }
        let mode = SettingsStore.shared.vibeGallerySourceMode
        if let window, window.isVisible {
            if activeSourceMode == mode {
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
                return
            }
            window.close()
        }
        guard !isLaunching else { return }

        activeSourceMode = mode

        if mode == .localFolder {
            openGalleryWindow(mode: .localFolder)
            return
        }

        isLaunching = true
        ensureExternalServerReady { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLaunching = false
                switch result {
                case .success:
                    self.openGalleryWindow(mode: .externalService)
                case .failure(let message):
                    self.showErrorAlert(message)
                }
            }
        }
    }

    func shutdown() {
        destroyWebView()
        stopServerProcess()
    }

    // MARK: - 窗口与原生毛玻璃生命周期

    private func openGalleryWindow(mode: VibeGallerySourceMode) {
        let screen = screenForCursor() ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let cardWidth = round(min(940, max(720, visible.width * 0.66)))
        let cardHeight = round(min(620, max(470, visible.height * 0.66)))
        let cardSize = NSSize(width: cardWidth, height: cardHeight)
        currentCardSize = cardSize

        let cardFrame = NSRect(
            x: round(visible.midX - cardWidth / 2),
            y: round(visible.minY + (visible.height - cardHeight) * 0.56),
            width: cardWidth,
            height: cardHeight
        )
        let windowFrame = cardFrame.insetBy(dx: -Self.shadowInset, dy: -Self.shadowInset)
        let stageBounds = NSRect(origin: .zero, size: windowFrame.size)
        let cardRectInStage = NSRect(
            x: Self.shadowInset,
            y: Self.shadowInset,
            width: cardWidth,
            height: cardHeight
        )

        let themeMode = SettingsStore.shared.vibeGalleryAppearance

        let panel = VibeCodingPanel(
            contentRect: windowFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.title = "Vibe Coding"
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self

        let rootView = VibeCodingRootView(frame: stageBounds, activeCardRect: cardRectInStage)
        rootView.autoresizingMask = [.width, .height]
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = NSColor.clear.cgColor
        rootView.layer?.masksToBounds = false
        rootView.onOutsideClick = { [weak self] in
            self?.dismiss()
        }

        let stage = NSView(frame: stageBounds)
        stage.autoresizingMask = [.width, .height]
        stage.wantsLayer = true
        stage.layer?.backgroundColor = NSColor.clear.cgColor
        stage.layer?.masksToBounds = false

        let backingScale = max(2.0, screen?.backingScaleFactor ?? 2.0)
        let cardMaskCG = Self.continuousCardMaskCGImage(size: cardSize, radius: Self.cornerRadius, scale: backingScale)

        // 1. 镂空外部投影层
        let shadowHost = CALayer()
        shadowHost.frame = stageBounds
        shadowHost.backgroundColor = NSColor.clear.cgColor
        shadowHost.masksToBounds = false

        if let cardMaskCG,
           let cutoutCG = Self.outsideCutoutMaskCGImage(
               stageSize: stageBounds.size,
               cardRect: cardRectInStage,
               cardMask: cardMaskCG,
               scale: backingScale
           ) {
            let cutoutMask = CALayer()
            cutoutMask.frame = stageBounds
            cutoutMask.contents = cutoutCG
            cutoutMask.contentsScale = backingScale
            shadowHost.mask = cutoutMask
        }

        let ambientShadow = CALayer()
        ambientShadow.frame = cardRectInStage
        ambientShadow.cornerRadius = Self.cornerRadius
        ambientShadow.cornerCurve = .continuous
        ambientShadow.backgroundColor = NSColor.black.cgColor
        ambientShadow.shadowOffset = CGSize(width: 0, height: -12)
        ambientShadow.shadowRadius = 24

        let contactShadow = CALayer()
        contactShadow.frame = cardRectInStage
        contactShadow.cornerRadius = Self.cornerRadius
        contactShadow.cornerCurve = .continuous
        contactShadow.backgroundColor = NSColor.black.cgColor
        contactShadow.shadowOffset = CGSize(width: 0, height: -2)
        contactShadow.shadowRadius = 5

        shadowHost.addSublayer(ambientShadow)
        shadowHost.addSublayer(contactShadow)
        stage.layer?.addSublayer(shadowHost)

        // 2. 原生毛玻璃背板
        let vibrancy = NSVisualEffectView(frame: cardRectInStage)
        vibrancy.blendingMode = .behindWindow
        vibrancy.state = .active
        vibrancy.wantsLayer = true
        if let cardMaskCG {
            vibrancy.maskImage = NSImage(cgImage: cardMaskCG, size: cardSize)
        }

        // 3. WKWebView 配置
        let userContentController = WKUserContentController()
        let handler = WeakScriptMessageHandler(delegate: self)
        userContentController.add(handler, name: "vibeDismiss")
        userContentController.add(handler, name: "vibeReady")
        userContentController.add(handler, name: "vibeAction")
        userContentController.addUserScript(WKUserScript(
            source: themeScript(for: themeMode),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))

        if mode == .externalService {
            if let styleInjector = standaloneStyleInjectorScript() {
                userContentController.addUserScript(WKUserScript(
                    source: styleInjector,
                    injectionTime: .atDocumentStart,
                    forMainFrameOnly: true
                ))
            }
            if let behaviorScript = loadResourceText(name: "VibeGalleryStandalone", ext: "js") {
                userContentController.addUserScript(WKUserScript(
                    source: behaviorScript,
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true
                ))
            }
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController = userContentController
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")

        if mode == .localFolder {
            let schemeHandler = VibeLocalSchemeHandler()
            config.setURLSchemeHandler(schemeHandler, forURLScheme: "vibe-local")
            self.localSchemeHandler = schemeHandler
        } else {
            self.localSchemeHandler = nil
        }

        let wv = WKWebView(frame: vibrancy.bounds, configuration: config)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        wv.wantsLayer = true
        wv.setValue(false, forKey: "drawsBackground")
        wv.underPageBackgroundColor = .clear
        wv.layer?.cornerRadius = Self.cornerRadius
        wv.layer?.cornerCurve = .continuous
        wv.layer?.masksToBounds = true

        vibrancy.addSubview(wv)
        stage.addSubview(vibrancy)

        // 4. 玻璃发丝描边
        let rimView = NonInteractiveView(frame: cardRectInStage)
        rimView.wantsLayer = true
        rimView.layer?.backgroundColor = NSColor.clear.cgColor

        let outerRim = CALayer()
        outerRim.frame = rimView.bounds
        outerRim.cornerRadius = Self.cornerRadius
        outerRim.cornerCurve = .continuous
        outerRim.backgroundColor = nil
        outerRim.borderWidth = 0.5

        let innerRim = CALayer()
        innerRim.frame = rimView.bounds.insetBy(dx: 0.5, dy: 0.5)
        innerRim.cornerRadius = Self.cornerRadius - 0.5
        innerRim.cornerCurve = .continuous
        innerRim.backgroundColor = nil
        innerRim.borderWidth = 1.0

        rimView.layer?.addSublayer(innerRim)
        rimView.layer?.addSublayer(outerRim)
        stage.addSubview(rimView)

        rootView.addSubview(stage)
        panel.contentView = rootView

        self.stageView = stage
        self.shadowHostLayer = shadowHost
        self.ambientShadowLayer = ambientShadow
        self.contactShadowLayer = contactShadow
        self.outerRimLayer = outerRim
        self.innerRimLayer = innerRim
        self.visualEffectView = vibrancy
        self.webView = wv
        self.window = panel
        self.didPlayEntrance = false
        self.lastWindowMoveTime = 0

        applyNativeAppearance(themeMode, to: panel, animated: false)
        observeAppearance()

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let stageLayer = stage.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            stageLayer.opacity = 0
            stageLayer.transform = reduceMotion
                ? CATransform3DIdentity
                : Self.centeredTransform(
                    size: stageBounds.size,
                    scale: Self.entranceScale,
                    translateY: Self.entranceOffsetY
                )
            CATransaction.commit()
        }

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(wv)

        let targetURL = mode == .localFolder ? localGalleryURL : externalGalleryURL
        let request = URLRequest(url: targetURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        wv.load(request)

        let fallback = DispatchWorkItem { [weak self] in
            self?.triggerEntranceIfNeeded()
        }
        entranceFallbackWorkItem = fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: fallback)
    }

    private func triggerEntranceIfNeeded() {
        guard !didPlayEntrance, !isDismissing, let stageLayer = stageView?.layer else { return }
        didPlayEntrance = true
        entranceFallbackWorkItem?.cancel()
        entranceFallbackWorkItem = nil

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let stageSize = stageLayer.bounds.size
        let startTransform = Self.centeredTransform(
            size: stageSize,
            scale: Self.entranceScale,
            translateY: Self.entranceOffsetY
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stageLayer.opacity = 1
        stageLayer.transform = CATransform3DIdentity
        CATransaction.commit()

        if reduceMotion {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.14
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            stageLayer.add(fade, forKey: "vibe.entrance.opacity")
            return
        }

        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: startTransform)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.mass = 1.0
        spring.stiffness = 300
        spring.damping = 23
        spring.initialVelocity = 2.0
        spring.duration = spring.settlingDuration
        stageLayer.add(spring, forKey: "vibe.entrance.transform")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.20
        fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
        stageLayer.add(fade, forKey: "vibe.entrance.opacity")
    }

    private func dismiss() {
        guard let panel = window, !isDismissing else { return }
        entranceFallbackWorkItem?.cancel()
        entranceFallbackWorkItem = nil

        guard let stageLayer = stageView?.layer else {
            panel.close()
            return
        }

        isDismissing = true
        panel.ignoresMouseEvents = true

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let currentOpacity = stageLayer.presentation()?.opacity ?? stageLayer.opacity
        let currentTransform = stageLayer.presentation()?.transform ?? stageLayer.transform
        let endTransform = reduceMotion
            ? CATransform3DIdentity
            : Self.centeredTransform(
                size: stageLayer.bounds.size,
                scale: Self.dismissScale,
                translateY: Self.dismissOffsetY
            )

        stageLayer.removeAllAnimations()

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak panel] in
            guard let self, let panel, self.window === panel else { return }
            panel.close()
        }

        let duration: CFTimeInterval = reduceMotion ? 0.12 : 0.17
        let curve = CAMediaTimingFunction(controlPoints: 0.32, 0, 0.67, 0)

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = currentOpacity
        fade.toValue = 0
        fade.duration = duration
        fade.timingFunction = curve

        if !reduceMotion {
            let scaleAnim = CABasicAnimation(keyPath: "transform")
            scaleAnim.fromValue = NSValue(caTransform3D: currentTransform)
            scaleAnim.toValue = NSValue(caTransform3D: endTransform)
            scaleAnim.duration = duration
            scaleAnim.timingFunction = curve
            stageLayer.add(scaleAnim, forKey: "vibe.dismiss.transform")
        }
        stageLayer.add(fade, forKey: "vibe.dismiss.opacity")

        CATransaction.setDisableActions(true)
        stageLayer.opacity = 0
        stageLayer.transform = endTransform
        CATransaction.commit()
    }

    // MARK: - 外观与目录监听

    private func observeAppearance() {
        themeObservation = SettingsStore.shared.$vibeGalleryAppearance.dropFirst().sink { [weak self] mode in
            self?.syncAppearance(mode)
        }
        folderObservation = SettingsStore.shared.$vibeGalleryFolderPath.dropFirst().sink { [weak self] _ in
            guard let self, self.activeSourceMode == .localFolder else { return }
            self.webView?.evaluateJavaScript("window.__vibeLocalReload && window.__vibeLocalReload();", completionHandler: nil)
        }
        systemAppearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard SettingsStore.shared.vibeGalleryAppearance == .system else { return }
                self?.syncAppearance(.system)
            }
        }
    }

    private func effectiveTheme(_ mode: VibeGalleryAppearance) -> VibeGalleryAppearance {
        guard mode == .system else { return mode }
        return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }

    private func themeScript(for mode: VibeGalleryAppearance) -> String {
        "window.__vibeGalleryStandaloneThemeMode = '\(mode.rawValue)'; window.__vibeGalleryStandaloneTheme = '\(effectiveTheme(mode).rawValue)';"
    }

    private func applyNativeAppearance(_ mode: VibeGalleryAppearance, to panel: NSWindow, animated: Bool = true) {
        let isLight = effectiveTheme(mode) == .light
        let duration: TimeInterval = (animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) ? 0.22 : 0

        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.allowsImplicitAnimation = animated
            panel.appearance = mode == .system ? nil : NSAppearance(named: isLight ? .aqua : .darkAqua)
            visualEffectView?.material = isLight ? .popover : .hudWindow
        }

        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        if !animated { CATransaction.setDisableActions(true) }

        if isLight {
            ambientShadowLayer?.shadowColor = NSColor(calibratedWhite: 0.04, alpha: 1).cgColor
            ambientShadowLayer?.shadowOpacity = 0.16
            contactShadowLayer?.shadowColor = NSColor(calibratedWhite: 0.04, alpha: 1).cgColor
            contactShadowLayer?.shadowOpacity = 0.08
            outerRimLayer?.borderColor = NSColor(calibratedWhite: 0.05, alpha: 0.10).cgColor
            innerRimLayer?.borderColor = NSColor(calibratedWhite: 1.0, alpha: 0.72).cgColor
        } else {
            ambientShadowLayer?.shadowColor = NSColor.black.cgColor
            ambientShadowLayer?.shadowOpacity = 0.50
            contactShadowLayer?.shadowColor = NSColor.black.cgColor
            contactShadowLayer?.shadowOpacity = 0.26
            outerRimLayer?.borderColor = NSColor(calibratedWhite: 0.0, alpha: 0.50).cgColor
            innerRimLayer?.borderColor = NSColor(calibratedWhite: 1.0, alpha: 0.16).cgColor
        }
        CATransaction.commit()
    }

    private func syncAppearance(_ mode: VibeGalleryAppearance) {
        guard let panel = window else { return }
        applyNativeAppearance(mode, to: panel)
        let script = themeScript(for: mode) + " window.dispatchEvent(new Event('vibe-native-appearance'));"
        webView?.evaluateJavaScript(script, completionHandler: nil)
    }

    // MARK: - 资源注入与消息桥接

    private func loadResourceText(name: String, ext: String) -> String? {
        guard let url = AppResources.url(forResource: name, withExtension: ext) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private func standaloneStyleInjectorScript() -> String? {
        guard let css = loadResourceText(name: "VibeGalleryStandalone", ext: "css"),
              let jsonData = try? JSONSerialization.data(withJSONObject: [css]),
              let jsonArray = String(data: jsonData, encoding: .utf8),
              jsonArray.count >= 2 else { return nil }
        let cssLiteral = String(jsonArray.dropFirst().dropLast())
        return """
        (() => {
          const STYLE_ID = 'vibe-standalone-overrides';
          const CSS_TEXT = \(cssLiteral);
          const ensureLast = () => {
            const head = document.head || document.documentElement;
            if (!head) return;
            let el = document.getElementById(STYLE_ID);
            if (!el) {
              el = document.createElement('style');
              el.id = STYLE_ID;
              el.textContent = CSS_TEXT;
              head.appendChild(el);
            } else if (head.lastElementChild !== el) {
              head.appendChild(el);
            }
          };
          const observeHead = () => {
            ensureLast();
            const head = document.head;
            if (!head || head.__vibeStyleObserved) return;
            head.__vibeStyleObserved = true;
            new MutationObserver(() => ensureLast()).observe(head, { childList: true });
          };
          if (document.head) {
            observeHead();
          } else {
            new MutationObserver((_, obs) => {
              if (document.head) {
                obs.disconnect();
                observeHead();
              }
            }).observe(document.documentElement, { childList: true });
          }
          document.addEventListener('DOMContentLoaded', observeHead, { once: true });
        })();
        """
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === webView else { return }
        switch message.name {
        case "vibeReady":
            triggerEntranceIfNeeded()
        case "vibeDismiss":
            // 点击弹窗内部空白区域不关闭窗口；仅响应显式 Esc 关闭指令
            let reason = (message.body as? String) ?? ((message.body as? [String: Any])?["reason"] as? String)
            guard reason == "escape" else { return }
            if CACurrentMediaTime() - lastWindowMoveTime < 0.22 {
                return
            }
            dismiss()
        case "vibeAction":
            handleLocalAction(message.body)
        default:
            break
        }
    }

    private func handleLocalAction(_ body: Any) {
        guard let dict = body as? [String: Any],
              let type = dict["type"] as? String else { return }
        let folderURL = SettingsStore.shared.resolvedVibeGalleryFolderURL

        switch type {
        case "openURL":
            if let raw = dict["url"] as? String, let url = URL(string: raw),
               let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
                NSWorkspace.shared.open(url)
            }
        case "openFile":
            if let path = dict["path"] as? String,
               let url = VibeGalleryLocalStore.shared.resolveActionURL(path: path, in: folderURL) {
                NSWorkspace.shared.open(url)
            }
        case "revealInFinder":
            if let path = dict["path"] as? String,
               let url = VibeGalleryLocalStore.shared.resolveActionURL(path: path, in: folderURL) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        case "copyPrompt":
            let prompt = VibeGalleryPromptTemplate.prompt(forFolderPath: SettingsStore.shared.displayVibeGalleryFolderPath)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(prompt, forType: .string)
        case "togglePin":
            if let id = dict["projectId"] as? String {
                _ = VibeGalleryLocalStore.shared.togglePinned(projectID: id, in: folderURL)
                webView?.evaluateJavaScript("window.__vibeLocalReload && window.__vibeLocalReload();", completionHandler: nil)
            }
        case "chooseFolder":
            chooseLocalFolder()
        case "openSettings":
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                AppDelegate.shared?.openSettings(pane: .vibeCoding)
            }
        default:
            break
        }
    }

    private func chooseLocalFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择 Vibe Coding 项目文件夹"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            SettingsStore.shared.vibeGalleryFolderPath = url.path
            webView?.evaluateJavaScript("window.__vibeLocalReload && window.__vibeLocalReload();", completionHandler: nil)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard self.webView === webView, !isDismissing else { return }
        syncAppearance(SettingsStore.shared.vibeGalleryAppearance)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            self?.triggerEntranceIfNeeded()
        }
    }

    func windowDidMove(_ notification: Notification) {
        lastWindowMoveTime = CACurrentMediaTime()
    }

    func windowWillClose(_ notification: Notification) {
        entranceFallbackWorkItem?.cancel()
        entranceFallbackWorkItem = nil
        destroyWebView()
        window = nil
        isDismissing = false
        didPlayEntrance = false
        stopServerIfIdle()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let panel = notification.object as? NSWindow, panel.isVisible else { return }
        DispatchQueue.main.async { [weak self, weak panel] in
            guard let self, let panel, self.window === panel, panel.isVisible, !panel.isKeyWindow else { return }
            self.dismiss()
        }
    }

    /// 彻底清理 WKWebView、遮罩位图与图层动画，关闭后内存零残留。
    private func destroyWebView() {
        themeObservation = nil
        folderObservation = nil
        systemAppearanceObservation = nil
        if let wv = webView {
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "vibeDismiss")
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "vibeReady")
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "vibeAction")
            wv.stopLoading()
            wv.navigationDelegate = nil
            wv.removeFromSuperview()
            webView = nil
        }
        localSchemeHandler = nil
        visualEffectView?.maskImage = nil
        visualEffectView?.removeFromSuperview()
        visualEffectView = nil
        shadowHostLayer?.mask = nil
        shadowHostLayer = nil
        stageView?.layer?.removeAllAnimations()
        stageView?.removeFromSuperview()
        stageView = nil
        ambientShadowLayer = nil
        contactShadowLayer = nil
        outerRimLayer = nil
        innerRimLayer = nil
        window?.contentView = nil
    }

    // MARK: - 几何与连续圆角路径工具

    private static func centeredTransform(size: CGSize, scale: CGFloat, translateY: CGFloat) -> CATransform3D {
        let cx = size.width / 2
        let cy = size.height / 2
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx, cy + translateY, 0)
        t = CATransform3DScale(t, scale, scale, 1)
        t = CATransform3DTranslate(t, -cx, -cy, 0)
        return t
    }

    private static func continuousCardMaskCGImage(size: NSSize, radius: CGFloat, scale: CGFloat) -> CGImage? {
        let pixelWidth = max(1, Int(ceil(size.width * scale)))
        let pixelHeight = max(1, Int(ceil(size.height * scale)))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        ctx.scaleBy(x: scale, y: scale)
        ctx.clear(CGRect(origin: .zero, size: size))

        let shapeLayer = CALayer()
        shapeLayer.frame = CGRect(origin: .zero, size: size)
        shapeLayer.cornerRadius = radius
        shapeLayer.cornerCurve = .continuous
        shapeLayer.backgroundColor = NSColor.black.cgColor
        shapeLayer.render(in: ctx)
        return ctx.makeImage()
    }

    private static func outsideCutoutMaskCGImage(
        stageSize: NSSize,
        cardRect: NSRect,
        cardMask: CGImage,
        scale: CGFloat
    ) -> CGImage? {
        let pixelWidth = max(1, Int(ceil(stageSize.width * scale)))
        let pixelHeight = max(1, Int(ceil(stageSize.height * scale)))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(CGRect(origin: .zero, size: stageSize))
        ctx.setBlendMode(.destinationOut)
        ctx.draw(cardMask, in: cardRect)
        return ctx.makeImage()
    }

    // MARK: - 按需外部桥接服务（兼容灵枢等自定义展柜服务）

    /// 将用户选择的脚本或目录统一解析为可执行的 `serve-vibe-standalone.mjs` 路径。
    static func resolveExternalScriptPath(from rawInput: String) -> String? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let expanded = NSString(string: trimmed).expandingTildeInPath
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: expanded, isDirectory: &isDir) else { return nil }
        if !isDir.boolValue {
            return expanded
        }
        let baseURL = URL(fileURLWithPath: expanded, isDirectory: true)
        let relativeCandidates = [
            "scripts/serve-vibe-standalone.mjs",
            "agentshell/scripts/serve-vibe-standalone.mjs",
            "serve-vibe-standalone.mjs"
        ]
        for rel in relativeCandidates {
            let candidate = baseURL.appendingPathComponent(rel).path
            if fm.fileExists(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    /// 通用同级目录自动发现（不包含任何个人硬编码路径，兼容开源发布）：
    /// 从当前应用包向上回溯最多 4 层，检查同级项目目录中是否存在 `serve-vibe-standalone.mjs`。
    static func discoverExternalScriptPath() -> String? {
        let fm = FileManager.default
        var roots: [URL] = []
        var cursor = Bundle.main.bundleURL.standardizedFileURL
        for _ in 0..<5 {
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path || parent.path == "/" || parent.path == "/Volumes" || parent.path == "/Applications" {
                break
            }
            roots.append(parent)
            cursor = parent
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true).standardizedFileURL
        if !roots.contains(cwd) {
            roots.append(cwd)
            let cwdParent = cwd.deletingLastPathComponent()
            if cwdParent.path != "/" && cwdParent.path != "/Volumes" && !roots.contains(cwdParent) {
                roots.append(cwdParent)
            }
        }

        let relCandidates = [
            "scripts/serve-vibe-standalone.mjs",
            "agentshell/scripts/serve-vibe-standalone.mjs"
        ]

        for root in roots {
            for rel in relCandidates {
                let direct = root.appendingPathComponent(rel).path
                if fm.fileExists(atPath: direct) {
                    return direct
                }
            }
            guard let children = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for child in children {
                guard (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                for rel in relCandidates {
                    let candidate = child.appendingPathComponent(rel).path
                    if fm.fileExists(atPath: candidate) {
                        return candidate
                    }
                }
            }
        }
        return nil
    }

    private enum ServerStartResult {
        case success
        case failure(String)
    }

    private func ensureExternalServerReady(completion: @escaping (ServerStartResult) -> Void) {
        probeHealth { [weak self] healthy in
            guard let self else { return }
            if healthy {
                completion(.success)
                return
            }

            let rawPath = SettingsStore.shared.vibeGalleryExternalScriptPath.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedScript: String?
            if let explicit = Self.resolveExternalScriptPath(from: rawPath) {
                resolvedScript = explicit
            } else if rawPath.isEmpty, let discovered = Self.discoverExternalScriptPath() {
                DispatchQueue.main.async {
                    SettingsStore.shared.vibeGalleryExternalScriptPath = discovered
                }
                resolvedScript = discovered
            } else {
                resolvedScript = nil
            }

            guard let scriptPath = resolvedScript else {
                if rawPath.isEmpty {
                    completion(.failure("当前为外部服务模式，未检测到本地展柜服务脚本。请在「设置 → Vibe Coding」中选择脚本或灵枢项目目录，或切换为开箱即用的「本地文件夹」模式。"))
                } else {
                    completion(.failure("未找到指定的外部展柜服务脚本（请确认磁盘已连接或路径有效）：\n\(rawPath)"))
                }
                return
            }

            let scriptURL = URL(fileURLWithPath: scriptPath)
            let parentURL = scriptURL.deletingLastPathComponent()
            let scriptDir = (parentURL.lastPathComponent == "scripts")
                ? parentURL.deletingLastPathComponent().path
                : parentURL.path
            guard let runtime = self.resolveNodeRuntime(projectRoot: scriptDir) else {
                completion(.failure("未找到 Node.js，无法启动外部 Vibe Coding 展柜服务。"))
                return
            }

            self.stopServerProcess()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: runtime.executable)
            process.arguments = [scriptPath]
            process.currentDirectoryURL = URL(fileURLWithPath: scriptDir)
            var env = ProcessInfo.processInfo.environment
            env["VIBE_STANDALONE_PORT"] = String(self.externalPort)
            if runtime.runAsNode {
                env["ELECTRON_RUN_AS_NODE"] = "1"
            }
            let extraPaths = [
                "\(NSHomeDirectory())/.local/node/bin",
                "\(NSHomeDirectory())/.volta/bin",
                "/opt/homebrew/bin",
                "/usr/local/bin",
                "/usr/bin",
                "/bin"
            ]
            env["PATH"] = (extraPaths + [env["PATH"] ?? ""]).joined(separator: ":")
            process.environment = env
            let errorPipe = Pipe()
            let stderrLock = NSLock()
            var stderrText = ""
            errorPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                guard !chunk.isEmpty else {
                    handle.readabilityHandler = nil
                    return
                }
                if let str = String(data: chunk, encoding: .utf8) {
                    stderrLock.lock()
                    if stderrText.count < 2048 {
                        stderrText.append(str)
                    }
                    stderrLock.unlock()
                }
            }
            process.standardOutput = FileHandle.nullDevice
            process.standardError = errorPipe

            do {
                try process.run()
                self.serverProcess = process
            } catch {
                errorPipe.fileHandleForReading.readabilityHandler = nil
                completion(.failure("启动外部展柜服务失败：\(error.localizedDescription)"))
                return
            }

            let readStderr: () -> String = {
                stderrLock.lock()
                defer { stderrLock.unlock() }
                return stderrText
            }
            self.waitForHealth(attemptsRemaining: 45, readStderr: readStderr, completion: completion)
        }
    }

    private func waitForHealth(attemptsRemaining: Int, readStderr: @escaping () -> String, completion: @escaping (ServerStartResult) -> Void) {
        probeHealth { [weak self] healthy in
            guard let self else { return }
            if healthy {
                completion(.success)
                return
            }
            if let proc = self.serverProcess, !proc.isRunning {
                var detail = ""
                let text = readStderr().trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    let snippet = String(text.prefix(260))
                    detail = "\n\n错误信息：\(snippet)"
                }
                completion(.failure("外部展柜服务已退出，请检查服务脚本及前端构建（dist）是否就绪。\(detail)"))
                return
            }
            guard attemptsRemaining > 0 else {
                completion(.failure("等待外部 Vibe Coding 展柜服务就绪超时（端口 \(self.externalPort)）。"))
                return
            }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.08) {
                self.waitForHealth(attemptsRemaining: attemptsRemaining - 1, readStderr: readStderr, completion: completion)
            }
        }
    }

    private func probeHealth(completion: @escaping (Bool) -> Void) {
        var req = URLRequest(url: healthURL)
        req.timeoutInterval = 0.6
        URLSession.shared.dataTask(with: req) { _, response, error in
            let ok = error == nil && (response as? HTTPURLResponse)?.statusCode == 200
            completion(ok)
        }.resume()
    }

    private func stopServerIfIdle() {
        guard let proc = serverProcess, proc.isRunning else { return }
        var req = URLRequest(url: statusURL)
        req.timeoutInterval = 0.6
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let self else { return }
            var activePreviews = 0
            if let data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let inner = json["data"] as? [String: Any],
               let count = inner["activePreviews"] as? Int {
                activePreviews = count
            }
            if activePreviews == 0 {
                DispatchQueue.main.async {
                    if self.window == nil, !self.isLaunching, self.serverProcess === proc {
                        self.stopServerProcess()
                    }
                }
            }
        }.resume()
    }

    private func stopServerProcess() {
        guard let proc = serverProcess else { return }
        serverProcess = nil
        if proc.isRunning {
            proc.terminate()
        }
    }

    private func resolveNodeRuntime(projectRoot: String) -> (executable: String, runAsNode: Bool)? {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        var candidates = [
            "\(home)/.local/node/bin/node",
            "\(home)/.volta/bin/node",
            "/opt/homebrew/bin/node",
            "/usr/local/bin/node",
            "/usr/bin/node"
        ]
        // 支持 nvm 安装的 Node 版本（取最新目录）
        let nvmDir = "\(home)/.nvm/versions/node"
        if let versions = try? fm.contentsOfDirectory(atPath: nvmDir) {
            for version in versions.sorted().reversed() {
                candidates.append("\(nvmDir)/\(version)/bin/node")
            }
        }
        // 支持 fnm 安装的 Node 版本
        let fnmDir = "\(home)/Library/Application Support/fnm/node-versions"
        if let versions = try? fm.contentsOfDirectory(atPath: fnmDir) {
            for version in versions.sorted().reversed() {
                candidates.append("\(fnmDir)/\(version)/installation/bin/node")
            }
        }
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return (path, false)
        }
        let electronBin = "\(projectRoot)/node_modules/electron/dist/Electron.app/Contents/MacOS/Electron"
        if fm.isExecutableFile(atPath: electronBin) {
            return (electronBin, true)
        }
        return nil
    }

    private func screenForCursor() -> NSScreen? {
        let loc = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(loc, $0.frame, false) }
    }

    private func showErrorAlert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "无法打开 Vibe Coding 展柜"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

// MARK: - 零依赖本地展柜 URL Scheme Handler (`vibe-local://`)

private final class VibeLocalSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            finishError(urlSchemeTask, status: 400)
            return
        }

        let host = url.host ?? ""
        let path = url.path

        if (host == "app" && path == "/api/catalog") || (host == "api" && path == "/catalog") {
            let folderURL = SettingsStore.shared.resolvedVibeGalleryFolderURL
            let result = VibeGalleryLocalStore.shared.loadCatalog(folderURL: folderURL)
            let data = (try? JSONEncoder().encode(result)) ?? Data("{}".utf8)
            finishOK(urlSchemeTask, url: url, data: data, mimeType: "application/json; charset=utf-8")
            return
        }

        if (host == "app" && path.hasPrefix("/media/")) || host == "media" {
            let rawPath: String
            if host == "app" {
                rawPath = String(path.dropFirst("/media/".count))
            } else {
                rawPath = String(path.dropFirst())
            }
            let decoded = rawPath.removingPercentEncoding ?? rawPath
            let folderURL = SettingsStore.shared.resolvedVibeGalleryFolderURL
            guard let fileURL = VibeGalleryLocalStore.shared.resolveMediaURL(relativePath: decoded, in: folderURL),
                  let data = try? Data(contentsOf: fileURL) else {
                finishError(urlSchemeTask, status: 404)
                return
            }
            let mime = mimeType(for: fileURL.pathExtension)
            finishOK(urlSchemeTask, url: url, data: data, mimeType: mime)
            return
        }

        if host == "app" {
            guard let htmlURL = AppResources.url(forResource: "VibeGalleryLocal", withExtension: "html"),
                  let data = try? Data(contentsOf: htmlURL) else {
                finishError(urlSchemeTask, status: 404)
                return
            }
            finishOK(urlSchemeTask, url: url, data: data, mimeType: "text/html; charset=utf-8")
            return
        }

        finishError(urlSchemeTask, status: 404)
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func finishOK(_ task: WKURLSchemeTask, url: URL, data: Data, mimeType: String) {
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": mimeType,
                "Content-Length": "\(data.count)",
                "Cache-Control": "no-store",
                "Access-Control-Allow-Origin": "*"
            ]
        )!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    private func finishError(_ task: WKURLSchemeTask, status: Int) {
        let url = task.request.url ?? URL(string: "vibe-local://error")!
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        task.didReceive(response)
        task.didFinish()
    }

    private func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "png": "image/png"
        case "jpg", "jpeg": "image/jpeg"
        case "webp": "image/webp"
        case "gif": "image/gif"
        case "svg": "image/svg+xml"
        case "mp4": "video/mp4"
        case "mov": "video/quicktime"
        case "html", "htm": "text/html; charset=utf-8"
        default: "application/octet-stream"
        }
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

private final class VibeCodingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class NonInteractiveView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class VibeCodingRootView: NSView {
    private let activeCardRect: NSRect
    var onOutsideClick: (() -> Void)?

    init(frame frameRect: NSRect, activeCardRect: NSRect) {
        self.activeCardRect = activeCardRect
        super.init(frame: frameRect)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard activeCardRect.contains(local) else {
            return self
        }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if !activeCardRect.contains(local) {
            onOutsideClick?()
            return
        }
        super.mouseDown(with: event)
    }
}
