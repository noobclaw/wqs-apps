package com.qunsheng.billstead.ui.editor

import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.unit.*
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.design.*
import com.qunsheng.billstead.model.*

@Composable
fun SignaturePadDialog(cancel: () -> Unit, save: (String) -> Unit) {
    var strokes by remember { mutableStateOf(emptyList<List<Offset>>()) }
    val ink = colors.primary
    AlertDialog(onDismissRequest=cancel,title={ Text(s(R.string.signature)) },
        text={
            Column {
                Canvas(Modifier.fillMaxWidth().aspectRatio(2.3f).background(colors.surface,control)
                    .pointerInput(Unit) {
                        fun point(p: Offset) = Offset((p.x/size.width).coerceIn(0f,1f),(p.y/size.height).coerceIn(0f,1f))
                        detectDragGestures(onDragStart={ strokes=strokes + listOf(listOf(point(it))) }) { change,_ ->
                            change.consume()
                            if (strokes.isNotEmpty()) strokes=strokes.dropLast(1)+listOf(strokes.last()+point(change.position))
                        }
                    }) {
                    strokes.forEach { path -> path.zipWithNext { a,b ->
                        drawLine(ink,Offset(a.x*size.width,a.y*size.height),Offset(b.x*size.width,b.y*size.height),2.dp.toPx())
                    } }
                }
                TextButton({ strokes=emptyList() }) { Text(s(R.string.clear)) }
            }
        },
        confirmButton={ TextButton({
            save(strokes.joinToString("|") { stroke -> stroke.joinToString(";") { it.x.toString()+","+it.y } })
        }) { Text(s(R.string.save)) } },
        dismissButton={ TextButton(cancel) { Text(s(R.string.cancel)) } })
}
