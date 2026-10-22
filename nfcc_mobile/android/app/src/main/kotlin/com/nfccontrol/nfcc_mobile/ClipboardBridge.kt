package com.nfccontrol.nfcc_mobile

import android.content.ClipboardManager
import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Method-channel handler for `nfcc/clipboard` — backs the
 * `pastePhoneClipboard` PC action (phone clipboard → PC cursor).
 *
 *  setTriggers({tagUids, automationIds})  which taps need a clipboard grab
 *  consumeTapClip()  → String?  text captured at tap time (≤15s old)
 *  readLive()        → String?  only works while NFCC has window focus
 *
 * Android 10+ lets only the focused app (or the default IME) read the
 * clipboard. A background tap runs in NfcReceiverActivity, which normally
 * finishes before it ever gets focus — so for tags listed in the triggers,
 * it waits for focus, calls [captureForTap], and only then hands the tap to
 * Flutter. Every other tag keeps the instant path and never reads the
 * clipboard (no "NFCC pasted from your clipboard" toast on unrelated taps).
 */
class ClipboardBridge(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "nfcc/clipboard"
        private const val PREFS = "nfcc_clipboard_triggers"
        private const val MAX_AGE_MS = 15_000L

        // In-memory only: clips are often passwords / OTPs, so they never
        // touch SharedPreferences. NfcReceiverActivity and MainActivity share
        // the app process, so this survives the cold-start hop as well.
        @Volatile private var tapClip: String? = null
        @Volatile private var tapClipAtMs: Long = 0L

        /** Trigger list is persisted so a cold-start tap can decide before Flutter is up. */
        fun needsClipboard(context: Context, uid: String, ndefText: String?): Boolean {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            if (prefs.getStringSet("tagUids", null)?.contains(uid) == true) return true
            val autoId = ndefText?.takeIf { it.startsWith("NFCC:") }?.substring(5) ?: return false
            return prefs.getStringSet("automationIds", null)?.contains(autoId) == true
        }

        /** Call only once the calling activity has window focus. */
        fun captureForTap(context: Context) {
            tapClip = read(context)
            tapClipAtMs = System.currentTimeMillis()
        }

        private fun read(context: Context): String? = try {
            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            val clip = cm.primaryClip
            if (clip == null || clip.itemCount == 0) null
            else clip.getItemAt(0).coerceToText(context)?.toString()?.takeIf { it.isNotEmpty() }
        } catch (_: Exception) { null }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "setTriggers" -> {
                    val uids = call.argument<List<String>>("tagUids") ?: emptyList()
                    val ids = call.argument<List<Number>>("automationIds") ?: emptyList()
                    context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                        .putStringSet("tagUids", uids.toSet())
                        .putStringSet("automationIds", ids.map { it.toLong().toString() }.toSet())
                        .apply()
                    result.success(true)
                }
                "consumeTapClip" -> {
                    val text = tapClip
                    val ageMs = System.currentTimeMillis() - tapClipAtMs
                    tapClip = null
                    result.success(if (ageMs in 0..MAX_AGE_MS) text else null)
                }
                "readLive" -> result.success(read(context))
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("clipboard_error", e.message, null)
        }
    }
}
