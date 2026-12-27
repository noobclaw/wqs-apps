package com.qunsheng.trackcrate

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.*
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Locale

private val palette @Composable get()=MaterialTheme.colorScheme
private val displayFace=FontFamily(Font(R.font.plus_jakarta_sans_semibold))
private val digit=TextStyle(fontFeatureSettings="tnum")
private val stacked @Composable get()=LocalDensity.current.fontScale>=1.3f
private val space=Arrangement.spacedBy(10.dp)
private val shape=RoundedCornerShape(14.dp)
private val green @Composable get()=if (palette.background==Color(0xff131218)) Color(0xff34d399) else Color(0xff0f9d6e)

@Composable private fun Adaptive(content:@Composable ()->Unit) {
    if (stacked) Column(Modifier.fillMaxWidth(),verticalArrangement=space) {content()}
    else Row(Modifier.fillMaxWidth(),horizontalArrangement=space,verticalAlignment=Alignment.CenterVertically) {content()}
}
@Composable private fun Panel(radius:Int=14,content:@Composable ColumnScope.()->Unit) {
    val outline=RoundedCornerShape(radius.dp)
    Column(Modifier.fillMaxWidth().background(palette.surface,outline).border(1.dp,palette.outline,outline).padding(12.dp),
        verticalArrangement=space,content=content)
}
@Composable private fun Pill(text:String,color:Color=palette.primary) {
    Text(text,Modifier.background(color.copy(alpha=.12f),RoundedCornerShape(6.dp)).padding(horizontal=9.dp,vertical=4.dp),
        color=color,fontSize=12.sp,fontWeight=FontWeight.SemiBold,style=digit)
}
@Composable private fun Heading(text:String) {Text(text,fontSize=19.sp,fontWeight=FontWeight.Bold)}
@Composable private fun Metric(label:String,bytes:Double,color:Color) {
    Column {
        Text(label,fontSize=12.sp,color=palette.onSurfaceVariant)
        Text(mb(bytes),fontSize=19.sp,fontWeight=FontWeight.Bold,color=color,style=digit)
    }
}
@Composable fun BitratePayloadMeter(payload:Payload,modifier:Modifier=Modifier) {
    val accent=palette.primary
    val grey=palette.onSurfaceVariant
    val rail=palette.surfaceVariant
    Canvas(modifier.height(72.dp).clipToBounds()) {
        val w=size.width*.46f
        val max=maxOf(payload.source,payload.result,1.0)
        listOf(payload.source,payload.result).forEachIndexed { i,value->
            val offset=Offset(i*(size.width-w),0f)
            drawRect(rail,offset,Size(w,5.dp.toPx()))
            drawRect(if (i==0) grey else accent,offset,Size(w*(value/max).toFloat(),5.dp.toPx()))
        }
        val step=size.width/maxOf(1,payload.peaks.size)
        payload.peaks.forEachIndexed { i,v->
            val h=(3+minOf(1f,v.toFloat()*1.6f)*48).dp.toPx()
            drawRect(accent.copy(alpha=if (i<40) 1f else .5f),Offset(step*i,42.dp.toPx()-h/2),Size(step*.63f,h))
        }
    }
}

class MainActivity:ComponentActivity() {
    val vm:Studio by viewModels()
    private val hero:Bitmap by lazy {assets.open("jack_hero.png").use {requireNotNull(BitmapFactory.decodeStream(it))}}
    private fun l(id:Int)=vm.l(id)
    override fun onCreate(state:Bundle?) {
        super.onCreate(state)
        setContent {Root(isSystemInDarkTheme())}
    }
    override fun onResume() {super.onResume();vm.billing.refresh();vm.resume(this)}
    override fun onStop() {vm.stop();super.onStop()}
    private fun open(link:String) {
        val intent=Intent(if (link==SUPPORT) Intent.ACTION_SENDTO else Intent.ACTION_VIEW,Uri.parse(link))
        runCatching {startActivity(intent)}.onFailure {vm.notice(R.string.error_message)}
    }

