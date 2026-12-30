package site.alsrori.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        createCallChannel()
    }

    /// The channel a ringing call is delivered on.
    ///
    /// The server names it in `android_channel_id`; Android refuses a notification that names a
    /// channel the app has never created, so it is created on every start rather than on first
    /// call. Importance is high and the sound is the alarm ringtone: a call has to be audible
    /// over the notification the message next to it makes.
    private fun createCallChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            CALL_CHANNEL_ID,
            "Calls",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Incoming voice and video calls"
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 1000, 500, 1000)
            enableLights(true)
            setSound(
                RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        /* One channel, two calls: put the frame hook on the live engine, and read back what it has
           seen. Both exist for the filter work; nothing else in the app uses them. */
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "alsrori/frame_probe")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "install" -> {
                        val handle = (call.argument<Number>("handle") ?: 0).toLong()
                        val on = call.argument<Boolean>("on") ?: true
                        result.success(FrameProbe.install(handle, on))
                    }
                    "stats" -> result.success(FrameProbe.stats())
                    else -> result.notImplemented()
                }
            }
        /* The home-screen icon: Android has no API for it, so each choice is an activity-alias in
           the manifest and switching means enabling one and disabling the rest. */
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "alsrori/app_icon")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setIcon" -> {
                        val alias = call.argument<String>("android") ?: ""
                        result.success(setLauncherAlias(alias))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun setLauncherAlias(alias: String): Boolean {
        val target = if (alias.isEmpty()) "icon_base" else alias.substringAfterLast('.')
        if (!ALIASES.contains(target)) return false
        /* The chosen one first, the rest after: the app is never left without a launcher entry. */
        setAliasEnabled(target, true)
        ALIASES.filter { it != target }.forEach { setAliasEnabled(it, false) }
        return true
    }

    private fun setAliasEnabled(alias: String, on: Boolean) {
        packageManager.setComponentEnabledSetting(
            ComponentName(packageName, "$packageName.$alias"),
            if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.DONT_KILL_APP
        )
    }

    companion object {
        /** The id the server sends in `android_channel_id` for a ringing call. */
        const val CALL_CHANNEL_ID = "alr_calls"

        private val ALIASES = listOf(
            "icon_base", "icon_blue", "icon_violet", "icon_red",
            "icon_gold", "icon_rosegold", "icon_silver"
        )
    }
}
