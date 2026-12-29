package com.qunsheng.trackfolio

import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.helpers.DefaultHandler
import javax.xml.parsers.SAXParserFactory
import java.io.*
import java.util.zip.*
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import android.util.AtomicFile

private const val maxFile = 96*1024*1024
fun InputStream.bounded(limit: Int=maxFile): ByteArray {
    val out = ByteArrayOutputStream()
    val block=ByteArray(16384)
    while (true) {
        val n=read(block)
        if (n<0) break
        require(n<=limit-out.size())
        out.write(block,0,n)
    }
    return out.toByteArray()
}
fun unzip(data: ByteArray,kml: Boolean=false): Map<String,ByteArray> {
    val entries=mutableMapOf<String,ByteArray>()
    var left=if (kml) maxFile else 512*1024*1024
    ZipInputStream(data.inputStream()).use { input ->
        while (true) {
            val file=input.nextEntry ?: break
            val bytes=input.bounded(left)
            left-=bytes.size
            if (file.isDirectory || (kml && !file.name.endsWith(".kml",true))) continue
            entries[file.name]=bytes
            if (kml) break
        }
    }
    return entries
}

class RouteReader private constructor(private var name: String): DefaultHandler() {
    companion object {
        fun parse(data: ByteArray,name: String="TrackFolio"): Track {
            val bytes=if (data.size>=2 && data[0]==80.toByte() && data[1]==75.toByte())
                unzip(data,true).values.first() else data
            require(bytes.size<=maxFile)
            val reader=RouteReader(name)
            val factory=SAXParserFactory.newInstance()
            factory.isNamespaceAware=true
            val parser=factory.newSAXParser().xmlReader
            parser.contentHandler=reader
            parser.entityResolver=reader
            parser.errorHandler=reader
            // Reject entity declarations even on parsers lacking the disallow-doctype feature.
            val token="<!DOCTYPE".toByteArray()
            var pos=0
            for (b in bytes) {
                if (b.toInt()==0) continue
                pos=if (b==token[pos]) pos+1 else if (b==token[0]) 1 else 0
                require(pos<token.size)
            }
            parser.parse(InputSource(bytes.inputStream()))
            return Track(reader.name,reader.points,reader.marks).validate()
        }
    }
    override fun resolveEntity(publicId: String?,systemId: String?): InputSource = error("XML")
    private val points=ArrayList<Point>()
    private val marks=mutableListOf<Mark>()
    private var point: Point?=null
    private var parent: Point?=null
    private val shapes=mutableListOf<Point>()
    private var title=""
    private var note=""
    private var boundary=true
    private var pin=false
    private var place=false
    private var coordinates=false
    private val times=mutableListOf<String>()
    private var cursor=0
    private var sparseTimes=false
    private var root=""
    private val buffer=StringBuilder()
    private val text get()=buffer.toString().trim()
    private fun add(p: Point) {
        points.add(if (boundary) p.copy(start=true) else p)
        boundary=false
    }
    override fun startElement(uri: String?,local: String,qName: String?,a: Attributes) {
        if (root.isEmpty()) {
            require(local in listOf("gpx","kml","TrainingCenterDatabase"))
            root=local
        }
        buffer.clear()
        when(local) {
            "trkseg","rte","Track" -> { boundary=true; times.clear(); cursor=0 }
            "trkpt","rtept","rpt","wpt" -> {
                if (local=="rpt") parent=point
                if (local=="wpt") { title=""; note="" }
                point=Point(a.getValue("lat").toDouble(),a.getValue("lon").toDouble())
            }
            "Trackpoint" -> point=Point(Double.NaN,Double.NaN)
            "Placemark" -> { place=true; title=""; note=""; point=null; times.clear(); cursor=0 }
            "Data" -> sparseTimes=a.getValue("name")=="TrackFolioTimes"
            "LineString" -> { boundary=true; cursor=0 }
            "Point" -> pin=true
            "coordinates" -> coordinates=true
        }
    }
    override fun characters(ch: CharArray,start: Int,length: Int) {
        if (coordinates) {
            for (i in start until start+length) {
                if (ch[i].isWhitespace()) flush() else buffer.append(ch[i])
            }
        } else buffer.append(ch,start,length)
    }
    private val spaces=Regex("\\s+")
    private fun flush(gx: Boolean=false) {
        if (buffer.isEmpty()) return
        val a=if (gx) text.split(spaces) else text.split(',')
        val time=if (!pin) times.getOrNull(cursor++)?.ifEmpty { null } else null
        val p=Point(a[1].toDouble(),a[0].toDouble(),a.getOrNull(2)?.toDoubleOrNull(),time)
        if (pin) point=p else add(p)
        buffer.clear()
    }
    override fun endElement(uri: String?,local: String,qName: String?) {
        when(local) {
            "trkpt","rtept","Trackpoint" -> {
                val p=requireNotNull(point)
                if (local!="Trackpoint" || p.valid()) add(p)
                shapes.forEach(::add)
                shapes.clear()
                point=null
            }
            "rpt" -> { shapes.add(requireNotNull(point)); point=parent; parent=null }
            "wpt","Placemark" -> {
                point?.let { marks.add(Mark(it,title.ifBlank { "◆" },note)) }
                point=null; place=false
            }
            "Point" -> pin=false
            "coordinates" -> { flush(); coordinates=false }
            "coord" -> flush(true)
            "LatitudeDegrees" -> point=point?.copy(lat=text.toDoubleOrNull() ?: Double.NaN)
            "LongitudeDegrees" -> point=point?.copy(lon=text.toDoubleOrNull() ?: Double.NaN)
            "ele","AltitudeMeters" -> point=point?.copy(ele=text.toDoubleOrNull())
            "Time","time" -> point=point?.copy(time=text.ifEmpty { null })
            "when" -> times.add(text)
            "value" -> if (sparseTimes) times.addAll(text.split('|'))
            "Data" -> sparseTimes=false
            "name" -> if (point!=null || place) title=text else if (points.isEmpty() && text.isNotEmpty()) name=text
            "description","desc" -> note=text
            "cmt" -> if (note.isEmpty()) note=text
        }
        buffer.clear()
    }
}

