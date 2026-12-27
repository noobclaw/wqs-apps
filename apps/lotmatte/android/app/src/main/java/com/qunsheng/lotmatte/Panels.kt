package com.qunsheng.lotmatte

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import kotlinx.coroutines.*
import java.io.File
import kotlin.math.max

private const val POLICY = "https://bigpump.cc/privacy/"
@Composable fun Sculpture(modifier: Modifier) {
    val ctx = LocalContext.current
    val icon = remember { ctx.assets.open("monolith.png").use { requireNotNull(BitmapFactory.decodeStream(it)) } }
    Image(icon.asImageBitmap(),null,modifier)
}

@Composable fun Paywall(activity: MainActivity, m: Workbench) {
    val c = studioColors
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.End) {
        IconButton(onClick={ m.back() },modifier=Modifier.background(c.surfaceVariant,CircleShape)) {
            Icon(Icons.Outlined.Close,tr(R.string.close_action))
        }
    }
    Sculpture(Modifier.height(154.dp).scale(1.5f))
    Text("LotMatte Pro",fontSize=if(large) 25.sp else 30.sp,fontFamily=sora,fontWeight=FontWeight.SemiBold,textAlign=TextAlign.Center)
    for ((icon,key) in listOf(Icons.Outlined.Layers to R.string.unlimited,Icons.Outlined.Inventory2 to R.string.naming,Icons.Outlined.Tune to R.string.manual)) {
        Row(Modifier.fillMaxWidth().heightIn(min=44.dp),verticalAlignment=Alignment.CenterVertically) {
            Icon(icon,null,Modifier.background(c.primary.copy(alpha=0.11f),panel).padding(10.dp),tint=c.primary)
            Text(tr(key),Modifier.padding(start=12.dp),fontWeight=FontWeight.SemiBold)
        }
    }
    HorizontalDivider(color=c.outline)
    LaunchedEffect(Unit) { m.billing.refresh() }
    val amount = m.billing.price
    if (m.billing.loading || m.billing.busy) CircularProgressIndicator(Modifier.size(26.dp))
    if (amount == null) {
        if (!m.billing.loading) TextButton(onClick={ m.billing.refresh() }) { Text(tr(R.string.retry_price)) }
    } else if (stacked || amount.length>10) {
        Text(amount,fontFamily=sora,fontSize=26.sp)
        Text(tr(R.string.once))
    } else Row(verticalAlignment=Alignment.CenterVertically) {
        Text(amount,fontFamily=sora,fontSize=34.sp,fontWeight=FontWeight.SemiBold)
        Text("  "+tr(R.string.once),color=c.onSurfaceVariant)
    }
    Action(R.string.unlock,true,enabled=amount != null && !m.billing.busy && !m.billing.loading) { m.billing.unlock(activity) }
    Text(tr(R.string.promise),fontSize=14.sp,color=c.onSurfaceVariant,textAlign=TextAlign.Center)
    @Composable fun Restore() { TextButton(enabled=!m.billing.busy,onClick={ m.billing.refresh(true) }) { Text(tr(R.string.restore)) } }
    @Composable fun Privacy() { TextButton(onClick={ activity.openPage(POLICY) }) { Text(tr(R.string.privacy)) } }
    if (stacked) { Restore(); Privacy() }
    else Row { Restore(); Privacy() }
}

