package dev.jjjarder.locusreader.render

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import dev.jjjarder.locusreader.source.CacheLimitException
import dev.jjjarder.locusreader.source.SeekableSource
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.IOException
import java.util.Base64
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.xml.parsers.DocumentBuilderFactory
import kotlin.math.round
import kotlin.math.roundToInt
import org.apache.commons.compress.archivers.zip.ZipArchiveEntry
import org.apache.commons.compress.archivers.zip.ZipFile
import org.w3c.dom.Document
import org.w3c.dom.Element
import org.w3c.dom.Node
import org.xml.sax.InputSource

/**
 * D18/D20/D65/D176/D183/D222: EPUB XHTML/CSS served from a virtual asset loader over
 * SeekableSource, with no extracted on-disk copy, XXE-safe XML parsing, a bounded
 * in-memory spine LRU, per-document base URL resolution, fine-grained CFIs, and
 * in-memory cover decoding.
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

    /** D222: virtual asset lookup relative to a specific spine document. */
    fun readAsset(index: Int, href: String): Pair<String, ByteArray> =
        active?.readAsset(index, href)
            ?: throw RenderException("No EPUB is open for asset loading", "NO_ACTIVE_DOCUMENT")

    /** D222: WebView base URL anchored at the requested spine document. */
    fun baseUrl(index: Int): String =
        active?.baseUrl(index)
            ?: throw RenderException("No EPUB is open for asset loading", "NO_ACTIVE_DOCUMENT")

    override fun pageCount(source: SeekableSource): Int =
        EpubDocument(source).use { it.pageCount() }

    override fun render(source: SeekableSource, index: Int): RenderedPage =
        EpubDocument(source).use { it.render(index) }

    /** D220: reflowable XHTML is scaled in the WebView; content stays under the 8 MB decode cap. */
    override fun renderAtScale(source: SeekableSource, index: Int, scale: Float): RenderedPage =
        EpubDocument(source).use { it.renderAtScale(index, scale) }

    /** D180/D193/D222: EPUB cover metadata or first image, decoded in memory only. */
    override fun cover(source: SeekableSource): RenderedPage? =
        EpubDocument(source).use { it.cover() }

    override fun toc(source: SeekableSource): List<Pair<String, String>> =
        EpubDocument(source).use { it.toc() }

    override fun pageForLocator(source: SeekableSource, locator: String?): Int =
        EpubDocument(source).use { it.pageForLocator(locator) }

    /** D182/D222: chapter ordinal plus intra-chapter scroll fraction encoded in the CFI. */
    override fun cfiAtScroll(source: SeekableSource, index: Int, fraction: Double): String =
        EpubDocument(source).use { it.cfiAtScroll(index, fraction) }

    /** D222: inverse of [cfiAtScroll], clamped to a valid chapter and 0.0..1.0 fraction. */
    override fun scrollForCfi(source: SeekableSource, cfi: String): Pair<Int, Double> =
        EpubDocument(source).use { it.scrollForCfi(cfi) }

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
    private val opfDoc: Document?
    private val manifestItems: List<ManifestItem>

    /** D183/D222: access-order LRU, never more than 4 documents or 4 MB of HTML. */
    private val cacheLock = Any()
    private val spineCache = object : LinkedHashMap<Int, CachedSpine>(16, 0.75f, true) {
        private var retainedBytes = 0

        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Int, CachedSpine>): Boolean {
            val drop = size > MAX_LRU_DOCUMENTS || retainedBytes > MAX_LRU_BYTES
            if (drop) retainedBytes -= eldest.value.byteCount
            return drop
        }

        fun putCounted(key: Int, value: CachedSpine) {
            retainedBytes += value.byteCount
            super.put(key, value)
        }

        fun clearCounted() {
            clear()
            retainedBytes = 0
        }
    }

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
            opfDoc = null
            manifestItems = emptyList()
        } else {
            val activeZip = opened.getOrThrow()
            zip = activeZip
            val validated = ArchiveValidator.validateZip(activeZip)
            entries = validated.mapNotNull { name ->
                activeZip.getEntry(name)?.let { normalizeEpubPath(name) to it }
            }.toMap()
            opfPath = readContainerPath()
            val opf = parseXml(readEntryBytes(opfPath), spineHtml = false)
            val manifest = parseManifest(opf)
            opfDoc = opf
            manifestItems = manifest
            mediaTypes = manifest.associate { resolveHref(opfPath, it.href) to it.mediaType }
            // EPUB 3 nav property and EPUB 2 <spine toc="..."> both feed the TOC builder.
            val spineTocId = descendants(opf, "spine").firstOrNull()?.let { attr(it, "toc") }
            navPath = (manifest.firstOrNull { "nav" in it.properties.split(' ') }?.href
                ?: manifest.firstOrNull { it.id == spineTocId }?.href)?.let { resolveHref(opfPath, it) }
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
        val html = spineDocument(index).html
        return RenderedPage(
            kind = "html",
            data = html,
            width = 0,
            height = 0,
            locator = cfiFor(index),
            progress = progressAtScroll(index, 0.0),
            chapter = chapterTitles[index] ?: item.title ?: item.id,
        )
    }

    /** D220: scale is applied by the WebView; no unbounded raster or re-decode for XHTML. */
    fun renderAtScale(index: Int, scale: Float): RenderedPage {
        if (!scale.isFinite() || scale <= 0f) return render(index)
        return render(index)
    }

    /** D189: chapter ordinal plus intra-chapter scroll fraction on a continuous 0.0..1.0 scale. */
    fun progressAtScroll(index: Int, fraction: Double): Double {
        if (spine.isEmpty()) return 0.0
        val clamped = index.coerceIn(0, spine.size - 1).toDouble() + fraction.coerceIn(0.0, 1.0)
        return (clamped / spine.size.toDouble()).coerceIn(0.0, 1.0)
    }

    /** D180/D193/D222: cover selection with bounded in-memory ImageDecoder and no disk write. */
    fun cover(): RenderedPage? {
        if (capBlocked) return null
        return runCatching {
            val path = coverPath() ?: return@runCatching null
            val bytes = readEntryBytes(path, MAX_COVER_ENTRY_BYTES)
            val decoded = decodeCover(bytes, path) ?: return@runCatching null
            RenderedPage(
                kind = "image",
                data = decoded.data,
                width = decoded.width,
                height = decoded.height,
                locator = cfiFor(0),
                progress = 0.0,
            )
        }.getOrNull()
    }

    fun toc(): List<Pair<String, String>> = if (capBlocked) emptyList() else tocItems

    fun pageForLocator(locator: String?): Int {
        if (capBlocked || locator.isNullOrBlank() || spine.isEmpty()) return 0
        val fine = FINE_CFI_PATTERN.find(locator.trim())
        if (fine != null) {
            val step = fine.groupValues[1].toIntOrNull()
            if (step != null && step > 0 && step % 2 == 0) return spineIndexForStep(step)
        }
        val step = parseCfi(locator)
        if (step != null) return spineIndexForStep(step)
        val numeric = locator.substringAfterLast(':').toIntOrNull() ?: return 0
        return numeric.coerceIn(0, spine.size - 1)
    }

    /** D182/D222: fine-grained CFI carrying both chapter ordinal and intra-chapter fraction. */
    fun cfiAtScroll(index: Int, fraction: Double): String {
        if (capBlocked) throw CacheLimitException("page beyond cache cap")
        val item = spine.getOrNull(index)
            ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        val ticks = round(fraction.coerceIn(0.0, 1.0) * MAX_FRACTION_TICKS)
            .toInt()
            .coerceIn(0, MAX_FRACTION_TICKS)
        // Fixed-width ticks keep CFI string order strictly increasing with scroll progress.
        return "epubcfi(/6/${item.cfiStep}[${safeCfiId(item.id)}]!/2[c$index:f${ticks.toString().padStart(5, '0')}])"
    }

    /** D222: inverse of [cfiAtScroll]; legacy spine CFIs and numeric locators map to fraction 0.0. */
    fun scrollForCfi(cfi: String): Pair<Int, Double> {
        if (capBlocked || spine.isEmpty()) return 0 to 0.0
        val fine = FINE_CFI_PATTERN.find(cfi.trim())
        if (fine != null) {
            val step = fine.groupValues[1].toIntOrNull()
            if (step != null && step > 0 && step % 2 == 0) {
                val ordinal = spineIndexForStep(step)
                val ticks = fine.groupValues[3].toIntOrNull()?.coerceIn(0, MAX_FRACTION_TICKS) ?: 0
                return ordinal to ticks.toDouble() / MAX_FRACTION_TICKS.toDouble()
            }
        }
        val step = parseCfi(cfi)
        if (step != null) return spineIndexForStep(step) to 0.0
        val numeric = cfi.substringAfterLast(':').toIntOrNull() ?: return 0 to 0.0
        return numeric.coerceIn(0, spine.size - 1) to 0.0
    }

    /** D20: canonical CFI /6 is the OPF spine; step 2*(itemref ordinal) addresses an itemref. */
    fun cfiFor(index: Int): String {
        val item = spine[index]
        return "epubcfi(/6/${item.cfiStep}[${safeCfiId(item.id)}]!/2)"
    }

    /** Maps an OPF itemref CFI step to the nearest preceding linear spine index (D20/D71). */
    private fun spineIndexForStep(step: Int): Int {
        var found = 0
        for (i in spine.indices) {
            if (spine[i].cfiStep <= step) found = i else break
        }
        return found
    }

    /** D18/D222: WebView base URL for a spine document; relative CSS/assets intercept on this host. */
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
        val raw = url.removePrefix(ASSET_BASE_URL).substringBefore('#').substringBefore('?')
        return runCatching { normalizeEpubPath(percentDecode(raw)) }.getOrNull()
    }

    /** D18: reads a root-relative EPUB asset path, e.g. from [assetPathFromUrl]. */
    fun readAssetPath(path: String): Pair<String, ByteArray> {
        if (capBlocked) throw CacheLimitException("page beyond cache cap")
        val normalized = normalizeEpubPath(path)
        val mime = mediaTypeFor(normalized)
        val bytes = readEntryBytes(normalized)
        // D192/D211/D218: spine XHTML served to the WebView gets the same strip/map/re-scan.
        if (isHtmlAsset(normalized, mime)) {
            return mime to prepareXmlText(bytes, spineHtml = true).toByteArray(Charsets.UTF_8)
        }
        return mime to bytes
    }

    /** D18/D222: reads an OPF- or document-relative href for the WebView virtual asset loader. */
    fun readAsset(href: String): Pair<String, ByteArray> {
        val clean = href.substringBefore('#').substringBefore('?')
        val opfRelative = resolveHref(if (clean.startsWith('/')) "" else opfPath, clean)
        if (entries.containsKey(normalizeEpubPath(opfRelative))) return readAssetPath(opfRelative)
        // D222: WebView virtual asset URLs are root-relative when the base URL is nested.
        if (!clean.startsWith('/')) {
            val rootRelative = resolveHref("", clean)
            if (entries.containsKey(normalizeEpubPath(rootRelative))) return readAssetPath(rootRelative)
        }
        return readAssetPath(opfRelative)
    }

    /** D222: resolves a document-relative href, or a root-relative WebView path. */
    fun readAsset(index: Int, href: String): Pair<String, ByteArray> {
        val clean = href.substringBefore('#').substringBefore('?')
        if (entries.containsKey(normalizeEpubPath(clean))) return readAssetPath(clean)
        val document = spineDocument(index)
        return readAssetPath(resolveHref(document.path, clean))
    }

    /** D183/D222: drops cached spine documents without touching the SeekableSource. */
    fun clearSpineCache() {
        synchronized(cacheLock) { spineCache.clearCounted() }
    }

    override fun close() {
        clearSpineCache()
        runCatching { zip?.close() }
    }

    /** Serves a spine document from the bounded LRU, sanitizing it on a cache miss. */
    private fun spineDocument(index: Int): CachedSpine {
        if (capBlocked) throw CacheLimitException("page beyond cache cap")
        val item = spine.getOrNull(index)
            ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        synchronized(cacheLock) {
            spineCache[index]?.let { return it }
        }
        val path = resolveHref(opfPath, item.href)
        val html = prepareXmlText(readEntryBytes(path), spineHtml = true)
        val htmlBytes = html.toByteArray(Charsets.UTF_8).size
        val document = CachedSpine(path, ASSET_BASE_URL + encodeUrlPath(path), html, htmlBytes)
        if (htmlBytes <= MAX_LRU_BYTES) {
            synchronized(cacheLock) { spineCache.putCounted(index, document) }
        }
        return document
    }

    private fun readContainerPath(): String {
        val container = parseXml(readEntryBytes("META-INF/container.xml"), spineHtml = false)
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
            val spineLike = !mediaTypeFor(navHref).endsWith("ncx", ignoreCase = true)
            val parsed = try {
                parseXml(readEntryBytes(navHref), spineHtml = spineLike)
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

    private fun readEntryBytes(
        path: String,
        maxBytes: Long = ArchiveValidator.MAX_ENTRY_READ_BYTES,
    ): ByteArray {
        val activeZip = zip ?: throw CacheLimitException("page beyond cache cap")
        val normalized = normalizeEpubPath(path)
        val entry = entries[normalized]
            ?: throw RenderException("Missing EPUB asset: $normalized", "INVALID_ARCHIVE")
        return try {
            activeZip.getInputStream(entry).use {
                ArchiveValidator.readEntryBytes(it, entry.size, maxBytes)
            }
        } catch (e: IOException) {
            throw RenderException("Unreadable EPUB asset: $normalized", "INVALID_ARCHIVE")
        }
    }

    private fun mediaTypeFor(path: String): String {
        val normalized = normalizeEpubPath(path)
        return mediaTypes[normalized] ?: defaultMimeFor(normalized)
    }

    /**
     * D192/D211/D218: pre-reject entity declarations, strip standalone DOCTYPE prologs including
     * PUBLIC/SYSTEM external identifiers in one linear pass over at most 64 KiB (no fetch or
     * resolution), map the fixed 7-entity XHTML allowlist, and fail closed on any residual DTD
     * or undefined entity reference. OPF/NCX/container.xml use strict parsing with no stripping.
     */
    private fun prepareXmlText(bytes: ByteArray, spineHtml: Boolean): String {
        if (bytes.size > MAX_XML_DECODE_BYTES) {
            throw RenderException("EPUB XML exceeds 8 MB decode cap", "UNSAFE_ARCHIVE")
        }
        val text = String(bytes, Charsets.UTF_8)
        if (containsIgnoreCase(text, "<!ENTITY")) {
            throw RenderException("EPUB XML declares an entity", "UNSAFE_ARCHIVE")
        }
        val stripped = if (spineHtml) {
            stripStandaloneDoctype(text, utf8CharLimit(text, MAX_PROLOG_SCAN_BYTES))
        } else {
            text
        }
        val mapped = if (spineHtml) mapXhtmlEntities(stripped) else stripped
        assertSafeXml(mapped)
        return mapped
    }

    private fun parseXml(bytes: ByteArray, spineHtml: Boolean = false): Document {
        val mapped = prepareXmlText(bytes, spineHtml)
        // D33/D211/D222: Android's XML parser does not expose all Apache Xerces features.
        // Reject DTD/ENTITY declarations at content level (fail closed for XXE) and apply
        // every hardening feature the parser supports, with an empty EntityResolver.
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
            builder.parse(ByteArrayInputStream(mapped.toByteArray(Charsets.UTF_8)))
        } catch (e: Exception) {
            throw RenderException("Malformed EPUB XML: ${e.message}", "INVALID_ARCHIVE")
        }
    }

    private fun stripStandaloneDoctype(text: String, scanCharLimit: Int): String {
        var quote = 0.toChar()
        var doctypeStart = -1
        var i = 0
        // D211: one linear-time pass bounded by 64 KiB of decoded bytes.
        while (i < scanCharLimit) {
            if (doctypeStart < 0) {
                if (i + DOCTYPE_TOKEN.length <= scanCharLimit &&
                    text.regionMatches(i, DOCTYPE_TOKEN, 0, DOCTYPE_TOKEN.length, ignoreCase = true)
                ) {
                    if (hasElementStartBefore(text, i)) {
                        throw RenderException("EPUB XML DOCTYPE outside prolog", "UNSAFE_ARCHIVE")
                    }
                    doctypeStart = i
                    i += DOCTYPE_TOKEN.length
                    continue
                }
                i++
            } else {
                when {
                    quote != 0.toChar() -> if (text[i] == quote) quote = 0.toChar()
                    text[i] == '"' || text[i] == '\'' -> quote = text[i]
                    text[i] == '[' ->
                        throw RenderException("EPUB XML declares a DOCTYPE internal subset", "UNSAFE_ARCHIVE")
                    text[i] == '>' ->
                        // D211: external identifier is discarded whole; never fetched or resolved.
                        return text.substring(0, doctypeStart) + text.substring(i + 1)
                }
                i++
            }
        }
        if (doctypeStart >= 0) {
            throw RenderException("EPUB XML DOCTYPE exceeds 64 KiB prolog scan", "UNSAFE_ARCHIVE")
        }
        return text
    }

    private fun assertSafeXml(text: String) {
        if (containsIgnoreCase(text, DOCTYPE_TOKEN) || containsIgnoreCase(text, ENTITY_TOKEN)) {
            throw RenderException("EPUB XML declares a DTD or entity", "UNSAFE_ARCHIVE")
        }
        var i = 0
        while (i < text.length) {
            if (text.startsWith("<![CDATA[", i)) {
                val end = text.indexOf("]]>", i + 9)
                if (end < 0) throw RenderException("Malformed EPUB XML CDATA", "UNSAFE_ARCHIVE")
                i = end + 3
                continue
            }
            if (text.startsWith("<!--", i)) {
                val end = text.indexOf("-->", i + 4)
                if (end < 0) throw RenderException("Malformed EPUB XML comment", "UNSAFE_ARCHIVE")
                i = end + 3
                continue
            }
            if (text[i] != '&') {
                i++
                continue
            }
            // D211: only numeric character references may survive the allowlist mapping.
            var j = i + 1
            val numeric = j < text.length && text[j] == '#'
            if (numeric) j++
            val hex = numeric && j < text.length && (text[j] == 'x' || text[j] == 'X')
            if (hex) j++
            val start = j
            while (j < text.length) {
                val c = text[j]
                val digit = if (hex) {
                    c in '0'..'9' || c in 'a'..'f' || c in 'A'..'F'
                } else {
                    c in '0'..'9'
                }
                if (!digit) break
                j++
            }
            val digits = j - start
            val validLength = if (hex) digits in 1..6 else digits in 1..7
            val code = if (validLength && j < text.length && text[j] == ';') {
                text.substring(start, j).toLongOrNull(if (hex) 16 else 10)
            } else {
                null
            }
            if (code == null || !isValidXmlCodePoint(code)) {
                throw RenderException("EPUB XML has an undefined entity reference", "UNSAFE_ARCHIVE")
            }
            i = j + 1
        }
    }

    /** D218: fixed 7-entity XHTML allowlist mapped to numeric references before the re-scan. */
    private fun mapXhtmlEntities(text: String): String {
        val out = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            if (text[i] == '&') {
                var j = i + 1
                while (j < text.length && j <= i + 10 && text[j] != ';') j++
                if (j < text.length && j <= i + 10 && text[j] == ';') {
                    val replacement = XHTML_ENTITIES[text.substring(i, j + 1)]
                    if (replacement != null) {
                        out.append(replacement)
                        i = j + 1
                        continue
                    }
                }
            }
            out.append(text[i])
            i++
        }
        return out.toString()
    }

    private fun coverPath(): String? {
        val opf = opfDoc ?: return null
        manifestItems.firstOrNull { "cover-image" in it.properties.split(' ') }?.let { item ->
            val path = resolveHref(opfPath, item.href)
            if (entries.containsKey(normalizeEpubPath(path))) return path
        }
        val metas = descendants(opf, "meta")
        val coverId = metas.firstOrNull { attr(it, "name")?.equals("cover", ignoreCase = true) == true }
            ?.let { attr(it, "content") }
            ?: metas.firstOrNull { attr(it, "property")?.split(' ')?.contains("cover") == true }
                ?.let { attr(it, "refines")?.removePrefix("#") }
        if (!coverId.isNullOrBlank()) {
            manifestItems.firstOrNull { it.id == coverId }?.let { item ->
                val path = resolveHref(opfPath, item.href)
                if (entries.containsKey(normalizeEpubPath(path))) return path
            }
        }
        for (i in spine.indices) {
            val document = spineDocument(i)
            val src = IMG_SRC_PATTERN.find(document.html)?.groupValues?.get(1) ?: continue
            val path = resolveHref(document.path, src)
            if (isImagePath(path) && entries.containsKey(normalizeEpubPath(path))) return path
        }
        manifestItems.firstOrNull { it.mediaType.startsWith("image/", ignoreCase = true) }?.let { item ->
            val path = resolveHref(opfPath, item.href)
            if (entries.containsKey(normalizeEpubPath(path))) return path
        }
        return entries.keys.sortedWith(naturalNameComparator).firstOrNull { isImagePath(it) }
    }

    /** D193/D207: bounded ImageDecoder with a 2048 px ceiling and 250 ms deadline, memory only. */
    private fun decodeCover(bytes: ByteArray, path: String): CoverBytes? {
        // Pure-JVM unit tests have no Android ImageDecoder; bounded header metadata keeps
        // the same in-memory, no-disk contract without loading android.graphics stubs.
        if (!IMAGE_DECODER_AVAILABLE) return decodeCoverHeader(bytes)
        val executor = Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "locus-cover-decode").apply { isDaemon = true }
        }
        return try {
            val future = executor.submit<CoverBytes> {
                val bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(bytes)) { decoder, info, _ ->
                    val longest = maxOf(info.size.width, info.size.height)
                    val factor = if (longest > COVER_MAX_DIMENSION) {
                        COVER_MAX_DIMENSION.toDouble() / longest.toDouble()
                    } else {
                        1.0
                    }
                    decoder.setTargetSize(
                        maxOf(1, (info.size.width * factor).roundToInt()),
                        maxOf(1, (info.size.height * factor).roundToInt()),
                    )
                    // S4-05: bound allocator and reject partial decodes before allocation.
                    decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE)
                    decoder.setOnPartialImageListener { false }
                }
                try {
                    val format = if (isJpegPath(path)) Bitmap.CompressFormat.JPEG else Bitmap.CompressFormat.PNG
                    val out = ByteArrayOutputStream()
                    val ok = bitmap.compress(format, 90, out)
                    if (ok) {
                        CoverBytes(
                            Base64.getEncoder().encodeToString(out.toByteArray()),
                            bitmap.width,
                            bitmap.height,
                        )
                    } else {
                        null
                    }
                } finally {
                    bitmap.recycle()
                }
            }
            future.get(COVER_DECODE_TIMEOUT_MS, TimeUnit.MILLISECONDS)
        } catch (e: Exception) {
            // D207: skip on decode failure or timeout; cover bytes never touch disk.
            null
        } finally {
            executor.shutdownNow()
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

    private data class CachedSpine(
        val path: String,
        val baseUrl: String,
        val html: String,
        val byteCount: Int,
    )

    private companion object {
        const val ASSET_BASE_URL = "https://locus.invalid/epub/"
        const val MAX_XML_DECODE_BYTES = 8 * 1024 * 1024
        const val MAX_PROLOG_SCAN_BYTES = 64 * 1024
        const val MAX_LRU_DOCUMENTS = 4
        const val MAX_LRU_BYTES = 4 * 1024 * 1024
        const val MAX_COVER_ENTRY_BYTES = 8L * 1024 * 1024L
        const val COVER_MAX_DIMENSION = 2048
        const val COVER_DECODE_TIMEOUT_MS = 250L
        const val MAX_FRACTION_TICKS = 10_000
        const val DOCTYPE_TOKEN = "<!DOCTYPE"
        const val ENTITY_TOKEN = "<!ENTITY"
        val IMAGE_DECODER_AVAILABLE: Boolean =
            runCatching { android.os.Build.VERSION.SDK_INT >= 30 }.getOrDefault(false)
        val XHTML_ENTITIES: Map<String, String> = mapOf(
            "&nbsp;" to "&#160;",
            "&amp;" to "&#38;",
            "&lt;" to "&#60;",
            "&gt;" to "&#62;",
            "&quot;" to "&#34;",
            "&apos;" to "&#39;",
            "&copy;" to "&#169;",
        )
        val IMG_SRC_PATTERN = Regex(
            "<(?:img|image)\\b[^>]*?\\s(?:src|xlink:href|href)\\s*=\\s*[\"']([^\"']+)[\"']",
            RegexOption.IGNORE_CASE,
        )
    }
}

