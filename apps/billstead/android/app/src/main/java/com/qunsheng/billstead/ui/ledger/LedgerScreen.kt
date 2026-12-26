package com.qunsheng.billstead.ui.ledger

import android.app.Activity
import android.text.format.DateFormat
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.design.*
import com.qunsheng.billstead.model.*
import com.qunsheng.billstead.ui.*
import java.time.LocalDate
import java.time.format.DateTimeFormatter

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LedgerScreen(activity: Activity, vm: BillsteadModel) {
    val entries = vm.book.entries
    val options = (listOf(vm.book.profile.currency) + entries.map { it.doc.currency }).filter(::currencyValid).distinct()
    val code = vm.code.takeIf { it in options } ?: options.firstOrNull() ?: "USD"
    var filter by remember { mutableStateOf(Filter.ALL) }
    var month by remember { mutableStateOf(false) }
    var today by remember { mutableStateOf(LocalDate.now()) }
    LaunchedEffect(Unit) {
        while (true) {
            kotlinx.coroutines.delay(60000)
            today = LocalDate.now()
        }
    }
    val list = remember(entries,month,today,code) {
        entries.filter { (it.doc.currency == code || !currencyValid(it.doc.currency)) &&
            (!month || it.doc.issued.startsWith(today.toString().take(7))) }
    }
    val summary = remember(list,code,today) { Receivables(list,code,today) }
    val sample = s(R.string.sample_client)
    val locale = LocalLocale.current
    val date = remember(locale) {
        DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(locale, "MMMd"), locale)
    }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(start=20.dp,end=12.dp).heightIn(min=68.dp),
            verticalAlignment=Alignment.CenterVertically) {
            Display(s(R.string.app_name),32,Modifier.weight(1f))
            Glyph(Icons.Outlined.IosShare,R.string.share_card) { vm.screen=Screen.SHARE }
            Glyph(Icons.Outlined.Settings,R.string.settings) { vm.screen=Screen.SETTINGS }
        }
        Hairline()
        LazyColumn(Modifier.weight(1f)) {
            item {
                Column(Modifier.fillMaxWidth().padding(horizontal=20.dp)) {
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Text(s(R.string.outstanding),Modifier.weight(1f),color=colors.onSurfaceVariant)
                        if (options.size > 1) Choice(code,options,options.indexOf(code)) { vm.code=options[it] }
                        val periods = listOf(s(R.string.all_time),s(R.string.month))
                        Choice(periods[if (month) 1 else 0],periods,if (month) 1 else 0) { month=it==1 }
                    }
                    Money(summary.outstanding,code,44,true)
                    ReceivablesLedgerBar(summary) { filter=it }
                }
                Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal=16.dp,vertical=12.dp),
                    horizontalArrangement=Arrangement.spacedBy(5.dp)) {
                    Filter.entries.filter { it != Filter.PENDING || filter == it }.forEach { f ->
                        val active = f == filter
                        Box(Modifier.heightIn(min=44.dp).clickable { filter=f },contentAlignment=Alignment.Center) {
                            Text(s(f.title) + " " + list.count(f::accepts),
                                Modifier.background(if (active) colors.primary else colors.surfaceVariant,control)
                                    .padding(horizontal=8.dp,vertical=7.dp),
                                fontSize=12.sp,lineHeight=16.sp,fontWeight=FontWeight.Medium,
                                color=if (active) colors.onPrimary else colors.onSurface)
                        }
                    }
                }
                Hairline()
            }
            if (list.isEmpty()) item {
                Box(Modifier.fillMaxWidth().padding(24.dp),contentAlignment=Alignment.Center) {
                    TextButton({ vm.create(Kind.INVOICE,sample) }) { Text(s(R.string.sample)) }
                }
            }
            items(list.filter(filter::accepts),key={ it.doc.id }) { e ->
                val d = e.doc
                val swipe = rememberSwipeToDismissBoxState(confirmValueChange = { value ->
                    if (value == SwipeToDismissBoxValue.EndToStart && e.valid() && !d.converted) {
                        if (d.kind == Kind.ESTIMATE) vm.convert(e)
                        else if (d.kind == Kind.INVOICE && e.totals.balance.signum() > 0) {
                            vm.update(vm.book.replace(e.pay(e.totals.balance)))
                            vm.review.achievement(activity,paid=true) { vm.paywall || vm.storageError }
                        }
                    }
                    false
                })
                SwipeToDismissBox(state=swipe,enableDismissFromStartToEnd=false,
                    enableDismissFromEndToStart=e.valid() && !d.converted && d.kind != Kind.RECEIPT &&
                        e.totals.balance.signum()>0,
                    backgroundContent={
                        Box(Modifier.fillMaxSize().background(colors.primary).padding(12.dp),
                            contentAlignment=Alignment.CenterEnd) {
                            Text(s(if (d.kind == Kind.ESTIMATE) R.string.convert else R.string.paid),color=colors.onPrimary)
                        }
                    }) {
                    Column(Modifier.background(colors.surface).fillMaxWidth().clickable { vm.open(e) }) {
                        Row(Modifier.fillMaxWidth().heightIn(min=64.dp).padding(horizontal=20.dp,vertical=8.dp),
                            verticalAlignment=Alignment.CenterVertically) {
                            Column(Modifier.weight(1.45f)) {
                                Text(d.client.ifBlank { s(d.kind.label()) },fontWeight=FontWeight.SemiBold)
                                Text(d.number + " · " + date.format(LocalDate.parse(d.due)),
                                    color=colors.onSurfaceVariant,fontSize=12.sp,
                                    maxLines=1,softWrap=false,overflow=TextOverflow.Ellipsis)
                            }
                            Column(Modifier.weight(1f),horizontalAlignment=Alignment.End) {
                                Money(if (e.status() in listOf(Status.PARTIAL,Status.OVERDUE)) e.totals.balance
                                      else e.totals.total,d.currency)
                                StatusBadge(e.status())
                            }
                        }
                        Hairline()
                    }
                }
            }
        }
        Hairline()
        val footer = Modifier.fillMaxWidth().padding(18.dp)
        if (LocalDensity.current.fontScale >= 1.4f) {
            Column(footer,verticalArrangement=Arrangement.spacedBy(8.dp)) {
                LedgerAction(vm,Kind.INVOICE,Modifier.fillMaxWidth())
                LedgerAction(vm,Kind.ESTIMATE,Modifier.fillMaxWidth())
            }
        } else {
            Row(footer,horizontalArrangement=Arrangement.spacedBy(12.dp)) {
                LedgerAction(vm,Kind.INVOICE,Modifier.weight(1.18f))
                LedgerAction(vm,Kind.ESTIMATE,Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun LedgerAction(vm: BillsteadModel, kind: Kind, modifier: Modifier = Modifier) {
    val estimate = kind == Kind.ESTIMATE
    val title = s(if (estimate) R.string.estimate else R.string.new_invoice)
    Action("＋ " + title,modifier,secondary=estimate,singleLine=true,minHeight=52.dp) {
        vm.create(kind)
    }
}