private fun String.xml()=replace("&","&amp;").replace("<","&lt;").replace(">","&gt;")
private fun Point.coords(s: String)="$lon$s$lat"+(ele?.let { s+it } ?: "")
private fun Double.decimal(): String {
    val raw=toString()
    return if ('E' in raw) java.math.BigDecimal.valueOf(this).toPlainString() else raw
}
private fun Point.gpx(tag: String,extra: String="")=buildString {
    append("<$tag lat=\"${lat.decimal()}\" lon=\"${lon.decimal()}\">")
    ele?.let { append("<ele>${it.decimal()}</ele>") }
    time?.let { append("<time>${it.xml()}</time>") }
    append("$extra</$tag>\n")
}
fun Track.export(kml: Boolean)=buildString {
    append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
    if (!kml) {
        append("<gpx xmlns=\"http://www.topografix.com/GPX/1/1\" version=\"1.1\" creator=\"TrackFolio\">")
        for (m in marks) append(m.point.gpx("wpt","<name>${m.name.xml()}</name><desc>${m.note.xml()}</desc>"))
        append("<trk><name>${name.xml()}</name><trkseg>")
        points.forEachIndexed { i,p ->
            if (i>0 && p.start) append("</trkseg><trkseg>")
            append(p.gpx("trkpt"))
        }
        append("</trkseg></trk></gpx>")
    } else {
        append("<kml xmlns=\"http://www.opengis.net/kml/2.2\" xmlns:gx=\"http://www.google.com/kml/ext/2.2\"><Document><name>${name.xml()}</name>")
        for (m in marks) {
            append("<Placemark><name>${m.name.xml()}</name><description>${m.note.xml()}</description>")
            append("<Point><coordinates>${m.point.coords(",")}</coordinates></Point></Placemark>")
        }
        var start=0
        for (end in 1..points.size) {
            if (end<points.size && !points[end].start) continue
            val segment=points.subList(start,end)
            append("<Placemark>")
            if (segment.all { it.time!=null }) {
                append("<gx:Track>")
                segment.forEach { append("<when>${it.time?.xml().orEmpty()}</when>") }
                segment.forEach { append("<gx:coord>${it.coords(" ")}</gx:coord>") }
                append("</gx:Track>")
            } else {
                if (segment.any { it.time!=null }) {
                    val stamps=segment.joinToString("|") { it.time.orEmpty() }
                    append("<ExtendedData><Data name=\"TrackFolioTimes\"><value>${stamps.xml()}</value></Data></ExtendedData>")
                }
                append("<LineString><coordinates>")
                segment.forEach { append(it.coords(",")+"\n") }
                append("</coordinates></LineString>")
            }
            append("</Placemark>")
            start=end
        }
        append("</Document></kml>")
    }
}.toByteArray()

