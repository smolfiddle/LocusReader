package dev.jjjarder.locusreader.diagnostics

import java.time.Instant

/**
 * D44/D222: bounded in-memory ring buffer for local-only diagnostics.
 * No line leaves the device (D27), and raw URIs, paths, display names, archive
 * entry paths, and book-derived exception text are redacted (§3.14.9).
 */
object LogBuffer {
    private const val CAPACITY = 256
    private val lines = ArrayDeque<String>(CAPACITY)
    private val uriRe = Regex("""[a-zA-Z][a-zA-Z0-9+.-]*://\S+""")
    private val pathRe = Regex("""(?:^|\s)/[A-Za-z0-9._/\- ]{3,}""")
    private val entryRe = Regex("""(?i)\b[^\s:]+?\.(?:xhtml?|html?|ncx|opf|jpe?g|png|webp|pdf|cbz|cbr)\b""")

    @Synchronized
    fun record(tag: String, message: String) {
        val redacted = message
            .replace(uriRe, "<uri>")
            .replace(entryRe, "<entry>")
            .replace(pathRe, " <path>")
            .replace(Regex("""(?i)(name|title|path)=[^,\s)]+"""), "$1=<redacted>")
            .replace('\r', ' ')
            .replace('\n', ' ')
        lines.addLast("${Instant.now()} [$tag] $redacted")
        while (lines.size > CAPACITY) {
            lines.removeFirst()
        }
    }

    @Synchronized
    fun lines(): List<String> = lines.toList()

    @Synchronized
    fun clear() {
        lines.clear()
    }
}