    @Composable fun Root(dark:Boolean) {
        val page=vm.page
        val b=vm.batch
        val media=b.selection.firstOrNull()?.mediaKey
        var preview by remember(media) {mutableStateOf(media?.let {vm.waveforms.get(it)}.orEmpty())}
        LaunchedEffect(media) {
            if (media!=null && preview.isEmpty()) preview=vm.waveform(media)
        }
        val theme=if (dark || page==Page.PAYWALL) darkColorScheme(
            background=Color(0xff131218),surface=Color(0xff1d1b26),surfaceVariant=Color(0xff282534),
            onBackground=Color(0xfff3f1fa),onSurface=Color(0xfff3f1fa),onSurfaceVariant=Color(0xffa6a0ba),
            primary=Color(0xffa78bfa),onPrimary=Color(0xff161321),outline=Color(0xff363147))
        else lightColorScheme(background=Color(0xfff5f4f8),surface=Color.White,surfaceVariant=Color(0xffeae7f2),
            onBackground=Color(0xff161321),onSurface=Color(0xff161321),onSurfaceVariant=Color(0xff5c5670),
            primary=Color(0xff6d28d9),onPrimary=Color.White,outline=Color(0xffddd7ea))
        BackHandler(page!=Page.DECK) {vm.back()}
        MaterialTheme(colorScheme=theme) {
            Surface(Modifier.fillMaxSize(),color=theme.background) {
                Column(Modifier.safeDrawingPadding().padding(horizontal=16.dp)) {
                    Header(page)
                    key(page) {
                        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(vertical=10.dp),
                            verticalArrangement=Arrangement.spacedBy(14.dp)) {
                            when (page) {
                                Page.DECK -> Deck(b,preview)
                                Page.INSPECTOR -> b.items.getOrNull(vm.inspect)?.let {Inspector(b,it)}
                                Page.SETTINGS -> Settings(b,preview)
                                Page.SHARE -> CardPreview(b,preview,false)
                                Page.PAYWALL -> Paywall()
                            }
                            if (page==Page.SETTINGS && stacked) Spacer(Modifier.height(12.dp))
                        }
                    }
                    Footer(page,b)
                }
            }
        }
    }
    @Composable private fun Header(page:Page) {
        Row(Modifier.fillMaxWidth().padding(vertical=6.dp),verticalAlignment=Alignment.CenterVertically) {
            if (page==Page.DECK) {
                Text("TrackCrate",Modifier.weight(1f),fontFamily=displayFace,fontSize=if (stacked) 22.sp else 30.sp)
                IconButton({vm.navigate(Page.SHARE)},Modifier.testTag("share")) {Icon(Icons.Default.Share,l(R.string.share))}
                IconButton({vm.navigate(Page.SETTINGS)},Modifier.testTag("settings")) {Icon(Icons.Default.Settings,l(R.string.settings))}
            } else {
                IconButton({vm.back()}) {Icon(Icons.Default.ChevronLeft,l(R.string.done))}
                val title=when(page) {
                    Page.SETTINGS->R.string.settings
                    Page.SHARE->R.string.share
                    Page.INSPECTOR->R.string.inspector
                    else->null
                }
                if (title!=null) Text(l(title),Modifier.weight(1f),fontWeight=FontWeight.Bold,fontSize=20.sp)
                if (page==Page.INSPECTOR) TextButton({vm.back()}) {Text(l(R.string.done))}
            }
        }
    }
    @Composable private fun Action(id:Int,main:Boolean,modifier:Modifier=Modifier,enabled:Boolean=true,click:()->Unit) {
        Button(onClick=click,modifier=modifier.heightIn(min=50.dp),enabled=enabled && !vm.busy,shape=shape,
            contentPadding=PaddingValues(10.dp),colors=ButtonDefaults.buttonColors(
                containerColor=if (main) palette.primary else palette.primary.copy(alpha=.12f),
                contentColor=if (main) palette.onPrimary else palette.primary)) {
            if (id==R.string.add) Icon(Icons.Default.Add,null)
            Text(l(id),fontWeight=FontWeight.Bold)
        }
    }
    @Composable private fun Footer(page:Page,b:Batch) {
        var choose by remember {mutableStateOf(false)}
        val files=rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments(),vm::add)
        val photos=rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(),vm::add)
        if (choose) AlertDialog(onDismissRequest={choose=false},title={Heading(l(R.string.add))},
            confirmButton={TextButton({
                choose=false
                photos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.VideoOnly))
            }) {Text(l(R.string.photos))}},
            dismissButton={TextButton({choose=false;files.launch(arrayOf("video/*"))}) {Text(l(R.string.files))}})
        if (vm.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
        if (page==Page.DECK || page==Page.INSPECTOR) {
            val ready=b.selection.any {it.report!=null}
            @Composable fun Buttons(mod:Modifier) {
                if (page==Page.DECK) {
                    Action(R.string.add,false,mod){choose=true}
                    Action(R.string.extract,true,mod,b.selection.isNotEmpty()){vm.extract()}
                } else {
                    Action(R.string.zip_export,false,mod,ready){vm.share(this@MainActivity,true)}
                    Action(R.string.share_selected,true,mod,ready){vm.share(this@MainActivity)}
                }
            }
            if (stacked) Column(Modifier.padding(vertical=6.dp),verticalArrangement=space) {Buttons(Modifier.fillMaxWidth())}
            else Row(Modifier.padding(vertical=8.dp),horizontalArrangement=space) {Buttons(Modifier.weight(1f))}
        }
    }
    @Composable private fun LargeMetric(label:String,bytes:Double,color:Color) {
        Row(Modifier.fillMaxWidth(),horizontalArrangement=space,verticalAlignment=Alignment.CenterVertically) {
            Text(label,Modifier.weight(1f),fontSize=12.sp,lineHeight=15.sp,color=palette.onSurfaceVariant)
            Text(mb(bytes),fontSize=16.sp,lineHeight=20.sp,color=color,fontWeight=FontWeight.Bold,style=digit)
        }
    }

    @Composable private fun Deck(b:Batch,preview:List<Double>) {
        val data=Payload(b,preview,false)
        val first=b.selection.firstOrNull()
        val format=b.format
        Panel(22) {
            if (stacked) {
                LargeMetric(l(R.string.source),data.source,palette.onSurface)
                LargeMetric(l(R.string.estimate),data.result,palette.primary)
            } else Row(verticalAlignment=Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) {Metric(l(R.string.source),data.source,palette.onSurface)}
                Box(Modifier.weight(1f)) {Metric(l(R.string.estimate),data.result,palette.primary)}
                Pill("${data.change}%")
            }
            Row(verticalAlignment=Alignment.CenterVertically) {
                IconButton({if (first!=null) vm.play(first)}) {
                    Icon(if (vm.playing) Icons.Default.PauseCircle else Icons.Default.PlayCircle,l(R.string.preview),Modifier.size(40.dp),tint=palette.primary)
                }
                val ready=preview.isNotEmpty() && data.peaks.any {it>0.0}
                BitratePayloadMeter(data,Modifier.weight(1f).testTag(if (ready) "waveform-loaded" else "waveform"))
                if (stacked) Pill("${data.change}%")
            }
            first?.track?.let {t->
                Adaptive {
                    Text(t.technical,fontSize=12.sp,lineHeight=16.sp,color=palette.onSurfaceVariant,style=digit)
                    if (!stacked && format.passthrough(t)) Pill("» "+l(R.string.direct),green)
                    if (format.kind=="wav") Pill("PCM · 16 bit",if (green==Color(0xff34d399)) Color(0xfffbbf24) else Color(0xffb45309))
                }
            }
        }
        Row(Modifier.fillMaxWidth().background(palette.surfaceVariant,shape).padding(4.dp)) {
            listOf("mp3","m4a","wav").forEach { kind->
                val selected=kind==format.kind
                Box(Modifier.weight(1f).background(if (selected) palette.surface else Color.Transparent,shape)
                    .clickable {vm.update(b.copy(format=format.copy(kind=kind)))}.padding(vertical=10.dp),contentAlignment=Alignment.Center) {
                    Text(kind.uppercase(),color=if (selected) palette.primary else palette.onSurfaceVariant,fontWeight=FontWeight.Bold,fontSize=15.sp,lineHeight=19.sp)
                }
            }
        }
        if (format.kind!="wav") BitrateSelector(b)
        val all=b.selection.size==b.items.size
        Adaptive {
            Heading(l(R.string.queue)+" · "+b.items.size)
            if (b.items.isNotEmpty()) TextButton({vm.update(b.copy(items=b.items.map {it.copy(selected=!all)}))}) {
                Text(l(if (all) R.string.deselect else R.string.select_all))
            }
        }
        if (b.selection.any {it.failed}) Action(R.string.retry,false){vm.extract(true)}
        b.items.forEachIndexed { i,row->
            key(row.id) {
                Panel {
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Box(Modifier.weight(1f).testTag("item-$i").clickable {vm.inspect=i;vm.navigate(Page.INSPECTOR)}) {RowInfo(row)}
                        IconButton({vm.update(b.replace(i,row.copy(selected=!row.selected)))}) {
                            Icon(if (row.selected) Icons.Default.CheckCircle else Icons.Default.RadioButtonUnchecked,l(R.string.track),
                                tint=if (row.report==null) palette.primary else green)
                        }
                    }
                    if (i==vm.working) LinearProgressIndicator(Modifier.fillMaxWidth())
                }
            }
        }
    }
    @Composable private fun BitrateSelector(b:Batch) {
        val format=b.format
        val directLabel=l(R.string.direct)
        val style=MaterialTheme.typography.bodyMedium.copy(fontSize=12.sp,lineHeight=16.sp,fontFeatureSettings="tnum")
        val measurer=rememberTextMeasurer()
        val directWidth=with(LocalDensity.current) {measurer.measure(directLabel,style).size.width.toDp()}+16.dp
        @Composable fun Choice(k:Int,mod:Modifier) {
            val selected=(if (format.kind=="m4a" && format.direct) 0 else format.kbps)==k
            Box(mod.heightIn(min=44.dp).clip(shape)
                .background(if (selected) palette.primary.copy(alpha=.1f) else palette.surface)
                .border(1.dp,if (selected) palette.primary else palette.outline,shape)
                .testTag("bitrate-$k")
                .selectable(selected=selected,role=Role.RadioButton) {
                    vm.update(b.copy(format=format.copy(kbps=if (k==0) format.kbps else k,direct=k==0)))
                }.padding(horizontal=7.dp,vertical=5.dp),contentAlignment=Alignment.Center) {
                Text(if (k==0) directLabel else "${k}k",style=style,
                    color=if (selected) palette.primary else palette.onSurfaceVariant)
            }
        }
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val gap=Arrangement.spacedBy(6.dp)
            val m4a=format.kind=="m4a"
            val wrap=m4a && (stacked || directWidth>(maxWidth-18.dp)*(1.65f/4.65f))
            if (wrap) {
                Column(verticalArrangement=gap) {
                    Row(horizontalArrangement=gap) {
                        Choice(128,Modifier.weight(1f))
                        Choice(192,Modifier.weight(1.25f))
                    }
                    Row(horizontalArrangement=gap) {
                        Choice(320,Modifier.weight(1f))
                        Choice(0,Modifier.weight(1.25f))
                    }
                }
            } else Row(horizontalArrangement=gap) {
                listOf(128,192,320).forEach {Choice(it,Modifier.weight(1f))}
                if (m4a) Choice(0,Modifier.weight(1.65f))
            }
        }
    }

    @Composable private fun RowInfo(row:Item) {
        val media=row.mediaKey
        var thumb by remember(media) {mutableStateOf(vm.thumbnails.get(media))}
        LaunchedEffect(media) {
            if (thumb==null) thumb=vm.thumbnail(media)
        }
        Adaptive {
            Box(Modifier.size(72.dp,56.dp).clip(RoundedCornerShape(8.dp)).background(palette.surfaceVariant)) {
                thumb?.let {Image(it.asImageBitmap(),null,Modifier.fillMaxSize().testTag("thumbnail-loaded"),contentScale=ContentScale.Crop)}
                Text(duration(row.track?.seconds ?: 0.0),Modifier.align(Alignment.BottomEnd).background(Color.Black.copy(alpha=.65f)).padding(3.dp),
                    color=Color.White,fontSize=11.sp,style=digit)
            }
            Column(verticalArrangement=Arrangement.spacedBy(3.dp)) {
                Text(row.name,fontSize=15.sp,fontWeight=FontWeight.Bold)
                Adaptive {
                    if (row.failed) Pill(l(R.string.failed),palette.error) else Pill("∿ "+l(R.string.track)+" ${row.index+1} ⌄")
                    Text(mb(row.size.toDouble()),color=palette.onSurfaceVariant,fontSize=12.sp,style=digit)
                }
                if (row.report!=null) Text("✓ "+l(R.string.verified),color=green,fontSize=12.sp)
            }
        }
    }
    @Composable private fun Inspector(b:Batch,row:Item) {
        Panel {Box(Modifier.clickable {vm.play(row)}) {RowInfo(row)}}
        Heading(l(R.string.tracks))
        Panel {
            row.tracks.forEach { t->
                Row(Modifier.fillMaxWidth().clickable {
                    vm.stop()
                    if (row.index!=t.index && !vm.busy) {
                        val changed=row.copy(index=t.index,report=null)
                        vm.update(b.replace(vm.inspect,changed))
                        if (vm.batch.items[vm.inspect]==changed) changed.cleanOutputs(vm.root)
                    }
                }.padding(vertical=6.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=space) {
                    Icon(Icons.Default.GraphicEq,null,tint=palette.primary)
                    Text(l(R.string.track)+" ${t.index+1} · ${t.technical}",Modifier.weight(1f))
                    if (row.index==t.index) Icon(Icons.Default.CheckCircle,null,tint=palette.primary)
                }
            }
        }
        Heading(l(R.string.naming))
        Panel {
            OutlinedTextField(b.prefix,{vm.update(b.copy(prefix=it))},Modifier.fillMaxWidth(),label={Text(l(R.string.prefix))},singleLine=true)
            Text(b.filename(vm.inspect,row.report?.kind ?: b.format.kind),style=digit)
        }
        Heading(l(R.string.integrity))
        val r=row.report
        if (r!=null) Panel {
            Pill("✓ "+l(R.string.verified)+(if (r.passthrough) " · "+l(R.string.direct) else ""),green)
            Text("${r.kind.uppercase()} · ${Math.round(r.bytes*0.008/r.seconds)} kbps · ${duration(r.seconds)} · ${mb(r.bytes.toDouble())}",style=digit)
            HorizontalDivider()
            Text("✓ "+l(R.string.integrity)+" · RMS "+String.format(Locale.US,"%.3f",r.rms),style=digit,color=green,fontSize=13.sp)
        } else if (row.failed) Text(l(R.string.failed),color=palette.error)
        else Action(R.string.extract,true,Modifier.fillMaxWidth()){vm.extract()}
        TextButton({vm.remove(row)},Modifier.fillMaxWidth(),enabled=!vm.busy) {
            Icon(Icons.Default.Delete,null,tint=palette.error)
            Text(l(R.string.remove_item),color=palette.error)
        }
    }
    @Composable private fun Setting(icon:ImageVector,id:Int,detail:String="",click:()->Unit) {
        Row(Modifier.fillMaxWidth().clickable(onClick=click).heightIn(min=48.dp),horizontalArrangement=space,verticalAlignment=Alignment.CenterVertically) {
            Icon(icon,null,tint=palette.primary)
            Column(Modifier.weight(1f)) {
                Text(l(id),fontWeight=FontWeight.Medium)
                if (detail.isNotEmpty()) Text(detail,color=palette.onSurfaceVariant,fontSize=13.sp)
            }
            Icon(Icons.Default.ChevronRight,null,tint=palette.onSurfaceVariant)
        }
    }
    @Composable private fun Settings(b:Batch,preview:List<Double>) {
        var menu by remember {mutableStateOf(false)}
        Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(Color(0xff271a40)).clickable {
            vm.navigate(Page.PAYWALL)
        }.padding(16.dp)) {
            Adaptive {
                Image(hero.asImageBitmap(),null,Modifier.size(76.dp))
                Column {
                    Text("TrackCrate Pro",fontFamily=displayFace,fontSize=22.sp,color=Color.White)
                    Text(if (vm.billing.pro) l(R.string.saved) else l(R.string.remaining)+" · "+b.left,fontSize=14.sp,color=Color.White)
                }
            }
        }
        Panel {
            Box {
                Setting(Icons.Default.Language,R.string.language,languages.getValue(vm.language)){menu=true}
                DropdownMenu(menu,{menu=false}) {
                    languages.forEach { (code,name) ->
                        DropdownMenuItem(text={Text(name)},onClick={vm.language(code);menu=false})
                    }
                }
            }
            HorizontalDivider()
            Setting(Icons.Default.PrivacyTip,R.string.privacy,"bigpump.cc"){open(PRIVACY)}
            HorizontalDivider()
            Setting(Icons.Default.Star,R.string.rate) {
                runCatching {
                    startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("market://details?id=com.qunsheng.trackcrate")))
                }.onFailure {open("https://play.google.com/store/apps/details?id=com.qunsheng.trackcrate")}
            }
            HorizontalDivider()
            Setting(Icons.Default.Email,R.string.support){open(SUPPORT)}
        }
        CardPreview(b,preview,true)
    }
    @Composable private fun Paywall() {
        LaunchedEffect(Unit) {vm.billing.refresh()}
        Column(Modifier.fillMaxWidth(),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(18.dp)) {
            Image(hero.asImageBitmap(),null,Modifier.size(140.dp))
            Text("TrackCrate Pro",fontFamily=displayFace,fontSize=32.sp)
            val price=vm.billing.price
            when {
                vm.billing.loading -> CircularProgressIndicator()
                price!=null -> Text(price+" · "+l(R.string.once),color=palette.primary,fontSize=20.sp,fontWeight=FontWeight.Bold)
                else -> TextButton({vm.billing.refresh()}) {Text(l(R.string.price_retry))}
            }
            Column(verticalArrangement=space) {
                listOf(R.string.unlimited,R.string.formats,R.string.offline).forEach {id->
                    Row(horizontalArrangement=space,verticalAlignment=Alignment.CenterVertically) {
                        Icon(Icons.Default.CheckCircle,null,tint=palette.primary)
                        Text(l(id))
                    }
                }
            }
            Action(if (vm.billing.pro) R.string.saved else R.string.unlock,true,Modifier.fillMaxWidth(),!vm.billing.pro && price!=null && !vm.billing.loading && !vm.billing.restoring) {
                vm.billing.unlock(this@MainActivity)
            }
            Adaptive {
                TextButton({vm.billing.refresh(true)},enabled=!vm.billing.restoring) {
                    if (vm.billing.restoring) CircularProgressIndicator(Modifier.size(20.dp))
                    Text(l(R.string.restore))
                }
                TextButton({open(PRIVACY)}){Text(l(R.string.privacy))}
            }
        }
    }
    @Composable private fun CardPreview(b:Batch,preview:List<Double>,compact:Boolean) {
        val card=remember(b,preview,vm.hideFilenames,vm.language) {
            val data=Payload(b,preview,true)
            data.card(this,l(when { !data.ready -> R.string.estimate;data.change>0 -> R.string.increase;else -> R.string.space }),vm.hideFilenames)
        }
        Adaptive {
            Heading(l(R.string.share))
            Text("1080 × 1350",fontSize=12.sp,color=palette.onSurfaceVariant,style=digit)
        }
        @Composable fun Controls() {
            Column(verticalArrangement=space) {
                Text(l(R.string.hide))
                Switch(vm.hideFilenames,{vm.hideFilenames=it})
                Action(R.string.share,!compact,Modifier.fillMaxWidth()) {vm.share(this@MainActivity,card=card)}
            }
        }
        @Composable fun Art(mod:Modifier) {
            Image(card.asImageBitmap(),null,mod.aspectRatio(.8f).clip(shape).testTag("card"))
        }
        if (compact && !stacked) Row(horizontalArrangement=space,verticalAlignment=Alignment.CenterVertically) {
            Art(Modifier.fillMaxWidth(.47f))
            Controls()
        } else {
            Art(if (compact) Modifier.width(166.dp) else Modifier.fillMaxWidth())
            Controls()
        }
    }
}
