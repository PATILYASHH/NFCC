package com.nfccontrol.nfcc_mobile

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * PLANR (or another app the user allows) asks ORBTR to run one action on the
 * computer paired with this phone, like a routine step "On your computer: lock
 * the screen". Invisible, like [NfcReceiverActivity]: it hands the request to
 * Flutter, which sends it over the ORBTR link, and finishes at once.
 *
 * Guarded by [PERMISSION], ORBTR's own runtime permission, so only apps the
 * user allowed can start it. Only the actions in [ALLOWED] are accepted.
 *
 * Contract (keep in step with PLANR's Orbtr.kt):
 * - action [ACTION], package com.nfccontrol.nfcc_mobile
 * - extras [EXTRA_ACTION] (String, one of [ALLOWED]), [EXTRA_PARAMS] (String,
 *   a JSON object, e.g. {"url":"https://…"}), [EXTRA_LABEL] (String?, for the log)
 */
class DeviceActionActivity : Activity() {
    companion object {
        const val ACTION = "com.nfccontrol.action.RUN_ON_DEVICE"
        const val PERMISSION = "com.nfccontrol.permission.RUN_ON_DEVICE"
        const val EXTRA_ACTION = "action"
        const val EXTRA_PARAMS = "params"
        const val EXTRA_LABEL = "label"
        const val CHANNEL = "com.nfccontrol/device_requests"
        private const val PREFS = "orbtr_pending_device_action"
        private const val MAX_AGE_MS = 60_000L
        private const val TAG = "ORBTR_DeviceAction"

        /** What another app may ask for, and the one parameter each may carry. */
        val ALLOWED: Map<String, String?> = mapOf(
            "openUrl" to "url",
            "launchApp" to "name",
            "mediaPlayPause" to null,
            "mediaNext" to null,
            "toggleMute" to null,
            "lockPc" to null,
            "sleepPc" to null,
            "screenshot" to null,
        )

        /** Set by MainActivity while Flutter runs: tells it a request is waiting. */
        var onRequest: (() -> Unit)? = null

        /** Checks a request; null if it isn't one ORBTR runs. Returns (action, params JSON, label). */
        fun check(action: String?, params: String?, label: String?): Triple<String, String, String?>? {
            if (action == null || action !in ALLOWED) return null
            val raw = params?.takeIf { it.length <= 4096 } ?: "{}"
            val json = runCatching { JSONObject(raw) }.getOrNull() ?: return null
            val clean = JSONObject()
            ALLOWED[action]?.let { key ->
                val value = json.optString(key).trim()
                if (value.isEmpty() || value.length > 500) return null
                if (action == "openUrl" && !(value.startsWith("https://") || value.startsWith("http://"))) return null
                clean.put(key, value)
            }
            return Triple(action, clean.toString(), label?.take(60))
        }

        fun stage(context: Context, request: Triple<String, String, String?>) {
            context.getSharedPreferences(PREFS, MODE_PRIVATE).edit()
                .putString("action", request.first)
                .putString("params", request.second)
                .putString("label", request.third)
                .putLong("at", System.currentTimeMillis())
                .apply()
        }

        /** The staged request, once; null if none or older than a minute. */
        fun take(context: Context): Map<String, Any?>? {
            val prefs = context.getSharedPreferences(PREFS, MODE_PRIVATE)
            val action = prefs.getString("action", null) ?: return null
            val at = prefs.getLong("at", 0)
            val out = mapOf(
                "action" to action,
                "params" to prefs.getString("params", "{}"),
                "label" to prefs.getString("label", null),
            )
            prefs.edit().clear().apply()
            return if (System.currentTimeMillis() - at > MAX_AGE_MS) null else out
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val request = intent?.takeIf { it.action == ACTION }?.let {
            check(it.getStringExtra(EXTRA_ACTION), it.getStringExtra(EXTRA_PARAMS), it.getStringExtra(EXTRA_LABEL))
        }
        if (request == null) {
            Log.w(TAG, "Ignored a request ORBTR doesn't run")
        } else {
            stage(this, request)
            val live = onRequest
            if (live != null) {
                live()
            } else {
                // Flutter isn't running: start it, and it goes back once the request is sent.
                runCatching {
                    startActivity(
                        Intent(this, MainActivity::class.java).addFlags(
                            Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NO_USER_ACTION
                        ).putExtra("nfcc_cold_start_dispatch", true)
                    )
                }.onFailure { Log.e(TAG, "Couldn't start ORBTR: ${it.message}") }
            }
        }
        finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }
}

/** Flutter's side: `take` → the waiting request (or null). Flutter is told of new ones with `check`. */
class DeviceRequestsBridge(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "take" -> result.success(DeviceActionActivity.take(context))
            else -> result.notImplemented()
        }
    }
}
