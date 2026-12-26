package com.nfccontrol.nfcc_mobile

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * NFCC's side of PLANR (ExoSynk's offline day planner).
 *
 * PLANR has no INTERNET permission and owns all the "when / then" logic:
 * NFCC only tells it that a tag was tapped, and PLANR runs whatever routine
 * the user set up for that tag. The tap goes as an explicit broadcast to
 * PLANR's package, so no other app receives it.
 *
 * PLANR finds the tags it can pick from in [TagsProvider].
 *
 * Methods on [CHANNEL]:
 * - `installed` → Boolean
 * - `tagTapped` (`uid`, `name`?) → Boolean (sent)
 * - `open` → opens PLANR
 *
 * Contract (keep in step with PLANR):
 * - action [ACTION_TAG_TAPPED], package [PLANR_PACKAGE]
 * - extras [EXTRA_UID] (String, "04:A2:…"), [EXTRA_NAME] (String?, the tag's
 *   name in NFCC), [EXTRA_AT] (Long, epoch ms)
 */
class PlanrBridge(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "com.nfccontrol/planr"
        const val PLANR_PACKAGE = "com.exosynk.planr"
        const val ACTION_TAG_TAPPED = "com.exosynk.planr.action.TAG_TAPPED"
        const val EXTRA_UID = "uid"
        const val EXTRA_NAME = "name"
        const val EXTRA_AT = "at"
        private const val TAG = "NFCC_Planr"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "installed" -> result.success(installed())
            "tagTapped" -> {
                val uid = call.argument<String>("uid")
                if (uid.isNullOrBlank()) {
                    result.success(false)
                    return
                }
                result.success(tagTapped(uid, call.argument<String>("name")))
            }
            "open" -> {
                val i = context.packageManager.getLaunchIntentForPackage(PLANR_PACKAGE)
                if (i == null) {
                    result.success(false)
                } else {
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    context.startActivity(i)
                    result.success(true)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun installed(): Boolean = try {
        context.packageManager.getPackageInfo(PLANR_PACKAGE, 0)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    private fun tagTapped(uid: String, name: String?): Boolean {
        if (!installed()) return false
        return try {
            val i = Intent(ACTION_TAG_TAPPED)
                .setPackage(PLANR_PACKAGE)
                .addFlags(Intent.FLAG_INCLUDE_STOPPED_PACKAGES)
                .putExtra(EXTRA_UID, uid)
                .putExtra(EXTRA_AT, System.currentTimeMillis())
            if (!name.isNullOrBlank()) i.putExtra(EXTRA_NAME, name)
            context.sendBroadcast(i)
            true
        } catch (e: Exception) {
            Log.w(TAG, "tagTapped failed: ${e.message}")
            false
        }
    }
}
