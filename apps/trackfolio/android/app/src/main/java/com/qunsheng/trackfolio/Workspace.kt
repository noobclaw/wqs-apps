package com.qunsheng.trackfolio

import android.content.res.Configuration
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.*
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import kotlinx.coroutines.*
import java.util.Locale
import kotlin.math.*

val pine=Color(0xff116448)
val amber=Color(0xffdc6a24)
val night=Color(0xff121614)
val paper=Color(0xfff7f5ef)
val mono=FontFamily.Monospace
val modes=listOf(R.string.elev,R.string.grade,R.string.speed)
@Composable fun tr(id: Int)=LocalContext.current.getString(id)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Root(s: Studio,activity: MainActivity,dark: Boolean=isSystemInDarkTheme()) {
    val config=LocalConfiguration.current
    val context=remember(config,s.language) {
        val changed=Configuration(config)
        changed.setLocale(Locale.forLanguageTag(s.language))
        activity.createConfigurationContext(changed)
    }
    val open=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { it?.let(s::receive) }
    val save=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) {
        if (it!=null) s.write(activity,it)
    }
    val photo=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/png")) {
        if (it!=null) s.write(activity,it)
    }
    DisposableEffect(s,activity) {
        s.choose={ zip ->
            s.restoring=zip
            s.page=null
            runCatching { open.launch(arrayOf("*/*")) }.onFailure { s.message=R.string.error_file }
        }
        s.destination={ name ->
            runCatching { if (s.format=="png") photo.launch(name) else save.launch(name) }
                .onFailure { s.message=R.string.error_file }
        }
        onDispose { s.choose={}; s.destination={} }
    }
    val palette=if (dark) darkColorScheme(primary=Color(0xff84e5bd),background=night,surface=Color(0xff142b25))
        else lightColorScheme(primary=pine,background=paper,surface=Color(0xfffcfbf6))
    CompositionLocalProvider(LocalContext provides context) {
        MaterialTheme(colorScheme=palette) {
            Box(Modifier.fillMaxSize().background(palette.background),contentAlignment=Alignment.Center) {
                val a=s.stats
                if (a!=null) Stage(s,a,dark)
                else if (!s.busy) Column(horizontalAlignment=Alignment.CenterHorizontally) {
                    Button(onClick={ s.choose(false) }) { Text("+ "+tr(R.string.add_file)+" GPX / KML / TCX") }
                    TextButton(onClick={ s.choose(true) },modifier=Modifier.testTag("restoreZip")) { Text(tr(R.string.restore_zip)) }
                    TextButton(onClick={ s.page=Page.Settings }) { Text(tr(R.string.settings)) }
                }
                if (s.busy) {
                    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha=.12f)).clickable { },contentAlignment=Alignment.Center) {
                        CircularProgressIndicator()
                    }
                }
            }
            val page=s.page
            if (page!=null) {
                ModalBottomSheet(onDismissRequest={ s.page=null },sheetState=rememberModalBottomSheetState(skipPartiallyExpanded=true),
                    dragHandle=null,containerColor=palette.surface) {
                    Panels(s,activity,page)
                }
            }
            if (s.message!=0) {
                AlertDialog(onDismissRequest={ s.message=0 },text={ Text(tr(s.message)) },
                    confirmButton={ TextButton(onClick={ s.message=0 }) { Text(tr(R.string.done)) } })
            }
        }
    }
}

