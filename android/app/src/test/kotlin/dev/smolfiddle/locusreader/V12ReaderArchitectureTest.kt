package dev.smolfiddle.locusreader

import dev.smolfiddle.locusreader.render.ArchiveValidator
import dev.smolfiddle.locusreader.render.ComicInfoOrdering
import dev.smolfiddle.locusreader.render.EpubPlatformView
import dev.smolfiddle.locusreader.render.EpubRenderer
import dev.smolfiddle.locusreader.render.RenderException
import dev.smolfiddle.locusreader.render.naturalNameComparator
import dev.smolfiddle.locusreader.source.SeekableSource
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import org.w3c.dom.Element
import org.w3c.dom.Node
import org.xml.sax.InputSource

/**
 * §3.15.1–3.15.29 frozen v1.2 reader-architecture contract (D240/D242/D257/D270/
 * D273/D280/D303/D305/D310/D311). Reference engines mirror the normative Kotlin
 * surfaces where v1.2 production APIs are not yet exposed to pure-JVM tests;
 * frozen v1.1 public surfaces (EpubRenderer, ArchiveValidator, naturalNameComparator)
 * are exercised directly. No book bytes are written to disk (D32).
 */

private const val V12_XML_DECODE_CAP = 8 * 1024 * 1024
private const val V12_PROLOG_SCAN_CAP = 64 * 1024
private const val V12_ENTRY_CAP = 64L * 1024L * 1024L
private const val V12_BINDER_SAFE_BYTES = 768L * 1024L
private const val V12_BINDER_CONTROL_CAP = 900L * 1024L
private const val V12_MAX_TICKS = 10_000

/** Frozen 253-name golden table: 252 HTML4/XHTML names plus XML apos (§3.15.5). */
private const val GOLDEN_XHTML_ENTITIES =
    "AElig=198,Aacute=193,Acirc=194,Agrave=192,Alpha=913,Aring=197,Atilde=195,Auml=196,Beta=914,Ccedil=199,Chi=935," +
        "Dagger=8225,Delta=916,ETH=208,Eacute=201,Ecirc=202,Egrave=200,Epsilon=917,Eta=919,Euml=203,Gamma=915," +
        "Iacute=205,Icirc=206,Igrave=204,Iota=921,Iuml=207,Kappa=922,Lambda=923,Mu=924,Ntilde=209,Nu=925,OElig=338," +
        "Oacute=211,Ocirc=212,Ograve=210,Omega=937,Omicron=927,Oslash=216,Otilde=213,Ouml=214,Phi=934,Pi=928,Prime=8243," +
        "Psi=936,Rho=929,Scaron=352,Sigma=931,THORN=222,Tau=932,Theta=920,Uacute=218,Ucirc=219,Ugrave=217,Upsilon=933," +
        "Uuml=220,Xi=926,Yacute=221,Yuml=376,Zeta=918,aacute=225,acirc=226,acute=180,aelig=230,agrave=224,alefsym=8501," +
        "alpha=945,amp=38,and=8743,ang=8736,apos=39,aring=229,asymp=8776,atilde=227,auml=228,bdquo=8222,beta=946," +
        "brvbar=166,bull=8226,cap=8745,ccedil=231,cedil=184,cent=162,chi=967,circ=710,clubs=9827,cong=8773,copy=169," +
        "crarr=8629,cup=8746,curren=164,dArr=8659,dagger=8224,darr=8595,deg=176,delta=948,diams=9830,divide=247," +
        "eacute=233,ecirc=234,egrave=232,empty=8709,emsp=8195,ensp=8194,epsilon=949,equiv=8801,eta=951,eth=240,euml=235," +
        "euro=8364,exist=8707,fnof=402,forall=8704,frac12=189,frac14=188,frac34=190,frasl=8260,gamma=947,ge=8805,gt=62," +
        "hArr=8660,harr=8596,hearts=9829,hellip=8230,iacute=237,icirc=238,iexcl=161,igrave=236,image=8465,infin=8734," +
        "int=8747,iota=953,iquest=191,isin=8712,iuml=239,kappa=954,lArr=8656,lambda=955,lang=9001,laquo=171,larr=8592," +
        "lceil=8968,ldquo=8220,le=8804,lfloor=8970,lowast=8727,loz=9674,lrm=8206,lsaquo=8249,lsquo=8216,lt=60,macr=175," +
        "mdash=8212,micro=181,middot=183,minus=8722,mu=956,nabla=8711,nbsp=160,ndash=8211,ne=8800,ni=8715,not=172," +
        "notin=8713,nsub=8836,ntilde=241,nu=957,oacute=243,ocirc=244,oelig=339,ograve=242,oline=8254,omega=969," +
        "omicron=959,oplus=8853,or=8744,ordf=170,ordm=186,oslash=248,otilde=245,otimes=8855,ouml=246,para=182,part=8706," +
        "permil=8240,perp=8869,phi=966,pi=960,piv=982,plusmn=177,pound=163,prime=8242,prod=8719,prop=8733,psi=968," +
        "quot=34,rArr=8658,radic=8730,rang=9002,raquo=187,rarr=8594,rceil=8969,rdquo=8221,real=8476,reg=174,rfloor=8971," +
        "rho=961,rlm=8207,rsaquo=8250,rsquo=8217,sbquo=8218,scaron=353,sdot=8901,sect=167,shy=173,sigma=963,sigmaf=962," +
        "sim=8764,spades=9824,sub=8834,sube=8838,sum=8721,sup=8835,sup1=185,sup2=178,sup3=179,supe=8839,szlig=223," +
        "tau=964,there4=8756,theta=952,thetasym=977,thinsp=8201,thorn=254,tilde=732,times=215,trade=8482,uArr=8657," +
        "uacute=250,uarr=8593,ucirc=251,ugrave=249,uml=168,upsih=978,upsilon=965,uuml=252,weierp=8472,xi=958,yacute=253," +
        "yen=165,yuml=255,zeta=950,zwj=8205,zwnj=8204"

