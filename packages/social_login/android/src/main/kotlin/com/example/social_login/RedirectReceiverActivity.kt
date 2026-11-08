package com.example.social_login

import android.app.Activity
import android.os.Bundle

/**
 * Exported activity that receives the OAuth redirect
 * (`<scheme>:/...` or a verified App Link).
 *
 * It is intentionally dumb: it forwards the URI only while a flow is
 * pending and the URI matches the expected callback, then finishes.
 * Everything else (state, issuer, code) is validated in Dart.
 */
class RedirectReceiverActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val data = intent?.data
        if (data != null && PendingAuthorization.isPending() && PendingAuthorization.matches(data)) {
            startActivity(AuthorizationManagementActivity.createResponseIntent(this, data))
        }
        finish()
    }
}
