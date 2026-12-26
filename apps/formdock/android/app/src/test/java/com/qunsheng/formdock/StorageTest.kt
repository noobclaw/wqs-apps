package com.qunsheng.formdock

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.android.billingclient.api.Purchase
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class StorageTest {
    private val context get()=ApplicationProvider.getApplicationContext<Context>()
    private val name="test-${uid()}.db"
    private val pen=Signature("K",Ink.BLUE,listOf(listOf(Point(.01f,.5f),Point(.32f,1f))),false)

    private fun database(block:(Store)->Unit) {
        val db=Room.databaseBuilder(context,FormDatabase::class.java,name).allowMainThreadQueries().build()
        try { block(db.store()) } finally { db.close() }
    }

    @Test fun TC_DAT_01_reopenAfterAtomicPlacementDragEditAndDeletion() {
        val fields=listOf(Field(1,"東京"),Field(2,signature=pen),Field(3,check=true))
        val doc=Draft("a","Test.pdf",3,true,fields,123)
        val final=doc.copy(fields=listOf(fields.first().copy(text="München"),fields[1].place(.21f,.33f),fields.last()))
        database { dao ->
            dao.save(doc)
            dao.save(doc.copy(fields=fields+Field(3,"remove")))
            dao.save(final)
        }
        database { dao -> assertEquals(final,dao.load().single()) }
    }

    @Test fun TC_DAT_02_jsonRoundTripAndInvalidBackupRollback() {
        val value=Vault(1,listOf(Profile("Business",mapOf("name" to "Bruno"))),listOf(pen))
        database { dao ->
            dao.restore(value.encode())
            val json=dao.vault().encode()
            dao.restore(Vault(1,emptyList(),emptyList()).encode())
            assertEquals(value,dao.restore(json))
            for (bad in listOf("{", "{}",value.copy(version=2).encode(),
                value.copy(signatures=listOf(pen.copy(strokes=listOf(listOf(Point(-1f,0f)))))).encode())) {
                assertTrue(runCatching { dao.restore(bad) }.isFailure)
                assertEquals(value,dao.vault())
            }
        }
        database { assertEquals(value,it.vault()) }
    }

    @Test fun TC_IAP_01_receiptsPersistOnlyOnce() {
        database {
            assertTrue(it.receipts().isEmpty())
            assertTrue(it.record(Receipt("1"))>=0L)
            assertEquals(-1L,it.record(Receipt("1")))
            it.record(Receipt("2"))
        }
        database { assertFalse(canExport("3",it.receipts().toSet(),false)) }
    }
    @Test fun TC_IAP_02_ownedInventoryPersistsAndRestoresWithoutGrantingPending() {
        val ctx = ApplicationProvider.getApplicationContext<Context>()
        val play = ctx.getSharedPreferences("play",0)
        play.edit().clear().commit()
        val manager = BillingManager(ctx) {}
        fun purchase(state: Int) = Purchase(
            """{"productId":"${AppConfig.PRODUCT}","purchaseState":$state,"acknowledged":true,"purchaseToken":"unit"}""", "")
        manager.process(listOf(purchase(4)),inventory=true)
        assertFalse(manager.pro)
        val purchased = purchase(0)
        manager.process(listOf(purchased),inventory=false)
        assertTrue(manager.pro)
        manager.close()
        val reopened = BillingManager(ctx) {}
        assertTrue(reopened.pro)
        reopened.process(emptyList(),inventory=true)
        assertFalse(reopened.pro)
        reopened.process(listOf(purchased),inventory=true)
        assertTrue(reopened.pro)
        reopened.close()
        play.edit().clear().commit()
    }
}
