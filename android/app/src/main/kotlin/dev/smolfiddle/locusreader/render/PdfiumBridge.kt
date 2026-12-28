package dev.smolfiddle.locusreader.render

import android.graphics.Bitmap
import android.util.Base64
import dev.smolfiddle.locusreader.source.CacheLimitException
import dev.smolfiddle.locusreader.source.SeekableSource
import dev.smolfiddle.locusreader.source.SourceException
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference

/**
 * D87: static handle table backing the C m_GetBlock callback into SeekableSource.read.
 * PdfiumCore (hard-coded pread) is never used.
 * D220/D277: failures are captured per handle per native call, never in static shared
 * state that outlives the call or leaks between PdfiumSessions.
 */
object PdfiumShim {
    private const val MAX_BLOCK = 4L * 1024 * 1024
    private const val BOUNDED_CACHE_MESSAGE =
        "Page beyond cache cap. Raise the cache cap in Settings, or re-pick a smaller file."

    private val sources = ConcurrentHashMap<Long, SeekableSource>()
    private val callFailures = ConcurrentHashMap<Long, AtomicReference<Exception?>>()
    private val nextHandle = AtomicLong(1L)

    @JvmStatic
    fun register(source: SeekableSource): Long {
        val handle = nextHandle.getAndIncrement()
        sources[handle] = source
        return handle
    }

    @JvmStatic
    fun unregister(handle: Long) {
        sources.remove(handle)
        callFailures.remove(handle)
    }

    /** D277: open one fresh failure-capture scope for a single native call on [handle]. */
    internal fun beginCall(handle: Long) {
        callFailures[handle] = AtomicReference<Exception?>()
    }

    /** D220/D277: consume only the failure captured during the active call, then drop the scope. */
    internal fun takeFailure(handle: Long): Exception? = callFailures.remove(handle)?.getAndSet(null)

    internal fun clearFailure(handle: Long) {
        callFailures.remove(handle)
    }

    /** D278: native m_GetBlock short read; records SourceException in the active call scope. */
    @JvmStatic
    fun recordShortRead(handle: Long) {
        recordFailure(handle, SourceException("short read from source", "SHORT_READ"))
    }

    private fun recordFailure(handle: Long, error: Exception) {
        callFailures[handle]?.set(error)
    }

    internal fun boundedCacheFailure(): CacheLimitException =
        CacheLimitException(BOUNDED_CACHE_MESSAGE)

    /** Called by liblocus_pdfium_shim.so on Pdfium's worker; 0 signals EOF/error to Pdfium. */
    @JvmStatic
    fun readBlock(handle: Long, position: Long, buffer: ByteArray, size: Int): Int {
        val source = sources[handle] ?: return 0
        if (size <= 0 || position < 0) return 0
        return try {
            val end = source.size()
            if (position >= end) return 0
            val length = minOf(size.toLong(), end - position, MAX_BLOCK).toInt()
            val bytes = source.read(position, length)
            // D278: result must equal the clamped size; a short read is corruption, not EOF.
            if (bytes.size != length) {
                recordShortRead(handle)
                return 0
            }
            System.arraycopy(bytes, 0, buffer, 0, length)
            length
        } catch (e: CacheLimitException) {
            recordFailure(handle, e)
            0
        } catch (e: SourceException) {
            recordFailure(handle, e)
            0
        } catch (e: Exception) {
            recordFailure(handle, e)
            0
        }
    }
}

/** D194/D220: debug counters for native document open/close calls. */
data class PdfiumLifecycleCounters(val openCalls: Long, val closeCalls: Long)

/**
 * D194/D220: session-scoped owner of one read-only FPDF document.
 * Created in LocusPlugin.openSource, closed once in ActiveSession.close(), and
 * re-keyed in place when backfill changes the session UUID alias.
 */
