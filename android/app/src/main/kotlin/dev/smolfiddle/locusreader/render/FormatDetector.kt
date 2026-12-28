package dev.smolfiddle.locusreader.render

import dev.smolfiddle.locusreader.session.ChunkResolver
import dev.smolfiddle.locusreader.source.SeekableSource
import java.io.ByteArrayOutputStream
import java.util.Locale
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/**
 * D17/D58/D191/D222: claim map, stored-format fallback, and read-only magic sniffing over
 * [SeekableSource]. Sniffing never decrypts, never writes disk, and never closes the caller's
 * source (D5/D10/D32/D197).
 */
object FormatDetector {
    const val UNSUPPORTED = "unsupported"

    /** D197: AZW3 magic is recognized only to refuse it; never passed to a renderer or decryptor. */
    const val AZW3 = "azw3"

    const val GRANT_MISSING_CODE = "GRANT_MISSING"
    const val UNSUPPORTED_FORMAT_CODE = "UNSUPPORTED_FORMAT"

    /** AC-294/AC-295/AC-244: stages of the §3.14.5 reopen resolution chain, in order. */
    enum class Stage { GRANT, MIME_OR_NAME, STORED_FORMAT, MAGIC_SNIFF, POLICY }

    /** Fixed codes only; no URIs, names, paths, or book-derived text (D44). */
    enum class Reason { NONE, GRANT_MISSING, DISABLED, DRM, AZW3, UNKNOWN }

    data class Resolution(
        val format: String? = null,
        val errorCode: String? = null,
        val stage: Stage,
        val reason: Reason = Reason.NONE,
    ) {
        val isRefusal: Boolean get() = errorCode != null
    }

    private const val IMAGE_FOLDER = "image_folder"
    private const val HEAD_BYTES = 8 * 1024
    private const val ZIP64_LOCATOR_BYTES = 20
    private const val ZIP64_EOCD_BYTES = 56
    private const val MAX_EOCD_TAIL = 65_557
    private const val MAX_CENTRAL_DIR_BYTES = 4 * 1024 * 1024
    private const val MAX_ZIP_ENTRIES = 10_000
    private const val MAX_COMPRESSED_ENTRY = 1024 * 1024
    private const val MAX_CONTAINER_BYTES = 64 * 1024
    private const val MAX_OPF_PREFIX_BYTES = 8 * 1024

    private val CANONICAL_FORMATS = setOf(
        "epub", "pdf", "cbz", "cbr", "txt", "html", "markdown", IMAGE_FOLDER,
    )

    /** D17/D45/D58: maps the static manifest claims and tree grants to the P0 format set. */
    fun detect(mime: String?, name: String?): String = detect(mime, name, null, null)

    /**
     * AC-242/AC-243/AC-295: MIME or extension, then stored `books.format`, then read-only magic
     * sniffing. Returns [UNSUPPORTED] for unknown or refused content, including AZW3.
     */
    fun detect(
        mime: String?,
        name: String?,
        storedFormat: String? = null,
        source: SeekableSource? = null,
    ): String = resolve(
        grantAvailable = true,
        mime = mime,
        name = name,
        storedFormat = storedFormat,
        source = source,
    ).format ?: UNSUPPORTED

    /**
     * D191/D222/AC-244/AC-294/AC-295: §3.14.5 precedence — grantability before MIME/extension,
     * then stored `books.format`, then read-only magic sniffing, then disabled-format or DRM
     * refusal, then `UNSUPPORTED_FORMAT`. Callers must check grantability before opening [source].
     */
    fun resolve(
        grantAvailable: Boolean,
        mime: String?,
        name: String?,
        storedFormat: String? = null,
        source: SeekableSource? = null,
        enabled: (String) -> Boolean = { true },
        drmProtected: (String) -> Boolean = { false },
    ): Resolution = resolve({ grantAvailable }, mime, name, storedFormat, source, enabled, drmProtected)

