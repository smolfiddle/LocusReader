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
 * D15/D32/D58: single MethodChannel glue between Flutter UI and the read-only
 * Kotlin source, session, metadata and rendering layers. No book bytes are ever
 * written outside session.db (D2/D55); no source is opened with a write mode (D32).
 */
class LocusPlugin(private val activity: Activity) {
    private val library = LibraryDb(activity)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker: ExecutorService = Executors.newFixedThreadPool(2) { runnable ->
        Thread(runnable, "locus-plugin-worker").apply { isDaemon = true }
    }
    private val hashWatcher: ExecutorService = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "locus-hash-watcher").apply { isDaemon = true }
    }
    private val watcherGeneration = AtomicLong(0L)
    private val sessions = HashMap<String, ActiveSession>()
    private val sessionAliases = HashMap<String, String>()
    private var channel: MethodChannel? = null
    private var pendingPicker: MethodChannel.Result? = null
    private var pendingGrant: MethodChannel.Result? = null
    private var pendingIntentOpen: Map<String, Any?>? = null
    private var pendingIntentUri: String? = null
    private var intentChannel: MethodChannel? = null

    init {
        // D61/D73: supply Context for persistent tree grant checks and Tier 3 session creation.
        TierSelector.install(activity.applicationContext)
        // D11/D66: stale session_*.db files from a crashed process are removed on start.
        runCatching { CleanupSweep.sweep(activity) }
            .onFailure { LogBuffer.record("CLEANUP", "Stale session sweep failed: ${it.message}") }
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
    ) {
        fun pageCount(): Int = when (content) {
            is SessionContent.FileBased -> content.renderer.pageCount(content.opened.source)
            is SessionContent.FolderBased -> content.renderer.pageCount()
        }

        fun render(index: Int): RenderedPage = when (content) {
            is SessionContent.FileBased -> content.renderer.render(content.opened.source, index)
            is SessionContent.FolderBased -> content.renderer.render(index)
        }

        fun toc(): List<Pair<String, String>> = when (content) {
            is SessionContent.FileBased -> content.renderer.toc(content.opened.source)
            is SessionContent.FolderBased -> content.renderer.toc()
        }

        fun close() {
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
        private const val ACTIVITY_RESULT_TIMEOUT_MS = 120_000L
        private const val CHUNK_SIZE = 1_048_576
        private const val VIRTUAL_HOST = "locus.invalid"
        private const val CONTENT_SCHEME = "content"
        private val ARCHIVE_FORMATS = setOf("cbz", "cbr", "epub")
        private const val BOUNDED_CACHE_NOTICE =
            "Bounded cache reached: pages past the cache cap are unavailable. Raise the cache cap in Settings."
        private const val BEYOND_CAP_NOTICE =
            "Page beyond cache cap. Raise the cache cap in Settings, or re-pick a smaller file."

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

        /** D15: harness calls this from MainActivity.configureFlutterEngine. */
        fun register(engine: FlutterEngine, activity: FlutterActivity): LocusPlugin {
            val plugin = LocusPlugin(activity)
            plugin.channel = MethodChannel(engine.dartExecutor.binaryMessenger, LocusChannel.NAME)
            plugin.channel?.setMethodCallHandler(plugin::onMethodCall)
            // D8: separate intent channel consumed by lib/app.dart LocusIntentListener.
            plugin.intentChannel = MethodChannel(engine.dartExecutor.binaryMessenger, "locus/intents")
            plugin.intentChannel?.setMethodCallHandler { call, result ->
                if (call.method == "initialIntent") {
                    val pending = plugin.consumePendingIntentOpen()
                    val uri = plugin.pendingIntentUri
                    plugin.pendingIntentUri = null
                    result.success(pending?.plus(LocusChannel.Arg.URI to uri))
                } else {
                    result.notImplemented()
                }
            }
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

    /** D8/D58: VIEW intent carrying a content:// URI opens directly into the Reader. */
    fun handleIntent(intent: Intent) {
        if (intent.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        if (uri.scheme != CONTENT_SCHEME) return
        val mime = intent.type
        val name = displayName(uri)
        val format = runCatching { FormatDetector.detect(mime, name) }.getOrNull()
        if (format == null || format == "unsupported" || !formatEnabled(format, mime, name)) {
            val message = unsupportedFormatMessage()
            LogBuffer.record("INTENT", "$message mime=$mime name=$name")
            notifyDart("onIntentRejected", mapOf(LocusChannel.Result.ERROR to message, LocusChannel.Arg.URI to uri.toString()))
            return
        }
        worker.execute {
            runCatching { openSource(uri, null, null) }.fold(
                onSuccess = { map ->
                    mainHandler.post {
                        pendingIntentOpen = map
                        pendingIntentUri = uri.toString()
                        notifyIntent("openUri", map + (LocusChannel.Arg.URI to uri.toString()))
                    }
                },
                onFailure = { error ->
                    val message = actionMessage("Open this file", error)
                    LogBuffer.record("INTENT", message)
                    mainHandler.post {
                        notifyDart("onIntentError", mapOf(LocusChannel.Result.ERROR to message))
                    }
                },
            )
        }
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
                if (uri != null && data != null) {
                    // D32/D59/D64: read-only persistable permission; no write path is ever taken.
                    val flags = data.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION
                    runCatching {
                        if (flags != 0) activity.contentResolver.takePersistableUriPermission(uri, flags)
                    }.onFailure {
                        LogBuffer.record("TREE_GRANT", "Persisting read permission failed: ${it.message}")
                    }
                    runCatching { library.setFolderGrant(uri.toString()) }
                        .onFailure { LogBuffer.record("TREE_GRANT", "Persisting tree URI failed: ${it.message}") }
                }
                pendingGrant?.let { result ->
                    pendingGrant = null
                    reply(result, mapOf("treeGrant" to (uri?.toString() ?: library.getFolderGrant())))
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

    private fun notifyIntent(method: String, arguments: Map<String, Any?>) {
        val active = intentChannel ?: return
        runCatching { active.invokeMethod(method, arguments) }
            .onFailure { LogBuffer.record("NOTIFY", "$method failed: ${it.message}") }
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
                val index = reqInt(args, LocusChannel.Arg.PAGE_INDEX)
                val attempt = runCatching { session.render(index) }
                val capAborted = attempt.isFailure && isCacheCap(attempt.exceptionOrNull()!!)
                val page = attempt.getOrElse { error ->
                    if (!capAborted) throw error
                    session.notice = BEYOND_CAP_NOTICE
                    LogBuffer.record("CACHE_CAP", "Page $index beyond retained cache")
                    RenderedPage("text", "", 0, 0, index.toString(), 0.0, notice = BEYOND_CAP_NOTICE)
                }
                // D7/D22/D84: a cap-aborted page turn never clobbers the displayed page's progress.
                if (!capAborted) {
                    library.updateProgress(session.sessionId, page.progress, page.locator)
                }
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
                library.updateProgress(
                    session.sessionId,
                    reqDouble(args, LocusChannel.Arg.PROGRESS),
                    reqString(args, LocusChannel.Arg.LOCATOR),
                )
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
                repick(sessionUuid, newUri)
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
            else -> fail(result, "UNIMPLEMENTED", "Unsupported action '$call.method'. Use the in-app recovery action.")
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

    private fun startPickFile(result: MethodChannel.Result) {
        pendingPicker = result
        val timeout = Runnable {
            pendingPicker?.let {
                pendingPicker = null
                fail(it, "PICKER_TIMEOUT", "File selection did not return. Tap 'Pick a file' to try again.")
            }
        }
        mainHandler.postDelayed(timeout, ACTIVITY_RESULT_TIMEOUT_MS)
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            type = "*/*"
            addCategory(Intent.CATEGORY_OPENABLE)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        runCatching { activity.startActivityForResult(intent, REQ_PICK_FILE) }.onFailure {
            mainHandler.removeCallbacks(timeout)
            pendingPicker = null
            fail(result, "PICKER_UNAVAILABLE", "File selection could not open. Tap 'Pick a file' to try again.")
        }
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

    /**
     * D73/D61: a tree grant is passed to TierSelector only when it is held and covers the child,
     * so a stale grant never turns a valid Tier 1 open into a rejected Tier 2 open.
     */
    private fun coveringTreeGrant(uri: Uri, explicit: String?): Uri? {
        val candidates = listOfNotNull(explicit, library.getFolderGrant())
        for (candidate in candidates) {
            val grantUri = runCatching { Uri.parse(candidate) }.getOrNull() ?: continue
            if (grantUri.authority != uri.authority) continue
            val root = runCatching { DocumentsContract.getTreeDocumentId(grantUri) }.getOrNull() ?: continue
            val doc = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull() ?: continue
            if (doc == root || doc.startsWith("$root/")) {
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
    ): Map<String, Any?> {
        val name = displayName(uri)
        val mime = mimeType(uri)
        val format = FormatDetector.detect(mime, name)
        if (format == "unsupported" || !formatEnabled(format, mime, name)) {
            throw BridgeFailure("UNSUPPORTED_FORMAT", unsupportedFormatMessage())
        }
        val sessionUuid = preferredSessionUuid?.takeIf { it.isNotBlank() } ?: UUID.randomUUID().toString()
        val effectiveGrant = treeGrant ?: library.getFolderGrant()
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
            return finishOpen(activeFolder, meta, format, tierName, null, preferredSessionUuid)
        } else {
            // D73/D32/D61: tier is chosen once by TierSelector; all parsers see only SeekableSource.
            val sourceOpened = TierSelector.select(uri, applicableGrant, activity.contentResolver)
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
        }

        val active = ActiveSession(
            sessionId = sessionUuid,
            content = fileContent!!,
            format = format,
            cacheSessionId = cacheSessionId,
            notice = if ((fileContent.opened.source as? ChunkResolver)?.capReached?.get() == true) BOUNDED_CACHE_NOTICE else null,
        )
        return finishOpen(active, meta, format, tierName, fileContent.opened, preferredSessionUuid)
    }

    private fun finishOpen(
        active: ActiveSession,
        meta: OpenMeta,
        format: String,
        tierName: String,
        opened: OpenedSource?,
        preferredSessionUuid: String?,
    ): Map<String, Any?> {
        try {
            val fileOpened = opened
            // D13/D65: hash synchronously only for re-pick/reload; fresh opens hash asynchronously (PT-1).
            val knownHash = fileOpened?.hashOrNull()
                ?: if (preferredSessionUuid != null && fileOpened != null) {
                    runCatching { sha256(fileOpened.source) }.getOrNull()
                } else {
                    null
                }
            val saved = library.recordOpen(meta, format, titleFromName(meta.displayName), knownHash)
            val finalSession = active.copy(sessionId = saved.sessionUuid)
            synchronized(sessions) { sessions[saved.sessionUuid] = finalSession }
            when {
                fileOpened == null -> Unit
                fileOpened.tier == SourceTier.CHUNKED -> watchTier3Hash(finalSession)
                knownHash == null -> worker.execute {
                    runCatching { sha256(fileOpened.source) }
                        .onSuccess { hash -> backfill(saved.sessionUuid, hash) }
                        .onFailure { LogBuffer.record("HASH", "Hash failed: ${it.message}") }
                }
                saved.id == null -> backfill(saved.sessionUuid, knownHash)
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

    private fun OpenedSource.hashOrNull(): String? =
        (source as? ChunkResolver)?.writer?.hashHex?.get()

    private fun watchTier3Hash(session: ActiveSession) {
        val generation = watcherGeneration.get()
        hashWatcher.execute {
            val resolver = (session.content as? SessionContent.FileBased)?.opened?.source as? ChunkResolver ?: return@execute
            try {
                while (generation == watcherGeneration.get() &&
                    !resolver.writer.eof.get() &&
                    resolver.writer.failure.get() == null &&
                    synchronized(sessions) { sessions.containsKey(session.sessionId) }
                ) {
                    Thread.sleep(200L)
                }
                val hash = resolver.writer.hashHex.get()
                if (generation == watcherGeneration.get() && hash != null) {
                    backfill(session.sessionId, hash)
                }
            } catch (e: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        }
    }

    /** D75/D88: absorb duplicate hash rows and keep Dart's sessionId working via an alias. */
    private fun backfill(sessionId: String, hash: String) {
        val merged = runCatching { library.backfillHash(sessionId, hash) }.getOrNull() ?: return
        if (merged.sessionUuid == sessionId) return
        synchronized(sessions) {
            val active = sessions.remove(sessionId)
            if (active != null) {
                sessions[merged.sessionUuid] = active.copy(sessionId = merged.sessionUuid)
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
        return mapOf(
            LocusChannel.Result.SESSION_ID to row.sessionUuid,
            LocusChannel.Result.SESSION_UUID to row.sessionUuid,
            LocusChannel.Result.TIER to tierName,
            LocusChannel.Result.FORMAT to row.format,
            LocusChannel.Result.TITLE to row.title,
            LocusChannel.Result.PAGE_COUNT to count,
            LocusChannel.Result.SIZE to (row.size ?: 0L),
            LocusChannel.Result.HASH to row.id,
            LocusChannel.Result.PROGRESS to row.progress,
            LocusChannel.Result.LOCATOR to row.locator,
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

    private fun repick(sessionUuid: String, newUri: Uri): Map<String, Any?> {
        // D34/D88/D90: hash re-picked bytes and re-link by id, or by incomplete-row match;
        // absent a confident match, start a fresh row without touching the old one (D91).
        val grant = library.getFolderGrant()
        val name = displayName(newUri)
        val mime = mimeType(newUri)
        var probeSize: Long? = null
        var probeMtime: Long? = null
        val hash = runCatching {
            val probe = TierSelector.select(newUri, coveringTreeGrant(newUri, grant), activity.contentResolver)
            probeSize = probe.meta.size
            probeMtime = probe.meta.mtime
            val digest = if (probe.tier == SourceTier.CHUNKED) probe.hashOrNull() else sha256(probe.source)
            probe.source.close()
            digest
        }.getOrNull()
        val byHash = hash?.let { h -> library.recents().firstOrNull { it.id == h } }
        val existing = library.getBook(sessionUuid)
        val candidate = byHash ?: existing ?: library.findRePickCandidates(
            newUri.authority.orEmpty(),
            name,
            probeSize,
            probeMtime,
        ).firstOrNull()?.row
        val result = openSource(newUri, grant, candidate?.sessionUuid ?: sessionUuid).toMutableMap()
        result["matched"] = candidate != null
        return result
    }

    private fun reload(sessionId: String): Map<String, Any?> {
        val existing = requireSession(sessionId)
        val oldRow = library.getBook(resolveSessionId(sessionId))
        val oldHash = oldRow?.id
        val uri = Uri.parse((existing.content as? SessionContent.FileBased)?.uri?.toString() ?: oldRow?.lastUri.orEmpty())
        val treeGrant = oldRow?.folderGrant
        closeSession(sessionId)
        // D85/D96: new bytes are validated before any library.db write in openSource.
        val result = openSource(uri, treeGrant, sessionId).toMutableMap()
        val newHash = result[LocusChannel.Result.HASH] as? String
        if (oldHash != null && newHash != null && oldHash != newHash) {
            // D85/D97: atomically re-key bookmarks, annotations, and clamp locators.
            val maxIndex = result[LocusChannel.Result.PAGE_COUNT] as? Int
            runCatching { library.migrateEditedSource(oldHash, newHash, oldRow?.locator.orEmpty(), maxIndex) }
                .onFailure { LogBuffer.record("RELOAD", "Edited-source migration failed: ${it.message}") }
        }
        return result
    }

    private fun closeSession(sessionId: String) {
        watcherGeneration.incrementAndGet()
        val resolved = resolveSessionId(sessionId)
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

    private fun reply(result: MethodChannel.Result, value: Map<String, Any?>) {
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
        context: Context,
        messenger: BinaryMessenger,
        viewId: Int,
        params: Map<*, *>?,
    ) : PlatformView {
        private val sessionId = params?.get(LocusChannel.Arg.SESSION_ID)?.toString()
        private val uri = params?.get(LocusChannel.Arg.URI)?.toString()
        private val webView = WebView(context)
        private val viewChannel = MethodChannel(messenger, "locus/epubView/$viewId")

        init {
            WebView.setWebContentsDebuggingEnabled(false)
            webView.settings.apply {
                javaScriptEnabled = false
                allowFileAccess = false
                allowContentAccess = false
                domStorageEnabled = false
                blockNetworkLoads = true
                cacheMode = WebSettings.LOAD_NO_CACHE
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
                        if (html != null) {
                            mainHandler.post {
                                webView.loadDataWithBaseURL("https://$VIRTUAL_HOST/", html, "text/html", "UTF-8", null)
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
                    else -> result.notImplemented()
                }
            }
        }

        override fun getView(): WebView = webView

        override fun dispose() {
            viewChannel.setMethodCallHandler(null)
            mainHandler.post { webView.destroy() }
        }

        private fun virtualAsset(path: String): WebResourceResponse? {
            val session = synchronized(sessions) {
                sessionId?.let { sessions[resolveSessionId(it)] }
                    ?: sessions.values.firstOrNull {
                        (it.content as? SessionContent.FileBased)?.uri?.toString() == uri
                    }
            }
            val epub = (session?.content as? SessionContent.FileBased)?.epub ?: return null
            return runCatching {
                val (mime, bytes) = epub.readAsset(path)
                val resolvedMime = mime.ifBlank { mimeForAsset(path) }
                val encoding = if (resolvedMime.startsWith("text/") ||
                    resolvedMime.contains("xml") || resolvedMime.contains("javascript")
                ) "UTF-8" else null
                WebResourceResponse(resolvedMime, encoding, ByteArrayInputStream(bytes))
                    .apply { setStatusCodeAndReasonPhrase(200, "OK") }
            }.onFailure { LogBuffer.record("EPUB_VIEW", "Virtual asset '$path' failed: ${it.message}") }.getOrNull()
        }
    }
}
