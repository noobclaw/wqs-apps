package com.qunsheng.trackfolio

import java.io.*
import java.util.zip.*
import org.junit.Assert.*
import org.junit.Test

class TrackTests {
    private fun sample(i: Int)=RouteReader.parse(File("src/main/assets",samples[i]).readBytes()).copy(isSample=true)

    @Test fun TC_GPX_01() {
        for (i in samples.indices) {
            val a=Analysis(sample(i))
            assertEquals(listOf(451,271,451)[i],a.points.size)
            assertEquals(listOf(6,3,0)[i],a.track.marks.size)
            assertEquals(listOf(14600.0,8400.0,22100.0)[i],a.total,12.0)
            if (i==0) {
                assertEquals(892.0,a.gain,.01)
                assertEquals(15750.0,a.duration,.01)
            }
            if (i==2) {
                assertNotNull(a.points[1].ele)
                assertTrue(a.points[1].lat!=a.points.first().lat)
            }
        }
        val gpx="""<gpx version="1.0"><wpt lat="0" lon="2"><name>Hill</name><cmt>A</cmt></wpt>
            <trk><trkseg><trkpt lat="0" lon="2"/><trkpt lat="1" lon="2"/></trkseg></trk></gpx>"""
        val a=Analysis(RouteReader.parse(gpx.toByteArray()))
        assertEquals("A",a.track.marks.first().note)
        assertEquals(111194.927,a.total,.1)
        val tcx="""<TrainingCenterDatabase><Track>
            <Trackpoint><Time>2026-01-01T00:00:00Z</Time><Position><LatitudeDegrees>-12</LatitudeDegrees>
            <LongitudeDegrees>50</LongitudeDegrees></Position><AltitudeMeters>64</AltitudeMeters></Trackpoint>
            <Trackpoint><Time>2026-01-01T00:00:20Z</Time><Position><LatitudeDegrees>-12.001</LatitudeDegrees>
            <LongitudeDegrees>50</LongitudeDegrees></Position><AltitudeMeters>74</AltitudeMeters></Trackpoint>
            </Track></TrainingCenterDatabase>"""
        val b=Analysis(RouteReader.parse(tcx.toByteArray()))
        assertEquals(20.0,b.duration,.001)
        assertEquals(10.0,b.gain,.001)
        assertEquals(8.993,b.grade[1],.01)
        assertEquals(20.015,b.speed[1],.01)
        val kml=b.track.export(true)
        for (method in listOf(ZipEntry.STORED,ZipEntry.DEFLATED)) {
            val out=ByteArrayOutputStream()
            ZipOutputStream(out).use { zip ->
                val entry=ZipEntry("data/doc.kml")
                entry.method=method
                entry.size=kml.size.toLong()
                entry.crc=CRC32().apply { update(kml) }.value
                zip.putNextEntry(entry)
                zip.write(kml)
                zip.closeEntry()
            }
            assertEquals(b.points,RouteReader.parse(out.toByteArray()).points)
        }
        listOf("","<gpx/>","<gpx><trk","<!DOCTYPE gpx><gpx/>").forEach {
            assertTrue(runCatching { RouteReader.parse(it.toByteArray()) }.isFailure)
        }
    }
    @Test fun offsetTimestamps() {
        val gpx="""<gpx><trk><trkseg>
            <trkpt lat="0" lon="2"><time>2026-01-01T09:00:00+02:00</time></trkpt>
            <trkpt lat="0.001" lon="2"><time>2026-01-01T02:00:20-05:00</time></trkpt>
            </trkseg></trk></gpx>"""
        val a=Analysis(RouteReader.parse(gpx.toByteArray()))
        assertEquals(20.0,a.duration,.001)
        assertEquals(20.015,a.speed[1],.01)
    }

    @Test fun emptyPointFields() {
        val gpx="""<gpx><trk><trkseg>
            <trkpt lat="1" lon="2"><ele/><time/></trkpt>
            <trkpt lat="2" lon="2"><ele>64</ele><time>2026-01-01T00:00:20Z</time></trkpt>
            </trkseg></trk></gpx>"""
        val tcx="""<TrainingCenterDatabase><Track>
            <Trackpoint><Time> </Time><Position><LatitudeDegrees>1</LatitudeDegrees>
            <LongitudeDegrees>2</LongitudeDegrees></Position><AltitudeMeters/></Trackpoint>
            <Trackpoint><Position><LatitudeDegrees/><LongitudeDegrees/></Position></Trackpoint>
            <Trackpoint><Time>2026-01-01T00:00:20Z</Time><Position><LatitudeDegrees>2</LatitudeDegrees>
            <LongitudeDegrees>2</LongitudeDegrees></Position><AltitudeMeters>64</AltitudeMeters></Trackpoint>
            </Track></TrainingCenterDatabase>"""
        val expected=listOf(Point(1.0,2.0,start=true),Point(2.0,2.0,64.0,"2026-01-01T00:00:20Z"))
        for (xml in listOf(gpx,tcx)) {
            assertEquals(expected,RouteReader.parse(xml.toByteArray()).points)
        }
    }

