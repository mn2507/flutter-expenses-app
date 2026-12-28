package com.example.expense_tracker

import android.app.StatusBarManager
import android.content.ComponentName
import android.graphics.drawable.Icon
import android.os.Build
import android.widget.Toast
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// A fragment activity, because the fingerprint and face unlock prompt needs one.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The Dart side is lib/services/quick_entry.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "expense_tracker/quick").setMethodCallHandler { call, result ->
            when (call.method) {
                // A quick entry was saved: confirm it and get out of the way.
                "leave" -> {
                    Toast.makeText(applicationContext, call.argument<String>("message"), Toast.LENGTH_SHORT).show()
                    result.success(moveTaskToBack(true))
                }
                // Entries made on a widget or the panel, for the app to take over.
                "inbox" -> result.success(QuickInbox.read(this).toString())
                "clearInbox" -> {
                    QuickInbox.clear(this, call.argument<Int>("count") ?: 0)
                    result.success(null)
                }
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
}