@Composable
private fun Stage(s: Studio,a: Analysis,dark: Boolean) {
    var zoom by remember(a) { mutableFloatStateOf(1f) }
    var offset by remember(a) { mutableStateOf(Offset.Zero) }
    fun fit() { zoom=1f; offset=Offset.Zero }
    LaunchedEffect(s.focus) { if (s.focus>=0) fit() }
    val glass=MaterialTheme.colorScheme.surface.copy(alpha=.92f)
    val glassInk=if (dark) Color(0xFFF2F6F3) else MaterialTheme.colorScheme.onSurface
    val relief=painterResource(if (dark) R.drawable.night else R.drawable.paper)
    Image(relief,null,Modifier.fillMaxSize().graphicsLayer {
        scaleX=1.12f+(zoom-.6f)*.13f
        scaleY=scaleX
        translationX=offset.x*.1f
        translationY=offset.y*.1f
    },contentScale=ContentScale.Crop)
    BoxWithConstraints(Modifier.fillMaxSize().systemBarsPadding()) {
        val heights=listOf(94.dp,minOf(326.dp,maxHeight*.45f),maxHeight*(if (s.tab==2) .58f else .71f))
        var shift by remember { mutableFloatStateOf(0f) }
        val screenDensity=LocalDensity.current
        val height=(heights[s.detent]-with(screenDensity) { shift.toDp() })
            .coerceIn(94.dp, maxOf(94.dp, heights.last()))
        Box(Modifier.fillMaxWidth().height(maxOf(0.dp,maxHeight-height))) {
            Canvas(Modifier.fillMaxSize().testTag("map")
                .pointerInput(a) { detectTapGestures(onDoubleTap={ fit() }) }
                .pointerInput(a) { detectTransformGestures { _,pan,factor,_ ->
                    zoom=(zoom*factor).coerceIn(.6f,40f)
                    offset+=pan
                } }) {
                val d=screenDensity.density
                val w=size.width/d
                val h=size.height/d
                val scale=min(max(40f,w-134)/a.width,max(32f,h-166)/a.height)*zoom
                val map=Projection(a,w/2-22+offset.x/d,h/2+offset.y/d,scale)
                val trim=if (s.tab==2) s.from..s.to else null
                drawIntoCanvas { target ->
                    val c=target.nativeCanvas
                    c.save()
                    c.scale(d,d)
                    Painter(c,map).stage(w,h,s.unit,s.mode,s.index,trim,s.focus,dark)
                    c.restore()
                }
            }
            val labels=when(s.mode) {
                1 -> "-"+a.steep.fmt()+"%" to "+"+a.steep.fmt()+"%"
                2 -> "0" to s.unit.velocity(a.fastest)
                else -> s.unit.altitude(a.low) to s.unit.altitude(a.high)
            }
            Row(Modifier.align(Alignment.BottomCenter).padding(bottom=19.dp).background(glass,CircleShape).padding(8.dp),
                verticalAlignment=Alignment.CenterVertically) {
                Text(labels.first,color=glassInk,fontSize=10.sp,fontFamily=mono)
                Box(Modifier.padding(horizontal=6.dp).size(54.dp,6.dp).background(Brush.horizontalGradient(listOf(Color.Cyan,pine,Color.Yellow,amber,Color.Red))))
                Text(labels.second,color=glassInk,fontSize=10.sp,fontFamily=mono)
            }
        }
        Row(Modifier.fillMaxWidth().padding(12.dp,8.dp),horizontalArrangement=Arrangement.spacedBy(12.dp)) {
            Surface(onClick={ s.page=Page.Library },modifier=Modifier.weight(1f).testTag("library"),
                shape=RoundedCornerShape(26.dp),color=glass,contentColor=glassInk,shadowElevation=5.dp) {
                Row(Modifier.padding(13.dp),verticalAlignment=Alignment.CenterVertically) {
                    if (screenDensity.fontScale>1.3f) {
                        Column(Modifier.weight(1f)) {
                            Text(a.track.name,fontFamily=FontFamily.Serif,fontSize=13.sp,lineHeight=16.sp,fontWeight=FontWeight.Bold)
                            Text(s.unit.length(a.total),fontFamily=mono,fontSize=11.sp)
                        }
                    } else {
                        Text(a.track.name,Modifier.weight(1f),fontFamily=FontFamily.Serif,fontSize=15.sp,
                            lineHeight=17.sp,fontWeight=FontWeight.Bold,maxLines=2,overflow=TextOverflow.Ellipsis)
                        Text(" · "+s.unit.length(a.total),fontFamily=mono,fontSize=12.sp)
                    }
                    Icon(Icons.Outlined.ExpandMore,null,Modifier.size(18.dp))
                }
            }
            Surface(shape=RoundedCornerShape(32.dp),color=glass,contentColor=glassInk,shadowElevation=5.dp) {
                val iconInk=if (dark) glassInk else MaterialTheme.colorScheme.primary
                Column(Modifier.width(if (screenDensity.fontScale>1.3f) 92.dp else 72.dp).padding(vertical=6.dp)) {
                    Rail(Icons.Outlined.Add,R.string.add_file,"import",iconInk) { s.choose(false) }
                    Rail(Icons.Outlined.Palette,modes[s.mode],"mode",if (dark) glassInk else amber) { s.mode=(s.mode+1)%3 }
                    Rail(Icons.Outlined.CenterFocusStrong,R.string.fit,"fit",iconInk) { fit() }
                    Rail(Icons.Outlined.IosShare,R.string.card,"card",iconInk) { s.page=Page.Share }
                    Rail(Icons.Outlined.Settings,R.string.settings,"settings",iconInk) { s.page=Page.Settings }
                }
            }
        }
        Surface(Modifier.align(Alignment.BottomCenter).height(height).fillMaxWidth(),shape=RoundedCornerShape(topStart=29.dp,topEnd=29.dp),shadowElevation=9.dp) {
            Column(Modifier.padding(horizontal=16.dp)) {
                Box(Modifier.fillMaxWidth().height(26.dp).testTag("detent")
                    .clickable { s.detent=(s.detent+1)%3 }
                    .draggable(rememberDraggableState { shift+=it },Orientation.Vertical,
                        onDragStopped={ velocity ->
                            val end=height-with(screenDensity) { (velocity*.12f).toDp() }
                            s.detent=heights.indices.minBy { abs((heights[it]-end).value) }
                            shift=0f
                        }),contentAlignment=Alignment.Center) {
                    Box(Modifier.size(42.dp,5.dp).background(Color.Gray.copy(alpha=.42f),CircleShape))
                }
                Inspector(s,a)
            }
        }
    }
}
@Composable
private fun Rail(icon: ImageVector,key: Int,tag: String,tint: Color,action: ()->Unit) {
    Column(Modifier.testTag(tag).clickable(onClick=action).fillMaxWidth().heightIn(min=51.dp).padding(3.dp),
        horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center) {
        Icon(icon,null,Modifier.size(22.dp),tint=tint)
        Text(tr(key),fontSize=10.sp,lineHeight=11.sp,textAlign=TextAlign.Center,fontWeight=FontWeight.SemiBold)
    }
}

