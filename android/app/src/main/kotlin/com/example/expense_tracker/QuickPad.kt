package com.example.expense_tracker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import java.math.BigDecimal
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

/**
 * Entries made on a widget or on the panel, waiting for the app.
 *
 * The app's database has one writer, the app itself. So nothing here touches
 * it: entries are added to this list, and the app moves them into the database
 * when it is next opened (importWidgetEntries in lib/state/actions.dart).
 */
object QuickInbox {
    private fun prefs(context: Context) = context.getSharedPreferences("quick_inbox", Context.MODE_PRIVATE)

    @Synchronized
    fun read(context: Context) = JSONArray(prefs(context).getString("ops", null) ?: "[]")

    @Synchronized
    fun append(context: Context, op: JSONObject) {
        // Written to disk before the tap is answered, so nothing shown as saved can be lost.
        prefs(context).edit().putString("ops", read(context).put(op).toString()).commit()
    }

    /** Drops the first [count] entries, which the app now has. */
    @Synchronized
    fun clear(context: Context, count: Int) {
        val ops = read(context)
        val rest = JSONArray()
        for (i in count until ops.length()) rest.put(ops.get(i))
        prefs(context).edit().putString("ops", rest.toString()).commit()
    }

    /** The entries still waiting, without the ones that were undone. */
    fun waiting(context: Context): List<JSONObject> {
        val ops = read(context).objects()
        val undone = ops.filter { it.getString("op") == "undo" }.map { it.getString("id") }.toSet()
        return ops.filter { it.getString("op") == "add" && it.getString("id") !in undone }
    }
}

private fun JSONArray?.objects(): List<JSONObject> = if (this == null) emptyList() else List(length()) { getJSONObject(it) }

/** How money looks in one currency, as the app would write it. */
private class Money(json: JSONObject) {
    val decimals = json.getInt("decimals")
    val prefix: String = json.getString("prefix")
    val suffix: String = json.getString("suffix")

    fun show(minor: Long): String {
        val number = NumberFormat.getNumberInstance().apply {
            minimumFractionDigits = decimals
            maximumFractionDigits = decimals
        }
        return prefix + number.format(BigDecimal.valueOf(minor, decimals)) + suffix
    }
}

/**
 * The number pad. Its state is kept for each place it is shown in ([surface]:
 * a widget's id, or the panel) so that it survives the process being stopped.
 */
class QuickPad(private val context: Context, private val surface: String) {
    private val prefs = context.getSharedPreferences("quick_pad", Context.MODE_PRIVATE)
    private val config = HomeWidgetPlugin.getData(context).getString("pad", null)?.let(::JSONObject)
    private val state = JSONObject(prefs.getString(surface, null) ?: "{}")

    /** False until the app has been opened once. */
    val ready get() = config != null

    private val money = config?.let { Money(it.getJSONObject("money")) }

    var income: Boolean
        get() = state.optBoolean("income")
        set(value) { state.put("income", value) }

    val typed: String get() = state.optString("typed")

    val amount: Long
        get() = (typed.toBigDecimalOrNull() ?: BigDecimal.ZERO).movePointRight(money?.decimals ?: 0).toLong()

    /** What was just saved here, for a short while. */
    val saved: JSONObject?
        get() = state.optJSONObject("saved")?.takeIf { System.currentTimeMillis() - it.getLong("at") in 0..SAVED_MS }

    private val categories get() = config?.optJSONArray(if (income) "income" else "expense").objects()
    private val repeats get() = config?.optJSONArray("repeats").objects()

    /** The category that is open, showing what is inside it in place of all categories. */
    private val opened get() = categories.find { it.getString("id") == state.optString("open") }
    val isOpen get() = opened != null

    private val shown get() = opened?.inside() ?: categories

    private fun JSONObject.inside() = optJSONArray("subs").objects()

    /** Every category that can be tapped somewhere on the pad. */
    private fun find(id: String) = (categories + categories.flatMap { it.inside() }).find { it.getString("id") == id }

    /** What the entry just saved can be narrowed down to: whatever else is in its category's family. */
    private val narrower: List<JSONObject>
        get() {
            val entry = saved?.optJSONObject("entry") ?: return emptyList()
            val id = entry.getString("categoryId")
            val kind = config?.optJSONArray(entry.getString("type")).objects()
            return kind.map { it.inside() }.find { family -> family.any { it.getString("id") == id } }.orEmpty()
                .filter { it.getString("id") != id }
        }

    fun categoryAt(place: Int): String? = shown.getOrNull(place)?.getString("id")

    /** The category at [place], if holding it opens something. */
    fun openableAt(place: Int): String? =
        if (isOpen) null else categories.getOrNull(place)?.takeIf { it.inside().isNotEmpty() }?.getString("id")

