package dev.jjjarder.locusreader.render

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.util.Base64
import com.github.junrar.Archive
import com.github.junrar.exception.RarException
import com.github.junrar.rarfile.FileHeader
import dev.jjjarder.locusreader.source.SeekableSource
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.OutputStream
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.Callable
import java.util.concurrent.ExecutionException
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import kotlin.math.floor
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** D63/D80: random-access CBZ pages via Commons Compress ZipFile over SeekableByteChannel. */
class CbzRenderer : PageRenderer {
    override fun pageCount(source: SeekableSource): Int {
        throwIfCapReached(source)
        return imageEntries(source).size
    }

    override fun render(source: SeekableSource, index: Int): RenderedPage {
        throwIfCapReached(source)
        val names = imageEntries(source)
        val name = names.getOrNull(index) ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        val bytes = readCbzEntry(source, name)
        return BoundedImageCodec.page(
            bytes = bytes,
            name = name,
            index = index,
            count = names.size,
            maxDimension = BoundedImageCodec.DEFAULT_MAX_DIMENSION,
            maxPixels = BoundedImageCodec.DEFAULT_MAX_PIXELS,
        )
    }

    /** D176/D186/D188/D208: on-demand bounded higher-resolution decode, no on-disk tile cache. */
    override fun renderAtScale(source: SeekableSource, index: Int, scale: Float): RenderedPage {
        throwIfCapReached(source)
        val names = imageEntries(source)
        val name = names.getOrNull(index) ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        val bytes = readCbzEntry(source, name)
        val (maxDimension, maxPixels) = ceilingForScale(scale)
        return BoundedImageCodec.page(bytes, name, index, names.size, maxDimension, maxPixels)
    }

    override fun toc(source: SeekableSource): List<Pair<String, String>> {
        throwIfCapReached(source)
        return imageEntries(source).mapIndexed { index, name ->
            name.substringAfterLast('/') to pageLocator(index)
        }
    }

    /** D180/D193/D222: first image in CBZ, bounded in memory only; skip on failure. */
    override fun cover(source: SeekableSource): RenderedPage? =
        try {
            val names = imageEntries(source)
            val name = names.firstOrNull() ?: return null
            BoundedImageCodec.cover(readCbzEntry(source, name), name, names.size)
        } catch (e: Exception) {
            null
        }

    private fun readCbzEntry(source: SeekableSource, name: String): ByteArray =
        openZip(source).use { zip ->
            val entry =
                zip.getEntry(name) ?: throw RenderException("Missing CBZ entry: $name", "INVALID_ARCHIVE")
            try {
                zip.getInputStream(entry).use { ArchiveValidator.readEntryBytes(it, entry.size) }
            } catch (e: IOException) {
                throw RenderException("Unreadable CBZ page: ${e.message}", "INVALID_ARCHIVE")
            }
        }

    private fun imageEntries(source: SeekableSource): List<String> =
        ArchiveValidator.validate(source, "cbz")
            .filter { !it.endsWith('/') && isImageName(it) }
            .sortedWith(naturalNameComparator)
}

/** D39/D62: RAR4 and RAR5 through Junrar over a seekable InputStream adapter. */
class CbrRenderer : PageRenderer {
    override fun pageCount(source: SeekableSource): Int {
        throwIfCapReached(source)
        return ArchiveValidator.openRar(source).use { imageHeaders(it).size }
    }

    override fun render(source: SeekableSource, index: Int): RenderedPage {
        throwIfCapReached(source)
        ArchiveValidator.openRar(source).use { archive ->
            val headers = imageHeaders(archive)
            val header =
                headers.getOrNull(index)
                    ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
            val bytes = extractBounded(archive, header)
            return BoundedImageCodec.page(
                bytes = bytes,
                name = header.fileName,
                index = index,
                count = headers.size,
                maxDimension = BoundedImageCodec.DEFAULT_MAX_DIMENSION,
                maxPixels = BoundedImageCodec.DEFAULT_MAX_PIXELS,
            )
        }
    }

    override fun renderAtScale(source: SeekableSource, index: Int, scale: Float): RenderedPage {
        throwIfCapReached(source)
        ArchiveValidator.openRar(source).use { archive ->
            val headers = imageHeaders(archive)
            val header =
                headers.getOrNull(index)
                    ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
            val bytes = extractBounded(archive, header)
            val (maxDimension, maxPixels) = ceilingForScale(scale)
            return BoundedImageCodec.page(bytes, header.fileName, index, headers.size, maxDimension, maxPixels)
        }
    }

    override fun toc(source: SeekableSource): List<Pair<String, String>> {
        throwIfCapReached(source)
        return ArchiveValidator.openRar(source).use { archive ->
            imageHeaders(archive).mapIndexed { index, header ->
                header.fileName.substringAfterLast('/') to pageLocator(index)
            }
        }
    }

