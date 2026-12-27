package com.qunsheng.formdock

import android.graphics.RectF
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource as tr
import androidx.compose.ui.unit.dp
import com.qunsheng.formdock.R
import com.qunsheng.formdock.export.drawInk
import java.time.LocalDate
import java.time.format.DateTimeFormatter

private val keys = linkedMapOf("name" to R.string.full_name,"company" to R.string.company,
    "email" to R.string.email,"phone" to R.string.phone,"address" to R.string.address,
    "title" to R.string.title,"tax" to R.string.tax)

@Composable fun VaultScreen(vm: Workspace) {
    val library = vm.vault
    val profiles = library.profiles
    var index by remember { mutableIntStateOf(0) }
    var dialog by remember { mutableStateOf("") }
    var editing by remember { mutableStateOf<String?>(null) }
    val profile = profiles.getOrNull(index)
    val personal = tr(R.string.personal)
    val business = tr(R.string.business)
    val locale = LocalConfiguration.current.locales[0]
    fun update(p: Profile) {
        val list = profiles.toMutableList()
        list[index] = p
        vm.saveVault(library.copy(profiles=list))
    }
    Sheet(vm,tr(R.string.vault)) {
        Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(8.dp)) {
            profiles.forEachIndexed { i,p -> FilterChip(i==index,{ index=i },{ Text(p.name) }) }
            AssistChip({
                if (profiles.isNotEmpty() && !vm.billing.pro) vm.push(Screen.PRO) else dialog="profile"
            },{ Text(tr(R.string.new_profile)) },leadingIcon={ Icon(Icons.Outlined.Add,null) })
        }
        if (profile != null) {
            Row(verticalAlignment=Alignment.CenterVertically) {
                Heading(profile.name,20,Modifier.weight(1f))
                Tool(Icons.Outlined.Edit,tr(R.string.edit)) { dialog="rename" }
                Tool(Icons.Outlined.Delete,tr(R.string.delete)) { dialog="delete" }
            }
            (keys.keys + profile.entries.keys).forEach { key ->
                val id = keys[key]
                val label = if (id==null) key else tr(id)
                val value = profile.entries[key]
                Row(verticalAlignment=Alignment.CenterVertically) {
                    AssistChip({
                        if (vm.editing && value!=null) vm.add(Field(vm.page,value,reused=true))
                        else editing=key
                    },label={
                        Column(Modifier.padding(vertical=8.dp)) {
                            Text(label,color=colors.primary)
                            value?.let { Text(it) }
                        }
                    },modifier=Modifier.weight(1f))
                    Tool(Icons.Outlined.Edit,tr(R.string.edit)) { editing=key }
                    if (value!=null) Tool(Icons.Outlined.Delete,tr(R.string.delete)) {
                        update(profile.copy(entries=profile.entries-key))
                    }
                }
            }
            Link(tr(R.string.custom),icon=Icons.Outlined.Add) {
                if (!vm.billing.pro) vm.push(Screen.PRO) else dialog="custom"
            }
        }
        if (vm.editing) Link(tr(R.string.today),icon=Icons.Outlined.CalendarToday) {
            vm.add(Field(vm.page,LocalDate.now().format(DateTimeFormatter.ofPattern(vm.dateFormat,locale)),reused=true,w=.3f))
        }
        Link(tr(R.string.signatures),icon=Icons.Outlined.Draw) { vm.push(Screen.SIGN) }
    }
    val close = { dialog="" }
    when (dialog) {
        "profile","rename" -> Prompt(tr(R.string.new_profile),
            if (dialog=="rename") profile?.name.orEmpty() else if (profiles.isEmpty()) personal else business,
            close,{ s -> s.isNotBlank() && s.length<=100 && profiles.none { it.name==s } }) { s ->
            if (dialog=="rename" && profile!=null) update(profile.copy(name=s))
            else vm.saveVault(library.copy(profiles=profiles+Profile(s,emptyMap()))) { index=profiles.size }
        }
        "custom" -> Prompt(tr(R.string.custom),close=close,valid={
            it.isNotBlank() && it.length<=100 && it !in keys && it !in profile!!.entries
        }) { editing=it }
        "delete" -> AlertDialog(onDismissRequest=close,title={ Text(tr(R.string.delete)+" · "+profile?.name) },
            confirmButton={ TextButton({
                vm.saveVault(library.copy(profiles=profiles.filterIndexed { i,_ -> i!=index })) { index=0 }
                close()
            }) { Text(tr(R.string.delete)) } },dismissButton={ TextButton(close) { Text(tr(R.string.cancel)) } })
    }
    val key = editing
    if (key!=null && profile!=null) {
        val id = keys[key]
        Prompt(if (id==null) key else tr(id),profile.entries[key].orEmpty(),{ editing=null }) {
            update(profile.copy(entries=profile.entries+(key to it)))
        }
    }
}

