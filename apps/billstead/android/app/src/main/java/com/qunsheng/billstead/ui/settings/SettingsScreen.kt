package com.qunsheng.billstead.ui.settings

import android.app.Activity
import android.content.Intent
import android.graphics.*
import android.net.Uri
import android.util.Base64
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.ChevronRight
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import com.qunsheng.billstead.AppConfig
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.design.*
import com.qunsheng.billstead.model.*
import com.qunsheng.billstead.ui.*
import java.io.ByteArrayOutputStream
import java.util.Locale

@Composable
private fun Setting(id: Int, click: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick=click).heightIn(min=56.dp).padding(horizontal=16.dp),
        verticalAlignment=Alignment.CenterVertically) {
        Text(s(id),Modifier.weight(1f))
        Icon(Icons.Outlined.ChevronRight,null,tint=colors.onSurfaceVariant)
    }
    Hairline()
}

@Composable
fun SettingsScreen(activity: Activity, vm: BillsteadModel) {
    val ctx = LocalContext.current
    var language by remember { mutableStateOf(false) }
    var restoring by remember { mutableStateOf(false) }
    val save = rememberLauncherForActivityResult(CreateDocument("application/zip")) { uri ->
        if (uri!=null) vm.work({
            checkNotNull(ctx.contentResolver.openOutputStream(uri,"wt")).use { vm.backup.write(it) }
        }) { vm.notice(R.string.saved) }
    }
    val restore = rememberLauncherForActivityResult(OpenDocument()) { uri ->
        if (uri!=null) vm.work({
            checkNotNull(ctx.contentResolver.openInputStream(uri)).use { vm.backup.restore(it) }
        }) { vm.install(it); vm.notice(R.string.saved) }
    }
    if (restoring) Confirm(R.string.replace,{ restoring=false }) {
        restoring=false
        vm.safe { restore.launch(arrayOf("application/zip","application/octet-stream","application/x-zip-compressed")) }
    }
    if (language) AlertDialog(onDismissRequest={ language=false },title={ Text(s(R.string.language)) },
        text={
            Column(Modifier.verticalScroll(rememberScrollState())) {
                (listOf("")+languages).forEach { tag ->
                    val locale = Locale.forLanguageTag(tag)
                    val name = if (tag.isEmpty()) s(R.string.system_lang) else locale.getDisplayName(locale)
                    TextButton({
                        vm.tag=tag
                        vm.prefs.edit().putString("language",tag).apply()
                        language=false
                    },Modifier.fillMaxWidth()) { Text(name) }
                }
            }
        },confirmButton={ TextButton({ language=false }) { Text(s(R.string.cancel)) } })
    Header(s(R.string.settings),vm::back)
    Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp)) {
        val pro = vm.billing.pro
        Row(Modifier.fillMaxWidth().background(colors.surfaceVariant,control).clickable(enabled=!pro) { vm.askPro() }
            .padding(16.dp),verticalAlignment=Alignment.CenterVertically,
            horizontalArrangement=Arrangement.spacedBy(12.dp)) {
            Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(4.dp)) {
                Text(s(R.string.pro),fontFamily=serif,fontWeight=FontWeight.SemiBold,
                    fontSize=20.sp,lineHeight=25.sp,color=colors.primary)
                Text(s(if (pro) R.string.unlocked else R.string.pro_subtitle),
                    fontSize=13.sp,lineHeight=18.sp,color=colors.onSurfaceVariant)
            }
            Icon(if (pro) Icons.Outlined.CheckCircle else Icons.Outlined.ChevronRight,null,tint=colors.primary)
        }
        Spacer(Modifier.height(12.dp))
        Column(Modifier.background(colors.surface,control)) {
            Setting(R.string.language) { language=true }
            Setting(R.string.privacy) { vm.privacy(activity) }
            Setting(R.string.profile) { vm.screen=Screen.PROFILE }
            Setting(R.string.directory) { vm.screen=Screen.DIRECTORY }
            Setting(R.string.backup) { vm.safe { save.launch("Billstead.zip") } }
            Setting(R.string.restore_zip) { restoring=true }
            Setting(R.string.restore) { vm.billing.refresh(true) }
            Setting(R.string.rate_app) {
                vm.safe {
                    val path = "details?id="+activity.packageName
                    try {
                        activity.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("market://"+path)).setPackage("com.android.vending"))
                    } catch (_: android.content.ActivityNotFoundException) {
                        activity.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://play.google.com/store/apps/"+path)))
                    }
                }
            }
            Setting(R.string.feedback) {
                vm.safe { activity.startActivity(Intent(Intent.ACTION_SENDTO,Uri.parse("mailto:"+AppConfig.SUPPORT))) }
            }
            Setting(R.string.licenses) { vm.screen=Screen.LICENSE }
        }
    }
}

