package dev.tvdash.app

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.view.KeyEvent
import android.view.accessibility.AccessibilityEvent

/**
 * Keeps TV Home as the home screen on Google TV / Xiaomi TV.
 *
 * - When the stock home screen (Google TV, Android TV or Xiaomi PatchWall) comes to the front,
 *   TV Home is opened on top of it, so its ads are never seen.
 * - The Home key, and the "all apps" key some Xiaomi remotes send, open TV Home directly.
 *
 * To reach the stock home screen on purpose, use the "Google TV gốc" tile: it pauses this
 * service for a few minutes (see [allowStockHome]).
 */
class HomeKeyService : AccessibilityService() {

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event?.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        val pkg = event.packageName?.toString() ?: return
        if (pkg in STOCK_HOMES && !stockAllowed(this)) openHome(null)
    }

    override fun onKeyEvent(event: KeyEvent): Boolean {
        val code = event.keyCode
        if (code != KeyEvent.KEYCODE_HOME && code != KeyEvent.KEYCODE_ALL_APPS) return false
        if (stockAllowed(this)) return false
        if (event.action == KeyEvent.ACTION_UP) {
            openHome(if (code == KeyEvent.KEYCODE_ALL_APPS) "apps" else null)
        }
        return true
    }

    override fun onInterrupt() {}

    private fun openHome(view: String?) {
        val now = SystemClock.elapsedRealtime()
        if (view == null && now - lastLaunch < 800) return   // one launch per burst of events
        lastLaunch = now
        val i = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
            .putExtra(MainActivity.EXTRA_FROM_HOME_KEY, true)
        if (view != null) i.putExtra(MainActivity.EXTRA_VIEW, view)
        try { startActivity(i) } catch (_: Exception) {}
    }

    companion object {
        private var lastLaunch = 0L

        val STOCK_HOMES = setOf(
            "com.google.android.apps.tv.launcherx",   // Google TV
            "com.google.android.tvlauncher",          // Android TV
            "com.mitv.tvhome",                        // Xiaomi PatchWall
            "com.mitv.tvhome.atv",
            "com.mitv.tvhome.michannel",
        )

        private const val PREFS = "tvhome"
        private const val KEY_STOCK_UNTIL = "stockUntil"

        /** Lets the stock home screen stay open for [minutes] (used by the "Google TV gốc" tile). */
        fun allowStockHome(ctx: Context, minutes: Int) {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putLong(KEY_STOCK_UNTIL, System.currentTimeMillis() + minutes * 60_000L).apply()
        }

        fun clearStockAllowance(ctx: Context) {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().remove(KEY_STOCK_UNTIL).apply()
        }

        fun stockAllowed(ctx: Context): Boolean =
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getLong(KEY_STOCK_UNTIL, 0) > System.currentTimeMillis()
    }
}
