package com.carriez.flutter_hbb

import android.app.Activity
import android.app.AppOpsManager
import android.app.PictureInPictureParams
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.Build
import android.util.Log
import android.util.Rational
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class SessionMiniWindow(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "me.aluvien.miaodesk/session-window")

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "outputAvailable" -> {
                    val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    val muted = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                        audio.isStreamMute(AudioManager.STREAM_MUSIC)
                    result.success(!muted && audio.getStreamVolume(AudioManager.STREAM_MUSIC) > 0)
                }
                "available" -> result.success(available())
                "enter" -> result.success(enter(call.arguments as? Int ?: 0))
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun available(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            !activity.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
        ) return false
        val ops = activity.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        return ops.checkOpNoThrow(
            AppOpsManager.OPSTR_PICTURE_IN_PICTURE, activity.applicationInfo.uid, activity.packageName
        ) == AppOpsManager.MODE_ALLOWED
    }

    private fun enter(aspectPermille: Int): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !available() ||
            !activity.hasWindowFocus() || activity.isInPictureInPictureMode || aspectPermille <= 0
        ) return false
        return try {
            val params = PictureInPictureParams.Builder()
                .setAspectRatio(Rational(aspectPermille.coerceIn(420, 2380), 1000))
                .build()
            activity.enterPictureInPictureMode(params)
        } catch (error: RuntimeException) {
            // The system can revoke PiP or interrupt the transition after the availability check.
            Log.w("SessionMiniWindow", "Unable to enter picture-in-picture", error)
            false
        }
    }

    fun modeChanged(active: Boolean) = channel.invokeMethod("modeChanged", active)

    fun close() = channel.setMethodCallHandler(null)
}
