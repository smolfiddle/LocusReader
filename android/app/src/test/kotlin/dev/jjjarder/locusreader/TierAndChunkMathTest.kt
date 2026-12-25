package dev.jjjarder.locusreader

import dev.jjjarder.locusreader.session.ChunkWriter
import dev.jjjarder.locusreader.session.SessionDb
import dev.jjjarder.locusreader.source.SeekableSource
import dev.jjjarder.locusreader.source.SourceTier
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.File

/** D4/D6/D9/D57/D73: tier precedence, chunk indexing, and hash-to-EOF invariants (AC-8/9). */
class TierAndChunkMathTest {
    private class BytesSource(private val bytes: ByteArray) : SeekableSource {
        override fun read(offset: Long, length: Int): ByteArray =
            bytes.copyOfRange(offset.toInt(), minOf(bytes.size, offset.toInt() + length))

        override fun size(): Long = bytes.size.toLong()
        override fun close() = Unit
    }

    @Test
    fun tierPrecedenceFollowsD73Order() {
        // D73: seekable descriptor without tree grant, seekable child under grant, stream.
        assertEquals(listOf(SourceTier.DIRECT, SourceTier.PERSISTENT, SourceTier.CHUNKED), SourceTier.values().toList())
        assertEquals(3, SourceTier.values().size)
    }

    @Test
    fun frozenChannelMethodNamesMatchContract() {
        assertEquals("locus/bridge", LocusChannel.NAME)
        assertEquals("locus/EpubView", LocusChannel.EPUB_VIEW_TYPE)
        assertEquals("open", LocusChannel.Method.OPEN)
        assertEquals("getPage", LocusChannel.Method.GET_PAGE)
        assertEquals("enabledFormats", LocusChannel.Method.ENABLED_FORMATS)
        assertEquals("setBannerDismissed", LocusChannel.Method.SET_BANNER_DISMISSED)
        assertEquals("sessionId", LocusChannel.Result.SESSION_ID)
        assertEquals("hash", LocusChannel.Result.HASH)
    }

    @Test
    fun chunkSizeAndDefaultCapMatchSpec() {
        // PT-4/D6/D9: 4 MB chunks and a 256 MB default session cache cap.
        assertEquals(4 * 1024 * 1024, SessionDb.CHUNK_SIZE)
        assertEquals(SessionDb.CHUNK_SIZE, ChunkWriter.CHUNK_SIZE)
        assertEquals(256L * 1024 * 1024, ChunkWriter.DEFAULT_CAP_BYTES)
        assertEquals(64L, ChunkWriter.DEFAULT_CAP_BYTES / ChunkWriter.CHUNK_SIZE)
        assertEquals("session_", SessionDb.FILE_PREFIX)
        assertEquals(".db", SessionDb.FILE_SUFFIX)
    }

    @Test
    fun chunkIndexMathCoversBoundaries() {
        val size = ChunkWriter.CHUNK_SIZE
        assertEquals(0, LocusSpecMath.chunkIndexFor(0L, size))
        assertEquals(0, LocusSpecMath.chunkIndexFor(size - 1L, size))
        assertEquals(1, LocusSpecMath.chunkIndexFor(size.toLong(), size))
        assertEquals(2, LocusSpecMath.chunkIndexFor(2L * size + 1L, size))
        assertEquals(64, LocusSpecMath.chunkIndexFor(ChunkWriter.DEFAULT_CAP_BYTES, size))
    }

    @Test
    fun capRetainsAtMost64ChunksAndHashingContinuesToEof() {
        val capBytes = ChunkWriter.DEFAULT_CAP_BYTES
        val size = ChunkWriter.CHUNK_SIZE
        assertEquals(63, LocusSpecMath.maxStoredChunkIndex(capBytes, size))
        assertEquals(0, LocusSpecMath.maxStoredChunkIndex(size.toLong(), size))
        assertEquals(1, LocusSpecMath.maxStoredChunkIndex(size.toLong() + 1L, size))
        assertEquals(-1, LocusSpecMath.maxStoredChunkIndex(0L, size))
        assertEquals(64, LocusSpecMath.maxStoredChunkIndex(capBytes + 1L, size))

        // AC-8/AC-9/D57: a scaled cap retains only complete in-cap chunks while the digest
        // still covers every byte through EOF.
        val content = ByteArray((2 * size) + 137) { (it % 251).toByte() }
        val report = LocusSpecMath.streamChunks(content, size, capBytes = (size + 1).toLong())
        assertEquals(listOf(0), report.retainedChunks)
        assertEquals(content.size.toLong(), report.totalBytes)
        assertEquals(LocusSpecMath.sha256Hex(content), report.hashHex)
    }

    @Test
    fun sessionFileNamingAndLocatorClampingArePureJvm() {
        assertEquals("abc", SessionDb.sessionIdOf(File("session_abc.db")))
        assertNull(SessionDb.sessionIdOf(File("library.db")))
        assertNull(SessionDb.sessionIdOf(File("session_.db")))

        val renderer = FakePageRenderer(pageCount = 3)
        assertEquals(2, renderer.pageForLocator(BytesSource(ByteArray(0)), "page:99"))
        assertEquals(0, renderer.pageForLocator(BytesSource(ByteArray(0)), "chapter-one"))
        assertEquals(1, renderer.pageForLocator(BytesSource(ByteArray(0)), "1"))
        assertEquals(0, renderer.pageForLocator(BytesSource(ByteArray(0)), null))
        assertEquals(0, renderer.pageForLocator(BytesSource(ByteArray(0)), "0"))
    }

    private class FakePageRenderer(private val pageCount: Int) : dev.jjjarder.locusreader.render.PageRenderer {
        override fun pageCount(source: SeekableSource): Int = pageCount
        override fun render(source: SeekableSource, index: Int): dev.jjjarder.locusreader.render.RenderedPage =
            dev.jjjarder.locusreader.render.RenderedPage("text", "", 0, 0, index.toString(), 0.0)

        override fun toc(source: SeekableSource): List<Pair<String, String>> = emptyList()
    }
}
