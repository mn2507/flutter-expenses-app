package com.example.expense_tracker

import io.sentry.JsonSerializer
import io.sentry.SentryEvent
import io.sentry.SentryOptions
import io.sentry.protocol.Device
import io.sentry.protocol.Mechanism
import io.sentry.protocol.Message
import io.sentry.protocol.Request
import io.sentry.protocol.SentryException
import io.sentry.protocol.SentryStackFrame
import io.sentry.protocol.SentryStackTrace
import io.sentry.protocol.User
import java.io.StringWriter
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ProblemReportsTest {
    @Test
    fun aReportHoldsNothingThatMessagesAndTheRestCouldGiveAway() {
        val secret = "RM 98.70 to Klinik"
        val event = SentryEvent(IllegalStateException(secret)).apply {
            exceptions = listOf(SentryException().apply {
                type = "IllegalStateException"
                value = secret
                mechanism = Mechanism().apply { description = secret; data = mapOf("a" to secret) }
                stacktrace = SentryStackTrace(listOf(SentryStackFrame().apply {
                    function = "onNotificationPosted"
                    absPath = secret
                    vars = mapOf("text" to secret)
                }))
            })
            message = Message().apply { message = secret }
            user = User().apply { id = secret }
            request = Request().apply { url = secret }
            serverName = secret
            transaction = secret
            setExtra("text", secret)
            setTag("text", secret)
            setTag("area", "alerts.read")
            contexts.setDevice(Device().apply { model = "Pixel 9"; name = secret; id = secret })
            contexts.put("more", mapOf("text" to secret))
        }
        val json = StringWriter().also { JsonSerializer(SentryOptions()).serialize(ProblemReports.clean(event), it) }.toString()
        assertFalse(json, json.contains("Klinik"))
        for (kept in listOf("IllegalStateException", "onNotificationPosted", "alerts.read", "Pixel 9", "\"user\":{\"geo\":{}}")) assertTrue(kept, json.contains(kept))
    }
}
