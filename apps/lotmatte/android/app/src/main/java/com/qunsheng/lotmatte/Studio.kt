package com.qunsheng.lotmatte

import android.content.Context
import android.content.ContentValues
import android.graphics.*
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.AtomicFile
import java.io.File
import java.util.UUID
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlinx.serialization.*
import kotlinx.serialization.json.Json
import kotlin.math.*

@Serializable enum class Stage { WAITING, READY, FAILED }
@Serializable data class Item(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val sample: Boolean = false,
    val stage: Stage = Stage.WAITING,
    val width: Int = 0, val height: Int = 0,
    val coverage: Float = 0f,
    val recipe: Recipe = Recipe()
)
@Serializable data class Session(
    val items: List<Item> = emptyList(),
    val format: Format = Format(),
    val counted: Set<String> = emptySet(),
    val hidden: Boolean = true,
    val first: Long = System.currentTimeMillis(),
    val last: Long = 0L,
    val batchDone: Boolean = false,
    val language: String = "en"
) {
    fun billable(ids: Collection<String>) = ids.toSet() - items.filter { it.sample }.map { it.id }.toSet()
    fun permits(ids: List<String>, pro: Boolean) = pro || billable(counted+ids).size <= 5
    fun review(now: Long, blocked: Boolean) = batchDone && !blocked && now-first >= 300000 && (last==0L || now-last >= 30L*86400000)
}

enum class Delivery { ONE, PHOTOS, ZIP }
data class DeliveryResult(val session: Session, val zip: File?, val failed: Boolean)

internal data class ExportPlan(val size: Pair<Int,Int>, val decodeLimit: Int) {
    companion object {
        fun make(w: Int, h: Int, format: Format, heap: Long = Runtime.getRuntime().maxMemory()): ExportPlan {
            // Leave headroom for the app, mask and codec. During decode we hold
            // bitmap + RGB, during framing RGB + canvas. Adapt small heaps too.
            val budget = min(128L*1024*1024,heap*3/4)
            val edge = min(Format.EXPORT_LIMIT,sqrt(budget/6.0).toInt())
            val (sw,sh) = Format.fit(w,h,edge)
            val size = format.size(sw,sh)
            // Reserve the alpha plane until the canvas is allocated, even if
            // the runtime has not yet collected the last mask.
            val pixels = min(budget/8,(budget-4L*size.first*size.second)/5)
            val decode = min(edge,sqrt(pixels.toDouble()).toInt())
            return ExportPlan(size,decode)
        }
    }
}
class Studio(val root: File) {
    init { root.mkdirs() }
    fun file(name: String) = File(root,name)
    private val journal = AtomicFile(file("queue.json"))
    private val json = Json { encodeDefaults = true; ignoreUnknownKeys = true }
    fun load(): Session? = try {
        val state = json.decodeFromString<Session>(journal.readFully().decodeToString())
        require(state.format.ratio in 0..2 && state.format.kind in 0..2 && state.format.fill in 1..100)
        require(state.items.distinctBy { it.id }.size == state.items.size)
        require(state.items.all { it.id.matches(Regex("[a-zA-Z0-9_-]+")) && it.recipe.feather in 0..4 })
        state.copy(counted=state.billable(state.counted))
    } catch (_: java.io.IOException) { null }
      catch (_: IllegalArgumentException) { null }

    @Synchronized fun persist(state: Session) {
        val bytes = json.encodeToString(state).encodeToByteArray()
        val out = journal.startWrite()
        try {
            out.write(bytes)
            journal.finishWrite(out)
        } catch (e: Exception) {
            journal.failWrite(out)
            throw e
        }
    }
    fun samples(context: Context) = (0..2).map {
        val item = Item(name = "sample$it.png", sample = true)
        context.assets.open(item.name).use { src -> file(item.id).outputStream().use { out -> src.copyTo(out) } }
        item
    }
    fun add(context: Context, uri: Uri): Item {
        val resolver = context.contentResolver
        val name = resolver.query(uri,arrayOf("_display_name"),null,null,null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }
        val item = Item(name = name ?: "Photo")
        requireNotNull(resolver.openInputStream(uri)).use { src ->
            file(item.id).outputStream().use { out -> src.copyTo(out) }
        }
        return item
    }
    fun process(item: Item, f: Format): Item {
        return try {
            val path = file(item.id)
            val (w,h) = Matte.dimensions(path)
            val (ow,oh) = ExportPlan.make(w,h,f).size
            val result = Matte.render(Matte.read(path,720),item.recipe,f.copy(kind=0))
            val preview = file(item.id+".png")
            Matte.save(result.bitmap,preview)
            Matte.save(Matte.read(preview,160),file(item.id+"-thumb.png"))
            item.copy(stage=Stage.READY,width=ow,height=oh,coverage=result.coverage)
        } catch (_: OutOfMemoryError) { item.copy(stage=Stage.FAILED) }
          catch (_: Exception) { item.copy(stage=Stage.FAILED) }
    }
    fun run(start: Session, progress: (Session) -> Unit): Session {
        var state = start
        for ((i,item) in start.items.withIndex()) {
            if (item.stage != Stage.WAITING) continue
            val next = process(item,state.format)
            state = state.copy(items = state.items.toMutableList().apply { set(i,next) })
            persist(state)
            progress(state)
        }
        return state
    }

