package com.example.expense_tracker

import java.math.BigDecimal

/** What a notification says was paid or received. [amount] is in the currency's smallest unit. */
data class Payment(val income: Boolean, val amount: Long, val currency: String, val name: String)

/**
 * Reads a payment out of a bank's or e-wallet's notification. It would rather
 * miss one than offer something that was not a payment.
 */
object PaymentText {
    private val ignore = RegExp(
        // Sign-in codes are never read any further.
        """\b(?:otp|tac|one.?time|passcode|password|pin|verification|verify|security code|kod|kata laluan)\b""" +
            // What did not happen, or not yet.
            """|\b(?:declined|failed|unsuccessful|rejected|cancell?ed|gagal|ditolak|dibatalkan|requests?|requested|requesting""" +
            """|due|overdue|reminder|upcoming|scheduled|statement|will be|pending)\b""" +
            // And advertising.
            """|\b(?:win|won|voucher|promo(?:tion)?s?|offers?|earn|discount|vouchers|up to|as low as|apply now|limited time|sale)\b|%""",
    )

    private val moneyOut = RegExp(
        """\b(?:paid|pay|payment|payments|spent|purchase|charged|debited|sent|transferred|transfer|withdrawn|withdrawal|deducted""" +
            """|transaction|used|bayaran|pembayaran|dibayar|belanja|pembelian|pemindahan|dihantar|pengeluaran|transaksi)\b""",
    )
    private val moneyIn = RegExp(
        """\b(?:received|receive|credited|deposited|deposit|refund|refunded|incoming|salary|diterima|menerima|dikreditkan|masuk|gaji)\b""" +
            """|\b(?:sent|paid|transferred)(?: \S+){0,3} to you\b|\b(?:sent|paid) you\b""",
    )

    /** "We have received your payment" is about money that went out. */
    private val receivedByThem = RegExp("""\breceived your\b|\breceived by\b|\bditerima oleh\b""")

    /** Right in front of an amount, these make it something else than what was paid. */
    private val notPaid = RegExp("""(?:balance|baki|bal|available|limit|fee|fees|caj|points|total due|minimum)\W*(?:\w+\W+){0,2}$""")

    private val outName = RegExp("""\b(?:at|to|kepada|di|ke)[: ]+(.+)""")
    private val inName = RegExp("""\b(?:from|by|daripada|dari|oleh)[: ]+(.+)|^(.+?) (?:has )?(?:sent|paid|transferred)\b""")

    /** Where a name ends and the rest of the sentence goes on. */
    private val nameEnd = RegExp(
        """[,;:\n(]|\.(?:\s|$)| - |\s(?:on|via|using|with|ref|dated|date|pada|melalui|for|has|have|was|is|were|from|to|at|into|through|by|amounting|of|your|if|dengan|untuk|telah|daripada|kepada)\b""" +
            """|\s\d{1,2}[/:.-]\d{1,2}|\s(?:successful|successfully|berjaya)\b""",
    )
    private val notName = RegExp("""^(?:you|your|my|a/c|acc|account|akaun|card|kad|the|this|bank|\W|[\d*x]{3,}\b)""")

    /** Characters that can't be seen or that turn text around, which a name could use to mislead. */
    private val hidden = Regex("""[\p{Cc}\p{Cf}\p{Co}\p{Cn}&&[^\n]]""")

    private fun RegExp(pattern: String) = Regex(pattern, RegexOption.IGNORE_CASE)

    /**
     * [currency] is the user's own and decides what "$" means. [decimals] has
     * every currency the app knows, with [symbols] such as RM.
     */
    fun read(text: String, currency: String, decimals: Map<String, Int>, symbols: Map<String, String>): Payment? {
        // Long texts are not payments, and would take long to look through.
        val clean = text.take(MAX_LENGTH).replace(hidden, "").replace(Regex("""[^\S\n]+"""), " ").trim()
        if (ignore.containsMatchIn(clean)) return null
        val income = moneyIn.containsMatchIn(clean) && !receivedByThem.containsMatchIn(clean)
        if (!income && !moneyOut.containsMatchIn(clean)) return null

        val marks = (symbols.keys + decimals.keys).sortedByDescending { it.length }.joinToString("|") { Regex.escape(it) }
        val number = """\d{1,3}(?:,\d{3})+(?:\.\d{1,3})?|\d{1,9}(?:\.\d{1,3})?"""
        val money = RegExp("""(?<![\w$])($marks) ?($number)(?![\d*])|(?<![\w.,*])($number) ?($marks)(?!\w)""")
        val found = money.findAll(clean).firstOrNull { !notPaid.containsMatchIn(clean.take(it.range.first)) } ?: return null

        val mark = found.groupValues[1].ifEmpty { found.groupValues[4] }.uppercase()
        val code = when {
            mark in decimals -> mark
            symbols[currency] == mark || (mark == "$" && symbolOf(currency, symbols).endsWith("$")) -> currency
            else -> symbols[mark] ?: return null
        }
        val value = BigDecimal(found.groupValues[2].ifEmpty { found.groupValues[3] }.replace(",", ""))
        val places = decimals[code] ?: return null
        if (value.stripTrailingZeros().scale() > places) return null
        val amount = value.movePointRight(places).toLong()
        if (amount !in 1..MAX_AMOUNT) return null
        return Payment(income, amount, code, nameIn(clean, if (income) inName else outName))
    }

    private fun symbolOf(currency: String, symbols: Map<String, String>) =
        symbols.entries.firstOrNull { it.value == currency }?.key ?: ""

    private fun nameIn(text: String, label: Regex): String {
        for (line in text.lines()) {
            var from = 0
            while (true) {
                val m = label.find(line, from) ?: break
                val rest = m.groupValues.drop(1).first { it.isNotEmpty() }
                val name = rest.substring(0, nameEnd.find(rest)?.range?.first ?: rest.length).trim(' ', '.', '!', '-', '"', '\'')
                if (name.count { it.isLetter() } >= 2 && !notName.containsMatchIn(name)) return name.take(MAX_NAME).trim()
                from = m.range.first + 1
                if (from >= line.length) break
            }
        }
        return ""
    }

    private const val MAX_LENGTH = 600
    private const val MAX_NAME = 40
    private const val MAX_AMOUNT = 99_999_999_999L
}
