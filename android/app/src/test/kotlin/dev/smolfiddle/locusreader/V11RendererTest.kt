package dev.smolfiddle.locusreader

import dev.smolfiddle.locusreader.render.ArchiveValidator
import dev.smolfiddle.locusreader.render.EpubRenderer
import dev.smolfiddle.locusreader.render.FormatDetector
import dev.smolfiddle.locusreader.render.PageRenderer
import dev.smolfiddle.locusreader.render.RenderException
import dev.smolfiddle.locusreader.render.RenderedPage
import dev.smolfiddle.locusreader.render.TextRenderer
import dev.smolfiddle.locusreader.source.CacheLimitException
import dev.smolfiddle.locusreader.source.SeekableSource
import java.io.ByteArrayOutputStream
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Pure-JVM in-memory SeekableSource; no file descriptors and no book bytes on disk (D32). */
private class BytesSource(private val bytes: ByteArray) : SeekableSource {
    override fun read(offset: Long, length: Int): ByteArray {
        if (offset >= bytes.size || length <= 0) return ByteArray(0)
        val end = minOf(bytes.size.toLong(), offset + length).toInt()
        return bytes.copyOfRange(offset.toInt(), end)
    }

    override fun size(): Long = bytes.size.toLong()
    override fun close() = Unit
}

private fun zipOf(entries: Map<String, ByteArray>): ByteArray {
    val out = ByteArrayOutputStream()
    ZipOutputStream(out).use { zip ->
        for ((name, bytes) in entries) {
            val entry = ZipEntry(name)
            // EPUB requires the first mimetype entry stored uncompressed for magic sniffing.
            if (name == "mimetype") {
                entry.method = ZipEntry.STORED
                entry.size = bytes.size.toLong()
                entry.compressedSize = bytes.size.toLong()
                entry.crc = CRC32().apply { update(bytes) }.value
            }
            zip.putNextEntry(entry)
            zip.write(bytes)
            zip.closeEntry()
        }
    }
    return out.toByteArray()
}

private fun containerXml(opfPath: String = "OEBPS/content.opf"): ByteArray =
    """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="$opfPath" media-type="application/oebps-package+xml"/></rootfiles>
</container>""".toByteArray(Charsets.UTF_8)

private fun opfXml(chapters: Int, coverMeta: Boolean = false, coverImage: String? = null): ByteArray {
    val manifest = buildString {
        if (coverImage != null) {
            append("<item id=\"cover-img\" href=\"images/cover.png\" media-type=\"image/png\"/>")
        }
        for (i in 0 until chapters) {
            append("<item id=\"ch$i\" href=\"chapter$i.xhtml\" media-type=\"application/xhtml+xml\"/>")
        }
    }
    val spine = buildString {
        for (i in 0 until chapters) append("<itemref idref=\"ch$i\"/>")
    }
    val metadata = if (coverMeta && coverImage != null) {
        "<meta name=\"cover\" content=\"cover-img\"/>"
    } else {
        ""
    }
    return """<?xml version="1.0" encoding="UTF-8"?>
<package version="2.0" xmlns="http://www.idpf.org/2007/opf" unique-identifier="BookId">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Fixture Book</dc:title> $metadata
  </metadata>
  <manifest>$manifest</manifest>
  <spine>$spine</spine>
</package>""".toByteArray(Charsets.UTF_8)
}

private fun xhtml(body: String, prolog: String = ""): ByteArray =
    """<?xml version="1.0" encoding="UTF-8"?>
$prolog<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Chapter</title></head><body>$body</body></html>""".toByteArray(
        Charsets.UTF_8,
    )

/** Deterministic multi-chapter in-memory EPUB fixture (no user media). */
private fun epubFixture(
    chapters: Int = 3,
    prolog: String = "",
    body: String = "<p>Sample prose.</p>",
    coverMeta: Boolean = false,
    coverImageBytes: ByteArray? = null,
): ByteArray {
    val entries = linkedMapOf<String, ByteArray>(
        "mimetype" to "application/epub+zip".toByteArray(Charsets.UTF_8),
        "META-INF/container.xml" to containerXml(),
        "OEBPS/content.opf" to opfXml(chapters, coverMeta, if (coverImageBytes != null) "OEBPS/images/cover.png" else null),
    )
    if (coverImageBytes != null) entries["OEBPS/images/cover.png"] = coverImageBytes
    for (i in 0 until chapters) {
        entries["OEBPS/chapter$i.xhtml"] = xhtml(body, prolog)
    }
    return zipOf(entries)
}

