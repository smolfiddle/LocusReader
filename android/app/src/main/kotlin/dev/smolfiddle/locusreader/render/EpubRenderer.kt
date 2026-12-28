package dev.smolfiddle.locusreader.render

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import dev.smolfiddle.locusreader.source.CacheLimitException
import dev.smolfiddle.locusreader.source.SeekableSource
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.IOException
import java.util.Base64
import javax.xml.XMLConstants
import javax.xml.parsers.DocumentBuilderFactory
import kotlin.math.round
import kotlin.math.roundToInt
import org.apache.commons.compress.archivers.zip.ZipFile
import org.w3c.dom.Document
import org.w3c.dom.Element
import org.w3c.dom.Node
import org.xml.sax.InputSource

/**
 * D18/D20/D65/D176/D183/D222/D232-D241/D264/D265/D303-D305/D310: EPUB XHTML/CSS served from a
 * virtual asset loader over SeekableSource, with no extracted on-disk copy, one XXE-safe XML
 * pipeline, a bounded in-memory spine LRU, per-document base URL resolution, exact fine CFIs, and
 * in-memory cover decoding.
 */
class EpubRenderer : PageRenderer, Closeable {
    @Volatile private var active: EpubDocument? = null
    @Volatile private var activeSource: SeekableSource? = null
    private val docLock = Any()

    /** Binds a document for subsequent [readAsset] calls from the WebView loader. */
    fun open(source: SeekableSource): EpubDocument = synchronized(docLock) {
        closeLocked()
        val document = EpubDocument(source)
        active = document
        activeSource = source
        document
    }

    private fun <T> withDocument(source: SeekableSource, block: (EpubDocument) -> T): T =
        synchronized(docLock) {
            val bound = active
            if (bound != null && activeSource === source) return@synchronized block(bound)
            EpubDocument(source).use { block(it) }
        }

    /** D18: virtual asset lookup by OPF-relative or EPUB-root-relative href. */
    fun readAsset(href: String): Pair<String, ByteArray> = synchronized(docLock) {
        active?.readAsset(href)
            ?: throw RenderException("No EPUB is open for asset loading", "NO_ACTIVE_DOCUMENT")
    }

    /** D222/D261/D269: virtual asset lookup relative to a specific spine document. */
    fun readAsset(index: Int, href: String): Pair<String, ByteArray> = synchronized(docLock) {
        active?.readAsset(index, href)
            ?: throw RenderException("No EPUB is open for asset loading", "NO_ACTIVE_DOCUMENT")
    }

    /** D222/WebView base URL anchored at the requested spine document. */
    fun baseUrl(index: Int): String = synchronized(docLock) {
        active?.baseUrl(index)
            ?: throw RenderException("No EPUB is open for asset loading", "NO_ACTIVE_DOCUMENT")
    }

    /** D303: uses the active document so scrolling never re-opens ZipFile. */
    fun cfiAtScroll(index: Int, fraction: Double): String = synchronized(docLock) {
        active?.cfiAtScroll(index, fraction)
            ?: throw RenderException("No EPUB is open for asset loading", "NO_ACTIVE_DOCUMENT")
    }

    /** D303: inverse mapping on the active document without re-opening ZipFile. */
    fun scrollForCfi(cfi: String): Pair<Int, Double> = synchronized(docLock) {
        active?.scrollForCfi(cfi)
            ?: throw RenderException("No EPUB is open for asset loading", "NO_ACTIVE_DOCUMENT")
    }

    /** D271/D272: locator decoding on the active document. */
    fun pageForLocator(locator: String?): Int = synchronized(docLock) {
        active?.pageForLocator(locator)
            ?: throw RenderException("No EPUB is open for asset loading", "NO_ACTIVE_DOCUMENT")
    }

    override fun pageCount(source: SeekableSource): Int =
        withDocument(source) { it.pageCount() }

    override fun render(source: SeekableSource, index: Int): RenderedPage =
        withDocument(source) { it.render(index) }

    /** D220: reflowable XHTML is scaled in the WebView; content stays under the 8 MB decode cap. */
    override fun renderAtScale(source: SeekableSource, index: Int, scale: Float): RenderedPage =
        withDocument(source) { it.renderAtScale(index, scale) }

    /** D180/D193/D222/D238: EPUB cover metadata or first image, decoded in memory only. */
    override fun cover(source: SeekableSource): RenderedPage? =
        withDocument(source) { it.cover() }

    override fun toc(source: SeekableSource): List<Pair<String, String>> =
        withDocument(source) { it.toc() }

    override fun pageForLocator(source: SeekableSource, locator: String?): Int =
        withDocument(source) { it.pageForLocator(locator) }

    /** D182/D222/D303: chapter ordinal plus intra-chapter scroll fraction encoded in the CFI. */
    override fun cfiAtScroll(source: SeekableSource, index: Int, fraction: Double): String =
        withDocument(source) { it.cfiAtScroll(index, fraction) }

