package dev.jjjarder.locusreader.render

import dev.jjjarder.locusreader.source.CacheLimitException
import dev.jjjarder.locusreader.source.SeekableSource
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.IOException
import javax.xml.parsers.DocumentBuilderFactory
import org.apache.commons.compress.archivers.zip.ZipArchiveEntry
import org.apache.commons.compress.archivers.zip.ZipFile
import org.w3c.dom.Document
import org.w3c.dom.Element
import org.w3c.dom.Node
import org.xml.sax.InputSource

/**
 * D18/D20/D65: EPUB XHTML/CSS served from a virtual asset loader over SeekableSource,
 * with no extracted on-disk copy and CFI locators anchored to OPF spine items.
 */
class EpubRenderer : PageRenderer, Closeable {
    @Volatile private var active: EpubDocument? = null

    /** Binds a document for subsequent [readAsset] calls from the WebView loader. */
    fun open(source: SeekableSource): EpubDocument {
        close()
        val document = EpubDocument(source)
        active = document
        return document
    }

    /** D18: virtual asset lookup by OPF-relative or EPUB-root-relative href. */
    fun readAsset(href: String): Pair<String, ByteArray> =
        active?.readAsset(href)
            ?: throw RenderException("No EPUB is open for asset loading", "NO_ACTIVE_DOCUMENT")

    override fun pageCount(source: SeekableSource): Int =
        EpubDocument(source).use { it.pageCount() }

    override fun render(source: SeekableSource, index: Int): RenderedPage =
        EpubDocument(source).use { it.render(index) }

    override fun toc(source: SeekableSource): List<Pair<String, String>> =
        EpubDocument(source).use { it.toc() }

    override fun pageForLocator(source: SeekableSource, locator: String?): Int =
        EpubDocument(source).use { it.pageForLocator(locator) }

    override fun close() {
        active?.close()
        active = null
    }
}

/** One opened EPUB container; [close] releases the channel adapter, never the SeekableSource. */
class EpubDocument(source: SeekableSource) : Closeable {
    private val zip: ZipFile?
    private val capBlocked: Boolean
    private val entries: Map<String, ZipArchiveEntry>
    private val mediaTypes: Map<String, String>
    private val opfPath: String
    private val navPath: String?
    private val spine: List<SpineItem>
    private val chapterTitles: Map<Int, String>
    private val tocItems: List<Pair<String, String>>

    init {
        val opened = runCatching { openZip(source) }
        capBlocked = opened.exceptionOrNull() is CacheLimitException
        if (capBlocked) {
            // D56/D35: Tier 3 EPUB past the cap opens with no pages and a bounded-cache notice.
            zip = null
            entries = emptyMap()
            mediaTypes = emptyMap()
            opfPath = ""
            navPath = null
            spine = emptyList()
            chapterTitles = emptyMap()
            tocItems = emptyList()
        } else {
            val activeZip = opened.getOrThrow()
            zip = activeZip
            val validated = ArchiveValidator.validateZip(activeZip)
            entries = validated.mapNotNull { name ->
                activeZip.getEntry(name)?.let { normalizeEpubPath(name) to it }
            }.toMap()
            opfPath = readContainerPath()
            val opf = parseXml(readEntryBytes(opfPath))
            val manifest = parseManifest(opf)
            mediaTypes = manifest.associate { resolveHref(opfPath, it.href) to it.mediaType }
            navPath = manifest.firstOrNull { "nav" in it.properties.split(' ') }?.href?.let {
                resolveHref(opfPath, it)
            }
            spine = parseSpine(opf, manifest)
            if (spine.isEmpty()) {
                close()
                throw RenderException("EPUB has no linear spine items", "UNSUPPORTED_FORMAT")
            }
            tocItems = buildToc(opf)
            chapterTitles = tocItems.mapNotNull { (title, locator) ->
                parseCfi(locator)?.let { step -> spineIndexForStep(step) to title.trim() }
            }.toMap()
        }
    }