@Composable fun InkPicker(chosen: Ink, select: (Ink)->Unit) {
    Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(8.dp)) {
        Ink.entries.forEach { ink ->
            FilterChip(chosen==ink,{select(ink)},{ Text(tr(when(ink) {
                Ink.BLACK -> R.string.black
                Ink.BLUE -> R.string.blue
                Ink.SLATE -> R.string.slate
            })) })
        }
    }
}

@Composable private fun Pad(signature: Signature, modifier: Modifier) {
    Canvas(modifier.background(Color.White,corner).border(1.dp,colors.outlineVariant,corner)) {
        drawInk(drawContext.canvas.nativeCanvas,signature,RectF(0f,0f,size.width,size.height))
    }
}

@Composable fun SignScreen(vm: Workspace) {
    var ink by remember { mutableStateOf(vm.ink) }
    var initials by remember { mutableStateOf(false) }
    var name by remember { mutableStateOf("") }
    var lines by remember { mutableStateOf(emptyList<List<Point>>()) }
    val library = vm.vault
    val label = tr(if (initials) R.string.initials else R.string.sign)
    val pen = Signature(name.trim().ifEmpty { label },ink,lines,initials)
    Sheet(vm,tr(R.string.signatures)) {
        library.signatures.forEachIndexed { index, s ->
            Row(verticalAlignment=Alignment.CenterVertically) {
                Pad(s,Modifier.size(106.dp,46.dp))
                TextButton({ if (vm.editing) vm.add(Field(vm.page,signature=s)) },
                    Modifier.weight(1f),enabled=vm.editing) { Text(s.name) }
                Tool(Icons.Outlined.Delete,tr(R.string.delete)) {
                    vm.saveVault(library.copy(signatures=library.signatures.filterIndexed { i,_ -> i!=index }))
                }
            }
        }
        Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
            FilterChip(!initials,{ initials=false },{ Text(tr(R.string.sign)) })
            FilterChip(initials,{ initials=true },{ Text(tr(R.string.initials)) })
        }
        InkPicker(ink) { ink=it }
        Pad(pen,Modifier.fillMaxWidth().aspectRatio(2.5f).pointerInput(Unit) {
            fun point(v: androidx.compose.ui.geometry.Offset) =
                Point((v.x/size.width).coerceIn(0f,1f),(v.y/size.height).coerceIn(0f,1f))
            detectDragGestures(onDragStart={ lines=lines+listOf(listOf(point(it))) },
                onDragEnd={ lines=lines.filter { it.size>=2 } },
                onDragCancel={ lines=lines.filter { it.size>=2 } }) { change,_ ->
                change.consume()
                lines.lastOrNull()?.let { line ->
                    lines=lines.dropLast(1)+listOf(line+point(change.position))
                }
            }
        })
        Row(verticalAlignment=Alignment.CenterVertically) {
            OutlinedTextField(name,{ if(it.length<=100) name=it },Modifier.weight(1f),singleLine=true,label={ Text(label) })
            TextButton({ lines=emptyList() }) { Text(tr(R.string.clear)) }
        }
        val valid = lines.isNotEmpty() && lines.all { it.size>=2 }
        if (vm.editing) Action(tr(R.string.insert),Modifier.fillMaxWidth(),enabled=valid) {
            vm.add(Field(vm.page,signature=pen))
        }
        Action(tr(R.string.store_ink),Modifier.fillMaxWidth(),enabled=valid) {
            if (library.signatures.isNotEmpty() && !vm.billing.pro) vm.push(Screen.PRO)
            else vm.saveVault(library.copy(signatures=library.signatures+pen)) {
                if (vm.editing) vm.add(Field(vm.page,signature=pen,reused=true))
                else { lines=emptyList(); name="" }
            }
        }
    }
}
