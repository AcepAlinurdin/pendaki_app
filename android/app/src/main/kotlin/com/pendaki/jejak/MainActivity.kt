package com.pendaki.jejak

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // Folder data aplikasi yang terlihat di file manager
        // (/storage/emulated/0/Android/media/<package>/).
        MethodChannel(messenger, "jejak/storage").setMethodCallHandler { call, result ->
            when (call.method) {
                "externalMediaDir" -> {
                    val dirs = getExternalMediaDirs()
                    result.success(if (dirs.isNotEmpty()) dirs[0].absolutePath else null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
