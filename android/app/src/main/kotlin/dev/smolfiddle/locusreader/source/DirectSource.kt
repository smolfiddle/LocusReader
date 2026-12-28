package dev.smolfiddle.locusreader.source

import android.content.ContentResolver
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import java.io.IOException
import java.util.concurrent.atomic.AtomicBoolean

/**
 * D4/D73: Tier 1, a seekable read-only descriptor with no tree grant.
 * D2: pread never mutates the source descriptor position or file bytes.
 */
class DirectSource internal constructor(val pfd: ParcelFileDescriptor) : SeekableSource {
    private val fd = pfd.fileDescriptor
    private val closed = AtomicBoolean(false)

    companion object {
        fun open(uri: Uri, resolver: ContentResolver): DirectSource {
            // D32: mode "r" is the only permitted open mode.
            val pfd = try {
                resolver.openFileDescriptor(uri, "r")
            } catch (e: IOException) {
                throw SourceException("cannot open descriptor: ${e.message}", "OPEN_FAILED")
            } catch (e: SecurityException) {
                throw SourceException("descriptor permission denied: ${e.message}", "GRANT_MISSING")
            } ?: throw SourceException("provider returned no descriptor", "OPEN_FAILED")
            return try {
                wrap(pfd)
            } catch (t: Throwable) {
                runCatching { pfd.close() }
                throw t
            }
        }

        internal fun wrap(pfd: ParcelFileDescriptor): DirectSource {
            // D4/D93: seekability probe; a non-seekable provider descriptor raises ErrnoException.
            try {
                Os.lseek(pfd.fileDescriptor, 0, OsConstants.SEEK_CUR)
            } catch (e: ErrnoException) {
                throw SourceException("descriptor is not seekable (${e.errno})", "NOT_SEEKABLE")
            }
            return DirectSource(pfd)
        }
    }

    override fun read(offset: Long, length: Int): ByteArray {
        if (closed.get()) throw SourceException("source closed", "CLOSED")
        if (offset < 0 || length < 0) throw SourceException("invalid read range", "INVALID_RANGE")
        if (length == 0) return ByteArray(0)
        val out = ByteArray(length)
        var done = 0
        while (done < length) {
            val n = try {
                Os.pread(fd, out, done, length - done, offset + done)
            } catch (e: ErrnoException) {
                throw SourceException("pread failed (${e.errno})", "READ_FAILED")
            }
            if (n <= 0) break
            done += n
        }
        return if (done == length) out else out.copyOf(done)
    }

    override fun size(): Long = try {
        Os.fstat(fd).st_size
    } catch (e: ErrnoException) {
        throw SourceException("fstat failed (${e.errno})", "STAT_FAILED")
    }

    override fun close() {
        if (closed.compareAndSet(false, true)) {
            runCatching { pfd.close() }
        }
    }
}
