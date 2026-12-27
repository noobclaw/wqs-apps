package com.qunsheng.billstead

import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.model.*
import java.math.BigDecimal
import java.time.LocalDate
import java.util.Locale
import org.junit.Assert.*
import org.junit.Test

internal fun invoice(price: String = "1200.00", number: String = "INV-001"): Entry {
    val doc = Document(number=number,client="Studio",issued="2026-01-01",due="2026-01-15",draft=false)
    return Entry(doc,listOf(Line(doc.id,0,"Design","1",price)))
}

class MoneyCalculatorTest {
    @Test fun compactSummaryOmitsOnlyWholeAmountFractions() {
        val whole = BigDecimal("12400.00")
        assertEquals("$12,400",whole.display("USD",Locale.US,compact=true))
        assertEquals("$12,400.00",whole.display("USD",Locale.US))
        assertEquals("$0",BigDecimal.ZERO.display("USD",Locale.US,compact=true))
        assertEquals("$12,400.50",BigDecimal("12400.50").display("USD",Locale.US,compact=true))
        for ((locale, fraction) in listOf(Locale.GERMANY to ",00", Locale.forLanguageTag("zh-Hant") to ".00")) {
            val full = whole.display("USD",locale)
            assertTrue(full.contains(fraction))
            assertEquals(full.replace(fraction,""),whole.display("USD",locale,compact=true))
        }
    }

    @Test fun blankAdjustmentsAreZeroAndTaxIsBounded() {
        val e = invoice()
        fun adjusted(rate: String, discount: String = "") = e.copy(doc=e.doc.copy(rate=rate,discount=discount))
        assertTrue(adjusted("").valid())
        assertEquals(e.totals,adjusted("").totals)
        assertTrue(adjusted("100").valid())
        assertFalse(adjusted("100.000001").valid())
        assertFalse(adjusted("abc").valid())
        assertFalse(adjusted("", "-1").valid())
        assertFalse(invoice("").valid())
    }

    @Test fun TC_FIN_01_exactLineDiscountTaxAndHalfUp() {
        val e = invoice()
        val lines = listOf("3" to "33.33","2" to "19.99","7" to "0.10").mapIndexed { i,(qty,price) ->
            Line(e.doc.id,i,"Service",qty,price)
        }
        val totals = e.copy(doc=e.doc.copy(rate="8.25",discount="5"),lines=lines).totals
        assertEquals(BigDecimal("140.67"),totals.subtotal)
        assertEquals(BigDecimal("7.03"),totals.discount)
        assertEquals(BigDecimal("11.03"),totals.tax)
        assertEquals(BigDecimal("144.67"),totals.total)
        assertEquals(BigDecimal("0.01"),invoice("0.005").totals.total)
        assertEquals(BigDecimal("275.00"),invoice("250").copy(doc=e.doc.copy(rate="10")).totals.total)
    }

    @Test fun TC_FIN_01_inclusiveFixedDiscount() {
        val e = invoice()
        val totals = e.copy(doc=e.doc.copy(rate="10",taxMode=TaxMode.INCLUSIVE,discount="100",
            discountKind=DiscountKind.FIXED)).totals
        assertEquals(BigDecimal("1100.00"),totals.total)
        assertEquals(BigDecimal("100.00"),totals.tax)
    }

    @Test fun TC_FIN_02_partialPaidAndReceipt() {
        val today = LocalDate.parse("2026-01-10")
        val partial = invoice().pay(BigDecimal("400.00"),today)
        assertEquals(Status.PARTIAL,partial.status(today))
        assertEquals(BigDecimal("800.00"),partial.totals.balance)
        for (amount in listOf("800.01","0","-1","0.001")) {
            assertThrows(IllegalArgumentException::class.java) { partial.pay(BigDecimal(amount),today) }
        }
        val paid = partial.pay(BigDecimal("800"),today)
        assertEquals(BigDecimal("0.00"),paid.totals.balance)
        assertEquals(Status.PAID,paid.status(today))
        val book = Ledger(entries=listOf(paid)).convert(paid)
        assertEquals(Kind.RECEIPT,book.entries.first().doc.kind)
        assertEquals(paid.doc.number,book.entries.first().doc.source)
        assertEquals(2,book.convert(paid).entries.size)
    }

    @Test fun TC_FIN_03_estimateRetainsHistory() {
        val e = invoice(number="EST-001")
        val estimate = e.copy(doc=e.doc.copy(kind=Kind.ESTIMATE,rate="10",discount="2.5"))
        val (bill,original) = Ledger(entries=listOf(estimate)).convert(estimate).entries
        assertEquals(Status.CONVERTED,original.status())
        assertEquals("EST-001",bill.doc.source)
        assertEquals("INV-001",bill.doc.number)
        assertEquals(estimate.doc.client,bill.doc.client)
        assertEquals(estimate.totals,bill.totals)
        assertEquals(estimate.lines.first().copy(doc=bill.doc.id),bill.lines.single())
        assertThrows(IllegalArgumentException::class.java) { Ledger().convert(original) }
    }

    @Test fun TC_FIN_04_overdueExcludesDraftsReceiptsAndOtherCurrencies() {
        val today = LocalDate.parse("2026-01-16")
        val partial = invoice().pay(BigDecimal("400"),today)
        assertEquals(Status.OVERDUE,partial.status(today))
        assertEquals(Status.PARTIAL,partial.status(today.minusDays(1)))
        val next = invoice("100")
        val summary = Receivables(listOf(partial,invoice().pay(BigDecimal("1200"),today),
            next.copy(doc=next.doc.copy(due="2026-01-31")),next.copy(doc=next.doc.copy(draft=true)),
            next.copy(doc=next.doc.copy(currency="EUR")),next.copy(doc=next.doc.copy(kind=Kind.RECEIPT))),"USD",today)
        assertEquals(BigDecimal("800.00"),summary.overdue)
        assertEquals(BigDecimal("100.00"),summary.pending)
        assertEquals(BigDecimal("2500.00"),summary.overdue+summary.pending+summary.paid)
    }
}
