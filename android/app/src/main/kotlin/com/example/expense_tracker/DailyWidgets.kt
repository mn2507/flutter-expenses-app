package com.example.expense_tracker

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.Context
import android.content.SharedPreferences
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.icu.text.SimpleDateFormat as LetterFormat
import android.os.Build
import android.os.Bundle
import android.speech.SpeechRecognizer
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.PI
import kotlin.math.sin
import org.json.JSONObject

/** What the widgets below show: what the app last knew (AppActions.widgetFigures), plus what is still waiting for it. */
private class Figures(private val context: Context) {
    private val config = WidgetData.read(context, "pad")
    private val format = SimpleDateFormat("yyyy-MM-dd", Locale.US)
    private val today: String = format.format(Date())

    /** With App lock or Hide amounts on, the app sends no figures at all. */
    val hidden get() = config?.optBoolean("hide") == true

    private val waiting by lazy { QuickInbox.waiting(context).filter { it.getString("type") == "expense" } }

    private fun JSONObject.day() = format.format(Date(getLong("time")))

    /** The last seven days, today last: the day of the week, and what was spent. */
    val week: List<Pair<Int, Long>>
        get() {
            val known = config?.optJSONObject("days") ?: return emptyList()
            return (6 downTo 0).map { ago ->
                val date = Calendar.getInstance().apply { add(Calendar.DATE, -ago) }
                val day = format.format(date.time)
                date.get(Calendar.DAY_OF_WEEK) to known.optLong(day) + waiting.filter { it.day() == day }.sumOf { it.getLong("base") }
            }
        }

    class Budget(val row: JSONObject, val ratio: Double, val amount: String, val left: String, val over: Boolean)

    /** The fullest first. */
    val budgets: List<Budget>
        get() = config?.optJSONArray("budgets").objects().map { b ->
            val covers = b.optJSONArray("covers").strings()
            // Once its period is over, it starts again from zero.
            val fresh = today >= b.getString("end")
            val added = waiting
                .filter { covers.isEmpty() || it.optString("categoryId") in covers }
                .filter { (it.day() >= b.getString("end")) == fresh }
                .sumOf { it.getLong("base") }
            val spent = (if (fresh) 0 else b.getLong("spent")) + Math.round(added * b.getDouble("rate"))
            val limit = b.getLong("limit")
            val over = spent > limit
            val amount = Money(b.getJSONObject("money")).show(if (over) spent - limit else limit - spent)
            Budget(
                b,
                if (limit > 0) spent.toDouble() / limit else if (spent > 0) 1.5 else 0.0,
                amount,
                context.getString(if (over) R.string.widget_over else R.string.widget_left, amount),
                over,
            )
        }.sortedByDescending { it.ratio }

    /** Bills and income that are due next, each with how far away that is. */
    val coming: List<Pair<JSONObject, String>>
        get() = config?.optJSONArray("coming").objects().map { it to until(it.getString("day")) }

    private fun until(day: String): String {
        // Noon, as days with a clock change are not 24 hours long.
        fun noon(d: String) = format.parse(d)!!.time + 12 * 60 * 60 * 1000L
        val days = Math.round((noon(day) - noon(today)) / (24 * 60 * 60 * 1000.0)).toInt()
        return when {
            days < 0 -> context.getString(R.string.widget_due)
            days == 0 -> context.getString(R.string.widget_due_today)
            days == 1 -> context.getString(R.string.widget_due_tomorrow)
            else -> context.getString(R.string.widget_due_in, days)
        }
    }
}

