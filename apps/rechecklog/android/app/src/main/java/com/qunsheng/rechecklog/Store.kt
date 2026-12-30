package com.qunsheng.rechecklog

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.util.LruCache
import androidx.exifinterface.media.ExifInterface
import java.io.*
import java.nio.file.Files
import java.nio.file.StandardCopyOption.*
import java.util.zip.*
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

fun atomic(target: File, write: (OutputStream) -> Unit) {
    target.parentFile!!.mkdirs()
    val tmp = File.createTempFile(target.name, ".tmp", target.parentFile)
    try {
        FileOutputStream(tmp).use {
            write(it)
            it.flush()
            it.fd.sync()
        }
        Files.move(tmp.toPath(), target.toPath(), ATOMIC_MOVE, REPLACE_EXISTING)
    } finally {
        tmp.delete()
    }
}

private val journalJson = Json {
    encodeDefaults = true
    ignoreUnknownKeys = true
}

private fun bounds(file: File) = BitmapFactory.Options().apply {
    inJustDecodeBounds = true
    BitmapFactory.decodeFile(file.path, this)
    require(outWidth > 0 && outHeight > 0 && maxOf(outWidth, outHeight) <= 65535)
}

fun decode(file: File, limit: Int = 400): Bitmap {
    val options = bounds(file)
    options.inJustDecodeBounds = false
    options.inSampleSize = 1
    while (maxOf(options.outWidth, options.outHeight) > limit * options.inSampleSize) {
        options.inSampleSize *= 2
    }
    var bitmap = requireNotNull(BitmapFactory.decodeFile(file.path, options))
    val transform = Matrix()
    runCatching {
        val exif = ExifInterface(file)
        if (exif.isFlipped) transform.setScale(-1f, 1f)
        transform.postRotate(exif.rotationDegrees.toFloat())
    }
    if (!transform.isIdentity) {
        bitmap = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, transform, true)
    }
    return bitmap
}

class Store(val root: File) {
    private val journal = File(root, "journal.json")
    private val media = File(root, "media")
    private val thumbs = object : LruCache<String, Bitmap>(12 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
    }
    val cacheBytes get() = thumbs.size()
    fun file(job: Job, photo: Photo) = File(media, "${job.id}/${photo.id}.jpg")
    fun capture(photo: Photo) = File(root, "capture/${photo.id}.jpg").apply { parentFile!!.mkdirs() }
    fun thumb(job: Job, photo: Photo): Bitmap {
        val f = file(job, photo)
        return thumbs.get(f.path) ?: decode(f).also { thumbs.put(f.path, it) }
    }
    fun persist(state: Ledger) = atomic(journal) { it.write(journalJson.encodeToString(state).toByteArray()) }
    fun read() = journalJson.decodeFromString<Ledger>(journal.readText())
    fun open(context: Context): Ledger {
        val state = if (journal.exists()) read() else sample(context).also(::persist)
        // Sweep only unreferenced files after the committed journal has been read.
        root.listFiles()?.filter { it.name.startsWith("journal.json") && it.extension == "tmp" }?.forEach { it.delete() }
        File(root, "reports").listFiles()?.filter { it.extension == "tmp" }?.forEach { it.delete() }
        val keep = state.jobs.flatMap { j -> j.photos.map { file(j, it) } }.toMutableSet()
        state.draft?.photos?.forEach { keep += file(state.job, it) }
        media.walkBottomUp().filter { it.isFile && it !in keep }.forEach { it.delete() }
        val pending = state.draft?.pending?.let(::capture)
        File(root, "capture").listFiles()?.filter { it != pending }?.forEach { it.delete() }
        return state
    }
    fun importPhoto(job: Job, photo: Photo, input: InputStream) {
        val target = file(job, photo)
        atomic(target) { input.copyTo(it) }
        try {
            decode(target).recycle()
        } catch (e: Exception) {
            target.delete()
            throw e
        }
    }

    fun backup(job: Job, out: OutputStream) {
        ZipOutputStream(BufferedOutputStream(out)).use { zip ->
            zip.putNextEntry(ZipEntry("job.json"))
            zip.write(journalJson.encodeToString(job).toByteArray())
            for (photo in job.photos) {
                zip.putNextEntry(ZipEntry("media/${photo.id}.jpg"))
                file(job, photo).inputStream().use { it.copyTo(zip) }
            }
        }
    }

