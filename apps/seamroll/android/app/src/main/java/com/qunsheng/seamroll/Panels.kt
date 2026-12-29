package com.qunsheng.seamroll

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.*
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.*
import androidx.compose.ui.unit.*
import kotlinx.coroutines.*

private const val privacyUrl = "https://bigpump.cc/privacy/"
private const val termsUrl = "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"
private const val manageUrl = "https://play.google.com/store/account/subscriptions"

private fun Studio.annualPrice(price: String) = t("yearPrice").replace("{price}",price)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Panels(activity: Activity,panel: String) {
    if (panel.isEmpty()) return
    val s = LocalStudio.current
    val sheet = rememberModalBottomSheetState(skipPartiallyExpanded=true)
    fun close() {
        if (!s.busy && s.panel==panel) s.panel=when(panel) {
            "language","format" -> "settings"
            else -> ""
        }
    }
    ModalBottomSheet(onDismissRequest={close()},sheetState=sheet,containerColor=MaterialTheme.colorScheme.background) {
        BackHandler { close() }
        Column(Modifier.fillMaxWidth().padding(horizontal=16.dp)) {
            Row(verticalAlignment=Alignment.CenterVertically) {
                Text(s.t(if (panel=="paywall") "annual" else panel),Modifier.weight(1f),
                    fontWeight=FontWeight.Bold,fontSize=21.sp,color=if (panel=="paywall") laser else LocalContentColor.current)
                TextButton(onClick={close()},modifier=Modifier.testTag("done")) { Text(s.t("done")) }
            }
            if (s.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            key(panel) {
                if (panel=="paywall") Paywall(activity)
                else Column(Modifier.verticalScroll(rememberScrollState()).padding(bottom=18.dp),horizontalAlignment=Alignment.CenterHorizontally) {
                    when (panel) {
                        "settings" -> Settings(activity)
                        "language" -> languages.forEachIndexed { i,lang ->
                            Entry(lang,languageNames[i],if (s.lang==lang) "✓" else "") { s.language(lang); s.panel="settings" }
                        }
                        "format" -> for (key in formats) Entry(key,s.t(key),if (s.format==key) "✓" else "") { s.choose(key); s.panel="settings" }
                        "blur" -> Bars()
                        "export" -> {
                            Entry("save",s.t("save")) { s.export(activity,if (s.format=="jpeg") "jpeg" else "png",true) }
                            for (kind in listOf(s.format)+(formats-s.format)) {
                                Entry(kind,s.t(kind+"Share")) { s.export(activity,kind,false) }
                            }
                            Entry("shareCard",s.t("card")+" 1080 × 1350") { s.panel="card" }
                            if (!s.roll.isSample && !s.store.pro) Text(s.t("remaining")+" "+maxOf(0,3-s.usage.exports))
                        }
                        "card" -> ShareCard(activity)
                    }
                }
            }
        }
    }
}

private fun external(activity: Activity,s: Studio,url: String) {
    try { activity.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse(url))) }
    catch (_: Exception) { s.message="failure" }
}

@Composable
private fun Entry(key: String,title: String,value: String = "›",action: ()->Unit) {
    Row(Modifier.fillMaxWidth().testTag(key).clickable(enabled=!LocalStudio.current.busy,onClick=action)
        .padding(16.dp),verticalAlignment=Alignment.CenterVertically) {
        Text(title,Modifier.weight(1f),fontWeight=FontWeight.Medium)
        Text(value,Modifier.widthIn(max=140.dp),color=laser)
    }
}

@Composable
private fun Group(content: @Composable ColumnScope.()->Unit) {
    Surface(Modifier.fillMaxWidth().padding(vertical=8.dp),shape=RoundedCornerShape(20.dp)) { Column(content=content) }
}

@Composable
private fun Settings(activity: Activity) {
    val s = LocalStudio.current
    Group {
        Entry("language",s.t("language"),languageNames[languages.indexOf(s.lang).coerceAtLeast(0)]) { s.panel="language" }
        HorizontalDivider()
        Entry("privacy",s.t("privacy")) { external(activity,s,privacyUrl) }
        HorizontalDivider()
        Entry("terms",s.t("terms")) { external(activity,s,termsUrl) }
    }
    Group {
        Entry("format",s.t("format"),s.format.uppercase()) { s.panel="format" }
        HorizontalDivider()
        Row(Modifier.padding(horizontal=16.dp,vertical=6.dp),verticalAlignment=Alignment.CenterVertically) {
            Text(s.t("crop"),Modifier.weight(1f))
            Switch(s.roll.strip,{ s.update(s.roll.copy(strip=it),s.selected) },enabled=!s.busy)
        }
    }
    Group {
        Entry("rate",s.t("rate")) { external(activity,s,"market://details?id=com.qunsheng.seamroll") }
        HorizontalDivider()
        Entry("unlock",s.t("annual")) { s.panel="paywall" }
        if (s.store.pro) Text(s.t("active"),Modifier.padding(horizontal=16.dp))
        s.store.displayPrice?.let { Text(s.annualPrice(it),Modifier.padding(horizontal=16.dp)) }
        HorizontalDivider()
        Entry("manage",s.t("manage")) { external(activity,s,manageUrl) }
    }
    Text(s.t("renewal"),Modifier.padding(horizontal=12.dp),fontSize=14.sp)
    Text(s.t("offline"),Modifier.padding(12.dp),fontSize=13.sp)
    TextButton(onClick={external(activity,s,"mailto:lineascription@gmail.com")}) { Text(s.t("feedback")) }
}