    /** D222/D303: inverse of [cfiAtScroll], clamped to a valid chapter and 0.0..1.0 fraction. */
    override fun scrollForCfi(source: SeekableSource, cfi: String): Pair<Int, Double> =
        withDocument(source) { it.scrollForCfi(cfi) }

    override fun close() {
        synchronized(docLock) { closeLocked() }
    }

    private fun closeLocked() {
        active?.close()
        active = null
        activeSource = null
    }
}

/** One opened EPUB container; [close] releases the channel adapter, never the SeekableSource. */
class EpubDocument(source: SeekableSource) : Closeable {
    private val zip: ZipFile?
    private val capBlocked: Boolean
    private val index: EpubEntryIndex
    private val mediaTypes: Map<String, String>
    private val opfPath: String
    private val navPath: String?
    private val spine: List<SpineItem>
    private val chapterTitles: Map<Int, String>
    private val tocItems: List<Pair<String, String>>
    private val opfDoc: Document?
    private val manifestItems: List<ManifestItem>

    /** D183/D222/D262: access-order LRU, never more than 4 documents or 4 MB of HTML. */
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
            index = EMPTY_INDEX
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
            index = EpubEntryIndex(activeZip)
            opfPath = discoverOpfPath()
            val opf = parseXml(readEntryBytes(opfPath))
            val manifest = parseManifest(opf)
            opfDoc = opf
            manifestItems = manifest
            mediaTypes = manifest.mapNotNull { item ->
                resolveExistingHref(opfPath, item.href)?.let { it.lowercase() to item.mediaType }
            }.toMap()
            // EPUB 3 nav property and EPUB 2 <spine toc="..."> both feed the TOC builder.
            val spineTocId = descendants(opf, "spine").firstOrNull()?.let { attr(it, "toc") }
            navPath = (manifest.firstOrNull { "nav" in it.properties.split(' ') }?.href
                ?: manifest.firstOrNull { it.id == spineTocId }?.href)
                ?.let { resolveExistingHref(opfPath, it) }
            spine = parseSpine(opf, manifest)
            if (spine.isEmpty()) {
                close()
                throw RenderException("EPUB has no linear spine items", "UNSUPPORTED_FORMAT")
            }
            tocItems = buildToc(opf)
            chapterTitles = tocItems.mapNotNull { (title, locator) ->
                scrollForCfi(locator).first to title.trim()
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

    /** D180/D193/D222/D238/D269: cover selection with bounded in-memory decode and no disk write. */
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
        val trimmed = locator.trim()
        if (FINE_CFI_PATTERN.find(trimmed) != null) return scrollForCfi(trimmed).first
        val step = parseCfi(trimmed)
        if (step != null) return spineIndexForStep(step)
        val numeric = trimmed.substringAfterLast(':').toIntOrNull() ?: return 0
        return numeric.coerceIn(0, spine.size - 1)
    }

    /** D182/D222/D303: exact fine CFI from raw itemref step, linear ordinal, and 5-digit ticks. */
    fun cfiAtScroll(index: Int, fraction: Double): String {
        if (capBlocked) throw CacheLimitException("page beyond cache cap")
        val item = spine.getOrNull(index)
            ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        val ticks = round(fraction.coerceIn(0.0, 1.0) * MAX_FRACTION_TICKS)
            .toInt()
            .coerceIn(0, MAX_FRACTION_TICKS)
        // Fixed-width ticks keep CFI string order strictly increasing with scroll progress.
        return "epubcfi(/6/${item.cfiStep}[${safeCfiId(item.id)}]!/2" +
            "[c${item.linearOrdinal}:f${ticks.toString().padStart(5, '0')}])"
    }

    /** D222/D303: inverse of [cfiAtScroll]; legacy spine CFIs and numeric locators map to 0.0. */
    fun scrollForCfi(cfi: String): Pair<Int, Double> {
        if (capBlocked || spine.isEmpty()) return 0 to 0.0
        val fine = FINE_CFI_PATTERN.find(cfi.trim())
        if (fine != null) {
            val step = fine.groupValues[1].toIntOrNull()
            if (step != null && step > 0 && step % 2 == 0) {
                val ordinal = fine.groupValues[2].toIntOrNull()?.coerceIn(0, spine.size - 1) ?: 0
                val ticks = fine.groupValues[3].toIntOrNull()?.coerceIn(0, MAX_FRACTION_TICKS) ?: 0
                return ordinal to ticks.toDouble() / MAX_FRACTION_TICKS.toDouble()
            }
        }
        val step = parseCfi(cfi)
        if (step != null) return spineIndexForStep(step) to 0.0
        val numeric = cfi.substringAfterLast(':').toIntOrNull() ?: return 0 to 0.0
        return numeric.coerceIn(0, spine.size - 1) to 0.0
    }

