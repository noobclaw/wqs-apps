package com.qunsheng.trackcrate

import kotlinx.serialization.*
import kotlinx.serialization.json.Json
import java.io.File
import java.util.UUID
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

@Serializable
data class Item(val name:String,val source:String,val size:Long,val tracks:List<Track>,
    val id:String=UUID.randomUUID().toString(),val index:Int=0,val selected:Boolean=true,
    val failed:Boolean=false,val report:Report?=null,val sample:Boolean=false) {
    val track get()=tracks.getOrNull(index)
    fun cleanOutputs(root:File) {
        for (kind in listOf("mp3","wav","m4a")) if (kind!=report?.kind) result(root,kind).delete()
    }
    fun result(root:File,kind:String)=File(root,"$id.$kind")
    companion object {
        fun read(file:File,name:String):Item {
            val tracks=runCatching {Engine.inspect(file)}.getOrDefault(emptyList())
            return Item(name,file.name,file.length(),tracks,failed=tracks.isEmpty())
        }
    }
}
@Serializable
data class Batch(val items:List<Item> = emptyList(),val format:Format=Format(),val prefix:String="track",val used:Int=0) {
    val left get()=maxOf(0,3-used)
    val selection get()=items.filter {it.selected}
    fun save(root:File) {
        val tmp=File(root,"queue.tmp")
        tmp.writeText(Json.encodeToString(this))
        check(tmp.renameTo(File(root,"queue.json")))
    }
    fun replace(i:Int,item:Item)=copy(items=items.toMutableList().apply { set(i,item) })
    fun filename(i:Int,kind:String):String {
        val safe=prefix.filter {it.isLetterOrDigit() || it in "-_"}.take(48).ifEmpty {"track"}
        return "$safe-${(i+1).toString().padStart(3,'0')}.$kind"
    }
    fun runSerial(root:File,pro:Boolean,retry:Boolean=false,update:(Batch,Int)->Unit={_,_->}):Pair<Batch,Boolean> {
        var state=this
        var all=true
        for ((i,item) in items.withIndex()) {
            if (!item.selected || (retry && !item.failed)) continue
            if (!pro && !item.sample && state.left==0) {all=false;continue}
            update(state,i)
            val row=try {
                val source=File(root,item.source)
                val tracks=Engine.inspect(source)
                val result=Engine.extract(source,item.result(root,format.kind),item.index,format)
                item.copy(report=result,failed=false,tracks=tracks,size=source.length())
            } catch (_:Exception) { item.copy(failed=true,report=null) }
            state=state.replace(i,row).copy(used=state.used+if (!pro && !row.sample && !row.failed) 1 else 0)
            state.save(root)
            row.cleanOutputs(root)
        }
        return state to all
    }
    fun export(root:File,archive:Boolean):List<File> {
        File(root,"exports").deleteRecursively()
        val dir=File(root,"exports/${UUID.randomUUID()}")
        check(dir.mkdirs())
        val files=items.mapIndexedNotNull { i,item ->
            item.report?.takeIf {item.selected}?.let { item.result(root,it.kind) to filename(i,it.kind) }
        }
        require(files.isNotEmpty())
        if (!archive) return files.map {(src,name)->src.copyTo(File(dir,name))}
        val zip=File(dir,"TrackCrate.zip")
        ZipOutputStream(zip.outputStream().buffered()).use { out ->
            for ((src,name) in files) {
                out.putNextEntry(ZipEntry(name))
                src.inputStream().use { it.copyTo(out) }
                out.closeEntry()
            }
        }
        return listOf(zip)
    }
    companion object {
        fun load(root:File):Batch {
            val batch=Json.decodeFromString<Batch>(File(root,"queue.json").readText())
            // Only bundled samples use these literal storage names. Imports are UUIDs.
            return batch.copy(items=batch.items.map {
                if (it.source in listOf("sample0.mp4","sample1.mp4","sample2.mp4")) it.copy(sample=true) else it
            })
        }
        fun shouldReview(elapsed:Long,since:Long,error:Boolean,busy:Boolean,paywall:Boolean)=
            elapsed>=300 && since>=2592000 && !error && !busy && !paywall
    }
}
