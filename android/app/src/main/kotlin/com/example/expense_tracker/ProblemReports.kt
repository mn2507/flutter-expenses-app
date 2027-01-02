package com.example.expense_tracker

import android.app.Application
import android.content.Context
import io.sentry.Sentry
import io.sentry.SentryEvent
import io.sentry.android.core.SentryAndroid
import io.sentry.protocol.Device
import io.sentry.protocol.Geo
import io.sentry.protocol.OperatingSystem
import io.sentry.protocol.User
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger

/**
 * Starts the reports with every start of the process, as Android also starts it for a widget, the number pad or a
 * bank notification, without the app itself.
 */
class WhalespendApp : Application() {
    override fun onCreate() {
        super.onCreate()
        ProblemReports.resume(this)
    }
}

/**
 * Reports crashes and freezes outside Dart, once the person has agreed. Dart filters its own errors in
 * problem_reports.dart.
 */
internal object ProblemReports {
    /** As in Dart. */
    private const val MOST = 5
    private val sent = AtomicInteger()
    private val told = ConcurrentHashMap.newKeySet<String>()

    private fun prefs(context: Context) = context.getSharedPreferences("problem_reports", Context.MODE_PRIVATE)

    /** Null until the person has answered. */
    fun choice(context: Context): Boolean? = prefs(context).run { if (contains("on")) getBoolean("on", false) else null }

    fun resume(context: Context) {
        val prefs = prefs(context)
        if (prefs.getBoolean("on", false)) prefs.getString("dsn", null)?.let { start(context, it) }
    }

    fun start(context: Context, dsn: String) {
        val prefs = prefs(context)
        // Android keeps freezes, and tells of them later. Those from before the person agreed are none of ours.
        val agreed = prefs.getLong("agreed", 0).takeIf { it > 0 } ?: System.currentTimeMillis()
        prefs.edit().putBoolean("on", true).putString("dsn", dsn).putLong("agreed", agreed).apply()
        if (Sentry.isEnabled()) return
        // Whalespend works without reports.
        runCatching {
            SentryAndroid.init(context) { options ->
                options.dsn = dsn
                options.environment = "release"
                options.dataCollection.userInfo = false
                // Sentry shall not note where a report comes from.
                options.sdkVersion?.unknown = mapOf("settings" to mapOf("infer_ip" to "never"))
                options.isEnableAutoSessionTracking = false
                options.isSendClientReports = false
                options.maxBreadcrumbs = 0
                options.enableAllAutoBreadcrumbs(false)
                options.setBeforeSend { event, _ ->
                    if (event.timestamp.time < agreed || sent.incrementAndGet() > MOST) null else clean(event)
                }
            }
        }
    }

    fun stop(context: Context) {
        prefs(context).edit().clear().putBoolean("on", false).apply()
        Sentry.close()
    }

    /** Reports a failure that is dealt with here. [area] is a fixed word, never anything that was read. */
    fun report(error: Throwable, area: String) {
        if (Sentry.isEnabled() && told.add("$area ${error.javaClass.name}")) {
            Sentry.captureEvent(SentryEvent(error).apply { setTag("area", area) })
        }
    }

    /** Keeps the kind of crash and where in the code it happened. Messages can quote anything. */
    fun clean(event: SentryEvent): SentryEvent {
        event.exceptions?.forEach { exception ->
            exception.value = null
            exception.mechanism?.apply {
                description = null
                data = null
                meta = null
            }
        }
        val traces = event.exceptions.orEmpty().mapNotNull { it.stacktrace } + event.threads.orEmpty().mapNotNull { it.stacktrace }
        traces.forEach { it.registers = null }
        for (frame in traces.flatMap { it.frames.orEmpty() }) {
            frame.absPath = null
            frame.vars = null
            frame.`package` = frame.`package`?.substringAfterLast('/')
        }
        event.debugMeta?.images?.forEach {
            it.codeFile = it.codeFile?.substringAfterLast('/')
            it.debugFile = it.debugFile?.substringAfterLast('/')
        }
        event.message = null
        event.breadcrumbs = null
        // Without an empty place, Sentry works out the country and city from the sender's address.
        event.user = User().apply { geo = Geo() }
        event.serverName = null
        event.request = null
        event.transaction = null
        event.setModules(null)
        event.setExtras(null)
        event.tags = event.getTag("area")?.let { mapOf("area" to it) }
        val device = event.contexts.device
        val system = event.contexts.operatingSystem
        event.contexts.keys().toList().forEach { event.contexts.remove(it) }
        event.contexts.setDevice(Device().apply {
            manufacturer = device?.manufacturer
            brand = device?.brand
            family = device?.family
            model = device?.model
            archs = device?.archs
            memorySize = device?.memorySize
        })
        event.contexts.setOperatingSystem(OperatingSystem().apply {
            name = system?.name
            version = system?.version
        })
        return event
    }
}
