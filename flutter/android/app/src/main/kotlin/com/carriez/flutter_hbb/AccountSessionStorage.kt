package com.carriez.flutter_hbb

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class AccountSessionStorage(context: Context, messenger: BinaryMessenger) {
    private val prefs = context.getSharedPreferences("account_session", Context.MODE_PRIVATE)
    private val alias = "me.aluvien.miaodesk.account.session"
    private val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun key(): SecretKey {
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        return generator.generateKey()
    }

    init {
        MethodChannel(messenger, "me.aluvien.miaodesk/account-session").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "readAccountSession" -> {
                        val saved = prefs.getString("session", null)
                        if (saved == null) result.success(null) else {
                            val bytes = Base64.decode(saved, Base64.NO_WRAP)
                            require(bytes.size > 12)
                            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes.copyOfRange(0, 12)))
                            result.success(String(cipher.doFinal(bytes.copyOfRange(12, bytes.size)), Charsets.UTF_8))
                        }
                    }
                    "saveAccountSession" -> {
                        val value = call.arguments as? String
                        val editor = prefs.edit()
                        if (value == null) editor.remove("session") else {
                            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                            cipher.init(Cipher.ENCRYPT_MODE, key())
                            val bytes = cipher.iv + cipher.doFinal(value.toByteArray(Charsets.UTF_8))
                            editor.putString("session", Base64.encodeToString(bytes, Base64.NO_WRAP))
                        }
                        check(editor.commit())
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("credential_storage", "Credential storage unavailable", null)
            }
        }
    }
}
