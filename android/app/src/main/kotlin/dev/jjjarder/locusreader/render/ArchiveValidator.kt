package dev.jjjarder.locusreader.render

import com.github.junrar.Archive
import com.github.junrar.ArchiveOptions
import com.github.junrar.exception.RarException
import com.github.junrar.io.SeekableReadOnlyByteChannel
import com.github.junrar.rarfile.FileHeader
import com.github.junrar.volume.Volume
import com.github.junrar.volume.VolumeManager
import dev.jjjarder.locusreader.source.CacheLimitException
import dev.jjjarder.locusreader.source.SeekableSource
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.EOFException
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import javax.xml.XMLConstants
import javax.xml.parsers.DocumentBuilderFactory
import org.apache.commons.compress.archivers.zip.ZipFile
import org.w3c.dom.Element
import org.w3c.dom.Node
import org.xml.sax.InputSource

/** D33/D65: reject traversal and bombs before any library.db write or page render. */
object ArchiveValidator {
    const val MAX_ENTRIES = 10_000
    const val MAX_UNCOMPRESSED_SIZE = 2L * 1024 * 1024 * 1024
    const val MAX_ENTRY_READ_BYTES = 64L * 1024 * 1024

    /** D263/D281: one ZipFile central directory or Junrar Volume per active session. */
    internal const val MAX_CACHED_SESSIONS = 4

    /** Returns all validated entry names; renderers filter and order them by format. */
    fun validate(source: SeekableSource, format: String): List<String> =
        try {
            when (format) {
                "cbz", "epub" -> ArchiveSessionCache.zip(source).validatedNames()
                "cbr" -> ArchiveSessionCache.rar(source).validatedNames()
                else -> throw RenderException("Unsupported archive format: $format", "UNSUPPORTED_FORMAT")
            }
        } catch (e: CacheLimitException) {
            // D56/D35: open continues to pageCount, which emits the bounded-cache notice;
            // traversal and bomb rejections (UNSAFE_ARCHIVE) still propagate before any row write.
            emptyList()
        }

    /** D263: explicit per-session handle release, called from ActiveSession.close(). */
    fun close(source: SeekableSource) = ArchiveSessionCache.close(source)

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

    /**
     * D280: an archive entry over 64 MiB raises ENTRY_TOO_LARGE instead of being truncated.
     * An explicit smaller [maxBytes] (used by XML/OPF bounded reads) keeps the v1.1
     * UNSAFE_ARCHIVE overrun contract for that call site.
     */
    internal fun readEntryBytes(
        input: InputStream,
        declaredSize: Long,
        maxBytes: Long = MAX_ENTRY_READ_BYTES,
    ): ByteArray {
        if (declaredSize > maxBytes && maxBytes == MAX_ENTRY_READ_BYTES) {
            throw RenderException("Archive entry larger than 64 MiB", "ENTRY_TOO_LARGE")
        }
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
                val code = if (declaredSize > maxBytes && maxBytes == MAX_ENTRY_READ_BYTES) {
                    "ENTRY_TOO_LARGE"
                } else {
                    "UNSAFE_ARCHIVE"
                }
                throw RenderException("Archive entry exceeds declared size", code)
            }
            out.write(buffer, 0, read)
        }
        return out.toByteArray()
    }

    /** D279: custom Junrar Volume over SeekableSource; no whole-stream heap buffer. */
    internal fun openRar(source: SeekableSource): Archive = openRarVolume(source)

    internal fun openRarVolume(source: SeekableSource): Archive {
        awaitArchiveEof(source)
        return try {
            var created: Archive? = null
            val manager = VolumeManager { archive, previous ->
                if (previous != null || created != null) return@VolumeManager null
                val volume = SeekableSourceVolume(archive, source)
                created = archive
                volume
            }
            Archive(manager, ArchiveOptions.builder().build())
        } catch (e: RarException) {
            throw RenderException("Invalid CBR archive: ${e.message}", "INVALID_ARCHIVE")
        } catch (e: IOException) {
            throw RenderException("Unreadable CBR archive: ${e.message}", "INVALID_ARCHIVE")
        }
    }
}