    @Test fun TC_GPX_02() {
        val bytes=buildString {
            append("<gpx version=\"1.1\"><trk><trkseg>")
            repeat(50000) { i ->
                if (i==25000) append("</trkseg><trkseg>")
                val stamp=java.time.LocalTime.ofSecondOfDay(i.toLong()).format(java.time.format.DateTimeFormatter.ISO_LOCAL_TIME)
                append("<trkpt lat=\"46.${100000+i}\" lon=\"11.01\"><ele>${1600+i%500}</ele><time>2026-07-01T${stamp}Z</time></trkpt>")
            }
            append("</trkseg></trk></gpx>")
        }.toByteArray()
        fun runBenchmark(limit: Long): Analysis {
            val start=System.nanoTime()
            val a=Analysis(RouteReader.parse(bytes))
            val ms=(System.nanoTime()-start)/1_000_000
            println("50000 points in $ms ms, ${a.visible.size} vertices")
            assertTrue("$ms ms >= $limit ms",ms<limit)
            assertTrue(a.total>5500 && a.duration==49998.0 && a.gain>0 && a.loss>0 && a.points[25000].start)
            assertEquals(50000,a.points.size)
            assertTrue(a.visible.size<3000)
            return a
        }
        runBenchmark(1500)
        val a=runBenchmark(500)
        assertEquals(a.points,RouteReader.parse(a.track.export(false)).points)
    }

    @Test fun TC_EDT_01() {
        val t=sample(0)
        val edited=t.trim(5..220,true)
        assertEquals(216,edited.points.size)
        assertEquals(3,edited.marks.size)
        assertTrue(t.trim(0..220,false).marks.isEmpty())
        val marks=edited.marks.toMutableList()
        marks.add(Mark(edited.points[7],"A"))
        marks[marks.lastIndex]=marks.last().copy(name="B & C",note="<ridge>")
        val split=edited.copy(marks=marks).split(85)
        val merged=split.first().merge(split.last())
        assertTrue(merged.isSample)
        assertEquals(edited.points,merged.points)
        assertFalse(merged.merge(t.copy(isSample=false)).isSample)
        val reversed=merged.reverse()
        assertEquals(edited.points,reversed.reverse().points)
        for (kml in listOf(true,false)) {
            val result=RouteReader.parse(reversed.export(kml))
            assertEquals(reversed.points,result.points)
            // The edited waypoint belongs to the first split, so it isn't first after reversal.
            assertEquals("<ridge>",result.marks.single { it.name=="B & C" }.note)
            assertEquals(reversed.marks.map { it.name to it.note },result.marks.map { it.name to it.note })
        }
        marks.removeAt(marks.lastIndex)
        assertEquals(edited.marks,marks)
    }
    @Test fun TC_UNT_01() {
        assertEquals("0.621371 mi",Units(true).length(1000.0,6))
        assertEquals("3281 ft",Units(true).altitude(1000.0))
        assertEquals("1.0 km",Units(false).length(1000.0))
        val mixed=Track("Mixed",listOf(Point(.000000023,12.0,.000003,start=true),
            Point(1.0,1.0,time="2026-01-01T12:00:00Z"),Point(2.0,2.0)))
        assertEquals(mixed.points,RouteReader.parse(mixed.export(true)).points)
        assertEquals(mixed.points,RouteReader.parse(mixed.export(false)).points)
        assertFalse(mixed.export(false).decodeToString().contains("E-"))
        val heights=listOf(0,1,-1,2,1,4,5,4,6,4,3,1,2)
        val a=Analysis(Track("A",heights.mapIndexed { i,h -> Point(1.0,i.toDouble(),h.toDouble()) }))
        assertEquals(6.0,a.gain,.001)
        assertEquals(5.0,a.loss,.001)
    }
    @Test fun TC_REV_01() {
        val q=Limits(0,1,300,0)
        repeat(10) { assertFalse(q.complete(true,true,false,300000)) }
        assertFalse(q.complete(false,false,false,300000))
        assertEquals(0,q.used)
        assertFalse(q.complete(true,false,false,259200))
        q.active=299
        assertFalse(q.complete(true,false,true,259201))
        q.active=300
        assertTrue(q.complete(true,false,false,259201))
        assertFalse(q.allowed(false,false))
        assertTrue(q.allowed(true,false))
        assertFalse(q.complete(true,false,false,4000000))
        assertFalse(q.complete(true,false,true,2851200))
        assertTrue(q.complete(true,false,true,2851201))
    }
}
