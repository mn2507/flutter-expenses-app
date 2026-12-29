package com.example.expense_tracker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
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
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

// Opens the app on one of its quick entry screens. The app reads the link in
// lib/services/quick_entry.dart.
private fun link(context: Context, uri: String): PendingIntent =
    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse(uri))

/**
 * Today's and this month's spending, buttons for the four quick entries and,
 * when the widget is tall enough, the purchases made most often: one tap
 * records one again.
 */
class QuickAddWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val compact = views(context, widgetData, repeats = false)
            val full = views(context, widgetData, repeats = true)
            val views = if (Build.VERSION.SDK_INT >= 31) {
                // Android picks the largest layout that fits the widget's current size.
                RemoteViews(mapOf(SizeF(180f, 100f) to compact, SizeF(180f, REPEATS_MIN_HEIGHT) to full))
            } else {
                val height = appWidgetManager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
                if (height == 0 || height >= REPEATS_MIN_HEIGHT) full else compact
            }
            appWidgetManager.updateAppWidget(id, views)
        }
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

    private fun views(context: Context, widgetData: SharedPreferences, repeats: Boolean): RemoteViews {
        // The app saves the figures together with the day they were worked out
        // for. Once that day or month is over they are shown as zero.
        val zero = widgetData.getString("zero", null) ?: context.getString(R.string.widget_placeholder)
        val savedDay = widgetData.getString("day", null) ?: ""
        val now = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val today = if (savedDay == now) widgetData.getString("today", null) else null
        val month = if (savedDay.take(7) == now.take(7)) widgetData.getString("month", null) else null
        return RemoteViews(context.packageName, R.layout.widget_quick_add).apply {
            setTextViewText(R.id.widget_today_value, today ?: zero)
            setTextViewText(R.id.widget_month_value, month ?: zero)
            setOnClickPendingIntent(R.id.widget_stats, link(context, "expensetracker://add?type=expense"))
            setOnClickPendingIntent(R.id.widget_expense, link(context, "expensetracker://add?type=expense"))
            setOnClickPendingIntent(R.id.widget_income, link(context, "expensetracker://add?type=income"))
            setOnClickPendingIntent(R.id.widget_scan, link(context, "expensetracker://scan"))
            setOnClickPendingIntent(R.id.widget_split, link(context, "expensetracker://split"))

            var shown = 0
            for ((i, chip) in REPEAT_CHIPS.withIndex()) {
                val txn = widgetData.getString("repeat${i}_id", null)
                val name = widgetData.getString("repeat${i}_name", null)
                if (!repeats || txn == null || name == null) {
                    setViewVisibility(chip.root, View.GONE)
                    continue
                }
                shown++
                setViewVisibility(chip.root, View.VISIBLE)
                setTextViewText(chip.name, name)
                setTextViewText(chip.amount, widgetData.getString("repeat${i}_amount", null) ?: "")
                setOnClickPendingIntent(chip.root, link(context, "expensetracker://repeat?id=${Uri.encode(txn)}"))
            }
            setViewVisibility(R.id.widget_repeats, if (shown > 0) View.VISIBLE else View.GONE)
            setViewVisibility(R.id.widget_repeats_hint, if (repeats && shown == 0) View.VISIBLE else View.GONE)
        }
    }

    private class Chip(val root: Int, val name: Int, val amount: Int)

    private companion object {
        /** The widget height, in dp, from which the repeats row fits. */
        const val REPEATS_MIN_HEIGHT = 170f

        val REPEAT_CHIPS = listOf(
            Chip(R.id.widget_repeat_0, R.id.widget_repeat_0_name, R.id.widget_repeat_0_amount),
            Chip(R.id.widget_repeat_1, R.id.widget_repeat_1_name, R.id.widget_repeat_1_amount),
            Chip(R.id.widget_repeat_2, R.id.widget_repeat_2_name, R.id.widget_repeat_2_amount),
        )
    }
}

/** A single button that opens a new expense. */
class AddButtonWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_add_button).apply {
                setOnClickPendingIntent(android.R.id.background, link(context, "expensetracker://add?type=expense"))
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
