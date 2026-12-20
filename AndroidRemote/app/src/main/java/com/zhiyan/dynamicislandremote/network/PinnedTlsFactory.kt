package com.zhiyan.dynamicislandremote.network

import android.annotation.SuppressLint
import java.net.InetAddress
import java.net.Socket
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.concurrent.atomic.AtomicReference
import javax.net.SocketFactory
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory
import javax.net.ssl.X509TrustManager

/**
 * TOFU (Trust On First Use) + Certificate Pinning TLS factory.
 * - First pairing (expectedSha256 == null): accepts self-signed LAN leaf certificate and records its SHA-256 hex fingerprint.
 * - Subsequent reconnects (expectedSha256 != null): strictly requires leaf certificate SHA-256 == expectedSha256.
 * - No system CA certificate installation required!
 */
class PinnedTlsBundle(
    val sslSocketFactory: SSLSocketFactory,
    val trustManager: X509TrustManager,
    val hostnameVerifier: HostnameVerifier,
    val tcpNoDelaySocketFactory: SocketFactory,
    private val capturedFingerprintRef: AtomicReference<String?>
) {
    val capturedSha256: String? get() = capturedFingerprintRef.get()
}

object PinnedTlsFactory {
    fun create(expectedSha256: String?): PinnedTlsBundle {
        val normalizedExpected = expectedSha256?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }
        val capturedRef = AtomicReference<String?>(null)

        @SuppressLint("CustomX509TrustManager")
        val trustManager = object : X509TrustManager {
            override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) = Unit

            override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
                val leaf = chain?.firstOrNull()
                    ?: throw CertificateException("Mac 服务端未提供 TLS 证书")
                val actual = sha256Hex(leaf)
                capturedRef.set(actual)
                if (normalizedExpected != null && actual != normalizedExpected) {
                    throw CertificateException(
                        "Mac 证书指纹不匹配（可能已重置证书或存在局域网中间人），请重新扫码配对。"
                    )
                }
            }

            override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
        }

        val sslContext = SSLContext.getInstance("TLS")
        sslContext.init(null, arrayOf(trustManager), SecureRandom())

        // Wrap SSLSocketFactory to enforce TCP_NODELAY on TLS sockets as well
        val baseSslFactory = sslContext.socketFactory
        val lowLatencySslFactory = object : SSLSocketFactory() {
            override fun getDefaultCipherSuites(): Array<String> = baseSslFactory.defaultCipherSuites
            override fun getSupportedCipherSuites(): Array<String> = baseSslFactory.supportedCipherSuites

            private fun configure(socket: Socket): Socket {
                runCatching { socket.tcpNoDelay = true }
                return socket
            }

            override fun createSocket(s: Socket?, host: String?, port: Int, autoClose: Boolean): Socket =
                configure(baseSslFactory.createSocket(s, host, port, autoClose))

            override fun createSocket(host: String?, port: Int): Socket =
                configure(baseSslFactory.createSocket(host, port))

            override fun createSocket(host: String?, port: Int, localHost: InetAddress?, localPort: Int): Socket =
                configure(baseSslFactory.createSocket(host, port, localHost, localPort))

            override fun createSocket(host: InetAddress?, port: Int): Socket =
                configure(baseSslFactory.createSocket(host, port))

            override fun createSocket(address: InetAddress?, port: Int, localAddress: InetAddress?, localPort: Int): Socket =
                configure(baseSslFactory.createSocket(address, port, localAddress, localPort))
        }

        val tcpNoDelayFactory = object : SocketFactory() {
            private fun configure(socket: Socket): Socket {
                runCatching { socket.tcpNoDelay = true }
                return socket
            }

            override fun createSocket(): Socket = configure(Socket())
            override fun createSocket(host: String?, port: Int): Socket = configure(Socket(host, port))
            override fun createSocket(host: String?, port: Int, localHost: InetAddress?, localPort: Int): Socket =
                configure(Socket(host, port, localHost, localPort))

            override fun createSocket(host: InetAddress?, port: Int): Socket = configure(Socket(host, port))
            override fun createSocket(address: InetAddress?, port: Int, localAddress: InetAddress?, localPort: Int): Socket =
                configure(Socket(address, port, localAddress, localPort))
        }

        // Verify peer leaf certificate matches pinned/captured SHA-256 regardless of LAN IP change
        val hostnameVerifier = HostnameVerifier { _, session ->
            val leaf = session.peerCertificates.firstOrNull() as? X509Certificate ?: return@HostnameVerifier false
            val actual = sha256Hex(leaf)
            capturedRef.set(actual)
            normalizedExpected == null || actual == normalizedExpected
        }

        return PinnedTlsBundle(
            sslSocketFactory = lowLatencySslFactory,
            trustManager = trustManager,
            hostnameVerifier = hostnameVerifier,
            tcpNoDelaySocketFactory = tcpNoDelayFactory,
            capturedFingerprintRef = capturedRef
        )
    }

    fun sha256Hex(cert: X509Certificate): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(cert.encoded)
        val sb = StringBuilder(digest.size * 2)
        for (b in digest) {
            sb.append(String.format("%02x", b.toInt() and 0xFF))
        }
        return sb.toString()
    }
}
