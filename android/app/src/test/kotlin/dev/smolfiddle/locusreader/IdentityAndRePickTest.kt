package dev.smolfiddle.locusreader

import dev.smolfiddle.locusreader.meta.BookRow
import dev.smolfiddle.locusreader.meta.DEFAULT_ENABLED_FORMATS
import dev.smolfiddle.locusreader.meta.OpenMeta
import dev.smolfiddle.locusreader.meta.RePickCandidate
import dev.smolfiddle.locusreader.source.TierSelector
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** D21/D75/D90/AC-119: SHA-256 identity, provider fields, and re-pick match logic. */
class IdentityAndRePickTest {
    @Test
    fun sha256IdentityHelperMatchesKnownVectorsAndIsContentOnly() {
        assertEquals(
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            LocusSpecMath.sha256Hex("abc".toByteArray()),
        )
        assertEquals(
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            LocusSpecMath.sha256Hex(ByteArray(0)),
        )
        val bytes = "same book bytes".toByteArray()
        // Moving or renaming a file does not change its full-content SHA-256 (D21/D34).
        assertEquals(LocusSpecMath.sha256Hex(bytes), LocusSpecMath.sha256Hex(bytes.copyOf()))
        assertFalse(LocusSpecMath.sha256Hex(bytes) == LocusSpecMath.sha256Hex("other bytes".toByteArray()))
        assertEquals(64, LocusSpecMath.sha256Hex(bytes).length)
    }

    @Test
    fun rePickMatchesCompleteRowsOnlyByContentHash() {
        val identity = LocusSpecMath.ProviderIdentity(
            authority = "com.android.providers.downloads.documents",
            displayName = "book.epub",
            size = 1024L,
        )
        val sameHash = LocusSpecMath.matchRePick(
            candidateHash = "a".repeat(64),
            candidate = identity,
            rowHash = "a".repeat(64),
            row = identity.copy(displayName = "renamed.epub"),
        )
        assertEquals(LocusSpecMath.MatchKind.COMPLETE_HASH, sameHash.kind)
        assertTrue(sameHash.corroborated)

        val differentHash = LocusSpecMath.matchRePick(
            candidateHash = "a".repeat(64),
            candidate = identity,
            rowHash = "b".repeat(64),
            row = identity,
        )
        assertEquals(LocusSpecMath.MatchKind.NONE, differentHash.kind)
    }

    @Test
    fun incompleteRowsMatchOnAuthorityAndDisplayNameWithCorroboration() {
        val row = LocusSpecMath.ProviderIdentity(
            authority = "com.android.externalstorage.documents",
            displayName = "comic.cbz",
            size = 4096L,
            mtime = 1_700_000_000_000L,
        )
        val confirmedSize = LocusSpecMath.matchRePick(
            candidateHash = null,
            candidate = row.copy(mtime = null),
            rowHash = null,
            row = row,
        )
        assertEquals(LocusSpecMath.MatchKind.INCOMPLETE_CONFIRM, confirmedSize.kind)
        assertTrue(confirmedSize.corroborated)

        val confirmedMtime = LocusSpecMath.matchRePick(
            candidateHash = null,
            candidate = row.copy(size = null),
            rowHash = null,
            row = row,
        )
        assertEquals(LocusSpecMath.MatchKind.INCOMPLETE_CONFIRM, confirmedMtime.kind)
        assertTrue(confirmedMtime.corroborated)

        val uncorroborated = LocusSpecMath.matchRePick(
            candidateHash = null,
            candidate = row.copy(size = 2048L, mtime = 42L),
            rowHash = null,
            row = row,
        )
        assertEquals(LocusSpecMath.MatchKind.INCOMPLETE_CONFIRM, uncorroborated.kind)
        assertFalse(uncorroborated.corroborated)

        val differentAuthority = LocusSpecMath.matchRePick(
            candidateHash = null,
            candidate = row.copy(authority = "other.provider"),
            rowHash = null,
            row = row,
        )
        assertEquals(LocusSpecMath.MatchKind.NONE, differentAuthority.kind)
    }