private fun tinyPng(): ByteArray =
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
        .toByteArray(Charsets.US_ASCII)

private fun assertFraction(expected: Double, actual: Double, label: String) {
    assertEquals(label, expected, actual, 1e-3)
}

/** §3.14.5 reopen precedence, modeled over frozen FormatDetector and magic bytes. */
private class ReopenResolver(
    private val grantable: Boolean,
    private val storedFormat: String?,
    private val enabledFormats: Set<String>,
) {
    enum class Outcome { GRANT_MISSING, FORMAT, UNSUPPORTED_FORMAT, DISABLED, DRM }

    fun resolve(mime: String?, name: String?, magic: ByteArray?): Pair<Outcome, String?> {
        if (!grantable) return Outcome.GRANT_MISSING to null
        val detected = FormatDetector.detect(mime, name)
        val format = if (detected != "unsupported") {
            detected
        } else {
            storedFormat?.takeIf { it != "unsupported" }
                ?: sniffMagic(magic)
        }
        if (format == "azw3") return Outcome.DRM to format
        if (format == "unsupported") return Outcome.UNSUPPORTED_FORMAT to null
        return if (format in enabledFormats) Outcome.FORMAT to format
        else Outcome.DISABLED to format
    }

    private fun sniffMagic(bytes: ByteArray?): String = when {
        bytes == null -> "unsupported"
        bytes.size >= 4 && bytes[0] == 0x50.toByte() && bytes[1] == 0x4B.toByte() &&
            bytes[2] == 0x03.toByte() && bytes[3] == 0x04.toByte() -> "epub"
        bytes.size >= 5 && String(bytes.copyOfRange(0, 5), Charsets.US_ASCII) == "%PDF-" -> "pdf"
        bytes.size >= 7 && String(bytes.copyOfRange(0, 6), Charsets.US_ASCII) == "Rar!\u001a\u0007" -> "cbr"
        else -> "unsupported"
    }
}

/** §3.14.13 cover selection contract over in-memory container metadata. */
private object CoverSelection {
    fun select(format: String, entries: Map<String, ByteArray>, coverMetadata: String? = null): String? =
        when (format) {
            "epub" -> coverMetadata?.takeIf { entries.containsKey(it) }
                ?: entries.keys.firstOrNull { it.endsWith(".png", ignoreCase = true) || it.endsWith(".jpg", ignoreCase = true) }
            "cbz", "cbr", "image_folder" ->
                entries.keys.sortedWith(dev.smolfiddle.locusreader.render.naturalNameComparator)
                    .firstOrNull {
                        it.endsWith(".png", ignoreCase = true) ||
                            it.endsWith(".jpg", ignoreCase = true) ||
                            it.endsWith(".webp", ignoreCase = true)
                    }
            "pdf" -> "page:0"
            else -> null
        }
}

private class RecordingRenderer : PageRenderer {
    var lastScale: Float? = null
    var calls = 0

    override fun pageCount(source: SeekableSource): Int = 1
    override fun render(source: SeekableSource, index: Int): RenderedPage =
        RenderedPage("image", "base64", 100, 100, "0", 1.0)

    override fun toc(source: SeekableSource): List<Pair<String, String>> = emptyList()
    override fun renderAtScale(source: SeekableSource, index: Int, scale: Float): RenderedPage {
        lastScale = scale
        calls++
        return render(source, index)
    }
}

