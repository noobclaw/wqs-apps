package com.qunsheng.billstead.model

import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import java.math.BigDecimal
import java.time.LocalDate
import kotlinx.serialization.Serializable

enum class PaperSize(val width: Int, val height: Int) { A4(595,842), LETTER(612,792) }
enum class TaxMode { EXCLUSIVE, INCLUSIVE }
enum class DiscountKind { PERCENT, FIXED }
enum class Kind { ESTIMATE, INVOICE, RECEIPT }
enum class Status { DRAFT, ESTIMATE, CONVERTED, PENDING, PARTIAL, OVERDUE, PAID, RECEIPT }

@Serializable
data class Entry(val doc: Document, val lines: List<Line>, val payments: List<Payment> = emptyList()) {
    val totals get() = MoneyCalculator.calculate(this)

    fun status(today: LocalDate = LocalDate.now()): Status = when {
        doc.draft -> Status.DRAFT
        doc.converted -> Status.CONVERTED
        doc.kind == Kind.ESTIMATE -> Status.ESTIMATE
        doc.kind == Kind.RECEIPT -> Status.RECEIPT
        totals.balance.signum() == 0 -> Status.PAID
        LocalDate.parse(doc.due) < today -> Status.OVERDUE
        payments.isNotEmpty() -> Status.PARTIAL
        else -> Status.PENDING
    }

    fun valid(): Boolean = doc.client.isNotBlank() && currencyValid(doc.currency) &&
        lines.isNotEmpty() && lines.all { it.description.isNotBlank() && it.price.decimalValid() &&
            it.quantity.decimalValid() && it.quantity.decimal().signum() > 0 } &&
        (doc.rate.isEmpty() || doc.rate.decimalValid()) && doc.rate.decimal() <= BigDecimal("100") &&
        (doc.discount.isEmpty() || doc.discount.decimalValid()) &&
        doc.discount.decimal() <= (if (doc.discountKind == DiscountKind.PERCENT) BigDecimal("100") else totals.subtotal) &&
        totals.total.signum() > 0 && totals.balance.signum() >= 0 &&
        LocalDate.parse(doc.issued) <= LocalDate.parse(doc.due)

    fun pay(amount: BigDecimal, date: LocalDate = LocalDate.now()): Entry {
        require(valid() && doc.kind == Kind.INVOICE && amount.signum() > 0 &&
            amount.compareTo(amount.money()) == 0)
        require(amount <= totals.balance)
        return copy(doc = doc.copy(draft = false), payments = payments +
            Payment(doc = doc.id, amount = amount.money().toPlainString(), date = date.toString()))
    }
}

@Serializable
data class Ledger(
    val entries: List<Entry> = emptyList(),
    val clients: List<Client> = emptyList(),
    val items: List<Item> = emptyList(),
    val profile: Profile = Profile(),
    val version: Int = 1
) {
    fun replace(e: Entry) = copy(entries = listOf(e) + entries.filterNot { it.doc.id == e.doc.id })

    fun create(kind: Kind, source: Entry? = null): Ledger {
        val prefix = when (kind) {
            Kind.ESTIMATE -> "EST"
            Kind.INVOICE -> profile.prefix.trim().ifEmpty { "INV" }
            Kind.RECEIPT -> "REC"
        }
        var index = when (kind) {
            Kind.INVOICE -> profile.sequence
            Kind.ESTIMATE -> profile.estimateSequence
            Kind.RECEIPT -> profile.receiptSequence
        }
        var number: String
        val numbers = entries.mapTo(hashSetOf()) { it.doc.number }
        do {
            number = prefix + "-" + (++index).toString().padStart(3,'0')
        } while (number in numbers)
        val base = Document(number = number, kind = kind, paper = profile.paper,
            rate = profile.rate.ifEmpty { "0" }, currency = profile.currency)
        val doc = source?.doc?.copy(id = base.id, number = number, kind = kind, source = source.doc.number,
            issued = base.issued, due = base.due, draft = false, converted = false) ?: base
        val lines = source?.lines?.map { it.copy(doc = doc.id) } ?: listOf(Line(doc.id, 0))
        val updated = copy(profile = when (kind) {
            Kind.INVOICE -> profile.copy(sequence = index)
            Kind.ESTIMATE -> profile.copy(estimateSequence = index)
            Kind.RECEIPT -> profile.copy(receiptSequence = index)
        })
        return updated.replace(Entry(doc, lines))
    }

    fun convert(e: Entry): Ledger {
        require(e.valid() && !e.doc.converted)
        return when (e.doc.kind) {
            Kind.ESTIMATE -> replace(e.copy(doc = e.doc.copy(draft = false, converted = true)))
                .create(Kind.INVOICE, e)
            Kind.INVOICE -> {
                require(e.status() == Status.PAID)
                val receipt = entries.find { it.doc.kind == Kind.RECEIPT && it.doc.source == e.doc.number }
                if (receipt == null) create(Kind.RECEIPT, e) else replace(receipt)
            }
            Kind.RECEIPT -> error("Receipt")
        }
    }
}
