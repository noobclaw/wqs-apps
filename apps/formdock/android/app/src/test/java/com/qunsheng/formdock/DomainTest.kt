package com.qunsheng.formdock

import com.qunsheng.formdock.export.CertificateScan
import com.qunsheng.formdock.export.PdfFlattener
import org.junit.Assert.*
import org.junit.Test

class DomainTest {
    private val signature=Signature("KM",Ink.SLATE,listOf(listOf(Point(.1f,.2f),Point(.7f,.3f))),true)

    @Test fun TC_FLD_01_profilesAreIndependentOfPlacedCopies() {
        val personal=Profile("Personal",mapOf("name" to "Kim","Unit" to "17"))
        val business=Profile("Business",mapOf("company" to "Cedar"))
        val vault=Vault(1,listOf(personal,business),listOf(signature))
        assertEquals(vault,Vault.decode(vault.encode()))
        val field=Field(1,personal.entries.getValue("Unit"),reused=true)
        val edit=field.copy(text="3").place(-.1f,.99f,.25f,.25f)
        assertEquals(0f,edit.x,0f)
        assertEquals(.75f,edit.y,0f)
        assertEquals("17",personal.entries["Unit"])
        assertTrue((listOf(edit)-edit).isEmpty())
    }

    @Test fun TC_FLD_02_allAndRangesSkipSourceAndKeepCoordinates() {
        for (f in listOf(Field(1,signature=signature),Field(1,"2026-12-26"))) {
            val copies=f.duplicate(1..5,5)
            assertEquals(listOf(2,3,4,5),copies.map { it.page })
            assertEquals(5,(copies+f).distinctBy { it.id }.size)
            copies.forEach { assertEquals(f,it.copy(page=1,id=f.id)) }
            val targets=pageRange("1, 2, 4-5, 5",5)
            assertEquals(listOf(2,4,5),f.duplicate(targets,5).map { it.page })
        }
        for (bad in listOf("0","1,6","4-2","2-","3-4-5","")) {
            assertTrue(runCatching { pageRange(bad,5) }.isFailure)
        }
    }

    @Test fun TC_CHK_01_readyOnlyAfterAllPagesFilledAndSigned() {
        val entries=(1..3).map { Field(it,"test") }
        val state=Inspection(4,entries)
        assertEquals(3,state.filledPages)
        assertEquals(listOf(4),state.blankPages)
        assertFalse(state.hasSignature)
        assertFalse(state.ready)
        assertTrue(Inspection(4,entries+Field(4,signature=signature)).ready)
    }

    @Test fun exportScaleTracksPageBudgetAtBothBoundaries() {
        for ((count, scale) in listOf(1 to 2.5f, 10 to 2.5f, 11 to 2f, 25 to 2f, 26 to 1.5f, 35 to 1.5f)) {
            assertEquals(scale, PdfFlattener.exportScale(count), 0f)
        }
    }

    @Test fun TC_PDF_02_bothMarkersEvenAcrossReadBoundaries() {
        val scan=CertificateScan()
        scan.accept("%PDF /Type /Si".encodeToByteArray())
        scan.accept("g /ByteRa".encodeToByteArray())
        assertFalse(scan.hasDigitalSignature)
        scan.accept("nge [0 20 45 80]".encodeToByteArray())
        assertTrue(scan.hasDigitalSignature)
        assertFalse(CertificateScan().apply { accept("%PDF /Page".encodeToByteArray()) }.hasDigitalSignature)
    }

    @Test fun TC_IAP_01_retriesAndThirdDocument() {
        val used=mutableSetOf<String>()
        for (id in listOf("one","one","two")) {
            assertTrue(canExport(id,used,false))
            used+=id
        }
        assertEquals(2,used.size)
        assertTrue(canExport("one",used,false))
        assertFalse(canExport("three",used,false))
        assertTrue(canExport("three",used,true))
    }

    @Test fun TC_REV_01_firstLaunchCooldownAchievementAndExclusions() {
        fun eligible(time:Long=300000L,last:Long=0,error:Boolean=false,wall:Boolean=false,
                     count:Int=2,fresh:Boolean=true) = shouldReview(count,fresh,time,0,last,error,wall)
        assertFalse(eligible(299999))
        assertTrue(eligible())
        assertFalse(eligible(error=true))
        assertFalse(eligible(wall=true))
        assertFalse(eligible(count=1))
        assertTrue(eligible(count=3))
        assertFalse(eligible(2592000000L,1,count=3))
        assertTrue(eligible(2592000001L,1,count=3))
        assertFalse(eligible(fresh=false))
        assertFalse(eligible(2592000000L,1))
        assertTrue(eligible(2592000001L,1))
    }
}