@Composable
private fun Inspector(s: Studio,a: Analysis) {
    val t=a.track
    val u=s.unit
    val values=listOf(u.length(a.total),"+"+u.altitude(a.gain),a.clock,a.steep.fmt()+"%")
    val large=LocalDensity.current.fontScale>1.3
    val keys=listOf(R.string.distance,R.string.ascent,R.string.duration,R.string.steep)
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        for (part in keys.indices.chunked(if (large) 2 else 4)) {
            Row(Modifier.fillMaxWidth().padding(bottom=12.dp)) {
                for (i in part) Column(Modifier.weight(1f),horizontalAlignment=Alignment.CenterHorizontally) {
                    Text(tr(keys[i]),fontSize=11.sp,textAlign=TextAlign.Center,lineHeight=14.sp)
                    Text(values[i],fontSize=14.sp,fontWeight=FontWeight.Bold,fontFamily=mono)
                }
            }
        }
        Row(Modifier.fillMaxWidth().background(Color.Gray.copy(alpha=.13f),RoundedCornerShape(12.dp)).padding(3.dp),
            verticalAlignment=Alignment.CenterVertically) {
            listOf(R.string.profile,R.string.marks,R.string.edit).forEachIndexed { i,key ->
                val bg=if (s.tab==i) MaterialTheme.colorScheme.surface else Color.Transparent
                Text(tr(key),Modifier.weight(1f).testTag("tab$i").background(bg,RoundedCornerShape(10.dp)).clickable {
                    s.tab=i
                    if (i!=1) s.focus=-1
                    if (i==2) s.detent=2
                }.padding(vertical=9.dp),textAlign=TextAlign.Center,fontSize=13.sp,fontWeight=FontWeight.Bold)
            }
        }
        Spacer(Modifier.height(10.dp))
        when(s.tab) {
            0 -> {
                val p=a.points[s.index]
                Row {
                    Text(tr(R.string.chart),Modifier.weight(1f),fontWeight=FontWeight.Bold)
                    Text(u.length(a.distance[s.index],2),fontFamily=mono,fontSize=13.sp)
                }
                Text("● "+u.altitude(p.ele ?: 0.0)+"    "+a.grade[s.index].fmt()+"%    "+u.velocity(a.speed[s.index]),
                    color=MaterialTheme.colorScheme.primary,fontFamily=mono,fontSize=13.sp)
                Graph(s,a,if (s.detent==2) 165.dp else 94.dp)
                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween) {
                    listOf("0",u.length(a.total/2),u.length(a.total)).forEach { Text(it,fontFamily=mono,fontSize=11.sp) }
                }
                Text(tr(R.string.descent)+"   "+u.altitude(a.loss))
                Text(p.lat.fmt(6)+"    "+p.lon.fmt(6),fontFamily=mono)
            }
            1 -> {
                TextButton(onClick={ s.focus=-1; s.page=Page.Mark }) { Text("+ "+tr(R.string.add_mark)) }
                t.marks.forEachIndexed { i,m ->
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Icon(Icons.Outlined.Place,null,tint=MaterialTheme.colorScheme.primary)
                        Column(Modifier.weight(1f).clickable {
                            s.index=t.nearest(m.point); s.focus=i; s.detent=1
                        }.padding(9.dp)) {
                            Text(m.name,fontWeight=FontWeight.Bold)
                            Text(m.note.ifBlank { u.altitude(m.point.ele ?: 0.0) },fontSize=12.sp)
                        }
                        IconButton(onClick={ s.focus=i; s.page=Page.Mark }) { Icon(Icons.Outlined.Edit,tr(R.string.edit)) }
                    }
                    HorizontalDivider()
                }
            }
            else -> Editor(s,a)
        }
    }
}

