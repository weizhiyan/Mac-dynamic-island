package com.zhiyan.dynamicislandremote.network

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import com.zhiyan.dynamicislandremote.data.DiscoveredMac
import com.zhiyan.dynamicislandremote.data.RemoteProtocol
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.net.Inet4Address
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * Discovers Mac Dynamic Island instances via Bonjour/mDNS (_lingdongdao._tcp.).
 * Parses TXT records: v, host, fp (TLS leaf SHA-256), macId (persistent UUID).
 */
class MacDiscoveryManager(context: Context) {
    private val appContext = context.applicationContext
    private val nsdManager = appContext.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val wifiManager = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
    private val resolveExecutor = Executors.newSingleThreadExecutor()

    private val discoveredMap = ConcurrentHashMap<String, DiscoveredMac>()
    private val _discoveredMacs = MutableStateFlow<List<DiscoveredMac>>(emptyList())
    val discoveredMacs: StateFlow<List<DiscoveredMac>> = _discoveredMacs.asStateFlow()

    @Volatile
    private var isDiscovering = false
    private var multicastLock: WifiManager.MulticastLock? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null

    fun startDiscovery() {
        if (isDiscovering) return
        acquireMulticastLock()
        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String) {
                isDiscovering = true
            }

            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                if (!serviceInfo.serviceType.contains("_lingdongdao")) return
                resolveService(serviceInfo)
            }

            override fun onServiceLost(serviceInfo: NsdServiceInfo) {
                discoveredMap.remove(serviceInfo.serviceName)
                emitSnapshot()
            }

            override fun onDiscoveryStopped(serviceType: String) {
                isDiscovering = false
            }

            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                isDiscovering = false
                runCatching { nsdManager.stopServiceDiscovery(this) }
            }

            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {
                isDiscovering = false
            }
        }
        discoveryListener = listener
        runCatching {
            nsdManager.discoverServices(
                RemoteProtocol.BONJOUR_SERVICE_TYPE,
                NsdManager.PROTOCOL_DNS_SD,
                listener
            )
        }.onFailure {
            isDiscovering = false
        }
    }

    fun stopDiscovery() {
        val listener = discoveryListener
        discoveryListener = null
        isDiscovering = false
        if (listener != null) {
            runCatching { nsdManager.stopServiceDiscovery(listener) }
        }
        releaseMulticastLock()
    }

    fun restartDiscovery() {
        stopDiscovery()
        discoveredMap.clear()
        emitSnapshot()
        startDiscovery()
    }

    @Suppress("DEPRECATION")
    private fun resolveService(serviceInfo: NsdServiceInfo) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            runCatching {
                nsdManager.registerServiceInfoCallback(
                    serviceInfo,
                    resolveExecutor,
                    object : NsdManager.ServiceInfoCallback {
                        override fun onServiceInfoCallbackRegistrationFailed(errorCode: Int) = Unit

                        override fun onServiceUpdated(info: NsdServiceInfo) {
                            if (handleResolved(info)) {
                                runCatching { nsdManager.unregisterServiceInfoCallback(this) }
                            }
                        }

                        override fun onServiceLost() {
                            discoveredMap.remove(serviceInfo.serviceName)
                            emitSnapshot()
                        }

                        override fun onServiceInfoCallbackUnregistered() = Unit
                    }
                )
            }
        } else {
            runCatching {
                nsdManager.resolveService(serviceInfo, object : NsdManager.ResolveListener {
                    override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) = Unit
                    override fun onServiceResolved(info: NsdServiceInfo) {
                        handleResolved(info)
                    }
                })
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun handleResolved(info: NsdServiceInfo): Boolean {
        val ipv4 = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            info.hostAddresses.firstOrNull { it is Inet4Address }?.hostAddress
                ?: info.hostAddresses.firstOrNull()?.hostAddress
        } else {
            info.host?.hostAddress
        } ?: return false

        val port = info.port
        if (port <= 0) return false

        val attrs = info.attributes
        val hostName = attrs["host"]?.toString(Charsets.UTF_8)?.ifBlank { null } ?: info.serviceName
        val fp = attrs["fp"]?.toString(Charsets.UTF_8)?.trim()?.lowercase().orEmpty()
        val macId = attrs["macId"]?.toString(Charsets.UTF_8)?.trim().orEmpty()
        val ver = attrs["v"]?.toString(Charsets.UTF_8)?.toIntOrNull() ?: 1

        val mac = DiscoveredMac(
            serviceName = info.serviceName,
            hostName = hostName,
            ipAddress = ipv4,
            port = port,
            fingerprint = fp,
            macId = macId,
            protocolVersion = ver
        )
        discoveredMap[info.serviceName] = mac
        emitSnapshot()
        return true
    }

    private fun emitSnapshot() {
        _discoveredMacs.value = discoveredMap.values.sortedBy { it.hostName.lowercase() }
    }

    private fun acquireMulticastLock() {
        runCatching {
            if (multicastLock == null) {
                multicastLock = wifiManager?.createMulticastLock("DynamicIslandNsdLock")?.apply {
                    setReferenceCounted(false)
                }
            }
            if (multicastLock?.isHeld == false) {
                multicastLock?.acquire()
            }
        }
    }

    private fun releaseMulticastLock() {
        runCatching {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        }
    }
}