@Composable fun Settings(activity: MainActivity, m: Workbench) {
    Header(m,R.string.settings)
    Row(Modifier.fillMaxWidth().clip(panel).background(Color(0xff18241e)).clickable {
        if (!m.billing.pro) { m.prior=Page.SETTINGS; m.page=Page.PAYWALL }
    }.padding(8.dp),verticalAlignment=Alignment.CenterVertically) {
        Sculpture(Modifier.size(56.dp))
        Column(Modifier.weight(1f)) {
            Text("LotMatte Pro",color=Color.White,fontWeight=FontWeight.Bold)
            if (!m.billing.pro) Text(tr(R.string.trial)+" · "+maxOf(0,5-m.state.counted.size),fontSize=13.sp,color=Color.White)
        }
        if (m.billing.pro) Icon(Icons.Outlined.CheckCircle,null,tint=Color(0xff3ad18f))
    }
    @Composable fun Entry(key: Int, icon: ImageVector, value: String = "", click: () -> Unit) {
        Row(Modifier.fillMaxWidth().heightIn(min=49.dp).clickable(onClick=click).padding(horizontal=12.dp,vertical=8.dp),
            verticalAlignment=Alignment.CenterVertically) {
            Icon(icon,null,Modifier.size(21.dp),tint=studioColors.onSurfaceVariant)
            Column(Modifier.weight(1f).padding(horizontal=10.dp)) {
                Text(tr(key),fontWeight=FontWeight.Medium)
                if(stacked && value.isNotEmpty()) Text(value,fontSize=14.sp,color=studioColors.onSurfaceVariant)
            }
            if(!stacked && value.isNotEmpty()) Text(value,fontSize=14.sp,color=studioColors.onSurfaceVariant)
            Icon(Icons.Outlined.ChevronRight,null,Modifier.size(17.dp))
        }
    }
    Column(Modifier.clip(panel).background(studioColors.surface)) {
        var open by remember { mutableStateOf(false) }
        Box {
            Entry(R.string.language,Icons.Outlined.Language,languageNames[tags.indexOf(m.state.language)]) { open=true }
            DropdownMenu(expanded=open,onDismissRequest={ open=false }) {
                languageNames.forEachIndexed { index, text ->
                    DropdownMenuItem(text={ Text(text) },onClick={
                        open=false
                        m.update(m.state.copy(language=tags[index]))
                    })
                }
            }
        }
        HorizontalDivider(color=studioColors.outline)
        Entry(R.string.privacy,Icons.Outlined.PrivacyTip,"bigpump.cc") { activity.openPage(POLICY) }
        HorizontalDivider(color=studioColors.outline)
        Entry(R.string.rate,Icons.Outlined.StarOutline) { activity.rateInStore() }
        HorizontalDivider(color=studioColors.outline)
        Entry(R.string.support,Icons.Outlined.Email) { activity.openPage("mailto:lineascription@gmail.com") }
    }
    ShareCard(m,true)
}

@Composable fun ShareCard(m: Workbench, compact: Boolean) {
    val job = m.item ?: return
    if (job.stage != Stage.READY) return
    val before = tr(R.string.before)
    val after = tr(R.string.after)
    val hidden = m.state.hidden
    var proof by remember(job,hidden,before) { mutableStateOf<Bitmap?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(job,hidden,before) {
        try { proof = withContext(Dispatchers.Default) { Proof.make(m.disk.file(job.id),job,hidden,before,after) } }
        catch (e: CancellationException) { throw e }
        catch (_: OutOfMemoryError) { m.error=R.string.error_message }
        catch (_: Exception) { m.error=R.string.error_message }
    }
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
        if (compact) Text(tr(R.string.card),Modifier.weight(1f),fontWeight=FontWeight.Bold,fontSize=18.sp)
        else Spacer(Modifier.weight(1f))
        if(!large) Text("1080×1350",fontSize=13.sp)
        IconButton(onClick={
            val image = proof ?: return@IconButton
            scope.launch {
                val file = File(m.out,"LotMatte.png")
                try {
                    withContext(Dispatchers.IO) {
                        file.outputStream().use { check(image.compress(Bitmap.CompressFormat.PNG,100,it)) }
                    }
                    m.share=file
                } catch (e: CancellationException) { throw e }
                  catch (_: OutOfMemoryError) { m.error=R.string.error_message }
                  catch (_: Exception) { m.error=R.string.error_message }
            }
        },enabled=proof!=null) { Icon(Icons.Outlined.IosShare,tr(R.string.share),tint=studioColors.primary) }
    }
    proof?.let {
        Image(it.asImageBitmap(),null,Modifier.height(if(compact) 242.dp else 426.dp).aspectRatio(0.8f).clip(small).testTag("proof"))
    }
    Row(Modifier.fillMaxWidth().background(studioColors.surface,panel).padding(horizontal=14.dp,vertical=4.dp),verticalAlignment=Alignment.CenterVertically) {
        Text(tr(R.string.hide),Modifier.weight(1f))
        Switch(checked=hidden,onCheckedChange={ m.update(m.state.copy(hidden=it)) })
    }
}

