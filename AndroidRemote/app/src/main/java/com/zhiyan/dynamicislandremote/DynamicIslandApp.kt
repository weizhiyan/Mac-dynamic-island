package com.zhiyan.dynamicislandremote

import android.app.Application
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import com.zhiyan.dynamicislandremote.network.RemoteSessionHub

class DynamicIslandApp : Application() {
    override fun onCreate() {
        super.onCreate()
        val hub = RemoteSessionHub.get(this)
        // Kick off mDNS + fast-path last-IP WSS handshake immediately at process launch,
        // in parallel with UI inflation & intro animation so it's already connected on first frame.
        hub.startDiscoveryAndAutoConnect()

        ProcessLifecycleOwner.get().lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onStart(owner: LifecycleOwner) {
                hub.setForeground(true)
            }

            override fun onStop(owner: LifecycleOwner) {
                hub.setForeground(false)
            }
        })
    }
}
