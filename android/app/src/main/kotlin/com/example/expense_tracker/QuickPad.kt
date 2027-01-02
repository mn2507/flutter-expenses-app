package com.example.expense_tracker

import android.app.PendingIntent
import android.content.BroadcastReceiver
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
 * Until then they are kept encrypted, as they are in the app.
 */
object QuickInbox {
    private val prefs = SealedPrefs { it.getSharedPreferences("quick_inbox", Context.MODE_PRIVATE) }

    @Synchronized
    fun read(context: Context): JSONArray = prefs.read(context, "ops")?.let(::JSONArray) ?: JSONArray()

    private fun write(context: Context, ops: JSONArray) = prefs.write(context, "ops", ops.toString())

    @Synchronized
    fun append(context: Context, op: JSONObject) {
        // Written to disk before the tap is answered, so nothing shown as saved can be lost.
        write(context, read(context).put(op))
    }

    /** Drops the first [count] entries, which the app now has. */
    @Synchronized
    fun clear(context: Context, count: Int) {
        val ops = read(context)
        val rest = JSONArray()
        for (i in count until ops.length()) rest.put(ops.get(i))
        write(context, rest)
    }

    @Synchronized
    fun forget(context: Context) = prefs.clear(context)

    /** The entries still waiting, without the ones that were undone. */
    fun waiting(context: Context): List<JSONObject> {
        val ops = read(context).objects()
        val undone = ops.filter { it.getString("op") == "undo" }.map { it.getString("id") }.toSet()
        return ops.filter { it.getString("op") == "add" && it.getString("id") !in undone }
    }
}

/** What the app gives the widgets and [MoneyAlerts] to work with, see QuickEntry.updateWidgets. */
object WidgetData {
    private val prefs = SealedPrefs(HomeWidgetPlugin::getData)

    /** Null too when the phone can't read it just now. The widget then asks to open the app, which sends it again. */
    fun read(context: Context, key: String): JSONObject? = runCatching { prefs.read(context, key) }
        .onFailure { ProblemReports.report(it, "widgets.read") }.getOrNull()?.let(::JSONObject)

    fun update(context: Context, pad: String, alerts: String) {
        val hidden = MoneyAlerts.hides(context)
        prefs.write(context, "pad", pad)
        prefs.write(context, "alerts", alerts)
        prefs.tidy(context, only = setOf("pad", "alerts"))
        QuickPad.states.tidy(context)
        // Offers made before this was turned on still say how much and where.
        if (!hidden && MoneyAlerts.hides(context)) MoneyAlerts.dismiss(context)
    }

    /** Leaves nothing for whoever logs in next. */
    fun forget(context: Context) {
        MoneyAlerts.choose(context, emptySet())
        prefs.clear(context)
        QuickPad.states.clear(context)
        LockScreen.setButton(context, false)
        QuickInbox.forget(context)
    }
}

internal fun JSONArray?.strings(): List<String> = if (this == null) emptyList() else List(length()) { getString(it) }

internal fun JSONArray?.objects(): List<JSONObject> = if (this == null) emptyList() else List(length()) { getJSONObject(it) }

/** How money looks in one currency, as the app would write it. */
internal class Money(json: JSONObject) {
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
    private val config = WidgetData.read(context, "pad")
    private val state = JSONObject(runCatching { states.read(context, surface) }
        .onFailure { ProblemReports.report(it, "pad.read") }.getOrNull() ?: "{}")

    /** False until the app has been opened once. */
    val ready get() = config != null

    /** Whether what it shows now must not be in screenshots. */
    val isPrivate get() = config?.optBoolean(if (income) "privateIncome" else "privateEntries") == true

    private val money = config?.let { Money(it.getJSONObject("money")) }

    var income: Boolean
        get() = state.optBoolean("income")
        set(value) { state.put("income", value) }

    val typed: String get() = state.optString("typed")

    val amount: Long
        get() = (typed.toBigDecimalOrNull() ?: BigDecimal.ZERO).movePointRight(money?.decimals ?: 0).toLong()

    /** What was just saved here, for a short while. */
    val saved: JSONObject?
        get() = state.optJSONObject("saved")
            ?.takeIf { System.currentTimeMillis() - it.getLong("at") in 0..it.optLong("for", SAVED_MS) }