@Composable
fun LicenseScreen(vm: BillsteadModel) {
    Header(s(R.string.licenses),vm::back)
    val ctx = LocalContext.current
    val license = remember { ctx.assets.open("OFL-SourceSerif4.txt").bufferedReader().use { it.readText() } }
    Text(license,Modifier.verticalScroll(rememberScrollState()).padding(16.dp))
}

@Composable
fun ProfileScreen(vm: BillsteadModel) {
    val ctx = LocalContext.current
    val p = vm.book.profile
    fun update(profile: Profile) = vm.update(vm.book.copy(profile=profile))
    val pick = rememberLauncherForActivityResult(PickVisualMedia()) { uri ->
        if (uri!=null) vm.work({
            val options = BitmapFactory.Options().apply { inJustDecodeBounds=true; inSampleSize=1 }
            fun decode() = checkNotNull(ctx.contentResolver.openInputStream(uri)).use {
                BitmapFactory.decodeStream(it,null,options)
            }
            decode()
            require(options.outWidth>0 && options.outHeight>0)
            while (maxOf(options.outWidth,options.outHeight)/options.inSampleSize>512) options.inSampleSize*=2
            options.inJustDecodeBounds=false
            val bitmap = checkNotNull(decode())
            val bytes = ByteArrayOutputStream()
            check(bitmap.compress(Bitmap.CompressFormat.PNG,100,bytes))
            Base64.encodeToString(bytes.toByteArray(),Base64.NO_WRAP)
        }) { update(p.copy(logo=it)) }
    }
    Header(s(R.string.profile),vm::back)
    Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement=Arrangement.spacedBy(10.dp)) {
        if (p.logo.isNotBlank()) {
            val logo = remember(p.logo) {
                val bytes = Base64.decode(p.logo,Base64.DEFAULT)
                BitmapFactory.decodeByteArray(bytes,0,bytes.size)
            }
            if (logo!=null) Image(logo.asImageBitmap(),s(R.string.logo),Modifier.size(96.dp))
            TextButton({ update(p.copy(logo="")) }) { Text(s(R.string.clear)) }
        }
        Action(s(R.string.logo),secondary=true) {
            vm.safe { pick.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly)) }
        }
        Field(R.string.name,p.name) { update(p.copy(name=it)) }
        Field(R.string.address,p.address) { update(p.copy(address=it)) }
        Field(R.string.currency,p.currency) {
            val code = it.uppercase().take(3)
            if (currencyValid(code)) vm.code=code
            update(p.copy(currency=code))
        }
        if (!currencyValid(p.currency)) Text(s(R.string.currency),color=colors.error)
        Field(R.string.tax,p.rate,decimal=true) { update(p.copy(rate=it)) }
        Field(R.string.prefix,p.prefix) { update(p.copy(prefix=it.filter(Char::isLetterOrDigit).take(12))) }
        val papers = listOf("A4",s(R.string.letter))
        Choice(papers[p.paper.ordinal],papers,p.paper.ordinal) { update(p.copy(paper=PaperSize.entries[it])) }
    }
}
