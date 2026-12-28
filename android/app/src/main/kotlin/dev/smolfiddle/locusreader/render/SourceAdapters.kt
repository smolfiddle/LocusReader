package dev.smolfiddle.locusreader.render

import dev.smolfiddle.locusreader.session.ChunkResolver
import dev.smolfiddle.locusreader.source.CacheLimitException
import dev.smolfiddle.locusreader.source.SeekableSource
import dev.smolfiddle.locusreader.source.SourceException
import java.io.IOException
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.channels.NonWritableChannelException
import java.nio.channels.SeekableByteChannel
import java.util.Locale
import org.apache.commons.compress.archivers.zip.ZipArchiveEntry
import org.apache.commons.compress.archivers.zip.ZipFile

/** D32: read-only channel; write/truncate fail so no book-byte write path can exist. */
internal class SourceByteChannel(private val source: SeekableSource) : SeekableByteChannel {
    private var offset = 0L
    private var open = true

    override fun read(dst: ByteBuffer): Int {
        check(open) { "channel closed" }
        if (!dst.hasRemaining()) return 0
        val end = source.size()
        if (offset >= end) return -1
        val length = minOf(dst.remaining().toLong(), end - offset, MAX_SINGLE_READ).toInt()
        val bytes = source.read(offset, length)
        if (bytes.isEmpty()) return -1
        dst.put(bytes)
        offset += bytes.size
        return bytes.size
    }

    override fun write(src: ByteBuffer): Int = throw NonWritableChannelException()

    override fun position(): Long = offset

    override fun position(newPosition: Long): SeekableByteChannel {
        check(open) { "channel closed" }
        require(newPosition >= 0) { "negative position" }
        offset = minOf(newPosition, source.size())
        return this
    }

    override fun size(): Long = source.size()

    override fun truncate(size: Long): SeekableByteChannel = throw NonWritableChannelException()

    override fun isOpen(): Boolean = open

    override fun close() {
        // D5: the session owns SeekableSource lifetime, not the parser's channel adapter.
        open = false
    }

    private companion object {
        const val MAX_SINGLE_READ = 8L * 1024 * 1024
    }
}

/** D39/D62: Junrar requires an InputStream; reads stay on SeekableSource with no copied file. */
internal class SourceInputStream(private val source: SeekableSource) : InputStream() {
    private var offset = 0L
    private var closed = false
    private val single = ByteArray(1)

    override fun read(): Int {
        if (read(single, 0, 1) < 0) return -1
        return single[0].toInt() and 0xFF
    }

    override fun read(b: ByteArray, off: Int, len: Int): Int {
        check(!closed) { "stream closed" }
        if (off < 0 || len < 0 || off + len > b.size) throw IndexOutOfBoundsException()
        if (len == 0) return 0
        val remaining = source.size() - offset
        if (remaining <= 0) return -1
        val length = minOf(len.toLong(), remaining, MAX_SINGLE_READ).toInt()
        val bytes = source.read(offset, length)
        if (bytes.isEmpty()) return -1
        System.arraycopy(bytes, 0, b, off, bytes.size)
        offset += bytes.size
        return bytes.size
    }

    override fun skip(n: Long): Long {
        if (n <= 0) return 0
        val skipped = minOf(n, (source.size() - offset).coerceAtLeast(0))
        offset += skipped
        return skipped
    }

    override fun available(): Int =
        (source.size() - offset).coerceIn(0, Int.MAX_VALUE.toLong()).toInt()

    override fun close() {
        // D5: session owns SeekableSource lifetime; Junrar closes this adapter only.
        closed = true
    }

    private companion object {
        const val MAX_SINGLE_READ = 8L * 1024 * 1024
    }
}

/**
 * D63/D80: commons-compress 1.28.0 names the builder setter setSeekableByteChannel;
 * 1.29.0 renamed it setChannel. Keep the pinned-dependency call compiling without a dep bump.
 */
internal fun ZipFile.Builder.setChannel(channel: SeekableByteChannel): ZipFile.Builder =
    setSeekableByteChannel(channel)

/**
 * D56/D35/D82: a sequential Tier 3 archive needs its final central directory, so parsing
 * waits for writer EOF to make size() final; a stalled writer aborts on the 10 s in-cap bound.
 * Cap-before-EOF leaves tail bytes unretained, so callers must surface a bounded-cache notice.
 */
internal fun awaitArchiveEof(source: SeekableSource) {
    val resolver = source as? ChunkResolver ?: return
    val writer = resolver.writer
    while (!writer.eof.get()) {
        writer.checkStall()
        if (writer.failure.get() != null) {
            throw SourceException("stream interrupted", "STREAM_INTERRUPTED")
        }
        if (!resolver.db.file.exists()) throw SourceException("source closed", "CLOSED")
        resolver.db.awaitUpdate(100L)
    }
    throwIfCapReached(source)
}

internal fun throwIfCapReached(source: SeekableSource) {
    if ((source as? ChunkResolver)?.capReached?.get() == true) {
        throw CacheLimitException("page beyond cache cap")
    }
}

internal fun openZip(source: SeekableSource): ZipFile {
    awaitArchiveEof(source)
    return try {
        ZipFile.builder().setChannel(SourceByteChannel(source)).get()
    } catch (e: IOException) {
        if ((source as? ChunkResolver)?.capReached?.get() == true) {
            throw CacheLimitException("page beyond cache cap")
        }
        throw RenderException("Invalid ZIP archive", "INVALID_ARCHIVE")
    }
}

/** D240/D241/D261: case-insensitive normalized ZIP entry index over validated entries. */
internal class EpubEntryIndex internal constructor(
    private val records: Map<String, ZipEntryRef>,
) {
    val paths: List<String> = records.values.map { it.path }

    constructor(zip: ZipFile) : this(build(zip))

    fun resolve(path: String): ZipEntryRef? =
        records[normalizeEpubPath(path).lowercase(Locale.ROOT)]

    fun canonical(path: String): String? = resolve(path)?.path

    fun contains(path: String): Boolean = resolve(path) != null

    companion object {
        internal fun build(zip: ZipFile): Map<String, ZipEntryRef> {
            val built = LinkedHashMap<String, ZipEntryRef>()
            for (name in ArchiveValidator.validateZip(zip)) {
                val path = normalizeEpubPath(name)
                val key = path.lowercase(Locale.ROOT)
                if (!built.containsKey(key)) built[key] = ZipEntryRef(path, zip.getEntry(name))
            }
            return built
        }
    }
}

internal val EMPTY_EPUB_ENTRY_INDEX: EpubEntryIndex = EpubEntryIndex(emptyMap())

internal data class ZipEntryRef(val path: String, val entry: ZipArchiveEntry)