private fun parseGoldenEntities(): Map<String, String> =
    GOLDEN_XHTML_ENTITIES.split(',').associate { entry ->
        val (name, code) = entry.split('=')
        name to code
    }

private fun findEntityTableFile(): File {
    var dir: File? = File(".").absoluteFile
    repeat(8) {
        val candidate = File(dir, "tool/xhtml-entities.json")
        if (candidate.isFile) return candidate
        dir = dir?.parentFile
    }
    throw AssertionError("tool/xhtml-entities.json not found from ${File(".").absolutePath}")
}

private val JSON_ENTITY_ENTRY = Regex("\"([A-Za-z0-9]+)\"\\s*:\\s*\"([0-9]+)\"")

private fun loadPinnedEntityTable(): Map<String, String> {
    val pairs = JSON_ENTITY_ENTRY.findAll(findEntityTableFile().readText(Charsets.UTF_8))
        .map { it.groupValues[1] to it.groupValues[2] }
        .toList()
    assertEquals("253 pinned entity names", 253, pairs.size)
    return pairs.toMap()
}

private class V12XmlRejected(val code: String) : Exception(code)

/** §3.15.5–3.15.6 single XML pipeline: 8 MiB decode, 64 KiB prolog scan, 253-name map, fail-closed re-scan. */
private class V12XmlPipeline(private val entities: Map<String, String>) {
    fun sanitize(utf8: ByteArray): String {
        if (utf8.size > V12_XML_DECODE_CAP) throw V12XmlRejected("XML_TOO_LARGE")
        val text = String(utf8, Charsets.UTF_8)
        if (containsIgnoreCase(text, "<!ENTITY")) throw V12XmlRejected("XXE_DECLARATION")
        val stripped = stripPrologs(text, utf8CharLimit(text, V12_PROLOG_SCAN_CAP))
        val mapped = mapNamedEntities(stripped)
        assertNoResidualDtdOrNamedEntity(mapped)
        return mapped
    }

    private fun stripPrologs(text: String, scanLimit: Int): String {
        val out = StringBuilder(text.length)
        var i = 0
        var seenElement = false
        while (i < text.length) {
            if (i >= scanLimit) {
                out.append(text, i, text.length)
                break
            }
            if (text.startsWith("<?", i)) {
                val end = text.indexOf("?>", i + 2)
                if (end < 0 || end + 2 > scanLimit) throw V12XmlRejected("XXE_RESIDUAL_PROLOG")
                i = end + 2
                continue
            }
            if (text.regionMatches(i, "<!DOCTYPE", 0, 9, ignoreCase = true)) {
                if (seenElement) throw V12XmlRejected("XXE_RESIDUAL_DOCTYPE")
                var quote = 0.toChar()
                var j = i + 9
                var closed = -1
                while (j < scanLimit) {
                    val c = text[j]
                    when {
                        quote != 0.toChar() -> if (c == quote) quote = 0.toChar()
                        c == '"' || c == '\'' -> quote = c
                        c == '[' -> throw V12XmlRejected("XXE_INTERNAL_SUBSET")
                        c == '>' -> {
                            closed = j
                            break
                        }
                    }
                    j++
                }
                if (closed < 0) throw V12XmlRejected("XXE_RESIDUAL_DOCTYPE")
                i = closed + 1
                continue
            }
            val c = text[i]
            if (c == '<' && i + 1 < text.length &&
                (text[i + 1].isLetter() || text[i + 1] == '_' || text[i + 1] == ':')
            ) {
                seenElement = true
            }
            out.append(c)
            i++
        }
        return out.toString()
    }

    /** Single left-to-right pass; replacements are never rescanned (no double decoding). */
    private fun mapNamedEntities(text: String): String {
        val out = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            if (text[i] == '&') {
                val semi = text.indexOf(';', i + 1)
                if (semi in (i + 1)..(i + 32)) {
                    val code = entities[text.substring(i + 1, semi)]
                    if (code != null) {
                        out.append("&#").append(code).append(';')
                        i = semi + 1
                        continue
                    }
                }
            }
            out.append(text[i])
            i++
        }
        return out.toString()
    }

    private fun assertNoResidualDtdOrNamedEntity(text: String) {
        if (containsIgnoreCase(text, "<!DOCTYPE") || containsIgnoreCase(text, "<!ENTITY")) {
            throw V12XmlRejected("XXE_RESIDUAL")
        }
        var i = 0
        while (i < text.length) {
            if (text.startsWith("<![CDATA[", i)) {
                val end = text.indexOf("]]>", i + 9)
                if (end < 0) throw V12XmlRejected("MALFORMED_CDATA")
                i = end + 3
                continue
            }
            if (text.startsWith("<!--", i)) {
                val end = text.indexOf("-->", i + 4)
                if (end < 0) throw V12XmlRejected("MALFORMED_COMMENT")
                i = end + 3
                continue
            }
            if (text[i] == '&') {
                val consumed = numericReferenceLength(text, i)
                if (consumed < 0) throw V12XmlRejected("RESIDUAL_NAMED_ENTITY")
                i += consumed
                continue
            }
            i++
        }
    }

    private fun numericReferenceLength(text: String, start: Int): Int {
        var j = start + 1
        val hash = j < text.length && text[j] == '#'
        if (hash) j++
        val hex = hash && j < text.length && (text[j] == 'x' || text[j] == 'X')
        if (hex) j++
        val first = j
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
        val count = j - first
        val wellFormed = (if (hex) count in 1..6 else count in 1..7) && j < text.length && text[j] == ';'
        if (!wellFormed) return -1
        val code = text.substring(first, j).toLongOrNull(if (hex) 16 else 10) ?: return -1
        if (!isValidXmlCodePoint(code)) return -1
        return j - start + 1
    }
}