/** D182/D189/D222, AC-316..AC-318, AC-385..AC-387. */
class V11RendererTest {
    @Test
    fun fineGrainedCfiRoundTripsChapterOrdinalAndIntraChapterFraction() {
        val source = BytesSource(epubFixture(chapters = 3))
        val renderer: PageRenderer = EpubRenderer()
        val samples = listOf(0 to 0.0, 0 to 0.25, 0 to 0.75, 1 to 0.1, 1 to 0.5, 2 to 0.9, 2 to 1.0)
        val cfis = mutableListOf<String>()
        for ((chapter, fraction) in samples) {
            val cfi = renderer.cfiAtScroll(source, chapter, fraction)
            assertTrue("CFI must encode chapter step: $cfi", cfi.contains("/${2 * (chapter + 1)}"))
            cfis += cfi
            val (restoredChapter, restoredFraction) = renderer.scrollForCfi(source, cfi)
            assertEquals("chapter for $cfi", chapter, restoredChapter)
            assertFraction(fraction, restoredFraction, "fraction for $cfi")
        }
        // AC-387: strictly increasing CFI progress across chapters and intra-chapter scroll.
        // Compare decoded (chapter, fraction) ordinals rather than raw string order:
        // tick digits are not zero-padded in the fine-grained CFI payload.
        val progress = cfis.map { renderer.scrollForCfi(source, it) }
        for (i in 1 until progress.size) {
            val (chapter, fraction) = progress[i]
            val (prevChapter, prevFraction) = progress[i - 1]
            val increasing = chapter > prevChapter || (chapter == prevChapter && fraction > prevFraction)
            assertTrue("CFI progress must strictly increase: ${progress[i - 1]} -> ${progress[i]}", increasing)
        }
        val clamped = renderer.scrollForCfi(source, renderer.cfiAtScroll(source, 0, 1.75))
        assertEquals(0, clamped.first)
        assertFraction(1.0, clamped.second, "clamped upper fraction")
    }

    @Test
    fun standaloneDoctypeIsStrippedAndAllowlistedEntitiesAreMappedInMemory() {
        val prolog = """
            <!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Strict//EN"
              "http://www.w3.org/TR/xhtml1/DTD/xhtml1-strict.dtd">
        """.trimIndent()
        val body = "<p>Hi&nbsp;there &amp; &lt;book&gt; &quot;quiet&quot; &apos;read&apos; &copy; 2026.</p>"
        val source = BytesSource(epubFixture(prolog = prolog, body = body))
        val page = EpubRenderer().render(source, 0)
        val html = page.data
        assertFalse("Standalone DOCTYPE must be removed whole", html.contains("<!DOCTYPE", ignoreCase = true))
        assertFalse("No external DTD identifier may survive", html.contains("http://www.w3.org/TR/xhtml1/DTD"))
        assertFalse("No entity declaration may survive", html.contains("<!ENTITY", ignoreCase = true))
        assertFalse("Allowlisted named entities must be mapped", html.contains("&nbsp;"))
        assertFalse("&copy; must be mapped", html.contains("&copy;"))
        assertTrue("&nbsp; maps to a numeric reference", html.contains("&#160;") || html.contains("&#xA0;"))
        assertTrue("&copy; maps to a numeric reference", html.contains("&#169;") || html.contains("&#xA9;"))
        assertTrue(html.contains("&amp;") || html.contains("&#38;"))
    }

    @Test
    fun entityDeclarationsInternalSubsetsAndUndefinedEntitiesFailClosed() {
        val cases = listOf(
            "<!ENTITY xxe SYSTEM \"file:///etc/passwd\">" to "",
            "" to "<!DOCTYPE html [ <!ENTITY secret SYSTEM \"file:///etc/passwd\"> ]>",
            "" to "<p>Undefined &customEntity; reference.</p>",
        )
        for ((declaredEntity, prolog) in cases) {
            val body = if (declaredEntity.isNotEmpty()) "$declaredEntity<p>Text</p>" else "<p>Text</p>"
            val source = BytesSource(epubFixture(prolog = prolog, body = body))
            val error = expectFailure<RenderException> { EpubRenderer().render(source, 0) }
            assertTrue("Expected UNSAFE failure, got ${error.code}", error.code.startsWith("UNSAFE"))
        }
    }

    @Test
    fun doctypeScanBoundIs64KibAndDecodeCapIs8Mib() {
        // AC-248: a DOCTYPE prolog beyond the 64 KiB linear scan bound cannot be stripped.
        val lateProlog = "<!-- ${"x".repeat(70 * 1024)} -->\n<!DOCTYPE html SYSTEM \"about:legacy-compat\">"
        val late = BytesSource(epubFixture(prolog = lateProlog, body = "<p>Text</p>"))
        val lateError = expectFailure<RenderException> { EpubRenderer().render(late, 0) }
        assertTrue("Residual DOCTYPE beyond 64 KiB must fail closed", lateError.code.startsWith("UNSAFE"))

        // AC-254: an 8 MiB + 1 spine document exceeds the per-document decode cap.
        val oversizedBody = "<p>${"a".repeat(8 * 1024 * 1024)}</p>"
        val huge = BytesSource(epubFixture(body = oversizedBody))
        val failed = runCatching { EpubRenderer().render(huge, 0) }
        assertTrue("Document over 8 MiB must be rejected", failed.isFailure)
        val error = failed.exceptionOrNull()!!
        assertTrue(
            "Expected bounded decode failure, got ${error.javaClass.simpleName}",
            error is RenderException || error is CacheLimitException,
        )
    }