/** A widget that has a layout for each of [sizes], in dp, from small to large. The first is for anything smaller too. */
abstract class DailyWidget(private vararg val sizes: SizeF) : HomeWidgetProvider() {
    /** [discreet] when it is on the lock screen, where anyone can read it. */
    abstract fun draw(context: Context, id: Int, size: SizeF, discreet: Boolean): RemoteViews

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        for (id in appWidgetIds) {
            val options = appWidgetManager.getAppWidgetOptions(id)
            val discreet = options.getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY) == AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD
            val views = if (Build.VERSION.SDK_INT >= 31) {
                RemoteViews(sizes.associateWith { draw(context, id, it, discreet) })
            } else {
                // Upright, a widget is as wide as the least and as tall as the most it reports. Some home screens report nothing.
                val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
                val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
                val fits = sizes.filter { it.width <= width && it.height <= height }
                draw(context, id, fits.maxByOrNull { it.width * it.height } ?: sizes.first(), discreet)
            }
            appWidgetManager.updateAppWidget(id, views)
        }
        redrawLater(context)
    }

    // From Android 12 on, the phone itself picks the layout for the new size.
    override fun onAppWidgetOptionsChanged(context: Context, appWidgetManager: AppWidgetManager, appWidgetId: Int, newOptions: Bundle) {
        if (Build.VERSION.SDK_INT < 31) onUpdate(context, appWidgetManager, intArrayOf(appWidgetId), HomeWidgetPlugin.getData(context))
    }

    override fun onDisabled(context: Context) = redrawLater(context, gone = this)
}

private fun everySize(widths: List<Int>, heights: List<Int>) =
    widths.flatMap { w -> heights.map { SizeF(w.toFloat(), it.toFloat()) } }.toTypedArray()

/** Today's and this month's spending over a sea that rises with the day, and if there is room, the last seven days. */
class SpendingWidgetProvider : DailyWidget(*everySize(listOf(100, NARROWEST, WIDE), listOf(100, TALL, 200))) {
    override fun draw(context: Context, id: Int, size: SizeF, discreet: Boolean): RemoteViews {
        val figures = Figures(context)
        val (today, month) = QuickPad(context, "$id").totals(discreet)
        val week = if (discreet || figures.hidden) emptyList() else figures.week
        val most = week.maxOfOrNull { it.second }?.coerceAtLeast(1) ?: 1
        return RemoteViews(context.packageName, R.layout.widget_spending).apply {
            setTextViewText(R.id.spending_today, today)
            setTextViewText(R.id.spending_month, month)
            setTextViewText(R.id.spending_month_above, month)
            // The month goes beside the button, or above it where the widget is too narrow for that.
            val above = size.width < NARROWEST && size.height >= 200
            setViewVisibility(R.id.spending_month_box, if (size.height < TALL || size.width < NARROWEST) View.INVISIBLE else View.VISIBLE)
            setViewVisibility(R.id.spending_month_box_above, if (above) View.VISIBLE else View.GONE)
            // The sea stays below today's amount and covers the month's.
            val level = week.lastOrNull()?.let { it.second.toFloat() / most } ?: 0.4f
            val low = (if (above) 102 else if (size.height < TALL) 40 else 62) / size.height
            val high = ((size.height - 76) / size.height).coerceAtLeast(low)
            setImageViewBitmap(R.id.spending_water, water(context, size, low + (high - low) * level))
            setOnClickPendingIntent(android.R.id.background, link(context, "expensetracker://home"))
            setOnClickPendingIntent(R.id.spending_add, QuickPadActivity.pending(context))
            setViewVisibility(R.id.spending_week, if (size.width >= WIDE && week.isNotEmpty()) View.VISIBLE else View.GONE)
            if (size.width < WIDE || week.isEmpty()) return@apply
            val letters = LetterFormat("EEEEE", Locale.getDefault())
            for ((i, day) in DAYS.withIndex()) {
                val date = Calendar.getInstance().apply { add(Calendar.DATE, i - 6) }.time
                setTextViewText(day, letters.format(date))
            }
            val shares = week.map { it.second.toFloat() / most }
            setImageViewBitmap(R.id.spending_bars, bars(context, shares) { it < 6 })
            setImageViewBitmap(R.id.spending_bar_today, bars(context, shares) { it == 6 })
        }
    }

