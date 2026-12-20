package com.zhiyan.dynamicislandremote.network

import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.IBinder
import androidx.core.content.ContextCompat
import com.zhiyan.dynamicislandremote.data.ConnectionState
import com.zhiyan.dynamicislandremote.notification.AINotificationEngine
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Lightweight background ForegroundService (connectedDevice) that keeps WSS heartbeat alive
 * for instant AI notification push and auto-reconnects when Wi-Fi changes.
 */
class RemoteConnectionService : Service() {
    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private lateinit var hub: RemoteSessionHub
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    override fun onCreate() {
        super.onCreate()
        hub = RemoteSessionHub.get(this)
        startForegroundCompat("正在发现局域网内的 Mac…")
        registerWifiCallback()
        hub.startDiscoveryAndAutoConnect()

        serviceScope.launch {
            hub.connectionState.collect { state ->
                val text = when (state) {
                    is ConnectionState.Authenticated -> "已连接 ${state.hostName} · AI 通知守护中"
                    is ConnectionState.Connecting -> "正在连接 ${state.hostLabel}…"
                    is ConnectionState.Discovering -> "正在局域网寻找 Mac…"
                    is ConnectionState.Reconnecting -> "网络波动，正在自动重连…"
                    is ConnectionState.Error -> state.message
                    ConnectionState.Disconnected -> "未连接 Mac"
                }
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.notify(
                    AINotificationEngine.NOTIF_ID_SERVICE,
                    hub.notificationEngine.buildServiceNotification(text)
                )
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            hub.socketClient.disconnect(notify = false)
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        hub.startDiscoveryAndAutoConnect()
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        unregisterWifiCallback()
        hub.globalIslandOverlay.dismissImmediate()
        serviceScope.cancel()
        super.onDestroy()
    }

    private fun startForegroundCompat(statusText: String) {
        val notification = hub.notificationEngine.buildServiceNotification(statusText)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                AINotificationEngine.NOTIF_ID_SERVICE,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
            )
        } else {
            startForeground(AINotificationEngine.NOTIF_ID_SERVICE, notification)
        }
    }

    private var lastNetworkHandle: Long = -1L

    private fun registerWifiCallback() {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .build()
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                val handle = network.networkHandle
                val changed = lastNetworkHandle != -1L && lastNetworkHandle != handle
                lastNetworkHandle = handle
                // Avoid killing an in-flight cold-start handshake on the initial registration callback
                if (changed || (!hub.socketClient.isAuthenticated && !hub.socketClient.isConnecting)) {
                    hub.onWifiAvailable()
                }
            }
        }
        networkCallback = cb
        runCatching { cm.registerNetworkCallback(request, cb) }
    }

    private fun unregisterWifiCallback() {
        val cb = networkCallback ?: return
        networkCallback = null
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        runCatching { cm.unregisterNetworkCallback(cb) }
    }

    companion object {
        const val ACTION_STOP = "com.zhiyan.dynamicislandremote.STOP_SERVICE"

        fun start(context: Context) {
            val intent = Intent(context, RemoteConnectionService::class.java)
            runCatching {
                ContextCompat.startForegroundService(context, intent)
            }
        }

        fun stop(context: Context) {
            val intent = Intent(context, RemoteConnectionService::class.java).apply {
                action = ACTION_STOP
            }
            runCatching { context.startService(intent) }
        }
    }
}
