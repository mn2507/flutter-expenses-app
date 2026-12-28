package com.example.expense_tracker

import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * The "Add expense" button in the quick settings panel, which is one swipe
 * away from any screen, the lock screen included. It opens the number pad.
 */
class AddExpenseTileService : TileService() {
    override fun onStartListening() {
        qsTile?.apply {
            state = Tile.STATE_INACTIVE
            updateTile()
        }
    }

    override fun onClick() {
        // Before Android 8.1 nothing of ours can show over the lock screen.
        if (isLocked && Build.VERSION.SDK_INT < 27) unlockAndRun(::openPad) else openPad()
    }

    private fun openPad() {
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(QuickPadActivity.pending(this))
        } else {
            @Suppress("DEPRECATION", "StartActivityAndCollapseDeprecated")
            startActivityAndCollapse(QuickPadActivity.intent(this))
        }
    }
}