    /** How long what was just saved stays on show. */
    val savedFor get() = saved?.optLong("for", SAVED_MS) ?: 0

    private val categories get() = config?.optJSONArray(if (income) "income" else "expense").objects()
    private val repeats get() = config?.optJSONArray(if (income) "incomeRepeats" else "repeats").objects()

    /** The purchases made most often. */
    val usual get() = config?.optJSONArray("repeats").objects()
    private val allRepeats get() = listOf("repeats", "incomeRepeats").flatMap { config?.optJSONArray(it).objects() }

    /** The category that is open, showing what is inside it in place of all categories. */
    private val opened get() = categories.find { it.getString("id") == state.optString("open") }
    val isOpen get() = opened != null

    private val shown get() = opened?.inside() ?: categories

    private fun JSONObject.inside() = optJSONArray("subs").objects()

    private fun JSONObject.opens() = inside().size > 1 || optJSONArray("items").strings().isNotEmpty()

    private fun close() {
        state.remove("open")
        state.remove("picked")
    }

    /** Every category that can be tapped somewhere on the pad. */
    private fun find(id: String) = (categories + categories.flatMap { it.inside() }).find { it.getString("id") == id }

    /** The category the entry just saved is in, as it was offered here. */
    private val savedIn: JSONObject?
        get() {
            val entry = saved?.optJSONObject("entry") ?: return null
            val id = entry.getString("categoryId")
            val all = config?.optJSONArray(entry.getString("type")).objects()
            return all.find { it.getString("id") == id } ?: all.find { c -> c.inside().any { it.getString("id") == id } }
        }

    /** What that entry can still be moved to: whatever else is in its category's family. */
    private val narrower: List<JSONObject>
        get() = if (saved?.optBoolean("narrowed") != false) emptyList()
        else savedIn?.inside().orEmpty().filter { it.getString("id") != saved!!.getJSONObject("entry").getString("categoryId") }

    /**
     * What was bought, to pick from. When [discreet], only what everyone is
     * offered: the others were recorded before.
     */
    private fun items(discreet: Boolean): List<String> =
        (opened ?: savedIn)?.optJSONArray(if (discreet) "builtInItems" else "items").strings()

    private val picked: List<String>
        get() = if (isOpen) state.optJSONArray("picked").strings()
        else saved?.optJSONObject("entry")?.optJSONArray("items").objects().map { it.getString("name") }

    fun itemAt(place: Int, discreet: Boolean): String? = items(discreet).getOrNull(place)

    /** Where the app goes on with this entry, to add something that is not offered. */
    val moreItems: String
        get() {
            saved?.let { return "edit?id=" + it.getString("id") }
            val type = if (income) "income" else "expense"
            return "add?type=$type&amount=$typed&category=${Uri.encode(opened?.getString("id"))}" +
                picked.joinToString("") { "&item=" + Uri.encode(it) }
        }

    fun categoryAt(place: Int): String? = shown.getOrNull(place)?.getString("id")

    /** The category at [place], if holding it opens something. */
    fun openableAt(place: Int): String? =
        if (isOpen) null else categories.getOrNull(place)?.takeIf { it.opens() }?.getString("id")

    fun repeatAt(place: Int): String? = repeats.getOrNull(place)?.getString("source")

    fun reset(income: Boolean) {
        state.remove("typed")
        state.remove("saved")
        close()
        this.income = income
        store()
    }

