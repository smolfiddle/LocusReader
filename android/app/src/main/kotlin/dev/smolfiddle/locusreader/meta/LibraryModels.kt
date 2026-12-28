package dev.smolfiddle.locusreader.meta

import dev.smolfiddle.locusreader.LocusChannel

/** D7/D67/D90: metadata only; no column or map entry carries book bytes (D3/D51). */
data class BookRow(
    val sessionUuid: String,
    val id: String?,
    val lastUri: String,
    val folderGrant: String?,
    val authority: String,
    val displayName: String,
    val providerRoot: String?,
    val format: String,
    val title: String,
    val size: Long?,
    val mtime: Long?,
    val progress: Double,
    val locator: String,
    val lastOpened: Long,
) {
    /** Keys match LocusChannel.Result and lib/core/contracts.dart BookRecord. */
    fun toMap(): Map<String, Any?> = mapOf(
        LocusChannel.Result.SESSION_UUID to sessionUuid,
        LocusChannel.Result.HASH to id,
        "lastUri" to lastUri,
        "folderGrant" to folderGrant,
        "authority" to authority,
        "displayName" to displayName,
        "providerRoot" to providerRoot,
        LocusChannel.Result.FORMAT to format,
        LocusChannel.Result.TITLE to title,
        LocusChannel.Result.SIZE to size,
        "mtime" to mtime,
        LocusChannel.Result.PROGRESS to progress,
        LocusChannel.Result.LOCATOR to locator,
        "lastOpened" to lastOpened,
    )
}

/** D21/D90: provider identity captured at open before any metadata write (D65). */
data class OpenMeta(
    val sessionUuid: String,
    val lastUri: String,
    val authority: String,
    val displayName: String,
    val folderGrant: String? = null,
    val providerRoot: String? = null,
    val size: Long? = null,
    val mtime: Long? = null,
)

data class BookmarkRecord(
    val locator: String,
    val note: String,
    val createdAt: Long,
)

data class AnnotationRecord(
    val locator: String,
    val highlight: String,
    val note: String,
    val createdAt: Long,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        LocusChannel.Arg.LOCATOR to locator,
        LocusChannel.Arg.HIGHLIGHT to highlight,
        LocusChannel.Arg.NOTE to note,
        "createdAt" to createdAt,
    )
}

/** D83/D90: incomplete row surfaced for user-confirmed re-pick matching. */
data class RePickCandidate(
    val row: BookRow,
    val sizeMatches: Boolean?,
    val mtimeMatches: Boolean?,
) {
    val corroborated: Boolean
        get() = sizeMatches == true || mtimeMatches == true
}

/** D17/D51/D58: P0 MIME types and extensions claimed by the static manifest. */
val DEFAULT_ENABLED_FORMATS: List<String> = listOf(
    "application/epub+zip",
    "application/pdf",
    "application/vnd.comicbook+zip",
    "application/vnd.comicbook-rar",
    "text/plain",
    "text/html",
    "text/markdown",
    ".epub",
    ".pdf",
    ".cbz",
    ".cbr",
    ".txt",
    ".html",
    ".htm",
    ".md",
)

/** D334/D346: metadata-only pinned folder row; never carries book bytes. */
data class PinnedFolderRow(
    val uri: String,
    val label: String,
    val kind: String,
    val treeGrant: String?,
    val createdAt: Long,
)