    fun export(item: Item, f: Format, dest: File) {
        val src = file(item.id)
        val (w,h) = Matte.dimensions(src)
        val plan = ExportPlan.make(w,h,f)
        val bits = Matte.render(Matte.read(src,plan.decodeLimit),item.recipe,f,plan.size)
        Matte.save(bits.bitmap,dest,f.kind==2)
    }
    fun deliver(start: Session, selected: String, mode: Delivery, folder: File,
                save: (File) -> Unit, progress: (Session,Int) -> Unit): DeliveryResult {
        folder.mkdirs()
        val zip = if (mode == Delivery.ZIP) File(folder,"LotMatte.zip") else null
        var state = start
        val done = mutableSetOf<String>()
        var failed = false
        fun fail(item: Item) {
            failed = true
            state = state.copy(items=state.items.map { if (it.id == item.id) it.copy(stage=Stage.FAILED) else it })
        }
        var archive: ZipOutputStream? = null
        try {
            for ((i,item) in start.items.filter { it.stage == Stage.READY && (mode != Delivery.ONE || it.id == selected) }.withIndex()) {
                val path = File(folder,start.format.name(i+1))
                try {
                    export(item,start.format,path)
                    if (zip == null) {
                        save(path)
                        if (!item.sample) state = state.copy(counted = state.counted+item.id)
                    } else {
                        path.inputStream().use { input ->
                            // Android can reject closing an archive with no entries.
                            val stream = archive ?: ZipOutputStream(zip.outputStream().buffered()).also { archive = it }
                            stream.putNextEntry(ZipEntry(path.name))
                            input.copyTo(stream)
                            stream.closeEntry()
                        }
                    }
                    done.add(item.id)
                } catch (_: OutOfMemoryError) {
                    fail(item)
                } catch (_: Exception) {
                    fail(item)
                } finally { path.delete() }
                persist(state)
                progress(state,i+1)
            }
        } finally {
            try {
                archive?.close()
            } catch (e: java.util.zip.ZipException) {
                if (done.isNotEmpty()) throw e
            } finally {
                if (done.isEmpty()) zip?.delete()
            }
        }
        if (done.isEmpty()) return DeliveryResult(state,null,true)
        state = state.copy(counted=state.billable(state.counted+done),batchDone=state.batchDone || done.size>1)
        persist(state)
        return DeliveryResult(state,zip,failed)
    }
}

fun savePhoto(context: Context, file: File) {
    val resolver = context.contentResolver
    val fields = ContentValues().apply {
        put(MediaStore.Images.Media.DISPLAY_NAME,file.name)
        put(MediaStore.Images.Media.MIME_TYPE,if(file.extension=="png") "image/png" else "image/jpeg")
        if (Build.VERSION.SDK_INT >= 29) {
            put(MediaStore.Images.Media.RELATIVE_PATH,"Pictures/LotMatte")
            put(MediaStore.Images.Media.IS_PENDING,1)
        }
    }
    val uri = requireNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,fields))
    try {
        requireNotNull(resolver.openOutputStream(uri)).use { output -> file.inputStream().use { it.copyTo(output) } }
        if (Build.VERSION.SDK_INT >= 29) {
            fields.clear()
            fields.put(MediaStore.Images.Media.IS_PENDING,0)
            resolver.update(uri,fields,null,null)
        }
    } catch (e: Exception) { resolver.delete(uri,null,null); throw e }
}

object Proof {
    fun make(file: File, item: Item, hidden: Boolean, before: String, after: String): Bitmap {
        val raw = Matte.read(file,1350)
        val cut = Matte.render(requireNotNull(raw.copy(Bitmap.Config.ARGB_8888,false)),item.recipe,null).bitmap
        val out = Bitmap.createBitmap(1080,1350,Bitmap.Config.ARGB_8888)
        val c = Canvas(out)
        c.drawColor(Color.WHITE)
        val p = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val scale = max(1080f/raw.width,1140f/raw.height)
        val dx = (1080-raw.width*scale)/2
        val dy = (1140-raw.height*scale)/2
        val rect = RectF(dx,dy,1080-dx,1140-dy)
        try {
            c.save()
            c.clipRect(0,0,537,1140)
            c.drawBitmap(raw,null,rect,p)
            c.restore()
            c.save()
            c.clipRect(543,0,1080,1140)
            p.color = 0xffe7eae6.toInt()
            for (y in 0..37) for (x in 18..35) if ((x+y)%2 == 0) {
                c.drawRect(x*30f,y*30f,x*30f+30,y*30f+30,p)
            }
            c.drawBitmap(cut,null,rect,p)
            c.restore()
        } finally { raw.recycle(); cut.recycle() }
        p.textAlign = Paint.Align.CENTER
        p.typeface = Typeface.DEFAULT_BOLD
        p.textSize = 40f
        for ((i,text) in listOf(before,after).withIndex()) {
            val x = 200f+i*680
            val half = p.measureText(text)/2+28
            p.color = 0xe6222523.toInt()
            c.drawRoundRect(x-half,45f,x+half,123f,40f,40f,p)
            p.color = Color.WHITE
            c.drawText(text,x,98f,p)
        }
        p.color = 0xff141816.toInt()
        p.textSize = 50f
        c.drawText("Made with LotMatte",540f,if(hidden) 1260f else 1220f,p)
        if (!hidden) {
            p.textSize = 30f
            c.drawText(item.name.take(28),540f,1300f,p)
        }
        return out
    }
}
