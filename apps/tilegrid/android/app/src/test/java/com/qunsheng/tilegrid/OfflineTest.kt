package com.qunsheng.tilegrid

import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[35])
class OfflineTest {
    @Test fun nativeTables() {
        val context=RuntimeEnvironment.getApplication()
        assertEquals("com.qunsheng.tilegrid",context.packageName)
        val names=languages.map { Words(context,it)("layout") }
        for(lang in languages) {
            val words=Words(context,lang)
            assertTrue(words("unlock").contains("TileGrid Pro"))
            assertTrue(words("renewal").contains("24"))
            for(key in listOf("per_year","subscribe","manage","privacy","terms")) assertNotEquals(key,words(key))
        }
        assertEquals(10,names.size)
        assertEquals("Verlegung",names[5])
        assertEquals("鋪排",names[1])
        assertEquals("割り付け",names[3])
    }
}