@Composable
private fun Editor(s: Studio,a: Analysis) {
    val t=a.track
    val last=t.points.lastIndex
    Row {
        TextButton(onClick={ s.save(t.split(s.index)) },enabled=s.index in 1 until last,modifier=Modifier.weight(1f)) { Text(tr(R.string.split)) }
        TextButton(onClick={ s.save(listOf(t.reverse())) },modifier=Modifier.weight(1f)) { Text(tr(R.string.reverse)) }
        TextButton(onClick={ s.page=Page.Merge },enabled=s.items.size>1,modifier=Modifier.weight(1f)) { Text(tr(R.string.merge)) }
    }
    Text(tr(R.string.trim)+"   "+s.unit.length(a.distance[s.from],2)+" – "+s.unit.length(a.distance[s.to],2),fontFamily=mono,color=amber)
    Graph(s,a,64.dp)
    Row(verticalAlignment=Alignment.CenterVertically) {
        Text("A  ")
        Slider(s.from.toFloat(),{ s.from=it.roundToInt().coerceIn(0,s.to-1) },valueRange=0f..last.toFloat())
    }
    Row(verticalAlignment=Alignment.CenterVertically) {
        Text("B  ")
        Slider(s.to.toFloat(),{ s.to=it.roundToInt().coerceIn(s.from+1,last) },valueRange=0f..last.toFloat())
    }
    Row(verticalAlignment=Alignment.CenterVertically) {
        Text(tr(R.string.keep),Modifier.weight(1f))
        Switch(s.keep,{ s.keep=it })
    }
    Button(onClick={ s.save(listOf(t.trim(s.from..s.to,s.keep))) },modifier=Modifier.fillMaxWidth()) {
        Text(tr(R.string.copy_track)+" · "+s.unit.length(a.distance[s.to]-a.distance[s.from]))
    }
    Row {
        for (f in listOf("gpx","kml")) TextButton(onClick={ s.export(f) },modifier=Modifier.weight(1f)) {
            Text(tr(R.string.export_file)+if (f=="gpx") " GPX 1.1" else " KML")
        }
    }
    if (!s.store.pro) Text(if (t.isSample) tr(R.string.sample) else tr(R.string.free_count)+" · "+max(0,2-s.limits.used))
}

@Composable
private fun Graph(s: Studio,a: Analysis,height: Dp) {
    val color=MaterialTheme.colorScheme.primary
    Canvas(Modifier.fillMaxWidth().height(height).testTag("chart").pointerInput(a) {
        awaitEachGesture {
            val first=awaitFirstDown(requireUnconsumed=false)
            s.index=a.index(first.position.x.toDouble()/size.width)
            drag(first.id) {
                it.consume()
                s.index=a.index(it.position.x.toDouble()/size.width)
            }
        }
    }) {
        val w=size.width
        val h=size.height
        fun p(i: Int,mode: Int)=Offset(w*a.fraction(i).toFloat(),h*(.95f-.86f*a.value(i,mode).toFloat()))
        val path=Path()
        path.moveTo(0f,h)
        var prev=0
        for (i in a.visible) {
            val q=p(i,0)
            path.lineTo(q.x,q.y)
            drawLine(color,p(prev,0),q,2.dp.toPx())
            drawLine(amber,p(prev,1),p(i,1),1.dp.toPx())
            prev=i
        }
        path.lineTo(w,h)
        drawPath(path,color.copy(alpha=.17f))
        for (i in if (s.tab==2) listOf(s.from,s.to) else listOf(s.index)) {
            val q=p(i,0)
            drawLine(color,Offset(q.x,0f),Offset(q.x,h),2.dp.toPx())
            drawCircle(amber,5.dp.toPx(),q)
        }
    }
}
