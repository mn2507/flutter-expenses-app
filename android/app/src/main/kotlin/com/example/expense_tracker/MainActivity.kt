package com.example.expense_tracker

import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Intent
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.WindowManager
import android.widget.Toast
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

// A fragment activity, because the fingerprint and face unlock prompt needs one.
class MainActivity : FlutterFragmentActivity() {
    private var channel: MethodChannel? = null
    private var speech: Speech? = null

    /** Encrypting takes a moment that would show as a stutter. One at a time, so the latest wins. */
    private val widgets = Executors.newSingleThreadExecutor()

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == SharedPictures.ACTION) channel?.invokeMethod("shared", null)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        speech?.onPermission(requestCode, grantResults)
    }

    override fun onStop() {
        // Never listen while the app is not on screen.
        speech?.interrupt()
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        LockScreen.showButton(this)
        useFullRefreshRate()
        blockScreenshots(private)
    }

    override fun onPause() {
        calm.removeCallbacks(letGo)
        letGo.run()
        // Before Android 13 the picture for recent apps can only be stopped like a screenshot.
        if (hidden && Build.VERSION.SDK_INT < 33) blockScreenshots(true)
        super.onPause()
    }

    private var private = false
    private var hidden = false

    private fun blockScreenshots(on: Boolean) {
        val secure = WindowManager.LayoutParams.FLAG_SECURE
        window.setFlags(if (on) secure else 0, secure)
    }

    override fun onUserInteraction() {
        super.onUserInteraction()
        useFullRefreshRate()
    }

    private val calm = Handler(Looper.getMainLooper())
    private val letGo = Runnable { setDisplayMode(0) }

    private fun setDisplayMode(id: Int) {
        if (window.attributes.preferredDisplayModeId != id) window.attributes = window.attributes.apply { preferredDisplayModeId = id }
    }

    /**
     * Many phones with a 90 or 120 Hz screen hold an app at 60 unless it asks for more. Asking keeps the screen from
     * slowing down while nothing moves, which costs power, so it ends a while after the last touch.
     */
    private fun useFullRefreshRate() {
        calm.removeCallbacks(letGo)
        calm.postDelayed(letGo, CALM_MS)
        @Suppress("DEPRECATION")
        val screen = (if (Build.VERSION.SDK_INT >= 30) display else windowManager.defaultDisplay) ?: return
        val now = screen.mode
        val best = screen.supportedModes
            .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
            .maxByOrNull { it.refreshRate } ?: return
        setDisplayMode(best.modeId)
    }

    private fun changeWidgets(result: MethodChannel.Result, change: () -> Unit) = widgets.execute {
        val done = runCatching(change)
        runOnUiThread {
            redrawWidgets(applicationContext)
            done.fold({ result.success(null) }, { result.error(it.javaClass.simpleName, null, null) })
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The Dart side is lib/services/quick_entry.dart.
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "expense_tracker/quick")
        this.channel = channel
        speech = Speech(this, flutterEngine.dartExecutor.binaryMessenger)
        // The Dart side is lib/services/problem_reports_mobile.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "expense_tracker/reports").setMethodCallHandler { call, result ->
            when (call.method) {
                "choice" -> result.success(ProblemReports.choice(this))
                "start" -> {
                    ProblemReports.start(applicationContext, call.argument<String>("dsn")!!)
                    result.success(null)
                }
                "stop" -> {
                    ProblemReports.stop(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                // A quick entry was saved: confirm it and get out of the way.
                "leave" -> {
                    Toast.makeText(applicationContext, call.argument<String>("message"), Toast.LENGTH_SHORT).show()
                    result.success(moveTaskToBack(true))
                }
                // Screens the user wants private are not in screenshots, recordings or recent apps.
                "setPrivate" -> {
                    private = call.argument<Boolean>("on") == true
                    blockScreenshots(private)
                    result.success(null)
                }
                // With the app lock on, nothing of the app is in recent apps.
                "hideInRecents" -> {
                    hidden = call.argument<Boolean>("on") == true
                    if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(!hidden)
                    result.success(null)
                }
                // Entries made on a widget or the panel, for the app to take over.
                "inbox" -> result.success(QuickInbox.read(this).toString())
                "clearInbox" -> {
                    QuickInbox.clear(this, call.argument<Int>("count") ?: 0)
                    result.success(null)
                }
                "setWidgets" -> changeWidgets(result) {
                    WidgetData.update(applicationContext, call.argument<String>("pad")!!, call.argument<String>("alerts")!!)
                }
                "clearWidgets" -> changeWidgets(result) { WidgetData.forget(applicationContext) }
                // Payments read from bank notifications, see MoneyAlerts.
                "alerts" -> result.success(mapOf("access" to MoneyAlerts.hasAccess(this), "apps" to MoneyAlerts.apps(this).toList()))
                "alertApps" -> result.success(MoneyAlerts.installed(this))
                "setAlerts" -> {
                    MoneyAlerts.choose(this, call.argument<List<String>>("apps").orEmpty().toSet())
                    result.success(null)
                }
                "openAlertAccess" -> {
                    MoneyAlerts.openAccess(this)
                    result.success(null)
                }
                // The lock screen button and the second app icon, see LockScreen.
                "lockScreen" -> result.success(
                    mapOf("button" to LockScreen.hasButton(this), "icon" to LockScreen.hasIcon(this), "brand" to Build.MANUFACTURER),
                )
                // The same pictures as in the phone's own list of widgets.
                "widgetPicture" -> {
                    val picture = when (call.argument<String>("name")) {
                        "QuickAddWidgetProvider" -> R.drawable.preview_pad
                        "BarWidgetProvider" -> R.drawable.preview_bar
                        "UsualWidgetProvider" -> R.drawable.preview_usual
                        "SpendingWidgetProvider" -> R.drawable.preview_spending
                        "BudgetsWidgetProvider" -> R.drawable.preview_budgets
                        "ComingWidgetProvider" -> R.drawable.preview_coming
                        "ScanButtonWidgetProvider" -> R.drawable.preview_scan
                        "SpeakButtonWidgetProvider" -> R.drawable.preview_speak
                        else -> R.drawable.preview_button
                    }
                    result.success(resources.openRawResource(picture).use { it.readBytes() })
                }
                "setLockButton" -> {
                    LockScreen.setButton(this, call.argument<Boolean>("on") == true)
                    result.success(null)
                }
                "setLockIcon" -> {
                    LockScreen.setIcon(this, call.argument<Boolean>("on") == true)
                    result.success(null)
                }
                "openLockPermissions" -> {
                    LockScreen.openPermissions(this)
                    result.success(null)
                }
                "openAppInfo" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
                    result.success(null)
                }
                // Pictures shared from another app, see ShareActivity.
                "hasShared" -> result.success(SharedPictures.waiting.isNotEmpty())
                "takeShared" -> result.success(SharedPictures.take(this))
                // Offers to put the "Add expense" tile in the quick settings panel.
                "addTile" -> {
                    if (Build.VERSION.SDK_INT >= 33) {
                        getSystemService(StatusBarManager::class.java).requestAddTileService(
                            ComponentName(this, AddExpenseTileService::class.java),
                            getString(R.string.tile_add_expense),
                            Icon.createWithResource(this, R.drawable.ic_tile_add),
                            mainExecutor,
                        ) {}
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private companion object {
        /** Longer than the water on Home takes to come to rest. */
        const val CALM_MS = 10_000L
    }
}
