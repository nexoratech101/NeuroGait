package com.nexoratech.gait_app

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Keep the screen on while the app is open: a sleeping phone can stall
    // BLE streaming and interrupt a recording.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    // The Dart side of this is lib/platform/phone.dart.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "trillium/phone")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                    "keepRunning" -> try {
                        val service = Intent(this, RecordingService::class.java)
                        // Plain startService: the app is visible when this is called.
                        if (call.arguments == true) startService(service) else stopService(service)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("service", e.message, null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // The recording lives in this activity, so the service ends with it.
    override fun onDestroy() {
        stopService(Intent(this, RecordingService::class.java))
        super.onDestroy()
    }
}
