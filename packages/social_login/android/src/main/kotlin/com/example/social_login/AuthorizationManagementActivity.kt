package com.example.social_login

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.browser.customtabs.CustomTabsIntent

/**
 * Invisible, non-exported activity that owns the browser session
 * (same pattern as AppAuth-Android).
 *
 * 1. onCreate/onResume #1: launches the Custom Tab.
 * 2. The browser redirects to [RedirectReceiverActivity], which brings this
 *    activity back to the front with the redirect URI (CLEAR_TOP).
 * 3. onResume #2: delivers the URI, or a cancellation if the user returned
 *    without completing the flow.
 */
class AuthorizationManagementActivity : Activity() {
    private var authStarted = false
    private var authUri: Uri? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) {
            authUri = readUri(intent, EXTRA_AUTH_URI)
        } else {
            authStarted = savedInstanceState.getBoolean(KEY_AUTH_STARTED, false)
            authUri = readUri(savedInstanceState, KEY_AUTH_URI)
        }
    }

    override fun onResume() {
        super.onResume()
        if (!authStarted) {
            val uri = authUri
            if (uri == null || !PendingAuthorization.isPending()) {
                PendingAuthorization.fail("INVALID_ARGUMENT", "Missing authorization request")
                finish()
                return
            }
            try {
                CustomTabsIntent.Builder()
                    .setShowTitle(true)
                    .setShareState(CustomTabsIntent.SHARE_STATE_OFF)
                    .build()
                    .launchUrl(this, uri)
                authStarted = true
            } catch (e: ActivityNotFoundException) {
                PendingAuthorization.fail("NO_BROWSER", "No browser installed")
                finish()
            }
            return
        }

        val response = intent.data
        if (response != null && PendingAuthorization.matches(response)) {
            PendingAuthorization.complete(response)
        } else {
            PendingAuthorization.cancel()
        }
        finish()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean(KEY_AUTH_STARTED, authStarted)
        outState.putParcelable(KEY_AUTH_URI, authUri)
    }

    @Suppress("DEPRECATION")
    private fun readUri(intent: Intent, key: String): Uri? =
        if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(key, Uri::class.java)
        else intent.getParcelableExtra(key)

    @Suppress("DEPRECATION")
    private fun readUri(bundle: Bundle, key: String): Uri? =
        if (Build.VERSION.SDK_INT >= 33) bundle.getParcelable(key, Uri::class.java)
        else bundle.getParcelable(key)

    companion object {
        private const val EXTRA_AUTH_URI = "social_login.auth_uri"
        private const val KEY_AUTH_STARTED = "social_login.auth_started"
        private const val KEY_AUTH_URI = "social_login.auth_uri"

        fun createStartIntent(context: Context, authUri: Uri): Intent =
            Intent(context, AuthorizationManagementActivity::class.java)
                .putExtra(EXTRA_AUTH_URI, authUri)

        fun createResponseIntent(context: Context, response: Uri): Intent =
            Intent(context, AuthorizationManagementActivity::class.java)
                .setData(response)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
    }
}
