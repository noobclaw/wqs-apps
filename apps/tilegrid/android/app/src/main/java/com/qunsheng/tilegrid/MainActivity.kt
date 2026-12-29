package com.qunsheng.tilegrid

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.input.*
import androidx.compose.ui.unit.*
import kotlinx.coroutines.*

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroidSize
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.foundation.lazy.LazyColumn

val cobalt=Color(0xff1f4e9e)
val kiln=Color(0xffc4573b)
val amber=Color(0xffe08a1e)
val mono=FontFamily.Monospace
val darkLocal=compositionLocalOf { false }

class MainActivity:ComponentActivity() {
    lateinit var studio:Studio
    internal var testDark by mutableStateOf<Boolean?>(null)
    internal var testScale by mutableStateOf<Float?>(null)
    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        studio=Studio(this)
        setContent {
            val dark=testDark ?: isSystemInDarkTheme()
            val scheme=if(dark) darkColorScheme(primary=Color(0xff9dc2ff),surface=Color(0xff20242a))
                else lightColorScheme(primary=cobalt,background=Color(0xfff2f4f7),surface=Color.White)
            val density=LocalDensity.current
            CompositionLocalProvider(darkLocal provides dark,
                LocalDensity provides Density(density.density,testScale ?: density.fontScale)) {
                MaterialTheme(colorScheme=scheme) {
                    Surface(color=scheme.background) { studio.App() }
                }
            }
        }
    }
    override fun onResume() { super.onResume(); studio.resume() }
    override fun onPause() { studio.pause(); super.onPause() }
    override fun onDestroy() { studio.store.close(); super.onDestroy() }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun Studio.App() {
    val t=words
    BackHandler(enabled=panel!="") { panel="" }
    Column(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).safeDrawingPadding().imePadding()) {
        if(panel=="" || panel=="dimensions") {
            Box(Modifier.weight(1f)) {
                when(tab) { 0 -> Planner(); 1 -> Materials(); else -> Projects() }
            }
            Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surface).padding(4.dp)) {
                listOf("layout","materials","projects").forEachIndexed { n,key ->
                    Column(Modifier.weight(1f).clip(RoundedCornerShape(20.dp))
                        .background(if(tab==n) cobalt.copy(alpha=0.13f) else Color.Transparent)
                        .testTag(key).clickable { tab=n }.padding(5.dp),horizontalAlignment=Alignment.CenterHorizontally) {
                        val color=if(tab==n) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
                        Icon(listOf(Icons.Default.GridView,Icons.Default.Layers,Icons.Default.FolderOpen)[n],t(key),tint=color)
                        Text(t(key),color=color,fontSize=12.sp,softWrap=true)
                    }
                }
            }
        } else if(panel=="unlock") Paywall()
        else {
            Row(Modifier.fillMaxWidth().padding(horizontal=12.dp),verticalAlignment=Alignment.CenterVertically) {
                IconButton(onClick={panel=""}) { Icon(Icons.Default.Close,t("cancel")) }
                Text(t(panel),fontWeight=FontWeight.Bold,fontSize=22.sp,modifier=Modifier.weight(1f))
                TextButton(onClick={ panel="" }) { Text(t("done")) }
            }
            if(panel=="cutlist") {
                val cuts=plan?.tiles?.filterNot { it.whole }.orEmpty()
                LazyColumn { items(cuts.size) { i ->
                    val a=cuts[i]
                    Text("C-${i+1}   ${dim(a.w)} × ${dim(a.h)}",Modifier.padding(12.dp),fontFamily=mono,
                        color=if(a.sliver) amber else MaterialTheme.colorScheme.onSurface)
                } }
            } else Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(14.dp),
                verticalArrangement=Arrangement.spacedBy(12.dp)) {
                when(panel) {
                    "settings" -> Settings()
                    "share" -> Share()
                    "language" -> languages.forEachIndexed { n,key ->
                        Action(languageNames[n],Icons.Default.Language,key) { save(book.copy(lang=key)); panel="settings" }
                    }
                    "units" -> units.forEachIndexed { n,key ->
                        Action(t(key),Icons.Default.Straighten,key) { save(book.copy(unit=n)); panel="settings" }
                    }
                }
            }
        }
    }
    if(panel=="dimensions") {
        ModalBottomSheet(onDismissRequest={panel=""},sheetState=rememberModalBottomSheetState(skipPartiallyExpanded=true)) {
            Row(Modifier.fillMaxWidth().padding(horizontal=14.dp),verticalAlignment=Alignment.CenterVertically) {
                Text(t("dimensions"),Modifier.weight(1f),fontSize=22.sp,fontWeight=FontWeight.Bold)
                TextButton({submit(draft)},enabled=draft.valid) { Text(t("done")) }
            }
            Column(Modifier.fillMaxWidth().heightIn(max=560.dp).imePadding().verticalScroll(rememberScrollState()).padding(14.dp),
                verticalArrangement=Arrangement.spacedBy(12.dp)) { Dimensions() }
        }
    }
    if(alert!="") {
        val clear={ alert=""; confirm=null }
        AlertDialog(onDismissRequest=clear,title={ Text(t(alert)) },
            confirmButton={ TextButton(onClick={ val f=confirm; clear(); f?.invoke() }) { Text(t("done")) } },
            dismissButton={ if(confirm!=null) TextButton(onClick=clear) { Text(t("cancel")) } })
    }
}

