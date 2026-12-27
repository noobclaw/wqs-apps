package com.qunsheng.billstead.export

import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.model.*
import java.io.*
import java.time.LocalDate
import java.util.UUID
import java.util.zip.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.apache.commons.csv.CSVFormat

@Serializable
private data class Backup(val ledger: Ledger, val exported: Set<String>, val archives: Set<String>)

class PortableBackupService(private val repository: BillsteadRepository, private val quota: QuotaManager) {
    private val json = Json { encodeDefaults = true }

    fun write(output: OutputStream) {
        val book = repository.load()
        ZipOutputStream(output.buffered()).use { zip ->
            fun add(name: String, block: () -> Unit) {
                zip.putNextEntry(ZipEntry(name))
                block()
                zip.closeEntry()
            }
            val archives = mutableSetOf<String>()
            for (e in book.entries) {
                val rows = repository.archived(e.doc.id)
                if (rows.isNotEmpty()) {
                    archives += e.doc.id
                    add("pdf/" + e.doc.id + ".pdf") { rows.forEach { zip.write(it.bytes) } }
                }
            }
            add("backup.json") { zip.write(json.encodeToString(Backup(book, quota.used, archives)).toByteArray()) }
            for (name in listOf("documents", "line_items", "clients", "catalog", "payments", "business_profile")) {
                add("$name.csv") { csv(book, name, zip) }
            }
        }
    }

    fun csv(book: Ledger, name: String, out: OutputStream) {
        val printer = CSVFormat.RFC4180.print(out.writer())
        fun row(vararg values: Any) = printer.printRecord(values.map { value ->
            val field = value.toString()
            if (field.trimStart().firstOrNull() in listOf('=', '+', '-', '@')) "'$field" else field
        })
        when (name) {
            "documents" -> {
                row("id","number","type","client","address","issued","due","currency","subtotal","discount",
                    "tax","total","paid","balance","status","source","notes","paper","tax_mode","rate","discount_kind","discount_value")
                book.entries.forEach { e ->
                    val t = e.totals
                    with(e.doc) {
                        row(id,number,kind,client,address,issued,due,currency,t.subtotal,t.discount,t.tax,
                            t.total,t.paid,t.balance,e.status(),source,notes,paper,taxMode,rate,discountKind,discount)
                    }
                }
            }
            "line_items" -> {
                row("doc","position","description","quantity","price","unit","amount")
                book.entries.forEach { e -> e.lines.forEach { row(it.doc,it.position,it.description,it.quantity,it.price,it.unit,it.amount()) } }
            }
            "payments" -> {
                row("doc","id","amount","date")
                book.entries.forEach { e -> e.payments.forEach { row(it.doc,it.id,it.amount,it.date) } }
            }
            "clients" -> {
                row("name","address")
                book.clients.forEach { row(it.name,it.address) }
            }
            "catalog" -> {
                row("name","price","unit")
                book.items.forEach { row(it.name,it.price,it.unit) }
            }
            "business_profile" -> with(book.profile) {
                row("name","address","currency","rate","prefix","paper")
                row(name,address,currency,rate,prefix,paper)
            }
            else -> error("CSV")
        }
        printer.flush()
    }

    fun importCsv(book: Ledger, clients: Boolean, input: InputStream): Ledger {
        val customers = book.clients.toMutableList()
        val items = book.items.toMutableList()
        val reader = input.bufferedReader(Charsets.UTF_8)
        reader.mark(1)
        if (reader.read() != '\uFEFF'.code) reader.reset()
        val format = CSVFormat.RFC4180.builder().setIgnoreEmptyLines(true).build()
        format.parse(reader).use { rows ->
            val iterator = rows.asSequence().filterNot { it.size() == 1 && it[0].isBlank() }.iterator()
            val header = iterator.next().toList()
            require(header == if (clients) listOf("name","address") else listOf("name","price","unit"))
            iterator.forEach { r ->
                require(r.size() == header.size && r[0].isNotBlank())
                if (clients) customers += Client(name = r[0], address = r[1])
                else {
                    require(r[1].decimalValid())
                    items += Item(name = r[0], price = r[1], unit = r[2])
                }
            }
        }
        return book.copy(clients = customers, items = items)
    }

