package com.example.expense_tracker

import android.app.AlarmManager
import android.app.KeyguardManager
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import es.antonborri.home_widget.HomeWidgetPlugin
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.TimeUnit
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "w412dp-h915dp-xhdpi", application = android.app.Application::class)
class QuickPadTest {
    private val context: Context get() = RuntimeEnvironment.getApplication()
    private val pad get() = QuickPad(context, "test")
    private val inbox get() = QuickInbox.waiting(context)

    private fun press(vararg keys: String) = keys.forEach { pad.press(it) }

    /** What the app would have sent (AppActions.quickPad). */
    private fun setUpPad(currency: String = "USD", decimals: Int = 2, day: String = today(), monthEnd: String = "9999-01-01") {
        val plain = { id: String, name: String -> """{"id":"$id","name":"$name","icon":57946,"color":-65536}""" }
        val category = { id: String, name: String -> plain(id, name).dropLast(1) + ""","subs":[]}""" }
        val food = plain("food", "Food").dropLast(1) +
            ""","subs":[${plain("food", "Food")},${plain("cafe", "Coffee")},${plain("bar", "Bars")}],
              "items":["Durian","Lunch","Dinner"],"builtInItems":["Lunch","Dinner"]}"""
        val money = """{"decimals":$decimals,"prefix":"$","suffix":""}"""
        val json = """{"currency":"$currency","accountId":"acc","money":$money,"base":$money,"toBase":2.0,
            "hide":false,"day":"$day","today":1000,"month":5000,"monthEnd":"$monthEnd","moreIcon":57946,
            "expense":[$food,${category("bus", "Bus")}],"income":[${category("pay", "Salary")}],
            "repeats":[{"source":"t1","name":"Coffee","show":"$4.50","amount":450,"currency":"USD","accountId":"acc",
              "accountAmount":450,"categoryId":"food","payee":"Coffee","tags":["work"],"base":450}],
            "incomeRepeats":[{"source":"s1","type":"income","name":"Salary","show":"$4,500.00","amount":450000,"currency":"USD",
              "accountId":"acc","accountAmount":450000,"categoryId":"pay","payee":"","tags":[],"base":450000}]}"""
        HomeWidgetPlugin.getData(context).edit().putString("pad", json).commit()
    }

    private fun today() = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

    @Before
    fun prepare() {
        SealedPrefs.sealer = FakeSealer
        setUpPad()
    }

    @Test
    fun `typing an amount and tapping a category saves it`() {
        press("1", "2", ".", "5", "cat:bus")

        val entry = inbox.single()
        assertEquals(1250, entry.getInt("amount"))
        assertEquals("bus", entry.getString("categoryId"))
        assertEquals("expense", entry.getString("type"))
        assertEquals("acc", entry.getString("accountId"))
        assertEquals(2500, entry.getInt("base"))
        assertEquals("", pad.typed)
        assertEquals("$12.50", pad.saved!!.getString("amount"))
    }

    @Test
    fun `income goes on an income category, and the pad is back on expenses after`() {
        press("type", "9", "cat:food")
        assertTrue(inbox.isEmpty())

        press("cat:pay")
        assertEquals("income", inbox.single().getString("type"))
        assertFalse(pad.income)
    }

    @Test
    fun `usual income is added again as income, with one tap`() {
        press("type")
        assertEquals("s1", pad.repeatAt(0))

        press("repeat:s1")
        assertEquals("income", inbox.single().getString("type"))
        assertEquals(450000, inbox.single().getInt("amount"))
        assertEquals("$10.00" to "$50.00", pad.totals())
    }

    @Test
    fun `holding a category opens what is inside it`() {
        press("8", "hold:bus")
        assertFalse(pad.isOpen)

        press("hold:food")
        assertEquals(listOf("Food", "Coffee", "Bars", "All"), show().tiles())
        press("close")
        assertEquals(listOf("Food", "Bus", "More"), show().tiles())

        press("hold:food", "cat:cafe")
        assertEquals("cafe", inbox.single().getString("categoryId"))
        press("8")
        assertEquals(listOf("Food", "Bus", "More"), show().tiles())
    }