    /** Only its shape: the layout gives it the color for day or night. */
    private fun water(context: Context, size: SizeF, level: Float): Bitmap {
        val density = context.resources.displayMetrics.density.coerceAtMost(2f)
        val w = size.width * density
        val h = size.height * density
        val bitmap = Bitmap.createBitmap(w.toInt(), h.toInt(), Bitmap.Config.ALPHA_8)
        val canvas = Canvas(bitmap)
        if (Build.VERSION.SDK_INT < 31) {
            // Newer phones cut the corners off themselves.
            val r = 24 * density
            canvas.clipPath(Path().apply { addRoundRect(0f, 0f, w, h, r, r, Path.Direction.CW) })
        }
        val top = h * (1 - level)
        for ((shift, lift, strong) in listOf(Triple(0.9, 5f, 0.45f), Triple(3.4, 0f, 1f))) {
            val wave = Path().apply {
                moveTo(0f, h)
                var x = 0f
                while (x <= w + 4) {
                    lineTo(x, top - lift * density + (sin(x / w * 2 * PI * 1.25 + shift) * 4 * density).toFloat())
                    x += 4
                }
                lineTo(w, h)
                close()
            }
            canvas.drawPath(wave, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f, top, 0f, h, Color.argb((190 * strong).toInt(), 0, 0, 0), Color.argb((255 * strong).toInt(), 0, 0, 0), Shader.TileMode.CLAMP,
                )
            })
        }
        return bitmap
    }

    /** The days that are [shown], as bars. Also only a shape. */
    private fun bars(context: Context, shares: List<Float>, shown: (Int) -> Boolean): Bitmap {
        val density = context.resources.displayMetrics.density
        val w = 126 * density
        val h = 60 * density
        val bitmap = Bitmap.createBitmap(w.toInt(), h.toInt(), Bitmap.Config.ALPHA_8)
        val canvas = Canvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val step = w / shares.size
        val half = 4.5f * density
        for ((i, share) in shares.withIndex()) {
            if (!shown(i)) continue
            val middle = step * (i + 0.5f)
            val top = h - (h * share).coerceAtLeast(3 * density)
            canvas.drawRoundRect(middle - half, top, middle + half, h, half, half, paint)
        }
        return bitmap
    }

    private companion object {
        const val WIDE = 240
        /** From these on, the month fits too. */
        const val NARROWEST = 138
        const val TALL = 130
        val DAYS = listOf(
            R.id.spending_day_0, R.id.spending_day_1, R.id.spending_day_2, R.id.spending_day_3,
            R.id.spending_day_4, R.id.spending_day_5, R.id.spending_day_6,
        )
    }
}

/** One row of buttons: every way to add. */
class BarWidgetProvider : DailyWidget(*everySize(listOf(180, FOUR_AND_TOTAL, FIVE_AND_TOTAL), listOf(40, NAMED))) {
    override fun draw(context: Context, id: Int, size: SizeF, discreet: Boolean) =
        RemoteViews(context.packageName, R.layout.widget_bar).apply {
            val speaks = Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(context)
            val room = size.width >= if (speaks) FIVE_AND_TOTAL else FOUR_AND_TOTAL
            setViewVisibility(R.id.bar_total, if (room) View.VISIBLE else View.GONE)
            for (name in NAMES) setViewVisibility(name, if (size.height >= NAMED) View.VISIBLE else View.GONE)
            setTextViewText(R.id.bar_today, QuickPad(context, "$id").totals(discreet).first)
            setOnClickPendingIntent(R.id.bar_total, link(context, "expensetracker://home"))
            setOnClickPendingIntent(R.id.bar_expense, QuickPadActivity.pending(context))
            setOnClickPendingIntent(R.id.bar_income, QuickPadActivity.pending(context, income = true))
            setOnClickPendingIntent(R.id.bar_scan, link(context, "expensetracker://scan"))
            setOnClickPendingIntent(R.id.bar_split, link(context, "expensetracker://split"))
            setViewVisibility(R.id.bar_speak, if (speaks) View.VISIBLE else View.GONE)
            setOnClickPendingIntent(R.id.bar_speak, link(context, "expensetracker://speak"))
        }

