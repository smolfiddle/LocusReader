package dev.smolfiddle.locusreader.source

import android.content.ContentResolver
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import dev.smolfiddle.locusreader.session.ChunkResolver
import dev.smolfiddle.locusreader.session.ChunkWriter
import dev.smolfiddle.locusreader.session.SessionDb
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InputStream
import java.util.UUID

/**
 * D90: provider identity captured at open; size and mtime are null when not exposed.
 * Extra optional fields bridge the platform channel without changing the core signature.
 */
data class OpenMeta(
    val authority: String,
    val displayName: String,
    val providerRoot: String? = null,
    val size: Long? = null,
    val mtime: Long? = null,
    val uri: Uri? = null,
    val treeGrant: String? = null,
    val sessionUuid: String = "",
    val hash: String? = null,
    val notice: String? = null,
)

/** D5/D73: tier chosen once at open; parsers receive only OpenedSource.source. */
data class OpenedSource(
    val source: SeekableSource,
    val tier: SourceTier,
    val pfd: ParcelFileDescriptor?,
    val stream: InputStream?,
    val meta: OpenMeta,
) {
    val uri: Uri get() = meta.uri ?: Uri.EMPTY
    val authority: String get() = meta.authority
    val displayName: String get() = meta.displayName
    val treeGrant: String? get() = meta.treeGrant
    val providerRoot: String? get() = meta.providerRoot
    val sessionUuid: String get() = meta.sessionUuid
    val size: Long
        get() = if (source is ChunkResolver) {
            runCatching { source.size() }.getOrDefault(meta.size ?: 0L)
        } else {
            meta.size ?: 0L
        }
    val mtime: Long get() = meta.mtime ?: 0L
    val hash: String? get() = (source as? ChunkResolver)?.writer?.hashHex?.get() ?: meta.hash

    /** D35/D76: bounded-cache notice once ChunkWriter stops retaining rows at the cap. */
    val notice: String?
        get() = if ((source as? ChunkResolver)?.capReached?.get() == true) {
            "Bounded cache reached; pages past the cache cap are unavailable"
        } else {
            meta.notice
        }
}

/** D4/D61/D73: seekable PFD wins; tree-grant seekable child is Tier 2; stream is Tier 3. */
object TierSelector {
    @Volatile
    private var appContext: Context? = null

    /** Required once before a Tier 3 open, which needs Context.cacheDir for session.db. */
    fun install(context: Context) {
        appContext = context.applicationContext
        PersistentSource.install(context)
    }

    fun select(
        context: Context,
        uri: Uri,
        treeGrant: Uri?,
        resolver: ContentResolver,
        capBytes: Long = ChunkWriter.DEFAULT_CAP_BYTES,
    ): OpenedSource {
        install(context)
        return select(uri, treeGrant, resolver, capBytes)
    }

    /** Bridge overload for callers holding a persisted tree-grant string (D59/D64). */
    fun select(
        uri: Uri,
        treeGrant: String?,
        resolver: ContentResolver,
        capBytes: Long = ChunkWriter.DEFAULT_CAP_BYTES,
    ): OpenedSource = select(uri, treeGrant?.let(Uri::parse), resolver, capBytes)