@Composable
private fun Bars() {
    val s = LocalStudio.current
    val f = s.roll.frames.getOrNull(s.selected) ?: return
    Preview(f,1080,Modifier.heightIn(max=320.dp).aspectRatio(f.width.toFloat()/f.height))
    f.bars.forEachIndexed { i,bar ->
        fun change(next: Bar) { s.bars(f) { if (i in indices) this[i]=next } }
        Text(s.t("position"))
        Slider(bar.start,{change(bar.copy(start=it))},valueRange=0f..(1f-bar.size))
        Text(s.t("size"))
        Slider(bar.size,{change(Bar(minOf(bar.start,1f-it),it))},valueRange=.01f.. .75f)
        TextButton(onClick={s.bars(f) { if (i in indices) removeAt(i) }}) { Text(s.t("remove")) }
    }
    Button(onClick={s.bars(f) { add(Bar()) }}) { Text(s.t("addBar")) }
}

@Composable
private fun ShareCard(activity: Activity) {
    val s = LocalStudio.current
    var obscure by remember { mutableStateOf(true) }
    val count = s.count()
    val made = s.t("made")
    val roll = s.roll
    var image by remember(obscure) { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(obscure) {
        try {
            image = withContext(Dispatchers.Default) { Exporter(roll,s.disk::load).card(obscure,count,made) }
        } catch (e: CancellationException) { throw e }
        catch (_: Exception) { s.message="failure"; s.panel="" }
    }
    val card = image
    if (card==null) Box(Modifier.height(280.dp),Alignment.Center) { CircularProgressIndicator() }
    else Image(card.asImageBitmap(),null,Modifier.fillMaxWidth().aspectRatio(.8f).clip(RoundedCornerShape(18.dp)).testTag("preview"))
    Row(verticalAlignment=Alignment.CenterVertically) {
        Text(s.t("obscure"),Modifier.weight(1f))
        Switch(obscure,{obscure=it},modifier=Modifier.testTag("obscure"),enabled=!s.busy)
    }
    if (card!=null) {
        Entry("save",s.t("save")) { s.export(activity,"png",true,card) }
        Button(onClick={s.export(activity,"png",false,card)},enabled=!s.busy) { Text(s.t("share")) }
    }
}

@Composable
private fun ColumnScope.Paywall(activity: Activity) {
    val s = LocalStudio.current
    val store = s.store
    LaunchedEffect(Unit) { store.message=null; store.refresh() }
    Column(Modifier.weight(1f,fill=false).verticalScroll(rememberScrollState())) {
        Text(s.t("story"),fontSize=34.sp,lineHeight=38.sp,fontWeight=FontWeight.Bold,fontFamily=FontFamily.Serif)
        val hero by produceState<Bitmap?>(null) {
            value = withContext(Dispatchers.IO) { s.app.assets.open("hero.png").use { BitmapFactory.decodeStream(it) } }
        }
        Box(Modifier.fillMaxWidth().padding(top=10.dp).height(140.dp),Alignment.Center) {
            hero?.let { Image(it.asImageBitmap(),null,Modifier.fillMaxSize(),contentScale=ContentScale.Crop) }
            Box(Modifier.fillMaxHeight().width(2.dp).background(laser))
            Icon(Icons.Default.SwapHoriz,null,Modifier.background(Color.White,CircleShape).padding(6.dp),tint=laser)
        }
        val icons = listOf(Icons.Default.AllInclusive,Icons.Default.Theaters,Icons.Default.PictureAsPdf,Icons.Default.BlurOn)
        val names = listOf("unlimited","stream","pdf","blurBars")
        for (row in 0..1) Row {
            for (index in row*2..row*2+1) Column(Modifier.weight(1f).padding(10.dp)) {
                Icon(icons[index],null,tint=laser)
                Text(s.t(names[index]),fontWeight=FontWeight.Bold)
            }
        }
        HorizontalDivider()
        val price = store.displayPrice
        if (price != null) {
            Text(s.annualPrice(price),Modifier.align(Alignment.CenterHorizontally).padding(top=12.dp),
                style=MaterialTheme.typography.titleLarge,fontWeight=FontWeight.Bold)
        }
        Text(s.t("renewal"),Modifier.padding(vertical=12.dp),style=MaterialTheme.typography.bodyMedium)
        store.message?.let { Text(s.t(it)) }
        if (store.pro && store.message!="active") Text(s.t("active"))
        when {
            store.loading -> CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally))
            price==null -> Button(onClick={store.refresh()},modifier=Modifier.fillMaxWidth().testTag("retry")) { Text(s.t("retry")) }
            !store.pro -> Button(onClick={store.buy(activity)},modifier=Modifier.fillMaxWidth()) { Text(s.t("subscribe"),color=Color.White) }
        }
        TextButton(onClick={store.refresh(true)},enabled=!store.loading,modifier=Modifier.fillMaxWidth()) { Text(s.t("restore")) }
        Row(Modifier.fillMaxWidth().padding(bottom=12.dp)) {
            TextButton(onClick={external(activity,s,privacyUrl)},modifier=Modifier.weight(1f)) { Text(s.t("privacy")) }
            TextButton(onClick={external(activity,s,termsUrl)},modifier=Modifier.weight(1f)) { Text(s.t("terms")) }
        }
    }
}
