package com.qunsheng.turnindex

import java.io.File
import java.io.ByteArrayOutputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.Locale
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlinx.serialization.*
import kotlinx.serialization.json.Json
import kotlin.math.*
import java.nio.file.AtomicMoveNotSupportedException

fun clockText(ms:Long) = String.format(Locale.ROOT,"%02d:%02d",ms/60000,ms/1000%60)
@Serializable data class Speaker(val id:Int,val name:String,val color:Int)
@Serializable data class Turn(val startMs:Long,val endMs:Long,val speaker:Int,val text:String="",val pinned:Boolean=false) {
    val badge get() = "[${clockText(startMs)}]"
}
@Serializable data class Rule(val wrong:String,val right:String)
// Normalized autocorrelation at ~4 kHz and relative high-band energy.
// Keep running means, not PCM, in the checkpoint for unfinished turns.
@Serializable data class Voice(val pitch:Double=0.0,val brightness:Double=0.0,val count:Int=0) {
    fun include(v:Voice):Voice {
        if(v.count==0) return this
        return Voice(pitch+(v.pitch-pitch)/(count+1),brightness+(v.brightness-brightness)/(count+1),count+1)
    }
    fun distance(v:Voice)=hypot(pitch-v.pitch,0.4*(brightness-v.brightness))
    companion object {
        fun measure(pcm:ShortArray,pos:Int,n:Int,rate:Int):Voice {
            val step=maxOf(1,rate/4000)
            val hz=rate.toDouble()/step
            val x=DoubleArray((n+step-1)/step) { pcm[pos+it*step]/32768.0 }
            if(x.size<16) return Voice()
            var energy=0.0
            var high=0.0
            for(j in 1 until x.size) {
                energy+=x[j]*x[j]
                val d=x[j]-x[j-1]
                high+=d*d
            }
            var previous=0.0
            var peak=0.0
            for(lag in maxOf(2,(hz/450).toInt())..minOf(x.size*2/3,(hz/75).toInt())) {
                var a=0.0
                var b=0.0
                var cross=0.0
                for(j in lag until x.size) {
                    a+=x[j]*x[j]
                    b+=x[j-lag]*x[j-lag]
                    cross+=x[j]*x[j-lag]
                }
                val correlation=cross/maxOf(1e-15,sqrt(a*b))
                if(peak>0.75 && peak>previous && peak>=correlation)
                    return Voice(log2(hz/(lag-1)),sqrt(high/maxOf(energy,1e-15)),1)
                previous=peak
                peak=correlation
            }
            return Voice()
        }
    }
}
@Serializable data class Analysis(
    var noise:Double=0.0003,var peak:Double=0.0,var onset:Voice=Voice(),var voice:Voice=Voice(),
    val centers:MutableMap<Int,Voice> = mutableMapOf()
) {
    fun classify(fallback:Int):Int {
        if(voice.count==0) return fallback
        val nearest=centers.keys.sorted().minByOrNull { centers.getValue(it).distance(voice) }
        val id=if(nearest!=null && (centers.size>=4 || centers.getValue(nearest).distance(voice)<0.32))
            nearest else (0..3).first { it !in centers }
        centers[id]=(centers[id] ?: Voice()).include(voice)
        return id
    }
}
@Serializable data class Project(
    val id:String, val title:String, val audio:String, val sample:Boolean, val rate:Int, val frames:Long,
    val speakers:List<Speaker>, val turns:List<Turn> = emptyList(), val wave:List<Int> = List(112){0},
    val cursor:Long=0, val active:Long = -1, val voicedEnd:Long=0, val edited:Boolean=false,
    val pendingWords:List<String> = emptyList(),
    val analysis:Analysis=Analysis(),val speakerLabel:String="Speaker",val speechUnavailable:Boolean=false
) {
    val duration get() = (frames*1000+rate-1)/rate
    val complete get() = cursor>=frames
    fun person(t:Turn) = speakers.first { it.id == t.speaker }
    fun percentages():List<Int> {
        val times = speakers.map { s -> turns.sumOf { if(it.speaker==s.id) it.endMs-it.startMs else 0L } }
        val total = times.sum().coerceAtLeast(1)
        var elapsed = 0L
        var assigned = 0
        return times.map {
            elapsed += it
            val through = ((elapsed*100+total/2)/total).toInt()
            (through-assigned).also { assigned=through }
        }
    }
    fun merge(from:Int,to:Int):Project {
        require(from!=to && speakers.any { it.id==to })
        val centers=analysis.centers.toMutableMap()
        centers.remove(from)?.let { centers[to]=(centers[to] ?: Voice()).include(it) }
        return copy(analysis=analysis.copy(centers=centers),speakers=speakers.filterNot { it.id==from },
            turns=turns.map { if(it.speaker==from) it.copy(speaker=to) else it },edited=true)
    }
    fun change(s:Speaker) = copy(speakers=speakers.map { if(it.id==s.id) s else it },edited=true)
    fun change(t:Turn) = copy(turns=turns.map { if(it.startMs==t.startMs) t else it },edited=true)
    fun consume(pcm:ShortArray):Project {
        require(rate>=1000 && cursor+pcm.size<=frames)
        var frame = cursor
        var start = active
        var end = voicedEnd
        val peaks = wave.toMutableList()
        val items = turns.toMutableList()
        val roster=speakers.toMutableList()
        val state=analysis.copy(centers=analysis.centers.toMutableMap())
        fun finish() {
            if(start<0) return
            if(end-start>=100) {
                val id=state.classify(roster.firstOrNull()?.id ?: 0)
                if(roster.none { it.id==id }) roster.add(Speaker(id,"$speakerLabel ${id+1}",id))
                items.add(Turn(start,end,id))
            }
            start=-1
            state.voice=Voice()
            state.onset=Voice()
            state.peak=0.0
        }
        val window = rate/50
        for (pos in pcm.indices step window) {
            val n = minOf(window,pcm.size-pos)
            var sum = 0.0
            for (j in pos until pos+n) {
                val v=pcm[j]/32768.0
                sum+=v*v
            }
            val rms=sqrt(sum/n)
            val bin=(frame*peaks.size/frames).toInt()
            peaks[bin]=maxOf(peaks[bin],(rms*600).toInt().coerceAtMost(100))
            val time=frame*1000/rate
            frame+=n
            val now=frame*1000/rate
            val feature=if(rms>0.0005) Voice.measure(pcm,pos,n,rate) else Voice()
            val gate=maxOf(0.0005,state.noise*(if(feature.count>0) 1.6 else 2.8))
            if(rms<=gate || (start<0 && feature.count==0)) {
                state.noise+=(rms-state.noise)*(if(rms>gate) 0.25 else 0.08)
            } else if(rms>minOf(0.012,state.peak*0.15) || time-end>=180) {
                if(start>=0 && time-end>=180 && state.onset.count>0 && feature.count>0 &&
                    abs(feature.pitch-state.onset.pitch)>0.14) finish()
                if(start<0) start=time
                if(state.onset.count==0) state.onset=feature
                state.voice=state.voice.include(feature)
                state.peak=maxOf(state.peak,rms)
                end=now
            }
            if(start>=0 && (now-end>=450 || frame==frames || now-start>=15000)) finish()
        }
        val people=if(frame==frames) {
            val used=items.map { it.speaker }.toSet()
            if(used.isEmpty()) roster.take(1) else roster.filter { it.id in used }
        } else roster
        return copy(cursor=frame,active=start,voicedEnd=end,wave=peaks,turns=items,speakers=people,analysis=state)
    }
    fun alias(i:Int)="Speaker "+('A'+i)
    fun quote(anonymous:Boolean):String {
        val quote=turns.firstOrNull { it.pinned && it.text.isNotBlank() } ?: turns.firstOrNull { it.text.isNotBlank() }
        var text=quote?.text ?: turns.firstOrNull()?.badge ?: clockText(duration)
        if(anonymous) {
            val names=mutableMapOf<String,String>()
            speakers.forEachIndexed { i,s ->
                for(name in listOf(s.name)+s.name.split(" ")) if(name.any { it.isLetter() }) names[name.lowercase()]=alias(i)
            }
            if(title.isNotEmpty()) names[title.lowercase()]="…"
            val alternatives=names.keys.sortedByDescending { it.length }.joinToString("|") { Regex.escape(it) }
            if(names.isNotEmpty()) text=Regex("""(?i)(?<![\p{L}\p{N}_])($alternatives)(?![\p{L}\p{N}_])""")
                .replace(text) { names[it.value.lowercase()] ?: "…" }
        }
        return text
    }
    fun header(t:Turn)=t.badge+" "+person(t).name
    fun transcript(md:Boolean=false) = (if(md) "# " else "")+title+"\n\n"+
        turns.joinToString("\n\n") { (if(md) "**"+header(it)+"**" else header(it))+"\n"+it.text }+"\n"
}

