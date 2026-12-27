package com.qunsheng.formdock

import android.graphics.Bitmap
import android.graphics.RectF
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.Redo
import androidx.compose.material.icons.automirrored.outlined.Undo
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource as tr
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.qunsheng.formdock.R
import com.qunsheng.formdock.export.drawField
import com.qunsheng.formdock.export.LockedPdf
import com.qunsheng.formdock.export.raster
import com.qunsheng.formdock.export.readerPdf
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.withContext
import java.time.LocalDate
import java.time.format.DateTimeFormatter

@Composable fun Prompt(label: String, initial: String="", close: () -> Unit,
                      valid: (String) -> Boolean = { it.isNotBlank() && it.length <= 500 }, save: (String) -> Unit) {
    var value by remember { mutableStateOf(initial) }
    AlertDialog(onDismissRequest=close,title={ Text(label) },text={
        OutlinedTextField(value,{ value=it },singleLine=true,isError=value.isNotEmpty() && !valid(value))
    },confirmButton={
        TextButton({ save(value.trim()); close() },enabled=valid(value.trim())) { Text(tr(R.string.apply)) }
    },dismissButton={ TextButton(close) { Text(tr(R.string.cancel)) } })
}

@Composable fun Editor(vm: Workspace) {
    val doc = vm.draft
    val selected = doc.fields.find { it.id == vm.selection && it.page == vm.page }
    var prompt by remember { mutableStateOf("") }
    val locale = LocalConfiguration.current.locales[0]
    val tools = listOf<Triple<ImageVector,Int,()->Unit>>(
        Triple(Icons.Outlined.Inventory2,R.string.fields) { vm.push(Screen.VAULT) },
        Triple(Icons.Outlined.Draw,R.string.sign) { vm.push(Screen.SIGN) },
        Triple(Icons.Outlined.TextFields,R.string.text_field) { prompt="add" },
        Triple(Icons.Outlined.CheckBox,R.string.check) { vm.add(Field(vm.page,check=true)) },
        Triple(Icons.Outlined.CalendarToday,R.string.date) {
            vm.add(Field(vm.page,LocalDate.now().format(DateTimeFormatter.ofPattern(vm.dateFormat,locale)),w=.3f))
        }
    )
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal=16.dp,vertical=5.dp),
            verticalAlignment=Alignment.CenterVertically) {
            Icon(Icons.Outlined.Lock,null,Modifier.size(16.dp))
            Text(doc.name,Modifier.weight(1f).padding(horizontal=8.dp).horizontalScroll(rememberScrollState()),
                fontSize=14.sp,maxLines=1)
            Text("${vm.page}/${doc.pages}",style=digits,modifier=Modifier.testTag("page-count"))
        }
        Row(Modifier.fillMaxWidth().padding(end=12.dp),verticalAlignment=Alignment.CenterVertically) {
            Tool(Icons.AutoMirrored.Outlined.ArrowBack,tr(R.string.back)) { vm.back() }
            Tool(Icons.AutoMirrored.Outlined.Undo,tr(R.string.undo),vm.canUndo && vm.pendingEdits==0) { vm.undo() }
            Tool(Icons.AutoMirrored.Outlined.Redo,tr(R.string.redo),vm.canRedo && vm.pendingEdits==0) { vm.redo() }
            Spacer(Modifier.weight(1f))
            Button({ vm.push(Screen.VERIFY) },enabled=vm.pendingEdits==0,shape=corner,contentPadding=PaddingValues(10.dp)) {
                Text(tr(if (large) R.string.export_pdf else R.string.verify))
            }
        }
        Box(Modifier.padding(horizontal=14.dp,vertical=8.dp)) {
            DocumentInspectionBar(doc.inspection,vm.page) { vm.jump(it) }
        }
        key(doc.hash,vm.page) { PageCanvas(vm,Modifier.fillMaxWidth().weight(1f)) }
        if (selected != null) {
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal=6.dp),
                verticalAlignment=Alignment.CenterVertically) {
                Button({ vm.stamp(selected,1..doc.pages) },shape=corner) {
                    Icon(Icons.Outlined.ContentCopy,null,Modifier.size(17.dp))
                    Text(tr(R.string.every),Modifier.padding(start=6.dp))
                }
                TextButton({ prompt="range" }) { Text(tr(R.string.range)) }
                if (selected.text.isNotEmpty()) Tool(Icons.Outlined.Edit,tr(R.string.edit)) { prompt="edit" }
                Tool(Icons.Outlined.Delete,tr(R.string.delete)) { vm.delete(selected) }
            }
        } else Spacer(Modifier.height(48.dp))
        Surface(shadowElevation=3.dp) {
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                val width = maxOf(maxWidth / 5, if (large) 148.dp else 74.dp)
                Row(Modifier.horizontalScroll(rememberScrollState())) {
                    tools.forEach { (icon,label,action) ->
                        Column(Modifier.width(width).clickable(onClick=action).padding(vertical=12.dp),
                            horizontalAlignment=Alignment.CenterHorizontally) {
                            Icon(icon,null,tint=if (label==R.string.sign) colors.primary else colors.onSurface)
                            Text(tr(label),fontSize=13.sp,maxLines=1,overflow=TextOverflow.Ellipsis)
                        }
                    }
                }
            }
        }
    }
    val close = { prompt="" }
    when(prompt) {
        "add" -> Prompt(tr(R.string.text_field),close=close) { vm.add(Field(vm.page,it)) }
        "edit" -> selected?.let { f -> Prompt(tr(R.string.edit),f.text,close) { vm.move(f.copy(text=it)) } }
        "range" -> selected?.let { f ->
            Prompt(tr(R.string.range)+" (1, 3-5)",close=close,valid={
                runCatching { pageRange(it,doc.pages).any { p -> p != f.page } }.getOrDefault(false)
            }) { vm.stamp(f,pageRange(it,doc.pages)) }
        }
    }
}

