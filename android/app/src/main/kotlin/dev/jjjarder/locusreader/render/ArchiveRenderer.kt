package dev.jjjarder.locusreader.render

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.util.Base64
import com.github.junrar.Archive
import com.github.junrar.exception.RarException
import com.github.junrar.rarfile.FileHeader
import dev.jjjarder.locusreader.source.SeekableSource
import java.io.ByteArrayOutputStream
import java.io.IOException

/** D63/D80: random-access CBZ pages via Commons Compress ZipFile over SeekableByteChannel. */
class CbzRenderer : PageRenderer {
    override fun pageCount(source: SeekableSource): Int = imageEntries(source).size

    override fun render(source: SeekableSource, index: Int): RenderedPage {
        val names = imageEntries(source)
        val name = names.getOrNull(index) ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        openZip(source).use { zip ->
            val entry =
                zip.getEntry(name) ?: throw RenderException("Missing CBZ entry: $name", "INVALID_ARCHIVE")
            val bytes =
                try {
                    zip.getInputStream(entry).use { ArchiveValidator.readEntryBytes(it, entry.size) }
                } catch (e: IOException) {
                    throw RenderException("Unreadable CBZ page: ${e.message}", "INVALID_ARCHIVE")
                }
            return encodeImagePage(bytes, name, index, names.size)
        }
    }

    override fun toc(source: SeekableSource): List<Pair<String, String>> =
        imageEntries(source).mapIndexed { index, name ->
            name.substringAfterLast('/') to pageLocator(index)
        }

    private fun imageEntries(source: SeekableSource): List<String> =
        ArchiveValidator.validate(source, "cbz")
            .filter { !it.endsWith('/') && isImageName(it) }
            .sortedWith(naturalNameComparator)
}

/** D39/D62: RAR4 and RAR5 through Junrar over a seekable InputStream adapter. */
class CbrRenderer : PageRenderer {
    override fun pageCount(source: SeekableSource): Int =
        ArchiveValidator.openRar(source).use { imageHeaders(it).size }

    override fun render(source: SeekableSource, index: Int): RenderedPage {
        ArchiveValidator.openRar(source).use { archive ->
            val headers = imageHeaders(archive)
            val header =
                headers.getOrNull(index)
                    ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
            val bytes = extractBounded(archive, header)
            return encodeImagePage(bytes, header.fileName, index, headers.size)
        }
    }

    override fun toc(source: SeekableSource): List<Pair<String, String>> =
        ArchiveValidator.openRar(source).use { archive ->
            imageHeaders(archive).mapIndexed { index, header ->
                header.fileName.substringAfterLast('/') to pageLocator(index)
            }
        }

    private fun imageHeaders(archive: Archive): List<FileHeader> {
        ArchiveValidator.validateRar(archive)
        return archive.fileHeaders
            .filter { !it.isDirectory && isImageName(it.fileName) }
            .sortedWith(compareBy(naturalNameComparator) { it.fileName })
    }

    private fun extractBounded(archive: Archive, header: FileHeader): ByteArray {
        val out = ByteArrayOutputStream(header.fullUnpackSize.coerceAtMost(64 * 1024).toInt())
        try {
            archive.extractFile(header, out)
        } catch (e: RarException) {
            throw RenderException("Unreadable CBR page: ${e.message}", "INVALID_ARCHIVE")
        } catch (e: IOException) {
            throw RenderException("Unreadable CBR page: ${e.message}", "INVALID_ARCHIVE")
        }
        val bytes = out.toByteArray()
        if (bytes.size > header.fullUnpackSize ||
            bytes.size > ArchiveValidator.MAX_ENTRY_READ_BYTES
        ) {
            throw RenderException("CBR entry exceeds declared size", "UNSAFE_ARCHIVE")
        }
        return bytes
    }
}

