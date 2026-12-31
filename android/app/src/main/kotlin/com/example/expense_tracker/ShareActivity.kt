package com.example.expense_tracker

import android.app.Activity
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import androidx.core.content.IntentCompat
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.util.UUID
import kotlin.concurrent.thread

/**
 * Takes pictures shared from other apps and hands them to the app itself. It stands in between because Android
 * would otherwise open a second copy of the app inside the one that shares, and two must never write the same
 * entries.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uris = picturesIn(intent, packageName)
        // Reading can take a while: the picture may still have to be downloaded. The permission to read it lasts as
        // long as this activity.
        thread {
            var room = MOST_BYTES
            val pictures = uris.mapNotNull { uri ->
                runCatching { contentResolver.openInputStream(uri)?.use { readUpTo(it, room) } }.getOrNull()?.also { room -= it.size }
            }
            runOnUiThread {
                if (pictures.isNotEmpty()) {
                    SharedPictures.waiting = pictures
                    startActivity(
                        Intent(this, MainActivity::class.java)
                            .setAction(SharedPictures.ACTION)
                            .addFlags(
                                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or
                                    Intent.FLAG_ACTIVITY_SINGLE_TOP,
                            ),
                    )
                } else {
                    Toast.makeText(applicationContext, R.string.share_failed, Toast.LENGTH_LONG).show()
                }
                finish()
            }
        }
    }

    companion object {
        private const val MOST = 20

        /** For all of them together. Any app can share, and too much would crash this one. */
        private const val MOST_BYTES = 100 * 1024 * 1024

        /** All of [stream], or null if it is longer than [most]. */
        fun readUpTo(stream: InputStream, most: Int): ByteArray? {
            val bytes = ByteArrayOutputStream()
            val part = ByteArray(64 * 1024)
            while (true) {
                val count = stream.read(part)
                if (count < 0) return bytes.toByteArray()
                if (bytes.size() + count > most) return null
                bytes.write(part, 0, count)
            }
        }

        /** The pictures in [intent], but never a file of this app itself, which another app could point to. */
        fun picturesIn(intent: Intent, ownPackage: String): List<Uri> {
            val stream = Intent.EXTRA_STREAM
            val uris = if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
                IntentCompat.getParcelableArrayListExtra(intent, stream, Uri::class.java).orEmpty()
            } else {
                listOfNotNull(IntentCompat.getParcelableExtra(intent, stream, Uri::class.java))
            }
            return uris.filter {
                it.scheme == ContentResolver.SCHEME_CONTENT && it.authority?.contains(ownPackage) == false
            }.take(MOST)
        }
    }
}

/** Shared pictures, kept in memory only until the app is unlocked and asks for them. */
object SharedPictures {
    const val ACTION = "com.example.expense_tracker.SHARED"

    @Volatile
    var waiting: List<ByteArray> = emptyList()

    /** Puts them where text recognition can read them. The app clears that folder when it is done. */
    fun take(context: Context): List<String> {
        val pictures = waiting
        waiting = emptyList()
        return pictures.map { bytes ->
            File(context.cacheDir, "shared-${UUID.randomUUID()}").apply { writeBytes(bytes) }.path
        }
    }
}