private fun Field.bounds(width: Float,height: Float) = RectF(x*width,y*height,(x+w)*width,(y+h)*height)

@Composable private fun PageCanvas(vm: Workspace, modifier: Modifier) {
    val hash = vm.draft.hash
    val page = vm.page
    var bitmap by remember { mutableStateOf<Bitmap?>(null) }
    var failure by remember { mutableStateOf<Int?>(null) }
    LaunchedEffect(hash,page) {
        // Retain ownership even if cancellation wins the dispatcher handoff.
        var rendered: Bitmap? = null
        try {
            withContext(Dispatchers.IO) {
                vm.sources.original(hash).readerPdf().use { pdf ->
                    pdf.openPage(page-1).use { rendered = it.raster(3f,false) }
                }
            }
            bitmap = rendered
            awaitCancellation()
        } catch (e: CancellationException) {
            throw e
        } catch (_: LockedPdf) {
            failure = R.string.locked_pdf
        } catch (_: Exception) {
            failure = R.string.failed
        } finally {
            bitmap = null
            rendered?.recycle()
        }
    }
    val image = bitmap
    Box(modifier.background(colors.surfaceVariant).grid(colors.outlineVariant),contentAlignment=Alignment.Center) {
        if (image == null) {
            val error = failure
            if (error != null) Text(tr(error)) else CircularProgressIndicator()
            return@Box
        }
        var zoom by remember { mutableFloatStateOf(1f) }
        var pan by remember { mutableStateOf(Offset.Zero) }
        var preview by remember { mutableStateOf<Field?>(null) }
        var submitted by remember { mutableStateOf<Field?>(null) }
        val fields by rememberUpdatedState(vm.draft.fields.filter { it.page==page })
        val brass = Color(0xff9a6b10)
        Canvas(Modifier.fillMaxSize().padding(12.dp).testTag("canvas").pointerInput(image) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed=false)
                val fit = minOf(size.width.toFloat()/image.width,size.height.toFloat()/image.height)
                val w = image.width*fit*zoom
                val h = image.height*fit*zoom
                val at = down.position - Offset((size.width-w)/2,(size.height-h)/2) - pan
                val handle = 14.dp.toPx()
                val visible = fields.map { field -> submitted?.takeIf { it.id == field.id } ?: field }
                val active = visible.find { it.id==vm.selection }
                val resize = active != null && (at-Offset((active.x+active.w)*w,(active.y+active.h)*h)).getDistance()<handle
                val hit = if (resize) active else visible.lastOrNull {
                    it.bounds(w,h).apply { inset(-6.dp.toPx(),-6.dp.toPx()) }.contains(at.x,at.y)
                }
                vm.selection = hit?.id
                var transform = false
                var total = Offset.Zero
                do {
                    val event = awaitPointerEvent()
                    if (event.changes.size > 1) {
                        transform = true
                        preview = null
                    }
                    val delta = event.calculatePan()
                    if (transform || hit == null) {
                        val next = (zoom * event.calculateZoom()).coerceIn(1f,5f)
                        val pos = pan*(next/zoom) + delta
                        val dx = maxOf(0f,(image.width*fit*next-size.width)/2)
                        val dy = maxOf(0f,(image.height*fit*next-size.height)/2)
                        pan = Offset(pos.x.coerceIn(-dx,dx),pos.y.coerceIn(-dy,dy))
                        zoom = next
                    } else if (delta != Offset.Zero) {
                        total += delta
                        preview = if (resize) hit.place(width=(hit.w+total.x/w).coerceAtMost(1f-hit.x),
                            height=(hit.h+total.y/h).coerceAtMost(1f-hit.y))
                            else hit.place(hit.x+total.x/w,hit.y+total.y/h)
                    }
                    event.changes.forEach { it.consume() }
                } while (event.changes.any { it.pressed })
                val moved = preview
                preview = null
                if (moved != null && moved != hit && !transform) {
                    submitted = moved
                    vm.move(moved) { if (submitted === moved) submitted = null }
                }
            }
        }) {
            val scale = minOf(size.width/image.width,size.height/image.height)*zoom
            val w = image.width*scale
            val h = image.height*scale
            val canvas = drawContext.canvas.nativeCanvas
            canvas.save()
            canvas.clipRect(0f,0f,size.width,size.height)
            canvas.translate((size.width-w)/2+pan.x,(size.height-h)/2+pan.y)
            canvas.drawBitmap(image,null,RectF(0f,0f,w,h),android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG))
            fields.forEach { saved ->
                val field = preview?.takeIf { it.id == saved.id }
                    ?: submitted?.takeIf { it.id == saved.id } ?: saved
                val area = field.bounds(w,h)
                drawField(canvas,field,area)
                val selected = field.id==vm.selection
                drawRect(brass.copy(alpha=if (selected) 1f else .46f),Offset(area.left,area.top),
                    androidx.compose.ui.geometry.Size(area.width(),area.height()),style=Stroke(if (selected) 2.dp.toPx() else 1f))
                if (selected) {
                    val point = Offset(area.right,area.bottom)
                    drawCircle(brass,7.dp.toPx(),point)
                    drawCircle(Color.White,4.dp.toPx(),point)
                }
            }
            canvas.restore()
        }
    }
}
