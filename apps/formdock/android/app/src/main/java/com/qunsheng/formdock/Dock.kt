package com.qunsheng.formdock

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource as tr
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.qunsheng.formdock.R
import java.text.DateFormat
import java.util.Date

@Composable fun Dock(vm: Workspace, importFile: () -> Unit) {
    var filter by remember { mutableIntStateOf(0) }
    val docs = vm.docs
    val active = docs.firstOrNull()
    var deleting by remember { mutableStateOf<Draft?>(null) }
    val groups = listOf(docs, docs.filterNot { it.inspection.ready }, docs.filter { it.inspection.ready },
        docs.filter { it.inspection.hasSignature })
    val labels = listOf(R.string.all,R.string.needs,R.string.ready,R.string.signed)
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.padding(start=18.dp,end=6.dp,top=12.dp,bottom=12.dp),
            verticalAlignment=Alignment.CenterVertically) {
            Heading("FormDock",if (large) 23 else 36,Modifier.weight(1f))
            Tool(Icons.Outlined.IosShare,tr(R.string.share)) { vm.push(Screen.SHARE) }
            Tool(Icons.Outlined.Settings,tr(R.string.settings)) { vm.push(Screen.SETTINGS) }
        }
        LazyColumn(Modifier.weight(1f),contentPadding=PaddingValues(horizontal=18.dp,vertical=6.dp)) {
            if (active != null) item {
                val info = active.inspection
                Surface(Modifier.fillMaxWidth(),shape=panel,shadowElevation=2.dp) {
                    Column(Modifier.padding(16.dp),verticalArrangement=Arrangement.spacedBy(12.dp)) {
                        Row(verticalAlignment=Alignment.CenterVertically) {
                            Icon(Icons.Outlined.MyLocation,null,Modifier.size(17.dp),tint=colors.primary)
                            Text(tr(R.string.inspection).uppercase(LocalConfiguration.current.locales[0]),
                                Modifier.weight(1f).padding(start=6.dp),fontSize=11.sp,fontFamily=FontFamily.Monospace,
                                letterSpacing=1.sp,color=colors.primary,fontWeight=FontWeight.Bold)
                            if (!large) Text("•  " + tr(if (info.ready) R.string.ready else R.string.draft),
                                fontSize=12.sp,color=if (info.ready) signed else blank)
                        }
                        Heading(active.name,20)
                        DocumentInspectionBar(info) { vm.open(active,it) }
                        val first = info.blankPages.firstOrNull()
                        Text(tr(R.string.progress,info.filledPages,active.pages) + "   ·   " +
                            when {
                                first != null -> tr(R.string.missing,first)
                                !info.hasSignature -> tr(R.string.needs)
                                else -> tr(R.string.ready)
                            },color=if (info.ready) signed else blank,style=digits,fontSize=13.sp)
                        Button({ vm.open(active) },Modifier.fillMaxWidth().heightIn(min=46.dp).testTag("continue"),
                            shape=corner,colors=ButtonDefaults.buttonColors(containerColor=colors.onSurface,contentColor=colors.surface)) {
                            Text(tr(R.string.resume),fontSize=16.sp)
                            if (!large) Icon(Icons.AutoMirrored.Outlined.ArrowForward,null,Modifier.padding(start=8.dp).size(18.dp))
                        }
                    }
                }
                Row(Modifier.fillMaxWidth().padding(vertical=18.dp).horizontalScroll(rememberScrollState()),
                    horizontalArrangement=Arrangement.spacedBy(8.dp)) {
                    groups.forEachIndexed { index, group ->
                        val selected = index == filter
                        Text(tr(labels[index])+" "+group.size,Modifier.clip(CircleShape)
                            .background(if (selected) colors.onSurface else colors.surfaceVariant)
                            .clickable { filter = index }.padding(horizontal=19.dp,vertical=10.dp),
                            color=if (selected) colors.surface else colors.onSurface,style=digits,fontSize=14.sp)
                    }
                }
            }
            items(groups[filter],key={it.hash}) { doc ->
                val ok = doc.inspection.ready
                val color = when {
                    doc.hasDigitalSignature -> colors.error
                    ok -> signed
                    else -> blank
                }
                Row(Modifier.fillMaxWidth().clickable { vm.open(doc) }.padding(vertical=14.dp),
                    verticalAlignment=Alignment.CenterVertically) {
                    Icon(when {
                        doc.hasDigitalSignature -> Icons.Outlined.Warning
                        ok -> Icons.Outlined.Verified
                        else -> Icons.Outlined.Draw
                    },null,Modifier.size(38.dp).background(color.copy(alpha=.09f),CircleShape).padding(7.dp),color)
                    Column(Modifier.weight(1f).padding(horizontal=10.dp)) {
                        Text(doc.name,Modifier.horizontalScroll(rememberScrollState()),fontWeight=FontWeight.SemiBold,maxLines=1)
                        val date = DateFormat.getDateInstance(DateFormat.SHORT,LocalConfiguration.current.locales[0])
                        Text(tr(R.string.subtitle,doc.pages,doc.fields.size)+" · "+date.format(Date(doc.modified)),
                            style=digits,fontSize=12.sp,maxLines=1,overflow=TextOverflow.Ellipsis,color=colors.onSurfaceVariant)
                        Text(tr(when {
                            doc.hasDigitalSignature -> R.string.cert
                            ok -> R.string.ready
                            else -> R.string.needs
                        }),color=color,fontSize=12.sp)
                    }
                    Tool(Icons.Outlined.Delete,tr(R.string.delete),vm.pendingEdits==0) { deleting=doc }
                }
                HorizontalDivider(color=colors.outlineVariant)
            }
        }
        deleting?.let { doc ->
            AlertDialog(onDismissRequest={ deleting=null },title={ Text(tr(R.string.delete)+" · "+doc.name) },
                confirmButton={ TextButton({ deleting=null; vm.deleteDocument(doc) }) { Text(tr(R.string.delete)) } },
                dismissButton={ TextButton({ deleting=null }) { Text(tr(R.string.cancel)) } })
        }
        Surface(shadowElevation=3.dp) {
            val stackButtons = large || LocalConfiguration.current.screenWidthDp < 360
            val primary: @Composable (Modifier) -> Unit = {
                Action(tr(R.string.import_pdf),it.testTag("import"),Icons.Outlined.Add,click=importFile)
            }
            val secondary: @Composable (Modifier) -> Unit = {
                Action(tr(R.string.vault),it.testTag("vault"),Icons.Outlined.Inventory2,
                    colors.surfaceVariant,colors.onSurface) { vm.push(Screen.VAULT) }
            }
            if (stackButtons) Column(Modifier.padding(16.dp),verticalArrangement=Arrangement.spacedBy(8.dp)) {
                primary(Modifier.fillMaxWidth())
                secondary(Modifier.fillMaxWidth())
            } else Row(Modifier.fillMaxWidth().padding(16.dp),horizontalArrangement=Arrangement.spacedBy(8.dp)) {
                primary(Modifier.weight(1.12f))
                secondary(Modifier.weight(1f))
            }
        }
    }
}