    /** Handles one tap. Returns true when it saved an entry. */
    fun press(key: String): Boolean {
        if (!ready) return false
        val before = saved
        if (key != "undo" && !key.startsWith("repeat:") && !key.startsWith("sub:") && !key.startsWith("item:")) state.remove("saved")
        var added = false
        when {
            key.length == 1 -> type(key)
            key == "back" -> {
                state.put("typed", typed.dropLast(1))
                if (typed.isEmpty()) close()
            }
            key == "type" -> {
                income = !income
                close()
            }
            // "done" does this to the choices for an entry just saved.
            key == "close" || key == "done" -> close()
            key.startsWith("hold:") -> {
                val id = key.removePrefix("hold:")
                if (categories.any { it.getString("id") == id && it.opens() }) state.put("open", id)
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
                        .put("items", asItems(picked))
                    save(category.getString("name"), entry, money!!.show(amount))
                    state.getJSONObject("saved").put("entry", entry).put("narrowed", false)
                    if (hasItems) state.getJSONObject("saved").put("for", CHOOSING_MS)
                    state.remove("typed")
                    close()
                    income = false
                    added = true
                }
            }
            key.startsWith("sub:") -> {
                val category = narrower.find { it.getString("id") == key.removePrefix("sub:") }
                if (category != null) added = correct(before!!, category.getString("name"), narrowed = true) {
                    it.put("categoryId", category.getString("id"))
                }
            }
            key.startsWith("item:") -> {
                val name = key.removePrefix("item:")
                val now = if (name in picked) picked - name else picked + name
                if (isOpen) state.put("picked", JSONArray(now))
                else if (before?.optJSONObject("entry") != null) {
                    added = correct(before, before.getString("name"), before.getBoolean("narrowed")) { it.put("items", asItems(now)) }
                }
            }
            key.startsWith("repeat:") -> {
                val repeat = allRepeats.find { it.getString("source") == key.removePrefix("repeat:") }
                // A double tap adds it once.
                val again = before?.optString("source") == repeat?.optString("source") &&
                    before != null && System.currentTimeMillis() - before.getLong("at") < 1500
                if (repeat != null && !again) {
                    save(repeat.getString("name"), JSONObject(repeat.toString()).put("type", repeat.optString("type", "expense")), repeat.getString("show"))
                    added = true
                }
            }
        }
        store()
        return added
    }

    /** Whether there is something to pick for the entry just saved. */
    private val hasItems get() = savedIn?.optJSONArray("items").strings().isNotEmpty()

    private fun asItems(names: List<String>) = JSONArray(names.map { JSONObject().put("name", it).put("amount", 0) })

    /** Saves [saved] again with a [change] made to it, in place of what was saved. */
    private fun correct(saved: JSONObject, name: String, narrowed: Boolean, change: (JSONObject) -> Unit): Boolean {
        val entry = JSONObject(saved.getJSONObject("entry").toString())
        // The second half of a double tap on the category is not a choice.
        if (System.currentTimeMillis() - entry.getLong("time") < DOUBLE_TAP_MS) return false
        QuickInbox.append(context, JSONObject().put("op", "undo").put("id", saved.getString("id")))
        change(entry)
        save(name, entry, saved.getString("amount"), entry.getLong("time"))
        state.getJSONObject("saved").put("entry", entry).put("narrowed", narrowed).put("for", saved.optLong("for", SAVED_MS))
        return true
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

    // Losing a digit is better than stopping the app.
    private fun store() { runCatching { states.write(context, surface, state.toString()) }.onFailure { ProblemReports.report(it, "pad.store") } }

    fun forget() = states.remove(context, surface)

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
        val items = if (isOpen || (narrow && !typing)) items(discreet) else emptyList()
        val choosing = typing || narrower.isNotEmpty() || items.isNotEmpty()

        // Items take the place of the keys.
        views.setViewVisibility(R.id.pad_keys, if (items.isEmpty()) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.pad_items, if (items.isEmpty()) View.GONE else View.VISIBLE)
        for ((row, id) in ITEM_ROWS.withIndex()) {
            views.removeAllViews(id)
            if (items.isNotEmpty()) for (i in row * ITEM_COLUMNS until (row + 1) * ITEM_COLUMNS) {
                val name = items.getOrNull(i)
                views.addView(id, when {
                    name != null -> item(name, name in picked, click("item:$name"))
                    i == items.size -> item("+  " + context.getString(R.string.pad_new), false, open(moreItems))
                    else -> item(null, false, null)
                })
            }
        }
        views.setViewVisibility(R.id.pad_done, if (saved != null && items.isNotEmpty()) View.VISIBLE else View.GONE)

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
        views.setTextViewText(R.id.pad_narrow, context.getString(if (narrower.isEmpty()) R.string.pad_pick else R.string.pad_narrow))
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
            val shown = if (discreet) emptyList() else repeats.take(REPEATS)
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

    private fun item(name: String?, on: Boolean, tap: PendingIntent?) =
        RemoteViews(context.packageName, R.layout.quick_pad_item).apply {
            setViewVisibility(R.id.pad_item, if (name == null) View.INVISIBLE else View.VISIBLE)
            setTextViewText(R.id.pad_item, name ?: "")
            if (on) {
                setInt(R.id.pad_item, "setBackgroundResource", R.drawable.pad_item_on)
                setTextColor(R.id.pad_item, context.getColor(R.color.widget_on_accent))
            }
            if (tap != null) setOnClickPendingIntent(R.id.pad_item, tap)
        }

    private fun tile(name: String, icon: Int, color: Int, tap: PendingIntent?) =
        RemoteViews(context.packageName, R.layout.quick_pad_category).apply {
            setTextViewText(R.id.pad_category_name, name)
            if (icon != 0) setImageViewBitmap(R.id.pad_category_icon, icon(context, icon, color))
            if (tap != null) setOnClickPendingIntent(R.id.pad_category, tap)
        }

    companion object {
        /** What is typed, and what was just saved, on each surface. */
        internal val states = SealedPrefs { it.getSharedPreferences("quick_pad", Context.MODE_PRIVATE) }

        const val COLUMNS = 5
        const val LAST = 2 * COLUMNS - 1
        /** How many usual purchases fit in its row. */
        private const val REPEATS = 3
        const val SAVED_MS = 6000L
        /** Longer when there are items to pick, and again after each one. */
        private const val CHOOSING_MS = 10000L
        private const val DOUBLE_TAP_MS = 500
        const val ITEM_COLUMNS = 3
        val ITEM_ROWS = listOf(R.id.pad_items_0, R.id.pad_items_1, R.id.pad_items_2, R.id.pad_items_3)
        private const val MAX_DIGITS = 9
        private const val HIDDEN = "••••"

        /** The fixed keys, which look the same whatever is typed. */
        val KEYS = mapOf(
            R.id.pad_key_0 to "0", R.id.pad_key_1 to "1", R.id.pad_key_2 to "2", R.id.pad_key_3 to "3",
            R.id.pad_key_4 to "4", R.id.pad_key_5 to "5", R.id.pad_key_6 to "6", R.id.pad_key_7 to "7",
            R.id.pad_key_8 to "8", R.id.pad_key_9 to "9", R.id.pad_key_dot to ".", R.id.pad_key_back to "back",
            R.id.pad_type to "type", R.id.pad_undo to "undo", R.id.pad_done to "done",
        )

        /** Drawn once, as the pad is drawn again for every digit. */
        private val tiles = mutableMapOf<Pair<Int, Int>, Bitmap>()

        /** A category's rounded square, drawn with the icon font the app itself uses. */
        fun icon(context: Context, icon: Int, color: Int): Bitmap = tiles.getOrPut(icon to color) { drawTile(context, icon, color) }

        private fun drawTile(context: Context, icon: Int, color: Int): Bitmap {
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

        private var font: Typeface? = null

        private fun iconFont(context: Context): Typeface? =
            font ?: Typeface.createFromAsset(context.assets, "flutter_assets/fonts/MaterialIcons-Regular.otf").also { font = it }
    }
}

/** Taps on a widget's keys. They are answered here, without opening the app. */
class QuickPadReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val widget = intent.getIntExtra("widget", 0)
        // Without a key it is only time to draw them again: see redrawLater, or the clock was changed.
        val key = intent.getStringExtra("key") ?: return redrawWidgets(context)
        val added = QuickPad(context, "$widget").press(key)
        // A digit only changes this widget. The others show the same totals.
        if (added || key == "undo") redrawWidgets(context) else redrawWidgets(context, widget)
        // Take the "saved" line away again. If the phone stops the app before
        // that, the next refresh of the widget does it.
        if (QuickPad(context, "$widget").saved != null) {
            val app = context.applicationContext
            Handler(Looper.getMainLooper()).postDelayed({ redrawWidgets(app, widget) }, QuickPad(context, "$widget").savedFor + 100)
        }
    }

    companion object {
        fun redraw(context: Context): PendingIntent = PendingIntent.getBroadcast(
            context, 0, Intent(context, QuickPadReceiver::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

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
