package com.qunsheng.billstead.ui.editor

import android.app.Activity
import android.app.DatePickerDialog
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.design.*
import com.qunsheng.billstead.model.*
import com.qunsheng.billstead.ui.*
import java.time.LocalDate

@Composable
fun DocumentEditorScreen(activity: Activity, vm: BillsteadModel, e: Entry) {
    val context = LocalContext.current
    val d = e.doc
    val t = e.totals
    val editable = e.payments.isEmpty() && !d.converted && d.kind != Kind.RECEIPT
    var signing by remember(d.id) { mutableStateOf(false) }
    var deleting by remember(d.id) { mutableStateOf(false) }
    var payment by remember(d.id) { mutableStateOf("") }
    var editing by remember(d.id) { mutableStateOf(!e.valid()) }
    fun save(next: Entry) {
        vm.update(vm.book.replace(next.copy(doc=next.doc.copy(draft=d.draft || !next.valid()))))
    }
    fun change(doc: Document) = save(e.copy(doc=doc))
    fun lines(values: List<Line>) = save(e.copy(lines=values.mapIndexed { i,l -> l.copy(position=i) }))
    fun convert() {
        if (e.valid()) vm.convert(e) else vm.notice(R.string.invalid)
    }
    fun date(start: Boolean) {
        val old = LocalDate.parse(if (start) d.issued else d.due)
        DatePickerDialog(context,{ _,year,month,day ->
            val value = LocalDate.of(year,month+1,day).toString()
            change(if (start) d.copy(issued=value) else d.copy(due=value))
        },old.year,old.monthValue-1,old.dayOfMonth).show()
    }
    if (signing) SignaturePadDialog({ signing=false }) { change(d.copy(signature=it)); signing=false }
    if (deleting) Confirm(R.string.delete_confirm,{ deleting=false }) {
        vm.update(vm.book.copy(entries=vm.book.entries-e))
        vm.back()
    }
    Column(Modifier.fillMaxSize()) {
        Header(d.number,vm::back) {
            StatusBadge(e.status())
            Glyph(Icons.Outlined.IosShare,R.string.preview) { vm.requestPreview(e) }
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement=Arrangement.spacedBy(10.dp)) {
            Row(Modifier.fillMaxWidth().background(colors.surfaceVariant,control).padding(3.dp)) {
                Kind.entries.forEach { kind ->
                    val active = kind == d.kind
                    val canConvert = (kind==Kind.INVOICE && d.kind==Kind.ESTIMATE && !d.converted) ||
                        (kind==Kind.RECEIPT && e.status()==Status.PAID)
                    Box(Modifier.weight(1f).background(if (active) colors.surface else colors.surfaceVariant,control)
                        .heightIn(min=44.dp).clickable(enabled=canConvert) { convert() },contentAlignment=Alignment.Center) {
                        Text(s(kind.label()),fontSize=14.sp,color=if (active || canConvert) colors.onSurface else colors.onSurfaceVariant)
                    }
                }
            }
            if (d.source.isNotEmpty()) {
                val source = vm.book.entries.find { it.doc.number == d.source }
                Text(d.source + " → " + d.number + "   " +
                    (source?.totals?.total?.display(d.currency,LocalLocale.current) ?: ""))
            }
            Column(Modifier.background(colors.surface,control).padding(12.dp),verticalArrangement=Arrangement.spacedBy(6.dp)) {
                if (editable && editing) {
                    Field(R.string.client,d.client) { change(d.copy(client=it)) }
                    Field(R.string.address,d.address) { change(d.copy(address=it)) }
                    if (vm.book.clients.isNotEmpty()) Choice(s(R.string.clients),vm.book.clients.map { it.name },-1) {
                        val customer = vm.book.clients[it]
                        change(d.copy(client=customer.name,address=customer.address))
                    }
                } else {
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Text(d.client,Modifier.weight(1f),fontWeight=FontWeight.SemiBold)
                        if (editable) Glyph(Icons.Outlined.Edit,R.string.edit) { editing=true }
                    }
                }
                Hairline()
                Row {
                    TextButton({ date(true) },Modifier.weight(1f),enabled=editable) { Text(s(R.string.issued)+" "+d.issued) }
                    TextButton({ date(false) },Modifier.weight(1f),enabled=editable) { Text(s(R.string.due)+" "+d.due) }
                }
            }
            Row(verticalAlignment=Alignment.CenterVertically) {
                Text(s(R.string.lines),Modifier.weight(1f),fontWeight=FontWeight.SemiBold)
                if (editable) TextButton({ editing=true; lines(e.lines+Line(d.id,e.lines.size)) }) {
                    Text("＋ " + s(R.string.add_item))
                }
            }
            Column(Modifier.fillMaxWidth().background(colors.surface,control).padding(12.dp),
                verticalArrangement=Arrangement.spacedBy(8.dp)) {
                e.lines.forEachIndexed { i, line ->
                    fun edit(l: Line) = lines(e.lines.toMutableList().also { it[i]=l })
                    if (editable && editing) {
                        Row(verticalAlignment=Alignment.CenterVertically) {
                            Field(R.string.description,line.description,Modifier.weight(1f)) { edit(line.copy(description=it)) }
                            Glyph(Icons.Outlined.Delete,R.string.delete) { lines(e.lines-line) }
                        }
                        if (vm.book.items.isNotEmpty()) Choice(s(R.string.items),vm.book.items.map { it.name },-1) {
                            val item = vm.book.items[it]
                            edit(line.copy(description=item.name,price=item.price,unit=item.unit))
                        }
                        Row(horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                            Field(R.string.qty,line.quantity,Modifier.weight(1f),true) { edit(line.copy(quantity=it)) }
                            Field(R.string.unit,line.unit,Modifier.weight(1f)) { edit(line.copy(unit=it)) }
                            Field(R.string.price,line.price,Modifier.weight(1.4f),true) { edit(line.copy(price=it)) }
                        }
                    }
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Text(line.description,Modifier.weight(1f))
                        Text(line.quantity+" × "+line.price,Modifier.weight(1f),fontSize=12.sp,color=colors.onSurfaceVariant)
                        Money(line.amount(),d.currency,14)
                    }
                    Hairline()
                }
                if (editable && editing) {
                    Field(R.string.currency,d.currency) { change(d.copy(currency=it.uppercase().take(3))) }
                    Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
                        Field(R.string.discount,d.discount,Modifier.weight(1f),true) { change(d.copy(discount=it)) }
                        Field(R.string.tax,d.rate,Modifier.weight(1f),true) { change(d.copy(rate=it)) }
                    }
                    Row {
                        val kinds = listOf("%",d.currency)
                        val modes = listOf(s(R.string.exclusive),s(R.string.inclusive))
                        Choice(kinds[d.discountKind.ordinal],kinds,d.discountKind.ordinal) {
                            change(d.copy(discountKind=DiscountKind.entries[it]))
                        }
                        Choice(modes[d.taxMode.ordinal],modes,d.taxMode.ordinal) {
                            change(d.copy(taxMode=TaxMode.entries[it]))
                        }
                    }
                    Field(R.string.notes,d.notes) { change(d.copy(notes=it)) }
                    TextButton({ editing=false }) { Text(s(R.string.done)) }
                }
                listOf(R.string.subtotal to t.subtotal,R.string.discount to t.discount,R.string.tax to t.tax,
                    R.string.total to t.total,R.string.balance to t.balance).forEach { (id,value) ->
                    Row {
                        Text(s(id) + if (id==R.string.tax) " (" + d.rate.ifEmpty { "0" } + "%)" else "",Modifier.weight(1f))
                        Money(value,d.currency,if (id==R.string.total) 22 else 15,id==R.string.total)
                    }
                }
            }
            if (editable) {
                Row(verticalAlignment=Alignment.CenterVertically) {
                    TextButton({ signing=true },Modifier.weight(1f)) { Text(s(R.string.signature) + if (d.signature.isBlank()) "" else " ✓") }
                    val papers = listOf("A4",s(R.string.letter))
                    Choice(papers[d.paper.ordinal],papers,d.paper.ordinal) { change(d.copy(paper=PaperSize.entries[it])) }
                    if (d.draft) TextButton({
                        if (e.valid()) vm.issue(e) else vm.notice(R.string.invalid)
                    }) { Text(s(R.string.issue)) }
                }
            }
            if (e.valid()) LivePreview(e,vm.book.profile) { vm.requestPreview(e) }
            if (d.kind==Kind.ESTIMATE && !d.converted) Action(s(R.string.convert),click=::convert)
            if (d.kind==Kind.INVOICE) {
                e.payments.forEach { Text(it.date + "   " + it.amount.toBigDecimal().display(d.currency,LocalLocale.current)) }
                if (e.status()==Status.PAID) Action(s(R.string.receipt),click=::convert)
                else Row(verticalAlignment=Alignment.CenterVertically) {
                    Field(R.string.payment,payment,Modifier.weight(1f),true) { payment=it }
                    TextButton({
                        val next = runCatching { e.pay(payment.decimal()) }.getOrNull()
                        if (next == null) vm.notice(R.string.overpayment)
                        else {
                            vm.update(vm.book.replace(next))
                            payment=""
                            if (next.status()==Status.PAID) vm.review.achievement(activity,paid=true) { vm.paywall || vm.storageError }
                        }
                    },Modifier.weight(1f)) { Text(s(R.string.record)) }
                }
            }
            TextButton({ deleting=true }) { Text(s(R.string.delete),color=colors.error) }
        }
        Action(s(R.string.export_pdf),Modifier.fillMaxWidth().padding(16.dp)) { vm.requestPreview(e) }
    }
}
