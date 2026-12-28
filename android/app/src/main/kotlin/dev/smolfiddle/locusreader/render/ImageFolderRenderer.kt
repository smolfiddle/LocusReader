package dev.smolfiddle.locusreader.render

import android.content.ContentResolver
import android.content.res.AssetFileDescriptor
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import java.io.File
import java.io.FileInputStream
import java.util.concurrent.Callable

/** D45/D61/D95/D193/D257/D280/D284: decodes tree-grant image children in place with no copy. */
class ImageFolderRenderer(
    private val childUris: List<Uri>,
    private val resolver: ContentResolver,
) {
    private val children: List<Pair<String, Uri>> by lazy {
        childUris.map { displayName(it) to it }
    }

    private val ordered: List<Pair<String, Uri>> by lazy {
        val images = children
            .filter { (name, _) -> !name.startsWith(".") && isImageName(name) }
            .sortedWith(compareBy(naturalNameComparator) { it.first })
        val names = ComicInfoOrdering.apply(
            images.map { it.first },
            children.map { it.first },
        ) { name ->
            val uri = children.firstOrNull { it.first == name }?.second ?: return@apply null
            readSmallDescriptor(uri)
        }
        val byName = images.toMap()
        names.mapNotNull { name -> byName[name]?.let { name to it } }
    }

    fun pageCount(): Int = ordered.size

    fun names(): List<String> = ordered.map { it.first }

    fun render(index: Int): RenderedPage = renderAtScale(index, 1f)

    /** D176/D186/D188/D208/D284: bounded on-demand re-decode capped at 4096 px and 16 MP, no disk cache. */
    fun renderAtScale(index: Int, scale: Float): RenderedPage {
        val (name, uri) =
            ordered.getOrNull(index)
                ?: throw RenderException("Page out of range", "PAGE_OUT_OF_RANGE")
        val (maxDimension, maxPixels) = ceilingForScale(scale)
        return decodeChild(uri, name) { source ->
            BoundedImageCodec.page(source, name, index, ordered.size, maxDimension, maxPixels)
        }
    }

    /** D180/D193/D222: first image in folder, bounded in memory only; skip on failure. */
    fun cover(): RenderedPage? {
        val (name, uri) = ordered.firstOrNull() ?: return null
        return try {
            decodeChild(uri, name) { source ->
                BoundedImageCodec.cover(source, name, ordered.size)
            }
        } catch (e: Exception) {
            null
        }
    }

    fun toc(): List<Pair<String, String>> =
        ordered.mapIndexed { index, (name, _) -> name to pageLocator(index) }

    /**
     * D32/D280: "r"-only PFD; ImageDecoder owns the duped descriptor and closes it once,
     * so the shared descriptor is closed here exactly once with no FileInputStream offset bug.
     */
    private fun <T> decodeChild(uri: Uri, name: String, decode: (ImageDecoder.Source) -> T): T {
        val descriptor = if (uri.scheme == "file") {
            try {
                ParcelFileDescriptor.open(
                    File(uri.path.orEmpty()),
                    ParcelFileDescriptor.MODE_READ_ONLY,
                )
            } catch (e: Exception) {
                throw RenderException("Image unavailable", "SOURCE_UNAVAILABLE")
            }
        } else {
            resolver.openFileDescriptor(uri, "r")
                ?: throw RenderException("Image unavailable", "SOURCE_UNAVAILABLE")
        }
        return descriptor.use { pfd ->
            val source = ImageDecoder.createSource(
                Callable<AssetFileDescriptor> {
                    AssetFileDescriptor(pfd.dup(), 0L, AssetFileDescriptor.UNKNOWN_LENGTH)
                },
            )
            decode(source)
        }
    }

    /** D257: bounded ComicInfo.xml metadata read on an owned duplicate of a read-only descriptor. */
    private fun readSmallDescriptor(uri: Uri): ByteArray? {
        if (uri.scheme == "file") {
            return runCatching {
                val pfd = ParcelFileDescriptor.open(
                    File(uri.path.orEmpty()),
                    ParcelFileDescriptor.MODE_READ_ONLY,
                )
                pfd.use { descriptor ->
                    FileInputStream(descriptor.fileDescriptor).use { input ->
                        val bytes = ByteArray(ComicInfoOrdering.MAX_XML_BYTES)
                        val read = input.read(bytes)
                        if (read < 0) ByteArray(0)
                        else if (read == bytes.size) null
                        else bytes.copyOf(read)
                    }
                }
            }.getOrNull()
        }
        val descriptor = resolver.openFileDescriptor(uri, "r") ?: return null
        return descriptor.use { pfd ->
            val dup = pfd.dup()
            try {
                FileInputStream(dup.fileDescriptor).use { input ->
                    val bytes = ByteArray(ComicInfoOrdering.MAX_XML_BYTES)
                    val read = input.read(bytes)
                    if (read < 0) ByteArray(0)
                    else if (read == bytes.size) null
                    else bytes.copyOf(read)
                }
            } finally {
                dup.close()
            }
        }
    }

    /** D284: display names come from OpenableColumns.DISPLAY_NAME before any document-id fallback. */
    private fun displayName(uri: Uri): String {
        if (uri.scheme == "file") {
            return File(uri.path.orEmpty()).name.ifBlank { uri.lastPathSegment ?: "" }
        }
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (column >= 0) cursor.getString(column)?.let { return it }
            }
        }
        val documentId = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull()
        val fromId = documentId?.substringAfterLast(':')
        if (!fromId.isNullOrBlank()) return fromId
        return uri.lastPathSegment ?: uri.toString()
    }
}
