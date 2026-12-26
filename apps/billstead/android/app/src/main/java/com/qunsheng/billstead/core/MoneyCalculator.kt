package com.qunsheng.billstead.core

import com.qunsheng.billstead.data.Line
import com.qunsheng.billstead.model.*
import java.math.BigDecimal
import java.math.RoundingMode.HALF_UP
import java.text.NumberFormat
import java.time.LocalDate
import java.util.Currency
import java.util.Locale

fun BigDecimal.money(): BigDecimal = setScale(2, HALF_UP)
private val decimalPattern = Regex("[0-9]{1,15}(\\.[0-9]{0,6})?")
fun String.decimalValid() = matches(decimalPattern)
fun String.decimal() = if (decimalValid()) toBigDecimal() else BigDecimal.ZERO
fun currencyValid(code: String) = runCatching { Currency.getInstance(code) }.isSuccess
fun Line.amount() = quantity.decimal().multiply(price.decimal()).money()
fun BigDecimal.display(code: String, locale: Locale, compact: Boolean = false): String {
    val amount = money()
    if (!currencyValid(code)) return amount.toPlainString()
    return NumberFormat.getCurrencyInstance(locale).apply {
        currency = Currency.getInstance(code)
        minimumFractionDigits = if (compact && amount.stripTrailingZeros().scale() <= 0) 0 else 2
        maximumFractionDigits = 2
    }.format(amount)
}

data class Totals(val subtotal: BigDecimal, val discount: BigDecimal, val tax: BigDecimal,
                  val total: BigDecimal, val paid: BigDecimal, val balance: BigDecimal)

object MoneyCalculator {
    private val hundred = BigDecimal("100")
    fun calculate(e: Entry): Totals {
        val d = e.doc
        val subtotal = e.lines.sumOf { it.amount() }.money()
        val discount = when (d.discountKind) {
            DiscountKind.PERCENT -> subtotal.multiply(d.discount.decimal()).divide(hundred, 2, HALF_UP)
            DiscountKind.FIXED -> d.discount.decimal().money()
        }
        val net = subtotal.subtract(discount)
        val rate = d.rate.decimal()
        val included = d.taxMode == TaxMode.INCLUSIVE
        val tax = net.multiply(rate).divide(if (included) hundred.add(rate) else hundred, 2, HALF_UP)
        val total = if (included) net else net.add(tax)
        val paid = if (d.kind == Kind.RECEIPT) total else e.payments.sumOf { it.amount.toBigDecimal() }.money()
        return Totals(subtotal, discount, tax, total, paid, total.subtract(paid))
    }
}

class Receivables(entries: List<Entry>, val code: String, today: LocalDate = LocalDate.now()) {
    val invoices = entries.filter { it.doc.currency == code && it.doc.kind == Kind.INVOICE && !it.doc.draft }
    val paid = invoices.sumOf { it.totals.paid }.money()
    val overdue = invoices.filter { it.status(today) == Status.OVERDUE }.sumOf { it.totals.balance }.money()
    val outstanding = invoices.sumOf { it.totals.balance }.money()
    val pending = outstanding.subtract(overdue)
    val settled = invoices.filter { it.totals.balance.signum() == 0 }
    val onTime = settled.count { e -> e.payments.all { it.date <= e.doc.due } }
    val punctuality = if (settled.isEmpty()) "—" else
        (onTime * 100L / settled.size).toString() + "%"
}