    fun pageCount(): Int {
        if (capBlocked) throw CacheLimitException("page beyond cache cap")
        return spine.size
    }

    fun render(index: Int): RenderedPage {
        if (capBlocked) throw CacheLimitException("page beyond cache cap")
        val item = spine.getOrNull(index)
            ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        val path = resolveHref(opfPath, item.href)
        val bytes = readEntryBytes(path)
        return RenderedPage(
            kind = "html",
            data = String(bytes, Charsets.UTF_8),
            width = 0,
            height = 0,
            locator = cfiFor(index),
            progress = progressFor(index, spine.size),
            chapter = chapterTitles[index] ?: item.title ?: item.id,
        )
    }

    fun toc(): List<Pair<String, String>> = if (capBlocked) emptyList() else tocItems

    fun pageForLocator(locator: String?): Int {
        if (capBlocked || locator.isNullOrBlank() || spine.isEmpty()) return 0
        val step = parseCfi(locator)
        if (step != null) return spineIndexForStep(step)
        val numeric = locator.substringAfterLast(':').toIntOrNull() ?: return 0
        return numeric.coerceIn(0, spine.size - 1)
    }

    /** D20: canonical CFI /6 is the OPF spine; step 2*(itemref ordinal) addresses an itemref. */
    fun cfiFor(index: Int): String {
        val item = spine[index]
        val safeId = item.id.filter { it.isLetterOrDigit() || it == '_' || it == '-' }
        return "epubcfi(/6/${item.cfiStep}[$safeId]!/2)"
    }

    /** Maps an OPF itemref CFI step to the nearest preceding linear spine index (D20/D71). */
    private fun spineIndexForStep(step: Int): Int {
        var found = 0
        for (i in spine.indices) {
            if (spine[i].cfiStep <= step) found = i else break
        }
        return found
    }

    /** D18: WebView base URL for a spine document; relative CSS/assets intercept on this host. */
    fun baseUrl(index: Int): String {
        if (capBlocked) throw CacheLimitException("page beyond cache cap")
        val item = spine.getOrNull(index)
            ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        val path = resolveHref(opfPath, item.href)
        return ASSET_BASE_URL + encodeUrlPath(path)
    }

    /** Strips the virtual host prefix from an intercepted WebView request URL. */
    fun assetPathFromUrl(url: String): String? {
        if (!url.startsWith(ASSET_BASE_URL)) return null
        return runCatching { percentDecode(url.removePrefix(ASSET_BASE_URL)) }.getOrNull()
    }

    /** D18: reads a root-relative EPUB asset path, e.g. from [assetPathFromUrl]. */
    fun readAssetPath(path: String): Pair<String, ByteArray> {
        if (capBlocked) throw CacheLimitException("page beyond cache cap")
        return mediaTypeFor(path) to readEntryBytes(path)
    }

    /** D18: reads an OPF- or document-relative href for the WebView virtual asset loader. */
    fun readAsset(href: String): Pair<String, ByteArray> {
        val path = resolveHref(if (href.startsWith('/')) "" else opfPath, href)
        return readAssetPath(path)
    }

    override fun close() {
        runCatching { zip?.close() }
    }

    private fun readContainerPath(): String {
        val container = parseXml(readEntryBytes("META-INF/container.xml"))
        val rootfile = descendants(container, "rootfile").firstOrNull()
            ?: throw RenderException("EPUB container.xml has no rootfile", "UNSUPPORTED_FORMAT")
        val fullPath = attr(rootfile, "full-path")
            ?: throw RenderException("EPUB rootfile has no full-path", "UNSUPPORTED_FORMAT")
        return normalizeEpubPath(fullPath)
    }