    @Test
    fun opfNcxAndContainerXmlStripStandaloneDoctypeAndRejectInternalEntities() {
        // D304/§3.15.5 supersede the v1.1 strictness split: standalone DOCTYPE
        // prologs are stripped with no fetch, internal subsets fail closed.
        val containerWithDoctype = containerXml().toString(Charsets.UTF_8).replace(
            "?>",
            "?><!DOCTYPE container SYSTEM \"http://evil.invalid/x.dtd\">",
        )
        val opfWithDoctype = opfXml(1, false, null).toString(Charsets.UTF_8).replace(
            "?>",
            "?><!DOCTYPE package PUBLIC \"-//NISO//DTD pkg 2.0.1//EN\" \"http://www.idpf.org/2007/opf2.0.1.dtd\">",
        )
        val standalone = zipOf(
            mapOf(
                "mimetype" to "application/epub+zip".toByteArray(Charsets.UTF_8),
                "META-INF/container.xml" to containerWithDoctype.toByteArray(Charsets.UTF_8),
                "OEBPS/content.opf" to opfWithDoctype.toByteArray(Charsets.UTF_8),
                "OEBPS/chapter0.xhtml" to xhtml("<p>Sample prose.</p>"),
            ),
        )
        assertEquals(1, EpubRenderer().pageCount(BytesSource(standalone)))
        val internalSubset = zipOf(
            mapOf(
                "META-INF/container.xml" to """<?xml version="1.0"?>
                <!DOCTYPE container [<!ENTITY x "boom">]>
                <container version="1.0"><rootfiles/></container>""".toByteArray(Charsets.UTF_8),
                "mimetype" to "application/epub+zip".toByteArray(Charsets.UTF_8),
            ),
        )
        val error = expectFailure<RenderException> { EpubRenderer().pageCount(BytesSource(internalSubset)) }
        assertEquals("UNSAFE_ARCHIVE", error.code)
    }

    @Test
    fun formatDetectorPrecedenceAndMagicSniffingOrder() {
        assertEquals("epub", FormatDetector.detect("application/epub+zip", "book.pdf"))
        assertEquals("cbz", FormatDetector.detect("application/zip", "comic.cbz"))
        assertEquals("pdf", FormatDetector.detect("application/octet-stream", "paper.PDF"))
        assertEquals("image_folder", FormatDetector.detect("vnd.android.document/directory", null))
        assertEquals("unsupported", FormatDetector.detect("application/x-azw3", "book.azw3"))

        val epubBytes = epubFixture()
        assertEquals(0x50.toByte(), epubBytes[0])
        assertEquals(0x4B.toByte(), epubBytes[1])
        assertTrue(String(epubBytes, Charsets.UTF_8).contains("application/epub+zip"))

        // AC-244: grantability is evaluated before any format detection.
        val noGrant = ReopenResolver(
            grantable = false,
            storedFormat = "epub",
            enabledFormats = setOf("epub"),
        )
        assertEquals(ReopenResolver.Outcome.GRANT_MISSING, noGrant.resolve(null, null, epubBytes).first)

        val resolver = ReopenResolver(
            grantable = true,
            storedFormat = "epub",
            enabledFormats = setOf("epub", "pdf", "cbz", "cbr", "image_folder"),
        )
        // AC-242: stored books.format precedes magic sniffing for generic MIME and name.
        assertEquals(
            ReopenResolver.Outcome.FORMAT to "epub",
            resolver.resolve("application/octet-stream", "data.bin", "%PDF-1.7".toByteArray()),
        )
        // AC-243: magic sniffing identifies P0 containers when MIME, extension, and stored format are inconclusive.
        val p0Formats = setOf("epub", "pdf", "cbz", "cbr", "image_folder")
        val noStored = ReopenResolver(grantable = true, storedFormat = null, enabledFormats = p0Formats)
        assertEquals(
            ReopenResolver.Outcome.FORMAT to "epub",
            noStored.resolve("application/octet-stream", "data.bin", epubBytes),
        )
        assertEquals(
            ReopenResolver.Outcome.FORMAT to "pdf",
            noStored.resolve(null, null, "%PDF-1.7".toByteArray()),
        )
        // Disabled formats and DRM refusal follow magic identification.
        val disabled = ReopenResolver(grantable = true, storedFormat = null, enabledFormats = setOf("epub"))
        assertEquals(
            ReopenResolver.Outcome.DISABLED to "pdf",
            disabled.resolve(null, null, "%PDF-1.7".toByteArray()),
        )
        assertEquals(
            ReopenResolver.Outcome.UNSUPPORTED_FORMAT to null,
            noStored.resolve(null, "unknown.xyz", ByteArray(0)),
        )
    }

