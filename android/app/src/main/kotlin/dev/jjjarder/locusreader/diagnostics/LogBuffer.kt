package dev.jjjarder.locusreader.diagnostics

import java.time.Instant

/**
 * D44/D27: bounded in-memory ring buffer for local-only diagnostics.
 * No line is ever transmitted off the device (D27); book bytes are never logged (D3).
 */
object LogBuffer {
    private const val CAPACITY = 256
    private val lines = ArrayDeque<String>(CAPACITY)

    @Synchronized
    fun record(tag: String, message: String) {
        val cleanMessage = message.replace('\r', ' ').replace('\n', ' ')
        lines.addLast("${Instant.now()} [$tag] $cleanMessage")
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