/** D279: random-access Junrar channel backed directly by SeekableSource. */
internal class SeekableSourceByteChannel(private val source: SeekableSource) :
    SeekableReadOnlyByteChannel {
    private var position = 0L
    private var closed = false

    override fun getPosition(): Long = position

    override fun setPosition(newPosition: Long) {
        check(!closed) { "channel closed" }
        require(newPosition >= 0) { "negative position" }
        position = newPosition
    }

    override fun read(): Int {
        val single = ByteArray(1)
        return if (read(single, 0, 1) < 0) -1 else single[0].toInt() and 0xFF
    }

    override fun read(b: ByteArray, off: Int, len: Int): Int {
        check(!closed) { "channel closed" }
        if (off < 0 || len < 0 || off + len > b.size) throw IndexOutOfBoundsException()
        if (len == 0) return 0
        val remaining = source.size() - position
        if (remaining <= 0) return -1
        val length = minOf(len.toLong(), remaining, MAX_SINGLE_READ).toInt()
        val bytes = source.read(position, length)
        if (bytes.isEmpty()) return -1
        System.arraycopy(bytes, 0, b, off, bytes.size)
        position += bytes.size
        return bytes.size
    }

    /** D279: Junrar's second argument is the byte count to read into b[0..len], not an offset. */
    override fun readFully(b: ByteArray, len: Int): Int {
        check(!closed) { "channel closed" }
        require(len in 0..b.size) { "invalid length" }
        var filled = 0
        while (filled < len) {
            val read = read(b, filled, len - filled)
            if (read < 0) throw EOFException("Unexpected EOF at $filled of $len")
            filled += read
        }
        return len
    }

    override fun close() {
        // D5: the session owns SeekableSource lifetime; Junrar closes this adapter only.
        closed = true
    }

    private companion object {
        const val MAX_SINGLE_READ = 8L * 1024 * 1024
    }
}

/** D279/D263: single-volume Junrar Volume over SeekableSource with cached channel. */
internal class SeekableSourceVolume(
    private val archiveRef: Archive,
    private val source: SeekableSource,
) : Volume {
    private val channel = SeekableSourceByteChannel(source)

    override fun getChannel(): SeekableReadOnlyByteChannel = channel

    override fun getLength(): Long = source.size()

    override fun getArchive(): Archive = archiveRef
}

/** D257/D284: ComicInfo.xml <Pages><Page Image="..."/> ordering when parseable. */
internal object ComicInfoOrdering {
    const val MAX_XML_BYTES = 256 * 1024

    fun apply(
        orderedImages: List<String>,
        allNames: List<String>,
        readBytes: (String) -> ByteArray?,
    ): List<String> {
        if (orderedImages.size < 2) return orderedImages
        val comicInfoName = allNames.firstOrNull {
            it.substringAfterLast('/').substringAfterLast('\\').equals("ComicInfo.xml", ignoreCase = true)
        } ?: return orderedImages
        val xml = readBytes(comicInfoName) ?: return orderedImages
        if (xml.isEmpty() || xml.size > MAX_XML_BYTES) return orderedImages
        val text = String(xml, Charsets.UTF_8)
        if (text.contains("<!DOCTYPE", ignoreCase = true) || text.contains("<!ENTITY", ignoreCase = true)) {
            return orderedImages
        }
        val pageImages = parsePageImages(text) ?: return orderedImages
        val byExact = HashMap<String, String>()
        val byBase = HashMap<String, String>()
        for (name in orderedImages) {
            val normalized = normalize(name)
            if (byExact.put(normalized, name) != null) return orderedImages
            val base = normalized.substringAfterLast('/')
            if (byBase.put(base, name) != null) return orderedImages
        }
        val resolved = ArrayList<String>(orderedImages.size)
        val seen = HashSet<String>()
        for (image in pageImages) {
            val normalized = normalize(image)
            val match = byExact[normalized] ?: byBase[normalized.substringAfterLast('/')] ?: return orderedImages
            if (!seen.add(match)) return orderedImages
            resolved += match
        }
        return if (seen.size == orderedImages.size) resolved else orderedImages
    }

    private fun normalize(name: String): String =
        name.trim().replace('\\', '/').removePrefix("./").lowercase()

