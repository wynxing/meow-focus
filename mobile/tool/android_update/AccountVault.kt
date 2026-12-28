package com.wynxing.meow_focus

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** All credential data stays inside the app's no-backup directory, encrypted
 * with an Android Keystore generated key. No ordinary preferences fallback. */
class AccountVault(context: Context) {
    private val file = AtomicFile(File(context.noBackupFilesDir, "meow_account_v1.enc"))
    private val alias = "meow_focus_account_v1"
    companion object { private val executor = Executors.newSingleThreadExecutor() }
    private val maxBytes = 16 * 1024

    private fun keyStore(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun key(create: Boolean): SecretKey {
        val store = keyStore()
        val saved = store.getKey(alias, null)
        if (saved is SecretKey) return saved
        if (!create) throw IllegalStateException("missing vault key")
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setKeySize(256)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true)
            .build())
        return generator.generateKey()
    }

    private fun read(): String? {
        if (!file.baseFile.exists() && !File(file.baseFile.path + ".bak").exists()) return null
        val bytes = file.openRead().use { input ->
            val buffer = java.io.ByteArrayOutputStream()
            val chunk = ByteArray(4096)
            while (true) {
                val n = input.read(chunk)
                if (n < 0) break
                if (buffer.size() + n > maxBytes + 64) throw IllegalStateException("invalid vault")
                buffer.write(chunk, 0, n)
            }
            buffer.toByteArray()
        }
        if (bytes.size < 30 || bytes[0].toInt() != 1 || bytes[1].toInt() != 12) {
            throw IllegalStateException("invalid vault")
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes.copyOfRange(2, 14)))
        cipher.updateAAD("meow-account-v1".toByteArray(Charsets.UTF_8))
        val plain = cipher.doFinal(bytes.copyOfRange(14, bytes.size))
        return String(plain, Charsets.UTF_8)
    }

    private fun write(value: String) {
        val data = value.toByteArray(Charsets.UTF_8)
        require(data.size in 1..maxBytes)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(true))
        cipher.updateAAD("meow-account-v1".toByteArray(Charsets.UTF_8))
        val iv = cipher.iv
        require(iv.size == 12)
        val sealed = byteArrayOf(1, 12) + iv + cipher.doFinal(data)
        val stream = file.startWrite()
        try {
            stream.write(sealed)
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
    }

    private fun clear() {
        // Delete the key as well, so remnants of a failed file deletion cannot
        // authenticate or be decrypted. A future login generates a fresh key.
        val store = keyStore()
        if (store.containsAlias(alias)) store.deleteEntry(alias)
        file.delete()
        if (file.baseFile.exists()) throw IllegalStateException("could not clear vault")
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "meow_focus/account_vault")
            .setMethodCallHandler { call, result ->
                executor.execute {
                    try {
                        when (call.method) {
                            "read" -> result.success(read())
                            "write" -> {
                                write(call.arguments as? String ?: throw IllegalArgumentException())
                                result.success(null)
                            }
                            "clear" -> { clear(); result.success(null) }
                            else -> result.notImplemented()
                        }
                    } catch (_: Exception) {
                        result.error("VAULT_UNAVAILABLE", "Cannot access protected account storage", null)
                    }
                }
            }
    }
}
