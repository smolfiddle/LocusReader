package dev.smolfiddle.locusreader.source

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.os.Process
import android.provider.DocumentsContract
import java.io.IOException

/**
 * D61/D73: Tier 2, a seekable child document reached through a persistable tree grant.
 * Delegates byte reads to the same pread-backed descriptor as Tier 1.
 */
class PersistentSource internal constructor(
    val treeGrant: Uri,
    private val delegate: DirectSource,
) : SeekableSource {
    val pfd: ParcelFileDescriptor get() = delegate.pfd

    companion object {
        @Volatile
        private var appContext: Context? = null

        /** Context is needed for authoritative checkUriPermission; TierSelector installs it. */
        fun install(context: Context) {
            appContext = context.applicationContext
        }

        fun open(childUri: Uri, treeGrant: Uri, resolver: ContentResolver): PersistentSource {
            verifyGrant(treeGrant, childUri, resolver)
            // D32/D86: mode "r" only.
            val pfd = try {
                resolver.openFileDescriptor(childUri, "r")
            } catch (e: IOException) {
                throw SourceException("cannot open tree child: ${e.message}", "OPEN_FAILED")
            } catch (e: SecurityException) {
                throw SourceException("tree child permission denied: ${e.message}", "GRANT_MISSING")
            } ?: throw SourceException("provider returned no child descriptor", "OPEN_FAILED")
            return try {
                fromDescriptor(pfd, childUri, treeGrant, resolver)
            } catch (t: Throwable) {
                runCatching { pfd.close() }
                throw t
            }
        }

        internal fun fromDescriptor(
            pfd: ParcelFileDescriptor,
            childUri: Uri,
            treeGrant: Uri,
            resolver: ContentResolver,
        ): PersistentSource {
            verifyGrant(treeGrant, childUri, resolver)
            return PersistentSource(treeGrant, DirectSource.wrap(pfd))
        }

        /** D61/D73: the tree permission must be held and the child must lie under that tree root. */
        internal fun verifyGrant(treeGrant: Uri, childUri: Uri?, resolver: ContentResolver) {
            val ctx = appContext
            val pid = Process.myPid()
            val uid = Process.myUid()
            val granted = if (ctx != null) {
                ctx.checkUriPermission(
                    treeGrant, pid, uid, Intent.FLAG_GRANT_READ_URI_PERMISSION,
                ) == PackageManager.PERMISSION_GRANTED
            } else {
                canQueryTree(treeGrant, resolver)
            }
            if (!granted) throw SourceException("tree grant is not held", "GRANT_MISSING")
            if (childUri == null) return
            if (treeGrant.authority != childUri.authority) {
                throw SourceException("child authority is outside the tree grant", "GRANT_MISMATCH")
            }
            val rootId = runCatching { DocumentsContract.getTreeDocumentId(treeGrant) }.getOrNull()
            val docId = runCatching { DocumentsContract.getDocumentId(childUri) }.getOrNull()
            if (rootId != null && docId != null) {
                // Root trees use "primary:" with children "primary:file" (no slash).
                val prefix = if (rootId.endsWith(":")) rootId else "$rootId/"
                if (docId != rootId && !docId.startsWith(prefix)) {
                    throw SourceException("child document is outside the tree grant", "GRANT_MISMATCH")
                }
            } else if (ctx != null) {
                val childGranted = ctx.checkUriPermission(
                    childUri, pid, uid, Intent.FLAG_GRANT_READ_URI_PERMISSION,
                ) == PackageManager.PERMISSION_GRANTED
                if (!childGranted) throw SourceException("child permission is not held", "GRANT_MISSING")
            }
        }

        private fun canQueryTree(treeGrant: Uri, resolver: ContentResolver): Boolean = try {
            resolver.query(
                treeGrant,
                arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID),
                null, null, null,
            )?.use { it.moveToFirst() } == true
        } catch (e: SecurityException) {
            false
        }
    }

    override fun read(offset: Long, length: Int): ByteArray = delegate.read(offset, length)
    override fun size(): Long = delegate.size()
    override fun close() = delegate.close()
}
