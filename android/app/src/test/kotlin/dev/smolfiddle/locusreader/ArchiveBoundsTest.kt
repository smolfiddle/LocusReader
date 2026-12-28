package dev.smolfiddle.locusreader

import dev.smolfiddle.locusreader.render.ArchiveValidator
import dev.smolfiddle.locusreader.render.RenderException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream

/** D33/D46/D65/AC-110: traversal, path, size, and entry-read bounds before rendering. */
class ArchiveBoundsTest {
    @Test
    fun validatorBoundsAreFiniteAndDocumented() {
        assertEquals(10_000, ArchiveValidator.MAX_ENTRIES)
        assertEquals(2L * 1024 * 1024 * 1024, ArchiveValidator.MAX_UNCOMPRESSED_SIZE)
        assertEquals(64L * 1024 * 1024, ArchiveValidator.MAX_ENTRY_READ_BYTES)
        assertTrue(ArchiveValidator.MAX_ENTRY_READ_BYTES < ArchiveValidator.MAX_UNCOMPRESSED_SIZE)
    }

    @Test
    fun safePathsRejectTraversalAndAbsoluteForms() {
        val safe = listOf(
            "page-01.png",
            "OEBPS/chapter1.xhtml",
            "images/2026/cover.jpg",
            "folder/safe.png",
            "a b/c_d.png",
        )
        for (path in safe) {
            assertTrue("Expected safe path: $path", ArchiveValidator.isSafePath(path))
            ArchiveValidator.checkPath(path)
        }
        val unsafe = listOf(
            "",
            "../secret.png",
            "images/../../secret.png",
            "images\\..\\secret.png",
            "/absolute/path.png",
            "//unc/path.png",
            "C:\\drive\\secret.png",
            "page\u0000.png",
            "dir/../file.png",
        )
        for (path in unsafe) {
            assertFalse("Expected rejected path: $path", ArchiveValidator.isSafePath(path))
            val error = expectFailure<RenderException> { ArchiveValidator.checkPath(path) }
            assertEquals("UNSAFE_ARCHIVE", error.code)
        }
    }

    @Test
    fun entryReadEnforcesDeclaredAndMaximumBounds() {
        val payload = ByteArray(128) { it.toByte() }
        assertEquals(
            payload.toList(),
            ArchiveValidator.readEntryBytes(ByteArrayInputStream(payload), payload.size.toLong()).toList(),
        )
        val error = expectFailure<RenderException> {
            ArchiveValidator.readEntryBytes(ByteArrayInputStream(payload), 64L)
        }
        assertEquals("UNSAFE_ARCHIVE", error.code)

        val oversized = expectFailure<RenderException> {
            ArchiveValidator.readEntryBytes(ByteArrayInputStream(ByteArray(16)), Long.MAX_VALUE, maxBytes = 8L)
        }
        assertEquals("UNSAFE_ARCHIVE", oversized.code)
    }

    @Test
    fun naturalNameComparatorOrdersPagedImages() {
        val names = listOf("page-10.png", "page-2.png", "page-1.png", "Page-03.PNG")
        assertEquals(
            listOf("page-1.png", "page-2.png", "Page-03.PNG", "page-10.png"),
            names.sortedWith(dev.smolfiddle.locusreader.render.naturalNameComparator),
        )
    }

    @Test
    fun unsupportedArchiveFormatIsRejectedBeforeAnyMetadataWrite() {
        val source = object : dev.smolfiddle.locusreader.source.SeekableSource {
            override fun read(offset: Long, length: Int): ByteArray = ByteArray(0)
            override fun size(): Long = 0L
            override fun close() = Unit
        }
        val error = expectFailure<RenderException> { ArchiveValidator.validate(source, "mobi") }
        assertEquals("UNSUPPORTED_FORMAT", error.code)
    }
}
