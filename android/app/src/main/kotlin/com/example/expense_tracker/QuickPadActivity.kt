package com.example.expense_tracker

import android.app.Activity
import android.app.KeyguardManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * The number pad as a panel over whatever is on the screen. It opens at once,
 * because it does not start the app itself, and it can be used while the phone
 * is locked: it only adds, and shows nothing that was recorded before.
 */
class QuickPadActivity : Activity() {
    private lateinit var frame: FrameLayout
    private val handler = Handler(Looper.getMainLooper())
    private val pad get() = QuickPad(this, "panel")
    private val locked get() = getSystemService(KeyguardManager::class.java).isKeyguardLocked

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!pad.ready) {
            openApp("add?type=expense")
            return
        }
        if (savedInstanceState == null) pad.reset(intent.getBooleanExtra("income", false))

        val density = resources.displayMetrics.density
        window.setLayout(
            minOf(resources.displayMetrics.widthPixels, (440 * density).toInt()),
            WindowManager.LayoutParams.WRAP_CONTENT,
        )
        window.setGravity(Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL)
        setFinishOnTouchOutside(true)
        frame = FrameLayout(this)
        val edge = (10 * density).toInt()
        frame.setPadding(edge, edge, edge, edge)
        // Keep clear of the navigation bar.
        frame.setOnApplyWindowInsetsListener { v, insets ->
            @Suppress("DEPRECATION")
            v.setPadding(edge, edge, edge, edge + insets.systemWindowInsetBottom)
            insets
        }
        setContentView(frame, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        draw()
    }

    override fun onStart() {
        super.onStart()
        // The phone may have been locked since, and then the totals must go.
        if (::frame.isInitialized) draw()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        pad.reset(intent.getBooleanExtra("income", false))
        if (::frame.isInitialized) draw()
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    /** Draws the same pad the widget shows, with taps answered right here instead of by a broadcast. */
    private fun draw() {
        val secure = WindowManager.LayoutParams.FLAG_SECURE
        window.setFlags(if (pad.isPrivate) secure else 0, secure)
        val views = pad.views(click = { null }, open = { null }, discreet = locked)
        val height = (minOf(resources.configuration.screenHeightDp - 40, 430) * resources.displayMetrics.density).toInt()
        val old = frame.getChildAt(0)
        val view = if (old == null) views.apply(this, frame).also { frame.addView(it, ViewGroup.LayoutParams.MATCH_PARENT, height) }
        else old.also { views.reapply(this, it) }

        for ((id, key) in QuickPad.KEYS) on(view.findViewById(id)) { press(key) }
        val typed = pad.typed
        val type = if (pad.income) "income" else "expense"
        for ((row, id) in listOf(R.id.pad_row_0, R.id.pad_row_1).withIndex()) {
            val tiles = view.findViewById<ViewGroup>(id)
            for (i in 0 until tiles.childCount) {
                val index = row * QuickPad.COLUMNS + i
                val tile = tiles.getChildAt(i)
                on(tile) {
                    if (index != QuickPad.LAST) pad.categoryAt(index)?.let { press("cat:$it") }
                    else if (pad.isOpen) press("close")
                    else openApp("add?type=$type&amount=$typed")
                }
                // Holding a category opens what is inside it.
                tile.setOnLongClickListener {
                    val category = pad.openableAt(index)
                    if (category != null) press("hold:$category")
                    // With nothing inside, letting go counts as a tap.
                    category != null
                }
            }
        }
        for ((row, id) in QuickPad.ITEM_ROWS.withIndex()) {
            val items = view.findViewById<ViewGroup>(id)
            for (i in 0 until items.childCount) on(items.getChildAt(i)) {
                val name = pad.itemAt(row * QuickPad.ITEM_COLUMNS + i, locked)
                if (name != null) press("item:$name") else openApp(pad.moreItems)
            }
        }
        val repeats = view.findViewById<ViewGroup>(R.id.pad_repeats)
        for (i in 0 until repeats.childCount) on(repeats.getChildAt(i)) { pad.repeatAt(i)?.let { press("repeat:$it") } }
        on(view.findViewById(R.id.pad_scan)) { openApp("scan") }
        on(view.findViewById(R.id.pad_split)) { openApp("split") }
    }

    private fun on(view: View, action: () -> Unit) = view.setOnClickListener {
        it.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        action()
    }

    private fun press(key: String) {
        val added = pad.press(key)
        handler.removeCallbacksAndMessages(null)
        draw()
        if (added || key == "undo") redrawWidgets(this)
        // Long enough to read what was saved, or to take it back.
        if (added) handler.postDelayed(::finish, 1600)
    }

    private fun openApp(target: String) {
        val intent = appIntent(this, target)
        if (!locked || Build.VERSION.SDK_INT < 26) {
            startActivity(intent)
            finish()
            return
        }
        getSystemService(KeyguardManager::class.java).requestDismissKeyguard(this, object : KeyguardManager.KeyguardDismissCallback() {
            override fun onDismissSucceeded() {
                startActivity(intent)
                finish()
            }
        })
    }

    companion object {
        fun intent(context: Context, income: Boolean = false): Intent =
            Intent(context, QuickPadActivity::class.java)
                .setData(Uri.fromParts("panel", if (income) "income" else "expense", null))
                .putExtra("income", income)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

        fun pending(context: Context, income: Boolean = false): PendingIntent = PendingIntent.getActivity(
            context, 0, intent(context, income), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        /** Opens the app on one of its quick entry screens (lib/services/quick_entry.dart). */
        private fun appIntent(context: Context, target: String) = Intent(context, MainActivity::class.java).apply {
            action = HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION
            data = Uri.parse("expensetracker://$target")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
    }
}
