package com.caspar.planechat.storage

// EncryptedStore.kt — PlaneChat at-rest encryption (Android).
// AES-256-GCM key generated in Android Keystore (never leaves it; alias
// planechat_state_key_v2), state JSON encrypted to filesDir/state.enc as
// magic|iv(12)|ciphertext+tag. Private-mode key hashes live inside this
// encrypted state. At-rest only: BLE traffic is plaintext on the radio
// and peer identity is self-asserted. Uninstall / clear-data destroys it;
// Keystore key loss (e.g. lock-screen reset on some OEMs) = state lost,
// which load() surfaces as null rather than crashing.
import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import com.caspar.planechat.model.AppState
import org.json.JSONObject
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class EncryptedStore(context: Context) {
    private val file = File(context.filesDir, "state.enc")
    val directoryPath: String get() = file.parent ?: ""

    companion object {
        private const val ALIAS = "planechat_state_key_v2"
        private val MAGIC = "PCA2".toByteArray(Charsets.US_ASCII)
        private const val IV_BYTES = 12
        private const val TAG_BITS = 128
    }

    fun load(): AppState? {
        if (!file.exists()) return null
        val blob = file.readBytes()
        require(blob.size > MAGIC.size + IV_BYTES) { "state file too short" }
        require(blob.copyOfRange(0, MAGIC.size).contentEquals(MAGIC)) { "bad state magic" }
        val iv = blob.copyOfRange(MAGIC.size, MAGIC.size + IV_BYTES)
        val ct = blob.copyOfRange(MAGIC.size + IV_BYTES, blob.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(TAG_BITS, iv))
        val plain = cipher.doFinal(ct)
        return AppState.fromJson(JSONObject(String(plain, Charsets.UTF_8)))
    }

    fun save(state: AppState) {
        val plain = state.toJson().toString().toByteArray(Charsets.UTF_8)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val iv = cipher.iv
        val ct = cipher.doFinal(plain)
        val tmp = File(file.parent, "state.enc.tmp")
        tmp.writeBytes(MAGIC + iv + ct)
        tmp.copyTo(file, overwrite = true)
        tmp.delete()
    }

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getEntry(ALIAS, null) as? KeyStore.SecretKeyEntry)?.let { return it.secretKey }
        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build())
        return generator.generateKey()
    }
}
