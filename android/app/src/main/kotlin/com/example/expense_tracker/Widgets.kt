package com.example.expense_tracker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

// Opens the app on one of its quick entry screens. The app reads the link in
// lib/services/quick_entry.dart.
private fun link(context: Context, uri: String): PendingIntent =
    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse(uri))

/** Today's and this month's spending, with buttons for the four quick entries. */
class QuickAddWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        // The app saves the figures together with the day they were worked out
        // for. Once that day or month is over they are shown as zero.
        val zero = widgetData.getString("zero", null) ?: context.getString(R.string.widget_placeholder)
        val savedDay = widgetData.getString("day", null) ?: ""
        val now = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val today = if (savedDay == now) widgetData.getString("today", null) else null
        val month = if (savedDay.take(7) == now.take(7)) widgetData.getString("month", null) else null
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_quick_add).apply {
                setTextViewText(R.id.widget_today_value, today ?: zero)
                setTextViewText(R.id.widget_month_value, month ?: zero)
                setOnClickPendingIntent(R.id.widget_stats, link(context, "expensetracker://add?type=expense"))
                setOnClickPendingIntent(R.id.widget_expense, link(context, "expensetracker://add?type=expense"))
                setOnClickPendingIntent(R.id.widget_income, link(context, "expensetracker://add?type=income"))
                setOnClickPendingIntent(R.id.widget_scan, link(context, "expensetracker://scan"))
                setOnClickPendingIntent(R.id.widget_split, link(context, "expensetracker://split"))
            }
            appWidgetManager.updateAppWidget(id, views)
        }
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