    private fun parseManifest(opf: Document): List<ManifestItem> {
        val manifest = descendants(opf, "manifest").firstOrNull()
            ?: throw RenderException("EPUB OPF has no manifest", "UNSUPPORTED_FORMAT")
        return childElements(manifest, "item").mapNotNull { element ->
            val id = attr(element, "id")
            val href = attr(element, "href")
            if (id == null || href == null) null
            else ManifestItem(id, href, attr(element, "media-type") ?: "", attr(element, "properties") ?: "")
        }
    }

    private fun parseSpine(opf: Document, manifest: List<ManifestItem>): List<SpineItem> {
        val spineElement = descendants(opf, "spine").firstOrNull()
            ?: throw RenderException("EPUB OPF has no spine", "UNSUPPORTED_FORMAT")
        val byId = manifest.associateBy { it.id }
        val result = mutableListOf<SpineItem>()
        childElements(spineElement, "itemref").forEachIndexed { position, element ->
            val idref = attr(element, "idref") ?: return@forEachIndexed
            if (attr(element, "linear") == "no") return@forEachIndexed
            val item = byId[idref] ?: return@forEachIndexed
            result += SpineItem(idref, item.href, item.mediaType, null, 2 * (position + 1))
        }
        return result
    }

    private fun buildToc(opf: Document): List<Pair<String, String>> {
        val navHref = navPath ?: tocGuideHref(opf)
        if (navHref != null) {
            val parsed = try {
                parseXml(readEntryBytes(navHref))
            } catch (e: RenderException) {
                if (e.code == "UNSAFE_ARCHIVE") throw e
                null
            } catch (e: Exception) {
                null
            }
            if (parsed != null) {
                val nav = findNavElement(parsed)
                if (nav != null) {
                    val entries = mutableListOf<Pair<String, String>>()
                    collectNav(nav, navHref, entries, 0)
                    if (entries.isNotEmpty()) return entries
                }
                val ncxEntries = collectNcx(parsed, navHref)
                if (ncxEntries.isNotEmpty()) return ncxEntries
            }
        }
        return emptyList()
    }

    private fun tocGuideHref(opf: Document): String? {
        val guide = descendants(opf, "guide").firstOrNull() ?: return null
        val reference = childElements(guide, "reference").firstOrNull {
            attr(it, "type") == "toc"
        } ?: return null
        return attr(reference, "href")?.let { resolveHref(opfPath, it) }
    }

    private fun findNavElement(doc: Document): Element? {
        val navs = descendants(doc, "nav")
        return navs.firstOrNull { attr(it, "type") == "toc" } ?: navs.firstOrNull()
    }

    private fun collectNav(
        node: Element,
        documentPath: String,
        out: MutableList<Pair<String, String>>,
        depth: Int,
    ) {
        for (child in childElements(node)) {
            when (localName(child)) {
                "ol", "ul" -> collectNav(child, documentPath, out, depth)
                "li" -> {
                    val link = childElements(child, "a").firstOrNull()
                    val href = link?.let { attr(it, "href") }
                    val title = link?.let { textOf(it) }
                    if (href != null && !title.isNullOrBlank()) {
                        val index = spineIndexForHref(documentPath, href)
                        if (index >= 0) {
                            out += ("  ".repeat(depth) + title.trim()) to cfiFor(index)
                        }
                    }
                    collectNav(child, documentPath, out, depth + 1)
                }
            }
        }
    }

    private fun collectNcx(doc: Document, documentPath: String): List<Pair<String, String>> {
        val out = mutableListOf<Pair<String, String>>()
        fun walk(node: Element, depth: Int) {
            for (child in childElements(node)) {
                if (localName(child) != "navPoint") continue
                val label = firstElement(child, "navLabel")?.let { textOf(it) }.orEmpty()
                val src = firstElement(child, "content")?.let { attr(it, "src") }
                if (!label.isBlank() && src != null) {
                    val index = spineIndexForHref(documentPath, src)
                    if (index >= 0) {
                        out += ("  ".repeat(depth) + label.trim()) to cfiFor(index)
                    }
                }
                walk(child, depth + 1)
            }
        }
        val navMap = descendants(doc, "navMap").firstOrNull()
        if (navMap != null) walk(navMap, 0)
        return out
    }

