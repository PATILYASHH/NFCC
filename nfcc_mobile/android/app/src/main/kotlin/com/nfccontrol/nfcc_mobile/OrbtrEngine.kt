package com.nfccontrol.nfcc_mobile

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * ORBTR's one Flutter engine. It outlives the screen: [MainActivity] shows it while it's open,
 * and [OrbtrLinkService] keeps it running in the background, so the link to paired computers,
 * tag taps and PLANR's requests keep working with ORBTR closed.
 *
 * Channels that need only a Context are set up here, once, so they answer with or without the
 * screen. MainActivity sets its own on top while it is open (foreground NFC, vibration) and
 * puts these back when it closes ([registerCommon]).
 */
object OrbtrEngine {
    private const val ID = "orbtr"
    private const val TAG = "ORBTR_Engine"
    const val BACKGROUND_CHANNEL = "com.nfccontrol/background"

    /** The engine, made once per process. Dart isn't started here: see [run]. */
    fun get(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ID)?.let { return it }
        val app = context.applicationContext
        val engine = FlutterEngine(app) // registers the app's plugins
        registerCommon(engine, app)
        FlutterEngineCache.getInstance().put(ID, engine)
        return engine
    }

    /** Starts Dart if nothing has yet (the screen starts it itself when it opens first). */
    fun run(engine: FlutterEngine) {
        if (engine.dartExecutor.isExecutingDart) return
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
    }

    fun registerCommon(engine: FlutterEngine, app: Context) {
        val messenger = engine.dartExecutor.binaryMessenger
        NfcEvents.register(engine)
        MethodChannel(messenger, "com.nfccontrol/nfc_intent").setMethodCallHandler { call, result ->
            when (call.method) {
                "getNfcAvailable" -> result.success(android.nfc.NfcAdapter.getDefaultAdapter(app)?.isEnabled == true)
                "vibrate" -> {
                    val pattern = (call.argument<List<Int>>("pattern") ?: listOf(0, 150)).map { it.toLong() }.toLongArray()
                    vibrate(app, pattern)
                    result.success(true)
                }
                // Only the open screen has these; without it they mean nothing.
                "disableForegroundDispatch", "enableForegroundDispatch", "retreatIfColdStartDispatch" -> result.success(true)
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "com.nfccontrol/device_state").setMethodCallHandler(DeviceStateChecker(app))
        MethodChannel(messenger, "com.nfccontrol/phone_actions").setMethodCallHandler(PhoneActionExecutor(app))
        MethodChannel(messenger, SmartSwitchCapture.CHANNEL).setMethodCallHandler(SmartSwitchCapture(app))
        MethodChannel(messenger, ClipboardBridge.CHANNEL).setMethodCallHandler(ClipboardBridge(app))
        MethodChannel(messenger, ConectrBridge.CHANNEL).setMethodCallHandler(ConectrBridge(app))
        MethodChannel(messenger, PlanrBridge.CHANNEL).setMethodCallHandler(PlanrBridge(app))
        val clip = MethodChannel(messenger, ClipboardShare.CHANNEL)
        clip.setMethodCallHandler(ClipboardShare.Bridge(app))
        ClipboardShare.channel = clip
        val alerts = MethodChannel(messenger, PhoneAlerts.CHANNEL)
        alerts.setMethodCallHandler(PhoneAlerts.Bridge(app))
        PhoneAlerts.channel = alerts
        val deviceRequests = MethodChannel(messenger, DeviceActionActivity.CHANNEL)
        deviceRequests.setMethodCallHandler(DeviceRequestsBridge(app))
        DeviceActionActivity.onRequest = { Handler(Looper.getMainLooper()).post { deviceRequests.invokeMethod("check", null) } }
        MethodChannel(messenger, BACKGROUND_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> result.success(OrbtrLinkService.start(app))
                "stop" -> { OrbtrLinkService.stop(app); result.success(true) }
                "wanted" -> result.success(OrbtrLinkService.wanted(app))
                "setWanted" -> {
                    val on = call.argument<Boolean>("on") == true
                    OrbtrLinkService.setWanted(app, on)
                    result.success(true)
                }
                "running" -> result.success(OrbtrLinkService.running)
                "multicast" -> { multicast(app, call.argument<Boolean>("on") == true); result.success(true) }
                else -> result.notImplemented()
            }
        }
    }

    private var lock: WifiManager.MulticastLock? = null

    /**
     * Many phones drop Wi-Fi broadcasts while no app holds this, and ORBTR finds computers by
     * broadcast. Held while ORBTR is looking for or linked to devices.
     */
    @Synchronized
    fun multicast(app: Context, on: Boolean) {
        try {
            if (on) {
                if (lock?.isHeld == true) return
                val wifi = app.getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return
                lock = wifi.createMulticastLock("orbtr").apply { setReferenceCounted(false); acquire() }
            } else {
                lock?.takeIf { it.isHeld }?.release()
                lock = null
            }
        } catch (e: Exception) {
            Log.w(TAG, "multicast lock: ${e.message}")
        }
    }

    @Suppress("DEPRECATION")
    private fun vibrate(app: Context, pattern: LongArray) {
        try {
            val v = app.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator ?: return
            v.vibrate(VibrationEffect.createWaveform(pattern, -1))
        } catch (e: Exception) {
            Log.w(TAG, "vibrate: ${e.message}")
        }
    }
}

/**
 * Tag taps for Dart, with or without the screen. A tap that comes before Dart listens is kept
 * (the last one) and sent when it does.
 */
object NfcEvents : EventChannel.StreamHandler {
    const val CHANNEL = "com.nfccontrol/nfc_events"
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var pending: Map<String, Any?>? = null

    fun register(engine: FlutterEngine) {
        EventChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        NfcReceiverActivity.onTagReceived = { uid, ndefText -> send(mapOf("uid" to uid, "ndefText" to ndefText)) }
        pending?.let { p ->
            pending = null
            events?.success(p)
        }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        NfcReceiverActivity.onTagReceived = null
    }

    fun send(data: Map<String, Any?>) {
        main.post {
            val s = sink
            if (s != null) s.success(data) else pending = data
        }
    }
}