    /** Lazy-grant variant for callers whose permission check is expensive. */
    fun resolve(
        grantAvailable: () -> Boolean,
        mime: String?,
        name: String?,
        storedFormat: String? = null,
        source: SeekableSource? = null,
        enabled: (String) -> Boolean = { true },
        drmProtected: (String) -> Boolean = { false },
    ): Resolution {
        if (!grantAvailable()) {
            return Resolution(errorCode = GRANT_MISSING_CODE, stage = Stage.GRANT, reason = Reason.GRANT_MISSING)
        }

        val byClaim = detectByClaim(mime, name)
        if (byClaim != UNSUPPORTED) return policy(byClaim, Stage.MIME_OR_NAME, enabled, drmProtected)

        val byStored = normalizeStoredFormat(storedFormat)
        if (byStored == AZW3) {
            return Resolution(errorCode = UNSUPPORTED_FORMAT_CODE, stage = Stage.STORED_FORMAT, reason = Reason.AZW3)
        }
        if (byStored != null) return policy(byStored, Stage.STORED_FORMAT, enabled, drmProtected)

        if (source != null) {
            return when (val byMagic = sniff(source)) {
                AZW3 -> Resolution(errorCode = UNSUPPORTED_FORMAT_CODE, stage = Stage.MAGIC_SNIFF, reason = Reason.AZW3)
                UNSUPPORTED -> Resolution(errorCode = UNSUPPORTED_FORMAT_CODE, stage = Stage.POLICY, reason = Reason.UNKNOWN)
                else -> policy(byMagic, Stage.MAGIC_SNIFF, enabled, drmProtected)
            }
        }
        return Resolution(errorCode = UNSUPPORTED_FORMAT_CODE, stage = Stage.POLICY, reason = Reason.UNKNOWN)
    }

    /**
     * D282: non-closing magic probe over an already-open source. Maps [UNSUPPORTED] to null so
     * claim-based detection (`detect(mime, name, storedFormat, null)`) can run; never opens a
     * throwaway Tier-3 stream, never closes the source, and never deletes session.db (D2/D5/D6).
     */
    fun probe(source: SeekableSource): String? = sniff(source).takeIf { it != UNSUPPORTED }

    /** AC-243: read-only magic sniffing; returns a P0 format, [AZW3], or [UNSUPPORTED]. */
    fun sniff(source: SeekableSource): String = try {
        val first = sniffOnce(source)
        // D56/D282: a ZIP's central directory is at the tail; before EOF a >4 MB Tier 3
        // EPUB cannot be told from a CBZ on the first chunk alone.
        if (first == "cbz" && source is ChunkResolver && !source.eofReached) {
            source.awaitEof()
            sniffOnce(source)
        } else {
            first
        }
    } catch (e: Exception) {
        // Fail closed on unreadable/partial sources; never emit book-derived exception text (D44).
        UNSUPPORTED
    }

    private fun sniffOnce(source: SeekableSource): String {
        // D282: a Tier 3 source has no stable size until chunk 0 is written or the stream ends.
        if (source is ChunkResolver) source.awaitFirstChunkOrEof()
        return try {
            val size = source.size()
            if (size <= 0L) return UNSUPPORTED
            val head = readPrefix(source, size, HEAD_BYTES)
            when {
                head.toString(Charsets.US_ASCII).startsWith("%PDF-") -> "pdf"
                isRar(head) -> "cbr"
                isAzw3(head, size) -> AZW3
                head.size >= 4 && head[0] == 'P'.code.toByte() && head[1] == 'K'.code.toByte() &&
                    head[2] == 0x03.toByte() && head[3] == 0x04.toByte() ->
                    if (isEpubZip(source, size)) "epub" else "cbz"
                else -> sniffText(head)
            }
        } catch (e: Exception) {
            // Fail closed on unreadable/partial sources; never emit book-derived exception text (D44).
            UNSUPPORTED
        }
    }