    fun repeatAt(place: Int): String? = repeats.getOrNull(place)?.getString("source")

    fun reset(income: Boolean) {
        state.remove("typed")
        state.remove("saved")
        state.remove("open")
        this.income = income
        store()
    }

    /** Handles one tap. Returns true when it saved an entry. */
    fun press(key: String): Boolean {
        if (!ready) return false
        val before = saved
        if (key != "undo" && !key.startsWith("repeat:") && !key.startsWith("sub:")) state.remove("saved")
        var added = false
        when {
            key.length == 1 -> type(key)
            key == "back" -> {
                state.put("typed", typed.dropLast(1))
                if (typed.isEmpty()) state.remove("open")
            }
            key == "type" -> {
                income = !income
                state.remove("open")
            }
            key == "close" -> state.remove("open")
            key.startsWith("hold:") -> {
                val id = key.removePrefix("hold:")
                if (categories.any { it.getString("id") == id && it.inside().isNotEmpty() }) state.put("open", id)
            }
            key == "undo" -> before?.let {
                QuickInbox.append(context, JSONObject().put("op", "undo").put("id", it.getString("id")))
                state.remove("saved")
            }
            key.startsWith("cat:") -> {
                val category = find(key.removePrefix("cat:"))
                if (category != null && amount > 0) {
                    val base = Math.round(amount * config!!.getDouble("toBase"))
                    val entry = JSONObject()
                        .put("type", if (income) "income" else "expense")
                        .put("amount", amount)
                        .put("currency", config.getString("currency"))
                        .put("accountId", config.optString("accountId"))
                        .put("categoryId", category.getString("id"))
                        .put("base", base)
                    save(category.getString("name"), entry, money!!.show(amount))
                    state.getJSONObject("saved").put("entry", entry)
                    state.remove("typed")
                    state.remove("open")
                    income = false
                    added = true
                }
            }
            key.startsWith("sub:") -> {
                val category = narrower.find { it.getString("id") == key.removePrefix("sub:") }
                // The second half of a double tap on the category is not a choice.
                if (category != null && System.currentTimeMillis() - before!!.getLong("at") > DOUBLE_TAP_MS) {
                    QuickInbox.append(context, JSONObject().put("op", "undo").put("id", before.getString("id")))
                    val entry = JSONObject(before.getJSONObject("entry").toString()).put("categoryId", category.getString("id"))
                    save(category.getString("name"), entry, before.getString("amount"), entry.getLong("time"))
                    added = true
                }
            }
            key.startsWith("repeat:") -> {
                val repeat = repeats.find { it.getString("source") == key.removePrefix("repeat:") }
                // A double tap adds it once.
                val again = before?.optString("source") == repeat?.optString("source") &&
                    before != null && System.currentTimeMillis() - before.getLong("at") < 1500
                if (repeat != null && !again) {
                    save(repeat.getString("name"), JSONObject(repeat.toString()).put("type", "expense"), repeat.getString("show"))
                    added = true
                }
            }
        }
        store()
        return added
    }

    private fun type(key: String) {
        val point = typed.indexOf('.')
        val next = when {
            key == "." -> if (point >= 0 || money!!.decimals == 0) return else typed.ifEmpty { "0" } + "."
            point >= 0 && typed.length - point > money!!.decimals -> return
            point < 0 && typed.length >= MAX_DIGITS -> return
            typed == "0" -> key
            else -> typed + key
        }
        state.put("typed", next)
    }

    private fun save(name: String, entry: JSONObject, shown: String, time: Long = System.currentTimeMillis()) {
        val id = UUID.randomUUID().toString()
        val now = System.currentTimeMillis()
        QuickInbox.append(context, entry.put("op", "add").put("id", id).put("time", time))
        state.put("saved", JSONObject().put("id", id).put("at", now).put("name", name).put("amount", shown)
            .put("source", entry.optString("source")))
    }

    private fun store() = prefs.edit().putString(surface, state.toString()).apply()

    fun forget() = prefs.edit().remove(surface).apply()

    /** Today's and this month's spending: what the app last knew, plus what is still waiting for it. */
    fun totals(discreet: Boolean = false): Pair<String, String> {
        val config = config ?: return "–" to "–"
        if (discreet || config.getBoolean("hide")) return HIDDEN to HIDDEN
        val day = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        val now = day.format(Date())
        val known = config.getString("day")
        // Once the day or month the app knew about is over, its figure starts again from zero.
        val monthEnd = config.getString("monthEnd")
        var today = if (known == now) config.getLong("today") else 0
        var month = if (now < monthEnd) config.getLong("month") else 0
        for (e in QuickInbox.waiting(context)) {
            if (e.getString("type") != "expense") continue
            val on = day.format(Date(e.getLong("time")))
            if (on == now) today += e.getLong("base")
            if ((on < monthEnd) == (now < monthEnd)) month += e.getLong("base")
        }
        val base = Money(config.getJSONObject("base"))
        return base.show(today) to base.show(month)
    }