    private companion object {
        const val FOUR_AND_TOTAL = 270
        const val FIVE_AND_TOTAL = 320
        /** The height from which the buttons have their names under them. */
        const val NAMED = 68
        val NAMES = listOf(R.id.bar_expense_name, R.id.bar_income_name, R.id.bar_speak_name, R.id.bar_scan_name, R.id.bar_split_name)
    }
}

/** What is bought most often. One tap records one again. */
class UsualWidgetProvider : DailyWidget(*everySize(listOf(100, 220, 330), listOf(40, 112, 168))) {
    override fun draw(context: Context, id: Int, size: SizeF, discreet: Boolean): RemoteViews {
        val pad = QuickPad(context, "$id")
        val columns = (size.width / (110 * context.resources.configuration.fontScale.coerceAtLeast(1f))).toInt().coerceIn(1, 3)
        val rows = when { size.height < 112 -> 1; size.height < 168 -> 2; else -> 3 }
        val saved = pad.saved
        val usual = if (discreet) emptyList() else pad.usual
        // The last place is for what is not in the list. With few places, every one is for a purchase.
        val other = usual.isNotEmpty() && rows * columns >= 4
        val places = if (other) usual.take(rows * columns - 1) + null else usual
        return RemoteViews(context.packageName, R.layout.widget_usual).apply {
            // What was just added takes the first row for a moment, with a way back.
            setViewVisibility(R.id.usual_saved, if (saved == null) View.GONE else View.VISIBLE)
            if (saved != null) {
                setTextViewText(R.id.usual_saved_name, "✓ " + listOf(saved.getString("amount"), saved.getString("name")).filter { it.isNotEmpty() }.joinToString(" "))
                setOnClickPendingIntent(R.id.usual_undo, QuickPadReceiver.tap(context, id, "undo"))
            }
            setViewVisibility(R.id.usual_hint, if (usual.isEmpty() && saved == null) View.VISIBLE else View.GONE)
            setTextViewText(R.id.usual_hint, context.getString(if (discreet) R.string.widget_locked else R.string.widget_repeats_hint))
            setOnClickPendingIntent(android.R.id.background, QuickPadActivity.pending(context))
            for ((row, view) in ROWS.withIndex()) {
                removeAllViews(view)
                val here = places.drop(row * columns).take(columns)
                val covered = saved != null && row == 0
                setViewVisibility(view, if (row < rows && here.isNotEmpty() && !covered) View.VISIBLE else View.GONE)
                if (row >= rows || here.isEmpty() || covered) continue
                for (i in 0 until columns) {
                    if (i >= here.size) {
                        addView(view, RemoteViews(context.packageName, R.layout.widget_usual_chip).apply { setViewVisibility(R.id.usual_chip, View.INVISIBLE) })
                        continue
                    }
                    val repeat = here[i]
                    addView(view, RemoteViews(context.packageName, R.layout.widget_usual_chip).apply {
                        if (repeat == null) {
                            setTextViewText(R.id.usual_name, context.getString(R.string.widget_other))
                            setViewVisibility(R.id.usual_amount, View.GONE)
                            setImageViewResource(R.id.usual_icon, R.drawable.ic_bar_add)
                            setOnClickPendingIntent(R.id.usual_chip, QuickPadActivity.pending(context))
                            return@apply
                        }
                        setTextViewText(R.id.usual_name, repeat.getString("name"))
                        setTextViewText(R.id.usual_amount, repeat.getString("show"))
                        setViewVisibility(R.id.usual_amount, if (repeat.getString("show").isEmpty()) View.GONE else View.VISIBLE)
                        setImageViewBitmap(R.id.usual_icon, QuickPad.icon(context, repeat.optInt("icon"), repeat.optInt("color")))
                        setOnClickPendingIntent(R.id.usual_chip, QuickPadReceiver.tap(context, id, "repeat:" + repeat.getString("source")))
                    })
                }
            }
        }
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        for (id in appWidgetIds) QuickPad(context, "$id").forget()
    }

    private companion object {
        val ROWS = listOf(R.id.usual_row_0, R.id.usual_row_1, R.id.usual_row_2)
    }
}

