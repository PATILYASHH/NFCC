package com.nfccontrol.nfcc_mobile

import android.annotation.SuppressLint
import android.app.Activity
import android.app.PendingIntent
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.TileService
import android.util.Log
import android.widget.Toast
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The phone's side of the shared clipboard (Dart: lib/services/clipboard_share_service.dart).
 *
 * Android lets an app read the clipboard only while it has focus, so the phone sends on a tap:
 * the "Send clipboard" quick settings tile, the button on ORBTR's "connected" notification, the
 * button in Devices, or Share → ORBTR from any app. [ClipboardSendActivity] takes focus for a
 * moment, reads the clip and hands it to Dart. Clips from computers are written here at any time.
 *
 * Channel [CHANNEL]: Kotlin → Dart `send({text})` → Int (devices reached, -1 when off);
 * Dart → Kotlin `write({text})`, `pending()`.
 */
object ClipboardShare {
    const val CHANNEL = "com.nfccontrol/clipboard_share"
    private const val TAG = "ORBTR_Clip"

    @Volatile
    var channel: MethodChannel? = null

    /** Text waiting for Dart to start (a tap right after a cold start). */
    @Volatile
    private var pending: String? = null
    private val main = Handler(Looper.getMainLooper())

    fun send(context: Context, text: String) {
        val app = context.applicationContext
        OrbtrEngine.run(OrbtrEngine.get(app)) // sets [channel] when it's made
        val ch = channel
        if (ch == null) {
            pending = text
            return
        }
        main.post {
            ch.invokeMethod("send", mapOf("text" to text), object : MethodChannel.Result {
                override fun success(result: Any?) = toast(app, result as? Int ?: 0)
                override fun error(code: String, message: String?, details: Any?) = toast(app, 0)
                override fun notImplemented() {
                    pending = text // Dart isn't listening yet
                }
            })
        }
    }

    private fun toast(c: Context, sent: Int) {
        val text = when {
            sent < 0 -> "Shared clipboard is off. Turn it on in ORBTR → Devices."
            sent == 0 -> "No paired device is online"
            sent == 1 -> "Clipboard sent to 1 device"
            else -> "Clipboard sent to $sent devices"
        }
        Toast.makeText(c, text, Toast.LENGTH_SHORT).show()
    }

    fun write(c: Context, text: String) {
        val cm = c.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        cm.setPrimaryClip(ClipData.newPlainText("ORBTR", text))
    }

    class Bridge(private val app: Context) : MethodChannel.MethodCallHandler {
        override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
            when (call.method) {
                "write" -> {
                    try {
                        write(app, call.argument<String>("text") ?: "")
                        result.success(true)
                    } catch (e: Exception) {
                        Log.w(TAG, "write: ${e.message}")
                        result.success(false)
                    }
                }
                "pending" -> {
                    result.success(pending)
                    pending = null
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Opens [ClipboardSendActivity], for the tile and the notification button. */
    fun openIntent(c: Context): PendingIntent = PendingIntent.getActivity(
        c, 1817,
        Intent(c, ClipboardSendActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        PendingIntent.FLAG_IMMUTABLE,
    )
}

/** Takes focus for a moment so Android allows reading the clipboard, then sends it. */
class ClipboardSendActivity : Activity() {
    private var done = false
    private val handler = Handler(Looper.getMainLooper())
    private val giveUp = Runnable { finish() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent?.action == Intent.ACTION_SEND) {
            val shared = intent.getStringExtra(Intent.EXTRA_TEXT)
            if (!shared.isNullOrEmpty()) ClipboardShare.send(this, shared)
            done = true
            finish()
            return
        }
        handler.postDelayed(giveUp, 3000)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || done) return
        done = true
        handler.removeCallbacks(giveUp)
        val text = try {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(this)?.toString()
        } catch (e: Exception) {
            null
        }
        if (text.isNullOrEmpty()) {
            Toast.makeText(this, "Nothing copied yet", Toast.LENGTH_SHORT).show()
        } else {
            ClipboardShare.send(this, text)
        }
        finish()
    }

    override fun onDestroy() {
        handler.removeCallbacks(giveUp)
        super.onDestroy()
    }
}

/** Quick settings tile: "Send clipboard" to paired devices. */
class ClipboardTileService : TileService() {
    @SuppressLint("StartActivityAndCollapseDeprecated")
    override fun onClick() {
        super.onClick()
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(ClipboardShare.openIntent(this))
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(Intent(this, ClipboardSendActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }
}
