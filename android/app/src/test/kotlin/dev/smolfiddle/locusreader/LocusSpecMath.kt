package dev.smolfiddle.locusreader

import dev.smolfiddle.locusreader.source.SourceTier
import java.security.MessageDigest

/** D6/D57/D90: pure-JVM reference math for spec invariants exercised by unit tests. */
internal object LocusSpecMath {
    fun chunkIndexFor(offset: Long, chunkSize: Int): Int = (offset / chunkSize).toInt()

    /**
     * D73/D86: pure-JVM mirror of TierSelector.select branch order — seekable descriptor
     * without tree grant wins, seekable child under grant is second, non-seekable stream last
     * and requires an installed Context for cacheDir.
     */
    fun selectTier(
        seekable: Boolean,
        treeGrantPresent: Boolean,
        contextInstalled: Boolean = true,
    ): SourceTier = when {
        seekable && !treeGrantPresent -> SourceTier.DIRECT
        seekable -> SourceTier.PERSISTENT
        contextInstalled -> SourceTier.CHUNKED
        else -> throw IllegalStateException("session context not initialized")
    }

    /** Highest retained chunk index when capBytes are available (mirrors ChunkWriter). */
    fun maxStoredChunkIndex(capBytes: Long, chunkSize: Int): Int =
        if (capBytes <= 0L) -1 else ((capBytes - 1L) / chunkSize).toInt()

    fun shouldRetainChunk(index: Int, storedBytes: Long, filled: Int, capBytes: Long, chunkSize: Int): Boolean =
        index <= maxStoredChunkIndex(capBytes, chunkSize) && storedBytes + filled <= capBytes

    /** D35/D57: hashing always covers all bytes; retention is bounded independently. */
    fun streamChunks(content: ByteArray, chunkSize: Int, capBytes: Long): StreamReport {
        val digest = MessageDigest.getInstance("SHA-256")
        val retained = ArrayList<Int>()
        var storedBytes = 0L
        var index = 0
        var offset = 0
        while (offset < content.size) {
            val filled = minOf(chunkSize, content.size - offset)
            digest.update(content, offset, filled)
            if (shouldRetainChunk(index, storedBytes, filled, capBytes, chunkSize)) {
                retained.add(index)
                storedBytes += filled
            }
            index++
            offset += filled
        }
        return StreamReport(retained.toList(), digest.digest().toHex(), content.size.toLong())
    }

    fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).toHex()

    fun ByteArray.toHex(): String = buildString(size * 2) {
        for (byte in this@toHex) {
            val value = byte.toInt() and 0xff
            append(HEX[value ushr 4])
            append(HEX[value and 0x0f])
        }
    }

    private const val HEX = "0123456789abcdef"

    data class StreamReport(
        val retainedChunks: List<Int>,
        val hashHex: String,
        val totalBytes: Long,
    )

    /**
     * D83/D90: complete rows match only by full-content SHA-256; incomplete rows match by
     * authority + display_name with size/mtime corroboration and user confirmation.
     */
    data class ProviderIdentity(
        val authority: String,
        val displayName: String,
        val size: Long? = null,
        val mtime: Long? = null,
    )

    enum class MatchKind { COMPLETE_HASH, INCOMPLETE_CONFIRM, NONE }

    data class MatchResult(val kind: MatchKind, val corroborated: Boolean)

    fun matchRePick(
        candidateHash: String?,
        candidate: ProviderIdentity,
        rowHash: String?,
        row: ProviderIdentity,
    ): MatchResult = when {
        candidateHash != null && rowHash != null ->
            if (candidateHash == rowHash) MatchResult(MatchKind.COMPLETE_HASH, true)
            else MatchResult(MatchKind.NONE, false)

        rowHash == null && row.authority == candidate.authority &&
            row.displayName == candidate.displayName -> {
            val sizeMatches = candidate.size != null && row.size != null && candidate.size == row.size
            val mtimeMatches = candidate.mtime != null && row.mtime != null && candidate.mtime == row.mtime
            MatchResult(MatchKind.INCOMPLETE_CONFIRM, sizeMatches || mtimeMatches)
        }

        else -> MatchResult(MatchKind.NONE, false)
    }
}

internal inline fun <reified T : Throwable> expectFailure(block: () -> Unit): T {
    try {
        block()
    } catch (error: Throwable) {
        if (error is T) return error
        throw AssertionError("Expected ${T::class.java.simpleName}, got ${error.javaClass.simpleName}", error)
    }
    throw AssertionError("Expected ${T::class.java.simpleName} to be thrown")
}
