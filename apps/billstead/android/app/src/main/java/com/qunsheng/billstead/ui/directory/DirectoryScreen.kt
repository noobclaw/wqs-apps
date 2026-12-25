package com.qunsheng.billstead.ui.directory

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.unit.*
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.design.*
import com.qunsheng.billstead.model.*
import com.qunsheng.billstead.ui.*

@Composable
fun DirectoryScreen(vm: BillsteadModel) {
    val ctx = LocalContext.current
    var clients by remember { mutableStateOf(true) }
    var query by remember { mutableStateOf("") }
    var name by remember(clients) { mutableStateOf("") }
    var detail by remember(clients) { mutableStateOf("") }
    var unit by remember(clients) { mutableStateOf("") }
    var editing by remember(clients) { mutableStateOf("") }
    val book = vm.book
    val table = if (clients) "clients" else "catalog"
    val save = rememberLauncherForActivityResult(CreateDocument("text/csv")) { uri ->
        if (uri!=null) vm.work({
            checkNotNull(ctx.contentResolver.openOutputStream(uri)).use { vm.backup.csv(book,table,it) }
        }) { vm.notice(R.string.saved) }
    }
    val load = rememberLauncherForActivityResult(OpenDocument()) { uri ->
        if (uri!=null) vm.work({
            checkNotNull(ctx.contentResolver.openInputStream(uri)).use { vm.backup.importCsv(book,clients,it) }
        }) { vm.update(it) }
    }
    Header(s(R.string.directory),vm::back)
    Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp),verticalArrangement=Arrangement.spacedBy(6.dp)) {
        Row(horizontalArrangement=Arrangement.spacedBy(6.dp)) {
            Action(s(R.string.clients),Modifier.weight(1f),!clients) { clients=true }
            Action(s(R.string.items),Modifier.weight(1f),clients) { clients=false }
        }
        Field(R.string.name,name) { name=it }
        Field(if (clients) R.string.address else R.string.price,detail,decimal=!clients) { detail=it }
        if (!clients) Field(R.string.unit,unit) { unit=it }
        Action(s(R.string.save),enabled=name.isNotBlank() && (clients || detail.decimalValid())) {
            val full = if (clients) book.clients.size>=5 else book.items.size>=10
            if (!vm.billing.pro && full && editing.isBlank()) vm.askPro()
            else {
                val id = editing.ifEmpty { uid() }
                if (clients) vm.update(book.copy(clients=book.clients.filterNot { it.id==id }+Client(id,name,detail)))
                else vm.update(book.copy(items=book.items.filterNot { it.id==id }+Item(id,name,detail,unit)))
                name=""; detail=""; unit=""; editing=""
            }
        }
        Row {
            TextButton({ vm.safe { save.launch("$table.csv") } }) { Text(s(R.string.csv_out)) }
            TextButton({
                if (vm.billing.pro) vm.safe { load.launch(arrayOf("text/*","application/csv")) }
                else vm.askPro()
            }) { Text(s(R.string.csv_in)) }
        }
        Field(R.string.search,query) { query=it }
        val rows = if (clients) book.clients.map { Item(it.id,it.name,it.address) } else book.items
        rows.filter { it.name.contains(query,true) }.forEach { row ->
            Hairline()
            Row(verticalAlignment=Alignment.CenterVertically) {
                Text(row.name+"  "+row.price+" "+row.unit,Modifier.weight(1f).clickable {
                    editing=row.id; name=row.name; detail=row.price; unit=row.unit
                }.padding(10.dp))
                Glyph(Icons.Outlined.Delete,R.string.delete) {
                    if (clients) vm.update(book.copy(clients=book.clients.filterNot { it.id==row.id }))
                    else vm.update(book.copy(items=book.items-row))
                }
            }
        }
    }
}