@Composable fun Action(text:String,icon:ImageVector,tag:String="",click:()->Unit) {
    Row(Modifier.fillMaxWidth().testTag(tag).clickable(onClick=click).padding(12.dp),
        verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)) {
        Icon(icon,null,tint=MaterialTheme.colorScheme.primary)
        Text(text,Modifier.weight(1f))
        Icon(Icons.Default.ChevronRight,null)
    }
}
@Composable fun Studio.MenuTitle(modifier:Modifier=Modifier) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        Row(Modifier.clickable { open=true },verticalAlignment=Alignment.CenterVertically) {
            Text(words.title(r),Modifier.weight(1f,false),fontSize=22.sp,fontWeight=FontWeight.Bold)
            Icon(Icons.Default.ArrowDropDown,null)
        }
        DropdownMenu(expanded=open,onDismissRequest={open=false}) {
            book.rooms.forEach { room ->
                DropdownMenuItem(text={Text(words.title(room))},onClick={save(book.copy(selected=room.id)); open=false})
            }
        }
    }
}
@Composable fun Studio.Map(plan:Plan,modifier:Modifier,margin:Int=36,hero:Boolean=false,origin:Boolean=false) {
    val dark=darkLocal.current
    val t=words
    Canvas(modifier) {
        Drawing.map(drawContext.canvas.nativeCanvas,plan,t,unit,size.width,size.height,margin.dp.toPx(),dark && !hero,hero,origin=origin)
    }
}
@Composable fun Studio.Planner() {
    val t=words
    val large=LocalDensity.current.fontScale>1.4f
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val height=maxOf(300.dp,maxHeight-335.dp)
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal=10.dp),verticalArrangement=Arrangement.spacedBy(5.dp)) {
            Row(verticalAlignment=Alignment.CenterVertically) {
                MenuTitle(Modifier.weight(1f))
                IconButton({panel="share"},Modifier.testTag("share")) { Icon(Icons.Default.Share,t("share")) }
                IconButton({panel="settings"},Modifier.testTag("settings")) { Icon(Icons.Default.Settings,t("settings")) }
            }
            Choices(shapes,r.shape) { n ->
                if(n==4) {
                    if(!store.pro) panel="unlock"
                    else edit(2,r.copy(holes=r.holes+Hole(t("hole"),0.0,0.0,r.w/4,r.h/4)))
                } else edit(2,r.copy(shape=n,vertices=if(n==3) r.walls else r.vertices,
                    notchW=minOf(r.w/2,r.notchW),notchH=minOf(r.h/2,r.notchH)))
            }
            plan?.let { Board(it,height) } ?: Box(Modifier.height(height)) { CircularProgressIndicator() }
            Choices(patterns,r.pattern) { n ->
                if(n>=3 && !store.pro) panel="unlock"
                else if(r.isSample) edit(0,r.copy(pattern=n,holes=if(store.pro) r.holes else emptyList()))
                else change(r.copy(pattern=n))
            }
            if(large) { Origin(); Pad() }
            else Row(verticalAlignment=Alignment.CenterVertically) { Box(Modifier.weight(1f)) { Origin() }; Pad() }
        }
    }
}
@Composable fun Studio.Board(p:Plan,height:Dp) {
    val t=words
    var zoom by remember(r.id) { mutableFloatStateOf(1f) }
    var pan by remember(r.id) { mutableStateOf(Offset.Zero) }
    var moving by remember { mutableStateOf(false) }
    Box(Modifier.fillMaxWidth().height(height).clip(RoundedCornerShape(10.dp))
        .testTag("board")
        .pointerInput(r.id,moving) {
            awaitEachGesture {
                val down=awaitFirstDown(requireUnconsumed=false)
                val scale=Drawing.scale(r,size.width.toFloat(),size.height.toFloat(),36.dp.toPx())
                val cx=size.width/2f+pan.x+((r.origin.x-r.w/2)*scale*zoom).toFloat()
                val cy=size.height/2f+pan.y-((r.origin.y-r.h/2)*scale*zoom).toFloat()
                val draggingOrigin=moving || (down.position-Offset(cx,cy)).getDistance()<24.dp.toPx()
                var pastSlop=false
                var delta=Offset.Zero
                var factor=1f
                while(true) {
                    val event=awaitPointerEvent()
                    if(event.changes.any { it.isConsumed } || event.changes.none { it.pressed }) break
                    delta+=event.calculatePan()
                    factor*=event.calculateZoom()
                    if(!pastSlop) {
                        val pinch=kotlin.math.abs(1f-factor)*event.calculateCentroidSize(useCurrent=false)
                        if(maxOf(delta.getDistance(),pinch)<=viewConfiguration.touchSlop) continue
                        pastSlop=true
                    }
                    zoom=(zoom*factor).coerceIn(1f,8f)
                    if(draggingOrigin && event.changes.size==1 && event.changes.first().id==down.id) {
                        if(delta!=Offset.Zero) change(r.copy(x=r.x+delta.x/(scale*zoom),y=r.y-delta.y/(scale*zoom)))
                    } else pan+=delta
                    event.changes.forEach { if(it.position!=it.previousPosition) it.consume() }
                    delta=Offset.Zero
                    factor=1f
                }
            }
        }) {
        Map(p,Modifier.fillMaxSize().graphicsLayer {
            scaleX=zoom; scaleY=zoom; translationX=pan.x; translationY=pan.y
        },origin=true)
        IconButton({moving=!moving},Modifier.background(MaterialTheme.colorScheme.surface,CircleShape)) {
            Icon(if(moving) Icons.Default.OpenWith else Icons.Default.PanTool,t("origin"))
        }
        val clear=p.slivers==0
        val badge=if(clear) Color(0xff247866) else amber
        Text("${if(clear) "✓" else "⚠"} ${p.slivers} ${t("slivers")}",Modifier.align(Alignment.TopEnd)
            .background(badge.copy(alpha=0.25f),CircleShape).padding(8.dp),fontSize=12.sp,fontWeight=FontWeight.Bold)
        ElevatedButton({edit(0)},Modifier.align(Alignment.BottomCenter).testTag("dimensions")) {
            Icon(Icons.Default.Straighten,null)
            Text(listOf("tile","grout","room").joinToString(" · ") { t(it) })
        }
        IconButton({zoom=1f; pan=Offset.Zero},Modifier.align(Alignment.BottomEnd)) { Icon(Icons.Default.CropFree,t("fit")) }
    }
}
@Composable fun Studio.Choices(keys:List<String>,selected:Int,choose:(Int)->Unit) {
    val items=if(keys==shapes) keys+"hole" else keys
    Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceVariant,RoundedCornerShape(16.dp))
        .horizontalScroll(rememberScrollState()).padding(3.dp)) {
        items.forEachIndexed { n,key ->
            val color=if(n==selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
            Column(Modifier.clip(RoundedCornerShape(12.dp)).background(if(n==selected) MaterialTheme.colorScheme.surface else Color.Transparent)
                .testTag(key).clickable { choose(n) }.padding(horizontal=8.dp,vertical=9.dp),
                horizontalAlignment=Alignment.CenterHorizontally) {
                if(keys==patterns) PatternIcon(n,color)
                Text((if(n==4 && keys==shapes) "+ " else "")+words(key),fontSize=12.sp,color=color,fontWeight=FontWeight.SemiBold)
            }
        }
    }
}
@Composable fun PatternIcon(n:Int,color:Color) {
    Canvas(Modifier.size(30.dp,22.dp).clip(RectangleShape)) {
        val c=drawContext.canvas.nativeCanvas
        c.save(); c.translate(size.width/2,size.height/2); c.scale(density,density)
        if(n>=3) c.rotate(45f)
        val paint=android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
        paint.color=color.toArgb()
        for(j in -3..3) for(i in -3..3) {
            val y=j*6f
            if(n==4) {
                val x=i*12f-y; val v=i*12f+y
                c.drawRect(x,v,x+11,v+5,paint); c.drawRect(x+12,v,x+17,v+11,paint)
            } else {
                val x=i*12f+j*listOf(0,6,4,0)[n]
                paint.style=android.graphics.Paint.Style.STROKE; paint.strokeWidth=1f
                c.drawRect(x,y,x+12,y+6,paint)
            }
        }
        c.restore()
    }
}
@Composable fun Studio.Origin() {
    Column(verticalArrangement=Arrangement.spacedBy(4.dp)) {
        Text("▣  "+words("origin"),fontWeight=FontWeight.Bold)
        Choices(listOf("center","corner"),if(r.center) 0 else 1) { change(r.copy(center=it==0)) }
        Text("X ${dim(r.x)}   Y ${dim(r.y)}",Modifier.testTag("offset"),fontFamily=mono,fontSize=12.sp)
        Text(words("lock"),fontSize=12.sp,color=MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
@Composable fun Studio.Pad() {
    var coarse by remember { mutableStateOf(false) }
    val haptic=LocalHapticFeedback.current
    val step=if(unit==2) (if(coarse) 25 else 5)/25.4 else if(coarse) 1.0 else 0.125
    @Composable fun Arrow(icon:ImageVector,tag:String,x:Int,y:Int) {
        IconButton({
            change(r.copy(x=r.x+x*step,y=r.y+y*step))
            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        },Modifier.testTag(tag)) { Icon(icon,(if(x==0) "Y " else "X ")+dim((x+y)*step),tint=MaterialTheme.colorScheme.primary) }
    }
    Column(Modifier.background(cobalt.copy(alpha=0.1f),CircleShape),horizontalAlignment=Alignment.CenterHorizontally) {
        Arrow(Icons.Default.KeyboardArrowUp,"up",0,1)
        Row(verticalAlignment=Alignment.CenterVertically) {
            Arrow(Icons.AutoMirrored.Filled.KeyboardArrowLeft,"left",-1,0)
            Box(Modifier.sizeIn(minWidth=52.dp,minHeight=52.dp).background(cobalt,CircleShape).clickable { coarse=!coarse },contentAlignment=Alignment.Center) {
                Text("±"+dim(step),color=Color.White,fontSize=12.sp,fontWeight=FontWeight.Bold)
            }
            Arrow(Icons.AutoMirrored.Filled.KeyboardArrowRight,"right",1,0)
        }
        Arrow(Icons.Default.KeyboardArrowDown,"down",0,-1)
    }
}
