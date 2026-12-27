package com.qunsheng.formdock

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource as tr
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.qunsheng.formdock.R

private fun privacy(activity: Activity, vm: Workspace) {
    runCatching { CustomTabsIntent.Builder().build().launchUrl(activity,Uri.parse(AppConfig.PRIVACY)) }
        .onFailure { vm.notice=R.string.failed }
}

val languages = linkedMapOf("en" to "English","zh-Hant" to "繁體中文","zh-CN" to "简体中文",
    "ja" to "日本語","ko" to "한국어","de" to "Deutsch","fr" to "Français",
    "es" to "Español","pt-BR" to "Português (Brasil)","it" to "Italiano")

@Composable fun Settings(vm: Workspace, activity: MainActivity) {
    var choosing by remember { mutableStateOf(false) }
    Sheet(vm,tr(R.string.settings)) {
        Surface(Modifier.fillMaxWidth(),shape=panel,shadowElevation=2.dp) {
            Row(Modifier.padding(10.dp),verticalAlignment=Alignment.CenterVertically) {
                Link("FormDock Pro",tr(if (vm.billing.pro) R.string.unlocked else R.string.forever),Icons.Outlined.WorkspacePremium) {
                    vm.push(Screen.PRO)
                }
            }
        }
        Link(tr(R.string.language),languages[activity.tag].orEmpty(),Icons.Outlined.Language) { choosing=true }
        Link(tr(R.string.privacy),icon=Icons.Outlined.PrivacyTip) { privacy(activity,vm) }
        HorizontalDivider()
        Text(tr(R.string.default_ink),fontWeight=FontWeight.SemiBold)
        InkPicker(vm.ink) {
            vm.ink=it
            vm.prefs.edit().putString("ink",it.name).apply()
        }
        Text(tr(R.string.format),fontWeight=FontWeight.SemiBold)
        Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(8.dp)) {
            listOf("MM/dd/yyyy","dd/MM/yyyy","yyyy-MM-dd").forEach { str ->
                FilterChip(vm.dateFormat==str,{
                    vm.dateFormat=str
                    vm.prefs.edit().putString("date",str).apply()
                },{ Text(str) })
            }
        }
        Link(tr(R.string.vault),icon=Icons.Outlined.Inventory2) { vm.push(Screen.VAULT) }
        Link(tr(R.string.backup),icon=Icons.Outlined.Save) { vm.push(Screen.BACKUP) }
        Link(tr(R.string.rate),icon=Icons.Outlined.StarOutline) {
            runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW,
                Uri.parse("market://details?id=${activity.packageName}")).setPackage("com.android.vending")) }
                .recoverCatching { activity.startActivity(Intent(Intent.ACTION_VIEW,
                    Uri.parse("https://play.google.com/store/apps/details?id=${activity.packageName}"))) }
                .onFailure { vm.notice=R.string.failed }
        }
        Link(tr(R.string.feedback),icon=Icons.Outlined.Email) {
            runCatching { activity.startActivity(Intent(Intent.ACTION_SENDTO,Uri.parse("mailto:lineascription@gmail.com"))) }
                .onFailure { vm.notice=R.string.failed }
        }
        Link(tr(R.string.fonts),icon=Icons.Outlined.TextFields) { vm.push(Screen.LICENSE) }
    }
    if (choosing) AlertDialog(onDismissRequest={ choosing=false },title={Text(tr(R.string.language))},
        text={ Column(Modifier.verticalScroll(rememberScrollState())) {
            languages.forEach { (tag,label) ->
                TextButton({
                    choosing=false
                    vm.prefs.edit().putString("locale",tag).apply()
                    activity.tag=tag
                },Modifier.fillMaxWidth().testTag("locale-$tag")) { Text(label) }
            }
        } },confirmButton={ TextButton({choosing=false}) { Text(tr(R.string.cancel)) } })
}

@Composable fun PaywallScreen(vm: Workspace, activity: Activity) {
    val play = vm.billing
    LaunchedEffect(Unit) { play.refresh() }
    LaunchedEffect(play.pro) { if (play.pro && vm.screen==Screen.PRO) vm.back() }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(18.dp),
        horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(15.dp)) {
        Box(Modifier.fillMaxWidth().grid(colors.primary.copy(alpha=.2f))) {
            // The raw PNG avoids loading an adaptive drawable through Compose's resource painter.
            Image(painterResource(R.drawable.nib),null,Modifier.align(Alignment.Center).size(78.dp).clip(panel))
            Box(Modifier.align(Alignment.TopEnd)) {
                Tool(Icons.Outlined.Close,tr(R.string.back)) { vm.back() }
            }
        }
        Text(tr(R.string.used,minOf(2,vm.receipts.size)),style=digits,color=colors.primary)
        Text(tr(R.string.forever),fontFamily=display,fontWeight=FontWeight.SemiBold,
            fontSize=36.sp,lineHeight=40.sp,textAlign=TextAlign.Center)
        listOf(
            Triple(Icons.Outlined.AllInclusive,R.string.unlimited,R.string.clean),
            Triple(Icons.Outlined.Inventory2,R.string.signatures,R.string.reuse),
            Triple(Icons.Outlined.Layers,R.string.every,R.string.stamp),
            Triple(Icons.Outlined.Security,R.string.offline,R.string.local)
        ).forEach { (icon,title,detail) ->
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
                Icon(icon,null,Modifier.background(colors.primary.copy(alpha=.09f),corner).padding(10.dp),colors.primary)
                Column(Modifier.padding(start=12.dp)) {
                    Text(tr(title),fontWeight=FontWeight.Bold)
                    Text(tr(detail),color=colors.onSurfaceVariant,fontSize=14.sp)
                }
            }
        }
        Surface(Modifier.fillMaxWidth().border(1.dp,colors.primary,panel),shape=panel) {
            if (large) {
                Column(Modifier.padding(16.dp)) {
                    Heading("FormDock Pro",20)
                    Heading(play.price ?: tr(R.string.store_error),19)
                    Text(tr(R.string.once),color=colors.primary)
                }
            } else Row(Modifier.padding(16.dp),verticalAlignment=Alignment.CenterVertically) {
                Heading("FormDock Pro",19,Modifier.weight(1f))
                Column(Modifier.weight(1f),horizontalAlignment=Alignment.End) {
                    Heading(play.price ?: tr(R.string.store_error),if (play.price==null) 14 else 25)
                    Text(tr(R.string.once),color=colors.primary,fontSize=13.sp)
                }
            }
        }
        Text(tr(R.string.promise),color=colors.onSurfaceVariant,textAlign=TextAlign.Center)
        Button({ play.unlock(activity) },Modifier.fillMaxWidth().heightIn(min=54.dp),
            enabled=!play.purchasing && !play.pro,shape=corner) {
            Text(tr(R.string.unlock),fontSize=17.sp)
        }
        if (large) {
            TextButton({ play.refresh(true) }) { Text(tr(R.string.restore)) }
            TextButton({ privacy(activity,vm) }) { Text(tr(R.string.privacy)) }
        } else Row(verticalAlignment=Alignment.CenterVertically) {
            TextButton({ play.refresh(true) },Modifier.weight(1f)) { Text(tr(R.string.restore)) }
            Text("·")
            TextButton({ privacy(activity,vm) },Modifier.weight(1f)) { Text(tr(R.string.privacy)) }
        }
    }
}
