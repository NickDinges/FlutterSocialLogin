package com.example.social_login

import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel

/**
 * Holds the single in-flight authorization. Only one flow may run at a time
 * so that a redirect can never be attributed to the wrong request.
 */
internal object PendingAuthorization {
    data class Expected(val scheme: String, val host: String, val path: String)

    private val mainHandler = Handler(Looper.getMainLooper())
    private var expected: Expected? = null
    private var result: MethodChannel.Result? = null

    @Synchronized
    fun start(expected: Expected, result: MethodChannel.Result): Boolean {
        if (this.result != null) return false
        this.expected = expected
        this.result = result
        return true
    }

    @Synchronized
    fun isPending(): Boolean = result != null

    /**
     * Pre-filter for redirects. Any app can fire an intent at the exported
     * redirect activity, so the URI is only accepted when it matches the
     * expected callback. The Dart side additionally verifies `state`, and
     * PKCE makes a stolen or injected code useless.
     */
    @Synchronized
    fun matches(uri: Uri): Boolean {
        val e = expected ?: return false
        val scheme = uri.scheme?.lowercase() ?: return false
        val host = uri.host?.lowercase() ?: ""
        val path = uri.path ?: ""
        val normalizedPath = path.ifEmpty { "/" }
        val expectedPath = e.path.ifEmpty { "/" }
        return scheme == e.scheme && host == e.host && normalizedPath == expectedPath &&
            uri.userInfo == null
    }

    fun complete(uri: Uri) = finish { it.success(uri.toString()) }

    fun cancel() = finish { it.error("CANCELLED", "User cancelled", null) }

    fun fail(code: String, message: String) = finish { it.error(code, message, null) }

    private fun finish(block: (MethodChannel.Result) -> Unit) {
        val pending: MethodChannel.Result
        synchronized(this) {
            pending = result ?: return
            result = null
            expected = null
        }
        mainHandler.post { block(pending) }
    }
}