    /**
     * Draws the pad. [click] says what a tap on a key does. [open] opens the
     * app. With [discreet] the totals and past purchases are left out, for when
     * the phone is locked. With [narrow] an entry just saved can still be moved
     * into a subcategory. A widget does that because the home screen keeps
     * pressing and holding for itself, to move the widget.
     */
    fun views(
        click: (String) -> PendingIntent?,
        open: (String) -> PendingIntent?,
        discreet: Boolean = false,
        narrow: Boolean = false,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.quick_pad)
        val saved = saved
        val typing = amount > 0 || typed.isNotEmpty()
        val narrower = if (narrow && !typing) narrower else emptyList()
        val choosing = typing || narrower.isNotEmpty()

        views.setViewVisibility(R.id.pad_type, if (saved == null) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.pad_undo, if (saved == null) View.GONE else View.VISIBLE)
        views.setTextViewText(R.id.pad_type, context.getString(if (income) R.string.pad_income else R.string.pad_expense) + "  ⇄")
        views.setContentDescription(R.id.pad_type, context.getString(R.string.pad_type_hint))
        views.setTextViewText(
            R.id.pad_amount,
            when {
                !ready -> context.getString(R.string.pad_setup)
                saved != null -> context.getString(R.string.pad_saved, saved.getString("amount"), saved.getString("name"))
                else -> money!!.prefix + typed.ifEmpty { "0" } + money.suffix
            },
        )
        val color = when {
            saved != null || (income && typing) -> R.color.widget_income
            typing -> R.color.widget_text
            else -> R.color.widget_text_muted
        }
        // A color named by its resource follows a switch to dark mode by itself.
        if (Build.VERSION.SDK_INT >= 31) views.setColor(R.id.pad_amount, "setTextColor", color)
        else views.setTextColor(R.id.pad_amount, context.getColor(color))

        views.setViewVisibility(R.id.pad_idle, if (choosing) View.GONE else View.VISIBLE)
        views.setViewVisibility(R.id.pad_categories, if (choosing) View.VISIBLE else View.GONE)
        // One row of choices leaves room to say what they are for.
        val oneRow = !typing && narrower.size <= COLUMNS
        views.setViewVisibility(R.id.pad_narrow, if (oneRow) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.pad_row_1, if (oneRow) View.GONE else View.VISIBLE)
        if (choosing) {
            val choices = if (typing) shown else narrower
            for ((row, id) in listOf(R.id.pad_row_0, R.id.pad_row_1).withIndex()) {
                views.removeAllViews(id)
                for (i in row * COLUMNS until (row + 1) * COLUMNS) {
                    val category = choices.getOrNull(i)
                    if (typing && i == LAST && isOpen) {
                        views.addView(id, tile(context.getString(R.string.pad_all), config!!.getInt("moreIcon"),
                            context.getColor(R.color.widget_text_muted), click("close")))
                    } else if (typing && i == LAST) {
                        // The last place leads to everything else, in the app.
                        val type = if (income) "income" else "expense"
                        views.addView(id, tile(context.getString(R.string.pad_more), config!!.getInt("moreIcon"),
                            context.getColor(R.color.widget_text_muted), open("add?type=$type&amount=$typed")))
                    } else if (category != null) {
                        views.addView(id, tile(category.getString("name"), category.getInt("icon"),
                            category.getInt("color"), click((if (typing) "cat:" else "sub:") + category.getString("id"))))
                    } else {
                        views.addView(id, tile("", 0, 0, null))
                    }
                }
            }
        } else {
            val (today, month) = totals()
            val shown = if (discreet) emptyList() else repeats
            views.setTextViewText(R.id.pad_today, if (discreet) "" else context.getString(R.string.pad_today, today, month))
            views.setViewVisibility(R.id.pad_repeats, if (shown.isEmpty()) View.GONE else View.VISIBLE)
            views.setViewVisibility(R.id.pad_hint, if (shown.isEmpty()) View.VISIBLE else View.GONE)
            views.removeAllViews(R.id.pad_repeats)
            for (r in shown) {
                views.addView(R.id.pad_repeats, RemoteViews(context.packageName, R.layout.quick_pad_repeat).apply {
                    setTextViewText(R.id.pad_repeat_name, r.getString("name"))
                    setTextViewText(R.id.pad_repeat_amount, r.getString("show"))
                    setOnClickPendingIntent(R.id.pad_repeat, click("repeat:" + r.getString("source")))
                })
            }
            views.setOnClickPendingIntent(R.id.pad_scan, open("scan"))
            views.setOnClickPendingIntent(R.id.pad_split, open("split"))
        }

