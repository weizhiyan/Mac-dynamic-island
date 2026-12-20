import AppKit
import AudioToolbox
import Carbon.HIToolbox
import CoreAudio
import CoreGraphics
import Darwin
import QuartzCore

final class MobileRemoteInputController: @unchecked Sendable {
    static let shared = MobileRemoteInputController()

    private let queue = DispatchQueue(
        label: "com.zhiyan.dynamicisland.mobile-remote.input",
        qos: .userInteractive
    )
    private let source = CGEventSource(stateID: .hidSystemState)
    private var cursor = CGEvent(source: nil)?.location ?? .zero
    private var desktopBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private var boundsUpdatedAt: TimeInterval = 0
    private var axTrustedCache = false
    private var axTrustedUpdatedAt: TimeInterval = 0
    private var lastMoveAt: TimeInterval = 0
    private var moveRemainder = CGPoint.zero
    private var scrollRemainder = CGPoint.zero
    private var scrollIsActive = false
    private var scrollMomentumIsActive = false
    private var scrollNeedsBegin = false
    private var heldButtons = Set<String>()
    private var heldMacVoiceKeyCode: CGKeyCode?
    private var fallbackVolumeEstimate: Double = 0.5
    private var fallbackBrightnessEstimate: Double = 0.7

    private typealias DisplayServicesGetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias DisplayServicesSetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private lazy var displayServicesHandle: UnsafeMutableRawPointer? = {
        dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    }()

