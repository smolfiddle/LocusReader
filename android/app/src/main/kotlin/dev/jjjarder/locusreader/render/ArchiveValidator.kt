package dev.jjjarder.locusreader.render

import com.github.junrar.Archive
import com.github.junrar.exception.RarException
import dev.jjjarder.locusreader.source.CacheLimitException
import dev.jjjarder.locusreader.source.SeekableSource
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import org.apache.commons.compress.archivers.zip.ZipFile

/** D33/D65: reject traversal and bombs before any library.db write or page render. */
object ArchiveValidator {
    const val MAX_ENTRIES = 10_000
    const val MAX_UNCOMPRESSED_SIZE = 2L * 1024 * 1024 * 1024
    const val MAX_ENTRY_READ_BYTES = 64L * 1024 * 1024

    /** Returns all validated entry names; renderers filter and order them by format. */
    fun validate(source: SeekableSource, format: String): List<String> =
        try {
            when (format) {
                "cbz", "epub" -> openZip(source).use { validateZip(it) }
                "cbr" -> openRar(source).use { validateRar(it) }
                else -> throw RenderException("Unsupported archive format: $format", "UNSUPPORTED_FORMAT")
            }
        } catch (e: CacheLimitException) {
            // D56/D35: open continues to pageCount, which emits the bounded-cache notice;
            // traversal and bomb rejections (UNSAFE_ARCHIVE) still propagate before any row write.
            emptyList()
        }

    fun validateZip(zip: ZipFile): List<String> {
        val entries = zip.entries
        val names = mutableListOf<String>()
        var total = 0L
        while (entries.hasMoreElements()) {
            val entry = entries.nextElement()
            if (names.size >= MAX_ENTRIES) {
                throw RenderException("Archive exceeds $MAX_ENTRIES entries", "UNSAFE_ARCHIVE")
            }
            checkPath(entry.name)
            val declared = entry.size
            if (declared < 0 || declared > MAX_UNCOMPRESSED_SIZE) {
                throw RenderException("Archive entry has unsafe uncompressed size", "UNSAFE_ARCHIVE")
            }
            total += declared
            if (total > MAX_UNCOMPRESSED_SIZE) {
                throw RenderException("Archive exceeds 2 GB uncompressed", "UNSAFE_ARCHIVE")
            }
            // D10/D33: encrypted ZIP entries are rejected, never decrypted.
            if (entry.generalPurposeBit.usesEncryption()) {
                throw RenderException("Encrypted archives are not supported", "UNSUPPORTED_FORMAT")
            }
            names += entry.name
        }
        return names
    }

    fun validateRar(archive: Archive): List<String> {
        // D10/D33: password-protected RAR is rejected without any decryption attempt.
        if (archive.isPasswordProtected) {
            throw RenderException("Encrypted archives are not supported", "UNSUPPORTED_FORMAT")
        }
        val headers = archive.fileHeaders
        if (headers.size > MAX_ENTRIES) {
            throw RenderException("Archive exceeds $MAX_ENTRIES entries", "UNSAFE_ARCHIVE")
        }
        val names = mutableListOf<String>()
        var total = 0L
        for (header in headers) {
            checkPath(header.fileName)
            val declared = header.fullUnpackSize
            if (header.isUnpSizeUnknown || declared < 0 || declared > MAX_UNCOMPRESSED_SIZE) {
                throw RenderException("Archive entry has unsafe uncompressed size", "UNSAFE_ARCHIVE")
            }
            total += declared
            if (total > MAX_UNCOMPRESSED_SIZE) {
                throw RenderException("Archive exceeds 2 GB uncompressed", "UNSAFE_ARCHIVE")
            }
            if (header.isEncrypted) {
                throw RenderException("Encrypted archives are not supported", "UNSUPPORTED_FORMAT")
            }
            names += header.fileName
        }
        return names
    }

    /** D33: reject absolute names, drive prefixes, NUL bytes, and parent-directory segments. */
    fun isSafePath(name: String): Boolean {
        if (name.isEmpty() || name.indexOf('\u0000') >= 0) return false
        val normalized = name.replace('\\', '/')
        if (normalized.startsWith('/') || normalized.startsWith("//")) return false
        if (normalized.length >= 2 && normalized[1] == ':') return false
        return normalized.split('/').none { it == ".." }
    }

    internal fun checkPath(name: String) {
        if (!isSafePath(name)) {
            throw RenderException("Archive entry path traversal rejected: $name", "UNSAFE_ARCHIVE")
        }
    }

    /** Reads a declared entry size and fails if the stream yields more bytes than declared. */
    internal fun readEntryBytes(
        input: InputStream,
        declaredSize: Long,
        maxBytes: Long = MAX_ENTRY_READ_BYTES,
    ): ByteArray {
        val limit = minOf(declaredSize, maxBytes)
        if (limit > Int.MAX_VALUE - 8) {
            throw RenderException("Archive entry too large to decode", "ENTRY_TOO_LARGE")
        }
        val out = ByteArrayOutputStream(limit.toInt().coerceAtMost(1024 * 1024))
        val buffer = ByteArray(64 * 1024)
        var count = 0L
        while (true) {
            val read = input.read(buffer)
            if (read < 0) break
            count += read
            if (count > limit) {
                throw RenderException("Archive entry exceeds declared size", "UNSAFE_ARCHIVE")
            }
            out.write(buffer, 0, read)
        }
        return out.toByteArray()
    }

    internal fun openRar(source: SeekableSource): Archive {
        awaitArchiveEof(source)
        return try {
            Archive(SourceInputStream(source))
        } catch (e: RarException) {
            throw RenderException("Invalid CBR archive: ${e.message}", "INVALID_ARCHIVE")
        } catch (e: IOException) {
            throw RenderException("Unreadable CBR archive: ${e.message}", "INVALID_ARCHIVE")
        }
    }
}

/** D45/D63: filename order is natural (page2 before page10), case-insensitive. */
internal val naturalNameComparator: Comparator<String> = Comparator { a, b ->
    val left = a.lowercase()
    val right = b.lowercase()
    var i = 0
    var j = 0
    while (i < left.length && j < right.length) {
        val lc = left[i]
        val rc = right[j]
        if (lc.isDigit() && rc.isDigit()) {
            var li = i
            var rj = j
            while (li < left.length && left[li].isDigit()) li++
            while (rj < right.length && right[rj].isDigit()) rj++
            val lNum = left.substring(i, li).trimStart('0')
            val rNum = right.substring(j, rj).trimStart('0')
            val cmp =
                when {
                    lNum.length != rNum.length -> lNum.length.compareTo(rNum.length)
                    else -> lNum.compareTo(rNum)
                }
            if (cmp != 0) return@Comparator cmp
            i = li
            j = rj
        } else {
            val cmp = lc.compareTo(rc)
            if (cmp != 0) return@Comparator cmp
            i++
            j++
        }
    }
    left.length.compareTo(right.length)
}