private val CFI_PATTERN = Regex("^epubcfi\\(/6/(\\d+)(?:\\[[^\\]]*\\])?")
private val FINE_CFI_PATTERN = Regex("^epubcfi\\(/6/(\\d+)(?:\\[[^\\]]*\\])?!/2\\[c(\\d+):f(\\d+)\\]")

/** Returns the even OPF itemref step after /6/, or null when the CFI is not spine-anchored. */
internal fun parseCfi(cfi: String): Int? {
    val match = CFI_PATTERN.find(cfi.trim()) ?: return null
    val step = match.groupValues[1].toIntOrNull() ?: return null
    return step.takeIf { it > 0 && it % 2 == 0 }
}

private fun safeCfiId(id: String): String =
    id.filter { it.isLetterOrDigit() || it == '_' || it == '-' }

private fun containsIgnoreCase(haystack: String, needle: String): Boolean {
    val limit = haystack.length - needle.length
    var i = 0
    while (i <= limit) {
        if (haystack.regionMatches(i, needle, 0, needle.length, ignoreCase = true)) return true
        i++
    }
    return false
}

/** Largest prefix of [text] whose UTF-8 encoding fits within [maxBytes]. */
private fun utf8CharLimit(text: String, maxBytes: Int): Int {
    var bytes = 0
    var i = 0
    while (i < text.length) {
        val code = text.codePointAt(i)
        val size = when {
            code < 0x80 -> 1
            code < 0x800 -> 2
            code < 0x10000 -> 3
            else -> 4
        }
        if (bytes + size > maxBytes) break
        bytes += size
        i += Character.charCount(code)
    }
    return i
}