    fun select(
        uri: Uri,
        treeGrant: Uri?,
        resolver: ContentResolver,
        capBytes: Long = ChunkWriter.DEFAULT_CAP_BYTES,
    ): OpenedSource {
        if (uri.scheme == "file") return selectDirectFile(uri)
        val meta = queryMeta(uri, treeGrant, resolver)
        // D32: mode "r" is the only permitted descriptor open across all three tiers.
        val pfd = try {
            resolver.openFileDescriptor(uri, "r")
        } catch (e: IOException) {
            throw SourceException("cannot open descriptor: ${e.message}", "OPEN_FAILED")
        } catch (e: SecurityException) {
            throw SourceException("descriptor permission denied: ${e.message}", "GRANT_MISSING")
        } ?: throw SourceException("provider returned no descriptor", "OPEN_FAILED")

        try {
            val seekable = try {
                Os.lseek(pfd.fileDescriptor, 0, OsConstants.SEEK_CUR)
                true
            } catch (e: ErrnoException) {
                false
            }
            if (seekable) {
                val stat = runCatching { Os.fstat(pfd.fileDescriptor) }.getOrNull()
                val enriched = meta.copy(
                    size = meta.size ?: stat?.st_size,
                    mtime = meta.mtime ?: stat?.st_mtim?.tv_sec?.times(1000L),
                )
                return if (treeGrant == null) {
                    OpenedSource(
                        DirectSource.wrap(pfd), SourceTier.DIRECT, pfd, null, enriched,
                    )
                } else {
                    OpenedSource(
                        PersistentSource.fromDescriptor(pfd, uri, treeGrant, resolver),
                        SourceTier.PERSISTENT, pfd, null,
                        enriched.copy(treeGrant = treeGrant.toString()),
                    )
                }
            }

            val context = appContext ?: throw SourceException(
                "session context not initialized", "NO_CONTEXT",
            )
            val sessionId = UUID.randomUUID().toString()
            val db = SessionDb(context, sessionId)
            val stream = ParcelFileDescriptor.AutoCloseInputStream(pfd)
            // D9/D35: capBytes comes from the configured Settings value, clamped positive.
            val writer = ChunkWriter(db, stream, capBytes = capBytes.coerceAtLeast(1L))
            val chunkResolver = ChunkResolver(db, writer) {
                runCatching { stream.close() }
                runCatching { pfd.close() }
            }
            val chunkedMeta = meta.copy(
                uri = uri,
                treeGrant = treeGrant?.toString(),
                sessionUuid = sessionId,
            )
            return OpenedSource(chunkResolver, SourceTier.CHUNKED, pfd, stream, chunkedMeta)
        } catch (t: Throwable) {
            runCatching { pfd.close() }
            throw t
        }
    }

    /** D316: direct local-storage file opens use a read-only descriptor through Tier 1. */
    private fun selectDirectFile(uri: Uri): OpenedSource {
        val file = File(uri.path.orEmpty())
        if (!file.isFile) throw SourceException("local file unavailable", "SOURCE_UNAVAILABLE")
        val pfd = try {
            ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        } catch (e: FileNotFoundException) {
            throw SourceException("local file unavailable", "SOURCE_UNAVAILABLE")
        } catch (e: SecurityException) {
            throw SourceException("local file permission denied", "GRANT_MISSING")
        }
        try {
            val meta = OpenMeta(
                authority = "local",
                displayName = file.name.ifBlank { "Untitled" },
                providerRoot = null,
                size = file.length(),
                mtime = file.lastModified(),
                uri = uri,
            )
            return OpenedSource(DirectSource.wrap(pfd), SourceTier.DIRECT, pfd, null, meta)
        } catch (t: Throwable) {
            runCatching { pfd.close() }
            throw t
        }
    }

    private fun queryMeta(uri: Uri, treeGrant: Uri?, resolver: ContentResolver): OpenMeta {
        var displayName: String? = null
        var size: Long? = null
        var mtime: Long? = null
        try {
            resolver.query(
                uri,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_SIZE,
                    DocumentsContract.Document.COLUMN_LAST_MODIFIED,
                ),
                null, null, null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    displayName = cursor.string(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                    size = cursor.long(DocumentsContract.Document.COLUMN_SIZE)
                    mtime = cursor.long(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
                }
            }
        } catch (e: Exception) {
            // Providers outside DocumentsContract may not recognize these projection columns.
        }
        if (displayName == null || size == null) {
            try {
                resolver.query(
                    uri,
                    arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                    null, null, null,
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        if (displayName == null) displayName = cursor.string(OpenableColumns.DISPLAY_NAME)
                        if (size == null) size = cursor.long(OpenableColumns.SIZE)
                    }
                }
            } catch (e: Exception) {
                // Metadata is best-effort; opening succeeds without it (D90).
            }
        }
        val root = treeGrant?.let { runCatching { DocumentsContract.getTreeDocumentId(it) }.getOrNull() }
            ?: if (DocumentsContract.isTreeUri(uri)) {
                runCatching { DocumentsContract.getTreeDocumentId(uri) }.getOrNull()
            } else {
                null
            }
        return OpenMeta(
            authority = uri.authority.orEmpty(),
            displayName = displayName ?: uri.lastPathSegment ?: "Untitled",
            providerRoot = root,
            size = size,
            mtime = mtime,
            uri = uri,
            treeGrant = treeGrant?.toString(),
        )
    }

    private fun Cursor.string(column: String): String? {
        val i = getColumnIndex(column)
        return if (i >= 0 && !isNull(i)) getString(i) else null
    }

    private fun Cursor.long(column: String): Long? {
        val i = getColumnIndex(column)
        return if (i >= 0 && !isNull(i)) getLong(i) else null
    }
}