class PdfiumSession internal constructor(
    private val source: SeekableSource,
) : PageRenderer, AutoCloseable {
    internal val shimHandle: Long = PdfiumShim.register(source)
    @Volatile internal var doc: Long = 0L
        private set
    @Volatile internal var isClosed: Boolean = false
        private set
    @Volatile internal var alias: String? = null

    init {
        val prepared = runCatching {
            // D275: Tier 3 non-seekable PDF must reach EOF bounded by the cache cap
            // before FPDF_LoadCustomDocument, or open fails with the bounded-cache notice.
            awaitArchiveEof(source)
            source.size()
        }
        val fileLen = prepared.getOrElse { error ->
            isClosed = true
            PdfiumShim.unregister(shimHandle)
            throw propagateFailure(error)
        }
        PdfiumBridge.recordOpen()
        PdfiumShim.beginCall(shimHandle)
        val native = runCatching { PdfiumBridge.nativeOpen(shimHandle, fileLen) }
        val captured = PdfiumShim.takeFailure(shimHandle)
        val openedDoc = native.getOrNull() ?: 0L
        if (captured != null || openedDoc == 0L) {
            isClosed = true
            if (openedDoc != 0L) {
                PdfiumBridge.recordClose()
                PdfiumBridge.nativeClose(openedDoc)
            }
            PdfiumShim.unregister(shimHandle)
            captured?.let { throw propagateFailure(it) }
            native.exceptionOrNull()?.let { throw it }
            throw RenderException("Unable to load PDF document", "INVALID_PDF")
        }
        doc = openedDoc
    }

    private fun propagateFailure(error: Throwable): Throwable =
        if (error is CacheLimitException) PdfiumShim.boundedCacheFailure() else error

    /** D277: one call-scoped failure capture per native operation on this session's handle. */
    private inline fun <T> nativeCall(block: () -> T): T {
        PdfiumShim.beginCall(shimHandle)
        val outcome = runCatching(block)
        val captured = PdfiumShim.takeFailure(shimHandle)
        if (captured != null) throw propagateFailure(captured)
        return outcome.getOrThrow()
    }

    internal fun bindAlias(sessionId: String) {
        alias = sessionId
    }

    /** D194/D220: migrate the backfill alias without reopening or closing the FPDF document. */
    @Synchronized
    fun migrateAlias(from: String?, to: String) {
        if (isClosed) return
        if (!from.isNullOrBlank() && from != to) {
            PdfiumBridge.migrateSessionAlias(from, to, this)
        } else {
            PdfiumBridge.bindSession(to, this)
        }
    }

    @Synchronized
    override fun close() {
        if (isClosed) return
        isClosed = true
        try {
            if (doc != 0L) {
                PdfiumBridge.recordClose()
                PdfiumBridge.nativeClose(doc)
                doc = 0L
            }
        } finally {
            PdfiumShim.unregister(shimHandle)
            alias?.let { PdfiumBridge.unbindSession(it, this) }
        }
    }

    /** D277: page-count calls are serialized on this PdfiumSession instance. */
    @Synchronized
    override fun pageCount(source: SeekableSource): Int {
        val current = requireDoc()
        // D77/D82/D220: m_GetBlock abort returns 0; nativeCall already propagated this call's failure.
        return nativeCall { PdfiumBridge.nativePageCount(current) }
    }

    @Synchronized
    override fun render(source: SeekableSource, index: Int): RenderedPage =
        renderPage(index, DEFAULT_SCALE)

    /** D176/D188/D220: on-demand higher-resolution re-render under the 4096 px / 16 MP budget. */
    @Synchronized
    override fun renderAtScale(source: SeekableSource, index: Int, scale: Float): RenderedPage =
        renderPage(index, scale)

    /**
     * D180/D193/§3.14.13: PDF cover is page 0, decoded only in memory; skip on failure,
     * but never trigger a temporary document-per-page fallback on a bounded-cache failure (D275).
     */
    @Synchronized
    override fun cover(source: SeekableSource): RenderedPage? =
        try {
            renderPage(0, DEFAULT_SCALE)
        } catch (error: CacheLimitException) {
            throw error
        } catch (error: Throwable) {
            null
        }

    /** D87: outline traversal is outside the pinned shim's resolved symbol set. */
    override fun toc(source: SeekableSource): List<Pair<String, String>> = emptyList()

    private fun requireDoc(): Long {
        val current = doc
        if (isClosed || current == 0L) {
            throw RenderException("PDF session is closed", "SESSION_CLOSED")
        }
        return current
    }

    /** D277: render calls are serialized on this PdfiumSession instance. */
    @Synchronized
    private fun renderPage(index: Int, scale: Float): RenderedPage {
        val current = requireDoc()
        val count = pageCount(source)
        if (index !in 0 until count) {
            throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        }
        // D186: max zoom factor 4x; a non-finite or non-positive scale falls back to 1x in the shim.
        val effectiveScale = if (scale.isFinite()) scale.coerceIn(0.1f, MAX_ZOOM_SCALE) else DEFAULT_SCALE
        var dims = nativeCall { PdfiumBridge.nativeRenderPage(current, index, effectiveScale, ByteArray(0)) }
        if (dims[0] >= 0) throw RenderException("Unexpected PDF render buffer", "INVALID_PDF")
        // D277: [-1, 0] or a short read is a call-scoped failure already thrown by nativeCall.
        val width = -dims[0]
        val height = -dims[1]
        if (width <= 0 || height <= 0) {
            throw RenderException("Unable to measure PDF page", "INVALID_PDF")
        }
        val rgba = ByteArray(width * height * 4)
        dims = nativeCall { PdfiumBridge.nativeRenderPage(current, index, effectiveScale, rgba) }
        if (dims[0] != width || dims[1] != height) {
            throw RenderException("Unable to render PDF page", "INVALID_PDF")
        }
        val png = PdfiumBridge.encodePng(rgba, width, height)
        return RenderedPage(
            kind = "image",
            data = Base64.encodeToString(png, Base64.NO_WRAP),
            width = width,
            height = height,
            locator = pageLocator(index),
            progress = progressFor(index, count),
        )
    }

    private companion object {
        internal const val DEFAULT_SCALE = 1.5f
        const val MAX_ZOOM_SCALE = 4.0f
    }

    internal fun defaultScale(): Float = DEFAULT_SCALE
}

