import AppKit
import Carbon.HIToolbox
import CoreGraphics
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
    private var lastMoveAt: TimeInterval = 0
    private var moveRemainder = CGPoint.zero
    private var scrollRemainder = CGPoint.zero
    private var heldButtons = Set<String>()

    private init() {}

    func move(dx: Float, dy: Float) {
        queue.async { [weak self] in
            guard let self, AXIsProcessTrusted() else { return }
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
            guard let self, AXIsProcessTrusted() else { return }
            self.scrollRemainder.x += CGFloat(dx)
            self.scrollRemainder.y += CGFloat(dy)
            let ix = Int32(self.scrollRemainder.x.rounded(.towardZero))
            let iy = Int32(self.scrollRemainder.y.rounded(.towardZero))
            self.scrollRemainder.x -= CGFloat(ix)
            self.scrollRemainder.y -= CGFloat(iy)
            guard ix != 0 || iy != 0,
                  let event = CGEvent(
                    scrollWheelEvent2Source: self.source,
                    units: .pixel,
                    wheelCount: 2,
                    wheel1: iy,
                    wheel2: ix,
                    wheel3: 0
                  ) else { return }
            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event.post(tap: .cghidEventTap)
        }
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
            for button in self.heldButtons {
                self.postButton(name: button, down: false, clicks: 1)
            }
            self.heldButtons.removeAll()
            self.moveRemainder = .zero
            self.scrollRemainder = .zero
        }
    }

    func type(_ input: MobileRemoteKeyboardInput) {
        queue.async { [weak self] in
            guard let self, AXIsProcessTrusted() else { return }
            switch input {
            case .text(let text):
                self.postText(text)
            case .key(let key):
                let keyCode = key == .backspace ? kVK_Delete : kVK_Return
                self.postKey(CGKeyCode(keyCode))
            }
        }
    }

    private func postText(_ text: String) {
        var chunk: [UniChar] = []
        for scalar in text.unicodeScalars {
            let units = String(scalar).utf16
            if chunk.count + units.count > 20 {
                postKey(0, text: chunk)
                chunk.removeAll(keepingCapacity: true)
            }
            chunk.append(contentsOf: units)
        }
        if !chunk.isEmpty {
            postKey(0, text: chunk)
        }
    }

    private func postKey(_ keyCode: CGKeyCode, text: [UniChar]? = nil) {
        for down in [true, false] {
            guard let event = CGEvent(
                keyboardEventSource: source,
                virtualKey: keyCode,
                keyDown: down
            ) else { continue }
            event.flags = []
            text?.withUnsafeBufferPointer { units in
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units.baseAddress)
            }
            event.post(tap: .cghidEventTap)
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
