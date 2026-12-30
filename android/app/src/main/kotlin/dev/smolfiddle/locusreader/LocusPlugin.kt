package dev.smolfiddle.locusreader

import android.util.Base64

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.MimeTypeMap
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import dev.smolfiddle.locusreader.diagnostics.LogBuffer
import dev.smolfiddle.locusreader.meta.BookRow
import dev.smolfiddle.locusreader.meta.FolderIdentity
import dev.smolfiddle.locusreader.meta.LibraryDb
import dev.smolfiddle.locusreader.meta.OpenMeta
import dev.smolfiddle.locusreader.render.ArchiveValidator
import dev.smolfiddle.locusreader.render.EpubRenderer
import dev.smolfiddle.locusreader.render.FormatDetector
import dev.smolfiddle.locusreader.render.ImageFolderRenderer
import dev.smolfiddle.locusreader.render.PageRenderer
import dev.smolfiddle.locusreader.render.PdfiumBridge
import dev.smolfiddle.locusreader.render.PdfiumSession
import dev.smolfiddle.locusreader.render.RendererFactory
import dev.smolfiddle.locusreader.render.RenderedPage
import dev.smolfiddle.locusreader.session.ChunkResolver
import dev.smolfiddle.locusreader.session.CleanupSweep
import dev.smolfiddle.locusreader.session.SessionDb
import dev.smolfiddle.locusreader.source.CacheLimitException
import dev.smolfiddle.locusreader.source.OpenedSource
import dev.smolfiddle.locusreader.source.SeekableSource
import dev.smolfiddle.locusreader.source.SourceException
import dev.smolfiddle.locusreader.source.SourceTier
import dev.smolfiddle.locusreader.source.TierSelector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayInputStream
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/**
 * D15/D32/D58/D95: single MethodChannel glue between Flutter UI and the read-only
 * Kotlin source, session, metadata and rendering layers. No book bytes are ever
 * written outside session.db (D2/D55); no source is opened with a write mode (D32).
 */
class LocusPlugin(private val activity: Activity) {
    private val library = LibraryDb(activity)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker: ExecutorService = Executors.newFixedThreadPool(2) { runnable ->
        Thread(runnable, "locus-plugin-worker").apply { isDaemon = true }
    }
    private val hashWatcher: ExecutorService = Executors.newCachedThreadPool { runnable ->
        Thread(runnable, "locus-hash-watcher").apply { isDaemon = true }
    }
    // D13/D57: watcher cancellation is per session so closing A never cancels B's EOF backfill.
    private val watcherGenerations = HashMap<String, AtomicLong>()
    private val lastEditCheckNanos = HashMap<String, Long>()
    private val sessions = HashMap<String, ActiveSession>()
    private val sessionAliases = HashMap<String, String>()
    private var channel: MethodChannel? = null
    private var pendingPicker: MethodChannel.Result? = null
    private var pendingGrant: MethodChannel.Result? = null
    private var pendingIntentOpen: Map<String, Any?>? = null
    private var pendingIntentUri: String? = null
    private var pendingIntentEvent: Pair<String, Map<String, Any?>>? = null
    private val transientGrants = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
    private val epubViews = java.util.concurrent.ConcurrentHashMap<Int, dev.smolfiddle.locusreader.render.EpubPlatformView>()
    private val disposed = AtomicBoolean(false)

    init {
        // D61/D73: supply Context for persistent tree grant checks and Tier 3 session creation.
        TierSelector.install(activity.applicationContext)
        // D11/D66: stale session_*.db files from a crashed process are removed on start.
        runCatching { CleanupSweep.sweep(activity) }
            .onFailure { LogBuffer.record("CLEANUP", "Stale session sweep failed") }
        // D178/D222/S4-03: prune revoked pinned grants at startup.
        pruneRevokedPins()
    }

    /** D178/D222/S4-03: remove any pinned tree URI whose read permission was revoked. */
    private fun pruneRevokedPins() {
        val valid = library.listPins().map { it.first }.filter { uri ->
            runCatching { Uri.parse(uri) }.getOrNull()?.let { hasReadPermission(it) } == true
        }.toSet()
        val removed = runCatching { library.prunePins(valid) }.getOrDefault(0)
        var folderRemoved = 0
        for (row in library.listPinnedFolders()) {
            when (row.kind) {
                "saf_root" -> if (row.uri !in valid) {
                    folderRemoved += library.deletePinnedFolderCascade(row.uri)
                }
                "saf_child" -> {
                    val grant = row.treeGrant
                    if (grant == null || grant !in valid) {
                        if (library.deletePinnedFolder(row.uri)) folderRemoved++
                    }
                }
            }
        }
        if (removed > 0 || folderRemoved > 0) {
            LogBuffer.record("PIN_PRUNE", "count=${removed + folderRemoved}")
        }
    }

    private sealed interface SessionContent {
        data class FileBased(
            val uri: Uri,
            val opened: OpenedSource,
            val renderer: PageRenderer,
            val epub: EpubRenderer?,
        ) : SessionContent

        data class FolderBased(val renderer: ImageFolderRenderer) : SessionContent
    }

    private data class ActiveSession(
        val sessionId: String,
        val content: SessionContent,
        val format: String,
        val cacheSessionId: String?,
        var notice: String?,
        val pdfSession: PdfiumSession? = null,
        val transientGrant: String? = null,
    ) {
        fun pageCount(): Int = when (content) {
            is SessionContent.FileBased ->
                pdfSession?.pageCount(content.opened.source)
                    ?: content.renderer.pageCount(content.opened.source)
            is SessionContent.FolderBased -> content.renderer.pageCount()
        }

        /** D20/D71: stored locators (CFI, page index, char offset) map via the renderer. */
        fun pageForLocator(locator: String?): Int = when (content) {
            is SessionContent.FileBased -> content.renderer.pageForLocator(content.opened.source, locator)
            is SessionContent.FolderBased ->
                locator?.substringBefore('@')?.toIntOrNull()?.coerceIn(0, (content.renderer.pageCount() - 1).coerceAtLeast(0)) ?: 0
        }

        fun render(index: Int): RenderedPage = when (content) {
            is SessionContent.FileBased ->
                pdfSession?.render(content.opened.source, index)
                    ?: content.renderer.render(content.opened.source, index)
            is SessionContent.FolderBased -> content.renderer.render(index)
        }

        fun renderAtScale(index: Int, scale: Float): RenderedPage = when (content) {
            is SessionContent.FileBased ->
                pdfSession?.renderAtScale(content.opened.source, index, scale)
                    ?: content.renderer.renderAtScale(content.opened.source, index, scale)
            is SessionContent.FolderBased -> content.renderer.renderAtScale(index, scale)
        }

        /** D389: default GET_PAGE scale matches render(): 1.5x for PDF, 1x for image/text. */
        fun defaultRenderScale(): Float = pdfSession?.defaultScale() ?: 1f

        fun cover(): RenderedPage? = when (content) {
            is SessionContent.FileBased ->
                pdfSession?.cover(content.opened.source) ?: content.renderer.cover(content.opened.source)
            is SessionContent.FolderBased -> null
        }

        fun toc(): List<Pair<String, String>> = when (content) {
            is SessionContent.FileBased -> content.renderer.toc(content.opened.source)
            is SessionContent.FolderBased -> content.renderer.toc()
        }

        fun close() {
            runCatching<Unit> { pdfSession?.close(); Unit }
                .onFailure { LogBuffer.record("CLOSE", "PDF session close failed") }
            when (content) {
                is SessionContent.FileBased -> {
                    runCatching<Unit> { content.epub?.close(); Unit }
                        .onFailure { LogBuffer.record("CLOSE", "EPUB_DOCUMENT_CLOSE_FAILED") }
                    runCatching<Unit> { ArchiveValidator.close(content.opened.source); Unit }
                        .onFailure { LogBuffer.record("CLOSE", "ARCHIVE_SESSION_CLOSE_FAILED") }
                    runCatching<Unit> { content.opened.source.close(); Unit }
                        .onFailure { LogBuffer.record("CLOSE", "SOURCE_CLOSE_FAILED") }
                }
                is SessionContent.FolderBased -> Unit
            }
        }
    }

    /** D309: W2 top-level EpubPlatformView factory bound to the active session map. */
    private fun epubViewFactory(messenger: BinaryMessenger): PlatformViewFactory =
        dev.smolfiddle.locusreader.render.EpubPlatformView.factory(
            messenger,
            object : dev.smolfiddle.locusreader.render.EpubPlatformView.Host {
                override fun session(
                    sessionId: String?,
                    uri: String?,
                ): dev.smolfiddle.locusreader.render.EpubPlatformView.HostSession? {
                    val key = sessionId?.let { resolveSessionId(it) }
                    val active = synchronized(sessions) {
                        key?.let { sessions[it] }
                            ?: sessions.values.firstOrNull {
                                (it.content as? SessionContent.FileBased)?.uri?.toString() == uri
                            }
                    } ?: return null
                    val file = active.content as? SessionContent.FileBased ?: return null
                    val epub = file.epub ?: return null
                    return dev.smolfiddle.locusreader.render.EpubPlatformView.HostSession(
                        sessionId = active.sessionId,
                        source = file.opened.source,
                        epub = epub,
                    )
                }
            },
            onCreated = { id, view -> epubViews[id] = view },
            onDisposed = { id -> epubViews.remove(id) },
        )

    /** D15/D95: release active sessions and executors when the activity is destroyed. */
    fun dispose() {
        if (!disposed.compareAndSet(false, true)) return
        channel?.setMethodCallHandler(null)
        val activeIds = synchronized(sessions) { sessions.keys.toList() }
        for (id in activeIds) runCatching { closeSession(id) }
        for (view in epubViews.values.toList()) runCatching { view.dispose() }
        epubViews.clear()
        worker.shutdownNow()
        hashWatcher.shutdownNow()
        library.close()
    }