    @Test
    fun `an entry just saved on a widget can be moved into a subcategory`() {
        press("8", "cat:food", "sub:cafe")
        assertEquals("a double tap changes nothing", "food", inbox.single().getString("categoryId"))
        assertEquals(listOf("Coffee", "Bars"), show(narrow = true).tiles())
        assertTrue(show().tiles().isEmpty())
        val time = inbox.single().getLong("time")

        Thread.sleep(600)
        press("sub:cafe")
        val entry = inbox.single()
        assertEquals("cafe", entry.getString("categoryId"))
        assertEquals(800, entry.getInt("amount"))
        assertEquals(time, entry.getLong("time"))
        assertEquals("$26.00", pad.totals().first)
        assertTrue(show(narrow = true).tiles().isEmpty())
        assertTrue(entry.itemNames().isEmpty())

        press("undo")
        assertTrue(inbox.isEmpty())
    }

    /** The items on offer, "New" included. */
    private fun View.items(): List<String> =
        if (findViewById<View>(R.id.pad_items).visibility != View.VISIBLE) emptyList()
        else QuickPad.ITEM_ROWS.flatMap { findViewById<View>(it).texts() }

    private fun JSONObject.itemNames() = getJSONArray("items").let { a -> List(a.length()) { a.getJSONObject(it).getString("name") } }

    @Test
    fun `items picked while a category is held are saved with it`() {
        press("8", "hold:food")
        assertEquals(listOf("Durian", "Lunch", "Dinner", "+  New"), show().items())
        press("item:Durian", "item:Lunch", "item:Durian", "item:Dinner")
        assertEquals("add?type=expense&amount=8&category=food&item=Lunch&item=Dinner", pad.moreItems)
        press("cat:cafe")
        assertEquals(listOf("Lunch", "Dinner"), inbox.single().itemNames())

        press("8", "cat:food")
        assertTrue(inbox.last().itemNames().isEmpty())
    }

    @Test
    fun `items can be added to an entry just saved on a widget`() {
        press("8", "cat:food")
        assertTrue(show().items().isEmpty())
        Thread.sleep(600)
        press("item:Lunch", "sub:cafe", "item:Durian")

        val entry = inbox.single()
        assertEquals("cafe" to listOf("Lunch", "Durian"), entry.getString("categoryId") to entry.itemNames())
        assertEquals("edit?id=" + entry.getString("id"), pad.moreItems)
        assertTrue(show(narrow = true).tiles().isEmpty())

        press("done")
        assertTrue(show(narrow = true).items().isEmpty())
        assertEquals(1, inbox.size)
    }

    @Test
    fun `a locked phone offers only the items everyone gets`() {
        press("8", "hold:food")
        assertEquals(listOf("Lunch", "Dinner", "+  New"), show(discreet = true).items())
    }

    @Test
    fun `a category with nothing inside offers nothing more once saved`() {
        press("8", "cat:bus")
        assertTrue(show(narrow = true).tiles().isEmpty())
    }

    @Test
    fun `nothing is saved without an amount`() {
        press("cat:food", "0", "cat:food", ".", "cat:food")
        assertTrue(inbox.isEmpty())
    }

    @Test
    fun `only amounts that make sense can be typed`() {
        press("0", "0", "7", ".", ".", "1", "2", "3")
        assertEquals("7.12", pad.typed)
        press("back", "back", "back", "back", "back")
        assertEquals("", pad.typed)
        press("1", "2", "3", "4", "5", "6", "7", "8", "9", "1", "2")
        assertEquals("123456789", pad.typed)
    }

    @Test
    fun `a currency without cents has no decimal point`() {
        setUpPad(currency = "JPY", decimals = 0)
        press("5", ".", "0", "0", "cat:food")
        assertEquals(500, inbox.single().getInt("amount"))
    }

    @Test
    fun `undo takes back the last entry, also once the app has it`() {
        press("5", "cat:food", "undo")
        assertTrue(inbox.isEmpty())

        press("6", "cat:food")
        QuickInbox.clear(context, QuickInbox.read(context).length())
        press("undo")
        assertEquals("undo", QuickInbox.read(context).getJSONObject(0).getString("op"))
    }

    @Test
    fun `a double tap on a usual purchase adds it once`() {
        press("repeat:t1", "repeat:t1")

        val entry = inbox.single()
        assertEquals(450, entry.getInt("amount"))
        assertEquals("Coffee", entry.getString("payee"))
        assertEquals("work", entry.getJSONArray("tags").getString(0))
    }

    @Test
    fun `entries added while the app takes over the earlier ones are kept`() {
        press("1", "cat:food", "2", "cat:food")
        val taken = QuickInbox.read(context).length()
        press("3", "cat:food")
        QuickInbox.clear(context, taken)

        assertEquals(300, inbox.single().getInt("amount"))
    }

