package com.qunsheng.tilegrid

import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.Purchase
import org.junit.Assert.*
import org.junit.Test
import kotlinx.serialization.encodeToString
import java.io.File
import java.util.Locale
import java.util.UUID
import java.util.concurrent.Executors
import kotlin.math.*

class CoreTest {
    @Test fun annualSubscriptionRequiresCompletedAcknowledgedPurchase() {
        assertEquals("com.qunsheng.tilegrid.pro_yearly",PRODUCT)
        assertEquals(BillingClient.ProductType.SUBS,PRODUCT_TYPE)
        val products=listOf(PRODUCT)
        val purchased=Purchase.PurchaseState.PURCHASED
        val ok=BillingClient.BillingResponseCode.OK
        assertFalse(grantsPro(listOf("other"),purchased,true))
        assertFalse(grantsPro(products,Purchase.PurchaseState.PENDING,true,ok))
        assertFalse(grantsPro(products,purchased,false))
        assertFalse(grantsPro(products,purchased,false,BillingClient.BillingResponseCode.ERROR))
        assertTrue(grantsPro(products,purchased,true))
        assertTrue(grantsPro(products,purchased,false,ok))
    }

    private fun spacing(p:Plan) {
        val r=p.room; val L=r.l+r.g; val W=r.b+r.g
        val tiles=p.tiles.sortedBy { it.base.x }
        for((i,a) in tiles.withIndex()) {
            val x=a.base.x; val y=a.base.y
            val right=x+(if(a.vertical) W else L)
            val top=y+(if(a.vertical) L else W)
            if(r.pattern==4) {
                val u=x-(if(a.vertical) L else 0.0)
                val row=round((u+y)/(2*L)); val col=round((y-u)/(2*W))
                assertEquals(u,row*L-col*W,0.00999)
                assertEquals(y,row*L+col*W,0.00999)
            }
            for(j in i+1 until tiles.size) {
                val b=tiles[j]
                if(b.base.x>=right-1e-7) break
                assertTrue(b.base.y>=top-1e-7 || b.base.y+(if(b.vertical) L else W)<=y+1e-7)
            }
        }
    }
    @Test fun allPatterns() {
        val expected=listOf(
            "120,68,4,0","131,69,15,2","133,71,19,0","122,106,41,6","138,97,42,1",
            "81,55,4,0","85,63,15,2","85,67,19,0","73,103,40,5","84,95,40,1",
            "69,67,4,0","79,69,15,2","81,71,19,0","77,100,40,4","91,88,38,0"
        )
        for(s in 0..2) for(n in 0..4) {
            val r=Room(shape=s,pattern=n,w=96.0,h=72.0,holes=listOf(Hole("tub",5.0,43.0,24.0,16.0)),l=12.0,b=3.0)
            val p=Geometry.compute(r)
            assertEquals(expected[s*5+n],listOf(p.whole,p.cuts,p.reuse,p.slivers).joinToString(","))
            assertEquals(if(s==0) 6528.0 else 4608.0,p.area,1e-8)
            for(a in p.tiles) for(poly in a.parts) for(v in poly)
                assertTrue(v.x<=5.000001 || v.x>=28.999999 || v.y<=43.000001 || v.y>=58.999999)
            spacing(p)
            assertEquals(p.area,Geometry.compute(r.copy(g=0.0)).tiles.sumOf { it.area },1e-6)
        }
        spacing(Geometry.compute(Room(pattern=4,w=240.0,h=240.0,l=12.0,b=3.0)))
    }
    @Test fun variedHerringbone() {
        for(l in listOf(2.0,4.25,6.0,12.0,23.875)) for(b in listOf(1.5,3.5,6.0,14.0)) {
            for(g in listOf(0.0,0.125,0.234)) {
                val r=Room(shape=3,pattern=4,w=90.0,h=120.0,l=l,b=b,g=g,x=-100.0,y=400.0,
                    vertices=listOf(P(0.0,0.0),P(90.0,0.0),P(80.0,50.0),P(43.0,43.0),P(60.0,120.0),P(0.0,100.0)),
                    holes=listOf(Hole("A",1.0,0.0,35.0,70.0),Hole("B",21.0,20.0,35.0,12.0)))
                val p=Geometry.compute(r)
                spacing(p)
                if(g==0.0) assertEquals(p.area,p.tiles.sumOf { it.area },1e-5)
            }
        }
    }
    @Test fun customWalls() {
        val r=Room(shape=3,w=100.0,h=100.0,vertices=listOf(P(0.0,0.0),P(100.0,0.0),P(0.0,100.0)),
            holes=listOf(Hole("a",40.0,40.0,20.0,20.0),Hole("b",40.0,40.0,5.0,5.0)),g=0.0)
        assertTrue(r.valid)
        assertEquals(4800.0,Geometry.compute(r).tiles.sumOf { it.area },1e-6)
        assertFalse(r.copy(vertices=listOf(P(0.0,0.0),P(100.0,100.0),P(100.0,0.0),P(0.0,100.0))).valid)
    }
    @Test fun narrowCuts() {
        val r=Room(w=25.0,h=24.0,g=0.0,center=false)
        val p=Geometry.compute(r)
        assertEquals(listOf(4,2,1,2),listOf(p.whole,p.cuts,p.reuse,p.slivers))
        assertEquals(4,Geometry.compute(r.copy(x=0.125)).slivers)
        assertEquals(0,Geometry.compute(r.copy(x=6.0)).slivers)
    }
    @Test fun firstLaunchLanguage() {
        val expected=mapOf("zh-CN" to "zh-Hans","zh-SG" to "zh-Hans","zh-TW" to "zh-Hant",
            "zh-HK" to "zh-Hant","zh-MO" to "zh-Hant","zh-Hant" to "zh-Hant",
            "pt-PT" to "pt-BR","pt-BR" to "pt-BR","de-CH" to "de","nl-NL" to "en")
        for((tag,lang) in expected) assertEquals(tag,lang,initialLanguage(Locale.forLanguageTag(tag)))
    }
    @Test fun units() {
        assertEquals("12' 4-1/2\"",show(148.5,0))
        assertEquals("107-1/2\"",show(107.5,1))
        assertEquals("1.5875 mm",show(1.0/16,2))
        assertEquals("3771.9 mm",show(148.5,2))
        for(v in joints+listOf(148.5,107.5,-0.125,0.0)) for(u in 0..2)
            assertEquals(v,parseMeasure(show(v,u),u)!!,0.00003)
        assertEquals(12.125,parseMeasure("1/8\"",0)!!+12,0.0)
        assertEquals(148.5,parseMeasure("12' 4-1/2",0)!!,0.0)
        assertEquals(148.5,parseMeasure("12’ 4-1/2”",0)!!,0.0)
        assertEquals(7.875,parseMeasure("7-7/8",1)!!,0.0)
        assertNull(parseMeasure("1/0",1))
    }
    @Test fun groutAndBoxes() {
        for(i in 0..2) {
            val r=Room(w=120.0,h=120.0,l=12.0,b=6.0,trowel=i)
            val p=Geometry.compute(r)
            val b=p.bom(true,false)
            val expected=0.125*0.375*18/(12.125*6.125)*14400
            assertEquals(expected,b.volume,1e-9)
            assertEquals(expected*100/1728,b.weight,1e-9)
            assertEquals((b.total+7)/8,b.boxes)
            assertEquals(listOf(2,2,3)[i],b.mortar)
            assertEquals(ceil((p.tiles.size-p.reuse)*1.1-1e-9).toInt(),b.total)
        }
    }
    @Test fun benchmark() {
        val executor=Executors.newSingleThreadExecutor()
        try {
            val elapsed=executor.submit<Long> {
                val r=Room(pattern=4,w=240.0,h=240.0,l=6.0,b=3.0)
                Geometry.compute(r)
                val start=System.nanoTime()
                val p=Geometry.compute(r)
                val b=p.bom(true,false)
                val duration=System.nanoTime()-start
                assertEquals(3189,p.tiles.size); assertEquals(424,b.boxes)
                duration
            }.get()
            assertTrue("Layout + BOM took $elapsed ns",elapsed<150_000_000L)
        } finally { executor.shutdown() }
    }
    @Test fun recoveryAndQuota() {
        val store=Storage(File.createTempFile("rooms",".json"))
        val r=Room(x=0.125,y=5/25.4)
        val b=Binder().put(r)
        assertTrue(b.valid && b.allows(false))
        for(pattern in patterns.indices) {
            val rooms=b.put(r.copy(pattern=pattern))
            assertEquals(pattern<3,rooms.allows(false))
            assertTrue(rooms.allows(true))
        }
        val obstacle=b.put(r.copy(holes=listOf(Hole("Tub",5.0,5.0,24.0,16.0))))
        assertFalse(obstacle.allows(false))
        assertTrue(obstacle.allows(true))
        store.write(b)
        assertEquals(b,store.recover())
        val copy=r.copy(id=UUID.randomUUID().toString())
        val next=b.put(copy)
        assertFalse(next.allows(false)); assertTrue(next.allows(true))
        assertEquals(next,store.decode(codec.encodeToString(next)))
        assertEquals(b.rooms,next.remove(copy).rooms)
        store.write(next)
        store.file.writeText("bad")
        assertEquals(b,store.recover())
        store.file.delete(); store.bak.delete()
    }
    @Test fun cooldown() {
        val clock=ReviewClock(0,300)
        assertFalse(clock.copy(active=299).due(259200))
        assertFalse(clock.due(259199)); assertTrue(clock.due(259200))
        assertFalse(clock.copy(last=259200).due(2851199))
        assertTrue(clock.copy(last=259200).due(2851200))
    }
}