    /** D180/D193/D222: first image in CBR, bounded in memory only; skip on failure. */
    override fun cover(source: SeekableSource): RenderedPage? =
        try {
            ArchiveValidator.openRar(source).use { archive ->
                val headers = imageHeaders(archive)
                val header = headers.firstOrNull() ?: return null
                BoundedImageCodec.cover(extractBounded(archive, header), header.fileName, headers.size)
            }
        } catch (e: Exception) {
            null
        }

    private fun imageHeaders(archive: Archive): List<FileHeader> {
        ArchiveValidator.validateRar(archive)
        return archive.fileHeaders
            .filter { !it.isDirectory && isImageName(it.fileName) }
            .sortedWith(compareBy(naturalNameComparator) { it.fileName })
    }

    /** D33/D65: enforce byte limits during extraction; Junrar wraps stream errors in RarException. */
    private fun extractBounded(archive: Archive, header: FileHeader): ByteArray {
        val limit = minOf(header.fullUnpackSize, ArchiveValidator.MAX_ENTRY_READ_BYTES)
        if (limit < 0 || limit > Int.MAX_VALUE - 8) {
            throw RenderException("CBR entry has unsafe unpack size", "UNSAFE_ARCHIVE")
        }
        val out = BoundedOutputStream(limit)
        try {
            archive.extractFile(header, out)
        } catch (e: RarException) {
            rethrowBoundFailure(e)
        } catch (e: IOException) {
            rethrowBoundFailure(e)
        }
        return out.toByteArray()
    }

    private fun rethrowBoundFailure(e: Throwable): Nothing {
        var cause: Throwable? = e
        while (cause != null) {
            if (cause is RenderException && cause.code == "UNSAFE_ARCHIVE") throw cause
            cause = cause.cause
        }
        throw RenderException("Unreadable CBR page: ${e.message}", "INVALID_ARCHIVE")
    }

    /** D33: rejects a write past [limit] before allocating for it, so a bomb cannot grow memory. */
    private class BoundedOutputStream(private val limit: Long) : OutputStream() {
        private val chunks = ArrayList<ByteArray>()
        private var count = 0L

        override fun write(b: Int) = write(byteArrayOf(b.toByte()), 0, 1)

        override fun write(b: ByteArray, off: Int, len: Int) {
            if (off < 0 || len < 0 || off + len > b.size) throw IndexOutOfBoundsException()
            if (len.toLong() > limit - count) {
                throw RenderException("CBR entry exceeds declared size", "UNSAFE_ARCHIVE")
            }
            var remaining = len
            var pos = off
            while (remaining > 0) {
                val size = minOf(remaining, CHUNK_BYTES)
                val chunk = ByteArray(size)
                System.arraycopy(b, pos, chunk, 0, size)
                chunks += chunk
                pos += size
                remaining -= size
            }
            count += len
        }

        fun toByteArray(): ByteArray {
            val out = ByteArray(count.toInt())
            var pos = 0
            for (chunk in chunks) {
                System.arraycopy(chunk, 0, out, pos, chunk.size)
                pos += chunk.size
            }
            return out
        }

        private companion object {
            const val CHUNK_BYTES = 64 * 1024
        }
    }
}

internal fun isImageName(name: String): Boolean {
    val lower = name.substringAfterLast('/').lowercase()
    return lower.endsWith(".jpg") || lower.endsWith(".jpeg") ||
        lower.endsWith(".png") || lower.endsWith(".gif") ||
        lower.endsWith(".webp") || lower.endsWith(".bmp")
}

internal fun isJpegName(name: String): Boolean {
    val lower = name.lowercase()
    return lower.endsWith(".jpg") || lower.endsWith(".jpeg")
}

/** D176/D188/D208: zoom scale maps to a 2048..4096 px / <=16 MP bounded re-decode ceiling. */
internal fun ceilingForScale(scale: Float): Pair<Int, Int> {
    val clamped = if (scale.isNaN() || scale.isInfinite()) 1f else scale.coerceIn(1f, 4f)
    val maxDimension =
        if (clamped <= 1f) {
            BoundedImageCodec.DEFAULT_MAX_DIMENSION
        } else {
            minOf(
                BoundedImageCodec.ZOOM_MAX_DIMENSION,
                (BoundedImageCodec.DEFAULT_MAX_DIMENSION.toFloat() * clamped).roundToInt(),
            )
        }
    val maxPixels =
        minOf(
            BoundedImageCodec.ZOOM_MAX_PIXELS.toLong(),
            maxDimension.toLong() * maxDimension.toLong(),
        ).toInt()
    return maxDimension to maxPixels
}

