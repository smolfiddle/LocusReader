package dev.smolfiddle.locusreader.diagnostics

import java.time.Instant

/**
 * D44/D222/§3.14.9: bounded in-memory ring buffer for local-only diagnostics.
 * Only fixed error codes and bounded numeric or category fields are stored.
 * Raw URIs, paths, display names, entry paths, and book-derived exception text
 * are never recorded (S4-02/AUD-15).
 */
object LogBuffer {
    private const val CAPACITY = 256
    private val lines = ArrayDeque<String>(CAPACITY)
    private val codeRe = Regex("""\b[A-Z][A-Z0-9_]{1,31}\b""")
    private val boundedFieldRe = Regex("""\b(count|index|size|bytes|code|ms|tier)=(\d{1,9})\b""")

    @Synchronized
    fun record(tag: String, message: String) {
        val safeTag = if (tag.matches(Regex("[A-Z][A-Z0-9_]{0,31}"))) tag else "DIAG"
        val codes = codeRe.findAll(message).map { it.value }.take(3).toList()
        val fields = boundedFieldRe.findAll(message).map { "${it.groupValues[1]}=${it.groupValues[2]}" }.take(3).toList()
        val payload = (codes + fields).joinToString(" ")
        lines.addLast("${Instant.now()} [$safeTag]${if (payload.isEmpty()) "" else " $payload"}")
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
