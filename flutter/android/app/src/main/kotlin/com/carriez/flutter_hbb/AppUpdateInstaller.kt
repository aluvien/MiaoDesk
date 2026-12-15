package com.carriez.flutter_hbb

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

class UpdateFileProvider : FileProvider()

class AppUpdateInstaller(private val activity: Activity, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "miaodesk/update").setMethodCallHandler { call, result ->
            if (call.method != "install") {
                result.notImplemented()
            } else {
                val path = call.arguments as? String
                if (path.isNullOrBlank()) {
                    result.error("invalid_apk", "An APK path is required", null)
                } else {
                    install(path, result)
                }
            }
        }
    }

    private fun install(path: String, result: MethodChannel.Result) {
        thread {
            var staged: File? = null
            try {
                val source = File(path).canonicalFile
                val cache = activity.cacheDir.canonicalFile
                require(source.path.startsWith(cache.path + File.separator) &&
                    source.isFile && source.extension.equals("apk", ignoreCase = true)) {
                    "APK must be a file in the app cache"
                }
                val directory = File(cache, "update-install")
                check(directory.isDirectory || directory.mkdirs()) { "Cannot create update directory" }
                val apk = File.createTempFile("update-", ".apk", directory)
                staged = apk
                source.inputStream().use { input -> apk.outputStream().use { input.copyTo(it) } }
                validate(apk)
                activity.runOnUiThread {
                    try {
                        check(!activity.isFinishing && !activity.isDestroyed) { "Activity is unavailable" }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !activity.packageManager.canRequestPackageInstalls()) {
                            apk.delete()
                            activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:${activity.packageName}")))
                            result.error("unknown_sources", "Allow installs from this app, then retry", null)
                        } else {
                            val uri = FileProvider.getUriForFile(activity,
                                "${activity.packageName}.update-files", apk)
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            activity.startActivity(intent)
                            result.success(true)
                        }
                    } catch (e: Exception) {
                        apk.delete()
                        result.error("install_failed", e.message, null)
                    }
                }
            } catch (e: Exception) {
                staged?.delete()
                val code = if (e is IllegalArgumentException) "invalid_apk" else "install_failed"
                activity.runOnUiThread { result.error(code, e.message, null) }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun validate(apk: File) {
        val manager = activity.packageManager
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
            PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val archive = manager.getPackageArchiveInfo(apk.path, flags)
            ?: throw IllegalArgumentException("Invalid APK")
        val installed = manager.getPackageInfo(activity.packageName, flags)
        require(archive.packageName == activity.packageName) { "Package name does not match" }
        fun version(info: PackageInfo): Long =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode
            else info.versionCode.toLong()
        fun signers(info: PackageInfo): Set<String> =
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
                info.signingInfo?.apkContentsSigners else info.signatures)
                ?.map { it.toCharsString() }?.toSet().orEmpty()
        require(version(archive) > version(installed)) { "APK version is not newer" }
        val installedSigners = signers(installed)
        require(installedSigners.isNotEmpty() && signers(archive) == installedSigners) {
            "APK signers do not match"
        }
    }
}
