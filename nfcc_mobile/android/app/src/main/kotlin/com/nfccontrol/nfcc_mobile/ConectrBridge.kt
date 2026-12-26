package com.nfccontrol.nfcc_mobile

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * NFCC's side of CONECTR (ExoSynk's online companion for XPENC, FITNS and
 * PLANR): an NFC tag that logs an expense in XPENC, or food or water in
 * FITNS.
 *
 * CONECTR's `NfccProvider` (authority [AUTHORITY]) takes each log as a
 * suggestion that XPENC or FITNS applies only when the user accepts it there.
 * NFCC never touches those apps' data.
 *
 * Methods on [CHANNEL]:
 * - `installed` → Boolean
 * - `status` → JSON string from CONECTR, or null when CONECTR isn't there
 *   or is too old to know NFCC
 * - `propose` (`json`) → `{ok, id?, summary?, error?}`
 * - `sync` → Boolean
 * - `open` (`pkg`?) → opens CONECTR, or XPENC / FITNS by package
 */
class ConectrBridge(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "com.nfccontrol/conectr"

        /** Keep in step with `NfccProvider.kt` in CONECTR. */
        const val CONECTR_PACKAGE = "com.yash.xpenc.conectr"
        private const val AUTHORITY = "com.yash.xpenc.conectr.nfcc"
        private val OPENABLE = setOf(CONECTR_PACKAGE, "com.yash.xpenc", "com.trakvrs.fitns")
        private const val TAG = "NFCC_Conectr"
    }

    private val uri: Uri = Uri.parse("content://$AUTHORITY")

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "installed" -> result.success(installed(CONECTR_PACKAGE))
            "status" -> result.success(callProvider("status", null)?.getString("json"))
            "propose" -> {
                val json = call.argument<String>("json")
                val out = callProvider("propose", json)
                if (out == null) {
                    result.success(
                        mapOf(
                            "ok" to false,
                            "error" to if (installed(CONECTR_PACKAGE))
                                "Update CONECTR to log from NFC tags."
                            else
                                "Install CONECTR to log from NFC tags.",
                        ),
                    )
                } else {
                    result.success(
                        mapOf(
                            "ok" to out.getBoolean("ok", false),
                            "id" to out.getString("id"),
                            "summary" to out.getString("summary"),
                            "error" to out.getString("error"),
                        ),
                    )
                }
            }
            "sync" -> result.success(callProvider("sync", null)?.getBoolean("ok", false) ?: false)
            "open" -> {
                val pkg = call.argument<String>("pkg") ?: CONECTR_PACKAGE
                if (pkg !in OPENABLE) {
                    result.success(false)
                    return
                }
                val intent = context.packageManager.getLaunchIntentForPackage(pkg)
                if (intent == null) {
                    result.success(false)
                } else {
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    context.startActivity(intent)
                    result.success(true)
                }
            }
            else -> result.notImplemented()
        }
    }

    /** Null when CONECTR is missing, too old, or refuses NFCC. */
    private fun callProvider(method: String, arg: String?): android.os.Bundle? = try {
        context.contentResolver.call(uri, method, arg, null)
    } catch (e: SecurityException) {
        Log.w(TAG, "CONECTR refused $method: ${e.message}")
        null
    } catch (e: IllegalArgumentException) {
        // Unknown authority: CONECTR not installed, or a version before NFCC.
        null
    } catch (e: Exception) {
        Log.w(TAG, "CONECTR $method failed: $e")
        null
    }

    private fun installed(pkg: String): Boolean = try {
        context.packageManager.getPackageInfo(pkg, 0)
        true
    } catch (e: PackageManager.NameNotFoundException) {
        false
    }
}
