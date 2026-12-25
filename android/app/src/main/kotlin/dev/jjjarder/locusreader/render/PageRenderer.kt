package dev.jjjarder.locusreader.render

import dev.jjjarder.locusreader.source.SeekableSource

/** D5/D100: every format renderer consumes only [SeekableSource]; tiers remain invisible. */
interface PageRenderer {
    fun pageCount(source: SeekableSource): Int

    fun render(source: SeekableSource, index: Int): RenderedPage

    /** D71: locator strings are CFIs for EPUB, page indices for paged formats, char offsets for text. */
    fun toc(source: SeekableSource): List<Pair<String, String>>

    /** D90: converts a stored locator into a clamped page index after an edited-source reload. */
    fun pageForLocator(source: SeekableSource, locator: String?): Int {
        val count = pageCount(source)
        if (count <= 0) return 0
        val numeric = locator?.substringAfterLast(':')?.toIntOrNull() ?: return 0
        return numeric.coerceIn(0, count - 1)
    }
}

/** D15/D71: mirrors Dart PageResult; data is base64 for image, UTF-8 payload for html/text. */
data class RenderedPage(
    val kind: String,
    val data: String,
    val width: Int,
    val height: Int,
    val locator: String,
    val progress: Double,
    val chapter: String? = null,
    val notice: String? = null,
)

/** D15: mirrors Dart TocEntry; destructuring keeps Pair-based renderer signatures usable. */
data class TocItem(val title: String, val locator: String)

fun List<Pair<String, String>>.toTocItems(): List<TocItem> =
    map { (title, locator) -> TocItem(title, locator) }

/** D33/D58: bounded parser failure; code is surfaced as an in-app error (never a raw stack). */
class RenderException(message: String, val code: String = "RENDER_ERROR") : Exception(message)

internal fun progressFor(index: Int, count: Int): Double =
    if (count <= 0) 0.0 else ((index + 1).toDouble() / count.toDouble()).coerceIn(0.0, 1.0)

internal fun pageLocator(index: Int): String = index.toString()