    // Import into a fresh namespace. Never use an archive entry as a destination path.
    fun restore(input: InputStream): Job {
        val id = uid()
        val dir = File(media, id)
        try {
            return ZipInputStream(BufferedInputStream(input)).use { zip ->
                require(zip.nextEntry?.name == "job.json")
                val out = ByteArrayOutputStream()
                val buf = ByteArray(32768)
                fun copyBounded(dest: OutputStream, max: Long) {
                    var count = 0L
                    while (true) {
                        val n = zip.read(buf)
                        if (n < 0) break
                        count += n
                        require(count <= max)
                        dest.write(buf, 0, n)
                    }
                }
                copyBounded(out, 16L * 1024 * 1024)
                val job = journalJson.decodeFromString<Job>(out.toString("UTF-8")).copy(id = id, sample = false)
                require(job.round in 1..100000 && job.name.isNotBlank() && job.name.length <= 160)
                require(job.client.length <= 160 && job.address.length <= 160)
                require((job.rooms + job.trades).all { it.length in 1..160 })
                require(job.issues.distinctBy { it.number }.size == job.issues.size)
                job.issues.forEach { item ->
                    require(item.visits.isNotEmpty() && item.number in 1..10000000)
                    require(listOf(item.title, item.trade, item.room).all { it.length in 1..160 })
                    var last = 1
                    for (v in item.visits) {
                        java.time.Instant.parse(v.time)
                        require(v.number in last..job.round && v.photos.size <= 8 && v.note.length <= 12000)
                        last = v.number
                    }
                }
                val photos = job.photos.associateBy { "media/${it.id}.jpg" }.toMutableMap()
                require(photos.size == job.photos.size)
                while (true) {
                    val entry = zip.nextEntry ?: break
                    val photo = requireNotNull(photos.remove(entry.name))
                    require(photo.id.matches(Regex("[a-zA-Z0-9_-]{1,80}")))
                    java.time.Instant.parse(photo.time)
                    require(photo.marks.all { it.x in 0f..1f && it.y in 0f..1f })
                    val f = file(job, photo)
                    atomic(f) { copyBounded(it, 256L * 1024 * 1024) }
                    decode(f).recycle()
                }
                require(photos.isEmpty())
                job
            }
        } catch (e: Exception) {
            dir.deleteRecursively()
            throw e
        }
    }

    private fun sample(c: Context): Ledger {
        val rooms = listOf("Kitchen", "Master Bath", "Hallway")
        val trades = listOf("Electrical", "Plumbing", "Drywall", "Paint")
        val job = Job("Oakridge Unit 4B", "Sam Lee", "18 Oakridge Lane", round = 2,
            sample = true, rooms = rooms, trades = trades)
        val time1 = "2026-12-18T14:08:23Z"
        val time2 = "2026-12-30T16:32:10Z"
        fun photo(res: Int, time: String) = Photo(time = time).also { p ->
            c.resources.openRawResource(res).use { input -> atomic(file(job, p)) { input.copyTo(it) } }
        }
        val items = (1..18).map { n ->
            val t = when (n) { in 1..6 -> 0; in 7..11 -> 1; in 12..15 -> 2; else -> 3 }
            val r = if (t == 1) 1 else if (t >= 2) 2 else 0
            val title = listOf("Misaligned outlet", "Leaking sink trap", "Crack above door", "Chipped baseboard")[t]
            val res = listOf(R.drawable.before, R.drawable.pipe, R.drawable.crack, R.drawable.trim)[t]
            val first = Visit(1, time1, note = if (n == 4) "Level the faceplate and patch the exposed drywall along the left edge." else "",
                photos = listOf(photo(res, time1)))
            val visits = when (n) {
                4 -> listOf(first, Visit(2, time2, photos = listOf(photo(R.drawable.after, time2))))
                15 -> listOf(first)
                11, 18 -> listOf(first, Visit(2, time2, Status.REOPENED, photos = listOf(photo(res, time2))))
                else -> listOf(first, Visit(2, time2, Status.VERIFIED))
            }
            Issue(n, title, rooms[r], trades[t], visits)
        }
        return Ledger(listOf(job.copy(issues = items)))
    }
}

// Localize bundled example content only. Real job names, notes and trade names
// belong to the inspector and must never be translated when changing locale.
fun Ledger.forDisplay(context: Context): Ledger {
    val sample = job
    if (!sample.sample) return this
    val ids = listOf(R.string.kitchen, R.string.bath, R.string.hallway, R.string.electrical,
        R.string.plumbing, R.string.drywall, R.string.paint, R.string.outlet, R.string.trap,
        R.string.lintel, R.string.baseboard, R.string.sample_note)
    val config = android.content.res.Configuration(context.resources.configuration)
    config.setLocale(java.util.Locale.ENGLISH)
    val english = context.createConfigurationContext(config)
    val words = ids.associate { english.getString(it) to context.getString(it) }
    fun display(word: String) = words[word] ?: word
    return update(sample.copy(
        rooms = sample.rooms.map(::display), trades = sample.trades.map(::display),
        issues = sample.issues.map { item ->
            item.copy(title = display(item.title), room = display(item.room), trade = display(item.trade),
                visits = item.visits.map { it.copy(note = display(it.note)) })
        }
    ))
}