/** D193/D207/D208: bounded integer target dimensions, never upscaling and never exceeding either cap. */
internal fun boundedTargetSize(width: Int, height: Int, maxDimension: Int, maxPixels: Int): Pair<Int, Int> {
    if (width <= 0 || height <= 0 || maxDimension <= 0 || maxPixels <= 0) {
        throw RenderException("Invalid image dimensions", "INVALID_IMAGE")
    }
    val sourcePixels = width.toDouble() * height.toDouble()
    val dimScale = minOf(1.0, maxDimension.toDouble() / maxOf(width, height).toDouble())
    val pixelScale = minOf(1.0, sqrt(maxPixels.toDouble() / sourcePixels))
    val scale = minOf(dimScale, pixelScale)
    var targetWidth = floor(width.toDouble() * scale).toInt().coerceIn(1, maxDimension)
    var targetHeight = floor(height.toDouble() * scale).toInt().coerceIn(1, maxDimension)
    while (targetWidth.toLong() * targetHeight.toLong() > maxPixels) {
        targetWidth = (targetWidth * 9 / 10).coerceAtLeast(1)
        targetHeight = (targetHeight * 9 / 10).coerceAtLeast(1)
    }
    return targetWidth to targetHeight
}

/** D193/D208/D222: shared bounded ImageDecoder path for CBZ, CBR, folders, and covers; memory only. */
internal object BoundedImageCodec {
    const val DEFAULT_MAX_DIMENSION = 2048
    const val DEFAULT_MAX_PIXELS = DEFAULT_MAX_DIMENSION * DEFAULT_MAX_DIMENSION
    const val ZOOM_MAX_DIMENSION = 4096
    const val ZOOM_MAX_PIXELS = 16 * 1024 * 1024
    const val COVER_DEADLINE_MS = 250L
    private const val JPEG_QUALITY = 90

    // D207: one daemon worker and one waiting slot; overload skips the cover instead of growing memory.
    private val coverExecutor =
        ThreadPoolExecutor(
            1,
            1,
            0L,
            TimeUnit.MILLISECONDS,
            ArrayBlockingQueue(1),
            { runnable -> Thread(runnable, "locus-cover-decode").apply { isDaemon = true } },
            ThreadPoolExecutor.AbortPolicy(),
        )

    fun page(
        bytes: ByteArray,
        name: String,
        index: Int,
        count: Int,
        maxDimension: Int,
        maxPixels: Int,
    ): RenderedPage {
        val encoded = encodeBounded(bytes, name, maxDimension, maxPixels)
        return RenderedPage(
            kind = "image",
            data = Base64.encodeToString(encoded.bytes, Base64.NO_WRAP),
            width = encoded.width,
            height = encoded.height,
            locator = pageLocator(index),
            progress = progressFor(index, count),
        )
    }

    /** D207/AC-211/AC-212: 250 ms deadline, skip on timeout or decode failure. */
    fun cover(bytes: ByteArray, name: String, count: Int): RenderedPage? {
        val future =
            try {
                coverExecutor.submit(
                    Callable {
                        page(bytes, name, 0, count, DEFAULT_MAX_DIMENSION, DEFAULT_MAX_PIXELS)
                    },
                )
            } catch (e: RejectedExecutionException) {
                return null
            }
        return try {
            future.get(COVER_DEADLINE_MS, TimeUnit.MILLISECONDS)
        } catch (e: TimeoutException) {
            future.cancel(true)
            null
        } catch (e: ExecutionException) {
            null
        } catch (e: InterruptedException) {
            Thread.currentThread().interrupt()
            null
        }
    }

    fun encodeBounded(bytes: ByteArray, name: String, maxDimension: Int, maxPixels: Int): EncodedImage {
        val bitmap =
            try {
                ImageDecoder.decodeBitmap(ImageDecoder.createSource(bytes)) { decoder, info, _ ->
                    val (targetWidth, targetHeight) =
                        boundedTargetSize(info.size.width, info.size.height, maxDimension, maxPixels)
                    decoder.setTargetSize(targetWidth, targetHeight)
                    decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE)
                    decoder.setOnPartialImageListener { false }
                }
            } catch (e: Exception) {
                throw RenderException("Unable to decode image: $name", "INVALID_IMAGE")
            }
        return try {
            val format = if (bitmap.hasAlpha()) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
            val quality = if (format == Bitmap.CompressFormat.JPEG) JPEG_QUALITY else 100
            val out = ByteArrayOutputStream()
            val ok = bitmap.compress(format, quality, out)
            if (!ok) throw RenderException("Unable to encode image: $name", "INVALID_IMAGE")
            EncodedImage(out.toByteArray(), bitmap.width, bitmap.height)
        } finally {
            bitmap.recycle()
        }
    }
}

internal data class EncodedImage(val bytes: ByteArray, val width: Int, val height: Int)
