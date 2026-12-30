package dev.smolfiddle.locusreader

import dev.smolfiddle.locusreader.meta.FolderIdentity
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** D392: stable directory session identity prevents duplicate recents rows. */
class V151FeaturesTest {
    @Test
    fun folderSessionKeyIsDeterministicAndScopeAware() {
        val uri = "file:///sdcard/Pictures"
        val grant = "content://com.android.externalstorage.documents/tree/primary%3APictures"
        val first = FolderIdentity.sessionKey(uri, grant)
        assertEquals(first, FolderIdentity.sessionKey(uri, grant))
        assertEquals(36, first.length)
        assertTrue(first.matches(Regex("[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}")))
        assertNotEquals(first, FolderIdentity.sessionKey("file:///sdcard/Download", grant))
        assertNotEquals(first, FolderIdentity.sessionKey(uri, null))
        assertNotEquals(first, FolderIdentity.sessionKey(uri, "content://other/tree"))
    }
}
