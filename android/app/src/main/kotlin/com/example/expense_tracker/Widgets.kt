package com.example.expense_tracker

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import java.util.Calendar

// Opens the app on one of its quick entry screens. The app reads the link in
// lib/services/quick_entry.dart.
internal fun link(context: Context, uri: String): PendingIntent =
    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse(uri))

/** Every widget that shows figures. */
private val PROVIDERS: List<HomeWidgetProvider> by lazy {
    listOf(
        QuickAddWidgetProvider(), SpendingWidgetProvider(), BarWidgetProvider(), UsualWidgetProvider(),
        BudgetsWidgetProvider(), ComingWidgetProvider(),
    )
}

private fun AppWidgetManager.idsOf(context: Context, provider: HomeWidgetProvider) = getAppWidgetIds(ComponentName(context, provider.javaClass))

/** Draws the widgets again, or [only] one of them. */
fun redrawWidgets(context: Context, only: Int? = null) {
    val manager = AppWidgetManager.getInstance(context)
    for (provider in PROVIDERS) {
        val ids = manager.idsOf(context, provider).filter { only == null || it == only }
        if (ids.isNotEmpty()) provider.onUpdate(context, manager, ids.toIntArray(), HomeWidgetPlugin.getData(context))
    }
}

/**
 * Draws the widgets again once what they show is out of date: at midnight, when "Spent today" starts from zero, or
 * once the line about what was just saved has been up long enough. It never wakes the phone: that can wait until
 * someone looks at it. [gone] is a kind of widget whose last one was just removed.
 */
internal fun redrawLater(context: Context, gone: HomeWidgetProvider? = null) {
    val manager = AppWidgetManager.getInstance(context)
    val ids = PROVIDERS.filter { it.javaClass != gone?.javaClass }.flatMap { manager.idsOf(context, it).toList() }
    val alarms = context.getSystemService(AlarmManager::class.java)
    if (ids.isEmpty()) return alarms.cancel(QuickPadReceiver.redraw(context))
    val savedFor = ids.maxOf { QuickPad(context, "$it").savedFor }
    val midnight = Calendar.getInstance().apply {
        add(Calendar.DATE, 1)
        set(Calendar.HOUR_OF_DAY, 0)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 1)
    }.timeInMillis
    val at = if (savedFor > 0) minOf(midnight, System.currentTimeMillis() + savedFor + 1000) else midnight
    alarms.set(AlarmManager.RTC, at, QuickPadReceiver.redraw(context))
}

/**
 * Adds an expense or income right on the home screen. Tall enough, it is a
 * number pad (see QuickPad.kt). Shorter, it shows today's and this month's
 * spending, buttons for the four quick entries and, if they fit, the purchases
 * made most often: one tap records one again.
 */
class QuickAddWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val pad = QuickPad(context, "$id")
            // On the lock screen anyone can read it.
            val discreet = appWidgetManager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY) ==
                AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD
            val slim = views(context, pad, id, slim = true, discreet = discreet)
            val buttons = views(context, pad, id, discreet = discreet)
            val full = views(context, pad, id, repeats = !discreet, discreet = discreet)
            val keys = pad.views(
                click = { QuickPadReceiver.tap(context, id, it) },
                open = { link(context, "expensetracker://$it") },
                discreet = discreet,
                narrow = true,
            )
            val views = if (Build.VERSION.SDK_INT >= 31) {
                // Android picks the largest layout that fits the widget's current size.
                RemoteViews(
                    mapOf(
                        SizeF(180f, 90f) to slim,
                        SizeF(180f, BUTTONS_MIN_HEIGHT) to buttons,
                        SizeF(180f, REPEATS_MIN_HEIGHT) to full,
                        SizeF(220f, PAD_MIN_HEIGHT) to keys,
                    ),
                )
            } else {
                val height = appWidgetManager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
                when {
                    height == 0 || height >= PAD_MIN_HEIGHT -> keys
                    height >= REPEATS_MIN_HEIGHT -> full
                    height >= BUTTONS_MIN_HEIGHT -> buttons
                    else -> slim
                }
            }
            appWidgetManager.updateAppWidget(id, views)
        }
        redrawLater(context)
    }

    override fun onDisabled(context: Context) = redrawLater(context, gone = this)

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        for (id in appWidgetIds) QuickPad(context, "$id").forget()
    }

    // Before Android 12 the layout is chosen here, so choose again after a resize.
    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        if (Build.VERSION.SDK_INT < 31) {
            onUpdate(context, appWidgetManager, intArrayOf(appWidgetId), HomeWidgetPlugin.getData(context))
        }
    }

    /** [slim] is for a widget one row tall: the totals in one line, and buttons without names. */
    private fun views(
        context: Context,
        pad: QuickPad,
        id: Int,
        slim: Boolean = false,
        repeats: Boolean = false,
        discreet: Boolean = false,
    ): RemoteViews {
        val (today, month) = pad.totals(discreet)
        val saved = pad.saved
        return RemoteViews(context.packageName, R.layout.widget_quick_add).apply {
            if (saved == null) {
                setTextViewText(R.id.widget_today_label, context.getString(R.string.widget_today))
                setTextViewText(R.id.widget_today_value, today)
                setTextViewText(R.id.widget_month_label, context.getString(R.string.widget_month))
                setTextViewText(R.id.widget_month_value, month)
                setOnClickPendingIntent(R.id.widget_month_box, QuickPadActivity.pending(context))
            } else {
                // A repeat was just added: say so in place of the totals, with a way back.
                setTextViewText(R.id.widget_today_label, context.getString(R.string.pad_added))
                setTextViewText(R.id.widget_today_value, "✓ ${saved.getString("name")}")
                setTextViewText(R.id.widget_month_label, saved.getString("amount"))
                setTextViewText(R.id.widget_month_value, context.getString(R.string.pad_undo))
                setOnClickPendingIntent(R.id.widget_month_box, QuickPadReceiver.tap(context, id, "undo"))
            }
            // Both ways, as the home screen may put this on what another size left.
            setViewVisibility(R.id.widget_line, if (slim) View.VISIBLE else View.GONE)
            for (v in listOf(R.id.widget_stats, R.id.widget_expense_name, R.id.widget_income_name, R.id.widget_scan_name, R.id.widget_split_name)) {
                setViewVisibility(v, if (slim) View.GONE else View.VISIBLE)
            }
            if (slim) {
                setTextViewText(R.id.widget_line, context.getString(R.string.widget_line, today, month))
                setOnClickPendingIntent(R.id.widget_line, QuickPadActivity.pending(context))
            }
            setOnClickPendingIntent(R.id.widget_stats, QuickPadActivity.pending(context))
            setOnClickPendingIntent(R.id.widget_expense, QuickPadActivity.pending(context))
            setOnClickPendingIntent(R.id.widget_income, QuickPadActivity.pending(context, income = true))
            setOnClickPendingIntent(R.id.widget_scan, link(context, "expensetracker://scan"))
            setOnClickPendingIntent(R.id.widget_split, link(context, "expensetracker://split"))

            val usual = if (repeats) pad.usual else emptyList()
            for ((i, chip) in REPEAT_CHIPS.withIndex()) {
                val repeat = usual.getOrNull(i)
                setViewVisibility(chip.root, if (repeat == null) View.GONE else View.VISIBLE)
                if (repeat == null) continue
                setTextViewText(chip.name, repeat.getString("name"))
                setTextViewText(chip.amount, repeat.getString("show"))
                setOnClickPendingIntent(chip.root, QuickPadReceiver.tap(context, id, "repeat:" + repeat.getString("source")))
            }
            setViewVisibility(R.id.widget_repeats, if (usual.isNotEmpty()) View.VISIBLE else View.GONE)
            setViewVisibility(R.id.widget_repeats_hint, if (repeats && usual.isEmpty()) View.VISIBLE else View.GONE)
        }
    }

    private class Chip(val root: Int, val name: Int, val amount: Int)

    private companion object {
        /** The widget height, in dp, from which the totals fit above named buttons. */
        const val BUTTONS_MIN_HEIGHT = 146f

        /** From which the repeats row fits too. */
        const val REPEATS_MIN_HEIGHT = 196f

        /** And from which the number pad fits. */
        const val PAD_MIN_HEIGHT = 320f

        val REPEAT_CHIPS = listOf(
            Chip(R.id.widget_repeat_0, R.id.widget_repeat_0_name, R.id.widget_repeat_0_amount),
            Chip(R.id.widget_repeat_1, R.id.widget_repeat_1_name, R.id.widget_repeat_1_amount),
            Chip(R.id.widget_repeat_2, R.id.widget_repeat_2_name, R.id.widget_repeat_2_amount),
        )
    }
}

/** A single button. */
abstract class ButtonWidgetProvider(private val layout: Int, private val open: (Context) -> PendingIntent) : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, layout).apply { setOnClickPendingIntent(android.R.id.background, open(context)) }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}

/** Opens the number pad over the home screen. */
class AddButtonWidgetProvider : ButtonWidgetProvider(R.layout.widget_add_button, { QuickPadActivity.pending(it) })

/** Opens the receipt scanner. */
class ScanButtonWidgetProvider : ButtonWidgetProvider(R.layout.widget_scan_button, { link(it, "expensetracker://scan") })

/** Starts listening for an expense. */
class SpeakButtonWidgetProvider : ButtonWidgetProvider(R.layout.widget_speak_button, { link(it, "expensetracker://speak") })
