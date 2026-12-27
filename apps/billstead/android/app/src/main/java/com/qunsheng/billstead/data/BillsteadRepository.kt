package com.qunsheng.billstead.data

import com.qunsheng.billstead.model.*
import java.util.concurrent.Callable

// All snapshots are immutable. The UI submits them in edit order to a single writer.
class BillsteadRepository(private val db: BillsteadDatabase) {
    private val dao = db.dao()

    fun load(): Ledger = db.runInTransaction(Callable {
        val lines = dao.lines().groupBy { it.doc }
        val payments = dao.payments().groupBy { it.doc }
        Ledger(dao.documents().map { Entry(it, lines[it.id].orEmpty(), payments[it.id].orEmpty()) },
            dao.clients(), dao.items(), dao.profile() ?: Profile())
    })

    private fun remove(id: String) {
        dao.removeLines(id)
        dao.removePayments(id)
        dao.remove(id)
        dao.clearArchive(id)
    }

    private fun save(entry: Entry) {
        val id = entry.doc.id
        dao.put(entry.doc)
        dao.removeLines(id)
        dao.lines(entry.lines)
        dao.removePayments(id)
        dao.payments(entry.payments)
    }

    fun commit(before: Ledger, after: Ledger) = db.runInTransaction {
        val old = before.entries.associateBy { it.doc.id }
        val current = after.entries.associateBy { it.doc.id }
        (old.keys - current.keys).forEach(::remove)
        after.entries.asReversed().filter { it != old[it.doc.id] }.forEach(::save)
        if (before.clients != after.clients) {
            dao.clearClients()
            dao.clients(after.clients)
        }
        if (before.items != after.items) {
            dao.clearItems()
            dao.items(after.items)
        }
        if (before.profile != after.profile) dao.put(after.profile)
    }

    // Small rows keep large PDF streams below the Android SQLite cursor window limit.
    fun archive(id: String, bytes: ByteArray) = db.runInTransaction {
        dao.clearArchive(id)
        val document = dao.documents().find { it.id == id }
        if (document != null) {
            // The chooser receiver may run without an Activity or a live ViewModel.
            if (document.draft && Entry(document,dao.linesFor(id)).valid()) dao.issue(id)
            val size = 256 * 1024
            for (offset in bytes.indices step size) {
                dao.archive(Archive(id, offset / size, bytes.copyOfRange(offset, minOf(offset + size, bytes.size))))
            }
        }
    }

    fun archived(id: String) = dao.archive(id)

    // Stream PDF chunks into the same transaction as the restored ledger. A corrupt
    // archive, malformed manifest or failed insert rolls back even the initial deletes.
    fun restore(read: ((Archive) -> Unit) -> Ledger): Ledger = db.runInTransaction(Callable {
        dao.documents().forEach { remove(it.id) }
        dao.clearClients()
        dao.clearItems()
        val next = read { chunk -> dao.archive(chunk) }
        dao.put(next.profile)
        dao.clients(next.clients)
        dao.items(next.items)
        next.entries.asReversed().forEach(::save)
        next
    })
}
