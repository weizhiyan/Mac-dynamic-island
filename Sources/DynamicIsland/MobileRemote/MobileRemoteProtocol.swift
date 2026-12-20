import Foundation

enum MobileRemoteProtocol {
    static let version = 1
    static let maximumMessageBytes = 1 << 20
    static let heartbeatInterval: TimeInterval = 2
    static let connectionTimeout: TimeInterval = 8
}

struct MobileRemoteDeviceInfo: Codable, Sendable {
    let id: String
    let name: String
    let model: String?
}

struct MobileRemoteAuthRequest: Codable, Sendable {
    let method: String
    let token: String?
    let code: String?
}

struct MobileRemoteHello: Codable, Sendable {
    let t: String
    let v: Int
    let device: MobileRemoteDeviceInfo
    let auth: MobileRemoteAuthRequest
}

struct MobileRemoteHostInfo: Encodable, Sendable {
    let name: String
    let version: String
    let os: String
}

struct MobileRemoteFeatures: Encodable, Sendable {
    let secure: Bool
    let accessibility: Bool
    let pointer: Bool
    let gyroscope: Bool
    let appSwitching: Bool
    let keyboard: Bool
    let shortcuts: Bool
    let media: Bool
}

struct MobileRemoteWelcome: Encodable, Sendable {
    let t = "welcome"
    let v: Int
    let host: MobileRemoteHostInfo
    let features: MobileRemoteFeatures
    let deviceName: String
    let token: String?
    var prefs: MobileRemoteClientPrefs? = nil
}

struct MobileRemoteClientPrefs: Codable, Equatable, Sendable {
    var pointerSpeed: Double?
    var scrollSpeed: Double?
    var pointerAccel: Bool?
    var naturalScroll: Bool?
    var hapticEnabled: Bool?
    var leftHanded: Bool?
    var voiceMode: String?
    var macVoicePreset: String?
    var inputPrimaryMode: String?
    var liveSyncTyping: Bool?
    var vibeSubmitWithEnter: Bool?
    var showVibePhrases: Bool?
    var vibePhrases: [String]?
    var lastMode: String?
    var lastCategory: String?
}

enum MobileRemoteMacVoicePreset: String, Equatable, Sendable {
    case fnSpace
    case rightOptionHold
    case rightOptionDouble
    case fnDouble
    case optionSpace
    case ctrlSpace
    case cmdShiftSpace
    case cmdDouble
}

struct MobileRemoteSyncEdit: Equatable, Sendable {
    let deleteCount: Int
    let text: String
}

struct MobileRemoteDenied: Encodable, Sendable {
    let t = "denied"
    let reason: String
    let message: String
}

struct MobileRemotePong: Encodable, Sendable {
    let t = "pong"
    let id: Int?
}

struct MobileRemoteNotice: Encodable, Sendable {
    let t = "notice"
    let code: String
    let message: String
}

struct MobileRemoteSystemState: Encodable, Equatable, Sendable {
    let t = "systemState"
    let volume: Double
    let muted: Bool
    let brightness: Double
    let brightnessSupported: Bool
}

struct MobileRemoteTextResult: Encodable, Sendable {
    let t = "textResult"
    let id: Int
    let accepted: Bool
    let message: String?
}

enum MobileRemoteScrollOperation: String, Sendable {
    case begin
    case end
    case momentumBegin
    case momentumEnd
}

struct MobileRemoteAppInfo: Encodable, Sendable, Identifiable {
    let id: String
    let name: String
    let icon: String?
    let active: Bool
    let hidden: Bool
    var running: Bool = true
}

struct MobileRemoteAppsMessage: Encodable, Sendable {
    let t = "apps"
    let apps: [MobileRemoteAppInfo]
    var scope: String = "running"
}

struct MobileRemoteFocusResult: Encodable, Sendable {
    let t = "focusResult"
    let id: Int?
    let appId: String
    let focused: Bool
    let message: String
}

struct MobileRemoteScreenMessage: Encodable, Sendable {
    let t = "screen"
    let image: String?
    let width: Int?
    let height: Int?
    let message: String?
}

struct MobileRemoteAINotificationMessage: Encodable, Sendable {
    let t = "aiNotice"
    let id: String
    let kind: String
    let title: String
    let body: String
    let appName: String?
    let timestamp: Double
}

struct MobileRemoteAINotificationDismissMessage: Encodable, Sendable {
    let t = "aiNoticeDismiss"
    let id: String?
}

struct MobileRemoteAppAction: Encodable, Sendable {
    let t = "appAction"
    let appId: String
    let id: Int?
}

enum MobileRemoteLevelTarget: String, Equatable, Sendable {
    case volume
    case brightness
}

struct MobileRemoteLevelCommand: Equatable, Sendable {
    let target: MobileRemoteLevelTarget
    let value: Double
}

struct MobileRemoteClientCommand: Codable, Sendable {
    let t: String
    let id: Int?
    let button: String?
    let op: String?
    let clicks: Int?
    let appId: String?
    let text: String?
    let key: String?
    let action: String?
    let scope: String?
    let target: String?
    let value: Double?
    let deleteCount: Int?
    let preset: String?
    let zoomed: Bool?
    let noticeId: String?
    let prefs: MobileRemoteClientPrefs?