private fun containsIgnoreCase(haystack: String, needle: String): Boolean {
    var i = 0
    while (i + needle.length <= haystack.length) {
        if (haystack.regionMatches(i, needle, 0, needle.length, ignoreCase = true)) return true
        i++
    }
    return false
}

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

/** §3.15.12 exact fine-CFI generator and strict decoder over raw OPF itemrefs. */
private data class CfiItemref(val id: String, val linear: Boolean)

private class V12FineCfi(private val itemrefs: List<CfiItemref>) {
    private val linearRawIndices: List<Int> =
        itemrefs.indices.filter { itemrefs[it].linear }

    fun generate(linearOrdinal: Int, fraction: Double): String {
        require(linearRawIndices.isNotEmpty()) { "EPUB has no linear itemrefs" }
        val raw = linearRawIndices[linearOrdinal.coerceIn(0, linearRawIndices.lastIndex)]
        val step = 2 * (raw + 1)
        val scaled = fraction.coerceIn(0.0, 1.0) * V12_MAX_TICKS
        val ticks = (if (scaled.isNaN()) 0.0 else kotlin.math.round(scaled)).toInt().coerceIn(0, V12_MAX_TICKS)
        return "epubcfi(/6/$step[${safeCfiId(itemrefs[raw].id)}]!/2[c$linearOrdinal:f${ticks.toString().padStart(5, '0')}])"
    }

    data class Decoded(val rawItemrefIndex: Int, val linearOrdinal: Int, val ticks: Int, val fraction: Double)

    fun decode(cfi: String): Decoded {
        val match = FINE_CFI_REGEX.matchEntire(cfi.trim())
            ?: throw IllegalArgumentException("Not a five-digit fine CFI: $cfi")
        val step = match.groupValues[1].toInt()
        val id = match.groupValues[2]
        val ordinal = match.groupValues[3].toInt()
        val ticks = match.groupValues[4].toInt()
        if (step <= 0 || step % 2 != 0 || ticks > V12_MAX_TICKS) {
            throw IllegalArgumentException("Invalid CFI step or ticks: $cfi")
        }
        val raw = step / 2 - 1
        if (raw !in itemrefs.indices || !itemrefs[raw].linear || safeCfiId(itemrefs[raw].id) != id) {
            throw IllegalArgumentException("CFI does not address a linear itemref: $cfi")
        }
        val linearIndex = linearRawIndices.indexOf(raw)
        if (linearIndex != ordinal) {
            throw IllegalArgumentException("CFI linearOrdinal mismatch: $cfi")
        }
        return Decoded(raw, ordinal, ticks, ticks.toDouble() / V12_MAX_TICKS.toDouble())
    }

    private fun safeCfiId(id: String): String =
        id.filter { it.isLetterOrDigit() || it == '_' || it == '-' }

    private companion object {
        val FINE_CFI_REGEX = Regex("^epubcfi\\(/6/(\\d+)\\[([A-Za-z0-9_-]*)\\]!/2\\[c(\\d+):f(\\d{5})\\]\\)$")
    }
}

/** §3.15.23 ComicInfo.xml precedence with natural numeric fallback. */
private class V12ComicOrder(private val entries: List<String>) {
    fun ordered(comicInfoXml: String?): List<String> {
        val images = entries.filter { !it.endsWith('/') && isComicImage(it) }
        val declared = comicInfoXml?.let { parseComicInfo(it) }
        if (!declared.isNullOrEmpty()) {
            val byLower = images.associateBy { it.lowercase() }
            val resolved = declared.mapNotNull { byLower[it.lowercase()] }.distinct()
            if (resolved.isNotEmpty()) return resolved
        }
        return images.sortedWith(naturalNameComparator)
    }

    private fun parseComicInfo(xml: String): List<String>? {
        if (xml.length > V12_PROLOG_SCAN_CAP) return null
        val factory = DocumentBuilderFactory.newInstance().apply { isNamespaceAware = false }
        runCatching { factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true) }
        val document = runCatching {
            factory.newDocumentBuilder().apply {
                setEntityResolver { _, _ -> InputSource(ByteArrayInputStream(ByteArray(0))) }
                setErrorHandler(object : org.xml.sax.ErrorHandler {
                    override fun warning(exception: org.xml.sax.SAXParseException) = Unit
                    override fun error(exception: org.xml.sax.SAXParseException) {
                        throw exception
                    }
                    override fun fatalError(exception: org.xml.sax.SAXParseException) {
                        throw exception
                    }
                })
            }.parse(ByteArrayInputStream(xml.toByteArray(Charsets.UTF_8)))
        }.getOrNull() ?: return null
        if (!document.documentElement.tagName.equals("ComicInfo", ignoreCase = true)) return null
        val out = mutableListOf<String>()
        fun walk(node: Node) {
            var child = node.firstChild
            while (child != null) {
                if (child.nodeType == Node.ELEMENT_NODE) {
                    val element = child as Element
                    if (element.tagName.equals("Page", ignoreCase = true)) {
                        val image = element.getAttribute("Image")
                        if (!image.isNullOrBlank()) out += image
                    } else {
                        walk(element)
                    }
                }
                child = child.nextSibling
            }
        }
        walk(document.documentElement)
        return out.ifEmpty { null }
    }
}

