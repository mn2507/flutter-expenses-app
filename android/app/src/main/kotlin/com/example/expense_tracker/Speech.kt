package com.example.expense_tracker

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.annotation.RequiresApi
import androidx.core.app.ActivityCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Listens for one sentence and turns it into text on the phone itself.
 *
 * Only Android's on-device recognizer is used. The ordinary one may send the
 * recording to a server, so a phone without the on-device one can't do this:
 * there is no falling back. The sound is never kept.
 * The Dart side is lib/services/speech.dart.
 */
class Speech(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "expense_tracker/speech")
    private var recognizer: SpeechRecognizer? = null

    /** Asking for the microphone. Closing the sheet takes that back, so an answer after it starts nothing. */
    private var asking = false

    /** Names and words that are likely to be said. They go to the recognizer on the phone and nowhere else. */
    private var expected = emptyList<String>()

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(available)
                "start" -> {
                    expected = call.argument<List<String>>("expected").orEmpty()
                    start()
                    result.success(null)
                }
                "stop" -> {
                    stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private val available get() = Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)

    private fun start() {
        stop()
        when {
            Build.VERSION.SDK_INT < 31 || !available -> channel.invokeMethod("error", "unavailable")
            activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED -> listen()
            else -> {
                asking = true
                ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST)
            }
        }
    }

    fun onPermission(request: Int, results: IntArray) {
        if (request != REQUEST || !asking) return
        asking = false
        if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED && Build.VERSION.SDK_INT >= 31) listen()
        else channel.invokeMethod("error", "permission")
    }

    /** Lets go of the microphone at once. */
    fun stop() {
        asking = false
        recognizer?.destroy()
        recognizer = null
    }

    /** The app left the screen. */
    fun interrupt() {
        if (recognizer == null) return
        stop()
        channel.invokeMethod("error", "failed")
    }

    /** In the phone's own language, or in [language] when the recognizer doesn't have that one. */
    @RequiresApi(31)
    private fun listen(language: String? = null) {
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
        if (Build.VERSION.SDK_INT >= 33) intent.putStringArrayListExtra(RecognizerIntent.EXTRA_BIASING_STRINGS, ArrayList(expected))
        if (language != null) intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
        recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity).apply {
            setRecognitionListener(Listener(intent, another = language == null))
            startListening(intent)
        }
    }

    /**
     * The phone's language can be one the recognizer doesn't have, such as English (Malaysia). Then it listens in the
     * same language of another country, which it fetches first if none is on the phone.
     */
    @RequiresApi(33)
    private fun findLanguage(intent: Intent, asked: SpeechRecognizer) =
        asked.checkRecognitionSupport(intent, activity.mainExecutor, object : RecognitionSupportCallback {
            override fun onSupportResult(support: RecognitionSupport) {
                // The sheet was closed in the meantime.
                if (recognizer !== asked) return
                val own = Locale.getDefault()
                val installed = closest(own, support.installedOnDeviceLanguages)
                if (installed != null) {
                    stop()
                    return listen(installed)
                }
                val other = closest(own, support.supportedOnDeviceLanguages)
                if (other == null) stop() else asked.triggerModelDownload(Intent(intent).putExtra(RecognizerIntent.EXTRA_LANGUAGE, other))
                channel.invokeMethod("error", "language")
            }

            override fun onError(error: Int) {
                if (recognizer !== asked) return
                stop()
                channel.invokeMethod("error", "language")
            }
        })

    private inner class Listener(private val intent: Intent, private val another: Boolean) : RecognitionListener {
        private fun texts(results: Bundle?) =
            results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION).orEmpty().filter { it.isNotBlank() }

        override fun onPartialResults(partialResults: Bundle?) = channel.invokeMethod("partial", texts(partialResults).take(1))

        override fun onResults(results: Bundle?) {
            stop()
            channel.invokeMethod("done", texts(results))
        }

        override fun onError(error: Int) {
            val language = error == SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE || error == SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED
            val asked = recognizer
            if (language && another && asked != null && Build.VERSION.SDK_INT >= 33) return findLanguage(intent, asked)
            // Android fetches the language and keeps it on the phone. It no longer listens
            // by then, and is let go when the sheet closes, so that the request gets through.
            if (error == SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE && Build.VERSION.SDK_INT >= 33) {
                recognizer?.triggerModelDownload(intent)
            } else {
                stop()
            }
            channel.invokeMethod(
                "error",
                when {
                    language -> "language"
                    error == SpeechRecognizer.ERROR_NO_MATCH || error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "nothing"
                    else -> "failed"
                },
            )
        }

        override fun onReadyForSpeech(params: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onEvent(eventType: Int, params: Bundle?) {}
    }

    companion object {
        private const val REQUEST = 7301

        /** Of the [languages], such as "en-US", the closest to [own]: of the same country, or else one that sounds like it. */
        internal fun closest(own: Locale, languages: List<String>): String? {
            val same = languages.filter { Locale.forLanguageTag(it).language == own.language }
            val near = if (own.language == "en" && own.country !in setOf("US", "CA", "PH")) listOf("GB", "AU", "IN") else emptyList()
            return (listOf(own.country) + near + "US").firstNotNullOfOrNull { c -> same.find { Locale.forLanguageTag(it).country == c } }
                ?: same.firstOrNull()
        }
    }
}
