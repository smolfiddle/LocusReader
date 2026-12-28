package dev.smolfiddle.locusreader.source

/** D5: single tier-agnostic byte-source contract for every format parser. */
interface SeekableSource {
    fun read(offset: Long, length: Int): ByteArray
    fun size(): Long
    fun close()
}

/** D4/D73: tier chosen once at open. */
enum class SourceTier { DIRECT, PERSISTENT, CHUNKED }

/** D32: read-only open; no write path exists for book sources. */
class SourceException(message: String, val code: String = "SOURCE_ERROR") : Exception(message)

/** D35/D82: bounded cache or stalled writer condition. */
class CacheLimitException(message: String, val code: String = "CACHE_CAP") : Exception(message)