private fun isComicImage(name: String): Boolean {
    val lower = name.substringAfterLast('/').lowercase()
    return listOf(".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp").any { lower.endsWith(it) }
}

/** §3.15.22 explicit ENTRY_TOO_LARGE instead of silent 64 MiB truncation. */
private object V12EntryGuard {
    fun read(
        input: InputStream,
        declaredSize: Long,
        maxBytes: Long = V12_ENTRY_CAP,
    ): ByteArray {
        if (declaredSize > maxBytes || declaredSize < 0) {
            throw RenderException("Archive entry exceeds 64 MiB", "ENTRY_TOO_LARGE")
        }
        val limit = minOf(declaredSize, maxBytes)
        if (limit > Int.MAX_VALUE - 8) {
            throw RenderException("Archive entry too large to decode", "ENTRY_TOO_LARGE")
        }
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(64 * 1024)
        var count = 0L
        while (true) {
            val read = input.read(buffer)
            if (read < 0) break
            count += read
            if (count > limit) throw RenderException("Archive entry exceeds declared size", "ENTRY_TOO_LARGE")
            out.write(buffer, 0, read)
        }
        return out.toByteArray()
    }
}

/** §3.15.11 active-section scroll fraction: never whole-document scroll height. */
private data class V12Section(val ordinal: Int, val top: Double, val height: Double)

private class V12ScrollBridge(
    private val sections: List<V12Section>,
    private val viewportHeight: Double,
) {
    fun activeAt(scrollY: Double): V12Section? =
        sections.firstOrNull { scrollY >= it.top && scrollY < it.top + it.height }

    fun fractionAt(scrollY: Double): Double {
        val section = activeAt(scrollY) ?: return 0.0
        val denominator = maxOf(1.0, section.height - viewportHeight)
        return ((scrollY - section.top) / denominator).coerceIn(0.0, 1.0)
    }
}

/** §3.15.15 Binder-safe 768 KiB raw threshold and <900 KiB control-message cap. */
private object V12BinderTransport {
    fun requiresOutOfBand(rawBytes: Long): Boolean = rawBytes > V12_BINDER_SAFE_BYTES

    fun controlMessageBytes(sessionId: String, ordinal: Int, assetRef: String): Long =
        "sessionId=$sessionId;chapterOrdinal=$ordinal;assetRef=$assetRef"
            .toByteArray(Charsets.UTF_8).size.toLong()

    fun base64Length(rawBytes: Long): Long = 4L * ((rawBytes + 2L) / 3L)
}

/** Pure-JVM in-memory SeekableSource; no file descriptors and no book bytes on disk (D32). */
private class V12BytesSource(private val bytes: ByteArray) : SeekableSource {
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

/** OPF with a linear="no" cover itemref at raw index 0 (§3.15.12). */
private fun nonLinearFirstOpfXml(): ByteArray =
    """<?xml version="1.0" encoding="UTF-8"?>
<package version="2.0" xmlns="http://www.idpf.org/2007/opf" unique-identifier="BookId">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Fixture Book</dc:title></metadata>
  <manifest>
    <item id="cover" href="cover.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch0" href="chapter0.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
    <item id="notes" href="notes.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch2" href="chapter2.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine toc="ncx">
    <itemref idref="cover" linear="no"/>
    <itemref idref="ch0"/>
    <itemref idref="ch1"/>
    <itemref idref="notes" linear="no"/>
    <itemref idref="ch2"/>
  </spine>
</package>""".toByteArray(Charsets.UTF_8)

private fun xhtml(body: String, prolog: String = ""): ByteArray =
    """<?xml version="1.0" encoding="UTF-8"?>
$prolog<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Chapter</title></head><body>$body</body></html>""".toByteArray(
        Charsets.UTF_8,
    )

private fun epubWithNonLinearFirst(
    prolog: String = "",
    body: String = "<p>Sample prose.</p>",
): ByteArray {
    val entries = linkedMapOf<String, ByteArray>(
        "mimetype" to "application/epub+zip".toByteArray(Charsets.UTF_8),
        "META-INF/container.xml" to containerXml(),
        "OEBPS/content.opf" to nonLinearFirstOpfXml(),
    )
    for (name in listOf("cover", "chapter0", "chapter1", "notes", "chapter2")) {
        entries["OEBPS/$name.xhtml"] = xhtml(body, prolog)
    }
    return zipOf(entries)
}

class V12ReaderArchitectureTest {
    @Test
    fun entityTableHas253GoldenNamesInSortedOrderIncludingAposAndPredefinedXmlEntities() {
        val pinned = loadPinnedEntityTable()
        val golden = parseGoldenEntities()
        assertEquals("Golden table count", 253, golden.size)
        assertEquals("Pinned table equals frozen 252 HTML4 + XML apos golden", golden, pinned)

        val rawKeys = JSON_ENTITY_ENTRY.findAll(findEntityTableFile().readText(Charsets.UTF_8))
            .map { it.groupValues[1] }.toList()
        assertEquals("No duplicate JSON keys", 253, rawKeys.toSet().size)
        assertEquals("Names are in ascending lexicographic order", rawKeys.sorted(), rawKeys)

        val predefined = mapOf("amp" to "38", "lt" to "60", "gt" to "62", "quot" to "34", "apos" to "39")
        for ((name, code) in predefined) {
            assertEquals("Predefined XML entity $name", code, pinned[name])
        }
        assertTrue("Sorted position of amp before apos", rawKeys.indexOf("amp") < rawKeys.indexOf("apos"))
        assertEquals(listOf("amp", "apos", "gt", "lt", "quot"), predefined.keys.sorted())
        assertEquals("nbsp", "160", pinned["nbsp"])
        assertEquals("copy", "169", pinned["copy"])
        assertEquals("euro", "8364", pinned["euro"])
        assertEquals("AElig", "198", pinned["AElig"])
        assertEquals("zwj", "8205", pinned["zwj"])
        assertEquals("zwnj", "8204", pinned["zwnj"])
        for ((name, code) in pinned) {
            val value = code.toLong()
            assertTrue("Valid XML codepoint for $name", isValidXmlCodePoint(value))
        }
    }