@Serializable data class Library(
    val projects:List<Project>,
    val rules:List<Rule> = listOf(Rule("field note","Fieldnote"),Rule("at less","Atlas"),Rule("kubernets","Kubernetes")),
    val undo:Map<String,List<String>> = emptyMap(),
    val anonymize:Boolean=true, val language:String="en",
    val first:Long=System.currentTimeMillis(), val last:Long=0,val deletedUsage:Long=0
) {
    fun delete(id:String):Library {
        val item=projects.find { it.id==id && !it.sample } ?: return this
        return copy(projects=projects-item,deletedUsage=deletedUsage+item.duration,undo=undo-id)
    }
    val used get()=deletedUsage+projects.filterNot { it.sample }.sumOf { it.duration }
    fun permits(ms:Long,pro:Boolean)=pro || used+ms<=1_200_000
    fun review(now:Long,completed:Boolean,blocked:Boolean)=completed && !blocked && now-first>=300000 && (last==0L || now-last>=30L*86400000)
    fun replace(p:Project)=copy(projects=projects.map { if(it.id==p.id) p else it })
    fun applyRules(id:String?):Library {
        val prior=mutableMapOf<String,List<String>>()
        val updated=projects.map { p ->
            if(id!=null && id!=p.id) return@map p
            val turns=p.turns.map { t -> t.copy(text=rules.fold(t.text) { text,r ->
                if(r.wrong.isBlank()) text else text.replace(r.wrong,r.right)
            }) }
            if(turns==p.turns) p else {
                prior[p.id]=p.turns.map { it.text }
                p.copy(turns=turns,edited=true)
            }
        }
        return copy(projects=updated,undo=prior.ifEmpty { undo })
    }
    fun restore()=copy(undo=emptyMap(),projects=projects.map { p ->
        val texts=undo[p.id] ?: return@map p
        p.copy(turns=p.turns.mapIndexed { i,t -> t.copy(text=texts.getOrElse(i){t.text}) })
    })
}
val codec=Json { encodeDefaults=true }
class Journal(private val file:File) {
    fun read():Library = codec.decodeFromString<Library>(file.readText()).also { lib ->
        require(lib.language in tags && lib.projects.isNotEmpty() && lib.projects.all { p ->
            p.rate in 1000..384000 && p.frames>0 && p.cursor in 0..p.frames && p.wave.isNotEmpty() &&
                p.speakers.isNotEmpty() && p.speakers.all { it.color in 0..3 } && p.audio==File(p.audio).name && p.audio !in listOf("",".","..") &&
                p.turns.all { t -> t.startMs>=0 && t.endMs>t.startMs && t.endMs<=p.duration && p.speakers.any { it.id==t.speaker } }
        })
    }
    fun loadOrRecover(fresh:Library):Library {
        if(file.exists()) try { return read() } catch(_:IllegalArgumentException) {
            val backup=File(file.parentFile,file.name+".bak")
            Files.move(file.toPath(),backup.toPath(),StandardCopyOption.REPLACE_EXISTING)
        }
        save(fresh)
        return fresh
    }
    fun save(value:Library) {
        val tmp=File(file.parentFile,file.name+".new")
        tmp.outputStream().use { it.write(codec.encodeToString(value).toByteArray()); it.fd.sync() }
        try {
            Files.move(tmp.toPath(),file.toPath(),StandardCopyOption.REPLACE_EXISTING,StandardCopyOption.ATOMIC_MOVE)
        } catch(_:AtomicMoveNotSupportedException) {
            Files.move(tmp.toPath(),file.toPath(),StandardCopyOption.REPLACE_EXISTING)
        }
    }
}
object Export {
    private fun archive(files:Map<String,String>):ByteArray {
        val bytes=ByteArrayOutputStream()
        ZipOutputStream(bytes).use { z ->
            files.forEach { (name,text) ->
                z.putNextEntry(ZipEntry(name))
                z.write(text.toByteArray())
                z.closeEntry()
            }
        }
        return bytes.toByteArray()
    }
    fun docx(p:Project):ByteArray {
        val types="""<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>"""
        val rels="""<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>"""
        fun paragraph(value:String,bold:Boolean):String {
            val text=value.filter { it.code>=32 || it in "\t\r\n" }.replace("&","&amp;").replace("<","&lt;").replace(">","&gt;").replace("\n","</w:t><w:br/><w:t>")
            return "<w:p><w:r>"+(if(bold) "<w:rPr><w:b/></w:rPr>" else "")+"<w:t xml:space=\"preserve\">"+text+"</w:t></w:r></w:p>"
        }
        val xml=buildString {
            append("""<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>""")
            append(paragraph(p.title,true))
            for(t in p.turns) { append(paragraph(p.header(t),true)); append(paragraph(t.text,false)) }
            append("</w:body></w:document>")
        }
        return archive(mapOf("[Content_Types].xml" to types,"_rels/.rels" to rels,"word/document.xml" to xml))
    }
    fun backup(projects:List<Project>,rules:List<Rule>)=archive(buildMap {
        put("metadata.json",codec.encodeToString(rules))
        for(p in projects) { put(p.id+".json",codec.encodeToString(p)); put(p.id+".txt",p.transcript()) }
    })
}
