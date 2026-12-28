package dev.smolfiddle.locusreader.render

import dev.smolfiddle.locusreader.source.SeekableSource
import java.nio.ByteBuffer
import java.nio.CharBuffer
import java.nio.charset.CharsetDecoder
import java.nio.charset.CoderResult
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets

/**
 * D12/D71: progressive character-window reading with character-offset locators.
 * Boundary extension reads only enough chunks to reach the requested page.
 */
class TextRenderer(private val format: String) : PageRenderer {
    private data class Boundary(val charOffset: Int, val byteOffset: Long)

    private val pageChars = if (format == "txt") 4000 else 6000
    private val readChunk = 64 * 1024
    private val boundaries = mutableListOf(Boundary(0, 0L))
    private var cachedSource: SeekableSource? = null
    private var eofChars = -1

    override fun pageCount(source: SeekableSource): Int {
        synchronized(this) {
            resetIfChanged(source)
            if (source.size() > FULL_COUNT_LIMIT) return -1
            while (boundaries.last().byteOffset < source.size()) {
                boundaries.add(nextBoundary(source, boundaries.last()))
            }
            return maxOf(1, boundaries.size)
        }
    }

    override fun render(source: SeekableSource, index: Int): RenderedPage {
        val count = pageCount(source)
        if (count >= 0 && index >= count) {
            throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        }
        val start = synchronized(this) {
            resetIfChanged(source)
            while (boundaries.size <= index && boundaries.last().byteOffset < source.size()) {
                boundaries.add(nextBoundary(source, boundaries.last()))
            }
            boundaries.getOrNull(index)
                ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        }
        val end = synchronized(this) {
            while (boundaries.size <= index + 1 && boundaries.last().byteOffset < source.size()) {
                boundaries.add(nextBoundary(source, boundaries.last()))
            }
            boundaries.getOrNull(index + 1)
                ?: Boundary(eofChars.takeIf { it >= 0 } ?: start.charOffset, source.size())
        }
        val byteLength = (end.byteOffset - start.byteOffset).toInt()
        val raw = if (byteLength > 0) {
            String(source.read(start.byteOffset, byteLength), Charsets.UTF_8)
        } else {
            ""
        }
        val payload = when (format) {
            "html" -> htmlToText(raw)
            "markdown" -> markdownToText(raw)
            else -> raw
        }
        val progress = when {
            end.byteOffset >= source.size() -> 1.0
            eofChars > 0 -> (end.charOffset.toDouble() / eofChars.toDouble()).coerceIn(0.0, 1.0)
            source.size() > 0 -> (end.byteOffset.toDouble() / source.size().toDouble()).coerceIn(0.0, 1.0)
            else -> 0.0
        }
        return RenderedPage(
            kind = "text",
            data = payload,
            width = 0,
            height = 0,
            locator = start.charOffset.toString(),
            progress = progress,
        )
    }

    override fun toc(source: SeekableSource): List<Pair<String, String>> = emptyList()

    /** D71: resolves a stored character offset to the page whose start is <= offset. */
    override fun pageForLocator(source: SeekableSource, locator: String?): Int {
        val offset = locator?.substringBefore('@')?.trim()?.substringAfterLast(':')?.toIntOrNull() ?: return 0
        if (offset <= 0) return 0
        synchronized(this) {
            resetIfChanged(source)
            val total = source.size()
            while (boundaries.last().byteOffset < total &&
                boundaries.last().charOffset <= offset
            ) {
                boundaries.add(nextBoundary(source, boundaries.last()))
            }
            var low = 0
            var high = boundaries.lastIndex
            while (low < high) {
                val mid = (low + high + 1) / 2
                if (boundaries[mid].charOffset <= offset) low = mid else high = mid - 1
            }
            return low
        }
    }

    private fun resetIfChanged(source: SeekableSource) {
        if (cachedSource !== source) {
            cachedSource = source
            boundaries.clear()
            boundaries.add(Boundary(0, 0L))
            eofChars = -1
        }
    }

    /** Decodes UTF-8 across chunk boundaries, then prefers a newline near the page end. */
    private fun nextBoundary(source: SeekableSource, from: Boundary): Boundary {
        val decoder: CharsetDecoder = StandardCharsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPLACE)
            .onUnmappableCharacter(CodingErrorAction.REPLACE)
        val text = StringBuilder()
        val totalBytes = source.size()
        var bytePos = from.byteOffset
        while (bytePos < totalBytes && text.length < pageChars) {
            val length = minOf(readChunk.toLong(), totalBytes - bytePos).toInt()
            val bytes = source.read(bytePos, length)
            if (bytes.isEmpty()) break
            val atEof = bytePos + bytes.size >= totalBytes
            val inBuffer = ByteBuffer.wrap(bytes)
            val outBuffer = CharBuffer.allocate(pageChars - text.length)
            val result = decoder.decode(inBuffer, outBuffer, atEof)
            outBuffer.flip()
            text.append(outBuffer)
            bytePos += inBuffer.position()
            if (result == CoderResult.UNDERFLOW && atEof) break
        }
        if (bytePos >= totalBytes) {
            eofChars = from.charOffset + text.length
            return Boundary(eofChars, totalBytes)
        }
        val breakFrom = pageChars * 3 / 5
        val newline = if (breakFrom < text.length) text.indexOf('\n', breakFrom) else -1
        if (newline >= 0 && newline + 1 < text.length) {
            val keep = newline + 1
            val consumedBytes = text.substring(0, keep).toString().toByteArray(Charsets.UTF_8).size
            return Boundary(from.charOffset + keep, from.byteOffset + consumedBytes)
        }
        val consumedBytes = text.toString().toByteArray(Charsets.UTF_8).size
        return Boundary(from.charOffset + text.length, from.byteOffset + consumedBytes)
    }

    private fun htmlToText(raw: String): String {
        val stripped = HTML_BLOCK.replace(raw, "\n")
            .replace(HTML_COMMENT, "")
            .replace(HTML_TAG, "")
        return decodeEntities(stripped).replace(Regex("\n{3,}"), "\n\n").trim()
    }

    private fun markdownToText(raw: String): String =
        raw.replace(MD_IMAGE, "$1")
            .replace(MD_LINK, "$1")
            .replace(MD_FENCE, "")
            .replace(MD_HEADING, "")
            .replace(MD_QUOTE, "")
            .replace(MD_EMPHASIS, "$2")

    private fun decodeEntities(value: String): String =
        value.replace("&nbsp;", " ")
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&apos;", "'")

    private companion object {
        const val FULL_COUNT_LIMIT = 16L * 1024 * 1024
        val HTML_BLOCK = Regex(
            "(?is)<(script|style)\\b[^>]*>.*?</\\1>|<br\\s*/?>|</(p|div|h[1-6]|li|tr|section|article)>",
        )
        val HTML_COMMENT = Regex("(?s)<!--.*?-->")
        val HTML_TAG = Regex("(?s)<[^>]+>")
        val MD_IMAGE = Regex("!\\[([^\\]]*)\\]\\([^)]*\\)")
        val MD_LINK = Regex("\\[([^\\]]+)\\]\\([^)]*\\)")
        val MD_FENCE = Regex("(?m)^\\s*```.*$")
        val MD_HEADING = Regex("(?m)^\\s*#{1,6}\\s*")
        val MD_QUOTE = Regex("(?m)^\\s*>\\s?")
        val MD_EMPHASIS = Regex("(\\*\\*|__|\\*|_|`)(.+?)\\1")
    }
}
