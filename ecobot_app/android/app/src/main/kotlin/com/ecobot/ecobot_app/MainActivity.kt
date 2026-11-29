package com.ecobot.ecobot_app

import android.os.StatFs
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Free app storage for ModelManager's download check (model_installer.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ecobot.ecobot_app/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "freeBytes" -> result.success(StatFs(filesDir.path).availableBytes)
                    else -> result.notImplemented()
                }
            }
    }
}
