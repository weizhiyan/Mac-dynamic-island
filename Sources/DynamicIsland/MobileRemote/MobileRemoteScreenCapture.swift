import AppKit
import Combine
import ScreenCaptureKit

@MainActor
final class MobileRemoteScreenCapture: ObservableObject {
    static let shared = MobileRemoteScreenCapture()

    private static let enabledKey = "mobileRemoteScreenSharingEnabled"

    @Published private(set) var isEnabled = false
    @Published private(set) var hasPermission = false
    private var isCapturing = false
    private var content: SCShareableContent?
    private var contentUpdatedAt = Date.distantPast
    private var lastCaptureAt = Date.distantPast

    private init() {
        refreshPermissionState()
        let saved = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        isEnabled = saved && hasPermission
    }

    @discardableResult
    func refreshPermissionState() -> Bool {
        let granted = CGPreflightScreenCaptureAccess()
        hasPermission = granted
        if granted, UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true {
            isEnabled = true
        } else if !granted {
            isEnabled = false
        }
        return granted
    }

    func openSystemSettings() {
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        guard enabled else {
            isEnabled = false
            stop()
            return
        }
        let granted = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        hasPermission = granted
        isEnabled = granted
        if !granted, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func stop() {
        content = nil
        contentUpdatedAt = .distantPast
        isCapturing = false
    }

    func frame() async -> MobileRemoteScreenMessage {
        func unavailable(_ message: String) -> MobileRemoteScreenMessage {
            .init(image: nil, width: nil, height: nil, message: message)
        }
        guard isEnabled, CGPreflightScreenCaptureAccess() else {
            return unavailable("请在 Mac 的手机遥控设置中开启画面共享。")
        }
        guard !isCapturing, Date().timeIntervalSince(lastCaptureAt) >= 0.18 else {
            return unavailable("正在更新画面")
        }
        isCapturing = true
        lastCaptureAt = Date()
        defer { isCapturing = false }
        do {
            if content == nil || Date().timeIntervalSince(contentUpdatedAt) > 5 {
                content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                contentUpdatedAt = Date()
            }
            guard let display = content?.displays.first(where: { $0.displayID == CGMainDisplayID() })
                    ?? content?.displays.first else { return unavailable("没有可用的显示器") }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let configuration = SCStreamConfiguration()
            configuration.width = min(display.width, 1440)
            configuration.height = max(1, Int(Double(display.height) * Double(configuration.width) / Double(display.width)))
            configuration.showsCursor = true
            configuration.scalesToFit = true
            configuration.capturesAudio = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            guard isEnabled, CGPreflightScreenCaptureAccess() else {
                return unavailable("画面共享已关闭")
            }
            let bitmap = NSBitmapImageRep(cgImage: image)
            guard let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.68]) else {
                return unavailable("画面编码失败")
            }
            return .init(image: jpeg.base64EncodedString(), width: image.width, height: image.height, message: nil)
        } catch {
            content = nil
            return unavailable("无法获取画面，请检查 Mac 的屏幕录制权限。")
        }
    }
}
