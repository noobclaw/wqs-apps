package com.qunsheng.formdock

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.provider.MediaStore
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource as tr
import androidx.compose.ui.unit.dp
import com.qunsheng.formdock.R
import java.io.File

fun shareCard(context: Context, docs: List<Draft>, hidden: Boolean = true): Bitmap {
    val image = Bitmap.createBitmap(1080,1350,Bitmap.Config.ARGB_8888)
    val c = Canvas(image)
    val p = Paint(Paint.ANTI_ALIAS_FLAG)
    val brass = 0xffe3af3c.toInt()
    c.drawColor(0xff141920.toInt())
    p.color=0xff343b45.toInt()
    for (x in 0..1080 step 30) for (y in 0..1350 step 30) c.drawCircle(x.toFloat(),y.toFloat(),2f,p)
    p.typeface=context.resources.getFont(R.font.bricolage_grotesque_semibold)
    fun line(value: String, y: Int, size: Int, color: Int=0xfff3f4f6.toInt()) {
        p.color=color
        p.textSize=size.toFloat()
        val count=p.breakText(value,true,880f,null)
        c.drawText(value.take(count)+(if(count<value.length) "…" else ""),80f,y.toFloat(),p)
    }
    line("FormDock",165,94)
    line(context.getString(R.string.inspection),254,45,brass)
    val pages=docs.sumOf { it.pages }
    val filled=docs.sumOf { it.inspection.filledPages }
    for (n in 0 until 40) {
        p.color=if(n*pages<filled*40) brass else 0xff424852.toInt()
        c.drawRect(80f+n*23,318f,98f+n*23,381f,p)
    }
    val stats=listOf(docs.count { it.inspection.ready }.toString() to R.string.ready,
        "${100L*filled/pages.coerceAtLeast(1)}%" to R.string.coverage,
        docs.sumOf { d -> d.fields.count { it.reused } }.toString() to R.string.reused)
    stats.forEachIndexed { index,(n,label) ->
        line(n,535+index*218,108,brass)
        line(context.getString(label),597+index*218,42)
    }
    p.typeface=Typeface.DEFAULT
    if (!hidden && docs.isNotEmpty()) {
        line(docs.first().name,1170,40)
        line(docs.first().fields.firstOrNull { it.text.isNotEmpty() }?.text.orEmpty(),1240,36)
    } else line(context.getString(R.string.offline),1240,36)
    return image
}

private fun Context.saveCard(bitmap: Bitmap) {
    val values=ContentValues().apply {
        put(MediaStore.Images.Media.DISPLAY_NAME,"FormDock-${uid()}.png")
        put(MediaStore.Images.Media.MIME_TYPE,"image/png")
        put(MediaStore.Images.Media.RELATIVE_PATH,"Pictures/FormDock")
        put(MediaStore.Images.Media.IS_PENDING,1)
    }
    val uri=requireNotNull(contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
    try {
        requireNotNull(contentResolver.openOutputStream(uri)).use {
            check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it))
        }
        values.clear()
        values.put(MediaStore.Images.Media.IS_PENDING,0)
        check(contentResolver.update(uri,values,null,null)>0)
    } catch(e:Exception) {
        contentResolver.delete(uri,null,null)
        throw e
    }
}

@Composable fun ShareScreen(vm:Workspace,activity:MainActivity) {
    var hidden by remember { mutableStateOf(true) }
    val ctx=LocalContext.current
    val image=remember(hidden,vm.docs,ctx) { shareCard(ctx,vm.docs,hidden) }
    Sheet(vm,tr(R.string.share)) {
        Row(verticalAlignment=Alignment.CenterVertically) {
            Text(tr(R.string.hide),Modifier.weight(1f))
            Switch(hidden,{ hidden=it })
        }
        Image(image.asImageBitmap(),null,Modifier.fillMaxWidth().heightIn(max=410.dp))
        Action(tr(R.string.share),Modifier.fillMaxWidth()) {
            vm.task({
                val file=File(ctx.cacheDir,"share/${uid()}.png")
                file.parentFile?.mkdirs()
                file.outputStream().use { check(image.compress(Bitmap.CompressFormat.PNG,100,it)) }
                file
            }) { activity.send(it,"image/png") }
        }
        Action(tr(R.string.save),Modifier.fillMaxWidth()) {
            vm.task({ ctx.saveCard(image) }) { vm.notice=R.string.saved }
        }
    }
}