        if (money?.decimals == 0) views.setTextViewText(R.id.pad_key_dot, "")
        if (ready) {
            for ((id, key) in KEYS) views.setOnClickPendingIntent(id, click(key))
        } else {
            views.setOnClickPendingIntent(android.R.id.background, open("add?type=expense"))
        }
        return views
    }

    private fun tile(name: String, icon: Int, color: Int, tap: PendingIntent?) =
        RemoteViews(context.packageName, R.layout.quick_pad_category).apply {
            setTextViewText(R.id.pad_category_name, name)
            if (icon != 0) setImageViewBitmap(R.id.pad_category_icon, tiles.getOrPut(icon to color) { drawTile(icon, color) })
            if (tap != null) setOnClickPendingIntent(R.id.pad_category, tap)
        }

    /** A category's rounded square, drawn with the icon font the app itself uses. */
    private fun drawTile(icon: Int, color: Int): Bitmap {
        val size = (38 * context.resources.displayMetrics.density).toInt()
        return Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888).also { bitmap ->
            val canvas = Canvas(bitmap)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            paint.color = color
            canvas.drawRoundRect(0f, 0f, size.toFloat(), size.toFloat(), size * 0.34f, size * 0.34f, paint)
            paint.color = android.graphics.Color.WHITE
            paint.typeface = iconFont(context)
            paint.textAlign = Paint.Align.CENTER
            paint.textSize = size * 0.56f
            val middle = size / 2f - (paint.ascent() + paint.descent()) / 2
            canvas.drawText(String(Character.toChars(icon)), size / 2f, middle, paint)
        }
    }

    companion object {
        const val COLUMNS = 5
        const val LAST = 2 * COLUMNS - 1
        const val SAVED_MS = 6000L
        private const val DOUBLE_TAP_MS = 500
        private const val MAX_DIGITS = 9
        private const val HIDDEN = "••••"

        /** The fixed keys, which look the same whatever is typed. */
        val KEYS = mapOf(
            R.id.pad_key_0 to "0", R.id.pad_key_1 to "1", R.id.pad_key_2 to "2", R.id.pad_key_3 to "3",
            R.id.pad_key_4 to "4", R.id.pad_key_5 to "5", R.id.pad_key_6 to "6", R.id.pad_key_7 to "7",
            R.id.pad_key_8 to "8", R.id.pad_key_9 to "9", R.id.pad_key_dot to ".", R.id.pad_key_back to "back",
            R.id.pad_type to "type", R.id.pad_undo to "undo",
        )

        /** Drawn once, as the pad is drawn again for every digit. */
        private val tiles = mutableMapOf<Pair<Int, Int>, Bitmap>()

        private var font: Typeface? = null

        private fun iconFont(context: Context): Typeface? =
            font ?: Typeface.createFromAsset(context.assets, "flutter_assets/fonts/MaterialIcons-Regular.otf").also { font = it }
    }
}

/** Taps on a widget's keys. They are answered here, without opening the app. */
class QuickPadReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val widget = intent.getIntExtra("widget", 0)
        val key = intent.getStringExtra("key") ?: return
        val added = QuickPad(context, "$widget").press(key)
        // A digit only changes this widget. The others show the same totals.
        if (added || key == "undo") redrawWidgets(context) else redrawWidgets(context, widget)
        // Take the "saved" line away again. If the phone stops the app before
        // that, the next refresh of the widget does it.
        if (QuickPad(context, "$widget").saved != null) {
            val app = context.applicationContext
            Handler(Looper.getMainLooper()).postDelayed({ redrawWidgets(app, widget) }, QuickPad.SAVED_MS + 100)
        }
    }

    companion object {
        fun tap(context: Context, widget: Int, key: String): PendingIntent {
            val intent = Intent(context, QuickPadReceiver::class.java)
                .setData(Uri.fromParts("pad", "$widget/$key", null))
                .putExtra("widget", widget)
                .putExtra("key", key)
                // Someone is waiting for the digit to appear.
                .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
            return PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
    }
}

/** Draws the quick add widgets again, or [only] one of them. */
fun redrawWidgets(context: Context, only: Int? = null) {
    val manager = AppWidgetManager.getInstance(context)
    val ids = if (only != null) intArrayOf(only)
    else manager.getAppWidgetIds(ComponentName(context, QuickAddWidgetProvider::class.java))
    QuickAddWidgetProvider().onUpdate(context, manager, ids, HomeWidgetPlugin.getData(context))
}
