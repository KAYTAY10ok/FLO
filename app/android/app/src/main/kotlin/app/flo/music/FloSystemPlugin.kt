package app.flo.music

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.StatFs
import android.view.WindowManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Canal `flo/system` (Android) : espace libre, écran gardé allumé, ouvrir une app. */
class FloSystemPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
    private var channel: MethodChannel? = null
    private var activity: Activity? = null
    private var context: Context? = null
    private var awake = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "flo/system").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        applyAwake()
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
        applyAwake()
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "freeSpace" -> result.success(
                try {
                    StatFs(call.argument<String>("path") ?: activity?.filesDir?.path ?: "/data").availableBytes
                } catch (e: Exception) {
                    null
                },
            )
            "keepAwake" -> {
                awake = call.argument<Boolean>("on") ?: false
                applyAwake()
                result.success(null)
            }
            // Ouvre une app installée (Shazam…) ; faux si elle n'est pas là.
            "openApp" -> {
                val ctx = activity ?: context
                val intent = call.argument<String>("package")?.let { ctx?.packageManager?.getLaunchIntentForPackage(it) }
                if (ctx == null || intent == null) {
                    result.success(false)
                } else {
                    if (ctx !is Activity) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    result.success(runCatching { ctx.startActivity(intent) }.isSuccess)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun applyAwake() {
        val window = activity?.window ?: return
        if (awake) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }
}