    private fun policy(
        format: String,
        resolvedStage: Stage,
        enabled: (String) -> Boolean,
        drmProtected: (String) -> Boolean,
    ): Resolution {
        // D58: image folders enter through a granted tree URI, not the VIEW toggle set.
        if (format != IMAGE_FOLDER && !enabled(format)) {
            return Resolution(errorCode = UNSUPPORTED_FORMAT_CODE, stage = Stage.POLICY, reason = Reason.DISABLED)
        }
        if (format != IMAGE_FOLDER && drmProtected(format)) {
            return Resolution(errorCode = UNSUPPORTED_FORMAT_CODE, stage = Stage.POLICY, reason = Reason.DRM)
        }
        return Resolution(format = format, stage = resolvedStage)
    }

    private fun detectByClaim(mime: String?, name: String?): String {
        val cleanMime = mime?.substringBefore(';')?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }
        val cleanName = name?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }

        // D45/D61: only an explicit directory MIME or tree-root name implies an image folder;
        // blank MIME and name are an unsupported intent, not a folder grant (D17/D45).
        if (isDirectoryMime(cleanMime) || cleanName?.endsWith('/') == true) {
            return IMAGE_FOLDER
        }

        val byMime =
            when (cleanMime) {
                "application/epub+zip" -> "epub"
                "application/pdf" -> "pdf"
                "application/vnd.comicbook+zip", "application/x-cbz" -> "cbz"
                "application/vnd.comicbook-rar", "application/x-cbr" -> "cbr"
                "text/plain" -> "txt"
                "text/html", "application/xhtml+xml" -> "html"
                "text/markdown", "text/x-markdown", "application/x-markdown" -> "markdown"
                else -> UNSUPPORTED
            }
        if (byMime != UNSUPPORTED) return byMime

        // Providers often label .cbz/.cbr as application/zip or application/octet-stream.
        return detectByExtension(cleanName)
    }

    private fun isDirectoryMime(mime: String?): Boolean =
        mime == "inode/directory" ||
            mime == "application/x-directory" ||
            mime == "application/vnd.android.document" ||
            mime == "application/vnd.android.tree" ||
            mime == "application/vnd.android.tree-uri" ||
            mime == "vnd.android.document/directory" ||
            mime == "text/directory"

    private fun detectByExtension(name: String?): String {
        if (name.isNullOrEmpty()) return UNSUPPORTED
        val file = name.substringAfterLast('/').substringBefore('?').substringBefore('#')
        val dot = file.lastIndexOf('.')
        if (dot < 0 || dot == file.lastIndex) return UNSUPPORTED
        return when (file.substring(dot + 1)) {
            "epub" -> "epub"
            "pdf" -> "pdf"
            "cbz" -> "cbz"
            "cbr" -> "cbr"
            "txt", "text" -> "txt"
            "html", "htm", "xhtml" -> "html"
            "md", "markdown", "mdown" -> "markdown"
            else -> UNSUPPORTED
        }
    }

    private fun normalizeStoredFormat(value: String?): String? {
        val clean = value?.trim()?.lowercase()?.takeIf { it.isNotEmpty() } ?: return null
        if (clean == AZW3) return AZW3
        if (clean in CANONICAL_FORMATS) return clean
        return detectByClaim(if (clean.contains('/')) clean else null, clean).takeIf { it != UNSUPPORTED }
    }

    /** RAR4 `Rar!\x1A\x07\x00` and RAR5 `Rar!\x1A\x07\x01\x00`; no archive parsing or decryption. */
    private fun isRar(head: ByteArray): Boolean =
        head.size >= 7 &&
            head[0] == 'R'.code.toByte() &&
            head[1] == 'a'.code.toByte() &&
            head[2] == 'r'.code.toByte() &&
            head[3] == '!'.code.toByte() &&
            head[4] == 0x1A.toByte() &&
            head[5] == 0x07.toByte() &&
            (head[6] == 0x00.toByte() || (head.size >= 8 && head[6] == 0x01.toByte() && head[7] == 0x00.toByte()))

    /** Palm/Mobi header identifier at bytes 60..67; AZW3 encryption is never touched. */
    private fun isAzw3(head: ByteArray, size: Long): Boolean {
        if (size < 68 || head.size < 68) return false
        for (i in 0 until 8) {
            val expected = "BOOKMOBI"[i].code.toByte()
            if (head[60 + i] != expected) return false
        }
        return true
    }

    private fun sniffText(head: ByteArray): String {
        val text = decodeTextPrefix(head)
        val trimmed = text.trimStart('\uFEFF', ' ', '\t', '\r', '\n')
        val lower = trimmed.lowercase(Locale.ROOT)
        if (
            lower.startsWith("<!doctype html") ||
            lower.startsWith("<html") ||
            lower.startsWith("<head") ||
            lower.startsWith("<body") ||
            lower.startsWith("<title") ||
            (lower.startsWith("<?xml") && "<html" in lower)
        ) {
            return "html"
        }
        if (lower.startsWith("<?xml")) return UNSUPPORTED
        if (text.any { it.code < 0x20 && it !in "\t\n\r\u000C\u000B" }) return UNSUPPORTED
        return "txt"
    }

    private fun decodeTextPrefix(head: ByteArray): String = when {
        head.size >= 2 && head[0] == 0xFF.toByte() && head[1] == 0xFE.toByte() ->
            String(head, 2, head.size - 2, Charsets.UTF_16LE)
        head.size >= 2 && head[0] == 0xFE.toByte() && head[1] == 0xFF.toByte() ->
            String(head, 2, head.size - 2, Charsets.UTF_16BE)
        head.size >= 3 && head[0] == 0xEF.toByte() && head[1] == 0xBB.toByte() && head[2] == 0xBF.toByte() ->
            String(head, 3, head.size - 3, Charsets.UTF_8)
        else -> {
            val sample = head.copyOf(minOf(head.size, 512))
            val oddNulls = (1 until sample.size step 2).count { sample[it] == 0.toByte() }
            val evenNulls = (0 until sample.size step 2).count { sample[it] == 0.toByte() }
            when {
                oddNulls > 4 && oddNulls >= evenNulls * 3 -> String(sample, Charsets.UTF_16LE)
                evenNulls > 4 && evenNulls >= oddNulls * 3 -> String(sample, Charsets.UTF_16BE)
                else -> String(head, Charsets.UTF_8)
            }
        }
    }

    /**
     * AC-243: distinguishes EPUB from a plain CBZ with `PK\x03\x04` by checking the central
     * directory for `META-INF/container.xml`, its `rootfile full-path` pointing to an OPF entry,
     * and `<package` in that OPF. Reads only bounded header, tail, and two entry prefixes.
     */
    private fun isEpubZip(source: SeekableSource, size: Long): Boolean {
        val eocd = locateEocd(source, size) ?: return false
        val directory = readZip64Directory(source, size, eocd) ?: classicDirectory(eocd) ?: return false
        val count = directory.count
        val cdSize = directory.size
        val cdOffset = directory.offset
        if (count <= 0L || count > MAX_ZIP_ENTRIES || cdSize <= 0L || cdSize > MAX_CENTRAL_DIR_BYTES) {
            return false
        }
        if (cdOffset < 0L || cdOffset + cdSize > size) return false
        val central = readExact(source, cdOffset, cdSize.toInt()) ?: return false
        val entries = parseCentralDirectory(central, count.toInt()) ?: return false
        val container = entries["META-INF/container.xml"] ?: return false
        if (container.encrypted || container.compressedSize <= 0 || container.compressedSize > MAX_COMPRESSED_ENTRY) return false
        val containerBytes = readZipEntry(source, container, MAX_CONTAINER_BYTES, requireFinished = true) ?: return false
        val opfPath = parseContainerRootfile(containerBytes) ?: return false
        val opf = entries[opfPath] ?: return false
        if (opf.encrypted || opf.compressedSize <= 0 || opf.compressedSize > MAX_COMPRESSED_ENTRY) return false
        val opfPrefix = readZipEntry(source, opf, MAX_OPF_PREFIX_BYTES, requireFinished = false) ?: return false
        return "<package" in String(opfPrefix, Charsets.UTF_8).lowercase(Locale.ROOT)
    }

    private data class Eocd(val bytes: ByteArray, val offset: Long)

    private data class ZipDirectory(val count: Long, val size: Long, val offset: Long)

    private fun locateEocd(source: SeekableSource, size: Long): Eocd? {
        val tailLength = minOf(size, MAX_EOCD_TAIL.toLong()).toInt()
        val tailStart = size - tailLength
        val tail = readExact(source, tailStart, tailLength) ?: return null
        for (i in tail.size - 22 downTo 0) {
            if (u32(tail, i) == 0x06054b50L && i + 22 + u16(tail, i + 20) <= tail.size) {
                return Eocd(tail.copyOfRange(i, i + 22), tailStart + i)
            }
        }
        return null
    }

    /** APPNOTE 4.3.14/4.3.15: ZIP64 EOCD locator 0x07064b50 and record 0x06064b50. */
    private fun readZip64Directory(source: SeekableSource, size: Long, eocd: Eocd): ZipDirectory? {
        if (eocd.offset < ZIP64_LOCATOR_BYTES) return null
        val locator = readExact(source, eocd.offset - ZIP64_LOCATOR_BYTES, ZIP64_LOCATOR_BYTES) ?: return null
        if (u32(locator, 0) != 0x07064b50L) return null
        // D56: only single-disk archives can be resolved over SeekableSource.
        if (u32(locator, 4) != 0L || u32(locator, 16) > 1L) return null
        val recordOffset = u64(locator, 8) ?: return null
        if (recordOffset < 0L || recordOffset + ZIP64_EOCD_BYTES > size) return null
        val record = readExact(source, recordOffset, ZIP64_EOCD_BYTES) ?: return null
        if (u32(record, 0) != 0x06064b50L) return null
        if (u32(record, 16) != 0L || u32(record, 20) != 0L) return null
        val count = u64(record, 32) ?: return null
        val cdSize = u64(record, 40) ?: return null
        val cdOffset = u64(record, 48) ?: return null
        return ZipDirectory(count, cdSize, cdOffset)
    }

    private fun classicDirectory(eocd: Eocd): ZipDirectory? {
        val count = u16(eocd.bytes, 10).toLong()
        val cdSize = u32(eocd.bytes, 12)
        val cdOffset = u32(eocd.bytes, 16)
        if (count == 0xFFFFL || cdSize == 0xFFFFFFFFL || cdOffset == 0xFFFFFFFFL) return null
        return ZipDirectory(count, cdSize, cdOffset)
    }

    private class ZipEntryInfo(
        val localOffset: Long,
        val method: Int,
        val compressedSize: Long,
        val encrypted: Boolean,
    )

    private fun parseCentralDirectory(central: ByteArray, count: Int): Map<String, ZipEntryInfo>? {
        val entries = HashMap<String, ZipEntryInfo>(minOf(count, 1024))
        var pos = 0
        var seen = 0
        while (seen < count && pos + 46 <= central.size) {
            if (u32(central, pos) != 0x02014b50L) return null
            val flags = u16(central, pos + 8)
            val method = u16(central, pos + 10)
            val uncompressedSize = u32(central, pos + 24)
            var compressedSize = u32(central, pos + 20)
            val nameLen = u16(central, pos + 28)
            val extraLen = u16(central, pos + 30)
            val commentLen = u16(central, pos + 32)
            var localOffset = u32(central, pos + 42)
            val nameEnd = pos + 46 + nameLen
            val extraEnd = nameEnd + extraLen
            val end = extraEnd + commentLen
            if (end > central.size) return null
            if (compressedSize == 0xFFFFFFFFL || localOffset == 0xFFFFFFFFL) {
                val zip64 = parseZip64Extra(
                    central, nameEnd, extraLen, uncompressedSize, compressedSize, localOffset,
                ) ?: return null
                compressedSize = zip64.first
                localOffset = zip64.second
            }
            if (nameLen > 0 && localOffset >= 0L) {
                val name = String(central, pos + 46, nameLen, Charsets.UTF_8)
                entries.putIfAbsent(
                    normalizeEntryPath(name),
                    ZipEntryInfo(localOffset, method, compressedSize, (flags and 1) != 0),
                )
            }
            pos = end
            seen++
        }
        return entries.takeIf { seen == count }
    }

    /** APPNOTE 4.5.3: ZIP64 extended information extra field (0x0001) for sentinel entry values. */
    private fun parseZip64Extra(
        central: ByteArray,
        start: Int,
        length: Int,
        uncompressedSize: Long,
        compressedSize: Long,
        localOffset: Long,
    ): Pair<Long, Long>? {
        var pos = start
        val limit = start + length
        while (pos + 4 <= limit) {
            val headerId = u16(central, pos)
            val dataSize = u16(central, pos + 2)
            pos += 4
            if (pos + dataSize > limit) return null
            if (headerId == 0x0001) {
                var cursor = pos
                val dataEnd = pos + dataSize
                if (uncompressedSize == 0xFFFFFFFFL) {
                    if (cursor + 8 > dataEnd) return null
                    cursor += 8
                }
                val resolvedCompressed = if (compressedSize == 0xFFFFFFFFL) {
                    if (cursor + 8 > dataEnd) return null
                    u64(central, cursor).also { cursor += 8 }
                } else {
                    compressedSize
                }
                val resolvedOffset = if (localOffset == 0xFFFFFFFFL) {
                    if (cursor + 8 > dataEnd) return null
                    u64(central, cursor)
                } else {
                    localOffset
                }
                if (resolvedCompressed != null && resolvedOffset != null && resolvedOffset >= 0L) {
                    return resolvedCompressed to resolvedOffset
                }
                return null
            }
            pos += dataSize
        }
        return null
    }

    /** D192/D218: no DTD or entity resolution; plain bounded attribute scan for `full-path`. */
    private fun parseContainerRootfile(containerBytes: ByteArray): String? {
        // D304: standalone DOCTYPE prologs are stripped by the unified pipeline;
        // internal subsets and entity declarations still fail closed.
        val text = runCatching<String> { EpubDocument.prepareSharedXml(containerBytes) }.getOrNull() ?: return null
        val lower = text.lowercase(Locale.ROOT)
        var search = 0
        while (true) {
            val start = lower.indexOf("<rootfile", search)
            if (start < 0) return null
            val end = lower.indexOf('>', start)
            if (end < 0) return null
            val path = attributeValue(text.substring(start, end), "full-path")?.let(::normalizeEntryPath)
            if (path != null) return path
            search = end + 1
        }
    }

    private fun attributeValue(tag: String, name: String): String? {
        val lower = tag.lowercase(Locale.ROOT)
        val key = "$name="
        var pos = lower.indexOf(key)
        while (pos >= 0) {
            val valueStart = pos + key.length
            if ((pos == 0 || tag[pos - 1].isWhitespace()) && valueStart < tag.length) {
                val quote = tag[valueStart]
                if (quote == '"' || quote == '\'') {
                    val end = tag.indexOf(quote, valueStart + 1)
                    if (end > valueStart) return tag.substring(valueStart + 1, end)
                }
            }
            pos = lower.indexOf(key, pos + 1)
        }
        return null
    }

    private fun normalizeEntryPath(raw: String): String {
        if (raw.indexOf('\u0000') >= 0) return ""
        val parts = raw.trim().replace('\\', '/').split('/').filter { it.isNotEmpty() && it != "." }
        if (parts.any { it == ".." }) return ""
        return parts.joinToString("/")
    }

    private fun readZipEntry(
        source: SeekableSource,
        entry: ZipEntryInfo,
        maxBytes: Int,
        requireFinished: Boolean,
    ): ByteArray? {
        val header = readExact(source, entry.localOffset, 30) ?: return null
        if (u32(header, 0) != 0x04034b50L) return null
        // D10: encrypted entries are refused, never decrypted.
        if ((u16(header, 6) and 1) != 0) return null
        val dataOffset = entry.localOffset + 30L + u16(header, 26) + u16(header, 28)
        if (dataOffset + entry.compressedSize > source.size()) return null
        val compressed = readExact(source, dataOffset, entry.compressedSize.toInt()) ?: return null
        return when (entry.method) {
            0 -> compressed.takeIf { it.isNotEmpty() && it.size <= maxBytes }
            8 -> inflateBounded(compressed, maxBytes, requireFinished)
            else -> null
        }
    }

    private fun inflateBounded(compressed: ByteArray, maxBytes: Int, requireFinished: Boolean): ByteArray? {
        // ZIP deflate entries are raw deflate streams, not zlib-wrapped.
        val inflater = Inflater(true)
        return try {
            inflater.setInput(compressed)
            val out = ByteArrayOutputStream(minOf(maxBytes, 4096))
            val buffer = ByteArray(4096)
            while (!inflater.finished() && out.size() < maxBytes) {
                val limit = minOf(buffer.size, maxBytes - out.size())
                val produced = inflater.inflate(buffer, 0, limit)
                if (produced <= 0) break
                out.write(buffer, 0, produced)
            }
            if (out.size() == 0 || (requireFinished && !inflater.finished())) null else out.toByteArray()
        } catch (e: DataFormatException) {
            null
        } finally {
            inflater.end()
        }
    }

    private fun readPrefix(source: SeekableSource, size: Long, maxBytes: Int): ByteArray {
        val target = minOf(size, maxBytes.toLong()).toInt()
        val out = ByteArrayOutputStream(target)
        var offset = 0L
        while (out.size() < target) {
            val chunk = source.read(offset, minOf(target - out.size(), 4096))
            if (chunk.isEmpty()) break
            out.write(chunk)
            offset += chunk.size
        }
        return out.toByteArray()
    }

    private fun readExact(source: SeekableSource, offset: Long, length: Int): ByteArray? {
        if (offset < 0 || length <= 0 || offset + length > source.size()) return null
        val out = ByteArray(length)
        var pos = 0
        while (pos < length) {
            val chunk = source.read(offset + pos, length - pos)
            if (chunk.isEmpty()) return null
            val copied = minOf(chunk.size, length - pos)
            System.arraycopy(chunk, 0, out, pos, copied)
            pos += copied
        }
        return out
    }

    private fun u16(bytes: ByteArray, offset: Int): Int =
        (bytes[offset].toInt() and 0xFF) or ((bytes[offset + 1].toInt() and 0xFF) shl 8)

    private fun u32(bytes: ByteArray, offset: Int): Long =
        (bytes[offset].toLong() and 0xFF) or
            ((bytes[offset + 1].toLong() and 0xFF) shl 8) or
            ((bytes[offset + 2].toLong() and 0xFF) shl 16) or
            ((bytes[offset + 3].toLong() and 0xFF) shl 24)

    private fun u64(bytes: ByteArray, offset: Int): Long? {
        val high = u32(bytes, offset + 4)
        if (high > 0x7FFFFFFFL) return null
        val value = (high shl 32) or u32(bytes, offset)
        return value.takeIf { it >= 0L }
    }
}