    @Test
    fun all253EntitiesMapInOnePassAcrossXmlDocuments() {
        val pipeline = V12XmlPipeline(loadPinnedEntityTable())
        val docs = listOf(
            "container.xml" to "<container><rootfile full-path=\"OEBPS/content.opf\"/></container>",
            "content.opf" to "<package><metadata><dc:title>Title</dc:title></metadata></package>",
            "toc.ncx" to "<ncx><navMap><navPoint><navLabel><text>One</text></navLabel></navPoint></navMap></ncx>",
            "nav.xhtml" to "<html><body><nav><ol><li><a href=\"c1.xhtml\">One</a></li></ol></nav></body></html>",
            "chapter.xhtml" to "<html><body><p>Text</p></body></html>",
        )
        for ((label, skeleton) in docs) {
            val body = buildString {
                for ((name, code) in parseGoldenEntities()) {
                    append("&").append(name).append("; &amp;").append(name).append("; ")
                }
            }
            val payload = skeleton.replaceFirst("</", " $body</")
            val mapped = pipeline.sanitize(payload.toByteArray(Charsets.UTF_8))
            for ((name, code) in parseGoldenEntities()) {
                assertTrue("$label: &$name; mapped to &#$code;", mapped.contains("&#$code;"))
                assertTrue("$label: &amp;$name; not double-decoded", mapped.contains("&#38;$name;"))
            }
            assertFalse("$label: no residual named entity", mapped.contains("&nbsp;"))
            assertFalse("$label: no residual apos", mapped.contains("&apos;"))
            assertFalse("$label: no residual DOCTYPE", mapped.contains("<!DOCTYPE", ignoreCase = true))
        }
        // Explicit predefined XML entity behavior, including apos, in a single pass.
        val single = pipeline.sanitize("<p>&amp; &lt; &gt; &quot; &apos; &amp;apos; &amp;lt;</p>".toByteArray(Charsets.UTF_8))
        assertEquals("<p>&#38; &#60; &#62; &#34; &#39; &#38;apos; &#38;lt;</p>", single)
    }

    @Test
    fun xxeDeclarationsInternalSubsetsAndResidualDoctypeFailClosed() {
        val pipeline = V12XmlPipeline(loadPinnedEntityTable())
        val xxe = "<!ENTITY xxe SYSTEM \"file:///etc/passwd\">"
        val cases = listOf(
            "<!DOCTYPE html [<!ELEMENT p ANY>]><html><body/></html>" to "XXE_INTERNAL_SUBSET",
            "<!DOCTYPE html [<!ENTITY xxe SYSTEM \"file:///etc/passwd\">]>" to "XXE_DECLARATION",
            "<?xml version=\"1.0\"?>$xxe<html><body/></html>" to "XXE_DECLARATION",
            "<html><body>$xxe</body></html>" to "XXE_DECLARATION",
            "<html><!DOCTYPE html SYSTEM \"about:legacy-compat\"><body/></html>" to "XXE_RESIDUAL_DOCTYPE",
            "<html><body>&customEntity;</body></html>" to "RESIDUAL_NAMED_ENTITY",
        )
        for ((xml, expected) in cases) {
            val error = expectCode<V12XmlRejected> { pipeline.sanitize(xml.toByteArray(Charsets.UTF_8)) }
            assertEquals(xml.take(64), expected, error.code)
        }

        val stripped = pipeline.sanitize(
            """<?xml-stylesheet type="text/xsl" href="a.xsl"?>
<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Strict//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-strict.dtd">
<html><body>&apos;&nbsp;</body></html>""".toByteArray(Charsets.UTF_8),
        )
        assertFalse(stripped.contains("<!DOCTYPE", ignoreCase = true))
        assertFalse(stripped.contains("<?xml-stylesheet"))
        assertFalse(stripped.contains("http://www.w3.org/TR/xhtml1/DTD"))
        assertTrue(stripped.contains("&#39;&#160;"))
    }

    @Test
    fun prologScanIs64KibAndDecodeCapIs8Mib() {
        val pipeline = V12XmlPipeline(loadPinnedEntityTable())
        val withinScan = "<!-- ${"x".repeat(60 * 1024)} -->\n<!DOCTYPE html SYSTEM \"about:legacy-compat\">"
        val within = pipeline.sanitize(xhtml("<p>Ok</p>", withinScan))
        assertFalse("DOCTYPE within 64 KiB is stripped", within.contains("<!DOCTYPE", ignoreCase = true))

        val beyondScan = "<!-- ${"x".repeat(70 * 1024)} -->\n<!DOCTYPE html SYSTEM \"about:legacy-compat\">"
        val late = expectCode<V12XmlRejected> { pipeline.sanitize(xhtml("<p>Ok</p>", beyondScan)) }
        assertTrue("Residual DOCTYPE beyond 64 KiB fails closed", late.code.startsWith("XXE"))

        val exact = xhtml("<p>Ok</p>")
        assertFalse("Exactly 8 MiB is within decode cap", pipeline.sanitize(ByteArray(V12_XML_DECODE_CAP)).isEmpty())
        val oversized = ByteArray(V12_XML_DECODE_CAP + 1) { 'a'.code.toByte() }
        assertEquals("XML_TOO_LARGE", expectCode<V12XmlRejected> { pipeline.sanitize(oversized) }.code)
        assertTrue(exact.size < V12_XML_DECODE_CAP)
    }