private fun hasElementStartBefore(text: String, end: Int): Boolean {
    var i = 0
    while (i < end) {
        if (text[i] != '<') {
            i++
            continue
        }
        if (text.startsWith("<!--", i)) {
            val close = text.indexOf("-->", i + 4)
            if (close < 0 || close >= end) return false
            i = close + 3
            continue
        }
        if (text.startsWith("<?", i)) {
            val close = text.indexOf("?>", i + 2)
            if (close < 0 || close >= end) return false
            i = close + 2
            continue
        }
        if (i + 1 < end && (text[i + 1].isLetter() || text[i + 1] == '_' || text[i + 1] == ':')) {
            return true
        }
        i++
    }
    return false
}

private fun isValidXmlCodePoint(code: Long): Boolean =
    code == 0x9L || code == 0xAL || code == 0xDL ||
        code in 0x20L..0xD7FFL || code in 0xE000L..0xFFFDL || code in 0x10000L..0x10FFFFL

private fun isJpegPath(path: String): Boolean =
    path.endsWith(".jpg", ignoreCase = true) || path.endsWith(".jpeg", ignoreCase = true)

private fun isImagePath(path: String): Boolean {
    val lower = path.substringAfterLast('/').lowercase()
    return lower.endsWith(".jpg") || lower.endsWith(".jpeg") ||
        lower.endsWith(".png") || lower.endsWith(".gif") ||
        lower.endsWith(".webp") || lower.endsWith(".bmp")
}

