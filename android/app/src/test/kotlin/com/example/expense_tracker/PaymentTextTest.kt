package com.example.expense_tracker

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Made up in the style of Malaysian banks and e-wallets, not real messages. */
class PaymentTextTest {
    private val decimals = mapOf("MYR" to 2, "USD" to 2, "SGD" to 2, "JPY" to 0, "IDR" to 0, "EUR" to 2)
    private val symbols = mapOf("RM" to "MYR", "$" to "USD", "S$" to "SGD", "¥" to "JPY", "RP" to "IDR", "€" to "EUR")

    private fun read(text: String, currency: String = "MYR") = PaymentText.read(text, currency, decimals, symbols)
    private fun out(amount: Long, name: String = "", currency: String = "MYR") = Payment(false, amount, currency, name)
    private fun income(amount: Long, name: String = "") = Payment(true, amount, "MYR", name)

    @Test
    fun `payments are read with their shop`() {
        assertEquals(out(1250, "Corner Cafe"), read("Payment successful\nYou have paid RM12.50 to Corner Cafe."))
        assertEquals(out(4590, "7-Eleven KLCC"), read("Card alert\nRM 45.90 was charged to your card ending 1234 at 7-Eleven KLCC on 30/12/26 13:05."))
        assertEquals(out(123456, "TENAGA NASIONAL"), read("You've spent MYR1,234.56 at TENAGA NASIONAL via FPX. Available balance: RM5,000.00"))
        assertEquals(out(500, "Parkir KL"), read("Bayaran RM5.00 kepada Parkir KL berjaya"))
        assertEquals(out(2000, "Ali bin Abu"), read("DuitNow\nRM20.00 transferred to Ali bin Abu. Ref 12345678"))
        assertEquals(out(880), read("Transaction of RM8.80 with your debit card was approved"))
    }

    @Test
    fun `money received is income`() {
        assertEquals(income(20000, "ALI BIN ABU"), read("DuitNow Transfer\nYou have received RM200.00 from ALI BIN ABU"))
        assertEquals(income(450000, "ACME SDN BHD"), read("RM4,500.00 has been credited to your account from ACME SDN BHD on 28 Dec"))
        assertEquals(income(1500, "Maya"), read("Maya sent you RM15.00"))
        assertEquals(out(5000), read("We have received your payment of RM50.00. Thank you."))
    }

    @Test
    fun `codes, failures, requests and advertising are not payments`() {
        for (text in listOf(
            "Your OTP is 123456 for payment of RM50.00 at Shop. Do not share it.",
            "RM0 TAC 482913 to transfer RM200.00 to ALI",
            "Verification code 9911 to pay RM10.00",
            "Payment of RM12.50 to Corner Cafe failed",
            "Your payment of RM12.50 was declined",
            "Maya requested RM15.00 from you to be paid",
            "Your card payment of RM300.00 is due on 5 Jan",
            "Pay with us and get RM10 voucher",
            "Spend RM50 and get 20% back when you pay by card",
            "Your balance is RM300.00",
            "Lunch later? You paid last time",
            "",
        )) assertNull(text, read(text))
    }

    @Test
    fun `the balance is never taken for the amount`() {
        assertEquals(out(1000, "Shop"), read("Balance RM990.00. You paid RM10.00 at Shop"))
        assertNull(read("Payment received. Available balance is RM990.00"))
    }

    @Test
    fun `currencies`() {
        assertEquals(out(1999, "Books", "USD"), read("You paid USD 19.99 to Books"))
        assertEquals(out(1999, "Books", "SGD"), read("You paid $19.99 to Books", "SGD"))
        assertEquals(out(1999, "Books", "USD"), read("You paid $19.99 to Books"))
        assertEquals(out(1200, "Ramen", "JPY"), read("You paid ¥1,200 to Ramen"))
        assertNull(read("You paid ZZZ 19.99 to Books"))
    }

    @Test
    fun `a text made to mislead or to keep the phone busy does no harm`() {
        val name = read("You paid RM10.00 to Go\u202Eod \u0000Shop\u200B")!!.name
        assertTrue(name, name.all { !it.isISOControl() && it.category != CharCategory.FORMAT })
        assertEquals(40, read("You paid RM10.00 to " + "a".repeat(300))!!.name.length)
        assertNull(read("You paid RM999999999999999999.00 to Shop"))
        assertNull(read("You paid RM0.00 to Shop"))
        val start = System.nanoTime()
        for (part in listOf("to ", "RM1", "1,", "from a ", "paid ", "sent a ", "balance ", " ", "9")) read("paid " + part.repeat(100_000))
        assertTrue((System.nanoTime() - start) / 1_000_000 < 1000)
    }
}
