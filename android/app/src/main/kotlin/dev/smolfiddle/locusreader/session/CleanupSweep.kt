package dev.smolfiddle.locusreader.session

import android.content.Context
import java.io.File

/** D11/D66: three independent cleanup triggers; this module owns the stale-sweep and trim triggers. */
object CleanupSweep {
    /** D11: app-start sweep removes session_*.db left behind by a crash or kill (AC-6). */
    fun sweep(context: Context): Int = deleteStale(context.cacheDir, activeSessionId = null)

    /** D66: memory trim leaves the active session and any open SessionDb untouched (AC-7). */
    fun trim(context: Context, activeSessionId: String?): Int =
        deleteStale(context.cacheDir, activeSessionId)

    private fun deleteStale(cacheDir: File, activeSessionId: String?): Int {
        val files = cacheDir.listFiles() ?: return 0
        var deleted = 0
        for (file in files) {
            if (!file.isFile) continue
            val id = SessionDb.sessionIdOf(file) ?: continue
            if (id == activeSessionId || SessionDb.isOpen(id)) continue
            if (SessionDb.deleteSessionFile(file)) deleted++
        }
        return deleted
    }
}
