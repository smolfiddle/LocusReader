package dev.jjjarder.locusreader

import dev.jjjarder.locusreader.meta.LibraryDb
import dev.jjjarder.locusreader.render.isImageName
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** D334/D337/D344: v1.4 schema version and image-folder extension checks. */
class V14FeaturesTest {
    @Test
    fun pinnedFoldersMigrationTargetsVersionFour() {
        assertEquals(4, LibraryDb.DATABASE_VERSION)
    }

    @Test
    fun imageFolderRecognizesHeicAndHeifFiles() {
        assertTrue(isImageName("cover.HEIC"))
        assertTrue(isImageName("page-02.heif"))
        assertTrue(isImageName("page-01.jpg"))
        assertFalse(isImageName("notes.txt"))
        assertFalse(isImageName("archive.cbz"))
    }
}
