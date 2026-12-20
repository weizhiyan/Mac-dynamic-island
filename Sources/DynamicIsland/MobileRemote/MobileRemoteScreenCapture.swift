import AppKit
import Combine
import CoreImage
import CoreMedia
import CoreVideo
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

private final class LiveScreenStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let colorSpace = CGColorSpaceCreateDeviceRGB()
    private let lock = NSLock()
    private var jpegQuality: CGFloat
    private var isEncoding = false
    private var lastEmitTime: CFAbsoluteTime = 0
    private var minInterval: CFAbsoluteTime = 1.0 / 15.0
    var onFrame: (@Sendable (Data) -> Void)?
    var onError: (@Sendable () -> Void)?

    init(quality: CGFloat = 0.56) {
        self.jpegQuality = quality
        super.init()
    }

    func updateQuality(_ quality: CGFloat) {
        lock.lock()
        jpegQuality = quality
        lock.unlock()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let statusRaw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: statusRaw),
              status == .complete else {
            return
        }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        if isEncoding || (now - lastEmitTime) < minInterval {
            lock.unlock()
            return
        }
        isEncoding = true
        lastEmitTime = now
        let quality = jpegQuality
        let callback = onFrame
        lock.unlock()

        defer {
            lock.lock()
            isEncoding = false
            lock.unlock()
        }

        guard let callback else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let options: [CIImageRepresentationOption: Any] = [
            kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: quality
        ]
        if let jpegData = ciContext.jpegRepresentation(of: ciImage, colorSpace: colorSpace, options: options),
           !jpegData.isEmpty {
            callback(jpegData)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.lock()
        let cb = onError
        lock.unlock()
        cb?()
    }
}

@MainActor
final class MobileRemoteScreenCapture: ObservableObject {
    static let shared = MobileRemoteScreenCapture()

    private static let enabledKey = "mobileRemoteScreenSharingEnabled"

    @Published private(set) var isEnabled = false
    @Published private(set) var hasPermission = false

    private let sampleQueue = DispatchQueue(
        label: "com.zhiyan.dynamicisland.mobile-remote.screen-stream",
        qos: .userInteractive
    )
    private var stream: SCStream?
    private var streamOutput: LiveScreenStreamOutput?
    private var activeDisplaySize: CGSize = .zero
    private var currentZoomed = false
    private var isStartingStream = false
    private var latestFrame: Data?
    private var frameHandler: (@Sendable (Data) -> Void)?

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

    func startStreaming(zoomed: Bool, onFrame: @escaping @Sendable (Data) -> Void) async -> String? {
        guard isEnabled, CGPreflightScreenCaptureAccess() else {
            return "请在 Mac 的手机遥控设置中开启画面共享。"
        }
        frameHandler = onFrame

        if let existing = stream {
            streamOutput?.onFrame = { [weak self] data in
                Task { @MainActor [weak self] in
                    self?.latestFrame = data
                }
                onFrame(data)
            }
            if zoomed != currentZoomed {
                currentZoomed = zoomed
                let cfg = makeStreamConfiguration(displaySize: activeDisplaySize, zoomed: zoomed)
                streamOutput?.updateQuality(zoomed ? 0.64 : 0.54)
                try? await existing.updateConfiguration(cfg)
            }
            if let cached = latestFrame {
                onFrame(cached)
            }
            return nil
        }

        guard !isStartingStream else { return nil }
        isStartingStream = true
        defer { isStartingStream = false }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() })
                    ?? content.displays.first else {
                return "没有可用的显示器"
            }
            activeDisplaySize = CGSize(width: display.width, height: display.height)
            currentZoomed = zoomed

            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = makeStreamConfiguration(displaySize: activeDisplaySize, zoomed: zoomed)

            let output = LiveScreenStreamOutput(quality: zoomed ? 0.64 : 0.54)
            output.onFrame = { [weak self] data in
                Task { @MainActor [weak self] in
                    self?.latestFrame = data
                }
                onFrame(data)
            }
            output.onError = { [weak self] in
                Task { @MainActor [weak self] in
                    self?.stop()
                }
            }

            let newStream = SCStream(filter: filter, configuration: config, delegate: output)
            try newStream.addStreamOutput(output, type: .screen, sampleHandlerQueue: sampleQueue)
            try await newStream.startCapture()
            guard isEnabled, CGPreflightScreenCaptureAccess() else {
                try? await newStream.stopCapture()
                return "画面共享已关闭"
            }
            stream = newStream
            streamOutput = output
            return nil
        } catch {
            stop()
            return "无法获取画面，请检查 Mac 的屏幕录制权限。"
        }
    }

    private func makeStreamConfiguration(displaySize: CGSize, zoomed: Bool) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let maxW: CGFloat = zoomed ? 1440 : 1080
        let targetW = max(320, min(displaySize.width, maxW))
        let ratio = displaySize.width > 0 ? displaySize.height / displaySize.width : (9.0 / 16.0)
        let targetH = max(180, (targetW * ratio).rounded())
        config.width = Int(targetW)
        config.height = Int(targetH)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 15)
        config.queueDepth = 2
        config.showsCursor = true
        config.scalesToFit = true
        config.capturesAudio = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        return config
    }

    func stop() {
        frameHandler = nil
        latestFrame = nil
        streamOutput?.onFrame = nil
        streamOutput?.onError = nil
        let activeStream = stream
        stream = nil
        streamOutput = nil
        if let activeStream {
            Task.detached(priority: .utility) {
                try? await activeStream.stopCapture()
            }
        }
    }
}
