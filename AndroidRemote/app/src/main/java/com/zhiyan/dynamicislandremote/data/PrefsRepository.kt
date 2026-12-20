package com.zhiyan.dynamicislandremote.data

import android.content.Context
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.doublePreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

private val Context.remoteDataStore: DataStore<Preferences> by preferencesDataStore(name = "dynamic_island_remote_prefs")

data class PairingCredentials(
    val deviceId: String,
    val deviceName: String,
    val token: String?,
    val pinnedCertSha256: String?,
    val boundMacId: String?,
    val boundMacName: String?,
    val lastHost: String?,
    val lastPort: Int?
) {
    val isPaired: Boolean get() = !token.isNullOrBlank()
}

data class UserPrefs(
    val pointerSpeed: Double = 2.6,
    val scrollSpeed: Double = 1.6,
    val pointerAccel: Boolean = true,
    val naturalScroll: Boolean = true,
    val hapticEnabled: Boolean = true,
    val leftHanded: Boolean = false,
    val voiceMode: String = "mac", // "phone" | "mac"
    val macVoicePreset: MacVoicePreset = MacVoicePreset.FN_SPACE,
    val inputPrimaryMode: String = "voice", // "keyboard" | "voice"
    val liveSyncTyping: Boolean = false,
    val vibeSubmitWithEnter: Boolean = true,
    val showVibePhrases: Boolean = false,
    val vibePhrases: List<String> = DEFAULT_VIBE_PHRASES,
    val lastTab: MainTab = MainTab.TOUCHPAD,
    val pointerSubMode: PointerSubMode = PointerSubMode.NORMAL,
    val backgroundKeepAlive: Boolean = true,
    val aiNotifyEnabled: Boolean = true,
    val aiNotifyVibrate: Boolean = true,
    val introAnimEnabled: Boolean = true
) {
    fun toWireDto(): ClientPrefsDto = ClientPrefsDto(
        pointerSpeed = pointerSpeed,
        scrollSpeed = scrollSpeed,
        pointerAccel = pointerAccel,
        naturalScroll = naturalScroll,
        hapticEnabled = hapticEnabled,
        leftHanded = leftHanded,
        voiceMode = voiceMode,
        macVoicePreset = macVoicePreset.wireValue,
        inputPrimaryMode = inputPrimaryMode,
        liveSyncTyping = liveSyncTyping,
        vibeSubmitWithEnter = vibeSubmitWithEnter,
        showVibePhrases = showVibePhrases,
        vibePhrases = vibePhrases,
        lastMode = lastTab.wireValue,
        lastCategory = pointerSubMode.wireValue
    )

    companion object {
        val DEFAULT_VIBE_PHRASES = listOf(
            "继续执行",
            "帮我检查一下报错",
            "总结一下改动",
            "直接修改并验证"
        )
    }
}

class PrefsRepository(private val context: Context) {
    private object Keys {
        val DEVICE_ID = stringPreferencesKey("device_id")
        val ENC_TOKEN = stringPreferencesKey("enc_token")
        val ENC_CERT_FP = stringPreferencesKey("enc_cert_fp")
        val BOUND_MAC_ID = stringPreferencesKey("bound_mac_id")
        val BOUND_MAC_NAME = stringPreferencesKey("bound_mac_name")
        val LAST_HOST = stringPreferencesKey("last_host")
        val LAST_PORT = intPreferencesKey("last_port")

        val POINTER_SPEED = doublePreferencesKey("pointer_speed")
        val SCROLL_SPEED = doublePreferencesKey("scroll_speed")
        val POINTER_ACCEL = booleanPreferencesKey("pointer_accel")
        val NATURAL_SCROLL = booleanPreferencesKey("natural_scroll")
        val HAPTIC_ENABLED = booleanPreferencesKey("haptic_enabled")
        val LEFT_HANDED = booleanPreferencesKey("left_handed")
        val VOICE_MODE = stringPreferencesKey("voice_mode")
        val MAC_VOICE_PRESET = stringPreferencesKey("mac_voice_preset")
        val INPUT_PRIMARY_MODE = stringPreferencesKey("input_primary_mode")
        val LIVE_SYNC_TYPING = booleanPreferencesKey("live_sync_typing")
        val VIBE_SUBMIT_WITH_ENTER = booleanPreferencesKey("vibe_submit_with_enter")
        val SHOW_VIBE_PHRASES = booleanPreferencesKey("show_vibe_phrases")
        val VIBE_PHRASES_JSON = stringPreferencesKey("vibe_phrases_json")
        val LAST_TAB = stringPreferencesKey("last_tab")
        val POINTER_SUB_MODE = stringPreferencesKey("pointer_sub_mode")
        val BACKGROUND_KEEP_ALIVE = booleanPreferencesKey("background_keep_alive")
        val AI_NOTIFY_ENABLED = booleanPreferencesKey("ai_notify_enabled")
        val AI_NOTIFY_VIBRATE = booleanPreferencesKey("ai_notify_vibrate")
        val INTRO_ANIM_ENABLED = booleanPreferencesKey("intro_anim_enabled")
    }

