package com.example.expense_tracker

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Turns text into something only this app on this phone can read. */
interface Sealer {
    fun seal(text: String): String

    /** The text, or null when the key it was sealed with is gone for good. Throws when it can't be read just now. */
    fun open(sealed: String): String?
}

/** Texts kept outside the app's database for the widgets, encrypted as the entries are in the app. */
class SealedPrefs(private val prefs: (Context) -> SharedPreferences) {
    /** What was last read or written, sealed and open, as the widgets ask for it at every tap. */
    private val known = mutableMapOf<String, Pair<String, String>>()

    // Older versions did not encrypt it.
    private fun isPlain(kept: String) = kept.startsWith("{") || kept.startsWith("[")

    @Synchronized
    fun read(context: Context, key: String): String? {
        val kept = prefs(context).getString(key, null) ?: return null
        if (isPlain(kept)) return kept
        known[key]?.let { (sealed, text) -> if (sealed == kept) return text }
        return sealer.open(kept)?.also { known[key] = kept to it }
    }

    @Synchronized
    fun write(context: Context, key: String, text: String) {
        val kept = sealer.seal(text)
        prefs(context).edit().putString(key, kept).commit()
        known[key] = kept to text
    }

    /** Encrypts what an older version left here, and removes all but [only], if given. */
    @Synchronized
    fun tidy(context: Context, only: Set<String>? = null) {
        for ((key, kept) in prefs(context).all) {
            if (only != null && key !in only) prefs(context).edit().remove(key).commit()
            else if (kept is String && isPlain(kept)) write(context, key, kept)
        }
    }

    @Synchronized
    fun remove(context: Context, key: String) {
        prefs(context).edit().remove(key).commit()
        known.remove(key)
    }

    @Synchronized
    fun clear(context: Context) {
        prefs(context).edit().clear().commit()
        known.clear()
    }

    companion object {
        /** Replaced in tests, which have no Android Keystore. */
        var sealer: Sealer = KeystoreSealer
    }
}

/** Seals with a key that never leaves the phone's secure hardware. */
object KeystoreSealer : Sealer {
    private const val NAME = "quick_inbox"
    private const val IV_BYTES = 12

    private val store: KeyStore get() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun key() = store.getKey(NAME, null) as SecretKey?

    private fun newKey(): SecretKey = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
        init(
            KeyGenParameterSpec.Builder(NAME, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        generateKey()
    }

    override fun seal(text: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key() ?: newKey())
        return Base64.encodeToString(cipher.iv + cipher.doFinal(text.toByteArray()), Base64.NO_WRAP)
    }

    override fun open(sealed: String): String? {
        val key = key() ?: return null
        val bytes = Base64.decode(sealed, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, bytes, 0, IV_BYTES))
        return String(cipher.doFinal(bytes, IV_BYTES, bytes.size - IV_BYTES))
    }
}