    var syncEdit: MobileRemoteSyncEdit? {
        guard t == "syncEdit" else { return nil }
        let deletes = min(max(deleteCount ?? 0, 0), 256)
        let insert = text ?? ""
        guard deletes > 0 || !insert.isEmpty else { return nil }
        guard insert.utf16.count <= 2_048,
              insert.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters.contains($0)
                      || $0 == "\n" || $0 == "\r" || $0 == "\t"
                      || $0.properties.generalCategory == .format
              }) else { return nil }
        return MobileRemoteSyncEdit(deleteCount: deletes, text: insert)
    }

    var macVoicePreset: MobileRemoteMacVoicePreset? {
        guard t == "macVoice", let preset else { return nil }
        return MobileRemoteMacVoicePreset(rawValue: preset)
    }

    var keyboardInput: MobileRemoteKeyboardInput? {
        switch t {
        case "text":
            guard let text, !text.isEmpty, text.utf16.count <= 2_048,
                  text.unicodeScalars.allSatisfy({
                      !CharacterSet.controlCharacters.contains($0)
                          || $0 == "\n" || $0 == "\r" || $0 == "\t"
                          || $0.properties.generalCategory == .format
                  }) else { return nil }
            return .text(text)
        case "key":
            guard let key, let parsed = MobileRemoteKeyboardInput.Key(rawValue: key) else { return nil }
            return .key(parsed)
        default:
            return nil
        }
    }

    var shortcutAction: MobileRemoteShortcutAction? {
        guard t == "shortcut", let action else { return nil }
        return MobileRemoteShortcutAction(rawValue: action)
    }

    var levelCommand: MobileRemoteLevelCommand? {
        guard t == "setLevel",
              let target,
              let parsedTarget = MobileRemoteLevelTarget(rawValue: target),
              let value,
              value.isFinite else { return nil }
        return MobileRemoteLevelCommand(
            target: parsedTarget,
            value: min(max(value, 0), 1)
        )
    }
}

enum MobileRemoteKeyboardInput: Equatable, Sendable {
    enum Key: String, Sendable {
        case backspace
        case delete
        case enter
        case escape
        case tab
        case space
        case up
        case down
        case left
        case right
    }

    case text(String)
    case key(Key)
}

enum MobileRemoteShortcutAction: String, Equatable, Sendable {
    case copy
    case paste
    case cut
    case undo
    case redo
    case selectAll
    case ctrlC
    case clearTerminal
    case newSession
    case toggleVibeGallery
    case missionControl
    case appExpose
    case spaceLeft
    case spaceRight
    case spotlight
    case screenshot
    case appSwitch
    case closeWindow
    case playPause
    case prevTrack
    case nextTrack
    case volumeUp
    case volumeDown
    case mute
    case brightnessUp
    case brightnessDown
}

enum MobileRemoteBinaryMessage: Equatable, Sendable {
    case move(dx: Float, dy: Float)
    case scroll(dx: Float, dy: Float)

    static func decode(_ data: Data) -> MobileRemoteBinaryMessage? {
        guard data.count == 9 else { return nil }
        let type = data[data.startIndex]
        let x = Float(bitPattern: readUInt32LE(data, offset: 1))
        let y = Float(bitPattern: readUInt32LE(data, offset: 5))
        guard x.isFinite, y.isFinite, abs(x) <= 10_000, abs(y) <= 10_000 else { return nil }
        switch type {
        case 0x01: return .move(dx: x, dy: y)
        case 0x02: return .scroll(dx: x, dy: y)
        default: return nil
        }
    }

    private static func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
        let start = data.startIndex + offset
        return UInt32(data[start])
            | (UInt32(data[start + 1]) << 8)
            | (UInt32(data[start + 2]) << 16)
            | (UInt32(data[start + 3]) << 24)
    }
}

enum MobileRemoteJSON {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return encoder
    }()

    static let decoder = JSONDecoder()

    static func text<T: Encodable>(_ value: T) -> String? {
        guard let data = try? encoder.encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum MobileRemoteInputError: LocalizedError {
    case invalidMessage
    case unsupportedVersion
    case invalidDevice
    case pairingExpired
    case pairingConsumed
    case unknownToken
    case rateLimited
    case busy

    var denialReason: String {
        switch self {
        case .invalidMessage: return "invalidMessage"
        case .unsupportedVersion: return "incompatible"
        case .invalidDevice: return "invalidDevice"
        case .pairingExpired, .pairingConsumed: return "expiredCode"
        case .unknownToken: return "unknown"
        case .rateLimited: return "blocked"
        case .busy: return "busy"
        }
    }

    var message: String {
        switch self {
        case .invalidMessage: return "连接请求格式不正确。"
        case .unsupportedVersion: return "手机页面与 Mac 版本不兼容，请刷新页面。"
        case .invalidDevice: return "设备标识无效。"
        case .pairingExpired, .pairingConsumed: return "配对码已失效，请在 Mac 上刷新后重试。"
        case .unknownToken: return "此设备尚未配对，请重新扫码。"
        case .rateLimited: return "尝试次数过多，请稍后再试。"
        case .busy: return "已有另一台设备正在控制这台 Mac。"
        }
    }
}
