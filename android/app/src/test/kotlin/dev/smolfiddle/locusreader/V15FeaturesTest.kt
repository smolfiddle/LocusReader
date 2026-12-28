package dev.smolfiddle.locusreader

import dev.smolfiddle.locusreader.render.BoundedImageCodec
import dev.smolfiddle.locusreader.render.ceilingForScale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** D381/D382/D384/D389: v1.5 bridge keys and bounded GET_PAGE render scale math. */
class V15FeaturesTest {
    @Test
    fun browserAndRecentsMethodNamesMatchV15Contract() {
        assertEquals("recentsEnabled", LocusChannel.Method.RECENTS_ENABLED)
        assertEquals("setRecentsEnabled", LocusChannel.Method.SET_RECENTS_ENABLED)
        assertEquals("browserPreferences", LocusChannel.Method.BROWSER_PREFERENCES)
        assertEquals("setBrowserPreferences", LocusChannel.Method.SET_BROWSER_PREFERENCES)
        assertEquals("enabled", LocusChannel.Arg.ENABLED)
        assertEquals("viewMode", LocusChannel.Arg.VIEW_MODE)
        assertEquals("sortField", LocusChannel.Arg.SORT_FIELD)
        assertEquals("sortAscending", LocusChannel.Arg.SORT_ASCENDING)
        assertEquals("folderFirst", LocusChannel.Arg.FOLDER_FIRST)
    }

    @Test
    fun subUnitBoundedScaleShrinksImageCeilingForTheInlinePayloadLoop() {
        assertEquals(
            BoundedImageCodec.DEFAULT_MAX_DIMENSION to
                BoundedImageCodec.DEFAULT_MAX_DIMENSION * BoundedImageCodec.DEFAULT_MAX_DIMENSION,
            ceilingForScale(1f),
        )
        val full = ceilingForScale(1f).first
        val half = ceilingForScale(0.5f).first
        val step3 = ceilingForScale(0.343f).first
        assertEquals(1024, half)
        assertTrue(step3 < half && half < full)
        assertEquals(BoundedImageCodec.ZOOM_MAX_DIMENSION to 4096 * 4096, ceilingForScale(4f))
        assertEquals(1f.let { ceilingForScale(1f).first }, ceilingForScale(Float.NaN).first)
    }
}
