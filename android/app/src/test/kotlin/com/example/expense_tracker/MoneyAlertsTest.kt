package com.example.expense_tracker

import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Process
import android.service.notification.StatusBarNotification
import es.antonborri.home_widget.HomeWidgetPlugin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Stands in for the Android Keystore, which tests don't have. */
object FakeSealer : Sealer {
    override fun seal(text: String) = "sealed" + text.reversed()
    override fun open(sealed: String) = sealed.removePrefix("sealed").reversed()
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class MoneyAlertsTest {
    private val context: Context get() = RuntimeEnvironment.getApplication()
    private val manager get() = context.getSystemService(NotificationManager::class.java)
    private val shown get() = manager.activeNotifications.map { it.notification }
    private lateinit var listener: MoneyListener

    private fun Notification.title() = extras.getString(Notification.EXTRA_TITLE)
    private fun Notification.text() = extras.getString(Notification.EXTRA_TEXT)

    private fun config(hide: Boolean = false) = HomeWidgetPlugin.getData(context).edit().putString(
        "alerts",
        """{"currency":"MYR","toBase":1.0,"hide":$hide,"units":{"MYR":{"symbol":"RM","decimals":2,"prefix":"RM","suffix":""},
            "GBP":{"symbol":"£","decimals":2,"prefix":"£","suffix":""},"EGP":{"symbol":"£","decimals":2,"prefix":"E£","suffix":""}}}""",
    ).commit()

    private fun post(text: String, app: String = "my.bank", at: Long = 1_000_000, flags: Int = 0) {
        val n = Notification.Builder(context, "x").setContentTitle("Bank").setContentText(text).build().apply { this.flags = flags }
        @Suppress("DEPRECATION")
        listener.onNotificationPosted(StatusBarNotification(app, app, 1, null, 1, 1, 0, n, Process.myUserHandle(), at))
    }

    private fun tap(intent: Intent) = MoneyAlertReceiver().onReceive(context, intent)
    private fun Notification.tapAction() = shadowOf(actions.single().actionIntent).savedIntent

    @Before
    fun prepare() {
        SealedPrefs.sealer = FakeSealer
        shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(android.Manifest.permission.POST_NOTIFICATIONS)
        config()
        MoneyAlerts.choose(context, setOf("my.bank", "my.wallet"))
        listener = Robolectric.setupService(MoneyListener::class.java)
    }

    @Test
    fun `it is disabled until an app is picked, and again when none is left`() {
        // Only in builds made with BANK_NOTIFICATIONS=true.
        assumeTrue(MoneyAlerts.included(context))
        val name = ComponentName(context, MoneyListener::class.java)
        assertFalse(context.packageManager.getServiceInfo(name, PackageManager.MATCH_DISABLED_COMPONENTS).enabled)
        assertEquals(PackageManager.COMPONENT_ENABLED_STATE_ENABLED, context.packageManager.getComponentEnabledSetting(name))
        MoneyAlerts.choose(context, emptySet())
        assertEquals(PackageManager.COMPONENT_ENABLED_STATE_DISABLED, context.packageManager.getComponentEnabledSetting(name))
        post("You paid RM12.50 to Cafe")
        assertTrue(shown.isEmpty())
    }

    @Test
    fun `a sign that several currencies share means the most common one`() {
        post("You paid £3.00 to Cafe")
        assertEquals("Add £3.00?", shown.single().title())
    }

    @Test
    fun `turning it off takes back what is still offered`() {
        post("You paid RM12.50 to Cafe")
        MoneyAlerts.choose(context, emptySet())
        assertTrue(shown.isEmpty())
    }

    @Test
    fun `an app that was not picked is not even looked at`() {
        // Reading anything of this one would throw.
        var ready = false
        val untouchable = object : StatusBarNotification(
            "my.chat", "my.chat", 1, null, 1, 1, 0, Notification(), Process.myUserHandle(), 1L,
        ) {
            override fun getNotification(): Notification =
                if (ready) throw AssertionError("was read") else super.getNotification()
        }
        ready = true
        listener.onNotificationPosted(untouchable)
        assertTrue(shown.isEmpty())
    }

    @Test
    fun `nothing is saved until Add is tapped, once, and it can be undone`() {
        post("You paid RM12.50 to Corner Cafe")
        assertTrue(QuickInbox.waiting(context).isEmpty())
        val offer = shown.single()
        assertEquals("Add RM12.50?", offer.title())
        assertEquals("Corner Cafe", offer.text())

        val add = offer.tapAction()
        tap(add)
        tap(add)
        val entry = QuickInbox.waiting(context).single()
        assertEquals(1250, entry.getInt("amount"))
        assertEquals("Corner Cafe", entry.getString("payee"))
        assertFalse(entry.toString().contains("You paid"))

        tap(shown.single().tapAction())
        assertTrue(QuickInbox.waiting(context).isEmpty())
        assertTrue(shown.isEmpty())
    }

    @Test
    fun `the lock screen shows neither amount nor name, and Add needs an unlocked phone`() {
        post("You paid RM12.50 to Corner Cafe")
        val offer = shown.single()
        assertEquals(Notification.VISIBILITY_PRIVATE, offer.visibility)
        assertEquals("A payment to add", offer.publicVersion.title())
        assertNull(offer.publicVersion.text())
        assertTrue(offer.actions.single().isAuthenticationRequired)
        assertTrue(shadowOf(offer.actions.single().actionIntent).isImmutable)
        assertTrue((offer.flags and Notification.FLAG_LOCAL_ONLY) != 0)
    }

    @Test
    fun `with app lock on, the details are only shown inside the app`() {
        config(hide = true)
        post("You paid RM12.50 to Corner Cafe")
        val offer = shown.single()
        assertFalse((offer.title() + offer.text()).contains(Regex("12|Cafe")))
        assertNull(offer.actions)
        assertNotNull(offer.contentIntent)
    }

    @Test
    fun `the same payment is offered once`() {
        post("You paid RM12.50 to Corner Cafe")
        post("You paid RM12.50 to Corner Cafe", at = 1_001_000)
        post("RM12.50 spent at CORNER CAFE KL", app = "my.wallet", at = 1_002_000)
        assertEquals(1, shown.size)
        post("You paid RM12.50 to Corner Cafe", at = 2_000_000)
        assertEquals(2, shown.size)
        post("You paid RM9.00 to Total", flags = Notification.FLAG_GROUP_SUMMARY, at = 2_001_000)
        assertEquals(2, shown.size)
    }

    @Test
    fun `waiting entries are kept encrypted, and those of older versions still read`() {
        val prefs = context.getSharedPreferences("quick_inbox", Context.MODE_PRIVATE)
        prefs.edit().putString("ops", """[{"op":"add","id":"old"}]""").commit()
        assertEquals("old", QuickInbox.waiting(context).single().getString("id"))
        post("You paid RM12.50 to Corner Cafe")
        tap(shown.single().tapAction())
        assertEquals(2, QuickInbox.waiting(context).size)
        assertTrue(prefs.getString("ops", "")!!.startsWith("sealed"))
    }

    @Test
    fun `offers that say how much go away once amounts are hidden, and what is kept is encrypted`() {
        val alerts = HomeWidgetPlugin.getData(context).getString("alerts", null)!!
        HomeWidgetPlugin.getData(context).edit().putString("today", "$9.99").commit()
        post("You paid RM12.50 to Cafe")
        WidgetData.update(context, "{}", alerts)
        assertEquals(1, shown.size)
        WidgetData.update(context, "{}", alerts.replace("\"hide\":false", "\"hide\":true"))
        assertTrue(shown.isEmpty())

        val kept = HomeWidgetPlugin.getData(context).all
        assertEquals(setOf("pad", "alerts"), kept.keys)
        assertTrue(kept.values.all { (it as String).startsWith("sealed") })
    }

    @Test
    fun `logging out leaves nothing for the next person`() {
        post("You paid RM12.50 to Cafe")
        tap(shown.single().tapAction())
        WidgetData.forget(context)
        assertTrue(shown.isEmpty())
        assertTrue(MoneyAlerts.apps(context).isEmpty())
        assertEquals(0, QuickInbox.read(context).length())
        assertTrue(HomeWidgetPlugin.getData(context).all.isEmpty())
    }
}
