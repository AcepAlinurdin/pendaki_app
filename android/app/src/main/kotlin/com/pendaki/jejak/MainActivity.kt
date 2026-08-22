package com.pendaki.jejak

import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var pendingNotifResult: MethodChannel.Result? = null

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

        // Download model AI via DownloadManager sistem — tetap jalan saat
        // HP terkunci / app di-minimize / proses app dibunuh, dengan
        // notifikasi status bar + resume otomatis.
        MethodChannel(messenger, "jejak/download").setMethodCallHandler { call, result ->
            when (call.method) {
                "ensureNotificationPermission" -> ensureNotificationPermission(result)
                "notificationPermissionGranted" -> result.success(
                    Build.VERSION.SDK_INT < 33 ||
                        checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
                        PackageManager.PERMISSION_GRANTED
                )
                "openNotificationSettings" -> openNotificationSettings(result)
                "enqueue" -> enqueueDownload(
                    call.argument("url") ?: "",
                    call.argument("filePath") ?: "",
                    result
                )
                "progress" -> downloadProgress(call.argument<Long>("id") ?: -1L, result)
                "cancel" -> cancelDownload(call.argument<Long>("id") ?: -1L, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun ensureNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
        } else {
            pendingNotifResult = result
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 1001)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 1001) {
            val granted =
                grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingNotifResult?.success(granted)
            pendingNotifResult = null
        }
    }

    private fun openNotificationSettings(result: MethodChannel.Result) {
        try {
            val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            result.success(false)
        }
    }

    private fun enqueueDownload(url: String, filePath: String, result: MethodChannel.Result) {
        try {
            val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            val target = File(filePath)
            target.parentFile?.mkdirs()
            if (target.exists()) target.delete() // mulai bersih, DM punya resume sendiri

            val request = DownloadManager.Request(Uri.parse(url))
                .setTitle("Jejak — Model AI")
                .setDescription("Mengunduh Qwen3.5 0.8B (~380 MB)")
                .setDestinationUri(Uri.fromFile(target))
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setAllowedOverMetered(true)
                .setAllowedOverRoaming(false)
                .setMimeType("application/octet-stream")

            val id = dm.enqueue(request)
            val map = HashMap<String, Any?>()
            map["id"] = id
            map["path"] = target.absolutePath
            result.success(map)
        } catch (e: Exception) {
            // Lokasi tidak diterima (mis. Android/media di beberapa OEM) →
            // fallback ke external files dir app (Android/data/<pkg>/files).
            try {
                val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                val fallback = File(getExternalFilesDir(null), "llm_model/${File(filePath).name}")
                fallback.parentFile?.mkdirs()
                if (fallback.exists()) fallback.delete()
                val request = DownloadManager.Request(Uri.parse(url))
                    .setTitle("Jejak — Model AI")
                    .setDescription("Mengunduh Qwen3.5 0.8B (~380 MB)")
                    .setDestinationUri(Uri.fromFile(fallback))
                    .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                    .setAllowedOverMetered(true)
                    .setAllowedOverRoaming(false)
                    .setMimeType("application/octet-stream")
                val id = dm.enqueue(request)
                val map = HashMap<String, Any?>()
                map["id"] = id
                map["path"] = fallback.absolutePath
                result.success(map)
            } catch (e2: Exception) {
                // Lokasi kedua gagal juga → folder Downloads publik (selalu
                // bisa dipakai DownloadManager di Android modern).
                try {
                    val dm3 = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                    val publicName = "Jejak-${File(filePath).name}"
                    val request = DownloadManager.Request(Uri.parse(url))
                        .setTitle("Jejak — Model AI")
                        .setDescription("Mengunduh Qwen3.5 0.8B (~380 MB)")
                        .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, publicName)
                        .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                        .setAllowedOverMetered(true)
                        .setAllowedOverRoaming(false)
                        .setMimeType("application/octet-stream")
                    val id = dm3.enqueue(request)
                    val map = HashMap<String, Any?>()
                    map["id"] = id
                    map["path"] = File(
                        Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                        publicName
                    ).absolutePath
                    result.success(map)
                } catch (e3: Exception) {
                    result.error("enqueue_failed", e3.message, null)
                }
            }
        }
    }

    private fun downloadProgress(id: Long, result: MethodChannel.Result) {
        try {
            val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            val q = DownloadManager.Query().setFilterById(id)
            dm.query(q).use { c ->
                if (c.moveToFirst()) {
                    val map = HashMap<String, Any?>()
                    map["status"] =
                        c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
                    map["done"] =
                        c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
                    map["total"] =
                        c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
                    result.success(map)
                } else {
                    result.success(null)
                }
            }
        } catch (e: Exception) {
            result.error("query_failed", e.message, null)
        }
    }

    private fun cancelDownload(id: Long, result: MethodChannel.Result) {
        try {
            val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            if (id > 0) dm.remove(id)
            result.success(true)
        } catch (e: Exception) {
            result.error("cancel_failed", e.message, null)
        }
    }
}
