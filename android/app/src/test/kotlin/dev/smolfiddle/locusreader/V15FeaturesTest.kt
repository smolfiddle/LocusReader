package dev.smolfiddle.locusreader

import org.junit.Assert.assertEquals
import org.junit.Test

/** D381/D382/D384: v1.5 browser preference, recents visibility, and mtime bridge keys. */
class V15FeaturesTest {
    @Test
    fun browserAndRecentsMethodNamesMatchV15Contract() {
        assertEquals("recentsEnabled", LocusChannel.Method.RECENTS_ENABLED)
        assertEquals("setRecentsEnabled", LocusChannel.Method.SET_RECENTS_ENABLED)
        assertEquals("browserPreferences", LocusChannel.Method.BROWSER_PREFERENCES)
        assertEquals("setBrowserPreferences", LocusChannel.Method.SET_BROWSER_PREFERENCES)
        assertEquals("enabled", LocusChannel.Arg.ENABLED)
        assertEquals("viewMode", LocusChannel.Arg.VIEW_MODE)
        assertEquals("sortField", LocusChannel.Arg.SORT_FIELD)
        assertEquals("sortAscending", LocusChannel.Arg.SORT_ASCENDING)
        assertEquals("folderFirst", LocusChannel.Arg.FOLDER_FIRST)
    }
}