/** A title and a few lines under it. */
abstract class ListWidget(private val title: Int, private val empty: Int) :
    DailyWidget(*everySize(listOf(160, ROOMY), (1..5).map { HEAD + it * ROW })) {
    /** One line: a name, what stands under it and at its end ([brief] where room is short), and how full its bar is, if it has one. */
    protected class Line(
        val name: String, val under: String?, val end: String, val brief: String, val icon: Int, val color: Int,
        val full: Double? = null, val alarming: Boolean = false, val good: Boolean = false,
    )

    protected abstract fun lines(context: Context): List<Line>

    override fun draw(context: Context, id: Int, size: SizeF, discreet: Boolean): RemoteViews {
        val hidden = discreet || Figures(context).hidden
        val lines = if (hidden) emptyList() else lines(context)
        return RemoteViews(context.packageName, R.layout.widget_list).apply {
            setTextViewText(R.id.list_title, context.getString(title))
            setOnClickPendingIntent(android.R.id.background, link(context, "expensetracker://wallet"))
            setOnClickPendingIntent(R.id.list_add, QuickPadActivity.pending(context))
            setViewVisibility(R.id.list_empty, if (lines.isEmpty()) View.VISIBLE else View.GONE)
            setTextViewText(R.id.list_empty, context.getString(if (discreet) R.string.widget_locked else if (hidden) R.string.widget_hidden else empty))
            removeAllViews(R.id.list_rows)
            for (line in lines.take(((size.height - HEAD) / ROW).toInt())) addView(R.id.list_rows, row(context, line, roomy = size.width >= ROOMY))
        }
    }

    private fun row(context: Context, line: Line, roomy: Boolean) = RemoteViews(context.packageName, R.layout.widget_list_row).apply {
        setImageViewBitmap(R.id.row_icon, QuickPad.icon(context, line.icon, line.color))
        setViewVisibility(R.id.row_icon, if (roomy) View.VISIBLE else View.GONE)
        setTextViewText(R.id.row_name, line.name)
        setTextViewText(R.id.row_end, if (roomy) line.end else line.brief)
        setTextViewText(R.id.row_under, line.under)
        setViewVisibility(R.id.row_under, if (line.under == null) View.GONE else View.VISIBLE)
        val ends = if (line.alarming) R.color.quick_expense else if (line.good) R.color.quick_income else R.color.widget_text
        if (Build.VERSION.SDK_INT >= 31) setColor(R.id.row_end, "setTextColor", ends) else setTextColor(R.id.row_end, context.getColor(ends))
        setViewVisibility(R.id.row_bar, if (line.full == null) View.GONE else View.VISIBLE)
        if (line.full == null) return@apply
        setProgressBar(R.id.row_bar, 100, (line.full * 100).toInt().coerceIn(0, 100), false)
        if (Build.VERSION.SDK_INT >= 31) {
            val color = if (line.alarming) context.getColor(R.color.quick_expense) else line.color
            setColorStateList(R.id.row_bar, "setProgressTintList", ColorStateList.valueOf(color))
        }
    }

    private companion object {
        /** The heights, in dp, of what is around the lines and of one line. */
        const val HEAD = 60
        const val ROW = 40
        /** The width from which there is room for icons. */
        const val ROOMY = 230
    }
}

/** What is left of each budget. */
class BudgetsWidgetProvider : ListWidget(R.string.widget_budgets_name, R.string.widget_budgets_empty) {
    override fun lines(context: Context) = Figures(context).budgets.map {
        Line(it.row.getString("name"), null, it.left, it.amount, it.row.getInt("icon"), it.row.getInt("color"), full = it.ratio, alarming = it.over)
    }
}

/** The bills and income that are due next. */
class ComingWidgetProvider : ListWidget(R.string.widget_coming_name, R.string.widget_coming_empty) {
    override fun lines(context: Context) = Figures(context).coming.map { (row, until) ->
        Line(row.getString("name"), until, row.getString("show"), row.getString("show"), row.getInt("icon"), row.getInt("color"), good = row.getBoolean("income"))
    }
}
