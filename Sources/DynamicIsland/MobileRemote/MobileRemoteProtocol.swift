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
}

struct MobileRemoteWelcome: Encodable, Sendable {
    let t = "welcome"
    let v: Int
    let host: MobileRemoteHostInfo
    let features: MobileRemoteFeatures
    let deviceName: String
    let token: String?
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

struct MobileRemoteAppInfo: Encodable, Sendable, Identifiable {
    let id: String
    let name: String
    let icon: String?
    let active: Bool
    let hidden: Bool
}

struct MobileRemoteAppsMessage: Encodable, Sendable {
    let t = "apps"
    let apps: [MobileRemoteAppInfo]
}

struct MobileRemoteAppAction: Encodable, Sendable {
    let t = "appAction"
    let appId: String
    let id: Int?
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
            guard let key, let key = MobileRemoteKeyboardInput.Key(rawValue: key) else { return nil }
            return .key(key)
        default:
            return nil
        }
    }
}

enum MobileRemoteKeyboardInput: Equatable, Sendable {
    enum Key: String, Sendable {
        case backspace
        case enter
    }

    case text(String)
    case key(Key)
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
