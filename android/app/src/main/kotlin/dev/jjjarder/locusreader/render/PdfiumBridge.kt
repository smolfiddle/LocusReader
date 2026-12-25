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
 */
object PdfiumShim {
    private const val MAX_BLOCK = 4L * 1024 * 1024
    private val sources = ConcurrentHashMap<Long, SeekableSource>()
    private val nextHandle = AtomicLong(1L)
    @Volatile private var lastFailure: Exception? = null

    @JvmStatic
    fun register(source: SeekableSource): Long {
        val handle = nextHandle.getAndIncrement()
        sources[handle] = source
        return handle
    }

    @JvmStatic
    fun unregister(handle: Long) {
        sources.remove(handle)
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
            lastFailure = e
            0
        } catch (e: SourceException) {
            lastFailure = e
            0
        } catch (e: Exception) {
            lastFailure = e
            0
        }
    }

    internal fun clearFailure() {
        lastFailure = null
    }

    internal fun takeFailure(): Exception? {
        val failure = lastFailure
        lastFailure = null
        return failure
    }
}

/** D53/D80/D87: PDF pages rendered via app-owned JNI shim over FPDF_LoadCustomDocument. */
object PdfiumBridge : PageRenderer {
    private const val SHIM_LIBRARY = "locus_pdfium_shim"
    private const val RENDER_SCALE = 1.5f

    init {
        System.loadLibrary(SHIM_LIBRARY)
    }

    @JvmStatic private external fun nativeOpen(handle: Long, fileLen: Long): Long
    @JvmStatic private external fun nativePageCount(doc: Long): Int
    @JvmStatic private external fun nativeRenderPage(
        doc: Long,
        index: Int,
        scale: Float,
        outBytes: ByteArray,
    ): IntArray

    @JvmStatic private external fun nativeClose(doc: Long)

    @Synchronized
    override fun pageCount(source: SeekableSource): Int {
        val (doc, handle) = openDocument(source)
        try {
            val count = nativePageCount(doc)
            if (count <= 0) PdfiumShim.takeFailure()?.let { throw it }
            return count
        } finally {
            closeDocument(doc, handle)
        }
    }

    @Synchronized
    override fun render(source: SeekableSource, index: Int): RenderedPage {
        val (doc, handle) = openDocument(source)
        try {
            val count = nativePageCount(doc)
            if (count <= 0) PdfiumShim.takeFailure()?.let { throw it }
            if (count <= 0 || index !in 0 until count) {
                throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
            }
            var dims = nativeRenderPage(doc, index, RENDER_SCALE, ByteArray(0))
            if (dims[0] >= 0) throw RenderException("Unexpected PDF render buffer", "INVALID_PDF")
            // D77/D82: [-1, 0] means a getBlock failure; propagate the captured cap/source error.
            PdfiumShim.takeFailure()?.let { throw it }
            val width = -dims[0]
            val height = -dims[1]
            if (width <= 0 || height <= 0) {
                throw RenderException("Unable to measure PDF page", "INVALID_PDF")
            }
            val rgba = ByteArray(width * height * 4)
            dims = nativeRenderPage(doc, index, RENDER_SCALE, rgba)
            if (dims[0] != width || dims[1] != height) {
                PdfiumShim.takeFailure()?.let { throw it }
                throw RenderException("Unable to render PDF page", "INVALID_PDF")
            }
            val png = encodePng(rgba, width, height)
            return RenderedPage(
                kind = "image",
                data = Base64.encodeToString(png, Base64.NO_WRAP),
                width = width,
                height = height,
                locator = pageLocator(index),
                progress = progressFor(index, count),
            )
        } finally {
            closeDocument(doc, handle)
        }
    }

    /** D87: outline traversal is outside the pinned shim's resolved symbol set. */
    override fun toc(source: SeekableSource): List<Pair<String, String>> = emptyList()

    private fun openDocument(source: SeekableSource): Pair<Long, Long> {
        PdfiumShim.clearFailure()
        val handle = PdfiumShim.register(source)
        val doc = nativeOpen(handle, source.size())
        if (doc == 0L) {
            PdfiumShim.unregister(handle)
            PdfiumShim.takeFailure()?.let { throw it }
            throw RenderException("Unable to load PDF document", "INVALID_PDF")
        }
        return doc to handle
    }

    private fun closeDocument(doc: Long, handle: Long) {
        try {
            nativeClose(doc)
        } finally {
            PdfiumShim.unregister(handle)
        }
    }

    private fun encodePng(rgba: ByteArray, width: Int, height: Int): ByteArray {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
        val out = ByteArrayOutputStream()
        val ok = bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
        bitmap.recycle()
        if (!ok) throw RenderException("Unable to encode PDF page", "INVALID_PDF")
        return out.toByteArray()
    }
}