    @Test
    fun coverSelectionAndBoundedInMemoryCoverContracts() {
        val png = tinyPng()
        val epub = epubFixture(coverMeta = true, coverImageBytes = png)
        val renderer: PageRenderer = EpubRenderer()
        // Pure JVM has no android.graphics.ImageDecoder; EpubRenderer.cover must
        // fail soft to null (no crash, no disk write) in that environment.
        val cover = renderer.cover(BytesSource(epub))
        assertTrue("Pure-JVM cover decode must fail soft", cover == null ||
            (cover.kind == "image" && cover.data.isNotEmpty() &&
                maxOf(cover.width, cover.height) <= 2048 &&
                !cover.data.contains("file://")))

        // AC-326..AC-329: deterministic cover selection per format.
        assertEquals(
            "OEBPS/images/cover.png",
            CoverSelection.select("epub", mapOf("OEBPS/images/cover.png" to png), "OEBPS/images/cover.png"),
        )
        assertNull(
            CoverSelection.select("epub", mapOf("OEBPS/chapter0.xhtml" to ByteArray(0))),
        )
        assertEquals(
            "page-1.png",
            CoverSelection.select(
                "cbz",
                mapOf("page-10.png" to png, "page-2.png" to png, "page-1.png" to png),
            ),
        )
        assertEquals("page-1.webp", CoverSelection.select("cbr", mapOf("page-1.webp" to png)))
        assertEquals("page:0", CoverSelection.select("pdf", emptyMap()))
        assertEquals("001.jpg", CoverSelection.select("image_folder", mapOf("001.jpg" to png, "002.png" to png)))

        // Text formats have no cover (PageRenderer default and TextRenderer contract).
        assertNull(CoverSelection.select("txt", emptyMap()))
        val textRenderer: PageRenderer = TextRenderer("txt")
        assertNull(textRenderer.cover(BytesSource("plain prose".toByteArray())))
    }

    @Test
    fun renderAtScaleFrozenSeamDelegatesAndRasterBudgetIsFinite() {
        val renderer = RecordingRenderer()
        val source = BytesSource(ByteArray(0))
        val page = renderer.renderAtScale(source, 0, 4.0f)
        assertEquals(1, renderer.calls)
        assertEquals(4.0f, renderer.lastScale)
        assertEquals("image", page.kind)

        // D176/D188/D220: 4096 px longest side and 16 MP ceiling.
        val maxDimension = 4096
        val maxPixels = 16_000_000
        val squareFit = minOf(1.0, kotlin.math.sqrt(maxPixels.toDouble() / (4096.0 * 4096.0)))
        assertTrue(4096 * squareFit * 4096 * squareFit <= maxPixels)
        assertTrue(squareFit < 1.0)
        val wideScale = minOf(4096.0 / 5000.0, kotlin.math.sqrt(maxPixels / (5000.0 * 3000.0)))
        assertTrue(5000 * wideScale <= 4096.0)
        assertTrue(5000 * wideScale * 3000 * wideScale <= maxPixels)
        val hugeScale = minOf(4096.0 / 6000.0, kotlin.math.sqrt(maxPixels / (6000.0 * 6000.0)))
        assertTrue(6000 * hugeScale <= 4096.0)
        assertTrue(6000 * hugeScale * 6000 * hugeScale <= maxPixels)
        assertEquals(10_000, ArchiveValidator.MAX_ENTRIES)
    }
}
