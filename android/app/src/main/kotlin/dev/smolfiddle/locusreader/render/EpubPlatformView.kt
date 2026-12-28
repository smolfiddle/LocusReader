package dev.smolfiddle.locusreader.render

import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.MotionEvent
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import dev.smolfiddle.locusreader.LocusChannel
import dev.smolfiddle.locusreader.diagnostics.LogBuffer
import dev.smolfiddle.locusreader.source.SeekableSource
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayInputStream
import java.io.File
import kotlin.math.abs
import org.json.JSONObject

/** D318: chapter directory base tag with a trailing slash so relative head styles resolve. */
internal fun epubBaseHrefTag(baseHref: String): String {
    val baseDir = baseHref.trim('/')
    if (baseDir.isEmpty()) return ""
    val escaped = baseDir
        .replace("&", "&amp;").replace("\"", "&quot;")
        .replace("<", "&lt;").replace(">", "&gt;").replace("'", "&#39;")
    return "<base href=\"https://${EpubPlatformView.VIRTUAL_HOST}/$escaped/\">"
}

/**
 * D217/D242/D249/D261/D271-D274/D294/D295/D309/D311: EPUB platform view whose
 * document, assets, CFI bridge, and live theme/typography updates stay on the
 * trusted virtual host over [VirtualAssetResolver] with no disk cache (D2/D32).
 */