    private fun parsePageImages(text: String): List<String>? {
        return try {
            val factory = DocumentBuilderFactory.newInstance().apply {
                isNamespaceAware = true
                isExpandEntityReferences = false
                runCatching { isXIncludeAware = false }
                runCatching { setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true) }
                runCatching { setAttribute("http://javax.xml.XMLConstants/property/accessExternalDTD", "") }
                runCatching { setAttribute("http://javax.xml.XMLConstants/property/accessExternalSchema", "") }
                for ((feature, value) in listOf(
                    "http://apache.org/xml/features/disallow-doctype-decl" to true,
                    "http://xml.org/sax/features/external-general-entities" to false,
                    "http://xml.org/sax/features/external-parameter-entities" to false,
                    "http://apache.org/xml/features/nonvalidating/load-external-dtd" to false,
                )) {
                    runCatching { setFeature(feature, value) }
                }
            }
            val builder = factory.newDocumentBuilder().apply {
                setEntityResolver { _, _ -> InputSource(ByteArrayInputStream(ByteArray(0))) }
            }
            val document = builder.parse(ByteArrayInputStream(text.toByteArray(Charsets.UTF_8)))
            val root = document.documentElement ?: return null
            if (!root.nodeName.substringAfter(':').equals("ComicInfo", ignoreCase = true)) return null
            val pages = childElements(root, "Pages").firstOrNull() ?: return null
            val result = ArrayList<String>()
            for (page in childElements(pages, "Page")) {
                val image = page.attributes.let { attrs ->
                    (0 until attrs.length).firstOrNull { attrs.item(it).localName.equals("Image", ignoreCase = true) }
                        ?.let { attrs.item(it).nodeValue }
                } ?: return null
                result += image
            }
            result.ifEmpty { null }
        } catch (_: Exception) {
            null
        }
    }

    private fun childElements(parent: Node, name: String): List<Element> {
        val result = ArrayList<Element>()
        val children = parent.childNodes
        for (i in 0 until children.length) {
            val node = children.item(i)
            if (node is Element && node.nodeName.substringAfter(':').equals(name, ignoreCase = true)) {
                result += node
            }
        }
        return result
    }
}

/** D263/D281/D279: per-session cached handles and validated sorted entry lists. */
internal sealed interface ArchiveSession : Closeable {
    val source: SeekableSource
    fun validatedNames(): List<String>
    fun imageNames(): List<String>
}

internal class ZipArchiveSession(override val source: SeekableSource) : ArchiveSession {
    private var zip: ZipFile? = null
    private var validated: List<String>? = null
    private var images: List<String>? = null

    @Synchronized
    fun handle(): ZipFile {
        check(closed.not()) { "session closed" }
        return zip ?: openZip(source).also { zip = it }
    }

    @Synchronized
    override fun validatedNames(): List<String> {
        check(closed.not()) { "session closed" }
        return validated ?: ArchiveValidator.validateZip(handle()).also { validated = it }
    }

    @Synchronized
    override fun imageNames(): List<String> {
        check(closed.not()) { "session closed" }
        return images ?: run {
            val all = validatedNames()
            val sorted = all.filter { !it.endsWith('/') && isImageName(it) }.sortedWith(naturalNameComparator)
            ComicInfoOrdering.apply(sorted, all) { name ->
                val entry = handle().getEntry(name) ?: return@apply null
                try {
                    handle().getInputStream(entry).use { input ->
                        ArchiveValidator.readEntryBytes(input, entry.size, ComicInfoOrdering.MAX_XML_BYTES.toLong())
                    }
                } catch (_: Exception) {
                    null
                }
            }.also { images = it }
        }
    }

    @Synchronized
    fun readEntry(name: String): ByteArray {
        val active = handle()
        val entry = active.getEntry(name) ?: throw RenderException("Missing CBZ entry: $name", "INVALID_ARCHIVE")
        return try {
            active.getInputStream(entry).use { ArchiveValidator.readEntryBytes(it, entry.size) }
        } catch (e: IOException) {
            throw RenderException("Unreadable CBZ page: ${e.message}", "INVALID_ARCHIVE")
        }
    }

    private var closed = false

    @Synchronized
    override fun close() {
        if (closed) return
        closed = true
        runCatching { zip?.close() }
        zip = null
    }
}

internal class RarArchiveSession(override val source: SeekableSource) : ArchiveSession {
    private var archive: Archive? = null
    private var validated: List<String>? = null
    private var headers: List<FileHeader>? = null

    @Synchronized
    fun handle(): Archive {
        check(closed.not()) { "session closed" }
        return archive ?: ArchiveValidator.openRarVolume(source).also { archive = it }
    }

    @Synchronized
    override fun validatedNames(): List<String> {
        check(closed.not()) { "session closed" }
        return validated ?: ArchiveValidator.validateRar(handle()).also { validated = it }
    }

    @Synchronized
    fun imageHeaders(): List<FileHeader> {
        check(closed.not()) { "session closed" }
        return headers ?: run {
            val active = handle()
            validatedNames()
            val all = active.fileHeaders.map { it.fileName }
            val sorted = active.fileHeaders
                .filter { !it.isDirectory && isImageName(it.fileName) }
                .sortedWith(compareBy(naturalNameComparator) { it.fileName })
            val orderedNames = ComicInfoOrdering.apply(sorted.map { it.fileName }, all) { name ->
                val header = active.fileHeaders.firstOrNull { it.fileName == name } ?: return@apply null
                val out = BoundedOutputStream(ComicInfoOrdering.MAX_XML_BYTES.toLong())
                try {
                    active.extractFile(header, out)
                    out.toByteArray()
                } catch (_: Exception) {
                    null
                }
            }
            val byName = sorted.associateBy { it.fileName }
            orderedNames.mapNotNull { byName[it] }.also { headers = it }
        }
    }