@Composable fun Refine(m: Workbench) {
    val item = m.item ?: return
    var recipe by remember { mutableStateOf(item.recipe) }
    var zoomed by remember { mutableStateOf(false) }
    var focus by remember { mutableStateOf(TransformOrigin(0.78f,0.30f)) }
    var keep by remember { mutableStateOf(true) }
    var brush by remember { mutableFloatStateOf(24f) }
    val brushPx = with(LocalDensity.current) { brush.dp.toPx() }
    val undo = remember { mutableStateListOf<Recipe>() }
    fun change(next: Recipe) {
        if (next==recipe) return
        undo.add(recipe)
        recipe=next
    }
    var preview by remember { mutableStateOf<Bitmap?>(null) }
    val points = remember { mutableStateListOf<Dot>() }
    LaunchedEffect(recipe) {
        val current = recipe
        try {
            preview = withContext(Dispatchers.Default) { Matte.render(Matte.read(m.disk.file(item.id),900),current,null).bitmap }
        } catch (e: CancellationException) { throw e }
        catch (_: OutOfMemoryError) { m.error=R.string.error_message }
        catch (_: Exception) { m.error=R.string.error_message }
    }
    Header(m,R.string.refine) { m.apply(recipe,false) }
    Box(Modifier.fillMaxWidth().height(300.dp).clip(frame),contentAlignment=Alignment.Center) {
        Backdrop(m.inspect,Modifier.fillMaxSize())
        preview?.let { bitmap ->
            val zoom = if (zoomed) 2f else 1f
            Box(Modifier.aspectRatio(bitmap.width.toFloat()/bitmap.height).graphicsLayer(
                scaleX=zoom,scaleY=zoom,transformOrigin=focus
            ).testTag("refineCanvas")) {
                Image(bitmap.asImageBitmap(),null,Modifier.fillMaxSize())
                val tint = if(keep) studioColors.primary else Color.Red
                Canvas(Modifier.fillMaxSize().pointerInput(keep,brushPx,zoom) {
                    awaitEachGesture {
                        val first = awaitFirstDown(requireUnconsumed=false)
                        first.consume()
                        fun location(pos: Offset) = Dot((pos.x/size.width).coerceIn(0f,1f),(pos.y/size.height).coerceIn(0f,1f))
                        points.clear()
                        points.add(location(first.position))
                        do {
                            val event = awaitPointerEvent()
                            val touch = event.changes.first()
                            touch.consume()
                            points.add(location(touch.position))
                        } while (touch.pressed)
                        val stroke = Stroke(keep,brushPx/2/zoom/max(size.width,size.height),points.toList())
                        change(recipe.copy(strokes=recipe.strokes+stroke))
                        points.clear()
                    }
                }) {
                    val ink = tint.copy(alpha=0.55f)
                    val width = brushPx/zoom
                    if (points.size == 1) {
                        val p = points.first()
                        drawCircle(ink,width/2,Offset(p.x*size.width,p.y*size.height))
                    } else if (points.isNotEmpty()) {
                        val path = Path()
                        points.forEachIndexed { index, p ->
                            val x = p.x*size.width
                            val y = p.y*size.height
                            if (index == 0) path.moveTo(x,y) else path.lineTo(x,y)
                        }
                        drawPath(path,ink,style=androidx.compose.ui.graphics.drawscope.Stroke(
                            width=width,cap=StrokeCap.Round,join=StrokeJoin.Round))
                    }
                }
            }
        }
        TextButton(onClick={
            if (!zoomed) recipe.strokes.lastOrNull()?.points?.lastOrNull()?.let {
                focus = TransformOrigin((2*it.x-0.5f).coerceIn(0f,1f),(2*it.y-0.5f).coerceIn(0f,1f))
            }
            zoomed = !zoomed
        },modifier=Modifier.align(Alignment.TopEnd).padding(8.dp).background(studioColors.surface,CircleShape)) {
            Icon(Icons.Outlined.Search,null,Modifier.size(18.dp))
            Text(if (zoomed) "1.0×" else "2.0×")
        }
    }
    Keys(m,true)
    Actions({ Action(R.string.keep,keep,it,Icons.Outlined.Brush) { keep=true } },
        { Action(R.string.erase,!keep,it,Icons.Outlined.AutoFixNormal) { keep=false } })
    if (stacked) Text(tr(R.string.brush)+" · "+brushPx.toInt()+" px")
    Row(verticalAlignment=Alignment.CenterVertically) {
        if (!stacked) Text(tr(R.string.brush))
        Slider(brush,{ brush=it },Modifier.weight(1f),valueRange=4f..128f)
        if (!stacked) Text(brushPx.toInt().toString()+" px")
    }
    if(stacked) Text(tr(R.string.feather))
    Row(verticalAlignment=Alignment.CenterVertically) {
        if(!stacked) Text(tr(R.string.feather))
        Slider(recipe.feather.toFloat(),{ change(recipe.copy(feather=it.toInt())) },Modifier.weight(1f),valueRange=0f..4f,steps=3)
    }
    Row(Modifier.fillMaxWidth().background(studioColors.surface,panel).padding(horizontal=14.dp),verticalAlignment=Alignment.CenterVertically) {
        Text(tr(R.string.halo),Modifier.weight(1f))
        Switch(recipe.halo,{ change(recipe.copy(halo=it)) })
    }
    Actions({ Action(R.string.undo,false,it,Icons.Outlined.Undo) { if(undo.isNotEmpty()) recipe=undo.removeAt(undo.lastIndex) } },
        { Action(R.string.apply_batch,true,it) { m.apply(recipe,true) } })
    Action(R.string.reset_edit) { change(Recipe()) }
}