class EpubPlatformView(
    private val context: Context,
    messenger: BinaryMessenger,
    private val viewId: Int,
    params: Map<*, *>?,
    private val host: Host,
    private val onCreated: ((Int, EpubPlatformView) -> Unit)? = null,
    private val onDisposed: ((Int) -> Unit)? = null,
) : PlatformView {
    interface Host {
        fun session(sessionId: String?, uri: String?): HostSession?
    }

    data class HostSession(
        val sessionId: String,
        val source: SeekableSource,
        val epub: EpubRenderer,
    )

    private val sessionId = params?.get(LocusChannel.Arg.SESSION_ID)?.toString()
    private val uri = params?.get(LocusChannel.Arg.URI)?.toString()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val webView = WebView(context)
    private val viewChannel = MethodChannel(messenger, "locus/epubView/$viewId")
    private val appendLock = Any()

    private var readingTheme = params?.get("readingTheme")?.toString() ?: "light"
    private var readingMode = normalizeReadingMode(
        params?.get("mode")?.toString() ?: params?.get("readingMode")?.toString(),
    )
    private var accentHex = (params?.get("accent")?.toString()?.takeIf { HEX_COLOR.matches(it) })
        ?: defaultAccent(readingTheme)
    private var fontSizePx = ((params?.get("fontSize") as? Number)?.toFloat() ?: 16f) *
        ((params?.get("textScale") as? Number)?.toFloat() ?: 1f)
    private var lineHeight = ((params?.get("lineHeight") as? Number)?.toFloat() ?: 1.55f).coerceIn(1.0f, 3.0f)
    private var horizontalPaddingPx =
        ((params?.get("horizontalPadding") ?: params?.get("padding")) as? Number)?.toFloat()
            ?.takeIf { it.isFinite() }
            ?.coerceIn(16f, 48f) ?: 24f
    private var touchStartX = 0f
    private var touchStartY = 0f

    private var generation = 0
    private var spineOrdinal = 0
    @Volatile private var chapterBaseHref = ""
    private var currentCfi = ""
    private val appendQueue = ArrayDeque<String>()
    private var appendInFlight = false
    @Volatile private var disposed = false
    @Volatile private var trustedOrigin = false
    @Volatile private var pageFinished = false
    private var pendingCfi: String? = null
    @Volatile private var resolver: VirtualAssetResolver? = null
    @Volatile private var inlineDocument: Pair<String, String>? = null

    private inner class EpubJsBridge {
        @JavascriptInterface
        fun onScroll(fraction: Double, ordinal: Int) {
            if (!isTrustedOrigin()) return
            val safe = fraction.coerceIn(0.0, 1.0)
            val ordinal = ordinal.coerceAtLeast(0)
            val active = hostSession()
            val cfi = runCatching {
                if (active != null) active.epub.cfiAtScroll(ordinal, safe) else ""
            }.getOrNull().orEmpty()
            synchronized(appendLock) {
                if (!disposed) spineOrdinal = ordinal
            }
            currentCfi = cfi
            emitEpubEvent("scroll", mapOf("fraction" to safe, "cfi" to cfi))
        }

        @JavascriptInterface
        fun onSpineEnd() {
            if (!isTrustedOrigin()) return
            emitEpubEvent("spineEnd", mapOf("cfi" to currentCfi))
        }

        @JavascriptInterface
        fun onInternalLink(href: String) {
            if (!isTrustedOrigin()) return
            handleInternalLink(href)
        }

        @JavascriptInterface
        fun onAssetFailed() {
            if (!isTrustedOrigin()) return
            LogBuffer.record("EPUB_VIEW", "BROKEN_REF_DROPPED")
        }

        @JavascriptInterface
        fun onExternalBlocked() {
            if (!isTrustedOrigin()) return
            LogBuffer.record("EPUB_VIEW", "EXTERNAL_LINK_BLOCKED")
        }
    }

    init {
        onCreated?.invoke(viewId, this)
        webView.setBackgroundColor(Color.parseColor(pageBackground(readingTheme)))
        WebView.setWebContentsDebuggingEnabled(false)
        webView.settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            domStorageEnabled = false
            blockNetworkLoads = true
            cacheMode = WebSettings.LOAD_NO_CACHE
            javaScriptCanOpenWindowsAutomatically = false
            setGeolocationEnabled(false)
        }
        webView.addJavascriptInterface(EpubJsBridge(), "LocusEpubBridge")
        webView.setOnTouchListener { _, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    touchStartX = event.x
                    touchStartY = event.y
                }
                MotionEvent.ACTION_UP -> {
                    val dx = event.x - touchStartX
                    val dy = event.y - touchStartY
                    val w = webView.width.coerceAtLeast(1)
                    val h = webView.height.coerceAtLeast(1)
                    val horizontalSwipe = abs(dx) >= 48f && abs(dx) > abs(dy) * 1.5f
                    val still = abs(dx) < 12f && abs(dy) < 12f
                    if (horizontalSwipe) {
                        scrollScreenful(if (dx < 0f) 1 else -1)
                    } else if (still) {
                        val fx = event.x / w
                        val fy = event.y / h
                        // D355/D356: horizontal mode pages on edge taps;
                        // vertical mode disables edge taps, center tap stays.
                        if (readingMode == "horizontal" && fx < 0.28f) {
                            scrollScreenful(-1)
                        } else if (readingMode == "horizontal" && fx > 0.72f) {
                            scrollScreenful(1)
                        } else if (fx in 0.28f..0.72f && fy in 0.28f..0.72f) {
                            emitEpubEvent("centerTap", emptyMap())
                        }
                    }
                }
            }
            false
        }
        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                // D217/D245: page-initiated links never navigate raw XHTML or external URLs.
                val url = request.url
                if (request.isForMainFrame() && inlineDocument != null &&
                    url.scheme.equals("https", ignoreCase = true) &&
                    url.host.equals(VIRTUAL_HOST, ignoreCase = true)
                ) {
                    return false
                }
                LogBuffer.record("EPUB_VIEW", "NAVIGATION_BLOCKED")
                return true
            }

            override fun shouldInterceptRequest(
                view: WebView,
                request: WebResourceRequest,
            ): WebResourceResponse? = virtualAsset(request)

            override fun onPageFinished(view: WebView, url: String) {
                trustedOrigin = url.startsWith("https://$VIRTUAL_HOST/")
                val cfi = synchronized(appendLock) {
                    pageFinished = true
                    pendingCfi
                }
                if (isTrustedOrigin()) {
                    runJs(applyThemeJs())
                    runJs(applyTypographyJs())
                    runJs(applyReadingModeJs())
                    emitEpubEvent("pageFinished", emptyMap())
                }
                if (cfi != null && isTrustedOrigin()) {
                    val (ordinal, fraction) = decodeCfi(cfi)
                    mainHandler.post { executeJump(ordinal, fraction) }
                }
            }
        }
        viewChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "loadHtml" -> {
                    val html = call.argument<String>("html")
                    val ordinal = call.argument<Int>("chapterOrdinal")
                        ?: call.argument<Int>("index") ?: 0
                    val assetPath = call.argument<String>(LocusChannel.Arg.ASSET_PATH)
                    if (html != null && ordinal >= 0) {
                        loadChapter(html, ordinal)
                        result.success(mapOf("ok" to true))
                    } else if (ordinal >= 0 && (assetPath != null || ensureResolver()?.spinePaths?.size ?: 0 > ordinal)) {
                        val loaded = loadChapterFromResolver(ordinal, assetPath)
                        if (loaded) result.success(mapOf("ok" to true))
                        else result.error("CHAPTER_LOAD_FAILED", "This chapter could not be opened.", null)
                    } else {
                        result.error("BAD_ARGUMENT", "Missing EPUB chapter payload.", null)
                    }
                }
                LocusChannel.Method.EPUB_APPEND -> {
                    val target = call.argument<Int>(LocusChannel.Arg.VIEW_ID)
                    val html = call.argument<String>("html")
                    if (html == null || (target != null && target != viewId)) {
                        result.error("BAD_ARGUMENT", "Missing append payload.", null)
                    } else {
                        appendHtml(html)
                        result.success(mapOf("ok" to true))
                    }
                }
                "setSearchQuery" -> {
                    val query = call.argument<String>("query").orEmpty()
                    val escaped = org.json.JSONObject.quote(query)
                    mainHandler.post {
                        if (!disposed) runCatching {
                            webView.evaluateJavascript(
                                "(function(){var q=$escaped;if(q){window.find(q,false,false,true,true,false,false);}})();",
                                null,
                            )
                        }
                    }
                    result.success(mapOf("ok" to true))
                }
                LocusChannel.Method.EPUB_JUMP_CFI -> {
                    val cfi = call.argument<String>(LocusChannel.Arg.CFI).orEmpty()
                    if (!isTrustedOrigin()) {
                        result.error("GRANT_MISSING", "EPUB view is not active.", null)
                    } else {
                        jumpToCfi(cfi)
                        result.success(mapOf("ok" to true))
                    }
                }
                "setReadingTheme" -> {
                    setReadingTheme(
                        call.argument<String>("theme")
                            ?: call.argument<String>("readingTheme"),
                        call.argument<String>("accent"),
                    )
                    result.success(mapOf("ok" to true))
                }
                "setTypography" -> {
                    setTypography(
                        call.argument<Number>("fontSize")
                            ?: call.argument<Number>("fontSizeSp"),
                        call.argument<Number>("lineHeight"),
                        call.argument<Number>("horizontalPadding")
                            ?: call.argument<Number>("padding"),
                    )
                    result.success(mapOf("ok" to true))
                }
                "setReadingMode" -> {
                    setReadingMode(call.argument<String>("mode") ?: call.argument<String>("readingMode"))
                    result.success(mapOf("ok" to true))
                }
                else -> result.notImplemented()
            }
        }
    }

    /** D249/D274: entry point for the locus/bridge EPUB_APPEND route (AUD-01). */
    fun appendHtml(html: String) {
        if (html.isEmpty()) return
        synchronized(appendLock) {
            if (disposed) return
            val token = generation
            appendQueue.addLast(html)
            drainAppendQueueLocked(token)
        }
    }

    /** D271/D303: decode CFI and target section[data-spine="linearOrdinal"] after page load. */
    fun jumpToCfi(cfi: String) {
        val (ordinal, fraction) = decodeCfi(cfi)
        synchronized(appendLock) { pendingCfi = cfi }
        if (!pageFinished) return
        mainHandler.post { executeJump(ordinal, fraction) }
    }

    /** D294/D309: update view-scoped theme CSS variables without reloading. */
    fun setReadingTheme(theme: String?, accent: String?) {
        readingTheme = when (theme?.lowercase()) {
            "dark" -> "dark"
            "sepia" -> "sepia"
            else -> "light"
        }
        accentHex = if (accent != null && HEX_COLOR.matches(accent)) {
            accent
        } else {
            defaultAccent(readingTheme)
        }
        webView.setBackgroundColor(Color.parseColor(pageBackground(readingTheme)))
        runJs(applyThemeJs())
    }

    private fun applyThemeJs(): String {
        val bg = pageBackground(readingTheme)
        val fg = pageForeground(readingTheme)
        return "(function(){var r=document.documentElement&&document.documentElement.style;if(!r)return;" +
            "r.setProperty('--locus-bg','$bg');" +
            "r.setProperty('--locus-fg','$fg');" +
            "r.setProperty('--locus-accent','$accentHex');})();"
    }

    /** D323/D326: update WebView gesture mode without reloading the chapter. */
    fun setReadingMode(mode: String?) {
        readingMode = normalizeReadingMode(mode)
        runJs(applyReadingModeJs())
    }

    private fun normalizeReadingMode(raw: String?): String = dev.smolfiddle.locusreader.render.normalizeReadingMode(raw)

    private fun applyReadingModeJs(): String {
        val touch = if (readingMode == "horizontal") "none" else "pan-y"
        return "(function(){var d=document.documentElement,b=document.body;" +
            "if(d){d.style.setProperty('touch-action','$touch','important');}" +
            "if(b){b.style.setProperty('touch-action','$touch','important');}})();"
    }

    /** D356: screenful turns jump instantly with no smooth or slide animation. */
    private fun scrollScreenful(direction: Int) {
        val js = "(function(){var h=Math.max(1,window.innerHeight);" +
            "var y=window.scrollY+($direction)*h;" +
            "window.scrollTo(0,Math.max(0,y));})();"
        runJs(js)
    }

    /** D295/D309/D366: update root serif font size, line-height, and side padding. */
    fun setTypography(fontSize: Number?, lineHeight: Number?, horizontalPadding: Number? = null) {
        if (fontSize != null && fontSize.toDouble().isFinite()) {
            fontSizePx = fontSize.toFloat().coerceIn(8f, 192f)
        }
        if (lineHeight != null && lineHeight.toDouble().isFinite()) {
            this.lineHeight = lineHeight.toFloat().coerceIn(1.0f, 3.0f)
        }
        if (horizontalPadding != null && horizontalPadding.toDouble().isFinite()) {
            horizontalPaddingPx = horizontalPadding.toFloat().coerceIn(16f, 48f)
        }
        runJs(applyTypographyJs())
    }

    private fun applyTypographyJs(): String =
        "(function(){var r=document.documentElement&&document.documentElement.style;if(!r)return;" +
            "r.setProperty('--locus-font-size','${fontSizePx}px');" +
            "r.setProperty('--locus-line-height','$lineHeight');" +
            "r.setProperty('--locus-padding','${horizontalPaddingPx}px');})();"

    override fun getView(): WebView = webView

    override fun dispose() {
        synchronized(appendLock) {
            disposed = true
            appendQueue.clear()
        }
        viewChannel.setMethodCallHandler(null)
        onDisposed?.invoke(viewId)
        resolver?.close()
        inlineDocument = null
        mainHandler.post {
            // S4-01: clear caches and delete all WebView-created directories on close.
            runCatching { webView.clearCache(true) }
            webView.destroy()
            val dirs = listOf(
                File(context.applicationInfo.dataDir, "app_webview"),
                File(context.cacheDir, "WebView"),
                File(context.cacheDir, "app_webview"),
                File(context.codeCacheDir, "WebView"),
            )
            for (dir in dirs) runCatching { dir.deleteRecursively() }
        }
    }

    /** D293/D311: load a chapter directly from the virtual asset index without Binder HTML. */
    private fun loadChapterFromResolver(ordinal: Int, assetPath: String?): Boolean {
        val resolver = ensureResolver() ?: return false
        val path = assetPath?.takeIf { resolver.containsNormalizedPath(it) }
            ?: resolver.spinePaths.getOrNull(ordinal) ?: return false
        val bytes = runCatching { resolver.readNormalizedPath(path).bytes }
            .onFailure { LogBuffer.record("EPUB_VIEW", "ASSET_FAILED") }.getOrNull() ?: return false
        loadChapter(String(bytes, Charsets.UTF_8), ordinal)
        return true
    }

    /** D293/D311: append the next chapter from the virtual asset index off Binder. */
    fun appendChapter(ordinal: Int, assetPath: String? = null): Boolean {
        val resolver = ensureResolver() ?: return false
        val path = assetPath?.takeIf { resolver.containsNormalizedPath(it) }
            ?: resolver.spinePaths.getOrNull(ordinal) ?: return false
        val bytes = runCatching { resolver.readNormalizedPath(path).bytes }
            .onFailure { LogBuffer.record("EPUB_VIEW", "ASSET_FAILED") }.getOrNull() ?: return false
        val html = String(bytes, Charsets.UTF_8)
        synchronized(appendLock) {
            spineOrdinal = ordinal - 1
            if (!disposed) {
                val token = generation
                appendQueue.addLast(html)
                drainAppendQueueLocked(token)
            }
        }
        return true
    }

    private fun loadChapter(html: String, ordinal: Int) {
        val token: Int
        synchronized(appendLock) {
            generation++
            token = generation
            spineOrdinal = ordinal
            appendQueue.clear()
            appendInFlight = false
            pageFinished = false
        }
        inlineDocument = null
        val assetResolver = ensureResolver()
        val chapterPath = assetResolver?.spinePaths?.getOrNull(ordinal)
        chapterBaseHref = chapterPath?.substringBeforeLast('/', "")
            ?: runCatching {
                hostSession()?.epub?.baseUrl(ordinal)
                    ?.substringAfter("/epub/")?.substringBeforeLast('/')?.trim('/')
            }.getOrDefault("").orEmpty()
        val wrapped = runCatching {
            wrapDocument(html, ordinal, chapterBaseHref, assetResolver)
        }.getOrNull()
        if (wrapped == null) {
            LogBuffer.record("EPUB_VIEW", "CHAPTER_REJECTED")
            return
        }
        val large = html.toByteArray(Charsets.UTF_8).size > MAX_HTML_CHANNEL_BYTES
        mainHandler.post {
            synchronized(appendLock) {
                if (disposed || token != generation) return@synchronized
            }
            if (large && chapterPath != null) {
                // D293/D311: >768 KiB raw chapter HTML goes through the virtual asset loader.
                inlineDocument = chapterPath to wrapped
                webView.loadUrl("https://$VIRTUAL_HOST/${encodeVirtualPath(chapterPath)}")
                refreshTrustedOrigin()
            } else {
                val base = if (chapterBaseHref.isEmpty()) {
                    "https://$VIRTUAL_HOST/"
                } else {
                    "https://$VIRTUAL_HOST/$chapterBaseHref/"
                }
                // D217: historyUrl makes webView.url the trusted virtual host so
                // @JavascriptInterface isTrustedOrigin() accepts scroll and centerTap.
                val historyUrl = if (chapterPath != null) {
                    "https://$VIRTUAL_HOST/${encodeVirtualPath(chapterPath)}"
                } else {
                    "https://$VIRTUAL_HOST/chapter-$ordinal.xhtml"
                }
                webView.loadDataWithBaseURL(base, wrapped, "text/html", "UTF-8", historyUrl)
                refreshTrustedOrigin()
            }
        }
    }

    private fun drainAppendQueueLocked(token: Int) {
        if (appendInFlight || disposed || token != generation) return
        val chunk = appendQueue.removeFirstOrNull() ?: return
        appendInFlight = true
        val ordinal = spineOrdinal + 1
        val section = runCatching {
            "<section data-spine=\"$ordinal\">" +
                sanitizeBodyRefs(extractBodyInner(chunk), ordinal, ensureResolver()) +
                "</section>"
        }.onFailure { LogBuffer.record("EPUB_VIEW", "APPEND_REJECTED") }.getOrNull()
        if (section == null) {
            appendInFlight = false
            drainAppendQueueLocked(token)
            return
        }
        val js = "document.body.insertAdjacentHTML('beforeend',${jsQuote(section)});" +
            "window.__locusAppendReady=true;" +
            "if(window.__locusObserver&&window.__locusSentinel){" +
            "window.__locusObserver.unobserve(window.__locusSentinel);" +
            "window.__locusObserver.observe(window.__locusSentinel);}" +
            "window.dispatchEvent(new Event('scroll'));"
        mainHandler.post {
            val stillCurrent = synchronized(appendLock) {
                if (disposed || token != generation) {
                    appendInFlight = false
                    appendQueue.clear()
                    false
                } else {
                    true
                }
            }
            if (!stillCurrent) return@post
            webView.evaluateJavascript(js) { v ->
                synchronized(appendLock) {
                    if (disposed || token != generation) {
                        appendInFlight = false
                        appendQueue.clear()
                        return@synchronized
                    }
                    spineOrdinal = ordinal
                    appendInFlight = false
                    drainAppendQueueLocked(token)
                }
            }
        }
    }

    private fun executeJump(ordinal: Int, fraction: Double) {
        val js = "(function(){var el=document.querySelector('section[data-spine=\"$ordinal\"]');" +
            "if(!el){return false;}" +
            "var top=el.getBoundingClientRect().top+window.scrollY;" +
            "var h=Math.max(1,el.offsetHeight-window.innerHeight);" +
            "window.scrollTo(0,top+h*$fraction);" +
            "window.dispatchEvent(new Event('scroll'));return true;})();"
        webView.evaluateJavascript(js) { value ->
            if (value?.trim() == "true") {
                synchronized(appendLock) { pendingCfi = null }
            } else {
                // D271: target chapter is not appended; ask Dart to load its ordinal.
                val cfi = synchronized(appendLock) { pendingCfi }.orEmpty()
                emitEpubEvent("chapterLink", mapOf("chapterOrdinal" to ordinal, "cfi" to cfi))
            }
        }
    }

    private fun decodeCfi(cfi: String): Pair<Int, Double> {
        val active = hostSession()
        return runCatching {
            if (active != null) active.epub.scrollForCfi(cfi)
            else 0 to parseCfiFraction(cfi)
        }.getOrDefault(0 to parseCfiFraction(cfi))
    }

    private fun parseCfiFraction(cfi: String): Double {
        val match = Regex("""f(\d+)""").find(cfi) ?: return 0.0
        return (match.groupValues[1].toDoubleOrNull() ?: 0.0).coerceIn(0.0, 10000.0) / 10000.0
    }

    private fun handleInternalLink(href: String) {
        val parsed = runCatching { Uri.parse(href) }.getOrNull() ?: return
        if (!parsed.scheme.equals("https", ignoreCase = true) ||
            !parsed.host.equals(VIRTUAL_HOST, ignoreCase = true)
        ) {
            LogBuffer.record("EPUB_VIEW", "EXTERNAL_LINK_BLOCKED")
            return
        }
        val path = parsed.path?.removePrefix("/") ?: return
        val normalized: String? = runCatching {
            VirtualAssetResolver.normalizeVirtualPath(path)
        }.getOrNull() ?: runCatching {
            ensureResolver()?.resolveRelativePath(
                synchronized(appendLock) { spineOrdinal },
                path,
            )
        }.getOrNull()
        if (normalized == null) {
            LogBuffer.record("EPUB_VIEW", "TRAVERSAL_REJECTED")
            return
        }
        val assetResolver = ensureResolver() ?: return
        val ordinal = assetResolver.spineOrdinalFor(normalized) ?: return
        val cfi = runCatching {
            hostSession()?.epub?.cfiAtScroll(hostSession()!!.source, ordinal, 0.0)
        }.getOrNull().orEmpty()
        emitEpubEvent(
            "internalLink",
            mapOf(
                "chapterOrdinal" to ordinal,
                "cfi" to cfi,
                "fragment" to (parsed.fragment.orEmpty().take(64)),
            ),
        )
        if (cfi.isNotEmpty()) jumpToCfi(cfi)
    }

    private fun virtualAsset(request: WebResourceRequest): WebResourceResponse? {
        val url = request.url
        if (!url.scheme.equals("https", ignoreCase = true) ||
            !url.host.equals(VIRTUAL_HOST, ignoreCase = true)
        ) {
            // loadDataWithBaseURL uses data: URLs for inline chapters; let WebView
            // handle those. blockNetworkLoads=true still blocks every external load.
            return null
        }
        val path = url.path?.removePrefix("/") ?: return errorResponse(404, "Not Found")
        val inline = inlineDocument
        if (inline != null && path.equals(inline.first, ignoreCase = true)) {
            inlineDocument = null
            return WebResourceResponse(
                "text/html",
                "UTF-8",
                ByteArrayInputStream(inline.second.toByteArray(Charsets.UTF_8)),
            ).apply {
                setStatusCodeAndReasonPhrase(200, "OK")
                responseHeaders = VirtualAssetResolver.NO_STORE_HEADERS
            }
        }
        val asset = runCatching {
            ensureResolver()?.resolve(
                VirtualAssetResolver.Key(
                    activeSessionId(),
                    synchronized(appendLock) { spineOrdinal },
                    path,
                ),
            )
        }.onFailure { LogBuffer.record("EPUB_VIEW", "ASSET_FAILED") }.getOrNull()
            ?: return errorResponse(404, "Not Found")
        return WebResourceResponse(
            asset.mimeType,
            asset.encoding,
            ByteArrayInputStream(asset.bytes),
        ).apply {
            setStatusCodeAndReasonPhrase(200, "OK")
            responseHeaders = asset.headers
        }
    }

    private fun errorResponse(code: Int, reason: String): WebResourceResponse =
        WebResourceResponse("text/plain", "UTF-8", ByteArrayInputStream(ByteArray(0))).apply {
            setStatusCodeAndReasonPhrase(code, reason)
            responseHeaders = VirtualAssetResolver.NO_STORE_HEADERS
        }

    /** D217: read cached origin on JavaBridge thread; WebView.url is main-thread only. */
    private fun isTrustedOrigin(): Boolean = trustedOrigin

    private fun refreshTrustedOrigin() {
        mainHandler.post {
            val url = runCatching { webView.url }.getOrNull().orEmpty()
            trustedOrigin = url.startsWith("https://$VIRTUAL_HOST/") &&
                runCatching { Uri.parse(url).host }.getOrNull().equals(VIRTUAL_HOST, ignoreCase = true)
        }
    }

    private fun emitEpubEvent(event: String, payload: Map<String, Any?>) {
        val args = mapOf(
            LocusChannel.Arg.VIEW_ID to viewId,
            LocusChannel.Arg.EVENT to event,
            LocusChannel.Arg.PAYLOAD to payload,
        )
        val dispatch = Runnable {
            if (disposed) return@Runnable
            // AUD-17 / D317: single canonical route; MethodChannel is main-thread only,
            // and scroll, spineEnd, and link events arrive on the JavaBridge thread.
            runCatching { viewChannel.invokeMethod(LocusChannel.Method.EPUB_EVENT, args) }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) dispatch.run() else mainHandler.post(dispatch)
    }

    private fun hostSession(): EpubPlatformView.HostSession? =
        runCatching { host.session(sessionId, uri) }.getOrNull()

    private fun activeSessionId(): String = hostSession()?.sessionId ?: sessionId.orEmpty()

    @Synchronized
    private fun ensureResolver(): VirtualAssetResolver? {
        resolver?.let { return it }
        val session = hostSession() ?: return null
        val created = runCatching {
            VirtualAssetResolver.open(session.sessionId, session.source)
        }.onFailure { LogBuffer.record("EPUB_VIEW", "ASSET_INDEX_FAILED") }.getOrNull()
        resolver = created
        return created
    }

    private fun runJs(script: String) {
        mainHandler.post {
            if (!disposed) runCatching { webView.evaluateJavascript(script, null) }
        }
    }

    private fun wrapDocument(
        html: String,
        ordinal: Int,
        baseHref: String,
        assetResolver: VirtualAssetResolver?,
    ): String {
        val styles = extractHeadStyles(html)
        val body = sanitizeBodyRefs(extractBodyInner(html), ordinal, assetResolver)
        val baseTag = epubBaseHrefTag(baseHref)
        val css = sharedCss()
        val nonce = java.util.UUID.randomUUID().toString()
        val csp = "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; " +
            "img-src https://$VIRTUAL_HOST data:; style-src 'unsafe-inline' https://$VIRTUAL_HOST; " +
            "font-src https://$VIRTUAL_HOST; script-src 'nonce-$nonce'\">"
        return "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\">$csp" +
            "$baseTag$css$styles${sharedBridgeScript(nonce)}</head><body>" +
            "<section data-spine=\"$ordinal\">$body</section>" +
            "<div id=\"locus-sentinel\" data-locus-sentinel=\"1\" " +
            "style=\"height:1px;width:1px\" aria-hidden=\"true\"></div></body></html>"
    }

    private fun sharedCss(): String =
        "<style>:root{" +
            "--locus-bg:${pageBackground(readingTheme)};" +
            "--locus-fg:${pageForeground(readingTheme)};" +
            "--locus-accent:$accentHex;" +
            "--locus-font-size:${fontSizePx}px;" +
            "--locus-line-height:$lineHeight;" +
            "--locus-padding:${horizontalPaddingPx}px;}" +
            "html,body{background:var(--locus-bg) !important;color:var(--locus-fg) !important;" +
            "font-family:Georgia,'Noto Serif',serif !important;" +
            "font-size:var(--locus-font-size) !important;" +
            "line-height:var(--locus-line-height) !important;" +
            "overflow-x:hidden !important;touch-action:${if (readingMode == "horizontal") "none" else "pan-y"} !important;" +
            "box-sizing:border-box !important;}" +
            "body{padding-left:var(--locus-padding) !important;" +
            "padding-right:var(--locus-padding) !important;box-sizing:border-box !important;}" +
            "a{color:var(--locus-accent) !important;}" +
            "::selection{background:var(--locus-accent);color:var(--locus-bg);}" +
            "img,svg{max-width:100%;height:auto;}</style>"

    /** D249/D274: one shared bridge script, active-section fraction, 300 px sentinel. */
    private fun sharedBridgeScript(nonce: String = ""): String = "<script nonce=\"$nonce\">(function(){" +
        "var last=-1,lastOrdinal=-1,lastMs=0,reportTimer=0;" +
        "function activeSection(){" +
        "var list=document.querySelectorAll('section[data-spine]'),chosen=null;" +
        "for(var i=0;i<list.length;i++){" +
        "var r=list[i].getBoundingClientRect();" +
        "if(r.top<=Math.max(24,window.innerHeight*0.25))chosen=list[i];}" +
        "return chosen||list[0]||null;}" +
        "function report(){" +
        "var el=activeSection();if(!el)return;" +
        "var ordinal=parseInt(el.getAttribute('data-spine'),10);if(isNaN(ordinal))ordinal=0;" +
        "var top=el.getBoundingClientRect().top+window.scrollY;" +
        "var span=Math.max(1,el.offsetHeight-window.innerHeight);" +
        "var f=Math.min(1,Math.max(0,(window.scrollY-top)/span));" +
        "if(Math.abs(f-last)<=0.002&&ordinal===lastOrdinal)return;" +
        "var now=Date.now();" +
        "if(now-lastMs>120){" +
        "last=f;lastOrdinal=ordinal;lastMs=now;LocusEpubBridge.onScroll(f,ordinal);}" +
        "else if(!reportTimer){reportTimer=setTimeout(function(){reportTimer=0;report();},121);}}" +
        "window.addEventListener('scroll',report,{passive:true});" +
        "window.addEventListener('resize',report,{passive:true});" +
        "window.__locusAppendReady=true;" +
        "var sentinel=document.getElementById('locus-sentinel');" +
        "if(sentinel&&'IntersectionObserver' in window){" +
        "var obs=new IntersectionObserver(function(entries){" +
        "for(var i=0;i<entries.length;i++){" +
        "if(entries[i].isIntersecting&&window.__locusAppendReady){" +
        "window.__locusAppendReady=false;report();LocusEpubBridge.onSpineEnd();}}" +
        "},{rootMargin:'300px'});" +
        "obs.observe(sentinel);window.__locusObserver=obs;window.__locusSentinel=sentinel;}" +
        "else{window.addEventListener('scroll',function(){" +
        "if(window.scrollY+window.innerHeight>=document.body.scrollHeight-8&&window.__locusAppendReady){" +
        "window.__locusAppendReady=false;report();LocusEpubBridge.onSpineEnd();}" +
        "},{passive:true});}" +
        "function startupReport(){report();var s=document.getElementById('locus-sentinel');" +
        "if(s){var r=s.getBoundingClientRect();" +
        "if(r.top<=window.innerHeight+300&&window.__locusAppendReady){" +
        "window.__locusAppendReady=false;LocusEpubBridge.onSpineEnd();}}}" +
        "window.addEventListener('load',startupReport,{once:true});" +
        "setTimeout(startupReport,250);" +
        "document.addEventListener('click',function(ev){" +
        "var a=ev.target&&ev.target.closest?ev.target.closest('a[href]'):null;" +
        "if(!a)return;var raw=a.getAttribute('href')||'';if(!raw)return;" +
        "ev.preventDefault();" +
        "if(raw.charAt(0)==='#'){" +
        "var id=raw.slice(1);try{id=decodeURIComponent(id);}catch(e){}" +
        "var target=id?document.getElementById(id):null;" +
        "if(target)target.scrollIntoView({block:'start'});" +
        "window.dispatchEvent(new Event('scroll'));return;}" +
        "if(/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(raw)||raw.indexOf('//')===0){" +
        "LocusEpubBridge.onExternalBlocked();return;}" +
        "try{var u=new URL(raw,document.baseURI);" +
        "if(u.protocol==='https:'&&u.host==='locus.invalid')LocusEpubBridge.onInternalLink(u.href);" +
        "else LocusEpubBridge.onExternalBlocked();}catch(e){LocusEpubBridge.onAssetFailed();}" +
        "},true);" +
        "document.addEventListener('error',function(ev){" +
        "var t=ev.target;if(t&&(t.tagName==='IMG'||t.tagName==='LINK'||t.tagName==='SOURCE')){" +
        "t.removeAttribute('src');t.removeAttribute('href');LocusEpubBridge.onAssetFailed();}" +
        "},true);" +
        "var zImg=null,zScale=1,zStart=0,zDist=0;" +
        "function zTouchImg(t){var e=document.elementFromPoint(t.clientX,t.clientY);" +
        "return e&&e.closest?e.closest('img'):null;}" +
        "function zPinch(ev){var a=ev.touches[0],b=ev.touches[1];" +
        "return Math.hypot(a.clientX-b.clientX,a.clientY-b.clientY);}" +
        "document.addEventListener('touchstart',function(ev){" +
        "if(ev.touches.length===2){var i=zTouchImg(ev.touches[0]);" +
        "if(i){zImg=i;zDist=zPinch(ev);zStart=zScale;}}},{passive:true});" +
        "document.addEventListener('touchmove',function(ev){" +
        "if(zImg&&ev.touches.length===2){ev.preventDefault();" +
        "zScale=Math.min(4,Math.max(1,zStart*(zPinch(ev)/Math.max(1,zDist))));" +
        "zImg.style.transformOrigin='center';zImg.style.transform='scale('+zScale+')';" +
        "zImg.style.zIndex='999';}},{passive:false});" +
        "document.addEventListener('touchend',function(ev){" +
        "if(zImg&&ev.touches.length===0){if(zScale<=1.05){zImg.style.transform='';zImg=null;}}}," +
        "{passive:false});" +
        "document.addEventListener('touchmove',function(ev){" +
        "var d=document.documentElement;" +
        "if(ev.touches.length===1&&d&&getComputedStyle(d).touchAction==='none'){" +
        "ev.preventDefault();}},{passive:false});" +
        "document.addEventListener('dblclick',function(ev){" +
        "var i=ev.target&&ev.target.closest?ev.target.closest('img'):null;" +
        "if(i){i.style.transform='';zScale=1;zImg=null;}},true);" +
        "})();</script>"

    private fun extractBodyInner(html: String): String =
        BODY_RE.find(html)?.groupValues?.get(1) ?: html

    /** Preserves in-EPUB CSS and relative stylesheet links while dropping book scripts. */
    private fun extractHeadStyles(html: String): String {
        val out = StringBuilder()
        var used = 0
        for (match in STYLE_RE.findAll(html)) {
            if (used >= MAX_HEAD_STYLES) break
            val block = match.value
            if (block.length > MAX_HEAD_STYLE_BYTES || EXTERNAL_CSS_RE.containsMatchIn(block)) {
                LogBuffer.record("EPUB_VIEW", "BOOK_STYLE_DROPPED")
                continue
            }
            out.append(block)
            used += block.length
            if (used >= MAX_HEAD_STYLE_TOTAL) break
        }
        for (match in LINK_RE.findAll(html)) {
            val href = LINK_HREF_RE.find(match.value)?.groupValues?.get(1) ?: continue
            if (EXTERNAL_REF_RE.containsMatchIn(href) || !match.value.contains("stylesheet", ignoreCase = true)) {
                continue
            }
            out.append(match.value)
        }
        return out.toString()
    }

    /** D245/D249: body-only merge, drop broken/external refs, anchor to chapter directory. */
    private fun sanitizeBodyRefs(
        body: String,
        ordinal: Int,
        assetResolver: VirtualAssetResolver?,
    ): String {
        var clean = SCRIPT_TAG_RE.replace(body, "")
        clean = FORBIDDEN_TAG_RE.replace(clean, "")
        clean = ON_ATTR_RE.replace(clean, "")
        clean = REF_ATTR_RE.replace(clean) { match ->
            val attr = match.groupValues[1]
            val quote = match.groupValues[2]
            val value = match.groupValues[3].trim()
            if (value.isEmpty() || value.startsWith("#")) return@replace match.value
            if (EXTERNAL_REF_RE.containsMatchIn(value) || value.startsWith("//")) {
                LogBuffer.record("EPUB_VIEW", "EXTERNAL_LINK_BLOCKED")
                return@replace ""
            }
            val resolved = runCatching { assetResolver?.resolveRelativePath(ordinal, value) }
                .onFailure { LogBuffer.record("EPUB_VIEW", "BROKEN_REF_DROPPED") }
                .getOrNull()
            if (resolved == null || assetResolver?.containsNormalizedPath(resolved) != true) {
                LogBuffer.record("EPUB_VIEW", "BROKEN_REF_DROPPED")
                return@replace ""
            }
            "${attr}=${quote}https://$VIRTUAL_HOST/${encodeVirtualPath(resolved)}$quote"
        }
        return STYLE_URL_RE.replace(clean) { match ->
            val value = match.groupValues[1].trim()
            if (EXTERNAL_REF_RE.containsMatchIn(value) || value.startsWith("//")) {
                LogBuffer.record("EPUB_VIEW", "EXTERNAL_LINK_BLOCKED")
                return@replace "none"
            }
            val resolved = runCatching { assetResolver?.resolveRelativePath(ordinal, value) }
                .onFailure { LogBuffer.record("EPUB_VIEW", "BROKEN_REF_DROPPED") }
                .getOrNull()
            if (resolved == null || assetResolver?.containsNormalizedPath(resolved) != true) {
                LogBuffer.record("EPUB_VIEW", "BROKEN_REF_DROPPED")
                "none"
            } else {
                "url(https://$VIRTUAL_HOST/${encodeVirtualPath(resolved)})"
            }
        }
    }

    private fun escapeAttr(value: String): String = value
        .replace("&", "&amp;").replace("\"", "&quot;")
        .replace("<", "&lt;").replace(">", "&gt;").replace("'", "&#39;")

    private fun encodeVirtualPath(path: String): String {
        val out = StringBuilder(path.length)
        for (byte in path.toByteArray(Charsets.UTF_8)) {
            val char = (byte.toInt() and 0xFF).toChar()
            val unreserved = char in 'A'..'Z' || char in 'a'..'z' || char in '0'..'9' ||
                char == '-' || char == '.' || char == '_' || char == '~' || char == '/'
            if (unreserved) out.append(char)
            else out.append('%').append((byte.toInt() and 0xFF).toString(16).uppercase().padStart(2, '0'))
        }
        return out.toString()
    }

    private fun jsQuote(value: String): String =
        JSONObject.quote(value).replace("\u2028", "\\u2028").replace("\u2029", "\\u2029")

    private fun pageBackground(theme: String): String = when (theme) {
        "dark" -> "#161514"
        "sepia" -> "#F3E7D1"
        else -> "#F5F7FA"
    }

    private fun pageForeground(theme: String): String = when (theme) {
        "dark" -> "#ECEAE4"
        "sepia" -> "#2B2218"
        else -> "#1C2228"
    }

    private fun defaultAccent(theme: String): String =
        if (theme == "dark") "#B9C9D6" else "#2E4D63"

    companion object {
        const val VIRTUAL_HOST = VirtualAssetResolver.VIRTUAL_HOST
        const val MAX_HTML_CHANNEL_BYTES = 512 * 1024

        private const val MAX_HEAD_STYLES = 16
        private const val MAX_HEAD_STYLE_BYTES = 128 * 1024
        private const val MAX_HEAD_STYLE_TOTAL = 512 * 1024

        private val HEX_COLOR = Regex("^#[0-9A-Fa-f]{6}$")
        private val BODY_RE = Regex("""(?is)<body\b[^>]*>(.*)</body>""")
        private val STYLE_RE = Regex("""(?is)<style\b[^>]*>.*?</style>""")
        private val LINK_RE = Regex("""(?is)<link\b[^>]*>""")
        private val LINK_HREF_RE = Regex("""(?is)\bhref\s*=\s*["']([^"']+)["']""")
        private val EXTERNAL_CSS_RE = Regex("""(?i)@import|url\(\s*['"]?(?:https?:|//|[a-z][a-z0-9+.-]*:)""")
        private val EXTERNAL_REF_RE = Regex("""(?i)^(?:https?:|mailto:|tel:|data:|javascript:|blob:|file:|content:|vbscript:|[a-z][a-z0-9+.-]*:)""")
        private val SCRIPT_TAG_RE = Regex("""(?is)<script\b[^>]*>.*?</script>|<script\b[^>]*/?>""")
        private val FORBIDDEN_TAG_RE = Regex("""(?is)<(?:iframe|object|embed|form|meta|base|link)\b[^>]*/?>""")
        private val ON_ATTR_RE = Regex("""(?is)\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)""")
        private val REF_ATTR_RE = Regex("""(?is)\b(src|href|xlink:href|poster)\s*=\s*(["'])([^"']*)\2""")
        private val STYLE_URL_RE = Regex("""(?is)\burl\(\s*['"]?([^'")]+)['"]?\s*\)""")

        /** Harness entry point: call from LocusPlugin.register / EpubViewFactory.create. */
        fun factory(
            messenger: BinaryMessenger,
            host: Host,
            onCreated: ((Int, EpubPlatformView) -> Unit)? = null,
            onDisposed: ((Int) -> Unit)? = null,
        ): PlatformViewFactory =
            object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
                    EpubPlatformView(context, messenger, viewId, args as? Map<*, *>, host, onCreated, onDisposed)
            }
    }
}
