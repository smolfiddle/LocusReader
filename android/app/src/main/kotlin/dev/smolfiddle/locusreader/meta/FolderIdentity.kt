package dev.smolfiddle.locusreader.meta

import java.security.MessageDigest

/** D392: stable session identity for directory rows, which have no content hash. */
object FolderIdentity {
    fun sessionKey(folderUri: String, treeGrant: String?): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest("folder|$folderUri|${treeGrant.orEmpty()}".toByteArray(Charsets.UTF_8))
        val bytes = digest.copyOf(16)
        bytes[6] = ((bytes[6].toInt() and 0x0f) or 0x50).toByte()
        bytes[8] = ((bytes[8].toInt() and 0x3f) or 0x80).toByte()
        val hex = bytes.joinToString("") { "%02x".format(it) }
        return "${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}"
    }
}