class Vault(private val root: File) {
    private val json=Json { encodeDefaults=true; explicitNulls=false }
    private val library=File(root,"library.json")
    // Copy once while the picker grant is valid. Parse only the private snapshot.
    fun copyImport(input: InputStream,limitMiB: Int): ByteArray {
        root.mkdirs()
        val atom=AtomicFile(File(root,"incoming"))
        val out=atom.startWrite()
        try {
            val block=ByteArray(65536)
            var left=limitMiB*1024*1024
            while (true) {
                val n=input.read(block)
                if (n<0) break
                require(n<=left)
                left-=n
                out.write(block,0,n)
            }
            atom.finishWrite(out)
        } catch (e: Exception) {
            atom.failWrite(out)
            throw e
        }
        return try { atom.readFully() } finally { atom.delete() }
    }
    private fun atomicWrite(file: File,data: ByteArray) {
        // AtomicFile reserves <file>.bak for rollback. Keep the quarantine
        // independent by committing a synced sibling with one filesystem rename.
        root.mkdirs()
        val pending=File.createTempFile("write-", ".pending",root)
        try {
            pending.outputStream().use { stream ->
                stream.write(data)
                stream.fd.sync()
            }
            check(pending.renameTo(file))
        } finally {
            pending.delete()
        }
    }
    fun index(items: List<Track>)=atomicWrite(library,json.encodeToString(items.map { it.id }).toByteArray())
    fun load(): List<Track> {
        root.mkdirs()
        val order=if (library.exists()) {
            val bytes=library.readBytes()
            try { json.decodeFromString<List<String>>(bytes.decodeToString()) }
            catch (e: Exception) {
                atomicWrite(File(root,"library.json.bak"),bytes)
                emptyList()
            }
        } else emptyList()
        val items=requireNotNull(root.listFiles()).filter { it.extension=="track" }.map {
            val track=json.decodeFromString<Track>(it.readBytes().decodeToString()).validate()
            require(track.id==it.nameWithoutExtension)
            track
        }.sortedBy { order.indexOf(it.id) }
        index(items)
        return items
    }
    fun save(t: Track,raw: ByteArray?=null) {
        t.validate()
        if (raw!=null) atomicWrite(File(root,t.id+".raw"),raw)
        atomicWrite(File(root,t.id+".track"),json.encodeToString(t).toByteArray())
    }
    fun remove(t: Track) {
        check(File(root,t.id+".track").delete())
        File(root,t.id+".raw").delete()
    }
    fun backup(): ByteArray {
        val out=ByteArrayOutputStream()
        ZipOutputStream(out).use { zip ->
            for (file in requireNotNull(root.listFiles())) {
                if (file.extension !in listOf("raw","track") && file!=library) continue
                zip.putNextEntry(ZipEntry(file.name))
                file.inputStream().use { it.copyTo(zip) }
                zip.closeEntry()
            }
        }
        return out.toByteArray()
    }
    fun restore(data: ByteArray,existing: List<Track>): List<Track> {
        val files=unzip(data)
        val ids=json.decodeFromString<List<String>>(files.getValue("library.json").decodeToString())
        require(ids.distinct().size==ids.size)
        val additions=ids.map { id ->
            val t=json.decodeFromString<Track>(files.getValue("$id.track").decodeToString()).validate()
            require(t.id==id)
            t
        }.filterNot { it in existing }.map { candidate ->
            val collision=existing.any { it.id==candidate.id }
            val track=if (collision) candidate.copy(id=java.util.UUID.randomUUID().toString()) else candidate
            track to files[candidate.id+".raw"]
        }
        additions.forEach { (track,raw) -> save(track,raw) }
        return (additions.map { it.first }+existing).also(::index)
    }
}
