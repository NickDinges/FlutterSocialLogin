package com.example.social_login

import android.app.Activity
import android.net.Uri
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Android side of social_login.
 *
 * Opens the authorization URL in a Custom Tab (or the default browser) -
 * never in a WebView, as required by RFC 8252 and by Google/Apple/Microsoft.
 */
class SocialLoginPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
    private var channel: MethodChannel? = null
    private var activity: Activity? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "social_login/auth").also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "authenticate" -> authenticate(call, result)
            // Sign in with Apple has no native API on Android; the Dart side
            // falls back to the web flow.
            "isAppleSignInAvailable" -> result.success(false)
            "signInWithApple" -> result.error("UNSUPPORTED", "Not available on Android", null)
            else -> result.notImplemented()
        }
    }

    private fun authenticate(call: MethodCall, result: MethodChannel.Result) {
        val url = call.argument<String>("url")
        val scheme = call.argument<String>("callbackScheme")
        val host = call.argument<String>("callbackHost") ?: ""
        val path = call.argument<String>("callbackPath") ?: ""
        val currentActivity = activity

        val authUri = url?.let { Uri.parse(it) }
        if (authUri == null || authUri.scheme != "https" || scheme.isNullOrEmpty()) {
            result.error("INVALID_ARGUMENT", "An https URL and a callback scheme are required", null)
            return
        }
        if (currentActivity == null) {
            result.error("NO_ACTIVITY", "No foreground activity", null)
            return
        }
        val expected = PendingAuthorization.Expected(scheme.lowercase(), host.lowercase(), path)
        if (!PendingAuthorization.start(expected, result)) {
            result.error("IN_PROGRESS", "Another sign-in is in progress", null)
            return
        }
        currentActivity.startActivity(
            AuthorizationManagementActivity.createStartIntent(currentActivity, authUri),
        )
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }
}
