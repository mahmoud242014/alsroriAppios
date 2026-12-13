package site.alsrori.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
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
    }
}
