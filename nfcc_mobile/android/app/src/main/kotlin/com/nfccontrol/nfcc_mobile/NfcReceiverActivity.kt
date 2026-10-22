package com.nfccontrol.nfcc_mobile

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.nfc.NdefMessage
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log

/**
 * Invisible activity that handles NFC NDEF_DISCOVERED intents.
 * Processes the tag silently and finishes immediately - no UI shown.
 * (Tags that paste the phone clipboard on the PC wait for window focus
 * first — see ClipboardBridge.kt.)
 * Sends data to MainActivity's Flutter engine via a static callback.
 */
class NfcReceiverActivity : Activity() {

    private val TAG = "NFCC_Receiver"

    companion object {
        // Callback to send tag data to Flutter (set by MainActivity)
        var onTagReceived: ((uid: String, ndefText: String?) -> Unit)? = null

        // Upper bound on waiting for window focus before a clipboard tap is
        // dispatched anyway (without the clip). Focus normally lands <200ms.
        private const val FOCUS_TIMEOUT_MS = 800L
    }

    // Tap held back until we get window focus — the only state in which
    // Android 10+ lets us read the clipboard. See ClipboardBridge.kt.
    private var pendingDispatch: Pair<String, String?>? = null
    private val focusHandler = Handler(Looper.getMainLooper())
    private val focusTimeout = Runnable {
        Log.w(TAG, "No window focus in ${FOCUS_TIMEOUT_MS}ms — dispatching without clipboard")
        completePendingDispatch()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Log.d(TAG, "NFC receiver started")
        if (!handleIntent()) finishQuietly()
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        // A second tap while the first is still waiting on focus: send the
        // first one on now rather than dropping it.
        pendingDispatch?.let { (uid, ndefText) ->
            focusHandler.removeCallbacks(focusTimeout)
            pendingDispatch = null
            dispatchToFlutter(uid, ndefText)
        }
        if (!handleIntent()) finishQuietly()
        else if (hasWindowFocus()) onWindowFocusChanged(true)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && pendingDispatch != null) {
            ClipboardBridge.captureForTap(this)
            completePendingDispatch()
        }
    }

    override fun onDestroy() {
        // Never swallow a tap — if we're torn down before focus arrives,
        // dispatch it without the clipboard.
        focusHandler.removeCallbacks(focusTimeout)
        pendingDispatch?.let { (uid, ndefText) ->
            pendingDispatch = null
            dispatchToFlutter(uid, ndefText)
        }
        super.onDestroy()
    }

    private fun completePendingDispatch() {
        focusHandler.removeCallbacks(focusTimeout)
        val (uid, ndefText) = pendingDispatch ?: return
        pendingDispatch = null
        dispatchToFlutter(uid, ndefText)
        finishQuietly()
    }

    private fun finishQuietly() {
        finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }

    /** Returns true when dispatch is deferred until window focus (clipboard tap). */
    private fun handleIntent(): Boolean {
        val intent = intent ?: return false
        val action = intent.action ?: return false

        if (action != NfcAdapter.ACTION_NDEF_DISCOVERED &&
            action != NfcAdapter.ACTION_TECH_DISCOVERED &&
            action != NfcAdapter.ACTION_TAG_DISCOVERED) return false

        Log.d(TAG, "Processing NFC intent: $action")

        // Extract UID
        val tag: Tag? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(NfcAdapter.EXTRA_TAG, Tag::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(NfcAdapter.EXTRA_TAG)
        }
        val uid = tag?.id?.joinToString(":") { "%02X".format(it) } ?: "UNKNOWN"

        // Extract NDEF text
        var ndefText: String? = null
        val rawMessages = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayExtra(NfcAdapter.EXTRA_NDEF_MESSAGES, NdefMessage::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayExtra(NfcAdapter.EXTRA_NDEF_MESSAGES)
        }

        if (rawMessages != null && rawMessages.isNotEmpty()) {
            val msg = rawMessages[0] as NdefMessage
            for (record in msg.records) {
                if (record.tnf == android.nfc.NdefRecord.TNF_MIME_MEDIA) {
                    val mimeType = String(record.type, Charsets.UTF_8)
                    if (mimeType == "application/com.nfccontrol.nfcc") {
                        ndefText = String(record.payload, Charsets.UTF_8)
                        break
                    }
                }
                if (record.tnf == android.nfc.NdefRecord.TNF_WELL_KNOWN) {
                    val payload = record.payload
                    if (payload.isNotEmpty()) {
                        val langLen = (payload[0].toInt() and 0x3F)
                        if (payload.size > langLen + 1) {
                            ndefText = String(payload, langLen + 1, payload.size - langLen - 1, Charsets.UTF_8)
                        }
                    }
                }
            }
        }

        Log.d(TAG, "Tag: uid=$uid ndef=$ndefText")

        // Pin the accessibility snapshot RIGHT NOW so a Smart Switch
        // automation paired to this tag will see the page that was on
        // screen at tap time — not whatever wins focus while NFCC starts.
        // The accessibility service runs whether NFCC is alive or not.
        snapshotForegroundForSmartSwitch(uid)

        // Handle UPI payment tags: payload format "UPI:<package>:<uri>"
        if (ndefText != null && ndefText!!.startsWith("UPI:")) {
            val parts = ndefText!!.substring(4).split(":", limit = 2)
            if (parts.size == 2) {
                val packageName = parts[0]
                val upiUri = parts[1]
                Log.d(TAG, "UPI tag! package=$packageName uri=$upiUri")
                try {
                    val upiIntent = Intent(Intent.ACTION_VIEW, Uri.parse(upiUri))
                    upiIntent.setPackage(packageName)
                    upiIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(upiIntent)
                } catch (e: Exception) {
                    Log.w(TAG, "App $packageName not found, trying generic")
                    try {
                        val fallback = Intent(Intent.ACTION_VIEW, Uri.parse(upiUri))
                        fallback.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(fallback)
                    } catch (e2: Exception) {
                        Log.e(TAG, "No UPI app: ${e2.message}")
                    }
                }
                vibrateOnce()
                return false
            }
        }

        // Tags whose automation pastes the phone clipboard on the PC: hold
        // the dispatch until onWindowFocusChanged so the clip is readable.
        if (ClipboardBridge.needsClipboard(this, uid, ndefText)) {
            pendingDispatch = uid to ndefText
            focusHandler.postDelayed(focusTimeout, FOCUS_TIMEOUT_MS)
            return true
        }

        dispatchToFlutter(uid, ndefText)
        return false
    }

    private fun dispatchToFlutter(uid: String, ndefText: String?) {
        // Send to Flutter via static callback for automation execution
        val callback = onTagReceived
        if (callback != null) {
            callback(uid, ndefText)
            Log.d(TAG, "Sent to Flutter")
            vibrateOnce()
        } else {
            // App not running — save to SharedPreferences AND launch
            // MainActivity to process. MainActivity will retreat to back
            // once Flutter signals dispatch complete (auto_back flag).
            Log.w(TAG, "No Flutter callback — staging tag for cold-start dispatch")
            val prefs = getSharedPreferences("nfcc_pending_tag", MODE_PRIVATE)
            prefs.edit()
                .putString("uid", uid)
                .putString("ndefText", ndefText)
                .putLong("timestamp", System.currentTimeMillis())
                .putBoolean("auto_back", true)
                .apply()
            vibrateOnce()
            launchMainActivityHeadless()
        }
    }

    /**
     * Capture the live accessibility snapshot to SharedPrefs so the Flutter
     * automation engine — once it eventually runs — can use the page that
     * was foreground at NFC-tap time, not the one that wins focus when
     * MainActivity launches.
     */
    private fun snapshotForegroundForSmartSwitch(uid: String) {
        val snap = SmartSwitchAccessibilityService.latest
        if (snap.foregroundPackage == null) return
        getSharedPreferences("nfcc_smart_switch_snapshot", MODE_PRIVATE)
            .edit()
            .putString("tagUid", uid)
            .putString("foregroundPackage", snap.foregroundPackage)
            .putString("browserUrl", snap.browserUrl)
            .putString("whatsappChatTitle", snap.whatsappChatTitle)
            .putString("whatsappDraft", snap.whatsappDraft)
            .putLong("capturedAtMs", snap.capturedAtMs)
            .putLong("savedAtMs", System.currentTimeMillis())
            .apply()
    }

    /**
     * Cold-start dispatch path: bring up MainActivity so its Flutter engine
     * can run the automation. We can't avoid the brief launch; we mitigate
     * it by setting the `auto_back` flag — MainActivity calls
     * moveTaskToBack(true) after Flutter reports the dispatch is done.
     */
    private fun launchMainActivityHeadless() {
        try {
            val launch = Intent(this, MainActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_NO_USER_ACTION
                )
                putExtra("nfcc_cold_start_dispatch", true)
            }
            startActivity(launch)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to launch MainActivity for cold-start dispatch: ${e.message}")
        }
    }

    @Suppress("DEPRECATION")
    private fun vibrateOnce() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val mgr = getSystemService(VIBRATOR_MANAGER_SERVICE) as VibratorManager
                mgr.defaultVibrator.vibrate(VibrationEffect.createOneShot(200, VibrationEffect.DEFAULT_AMPLITUDE))
            } else {
                val v = getSystemService(VIBRATOR_SERVICE) as Vibrator
                v.vibrate(VibrationEffect.createOneShot(200, VibrationEffect.DEFAULT_AMPLITUDE))
            }
        } catch (_: Exception) {}
    }
}