    private lazy var getBrightnessFn: DisplayServicesGetBrightnessFn? = {
        guard let handle = displayServicesHandle,
              let sym = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: DisplayServicesGetBrightnessFn.self)
    }()

    private lazy var setBrightnessFn: DisplayServicesSetBrightnessFn? = {
        guard let handle = displayServicesHandle,
              let sym = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(sym, to: DisplayServicesSetBrightnessFn.self)
    }()

    private init() {}

    private func isAXTrustedCached() -> Bool {
        let now = CACurrentMediaTime()
        if now - axTrustedUpdatedAt > 2.0 {
            axTrustedCache = AXIsProcessTrusted()
            axTrustedUpdatedAt = now
        }
        return axTrustedCache
    }

    func move(dx: Float, dy: Float) {
        queue.async { [weak self] in
            guard let self, self.isAXTrustedCached() else { return }
            self.refreshBoundsIfNeeded()
            self.moveRemainder.x += CGFloat(dx)
            self.moveRemainder.y += CGFloat(dy)
            let ix = self.moveRemainder.x.rounded(.towardZero)
            let iy = self.moveRemainder.y.rounded(.towardZero)
            self.moveRemainder.x -= ix
            self.moveRemainder.y -= iy
            guard ix != 0 || iy != 0 else { return }
            self.applyMove(dx: ix, dy: iy)
        }
    }

    func scroll(dx: Float, dy: Float) {
        queue.async { [weak self] in
            guard let self, self.isAXTrustedCached() else { return }
            self.scrollRemainder.x += CGFloat(dx)
            self.scrollRemainder.y += CGFloat(dy)
            let ix = Int32(self.scrollRemainder.x.rounded(.towardZero))
            let iy = Int32(self.scrollRemainder.y.rounded(.towardZero))
            self.scrollRemainder.x -= CGFloat(ix)
            self.scrollRemainder.y -= CGFloat(iy)
            guard ix != 0 || iy != 0 else { return }
            let phase: Int64 = self.scrollIsActive ? (self.scrollNeedsBegin ? 1 : 2) : 0
            let momentum: Int64 = self.scrollMomentumIsActive ? (self.scrollNeedsBegin ? 1 : 2) : 0
            self.postScroll(dx: ix, dy: iy, phase: phase, momentum: momentum)
            self.scrollNeedsBegin = false
        }
    }

    func scrollPhase(_ operation: MobileRemoteScrollOperation) {
        queue.async { [weak self] in
            guard let self else { return }
            switch operation {
            case .begin:
                self.endScroll()
                self.scrollIsActive = true
                self.scrollNeedsBegin = true
            case .end:
                if self.scrollIsActive { self.endScroll() }
            case .momentumBegin:
                self.endScroll()
                self.scrollMomentumIsActive = true
                self.scrollNeedsBegin = true
            case .momentumEnd:
                if self.scrollMomentumIsActive { self.endScroll() }
            }
        }
    }

    private func postScroll(dx: Int32, dy: Int32, phase: Int64, momentum: Int64) {
        guard let event = CGEvent(
            scrollWheelEvent2Source: source,
            units: .pixel,
            wheelCount: 2,
            wheel1: dy,
            wheel2: dx,
            wheel3: 0
        ) else { return }
        event.location = CGEvent(source: nil)?.location ?? cursor
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        event.post(tap: .cghidEventTap)
    }

    private func endScroll() {
        if !scrollNeedsBegin && (scrollIsActive || scrollMomentumIsActive) {
            postScroll(dx: 0, dy: 0, phase: scrollIsActive ? 4 : 0, momentum: scrollMomentumIsActive ? 3 : 0)
        }
        scrollIsActive = false
        scrollMomentumIsActive = false
        scrollNeedsBegin = false
        scrollRemainder = .zero
    }

    func button(_ name: String, down: Bool, clicks: Int = 1) {
        queue.async { [weak self] in
            guard let self, AXIsProcessTrusted() else { return }
            self.postButton(name: name, down: down, clicks: clicks)
        }
    }

    func click(_ name: String, clicks: Int = 1) {
        let count = min(max(clicks, 1), 3)
        queue.async { [weak self] in
            guard let self, AXIsProcessTrusted() else { return }
            self.postButton(name: name, down: true, clicks: count)
            self.queue.asyncAfter(deadline: .now() + 0.012) { [weak self] in
                self?.postButton(name: name, down: false, clicks: count)
            }
        }
    }

    func releaseAll() {
        queue.async { [weak self] in
            guard let self else { return }
            self.endScroll()
            for button in self.heldButtons {
                self.postButton(name: button, down: false, clicks: 1)
            }
            self.heldButtons.removeAll()
            if let heldVoice = self.heldMacVoiceKeyCode {
                self.postModifierKey(heldVoice, down: false)
                self.heldMacVoiceKeyCode = nil
            }
            self.moveRemainder = .zero
            self.scrollRemainder = .zero
        }
    }

    func type(_ input: MobileRemoteKeyboardInput) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self, AXIsProcessTrusted(), CGPreflightPostEventAccess() else {
                    continuation.resume(returning: false)
                    return
                }
                switch input {
                case .text(let text):
                    continuation.resume(returning: self.postText(text))
                case .key(let key):
                    let keyCode: Int = switch key {
                    case .backspace: kVK_Delete
                    case .delete: kVK_ForwardDelete
                    case .enter: kVK_Return
                    case .escape: kVK_Escape
                    case .tab: kVK_Tab
                    case .space: kVK_Space
                    case .up: kVK_UpArrow
                    case .down: kVK_DownArrow
                    case .left: kVK_LeftArrow
                    case .right: kVK_RightArrow
                    }
                    continuation.resume(returning: self.postKey(CGKeyCode(keyCode)))
                }
            }
        }
    }

    func syncEdit(_ edit: MobileRemoteSyncEdit) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self, AXIsProcessTrusted(), CGPreflightPostEventAccess() else {
                    continuation.resume(returning: false)
                    return
                }
                var ok = true
                if edit.deleteCount > 0 {
                    for _ in 0..<edit.deleteCount {
                        if !self.postKey(CGKeyCode(kVK_Delete)) {
                            ok = false
                            break
                        }
                    }
                }
                if ok, !edit.text.isEmpty {
                    ok = self.postText(edit.text)
                }
                continuation.resume(returning: ok)
            }
        }
    }

    func triggerMacVoice(preset: MobileRemoteMacVoicePreset, operation: String) {
        queue.async { [weak self] in
            guard let self, AXIsProcessTrusted(), CGPreflightPostEventAccess() else { return }
            switch preset {
            case .fnSpace:
                self.postModifierKey(CGKeyCode(kVK_Function), down: true)
                usleep(22_000)
                self.postKey(CGKeyCode(kVK_Space), flags: .maskSecondaryFn)
                usleep(22_000)
                self.postModifierKey(CGKeyCode(kVK_Function), down: false)
            case .rightOptionHold:
                let keyCode = CGKeyCode(kVK_RightOption)
                if operation == "down" {
                    self.heldMacVoiceKeyCode = keyCode
                    self.postModifierKey(keyCode, down: true)
                } else if operation == "up" {
                    self.postModifierKey(keyCode, down: false)
                    if self.heldMacVoiceKeyCode == keyCode {
                        self.heldMacVoiceKeyCode = nil
                    }
                } else {
                    if self.heldMacVoiceKeyCode == keyCode {
                        self.postModifierKey(keyCode, down: false)
                        self.heldMacVoiceKeyCode = nil
                    } else {
                        self.heldMacVoiceKeyCode = keyCode
                        self.postModifierKey(keyCode, down: true)
                    }
                }
            case .rightOptionDouble:
                self.postDoubleModifierTap(CGKeyCode(kVK_RightOption))
            case .fnDouble:
                self.postDoubleModifierTap(CGKeyCode(kVK_Function))
            case .cmdDouble:
                self.postDoubleModifierTap(CGKeyCode(kVK_Command))
            case .optionSpace:
                self.postKey(CGKeyCode(kVK_Space), flags: .maskAlternate)
            case .ctrlSpace:
                self.postKey(CGKeyCode(kVK_Space), flags: .maskControl)
            case .cmdShiftSpace:
                self.postKey(CGKeyCode(kVK_Space), flags: [.maskCommand, .maskShift])
            }
        }
    }

    private func modifierFlag(for keyCode: CGKeyCode) -> CGEventFlags {
        switch Int(keyCode) {
        case kVK_Option:
            return CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x0000_0020)
        case kVK_RightOption:
            return CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x0000_0040)
        case kVK_Command:
            return CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x0000_0008)
        case kVK_RightCommand:
            return CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x0000_0010)
        case kVK_Control:
            return CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | 0x0000_0001)
        case kVK_RightControl:
            return CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | 0x0000_2000)
        case kVK_Shift:
            return CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x0000_0002)
        case kVK_RightShift:
            return CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x0000_0004)
        case kVK_Function:
            return .maskSecondaryFn
        default:
            return []
        }
    }

    private func postModifierKey(_ keyCode: CGKeyCode, down: Bool) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { return }
        event.type = .flagsChanged
        event.flags = down ? modifierFlag(for: keyCode) : []
        event.post(tap: .cghidEventTap)
    }

    private func postDoubleModifierTap(_ keyCode: CGKeyCode) {
        postModifierKey(keyCode, down: true)
        usleep(28_000)
        postModifierKey(keyCode, down: false)
        usleep(75_000)
        postModifierKey(keyCode, down: true)
        usleep(28_000)
        postModifierKey(keyCode, down: false)
    }

    func performShortcut(_ action: MobileRemoteShortcutAction) {
        queue.async { [weak self] in
            guard let self, AXIsProcessTrusted() else { return }
            switch action {
            case .copy: self.postKey(CGKeyCode(kVK_ANSI_C), flags: .maskCommand)
            case .paste: self.postKey(CGKeyCode(kVK_ANSI_V), flags: .maskCommand)
            case .cut: self.postKey(CGKeyCode(kVK_ANSI_X), flags: .maskCommand)
            case .undo: self.postKey(CGKeyCode(kVK_ANSI_Z), flags: .maskCommand)
            case .redo: self.postKey(CGKeyCode(kVK_ANSI_Z), flags: [.maskCommand, .maskShift])
            case .selectAll: self.postKey(CGKeyCode(kVK_ANSI_A), flags: .maskCommand)
            case .ctrlC: self.postKey(CGKeyCode(kVK_ANSI_C), flags: .maskControl)
            case .clearTerminal: self.postKey(CGKeyCode(kVK_ANSI_K), flags: .maskCommand)
            case .newSession: self.postKey(CGKeyCode(kVK_ANSI_N), flags: .maskCommand)
            case .toggleVibeGallery: break
            case .missionControl: self.postKey(CGKeyCode(kVK_UpArrow), flags: .maskControl)
            case .appExpose: self.postKey(CGKeyCode(kVK_DownArrow), flags: .maskControl)
            case .spaceLeft: self.postKey(CGKeyCode(kVK_LeftArrow), flags: .maskControl)
            case .spaceRight: self.postKey(CGKeyCode(kVK_RightArrow), flags: .maskControl)
            case .spotlight: self.postKey(CGKeyCode(kVK_Space), flags: .maskCommand)
            case .screenshot: self.postKey(CGKeyCode(kVK_ANSI_4), flags: [.maskCommand, .maskShift])
            case .appSwitch: self.postKey(CGKeyCode(kVK_Tab), flags: .maskCommand)
            case .closeWindow: self.postKey(CGKeyCode(kVK_ANSI_W), flags: .maskCommand)
            case .playPause: self.postMediaKey(NX_KEYTYPE_PLAY)
            case .prevTrack: self.postMediaKey(NX_KEYTYPE_PREVIOUS)
            case .nextTrack: self.postMediaKey(NX_KEYTYPE_NEXT)
            case .volumeUp: self.postMediaKey(NX_KEYTYPE_SOUND_UP)
            case .volumeDown: self.postMediaKey(NX_KEYTYPE_SOUND_DOWN)
            case .mute: self.toggleMuteSynchronously()
            case .brightnessUp: self.postMediaKey(NX_KEYTYPE_BRIGHTNESS_UP)
            case .brightnessDown: self.postMediaKey(NX_KEYTYPE_BRIGHTNESS_DOWN)
            }
        }
    }

    // MARK: - 系统音量与屏幕亮度读写

    func systemState() async -> MobileRemoteSystemState {
        await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: MobileRemoteSystemState(volume: 0.5, muted: false, brightness: 0.7, brightnessSupported: false))
                    return
                }
                continuation.resume(returning: self.readSystemStateSynchronously())
            }
        }
    }

    func setLevel(_ command: MobileRemoteLevelCommand) async -> MobileRemoteSystemState {
        await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: MobileRemoteSystemState(volume: 0.5, muted: false, brightness: 0.7, brightnessSupported: false))
                    return
                }
                let clamped = min(max(command.value, 0), 1)
                switch command.target {
                case .volume:
                    if !self.setSystemVolumeScalar(Float32(clamped)) {
                        let steps = Int(((clamped - self.fallbackVolumeEstimate) * 16).rounded())
                        if steps != 0 {
                            let key = steps > 0 ? NX_KEYTYPE_SOUND_UP : NX_KEYTYPE_SOUND_DOWN
                            for _ in 0..<min(abs(steps), 8) {
                                self.postMediaKey(key)
                            }
                            self.fallbackVolumeEstimate = clamped
                        }
                    } else {
                        self.fallbackVolumeEstimate = clamped
                    }
                case .brightness:
                    if !self.setMainDisplayBrightness(Float(clamped)) {
                        let steps = Int(((clamped - self.fallbackBrightnessEstimate) * 16).rounded())
                        if steps != 0 {
                            let key = steps > 0 ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN
                            for _ in 0..<min(abs(steps), 8) {
                                self.postMediaKey(key)
                            }
                            self.fallbackBrightnessEstimate = clamped
                        }
                    } else {
                        self.fallbackBrightnessEstimate = clamped
                    }
                }
                continuation.resume(returning: self.readSystemStateSynchronously())
            }
        }
    }

    private func readSystemStateSynchronously() -> MobileRemoteSystemState {
        let volume = readSystemVolumeScalar().map(Double.init) ?? fallbackVolumeEstimate
        let muted = readSystemMute() ?? false
        let brightnessReading = readMainDisplayBrightness()
        let brightness = brightnessReading.map(Double.init) ?? fallbackBrightnessEstimate
        fallbackVolumeEstimate = volume
        fallbackBrightnessEstimate = brightness
        return MobileRemoteSystemState(
            volume: min(max(volume, 0), 1),
            muted: muted,
            brightness: min(max(brightness, 0), 1),
            brightnessSupported: brightnessReading != nil
        )
    }

    private func defaultOutputAudioDevice() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr && deviceID != 0 ? deviceID : nil
    }

    private func readSystemVolumeScalar() -> Float32? {
        guard let deviceID = defaultOutputAudioDevice() else { return nil }
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var virtualAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualAddress),
           AudioObjectGetPropertyData(deviceID, &virtualAddress, 0, nil, &size, &volume) == noErr {
            return volume
        }
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &volume) == noErr {
                return volume
            }
        }
        return nil
    }

    private func setSystemVolumeScalar(_ value: Float32) -> Bool {
        guard let deviceID = defaultOutputAudioDevice() else { return false }
        var volume = min(max(value, 0), 1)
        let size = UInt32(MemoryLayout<Float32>.size)

        if volume > 0.005 {
            _ = setSystemMute(false, deviceID: deviceID)
        }

        var virtualAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable = DarwinBoolean(false)
        if AudioObjectHasProperty(deviceID, &virtualAddress),
           AudioObjectIsPropertySettable(deviceID, &virtualAddress, &settable) == noErr,
           settable.boolValue,
           AudioObjectSetPropertyData(deviceID, &virtualAddress, 0, nil, size, &volume) == noErr {
            return true
        }

        var updated = false
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            var channelSettable = DarwinBoolean(false)
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectIsPropertySettable(deviceID, &addr, &channelSettable) == noErr,
               channelSettable.boolValue,
               AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &volume) == noErr {
                updated = true
            }
        }
        return updated
    }

    private func readSystemMute() -> Bool? {
        guard let deviceID = defaultOutputAudioDevice() else { return nil }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address),
              AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted) == noErr else {
            return nil
        }
        return muted != 0
    }

    private func setSystemMute(_ muted: Bool, deviceID: AudioDeviceID? = nil) -> Bool {
        guard let targetDevice = deviceID ?? defaultOutputAudioDevice() else { return false }
        var flag: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(targetDevice, &address),
              AudioObjectIsPropertySettable(targetDevice, &address, &settable) == noErr,
              settable.boolValue else { return false }
        return AudioObjectSetPropertyData(targetDevice, &address, 0, nil, size, &flag) == noErr
    }

    private func toggleMuteSynchronously() {
        if let current = readSystemMute(), setSystemMute(!current) {
            return
        }
        postMediaKey(NX_KEYTYPE_MUTE)
    }

    private func readMainDisplayBrightness() -> Float? {
        guard let getFn = getBrightnessFn else { return nil }
        var level: Float = 0
        let displayID = CGMainDisplayID()
        guard getFn(displayID, &level) == 0, level.isFinite else { return nil }
        return min(max(level, 0), 1)
    }

    private func setMainDisplayBrightness(_ value: Float) -> Bool {
        guard let setFn = setBrightnessFn else { return false }
        let displayID = CGMainDisplayID()
        return setFn(displayID, min(max(value, 0), 1)) == 0
    }

    private func postText(_ text: String) -> Bool {
        var chunk: [UniChar] = []
        for scalar in text.unicodeScalars {
            let units = String(scalar).utf16
            if chunk.count + units.count > 20 {
                guard postKey(0, text: chunk) else { return false }
                chunk.removeAll(keepingCapacity: true)
            }
            chunk.append(contentsOf: units)
        }
        if !chunk.isEmpty {
            return postKey(0, text: chunk)
        }
        return true
    }

    @discardableResult
    private func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags = [], text: [UniChar]? = nil) -> Bool {
        for down in [true, false] {
            guard let event = CGEvent(
                keyboardEventSource: source,
                virtualKey: keyCode,
                keyDown: down
            ) else { return false }
            event.flags = flags
            text?.withUnsafeBufferPointer { units in
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units.baseAddress)
            }
            event.post(tap: .cghidEventTap)
        }
        return true
    }

    private func postMediaKey(_ keyType: Int32) {
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((keyType << 16) | (down ? 0xa00 : 0xb00))
            guard let nsEvent = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ),
            let cgEvent = nsEvent.cgEvent else { continue }
            cgEvent.post(tap: .cghidEventTap)
        }
    }

    private func applyMove(dx: CGFloat, dy: CGFloat) {
        let now = CACurrentMediaTime()
        if now - lastMoveAt > 0.25 {
            syncCursor()
        }
        lastMoveAt = now

        let target = CGPoint(x: cursor.x + dx, y: cursor.y + dy)
        let clamped = CGPoint(
            x: min(max(target.x, desktopBounds.minX), desktopBounds.maxX - 1),
            y: min(max(target.y, desktopBounds.minY), desktopBounds.maxY - 1)
        )
        cursor = clamped

        let type: CGEventType
        let button: CGMouseButton
        if heldButtons.contains("left") {
            type = .leftMouseDragged
            button = .left
        } else if heldButtons.contains("right") {
            type = .rightMouseDragged
            button = .right
        } else if heldButtons.contains("middle") {
            type = .otherMouseDragged
            button = .center
        } else {
            type = .mouseMoved
            button = .left
        }
        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: type,
            mouseCursorPosition: clamped,
            mouseButton: button
        ) else { return }
        event.flags = []
        event.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx.rounded()))
        event.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy.rounded()))
        event.post(tap: .cghidEventTap)
    }

    private func postButton(name: String, down: Bool, clicks: Int) {
        let normalized = ["left", "right", "middle"].contains(name) ? name : "left"
        syncCursor()
        let (button, downType, upType): (CGMouseButton, CGEventType, CGEventType) = switch normalized {
        case "right": (.right, .rightMouseDown, .rightMouseUp)
        case "middle": (.center, .otherMouseDown, .otherMouseUp)
        default: (.left, .leftMouseDown, .leftMouseUp)
        }
        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: down ? downType : upType,
            mouseCursorPosition: cursor,
            mouseButton: button
        ) else { return }
        event.flags = []
        event.setIntegerValueField(.mouseEventClickState, value: Int64(min(max(clicks, 1), 3)))
        if normalized == "middle" {
            event.setIntegerValueField(.mouseEventButtonNumber, value: 2)
        }
        event.post(tap: .cghidEventTap)
        if down {
            heldButtons.insert(normalized)
        } else {
            heldButtons.remove(normalized)
        }
    }

    private func syncCursor() {
        if let location = CGEvent(source: nil)?.location {
            cursor = location
        }
    }

    private func refreshBoundsIfNeeded() {
        let now = CACurrentMediaTime()
        guard now - boundsUpdatedAt > 2 else { return }
        boundsUpdatedAt = now

        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success, count > 0 else { return }
        var bounds = CGDisplayBounds(displays[0])
        for display in displays.dropFirst() {
            bounds = bounds.union(CGDisplayBounds(display))
        }
        desktopBounds = bounds
        cursor = CGPoint(
            x: min(max(cursor.x, bounds.minX), bounds.maxX - 1),
            y: min(max(cursor.y, bounds.minY), bounds.maxY - 1)
        )
    }
}
