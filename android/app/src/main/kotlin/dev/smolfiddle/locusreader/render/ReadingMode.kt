package dev.smolfiddle.locusreader.render

/** D355: canonical reading modes with legacy tap/scrollSwipe aliases. */
fun canonicalReadingMode(raw: String?): String? = when (raw?.trim()?.lowercase()) {
    "horizontal", "tap" -> "horizontal"
    "vertical", "scrollswipe" -> "vertical"
    else -> null
}

fun normalizeReadingMode(raw: String?): String = canonicalReadingMode(raw) ?: "vertical"