/** D45/D61/D95: decodes tree-grant image children in place, in filename order, with no copy. */
class ImageFolderRenderer(
    private val childUris: List<Uri>,
    private val resolver: ContentResolver,
) {
    private val ordered: List<Pair<String, Uri>> by lazy {
        childUris
            .map { displayName(it) to it }
            .filter { (name, _) -> isImageName(name) }
            .sortedWith(compareBy(naturalNameComparator) { it.first })
    }

    fun pageCount(): Int = ordered.size

    fun names(): List<String> = ordered.map { it.first }

    fun render(index: Int): RenderedPage {
        val (name, uri) =
            ordered.getOrNull(index)
                ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        val descriptor =
            resolver.openFileDescriptor(uri, "r")
                ?: throw RenderException("Image unavailable: $name", "SOURCE_UNAVAILABLE")
        return descriptor.use { pfd ->
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFileDescriptor(pfd.fileDescriptor, null, bounds)
            val longest = maxOf(bounds.outWidth, bounds.outHeight)
            val sample = if (longest > MAX_IMAGE_DIMENSION) {
                (longest + MAX_IMAGE_DIMENSION - 1) / MAX_IMAGE_DIMENSION
            } else {
                1
            }
            val decoded =
                BitmapFactory.decodeFileDescriptor(
                    pfd.fileDescriptor,
                    null,
                    BitmapFactory.Options().apply { inSampleSize = sample },
                ) ?: throw RenderException("Unable to decode image: $name", "INVALID_IMAGE")
            val width = decoded.width
            val height = decoded.height
            val jpeg = isJpegName(name) || bounds.outMimeType == "image/jpeg"
            val format = if (jpeg) Bitmap.CompressFormat.JPEG else Bitmap.CompressFormat.PNG
            val out = ByteArrayOutputStream()
            val encoded = decoded.compress(format, if (jpeg) 90 else 100, out)
            decoded.recycle()
            if (!encoded) throw RenderException("Unable to encode image: $name", "INVALID_IMAGE")
            RenderedPage(
                kind = "image",
                data = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP),
                width = width,
                height = height,
                locator = pageLocator(index),
                progress = progressFor(index, ordered.size),
            )
        }
    }

    fun toc(): List<Pair<String, String>> =
        ordered.mapIndexed { index, (name, _) -> name to pageLocator(index) }

    private fun displayName(uri: Uri): String {
        val documentId = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull()
        val fromId = documentId?.substringAfterLast(':')
        if (!fromId.isNullOrBlank()) return fromId
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (column >= 0) cursor.getString(column)?.let { return it }
            }
        }
        return uri.lastPathSegment ?: uri.toString()
    }

    private companion object {
        const val MAX_IMAGE_DIMENSION = 2048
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

/** Keeps stored PNG/JPEG bytes verbatim; other formats are decoded into PNG in memory only. */
private fun encodeImagePage(
    bytes: ByteArray,
    name: String,
    index: Int,
    count: Int,
): RenderedPage {
    val isJpeg = bytes.size >= 3 &&
        bytes[0] == 0xFF.toByte() && bytes[1] == 0xD8.toByte() && bytes[2] == 0xFF.toByte()
    val isPng = bytes.size >= 8 &&
        bytes[0] == 0x89.toByte() && bytes[1] == 0x50.toByte() &&
        bytes[2] == 0x4E.toByte() && bytes[3] == 0x47.toByte()
    val output =
        if (isJpeg || isPng) {
            bytes
        } else {
            val bitmap =
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                    ?: throw RenderException("Unsupported image entry: $name", "INVALID_IMAGE")
            val out = ByteArrayOutputStream()
            val ok = bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
            val width = bitmap.width
            val height = bitmap.height
            bitmap.recycle()
            if (!ok) throw RenderException("Unable to encode image: $name", "INVALID_IMAGE")
            return RenderedPage(
                kind = "image",
                data = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP),
                width = width,
                height = height,
                locator = pageLocator(index),
                progress = progressFor(index, count),
            )
        }
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeByteArray(output, 0, output.size, bounds)
    return RenderedPage(
        kind = "image",
        data = Base64.encodeToString(output, Base64.NO_WRAP),
        width = bounds.outWidth,
        height = bounds.outHeight,
        locator = pageLocator(index),
        progress = progressFor(index, count),
    )
}
