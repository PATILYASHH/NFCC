package com.nfccontrol.nfcc_mobile

import android.app.ActivityOptions
import android.app.Notification
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.notification.StatusBarNotification
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Calls and notifications from this phone, shown on paired computers.
 *
 * Both are off until the person turns them on in ORBTR, and notifications only
 * come from the apps they pick. Answer and Decline press the call notification's
 * own buttons, so ORBTR needs no phone or call-log permission. Mute turns the
 * ringer down until the call notification goes.
 *
 * Dart side: lib/services/phone_alerts_service.dart. Channel [CHANNEL]:
 *  Kotlin → Dart: posted(map), removed({key})
 *  Dart → Kotlin: settings, setCalls, setNotifications, setApps, apps, active,
 *                 press({key,id}), mute({key}), hasAccess, openAccess
 */
object PhoneAlerts {
    const val CHANNEL = "com.nfccontrol/phone_alerts"
    private const val TAG = "PhoneAlerts"
    private const val PREFS = "orbtr_alerts"

    /** Set while ORBTR's Dart side runs; posts go nowhere otherwise. */
    @Volatile
    var channel: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())
    private var mutedFor: String? = null

    /** What the computers are showing now: key → app, for calls "call". */
    private val shown = java.util.concurrent.ConcurrentHashMap<String, String>()

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    fun callsOn(c: Context) = prefs(c).getBoolean("calls", false)
    fun notificationsOn(c: Context) = prefs(c).getBoolean("notifications", false)
    fun apps(c: Context): Set<String> = prefs(c).getStringSet("apps", emptySet()) ?: emptySet()

    // ── From the listener ────────────────────────────────────────────────

    fun posted(c: Context, sbn: StatusBarNotification) {
        val ch = channel ?: return
        val body = describe(c, sbn)
        if (body == null) {
            // A call that was answered or ended changes its notification: the computer drops it.
            if (sbn.notification.category == Notification.CATEGORY_CALL) gone(c, sbn.key)
            return
        }
        shown[sbn.key] = if (body["call"] == true) "call" else sbn.packageName
        main.post { ch.invokeMethod("posted", body) }
    }

    fun removed(c: Context, sbn: StatusBarNotification) {
        if (!shown.containsKey(sbn.key) && mutedFor != sbn.key) return
        gone(c, sbn.key)
    }

    private fun gone(c: Context, key: String) {
        if (mutedFor == key) unmute(c)
        shown.remove(key)
        val ch = channel ?: return
        main.post { ch.invokeMethod("removed", mapOf("key" to key)) }
    }

    private fun isCall(sbn: StatusBarNotification) =
        sbn.notification.category == Notification.CATEGORY_CALL

    /** A call that is ringing now, not one in progress or being screened. */
    private fun isRinging(n: Notification): Boolean {
        if (n.category != Notification.CATEGORY_CALL) return false
        if (Build.VERSION.SDK_INT >= 31 && n.extras.containsKey(Notification.EXTRA_CALL_TYPE)) {
            return n.extras.getInt(Notification.EXTRA_CALL_TYPE) == Notification.CallStyle.CALL_TYPE_INCOMING
        }
        return n.fullScreenIntent != null
    }

    /** What the computer gets, or null when this one isn't shared. */
    fun describe(c: Context, sbn: StatusBarNotification): Map<String, Any?>? {
        val n = sbn.notification ?: return null
        if (sbn.packageName == c.packageName) return null
        val call = isRinging(n)
        if (call) {
            if (!callsOn(c)) return null
        } else {
            if (!notificationsOn(c) || sbn.packageName !in apps(c)) return null
            if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return null
            if (n.flags and Notification.FLAG_ONGOING_EVENT != 0) return null
        }
        val extras = n.extras
        val title = (extras.getCharSequence(Notification.EXTRA_TITLE) ?: "").toString()
        val text = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
            ?: extras.getCharSequence(Notification.EXTRA_TEXT) ?: "").toString()
        if (!call && title.isBlank() && text.isBlank()) return null
        if (!call && n.visibility == Notification.VISIBILITY_SECRET) return null
        val actions = (n.actions ?: emptyArray()).mapIndexedNotNull { i, a ->
            if (a.remoteInputs?.isNotEmpty() == true) return@mapIndexedNotNull null // replies: not yet
            mapOf("id" to i, "title" to (a.title ?: "").toString(), "kind" to "other")
        }.let { if (call) callKinds(it) else it }
        return mapOf(
            "key" to sbn.key,
            "app" to sbn.packageName,
            "appName" to appName(c, sbn.packageName),
            "title" to title.take(200),
            "text" to text.take(1000),
            "at" to sbn.postTime,
            "call" to call,
            "actions" to actions,
        )
    }

    private val answerWords = Regex("answer|accept|pick up|उत्तर|स्वीकार|उचला", RegexOption.IGNORE_CASE)
    private val declineWords = Regex("decline|reject|hang up|dismiss|नकार|अस्वीकार", RegexOption.IGNORE_CASE)

    /** Which button answers and which declines; Android's call style puts Decline first. */
    fun callKinds(actions: List<Map<String, Any?>>): List<Map<String, Any?>> {
        val out = actions.map { a ->
            val t = a["title"] as String
            val kind = when {
                answerWords.containsMatchIn(t) -> "answer"
                declineWords.containsMatchIn(t) -> "decline"
                else -> "other"
            }
            a + ("kind" to kind)
        }
        if (out.size == 2 && out.none { it["kind"] != "other" }) {
            return listOf(out[0] + ("kind" to "decline"), out[1] + ("kind" to "answer"))
        }
        return out
    }

    private fun appName(c: Context, pkg: String): String = try {
        val pm = c.packageManager
        pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
    } catch (e: Exception) {
        pkg
    }

    // ── From the computer ────────────────────────────────────────────────

    private fun find(key: String): StatusBarNotification? = try {
        SmartSwitchNotificationListener.instance?.getActiveNotifications(arrayOf(key))?.firstOrNull()
    } catch (e: Exception) {
        null
    }

    /** Presses button [id] of notification [key]. Null when it worked, otherwise why not. */
    fun press(c: Context, key: String, id: Int): String? {
        val sbn = find(key) ?: return "It's no longer on the phone"
        if (describe(c, sbn) == null) return "Not shared with your computer"
        val action = sbn.notification.actions?.getOrNull(id) ?: return "That button is gone"
        if (action.remoteInputs?.isNotEmpty() == true) return "Replies aren't supported yet"
        return try {
            send(action.actionIntent)
            null
        } catch (e: Exception) {
            Log.w(TAG, "press: ${e.message}")
            "The phone didn't take it"
        }
    }

    private fun send(pi: PendingIntent) {
        if (Build.VERSION.SDK_INT >= 34) {
            val o = ActivityOptions.makeBasic()
                .setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED)
            pi.send(null, 0, null, null, null, null, o.toBundle())
        } else {
            pi.send()
        }
    }

    /** Silences the ringer until call [key] goes. Null when it worked. */
    fun mute(c: Context, key: String?): String? {
        val sbn = key?.let { find(it) }
        if (sbn == null || !isRinging(sbn.notification)) return "The phone isn't ringing"
        if (!callsOn(c)) return "Calls aren't shared with your computer"
        return try {
            val audio = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            audio.adjustStreamVolume(AudioManager.STREAM_RING, AudioManager.ADJUST_MUTE, 0)
            mutedFor = key
            null
        } catch (e: SecurityException) {
            "The phone won't let ORBTR change the ringer while Do Not Disturb is on"
        } catch (e: Exception) {
            Log.w(TAG, "mute: ${e.message}")
            "The phone didn't take it"
        }
    }

    private fun unmute(c: Context) {
        mutedFor = null
        try {
            (c.getSystemService(Context.AUDIO_SERVICE) as AudioManager)
                .adjustStreamVolume(AudioManager.STREAM_RING, AudioManager.ADJUST_UNMUTE, 0)
        } catch (e: Exception) {
            Log.w(TAG, "unmute: ${e.message}")
        }
    }

    fun hasAccess(c: Context): Boolean = try {
        val flat = Settings.Secure.getString(c.contentResolver, "enabled_notification_listeners") ?: ""
        val me = ComponentName(c, SmartSwitchNotificationListener::class.java).flattenToString()
        flat.split(':').any { it == me }
    } catch (e: Exception) {
        false
    }

    /** Apps someone can open, for picking which ones to share. */
    fun launchable(c: Context): List<Map<String, String>> {
        val pm = c.packageManager
        val i = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        @Suppress("DEPRECATION")
        val found = if (Build.VERSION.SDK_INT >= 33) {
            pm.queryIntentActivities(i, PackageManager.ResolveInfoFlags.of(0))
        } else {
            pm.queryIntentActivities(i, 0)
        }
        return found.map { it.activityInfo.packageName }
            .filter { it != c.packageName }
            .distinct()
            .map { mapOf("package" to it, "name" to appName(c, it)) }
            .sortedBy { it["name"]!!.lowercase() }
    }

    /** Takes alerts whose app matches [which] off the computers. */
    private fun clear(which: (String) -> Boolean) {
        val ch = channel
        for ((key, app) in shown.entries.toList()) {
            if (!which(app)) continue
            shown.remove(key)
            if (ch != null) main.post { ch.invokeMethod("removed", mapOf("key" to key)) }
        }
    }

    class Bridge(private val app: Context) : MethodChannel.MethodCallHandler {
        override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
            val p = prefs(app)
            when (call.method) {
                "settings" -> result.success(mapOf(
                    "calls" to callsOn(app),
                    "notifications" to notificationsOn(app),
                    "apps" to apps(app).toList(),
                    "access" to hasAccess(app),
                ))
                "setCalls" -> {
                    val on = call.argument<Boolean>("on") == true
                    p.edit().putBoolean("calls", on).apply()
                    if (!on) clear { it == "call" }
                    result.success(true)
                }
                "setNotifications" -> {
                    val on = call.argument<Boolean>("on") == true
                    p.edit().putBoolean("notifications", on).apply()
                    if (!on) clear { it != "call" }
                    result.success(true)
                }
                "setApps" -> {
                    val picked = (call.argument<List<String>>("apps") ?: emptyList()).toSet()
                    p.edit().putStringSet("apps", picked).apply()
                    clear { it != "call" && it !in picked }
                    result.success(true)
                }
                "apps" -> Thread { val l = launchable(app); main.post { result.success(l) } }.start()
                "active" -> result.success(
                    try {
                        SmartSwitchNotificationListener.instance?.activeNotifications
                            ?.mapNotNull { describe(app, it) } ?: emptyList()
                    } catch (e: Exception) {
                        emptyList<Map<String, Any?>>()
                    }
                )
                "press" -> result.success(press(app, call.argument<String>("key") ?: "", call.argument<Int>("id") ?: -1))
                "mute" -> result.success(mute(app, call.argument<String>("key")))
                "hasAccess" -> result.success(hasAccess(app))
                "openAccess" -> {
                    try {
                        app.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    } catch (e: Exception) {
                        Log.w(TAG, "openAccess: ${e.message}")
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}
