package dev.smolfiddle.locusreader.session

import dev.smolfiddle.locusreader.source.CacheLimitException
import dev.smolfiddle.locusreader.source.SeekableSource
import dev.smolfiddle.locusreader.source.SourceException
import java.util.concurrent.atomic.AtomicBoolean

/**
 * D4/D6: Tier 3 SeekableSource backed by session.db; parsers never see the stream.
 * D77/D82: in-cap waits end on the chunk or the 10 s stall abort; beyond-cap waits end after 5 s.
 */
class ChunkResolver(
    val db: SessionDb,
    val writer: ChunkWriter,
    private val closer: () -> Unit = {},
) : SeekableSource {
    val sessionId: String get() = db.sessionId
    val capReached: AtomicBoolean get() = writer.capReached

    private val closed = AtomicBoolean(false)

    /** Known stream length, which reaches the full byte count at EOF even past the storage cap (D57). */
    override fun size(): Long {
        if (closed.get()) throw SourceException("source closed", "CLOSED")
        return writer.totalBytes.get()
    }

    /** D282: true when the underlying stream has reached EOF. */
    val eofReached: Boolean get() = writer.eof.get()

    /**
     * D282: wait for chunk 0 or EOF before a magic probe reads [size] or a prefix. Bounded by the
     * writer's initial-connect timeout and stall checks; never closes the writer or deletes session.db.
     */
    fun awaitFirstChunkOrEof() = waitUntil { writer.maxChunk.get() >= 0L || writer.eof.get() }

    /** D56/D57: wait for EOF so ZIP tail-central-directory probing sees the complete file. */
    fun awaitEof() = waitUntil { writer.eof.get() }

    private fun waitUntil(ready: () -> Boolean) {
        val deadlineNanos = System.nanoTime() + ChunkWriter.INITIAL_CONNECT_TIMEOUT_NANOS
        while (!closed.get() && !ready()) {
            writer.checkStall()
            if (writer.failure.get() != null) return
            val remainingNanos = deadlineNanos - System.nanoTime()
            if (remainingNanos <= 0L) return
            db.awaitUpdate(minOf(remainingNanos / 1_000_000L, 100L).coerceAtLeast(1L))
        }
    }

    override fun read(offset: Long, length: Int): ByteArray {
        if (closed.get()) throw SourceException("source closed", "CLOSED")
        if (offset < 0 || length < 0) throw SourceException("invalid read range", "INVALID_RANGE")
        if (length == 0) return ByteArray(0)

        val out = ByteArray(length)
        var written = 0
        var pos = offset
        while (written < length) {
            if (writer.eof.get() && pos >= writer.totalBytes.get()) break
            val chunk = obtainChunk((pos / ChunkWriter.CHUNK_SIZE).toInt())
            if (chunk.isEmpty()) break
            val inChunk = (pos % ChunkWriter.CHUNK_SIZE).toInt()
            if (inChunk >= chunk.size) break
            val take = minOf(chunk.size - inChunk, length - written)
            System.arraycopy(chunk, inChunk, out, written, take)
            written += take
            pos += take
        }
        return if (written == length) out else out.copyOf(written)
    }

    private fun obtainChunk(index: Int): ByteArray {
        db.readChunk(index)?.let { if (it.isNotEmpty()) return it }

        val inCap = index <= writer.maxStoredChunkIndex
        val timeoutMs = if (inCap) IN_CAP_TIMEOUT_MS else BEYOND_CAP_TIMEOUT_MS
        val deadlineNanos = System.nanoTime() + timeoutMs * 1_000_000L

        fun abort(): Nothing {
            throw if (inCap) {
                SourceException("stream interrupted", "STREAM_INTERRUPTED")
            } else {
                CacheLimitException("page beyond cache cap")
            }
        }

        while (true) {
            if (closed.get()) throw SourceException("source closed", "CLOSED")
            writer.checkStall()
            if (writer.failure.get() != null || writer.eof.get()) abort()
            db.readChunk(index)?.let { if (it.isNotEmpty()) return it }

            val remainingNanos = deadlineNanos - System.nanoTime()
            if (remainingNanos <= 0L) abort()
            db.awaitUpdate(minOf(remainingNanos / 1_000_000L, 100L).coerceAtLeast(1L))
        }
    }

    override fun close() {
        if (closed.compareAndSet(false, true)) {
            writer.close()
            db.delete()
            db.signalUpdate()
            closer()
        }
    }

    companion object {
        private const val IN_CAP_TIMEOUT_MS: Long = 10_000L
        private const val BEYOND_CAP_TIMEOUT_MS: Long = 5_000L
    }
}