/** D53/D80/D87: PDF pages rendered via app-owned JNI shim over FPDF_LoadCustomDocument. */
object PdfiumBridge : PageRenderer {
    private const val SHIM_LIBRARY = "locus_pdfium_shim"

    private val openCalls = AtomicLong(0L)
    private val closeCalls = AtomicLong(0L)
    private val sessions = ConcurrentHashMap<String, PdfiumSession>()
    private val aliases = ConcurrentHashMap<String, String>()

    init {
        System.loadLibrary(SHIM_LIBRARY)
    }

    // D165/D314: public @JvmStatic externals keep Kotlin from mangling JNI names with $app_debug.
    @JvmStatic external fun nativeOpen(handle: Long, fileLen: Long): Long
    @JvmStatic external fun nativePageCount(doc: Long): Int
    @JvmStatic external fun nativeRenderPage(
        doc: Long,
        index: Int,
        scale: Float,
        outBytes: ByteArray,
    ): IntArray
    @JvmStatic external fun nativeClose(doc: Long)

    /** D194/D220: create the one session-scoped FPDF document handle; failures propagate (D275). */
    @JvmStatic
    fun open(source: SeekableSource, sessionId: String? = null): PdfiumSession {
        val session = PdfiumSession(source)
        if (!sessionId.isNullOrBlank()) bindSession(sessionId, session)
        return session
    }

    /** Resolve an alias chain (old UUID → merged UUID) to the owning session. */
    @JvmStatic
    fun sessionFor(sessionId: String): PdfiumSession? {
        var current = sessionId
        val seen = HashSet<String>()
        while (true) {
            sessions[current]?.let { return it }
            val next = aliases[current] ?: return null
            if (!seen.add(next)) return null
            current = next
        }
    }

    /** D194/D220: re-key a session's alias on backfill; the native document is untouched. */
    @Synchronized @JvmStatic
    fun migrateSessionAlias(from: String, to: String, session: PdfiumSession): Boolean {
        if (session.isClosed) return false
        if (from != to) {
            aliases[from] = to
            if (sessions[from] === session) sessions.remove(from)
        }
        sessions[to] = session
        session.bindAlias(to)
        return true
    }

    @JvmStatic
    fun bindSession(sessionId: String, session: PdfiumSession) {
        migrateSessionAlias(sessionId, sessionId, session)
    }

    @Synchronized @JvmStatic
    fun unbindSession(sessionId: String, session: PdfiumSession) {
        if (sessions[sessionId] === session) sessions.remove(sessionId)
        val current = session.alias
        if (current != null && current != sessionId && sessions[current] === session) {
            sessions.remove(current)
        }
        aliases.entries.removeAll { it.value == sessionId || it.value == current }
    }

    /** D194/D220: debug counters for the one-open/one-close lifecycle receipt. */
    @JvmStatic
    fun debugCounters(): PdfiumLifecycleCounters =
        PdfiumLifecycleCounters(openCalls.get(), closeCalls.get())

    @JvmStatic
    fun debugOpenCalls(): Long = openCalls.get()

    @JvmStatic
    fun debugCloseCalls(): Long = closeCalls.get()

    /** Debug-only reset for deterministic lifecycle receipts. */
    @JvmStatic
    fun resetDebugCounters() {
        openCalls.set(0L)
        closeCalls.set(0L)
    }

    internal fun recordOpen() {
        openCalls.incrementAndGet()
    }

    internal fun recordClose() {
        closeCalls.incrementAndGet()
    }

    /** Transient facade for callers without a reader session (e.g. Recently read covers). */
    private inline fun <T> temporary(source: SeekableSource, block: (PdfiumSession) -> T): T =
        PdfiumSession(source).use(block)

    @Synchronized
    override fun pageCount(source: SeekableSource): Int = temporary(source) { it.pageCount(source) }

    @Synchronized
    override fun render(source: SeekableSource, index: Int): RenderedPage =
        temporary(source) { it.render(source, index) }

    @Synchronized
    override fun renderAtScale(source: SeekableSource, index: Int, scale: Float): RenderedPage =
        temporary(source) { it.renderAtScale(source, index, scale) }

    @Synchronized
    override fun cover(source: SeekableSource): RenderedPage? =
        try {
            temporary(source) { it.cover(source) }
        } catch (e: CacheLimitException) {
            // D180/D193/D275: cover thumbnails skip on failure; no temporary document-per-page fallback.
            null
        }

    /** D87: outline traversal is outside the pinned shim's resolved symbol set. */
    override fun toc(source: SeekableSource): List<Pair<String, String>> = emptyList()

    internal fun encodePng(rgba: ByteArray, width: Int, height: Int): ByteArray {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        try {
            bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
            val out = ByteArrayOutputStream()
            if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) {
                throw RenderException("Unable to encode PDF page", "INVALID_PDF")
            }
            return out.toByteArray()
        } finally {
            bitmap.recycle()
        }
    }
}