    private fun spineIndexForHref(documentPath: String, href: String): Int {
        val target = resolveHref(documentPath, href)
        return spine.indexOfFirst { resolveHref(opfPath, it.href) == target }
    }

    private fun readEntryBytes(path: String): ByteArray {
        val activeZip = zip ?: throw CacheLimitException("page beyond cache cap")
        val normalized = normalizeEpubPath(path)
        val entry = entries[normalized]
            ?: throw RenderException("Missing EPUB asset: $normalized", "INVALID_ARCHIVE")
        return try {
            activeZip.getInputStream(entry).use { ArchiveValidator.readEntryBytes(it, entry.size) }
        } catch (e: IOException) {
            throw RenderException("Unreadable EPUB asset: $normalized", "INVALID_ARCHIVE")
        }
    }

    private fun mediaTypeFor(path: String): String {
        val normalized = normalizeEpubPath(path)
        return mediaTypes[normalized] ?: defaultMimeFor(normalized)
    }

    private fun parseXml(bytes: ByteArray): Document {
        // D33/SEC-07: Android's XML parser does not expose all Apache Xerces
        // features. Reject DTD/ENTITY declarations at content level (fail closed
        // for XXE) and apply every hardening feature the parser supports.
        val text = bytes.toString(Charsets.UTF_8)
        if (text.contains("<!DOCTYPE", ignoreCase = true) ||
            text.contains("<!ENTITY", ignoreCase = true)
        ) {
            throw RenderException("EPUB XML declares a DTD or entity", "UNSAFE_ARCHIVE")
        }
        val factory = DocumentBuilderFactory.newInstance().apply {
            isNamespaceAware = true
            isExpandEntityReferences = false
            runCatching { isXIncludeAware = false }
            runCatching { setFeature(javax.xml.XMLConstants.FEATURE_SECURE_PROCESSING, true) }
            val hardening = listOf(
                "http://apache.org/xml/features/disallow-doctype-decl" to true,
                "http://xml.org/sax/features/external-general-entities" to false,
                "http://xml.org/sax/features/external-parameter-entities" to false,
                "http://apache.org/xml/features/nonvalidating/load-external-dtd" to false,
            )
            for ((feature, value) in hardening) {
                runCatching { setFeature(feature, value) }
            }
        }
        return try {
            val builder = factory.newDocumentBuilder().apply {
                setEntityResolver { _, _ -> InputSource(ByteArrayInputStream(ByteArray(0))) }
            }
            builder.parse(ByteArrayInputStream(bytes))
        } catch (e: Exception) {
            throw RenderException("Malformed EPUB XML: ${e.message}", "INVALID_ARCHIVE")
        }
    }

    private data class ManifestItem(
        val id: String,
        val href: String,
        val mediaType: String,
        val properties: String,
    )

    private data class SpineItem(
        val id: String,
        val href: String,
        val mediaType: String,
        val title: String?,
        val cfiStep: Int,
    )

    private companion object {
        const val ASSET_BASE_URL = "https://locus.invalid/epub/"
    }
}

private val CFI_PATTERN = Regex("^epubcfi\\(/6/(\\d+)(?:\\[[^\\]]*\\])?")

/** Returns the even OPF itemref step after /6/, or null when the CFI is not spine-anchored. */
internal fun parseCfi(cfi: String): Int? {
    val match = CFI_PATTERN.find(cfi.trim()) ?: return null
    val step = match.groupValues[1].toIntOrNull() ?: return null
    return step.takeIf { it > 0 && it % 2 == 0 }
}

/** Resolves an EPUB href against a base path inside the ZIP, rejecting escapes above root. */
internal fun resolveHref(basePath: String, href: String): String {
    val raw = href.substringBefore('#').substringBefore('?')
    val combined = if (raw.startsWith('/')) raw.removePrefix("/") else {
        val dir = basePath.substringBeforeLast('/', "")
        if (dir.isEmpty()) raw else "$dir/$raw"
    }
    return collapseEpubPath(combined, allowDotDot = true)
}

