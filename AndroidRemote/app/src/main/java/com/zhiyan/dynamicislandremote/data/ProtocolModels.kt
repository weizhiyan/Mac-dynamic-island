package com.zhiyan.dynamicislandremote.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

object RemoteProtocol {
    const val VERSION = 1
    const val HEARTBEAT_INTERVAL_MS = 2_000L
    const val STALE_TIMEOUT_MS = 5_500L
    const val WAKE_PROBE_TIMEOUT_MS = 1_500L
    const val HANDSHAKE_TIMEOUT_MS = 4_000L
    const val BONJOUR_SERVICE_TYPE = "_lingdongdao._tcp."

    val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
        explicitNulls = false
    }
}

// ---- Handshake ----

@Serializable
data class DeviceInfo(
    val id: String,
    val name: String,
    val model: String = "Android"
)

@Serializable
data class AuthRequest(
    val method: String, // "pair" | "token"
    val token: String? = null,
    val code: String? = null
)

@Serializable
data class HelloMessage(
    val t: String = "hello",
    val v: Int = RemoteProtocol.VERSION,
    val device: DeviceInfo,
    val auth: AuthRequest
)

@Serializable
data class HostInfo(
    val name: String,
    val version: String = "",
    val os: String = ""
)

@Serializable
data class RemoteFeatures(
    val secure: Boolean = true,
    val accessibility: Boolean = true,
    val pointer: Boolean = true,
    val gyroscope: Boolean = false,
    val appSwitching: Boolean = true,
    val keyboard: Boolean = true,
    val shortcuts: Boolean = true,
    val media: Boolean = true
)

@Serializable
data class ClientPrefsDto(
    val pointerSpeed: Double? = null,
    val scrollSpeed: Double? = null,
    val pointerAccel: Boolean? = null,
    val naturalScroll: Boolean? = null,
    val hapticEnabled: Boolean? = null,
    val leftHanded: Boolean? = null,
    val voiceMode: String? = null,
    val macVoicePreset: String? = null,
    val inputPrimaryMode: String? = null,
    val liveSyncTyping: Boolean? = null,
    val vibeSubmitWithEnter: Boolean? = null,
    val showVibePhrases: Boolean? = null,
    val vibePhrases: List<String>? = null,
    val lastMode: String? = null,
    val lastCategory: String? = null
)

@Serializable
data class WelcomeMessage(
    val t: String = "welcome",
    val v: Int = 1,
    val host: HostInfo,
    val features: RemoteFeatures = RemoteFeatures(),
    val deviceName: String = "",
    val token: String? = null,
    val prefs: ClientPrefsDto? = null
)

@Serializable
data class DeniedMessage(
    val t: String = "denied",
    val reason: String,
    val message: String
)

// ---- Server -> Client Messages ----

@Serializable
data class ServerEnvelope(
    val t: String
)

@Serializable
data class PongMessage(
    val t: String = "pong",
    val id: Long? = null
)

@Serializable
data class NoticeMessage(
    val t: String = "notice",
    val code: String = "",
    val message: String = ""
)

@Serializable
data class SystemStateMessage(
    val t: String = "systemState",
    val volume: Double = 0.5,
    val muted: Boolean = false,
    val brightness: Double = 0.5,
    val brightnessSupported: Boolean = true
)

@Serializable
data class TextResultMessage(
    val t: String = "textResult",
    val id: Int = 0,
    val accepted: Boolean = false,
    val message: String? = null
)

@Serializable
data class FocusResultMessage(
    val t: String = "focusResult",
    val id: Int? = null,
    val appId: String = "",
    val focused: Boolean = false,
    val message: String = ""
)

@Serializable
data class RemoteAppInfo(
    val id: String,
    val name: String,
    val icon: String? = null,
    val active: Boolean = false,
    val hidden: Boolean = false,
    val running: Boolean = true
)

@Serializable
data class AppsMessage(
    val t: String = "apps",
    val apps: List<RemoteAppInfo> = emptyList(),
    val scope: String = "running"
)

@Serializable
data class ScreenMessage(
    val t: String = "screen",
    val image: String? = null,
    val width: Int? = null,
    val height: Int? = null,
    val message: String? = null
)

@Serializable
data class AINoticeMessage(
    val t: String = "aiNotice",
    val id: String,
    val kind: String, // "confirm" | "question" | "done" | "info"
    val title: String,
    val body: String,
    val appName: String? = null,
    val timestamp: Double = 0.0
)

@Serializable
data class AINoticeDismissMessage(
    val t: String = "aiNoticeDismiss",
    val id: String? = null
)

// ---- Client -> Server Commands ----

@Serializable
data class ClientCommand(
    val t: String,
    val id: Int? = null,
    val button: String? = null,
    val op: String? = null,
    val clicks: Int? = null,
    val appId: String? = null,
    val text: String? = null,
    val key: String? = null,
    val action: String? = null,
    val scope: String? = null,
    val target: String? = null,
    val value: Double? = null,
    val deleteCount: Int? = null,
    val preset: String? = null,
    val zoomed: Boolean? = null,
    val noticeId: String? = null,
    val prefs: ClientPrefsDto? = null
)

@Serializable
data class PingCommand(
    val t: String = "ping",
    val id: Long
)

enum class MacVoicePreset(val wireValue: String, val label: String) {
    FN_SPACE("fnSpace", "微信输入法 · Fn + 空格"),
    RIGHT_OPTION_HOLD("rightOptionHold", "按住右 Option"),
    RIGHT_OPTION_DOUBLE("rightOptionDouble", "双击右 Option"),
    FN_DOUBLE("fnDouble", "双击 Fn"),
    OPTION_SPACE("optionSpace", "Option + 空格"),
    CTRL_SPACE("ctrlSpace", "Control + 空格"),
    CMD_SHIFT_SPACE("cmdShiftSpace", "⌘ + ⇧ + 空格"),
    CMD_DOUBLE("cmdDouble", "双击 Command");

    companion object {
        fun fromWire(value: String?): MacVoicePreset =
            entries.firstOrNull { it.wireValue == value } ?: FN_SPACE
    }
}

enum class MainTab(val wireValue: String, val label: String) {
    TOUCHPAD("pointer", "触控"),
    CONTROL("control", "控制"),
    SCREEN("screen", "画面");

    companion object {
        fun fromWire(value: String?): MainTab = when (value) {
            "control", "apps", "shortcuts" -> CONTROL
            "screen" -> SCREEN
            else -> TOUCHPAD
        }
    }
}

enum class PointerSubMode(val wireValue: String) {
    NORMAL("normal"),
    VIBE("vibe");

    companion object {
        fun fromWire(value: String?): PointerSubMode =
            if (value == "vibe") VIBE else NORMAL
    }
}

data class DiscoveredMac(
    val serviceName: String,
    val hostName: String,
    val ipAddress: String,
    val port: Int,
    val fingerprint: String,
    val macId: String,
    val protocolVersion: Int = 1
)

sealed class ConnectionState {
    data object Disconnected : ConnectionState()
    data object Discovering : ConnectionState()
    data class Connecting(val hostLabel: String) : ConnectionState()
    data class Authenticated(
        val hostName: String,
        val ipAddress: String,
        val port: Int,
        val features: RemoteFeatures
    ) : ConnectionState()
    data class Reconnecting(val reason: String) : ConnectionState()
    data class Error(val message: String, val requiresRepair: Boolean = false) : ConnectionState()
}
