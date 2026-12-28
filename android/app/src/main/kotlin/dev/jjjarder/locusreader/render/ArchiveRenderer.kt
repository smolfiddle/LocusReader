package dev.jjjarder.locusreader.render

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.util.Base64
import dev.jjjarder.locusreader.source.SeekableSource
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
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

/** D63/D80/D263/D281: random-access CBZ pages via cached ZipFile central directory. */
class CbzRenderer : PageRenderer {
    @Volatile
    private var activeSource: SeekableSource? = null

    override fun pageCount(source: SeekableSource): Int {
        throwIfCapReached(source)
        activeSource = source
        return ArchiveSessionCache.zip(source).imageNames().size
    }

    override fun render(source: SeekableSource, index: Int): RenderedPage {
        throwIfCapReached(source)
        activeSource = source
        val names = ArchiveSessionCache.zip(source).imageNames()
        val name = names.getOrNull(index) ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        return BoundedImageCodec.page(
            bytes = ArchiveSessionCache.zip(source).readEntry(name),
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
        activeSource = source
        val session = ArchiveSessionCache.zip(source)
        val names = session.imageNames()
        val name = names.getOrNull(index) ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        val (maxDimension, maxPixels) = ceilingForScale(scale)
        return BoundedImageCodec.page(session.readEntry(name), name, index, names.size, maxDimension, maxPixels)
    }

    override fun toc(source: SeekableSource): List<Pair<String, String>> {
        throwIfCapReached(source)
        activeSource = source
        return ArchiveSessionCache.zip(source).imageNames().mapIndexed { index, name ->
            name.substringAfterLast('/') to pageLocator(index)
        }
    }

    /** D180/D193/D222: first image in CBZ, bounded in memory only; skip on failure. */
    override fun cover(source: SeekableSource): RenderedPage? =
        try {
            activeSource = source
            val session = ArchiveSessionCache.zip(source)
            val names = session.imageNames()
            val name = names.firstOrNull() ?: return null
            BoundedImageCodec.cover(session.readEntry(name), name, names.size)
        } catch (e: Exception) {
            null
        }

    /** D263/D281: explicit session handle release. */
    fun close() {
        activeSource?.let { ArchiveValidator.close(it) }
        activeSource = null
    }
}

/** D39/D62/D279: RAR4 and RAR5 through a custom Junrar Volume over SeekableSource. */
class CbrRenderer : PageRenderer {
    @Volatile
    private var activeSource: SeekableSource? = null

    override fun pageCount(source: SeekableSource): Int {
        throwIfCapReached(source)
        activeSource = source
        return ArchiveSessionCache.rar(source).imageHeaders().size
    }

    override fun render(source: SeekableSource, index: Int): RenderedPage {
        throwIfCapReached(source)
        activeSource = source
        val session = ArchiveSessionCache.rar(source)
        val headers = session.imageHeaders()
        val header = headers.getOrNull(index) ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        return BoundedImageCodec.page(
            bytes = session.extract(header),
            name = header.fileName,
            index = index,
            count = headers.size,
            maxDimension = BoundedImageCodec.DEFAULT_MAX_DIMENSION,
            maxPixels = BoundedImageCodec.DEFAULT_MAX_PIXELS,
        )
    }

    override fun renderAtScale(source: SeekableSource, index: Int, scale: Float): RenderedPage {
        throwIfCapReached(source)
        activeSource = source
        val session = ArchiveSessionCache.rar(source)
        val headers = session.imageHeaders()
        val header = headers.getOrNull(index) ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        val (maxDimension, maxPixels) = ceilingForScale(scale)
        return BoundedImageCodec.page(session.extract(header), header.fileName, index, headers.size, maxDimension, maxPixels)
    }

    override fun toc(source: SeekableSource): List<Pair<String, String>> {
        throwIfCapReached(source)
        activeSource = source
        return ArchiveSessionCache.rar(source).imageNames().mapIndexed { index, name ->
            name.substringAfterLast('/') to pageLocator(index)
        }
    }

    /** D180/D193/D222: first image in CBR, bounded in memory only; skip on failure. */
    override fun cover(source: SeekableSource): RenderedPage? =
        try {
            activeSource = source
            val session = ArchiveSessionCache.rar(source)
            val headers = session.imageHeaders()
            val header = headers.firstOrNull() ?: return null
            BoundedImageCodec.cover(session.extract(header), header.fileName, headers.size)
        } catch (e: Exception) {
            null
        }

    /** D263/D281: explicit session handle release. */
    fun close() {
        activeSource?.let { ArchiveValidator.close(it) }
        activeSource = null
    }
}

internal fun isImageName(name: String): Boolean {
    val lower = name.substringAfterLast('/').substringAfterLast('\\').lowercase()
    return lower.endsWith(".jpg") || lower.endsWith(".jpeg") ||
        lower.endsWith(".png") || lower.endsWith(".gif") ||
        lower.endsWith(".webp") || lower.endsWith(".bmp") ||
        lower.endsWith(".heic") || lower.endsWith(".heif")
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
    ): RenderedPage = page(ImageDecoder.createSource(ByteBuffer.wrap(bytes)), name, index, count, maxDimension, maxPixels)

    fun page(
        source: ImageDecoder.Source,
        name: String,
        index: Int,
        count: Int,
        maxDimension: Int,
        maxPixels: Int,
    ): RenderedPage {
        val encoded = encodeBounded(source, name, maxDimension, maxPixels)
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
    fun cover(bytes: ByteArray, name: String, count: Int): RenderedPage? =
        cover(ImageDecoder.createSource(ByteBuffer.wrap(bytes)), name, count)

    fun cover(source: ImageDecoder.Source, name: String, count: Int): RenderedPage? {
        val future =
            try {
                coverExecutor.submit(
                    Callable {
                        page(source, name, 0, count, DEFAULT_MAX_DIMENSION, DEFAULT_MAX_PIXELS)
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

    fun encodeBounded(bytes: ByteArray, name: String, maxDimension: Int, maxPixels: Int): EncodedImage =
        encodeBounded(ImageDecoder.createSource(ByteBuffer.wrap(bytes)), name, maxDimension, maxPixels)

    fun encodeBounded(source: ImageDecoder.Source, name: String, maxDimension: Int, maxPixels: Int): EncodedImage {
        val bitmap =
            try {
                ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                    val (targetWidth, targetHeight) =
                        boundedTargetSize(info.size.width, info.size.height, maxDimension, maxPixels)
                    decoder.setTargetSize(targetWidth, targetHeight)
                    decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE)
                    decoder.setOnPartialImageListener { false }
                }
            } catch (_: OutOfMemoryError) {
                // D280: bounded failure code instead of an uncaught VM error.
                throw RenderException("Unable to decode image: $name", "ENTRY_TOO_LARGE")
            } catch (e: Exception) {
                throw RenderException("Unable to decode image: $name", "INVALID_IMAGE")
            }
        return try {
            val format = if (bitmap.hasAlpha()) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
            val quality = if (format == Bitmap.CompressFormat.JPEG) JPEG_QUALITY else 100
            val out = ByteArrayOutputStream()
            try {
                val ok = bitmap.compress(format, quality, out)
                if (!ok) throw RenderException("Unable to encode image: $name", "INVALID_IMAGE")
                EncodedImage(out.toByteArray(), bitmap.width, bitmap.height)
            } catch (_: OutOfMemoryError) {
                throw RenderException("Unable to encode image: $name", "ENTRY_TOO_LARGE")
            }
        } finally {
            bitmap.recycle()
        }
    }
}

internal data class EncodedImage(val bytes: ByteArray, val width: Int, val height: Int)