    @Test
    fun realEpubRendererMapsAll253PinnedEntitiesWithoutDoubleDecoding() {
        val entities = loadPinnedEntityTable()
        val body = buildString {
            append("<p>")
            for (name in entities.keys) {
                append('&').append(name).append("; &amp;").append(name).append("; ")
            }
            append("</p>")
        }
        val html = EpubRenderer().render(V12BytesSource(epubWithNonLinearFirst(body = body)), 0).data
        for ((name, code) in entities) {
            assertTrue("&$name; must map to &#$code;", html.contains("&#$code;"))
            assertTrue("&amp;$name; must not double-decode", html.contains("&#38;$name;"))
        }
        assertFalse(html.contains("&nbsp;"))
        assertFalse(html.contains("&apos;"))
    }

    @Test
    fun realEpubRendererEnforcesXxeAndPrologBoundsOnInMemoryFixtures() {
        val xxeCases = listOf(
            "" to "<!ENTITY xxe SYSTEM \"file:///etc/passwd\"><p>Text</p>",
            "<!DOCTYPE html [<!ENTITY xxe SYSTEM \"file:///etc/passwd\">]>" to "<p>Text</p>",
            "" to "<p>Undefined &customEntity;</p>",
            "<html><!DOCTYPE html SYSTEM \"about:legacy-compat\"></html>" to "",
        )
        for ((prolog, body) in xxeCases) {
            val error = expectFailure<RenderException> {
                EpubRenderer().render(V12BytesSource(epubWithNonLinearFirst(prolog, body)), 0)
            }
            assertEquals("UNSAFE_ARCHIVE", error.code)
        }
        val lateProlog = "<!-- ${"x".repeat(70 * 1024)} -->\n<!DOCTYPE html SYSTEM \"about:legacy-compat\">"
        val late = expectFailure<RenderException> {
            EpubRenderer().render(V12BytesSource(epubWithNonLinearFirst(lateProlog)), 0)
        }
        assertEquals("UNSAFE_ARCHIVE", late.code)

        val oversizedBody = "<p>${"a".repeat(8 * 1024 * 1024)}</p>"
        val failed = runCatching { EpubRenderer().render(V12BytesSource(epubWithNonLinearFirst(body = oversizedBody)), 0) }
        assertTrue("8 MiB + 1 document must be rejected", failed.isFailure)
        assertTrue(
            "Bounded decode failure",
            failed.exceptionOrNull() is RenderException ||
                failed.exceptionOrNull() is dev.smolfiddle.locusreader.source.CacheLimitException,
        )
    }

    @Test
    fun exactFineCfiGeneratorAndDecoderCoverNonLinearItemrefAtIndexZero() {
        val itemrefs = listOf(
            CfiItemref("cover", false),
            CfiItemref("ch0", true),
            CfiItemref("ch1", true),
            CfiItemref("notes", false),
            CfiItemref("ch2", true),
        )
        val cfi = V12FineCfi(itemrefs)
        val expected = listOf(
            0 to 0.0 to "epubcfi(/6/4[ch0]!/2[c0:f00000])",
            0 to 0.25 to "epubcfi(/6/4[ch0]!/2[c0:f02500])",
            1 to 0.5 to "epubcfi(/6/6[ch1]!/2[c1:f05000])",
            1 to 0.0001 to "epubcfi(/6/6[ch1]!/2[c1:f00001])",
            2 to 1.0 to "epubcfi(/6/10[ch2]!/2[c2:f10000])",
            2 to 1.75 to "epubcfi(/6/10[ch2]!/2[c2:f10000])",
            0 to -0.25 to "epubcfi(/6/4[ch0]!/2[c0:f00000])",
        )
        for ((pair, text) in expected) {
            val (ordinal, fraction) = pair
            assertEquals("generator for $ordinal/$fraction", text, cfi.generate(ordinal, fraction))
            val decoded = cfi.decode(text)
            assertEquals("raw itemref index for $text", listOf(1, 2, 4)[ordinal], decoded.rawItemrefIndex)
            assertEquals("linear ordinal for $text", ordinal, decoded.linearOrdinal)
            assertEquals(
                "round-trip fraction for $text",
                fraction.coerceIn(0.0, 1.0),
                decoded.fraction,
                1e-4,
            )
        }
        val invalid = listOf(
            "epubcfi(/6/1[ch0]!/2[c0:f00000])", // odd step
            "epubcfi(/6/2[cover]!/2[c0:f00000])", // linear="no" at index 0
            "epubcfi(/6/4[ch0]!/2[c1:f00000])", // linearOrdinal mismatch
            "epubcfi(/6/4[ch0]!/2[c0:f10001])", // ticks > 10000
            "epubcfi(/6/4[ch0]!/2[c0:f250])", // not five digits
        )
        for (text in invalid) {
            val rejected = runCatching { cfi.decode(text) }
            assertTrue("Strict decoder must reject $text", rejected.isFailure)
        }
    }

