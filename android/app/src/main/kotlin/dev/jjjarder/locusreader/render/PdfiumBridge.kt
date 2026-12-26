package dev.jjjarder.locusreader.render

import android.graphics.Bitmap
import android.util.Base64
import dev.jjjarder.locusreader.source.CacheLimitException
import dev.jjjarder.locusreader.source.SeekableSource
import dev.jjjarder.locusreader.source.SourceException
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong

/**
 * D87: static handle table backing the C m_GetBlock callback into SeekableSource.read.
 * PdfiumCore (hard-coded pread) is never used.
 * D220: failures are captured per handle, never in static shared state, so an
 * error on one PdfiumSession cannot be attributed to another session.
 */
object PdfiumShim {
    private const val MAX_BLOCK = 4L * 1024 * 1024
    private val sources = ConcurrentHashMap<Long, SeekableSource>()
    private val failures = ConcurrentHashMap<Long, Exception>()
    private val nextHandle = AtomicLong(1L)

    @JvmStatic
    fun register(source: SeekableSource): Long {
        val handle = nextHandle.getAndIncrement()
        sources[handle] = source
        failures.remove(handle)
        return handle
    }

    @JvmStatic
    fun unregister(handle: Long) {
        sources.remove(handle)
        failures.remove(handle)
    }

    /** Called by liblocus_pdfium_shim.so on Pdfium's worker; 0 signals EOF/error to Pdfium. */
    @JvmStatic
    fun readBlock(handle: Long, position: Long, buffer: ByteArray, size: Int): Int {
        val source = sources[handle] ?: return 0
        if (size <= 0 || position < 0) return 0
        val end = source.size()
        if (position >= end) return 0
        val length = minOf(size.toLong(), end - position, MAX_BLOCK).toInt()
        return try {
            val bytes = source.read(position, length)
            System.arraycopy(bytes, 0, buffer, 0, bytes.size)
            bytes.size
        } catch (e: CacheLimitException) {
            failures[handle] = e
            0
        } catch (e: SourceException) {
            failures[handle] = e
            0
        } catch (e: Exception) {
            failures[handle] = e
            0
        }
    }

    /** D220: consume only the failure captured for [handle]. */
    internal fun takeFailure(handle: Long): Exception? = failures.remove(handle)

    internal fun clearFailure(handle: Long) {
        failures.remove(handle)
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
        PdfiumBridge.recordOpen()
        doc = PdfiumBridge.nativeOpen(shimHandle, source.size())
        if (doc == 0L) {
            isClosed = true
            PdfiumShim.unregister(shimHandle)
            PdfiumShim.takeFailure(shimHandle)?.let { throw it }
            throw RenderException("Unable to load PDF document", "INVALID_PDF")
        }
        // A successfully loaded document must not carry a stale load-time failure into renders.
        PdfiumShim.clearFailure(shimHandle)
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

    override fun pageCount(source: SeekableSource): Int {
        val current = requireDoc()
        val count = PdfiumBridge.nativePageCount(current)
        // D77/D82/D220: a getBlock abort returns 0; propagate this handle's captured cap/source error.
        if (count <= 0) PdfiumShim.takeFailure(shimHandle)?.let { throw it }
        return count
    }

    override fun render(source: SeekableSource, index: Int): RenderedPage =
        renderPage(index, DEFAULT_SCALE)

    /** D176/D188/D220: on-demand higher-resolution re-render under the 4096 px / 16 MP budget. */
    override fun renderAtScale(source: SeekableSource, index: Int, scale: Float): RenderedPage =
        renderPage(index, scale)

    /** D180/D193/§3.14.13: PDF cover is page 0, decoded only in memory; skip on failure. */
    override fun cover(source: SeekableSource): RenderedPage? =
        runCatching { renderPage(0, DEFAULT_SCALE) }.getOrNull()

    /** D87: outline traversal is outside the pinned shim's resolved symbol set. */
    override fun toc(source: SeekableSource): List<Pair<String, String>> = emptyList()

    private fun requireDoc(): Long {
        val current = doc
        if (isClosed || current == 0L) {
            throw RenderException("PDF session is closed", "SESSION_CLOSED")
        }
        return current
    }

    private fun renderPage(index: Int, scale: Float): RenderedPage {
        val current = requireDoc()
        val count = pageCount(source)
        if (index !in 0 until count) {
            throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        }
        // D186: max zoom factor 4x; a non-finite or non-positive scale falls back to 1x in the shim.
        val effectiveScale = if (scale.isFinite()) scale.coerceIn(0.1f, MAX_ZOOM_SCALE) else DEFAULT_SCALE
        var dims = PdfiumBridge.nativeRenderPage(current, index, effectiveScale, ByteArray(0))
        if (dims[0] >= 0) throw RenderException("Unexpected PDF render buffer", "INVALID_PDF")
        // D77/D82/D220: [-1, 0] means a getBlock failure on this session's handle.
        PdfiumShim.takeFailure(shimHandle)?.let { throw it }
        val width = -dims[0]
        val height = -dims[1]
        if (width <= 0 || height <= 0) {
            throw RenderException("Unable to measure PDF page", "INVALID_PDF")
        }
        val rgba = ByteArray(width * height * 4)
        dims = PdfiumBridge.nativeRenderPage(current, index, effectiveScale, rgba)
        if (dims[0] != width || dims[1] != height) {
            PdfiumShim.takeFailure(shimHandle)?.let { throw it }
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
        const val DEFAULT_SCALE = 1.5f
        const val MAX_ZOOM_SCALE = 4.0f
    }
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

    @JvmStatic internal external fun nativeOpen(handle: Long, fileLen: Long): Long
    @JvmStatic internal external fun nativePageCount(doc: Long): Int
    @JvmStatic internal external fun nativeRenderPage(
        doc: Long,
        index: Int,
        scale: Float,
        outBytes: ByteArray,
    ): IntArray
    @JvmStatic internal external fun nativeClose(doc: Long)

    /** D194/D220: create the one session-scoped FPDF document handle. */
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

    /** Transient facade for callers without a reader session; closes its FPDF document on return. */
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
        temporary(source) { it.cover(source) }

    /** D87: outline traversal is outside the pinned shim's resolved symbol set. */
    override fun toc(source: SeekableSource): List<Pair<String, String>> = emptyList()

    internal fun encodePng(rgba: ByteArray, width: Int, height: Int): ByteArray {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
        val out = ByteArrayOutputStream()
        val ok = bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
        bitmap.recycle()
        if (!ok) throw RenderException("Unable to encode PDF page", "INVALID_PDF")
        return out.toByteArray()
    }
}
