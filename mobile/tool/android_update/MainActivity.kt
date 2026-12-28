package com.wynxing.meow_focus

import android.Manifest
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private var widgetChannel: MethodChannel? = null
    private var pendingWidgetRoute: String? = null
    private var notificationChannel: MethodChannel? = null
    private var pendingNotificationPermission: MethodChannel.Result? = null
    private var pendingCompanionPermission = false
    // Conservative: no notification until an actual Activity onStop.
    private var notificationActivityVisible = true

    override fun onStart() {
        super.onStart()
        notificationActivityVisible = true
    }

    override fun onStop() {
        notificationActivityVisible = false
        super.onStop()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == QuietFocusNotifications.PERMISSION_REQUEST) {
            val waiting = pendingNotificationPermission
            pendingNotificationPermission = null
            waiting?.success(QuietFocusNotifications.available(this, pendingCompanionPermission))
            pendingCompanionPermission = false
        }
    }

    private fun requestNotificationPermission(companion: Boolean, result: MethodChannel.Result) {
        // The Dart settings switch is the only caller; never request
        // on startup, timer completion, reconnect or widget update.
        if (QuietFocusNotifications.available(this, companion)) result.success(true)
        else if (Build.VERSION.SDK_INT >= 33 &&
            notificationActivityVisible &&
            !QuietFocusNotifications.runtimeGranted(this) &&
            pendingNotificationPermission == null) {
            pendingCompanionPermission = companion
            pendingNotificationPermission = result
            try {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    QuietFocusNotifications.PERMISSION_REQUEST)
            } catch (_: Exception) {
                pendingNotificationPermission = null
                result.success(false)
            }
        } else result.success(false)
    }


    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        MeowWidgetProvider.destination(intent)?.let {
            pendingWidgetRoute = it
            widgetChannel?.invokeMethod("routeAvailable", null)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        widgetChannel?.setMethodCallHandler(null)
        widgetChannel = null
        notificationChannel?.setMethodCallHandler(null)
        notificationChannel = null
        pendingNotificationPermission?.success(false)
        pendingNotificationPermission = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun updateFile() = File(File(cacheDir, "meow-update"), "update.apk")

    @Suppress("DEPRECATION")
    private fun signatureFlags(): Int =
        if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
        else PackageManager.GET_SIGNATURES

    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun signatures(info: PackageInfo): Set<String> {
        val signers = if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners
            else info.signatures
        return signers.orEmpty().map { sha256(it.toByteArray()) }.toSet()
    }

    private fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    private class UpdateException(val code: String) : Exception(code)

    @Suppress("DEPRECATION")
    private fun verifiedFile(expected: String?, version: String?): File {
        val file = updateFile()
        if (expected == null || !expected.matches(Regex("[a-f0-9]{64}")) ||
            version == null || !file.isFile || file.length() !in 1L..(200L * 1024 * 1024)) {
            throw UpdateException("INVALID_APK")
        }
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(65536)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        val actual = digest.digest().joinToString("") { "%02x".format(it) }
        if (actual != expected) throw UpdateException("INVALID_APK")
        val current = packageManager.getPackageInfo(packageName, signatureFlags())
        val next = packageManager.getPackageArchiveInfo(file.absolutePath, signatureFlags())
            ?: throw UpdateException("INVALID_APK")
        if (next.packageName != packageName || next.versionName != version ||
            versionCode(next) <= versionCode(current)) throw UpdateException("INVALID_APK")
        val currentSigners = signatures(current)
        if (currentSigners.isEmpty() || currentSigners != signatures(next)) {
            throw UpdateException("SIGNATURE")
        }
        return file
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AccountVault(applicationContext).register(flutterEngine.dartExecutor.binaryMessenger)
        // Clear the preceding process's observation before Dart can restore
        // credentials/relationships. Dart publishes only fresh evidence.
        try { MeowWidgetProvider.clearAndRender(applicationContext) } catch (_: Exception) {}
        MeowWidgetProvider.destination(intent)?.let { pendingWidgetRoute = it }
        widgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meow_focus/widget")
        widgetChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "replaceSnapshot" -> try {
                    if (MeowWidgetProvider.replace(applicationContext, call.arguments)) {
                        result.success(null)
                    } else result.error("WIDGET_STATE", "Cannot replace widget snapshot", null)
                } catch (_: Exception) {
                    try { MeowWidgetProvider.clearAndRender(applicationContext) } catch (_: Exception) {}
                    result.error("WIDGET_STATE", "Cannot replace widget snapshot", null)
                }
                "hasWidgets" -> try {
                    result.success(MeowWidgetProvider.ids(applicationContext).isNotEmpty())
                } catch (_: Exception) { result.success(false) }
                "consumeLaunchRoute" -> {
                    val route = pendingWidgetRoute
                    pendingWidgetRoute = null
                    result.success(route)
                }
                else -> result.notImplemented()
            }
        }

        try { QuietFocusNotifications.cancel(applicationContext) } catch (_: Exception) {}
        notificationChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meow_focus/notifications")
        notificationChannel?.setMethodCallHandler { call, result ->
            // No payload is accepted, only fixed enumerated methods.
            if (call.arguments != null) {
                result.error("NOTIFICATION", "Unexpected notification payload", null)
            } else when (call.method) {
                "permissionAvailable" -> result.success(QuietFocusNotifications.available(this))
                "companionPermissionAvailable" -> result.success(QuietFocusNotifications.available(this, true))
                "requestPermission" -> requestNotificationPermission(false, result)
                "requestCompanionPermission" -> requestNotificationPermission(true, result)
                "showCompanionNudge" -> result.success(
                    QuietFocusNotifications.show(applicationContext, notificationActivityVisible, true))
                "cancelFocus" -> {
                    QuietFocusNotifications.cancel(applicationContext, false)
                    result.success(null)
                }
                "cancelCompanion" -> {
                    QuietFocusNotifications.cancel(applicationContext, true)
                    result.success(null)
                }
                "showFocusCompletion" -> result.success(
                    QuietFocusNotifications.show(applicationContext, notificationActivityVisible))
                "cancelManaged" -> {
                    QuietFocusNotifications.cancel(applicationContext)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meow_focus/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "timezone") result.success(java.util.TimeZone.getDefault().id)
                else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meow_focus/update")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "version" -> {
                        @Suppress("DEPRECATION")
                        result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                    }
                    "prepare" -> {
                        val file = updateFile()
                        file.parentFile?.mkdirs()
                        if (file.exists() && !file.delete()) {
                            result.error("CACHE", "Cannot replace cached update", null)
                        } else result.success(file.absolutePath)
                    }
                    "verify", "install" -> {
                        val hash = call.argument<String>("sha256")
                        val version = call.argument<String>("version")
                        // Hashing and package parsing must not block the UI.
                        Thread {
                            try {
                                val file = verifiedFile(hash, version)
                                runOnUiThread {
                                    try {
                                        if (call.method == "verify") {
                                            result.success(null)
                                        } else if (Build.VERSION.SDK_INT >= 26 &&
                                            !packageManager.canRequestPackageInstalls()) {
                                            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                                Uri.parse("package:$packageName")))
                                            result.success("permission")
                                        } else {
                                            val uri = FileProvider.getUriForFile(
                                                this, "$packageName.updatefiles", file
                                            )
                                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                                setDataAndType(uri, "application/vnd.android.package-archive")
                                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                            }
                                            startActivity(intent)
                                            result.success("installer")
                                        }
                                    } catch (_: Exception) {
                                        result.error("INSTALL", "Cannot open Android installer", null)
                                    }
                                }
                            } catch (error: Exception) {
                                runOnUiThread {
                                    result.error((error as? UpdateException)?.code ?: "INVALID_APK",
                                        "Update verification failed", null)
                                }
                            }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