    private val crypto = KeystoreCrypto("dynamic_island_remote_aes_v1")

    val credentialsFlow: Flow<PairingCredentials> = context.remoteDataStore.data.map { p ->
        PairingCredentials(
            deviceId = p[Keys.DEVICE_ID] ?: "",
            deviceName = defaultDeviceName(),
            token = p[Keys.ENC_TOKEN]?.let { crypto.decrypt(it) },
            pinnedCertSha256 = p[Keys.ENC_CERT_FP]?.let { crypto.decrypt(it) },
            boundMacId = p[Keys.BOUND_MAC_ID],
            boundMacName = p[Keys.BOUND_MAC_NAME],
            lastHost = p[Keys.LAST_HOST],
            lastPort = p[Keys.LAST_PORT]
        )
    }

    val userPrefsFlow: Flow<UserPrefs> = context.remoteDataStore.data.map { p ->
        val phrases = p[Keys.VIBE_PHRASES_JSON]?.let { raw ->
            raw.split("\u001F").filter { it.isNotBlank() }
        }?.takeIf { it.isNotEmpty() } ?: UserPrefs.DEFAULT_VIBE_PHRASES

        UserPrefs(
            pointerSpeed = p[Keys.POINTER_SPEED] ?: 2.6,
            scrollSpeed = p[Keys.SCROLL_SPEED] ?: 1.6,
            pointerAccel = p[Keys.POINTER_ACCEL] ?: true,
            naturalScroll = p[Keys.NATURAL_SCROLL] ?: true,
            hapticEnabled = p[Keys.HAPTIC_ENABLED] ?: true,
            leftHanded = p[Keys.LEFT_HANDED] ?: false,
            voiceMode = p[Keys.VOICE_MODE] ?: "mac",
            macVoicePreset = MacVoicePreset.fromWire(p[Keys.MAC_VOICE_PRESET]),
            inputPrimaryMode = p[Keys.INPUT_PRIMARY_MODE] ?: "voice",
            liveSyncTyping = p[Keys.LIVE_SYNC_TYPING] ?: false,
            vibeSubmitWithEnter = p[Keys.VIBE_SUBMIT_WITH_ENTER] ?: true,
            showVibePhrases = p[Keys.SHOW_VIBE_PHRASES] ?: false,
            vibePhrases = phrases,
            lastTab = MainTab.fromWire(p[Keys.LAST_TAB]),
            pointerSubMode = PointerSubMode.fromWire(p[Keys.POINTER_SUB_MODE]),
            backgroundKeepAlive = p[Keys.BACKGROUND_KEEP_ALIVE] ?: true,
            aiNotifyEnabled = p[Keys.AI_NOTIFY_ENABLED] ?: true,
            aiNotifyVibrate = p[Keys.AI_NOTIFY_VIBRATE] ?: true,
            introAnimEnabled = p[Keys.INTRO_ANIM_ENABLED] ?: true
        )
    }

    suspend fun ensureDeviceId(): String {
        val current = context.remoteDataStore.data.first()[Keys.DEVICE_ID]
        if (!current.isNullOrBlank()) return current
        val created = UUID.randomUUID().toString()
        context.remoteDataStore.edit { it[Keys.DEVICE_ID] = created }
        return created
    }

    suspend fun getCredentials(): PairingCredentials {
        val id = ensureDeviceId()
        return credentialsFlow.first().copy(deviceId = id)
    }

    suspend fun savePairing(
        token: String?,
        pinnedCertSha256: String?,
        macId: String?,
        macName: String?,
        host: String,
        port: Int
    ) {
        ensureDeviceId()
        context.remoteDataStore.edit { p ->
            if (!token.isNullOrBlank()) {
                p[Keys.ENC_TOKEN] = crypto.encrypt(token)
            }
            if (!pinnedCertSha256.isNullOrBlank()) {
                p[Keys.ENC_CERT_FP] = crypto.encrypt(pinnedCertSha256.lowercase())
            }
            if (!macId.isNullOrBlank()) {
                p[Keys.BOUND_MAC_ID] = macId
            }
            if (!macName.isNullOrBlank()) {
                p[Keys.BOUND_MAC_NAME] = macName
            }
            p[Keys.LAST_HOST] = host
            p[Keys.LAST_PORT] = port
        }
    }

    suspend fun updateLastEndpoint(host: String, port: Int) {
        context.remoteDataStore.edit { p ->
            p[Keys.LAST_HOST] = host
            p[Keys.LAST_PORT] = port
        }
    }

    suspend fun clearPairing() {
        context.remoteDataStore.edit { p ->
            p.remove(Keys.ENC_TOKEN)
            p.remove(Keys.ENC_CERT_FP)
            p.remove(Keys.BOUND_MAC_ID)
            p.remove(Keys.BOUND_MAC_NAME)
            p.remove(Keys.LAST_HOST)
            p.remove(Keys.LAST_PORT)
        }
    }

