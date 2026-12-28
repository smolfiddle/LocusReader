package dev.smolfiddle.locusreader

import dev.smolfiddle.locusreader.render.epubBaseHrefTag
import org.junit.Assert.assertEquals
import org.junit.Test

/** D318: EPUB document base href must anchor the chapter directory with a trailing slash. */
class V13ReaderFixesTest {
    @Test
    fun chapterBaseHrefEndsWithSlashAndResolvesRelativeStyles() {
        assertEquals(
            "<base href=\"https://locus.invalid/OEBPS/Text/\">",
            epubBaseHrefTag("OEBPS/Text"),
        )
        assertEquals(
            "<base href=\"https://locus.invalid/OEBPS/Text/\">",
            epubBaseHrefTag("/OEBPS/Text/"),
        )
        assertEquals("", epubBaseHrefTag(""))
        assertEquals("", epubBaseHrefTag("///"))
    }
}
