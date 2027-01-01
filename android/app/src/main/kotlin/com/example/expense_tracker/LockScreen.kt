package com.example.expense_tracker

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.provider.Settings

/**
 * Ways to add from the lock screen of phones that allow no widgets of other
 * apps there. Both are off until the user turns them on, and both open the
 * number pad, which shows over the lock screen (QuickPadActivity).
 */
object LockScreen {
    private const val CHANNEL = "lock_button"
    private const val ID = 7001

    private fun prefs(context: Context) = context.getSharedPreferences("lock_screen", Context.MODE_PRIVATE)
    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)
    private fun icon(context: Context) = ComponentName(context, "com.example.expense_tracker.AddExpenseIcon")

    fun hasButton(context: Context) = prefs(context).getBoolean("button", false)

    /** A silent notification that stays: one tap adds. It says nothing about what was spent. */
    fun setButton(context: Context, on: Boolean) {
        prefs(context).edit().putBoolean("button", on).apply()
        if (on) showButton(context) else manager(context).cancel(ID)
    }

    /** Puts the button back if it is on and gone, as after a restart. [again] replaces the one that is there. */
    fun showButton(context: Context, again: Boolean = false) {
        if (!hasButton(context) || (!again && manager(context).activeNotifications.any { it.id == ID })) return
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            // Not a low importance, which many phones keep off the lock screen.
            manager(context).createNotificationChannel(
                NotificationChannel(CHANNEL, context.getString(R.string.lock_button_channel), NotificationManager.IMPORTANCE_DEFAULT).apply {
                    setSound(null, null)
                    enableVibration(false)
                    setShowBadge(false)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                },
            )
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        manager(context).notify(
            ID,
            builder
                .setSmallIcon(R.drawable.ic_tile_add)
                .setColor(context.getColor(R.color.sea_water))
                .setContentTitle(context.getString(R.string.lock_button_title))
                .setContentText(context.getString(R.string.lock_button_text))
                .setContentIntent(QuickPadActivity.pending(context))
                .addAction(action(context, R.string.widget_scan_button_name, R.drawable.ic_widget_scan, link(context, "expensetracker://scan")))
                .addAction(action(context, R.string.widget_income, R.drawable.ic_shortcut_income, QuickPadActivity.pending(context, income = true)))
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .setLocalOnly(true)
                .build(),
        )
    }

    private fun action(context: Context, name: Int, icon: Int, open: PendingIntent) =
        Notification.Action.Builder(Icon.createWithResource(context, icon), context.getString(name), open).build()

    fun hasIcon(context: Context) =
        context.packageManager.getComponentEnabledSetting(icon(context)) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED

    /** A second app icon that opens the number pad, for lock screen corners and side keys that can open an app. */
    fun setIcon(context: Context, on: Boolean) = context.packageManager.setComponentEnabledSetting(
        icon(context),
        if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DEFAULT,
        PackageManager.DONT_KILL_APP,
    )

    /** Where Xiaomi, and with other names OPPO and vivo, let an app show over the lock screen. */
    fun openPermissions(context: Context) {
        val info = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))
        val xiaomi = Intent("miui.intent.action.APP_PERM_EDITOR").putExtra("extra_pkgname", context.packageName)
        runCatching { context.startActivity(xiaomi) }.onFailure { context.startActivity(info) }
    }
}

/** Puts the lock screen button back after a restart or an update. */
class LockScreenReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = LockScreen.showButton(context, again = true)
}
