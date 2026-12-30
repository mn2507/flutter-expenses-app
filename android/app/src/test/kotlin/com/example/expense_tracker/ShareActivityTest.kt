package com.example.expense_tracker

import android.content.Intent
import android.net.Uri
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class ShareActivityTest {
    private fun read(intent: Intent) = ShareActivity.picturesIn(intent, "com.whalespend.app").map { it.toString() }

    @Test
    fun takesOneOrSeveralPictures() {
        val a = Uri.parse("content://media/external/images/1")
        val b = Uri.parse("content://media/external/images/2")
        assertEquals(listOf("$a"), read(Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, a)))
        assertEquals(
            listOf("$a", "$b"),
            read(Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, arrayListOf(a, b))),
        )
        assertEquals(emptyList<String>(), read(Intent(Intent.ACTION_SEND)))
    }

    @Test
    fun neverReadsTheAppsOwnFiles() {
        for (uri in listOf(
            "file:///data/data/com.whalespend.app/files/entries.db",
            "content://com.whalespend.app.flutter.image_provider/cache/photo.jpg",
        )) {
            assertEquals(emptyList<String>(), read(Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, Uri.parse(uri))))
        }
    }

    @Test
    fun stopsReadingWhatIsTooLarge() {
        val bytes = ByteArray(200_000) { it.toByte() }
        assertArrayEquals(bytes, ShareActivity.readUpTo(bytes.inputStream(), 200_000))
        assertNull(ShareActivity.readUpTo(bytes.inputStream(), 199_999))
    }
}