    suspend fun updatePrefs(transform: (UserPrefs) -> UserPrefs): UserPrefs {
        val updated = transform(userPrefsFlow.first())
        context.remoteDataStore.edit { p ->
            p[Keys.POINTER_SPEED] = updated.pointerSpeed.coerceIn(0.6, 8.0)
            p[Keys.SCROLL_SPEED] = updated.scrollSpeed.coerceIn(0.5, 4.0)
            p[Keys.POINTER_ACCEL] = updated.pointerAccel
            p[Keys.NATURAL_SCROLL] = updated.naturalScroll
            p[Keys.HAPTIC_ENABLED] = updated.hapticEnabled
            p[Keys.LEFT_HANDED] = updated.leftHanded
            p[Keys.VOICE_MODE] = updated.voiceMode
            p[Keys.MAC_VOICE_PRESET] = updated.macVoicePreset.wireValue
            p[Keys.INPUT_PRIMARY_MODE] = updated.inputPrimaryMode
            p[Keys.LIVE_SYNC_TYPING] = updated.liveSyncTyping
            p[Keys.VIBE_SUBMIT_WITH_ENTER] = updated.vibeSubmitWithEnter
            p[Keys.SHOW_VIBE_PHRASES] = updated.showVibePhrases
            p[Keys.VIBE_PHRASES_JSON] = updated.vibePhrases.joinToString("\u001F")
            p[Keys.LAST_TAB] = updated.lastTab.wireValue
            p[Keys.POINTER_SUB_MODE] = updated.pointerSubMode.wireValue
            p[Keys.BACKGROUND_KEEP_ALIVE] = updated.backgroundKeepAlive
            p[Keys.AI_NOTIFY_ENABLED] = updated.aiNotifyEnabled
            p[Keys.AI_NOTIFY_VIBRATE] = updated.aiNotifyVibrate
            p[Keys.INTRO_ANIM_ENABLED] = updated.introAnimEnabled
        }
        return updated
    }

    suspend fun mergeRemotePrefs(dto: ClientPrefsDto?) {
        if (dto == null) return
        updatePrefs { cur ->
            cur.copy(
                pointerSpeed = dto.pointerSpeed ?: cur.pointerSpeed,
                scrollSpeed = dto.scrollSpeed ?: cur.scrollSpeed,
                pointerAccel = dto.pointerAccel ?: cur.pointerAccel,
                naturalScroll = dto.naturalScroll ?: cur.naturalScroll,
                hapticEnabled = dto.hapticEnabled ?: cur.hapticEnabled,
                leftHanded = dto.leftHanded ?: cur.leftHanded,
                voiceMode = dto.voiceMode ?: cur.voiceMode,
                macVoicePreset = dto.macVoicePreset?.let { MacVoicePreset.fromWire(it) } ?: cur.macVoicePreset,
                inputPrimaryMode = dto.inputPrimaryMode ?: cur.inputPrimaryMode,
                liveSyncTyping = dto.liveSyncTyping ?: cur.liveSyncTyping,
                vibeSubmitWithEnter = dto.vibeSubmitWithEnter ?: cur.vibeSubmitWithEnter,
                showVibePhrases = dto.showVibePhrases ?: cur.showVibePhrases,
                vibePhrases = dto.vibePhrases?.takeIf { it.isNotEmpty() } ?: cur.vibePhrases
            )
        }
    }

    private fun defaultDeviceName(): String {
        val brand = Build.BRAND?.replaceFirstChar { it.uppercase() }.orEmpty()
        val model = Build.MODEL.orEmpty()
        return if (model.startsWith(brand, ignoreCase = true)) model else "$brand $model".trim()
            .ifBlank { "Android 手机" }
    }
}

private class KeystoreCrypto(private val alias: String) {
    private val keyStore: KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun getOrCreateKey(): SecretKey {
        (keyStore.getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        val spec = KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    fun encrypt(plainText: String): String {
        return try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
            val iv = cipher.iv
            val cipherBytes = cipher.doFinal(plainText.toByteArray(Charsets.UTF_8))
            val combined = ByteArray(1 + iv.size + cipherBytes.size)
            combined[0] = iv.size.toByte()
            System.arraycopy(iv, 0, combined, 1, iv.size)
            System.arraycopy(cipherBytes, 0, combined, 1 + iv.size, cipherBytes.size)
            "enc:" + Base64.encodeToString(combined, Base64.NO_WRAP)
        } catch (_: Throwable) {
            plainText
        }
    }

    fun decrypt(stored: String): String? {
        if (!stored.startsWith("enc:")) return stored
        return try {
            val combined = Base64.decode(stored.removePrefix("enc:"), Base64.NO_WRAP)
            val ivLen = combined[0].toInt() and 0xFF
            val iv = combined.copyOfRange(1, 1 + ivLen)
            val cipherBytes = combined.copyOfRange(1 + ivLen, combined.size)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(128, iv))
            String(cipher.doFinal(cipherBytes), Charsets.UTF_8)
        } catch (_: Throwable) {
            null
        }
    }
}
