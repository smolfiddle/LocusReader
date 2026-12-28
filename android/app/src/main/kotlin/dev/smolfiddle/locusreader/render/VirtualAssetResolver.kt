package dev.smolfiddle.locusreader.render

import dev.smolfiddle.locusreader.diagnostics.LogBuffer
import dev.smolfiddle.locusreader.source.CacheLimitException
import dev.smolfiddle.locusreader.source.SeekableSource
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.util.Locale
import java.util.zip.DataFormatException
import java.util.zip.Inflater
import java.util.zip.ZipEntry
import javax.xml.XMLConstants
import javax.xml.parsers.DocumentBuilderFactory
import org.apache.commons.compress.archivers.zip.ZipArchiveEntry
import org.apache.commons.compress.archivers.zip.ZipFile
import org.w3c.dom.Element
import org.w3c.dom.Node
import org.xml.sax.InputSource

/**
 * D240/D241/D261: one virtual asset resolver keyed by (sessionId, chapterOrdinal,
 * normalizedHref), backed by a case-insensitive normalized central-directory index and
 * direct [SeekableSource.read] calls; no extracted files or disk cache (D2/D32/D246).
 */
class VirtualAssetResolver private constructor(
    val sessionId: String,
    private val source: SeekableSource,
    private val entries: Map<String, EntryMeta>,
    val opfPath: String,
    val spinePaths: List<String>,
    private val mediaTypes: Map<String, String>,
) {
    data class Key(
        val sessionId: String,
        val chapterOrdinal: Int,
        val normalizedHref: String,
    )

    data class ResolvedAsset(
        val normalizedPath: String,
        val mimeType: String,
        val encoding: String?,
        val bytes: ByteArray,
        val headers: Map<String, String>,
    )

    private data class EntryMeta(
        val normalizedPath: String,
        val localHeaderOffset: Long,
        val compressedSize: Long,
        val size: Long,
        val method: Int,
        val encrypted: Boolean,
    )

    private val keyCache = object : LinkedHashMap<Key, String>(32, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Key, String>): Boolean =
            size > MAX_KEY_CACHE
    }

    @Volatile private var closed = false

    /** D309: resolves a virtual-host request path for the active session and chapter. */
    @Synchronized
    fun resolve(key: Key): ResolvedAsset {
        checkOpen()
        if (key.sessionId != sessionId) {
            throw RenderException("Asset session mismatch", "SESSION_CLOSED")
        }
        val normalized = normalizeVirtualPath(key.normalizedHref)
        synchronized(keyCache) { keyCache[key] = normalized }
        return readResolved(normalized)
    }

    fun resolve(sessionId: String, chapterOrdinal: Int, normalizedHref: String): ResolvedAsset =
        resolve(Key(sessionId, chapterOrdinal, normalizedHref))

    /** D241/D261: resolves an href relative to the document directory of [chapterOrdinal]. */
    fun resolveDocumentHref(chapterOrdinal: Int, href: String): ResolvedAsset =
        readResolved(resolveRelativePath(chapterOrdinal, href))

    /** D241: resolves an OPF manifest href relative to the OPF directory. */
    fun resolveManifestHref(href: String): ResolvedAsset =
        readResolved(resolveRelative(opfPath, href))

    /** D241: normalizes a document-relative href against its own spine document directory. */
    fun resolveRelativePath(chapterOrdinal: Int, href: String): String {
        checkOpen()
        val chapterPath = spinePaths.getOrNull(chapterOrdinal)
            ?: throw RenderException("Spine ordinal out of range", "PAGE_OUT_OF_RANGE")
        return resolveRelative(chapterPath, href)
    }

    /** Maps a normalized ZIP path to its linear spine ordinal, if it is a spine document. */
    fun spineOrdinalFor(normalizedPath: String): Int? {
        val target = runCatching { normalizeVirtualPath(normalizedPath) }.getOrNull() ?: return null
        val index = spinePaths.indexOfFirst { it.equals(target, ignoreCase = true) }
        return index.takeIf { it >= 0 }
    }

    fun chapterDirectory(chapterOrdinal: Int): String =
        spinePaths.getOrNull(chapterOrdinal)?.substringBeforeLast('/', "") ?: ""

    /** Index-only existence check: no asset bytes are read or cached. */
    fun containsNormalizedPath(normalizedPath: String): Boolean =
        entries.containsKey(normalizedPath.lowercase(Locale.ROOT))

    fun mimeFor(normalizedPath: String): String =
        mediaTypes[normalizedPath.lowercase(Locale.ROOT)] ?: defaultMimeFor(normalizedPath)

    /** Reads one validated ZIP entry directly through [SeekableSource.read] (D261). */
    fun readNormalizedPath(normalizedPath: String): ResolvedAsset {
        checkOpen()
        return readResolved(normalizeVirtualPath(normalizedPath))
    }

    @Synchronized
    fun close() {
        closed = true
        synchronized(keyCache) { keyCache.clear() }
    }

    private fun checkOpen() {
        if (closed) throw RenderException("Asset resolver closed", "SESSION_CLOSED")
    }

    private fun readResolved(normalized: String): ResolvedAsset {
        val key = normalized.lowercase(Locale.ROOT)
        val meta = entries[key] ?: throw RenderException("Missing EPUB asset", "ASSET_MISSING")
        val bytes = readEntry(meta)
        val mime = mediaTypes[key] ?: defaultMimeFor(normalized)
        return ResolvedAsset(
            normalizedPath = meta.normalizedPath,
            mimeType = mime,
            encoding = encodingFor(mime),
            bytes = bytes,
            headers = NO_STORE_HEADERS,
        )
    }

    private fun readEntry(meta: EntryMeta): ByteArray = readEntry(source, meta)

    companion object {
        const val VIRTUAL_HOST = "locus.invalid"
        const val NO_STORE = "no-store"
        val NO_STORE_HEADERS: Map<String, String> = mapOf(
            "Cache-Control" to NO_STORE,
            "Pragma" to "no-cache",
            "X-Content-Type-Options" to "nosniff",
        )

        private const val LOCAL_HEADER_BYTES = 30
        private const val LOCAL_HEADER_SIGNATURE = 0x04034b50L
        private const val MAX_XML_DECODE_BYTES = 8 * 1024 * 1024
        private const val MAX_KEY_CACHE = 128

        /** D261: builds the central-directory index once; no ZipFile handle is retained. */
        fun open(sessionId: String, source: SeekableSource): VirtualAssetResolver {
            try {
                val entries = openZip(source).use { zip ->
                    val validated = ArchiveValidator.validateZip(zip)
                    validated.mapNotNull { name ->
                        val entry = zip.getEntry(name) ?: return@mapNotNull null
                        val normalized = normalizeVirtualPath(name)
                        normalized.lowercase(Locale.ROOT) to EntryMeta(
                            normalizedPath = normalized,
                            localHeaderOffset = entry.localHeaderOffset,
                            compressedSize = entry.compressedSize,
                            size = entry.size,
                            method = entry.method,
                            encrypted = entry.generalPurposeBit.usesEncryption(),
                        )
                    }.toMap()
                }
                if (entries.isEmpty()) throw RenderException("Empty EPUB archive", "UNSUPPORTED_FORMAT")
                val container = entries["meta-inf/container.xml"]?.let { meta ->
                    val bytes = readIndexed(source, meta)
                    parseContainerOpf(bytes)
                }
                val opfPath = (container ?: entries.values
                    .firstOrNull { it.normalizedPath.endsWith(".opf", ignoreCase = true) }
                    ?.normalizedPath)
                    ?: throw RenderException("EPUB OPF not found", "UNSUPPORTED_FORMAT")
                val opfBytes = readIndexed(source, entries[opfPath.lowercase(Locale.ROOT)]
                    ?: throw RenderException("EPUB OPF not found", "UNSUPPORTED_FORMAT"))
                val opf = parseStrictXml(opfBytes)
                val manifest = mutableMapOf<String, Pair<String, String>>()
                val mediaTypes = HashMap<String, String>()
                val itemElements = descendants(opf, "item")
                for (item in itemElements) {
                    val id = attr(item, "id") ?: continue
                    val href = attr(item, "href") ?: continue
                    val resolved = resolveRelative(opfPath, href)
                    manifest[id] = resolved to (attr(item, "media-type") ?: "")
                    mediaTypes[resolved.lowercase(Locale.ROOT)] = attr(item, "media-type")
                        ?: defaultMimeFor(resolved)
                }
                val spinePaths = mutableListOf<String>()
                val spineElement = descendants(opf, "spine").firstOrNull()
                if (spineElement != null) {
                    for (itemref in childElements(spineElement, "itemref")) {
                        if (attr(itemref, "linear") == "no") continue
                        val target = attr(itemref, "idref")?.let { manifest[it]?.first } ?: continue
                        spinePaths += target
                    }
                }
                if (spinePaths.isEmpty()) throw RenderException("EPUB has no linear spine", "UNSUPPORTED_FORMAT")
                return VirtualAssetResolver(sessionId, source, entries, opfPath, spinePaths, mediaTypes)
            } catch (e: CacheLimitException) {
                throw e
            } catch (e: RenderException) {
                LogBuffer.record("EPUB_VIEW", "ASSET_INDEX_FAILED")
                throw e
            } catch (e: Exception) {
                LogBuffer.record("EPUB_VIEW", "ASSET_INDEX_FAILED")
                throw RenderException("Invalid EPUB archive", "INVALID_ARCHIVE")
            }
        }

        /** D241/D261: strict no-`..` path normalization for virtual-host request paths. */
        fun normalizeVirtualPath(raw: String): String {
            val decoded = percentDecode(raw.replace('\\', '/'))
            if (decoded.isEmpty() || decoded.indexOf('\u0000') >= 0 ||
                decoded.startsWith("/") || (decoded.length >= 2 && decoded[1] == ':')
            ) {
                throw RenderException("EPUB path traversal rejected", "UNSAFE_ARCHIVE")
            }
            val parts = decoded.split('/')
            for (segment in parts) {
                if (segment == ".." || segment == ".") {
                    throw RenderException("EPUB path traversal rejected", "UNSAFE_ARCHIVE")
                }
            }
            val result = parts.filter { it.isNotEmpty() }.joinToString("/")
            if (!ArchiveValidator.isSafePath(result)) {
                throw RenderException("EPUB path traversal rejected", "UNSAFE_ARCHIVE")
            }
            return result
        }

        /** D241: resolves an href against the directory of [baseDocumentPath], rejecting escapes above ZIP root. */
        fun resolveRelative(baseDocumentPath: String, href: String): String {
            val clean = href.substringBefore('#').substringBefore('?')
            val decoded = percentDecode(clean.replace('\\', '/'))
            if (decoded.isEmpty() || decoded.indexOf('\u0000') >= 0) {
                throw RenderException("EPUB href rejected", "UNSAFE_ARCHIVE")
            }
            if (decoded.startsWith("/")) return normalizeVirtualPath(decoded)
            val baseParts = ArrayDeque<String>()
            for (segment in baseDocumentPath.substringBeforeLast('/', "").split('/')) {
                if (segment.isNotEmpty()) baseParts.addLast(segment)
            }
            for (segment in decoded.split('/')) {
                when (segment) {
                    "", "." -> Unit
                    ".." -> {
                        if (baseParts.isEmpty()) {
                            throw RenderException("EPUB path traversal rejected", "UNSAFE_ARCHIVE")
                        }
                        baseParts.removeLast()
                    }
                    else -> baseParts.addLast(segment)
                }
            }
            val result = baseParts.joinToString("/")
            if (!ArchiveValidator.isSafePath(result)) {
                throw RenderException("EPUB path traversal rejected", "UNSAFE_ARCHIVE")
            }
            return result
        }

        fun encodingFor(mime: String): String? =
            if (mime.startsWith("text/", ignoreCase = true) ||
                mime.contains("xml", ignoreCase = true) ||
                mime.contains("javascript", ignoreCase = true)
            ) "UTF-8" else null

        private fun u16(bytes: ByteArray, at: Int): Int =
            (bytes[at].toInt() and 0xFF) or ((bytes[at + 1].toInt() and 0xFF) shl 8)

        private fun u32(bytes: ByteArray, at: Int): Long =
            (u16(bytes, at).toLong()) or (u16(bytes, at + 2).toLong() shl 16)

        private fun readIndexed(source: SeekableSource, meta: EntryMeta): ByteArray =
            readEntry(source, meta)

        private fun readEntry(source: SeekableSource, meta: EntryMeta): ByteArray {
            if (meta.encrypted) throw RenderException("Encrypted EPUB entry", "UNSUPPORTED_FORMAT")
            if (meta.size > ArchiveValidator.MAX_ENTRY_READ_BYTES ||
                meta.compressedSize > ArchiveValidator.MAX_ENTRY_READ_BYTES
            ) {
                LogBuffer.record("EPUB_VIEW", "ENTRY_TOO_LARGE")
                throw RenderException("EPUB entry exceeds 64 MiB", "ENTRY_TOO_LARGE")
            }
            if (meta.localHeaderOffset < 0 || meta.localHeaderOffset + LOCAL_HEADER_BYTES > source.size()) {
                throw RenderException("Invalid local header offset", "INVALID_ARCHIVE")
            }
            val header = source.read(meta.localHeaderOffset, LOCAL_HEADER_BYTES)
            if (header.size < LOCAL_HEADER_BYTES || u32(header, 0) != LOCAL_HEADER_SIGNATURE) {
                throw RenderException("Invalid local file header", "INVALID_ARCHIVE")
            }
            if (u16(header, 6) and 1 != 0) {
                throw RenderException("Encrypted EPUB entry", "UNSUPPORTED_FORMAT")
            }
            val method = u16(header, 8)
            if (method != meta.method) throw RenderException("Local method mismatch", "INVALID_ARCHIVE")
            val nameLength = u16(header, 26)
            val extraLength = u16(header, 28)
            val dataOffset = meta.localHeaderOffset + LOCAL_HEADER_BYTES + nameLength + extraLength
            val compressedSize = meta.compressedSize
            if (compressedSize > Int.MAX_VALUE - 1) {
                LogBuffer.record("EPUB_VIEW", "ENTRY_TOO_LARGE")
                throw RenderException("EPUB entry exceeds 64 MiB", "ENTRY_TOO_LARGE")
            }
            val compressed = source.read(dataOffset, compressedSize.toInt())
            if (compressed.size.toLong() != compressedSize) {
                throw RenderException("Truncated EPUB entry", "INVALID_ARCHIVE")
            }
            return when (meta.method) {
                ZipEntry.STORED -> {
                    if (compressed.size.toLong() != meta.size) {
                        throw RenderException("Stored entry size mismatch", "INVALID_ARCHIVE")
                    }
                    compressed
                }
                ZipEntry.DEFLATED -> inflateRaw(compressed, meta.size)
                else -> throw RenderException("Unsupported ZIP compression", "UNSUPPORTED_FORMAT")
            }
        }

        private fun inflateRaw(compressed: ByteArray, declaredSize: Long): ByteArray {
            if (declaredSize > Int.MAX_VALUE - 8) {
                throw RenderException("EPUB entry exceeds 64 MiB", "ENTRY_TOO_LARGE")
            }
            val out = ByteArray(declaredSize.toInt())
            val input = ByteArray(compressed.size + 1)
            System.arraycopy(compressed, 0, input, 0, compressed.size)
            val inflater = Inflater(true)
            return try {
                inflater.setInput(input)
                val scratch = ByteArray(1)
                var written = 0
                while (!inflater.finished()) {
                    val count = if (written < out.size) {
                        inflater.inflate(out, written, out.size - written)
                    } else {
                        val extra = inflater.inflate(scratch)
                        if (extra > 0) throw RenderException("Inflated entry exceeds declared size", "UNSAFE_ARCHIVE")
                        extra
                    }
                    if (count <= 0) {
                        if (inflater.needsDictionary()) throw RenderException("Invalid deflate stream", "INVALID_ARCHIVE")
                        if (inflater.needsInput()) throw RenderException("Truncated deflate stream", "INVALID_ARCHIVE")
                        break
                    }
                    written += count
                }
                if (!inflater.finished() || written != out.size) {
                    throw RenderException("Inflated entry size mismatch", "UNSAFE_ARCHIVE")
                }
                out
            } catch (e: DataFormatException) {
                throw RenderException("Invalid deflate stream", "INVALID_ARCHIVE")
            } finally {
                inflater.end()
            }
        }

        private fun parseContainerOpf(bytes: ByteArray): String? {
            val doc = parseStrictXml(bytes)
            val rootfile = descendants(doc, "rootfile").firstOrNull() ?: return null
            return attr(rootfile, "full-path")?.let { normalizeVirtualPath(it) }
        }

        private fun parseStrictXml(bytes: ByteArray): org.w3c.dom.Document {
            if (bytes.size > MAX_XML_DECODE_BYTES) {
                throw RenderException("EPUB XML exceeds 8 MB decode cap", "UNSAFE_ARCHIVE")
            }
            // D304: use the same unified strip/map/re-scan pipeline as EpubRenderer.
            val text = EpubDocument.prepareSharedXml(bytes)
            val factory = DocumentBuilderFactory.newInstance().apply {
                isNamespaceAware = true
                isExpandEntityReferences = false
                runCatching { isXIncludeAware = false }
                runCatching { setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true) }
                runCatching { setFeature("http://apache.org/xml/features/disallow-doctype-decl", true) }
                runCatching { setFeature("http://xml.org/sax/features/external-general-entities", false) }
                runCatching { setFeature("http://xml.org/sax/features/external-parameter-entities", false) }
                runCatching { setFeature("http://apache.org/xml/features/nonvalidating/load-external-dtd", false) }
            }
            return try {
                val builder = factory.newDocumentBuilder().apply {
                    setEntityResolver { _, _ -> InputSource(ByteArrayInputStream(ByteArray(0))) }
                }
                builder.parse(ByteArrayInputStream(text.toByteArray(Charsets.UTF_8)))
            } catch (e: Exception) {
                throw RenderException("Malformed EPUB XML", "INVALID_ARCHIVE")
            }
        }

        private fun containsIgnoreCase(haystack: String, needle: String): Boolean {
            val limit = haystack.length - needle.length
            var i = 0
            while (i <= limit) {
                if (haystack.regionMatches(i, needle, 0, needle.length, ignoreCase = true)) return true
                i++
            }
            return false
        }

        private fun localName(node: Node): String = node.localName ?: node.nodeName.substringAfter(':')

        private fun attr(element: Element, name: String): String? {
            val direct = element.getAttribute(name)
            if (direct.isNotEmpty()) return direct
            val attributes = element.attributes
            for (i in 0 until attributes.length) {
                val candidate = attributes.item(i)
                if (localName(candidate) == name && candidate.nodeValue.isNotEmpty()) {
                    return candidate.nodeValue
                }
            }
            return null
        }

        private fun childElements(parent: Node, name: String): List<Element> {
            val result = mutableListOf<Element>()
            var child = parent.firstChild
            while (child != null) {
                if (child.nodeType == Node.ELEMENT_NODE && localName(child) == name) {
                    result += child as Element
                }
                child = child.nextSibling
            }
            return result
        }

        private fun descendants(parent: Node, name: String): List<Element> {
            val result = mutableListOf<Element>()
            var child = parent.firstChild
            while (child != null) {
                if (child.nodeType == Node.ELEMENT_NODE) {
                    if (localName(child) == name) result += child as Element
                    result += descendants(child, name)
                }
                child = child.nextSibling
            }
            return result
        }

        private fun percentDecode(value: String): String {
            if ('%' !in value) return value
            val out = ByteArrayOutputStream(value.length)
            var index = 0
            while (index < value.length) {
                if (value[index] == '%' && index + 2 < value.length) {
                    val high = Character.digit(value[index + 1], 16)
                    val low = Character.digit(value[index + 2], 16)
                    if (high >= 0 && low >= 0) {
                        out.write((high shl 4) or low)
                        index += 3
                        continue
                    }
                }
                out.write(value[index].toString().toByteArray(Charsets.UTF_8))
                index++
            }
            return out.toString(Charsets.UTF_8.name())
        }
    }
}
