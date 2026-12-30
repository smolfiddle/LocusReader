package dev.smolfiddle.locusreader.meta

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import dev.smolfiddle.locusreader.LocusChannel
import dev.smolfiddle.locusreader.diagnostics.LogBuffer

/**
 * D3/D7/D67/D90: permanent metadata store; no table holds book bytes (D51).
 * D22: schema evolves through additive versioned migrations, never drop-and-recreate.
 */
class LibraryDb(context: Context) :
    SQLiteOpenHelper(context, DATABASE_NAME, null, DATABASE_VERSION) {

    override fun onCreate(db: SQLiteDatabase) {
        migrateToV1(db)
        migrateToV2(db)
        migrateToV3(db)
        migrateToV4(db)
        migrateToV5(db)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        // D22: each step is additive so existing rows and attached notes survive upgrades.
        if (oldVersion < 1) migrateToV1(db)
        if (oldVersion < 2 && newVersion >= 2) migrateToV2(db)
        if (oldVersion < 3 && newVersion >= 3) migrateToV3(db)
        if (oldVersion < 4 && newVersion >= 4) migrateToV4(db)
        if (oldVersion < 5 && newVersion >= 5) migrateToV5(db)
    }

    /**
     * D65: caller validates the source before invoking this; rejected archives never reach here.
     * D85/D65: [migrateFromHash] re-keys notes and clamps locators inside the same transaction
     * as the new-hash upsert, so a failed migration never leaves a committed new-hash row.
     */
    fun recordOpen(
        meta: OpenMeta,
        format: String,
        title: String,
        hashOrNull: String?,
        migrateFromHash: String? = null,
        clampBound: Int? = null,
        recordRecent: Boolean = true,
    ): BookRow = inTransaction { db ->
        val incoming = getBookLocked(db, meta.sessionUuid)
        val migration = migrateFromHash != null && hashOrNull != null && migrateFromHash != hashOrNull
        val complete = if (hashOrNull != null) {
            queryBooksLocked(db, "id = ?", arrayOf(hashOrNull))
        } else {
            emptyList()
        }
        when {
            migration -> {
                // D85: migrate old identity, notes and locators before refreshing the open row.
                val rows = queryBooksLocked(db, "id = ?", arrayOf(migrateFromHash!!)) +
                    complete + listOfNotNull(incoming)
                val survivorUuid = mergeRowsLocked(
                    db = db,
                    rows = rows.distinctBy { it.sessionUuid },
                    canonicalHash = hashOrNull,
                    overrideLocator = null,
                    clampBound = clampBound,
                )
                upsertOpenLocked(
                    db, meta.copy(sessionUuid = survivorUuid), format, title, hashOrNull, recordRecent,
                )
                getBookLocked(db, survivorUuid)
                    ?: error("D85: migrated open row vanished during recordOpen")
            }
            complete.isEmpty() -> {
                upsertOpenLocked(db, meta, format, title, hashOrNull, recordRecent)
                getBookLocked(db, meta.sessionUuid)
                    ?: error("D67: open row vanished during recordOpen")
            }
            else -> {
                // D34/D36/D75: re-opening known content keeps its row and progress; absorb
                // any re-picked incomplete row's notes into that survivor.
                val rows = complete + listOfNotNull(incoming)
                val survivorUuid = mergeRowsLocked(
                    db = db,
                    rows = rows,
                    canonicalHash = hashOrNull,
                    overrideLocator = null,
                    clampBound = null,
                )
                val refreshed = meta.copy(sessionUuid = survivorUuid)
                upsertOpenLocked(db, refreshed, format, title, hashOrNull, recordRecent)
                getBookLocked(db, survivorUuid)
                    ?: error("D67: merged open row vanished during recordOpen")
            }
        }
    }

    private fun upsertOpenLocked(
        db: SQLiteDatabase,
        meta: OpenMeta,
        format: String,
        title: String,
        hashOrNull: String?,
        recordRecent: Boolean,
    ) {
        val lastOpened = if (recordRecent) System.currentTimeMillis() else 0L
        db.execSQL(
            """
            INSERT INTO books (
                session_uuid, id, last_uri, folder_grant, authority, display_name,
                provider_root, format, title, size, mtime, progress, locator, last_opened
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0.0, '', ?)
            ON CONFLICT(session_uuid) DO UPDATE SET
                id = COALESCE(excluded.id, books.id),
                last_uri = excluded.last_uri,
                folder_grant = COALESCE(excluded.folder_grant, books.folder_grant),
                authority = excluded.authority,
                display_name = excluded.display_name,
                provider_root = CASE WHEN excluded.authority = 'local' THEN NULL ELSE COALESCE(excluded.provider_root, books.provider_root) END,
                format = excluded.format,
                title = excluded.title,
                size = COALESCE(excluded.size, books.size),
                mtime = COALESCE(excluded.mtime, books.mtime),
                last_opened = CASE WHEN excluded.last_opened > 0 THEN excluded.last_opened ELSE books.last_opened END
            """.trimIndent(),
            arrayOf<Any?>(
                meta.sessionUuid, hashOrNull, meta.lastUri, meta.folderGrant,
                meta.authority, meta.displayName, meta.providerRoot, format, title,
                meta.size, meta.mtime, lastOpened,
            ),
        )
    }

    fun getBook(sessionUuid: String): BookRow? = read { db ->
        getBookLocked(db, sessionUuid)
    }

    /** D13/D75/D88/AC-118: hash backfill and duplicate-hash absorption in one transaction. */
    fun backfillHash(sessionUuid: String, hash: String): BookRow? = inTransaction { db ->
        val survivor = backfillHashLocked(db, sessionUuid, hash)
        survivor?.let { getBookLocked(db, it) }
    }

    /** D7/D22/D92/AC-120/D190: progress, locator, and recency move together or not at all.
     * On a Tier 3 reopen before hash resolution (id IS NULL), the pair is buffered in memory
     * and applied atomically inside backfillHash so saved progress is never zeroed. */
    fun updateProgress(
        sessionUuid: String,
        progress: Double,
        locator: String,
        recordRecent: Boolean = true,
    ): Int {
        val value = progress.coerceIn(0.0, 1.0)
        return inTransaction { db ->
            val row = getBookLocked(db, sessionUuid)
            // D392: folder rows have no content hash by design, so buffer only
            // for hash-backed formats whose id awaits a full-content SHA-256.
            if (row != null && row.id == null && row.format != "image_folder") {
                synchronized(pendingProgress) {
                    pendingProgress[sessionUuid] = PendingProgress(value, locator, System.currentTimeMillis())
                }
                1
            } else {
                db.execSQL(
                    "UPDATE books SET progress = ?, locator = ?, " +
                        "last_opened = CASE WHEN ? = 1 THEN ? ELSE last_opened END WHERE session_uuid = ?",
                    arrayOf<Any?>(value, locator, if (recordRecent) 1 else 0, System.currentTimeMillis(), sessionUuid),
                )
                changedRows(db)
            }
        }
    }

    /** D190/§3.14.10: apply buffered Tier 3 progress inside backfillHash's transaction.
     * Conflict rule: the buffered pair wins only when its monotonic event timestamp is
     * >= the survivor's last_opened; otherwise the survivor's committed progress stands. */
    internal fun flushPendingProgressLocked(db: SQLiteDatabase, sessionUuid: String, survivorUuid: String): String {
        val pending = synchronized(pendingProgress) { pendingProgress.remove(sessionUuid) }
            ?: return "NONE"
        val existing = getBookLocked(db, survivorUuid) ?: return "NO_SURVIVOR"
        if (pending.timestamp < existing.lastOpened) return "STALE_DISCARDED"
        db.execSQL(
            "UPDATE books SET progress = ?, locator = ?, " +
                "last_opened = CASE WHEN last_opened = 0 THEN 0 ELSE ? END WHERE session_uuid = ?",
            arrayOf<Any?>(
                pending.progress,
                pending.locator,
                pending.timestamp,
                survivorUuid,
            ),
        )
        return "APPLIED"
    }

    /** D191/D222: stored format fallback for a reopen with generic MIME or blank name. */
    fun formatForUri(uri: String): String? = read { db ->
        db.rawQuery(
            "SELECT format FROM books WHERE last_uri = ? AND format IS NOT NULL LIMIT 1",
            arrayOf(uri),
        ).use { c ->
            if (c.moveToNext()) c.getString(0) else null
        }
    }

    /** D178/D222: metadata-only pinned SAF tree grants inside library.db. */
    fun listPins(): List<Pair<String, String>> = read { db ->
        val out = ArrayList<Pair<String, String>>()
        db.rawQuery("SELECT uri, label FROM pinned_grants ORDER BY created_at", null).use { c ->
            while (c.moveToNext()) out.add(c.getString(0) to c.getString(1))
        }
        out
    }

    fun pinGrant(uri: String, label: String): Boolean = inTransaction { db ->
        db.execSQL(
            "INSERT OR REPLACE INTO pinned_grants(uri, label, created_at) VALUES(?, ?, ?)",
            arrayOf<Any?>(uri, label, System.currentTimeMillis()),
        )
        changedRows(db) > 0
    }

    fun unpinGrant(uri: String): Boolean = inTransaction { db ->
        db.execSQL("DELETE FROM pinned_grants WHERE uri = ?", arrayOf<Any?>(uri))
        changedRows(db) > 0
    }

    /** D334/D344/D346: authoritative pinned folder list; metadata only. */
    fun listPinnedFolders(): List<PinnedFolderRow> = read { db ->
        val out = ArrayList<PinnedFolderRow>()
        db.rawQuery(
            "SELECT uri, label, kind, tree_grant, created_at FROM pinned_folders ORDER BY created_at",
            null,
        ).use { c ->
            while (c.moveToNext()) {
                out.add(
                    PinnedFolderRow(
                        uri = c.getString(0),
                        label = c.getString(1) ?: "Folder",
                        kind = c.getString(2) ?: "direct",
                        treeGrant = if (c.isNull(3)) null else c.getString(3),
                        createdAt = c.getLong(4),
                    ),
                )
            }
        }
        out
    }

    fun getPinnedFolder(uri: String): PinnedFolderRow? = read { db ->
        db.rawQuery(
            "SELECT uri, label, kind, tree_grant, created_at FROM pinned_folders WHERE uri = ? LIMIT 1",
            arrayOf(uri),
        ).use { c ->
            if (c.moveToFirst()) {
                PinnedFolderRow(
                    uri = c.getString(0),
                    label = c.getString(1) ?: "Folder",
                    kind = c.getString(2) ?: "direct",
                    treeGrant = if (c.isNull(3)) null else c.getString(3),
                    createdAt = c.getLong(4),
                )
            } else {
                null
            }
        }
    }

    fun upsertPinnedFolder(uri: String, label: String, kind: String, treeGrant: String?): Boolean =
        inTransaction { db ->
            db.execSQL(
                "INSERT INTO pinned_folders(uri, label, kind, tree_grant, created_at) VALUES(?, ?, ?, ?, ?) " +
                    "ON CONFLICT(uri) DO UPDATE SET label = excluded.label, kind = excluded.kind, tree_grant = excluded.tree_grant",
                arrayOf<Any?>(uri, label.ifBlank { "Folder" }, kind, treeGrant, System.currentTimeMillis()),
            )
            true
        }

    fun updatePinnedFolderLabel(uri: String, label: String): Boolean = inTransaction { db ->
        db.execSQL(
            "UPDATE pinned_folders SET label = ? WHERE uri = ?",
            arrayOf<Any?>(label.ifBlank { "Folder" }, uri),
        )
        changedRows(db) > 0
    }

    fun deletePinnedFolder(uri: String): Boolean = inTransaction { db ->
        db.execSQL("DELETE FROM pinned_folders WHERE uri = ?", arrayOf<Any?>(uri))
        changedRows(db) > 0
    }

    fun deletePinnedChildren(treeGrant: String): Int = inTransaction { db ->
        db.execSQL(
            "DELETE FROM pinned_folders WHERE kind = 'saf_child' AND tree_grant = ?",
            arrayOf<Any?>(treeGrant),
        )
        changedRows(db)
    }

    fun deletePinnedFolderCascade(uri: String): Int = inTransaction { db ->
        db.execSQL(
            "DELETE FROM pinned_folders WHERE uri = ? OR (kind = 'saf_child' AND tree_grant = ?)",
            arrayOf<Any?>(uri, uri),
        )
        changedRows(db)
    }

    fun prunePins(validUris: Set<String>): Int = inTransaction { db ->
        var removed = 0
        db.rawQuery("SELECT uri FROM pinned_grants", null).use { c ->
            while (c.moveToNext()) {
                val uri = c.getString(0)
                if (uri !in validUris) {
                    db.execSQL("DELETE FROM pinned_grants WHERE uri = ?", arrayOf<Any?>(uri))
                    removed++
                }
            }
        }
        removed
    }

    /** D26/AC-105: read-only bookmark state for the active reader session. */
    fun isBookmarked(sessionUuid: String, locator: String): Boolean {
        val db = readableDatabase
        val key = canonicalKeyFor(db, sessionUuid) ?: return false
        return db.rawQuery(
            "SELECT 1 FROM bookmarks WHERE book_id = ? AND locator = ? LIMIT 1",
            arrayOf(key, locator),
        ).use { it.moveToFirst() }
    }

    /** D26/D38: bookmarks are keyed by content hash once backfilled, else by session UUID. */
    fun toggleBookmark(sessionUuid: String, locator: String, note: String? = null): Boolean =
        inTransaction { db ->
            val key = canonicalKeyFor(db, sessionUuid)
            if (key == null) {
                false
            } else {
                val exists = db.rawQuery(
                    "SELECT 1 FROM bookmarks WHERE book_id = ? AND locator = ? LIMIT 1",
                    arrayOf(key, locator),
                ).use { it.moveToFirst() }
                if (exists) {
                    db.execSQL(
                        "DELETE FROM bookmarks WHERE book_id = ? AND locator = ?",
                        arrayOf<Any?>(key, locator),
                    )
                    false
                } else {
                    db.execSQL(
                        "INSERT INTO bookmarks(book_id, locator, note, created_at) VALUES (?, ?, ?, ?)",
                        arrayOf<Any?>(key, locator, note ?: "", System.currentTimeMillis()),
                    )
                    true
                }
            }
        }

    /** D252/§3.15.26: metadata-only per-chapter bookmark list for the TOC sheet. */
    fun listBookmarks(sessionUuid: String): List<Triple<String, String?, String>> {
        val db = readableDatabase
        val key = canonicalKeyFor(db, sessionUuid) ?: return emptyList()
        return db.rawQuery(
            "SELECT locator, note, created_at FROM bookmarks WHERE book_id = ? ORDER BY created_at ASC",
            arrayOf(key),
        ).use { cursor ->
            val out = mutableListOf<Triple<String, String?, String>>()
            while (cursor.moveToNext()) {
                out.add(Triple(cursor.getString(0), cursor.getString(1), cursor.getString(2)))
            }
            out
        }
    }

    /** D7/D26/D75: annotations are keyed by the same identity as bookmarks. */
    fun addAnnotation(
        sessionUuid: String,
        locator: String,
        highlight: String?,
        note: String? = null,
    ) = inTransaction { db ->
        val key = canonicalKeyFor(db, sessionUuid)
        if (key != null) {
            db.execSQL(
                "INSERT INTO annotations(book_id, locator, highlight, note, created_at) VALUES (?, ?, ?, ?, ?)",
                arrayOf<Any?>(
                    key,
                    locator,
                    highlight ?: "",
                    note ?: "",
                    System.currentTimeMillis(),
                ),
            )
        }
        Unit
    }

    fun getAnnotations(sessionUuid: String): List<AnnotationRecord> = read { db ->
        val key = canonicalKeyFor(db, sessionUuid) ?: return@read emptyList()
        db.rawQuery(
            "SELECT locator, highlight, note, created_at FROM annotations " +
                "WHERE book_id = ? ORDER BY created_at ASC, locator ASC",
            arrayOf(key),
        ).use { cursor ->
            val result = ArrayList<AnnotationRecord>(cursor.count)
            while (cursor.moveToNext()) {
                result.add(
                    AnnotationRecord(
                        locator = cursor.getString(0),
                        highlight = cursor.getString(1),
                        note = cursor.getString(2),
                        createdAt = cursor.getLong(3),
                    ),
                )
            }
            result
        }
    }

    /** D3/D30: metadata only, ordered by most recent activity; never reads book bytes. */
    fun recents(): List<BookRow> = read { db ->
        queryBooksLocked(db, null, emptyArray())
            .sortedWith(compareByDescending<BookRow> { it.lastOpened }.thenBy { it.sessionUuid })
    }

    /** D386: distinct stored book URIs used to release orphaned persisted read grants. */
    fun bookUris(): List<String> = read { db ->
        val out = ArrayList<String>()
        db.rawQuery(
            "SELECT DISTINCT last_uri FROM books WHERE last_uri IS NOT NULL AND last_uri <> ''",
            null,
        ).use { c -> while (c.moveToNext()) out.add(c.getString(0)) }
        out
    }

    /** D29/D70: JSON snapshot of metadata, bookmarks, annotations, and settings; no bytes. */
    /** D316: direct-storage absolute paths are redacted from exported metadata JSON. */
    private fun exportLastUri(uri: String): String =
        if (uri.startsWith("file:")) "direct" else uri

    fun exportJson(): String = read { db ->
        val books = queryBooksLocked(db, null, emptyArray())
        val bookmarks = readNotesLocked(db, "bookmarks", false)
        val annotations = readNotesLocked(db, "annotations", true)
        val parts = ArrayList<String>(books.size + 1)
        for (book in books) {
            val key = book.id ?: book.sessionUuid
            val bookmarkJson = bookmarks[key].orEmpty().joinToString(",", "[", "]") { note ->
                "{" +
                    "\"locator\":${json(note.locator)}," +
                    "\"note\":${json(note.note)}," +
                    "\"createdAt\":${json(note.createdAt)}" +
                    "}"
            }
            val annotationJson = annotations[key].orEmpty().joinToString(",", "[", "]") { note ->
                "{" +
                    "\"locator\":${json(note.locator)}," +
                    "\"highlight\":${json(note.highlight)}," +
                    "\"note\":${json(note.note)}," +
                    "\"createdAt\":${json(note.createdAt)}" +
                    "}"
            }
            parts.add(
                "{" +
                    "\"sessionUuid\":${json(book.sessionUuid)}," +
                    "\"id\":${json(book.id)}," +
                    "\"lastUri\":${json(exportLastUri(book.lastUri))}," +
                    "\"authority\":${json(book.authority)}," +
                    "\"displayName\":${json(book.displayName)}," +
                    "\"providerRoot\":${json(book.providerRoot)}," +
                    "\"format\":${json(book.format)}," +
                    "\"title\":${json(book.title)}," +
                    "\"size\":${json(book.size)}," +
                    "\"mtime\":${json(book.mtime)}," +
                    "\"progress\":${json(book.progress)}," +
                    "\"locator\":${json(book.locator)}," +
                    "\"lastOpened\":${json(book.lastOpened)}," +
                    "\"bookmarks\":$bookmarkJson," +
                    "\"annotations\":$annotationJson" +
                    "}",
            )
        }
        val settings = "{" +
            "\"bannerDismissed\":${json(isBannerDismissedLocked(db))}," +
            "\"enabledFormats\":${json(enabledFormatsLocked(db).joinToString(",", "[", "]") { json(it) })}," +
            "\"cacheCapMb\":${json(cacheCapMbLocked(db))}" +
            "}"
        "{\"books\":[${parts.joinToString(",")}],\"settings\":$settings}"
    }

    /** D22/D29: clear recent books and their notes only; user settings survive. */
    fun clearRecents() = inTransaction { db ->
        db.execSQL("DELETE FROM bookmarks")
        db.execSQL("DELETE FROM annotations")
        db.execSQL("DELETE FROM books")
        Unit
    }

    /** D64: persist a persistable tree URI permission. */
    fun setFolderGrant(grant: String?) = inTransaction { db ->
        putSettingLocked(db, KEY_FOLDER_GRANT, grant)
        Unit
    }

    fun getFolderGrant(): String? = read { db ->
        getSettingLocked(db, KEY_FOLDER_GRANT)
    }

    /** D8: one-time banner dismissal is permanent (AC-64). */
    fun isBannerDismissed(): Boolean = read { db ->
        isBannerDismissedLocked(db)
    }

    fun setBannerDismissed() = inTransaction { db ->
        putSettingLocked(db, KEY_BANNER_DISMISSED, "1")
        Unit
    }

    /** D100/D147/D162: persist UI appearance enums (no book bytes, no secrets). */
    fun stringSetting(key: String): String? = read { db -> getSettingLocked(db, key) }

    fun setStringSetting(key: String, value: String) = inTransaction { db ->
        putSettingLocked(db, key, value)
        Unit
    }

    /** D382: Recently read display/recording preference, enabled by default. */
    fun recentsEnabled(): Boolean = read { db ->
        when (getSettingLocked(db, KEY_RECENTS_ENABLED)?.lowercase()) {
            "false", "0" -> false
            else -> true
        }
    }

    fun setRecentsEnabled(enabled: Boolean) = inTransaction { db ->
        putSettingLocked(db, KEY_RECENTS_ENABLED, if (enabled) "true" else "false")
        Unit
    }

    /** D381: persisted file-picker view and sort preferences with legacy defaults. */
    fun browserPreferences(): Map<String, Any> = read { db ->
        val viewMode = getSettingLocked(db, KEY_BROWSER_VIEW_MODE)
            ?.takeIf { it in BROWSER_VIEW_MODES } ?: "list"
        val sortField = getSettingLocked(db, KEY_BROWSER_SORT_FIELD)
            ?.takeIf { it in BROWSER_SORT_FIELDS } ?: "name"
        val sortAscending = getSettingLocked(db, KEY_BROWSER_SORT_ASCENDING)
            ?.toBooleanStrictOrNull() ?: true
        val folderFirst = getSettingLocked(db, KEY_BROWSER_FOLDERS_FIRST)
            ?.toBooleanStrictOrNull() ?: true
        mapOf(
            "viewMode" to viewMode,
            "sortField" to sortField,
            "sortAscending" to sortAscending,
            "folderFirst" to folderFirst,
        )
    }

    fun setBrowserPreferences(
        viewMode: String,
        sortField: String,
        sortAscending: Boolean,
        folderFirst: Boolean,
    ) = inTransaction { db ->
        putSettingLocked(db, KEY_BROWSER_VIEW_MODE, viewMode)
        putSettingLocked(db, KEY_BROWSER_SORT_FIELD, sortField)
        putSettingLocked(db, KEY_BROWSER_SORT_ASCENDING, sortAscending.toString())
        putSettingLocked(db, KEY_BROWSER_FOLDERS_FIRST, folderFirst.toString())
        Unit
    }

    /** D51/D58: enabled MIME types and extensions; all P0 claims are on by default. */
    fun enabledFormats(): List<String> = read { db ->
        enabledFormatsLocked(db)
    }

    fun setEnabledFormats(formats: List<String>) = inTransaction { db ->
        val sanitized = formats.asSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() && !it.contains(',') }
            .distinct()
            .sorted()
            .joinToString(",")
        putSettingLocked(db, KEY_ENABLED_FORMATS, sanitized)
        Unit
    }

    /** D9/D35: configured session cache cap in MB; persisted so it applies to every new session. */
    fun getCacheCapMb(): Int = read { db -> cacheCapMbLocked(db) }

    fun setCacheCapMb(mb: Int) = inTransaction { db ->
        putSettingLocked(db, KEY_CACHE_CAP_MB, mb.coerceIn(MIN_CACHE_CAP_MB, MAX_CACHE_CAP_MB).toString())
        Unit
    }

    private fun cacheCapMbLocked(db: SQLiteDatabase): Int =
        getSettingLocked(db, KEY_CACHE_CAP_MB)?.toIntOrNull()
            ?.coerceIn(MIN_CACHE_CAP_MB, MAX_CACHE_CAP_MB)
            ?: DEFAULT_CACHE_CAP_MB

    /**
     * D83/D90: incomplete (NULL `id`) rows matching authority + display_name, with opportunistic
     * size/mtime corroboration. Complete-row matching by SHA-256 happens in [recordOpen]/[backfillHash].
     */
    fun findRePickCandidates(
        authority: String,
        displayName: String,
        size: Long?,
        mtime: Long?,
    ): List<RePickCandidate> = read { db ->
        val rows = queryBooksLocked(
            db,
            "id IS NULL AND authority = ? AND display_name = ?",
            arrayOf(authority, displayName),
        )
        rows.map { row ->
            RePickCandidate(
                row = row,
                sizeMatches = if (size != null && row.size != null) size == row.size else null,
                mtimeMatches = if (mtime != null && row.mtime != null) mtime == row.mtime else null,
            )
        }.sortedWith(
            compareByDescending<RePickCandidate> { it.corroborated }
                .thenByDescending { listOfNotNull(it.sizeMatches, it.mtimeMatches).count { matched -> matched } }
                .thenByDescending { it.row.lastOpened }
                .thenBy { it.row.sessionUuid },
        )
    }

    /** D85/D65: caller validates new bytes first; re-key, union, and clamp locators atomically. */
    fun migrateEditedSource(
        oldHash: String,
        newHash: String,
        locator: String,
        maxPageIndex: Int? = null,
    ): BookRow? = inTransaction { db ->
        val oldRows = queryBooksLocked(db, "id = ?", arrayOf(oldHash))
        val newRows = queryBooksLocked(db, "id = ?", arrayOf(newHash))
        val bound = maxPageIndex ?: locator.toIntOrNull()
        when {
            oldRows.isEmpty() && newRows.isEmpty() -> null
            oldHash == newHash -> {
                db.execSQL(
                    "UPDATE books SET locator = ?, last_opened = ? WHERE id = ?",
                    arrayOf<Any?>(locator, System.currentTimeMillis(), newHash),
                )
                val latest = newRows.maxWith(compareBy<BookRow> { it.lastOpened }.thenBy { it.progress })
                getBookLocked(db, latest.sessionUuid)
            }
            oldRows.isEmpty() -> {
                // D85: a reload may already have upserted newHash; migrate the orphaned notes.
                db.execSQL(
                    "INSERT OR IGNORE INTO bookmarks(book_id, locator, note, created_at) " +
                        "SELECT ?, locator, note, created_at FROM bookmarks WHERE book_id = ?",
                    arrayOf<Any?>(newHash, oldHash),
                )
                db.execSQL(
                    "INSERT OR IGNORE INTO annotations(book_id, locator, highlight, note, created_at) " +
                        "SELECT ?, locator, highlight, note, created_at FROM annotations WHERE book_id = ?",
                    arrayOf<Any?>(newHash, oldHash),
                )
                db.execSQL("DELETE FROM bookmarks WHERE book_id = ?", arrayOf<Any?>(oldHash))
                db.execSQL("DELETE FROM annotations WHERE book_id = ?", arrayOf<Any?>(oldHash))
                val clamped = if (bound != null && bound >= 0) {
                    clampNumericLocatorsLocked(db, newHash, bound)
                    clampLocator(locator, bound)
                } else {
                    locator
                }
                for (row in newRows) {
                    db.execSQL(
                        "UPDATE books SET locator = ? WHERE session_uuid = ?",
                        arrayOf<Any?>(clamped, row.sessionUuid),
                    )
                }
                val latest = newRows.maxWith(compareBy<BookRow> { it.lastOpened }.thenBy { it.progress })
                getBookLocked(db, latest.sessionUuid)
            }
            else -> {
                val survivor = mergeRowsLocked(
                    db = db,
                    rows = oldRows + newRows,
                    canonicalHash = newHash,
                    overrideLocator = locator,
                    clampBound = bound,
                )
                getBookLocked(db, survivor)
            }
        }
    }

    private inline fun <T> read(block: (SQLiteDatabase) -> T): T = block(readableDatabase)

    private inline fun <T> inTransaction(block: (SQLiteDatabase) -> T): T {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val result = block(db)
            db.setTransactionSuccessful()
            return result
        } finally {
            // D22/D44/D92: uncommitted work rolls back on any exception.
            db.endTransaction()
        }
    }

    private fun backfillHashLocked(db: SQLiteDatabase, sessionUuid: String, hash: String): String? {
        val row = getBookLocked(db, sessionUuid) ?: return null
        val duplicates = queryBooksLocked(
            db,
            "id = ? AND session_uuid != ?",
            arrayOf(hash, sessionUuid),
        )
        // D75/D88/AC-118: absorb the backfilled row and any same-hash rows into one survivor.
        val survivor = mergeRowsLocked(
            db = db,
            rows = listOf(row) + duplicates,
            canonicalHash = hash,
            overrideLocator = null,
            clampBound = null,
        )
        // D190: apply buffered Tier 3 progress inside this same backfill transaction.
        if (survivor != null) {
            val outcome = flushPendingProgressLocked(db, sessionUuid, survivor)
            if (outcome != "NONE") LogBuffer.record("PROGRESS_MERGE", outcome)
        }
        return survivor
    }

    /** D75/D85: union notes without loss (exact duplicates ignored), latest progress wins. */
    private fun mergeRowsLocked(
        db: SQLiteDatabase,
        rows: List<BookRow>,
        canonicalHash: String?,
        overrideLocator: String?,
        clampBound: Int?,
    ): String {
        val ordered = rows.sortedWith(
            compareBy<BookRow> { it.lastOpened }
                .thenBy { it.progress }
                .thenByDescending { it.sessionUuid },
        )
        val freshest = ordered.last()
        val merged = ordered.fold(ordered.first()) { acc, next ->
            acc.copy(
                lastUri = next.lastUri.ifBlank { acc.lastUri },
                folderGrant = next.folderGrant ?: acc.folderGrant,
                authority = next.authority.ifBlank { acc.authority },
                displayName = next.displayName.ifBlank { acc.displayName },
                providerRoot = next.providerRoot ?: acc.providerRoot,
                format = next.format.ifBlank { acc.format },
                title = next.title.ifBlank { acc.title },
                size = next.size ?: acc.size,
                mtime = next.mtime ?: acc.mtime,
                lastOpened = maxOf(acc.lastOpened, next.lastOpened),
            )
        }
        val canonicalKey = canonicalHash ?: freshest.id ?: freshest.sessionUuid
        // D34/D36/D75/D248: a fresh open creates an empty row before the async
        // content hash resolves. Preserve the saved position from the older
        // identified row when merging identities instead of clobbering it.
        val positionSource = ordered
            .filter { it.locator.isNotEmpty() || it.progress > 0.0 }
            .maxByOrNull { it.progress } ?: freshest
        val locator = (overrideLocator ?: positionSource.locator).let {
            if (clampBound != null && clampBound >= 0) clampLocator(it, clampBound) else it
        }
        db.execSQL(
            """
            UPDATE books SET
                id = ?, last_uri = ?, authority = ?, display_name = ?,
                provider_root = ?, format = ?, title = ?, size = ?, mtime = ?,
                progress = ?, locator = ?, last_opened = ?
            WHERE session_uuid = ?
            """.trimIndent(),
            arrayOf<Any?>(
                canonicalHash ?: merged.id,
                merged.lastUri,
                merged.authority,
                merged.displayName,
                merged.providerRoot,
                merged.format,
                merged.title,
                merged.size,
                merged.mtime,
                positionSource.progress,
                locator,
                merged.lastOpened,
                freshest.sessionUuid,
            ),
        )

        val sourceKeys = ordered.flatMap { listOf(it.sessionUuid, it.id ?: it.sessionUuid) }.distinct()
        // All inserts precede deletes so canonicalKey matching a source key cannot lose notes.
        for (key in sourceKeys) {
            if (key == canonicalKey) continue
            db.execSQL(
                "INSERT OR IGNORE INTO bookmarks(book_id, locator, note, created_at) " +
                    "SELECT ?, locator, note, created_at FROM bookmarks WHERE book_id = ?",
                arrayOf<Any?>(canonicalKey, key),
            )
            db.execSQL(
                "INSERT OR IGNORE INTO annotations(book_id, locator, highlight, note, created_at) " +
                    "SELECT ?, locator, highlight, note, created_at FROM annotations WHERE book_id = ?",
                arrayOf<Any?>(canonicalKey, key),
            )
        }
        for (key in sourceKeys) {
            if (key == canonicalKey) continue
            db.execSQL("DELETE FROM bookmarks WHERE book_id = ?", arrayOf<Any?>(key))
            db.execSQL("DELETE FROM annotations WHERE book_id = ?", arrayOf<Any?>(key))
        }
        if (clampBound != null && clampBound >= 0) {
            clampNumericLocatorsLocked(db, canonicalKey, clampBound)
        }
        for (row in ordered) {
            if (row.sessionUuid != freshest.sessionUuid) {
                db.execSQL("DELETE FROM books WHERE session_uuid = ?", arrayOf<Any?>(row.sessionUuid))
            }
        }
        return freshest.sessionUuid
    }

    /** D85/AC-90: clamp numeric page-index locators; CFIs and other text locators are untouched. */
    private fun clampLocator(locator: String, maxIndex: Int): String =
        if (locator.isNotEmpty() && locator.all { it in '0'..'9' } &&
            (locator.toIntOrNull() ?: Int.MAX_VALUE) > maxIndex
        ) {
            maxIndex.toString()
        } else {
            locator
        }

    private fun clampNumericLocatorsLocked(db: SQLiteDatabase, bookKey: String, maxIndex: Int) {
        val numericOverflow = "book_id = ? AND locator <> '' AND locator NOT GLOB '*[^0-9]*' " +
            "AND CAST(locator AS INTEGER) > ?"
        db.execSQL(
            "UPDATE OR IGNORE bookmarks SET locator = ? WHERE $numericOverflow",
            arrayOf<Any?>(maxIndex.toString(), bookKey, maxIndex),
        )
        db.execSQL(
            "UPDATE OR IGNORE annotations SET locator = ? WHERE $numericOverflow",
            arrayOf<Any?>(maxIndex.toString(), bookKey, maxIndex),
        )
    }

    private fun canonicalKeyFor(db: SQLiteDatabase, sessionUuid: String): String? {
        val row = getBookLocked(db, sessionUuid) ?: return null
        return row.id ?: row.sessionUuid
    }

    private fun getBookLocked(db: SQLiteDatabase, sessionUuid: String): BookRow? =
        db.rawQuery("SELECT $BOOK_COLUMNS FROM books WHERE session_uuid = ?", arrayOf(sessionUuid))
            .use { cursor -> if (cursor.moveToFirst()) readBook(cursor) else null }

    private fun queryBooksLocked(
        db: SQLiteDatabase,
        where: String?,
        args: Array<String>,
    ): List<BookRow> {
        val sql = "SELECT $BOOK_COLUMNS FROM books" + if (where != null) " WHERE $where" else ""
        return db.rawQuery(sql, args).use { cursor ->
            val rows = ArrayList<BookRow>(cursor.count)
            while (cursor.moveToNext()) rows.add(readBook(cursor))
            rows
        }
    }

    private fun readBook(cursor: android.database.Cursor): BookRow = BookRow(
        sessionUuid = cursor.getString(0),
        id = cursor.getString(1),
        lastUri = cursor.getString(2),
        folderGrant = cursor.getString(3),
        authority = cursor.getString(4),
        displayName = cursor.getString(5),
        providerRoot = cursor.getString(6),
        format = cursor.getString(7),
        title = cursor.getString(8),
        size = if (cursor.isNull(9)) null else cursor.getLong(9),
        mtime = if (cursor.isNull(10)) null else cursor.getLong(10),
        progress = cursor.getDouble(11),
        locator = cursor.getString(12),
        lastOpened = cursor.getLong(13),
    )

    private fun readNotesLocked(
        db: SQLiteDatabase,
        table: String,
        withHighlight: Boolean,
    ): Map<String, List<AnnotationRecord>> {
        val columns = if (withHighlight) {
            "book_id, locator, highlight, note, created_at"
        } else {
            "book_id, locator, note, created_at"
        }
        return db.rawQuery("SELECT $columns FROM $table ORDER BY created_at ASC, locator ASC", null)
            .use { cursor ->
                val grouped = HashMap<String, MutableList<AnnotationRecord>>()
                while (cursor.moveToNext()) {
                    val key = cursor.getString(0)
                    val locator = cursor.getString(1)
                    val highlight = if (withHighlight) cursor.getString(2) else ""
                    val note = if (withHighlight) cursor.getString(3) else cursor.getString(2)
                    val createdAt = if (withHighlight) cursor.getLong(4) else cursor.getLong(3)
                    grouped.getOrPut(key) { ArrayList() }
                        .add(AnnotationRecord(locator, highlight, note, createdAt))
                }
                grouped
            }
    }

    private fun getSettingLocked(db: SQLiteDatabase, key: String): String? =
        db.rawQuery("SELECT value FROM settings WHERE key = ?", arrayOf(key)).use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        }

    private fun putSettingLocked(db: SQLiteDatabase, key: String, value: String?) {
        if (value == null) {
            db.execSQL("DELETE FROM settings WHERE key = ?", arrayOf<Any?>(key))
        } else {
            db.execSQL(
                "INSERT INTO settings(key, value) VALUES (?, ?) " +
                    "ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                arrayOf<Any?>(key, value),
            )
        }
    }

    private fun isBannerDismissedLocked(db: SQLiteDatabase): Boolean =
        getSettingLocked(db, KEY_BANNER_DISMISSED) == "1"

    private fun enabledFormatsLocked(db: SQLiteDatabase): List<String> {
        val raw = getSettingLocked(db, KEY_ENABLED_FORMATS) ?: return DEFAULT_ENABLED_FORMATS
        return raw.split(',').filter { it.isNotEmpty() }
    }

    private fun migrateToV1(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS books (
                session_uuid TEXT PRIMARY KEY,
                id TEXT,
                last_uri TEXT,
                folder_grant TEXT,
                authority TEXT,
                display_name TEXT,
                format TEXT,
                title TEXT,
                size INTEGER,
                mtime INTEGER,
                progress REAL,
                locator TEXT,
                last_opened INTEGER
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS bookmarks (
                book_id TEXT,
                locator TEXT,
                note TEXT,
                created_at INTEGER
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS annotations (
                book_id TEXT,
                locator TEXT,
                highlight TEXT,
                note TEXT,
                created_at INTEGER
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS settings (
                key TEXT PRIMARY KEY,
                value TEXT
            )
            """.trimIndent(),
        )
        db.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS idx_bookmarks_identity ON bookmarks(book_id, locator, note, created_at)")
        db.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS idx_annotations_identity ON annotations(book_id, locator, highlight, note, created_at)")
    }

    private fun migrateToV3(db: SQLiteDatabase) {
        // D178/D222: additive v2 -> v3 migration of legacy single folder grant into
        // a metadata-only pinned_grants table inside library.db (Auto Backup excluded).
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS pinned_grants (
                uri TEXT PRIMARY KEY,
                label TEXT NOT NULL,
                created_at INTEGER NOT NULL
            )
            """.trimIndent(),
        )
        val legacy = LinkedHashSet<String>()
        getSettingLocked(db, KEY_FOLDER_GRANT)?.takeIf { it.isNotBlank() }?.let { legacy.add(it) }
        db.rawQuery("SELECT DISTINCT folder_grant FROM books WHERE folder_grant IS NOT NULL", null).use { c ->
            while (c.moveToNext()) c.getString(0)?.takeIf { it.isNotBlank() }?.let { legacy.add(it) }
        }
        val now = System.currentTimeMillis()
        for (uri in legacy) {
            db.execSQL(
                "INSERT OR IGNORE INTO pinned_grants(uri, label, created_at) VALUES(?, ?, ?)",
                arrayOf<Any?>(uri, "Pinned folder", now),
            )
        }
    }

    private fun migrateToV4(db: SQLiteDatabase) {
        // D334/D346: additive v3 -> v4 pinned_folders metadata table.
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS pinned_folders (
                uri TEXT PRIMARY KEY,
                label TEXT NOT NULL,
                kind TEXT NOT NULL,
                tree_grant TEXT,
                created_at INTEGER NOT NULL
            )
            """.trimIndent(),
        )
        val now = System.currentTimeMillis()
        db.rawQuery("SELECT uri, label, created_at FROM pinned_grants", null).use { c ->
            while (c.moveToNext()) {
                val uri = c.getString(0)
                val label = c.getString(1)?.takeIf { it.isNotBlank() } ?: "Folder"
                val created = c.getLong(2)
                db.execSQL(
                    "INSERT OR IGNORE INTO pinned_folders(uri, label, kind, tree_grant, created_at) VALUES(?, ?, 'saf_root', ?, ?)",
                    arrayOf<Any?>(uri, label, uri, created),
                )
            }
        }
    }

    private fun migrateToV5(db: SQLiteDatabase) {
        // D392: collapse duplicate directory rows created before stable folder
        // identity and align the survivor's session_uuid with FolderIdentity.
        data class FolderGroup(val uri: String, val grant: String, val survivor: String, val canonical: String)
        val groups = ArrayList<FolderGroup>()
        val byKey = HashMap<String, FolderGroup>()
        db.rawQuery(
            """
            SELECT last_uri, COALESCE(folder_grant, ''), session_uuid
            FROM books WHERE format = 'image_folder' AND last_uri IS NOT NULL
            ORDER BY progress DESC, last_opened DESC, session_uuid ASC
            """.trimIndent(),
            null,
        ).use { cursor ->
            while (cursor.moveToNext()) {
                val uri = cursor.getString(0)
                val grant = cursor.getString(1)
                val uuid = cursor.getString(2)
                val key = "$uri|$grant"
                val existing = byKey[key]
                if (existing == null) {
                    val group = FolderGroup(uri, grant, uuid, FolderIdentity.sessionKey(uri, grant))
                    byKey[key] = group
                    groups.add(group)
                } else {
                    db.execSQL(
                        "UPDATE OR IGNORE bookmarks SET book_id = ? WHERE book_id = ?",
                        arrayOf<Any?>(existing.survivor, uuid),
                    )
                    db.execSQL(
                        "UPDATE OR IGNORE annotations SET book_id = ? WHERE book_id = ?",
                        arrayOf<Any?>(existing.survivor, uuid),
                    )
                    db.execSQL("DELETE FROM books WHERE session_uuid = ?", arrayOf<Any?>(uuid))
                }
            }
        }
        for (group in groups) {
            if (group.survivor != group.canonical) {
                db.execSQL(
                    "UPDATE OR IGNORE bookmarks SET book_id = ? WHERE book_id = ?",
                    arrayOf<Any?>(group.canonical, group.survivor),
                )
                db.execSQL(
                    "UPDATE OR IGNORE annotations SET book_id = ? WHERE book_id = ?",
                    arrayOf<Any?>(group.canonical, group.survivor),
                )
                db.execSQL(
                    "UPDATE books SET session_uuid = ? WHERE session_uuid = ?",
                    arrayOf<Any?>(group.canonical, group.survivor),
                )
            }
        }
    }

    private fun migrateToV2(db: SQLiteDatabase) {
        // D90: provider_root may be absent on pre-v2 databases; add without recreating books.
        val hasProviderRoot = db.rawQuery("PRAGMA table_info(books)", null).use { cursor ->
            var found = false
            while (cursor.moveToNext()) {
                if (cursor.getString(1) == "provider_root") found = true
            }
            found
        }
        if (!hasProviderRoot) {
            db.execSQL("ALTER TABLE books ADD COLUMN provider_root TEXT")
        }
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_books_id ON books(id)")
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_books_last_opened ON books(last_opened)")
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_bookmarks_book_id ON bookmarks(book_id)")
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_annotations_book_id ON annotations(book_id)")
    }

    private fun changedRows(db: SQLiteDatabase): Int =
        db.rawQuery("SELECT changes()", null).use { if (it.moveToNext()) it.getInt(0) else 0 }

    private fun json(value: Any?): String {
        if (value == null) return "null"
        return when (value) {
            is Boolean, is Int, is Long, is Double, is Float -> value.toString()
            else -> buildString {
                append('"')
                for (ch in value.toString()) {
                    when (ch) {
                        '"' -> append("\\\"")
                        '\\' -> append("\\\\")
                        '\n' -> append("\\n")
                        '\r' -> append("\\r")
                        '\t' -> append("\\t")
                        else -> {
                            if (ch.code < 0x20) {
                                append("\\u")
                                append(ch.code.toString(16).padStart(4, '0'))
                            } else {
                                append(ch)
                            }
                        }
                    }
                }
                append('"')
            }
        }
    }

    private data class PendingProgress(
        val progress: Double,
        val locator: String,
        val timestamp: Long,
    )

    private val pendingProgress = HashMap<String, PendingProgress>()

    companion object {
        const val DATABASE_NAME = "library.db"
        const val DATABASE_VERSION = 5
        const val DEFAULT_CACHE_CAP_MB = 256
        private const val MIN_CACHE_CAP_MB = 1
        private const val MAX_CACHE_CAP_MB = 4096
        private const val KEY_FOLDER_GRANT = "folder_grant"
        private const val KEY_BANNER_DISMISSED = "banner_dismissed"
        private const val KEY_ENABLED_FORMATS = "enabled_formats"
        private const val KEY_CACHE_CAP_MB = "cache_cap_mb"
        private const val KEY_RECENTS_ENABLED = "recents_enabled"
        private const val KEY_BROWSER_VIEW_MODE = "browser_view_mode"
        private const val KEY_BROWSER_SORT_FIELD = "browser_sort_field"
        private const val KEY_BROWSER_SORT_ASCENDING = "browser_sort_ascending"
        private const val KEY_BROWSER_FOLDERS_FIRST = "browser_folders_first"
        private val BROWSER_VIEW_MODES = setOf("list", "grid")
        private val BROWSER_SORT_FIELDS = setOf("name", "type", "size", "lastModified")
        private const val BOOK_COLUMNS =
            "session_uuid, id, last_uri, folder_grant, authority, display_name, provider_root, " +
                "format, title, size, mtime, progress, locator, last_opened"
    }
}