    @Test
    fun twoSameNameIncompleteRowsAreAmbiguousAndNeedConfirmation() {
        // D83/D90: firstOrNull is not a confident match; both candidates require user confirmation.
        val candidate = LocusSpecMath.ProviderIdentity(
            authority = "com.android.externalstorage.documents",
            displayName = "comic.cbz",
            size = 4096L,
        )
        val older = LocusSpecMath.ProviderIdentity(
            authority = candidate.authority,
            displayName = candidate.displayName,
            size = 4096L,
            mtime = 1L,
        )
        val newer = LocusSpecMath.ProviderIdentity(
            authority = candidate.authority,
            displayName = candidate.displayName,
            size = 4096L,
            mtime = 2L,
        )
        val matches = listOf(older, newer).map { row ->
            LocusSpecMath.matchRePick(candidateHash = null, candidate = candidate, rowHash = null, row = row)
        }
        assertEquals(listOf(LocusSpecMath.MatchKind.INCOMPLETE_CONFIRM, LocusSpecMath.MatchKind.INCOMPLETE_CONFIRM), matches.map { it.kind })
        assertTrue(matches.all { it.corroborated })
    }

    @Test
    fun rePickCandidateCorroborationRequiresAtLeastOneMatch() {
        val book = BookRow(
            sessionUuid = "uuid-1",
            id = null,
            lastUri = "content://provider/document/1",
            folderGrant = null,
            authority = "com.android.externalstorage.documents",
            displayName = "comic.cbz",
            providerRoot = null,
            format = "cbz",
            title = "Comic",
            size = 4096L,
            mtime = 100L,
            progress = 0.25,
            locator = "1",
            lastOpened = 10L,
        )
        assertTrue(RePickCandidate(book, sizeMatches = true, mtimeMatches = null).corroborated)
        assertTrue(RePickCandidate(book, sizeMatches = false, mtimeMatches = true).corroborated)
        assertFalse(RePickCandidate(book, sizeMatches = false, mtimeMatches = false).corroborated)
        assertFalse(RePickCandidate(book, sizeMatches = null, mtimeMatches = null).corroborated)
    }

    @Test
    fun metadataModelsCarryProviderIdentityAndNeverBookBytes() {
        // D3/D90/AC-119: authority and display_name are recorded in books metadata.
        val meta = OpenMeta(
            sessionUuid = "uuid-meta",
            lastUri = "content://com.android.providers.downloads.documents/document/7",
            authority = "com.android.providers.downloads.documents",
            displayName = "sample.epub",
            providerRoot = "primary:Books",
            size = 2048L,
            mtime = 123L,
        )
        assertEquals("com.android.providers.downloads.documents", meta.authority)
        assertEquals("sample.epub", meta.displayName)
        assertEquals("primary:Books", meta.providerRoot)

        val row = BookRow(
            sessionUuid = "uuid-2",
            id = "c".repeat(64),
            lastUri = "content://provider/document/2",
            folderGrant = null,
            authority = meta.authority,
            displayName = meta.displayName,
            providerRoot = meta.providerRoot,
            format = "epub",
            title = "Sample",
            size = meta.size,
            mtime = meta.mtime,
            progress = 0.5,
            locator = "cfi:/6/2",
            lastOpened = 99L,
        )
        val map = row.toMap()
        assertEquals(meta.authority, map["authority"])
        assertEquals(meta.displayName, map["displayName"])
        assertEquals("c".repeat(64), map[LocusChannel.Result.HASH])
        assertFalse(map.containsKey("data"))
        assertFalse(map.containsKey("bytes"))
        assertEquals(14, map.size)

        val platformMeta = OpenMeta(
            sessionUuid = "uuid-3",
            lastUri = "content://provider/document/3",
            authority = meta.authority,
            displayName = meta.displayName,
        )
        assertNull(platformMeta.providerRoot)
        assertEquals(meta.displayName, platformMeta.displayName)
    }

    @Test
    fun defaultFormatClaimsCoverAllP0Types() {
        val expected = listOf(
            "application/epub+zip", "application/pdf",
            "application/vnd.comicbook+zip", "application/vnd.comicbook-rar",
            "text/plain", "text/html", "text/markdown",
            ".epub", ".pdf", ".cbz", ".cbr", ".txt", ".html", ".htm", ".md",
        )
        assertEquals(expected, DEFAULT_ENABLED_FORMATS)
    }
}