    @Test
    fun `totals include what the app has not seen yet and start over with the day and month`() {
        press("1", "cat:food")
        assertEquals("$12.00" to "$52.00", pad.totals())

        setUpPad(day = "2020-01-31", monthEnd = "2020-02-01")
        assertEquals("$2.00" to "$2.00", pad.totals())
    }

    private fun show(discreet: Boolean = false, narrow: Boolean = false): View =
        pad.views(click = { null }, open = { null }, discreet = discreet, narrow = narrow).apply(context, FrameLayout(context))

    /** The names of the categories on offer. */
    private fun View.tiles(): List<String> =
        if (findViewById<View>(R.id.pad_categories).visibility != View.VISIBLE) emptyList()
        else listOf(R.id.pad_row_0, R.id.pad_row_1).flatMap { findViewById<View>(it).texts() }.filter { it.isNotEmpty() }

    private fun View.texts(): List<String> = when {
        visibility != View.VISIBLE -> emptyList()
        this is ViewGroup -> (0 until childCount).flatMap { getChildAt(it).texts() }
        this is TextView -> listOf(text.toString())
        else -> emptyList()
    }

    @Test
    fun `a locked phone shows no totals and no past purchases`() {
        assertTrue(show().texts().any { it.contains("$10.00") })
        assertTrue("Coffee" in show().texts())

        val locked = show(discreet = true).texts()
        assertFalse(locked.any { it.contains("$10.00") || it == "Coffee" })
    }

    @Test
    fun `a key on the widget is answered without opening the app`() {
        val manager = AppWidgetManager.getInstance(context)
        val id = shadowOf(manager).createWidget(QuickAddWidgetProvider::class.java, R.layout.quick_pad)
        val key = QuickPadReceiver.tap(context, id, "7")
        val category = QuickPadReceiver.tap(context, id, "cat:food")
        key.send()
        category.send()
        shadowOf(Looper.getMainLooper()).idle()

        assertEquals(700, inbox.single().getInt("amount"))
        assertTrue(shadowOf(RuntimeEnvironment.getApplication()).nextStartedActivity == null)
    }

    @Test
    @Config(sdk = [30])
    fun `a widget one row tall fits its totals and buttons`() {
        val manager = AppWidgetManager.getInstance(context)
        val id = shadowOf(manager).createWidget(QuickAddWidgetProvider::class.java, R.layout.quick_pad)
        manager.updateAppWidgetOptions(id, Bundle().apply { putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 100) })
        redrawWidgets(context)

