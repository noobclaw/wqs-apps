package com.qunsheng.lotmatte

import android.content.ContentValues
import android.content.res.Configuration
import android.graphics.*
import android.provider.MediaStore
import androidx.activity.compose.setContent
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.*
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.Density
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith
import java.io.File
import java.security.MessageDigest
import java.util.zip.ZipFile

@RunWith(AndroidJUnit4::class)
class PixelTests {
    private lateinit var disk: Studio
    private lateinit var item: Item
    @Before fun setup() {
        val ctx = ApplicationProvider.getApplicationContext<android.content.Context>()
        disk = Studio(File(ctx.cacheDir,"fixture"))
        item = Item(name="private.png")
        val b = Bitmap.createBitmap(120,100,Bitmap.Config.ARGB_8888)
        b.eraseColor(Color.BLACK)
        Canvas(b).drawRect(30f,20f,90f,80f,Paint().apply { color=Color.rgb(240,110,50) })
        Matte.save(b,disk.file(item.id))
    }
    @After fun cleanup() { disk.root.deleteRecursively() }
    @Test fun TC_PNG_01_02() {
        val file = disk.file("output.png")
        disk.export(item,Format(),file)
        val png = file.readBytes()
        assertEquals(8,png[24].toInt())
        assertEquals(6,png[25].toInt())
        val options = BitmapFactory.Options().apply { inPremultiplied = false }
        val b = requireNotNull(BitmapFactory.decodeFile(file.path,options))
        assertTrue(b.hasAlpha())
        assertFalse(b.isPremultiplied)
        for (x in listOf(0,119)) for (y in listOf(0,119)) assertEquals(0,Color.alpha(b.getPixel(x,y)))
        assertEquals(255,Color.alpha(b.getPixel(60,60)))
        val edgeAlphas = mutableSetOf<Int>()
        for (x in 0 until 120) for (y in 0 until 120) {
            val pixel = b.getPixel(x,y)
            if (Color.alpha(pixel) in 1..254) {
                edgeAlphas.add(Color.alpha(pixel))
                val diagnostic = "(x=$x, y=$y, a=${Color.alpha(pixel)}, r=${Color.red(pixel)}, g=${Color.green(pixel)}, b=${Color.blue(pixel)})"
                assertTrue(diagnostic,Color.red(pixel) > 180)
                assertEquals(diagnostic,Color.rgb(240,110,50),pixel or Color.BLACK)
            }
        }
        assertTrue("Edge alpha values: $edgeAlphas",edgeAlphas.containsAll(listOf(1,2,3,4)))
        b.recycle()
        for (ratio in 0..2) for (fill in listOf(70,80,88)) {
            val f = Format(ratio,fill,1)
            disk.export(item,f,file)
            val white = requireNotNull(BitmapFactory.decodeFile(file.path))
            assertEquals(f.size(120,100),white.width to white.height)
            for (x in listOf(0,white.width-1)) for (y in listOf(0,white.height-1)) assertEquals(Color.WHITE,white.getPixel(x,y))
            val body = (0 until white.width).filter { Color.blue(white.getPixel(it,white.height/2))<160 }
            assertEquals(minOf(white.width,white.height)*fill/100.0,body.size.toDouble(),5.0)
            assertEquals((white.width-1).toDouble(),(body.first()+body.last()).toDouble(),1.0)
            white.recycle()
        }
    }
    @Test fun TC_BAT_01_DAT_01() {
        val items = List(15) { i ->
            Item(name="item$i").also { if(i!=4) disk.file(item.id).copyTo(disk.file(it.id)) }
        }
        var progress = 0
        val state = disk.run(Session(items,Format(prefix="custom"))) { current ->
            progress++
            assertEquals(progress,current.items.count { it.stage!=Stage.WAITING })
            assertEquals(current,Studio(disk.root).load())
        }
        assertEquals(14,state.items.count { it.stage==Stage.READY })
        assertEquals(Stage.FAILED,state.items[4].stage)
        disk.file(item.id).copyTo(disk.file(items[4].id))
        val fixed = disk.run(state.copy(items=state.items.map {
            if (it.stage==Stage.FAILED) it.copy(stage=Stage.WAITING) else it
        })) {}
        assertTrue(fixed.items.all { it.stage==Stage.READY })
        val (done,zip) = disk.deliver(fixed,"",Delivery.ZIP,disk.root,{ fail() }) { _,_ -> }
        assertEquals(done,disk.load())
        ZipFile(requireNotNull(zip)).use { archive ->
            assertEquals(15,archive.size())
            for (i in 1..15) {
                val file = archive.getEntry("custom-"+i.toString().padStart(3,'0')+".png")
                val image = archive.getInputStream(file).use { requireNotNull(BitmapFactory.decodeStream(it)) }
                assertEquals(255,Color.alpha(image.getPixel(60,60)))
                image.recycle()
            }
        }
    }
    @Test fun deliveryContinuesAfterOutOfMemoryAndCountsOnlyUserPhotos() {
        val items = List(3) { i ->
            Item(name="photo$i",sample=i==1,stage=Stage.READY).also { disk.file(item.id).copyTo(disk.file(it.id)) }
        }
        var saves = 0
        val result = disk.deliver(Session(items),"",Delivery.PHOTOS,disk.root,{
            if (saves++ == 0) throw OutOfMemoryError("simulated per-item failure")
        }) { _,_ -> }
        assertTrue(result.failed)
        assertEquals(3,saves)
        assertEquals(Stage.FAILED,result.session.items.first().stage)
        assertEquals(setOf(items.last().id),result.session.counted)
        val retry = disk.deliver(result.session,"",Delivery.ZIP,disk.root,{ fail() }) { _,_ -> }
        assertFalse(retry.failed)
        assertEquals(setOf(items.last().id),retry.session.counted)
    }

