package com.qunsheng.trackfolio

import android.content.*
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ShowChart
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.*
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import androidx.core.content.FileProvider
import java.io.File
import kotlinx.coroutines.*

private const val policy="https://bigpump.cc/privacy/"
private const val terms="https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"
private const val subscriptions="https://play.google.com/store/account/subscriptions"
private fun openLegal(s: Studio,activity: MainActivity,url: String) {
    runCatching { CustomTabsIntent.Builder().build().launchUrl(activity,Uri.parse(url)) }
        .onFailure { s.message=R.string.unavailable }
}
@Composable
fun Panels(s: Studio,activity: MainActivity,page: Page) {
    if (page==Page.Pro) { Paywall(s,activity); return }
    val key=when(page) {
        Page.Settings -> R.string.settings
        Page.Library -> R.string.library
        Page.Rename -> R.string.rename
        Page.Mark -> R.string.marks
        Page.Merge -> R.string.merge
        else -> R.string.card
    }
    Column(Modifier.fillMaxWidth().imePadding().verticalScroll(rememberScrollState()).padding(17.dp),
        verticalArrangement=Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment=Alignment.CenterVertically) {
            Text(tr(key),Modifier.weight(1f),fontSize=28.sp,fontWeight=FontWeight.Bold)
            TextButton(onClick={ s.page=null },modifier=Modifier.testTag("done")) { Text(tr(R.string.done)) }
        }
        when(page) {
            Page.Settings -> Settings(s,activity)
            Page.Share -> Share(s,activity)
            Page.Library,Page.Merge -> Library(s,page==Page.Merge)
            Page.Mark,Page.Rename -> Form(s,page==Page.Rename)
            else -> Unit
        }
    }
}

@Composable
private fun Confirm(cancel: ()->Unit,remove: ()->Unit) {
    AlertDialog(onDismissRequest=cancel,text={ Text(tr(R.string.confirm)) },
        confirmButton={ TextButton(onClick=remove) { Text(tr(R.string.remove_item),color=amber) } },
        dismissButton={ TextButton(onClick=cancel) { Text(tr(R.string.cancel)) } })
}
@Composable
private fun Library(s: Studio,merge: Boolean) {
    var deletion by remember { mutableStateOf<Track?>(null) }
    if (!merge) {
        Button(onClick={ s.choose(false) }) { Text("+ "+tr(R.string.add_file)+" GPX / KML / TCX") }
        TextButton(onClick={ s.page=Page.Merge },enabled=s.items.size>1) { Text(tr(R.string.merge)) }
    }
    for (track in s.items.drop(if (merge) 1 else 0)) {
        Row(verticalAlignment=Alignment.CenterVertically) {
            Column(Modifier.weight(1f).clickable {
                if (merge) s.save(listOf(s.items.first().merge(track))) else s.select(track)
            }.padding(vertical=10.dp)) {
                Text(track.name,fontFamily=FontFamily.Serif,fontSize=18.sp,fontWeight=FontWeight.Bold)
                if (track.isSample) Text(tr(R.string.sample),fontSize=12.sp)
            }
            if (!merge) {
                IconButton(onClick={ s.target=track; s.page=Page.Rename }) { Icon(Icons.Outlined.Edit,tr(R.string.rename)) }
                IconButton(onClick={ deletion=track }) { Icon(Icons.Outlined.Delete,tr(R.string.remove_item)) }
            }
        }
        HorizontalDivider()
    }
    deletion?.let { t -> Confirm({ deletion=null }) { s.delete(t) } }
}

@Composable
private fun Form(s: Studio,rename: Boolean) {
    val track=(if (rename) s.target else s.items.firstOrNull()) ?: return
    val original=track.marks.getOrNull(s.focus)
    var title by remember { mutableStateOf(if (rename) track.name else original?.name.orEmpty()) }
    var note by remember { mutableStateOf(original?.note.orEmpty()) }
    var delete by remember { mutableStateOf(false) }
    OutlinedTextField(title,{ title=it },label={ Text(tr(R.string.name_field)) })
    if (!rename) OutlinedTextField(note,{ note=it },label={ Text(tr(R.string.note)) })
    Button(enabled=title.isNotBlank(),onClick={
        if (rename) s.save(listOf(track.copy(name=title)))
        else {
            val edited=track.marks.toMutableList()
            if (original==null) edited.add(Mark(track.points[s.index],title,note))
            else edited[s.focus]=original.copy(name=title,note=note)
            s.save(listOf(track.copy(marks=edited)))
        }
    }) { Text(tr(R.string.save)) }
    if (!rename && original!=null) TextButton(onClick={ delete=true }) { Text(tr(R.string.remove_item),color=amber) }
    if (delete) Confirm({ delete=false }) {
        s.save(listOf(track.copy(marks=track.marks.filterIndexed { i,_ -> i!=s.focus })))
    }
}