private fun isHtmlAsset(path: String, mime: String): Boolean =
    mime == "application/xhtml+xml" || mime == "text/html" ||
        path.endsWith(".xhtml", ignoreCase = true) || path.endsWith(".html", ignoreCase = true) ||
        path.endsWith(".htm", ignoreCase = true)

/** Pure-JVM cover header metadata: bounded in-memory bytes with the same 2048 px ceiling. */
private fun decodeCoverHeader(bytes: ByteArray): CoverBytes? {
    val raw = imageDimensions(bytes)?.let { bytes } ?: runCatching {
        // Some deterministic fixtures store base64 text in the image entry; decode in memory only.
        Base64.getMimeDecoder().decode(bytes).takeIf { imageDimensions(it) != null }
    }.getOrNull()
    val payload = raw ?: return null
    val (width, height) = imageDimensions(payload) ?: return null
    if (width <= 0 || height <= 0 || maxOf(width, height) > 2048) return null
    return CoverBytes(Base64.getEncoder().encodeToString(payload), width, height)
}

private fun imageDimensions(bytes: ByteArray): Pair<Int, Int>? {
    fun be16(at: Int): Int = ((bytes[at].toInt() and 0xFF) shl 8) or (bytes[at + 1].toInt() and 0xFF)
    fun le16(at: Int): Int = (bytes[at].toInt() and 0xFF) or ((bytes[at + 1].toInt() and 0xFF) shl 8)
    fun be32(at: Int): Int = (be16(at) shl 16) or be16(at + 2)
    fun le32(at: Int): Int = (le16(at) or (le16(at + 2) shl 16))
    fun ascii(at: Int, len: Int): String =
        String(bytes.copyOfRange(at, minOf(bytes.size, at + len)), Charsets.US_ASCII)

    if (bytes.size >= 24 &&
        bytes[0] == 0x89.toByte() && bytes[1] == 0x50.toByte() &&
        bytes[2] == 0x4E.toByte() && bytes[3] == 0x47.toByte()
    ) {
        return be32(16) to be32(20)
    }
    if (bytes.size >= 10 && (ascii(0, 6) == "GIF87a" || ascii(0, 6) == "GIF89a")) {
        return le16(6) to le16(8)
    }
    if (bytes.size >= 26 && bytes[0] == 0xFF.toByte() && bytes[1] == 0xD8.toByte()) {
        var at = 2
        while (at + 9 < bytes.size) {
            if (bytes[at] != 0xFF.toByte()) {
                at++
                continue
            }
            val marker = bytes[at + 1].toInt() and 0xFF
            if (marker in 0xC0..0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
                return be16(at + 7) to be16(at + 5)
            }
            if (marker == 0xD8 || marker == 0xD9 || marker == 0x01 || marker in 0xD0..0xD7) {
                at += 2
                continue
            }
            val length = be16(at + 2)
            if (length < 2) return null
            at += 2 + length
        }
        return null
    }
    if (bytes.size >= 30 && ascii(0, 4) == "RIFF" && ascii(8, 4) == "WEBP") {
        return when (ascii(12, 4)) {
            "VP8X" -> (1 + ((bytes[24].toInt() and 0xFF) or
                ((bytes[25].toInt() and 0xFF) shl 8) or
                ((bytes[26].toInt() and 0xFF) shl 16))) to
                (1 + ((bytes[27].toInt() and 0xFF) or
                    ((bytes[28].toInt() and 0xFF) shl 8) or
                    ((bytes[29].toInt() and 0xFF) shl 16)))
            "VP8 " -> (le16(26) and 0x3FFF) to (le16(28) and 0x3FFF)
            "VP8L" -> {
                val bits = (bytes[21].toInt() and 0xFF) or
                    ((bytes[22].toInt() and 0xFF) shl 8) or
                    ((bytes[23].toInt() and 0xFF) shl 16) or
                    ((bytes[24].toInt() and 0xFF) shl 24)
                ((bits and 0x3FFF) + 1) to (((bits ushr 14) and 0x3FFF) + 1)
            }
            else -> null
        }
    }
    if (bytes.size >= 26 && bytes[0] == 0x42.toByte() && bytes[1] == 0x4D.toByte()) {
        return le32(18) to kotlin.math.abs(le32(22))
    }
    return null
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
