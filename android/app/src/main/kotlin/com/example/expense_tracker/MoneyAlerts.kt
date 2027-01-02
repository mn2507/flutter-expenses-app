package com.example.expense_tracker

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.provider.Telephony
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationManagerCompat
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import java.util.UUID
import org.json.JSONObject

/**
 * Offers to add what a bank or e-wallet says was paid or received.
 *
 * What it never does: look at a notification of an app the user did not pick,
 * keep, log or send the text of one or what it says, or add an entry without
 * a tap. While it is off the listener below is disabled, so Android does not
 * even start it.
 */
object MoneyAlerts {
    private fun prefs(context: Context) = context.getSharedPreferences("money_alerts", Context.MODE_PRIVATE)
    private fun listener(context: Context) = ComponentName(context, MoneyListener::class.java)

    /** Whether this build has the listener at all, see build.gradle.kts. Android throws when one that is missing is changed. */
    fun included(context: Context) = runCatching {
        context.packageManager.getServiceInfo(listener(context), PackageManager.MATCH_DISABLED_COMPONENTS)
    }.isSuccess

    fun apps(context: Context): Set<String> = prefs(context).getStringSet("apps", null).orEmpty().toSet()

    /** Reads notifications of [apps] from now on, or of none at all when it is empty. */
    fun choose(context: Context, apps: Set<String>) {
        prefs(context).edit().putStringSet("apps", apps).apply()
        if (included(context)) {
            context.packageManager.setComponentEnabledSetting(
                listener(context),
                if (apps.isEmpty()) PackageManager.COMPONENT_ENABLED_STATE_DISABLED else PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
        if (apps.isEmpty()) dismiss(context)
        if (apps.isNotEmpty() && hasAccess(context)) NotificationListenerService.requestRebind(listener(context))
    }

    /** Takes away the offers that are showing. */
    fun dismiss(context: Context) =
        manager(context).activeNotifications.filter { it.tag?.startsWith(TAG) == true }.forEach { manager(context).cancel(it.tag, it.id) }

    fun hides(context: Context) = config(context)?.getBoolean("hide") == true

    fun hasAccess(context: Context) = context.packageName in NotificationManagerCompat.getEnabledListenerPackages(context)

    /** Opens Android's own page for allowing it. */
    fun openAccess(context: Context) {
        val page = if (Build.VERSION.SDK_INT >= 30) {
            Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
                .putExtra(Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME, listener(context).flattenToString())
        } else Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
        runCatching { context.startActivity(page) }
            .onFailure { context.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) }
    }

    /** The apps to pick from: those that can be opened, without the ones people talk in. */
    fun installed(context: Context): List<Map<String, String>> {
        val packages = context.packageManager
        val messages = Telephony.Sms.getDefaultSmsPackage(context)
        return packages.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
            .map { it.activityInfo.applicationInfo }
            .distinctBy { it.packageName }
            .filter { it.packageName != context.packageName && it.packageName != messages }
            .filter { it.category != ApplicationInfo.CATEGORY_SOCIAL }
            .map { mapOf("id" to it.packageName, "name" to it.loadLabel(packages).toString()) }
    }

    /** The user's currency and how money is written, from AppActions.alertConfig. */
    private fun config(context: Context) = WidgetData.read(context, "alerts")

    /** What is in [notification], which must be from a picked app. */
    fun read(context: Context, notification: Notification): Payment? {
        val config = config(context) ?: return null
        val units = config.getJSONObject("units")
        val extras = notification.extras
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val body = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: extras.getCharSequence(Notification.EXTRA_TEXT))
            ?.toString().orEmpty()
        val decimals = units.keys().asSequence().associateWith { units.getJSONObject(it).getInt("decimals") }
        // Some signs, such as £, have several currencies. The first is the most common one.
        val symbols = units.keys().asSequence().toList().asReversed().associateBy { units.getJSONObject(it).getString("symbol").uppercase() }
        return PaymentText.read("$title\n$body", config.getString("currency"), decimals, symbols)
    }

