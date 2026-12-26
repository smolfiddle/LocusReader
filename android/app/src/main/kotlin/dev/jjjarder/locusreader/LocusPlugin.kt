package dev.jjjarder.locusreader

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.DocumentsContract
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import dev.jjjarder.locusreader.diagnostics.LogBuffer
import dev.jjjarder.locusreader.meta.BookRow
import dev.jjjarder.locusreader.meta.LibraryDb
import dev.jjjarder.locusreader.meta.OpenMeta
import dev.jjjarder.locusreader.render.ArchiveValidator
import dev.jjjarder.locusreader.render.EpubRenderer
import dev.jjjarder.locusreader.render.FormatDetector
import dev.jjjarder.locusreader.render.ImageFolderRenderer
import dev.jjjarder.locusreader.render.PageRenderer
import dev.jjjarder.locusreader.render.PdfiumBridge
import dev.jjjarder.locusreader.render.PdfiumSession
import dev.jjjarder.locusreader.render.RendererFactory
import dev.jjjarder.locusreader.render.RenderedPage
import dev.jjjarder.locusreader.session.ChunkResolver
import dev.jjjarder.locusreader.session.CleanupSweep
import dev.jjjarder.locusreader.session.SessionDb
import dev.jjjarder.locusreader.source.CacheLimitException
import dev.jjjarder.locusreader.source.OpenedSource
import dev.jjjarder.locusreader.source.SeekableSource
import dev.jjjarder.locusreader.source.SourceException
import dev.jjjarder.locusreader.source.SourceTier
import dev.jjjarder.locusreader.source.TierSelector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayInputStream
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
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
    private val transientGrants = HashSet<String>()
    private val epubViews = java.util.concurrent.ConcurrentHashMap<Int, EpubPlatformView>()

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
        if (removed > 0) LogBuffer.record("PIN_PRUNE", "count=$removed")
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
                locator?.toIntOrNull()?.coerceIn(0, (content.renderer.pageCount() - 1).coerceAtLeast(0)) ?: 0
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
            is SessionContent.FolderBased -> content.renderer.render(index)
        }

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
                        .onFailure { LogBuffer.record("CLOSE", "EPUB document close failed: ${it.message}") }
                    runCatching<Unit> { content.opened.source.close(); Unit }
                        .onFailure { LogBuffer.record("CLOSE", "Source close failed: ${it.message}") }
                }
                is SessionContent.FolderBased -> Unit
            }
        }
    }

    companion object {
        private const val REQ_PICK_FILE = 4101
        private const val REQ_TREE_GRANT = 4102
        // D36/D64: a user may browse SAF folders for several minutes before picking;
        // a 120 s timeout discards valid onActivityResult deliveries on slow devices.
        private const val ACTIVITY_RESULT_TIMEOUT_MS = 600_000L
        private const val CHUNK_SIZE = 1_048_576
        private const val VIRTUAL_HOST = "locus.invalid"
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
                plugin.EpubViewFactory(engine.dartExecutor.binaryMessenger),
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
            notifyIntentEvent("openBrowser", mapOf(LocusChannel.Arg.URI to uri.toString()))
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
            transientGrants.add(uri.toString())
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

    private fun hasReadPermission(uri: Uri): Boolean =
        activity.checkUriPermission(
            uri,
            Process.myPid(),
            Process.myUid(),
            Intent.FLAG_GRANT_READ_URI_PERMISSION,
        ) == PackageManager.PERMISSION_GRANTED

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
                        LogBuffer.record("TREE_GRANT", "Persisting read permission failed: ${it.message}")
                    }.isSuccess
                } else {
                    false
                }
                val grantSaved = if (permissionTaken && uri != null) {
                    val maskFlags = activity.intent.flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    if (maskFlags != 0) activity.revokeUriPermission(uri, maskFlags)
                    runCatching { library.pinGrant(uri.toString(), displayName(uri).ifBlank { "Pinned folder" }) }
                        .onFailure { LogBuffer.record("TREE_GRANT", "Persisting tree URI failed") }
                        .isSuccess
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
            .onFailure { LogBuffer.record("NOTIFY", "$method failed: ${it.message}") }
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
                openSource(uri, treeGrant, null)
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
                    session.render(index)
                } catch (error: Throwable) {
                    // D77/D84: abort with an action-oriented error so the displayed page and
                    // its progress stay intact; never synthesize a blank replacement page.
                    if (isCacheCap(error)) {
                        LogBuffer.record("CACHE_CAP", "Page $index beyond retained cache")
                        throw BridgeFailure("CACHE_CAP", BEYOND_CAP_NOTICE)
                    }
                    throw error
                }
                val affected = library.updateProgress(session.sessionId, page.progress, page.locator)
                if (affected != 1) LogBuffer.record("PROGRESS_WRITE", "affected=$affected")
                // D37/D68/D79: throttled async hash checkpoint on seekable page turns.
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
                mapOf(LocusChannel.Arg.VALUE to (library.stringSetting("reading_theme") ?: "dark"))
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
                mapOf("books" to library.recents().map { it.toMap() })
            }
            LocusChannel.Method.EXPORT_METADATA -> runAsync(result, "Export reading metadata") {
                mapOf("json" to library.exportJson())
            }
            LocusChannel.Method.CLEAR_RECENTS -> runAsync(result, "Clear recent books") {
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
                pageToMap(session.renderAtScale(index, scale), session.notice)
            }
            LocusChannel.Method.EPUB_APPEND -> {
                val viewId = reqInt(args, LocusChannel.Arg.VIEW_ID)
                val html = reqString(args, "html")
                val view = epubViews[viewId]
                if (view == null) {
                    fail(result, "VIEW_CLOSED", "Re-pick file to continue reading.")
                } else {
                    view.appendHtml(html)
                    reply(result, mapOf("ok" to true))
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
                    library.listPins().map { (uri, label) ->
                        mapOf("uri" to uri, "label" to label)
                    }
                }.getOrDefault(emptyList())),
            )
            LocusChannel.Method.BROWSER_CHILDREN -> runAsync(result, "Browse this folder") {
                val uri = Uri.parse(reqString(args, LocusChannel.Arg.URI))
                mapOf("children" to enumerateBrowserChildren(uri))
            }
            LocusChannel.Method.PIN_TREE -> runAsync(result, "Pin this folder") {
                val uri = Uri.parse(reqString(args, LocusChannel.Arg.URI))
                mapOf("pinned" to pinTreeUri(uri))
            }
            LocusChannel.Method.UNPIN_TREE -> {
                val uri = reqString(args, LocusChannel.Arg.URI)
                activity.revokeUriPermission(Uri.parse(uri), Intent.FLAG_GRANT_READ_URI_PERMISSION)
                library.unpinGrant(uri)
                reply(result, mapOf("pinned" to false))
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

    /** D180/D193/D222: bounded in-memory cover decode over a short-lived "r"-only source. */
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
        } finally {
            runCatching { opened.source.close() }
        }
    }

    private fun imageFolderCover(uri: Uri): Map<String, Any?>? {
        val grant = coveringTreeGrant(uri, uri.toString()) ?: return null
        val renderer = ImageFolderRenderer(enumerateChildren(grant), activity.contentResolver)
        val page = renderer.cover() ?: return null
        return mapOf(
            LocusChannel.Result.DATA to page.data,
            LocusChannel.Result.WIDTH to page.width,
            LocusChannel.Result.HEIGHT to page.height,
        )
    }

    /** D219/D222: SAF-only enumeration of a granted tree subtree, metadata only. */
    private fun enumerateBrowserChildren(uri: Uri): List<Map<String, Any?>> {
        if (uri.scheme != CONTENT_SCHEME || !DocumentsContract.isTreeUri(uri)) {
            throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
        }
        checkReadPermission(uri)
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
            uri,
            DocumentsContract.getTreeDocumentId(uri),
        )
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val enabled = library.enabledFormats().toSet()
        val out = ArrayList<Map<String, Any?>>()
        activity.contentResolver.query(childrenUri, projection, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val docId = c.getString(0) ?: continue
                val name = c.getString(1) ?: ""
                val mime = c.getString(2) ?: ""
                val size = if (c.isNull(3)) 0L else c.getLong(3)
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
                        "isDir" to isDir,
                        "enabled" to (format == "image_folder" || format in enabled),
                        "format" to format,
                    ),
                )
            }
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
                    setOf("jpg", "jpeg", "png", "webp", "gif", "bmp")
                ) return true
            }
            false
        } ?: false
    }

    /** D179/D222: verify read permission; take read-only persistable permission atomically. */
    private fun pinTreeUri(uri: Uri): Boolean {
        if (uri.scheme != CONTENT_SCHEME || !DocumentsContract.isTreeUri(uri)) {
            throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
        }
        checkReadPermission(uri)
        val flags = activity.intent.flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        if (flags != 0) {
            activity.revokeUriPermission(uri, Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        val taken = runCatching {
            activity.contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )
        }.isSuccess
        if (!taken) throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
        val label = displayName(uri).ifBlank { "Pinned folder" }
        library.pinGrant(uri.toString(), label)
        return true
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
            val doc = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull() ?: continue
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
    ): Map<String, Any?> {
        // D191/D222: grantability precedes format detection; stored format precedes sniffing.
        if (!hasReadPermission(uri)) {
            throw BridgeFailure("GRANT_MISSING", grantMissingMessage())
        }
        val name = displayName(uri)
        val mime = mimeType(uri)
        val storedFormat = library.formatForUri(uri.toString())
        val sniffFormat = runCatching {
            val probe = TierSelector.select(
                uri,
                coveringTreeGrant(uri, library.listPins().firstOrNull()?.first),
                activity.contentResolver,
                library.getCacheCapMb() * 1024L * 1024L,
            )
            try {
                FormatDetector.detect(mime, name, storedFormat, probe.source)
            } finally {
                probe.source.close()
            }
        }.getOrNull()
        val format = sniffFormat ?: FormatDetector.detect(mime, name, storedFormat, null)
        if (format == "unsupported" || !formatEnabled(format, mime, name)) {
            throw BridgeFailure("UNSUPPORTED_FORMAT", unsupportedFormatMessage())
        }
        val sessionUuid = preferredSessionUuid?.takeIf { it.isNotBlank() } ?: UUID.randomUUID().toString()
        val capBytes = library.getCacheCapMb() * 1024L * 1024L
        val effectiveGrant = treeGrant ?: library.listPins().firstOrNull()?.first
        val applicableGrant = coveringTreeGrant(uri, effectiveGrant)
        val fileContent: SessionContent.FileBased?
        val cacheSessionId: String?
        val meta: OpenMeta
        val tierName: String

        if (format == "image_folder") {
            // D45/D64: image folders are enumerated in place under a persistable tree grant.
            val rootUri = applicableGrant
                ?: throw BridgeFailure("GRANT_MISSING", "Folder access is not granted. Open Settings → SD card access to grant this folder.")
            val children = enumerateChildren(rootUri)
            fileContent = null
            cacheSessionId = null
            tierName = SourceTier.PERSISTENT.name
            val rootId = runCatching { DocumentsContract.getTreeDocumentId(rootUri) }.getOrNull()
            meta = OpenMeta(
                sessionUuid = sessionUuid,
                lastUri = uri.toString(),
                authority = uri.authority.orEmpty(),
                displayName = name.ifBlank { rootId ?: "Image folder" },
                folderGrant = rootUri.toString(),
                providerRoot = rootId,
                size = null,
                mtime = null,
            )
            val activeFolder = ActiveSession(
                sessionId = sessionUuid,
                content = SessionContent.FolderBased(ImageFolderRenderer(children, activity.contentResolver)),
                format = format,
                cacheSessionId = null,
                notice = null,
            )
            return finishOpen(activeFolder, meta, format, tierName, null, preferredSessionUuid, migrateFromHash)
        } else {
            // D73/D32/D61: tier is chosen once by TierSelector; all parsers see only SeekableSource.
            val sourceOpened = TierSelector.select(uri, applicableGrant, activity.contentResolver, capBytes)
            try {
                // D65/D33: validate archives before any metadata write; rejection leaves no books row.
                if (format in ARCHIVE_FORMATS) {
                    ArchiveValidator.validate(sourceOpened.source, format)
                }
                val concrete = RendererFactory.forFormat(format)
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
                    .onFailure { LogBuffer.record("OPEN", "Failed to close rejected source: ${it.message}") }
                throw error
            }
        }

        val pdfSession = if (format == "pdf" && fileContent is SessionContent.FileBased) {
            runCatching { PdfiumBridge.open(fileContent.opened.source, sessionUuid) }.getOrNull()
        } else {
            null
        }
        val active = ActiveSession(
            sessionId = sessionUuid,
            content = fileContent!!,
            format = format,
            cacheSessionId = cacheSessionId,
            notice = if ((fileContent.opened.source as? ChunkResolver)?.capReached?.get() == true) BOUNDED_CACHE_NOTICE else null,
            pdfSession = pdfSession,
        )
        return finishOpen(active, meta, format, tierName, fileContent.opened, preferredSessionUuid, migrateFromHash)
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
                preferredSessionUuid != null -> fullContentHash(fileOpened)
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
            )
            if (saved.sessionUuid != active.sessionId) {
                active.pdfSession?.migrateAlias(active.sessionId, saved.sessionUuid)
            }
            val finalSession = active.copy(sessionId = saved.sessionUuid)
            synchronized(sessions) { sessions[saved.sessionUuid] = finalSession }
            when {
                fileOpened == null -> Unit
                fileOpened.tier == SourceTier.CHUNKED -> watchTier3Hash(finalSession)
                knownHash == null -> hashWatcher.execute {
                    runCatching { sha256(fileOpened.source) }
                        .onSuccess { hash -> backfill(saved.sessionUuid, hash) }
                        .onFailure { LogBuffer.record("HASH", "Hash failed: ${it.message}") }
                }
                saved.id == null -> backfill(saved.sessionUuid, knownHash)
            }
            if (fileOpened != null && fileOpened.tier != SourceTier.CHUNKED) {
                // D37/D68/D79: throttled async hash checkpoint on seekable open.
                checkExternalEdit(saved.sessionUuid)
            }
            // D8: first successful open permanently dismisses the one-time banner.
            runCatching { library.setBannerDismissed() }
                .onFailure { LogBuffer.record("BANNER", "Banner dismissal failed: ${it.message}") }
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
        return mapOf(
            LocusChannel.Result.SESSION_ID to row.sessionUuid,
            LocusChannel.Result.SESSION_UUID to row.sessionUuid,
            LocusChannel.Result.TIER to tierName,
            LocusChannel.Result.FORMAT to row.format,
            LocusChannel.Result.TITLE to row.title,
            LocusChannel.Result.PAGE_COUNT to count,
            LocusChannel.Result.SIZE to (row.size ?: 0L),
            LocusChannel.Result.HASH to row.id,
            LocusChannel.Result.PROGRESS to (startPage?.progress ?: row.progress),
            LocusChannel.Result.LOCATOR to (startPage?.locator ?: row.locator),
            LocusChannel.Arg.PAGE_INDEX to (startIndex ?: 0),
            LocusChannel.Result.NOTICE to session.notice,
        )
    }

    private fun enumerateChildren(treeUri: Uri): List<Uri> {
        val rootId = DocumentsContract.getTreeDocumentId(treeUri)
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, rootId)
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
        val candidates = library.findRePickCandidates(
            newUri.authority.orEmpty(), name, probeSize, probeMtime,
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
        // S4-04: revoke one-off read grants on close, leaving persisted pins intact.
        for (uriString in transientGrants.toList()) {
            runCatching {
                activity.revokeUriPermission(
                    Uri.parse(uriString),
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            }
            transientGrants.remove(uriString)
        }
        val resolved = resolveSessionId(sessionId)
        cancelWatchers(sessionId)
        cancelWatchers(resolved)
        val session = synchronized(sessions) { sessions.remove(resolved) }
            ?: throw BridgeFailure("SESSION_CLOSED", "This book is already closed. Re-pick file to open it again.")
        synchronized(sessionAliases) { sessionAliases.entries.removeAll { it.value == resolved } }
        session.close()
        session.cacheSessionId?.let { cacheId ->
            // D11: explicit delete on close is the primary of three session.db cleanup triggers.
            runCatching { SessionDb(activity, cacheId).delete() }
                .onFailure { LogBuffer.record("CLOSE", "session.db delete failed: ${it.message}") }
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
                .onFailure { LogBuffer.record("RESULT", it.message.orEmpty()) }
        }
    }

    private fun fail(result: MethodChannel.Result, code: String, message: String) {
        LogBuffer.record(code, message)
        mainHandler.post {
            runCatching { result.error(code, message, null) }
                .onFailure { LogBuffer.record("RESULT", it.message.orEmpty()) }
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

    private fun displayName(uri: Uri): String = runCatching {
        val projection = arrayOf(android.provider.OpenableColumns.DISPLAY_NAME)
        activity.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
            val index = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
            if (index >= 0 && cursor.moveToFirst()) cursor.getString(index).orEmpty() else ""
        }
    }.getOrNull().orEmpty()

    private fun mimeType(uri: Uri): String? = runCatching { activity.contentResolver.getType(uri) }.getOrNull()

    private fun titleFromName(name: String): String =
        name.substringBeforeLast('.').replace('_', ' ').trim().ifBlank { "Untitled" }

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

    private inner class EpubViewFactory(private val messenger: BinaryMessenger) :
        PlatformViewFactory(StandardMessageCodec.INSTANCE) {
        override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
            val params = args as? Map<*, *>
            return EpubPlatformView(context, messenger, viewId, params)
        }
    }

    /**
     * D18: EPUB XHTML/CSS is served from the active EpubRenderer virtual asset loader
     * over SeekableSource; no on-disk extracted copy is ever produced.
     */
    private inner class EpubPlatformView(
        private val context: Context,
        messenger: BinaryMessenger,
        private val viewId: Int,
        params: Map<*, *>?,
    ) : PlatformView {
        private val sessionId = params?.get(LocusChannel.Arg.SESSION_ID)?.toString()
        private val uri = params?.get(LocusChannel.Arg.URI)?.toString()
        private val webView = WebView(context)
        private val viewChannel = MethodChannel(messenger, "locus/epubView/$viewId")
        // VC-01/VC-02/AC-172: use the selected reading theme and adjustable serif size,
        // never the OS night mode.
        private val readingTheme = params?.get("readingTheme")?.toString() ?: "dark"
        private val fontPx = ((params?.get("fontSize") as? Number)?.toFloat() ?: 16f) *
            ((params?.get("textScale") as? Number)?.toFloat() ?: 1f)
        private val bgCss = when (readingTheme) {
            "light" -> "#F5F7FA"
            "sepia" -> "#F3E7D1"
            else -> "#161514"
        }
        private val fgCss = when (readingTheme) {
            "light" -> "#23221E"
            "sepia" -> "#3A2A18"
            else -> "#ECEAE4"
        }
        private var touchStartX = 0f
        private var touchStartY = 0f
        private var spineOrdinal = 0
        private var chapterBaseHref = ""
        private var currentCfi = ""

        private inner class EpubJsBridge {
            @android.webkit.JavascriptInterface
            fun onScroll(fraction: Double) {
                if (!isTrustedOrigin()) return
                val safe = fraction.coerceIn(0.0, 1.0)
                val fileContent = activeFileContent()
                val cfi = runCatching {
                    fileContent?.epub?.cfiAtScroll(fileContent.opened.source, spineOrdinal, safe)
                }.getOrNull().orEmpty()
                currentCfi = cfi
                emitEpubEvent("scroll", mapOf("fraction" to safe, "cfi" to cfi))
            }

            @android.webkit.JavascriptInterface
            fun onSpineEnd() {
                if (!isTrustedOrigin()) return
                emitEpubEvent("spineEnd", mapOf("cfi" to currentCfi))
            }
        }

        private fun activeFileContent(): SessionContent.FileBased? =
            (sessionId?.let { synchronized(sessions) { sessions[resolveSessionId(it)] } }
                ?: synchronized(sessions) { sessions.values.firstOrNull {
                    (it.content as? SessionContent.FileBased)?.uri?.toString() == uri
                } })?.content as? SessionContent.FileBased

        private fun isTrustedOrigin(): Boolean =
            webView.url?.startsWith("https://$VIRTUAL_HOST/") == true

        private fun emitEpubEvent(event: String, payload: Map<String, Any?>) {
            val args = mapOf(
                LocusChannel.Arg.VIEW_ID to viewId,
                LocusChannel.Arg.EVENT to event,
                LocusChannel.Arg.PAYLOAD to payload,
            )
            // AUD-17: single canonical route on the per-view channel.
            runCatching { viewChannel.invokeMethod(LocusChannel.Method.EPUB_EVENT, args) }
        }

        init {
            epubViews[viewId] = this
            webView.setBackgroundColor(android.graphics.Color.parseColor(bgCss))
            WebView.setWebContentsDebuggingEnabled(false)
            webView.settings.apply {
                javaScriptEnabled = true
                allowFileAccess = false
                allowContentAccess = false
                domStorageEnabled = false
                blockNetworkLoads = true
                cacheMode = WebSettings.LOAD_NO_CACHE
            }
            webView.addJavascriptInterface(EpubJsBridge(), "LocusEpubBridge")
            webView.setOnTouchListener { _, event ->
                when (event.actionMasked) {
                    android.view.MotionEvent.ACTION_DOWN -> {
                        touchStartX = event.x
                        touchStartY = event.y
                    }
                    android.view.MotionEvent.ACTION_UP -> {
                        val w = webView.width.coerceAtLeast(1)
                        val h = webView.height.coerceAtLeast(1)
                        val insideCenter = event.x in (w * 0.28f)..(w * 0.72f) &&
                            event.y in (h * 0.28f)..(h * 0.72f)
                        val still = kotlin.math.abs(event.x - touchStartX) < 12f &&
                            kotlin.math.abs(event.y - touchStartY) < 12f
                        if (insideCenter && still) emitEpubEvent("centerTap", emptyMap())
                    }
                }
                false
            }
            webView.webViewClient = object : WebViewClient() {
                override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                    val url = request.url
                    if (url.host != VIRTUAL_HOST) return null
                    val path = url.path?.removePrefix("/")?.trim('/') ?: return null
                    return virtualAsset(path)
                }
            }
            viewChannel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "loadHtml" -> {
                        val html = call.argument<String>("html")
                        spineOrdinal = call.argument<Int>("index") ?: 0
                        val fileContent = activeFileContent()
                        chapterBaseHref = runCatching {
                            val abs = fileContent?.epub?.baseUrl(spineOrdinal).orEmpty()
                            abs.substringAfter("/epub/").substringBeforeLast('/')
                        }.getOrDefault("").trim('/')
                        if (html != null) {
                            val themed = themeHtml(html, spineOrdinal, chapterBaseHref)
                            mainHandler.post {
                                val base = if (chapterBaseHref.isEmpty()) "https://$VIRTUAL_HOST/"
                                else "https://$VIRTUAL_HOST/$chapterBaseHref/"
                                webView.loadDataWithBaseURL(base, themed, "text/html", "UTF-8", null)
                            }
                            result.success(null)
                        } else {
                            result.error("BAD_ARGUMENT", "Missing 'html' for the EPUB view.", null)
                        }
                    }
                    "loadAsset" -> {
                        val path = call.argument<String>("path")
                        if (path != null) {
                            mainHandler.post { webView.loadUrl("https://$VIRTUAL_HOST/$path") }
                            result.success(null)
                        } else {
                            result.error("BAD_ARGUMENT", "Missing 'path' for the EPUB view.", null)
                        }
                    }
                    LocusChannel.Method.EPUB_APPEND -> {
                        val html = call.argument<String>("html")
                        if (html != null && isTrustedOrigin()) {
                            val nextOrdinal = spineOrdinal + 1
                            val escaped = org.json.JSONObject.quote(themeHtml(html, nextOrdinal, chapterBaseHref))
                            mainHandler.post {
                                webView.evaluateJavascript(
                                    "document.body.insertAdjacentHTML('beforeend', $escaped);" +
                                        "window.dispatchEvent(new Event('scroll'));",
                                    null,
                                )
                            }
                            spineOrdinal = nextOrdinal
                            result.success(mapOf("ok" to true))
                        } else {
                            result.error("BAD_ARGUMENT", "Missing append payload.", null)
                        }
                    }
                    LocusChannel.Method.EPUB_JUMP_CFI -> {
                        val cfi = call.argument<String>(LocusChannel.Arg.CFI).orEmpty()
                        if (isTrustedOrigin()) {
                            jumpToCfi(cfi)
                            result.success(mapOf("ok" to true))
                        } else {
                            result.error("GRANT_MISSING", "EPUB view is not active.", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }

        /** AUD-01: entry point for the locus/bridge EPUB_APPEND route. */
        fun appendHtml(html: String) {
            if (!isTrustedOrigin()) return
            val nextOrdinal = spineOrdinal + 1
            val escaped = org.json.JSONObject.quote(themeHtml(html, nextOrdinal, chapterBaseHref))
            mainHandler.post {
                webView.evaluateJavascript(
                    "document.body.insertAdjacentHTML('beforeend', $escaped);" +
                        "window.dispatchEvent(new Event('scroll'));",
                    null,
                )
            }
            spineOrdinal = nextOrdinal
        }

        /** AUD-03: decode fine CFI via EpubRenderer and scroll to the chapter plus intra fraction. */
        fun jumpToCfi(cfi: String) {
            val fileContent = activeFileContent()
            val decoded = runCatching {
                fileContent?.epub?.scrollForCfi(fileContent.opened.source, cfi)
            }.getOrNull() ?: (0 to parseCfiFraction(cfi))
            val (ordinal, fraction) = decoded
            val safe = fraction.coerceIn(0.0, 1.0)
            mainHandler.post {
                webView.evaluateJavascript(
                    "(function(){var el=document.querySelector('section[data-spine=\"$ordinal\"]');" +
                        "if(!el){window.scrollTo(0,(document.body.scrollHeight-window.innerHeight)*$safe);return;}" +
                        "var top=el.getBoundingClientRect().top+window.scrollY;" +
                        "var h=Math.max(1,el.offsetHeight-window.innerHeight);" +
                        "window.scrollTo(0,top+h*$safe);})();",
                    null,
                )
            }
        }

        private fun parseCfiFraction(cfi: String): Double {
            val match = Regex("""f(\d+)""").find(cfi) ?: return 0.0
            return (match.groupValues[1].toDoubleOrNull() ?: 0.0).coerceIn(0.0, 10000.0) / 10000.0
        }

        /** AUD-11: anchor relative hrefs with a per-spine <base> and mark chapter sections. */
        private fun themeHtml(html: String, ordinal: Int, baseHref: String): String {
            val baseTag = if (baseHref.isEmpty()) "" else "<base href=\"https://$VIRTUAL_HOST/$baseHref/\">"
            val css = baseTag + "<style>html,body{background:$bgCss;color:$fgCss;" +
                "font-family:Georgia,'Noto Serif',serif;font-size:${fontPx}px;line-height:1.55;}" +
                "img{max-width:100%;height:auto;}</style>"
            val bridge = "<script>(function(){" +
                "var last=-1;window.addEventListener('scroll',function(){" +
                "var f=Math.min(1,Math.max(0,window.scrollY/Math.max(1,document.body.scrollHeight-window.innerHeight)));" +
                "if(Math.abs(f-last)>0.01){last=f;LocusEpubBridge.onScroll(f);}" +
                "if(window.scrollY+window.innerHeight>=document.body.scrollHeight-8)LocusEpubBridge.onSpineEnd();" +
                "});})();</script>"
            val section = "<section data-spine=\"$ordinal\">$html</section>"
            return if (section.contains("</head>", ignoreCase = true)) {
                section.replace("</head>", "$css$bridge</head>", ignoreCase = true)
            } else {
                css + bridge + section
            }
        }

        override fun getView(): WebView = webView

        override fun dispose() {
            epubViews.remove(viewId)
            viewChannel.setMethodCallHandler(null)
            mainHandler.post {
                // S4-01: clear caches and delete all WebView-created directories on close.
                runCatching { webView.clearCache(true) }
                webView.destroy()
                val dirs = listOf(
                    java.io.File(context.applicationInfo.dataDir, "app_webview"),
                    java.io.File(context.cacheDir, "WebView"),
                    java.io.File(context.cacheDir, "app_webview"),
                    java.io.File(context.codeCacheDir, "WebView"),
                )
                for (dir in dirs) runCatching { dir.deleteRecursively() }
            }
        }

        private fun virtualAsset(path: String): WebResourceResponse? {
            val session = synchronized(sessions) {
                sessionId?.let { sessions[resolveSessionId(it)] }
                    ?: sessions.values.firstOrNull {
                        (it.content as? SessionContent.FileBased)?.uri?.toString() == uri
                    }
            }
            val fileContent = session?.content as? SessionContent.FileBased ?: return null
            val epub = fileContent.epub ?: return null
            return runCatching {
                val (mime, bytes) = epub.readAsset(spineOrdinal, path)
                val resolvedMime = mime.ifBlank { mimeForAsset(path) }
                val encoding = if (resolvedMime.startsWith("text/") ||
                    resolvedMime.contains("xml") || resolvedMime.contains("javascript")
                ) "UTF-8" else null
                WebResourceResponse(resolvedMime, encoding, ByteArrayInputStream(bytes))
                    .apply {
                        setStatusCodeAndReasonPhrase(200, "OK")
                        responseHeaders = mapOf("Cache-Control" to "no-store")
                    }
            }.onFailure { LogBuffer.record("EPUB_VIEW", "ASSET_FAILED") }.getOrNull()
        }
    }
}
