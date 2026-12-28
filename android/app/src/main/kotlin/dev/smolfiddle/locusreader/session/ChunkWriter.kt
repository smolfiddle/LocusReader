package dev.smolfiddle.locusreader.session

import dev.smolfiddle.locusreader.source.SourceException
import java.io.Closeable
import java.io.InputStream
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference

/**
 * D6/D57: one bounded daemon worker streams a Tier 3 input into 4 MB session.db rows.
 * Hashing is decoupled from retention: reads continue to EOF after the cap is reached (D57).
 */
class ChunkWriter(
    private val db: SessionDb,
    private val stream: InputStream,
    val capBytes: Long = DEFAULT_CAP_BYTES,
    private val onEof: ((hashHex: String, totalBytes: Long) -> Unit)? = null,
) : Closeable {
    val maxChunk: AtomicLong = AtomicLong(-1L)
    val eof: AtomicBoolean = AtomicBoolean(false)
    val capReached: AtomicBoolean = AtomicBoolean(false)
    val totalBytes: AtomicLong = AtomicLong(0L)
    val failure: AtomicReference<Throwable?> = AtomicReference(null)
    val hashHex: AtomicReference<String?> = AtomicReference(null)

    /** Highest chunk index that fits within capBytes; every higher index is beyond the cap. */
    val maxStoredChunkIndex: Int = if (capBytes <= 0L) -1 else ((capBytes - 1L) / CHUNK_SIZE).toInt()

    private val closed = AtomicBoolean(false)
    private val createdNanos = System.nanoTime()
    /** -1 until the first successful read; D283: the 10 s stall clock starts only then. */
    private val lastProgressNanos = AtomicLong(-1L)
    private val worker = Thread({ runWorker() }, "locus-chunk-writer-${db.sessionId}").apply {
        isDaemon = true
    }

    init {
        register(this)
        worker.start()
    }

    /** D82/D283: 10 s stall after the first successful read; separate initial-connect bound before it. */
    fun checkStall(nowNanos: Long = System.nanoTime()): Boolean {
        if (eof.get() || closed.get() || failure.get() != null) return false
        val lastRead = lastProgressNanos.get()
        val timedOut = if (lastRead < 0L) {
            nowNanos - createdNanos >= INITIAL_CONNECT_TIMEOUT_NANOS
        } else {
            nowNanos - lastRead >= STALL_TIMEOUT_NANOS
        }
        if (!timedOut) return false
        val interrupted = SourceException("stream interrupted", "STREAM_INTERRUPTED")
        if (failure.compareAndSet(null, interrupted)) {
            runCatching { stream.close() }
            db.signalUpdate()
        }
        return true
    }

    override fun close() {
        if (closed.compareAndSet(false, true)) {
            runCatching { stream.close() }
            unregister(this)
            db.signalUpdate()
        }
    }

    private fun runWorker() {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(CHUNK_SIZE)
        var index = 0
        var storedBytes = 0L
        try {
            while (!closed.get() && failure.get() == null) {
                var filled = 0
                while (filled < buffer.size && !closed.get()) {
                    val n = stream.read(buffer, filled, buffer.size - filled)
                    if (n < 0) break
                    if (n == 0) {
                        Thread.yield()
                        continue
                    }
                    filled += n
                    lastProgressNanos.set(System.nanoTime())
                    if (checkStall()) return
                }
                if (closed.get()) return
                if (filled == 0) break

                digest.update(buffer, 0, filled)
                totalBytes.addAndGet(filled.toLong())

                if (index <= maxStoredChunkIndex && storedBytes + filled <= capBytes) {
                    db.writeChunk(index, buffer.copyOf(filled))
                    storedBytes += filled
                    maxChunk.updateAndGet { prev -> maxOf(prev, index.toLong()) }
                } else if (capReached.compareAndSet(false, true)) {
                    // D35/D57: stop retaining bytes at the cap but keep hashing to EOF.
                    db.signalUpdate()
                }
                index++
                db.signalUpdate()
                if (checkStall()) return
            }
            if (!closed.get() && failure.get() == null) {
                val hex = digest.digest().toHex()
                hashHex.set(hex)
                eof.set(true)
                db.signalUpdate()
                onEof?.invoke(hex, totalBytes.get())
            }
        } catch (t: Throwable) {
            if (!closed.get()) {
                failure.compareAndSet(null, t)
                db.signalUpdate()
            }
        } finally {
            unregister(this)
        }
    }

    companion object {
        const val CHUNK_SIZE: Int = SessionDb.CHUNK_SIZE
        const val DEFAULT_CAP_BYTES: Long = 256L * 1024L * 1024L
        const val STALL_TIMEOUT_NANOS: Long = 10_000L * 1_000_000L
        /** D283: separate bound for a non-seekable source that never delivers its first byte. */
        const val INITIAL_CONNECT_TIMEOUT_NANOS: Long = 30_000L * 1_000_000L
        private const val WATCHDOG_INTERVAL_MS: Long = 1_000L

        private val activeWriters = ConcurrentHashMap.newKeySet<ChunkWriter>()
        @Volatile
        private var watchdog: ScheduledExecutorService? = null

        private fun register(writer: ChunkWriter) {
            activeWriters.add(writer)
            synchronized(this) {
                if (watchdog == null) {
                    watchdog = Executors.newSingleThreadScheduledExecutor { runnable ->
                        Thread(runnable, "locus-writer-watchdog").apply { isDaemon = true }
                    }.also {
                        it.scheduleAtFixedRate(
                            { activeWriters.forEach { writer -> writer.checkStall() } },
                            WATCHDOG_INTERVAL_MS,
                            WATCHDOG_INTERVAL_MS,
                            TimeUnit.MILLISECONDS,
                        )
                    }
                }
            }
        }

        private fun unregister(writer: ChunkWriter) {
            activeWriters.remove(writer)
        }

        private val HEX = "0123456789abcdef".toCharArray()

        private fun ByteArray.toHex(): String {
            val chars = CharArray(size * 2)
            for (i in indices) {
                val v = this[i].toInt() and 0xff
                chars[i * 2] = HEX[v ushr 4]
                chars[i * 2 + 1] = HEX[v and 0x0f]
            }
            return String(chars)
        }
    }
}