    private const val CHANNEL = "payments"
    private const val TAG = "payment:"
    private const val KEEP_MS = 24 * 60 * 60 * 1000L
    private const val UNDO_MS = 8000L

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    private fun notice(context: Context, title: String): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager(context).createNotificationChannel(
                NotificationChannel(CHANNEL, context.getString(R.string.alerts_channel), NotificationManager.IMPORTANCE_DEFAULT)
                    .apply { setSound(null, null) },
            )
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        return builder
            .setSmallIcon(R.drawable.ic_tile_add)
            .setContentTitle(title)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            // Not passed on to a watch or a car.
            .setLocalOnly(true)
            // The lock screen only says that there is something.
            .setVisibility(Notification.VISIBILITY_PRIVATE)
    }

    private fun allowed(context: Context) = Build.VERSION.SDK_INT < 33 ||
        context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    /** Asks whether to add [payment]. */
    fun offer(context: Context, payment: Payment, time: Long) {
        if (!allowed(context)) return
        val config = config(context) ?: return
        val id = UUID.randomUUID().toString()
        val units = config.getJSONObject("units").getJSONObject(payment.currency)
        val shown = Money(units).show(payment.amount)
        // With app lock or hidden amounts on, nothing of it is shown outside the app.
        val hide = config.getBoolean("hide")
        val generic = context.getString(if (payment.income) R.string.alerts_income else R.string.alerts_expense)
        val title = if (hide) generic
        else context.getString(if (payment.income) R.string.alerts_add_income else R.string.alerts_add, shown)
        val notice = notice(context, title)
            .setContentIntent(open(context, payment))
            .setPublicVersion(notice(context, generic).build())
            .setWhen(time)
            .setShowWhen(true)
        if (Build.VERSION.SDK_INT >= 26) notice.setTimeoutAfter(KEEP_MS)
        if (hide) {
            notice.setContentText(context.getString(R.string.alerts_open))
        } else {
            if (payment.name.isNotEmpty()) notice.setContentText(payment.name)
            val entry = JSONObject()
                .put("id", id)
                .put("time", time)
                .put("type", if (payment.income) "income" else "expense")
                .put("amount", payment.amount)
                .put("currency", payment.currency)
                .put("payee", payment.name)
                .put("base", if (payment.currency == config.getString("currency")) Math.round(payment.amount * config.getDouble("toBase")) else 0)
            notice.addAction(action(context, R.string.alerts_yes, "add", entry, shown))
        }
        manager(context).notify(TAG + id, 0, notice.build())
    }

    fun answer(context: Context, intent: Intent) {
        val entry = JSONObject(intent.getStringExtra("entry") ?: return)
        val id = entry.getString("id")
        val shown = intent.getStringExtra("shown").orEmpty()
        when (intent.action) {
            "add" -> {
                // A double tap adds it once.
                if (QuickInbox.read(context).toString().contains(id)) return
                QuickInbox.append(context, entry.put("op", "add"))
                val notice = notice(context, context.getString(R.string.pad_saved, shown, entry.getString("payee")).trim())
                    .addAction(action(context, R.string.pad_undo, "undo", entry, shown))
                if (Build.VERSION.SDK_INT >= 26) notice.setTimeoutAfter(UNDO_MS)
                manager(context).notify(TAG + id, 0, notice.build())
            }
            "undo" -> {
                QuickInbox.append(context, JSONObject().put("op", "undo").put("id", id))
                manager(context).cancel(TAG + id, 0)
            }
        }
        redrawWidgets(context)
    }

    private fun action(context: Context, label: Int, name: String, entry: JSONObject, shown: String): Notification.Action {
        val intent = Intent(context, MoneyAlertReceiver::class.java)
            .setAction(name)
            .setData(Uri.fromParts("alert", entry.getString("id"), null))
            .putExtra("entry", entry.toString())
            .putExtra("shown", shown)
        val tap = PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return Notification.Action.Builder(null, context.getString(label), tap)
            // Nobody adds anything on a locked phone.
            .apply { if (Build.VERSION.SDK_INT >= 31) setAuthenticationRequired(true) }
            .build()
    }

    /** Opens the add screen with it filled in, behind the app lock if that is on. */
    private fun open(context: Context, payment: Payment): PendingIntent {
        val link = Uri.Builder().scheme("expensetracker").authority("add")
            .appendQueryParameter("type", if (payment.income) "income" else "expense")
            .appendQueryParameter("minor", payment.amount.toString())
            .appendQueryParameter("currency", payment.currency)
            .appendQueryParameter("payee", payment.name)
        return HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, link.build())
    }
}

/** Answers to an offer. Not reachable from other apps. */
class MoneyAlertReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = MoneyAlerts.answer(context, intent)
}

/** Android hands this every notification once the user allows it. All but those of the picked apps are left unread. */
class MoneyListener : NotificationListenerService() {
    private class Seen(val app: String, val payment: Payment, val at: Long)

    /** The latest payments, in memory only. */
    private val seen = ArrayDeque<Seen>()

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (sbn.packageName !in MoneyAlerts.apps(this)) return
        val notification = sbn.notification
        if (sbn.isOngoing || (notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return
        // A text nobody expected must not stop the app.
        val payment = runCatching { MoneyAlerts.read(this, notification) }
            .onFailure { ProblemReports.report(it, "alerts.read") }.getOrNull() ?: return
        if (isNew(sbn.packageName, payment, sbn.postTime)) MoneyAlerts.offer(this, payment, sbn.postTime)
    }

    /**
     * A notification that is posted again, or the same payment reported by the
     * bank and the e-wallet, is offered once.
     */
    fun isNew(app: String, payment: Payment, at: Long): Boolean {
        while (seen.isNotEmpty() && (at - seen.first().at > REPEAT_MS || seen.size > 20)) seen.removeFirst()
        val known = seen.any {
            if (it.app == app) it.payment == payment
            else it.payment.copy(name = "") == payment.copy(name = "")
        }
        if (!known) seen.addLast(Seen(app, payment, at))
        return !known
    }

    private companion object {
        const val REPEAT_MS = 2 * 60 * 1000L
    }
}