    @Test fun TC_REF_01_SHR_01() {
        val src = disk.file(item.id)
        fun digest() = MessageDigest.getInstance("SHA-256").digest(src.readBytes())
        val original = digest()
        fun result(r: Recipe): IntArray {
            val b = Matte.render(Matte.read(src),r,null).bitmap
            val pixels = IntArray(12000)
            b.getPixels(pixels,0,120,0,0,120,100)
            b.recycle()
            return pixels
        }
        val point = listOf(Dot(0.5f,0.5f))
        val erased = Recipe(listOf(Stroke(false,0.08f,point)))
        val restored = Recipe(erased.strokes+Stroke(true,0.04f,point))
        val prior = result(erased)
        assertEquals(0,Color.alpha(prior[6060]))
        assertEquals(255,Color.alpha(result(restored)[6060]))
        assertArrayEquals(prior,result(restored.copy(strokes=restored.strokes.dropLast(1))))
        assertArrayEquals(original,digest())
        assertTrue(Session().hidden)
        val proof = Proof.make(src,item,true,"Before","After")
        val file = disk.file("card.png")
        Matte.save(proof,file)
        assertEquals(1080 to 1350,Matte.dimensions(file))
    }
}

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion=35)
class Screens {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    private fun capture(name: String) {
        compose.waitForIdle()
        val bitmap = compose.onRoot().captureToImage().asAndroidBitmap()
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME,"$name.png")
            put(MediaStore.MediaColumns.MIME_TYPE,"image/png")
            put(MediaStore.MediaColumns.RELATIVE_PATH,"Pictures/LotMatte")
        }
        val resolver = compose.activity.contentResolver
        val uri = requireNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
        requireNotNull(resolver.openOutputStream(uri)).use { check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it)) }
    }
    @Test fun TC_L10N_01_SHR_01_IAP_01() {
        val activity = compose.activity
        val m = activity.vm
        var dark by mutableStateOf(false)
        var scale by mutableFloatStateOf(1f)
        compose.runOnUiThread {
            activity.setContent {
                val density = LocalDensity.current
                val config = Configuration(LocalConfiguration.current).apply { fontScale=scale }
                CompositionLocalProvider(LocalConfiguration provides config,LocalDensity provides Density(density.density,scale)) {
                    activity.Root(dark)
                }
            }
        }
        compose.waitUntil(90000) { !m.busy && m.ready.size==3 }
        compose.onNodeWithContentDescription("Share").assertIsDisplayed()
        capture("workbench-light")
        compose.runOnIdle { dark=true }
        capture("workbench-dark")
        compose.onNodeWithContentDescription("Edge Refine").performClick()
        compose.waitUntil(45000) { compose.onAllNodesWithTag("refineCanvas").fetchSemanticsNodes().isNotEmpty() }
        compose.runOnIdle { m.inspect=2 }
        compose.onNodeWithText("2.0×").performClick()
        capture("refine")
        compose.runOnIdle { m.back(); m.inspect=0; dark=false }
        compose.onNodeWithContentDescription("Share").performClick()
        compose.waitUntil(45000) { compose.onAllNodesWithTag("proof").fetchSemanticsNodes().isNotEmpty() }
        capture("share")
        compose.runOnIdle { m.back() }
        compose.onNodeWithContentDescription("Settings").performClick()
        compose.onNodeWithText("Language").assertIsDisplayed()
        compose.onNodeWithText("Privacy Policy").assertIsDisplayed()
        compose.waitUntil(45000) { compose.onAllNodesWithTag("proof").fetchSemanticsNodes().isNotEmpty() }
        capture("settings")
        val initial = m.state
        compose.runOnIdle {
            m.back()
            // Exercise the sixth user photo, since the bundled demos are free.
            val userItems = initial.items.map { it.copy(sample=false) }
            m.update(initial.copy(items=userItems,counted=(1..5).map { it.toString() }.toSet()))
            m.export(Delivery.ONE)
            assertEquals(Page.PAYWALL,m.page)
        }
        compose.onNodeWithText("Restore Purchases").assertIsDisplayed()
        capture("paywall")
        for (lang in listOf("zh-Hant","ja","de")) {
            compose.runOnIdle { m.page=Page.HOME; m.update(initial.copy(language=lang)) }
            capture("workbench-$lang")
        }
        compose.runOnIdle { scale=2f }
        capture("workbench-de-2.0x-large")
        compose.runOnIdle { m.page=Page.SETTINGS }
        compose.onNodeWithText("Sprache").assertIsDisplayed()
        compose.onNodeWithText("Datenschutz").assertIsDisplayed()
        capture("settings-de-2.0x-large")
        compose.runOnIdle { m.update(initial) }
    }
}
