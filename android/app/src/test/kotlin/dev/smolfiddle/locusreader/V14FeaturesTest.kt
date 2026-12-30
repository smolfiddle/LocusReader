package dev.smolfiddle.locusreader

import dev.smolfiddle.locusreader.meta.LibraryDb
import dev.smolfiddle.locusreader.render.PageRenderer
import dev.smolfiddle.locusreader.render.RenderedPage
import dev.smolfiddle.locusreader.render.canonicalReadingMode
import dev.smolfiddle.locusreader.render.isImageName
import dev.smolfiddle.locusreader.render.normalizeReadingMode
import dev.smolfiddle.locusreader.source.SeekableSource
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** D334/D337/D344: v1.4 schema version and image-folder extension checks. */
class V14FeaturesTest {
    @Test
    fun pinnedFoldersMigrationTargetsCumulativeVersion() {
        // D392: v4 pinned_folders migration is retained and v5 dedupes folder recents.
        assertEquals(5, LibraryDb.DATABASE_VERSION)
    }

    @Test
    fun imageFolderRecognizesHeicAndHeifFiles() {
        assertTrue(isImageName("cover.HEIC"))
        assertTrue(isImageName("page-02.heif"))
        assertTrue(isImageName("page-01.jpg"))
        assertFalse(isImageName("notes.txt"))
        assertFalse(isImageName("archive.cbz"))
    }

    @Test
    fun readingModeAliasesMapToHorizontalAndVertical() {
        assertEquals("horizontal", canonicalReadingMode("horizontal"))
        assertEquals("horizontal", canonicalReadingMode("tap"))
        assertEquals("vertical", canonicalReadingMode("vertical"))
        assertEquals("vertical", canonicalReadingMode("scrollSwipe"))
        assertNull(canonicalReadingMode("unknown"))
        assertEquals("vertical", normalizeReadingMode(null))
        assertEquals("vertical", normalizeReadingMode("unknown"))
    }

    @Test
    fun readingTypographyAndPaddingMethodNamesMatchV143Contract() {
        assertEquals("readingPadding", LocusChannel.Method.READING_PADDING)
        assertEquals("setReadingPadding", LocusChannel.Method.SET_READING_PADDING)
        assertEquals("readingFontSize", LocusChannel.Method.READING_FONT_SIZE)
        assertEquals("setReadingFontSize", LocusChannel.Method.SET_READING_FONT_SIZE)
        assertEquals("readingLineHeight", LocusChannel.Method.READING_LINE_HEIGHT)
        assertEquals("setReadingLineHeight", LocusChannel.Method.SET_READING_LINE_HEIGHT)
    }

    @Test
    fun coverDecodeTargetStaysBoundedAt384Px() {
        assertEquals(384, dev.smolfiddle.locusreader.render.BoundedImageCodec.COVER_MAX_DIMENSION)
        assertEquals(384 * 384, dev.smolfiddle.locusreader.render.BoundedImageCodec.COVER_MAX_PIXELS)
    }

    @Test
    fun pageForLocatorIgnoresContinuousFractionSuffix() {
        val renderer = object : PageRenderer {
            override fun pageCount(source: SeekableSource): Int = 5
            override fun render(source: SeekableSource, index: Int): RenderedPage =
                RenderedPage("text", "", 0, 0, index.toString(), 0.0)
            override fun toc(source: SeekableSource): List<Pair<String, String>> = emptyList()
        }
        val source = object : SeekableSource {
            override fun read(offset: Long, length: Int): ByteArray = ByteArray(0)
            override fun size(): Long = 0L
            override fun close() = Unit
        }
        assertEquals(3, renderer.pageForLocator(source, "3@0.4242"))
        assertEquals(2, renderer.pageForLocator(source, "page:2@0.9"))
        assertEquals(4, renderer.pageForLocator(source, "4"))
    }
}