    /** D20/D303: canonical CFI /6 is the OPF spine; step 2*(rawItemrefIndex+1) addresses itemref. */
    fun cfiFor(index: Int): String = cfiAtScroll(index, 0.0)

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
        return ASSET_BASE_URL + encodeUrlPath(resolveExistingHref(opfPath, item.href) ?: item.href)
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
        val canonical = index.canonical(normalized)
            ?: throw RenderException("Missing EPUB asset", "INVALID_ARCHIVE")
        val mime = mediaTypeFor(normalized)
        val bytes = readEntryBytes(canonical)
        // D264/D305: all XML served to the WebView gets the unified strip/map/re-scan pipeline.
        if (isHtmlAsset(canonical, mime)) {
            val html = try {
                prepareXmlText(bytes)
            } catch (e: RenderException) {
                throw RenderException(CHAPTER_OPEN_ERROR, e.code)
            }
            return mime to html.toByteArray(Charsets.UTF_8)
        }
        return mime to bytes
    }

    /** D18/D222/D240: reads an OPF-relative or root-relative href for the WebView asset loader. */
    fun readAsset(href: String): Pair<String, ByteArray> {
        val clean = href.substringBefore('#').substringBefore('?')
        if (!clean.startsWith('/')) {
            val opfRelative = resolveExistingHref(opfPath, clean)
            if (opfRelative != null) return readAssetPath(opfRelative)
        }
        val rootRelative = runCatching { normalizeEpubPath(clean) }.getOrNull()
            ?.let { index.canonical(it) }
        if (rootRelative != null) return readAssetPath(rootRelative)
        throw RenderException("Missing EPUB asset", "INVALID_ARCHIVE")
    }

    /** D222/D241/D261/D269: resolves an href relative to its own spine document directory. */
    fun readAsset(index: Int, href: String): Pair<String, ByteArray> {
        val clean = href.substringBefore('#').substringBefore('?')
        val rootRelative = if (clean.startsWith('/')) {
            runCatching { normalizeEpubPath(clean) }.getOrNull()?.let { this.index.canonical(it) }
        } else {
            null
        }
        if (rootRelative != null) return readAssetPath(rootRelative)
        val document = spineDocument(index)
        val documentRelative = resolveExistingHref(document.path, clean)
        if (documentRelative != null) return readAssetPath(documentRelative)
        val fallback = runCatching { normalizeEpubPath(clean) }.getOrNull()
            ?.let { this.index.canonical(it) }
        if (fallback != null) return readAssetPath(fallback)
        throw RenderException("Missing EPUB asset", "INVALID_ARCHIVE")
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
        val path = resolveExistingHref(opfPath, item.href)
            ?: throw RenderException(CHAPTER_OPEN_ERROR, "INVALID_ARCHIVE")
        val html = try {
            prepareXmlText(readEntryBytes(path))
        } catch (e: RenderException) {
            // D244/D287: bounded fixed code and generic copy; no book-derived exception text.
            throw RenderException(CHAPTER_OPEN_ERROR, e.code)
        }
        val htmlBytes = html.toByteArray(Charsets.UTF_8).size
        val document = CachedSpine(path, ASSET_BASE_URL + encodeUrlPath(path), html, htmlBytes)
        if (htmlBytes <= MAX_LRU_BYTES) {
            synchronized(cacheLock) { spineCache.putCounted(index, document) }
        }
        return document
    }

    /** D238/AC-415/AC-416: META-INF/container.xml rootfile first, then first .opf entry. */
    private fun discoverOpfPath(): String {
        val container = index.canonical("META-INF/container.xml")
        if (container != null) {
            val doc = parseXml(readEntryBytes(container))
            val rootfile = descendants(doc, "rootfile").firstOrNull()
            val fullPath = rootfile?.let { attr(it, "full-path") }
            if (!fullPath.isNullOrBlank()) {
                val resolved = index.canonical(resolveHref("", fullPath))
                if (resolved != null) return resolved
            }
        }
        return index.paths.sortedWith(naturalNameComparator)
            .firstOrNull { it.endsWith(".opf", ignoreCase = true) }
            ?: throw RenderException("EPUB has no OPF package document", "UNSUPPORTED_FORMAT")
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

    /** D270/D303: raw itemref index sets the CFI step; linear ordinal tracks linear itemrefs. */
    private fun parseSpine(opf: Document, manifest: List<ManifestItem>): List<SpineItem> {
        val spineElement = descendants(opf, "spine").firstOrNull()
            ?: throw RenderException("EPUB OPF has no spine", "UNSUPPORTED_FORMAT")
        val byId = manifest.associateBy { it.id }
        val result = mutableListOf<SpineItem>()
        childElements(spineElement, "itemref").forEachIndexed { rawIndex, element ->
            val idref = attr(element, "idref") ?: return@forEachIndexed
            if (attr(element, "linear") == "no") return@forEachIndexed
            val item = byId[idref] ?: return@forEachIndexed
            val cfiId = attr(element, "id") ?: idref
            result += SpineItem(
                id = cfiId,
                href = item.href,
                mediaType = item.mediaType,
                title = null,
                linearOrdinal = result.size,
                cfiStep = 2 * (rawIndex + 1),
            )
        }
        return result
    }

    /** D244/D287: nav/NCX failures are isolated so no chapter failure blocks the whole book. */
    private fun buildToc(opf: Document): List<Pair<String, String>> = runCatching {
        val navHref = navPath ?: tocGuideHref(opf)
        if (navHref != null) {
            val parsed = try {
                parseXml(readEntryBytes(navHref))
            } catch (e: Exception) {
                null
            }
            if (parsed != null) {
                val nav = findNavElement(parsed)
                if (nav != null) {
                    val entries = mutableListOf<Pair<String, String>>()
                    collectNav(nav, navHref, entries, 0)
                    if (entries.isNotEmpty()) return@runCatching entries
                }
                val ncxEntries = collectNcx(parsed, navHref)
                if (ncxEntries.isNotEmpty()) return@runCatching ncxEntries
            }
        }
        emptyList()
    }.getOrDefault(emptyList())

    private fun tocGuideHref(opf: Document): String? {
        val guide = descendants(opf, "guide").firstOrNull() ?: return null
        val reference = childElements(guide, "reference").firstOrNull {
            attr(it, "type") == "toc"
        } ?: return null
        return attr(reference, "href")?.let { resolveExistingHref(opfPath, it) }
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
                        val ordinal = spineOrdinalForHref(documentPath, href)
                        if (ordinal >= 0) {
                            out += ("  ".repeat(depth) + title.trim()) to cfiFor(ordinal)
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
                    val ordinal = spineOrdinalForHref(documentPath, src)
                    if (ordinal >= 0) {
                        out += ("  ".repeat(depth) + label.trim()) to cfiFor(ordinal)
                    }
                }
                walk(child, depth + 1)
            }
        }
        val navMap = descendants(doc, "navMap").firstOrNull()
        if (navMap != null) walk(navMap, 0)
        return out
    }

    private fun spineOrdinalForHref(documentPath: String, href: String): Int {
        val target = resolveExistingHref(documentPath, href) ?: return -1
        return spine.indexOfFirst { resolveExistingHref(opfPath, it.href) == target }
    }

    private fun readEntryBytes(
        path: String,
        maxBytes: Long = ArchiveValidator.MAX_ENTRY_READ_BYTES,
    ): ByteArray {
        val activeZip = zip ?: throw CacheLimitException("page beyond cache cap")
        val record = index.resolve(path)
            ?: throw RenderException("Missing EPUB asset", "INVALID_ARCHIVE")
        return try {
            activeZip.getInputStream(record.entry).use {
                ArchiveValidator.readEntryBytes(it, record.entry.size, maxBytes)
            }
        } catch (e: IOException) {
            throw RenderException("Unreadable EPUB asset", "INVALID_ARCHIVE")
        }
    }

    private fun mediaTypeFor(path: String): String {
        val key = normalizeEpubPath(path).lowercase()
        return mediaTypes[key] ?: defaultMimeFor(key)
    }

    /**
     * D239/D240/D264/D265/D304/D305: one pipeline for container.xml, OPF, NCX, nav XHTML, and
     * spine XHTML. Decode UTF-8 within the 8 MB cap, reject entity declarations and internal
     * subsets, strip prolog PIs and standalone DOCTYPEs in one linear 64 KiB scan without fetch,
     * map all 253 named entities to numeric references in one left-to-right pass, then fail closed
     * on any residual DTD, entity declaration, or undefined entity reference before strict parsing.
     */

    private fun parseXml(bytes: ByteArray): Document {
        val mapped = prepareXmlText(bytes)
        // D33/D211/D222/D304: apply every hardening feature the parser supports, with an
        // empty EntityResolver; the content-level re-scan is fail closed for XXE.
        val factory = DocumentBuilderFactory.newInstance().apply {
            isNamespaceAware = true
            isExpandEntityReferences = false
            runCatching { isXIncludeAware = false }
            runCatching { setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true) }
            runCatching { setAttribute("http://javax.xml.XMLConstants/property/accessExternalDTD", "") }
            runCatching { setAttribute("http://javax.xml.XMLConstants/property/accessExternalSchema", "") }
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
            throw RenderException("Malformed EPUB XML", "INVALID_ARCHIVE")
        }
    }

    /** D304: one linear pass over at most 64 KiB of decoded prolog bytes. */


    /** D305/D310: single left-to-right pass over the pinned 253-name table, never double-decoding. */

    /** D238/AC-417..AC-420: EPUB2 cover meta, EPUB3 cover-image, first manifest image, SVG href. */
    private fun coverPath(): String? {
        val opf = opfDoc ?: return null
        val metas = descendants(opf, "meta")
        val coverId = metas.firstOrNull { attr(it, "name")?.equals("cover", ignoreCase = true) == true }
            ?.let { attr(it, "content") }
        if (!coverId.isNullOrBlank()) {
            manifestItems.firstOrNull { it.id == coverId }?.let { item ->
                val path = resolveExistingHref(opfPath, item.href)
                if (path != null) return resolveSvgImageHref(path) ?: path
            }
        }
        manifestItems.firstOrNull { "cover-image" in it.properties.split(' ') }?.let { item ->
            val path = resolveExistingHref(opfPath, item.href)
            if (path != null) return resolveSvgImageHref(path) ?: path
        }
        val refinesId = metas.firstOrNull { "cover" in (attr(it, "property") ?: "").split(' ') }
            ?.let { attr(it, "refines")?.removePrefix("#") }
        if (!refinesId.isNullOrBlank()) {
            manifestItems.firstOrNull { it.id == refinesId }?.let { item ->
                val path = resolveExistingHref(opfPath, item.href)
                if (path != null) return resolveSvgImageHref(path) ?: path
            }
        }
        manifestItems.firstOrNull { it.mediaType.startsWith("image/", ignoreCase = true) }?.let { item ->
            val path = resolveExistingHref(opfPath, item.href)
            if (path != null) return resolveSvgImageHref(path) ?: path
        }
        for (i in spine.indices) {
            val document = runCatching { spineDocument(i) }.getOrNull() ?: continue
            val src = IMG_SRC_PATTERN.find(document.html)?.groupValues?.get(1) ?: continue
            val path = resolveExistingHref(document.path, src) ?: continue
            if (isImagePath(path)) return resolveSvgImageHref(path) ?: path
        }
        return index.paths.sortedWith(naturalNameComparator).firstOrNull { isImagePath(it) }
    }

    /** D269/AC-420: resolves SVG <image xlink:href> through the same virtual asset index. */
    private fun resolveSvgImageHref(path: String): String? {
        if (!path.endsWith(".svg", ignoreCase = true)) return null
        val doc = runCatching { parseXml(readEntryBytes(path)) }.getOrNull() ?: return null
        for (image in descendants(doc, "image")) {
            val ref = attr(image, "xlink:href") ?: attr(image, "href") ?: continue
            val resolved = resolveExistingHref(path, ref) ?: continue
            if (isImagePath(resolved)) return resolved
        }
        return null
    }

    private fun resolveExistingHref(base: String, href: String): String? =
        runCatching { resolveHref(base, href) }.getOrNull()?.let { index.canonical(it) }

    /** D193/D207/D375: bounded small ImageDecoder cover on the caller worker, memory only. */
    private fun decodeCover(bytes: ByteArray, path: String): CoverBytes? {
        // Pure-JVM unit tests have no Android ImageDecoder; bounded header metadata keeps
        // the same in-memory, no-disk contract without loading android.graphics stubs.
        if (!IMAGE_DECODER_AVAILABLE) return decodeCoverHeader(bytes)
        return try {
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
        } catch (e: Throwable) {
            // D207: skip on decode failure; cover bytes never touch disk.
            null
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
        val linearOrdinal: Int,
        val cfiStep: Int,
    )

    private data class CachedSpine(
        val path: String,
        val baseUrl: String,
        val html: String,
        val byteCount: Int,
    )

    internal companion object {
        /** D304: unified XXE-safe XML preparation shared by asset resolution and sniffing. */
        fun prepareSharedXml(bytes: ByteArray): String = prepareXmlText(bytes)

        private fun prepareXmlText(bytes: ByteArray): String {
            if (bytes.size > MAX_XML_DECODE_BYTES) {
                throw RenderException("EPUB XML exceeds 8 MB decode cap", "UNSAFE_ARCHIVE")
            }
            val text = String(bytes, Charsets.UTF_8)
            if (containsIgnoreCase(text, "<!ENTITY")) {
                throw RenderException("EPUB XML declares an entity", "UNSAFE_ARCHIVE")
            }
            val stripped = stripProlog(text, utf8CharLimit(text, MAX_PROLOG_SCAN_BYTES))
            val mapped = mapXhtmlEntities(stripped)
            assertSafeXml(mapped)
            return mapped
        }
        private fun stripProlog(text: String, scanCharLimit: Int): String {
            val out = StringBuilder(text.length)
            var i = 0
            var seenElement = false
            while (i < text.length && i < scanCharLimit) {
                if (text.startsWith("<!--", i)) {
                    val close = text.indexOf("-->", i + 4)
                    if (close < 0 || close + 3 > scanCharLimit) break
                    out.append(text, i, close + 3)
                    i = close + 3
                    continue
                }
                if (text.startsWith("<?", i)) {
                    val close = text.indexOf("?>", i + 2)
                    if (close < 0 || close + 2 > scanCharLimit) {
                        throw RenderException("EPUB XML prolog instruction exceeds 64 KiB scan", "UNSAFE_ARCHIVE")
                    }
                    i = close + 2
                    continue
                }
                if (i + DOCTYPE_TOKEN.length <= scanCharLimit &&
                    text.regionMatches(i, DOCTYPE_TOKEN, 0, DOCTYPE_TOKEN.length, ignoreCase = true)
                ) {
                    if (seenElement) {
                        throw RenderException("EPUB XML DOCTYPE outside prolog", "UNSAFE_ARCHIVE")
                    }
                    var quote = 0.toChar()
                    var j = i + DOCTYPE_TOKEN.length
                    var closed = false
                    while (j < scanCharLimit) {
                        val c = text[j]
                        when {
                            quote != 0.toChar() -> if (c == quote) quote = 0.toChar()
                            c == '"' || c == '\'' -> quote = c
                            c == '[' ->
                                throw RenderException("EPUB XML declares a DOCTYPE internal subset", "UNSAFE_ARCHIVE")
                            c == '>' -> {
                                // D304: standalone DOCTYPE including PUBLIC/SYSTEM is discarded whole.
                                closed = true
                                break
                            }
                        }
                        j++
                    }
                    if (!closed) {
                        throw RenderException("EPUB XML DOCTYPE exceeds 64 KiB prolog scan", "UNSAFE_ARCHIVE")
                    }
                    i = j + 1
                    continue
                }
                if (!seenElement && text[i] == '<' && i + 1 < text.length &&
                    (text[i + 1].isLetter() || text[i + 1] == '_' || text[i + 1] == ':')
                ) {
                    seenElement = true
                }
                out.append(text[i])
                i++
            }
            if (i < text.length) out.append(text, i, text.length)
            return out.toString()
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
                // D240: only numeric character references may survive the 253-name mapping.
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
        private fun mapXhtmlEntities(text: String): String {
            val out = StringBuilder(text.length)
            var i = 0
            while (i < text.length) {
                if (text[i] == '&') {
                    val limit = minOf(text.length - 1, i + MAX_ENTITY_NAME_LENGTH + 1)
                    var j = i + 1
                    while (j <= limit && text[j] != ';') j++
                    if (j <= limit && text[j] == ';') {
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

        const val ASSET_BASE_URL = "https://locus.invalid/epub/"
        const val MAX_XML_DECODE_BYTES = 8 * 1024 * 1024
        const val MAX_PROLOG_SCAN_BYTES = 64 * 1024
        const val MAX_ENTITY_NAME_LENGTH = 8
        const val MAX_LRU_DOCUMENTS = 4
        const val MAX_LRU_BYTES = 4 * 1024 * 1024
        const val MAX_COVER_ENTRY_BYTES = 8L * 1024 * 1024L
        const val COVER_MAX_DIMENSION = 384
        const val MAX_FRACTION_TICKS = 10_000
        const val CHAPTER_OPEN_ERROR = "This chapter could not be opened"
        const val DOCTYPE_TOKEN = "<!DOCTYPE"
        const val ENTITY_TOKEN = "<!ENTITY"
        val EMPTY_INDEX: EpubEntryIndex = EMPTY_EPUB_ENTRY_INDEX
        val IMAGE_DECODER_AVAILABLE: Boolean =
            runCatching { android.os.Build.VERSION.SDK_INT >= 30 }.getOrDefault(false)
        val XHTML_ENTITIES: Map<String, String> = mapOf(
            "&AElig;" to "&#198;",
            "&Aacute;" to "&#193;",
            "&Acirc;" to "&#194;",
            "&Agrave;" to "&#192;",
            "&Alpha;" to "&#913;",
            "&Aring;" to "&#197;",
            "&Atilde;" to "&#195;",
            "&Auml;" to "&#196;",
            "&Beta;" to "&#914;",
            "&Ccedil;" to "&#199;",
            "&Chi;" to "&#935;",
            "&Dagger;" to "&#8225;",
            "&Delta;" to "&#916;",
            "&ETH;" to "&#208;",
            "&Eacute;" to "&#201;",
            "&Ecirc;" to "&#202;",
            "&Egrave;" to "&#200;",
            "&Epsilon;" to "&#917;",
            "&Eta;" to "&#919;",
            "&Euml;" to "&#203;",
            "&Gamma;" to "&#915;",
            "&Iacute;" to "&#205;",
            "&Icirc;" to "&#206;",
            "&Igrave;" to "&#204;",
            "&Iota;" to "&#921;",
            "&Iuml;" to "&#207;",
            "&Kappa;" to "&#922;",
            "&Lambda;" to "&#923;",
            "&Mu;" to "&#924;",
            "&Ntilde;" to "&#209;",
            "&Nu;" to "&#925;",
            "&OElig;" to "&#338;",
            "&Oacute;" to "&#211;",
            "&Ocirc;" to "&#212;",
            "&Ograve;" to "&#210;",
            "&Omega;" to "&#937;",
            "&Omicron;" to "&#927;",
            "&Oslash;" to "&#216;",
            "&Otilde;" to "&#213;",
            "&Ouml;" to "&#214;",
            "&Phi;" to "&#934;",
            "&Pi;" to "&#928;",
            "&Prime;" to "&#8243;",
            "&Psi;" to "&#936;",
            "&Rho;" to "&#929;",
            "&Scaron;" to "&#352;",
            "&Sigma;" to "&#931;",
            "&THORN;" to "&#222;",
            "&Tau;" to "&#932;",
            "&Theta;" to "&#920;",
            "&Uacute;" to "&#218;",
            "&Ucirc;" to "&#219;",
            "&Ugrave;" to "&#217;",
            "&Upsilon;" to "&#933;",
            "&Uuml;" to "&#220;",
            "&Xi;" to "&#926;",
            "&Yacute;" to "&#221;",
            "&Yuml;" to "&#376;",
            "&Zeta;" to "&#918;",
            "&aacute;" to "&#225;",
            "&acirc;" to "&#226;",
            "&acute;" to "&#180;",
            "&aelig;" to "&#230;",
            "&agrave;" to "&#224;",
            "&alefsym;" to "&#8501;",
            "&alpha;" to "&#945;",
            "&amp;" to "&#38;",
            "&and;" to "&#8743;",
            "&ang;" to "&#8736;",
            "&apos;" to "&#39;",
            "&aring;" to "&#229;",
            "&asymp;" to "&#8776;",
            "&atilde;" to "&#227;",
            "&auml;" to "&#228;",
            "&bdquo;" to "&#8222;",
            "&beta;" to "&#946;",
            "&brvbar;" to "&#166;",
            "&bull;" to "&#8226;",
            "&cap;" to "&#8745;",
            "&ccedil;" to "&#231;",
            "&cedil;" to "&#184;",
            "&cent;" to "&#162;",
            "&chi;" to "&#967;",
            "&circ;" to "&#710;",
            "&clubs;" to "&#9827;",
            "&cong;" to "&#8773;",
            "&copy;" to "&#169;",
            "&crarr;" to "&#8629;",
            "&cup;" to "&#8746;",
            "&curren;" to "&#164;",
            "&dArr;" to "&#8659;",
            "&dagger;" to "&#8224;",
            "&darr;" to "&#8595;",
            "&deg;" to "&#176;",
            "&delta;" to "&#948;",
            "&diams;" to "&#9830;",
            "&divide;" to "&#247;",
            "&eacute;" to "&#233;",
            "&ecirc;" to "&#234;",
            "&egrave;" to "&#232;",
            "&empty;" to "&#8709;",
            "&emsp;" to "&#8195;",
            "&ensp;" to "&#8194;",
            "&epsilon;" to "&#949;",
            "&equiv;" to "&#8801;",
            "&eta;" to "&#951;",
            "&eth;" to "&#240;",
            "&euml;" to "&#235;",
            "&euro;" to "&#8364;",
            "&exist;" to "&#8707;",
            "&fnof;" to "&#402;",
            "&forall;" to "&#8704;",
            "&frac12;" to "&#189;",
            "&frac14;" to "&#188;",
            "&frac34;" to "&#190;",
            "&frasl;" to "&#8260;",
            "&gamma;" to "&#947;",
            "&ge;" to "&#8805;",
            "&gt;" to "&#62;",
            "&hArr;" to "&#8660;",
            "&harr;" to "&#8596;",
            "&hearts;" to "&#9829;",
            "&hellip;" to "&#8230;",
            "&iacute;" to "&#237;",
            "&icirc;" to "&#238;",
            "&iexcl;" to "&#161;",
            "&igrave;" to "&#236;",
            "&image;" to "&#8465;",
            "&infin;" to "&#8734;",
            "&int;" to "&#8747;",
            "&iota;" to "&#953;",
            "&iquest;" to "&#191;",
            "&isin;" to "&#8712;",
            "&iuml;" to "&#239;",
            "&kappa;" to "&#954;",
            "&lArr;" to "&#8656;",
            "&lambda;" to "&#955;",
            "&lang;" to "&#9001;",
            "&laquo;" to "&#171;",
            "&larr;" to "&#8592;",
            "&lceil;" to "&#8968;",
            "&ldquo;" to "&#8220;",
            "&le;" to "&#8804;",
            "&lfloor;" to "&#8970;",
            "&lowast;" to "&#8727;",
            "&loz;" to "&#9674;",
            "&lrm;" to "&#8206;",
            "&lsaquo;" to "&#8249;",
            "&lsquo;" to "&#8216;",
            "&lt;" to "&#60;",
            "&macr;" to "&#175;",
            "&mdash;" to "&#8212;",
            "&micro;" to "&#181;",
            "&middot;" to "&#183;",
            "&minus;" to "&#8722;",
            "&mu;" to "&#956;",
            "&nabla;" to "&#8711;",
            "&nbsp;" to "&#160;",
            "&ndash;" to "&#8211;",
            "&ne;" to "&#8800;",
            "&ni;" to "&#8715;",
            "&not;" to "&#172;",
            "&notin;" to "&#8713;",
            "&nsub;" to "&#8836;",
            "&ntilde;" to "&#241;",
            "&nu;" to "&#957;",
            "&oacute;" to "&#243;",
            "&ocirc;" to "&#244;",
            "&oelig;" to "&#339;",
            "&ograve;" to "&#242;",
            "&oline;" to "&#8254;",
            "&omega;" to "&#969;",
            "&omicron;" to "&#959;",
            "&oplus;" to "&#8853;",
            "&or;" to "&#8744;",
            "&ordf;" to "&#170;",
            "&ordm;" to "&#186;",
            "&oslash;" to "&#248;",
            "&otilde;" to "&#245;",
            "&otimes;" to "&#8855;",
            "&ouml;" to "&#246;",
            "&para;" to "&#182;",
            "&part;" to "&#8706;",
            "&permil;" to "&#8240;",
            "&perp;" to "&#8869;",
            "&phi;" to "&#966;",
            "&pi;" to "&#960;",
            "&piv;" to "&#982;",
            "&plusmn;" to "&#177;",
            "&pound;" to "&#163;",
            "&prime;" to "&#8242;",
            "&prod;" to "&#8719;",
            "&prop;" to "&#8733;",
            "&psi;" to "&#968;",
            "&quot;" to "&#34;",
            "&rArr;" to "&#8658;",
            "&radic;" to "&#8730;",
            "&rang;" to "&#9002;",
            "&raquo;" to "&#187;",
            "&rarr;" to "&#8594;",
            "&rceil;" to "&#8969;",
            "&rdquo;" to "&#8221;",
            "&real;" to "&#8476;",
            "&reg;" to "&#174;",
            "&rfloor;" to "&#8971;",
            "&rho;" to "&#961;",
            "&rlm;" to "&#8207;",
            "&rsaquo;" to "&#8250;",
            "&rsquo;" to "&#8217;",
            "&sbquo;" to "&#8218;",
            "&scaron;" to "&#353;",
            "&sdot;" to "&#8901;",
            "&sect;" to "&#167;",
            "&shy;" to "&#173;",
            "&sigma;" to "&#963;",
            "&sigmaf;" to "&#962;",
            "&sim;" to "&#8764;",
            "&spades;" to "&#9824;",
            "&sub;" to "&#8834;",
            "&sube;" to "&#8838;",
            "&sum;" to "&#8721;",
            "&sup;" to "&#8835;",
            "&sup1;" to "&#185;",
            "&sup2;" to "&#178;",
            "&sup3;" to "&#179;",
            "&supe;" to "&#8839;",
            "&szlig;" to "&#223;",
            "&tau;" to "&#964;",
            "&there4;" to "&#8756;",
            "&theta;" to "&#952;",
            "&thetasym;" to "&#977;",
            "&thinsp;" to "&#8201;",
            "&thorn;" to "&#254;",
            "&tilde;" to "&#732;",
            "&times;" to "&#215;",
            "&trade;" to "&#8482;",
            "&uArr;" to "&#8657;",
            "&uacute;" to "&#250;",
            "&uarr;" to "&#8593;",
            "&ucirc;" to "&#251;",
            "&ugrave;" to "&#249;",
            "&uml;" to "&#168;",
            "&upsih;" to "&#978;",
            "&upsilon;" to "&#965;",
            "&uuml;" to "&#252;",
            "&weierp;" to "&#8472;",
            "&xi;" to "&#958;",
            "&yacute;" to "&#253;",
            "&yen;" to "&#165;",
            "&yuml;" to "&#255;",
            "&zeta;" to "&#950;",
            "&zwj;" to "&#8205;",
            "&zwnj;" to "&#8204;",
        )
        val IMG_SRC_PATTERN = Regex(
            "<(?:img|image)\\b[^>]*?\\s(?:src|xlink:href|href)\\s*=\\s*[\"']([^\"']+)[\"']",
            RegexOption.IGNORE_CASE,
        )
    }
}

private val CFI_PATTERN = Regex("^epubcfi\\(/6/(\\d+)(?:\\[[^\\]]*\\])?")
private val FINE_CFI_PATTERN = Regex(
    "^epubcfi\\(/6/(\\d+)(?:\\[[^\\]]*\\])?!/2\\[c(\\d+):f(\\d{1,5})\\]",
)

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

private fun isValidXmlCodePoint(code: Long): Boolean =
    code == 0x9L || code == 0xAL || code == 0xDL ||
        code in 0x20L..0xD7FFL || code in 0xE000L..0xFFFDL || code in 0x10000L..0x10FFFFL

private fun isJpegPath(path: String): Boolean =
    path.endsWith(".jpg", ignoreCase = true) || path.endsWith(".jpeg", ignoreCase = true)

private fun isImagePath(path: String): Boolean {
    val lower = path.substringAfterLast('/').lowercase()
    return lower.endsWith(".jpg") || lower.endsWith(".jpeg") ||
        lower.endsWith(".png") || lower.endsWith(".gif") ||
        lower.endsWith(".webp") || lower.endsWith(".bmp") || lower.endsWith(".svg")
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
                    throw RenderException("EPUB path traversal rejected", "UNSAFE_ARCHIVE")
                }
                parts.removeLast()
            }
            else -> parts.addLast(segment)
        }
    }
    val result = parts.joinToString("/")
    if (!ArchiveValidator.isSafePath(result)) {
        throw RenderException("EPUB path traversal rejected", "UNSAFE_ARCHIVE")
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
        if ((candidate.nodeName == name || localName(candidate) == name) &&
            candidate.nodeValue.isNotEmpty()
        ) return candidate.nodeValue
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