        val widget = shadowOf(manager).getViewFor(id)
        val width = View.MeasureSpec.makeMeasureSpec(500, View.MeasureSpec.EXACTLY)
        widget.measure(width, View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
        assertTrue(widget.measuredHeight <= 100 * context.resources.displayMetrics.density)
        assertTrue(widget.texts().any { it.contains("$10.00") })

        // Made taller, it shows the totals in full instead of in one line.
        manager.updateAppWidgetOptions(id, Bundle().apply { putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 160) })
        redrawWidgets(context)
        assertEquals(View.GONE, shadowOf(manager).getViewFor(id).findViewById<View>(R.id.widget_line).visibility)
        assertTrue("$10.00" in shadowOf(manager).getViewFor(id).texts())
    }

    @Test
    fun `the panel saves over a locked screen and closes by itself`() {
        shadowOf(context.getSystemService(KeyguardManager::class.java)).setKeyguardLocked(true)
        val controller = Robolectric.buildActivity(QuickPadActivity::class.java, QuickPadActivity.intent(context)).setup()
        val panel = controller.get()
        panel.findViewById<View>(R.id.pad_key_4).performClick()
        panel.findViewById<ViewGroup>(R.id.pad_row_0).getChildAt(1).performClick()

        assertEquals("bus", inbox.single().getString("categoryId"))
        assertFalse(panel.isFinishing)
        shadowOf(Looper.getMainLooper()).idleFor(2, TimeUnit.SECONDS)
        assertTrue(panel.isFinishing)
    }

    @Test
    fun `holding a category on the panel leads to its subcategories`() {
        val panel = Robolectric.buildActivity(QuickPadActivity::class.java, QuickPadActivity.intent(context)).setup().get()
        fun place(i: Int) = panel.findViewById<ViewGroup>(if (i < 5) R.id.pad_row_0 else R.id.pad_row_1).getChildAt(i % 5)
        panel.findViewById<View>(R.id.pad_key_4).performClick()
        assertFalse(place(1).performLongClick())
        assertTrue(place(0).performLongClick())
        place(9).performClick()
        assertEquals("Bus", place(1).texts().single())

        place(0).performLongClick()
        panel.findViewById<ViewGroup>(R.id.pad_items_0).getChildAt(1).performClick()
        place(1).performClick()
        assertEquals(listOf("Lunch"), inbox.single().itemNames())
        assertEquals("cafe", inbox.single().getString("categoryId"))
    }

    @Test
    fun `the panel left open hides the totals once the phone is locked`() {
        val controller = Robolectric.buildActivity(QuickPadActivity::class.java, QuickPadActivity.intent(context)).setup()
        val content = controller.get().findViewById<View>(android.R.id.content)
        assertTrue(content.texts().any { it.contains("$10.00") })

        controller.pause().stop()
        shadowOf(context.getSystemService(KeyguardManager::class.java)).setKeyguardLocked(true)
        controller.restart().start().resume()
        assertFalse(content.texts().any { it.contains("$10.00") || it == "Coffee" })
    }

    @Test
    @Config(sdk = [30])
    fun `a widget on the lock screen shows no totals`() {
        val manager = AppWidgetManager.getInstance(context)
        val id = shadowOf(manager).createWidget(QuickAddWidgetProvider::class.java, R.layout.quick_pad)
        for (height in listOf(100, 160, 200, 400)) {
            manager.updateAppWidgetOptions(id, Bundle().apply {
                putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, height)
                putInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY, AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD)
            })
            redrawWidgets(context)
            assertFalse(shadowOf(manager).getViewFor(id).texts().any { it.contains("$10.00") || it == "Coffee" })
        }
    }

    @Test
    fun `more opens the app with the amount already typed`() {
        val panel = Robolectric.buildActivity(QuickPadActivity::class.java, QuickPadActivity.intent(context)).setup().get()
        panel.findViewById<View>(R.id.pad_key_4).performClick()
        panel.findViewById<ViewGroup>(R.id.pad_row_1).getChildAt(4).performClick()

        val started: Intent = shadowOf(RuntimeEnvironment.getApplication()).nextStartedActivity
        assertEquals("expensetracker://add?type=expense&amount=4", started.dataString)
        assertTrue(panel.isFinishing)
    }

    @Test
    fun `before the app was ever opened the pad says so and saves nothing`() {
        HomeWidgetPlugin.getData(context).edit().clear().commit()
        press("1", "cat:food")

        assertTrue(QuickInbox.read(context).length() == 0)
        assertTrue(context.getString(R.string.pad_setup) in show().texts())
    }

    /** The one time the widgets are drawn again by themselves. It must never wake the phone. */
    private fun nextRedraw(): Long {
        val alarm = shadowOf(context.getSystemService(AlarmManager::class.java)).scheduledAlarms.single()
        assertEquals(AlarmManager.RTC, alarm.type)
        return alarm.triggerAtMs
    }

    @Test
    fun `widgets are drawn again at midnight, or once what was saved has been shown`() {
        val id = shadowOf(AppWidgetManager.getInstance(context)).createWidget(QuickAddWidgetProvider::class.java, R.layout.quick_pad)
        redrawWidgets(context, id)
        assertEquals("00:00:01", SimpleDateFormat("HH:mm:ss", Locale.US).format(Date(nextRedraw())))
        assertTrue(nextRedraw() - System.currentTimeMillis() in 1..TimeUnit.HOURS.toMillis(25))

        QuickPad(context, "$id").apply { press("5"); press("cat:bus") }
        redrawWidgets(context, id)
        assertTrue(nextRedraw() - System.currentTimeMillis() < TimeUnit.MINUTES.toMillis(1))

        QuickAddWidgetProvider().onDisabled(context)
        assertTrue(shadowOf(context.getSystemService(AlarmManager::class.java)).scheduledAlarms.isEmpty())
    }

    @Test
    fun `what was typed and saved is encrypted, also when an older version left it`() {
        val states = context.getSharedPreferences("quick_pad", Context.MODE_PRIVATE)
        states.edit().putString("old", """{"typed":"12"}""").commit()
        press("4", "cat:bus")
        WidgetData.update(context, HomeWidgetPlugin.getData(context).getString("pad", null)!!, """{"hide":false}""")
        assertEquals(setOf("test", "old"), states.all.keys)
        assertTrue(states.all.values.all { (it as String).startsWith("sealed") })
        assertEquals("12", QuickPad(context, "old").typed)
    }
}