    @Synchronized
    override fun imageNames(): List<String> = imageHeaders().map { it.fileName }

    /** D280: explicit ENTRY_TOO_LARGE before any bounded buffer grows. */
    @Synchronized
    fun extract(header: FileHeader): ByteArray {
        val declared = header.fullUnpackSize
        if (declared > ArchiveValidator.MAX_ENTRY_READ_BYTES) {
            throw RenderException("CBR entry larger than 64 MiB", "ENTRY_TOO_LARGE")
        }
        val out = BoundedOutputStream(ArchiveValidator.MAX_ENTRY_READ_BYTES)
        try {
            handle().extractFile(header, out)
        } catch (e: RarException) {
            rethrowBoundFailure(e)
        } catch (e: IOException) {
            rethrowBoundFailure(e)
        }
        return out.toByteArray()
    }

    private fun rethrowBoundFailure(e: Throwable): Nothing {
        var cause: Throwable? = e
        while (cause != null) {
            if (cause is RenderException &&
                (cause.code == "UNSAFE_ARCHIVE" || cause.code == "ENTRY_TOO_LARGE")
            ) {
                throw cause
            }
            cause = cause.cause
        }
        throw RenderException("Unreadable CBR page: ${e.message}", "INVALID_ARCHIVE")
    }

    private var closed = false

    @Synchronized
    override fun close() {
        if (closed) return
        closed = true
        runCatching { archive?.close() }
        archive = null
    }
}

/** D33: rejects a write past [limit] before allocating for it, so a bomb cannot grow memory. */
internal class BoundedOutputStream(private val limit: Long) : OutputStream() {
    private val chunks = ArrayList<ByteArray>()
    private var count = 0L

    override fun write(b: Int) = write(byteArrayOf(b.toByte()), 0, 1)

    override fun write(b: ByteArray, off: Int, len: Int) {
        if (off < 0 || len < 0 || off + len > b.size) throw IndexOutOfBoundsException()
        if (len.toLong() > limit - count) {
            throw RenderException("CBR entry exceeds declared size", "UNSAFE_ARCHIVE")
        }
        var remaining = len
        var pos = off
        while (remaining > 0) {
            val size = minOf(remaining, CHUNK_BYTES)
            val chunk = ByteArray(size)
            System.arraycopy(b, pos, chunk, 0, size)
            chunks += chunk
            pos += size
            remaining -= size
        }
        count += len
    }

    fun toByteArray(): ByteArray {
        val out = ByteArray(count.toInt())
        var pos = 0
        for (chunk in chunks) {
            System.arraycopy(chunk, 0, out, pos, chunk.size)
            pos += chunk.size
        }
        return out
    }

    private companion object {
        const val CHUNK_BYTES = 64 * 1024
    }
}

/** D263/D281: bounded identity-keyed handle cache with explicit close. */
internal object ArchiveSessionCache {
    private class IdentityKey(val source: SeekableSource) {
        override fun equals(other: Any?): Boolean = other is IdentityKey && other.source === source
        override fun hashCode(): Int = System.identityHashCode(source)
    }

    private val sessions = LinkedHashMap<IdentityKey, ArchiveSession>()

    @Synchronized
    fun zip(source: SeekableSource): ZipArchiveSession {
        val key = IdentityKey(source)
        val existing = sessions[key]
        if (existing is ZipArchiveSession) return existing
        if (existing != null) close(source)
        evictOverflow()
        return ZipArchiveSession(source).also { sessions[key] = it }
    }

    @Synchronized
    fun rar(source: SeekableSource): RarArchiveSession {
        val key = IdentityKey(source)
        val existing = sessions[key]
        if (existing is RarArchiveSession) return existing
        if (existing != null) close(source)
        evictOverflow()
        return RarArchiveSession(source).also { sessions[key] = it }
    }

    @Synchronized
    fun close(source: SeekableSource) {
        sessions.remove(IdentityKey(source))?.let { runCatching { it.close() } }
    }

    @Synchronized
    fun closeAll() {
        val all = sessions.values.toList()
        sessions.clear()
        for (session in all) runCatching { session.close() }
    }

    private fun evictOverflow() {
        while (sessions.size >= ArchiveValidator.MAX_CACHED_SESSIONS) {
            val oldest = sessions.keys.firstOrNull() ?: return
            sessions.remove(oldest)?.let { runCatching { it.close() } }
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
