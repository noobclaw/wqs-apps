package com.qunsheng.seamroll

import android.graphics.Bitmap
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.activity.viewModels
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import kotlinx.coroutines.*

val laser = Color(0xffe25525)
val ink = Color(0xff18202c)
val mono = FontFamily.Monospace
val LocalStudio = staticCompositionLocalOf<Studio> { error("Studio") }

class MainActivity : ComponentActivity() {
    val studio by viewModels<Studio>()
    var night by mutableStateOf<Boolean?>(null)
    var scaleOverride by mutableStateOf<Float?>(null)
    override fun onResume() { super.onResume(); studio.active(true); studio.collectShares(this) }
    override fun onPause() { studio.active(false); super.onPause() }
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            val dark = night ?: isSystemInDarkTheme()
            val scheme = if (dark) darkColorScheme(primary=laser,background=Color(0xff111317),surface=Color(0xff202329))
                else lightColorScheme(primary=laser,background=Color(0xfff1f3f6),surface=Color.White)
            val density = LocalDensity.current
            CompositionLocalProvider(LocalStudio provides studio, LocalDensity provides Density(density.density,scaleOverride ?: density.fontScale)) {
                MaterialTheme(colorScheme=scheme) {
                    Surface(Modifier.fillMaxSize(),color=scheme.background) {
                        Box(Modifier.safeDrawingPadding()) {
                            Bench()
                            val panel = studio.panel
                            if (panel.isNotEmpty()) Panels(this@MainActivity,panel)
                            studio.preset?.let { name ->
                                AlertDialog(onDismissRequest={studio.preset=null},text={Text(studio.t("replace"))},
                                    confirmButton={TextButton(onClick={studio.preset=null; studio.demo(name)}) { Text(studio.t("replaceAction")) }},
                                    dismissButton={TextButton(onClick={studio.preset=null}) { Text(studio.t("close")) }})
                            }
                            studio.message?.let { msg ->
                                AlertDialog(onDismissRequest={studio.message=null},text={Text(studio.t(msg))},
                                    confirmButton={TextButton(onClick={studio.message=null}) { Text(studio.t("close")) }})
                            }
                            if (studio.busy) {
                                Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha=.12f)).clickable { },Alignment.Center) {
                                    CircularProgressIndicator()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun Bench() {
    val s = LocalStudio.current
    val r = s.roll
    var add by remember { mutableStateOf(false) }
    var expanded by remember { mutableStateOf(true) }
    val photos = rememberLauncherForActivityResult(PickMultipleVisualMedia(),s::importing)
    val files = rememberLauncherForActivityResult(OpenMultipleDocuments(),s::importing)
    val large = LocalDensity.current.fontScale>1.4f
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(10.dp,4.dp),verticalAlignment=Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) {
                FilledTonalButton(onClick={add=true},enabled=s.seam==null,modifier=Modifier.testTag("add"),
                    colors=ButtonDefaults.filledTonalButtonColors(containerColor=MaterialTheme.colorScheme.surface),
                    contentPadding=PaddingValues(10.dp)) {
                    Icon(Icons.Default.Add,s.t("add"))
                    if (!large) Text(s.t("add"),fontSize=13.sp)
                }
                DropdownMenu(expanded=add,onDismissRequest={add=false}) {
                    DropdownMenuItem(text={Text(s.t("photos"))},onClick={
                        add=false
                        photos.launch(PickVisualMediaRequest.Builder().setMediaType(PickVisualMedia.ImageOnly).setOrderedSelection(true).build())
                    })
                    DropdownMenuItem(text={Text(s.t("files"))},onClick={add=false; files.launch(arrayOf("image/*"))})
                    HorizontalDivider()
                    Text(s.t("demos"),Modifier.padding(12.dp),color=laser)
                    for (key in listOf("chat","log","wide")) {
                        DropdownMenuItem(text={Text(s.t(key))},onClick={
                            add=false
                            if (r.frames.isEmpty() || r.isSample) s.demo(key) else s.preset=key
                        })
                    }
                }
            }
            Column(Modifier.weight(if (large) 2.6f else 1.25f).testTag("direction").clickable(enabled=s.seam==null) {
                s.update(r.copy(horizontal=!r.horizontal),s.selected)
            },horizontalAlignment=Alignment.CenterHorizontally) {
                Text(if (r.horizontal) s.t("horizontal")+" ↔" else s.t("vertical")+" ↕",fontWeight=FontWeight.Bold,fontSize=13.sp)
                Text(s.count(),fontSize=11.sp)
            }
            Button(onClick={s.panel="export"},enabled=r.frames.isNotEmpty() && s.seam==null,modifier=Modifier.weight(1.1f).testTag("export"),
                contentPadding=PaddingValues(6.dp),colors=ButtonDefaults.buttonColors(contentColor=Color.White)) {
                if (large) Icon(Icons.Default.IosShare,s.t("export")) else Text(s.t("export"),fontSize=13.sp)
            }
        }
        val i = s.seam
        if (i!=null) Loupe(i) else {
            Box(Modifier.weight(1f)) {
                if (r.frames.isEmpty()) Box(Modifier.fillMaxSize(),Alignment.Center) { Text(s.t("hint")) }
                else key(r.frames.map { it.id },r.horizontal) { Stage(r) }
            }
            Surface(shape=RoundedCornerShape(topStart=24.dp,topEnd=24.dp),shadowElevation=10.dp) {
                Column(Modifier.padding(horizontal=10.dp),horizontalAlignment=Alignment.CenterHorizontally) {
                    Box(Modifier.padding(top=6.dp).size(40.dp,4.dp).background(Color.Gray.copy(alpha=.45f),CircleShape))
                    Row(verticalAlignment=Alignment.CenterVertically,modifier=Modifier.fillMaxWidth()) {
                        IconButton(onClick={expanded=!expanded}) {
                            Icon(if (expanded) Icons.Default.ExpandMore else Icons.Default.ExpandLess,s.count())
                        }
                        if (!large) Text("${r.width} × ${r.height}",fontFamily=mono,fontSize=11.sp)
                        Spacer(Modifier.weight(1f))
                        val actions = listOf("left" to Icons.AutoMirrored.Filled.ArrowBack,"right" to Icons.AutoMirrored.Filled.ArrowForward,
                            "reverse" to Icons.Default.SwapVert,"remove" to Icons.Default.Close)
                        for ((name,icon) in actions) {
                            val allowed = r.frames.isNotEmpty() && (name!="left" || s.selected>0) && (name!="right" || s.selected<r.frames.lastIndex)
                            IconButton(onClick={s.move(name)},enabled=allowed,modifier=Modifier.testTag(name)) { Icon(icon,s.t(name)) }
                        }
                    }
                    if (expanded) LazyRow(Modifier.fillMaxWidth().padding(bottom=8.dp),horizontalArrangement=Arrangement.spacedBy(8.dp)) {
                        itemsIndexed(r.frames,key={_,f->f.id}) { index,f ->
                            val color = if (s.selected==index) laser else Color.LightGray
                            Box(Modifier.size(68.dp,84.dp).clip(RoundedCornerShape(10.dp)).border(2.dp,color,RoundedCornerShape(10.dp))
                                .testTag("frame$index").clickable { s.selected=index }) {
                                Preview(f,240,Modifier.fillMaxSize())
                                Text((index+1).toString().padStart(2,'0'),Modifier.padding(4.dp).background(ink,CircleShape).padding(4.dp),
                                    color=Color.White,fontFamily=mono,fontSize=11.sp)
                            }
                        }
                    }
                    HorizontalDivider()
                    Row(Modifier.fillMaxWidth().padding(vertical=6.dp)) {
                        Tool("strip",Icons.Default.Crop,r.strip) { s.update(r.copy(strip=!r.strip),s.selected) }
                        Tool("blur",Icons.Default.BlurOn,r.frames.any { it.bars.isNotEmpty() },r.frames.isNotEmpty()) { s.panel="blur" }
                        Tool("card",Icons.Default.IosShare,enabled=r.frames.isNotEmpty()) { s.panel="card" }
                        Tool("settings",Icons.Default.Settings) { s.panel="settings" }
                    }
                }
            }
        }
    }
}

@Composable
private fun RowScope.Tool(key: String,icon: ImageVector,selected: Boolean = false,enabled: Boolean = true,click: ()->Unit) {
    val s = LocalStudio.current
    val color = if (!enabled) Color.Gray else if (selected) laser else LocalContentColor.current
    Column(Modifier.weight(1f).heightIn(min=48.dp).testTag(key).clickable(enabled=enabled,onClick=click),
        horizontalAlignment=Alignment.CenterHorizontally) {
        Icon(icon,s.t(key),tint=color)
        if (LocalDensity.current.fontScale<1.5f) Text(s.t(key),color=color,textAlign=TextAlign.Center,fontSize=11.sp,lineHeight=13.sp)
    }
}

@Composable
fun Preview(frame: Frame,side: Int,modifier: Modifier) {
    val s = LocalStudio.current
    var image by remember { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(frame,side) {
        image = withContext(Dispatchers.IO) {
            runCatching { s.disk.decode(frame,side).apply { mosaic(frame.bars) } }.getOrNull()
        }
    }
    image?.let { Image(it.asImageBitmap(),null,modifier,contentScale=ContentScale.FillBounds) }
}

@Composable
private fun Stage(r: Roll) {
    val wide = r.horizontal
    val pieces = r.layout
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val available = ((if (wide) maxHeight else maxWidth)-56.dp).coerceAtLeast(1.dp)
        val axis = if (wide) maxWidth else maxHeight
        val fit = axis*(.82f*r.cross/pieces.first().length)
        val cross = if (pieces.size>1) fit.coerceIn(available*.65f,available) else available
        val scale = cross.value/r.cross
        Canvas(Modifier.fillMaxSize()) {
            val end = if (wide) size.width else size.height
            var i = 0
            while (i*8.dp.toPx()<end) {
                val pos = i*8.dp.toPx()
                val length = if (i%5==0) 12.dp.toPx() else 6.dp.toPx()
                for (j in listOf(16.dp.toPx()-length,(if (wide) size.height else size.width)-16.dp.toPx())) {
                    val origin = if (wide) androidx.compose.ui.geometry.Offset(pos,j) else androidx.compose.ui.geometry.Offset(j,pos)
                    val size = if (wide) androidx.compose.ui.geometry.Size(1f,length) else androidx.compose.ui.geometry.Size(length,1f)
                    drawRect(Color.Gray.copy(alpha=.5f),origin,size)
                }
                i++
            }
        }
        if (wide) LazyRow(Modifier.fillMaxSize().testTag("stage"),verticalAlignment=Alignment.CenterVertically,
            contentPadding=PaddingValues(horizontal=20.dp)) {
            itemsIndexed(pieces) { i,p -> Tile(r,i,p,cross,scale) }
        } else LazyColumn(Modifier.fillMaxSize().testTag("stage"),horizontalAlignment=Alignment.CenterHorizontally,
            contentPadding=PaddingValues(vertical=20.dp)) {
            itemsIndexed(pieces) { i,p -> Tile(r,i,p,cross,scale) }
        }
    }
}

@Composable
private fun Tile(r: Roll,i: Int,p: Piece,cross: Dp,scale: Float) {
    val s = LocalStudio.current
    val wide = r.horizontal
    val len = (p.length*scale).dp.coerceAtLeast(1.dp)
    val size = if (wide) Modifier.size(len,cross) else Modifier.size(cross,len)
    Box(size.background(Color.White)) {
        Box(Modifier.fillMaxSize().clip(RectangleShape)) {
            val offset = (-p.start*scale).dp
            Preview(p.frame,1440,Modifier.wrapContentSize(Alignment.TopStart,unbounded=true)
                .offset(if (wide) offset else 0.dp,if (wide) 0.dp else offset)
                .requiredSize((p.frame.width*scale).dp,(p.frame.height*scale).dp))
        }
        if (i>0) {
            val joint = r[i-1]
            val status = if (joint.auto) s.t("auto")+" ✓" else s.t("manual")+" ✎"
            val title = s.t("seam")+" $i–${i+1} · $status ${joint.overlap} px"
            val line = if (wide) Modifier.fillMaxHeight().width(2.dp) else Modifier.fillMaxWidth().height(2.dp)
            Box(line.background(laser))
            Surface(Modifier.align(if (wide) Alignment.CenterStart else Alignment.TopCenter)
                .testTag("seam${i-1}").clickable { s.seam=i-1 },
                shape=RoundedCornerShape(20.dp),border=BorderStroke(2.dp,laser),color=if (joint.auto) ink else laser) {
                Text(title,Modifier.padding(12.dp,8.dp),color=Color.White,fontFamily=mono,fontSize=12.sp)
            }
        }
    }
}

@Composable
private fun Loupe(i: Int) {
    val s = LocalStudio.current
    val r = s.roll
    val j = r[i]
    var diff by remember { mutableStateOf(true) }
    var images by remember { mutableStateOf<Pair<Bitmap,Bitmap>?>(null) }
    LaunchedEffect(i) {
        try {
            images = withContext(Dispatchers.IO) { s.disk.load(r.frames[i]) to s.disk.load(r.frames[i+1]) }
        } catch (e: CancellationException) { throw e }
        catch (_: Exception) { s.seam=null; s.message="failure" }
    }
    var preview by remember { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(j,diff,images) {
        images?.let { preview = withContext(Dispatchers.Default) { ghost(it.first,it.second,j,r.horizontal,diff) } }
    }
    fun edit(next: Seam) { s.edit(r.edit(i,next.copy(auto=false))) }
    BackHandler { s.seam=null }
    Surface(Modifier.padding(12.dp),shape=RoundedCornerShape(20.dp),color=ink,contentColor=Color.White) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(14.dp),horizontalAlignment=Alignment.CenterHorizontally) {
            Row(verticalAlignment=Alignment.CenterVertically) {
                Text(s.t("seam")+"  ${i+1} / ${i+2}    2×",Modifier.weight(1f),fontFamily=mono)
                TextButton(onClick={s.seam=null},modifier=Modifier.testTag("done")) { Text(s.t("done")) }
            }
            Row {
                for (mode in listOf(false,true)) {
                    FilterChip(selected=diff==mode,onClick={diff=mode},label={Text(s.t(if (mode) "difference" else "normal"),color=Color.White)},
                        colors=FilterChipDefaults.filterChipColors(selectedContainerColor=laser))
                }
            }
            Box(Modifier.fillMaxWidth().height(190.dp).clip(RoundedCornerShape(24.dp)).background(Color.Black),Alignment.Center) {
                preview?.let {
                    Image(it.asImageBitmap(),null,Modifier.requiredSize((it.width*2).dp,(it.height*2).dp),filterQuality=FilterQuality.None)
                }
                val line = if (r.horizontal) Modifier.width(1.dp).fillMaxHeight() else Modifier.height(1.dp).fillMaxWidth()
                Box(line.background(laser))
            }
            val b = r.frames[i+1].length(r.horizontal)
            Control("overlap",j.overlap,b-1) { edit(j.copy(overlap=it)) }
            Row(Modifier.horizontalScroll(rememberScrollState())) {
                for (n in listOf(-10,-1,1,10)) {
                    TextButton(onClick={edit(j.copy(overlap=j.overlap+n))},modifier=Modifier.testTag("nudge$n")) {
                        Text((if (n>0) "+" else "")+n,fontFamily=mono,color=Color.White)
                    }
                }
            }
            Control(if (r.horizontal) "leading" else "top",j.top,b/2) { edit(j.copy(top=it)) }
            Control(if (r.horizontal) "trailing" else "bottom",j.bottom,r.frames[i].length(r.horizontal)/2) { edit(j.copy(bottom=it)) }
            Button(onClick={s.update(r.copy(seams=r.seams-r.key(i)),i)}) { Text(s.t("rematch"),color=Color.White) }
        }
    }
}

@Composable
private fun Control(key: String,value: Int,limit: Int,change: (Int)->Unit) {
    Row(Modifier.fillMaxWidth()) {
        Text(LocalStudio.current.t(key),Modifier.weight(1f))
        Text("$value px",Modifier.testTag(key),color=laser,fontFamily=mono)
    }
    Slider(value.toFloat(),{change(it.toInt())},valueRange=0f..maxOf(1,limit).toFloat())
}
