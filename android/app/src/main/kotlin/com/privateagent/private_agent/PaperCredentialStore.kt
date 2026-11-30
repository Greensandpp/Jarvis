package com.privateagent.private_agent

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Native PAPER API credential. Separate namespace from voice/broker settings.
 * Only the hash is exposed in the UI; the raw token is returned to the native
 * Dart request owner, never to WebView JS or logs. No network requests here.
 */
class PaperCredentialStore(context: Context, messenger: BinaryMessenger) {
    private val prefs = context.getSharedPreferences("paper_readonly_credentials_v1", Context.MODE_PRIVATE)
    private val alias = "greensoil.paper.readonly.v1"
    private val field = "encrypted_token"
    private val tokenPattern = Regex("^gscc_[A-Za-z0-9_-]{43}$")

    private fun key(create: Boolean): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        check(create) { "Missing key" }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build())
        }.generateKey()
    }
    private fun read(): String? {
        val raw = prefs.getString(field, null) ?: return null
        val bytes = Base64.decode(raw, Base64.NO_WRAP)
        require(bytes.size > 28)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes.copyOfRange(0, 12)))
        return String(cipher.doFinal(bytes.copyOfRange(12, bytes.size)), Charsets.UTF_8).also {
            require(tokenPattern.matches(it))
        }
    }
    private fun createOrRead(): String {
        read()?.let { return it }
        val bytes = ByteArray(32).also { SecureRandom().nextBytes(it) }
        val token = "gscc_" + Base64.encodeToString(bytes, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)
        require(tokenPattern.matches(token))
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(true))
        check(cipher.iv.size == 12)
        val encrypted = cipher.iv + cipher.doFinal(token.toByteArray(Charsets.UTF_8))
        check(prefs.edit().putString(field, Base64.encodeToString(encrypted, Base64.NO_WRAP)).commit())
        return token
    }
    private fun hash(token: String): String =
        MessageDigest.getInstance("SHA-256").digest(token.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it.toInt() and 0xff) }

    init {
        MethodChannel(messenger, "greensoil/paper_credentials").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "read" -> result.success(read())
                    "hash" -> result.success(read()?.let { hash(it) })
                    "create" -> result.success(hash(createOrRead()))
                    "forget" -> {
                        check(prefs.edit().remove(field).commit())
                        // If restored ciphertext cannot be decrypted, owner can
                        // explicitly forget and create a fresh pairing.
                        KeyStore.getInstance("AndroidKeyStore").apply {
                            load(null)
                            if (containsAlias(alias)) deleteEntry(alias)
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("PAPER_CREDENTIAL_STORE", "Read-only credential store unavailable; review or re-pair.", null)
            }
        }
    }
}