internal fun normalizeEpubPath(path: String): String = collapseEpubPath(path, allowDotDot = false)

private fun collapseEpubPath(path: String, allowDotDot: Boolean): String {
    val decoded = percentDecode(path.replace('\\', '/'))
    val parts = ArrayDeque<String>()
    for (segment in decoded.split('/')) {
        when (segment) {
            "", "." -> Unit
            ".." -> {
                if (!allowDotDot || parts.isEmpty()) {
                    throw RenderException("EPUB path traversal rejected: $path", "UNSAFE_ARCHIVE")
                }
                parts.removeLast()
            }
            else -> parts.addLast(segment)
        }
    }
    val result = parts.joinToString("/")
    if (!ArchiveValidator.isSafePath(result)) {
        throw RenderException("EPUB path traversal rejected: $path", "UNSAFE_ARCHIVE")
    }
    return result
}

internal fun percentDecode(value: String): String {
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

internal fun encodeUrlPath(path: String): String {
    val allowed = "ABCDEFGHIJKLMNOPQRSTUVWXYZ" +
        "abcdefghijklmnopqrstuvwxyz" +
        "0123456789-._~/"
    val out = StringBuilder()
    for (byte in path.toByteArray(Charsets.UTF_8)) {
        val char = (byte.toInt() and 0xFF).toChar()
        if (char in allowed) out.append(char) else out.append('%').append(
            (byte.toInt() and 0xFF).toString(16).uppercase().padStart(2, '0'),
        )
    }
    return out.toString()
}

internal fun defaultMimeFor(path: String): String =
    when (path.substringAfterLast('.').lowercase()) {
        "xhtml", "html", "htm" -> "application/xhtml+xml"
        "css" -> "text/css"
        "js" -> "text/javascript"
        "jpg", "jpeg" -> "image/jpeg"
        "png" -> "image/png"
        "gif" -> "image/gif"
        "webp" -> "image/webp"
        "svg" -> "image/svg+xml"
        "otf" -> "font/otf"
        "ttf" -> "font/ttf"
        "woff" -> "font/woff"
        "woff2" -> "font/woff2"
        "ncx" -> "application/x-dtbncx+xml"
        else -> "application/octet-stream"
    }

private fun localName(node: Node): String = node.localName ?: node.nodeName.substringAfter(':')

private fun attr(element: Element, name: String): String? {
    val direct = element.getAttribute(name)
    if (direct.isNotEmpty()) return direct
    val noNamespace = element.getAttributeNS(null, name)
    if (noNamespace.isNotEmpty()) return noNamespace
    val attributes = element.attributes
    for (i in 0 until attributes.length) {
        val candidate = attributes.item(i)
        if (localName(candidate) == name && candidate.nodeValue.isNotEmpty()) return candidate.nodeValue
    }
    return null
}

private fun childElements(parent: Node, name: String? = null): List<Element> {
    val result = mutableListOf<Element>()
    var child = parent.firstChild
    while (child != null) {
        if (child.nodeType == Node.ELEMENT_NODE && (name == null || localName(child) == name)) {
            result += child as Element
        }
        child = child.nextSibling
    }
    return result
}

private fun firstElement(parent: Node, name: String): Element? =
    childElements(parent, name).firstOrNull()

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

private fun textOf(element: Element): String {
    val text = StringBuilder()
    var child = element.firstChild
    while (child != null) {
        if (child.nodeType == Node.TEXT_NODE || child.nodeType == Node.CDATA_SECTION_NODE) {
            text.append(child.nodeValue)
        } else if (child.nodeType == Node.ELEMENT_NODE) {
            text.append(textOf(child as Element))
        }
        child = child.nextSibling
    }
    return text.toString()
}
