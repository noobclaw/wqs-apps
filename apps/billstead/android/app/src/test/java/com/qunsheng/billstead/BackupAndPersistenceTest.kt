package com.qunsheng.billstead

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.export.PortableBackupService
import com.qunsheng.billstead.model.*
import java.io.*
import java.math.BigDecimal
import java.util.zip.ZipInputStream
import kotlinx.coroutines.test.runTest
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[34])
class BackupAndPersistenceTest {
    private inline fun BillsteadDatabase.withDatabase(block: (BillsteadDatabase) -> Unit) {
        try { block(this) } finally { close() }
    }

    private val ctx get() = ApplicationProvider.getApplicationContext<Context>()

    @Test fun bomBlankLinesAndQuotedNewlines() {
        Room.inMemoryDatabaseBuilder(ctx,BillsteadDatabase::class.java).allowMainThreadQueries().build().withDatabase { db ->
            val service = PortableBackupService(BillsteadRepository(db),QuotaManager(ctx.getSharedPreferences(uid(),0)))
            val csv = "\uFEFF\r\n\"name\",\"address\"\r\n\r\nLee,\"A\n\nB\"\n  \nTaylor,East\n"
            val result = service.importCsv(Ledger(),true,csv.byteInputStream())
            assertEquals(listOf("Lee","Taylor"),result.clients.map { it.name })
            assertEquals("A\n\nB",result.clients.first().address)
        }
    }

    @Test fun printReservationAndCancellationKeepDraftUntilConfirmedArchive() {
        Room.inMemoryDatabaseBuilder(ctx,BillsteadDatabase::class.java).allowMainThreadQueries().build().withDatabase { db ->
            val repo = BillsteadRepository(db)
            val q = QuotaManager(ctx.getSharedPreferences(uid(),0))
            val entry = invoice()
            val draft = entry.copy(doc=entry.doc.copy(draft=true))
            repo.commit(Ledger(),Ledger(entries=listOf(draft)))
            q.trackPrint("first",entry.doc.id,"one.pdf")
            q.releasePrint("first")
            assertTrue(repo.load().entries.single().doc.draft)
            assertTrue(q.used.isEmpty())
            repo.archive(entry.doc.id,byteArrayOf(1))
            assertFalse(repo.load().entries.single().doc.draft)
        }
    }

    @Test fun TC_DAT_01_reopenDiskDatabaseWithUnfinishedDecimals() = runTest {
        val name = uid()
        fun open() = Room.databaseBuilder(ctx,BillsteadDatabase::class.java,name).allowMainThreadQueries().build()
        val old = Ledger()
        val draft = old.create(Kind.INVOICE).entries.first()
        val updated = old.replace(draft.copy(doc=draft.doc.copy(client="張",notes="Draft"),
            lines=listOf(Line(draft.doc.id,0,"Design","1","4."),Line(draft.doc.id,1,"Work","2","20"))))
        open().withDatabase { db -> BillsteadRepository(db).commit(old,updated) }
        open().withDatabase { db -> assertEquals(updated,BillsteadRepository(db).load()) }
        ctx.deleteDatabase(name)
        Unit
    }

    @Test fun TC_DAT_02_fiftyEntriesZipCsvRestoreAndRollback() = runTest {
        Room.inMemoryDatabaseBuilder(ctx,BillsteadDatabase::class.java).allowMainThreadQueries().build().withDatabase { db ->
            val repo = BillsteadRepository(db)
            val q = QuotaManager(ctx.getSharedPreferences(uid(),0))
            val service = PortableBackupService(repo,q)
            val original = Ledger(entries=(1..50).map { invoice(number="INV-$it").pay(BigDecimal("400")) },
                clients=listOf(Client(name="Lee, A",address="A\nB")),items=listOf(Item(name="車",price="33.33")),
                profile=Profile(name="Studio"))
            repo.commit(Ledger(),original)
            val out = ByteArrayOutputStream()
            service.write(out)
            val bytes = out.toByteArray()
            val names = mutableSetOf<String>()
            ZipInputStream(bytes.inputStream()).use { zip ->
                while (true) {
                    val name = zip.nextEntry?.name ?: break
                    names.add(name)
                    val text = zip.readBytes().decodeToString()
                    if (name=="clients.csv") assertTrue(text.contains("\"Lee, A\""))
                    if (name=="documents.csv") assertEquals(50,text.lines().count { "800.00" in it })
                }
            }
            assertTrue(names.containsAll(listOf("payments.csv","line_items.csv","catalog.csv","backup.json")))
            repo.commit(original,Ledger())
            assertTrue(repo.load().entries.isEmpty())
            service.restore(bytes.inputStream())
            assertEquals(original,repo.load())
            assertThrows(Exception::class.java) { service.restore(bytes.copyOf(bytes.size/2).inputStream()) }
            assertEquals(original,repo.load())
            val conflict = original.copy(clients=original.clients+original.clients)
            assertThrows(Exception::class.java) { repo.restore { conflict } }
            assertEquals(original,repo.load())
        }
    }
}
