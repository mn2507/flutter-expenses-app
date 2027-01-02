package com.example.expense_tracker

import android.app.NotificationManager
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ProgressBar
import android.widget.TextView
import es.antonborri.home_widget.HomeWidgetPlugin
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w412dp-h915dp-xxhdpi", application = android.app.Application::class)
class DailyWidgetsTest {
    private val context: Context get() = RuntimeEnvironment.getApplication()

    private fun day(ahead: Int): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Calendar.getInstance().apply { add(Calendar.DATE, ahead) }.time)

    /** What the app would have sent (AppActions.quickPad and widgetFigures). */
    private fun setUp(hide: Boolean = false, budgetEnd: String = day(9)) {
        val money = """{"decimals":2,"prefix":"RM","suffix":""}"""
        fun category(id: String, name: String, icon: Int, color: Long) =
            """{"id":"$id","name":"$name","icon":$icon,"color":${color.toInt()},"subs":[]}"""
        fun usual(id: String, name: String, amount: Int, category: String, icon: Int, color: Long) =
            """{"source":"$id","name":"$name","show":"${if (hide) "" else "RM%.2f".format(amount / 100.0)}","amount":$amount,"currency":"MYR",
               "accountId":"acc","accountAmount":$amount,"categoryId":"$category","payee":"$name","tags":[],"base":$amount,
               "icon":$icon,"color":${color.toInt()}}"""
        fun budget(name: String, spent: Int, limit: Int, covers: String, icon: Int, color: Long) =
            """{"name":"$name","icon":$icon,"color":${color.toInt()},"spent":$spent,"limit":$limit,"money":$money,"rate":1.0,
               "end":"$budgetEnd","covers":[$covers]}"""
        fun due(name: String, show: String, ahead: Int, income: Boolean, icon: Int, color: Long) =
            """{"name":"$name","show":"$show","day":"${day(ahead)}","income":$income,"icon":$icon,"color":${color.toInt()}}"""
        val spent = listOf(1850, 4200, 0, 6420, 2990, 3600)
        val days = (spent.mapIndexed { i, v -> "\"${day(i - 6)}\":$v" } + "\"${day(0)}\":4350").joinToString()
        val figures = if (hide) "" else """"days":{$days},
            "budgets":[${budget("Transport", 9000, 20000, "\"bus\"", 0xe1d7, 0xFF4E8DDBL)},${budget("Food", 68250, 80000, "\"food\",\"cafe\"", 0xe532, 0xFFE8743BL)},
              ${budget("Shopping", 32000, 30000, "\"shop\"", 0xe59a, 0xFFB65FCFL)},${budget("Everything", 120000, 250000, "", 0xe4c9, 0xFF1F9D6BL)}],
            "coming":[${due("Netflix", "RM54.90", 0, false, 0xe40d, 0xFFD64545L)},${due("Internet", "RM129.00", 1, false, 0xe6e7, 0xFF4E8DDBL)},
              ${due("Salary", "RM6,500.00", 6, true, 0xe481, 0xFF1F9D6BL)},${due("Rent", "RM1,800.00", 12, false, 0xe318, 0xFFB65FCFL)}],"""
        val json = """{"currency":"MYR","accountId":"acc","money":$money,"base":$money,"toBase":1.0,$figures
            "hide":$hide,"day":"${day(0)}","today":4350,"month":128460,"monthEnd":"9999-01-01","moreIcon":57946,
            "expense":[${category("food", "Food", 0xe532, 0xFFE8743BL)},${category("bus", "Transport", 0xe1d7, 0xFF4E8DDBL)},
              ${category("shop", "Shopping", 0xe59a, 0xFFB65FCFL)},${category("home", "Home", 0xe318, 0xFF17857CL)}],"income":[],
            "repeats":[${usual("t1", "Coffee", 850, "food", 0xe178, 0xFF9C6B4AL)},${usual("t2", "Lunch", 1400, "food", 0xe532, 0xFFE8743BL)},
              ${usual("t3", "Parking", 500, "bus", 0xe39e, 0xFF4E8DDBL)},${usual("t4", "Groceries", 6240, "shop", 0xe59a, 0xFF1F9D6BL)},
              ${usual("t5", "Petrol", 5000, "bus", 0xe394, 0xFFB65FCFL)},${usual("t6", "Laundry", 1200, "home", 0xe3a4, 0xFF17857CL)}],
            "incomeRepeats":[]}"""
        HomeWidgetPlugin.getData(context).edit().putString("pad", json).commit()
    }

    @Before
    fun prepare() {
        SealedPrefs.sealer = FakeSealer
        setUp()
    }

    private fun DailyWidget.show(width: Int, height: Int, discreet: Boolean = false, id: Int = 7): View {
        val view = draw(context, id, SizeF(width.toFloat(), height.toFloat()), discreet).apply(context, FrameLayout(context))
        val density = context.resources.displayMetrics.density
        fun exact(dp: Int) = View.MeasureSpec.makeMeasureSpec((dp * density).toInt(), View.MeasureSpec.EXACTLY)
        view.measure(exact(width), exact(height))
        view.layout(0, 0, view.measuredWidth, view.measuredHeight)
        return view
    }

    private fun View.texts(): List<String> = when {
        visibility != View.VISIBLE -> emptyList()
        this is ViewGroup -> (0 until childCount).flatMap { getChildAt(it).texts() }
        this is TextView -> listOf(text.toString())
        else -> emptyList()
    }

    private fun spend(amount: Int, category: String) =
        QuickPad(context, "other").run { "$amount".forEach { press("$it") }; press("cat:$category") }

    @Test
    fun `spending shows the day, the month and the week, with what the app has not seen yet`() {
        val small = SpendingWidgetProvider().show(150, 150)
        assertTrue(small.texts().containsAll(listOf("RM43.50", "RM1,284.60")))
        assertEquals(View.GONE, small.findViewById<View>(R.id.spending_week).visibility)
        assertEquals(View.VISIBLE, SpendingWidgetProvider().show(330, 150).findViewById<View>(R.id.spending_week).visibility)

        spend(10, "food")
        assertTrue(SpendingWidgetProvider().show(150, 150).texts().containsAll(listOf("RM53.50", "RM1,294.60")))
    }

    @Test
    fun `budgets show what is left, the fullest first, and count what was just added`() {
        fun lines() = BudgetsWidgetProvider().show(330, 220).texts()
        assertEquals(listOf("Budgets", "Shopping", "RM20.00 over", "Food", "RM117.50 left", "Everything", "RM1,300.00 left", "Transport", "RM110.00 left"), lines())
        assertEquals("only what fits", 3, BudgetsWidgetProvider().show(330, 110).texts().size)

        spend(20, "food")
        assertTrue(lines().containsAll(listOf("RM97.50 left", "RM1,280.00 left", "RM110.00 left")))

        setUp(budgetEnd = day(0))
        assertTrue("a new month starts from zero", lines().containsAll(listOf("RM780.00 left", "RM2,480.00 left", "RM300.00 left")))
    }

    @Test
    fun `a budget's bar is as full as the budget`() {
        val rows = BudgetsWidgetProvider().show(330, 220).findViewById<ViewGroup>(R.id.list_rows)
        assertEquals(listOf(100, 85, 48, 45), (0 until 4).map { rows.getChildAt(it).findViewById<ProgressBar>(R.id.row_bar).progress })
    }

    @Test
    fun `what is coming up says when`() {
        val texts = ComingWidgetProvider().show(330, 220).texts()
        assertEquals(listOf("Netflix", "RM54.90", "Today", "Internet", "RM129.00", "Tomorrow", "Salary", "RM6,500.00", "In 6 days"), texts.subList(1, 10))
    }

    @Test
    fun `a usual purchase is added with one tap, and can be taken back`() {
        val widget = UsualWidgetProvider()
        assertEquals(listOf("Coffee", "RM8.50", "Lunch", "RM14.00"), widget.show(250, 60).texts())
        QuickPad(context, "7").press("repeat:t1")
        assertEquals(850, QuickInbox.waiting(context).single().getInt("amount"))
        assertEquals("✓ RM8.50 Coffee", widget.show(250, 60).texts().first())
        QuickPad(context, "7").press("undo")
        assertTrue(QuickInbox.waiting(context).isEmpty())
        assertEquals("the last place is for anything else", listOf("Petrol", "RM50.00", "Other"), widget.show(330, 130).texts().takeLast(3))
    }

    @Test
    fun `the buttons of the bar have names where there is room`() {
        assertFalse("Scan" in BarWidgetProvider().show(330, 56).texts())
        assertTrue(BarWidgetProvider().show(330, 90).texts().containsAll(listOf("RM43.50", "Add", "Income", "Scan", "Split")))
    }

    @Test
    fun `a narrow and tall spending widget shows the month too`() {
        assertTrue("RM1,284.60" in SpendingWidgetProvider().show(116, 208).texts())
        assertEquals(1, SpendingWidgetProvider().show(160, 208).texts().count { it == "RM1,284.60" })
    }

    @Test
    fun `nothing is shown on the lock screen or while amounts are hidden`() {
        val all = listOf(SpendingWidgetProvider(), BarWidgetProvider(), UsualWidgetProvider(), BudgetsWidgetProvider(), ComingWidgetProvider())
        for (widget in all) {
            assertFalse(widget.show(330, 220, discreet = true).texts().any { "RM" in it || it in listOf("Coffee", "Netflix", "Food") })
        }
        setUp(hide = true)
        for (widget in all) assertFalse(widget.show(330, 220).texts().any { "RM" in it })
    }

    @Test
    fun `before the app was ever opened every widget can be drawn`() {
        HomeWidgetPlugin.getData(context).edit().clear().commit()
        for (widget in listOf(SpendingWidgetProvider(), BarWidgetProvider(), UsualWidgetProvider(), BudgetsWidgetProvider(), ComingWidgetProvider())) {
            assertTrue(widget.show(330, 220).width > 0)
        }
    }

    @Test
    fun `a purchase added on one widget shows on the others`() {
        val manager = AppWidgetManager.getInstance(context)
        val spending = shadowOf(manager).createWidget(SpendingWidgetProvider::class.java, R.layout.widget_spending)
        val usual = shadowOf(manager).createWidget(UsualWidgetProvider::class.java, R.layout.widget_usual)
        QuickPadReceiver().onReceive(context, Intent().putExtra("widget", usual).putExtra("key", "repeat:t1"))
        assertTrue("RM52.00" in shadowOf(manager).getViewFor(spending).texts())
    }

    @Test
    @Config(sdk = [30])
    fun `before Android 12 the layout that fits is drawn, and one with few details where the size is unknown`() {
        val manager = AppWidgetManager.getInstance(context)
        val id = shadowOf(manager).createWidget(SpendingWidgetProvider::class.java, R.layout.widget_spending)
        redrawWidgets(context)
        assertEquals(View.GONE, shadowOf(manager).getViewFor(id).findViewById<View>(R.id.spending_week).visibility)
        manager.updateAppWidgetOptions(id, Bundle().apply {
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 300)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 160)
        })
        redrawWidgets(context)
        assertEquals(View.VISIBLE, shadowOf(manager).getViewFor(id).findViewById<View>(R.id.spending_week).visibility)
    }

    @Test
    fun `the lock screen button stays until it is turned off, and returns after a restart`() {
        val notices = shadowOf(context.getSystemService(NotificationManager::class.java))
        LockScreen.showButton(context)
        assertEquals(0, notices.size())

        LockScreen.setButton(context, true)
        val notice = notices.allNotifications.single()
        assertTrue(shadowOf(notice.contentIntent).savedIntent.component!!.className.endsWith("QuickPadActivity"))
        assertEquals(listOf("Scan receipt"), notice.actions.map { it.title })
        assertEquals("expensetracker://scan", shadowOf(notice.actions[0].actionIntent).savedIntent.data.toString().substringBefore('?'))
        context.getSystemService(NotificationManager::class.java).cancelAll()
        LockScreenReceiver().onReceive(context, Intent(Intent.ACTION_BOOT_COMPLETED))
        assertEquals(1, notices.size())

        LockScreen.setButton(context, false)
        assertEquals(0, notices.size())
    }

    @Test
    fun `the second app icon is off until it is wanted`() {
        fun icons() = context.packageManager.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).setPackage(context.packageName), 0)
        assertFalse(LockScreen.hasIcon(context))
        val before = icons().size
        LockScreen.setIcon(context, true)
        assertEquals(before + 1, icons().size)
        LockScreen.setIcon(context, false)
        assertEquals(before, icons().size)
    }

    /** Pictures of every widget, for looking at and for the widget picker. Only with SHOTS set to a folder. */
    private fun shots(suffix: String) {
        val folder = File(System.getProperty("shots") ?: return).apply { mkdirs() }
        fun save(name: String, view: View) {
            val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
            view.clipToOutline = true
            view.draw(Canvas(bitmap))
            File(folder, "$name$suffix.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
        save("spending", SpendingWidgetProvider().show(160, 160))
        save("spending-min", SpendingWidgetProvider().show(110, 110))
        save("spending-wide", SpendingWidgetProvider().show(330, 160))
        save("bar", BarWidgetProvider().show(330, 64))
        save("bar-tall", BarWidgetProvider().show(330, 92))
        save("bar-tall-min", BarWidgetProvider().show(190, 92))
        save("spending-tall", SpendingWidgetProvider().show(116, 208))
        save("bar-min", BarWidgetProvider().show(200, 48))
        save("usual", UsualWidgetProvider().show(330, 120))
        save("usual-row", UsualWidgetProvider().show(250, 56))
        save("usual-small", UsualWidgetProvider().show(150, 170))
        save("budgets", BudgetsWidgetProvider().show(330, 190))
        save("budgets-min", BudgetsWidgetProvider().show(160, 110))
        save("coming", ComingWidgetProvider().show(330, 190))
        fun sized(view: View, width: Int, height: Int): View {
            val density = context.resources.displayMetrics.density
            fun exact(dp: Int) = View.MeasureSpec.makeMeasureSpec((dp * density).toInt(), View.MeasureSpec.EXACTLY)
            view.measure(exact(width), exact(height))
            view.layout(0, 0, view.measuredWidth, view.measuredHeight)
            return view
        }
        save("pad", sized(QuickPad(context, "8").views({ null }, { null }).apply(context, FrameLayout(context)), 330, 360))
        save("button", sized(View.inflate(context, R.layout.widget_add_button, null), 72, 72))
        save("scan", sized(View.inflate(context, R.layout.widget_scan_button, null), 72, 72))
        save("speak", sized(View.inflate(context, R.layout.widget_speak_button, null), 72, 72))
        QuickPad(context, "7").press("repeat:t1")
        save("usual-saved", UsualWidgetProvider().show(330, 120))
    }

    @Test fun `pictures by day`() = shots("")

    @Test
    @Config(qualifiers = "w412dp-h915dp-night-xxhdpi")
    fun `pictures by night`() = shots("-night")

    /** The shorter sizes of the quick add widget, which Android 11 is given one at a time. */
    @Test
    @Config(sdk = [30])
    fun `pictures of the quick add widget`() {
        val folder = File(System.getProperty("shots") ?: return)
        val manager = AppWidgetManager.getInstance(context)
        val id = shadowOf(manager).createWidget(QuickAddWidgetProvider::class.java, R.layout.quick_pad)
        for (height in listOf(100, 160, 210)) {
            manager.updateAppWidgetOptions(id, Bundle().apply { putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, height) })
            redrawWidgets(context)
            val view = shadowOf(manager).getViewFor(id)
            val density = context.resources.displayMetrics.density
            fun exact(dp: Int) = View.MeasureSpec.makeMeasureSpec((dp * density).toInt(), View.MeasureSpec.EXACTLY)
            view.measure(exact(330), exact(height))
            view.layout(0, 0, view.measuredWidth, view.measuredHeight)
            val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
            view.draw(Canvas(bitmap))
            File(folder, "quickadd-$height.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
    }

    @Test
    @Config(fontScale = 1.3f)
    fun `pictures with large text`() = shots("-large")
}