    fun restore(input: InputStream): Ledger {
        var exported = emptySet<String>()
        val restored = repository.restore { insert ->
            val backup = readArchive(input, insert)
            exported = backup.exported
            backup.ledger
        }
        quota.merge(exported)
        return restored
    }

    private fun readArchive(input: InputStream, insert: (Archive) -> Unit): Backup {
        var manifest: Backup? = null
        val pdfs = mutableSetOf<String>()
        val seen = hashSetOf<String>()
        val tables = setOf("documents.csv","line_items.csv","payments.csv","catalog.csv",
            "clients.csv","business_profile.csv")
        var budget = 4L * 1024 * 1024 * 1024
        val buffer = ByteArray(256 * 1024)
        ZipInputStream(input.buffered()).use { zip ->
            while (true) {
                val name = zip.nextEntry?.name ?: break
                require(seen.add(name))
                val pdf = name.matches(Regex("pdf/[a-f0-9-]{36}[.]pdf"))
                require(pdf || name == "backup.json" || name in tables)
                val id = name.substringAfter('/').removeSuffix(".pdf")
                val bytes = ByteArrayOutputStream()
                var part = 0
                var size = 0L
                while (true) {
                    var count = 0
                    while (count < buffer.size) {
                        val n = zip.read(buffer,count,buffer.size-count)
                        if (n == -1) break
                        count += n
                    }
                    if (count == 0) break
                    size += count
                    budget -= count
                    require(budget >= 0)
                    if (pdf) {
                        if (part == 0) require(count >= 5 && buffer.decodeToString(0,5) == "%PDF-")
                        insert(Archive(id,part++,buffer.copyOf(count)))
                    } else if (name == "backup.json") {
                        require(size <= 32 * 1024 * 1024)
                        bytes.write(buffer,0,count)
                    }
                }
                if (pdf) {
                    require(size > 2048)
                    pdfs += id
                } else if (name == "backup.json") {
                    manifest = json.decodeFromString<Backup>(bytes.toString("UTF-8"))
                }
            }
        }
        val backup = requireNotNull(manifest)
        val book = backup.ledger
        require(seen.containsAll(tables))
        require(book.version == 1 && book.profile.id == 1 && book.profile.sequence >= 0)
        require(book.profile.logo.length <= 1_600_000)
        if (book.profile.logo.isNotBlank()) {
            val png = android.util.Base64.decode(book.profile.logo,android.util.Base64.DEFAULT)
            val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
            android.graphics.BitmapFactory.decodeByteArray(png,0,png.size,bounds)
            require(bounds.outWidth in 1..512 && bounds.outHeight in 1..512)
        }
        val ids = book.entries.mapTo(hashSetOf()) { it.doc.id }
        require(backup.archives == pdfs && ids.containsAll(pdfs))
        require(book.entries.size == ids.size && book.entries.distinctBy { it.doc.number }.size == ids.size)
        book.entries.forEach { e ->
            UUID.fromString(e.doc.id)
            LocalDate.parse(e.doc.issued)
            LocalDate.parse(e.doc.due)
            require(e.doc.draft || e.valid())
            require(e.payments.isEmpty() || (!e.doc.draft && e.doc.kind == Kind.INVOICE))
            require(e.lines.withIndex().all { (i, l) -> l.doc == e.doc.id && l.position == i })
            e.payments.forEach {
                LocalDate.parse(it.date)
                require(it.doc == e.doc.id && it.amount.toBigDecimal().signum() > 0 &&
                    it.amount.toBigDecimal().scale() == 2)
            }
        }
        return backup
    }
}