    companion object {
        private const val REQ_PICK_FILE = 4101
        private const val REQ_TREE_GRANT = 4102
        // D36/D64: a user may browse SAF folders for several minutes before picking;
        // a 120 s timeout discards valid onActivityResult deliveries on slow devices.
        private const val ACTIVITY_RESULT_TIMEOUT_MS = 600_000L
        private const val CHUNK_SIZE = 1_048_576
        private const val MAX_CHANNEL_RAW_BYTES = 512 * 1024
        private const val MAX_BOUNDED_RENDER_ATTEMPTS = 8
        private const val VIRTUAL_HOST = "locus.invalid"
        private val IMAGE_EXTENSIONS = setOf("jpg", "jpeg", "png", "webp", "gif", "bmp", "heic", "heif")
        private const val CONTENT_SCHEME = "content"
        private val ARCHIVE_FORMATS = setOf("cbz", "cbr", "epub")
        private const val BOUNDED_CACHE_NOTICE =
            "Bounded cache reached: pages past the cache cap are unavailable. Raise the cache cap in Settings."
        private const val BEYOND_CAP_NOTICE =
            "Page beyond cache cap. Raise the cache cap in Settings, or re-pick a smaller file."
        private const val EXTERNAL_EDIT_NOTICE =
            "This book changed on your device. Reload to update your position."
        private const val EXTERNAL_EDIT_THROTTLE_MS = 5_000L
        private const val ON_EXTERNAL_EDIT = "onExternalEdit"
        private const val REPICK_AMBIGUOUS_NOTICE =
            "Could not confidently match an incomplete book row. Started a fresh row; confirm the re-pick match to restore progress."

        /** D58: canonical format keys to the MIME/extension settings tokens in LibraryDb. */
        private val FORMAT_TOKENS = mapOf(
            "epub" to listOf("application/epub+zip", ".epub"),
            "pdf" to listOf("application/pdf", ".pdf"),
            "cbz" to listOf("application/vnd.comicbook+zip", ".cbz"),
            "cbr" to listOf("application/vnd.comicbook-rar", ".cbr"),
            "txt" to listOf("text/plain", ".txt"),
            "html" to listOf("text/html", ".html", ".htm", ".xhtml"),
            "markdown" to listOf("text/markdown", ".md"),
        )

        /** D15/D95: harness calls this from MainActivity.configureFlutterEngine. */
        fun register(engine: FlutterEngine, activity: FlutterActivity): LocusPlugin {
            val plugin = LocusPlugin(activity)
            plugin.channel = MethodChannel(engine.dartExecutor.binaryMessenger, LocusChannel.NAME)
            plugin.channel?.setMethodCallHandler(plugin::onMethodCall)
            plugin.flushPendingIntentEvent()
            engine.platformViewsController.registry.registerViewFactory(
                LocusChannel.EPUB_VIEW_TYPE,
                plugin.epubViewFactory(engine.dartExecutor.binaryMessenger),
            )
            return plugin
        }

        private fun isCacheCap(error: Throwable): Boolean =
            error is CacheLimitException ||
                (error is SourceException && error.code == "CACHE_CAP") ||
                error.cause?.let { isCacheCap(it) } == true

        private fun mimeForAsset(path: String): String = when (path.substringAfterLast('.').lowercase()) {
            "xhtml", "html", "htm" -> "text/html"
            "css" -> "text/css"
            "js" -> "application/javascript"
            "xml", "opf", "ncx" -> "application/xml"
            "svg" -> "image/svg+xml"
            "png" -> "image/png"
            "jpg", "jpeg" -> "image/jpeg"
            "gif" -> "image/gif"
            "webp" -> "image/webp"
            "woff" -> "font/woff"
            "woff2" -> "font/woff2"
            "ttf" -> "font/ttf"
            else -> "application/octet-stream"
        }
    }