@Composable
private fun Setting(icon: ImageVector,key: Int,tag: String,detail: String="",onClick: ()->Unit) {
    Row(Modifier.fillMaxWidth().testTag(tag).clickable(onClick=onClick).padding(13.dp),
        verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)) {
        Icon(icon,null,tint=MaterialTheme.colorScheme.primary)
        Text(tr(key),Modifier.weight(1f))
        if (detail.isNotBlank()) Text(detail,Modifier.weight(.72f),textAlign=TextAlign.End,fontSize=14.sp)
        Icon(Icons.Outlined.ChevronRight,null)
    }
}
@Composable
private fun Grouped(content: @Composable ColumnScope.()->Unit) {
    Surface(shape=RoundedCornerShape(18.dp),color=MaterialTheme.colorScheme.surfaceContainer) {
        Column(content=content)
    }
}
@Composable
private fun Settings(s: Studio,activity: MainActivity) {
    var menu by remember { mutableIntStateOf(0) }
    Grouped {
        Box {
            Setting(Icons.Outlined.Language,R.string.language,"language",languageNames[languages.indexOf(s.language)]) { menu=1 }
            DropdownMenu(expanded=menu==1,onDismissRequest={ menu=0 }) {
                languages.forEachIndexed { i,code ->
                    DropdownMenuItem(text={ Text(languageNames[i]) },onClick={ s.configure(locale=code); menu=0 })
                }
            }
        }
        HorizontalDivider()
        Setting(Icons.Outlined.Lock,R.string.privacy,"privacy") { openLegal(s,activity,policy) }
        HorizontalDivider()
        Setting(Icons.Outlined.Description,R.string.terms,"terms") { openLegal(s,activity,terms) }
        HorizontalDivider()
        val label=if (s.imperial) tr(R.string.imperial)+" mi/ft" else tr(R.string.metric)+" km/m"
        Setting(Icons.Outlined.Straighten,R.string.units,"units",label) { s.configure(miles=!s.imperial) }
    }
    Grouped {
        Box {
            Setting(Icons.Outlined.Archive,R.string.zip,"zip") { menu=2 }
            DropdownMenu(expanded=menu==2,onDismissRequest={ menu=0 }) {
                DropdownMenuItem(text={ Text(tr(R.string.export_file)+" ZIP") },onClick={ menu=0; s.export("zip") })
                DropdownMenuItem(text={ Text(tr(R.string.restore_zip)) },onClick={ menu=0; s.choose(true) })
            }
        }
        HorizontalDivider()
        Setting(Icons.Outlined.Star,R.string.rate,"rate") {
            runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("market://details?id=com.qunsheng.trackfolio"))) }
                .onFailure { s.message=R.string.unavailable }
        }
    }
    Grouped {
        val price=s.store.displayPrice
        val detail=when {
            s.store.pro -> tr(R.string.owned)
            price!=null -> price+" "+tr(R.string.per_year)
            else -> ""
        }
        Setting(Icons.Outlined.Landscape,R.string.annual_title,"unlock",detail) { s.page=Page.Pro }
        HorizontalDivider()
        Setting(Icons.Outlined.DateRange,R.string.manage_subscription,"manageSubscription") {
            runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse(subscriptions))) }
                .onFailure { s.message=R.string.unavailable }
        }
        Text(tr(R.string.renewal),Modifier.padding(13.dp),style=MaterialTheme.typography.bodySmall)
    }
    if (s.stats==null) return
    Text(tr(R.string.card),fontSize=19.sp,fontWeight=FontWeight.Bold)
    Row(Modifier.fillMaxWidth().clickable { s.page=Page.Share },verticalAlignment=Alignment.CenterVertically,
        horizontalArrangement=Arrangement.spacedBy(12.dp)) {
        val context=LocalContext.current
        var thumb by remember { mutableStateOf<ImageBitmap?>(null) }
        LaunchedEffect(s.stats, s.language, s.imperial) {
            val a=s.stats ?: return@LaunchedEffect
            val units=s.unit
            thumb = withContext(Dispatchers.IO) {
                runCatching {
                    val preview=renderCard(context,a,units)
                    val options=BitmapFactory.Options().apply { inSampleSize=4 }
                    BitmapFactory.decodeFile(preview.path,options).asImageBitmap().also { preview.delete() }
                }.getOrNull()
            }
        }
        thumb?.let { Image(it,null,Modifier.size(76.dp,95.dp).clip(RoundedCornerShape(12.dp))) }
        Text("1080 × 1350 PNG",Modifier.weight(1f),fontSize=13.sp)
        Icon(Icons.Outlined.IosShare,tr(R.string.share))
    }
}
@Composable
private fun Share(s: Studio,activity: MainActivity) {
    val a=s.stats ?: return
    val context=LocalContext.current
    var hidden by remember { mutableStateOf(true) }
    var image by remember(hidden) { mutableStateOf<Pair<File,ImageBitmap>?>(null) }
    val scope=rememberCoroutineScope()
    LaunchedEffect(hidden) {
        try {
            image=withContext(Dispatchers.IO) {
                val file=renderCard(context,a,s.unit,hidden)
                file to BitmapFactory.decodeFile(file.path).asImageBitmap()
            }
        } catch (e: CancellationException) { throw e }
        catch (e: Exception) { s.message=R.string.error_file }
    }
    val ready=image
    if (ready!=null) {
        Image(ready.second,null,Modifier.testTag("preview").fillMaxWidth().aspectRatio(.8f).clip(RoundedCornerShape(16.dp)))
    } else LinearProgressIndicator()
    Row(verticalAlignment=Alignment.CenterVertically) {
        Text(tr(R.string.hide),Modifier.weight(1f))
        Switch(hidden,{ hidden=it },Modifier.testTag("hide"))
    }
    if (ready!=null) Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
        Button(onClick={
            if (Build.VERSION.SDK_INT<29) {
                s.card=ready.first; s.format="png"; s.destination("TrackFolio.png")
            } else scope.launch {
                try {
                    withContext(Dispatchers.IO) {
                        val resolver=context.contentResolver
                        val values=ContentValues().apply {
                            put(MediaStore.Images.Media.DISPLAY_NAME,"TrackFolio.png")
                            put(MediaStore.Images.Media.MIME_TYPE,"image/png")
                            put(MediaStore.Images.Media.IS_PENDING,1)
                        }
                        val uri=requireNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
                        try {
                            requireNotNull(resolver.openOutputStream(uri)).use { out -> ready.first.inputStream().use { it.copyTo(out) } }
                            values.clear()
                            values.put(MediaStore.Images.Media.IS_PENDING,0)
                            check(resolver.update(uri,values,null,null)>0)
                        } catch (e: Exception) { resolver.delete(uri,null,null); throw e }
                    }
                    s.message=R.string.saved
                } catch (e: Exception) { s.message=R.string.error_file }
            }
        },modifier=Modifier.weight(1f)) { Text(tr(R.string.photos)) }
        Button(onClick={
            val uri=FileProvider.getUriForFile(context,context.packageName+".files",ready.first)
            val intent=Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM,uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            activity.startActivity(Intent.createChooser(intent,null))
        },modifier=Modifier.weight(1f)) { Text(tr(R.string.share)) }
    }
}

