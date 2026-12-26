package dev.jjjarder.locusreader.render

import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import java.io.FileInputStream

/** D45/D61/D95/D193: decodes tree-grant image children in place, in filename order, with no copy. */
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

    fun render(index: Int): RenderedPage = renderAtScale(index, 1f)

    /** D176/D186/D188/D208: bounded on-demand re-decode capped at 4096 px and 16 MP, no disk cache. */
    fun renderAtScale(index: Int, scale: Float): RenderedPage {
        val (name, uri) =
            ordered.getOrNull(index)
                ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        val (maxDimension, maxPixels) = ceilingForScale(scale)
        return decodeChild(uri, name) { bytes ->
            BoundedImageCodec.page(bytes, name, index, ordered.size, maxDimension, maxPixels)
        }
    }

    /** D180/D193/D222: first image in folder, bounded in memory only; skip on failure. */
    fun cover(): RenderedPage? {
        val (name, uri) = ordered.firstOrNull() ?: return null
        return try {
            decodeChild(uri, name) { bytes ->
                BoundedImageCodec.cover(bytes, name, ordered.size)
            }
        } catch (e: Exception) {
            null
        }
    }

    fun toc(): List<Pair<String, String>> =
        ordered.mapIndexed { index, (name, _) -> name to pageLocator(index) }

    /** D32: read-only PFD; bounded byte read keeps the same ImageDecoder path as CBZ/CBR entries. */
    private fun <T> decodeChild(uri: Uri, name: String, decode: (ByteArray) -> T): T {
        val descriptor =
            resolver.openFileDescriptor(uri, "r")
                ?: throw RenderException("Image unavailable: $name", "SOURCE_UNAVAILABLE")
        return descriptor.use { pfd ->
            val bytes =
                FileInputStream(pfd.fileDescriptor).use {
                    ArchiveValidator.readEntryBytes(it, Long.MAX_VALUE)
                }
            decode(bytes)
        }
    }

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
}