    /** D8/D58/D179/D219/D222: VIEW intent carrying a content:// URI enters the Reader or browser. */
    fun handleIntent(intent: Intent) {
        if (intent.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        if (uri.scheme != CONTENT_SCHEME) return
        // D179/D222: mask write-capable transient grants before any use.
        if (intent.flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION != 0) {
            activity.revokeUriPermission(uri, Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        val mime = intent.type
        val name = displayName(uri)
        val isDirectory = mime == DocumentsContract.Document.MIME_TYPE_DIR ||
            mime == "vnd.android.document/directory" || DocumentsContract.isTreeUri(uri)
        if (!hasReadPermission(uri)) {
            val message = grantMissingMessage()
            LogBuffer.record("INTENT", "GRANT_MISSING")
            notifyIntentEvent("onIntentRejected", mapOf(LocusChannel.Result.ERROR to message, LocusChannel.Arg.URI to uri.toString()))
            return
        }
        if (isDirectory) {
            val persistable = intent.flags and Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION != 0
            if (persistable) {
                runCatching {
                    activity.contentResolver.takePersistableUriPermission(
                        uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION,
                    )
                }
            }
            val event = mapOf(
                LocusChannel.Arg.URI to uri.toString(),
                "openBrowser" to true,
            )
            pendingIntentOpen = event
            pendingIntentUri = uri.toString()
            notifyIntentEvent("openBrowser", event)
            return
        }
        val format = runCatching { FormatDetector.detect(mime, name) }.getOrNull()
        if (format == null || format == "unsupported" || !formatEnabled(format, mime, name)) {
            val message = unsupportedFormatMessage()
            LogBuffer.record("INTENT", "UNSUPPORTED_FORMAT")
            notifyIntentEvent("onIntentRejected", mapOf(LocusChannel.Result.ERROR to message, LocusChannel.Arg.URI to uri.toString()))
            return
        }
        if (coveringTreeGrant(uri, library.listPins().firstOrNull()?.first) == null) {
            val persistable = intent.flags and Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION != 0
            val persisted = persistable && runCatching {
                activity.contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            }.isSuccess
            if (!persisted) transientGrants.add(uri.toString())
        }
        worker.execute {
            runCatching { openSource(uri, null, null) }.fold(
                onSuccess = { map ->
                    mainHandler.post {
                        pendingIntentOpen = map
                        pendingIntentUri = uri.toString()
                        notifyIntentEvent("openUri", map + (LocusChannel.Arg.URI to uri.toString()))
                    }
                },
                onFailure = { error ->
                    val message = actionMessage("Open this file", error)
                    LogBuffer.record("INTENT", "OPEN_FAILED")
                    mainHandler.post {
                        notifyIntentEvent("onIntentError", mapOf(LocusChannel.Result.ERROR to message))
                    }
                },
            )
        }
    }

    private fun hasReadPermission(uri: Uri): Boolean {
        if (uri.scheme == "file") return hasAllFilesAccess()
        return activity.checkUriPermission(
            uri,
            Process.myPid(),
            Process.myUid(),
            Intent.FLAG_GRANT_READ_URI_PERMISSION,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun hasAllFilesAccess(): Boolean = Environment.isExternalStorageManager()

    private fun requestAllFilesAccess(): Boolean {
        val intents = listOf(
            Intent(
                Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                Uri.parse("package:${activity.packageName}"),
            ),
            Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION),
        )
        for (intent in intents) {
            val launched = runCatching { activity.startActivity(intent) }.isSuccess
            if (launched) return true
        }
        return false
    }

    /** Harness-owned MainActivity may read the intent result directly. */
    fun consumePendingIntentOpen(): Map<String, Any?>? {
        val value = pendingIntentOpen
        pendingIntentOpen = null
        return value
    }

    /** D36/D64: MainActivity must forward onActivityResult for pickers and tree grants. */
    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_PICK_FILE && requestCode != REQ_TREE_GRANT) return false
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        when (requestCode) {
            REQ_PICK_FILE -> pendingPicker?.let { result ->
                pendingPicker = null
                reply(result, mapOf(LocusChannel.Arg.URI to uri?.toString()))
            }
            REQ_TREE_GRANT -> {
                // D64/AC-59: persist the tree URI only after the read permission is persistable.
                val permissionTaken = if (uri != null && data != null) {
                    val flags = data.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION
                    flags != 0 && runCatching {
                        activity.contentResolver.takePersistableUriPermission(uri, flags)
                    }.onFailure {
                        LogBuffer.record("TREE_GRANT", "PERSIST_READ_FAILED")
                    }.isSuccess
                } else {
                    false
                }
                val grantSaved = if (permissionTaken && uri != null) {
                    val maskFlags = (data?.flags ?: 0) and Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    if (maskFlags != 0) activity.revokeUriPermission(uri, maskFlags)
                    val resolvedLabel = resolveTreeRootLabel(uri)
                    runCatching {
                        library.pinGrant(uri.toString(), resolvedLabel)
                        library.upsertPinnedFolder(uri.toString(), resolvedLabel, "saf_root", uri.toString())
                    }.onFailure { LogBuffer.record("TREE_GRANT", "Persisting tree URI failed") }.isSuccess
                } else {
                    false
                }
                pendingGrant?.let { result ->
                    pendingGrant = null
                    if (permissionTaken && grantSaved && uri != null) {
                        reply(result, mapOf("treeGrant" to uri.toString()))
                    } else {
                        fail(
                            result,
                            "GRANT_NOT_PERSISTED",
                            "Folder access could not be saved. Grant read access to this folder again, or pick a file instead.",
                        )
                    }
                }
            }
        }
        return true
    }

    private fun notifyDart(method: String, arguments: Map<String, Any?>) {
        val active = channel ?: return
        runCatching { active.invokeMethod(method, arguments) }
            .onFailure { LogBuffer.record("NOTIFY", "PUSH_FAILED") }
    }

    /** D95: every platform push travels on the single locus/bridge channel. */
    private fun notifyIntentEvent(method: String, arguments: Map<String, Any?>) {
        if (channel == null) {
            pendingIntentEvent = method to arguments
            return
        }
        notifyDart(method, arguments)
    }

    private fun flushPendingIntentEvent() {
        pendingIntentEvent?.let { (method, arguments) ->
            pendingIntentEvent = null
            notifyDart(method, arguments)
        }
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        when (call.method) {
            LocusChannel.Method.OPEN -> runAsync(result, "Open this file") {
                val uri = Uri.parse(reqString(args, LocusChannel.Arg.URI))
                val treeGrant = optString(args, LocusChannel.Arg.TREE_GRANT)
                val formatHint = optString(args, "formatHint")
                openSource(uri, treeGrant, null, formatHint = formatHint)
            }
            LocusChannel.Method.GET_PAGE -> runAsync(result, "Load this page") {
                val session = requireSession(reqString(args, LocusChannel.Arg.SESSION_ID))
                val locator = optString(args, LocusChannel.Arg.LOCATOR)
                val index = if (!locator.isNullOrEmpty()) {
                    session.pageForLocator(locator)
                } else {
                    reqInt(args, LocusChannel.Arg.PAGE_INDEX)
                }
                val page = try {
                    boundedPage(session, index, null)
                } catch (error: Throwable) {
                    // D77/D84: abort with an action-oriented error so the displayed page and
                    // its progress stay intact; never synthesize a blank replacement page.
                    if (isCacheCap(error)) {
                        LogBuffer.record("CACHE_CAP", "Page $index beyond retained cache")
                        throw BridgeFailure("CACHE_CAP", BEYOND_CAP_NOTICE)
                    }
                    throw error
                }
                // D272/D276: GET_PAGE is a pure read; only explicit updateProgress writes progress.
                // D37/D68/D79/D291: throttled background hash checkpoint off the render path.
                checkExternalEdit(session.sessionId)
                pageToMap(page, session.notice)
            }
            LocusChannel.Method.GET_TOC -> runAsync(result, "Load the table of contents") {
                val session = requireSession(reqString(args, LocusChannel.Arg.SESSION_ID))
                mapOf("entries" to session.toc().map {
                    mapOf(LocusChannel.Result.TITLE to it.first, LocusChannel.Result.LOCATOR to it.second)
                })
            }
            LocusChannel.Method.UPDATE_PROGRESS -> runAsync(result, "Save reading progress") {
                val session = requireSession(reqString(args, LocusChannel.Arg.SESSION_ID))
                val affected = library.updateProgress(
                    session.sessionId,
                    reqDouble(args, LocusChannel.Arg.PROGRESS),
                    reqString(args, LocusChannel.Arg.LOCATOR),
                    recordRecent = library.recentsEnabled(),
                )
                if (affected != 1) {
                    LogBuffer.record("PROGRESS_WRITE", "affected=$affected")
                    throw BridgeFailure("PROGRESS_WRITE_FAILED", "Re-pick file to continue reading.")
                }
                mapOf("ok" to true)
            }
            LocusChannel.Method.TOGGLE_BOOKMARK -> runAsync(result, "Update this bookmark") {
                val session = requireSession(reqString(args, LocusChannel.Arg.SESSION_ID))
                val bookmarked = library.toggleBookmark(
                    session.sessionId,
                    reqString(args, LocusChannel.Arg.LOCATOR),
                    optString(args, LocusChannel.Arg.NOTE),
                )
                mapOf("bookmarked" to bookmarked)
            }
            LocusChannel.Method.READING_THEME -> runAsync(result, "Load the reading theme") {
                mapOf(LocusChannel.Arg.VALUE to (library.stringSetting("reading_theme") ?: "light"))
            }
            LocusChannel.Method.SET_READING_THEME -> runAsync(result, "Save the reading theme") {
                val value = reqString(args, LocusChannel.Arg.VALUE)
                require(value in setOf("dark", "light", "sepia")) { "Unknown reading theme" }
                library.setStringSetting("reading_theme", value)
                mapOf("ok" to true)
            }
            LocusChannel.Method.ACCENT -> runAsync(result, "Load the accent") {
                mapOf(LocusChannel.Arg.VALUE to (library.stringSetting("accent") ?: "ice"))
            }
            LocusChannel.Method.SET_ACCENT -> runAsync(result, "Save the accent") {
                val value = reqString(args, LocusChannel.Arg.VALUE)
                require(value in setOf("ice", "slateBlue", "mutedLavender", "warmBronze")) { "Unknown accent" }
                library.setStringSetting("accent", value)
                mapOf("ok" to true)
            }
            LocusChannel.Method.GET_BOOKMARKS -> runAsync(result, "Load bookmarks") {
                val session = requireSession(reqString(args, LocusChannel.Arg.SESSION_ID))
                mapOf("bookmarks" to library.listBookmarks(session.sessionId).map {
                    mapOf("locator" to it.first, "label" to (it.second ?: ""), "createdAt" to it.third)
                })
            }
            LocusChannel.Method.IS_BOOKMARKED -> runAsync(result, "Check this bookmark") {
                val session = requireSession(reqString(args, LocusChannel.Arg.SESSION_ID))
                mapOf("bookmarked" to library.isBookmarked(
                    session.sessionId,
                    reqString(args, LocusChannel.Arg.LOCATOR),
                ))
            }
            LocusChannel.Method.ADD_ANNOTATION -> runAsync(result, "Save this annotation") {
                val session = requireSession(reqString(args, LocusChannel.Arg.SESSION_ID))
                library.addAnnotation(
                    session.sessionId,
                    reqString(args, LocusChannel.Arg.LOCATOR),
                    reqString(args, LocusChannel.Arg.HIGHLIGHT),
                    optString(args, LocusChannel.Arg.NOTE),
                )
                mapOf("ok" to true)
            }
            LocusChannel.Method.GET_ANNOTATIONS -> runAsync(result, "Load annotations") {
                val session = requireSession(reqString(args, LocusChannel.Arg.SESSION_ID))
                mapOf("annotations" to library.getAnnotations(session.sessionId).map { it.toMap() })
            }
            LocusChannel.Method.CLOSE -> runAsync(result, "Close this book") {
                closeSession(reqString(args, LocusChannel.Arg.SESSION_ID))
                mapOf("ok" to true)
            }
            LocusChannel.Method.RECENTS -> runAsync(result, "Load recently read books") {
                mapOf("books" to library.recents().filter { it.lastOpened > 0 }.map {
                    it.toMap() + mapOf("accessible" to rowAccessible(it))
                })
            }
            LocusChannel.Method.RECENTS_ENABLED -> runAsync(result, "Load Recently read setting") {
                mapOf(LocusChannel.Arg.ENABLED to library.recentsEnabled())
            }
            LocusChannel.Method.SET_RECENTS_ENABLED -> runAsync(result, "Save Recently read setting") {
                val enabled = reqBoolean(args, LocusChannel.Arg.ENABLED)
                library.setRecentsEnabled(enabled)
                mapOf("ok" to true)
            }
            LocusChannel.Method.BROWSER_PREFERENCES -> runAsync(result, "Load file browser preferences") {
                library.browserPreferences()
            }
            LocusChannel.Method.SET_BROWSER_PREFERENCES -> runAsync(result, "Save file browser preferences") {
                val viewMode = reqString(args, LocusChannel.Arg.VIEW_MODE)
                require(viewMode in setOf("list", "grid")) { "Unknown file view mode" }
                val sortField = reqString(args, LocusChannel.Arg.SORT_FIELD)
                require(sortField in setOf("name", "type", "size", "lastModified")) { "Unknown sort field" }
                val sortAscending = reqBoolean(args, LocusChannel.Arg.SORT_ASCENDING)
                val folderFirst = reqBoolean(args, LocusChannel.Arg.FOLDER_FIRST)
                library.setBrowserPreferences(viewMode, sortField, sortAscending, folderFirst)
                mapOf("ok" to true)
            }
            LocusChannel.Method.EXPORT_METADATA -> runAsync(result, "Export reading metadata") {
                mapOf("json" to library.exportJson())
            }
            LocusChannel.Method.CLEAR_RECENTS -> runAsync(result, "Clear recent books") {
                val bookUris = library.bookUris().toSet()
                val keptTreeUris = buildSet {
                    library.listPins().forEach { add(it.first) }
                    library.listPinnedFolders().forEach { row ->
                        add(row.uri)
                        row.treeGrant?.takeIf { it.isNotBlank() }?.let { add(it) }
                    }
                    library.stringSetting("folder_grant")?.takeIf { it.isNotBlank() }?.let { add(it) }
                }
                for (permission in activity.contentResolver.persistedUriPermissions) {
                    val value = permission.uri.toString()
                    if (permission.isReadPermission && value in bookUris && value !in keptTreeUris) {
                        runCatching {
                            activity.contentResolver.releasePersistableUriPermission(
                                permission.uri,
                                Intent.FLAG_GRANT_READ_URI_PERMISSION,
                            )
                        }
                    }
                }
                library.clearRecents()
                mapOf("ok" to true)
            }
            LocusChannel.Method.TAKE_TREE_GRANT -> startTreeGrant(result)
            LocusChannel.Method.ENABLED_FORMATS -> reply(result, mapOf(LocusChannel.Arg.FORMATS to library.enabledFormats()))
            LocusChannel.Method.SET_ENABLED_FORMATS -> {
                val formats = (args?.get(LocusChannel.Arg.FORMATS) as? List<*>)
                    .orEmpty().map { it.toString() }
                library.setEnabledFormats(formats)
                reply(result, mapOf(LocusChannel.Arg.FORMATS to library.enabledFormats()))
            }
            LocusChannel.Method.LOGS -> reply(result, mapOf("lines" to LogBuffer.lines()))
            LocusChannel.Method.REPICK -> runAsync(result, "Re-pick this file") {
                val sessionUuid = reqString(args, LocusChannel.Arg.SESSION_UUID)
                val newUri = Uri.parse(reqString(args, LocusChannel.Arg.NEW_URI))
                val confirmed = args?.get("confirm") as? Boolean == true ||
                    args?.get("confirmed") as? Boolean == true
                repick(sessionUuid, newUri, confirmed)
            }
            LocusChannel.Method.RELOAD -> runAsync(result, "Reload this book") {
                reload(reqString(args, LocusChannel.Arg.SESSION_ID))
            }
            LocusChannel.Method.PICK_FILE -> startPickFile(result)
            LocusChannel.Method.BANNER_DISMISSED -> reply(result, mapOf("dismissed" to library.isBannerDismissed()))
            LocusChannel.Method.SET_BANNER_DISMISSED -> {
                // D8: first successful open permanently dismisses the one-time banner.
                library.setBannerDismissed()
                reply(result, mapOf("dismissed" to true))
            }
            LocusChannel.Method.SET_CACHE_CAP -> {
                val mb = reqInt(args, LocusChannel.Arg.CACHE_CAP_MB)
                library.setCacheCapMb(mb)
                reply(result, mapOf(LocusChannel.Arg.CACHE_CAP_MB to library.getCacheCapMb()))
            }
            LocusChannel.Method.GET_CACHE_CAP ->
                reply(result, mapOf(LocusChannel.Arg.CACHE_CAP_MB to library.getCacheCapMb()))
            LocusChannel.Method.PAGE_FOR_LOCATOR -> runAsync(result, "Locate this position") {
                val session = requireSession(reqString(args, LocusChannel.Arg.SESSION_ID))
                val locator = optString(args, LocusChannel.Arg.LOCATOR)
                mapOf(LocusChannel.Arg.PAGE_INDEX to session.pageForLocator(locator))
            }
            LocusChannel.Method.COVER -> runAsync(result, "Load this cover") {
                val uri = Uri.parse(reqString(args, LocusChannel.Arg.URI))
                coverForUri(uri, optString(args, "format"))
                    ?: throw BridgeFailure("COVER_UNAVAILABLE", "No cover is available for this item.")
            }
            LocusChannel.Method.PAGE_AT_SCALE -> runAsync(result, "Load this page") {
                val session = requireSession(reqString(args, LocusChannel.Arg.SESSION_ID))
                val index = reqInt(args, LocusChannel.Arg.PAGE_INDEX)
                val scale = ((args?.get(LocusChannel.Arg.SCALE) as? Number)?.toFloat() ?: 1f)
                    .coerceIn(1f, 4f)
                pageToMap(boundedPage(session, index, scale), session.notice)
            }
            LocusChannel.Method.EPUB_APPEND -> {
                val viewId = reqInt(args, LocusChannel.Arg.VIEW_ID)
                val html = optString(args, "html")
                val ordinal = (args?.get(LocusChannel.Arg.CHAPTER_ORDINAL) as? Number)?.toInt()
                val assetPath = optString(args, LocusChannel.Arg.ASSET_PATH)
                val view = epubViews[viewId]
                if (view == null) {
                    fail(result, "VIEW_CLOSED", "Re-pick file to continue reading.")
                } else {
                    val ok = if (html != null) {
                        view.appendHtml(html)
                        true
                    } else if (ordinal != null) {
                        view.appendChapter(ordinal, assetPath)
                    } else {
                        false
                    }
                    if (ok) reply(result, mapOf("ok" to true))
                    else fail(result, "CHAPTER_APPEND_FAILED", "The next chapter could not be added.")
                }
            }
            LocusChannel.Method.EPUB_JUMP_CFI -> {
                val viewId = reqInt(args, LocusChannel.Arg.VIEW_ID)
                val cfi = reqString(args, LocusChannel.Arg.CFI)
                val view = epubViews[viewId]
                if (view == null) {
                    fail(result, "VIEW_CLOSED", "Re-pick file to continue reading.")
                } else {
                    view.jumpToCfi(cfi)
                    reply(result, mapOf("ok" to true))
                }
            }
            LocusChannel.Method.BROWSER_ROOTS -> reply(
                result,
                mapOf("roots" to runCatching {
                    pruneRevokedPins()
                    pinnedFolderMaps()
                        .filter { it["kind"] == "saf_root" }
                        .map { mapOf("uri" to it["uri"], "label" to it["label"]) }
                }.getOrDefault(emptyList())),
            )
            LocusChannel.Method.BROWSER_CHILDREN -> runAsync(result, "Browse this folder") {
                val uri = Uri.parse(reqString(args, LocusChannel.Arg.URI))
                mapOf("children" to enumerateBrowserChildren(uri))
            }
            LocusChannel.Method.BROWSER_LOCATIONS -> runAsync(result, "Load folders") {
                mapOf("locations" to browserLocations())
            }
            LocusChannel.Method.STORAGE_ACCESS_STATUS -> reply(
                result,
                mapOf("supported" to true, "granted" to hasAllFilesAccess()),
            )
            LocusChannel.Method.REQUEST_STORAGE_ACCESS -> reply(
                result,
                mapOf("requested" to requestAllFilesAccess()),
            )
            LocusChannel.Method.PIN_TREE -> runAsync(result, "Pin this folder") {
                val uri = Uri.parse(reqString(args, LocusChannel.Arg.URI))
                pinFolderUri(uri, null)
            }
            LocusChannel.Method.UNPIN_TREE -> runAsync(result, "Unpin this folder") {
                unpinFolderUri(reqString(args, LocusChannel.Arg.URI))
            }
            LocusChannel.Method.PINNED_FOLDERS -> runAsync(result, "Load pinned folders") {
                mapOf("folders" to pinnedFolderMaps())
            }
            LocusChannel.Method.PIN_FOLDER -> runAsync(result, "Pin this folder") {
                val uri = Uri.parse(reqString(args, LocusChannel.Arg.URI))
                val treeGrant = optString(args, LocusChannel.Arg.TREE_GRANT)
                pinFolderUri(uri, treeGrant)
            }
            LocusChannel.Method.UNPIN_FOLDER -> runAsync(result, "Unpin this folder") {
                unpinFolderUri(reqString(args, LocusChannel.Arg.URI))
            }
            LocusChannel.Method.READING_MODE -> runAsync(result, "Load the reading mode") {
                val raw = library.stringSetting("reading_mode")
                val value = dev.smolfiddle.locusreader.render.normalizeReadingMode(raw)
                mapOf(LocusChannel.Arg.VALUE to value)
            }
            LocusChannel.Method.SET_READING_MODE -> runAsync(result, "Save the reading mode") {
                val value = dev.smolfiddle.locusreader.render.canonicalReadingMode(
                    reqString(args, LocusChannel.Arg.VALUE),
                ) ?: throw BridgeFailure("BAD_ARGUMENT", "Unknown reading mode")
                library.setStringSetting("reading_mode", value)
                mapOf("ok" to true)
            }
            LocusChannel.Method.READING_PADDING -> runAsync(result, "Load the reading padding") {
                val value = library.stringSetting("reading_padding")?.toDoubleOrNull()
                    ?.takeIf { it.isFinite() }?.coerceIn(16.0, 48.0) ?: 24.0
                mapOf(LocusChannel.Arg.VALUE to value.toString())
            }
            LocusChannel.Method.SET_READING_PADDING -> runAsync(result, "Save the reading padding") {
                val value = reqString(args, LocusChannel.Arg.VALUE).toDoubleOrNull()
                    ?.takeIf { it.isFinite() }
                    ?: throw BridgeFailure("BAD_ARGUMENT", "Invalid reading padding")
                library.setStringSetting("reading_padding", value.coerceIn(16.0, 48.0).toString())
                mapOf("ok" to true)
            }
            LocusChannel.Method.READING_FONT_SIZE -> runAsync(result, "Load the reading font size") {
                val value = library.stringSetting("reading_font_size")?.toDoubleOrNull()
                    ?.takeIf { it.isFinite() }?.coerceIn(10.0, 48.0) ?: 16.0
                mapOf(LocusChannel.Arg.VALUE to value.toString())
            }
            LocusChannel.Method.SET_READING_FONT_SIZE -> runAsync(result, "Save the reading font size") {
                val value = reqString(args, LocusChannel.Arg.VALUE).toDoubleOrNull()
                    ?.takeIf { it.isFinite() }
                    ?: throw BridgeFailure("BAD_ARGUMENT", "Invalid reading font size")
                library.setStringSetting("reading_font_size", value.coerceIn(10.0, 48.0).toString())
                mapOf("ok" to true)
            }
            LocusChannel.Method.READING_LINE_HEIGHT -> runAsync(result, "Load the reading line height") {
                val value = library.stringSetting("reading_line_height")?.toDoubleOrNull()
                    ?.takeIf { it.isFinite() }?.coerceIn(1.0, 2.4) ?: 1.55
                mapOf(LocusChannel.Arg.VALUE to value.toString())
            }
            LocusChannel.Method.SET_READING_LINE_HEIGHT -> runAsync(result, "Save the reading line height") {
                val value = reqString(args, LocusChannel.Arg.VALUE).toDoubleOrNull()
                    ?.takeIf { it.isFinite() }
                    ?: throw BridgeFailure("BAD_ARGUMENT", "Invalid reading line height")
                library.setStringSetting("reading_line_height", value.coerceIn(1.0, 2.4).toString())
                mapOf("ok" to true)
            }
            LocusChannel.Method.APP_VERSION -> runAsync(result, "Load app version") {
                val info = activity.packageManager.getPackageInfo(activity.packageName, 0)
                val code = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.P) {
                    info.longVersionCode
                } else {
                    @Suppress("DEPRECATION")
                    info.versionCode.toLong()
                }
                mapOf("versionName" to (info.versionName ?: ""), "versionCode" to code)
            }
            "initialIntent" -> {
                // D95: replay a VIEW intent delivered before Flutter attached on locus/bridge.
                val pending = consumePendingIntentOpen()
                val uri = pendingIntentUri
                pendingIntentUri = null
                flushPendingIntentEvent()
                reply(result, pending?.plus(LocusChannel.Arg.URI to (uri ?: pending[LocusChannel.Arg.URI])))
            }
            else -> fail(result, "UNIMPLEMENTED", "Unsupported action '$call.method'. Use the in-app recovery action.")
        }
    }

    /** D358: a recent row can reopen only when its URI is still readable. */
    private fun rowAccessible(row: BookRow): Boolean {
        val uri = runCatching { Uri.parse(row.lastUri) }.getOrNull() ?: return false
        if (uri.scheme != "file" && uri.scheme != CONTENT_SCHEME) return false
        return hasReadPermission(uri)
    }

    /** D180/D193/D222/D358: bounded in-memory cover decode over a short-lived "r"-only source. */
    private fun coverForUri(uri: Uri, storedFormat: String?): Map<String, Any?>? {
        if (!hasReadPermission(uri)) return null
        val format = library.formatForUri(uri.toString()) ?: storedFormat
        if (format == "image_folder") {
            return runCatching { imageFolderCover(uri) }.getOrNull()
        }
        val capBytes = library.getCacheCapMb() * 1024L * 1024L
        val opened = TierSelector.select(
            uri,
            coveringTreeGrant(uri, library.listPins().firstOrNull()?.first),
            activity.contentResolver,
            capBytes,
        )
        return try {
            val renderer = RendererFactory.forFormat(format ?: FormatDetector.detect(mimeType(uri), displayName(uri)))
            val page = renderer?.cover(opened.source)
            if (page == null || page.kind != "image") null else mapOf(
                LocusChannel.Result.DATA to page.data,
                LocusChannel.Result.WIDTH to page.width,
                LocusChannel.Result.HEIGHT to page.height,
            )
        } catch (e: Exception) {
            null
        } finally {
            // D358: a cover read must not leave an archive session pinned in cache.
            runCatching { ArchiveValidator.close(opened.source) }
            runCatching { opened.source.close() }
        }
    }

    private fun imageFolderCover(uri: Uri): Map<String, Any?>? {
        val children = if (uri.scheme == "file") {
            if (!hasAllFilesAccess()) return null
            val dir = File(uri.path.orEmpty())
            if (!dir.isDirectory || !dir.canRead()) return null
            directChildFiles(dir).map { Uri.fromFile(it) }
        } else {
            coveringTreeGrant(uri, uri.toString()) ?: return null
            enumerateChildren(uri)
        }
        val renderer = ImageFolderRenderer(children, activity.contentResolver)
        val page = renderer.cover() ?: return null
        return mapOf(
            LocusChannel.Result.DATA to page.data,
            LocusChannel.Result.WIDTH to page.width,
            LocusChannel.Result.HEIGHT to page.height,
        )
    }

    /** D316/D317: SAF added-folder or direct-storage child listing, metadata only. */
    private fun enumerateBrowserChildren(uri: Uri): List<Map<String, Any?>> {
        if (uri.scheme == "file") return enumerateDirectChildren(uri)
        if (uri.scheme != CONTENT_SCHEME || !DocumentsContract.isTreeUri(uri)) {
            throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
        }
        checkReadPermission(uri)
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
            uri,
            browserDocumentId(uri),
        )
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val out = ArrayList<Map<String, Any?>>()
        activity.contentResolver.query(childrenUri, projection, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val docId = c.getString(0) ?: continue
                val name = c.getString(1) ?: ""
                val mime = c.getString(2) ?: ""
                val size = if (c.isNull(3)) 0L else c.getLong(3)
                val mtime = if (c.isNull(4)) null else c.getLong(4)
                val isDir = mime == DocumentsContract.Document.MIME_TYPE_DIR ||
                    mime == "vnd.android.document/directory"
                val format = if (isDir) {
                    if (hasImageChild(uri, docId)) "image_folder" else "directory"
                } else {
                    FormatDetector.detect(mime, name)
                }
                val childUri = DocumentsContract.buildDocumentUriUsingTree(uri, docId)
                checkReadPermission(childUri)
                out.add(
                    mapOf(
                        "uri" to childUri.toString(),
                        "name" to name,
                        "mime" to mime,
                        "size" to size,
                        "mtime" to mtime,
                        "isDir" to isDir,
                        "enabled" to formatEnabled(format, mime, name),
                        "format" to format,
                    ),
                )
            }
        }
        return out
    }

    private fun browserDocumentId(uri: Uri): String {
        val segments = uri.pathSegments
        return if (segments.size >= 4 && segments[0] == "tree" && segments[2] == "document") {
            DocumentsContract.getDocumentId(uri)
        } else {
            DocumentsContract.getTreeDocumentId(uri)
        }
    }

    private fun directChildFiles(dir: File): List<File> =
        dir.listFiles()?.filter { it.isFile && !it.name.startsWith(".") }?.sortedBy { it.name.lowercase() }.orEmpty()

    private fun extensionMime(name: String): String? {
        val ext = name.substringAfterLast('.', "").lowercase()
        if (ext.isEmpty() || ext == name.lowercase()) return null
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
    }

    private fun hasDirectImageChild(dir: File): Boolean =
        dir.listFiles()?.any { child ->
            child.isFile && !child.name.startsWith(".") && (
                extensionMime(child.name)?.startsWith("image/") == true ||
                    child.extension.lowercase() in IMAGE_EXTENSIONS
                )
        } == true

    private fun enumerateDirectChildren(uri: Uri): List<Map<String, Any?>> {
        if (!hasAllFilesAccess()) throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
        val dir = File(uri.path.orEmpty())
        if (!dir.isDirectory || !dir.canRead()) {
            throw BridgeFailure("SOURCE_UNAVAILABLE", "This folder is not available. Choose another folder.")
        }
        val files = dir.listFiles()?.filter { !it.name.startsWith(".") }.orEmpty()
        val out = ArrayList<Map<String, Any?>>(files.size)
        for (file in files) {
            val isDir = file.isDirectory
            val mime = if (isDir) {
                DocumentsContract.Document.MIME_TYPE_DIR
            } else {
                extensionMime(file.name) ?: "application/octet-stream"
            }
            val format = if (isDir) {
                if (hasDirectImageChild(file)) "image_folder" else "directory"
            } else {
                FormatDetector.detect(mime, file.name)
            }
            val enabled = if (isDir) true else formatEnabled(format, mime, file.name)
            out.add(
                mapOf(
                    "uri" to Uri.fromFile(file).toString(),
                    "name" to file.name,
                    "mime" to mime,
                    "size" to if (file.isFile) file.length() else 0L,
                    "mtime" to file.lastModified().takeIf { it > 0L },
                    "isDir" to isDir,
                    "enabled" to enabled,
                    "format" to format,
                ),
            )
        }
        return out
    }

    private data class DirectRoot(val dir: File, val label: String, val removable: Boolean)

    private fun directRoots(): List<DirectRoot> {
        if (!hasAllFilesAccess()) return emptyList()
        val manager = activity.getSystemService(Context.STORAGE_SERVICE) as? StorageManager
        val volumes = runCatching { manager?.storageVolumes }.getOrNull().orEmpty()
        val roots = LinkedHashMap<String, DirectRoot>()
        for (volume in volumes) {
            val dir = runCatching { volume.directory }.getOrNull() ?: continue
            if (!dir.isDirectory || !dir.canRead()) continue
            val key = runCatching { dir.canonicalPath }.getOrElse { dir.absolutePath }
            if (roots.containsKey(key)) continue
            val removable = volume.isRemovable
            val rawLabel = if (volume.isPrimary) {
                "Internal storage"
            } else {
                runCatching { volume.getDescription(activity) }.getOrNull().orEmpty().trim()
                    .ifBlank { "SD card" }
                    .let { if (it.equals("Internal storage", ignoreCase = true)) "SD card" else it }
            }
            roots[key] = DirectRoot(dir, rawLabel, removable)
        }
        if (roots.isEmpty()) {
            val primary = runCatching { manager?.primaryStorageVolume?.directory }.getOrNull()
            if (primary != null && primary.isDirectory && primary.canRead()) {
                val key = runCatching { primary.canonicalPath }.getOrElse { primary.absolutePath }
                roots[key] = DirectRoot(primary, "Internal storage", false)
            }
        }
        return roots.values.sortedWith(compareBy<DirectRoot> { it.removable }.thenBy { it.label.lowercase() })
    }

    private fun browserLocations(): List<Map<String, Any?>> {
        pruneRevokedPins()
        val out = ArrayList<Map<String, Any?>>()
        for (root in directRoots()) {
            out.add(
                mapOf(
                    "kind" to "direct",
                    "uri" to Uri.fromFile(root.dir).toString(),
                    "label" to root.label,
                    "removable" to root.removable,
                ),
            )
        }
        for (folder in pinnedFolderMaps()) {
            if (folder["kind"] != "saf_root") continue
            out.add(
                mapOf(
                    "kind" to "folder",
                    "uri" to folder["uri"],
                    "label" to folder["label"],
                    "removable" to false,
                ),
            )
        }
        return out
    }

    /** §3.14.15/AC-344: a directory is an image folder only when it has an image child. */
    private fun hasImageChild(treeUri: Uri, docId: String): Boolean {
        val childUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, docId)
        val projection = arrayOf(DocumentsContract.Document.COLUMN_MIME_TYPE, DocumentsContract.Document.COLUMN_DISPLAY_NAME)
        return activity.contentResolver.query(childUri, projection, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val mime = c.getString(0) ?: ""
                val name = c.getString(1) ?: ""
                if (mime.startsWith("image/") || name.substringAfterLast('.').lowercase() in
                    IMAGE_EXTENSIONS
                ) return true
            }
            false
        } ?: false
    }

    /** D179/D222: compatibility entry for SAF tree pinning under D334. */
    private fun pinTreeUri(uri: Uri): Boolean =
        (pinFolderUri(uri, null)["pinned"] as? Boolean) == true

    private fun queryDisplayName(uri: Uri): String = runCatching {
        activity.contentResolver.query(
            uri,
            arrayOf(OpenableColumns.DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { c ->
            val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (idx >= 0 && c.moveToFirst()) c.getString(idx).orEmpty() else ""
        }.orEmpty()
    }.getOrDefault("")

    private fun resolveTreeRootLabel(treeUri: Uri): String {
        val rootId = runCatching { DocumentsContract.getTreeDocumentId(treeUri) }.getOrNull()
        if (!rootId.isNullOrBlank()) {
            val docUri = runCatching { DocumentsContract.buildDocumentUriUsingTree(treeUri, rootId) }.getOrNull()
            val name = docUri?.let { queryDisplayName(it) }.orEmpty().trim()
            if (name.isNotEmpty()) return name
            val fromId = rootId.substringAfterLast(':').substringAfterLast('/').trim()
            if (fromId.isNotEmpty()) return fromId
        }
        return "Folder"
    }

    private fun resolveDocumentLabel(uri: Uri): String {
        val name = queryDisplayName(uri).trim()
        if (name.isNotEmpty()) return name
        val docId = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull().orEmpty()
        return docId.substringAfterLast(':').substringAfterLast('/').trim().ifBlank { "Folder" }
    }

    private fun isRootTreeUri(uri: Uri): Boolean =
        DocumentsContract.isTreeUri(uri) && !uri.pathSegments.contains("document")

    private fun resolveFolderLabel(uri: Uri): String = when (uri.scheme) {
        "file" -> File(uri.path.orEmpty()).name.ifBlank { "Folder" }
        else -> if (isRootTreeUri(uri)) resolveTreeRootLabel(uri) else resolveDocumentLabel(uri)
    }

    private fun pinFolderUri(uri: Uri, treeGrantArg: String?): Map<String, Any?> {
        val label: String
        val kind: String
        val treeGrant: String?
        when (uri.scheme) {
            "file" -> {
                if (!hasAllFilesAccess()) throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
                val dir = File(uri.path.orEmpty())
                if (!dir.isDirectory || !dir.canRead()) {
                    throw BridgeFailure("SOURCE_UNAVAILABLE", "This folder is not available. Choose another folder.")
                }
                label = dir.name.ifBlank { "Folder" }
                kind = "direct"
                treeGrant = null
            }
            CONTENT_SCHEME -> {
                if (isRootTreeUri(uri)) {
                    checkReadPermission(uri)
                    activity.revokeUriPermission(uri, Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                    val taken = runCatching {
                        activity.contentResolver.takePersistableUriPermission(
                            uri,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION,
                        )
                    }.isSuccess
                    if (!taken) throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
                    label = resolveTreeRootLabel(uri)
                    kind = "saf_root"
                    treeGrant = uri.toString()
                    library.pinGrant(uri.toString(), label)
                } else {
                    val grant = coveringTreeGrant(uri, treeGrantArg)
                        ?: throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
                    label = resolveDocumentLabel(uri)
                    kind = "saf_child"
                    treeGrant = grant.toString()
                }
            }
            else -> throw BridgeFailure("BAD_ARGUMENT", "Unsupported folder URI.")
        }
        library.upsertPinnedFolder(uri.toString(), label, kind, treeGrant)
        return mapOf("pinned" to true, "label" to label)
    }

    private fun unpinFolderUri(uriString: String): Map<String, Any?> {
        val row = library.getPinnedFolder(uriString)
        val parsed = runCatching { Uri.parse(uriString) }.getOrNull()
        val isGrantRoot = row?.kind == "saf_root" ||
            library.listPins().any { it.first == uriString }
        if (isGrantRoot) {
            if (parsed != null) {
                runCatching {
                    activity.revokeUriPermission(parsed, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            }
            library.unpinGrant(uriString)
            library.deletePinnedFolderCascade(uriString)
        } else if (row != null) {
            library.deletePinnedFolder(uriString)
        } else if (parsed != null && parsed.scheme == CONTENT_SCHEME && isRootTreeUri(parsed)) {
            runCatching {
                activity.revokeUriPermission(parsed, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            library.unpinGrant(uriString)
        }
        return mapOf("pinned" to false)
    }

    private fun pinnedFolderMaps(): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        for (row in library.listPinnedFolders()) {
            when (row.kind) {
                "direct" -> {
                    if (!hasAllFilesAccess()) continue
                    val uri = runCatching { Uri.parse(row.uri) }.getOrNull() ?: continue
                    val dir = File(uri.path.orEmpty())
                    if (!dir.isDirectory || !dir.canRead()) continue
                    val label = dir.name.ifBlank { "Folder" }
                    if (label != row.label) library.updatePinnedFolderLabel(row.uri, label)
                    out.add(
                        mapOf(
                            "uri" to row.uri,
                            "label" to label,
                            "kind" to "direct",
                            "treeGrant" to null,
                        ),
                    )
                }
                "saf_root" -> {
                    val treeUri = runCatching { Uri.parse(row.uri) }.getOrNull() ?: continue
                    if (!hasReadPermission(treeUri)) {
                        library.deletePinnedFolderCascade(row.uri)
                        continue
                    }
                    val label = resolveTreeRootLabel(treeUri)
                    if (label != row.label) library.updatePinnedFolderLabel(row.uri, label)
                    out.add(
                        mapOf(
                            "uri" to row.uri,
                            "label" to label,
                            "kind" to "saf_root",
                            "treeGrant" to row.uri,
                        ),
                    )
                }
                "saf_child" -> {
                    val grant = row.treeGrant ?: continue
                    val grantUri = runCatching { Uri.parse(grant) }.getOrNull() ?: continue
                    val held = activity.checkUriPermission(
                        grantUri,
                        Process.myPid(),
                        Process.myUid(),
                        Intent.FLAG_GRANT_READ_URI_PERMISSION,
                    ) == PackageManager.PERMISSION_GRANTED
                    if (!held) {
                        library.deletePinnedFolder(row.uri)
                        continue
                    }
                    val docUri = runCatching { Uri.parse(row.uri) }.getOrNull() ?: continue
                    val label = resolveDocumentLabel(docUri)
                    if (label != row.label) library.updatePinnedFolderLabel(row.uri, label)
                    out.add(
                        mapOf(
                            "uri" to row.uri,
                            "label" to label,
                            "kind" to "saf_child",
                            "treeGrant" to grant,
                        ),
                    )
                }
            }
        }
        return out
    }

    private fun checkReadPermission(uri: Uri) {
        val has = activity.checkUriPermission(
            uri,
            Process.myPid(),
            Process.myUid(),
            Intent.FLAG_GRANT_READ_URI_PERMISSION,
        ) == PackageManager.PERMISSION_GRANTED
        if (!has) {
            pruneRevokedPins()
            throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
        }
    }

    private fun startTreeGrant(result: MethodChannel.Result) {
        pendingGrant = result
        val timeout = Runnable {
            pendingGrant?.let {
                pendingGrant = null
                fail(it, "PICKER_TIMEOUT", "Folder selection did not return. Tap 'Open image folder' to try again.")
            }
        }
        mainHandler.postDelayed(timeout, ACTIVITY_RESULT_TIMEOUT_MS)
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        runCatching { activity.startActivityForResult(intent, REQ_TREE_GRANT) }.onFailure {
            mainHandler.removeCallbacks(timeout)
            pendingGrant = null
            fail(result, "PICKER_UNAVAILABLE", "Folder selection could not open. Try again from Settings → SD card access.")
        }
    }

    /** D175/D219/§3.14.4: one-off selection routed into the in-app SAF browser. */
    private fun startPickFile(result: MethodChannel.Result) {
        reply(result, mapOf("openBrowser" to true))
    }

    private fun formatEnabled(format: String, mime: String?, name: String): Boolean {
        // D58: image folders enter through a granted tree URI, not the VIEW manifest claims.
        if (format == "image_folder") return true
        val enabled = library.enabledFormats().map { it.lowercase() }.toSet()
        val extension = name.substringAfterLast('.').lowercase().let { if (it != name.lowercase()) ".$it" else null }
        val candidates = buildSet {
            add(format.lowercase())
            if (!mime.isNullOrBlank()) add(mime.substringBefore(';').trim().lowercase())
            if (extension != null) add(extension)
            addAll(FORMAT_TOKENS[format].orEmpty())
        }
        return enabled.any { it in candidates }
    }

    private fun unsupportedFormatMessage(): String =
        "Unsupported or disabled format. Enable it in Settings → Format handlers, or re-pick a supported file."

    private fun grantMissingMessage(): String =
        "Folder access is not granted. Grant or re-pick this folder to continue."

    /**
     * D73/D61: a tree grant is passed to TierSelector only when it is held and covers the child,
     * so a stale grant never turns a valid Tier 1 open into a rejected Tier 2 open.
     */
    private fun coveringTreeGrant(uri: Uri, explicit: String?): Uri? {
        val candidates = listOfNotNull(explicit) + library.listPins().map { it.first }
        for (candidate in candidates) {
            val grantUri = runCatching { Uri.parse(candidate) }.getOrNull() ?: continue
            if (grantUri.authority != uri.authority) continue
            val root = runCatching { DocumentsContract.getTreeDocumentId(grantUri) }.getOrNull() ?: continue
            val doc = if (uri == grantUri || isRootTreeUri(uri)) {
                root
            } else {
                runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull() ?: continue
            }
            // D61/D73: match PersistentSource.verifyGrant for root trees ("primary:") and
            // root ids with or without a trailing '/'.
            val prefix = if (root.endsWith(':') || root.endsWith('/')) root else "$root/"
            val normalizedRoot = root.trimEnd('/')
            if (doc == normalizedRoot || doc == root || doc.startsWith(prefix)) {
                val held = activity.checkUriPermission(
                    grantUri, Process.myPid(), Process.myUid(), Intent.FLAG_GRANT_READ_URI_PERMISSION,
                ) == PackageManager.PERMISSION_GRANTED
                if (held) return grantUri
            }
        }
        return null
    }

    private fun openSource(
        uri: Uri,
        treeGrant: String?,
        preferredSessionUuid: String?,
        migrateFromHash: String? = null,
        formatHint: String? = null,
    ): Map<String, Any?> {
        // D191/D222/D316: grantability precedes format detection; stored format precedes sniffing.
        if (!hasReadPermission(uri)) {
            throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
        }
        val isDirect = uri.scheme == "file"
        val name = displayName(uri)
        val mime = mimeType(uri)
        val storedFormat = library.formatForUri(uri.toString())
        val claimFormat = if (formatHint == "image_folder") {
            "image_folder"
        } else {
            FormatDetector.detect(mime, name, storedFormat, null)
        }
        var resolvedFormat = claimFormat
        // D282: magic sniffing happens on the single opened source, never a throwaway Tier-3 probe.
        val preferredUuid = preferredSessionUuid?.takeIf { it.isNotBlank() }
        val sessionUuid = preferredUuid ?: UUID.randomUUID().toString()
        val capBytes = library.getCacheCapMb() * 1024L * 1024L
        val effectiveGrant = treeGrant ?: library.listPins().firstOrNull()?.first
        val applicableGrant = coveringTreeGrant(uri, effectiveGrant)
        val fileContent: SessionContent.FileBased?
        val cacheSessionId: String?
        val meta: OpenMeta
        val tierName: String

        if (resolvedFormat == "image_folder") {
            // D45/D64/D316: image folders render in place from a tree grant or a direct folder.
            if (isDirect) {
                if (!hasAllFilesAccess()) throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
                val dir = File(uri.path.orEmpty())
                if (!dir.isDirectory || !dir.canRead()) {
                    throw BridgeFailure("SOURCE_UNAVAILABLE", "This folder is not available. Choose another folder.")
                }
                val children = directChildFiles(dir).map { Uri.fromFile(it) }
                val folderUuid = preferredUuid ?: folderSessionKey(uri, null)
                val directMeta = OpenMeta(
                    sessionUuid = folderUuid,
                    lastUri = uri.toString(),
                    authority = "local",
                    displayName = name.ifBlank { dir.name.ifBlank { "Image folder" } },
                    folderGrant = null,
                    providerRoot = null,
                    size = null,
                    mtime = null,
                )
                val directFolder = ActiveSession(
                    sessionId = folderUuid,
                    content = SessionContent.FolderBased(
                        ImageFolderRenderer(children, activity.contentResolver),
                    ),
                    format = resolvedFormat,
                    cacheSessionId = null,
                    notice = null,
                )
                return finishOpen(
                    directFolder,
                    directMeta,
                    resolvedFormat,
                    SourceTier.DIRECT.name,
                    null,
                    preferredSessionUuid,
                    migrateFromHash,
                )
            }
            val rootUri = applicableGrant
                ?: throw BridgeFailure("GRANT_MISSING", "Folder access is not granted. Open Settings → SD card access to grant this folder.")
            checkReadPermission(uri)
            val children = enumerateChildren(uri)
            fileContent = null
            cacheSessionId = null
            tierName = SourceTier.PERSISTENT.name
            val rootId = runCatching { DocumentsContract.getTreeDocumentId(rootUri) }.getOrNull()
            val folderUuid = preferredUuid ?: folderSessionKey(uri, rootUri.toString())
            meta = OpenMeta(
                sessionUuid = folderUuid,
                lastUri = uri.toString(),
                authority = uri.authority.orEmpty(),
                displayName = name.ifBlank { rootId ?: "Image folder" },
                folderGrant = rootUri.toString(),
                providerRoot = rootId,
                size = null,
                mtime = null,
            )
            val activeFolder = ActiveSession(
                sessionId = folderUuid,
                content = SessionContent.FolderBased(ImageFolderRenderer(children, activity.contentResolver)),
                format = resolvedFormat,
                cacheSessionId = null,
                notice = null,
            )
            return finishOpen(activeFolder, meta, resolvedFormat, tierName, null, preferredSessionUuid, migrateFromHash)
        } else {
            // D73/D32/D61: tier is chosen once by TierSelector; all parsers see only SeekableSource.
            val sourceOpened = TierSelector.select(uri, applicableGrant, activity.contentResolver, capBytes)
            try {
                if (claimFormat == FormatDetector.UNSUPPORTED) {
                    resolvedFormat = runCatching { FormatDetector.probe(sourceOpened.source) }
                        .getOrNull() ?: FormatDetector.UNSUPPORTED
                }
                if (resolvedFormat == "unsupported" || !formatEnabled(resolvedFormat, mime, name)) {
                    throw BridgeFailure("UNSUPPORTED_FORMAT", unsupportedFormatMessage())
                }
                // D65/D33: validate archives before any metadata write; rejection leaves no books row.
                if (resolvedFormat in ARCHIVE_FORMATS) {
                    ArchiveValidator.validate(sourceOpened.source, resolvedFormat)
                }
                val concrete = RendererFactory.forFormat(resolvedFormat)
                    ?: throw BridgeFailure("UNSUPPORTED_FORMAT", unsupportedFormatMessage())
                val epub = (concrete as? EpubRenderer)?.apply { open(sourceOpened.source) }
                fileContent = SessionContent.FileBased(uri, sourceOpened, concrete, epub)
                cacheSessionId = (sourceOpened.source as? ChunkResolver)?.sessionId
                tierName = sourceOpened.tier.name
                val sourceMeta = sourceOpened.meta
                meta = OpenMeta(
                    sessionUuid = sessionUuid,
                    lastUri = uri.toString(),
                    authority = sourceMeta.authority.ifBlank { uri.authority.orEmpty() },
                    displayName = name.ifBlank { sourceMeta.displayName },
                    folderGrant = applicableGrant?.toString(),
                    providerRoot = sourceMeta.providerRoot,
                    size = sourceMeta.size,
                    mtime = sourceMeta.mtime,
                )
            } catch (error: Throwable) {
                // D11/D65: a rejected or failed open always releases its PFD and session.db.
                runCatching { sourceOpened.source.close() }
                    .onFailure { LogBuffer.record("OPEN", "REJECTED_SOURCE_CLOSE_FAILED") }
                throw error
            }
        }

        val pdfSession = if (resolvedFormat == "pdf" && fileContent is SessionContent.FileBased) {
            try {
                PdfiumBridge.open(fileContent.opened.source, sessionUuid)
            } catch (error: Throwable) {
                runCatching { fileContent.opened.source.close() }
                if (isCacheCap(error)) throw BridgeFailure("CACHE_CAP", BEYOND_CAP_NOTICE)
                throw BridgeFailure("PDF_OPEN_FAILED", "Load this page failed.")
            }
        } else {
            null
        }
        val active = ActiveSession(
            sessionId = sessionUuid,
            content = fileContent!!,
            format = resolvedFormat,
            cacheSessionId = cacheSessionId,
            notice = if ((fileContent.opened.source as? ChunkResolver)?.capReached?.get() == true) BOUNDED_CACHE_NOTICE else null,
            pdfSession = pdfSession,
        )
        return finishOpen(active, meta, resolvedFormat, tierName, fileContent.opened, preferredSessionUuid, migrateFromHash)
    }

    private fun finishOpen(
        active: ActiveSession,
        meta: OpenMeta,
        format: String,
        tierName: String,
        opened: OpenedSource?,
        preferredSessionUuid: String?,
        migrateFromHash: String? = null,
    ): Map<String, Any?> {
        try {
            val fileOpened = opened
            // D13/D21/D57: never write books.id from a partial Tier 3 prefix;
            // fresh seekable opens hash asynchronously (PT-1).
            val knownHash = when {
                fileOpened == null -> null
                fileOpened.tier != SourceTier.CHUNKED -> fullContentHash(fileOpened)
                else -> (fileOpened.source as? ChunkResolver)?.writer?.hashHex?.get()
            }
            val clampBound = if (migrateFromHash != null && fileOpened?.tier != SourceTier.CHUNKED) {
                runCatching { active.pageCount() }.getOrNull()?.takeIf { it > 0 }?.minus(1)
            } else {
                null
            }
            val saved = library.recordOpen(
                meta, format, titleFromName(meta.displayName), knownHash,
                migrateFromHash = migrateFromHash, clampBound = clampBound,
                recordRecent = library.recentsEnabled(),
            )
            if (saved.sessionUuid != active.sessionId) {
                active.pdfSession?.migrateAlias(active.sessionId, saved.sessionUuid)
            }
            val finalSession = active.copy(
                sessionId = saved.sessionUuid,
                transientGrant = meta.lastUri.takeIf { transientGrants.contains(it) },
            )
            val prior = ArrayList<ActiveSession>()
            synchronized(sessions) {
                prior.addAll(sessions.values)
                sessions.clear()
                synchronized(sessionAliases) { sessionAliases.clear() }
                sessions[saved.sessionUuid] = finalSession
            }
            for (old in prior) {
                cancelWatchers(old.sessionId)
                runCatching { old.close() }
                    .onFailure { LogBuffer.record("OPEN", "PRIOR_SESSION_CLOSE_FAILED") }
                val grant = old.transientGrant
                if (grant != null && grant != finalSession.transientGrant) {
                    revokeTransientGrant(grant)
                }
                if (old.cacheSessionId != null && old.cacheSessionId != finalSession.cacheSessionId) {
                    runCatching { SessionDb(activity, old.cacheSessionId).delete() }
                        .onFailure { LogBuffer.record("OPEN", "PRIOR_CACHE_DELETE_FAILED") }
                }
            }
            when {
                fileOpened == null -> Unit
                fileOpened.tier == SourceTier.CHUNKED -> watchTier3Hash(finalSession)
                knownHash == null -> hashWatcher.execute {
                    runCatching { sha256(fileOpened.source) }
                        .onSuccess { hash -> backfill(saved.sessionUuid, hash) }
                        .onFailure { LogBuffer.record("HASH", "HASH_FAILED") }
                }
                saved.id == null -> backfill(saved.sessionUuid, knownHash)
            }
            if (fileOpened != null && fileOpened.tier != SourceTier.CHUNKED) {
                // D37/D68/D79: throttled async hash checkpoint on seekable open.
                checkExternalEdit(saved.sessionUuid)
            }
            // D8: first successful open permanently dismisses the one-time banner.
            runCatching { library.setBannerDismissed() }
                .onFailure { LogBuffer.record("BANNER", "BANNER_DISMISS_FAILED") }
            return openResult(saved, finalSession, tierName)
        } catch (error: Throwable) {
            active.close()
            throw error
        }
    }

    /** D21/D57: null while a Tier 3 stream is still buffering; full-content hash otherwise. */
    private fun fullContentHash(opened: OpenedSource): String? {
        val resolver = opened.source as? ChunkResolver
            ?: return runCatching { sha256(opened.source) }.getOrNull()
        return if (resolver.writer.eof.get()) resolver.writer.hashHex.get() else null
    }

    private fun generationFor(sessionId: String): AtomicLong = synchronized(watcherGenerations) {
        watcherGenerations.getOrPut(sessionId) { AtomicLong(0L) }
    }

    private fun cancelWatchers(sessionId: String) {
        synchronized(watcherGenerations) {
            watcherGenerations[sessionId]?.incrementAndGet()
            watcherGenerations.remove(sessionId)
        }
        synchronized(lastEditCheckNanos) { lastEditCheckNanos.remove(sessionId) }
    }

    private fun watchTier3Hash(session: ActiveSession) {
        val generation = generationFor(session.sessionId)
        val startedAt = generation.get()
        hashWatcher.execute {
            val resolver = (session.content as? SessionContent.FileBased)?.opened?.source as? ChunkResolver ?: return@execute
            try {
                while (generation.get() == startedAt &&
                    !resolver.writer.eof.get() &&
                    resolver.writer.failure.get() == null &&
                    synchronized(sessions) { sessions.containsKey(session.sessionId) }
                ) {
                    Thread.sleep(200L)
                }
                val hash = resolver.writer.hashHex.get()
                if (generation.get() == startedAt && hash != null &&
                    synchronized(sessions) { sessions.containsKey(session.sessionId) }
                ) {
                    backfill(session.sessionId, hash)
                }
            } catch (e: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        }
    }

    /** D37/D68/D79: asynchronous, throttled (>=5 s) hash checkpoint; emits a reload notice on drift. */
    private fun checkExternalEdit(sessionId: String) {
        val now = System.nanoTime()
        synchronized(lastEditCheckNanos) {
            val last = lastEditCheckNanos[sessionId] ?: 0L
            if (now - last < EXTERNAL_EDIT_THROTTLE_MS * 1_000_000L) return
            lastEditCheckNanos[sessionId] = now
        }
        hashWatcher.execute {
            val session = synchronized(sessions) { sessions[resolveSessionId(sessionId)] } ?: return@execute
            val opened = (session.content as? SessionContent.FileBased)?.opened ?: return@execute
            if (opened.tier == SourceTier.CHUNKED) return@execute
            val currentHash = runCatching { sha256(opened.source) }.getOrNull() ?: return@execute
            val storedHash = library.getBook(resolveSessionId(sessionId))?.id ?: return@execute
            if (currentHash != storedHash) {
                LogBuffer.record("EXTERNAL_EDIT", "Hash differs from books.id for $sessionId")
                mainHandler.post {
                    notifyDart(
                        ON_EXTERNAL_EDIT,
                        mapOf(
                            LocusChannel.Arg.SESSION_ID to sessionId,
                            LocusChannel.Result.NOTICE to EXTERNAL_EDIT_NOTICE,
                        ),
                    )
                }
            }
        }
    }

    /** D75/D88: absorb duplicate hash rows and keep Dart's sessionId working via an alias. */
    private fun backfill(sessionId: String, hash: String) {
        val merged = runCatching { library.backfillHash(sessionId, hash) }.getOrNull()
        if (merged == null) {
            LogBuffer.record("BACKFILL", "Backfill failed")
            return
        }
        if (merged.sessionUuid == sessionId) return
        synchronized(sessions) {
            val active = sessions.remove(sessionId)
            if (active != null) {
                active.pdfSession?.migrateAlias(sessionId, merged.sessionUuid)
                val replacement = active.copy(sessionId = merged.sessionUuid)
                sessions[merged.sessionUuid] = replacement
                sessionAliases[sessionId] = merged.sessionUuid
            }
        }
    }

    private fun openResult(
        row: BookRow,
        session: ActiveSession,
        tierName: String,
    ): Map<String, Any?> {
        val count = runCatching { session.pageCount() }.getOrElse { error ->
            if (!isCacheCap(error)) throw error
            // D56: sequential Tier 3 archives needing bytes past the cap render no pages.
            session.notice = BOUNDED_CACHE_NOTICE
            LogBuffer.record("CACHE_CAP", "Bounded cache reached while counting pages")
            -1
        }
        // D20/D71/AC-33/AC-35: honor a stored locator by mapping it through the renderer.
        val startIndex = if (row.locator.isNotEmpty() && count > 0) {
            runCatching { session.pageForLocator(row.locator) }.getOrNull()
        } else {
            null
        }
        val startPage = startIndex?.let { index ->
            runCatching { session.render(index) }.getOrNull()
        }
        // D303/§3.15.12: preserve a saved fine CFI instead of replacing it with
        // a chapter-start f00000 locator from startPage.
        val fineEpub = row.format == "epub" && Regex("""\[c\d+:f\d{5}\]""").containsMatchIn(row.locator)
        // D359: keep the @fraction suffix of a continuous vertical locator.
        val suffixed = row.format != "epub" && row.locator.contains('@')
        return mapOf(
            LocusChannel.Result.SESSION_ID to row.sessionUuid,
            LocusChannel.Result.SESSION_UUID to row.sessionUuid,
            LocusChannel.Result.TIER to tierName,
            LocusChannel.Result.FORMAT to row.format,
            LocusChannel.Result.TITLE to row.title,
            LocusChannel.Result.PAGE_COUNT to count,
            LocusChannel.Result.SIZE to (row.size ?: 0L),
            LocusChannel.Result.HASH to row.id,
            LocusChannel.Result.PROGRESS to (if (fineEpub || suffixed) row.progress else (startPage?.progress ?: row.progress)),
            LocusChannel.Result.LOCATOR to (if (fineEpub || suffixed) row.locator else (startPage?.locator ?: row.locator)),
            LocusChannel.Arg.PAGE_INDEX to (startIndex ?: 0),
            LocusChannel.Result.NOTICE to session.notice,
        )
    }

    private fun enumerateChildren(treeUri: Uri): List<Uri> {
        val docId = browserDocumentId(treeUri)
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, docId)
        val column = DocumentsContract.Document.COLUMN_DOCUMENT_ID
        return activity.contentResolver.query(childrenUri, arrayOf(column), null, null, null)?.use { cursor ->
            val index = cursor.getColumnIndex(column)
            val result = ArrayList<Uri>(cursor.count)
            if (index >= 0) {
                while (cursor.moveToNext()) {
                    val docId = cursor.getString(index) ?: continue
                    result.add(DocumentsContract.buildDocumentUriUsingTree(treeUri, docId))
                }
            }
            result
        }.orEmpty()
    }

    private fun repick(sessionUuid: String, newUri: Uri, confirmed: Boolean): Map<String, Any?> {
        // D34/D88/D90: complete rows match by full-content hash; an incomplete NULL-id row
        // requires size/mtime corroboration or user confirmation, else start a fresh row (D91).
        val grant = library.listPins().firstOrNull()?.first
        val name = displayName(newUri)
        val capBytes = library.getCacheCapMb() * 1024L * 1024L
        var probeSize: Long? = null
        var probeMtime: Long? = null
        val hash = runCatching {
            val probe = TierSelector.select(
                newUri, coveringTreeGrant(newUri, grant), activity.contentResolver, capBytes,
            )
            try {
                probeSize = probe.meta.size
                probeMtime = probe.meta.mtime
                fullContentHash(probe)
            } finally {
                probe.source.close()
            }
        }.getOrNull()
        val byHash = hash?.let { h -> library.recents().firstOrNull { it.id == h } }
        val existing = library.getBook(sessionUuid)?.takeIf { it.id == null }
        val repickAuthority = if (newUri.scheme == "file") "local" else newUri.authority.orEmpty()
        val candidates = library.findRePickCandidates(
            repickAuthority, name, probeSize, probeMtime,
        )
        val candidate = byHash ?: if (confirmed) {
            existing ?: candidates.firstOrNull()?.row
        } else {
            existing?.takeIf { row ->
                val sizeMatch = probeSize != null && row.size != null && probeSize == row.size
                val mtimeMatch = probeMtime != null && row.mtime != null && probeMtime == row.mtime
                sizeMatch || mtimeMatch
            } ?: candidates.firstOrNull { it.corroborated }?.row
        }
        val result = openSource(newUri, grant, candidate?.sessionUuid).toMutableMap()
        result["matched"] = candidate != null
        if (candidate == null) {
            result[LocusChannel.Result.NOTICE] = result[LocusChannel.Result.NOTICE]
                ?: REPICK_AMBIGUOUS_NOTICE
        }
        return result
    }

    private fun reload(sessionId: String): Map<String, Any?> {
        val existing = requireSession(sessionId)
        val oldRow = library.getBook(resolveSessionId(sessionId))
        val oldHash = oldRow?.id
        val uri = Uri.parse((existing.content as? SessionContent.FileBased)?.uri?.toString() ?: oldRow?.lastUri.orEmpty())
        val treeGrant = oldRow?.folderGrant
        closeSession(sessionId)
        // D85/D65: new bytes are validated before any library.db write; hash migration and
        // the open upsert commit together in one transaction in LibraryDb.recordOpen.
        return openSource(uri, treeGrant, sessionId, migrateFromHash = oldHash)
    }

    private fun closeSession(sessionId: String) {
        val resolved = resolveSessionId(sessionId)
        cancelWatchers(sessionId)
        cancelWatchers(resolved)
        val session = synchronized(sessions) { sessions.remove(resolved) }
            ?: throw BridgeFailure("SESSION_CLOSED", "This book is already closed. Re-pick file to open it again.")
        synchronized(sessionAliases) { sessionAliases.entries.removeAll { it.value == resolved } }
        session.close()
        // D389/S4-04: revoke only the closed session's one-off grant, never another open session's.
        session.transientGrant?.let { revokeTransientGrant(it) }
        session.cacheSessionId?.let { cacheId ->
            // D11: explicit delete on close is the primary of three session.db cleanup triggers.
            runCatching { SessionDb(activity, cacheId).delete() }
                .onFailure { LogBuffer.record("CLOSE", "SESSION_DB_DELETE_FAILED") }
        }
    }

    private fun revokeTransientGrant(uriString: String) {
        transientGrants.remove(uriString)
        runCatching {
            activity.revokeUriPermission(
                Uri.parse(uriString),
                Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )
        }
    }

    private fun resolveSessionId(sessionId: String): String {
        var current = sessionId
        val seen = HashSet<String>()
        while (true) {
            val next = synchronized(sessionAliases) { sessionAliases[current] } ?: return current
            if (!seen.add(next)) return next
            current = next
        }
    }

    private fun requireSession(sessionId: String): ActiveSession =
        synchronized(sessions) { sessions[resolveSessionId(sessionId)] }
            ?: throw BridgeFailure("SESSION_CLOSED", "This book is no longer open. Re-pick file to continue reading.")

    private fun runAsync(result: MethodChannel.Result, action: String, block: () -> Map<String, Any?>) {
        worker.execute {
            runCatching(block).fold(
                onSuccess = { reply(result, it) },
                onFailure = { fail(result, failureCode(it), actionMessage(action, it)) },
            )
        }
    }

    private fun reply(result: MethodChannel.Result, value: Map<String, Any?>?) {
        mainHandler.post {
            runCatching { result.success(value) }
                .onFailure { LogBuffer.record("RESULT", "BINDER_FAILED") }
        }
    }

    private fun fail(result: MethodChannel.Result, code: String, message: String) {
        LogBuffer.record(code, code)
        mainHandler.post {
            runCatching { result.error(code, message, null) }
                .onFailure { LogBuffer.record("RESULT", "BINDER_FAILED") }
        }
    }

    private fun failureCode(error: Throwable): String = when (error) {
        is BridgeFailure -> error.code
        else -> error.javaClass.simpleName.orEmpty().uppercase().ifBlank { "OPERATION_FAILED" }
    }

    private fun actionMessage(action: String, error: Throwable): String = when (error) {
        is BridgeFailure -> error.message
            ?: "Unexpected error. Inspect the local diagnostic log in Settings."
        else -> "$action failed (${error.message ?: "unexpected error"}). Re-pick file, or inspect the local diagnostic log in Settings."
    }

    private fun displayName(uri: Uri): String {
        if (uri.scheme == "file") return File(uri.path.orEmpty()).name
        return runCatching {
            val projection = arrayOf(android.provider.OpenableColumns.DISPLAY_NAME)
            activity.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                val index = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                if (index >= 0 && cursor.moveToFirst()) cursor.getString(index).orEmpty() else ""
            }
        }.getOrNull().orEmpty()
    }

    private fun mimeType(uri: Uri): String? {
        if (uri.scheme == "file") return extensionMime(File(uri.path.orEmpty()).name)
        return runCatching { activity.contentResolver.getType(uri) }.getOrNull()
    }

    private fun titleFromName(name: String): String =
        name.substringBeforeLast('.').replace('_', ' ').trim().ifBlank { "Untitled" }

    /** D392: stable session identity for directory rows, which have no content hash. */
    private fun folderSessionKey(folderUri: Uri, treeGrant: String?): String =
        FolderIdentity.sessionKey(folderUri.toString(), treeGrant)

    private fun sha256(source: SeekableSource): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val size = source.size()
        var offset = 0L
        while (offset < size) {
            val length = minOf(CHUNK_SIZE.toLong(), size - offset).toInt()
            val bytes = source.read(offset, length)
            if (bytes.isEmpty()) break
            digest.update(bytes)
            offset += bytes.size
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun reqString(args: Map<*, *>?, key: String): String =
        args?.get(key)?.toString()
            ?: throw BridgeFailure("BAD_ARGUMENT", "Missing '$key'. Re-pick file or retry the action.")

    private fun optString(args: Map<*, *>?, key: String): String? = args?.get(key)?.toString()

    private fun reqInt(args: Map<*, *>?, key: String): Int =
        (args?.get(key) as? Number)?.toInt()
            ?: throw BridgeFailure("BAD_ARGUMENT", "Missing '$key'. Retry the page action.")

    private fun reqDouble(args: Map<*, *>?, key: String): Double =
        (args?.get(key) as? Number)?.toDouble()
            ?: throw BridgeFailure("BAD_ARGUMENT", "Missing '$key'. Retry the progress action.")

    private fun reqBoolean(args: Map<*, *>?, key: String): Boolean =
        args?.get(key) as? Boolean
            ?: throw BridgeFailure("BAD_ARGUMENT", "Missing or invalid '$key'. Retry the action.")

    /** D385/D389: keep inline Base64 page replies under 512 KiB raw and never Base64-decode
     * text/HTML payloads. Non-image pages return unchanged because their data is UTF-8.
     * [scale] is null for GET_PAGE (renderer default), or an explicit zoom scale. */
    private fun boundedPage(session: ActiveSession, index: Int, scale: Float?): RenderedPage {
        var page = if (scale == null) session.render(index) else session.renderAtScale(index, scale)
        if (page.kind != "image") return page
        var currentScale = scale ?: session.defaultRenderScale()
        var attempts = 1
        var rawBytes = Base64.decode(page.data, Base64.DEFAULT).size
        while (rawBytes > MAX_CHANNEL_RAW_BYTES && attempts < MAX_BOUNDED_RENDER_ATTEMPTS) {
            currentScale = (currentScale * 0.7f).coerceAtLeast(0.05f)
            page = session.renderAtScale(index, currentScale)
            if (page.kind != "image") return page
            rawBytes = Base64.decode(page.data, Base64.DEFAULT).size
            attempts++
        }
        if (rawBytes > MAX_CHANNEL_RAW_BYTES) {
            throw BridgeFailure(
                "PAYLOAD_TOO_LARGE",
                "This page is too large to display. Reduce zoom or reload the book.",
            )
        }
        return page
    }

    private fun pageToMap(page: RenderedPage, notice: String?): Map<String, Any?> = mapOf(
        LocusChannel.Result.KIND to page.kind,
        LocusChannel.Result.DATA to page.data,
        LocusChannel.Result.LOCATOR to page.locator,
        LocusChannel.Result.PROGRESS to page.progress,
        LocusChannel.Result.WIDTH to page.width,
        LocusChannel.Result.HEIGHT to page.height,
        LocusChannel.Result.CHAPTER to page.chapter,
        LocusChannel.Result.NOTICE to (page.notice ?: notice),
    )

    private class BridgeFailure(val code: String, message: String) : Exception(message)
}