@Composable
private fun Paywall(s: Studio,activity: MainActivity) {
    val store=s.store
    LaunchedEffect(store) { store.refresh() }
    // With enlarged text, scroll the entire page so the checkout cannot crowd out the title.
    val largeText=LocalDensity.current.fontScale>1.2f
    val scroll=Modifier.verticalScroll(rememberScrollState())
    Column(Modifier.fillMaxHeight(.96f).then(if (largeText) scroll else Modifier)) {
        Column(if (largeText) Modifier else Modifier.weight(1f).then(scroll)) {
            Box(Modifier.fillMaxWidth()) {
                Image(painterResource(R.drawable.summit),null,Modifier.matchParentSize(),contentScale=ContentScale.Crop)
                Column(Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color.Transparent,Color.Black.copy(alpha=.5f),Color(0xff06241d)))).padding(20.dp)) {
                    Spacer(Modifier.height(112.dp))
                    Text(tr(R.string.annual_title),Modifier.testTag("annualTitle"),fontSize=32.sp,lineHeight=36.sp,fontWeight=FontWeight.Bold,fontFamily=FontFamily.Serif,color=Color.White)
                    Text(tr(R.string.tagline),color=Color.White,fontWeight=FontWeight.SemiBold)
                    Text(tr(R.string.purchase),color=Color.White,fontSize=14.sp)
                }
                IconButton(onClick={ s.page=null },modifier=Modifier.align(Alignment.TopEnd)) {
                    Icon(Icons.Outlined.Close,tr(R.string.done),tint=Color.White)
                }
            }
            Row(Modifier.padding(12.dp),horizontalArrangement=Arrangement.spacedBy(7.dp)) {
                val icons=listOf(Icons.Outlined.Layers,Icons.AutoMirrored.Outlined.ShowChart,Icons.Outlined.Crop)
                listOf(R.string.unlimited,R.string.analytics,R.string.editor).forEachIndexed { i,key ->
                    Column(Modifier.weight(1f).background((if (i==1) amber else pine).copy(alpha=.13f),RoundedCornerShape(18.dp))
                        .heightIn(min=116.dp).padding(7.dp),horizontalAlignment=Alignment.CenterHorizontally,
                        verticalArrangement=Arrangement.Center) {
                        Icon(icons[i],null,tint=MaterialTheme.colorScheme.primary)
                        Text(tr(key),fontSize=14.sp,lineHeight=17.sp,fontWeight=FontWeight.Bold,textAlign=TextAlign.Center)
                    }
                }
            }
            Text(tr(R.string.offer),Modifier.padding(horizontal=16.dp),fontSize=14.sp)
            Row(Modifier.padding(16.dp)) {
                Icon(Icons.Outlined.Lock,null)
                Text(tr(R.string.local),Modifier.padding(start=8.dp),fontWeight=FontWeight.SemiBold)
            }
        }
        Surface(shadowElevation=8.dp) {
            Column(Modifier.fillMaxWidth().padding(12.dp),
                horizontalAlignment=Alignment.CenterHorizontally) {
                Text(tr(R.string.renewal),Modifier.testTag("renewal").padding(bottom=8.dp),style=MaterialTheme.typography.bodySmall)
                val price=store.displayPrice
                when {
                    store.loading || store.restoring -> CircularProgressIndicator()
                    store.pro -> Text(tr(R.string.owned))
                    price!=null -> Row(verticalAlignment=Alignment.CenterVertically) {
                        Text(price+" "+tr(R.string.per_year),Modifier.weight(1f),fontWeight=FontWeight.Bold,fontSize=21.sp)
                        Button(onClick={ store.unlock(activity) },modifier=Modifier.weight(1.3f)) { Text(tr(R.string.unlock)) }
                    }
                    else -> Row(verticalAlignment=Alignment.CenterVertically) {
                        Text(tr(R.string.unavailable),Modifier.weight(1f))
                        TextButton(onClick={ store.refresh() },modifier=Modifier.testTag("retry")) { Text(tr(R.string.retry)) }
                    }
                }
                TextButton(onClick={ store.refresh(true) },enabled=!store.restoring) { Text(tr(R.string.restore)) }
                Row {
                    TextButton(onClick={ openLegal(s,activity,policy) },modifier=Modifier.weight(1f).testTag("privacy")) {
                        Text(tr(R.string.privacy),textAlign=TextAlign.Center)
                    }
                    TextButton(onClick={ openLegal(s,activity,terms) },modifier=Modifier.weight(1f).testTag("terms")) {
                        Text(tr(R.string.terms),textAlign=TextAlign.Center)
                    }
                }
            }
        }
    }
}