    @Test
    fun realEpubRendererGeneratesExactFineCfiWithNonLinearItemrefAtIndexZero() {
        val source = V12BytesSource(epubWithNonLinearFirst())
        val renderer: EpubRenderer = EpubRenderer()
        val samples = listOf(
            0 to 0.0 to "epubcfi(/6/4[ch0]!/2[c0:f00000])",
            0 to 0.25 to "epubcfi(/6/4[ch0]!/2[c0:f02500])",
            1 to 0.5 to "epubcfi(/6/6[ch1]!/2[c1:f05000])",
            1 to 0.0001 to "epubcfi(/6/6[ch1]!/2[c1:f00001])",
            2 to 1.0 to "epubcfi(/6/10[ch2]!/2[c2:f10000])",
            2 to 1.75 to "epubcfi(/6/10[ch2]!/2[c2:f10000])",
        )
        val fineCfi = Regex("^epubcfi\\(/6/\\d+\\[[A-Za-z0-9_-]+\\]!/2\\[c\\d+:f\\d{5}\\]\\)$")
        for ((pair, expected) in samples) {
            val (ordinal, fraction) = pair
            val actual = renderer.cfiAtScroll(source, ordinal, fraction)
            assertEquals("exact fine CFI for ordinal $ordinal fraction $fraction", expected, actual)
            assertTrue("zero-padded five-digit ticks: $actual", fineCfi.matches(actual))
            val (restoredOrdinal, restoredFraction) = renderer.scrollForCfi(source, actual)
            assertEquals("round-trip ordinal for $actual", ordinal, restoredOrdinal)
            assertEquals("round-trip fraction for $actual", fraction.coerceIn(0.0, 1.0), restoredFraction, 1e-4)
            assertEquals("pageForLocator for $actual", ordinal, renderer.pageForLocator(source, actual))
        }
        assertEquals(3, renderer.pageCount(source))
    }

    @Test
    fun naturalComicOrderingUsesComicInfoPrecedenceAndNaturalNumericFallback() {
        val entries = listOf(
            "ComicInfo.xml",
            "page-10.webp",
            "page-2.jpg",
            "Page-01.JPG",
            "page-3.png",
            "cover.jpeg",
        )
        assertEquals(
            listOf("cover.jpeg", "Page-01.JPG", "page-2.jpg", "page-3.png", "page-10.webp"),
            entries.filter { isComicImage(it) }.sortedWith(naturalNameComparator),
        )
        val order = V12ComicOrder(entries)
        val comicInfo = """<?xml version="1.0"?>
<ComicInfo><Pages>
  <Page Image="page-10.webp"/>
  <Page Image="Page-01.JPG"/>
  <Page Image="page-2.jpg"/>
  <Page Image="page-3.png"/>
  <Page Image="cover.jpeg"/>
</Pages></ComicInfo>"""
        assertEquals(
            listOf("page-10.webp", "Page-01.JPG", "page-2.jpg", "page-3.png", "cover.jpeg"),
            order.ordered(comicInfo),
        )
        assertTrue("WebP and JPEG preserved", order.ordered(null).contains("page-10.webp"))
        assertEquals("case-insensitive ComicInfo match", listOf("page-10.webp", "page-2.jpg"),
            V12ComicOrder(listOf("page-2.jpg", "page-10.webp"))
                .ordered("<ComicInfo><Page Image=\"PAGE-10.WEBP\"/><Page Image=\"page-2.jpg\"/></ComicInfo>"))
        assertEquals("malformed ComicInfo falls back to natural order", order.ordered("<ComicInfo><Pages>"),
            order.ordered(null))
        assertEquals("XXE-bearing ComicInfo falls back to natural order", order.ordered(
            "<!DOCTYPE ComicInfo [<!ENTITY xxe SYSTEM \"file:///etc/passwd\">]><ComicInfo/>",
        ), order.ordered(null))
        assertEquals("missing ComicInfo images are skipped without disturbing declared order",
            listOf("page-10.webp", "page-2.jpg"),
            order.ordered("<ComicInfo><Page Image=\"missing.png\"/><Page Image=\"page-10.webp\"/><Page Image=\"page-2.jpg\"/></ComicInfo>"))
    }

    @Test
    fun archiveEntryAbove64MibRaisesExplicitEntryTooLarge() {
        assertEquals(V12_ENTRY_CAP, ArchiveValidator.MAX_ENTRY_READ_BYTES)
        val refusingInput = object : InputStream() {
            override fun read(): Int = throw AssertionError("must reject before reading payload")
            override fun read(b: ByteArray, off: Int, len: Int): Int =
                throw AssertionError("must reject before reading payload")
        }
        val oversized = expectFailure<RenderException> {
            V12EntryGuard.read(refusingInput, V12_ENTRY_CAP + 1)
        }
        assertEquals("ENTRY_TOO_LARGE", oversized.code)

        val payload = ByteArray(128) { it.toByte() }
        assertEquals(payload.toList(), V12EntryGuard.read(ByteArrayInputStream(payload), payload.size.toLong()).toList())
        val truncated = expectFailure<RenderException> {
            V12EntryGuard.read(ByteArrayInputStream(payload), 64L, maxBytes = 96L)
        }
        assertEquals("ENTRY_TOO_LARGE", truncated.code)

        // Frozen v1.1 guard rejects implausible declared sizes with the same code.
        val hugeDeclared = expectFailure<RenderException> {
            ArchiveValidator.readEntryBytes(ByteArrayInputStream(ByteArray(16)), Long.MAX_VALUE)
        }
        assertEquals("ENTRY_TOO_LARGE", hugeDeclared.code)
        val sizeMismatch = expectFailure<RenderException> {
            ArchiveValidator.readEntryBytes(ByteArrayInputStream(payload), 64L)
        }
        assertEquals("UNSAFE_ARCHIVE", sizeMismatch.code)

        val productionOversized = expectFailure<RenderException> {
            ArchiveValidator.readEntryBytes(refusingInput, ArchiveValidator.MAX_ENTRY_READ_BYTES + 1)
        }
        assertEquals("ENTRY_TOO_LARGE", productionOversized.code)
    }

    @Test
    fun productionComicInfoOrderingOverridesNaturalNumericOrder() {
        val images = listOf("cover.jpeg", "Page-01.JPG", "page-2.jpg", "page-3.png", "page-10.webp")
        val xml = """<?xml version="1.0"?>
<ComicInfo><Pages>
  <Page Image="page-10.webp"/>
  <Page Image="Page-01.JPG"/>
  <Page Image="page-2.jpg"/>
  <Page Image="page-3.png"/>
  <Page Image="cover.jpeg"/>
</Pages></ComicInfo>""".toByteArray(Charsets.UTF_8)
        assertEquals(
            listOf("page-10.webp", "Page-01.JPG", "page-2.jpg", "page-3.png", "cover.jpeg"),
            ComicInfoOrdering.apply(images, images + "ComicInfo.xml") { name ->
                if (name == "ComicInfo.xml") xml else null
            },
        )
        assertEquals(
            images,
            ComicInfoOrdering.apply(images, images + "ComicInfo.xml") { null },
        )
    }

    @Test
    fun activeSectionScrollFractionUsesSectionDenominatorAndClamps() {
        val viewport = 1000.0
        val sections = listOf(
            V12Section(ordinal = 0, top = 0.0, height = 1000.0),
            V12Section(ordinal = 1, top = 1000.0, height = 2000.0),
            V12Section(ordinal = 2, top = 3000.0, height = 2000.0),
        )
        val bridge = V12ScrollBridge(sections, viewport)
        assertEquals(1, bridge.activeAt(1500.0)?.ordinal)
        // Section denominator = max(1, 2000 - 1000) = 1000 -> (1500 - 1000)/1000 = 0.5.
        assertEquals(0.5, bridge.fractionAt(1500.0), 1e-9)
        // Whole-document denominator would be (5000 - 1000) = 4000 -> 0.375.
        val wholeDocumentFraction = 1500.0 / (5000.0 - viewport)
        assertNotEquals("Must not use whole-document scroll height", wholeDocumentFraction, bridge.fractionAt(1500.0), 1e-6)

        assertEquals("clamp before first section", 0.0, bridge.fractionAt(-50.0), 1e-9)
        assertEquals("zero at active section top", 0.0, bridge.fractionAt(1000.0), 1e-9)
        assertEquals("clamp past section denominator", 1.0, bridge.fractionAt(2200.0), 1e-9)
        assertEquals("ordinal 2 active at boundary", 2, bridge.activeAt(3000.0)?.ordinal)
        assertEquals("ordinal 2 scroll uses its own denominator", 0.1, bridge.fractionAt(3100.0), 1e-9)
        assertEquals("section equal to viewport clamps to 0.0 at top", 0.0, bridge.fractionAt(0.0), 1e-9)
        assertEquals("section equal to viewport clamps to 1.0 inside", 1.0, bridge.fractionAt(500.0), 1e-9)

        // Degenerate section height <= viewport height: denominator is max(1, ...) and never NaN/Inf.
        val short = V12ScrollBridge(listOf(V12Section(ordinal = 4, top = 100.0, height = 400.0)), viewport)
        assertEquals(0.0, short.fractionAt(100.0), 1e-9)
        assertEquals(1.0, short.fractionAt(200.0), 1e-9)
        assertEquals(0.0, short.fractionAt(1000.0), 1e-9)
        assertTrue("finite clamp", short.fractionAt(200.0).isFinite())
    }

    @Test
    fun binderSafe768KibThresholdKeepsControlMessagesUnder900Kib() {
        assertEquals(786_432L, V12_BINDER_SAFE_BYTES)
        assertEquals(921_600L, V12_BINDER_CONTROL_CAP)
        assertEquals("production 768 KiB inline ceiling", V12_BINDER_SAFE_BYTES,
            EpubPlatformView.MAX_HTML_CHANNEL_BYTES.toLong())
        assertFalse(V12BinderTransport.requiresOutOfBand(V12_BINDER_SAFE_BYTES))
        assertTrue(V12BinderTransport.requiresOutOfBand(V12_BINDER_SAFE_BYTES + 1))
        for (raw in listOf(V12_BINDER_SAFE_BYTES + 1, 1024L * 1024L, 8L * 1024L * 1024L)) {
            assertTrue("chapter HTML / zoomed bitmap / cover at $raw must be offloaded",
                V12BinderTransport.requiresOutOfBand(raw))
            val control = V12BinderTransport.controlMessageBytes(
                "session-1", 2, "ashmem://locus/session-1/chapter/2",
            )
            assertTrue("control message under 900 KiB", control < V12_BINDER_CONTROL_CAP)
        }
        // Base64 of the 768 KiB inline ceiling is 1 MiB, already above the 900 KiB control cap.
        assertEquals(1_048_576L, V12BinderTransport.base64Length(V12_BINDER_SAFE_BYTES))
        assertTrue(V12BinderTransport.base64Length(V12_BINDER_SAFE_BYTES) > V12_BINDER_CONTROL_CAP)
    }

    private inline fun <reified T : Throwable> expectCode(block: () -> Unit): T {
        try {
            block()
        } catch (error: Throwable) {
            if (error is T) return error
            throw AssertionError("Expected ${T::class.java.simpleName}, got ${error.javaClass.simpleName}: ${error.message}", error)
        }
        fail("Expected ${T::class.java.simpleName} to be thrown")
        throw AssertionError("Expected ${T::class.java.simpleName} to be thrown")
    }
}
