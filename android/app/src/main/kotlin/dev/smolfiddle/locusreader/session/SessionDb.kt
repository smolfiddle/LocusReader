package dev.smolfiddle.locusreader.session

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import java.io.Closeable
import java.io.File

/**
 * D3/D6/D11: disposable 4 MB chunk cache in cacheDir; never holds permanent metadata.
 * Single connection guarded by one monitor so ChunkWriter and ChunkResolver share a wait/signal.
 */
class SessionDb(context: Context, val sessionId: String) : Closeable {
    val file: File = File(context.cacheDir, "$FILE_PREFIX$sessionId$FILE_SUFFIX")
    private val lock = Object()
    private var db: SQLiteDatabase? = null

    init {
        synchronized(lock) {
            val opened = SQLiteDatabase.openDatabase(
                file.absolutePath,
                null,
                SQLiteDatabase.OPEN_READWRITE or SQLiteDatabase.CREATE_IF_NECESSARY,
            )
            opened.execSQL("PRAGMA journal_mode = OFF")
            opened.execSQL("PRAGMA synchronous = OFF")
            opened.execSQL("PRAGMA temp_store = MEMORY")
            opened.execSQL("CREATE TABLE IF NOT EXISTS chunks (chunk_index INTEGER PRIMARY KEY, data BLOB NOT NULL)")
            db = opened
            registerOpen(sessionId)
        }
    }

    fun writeChunk(index: Int, data: ByteArray) {
        synchronized(lock) {
            val values = ContentValues(2).apply {
                put("chunk_index", index)
                put("data", data)
            }
            db?.insertWithOnConflict("chunks", null, values, SQLiteDatabase.CONFLICT_REPLACE)
        }
    }

    fun readChunk(index: Int): ByteArray? = synchronized(lock) {
        val cursor = db?.query(
            "chunks", arrayOf("data"), "chunk_index = ?",
            arrayOf(index.toString()), null, null, null,
        ) ?: return@synchronized null
        cursor.use {
            if (it.moveToFirst()) it.getBlob(0) else null
        }
    }

    /** Wakes ChunkResolver waiters after a chunk write, failure, or EOF. */
    internal fun signalUpdate() {
        synchronized(lock) { lock.notifyAll() }
    }

    internal fun awaitUpdate(timeoutMs: Long) {
        synchronized(lock) {
            if (timeoutMs > 0L) lock.wait(timeoutMs)
        }
    }

    override fun close() {
        synchronized(lock) {
            db?.close()
            db = null
            unregisterOpen(sessionId)
            lock.notifyAll()
        }
    }

    /** D11: explicit delete when a book closes; sidecars removed because journal_mode is OFF. */
    fun delete(): Boolean {
        close()
        return deleteSessionFile(file)
    }

    companion object {
        const val CHUNK_SIZE: Int = 4 * 1024 * 1024
        const val FILE_PREFIX: String = "session_"
        const val FILE_SUFFIX: String = ".db"

        private val openSessions = HashSet<String>()

        @Synchronized
        internal fun registerOpen(sessionId: String) {
            openSessions.add(sessionId)
        }

        @Synchronized
        internal fun unregisterOpen(sessionId: String) {
            openSessions.remove(sessionId)
        }

        @Synchronized
        internal fun isOpen(sessionId: String): Boolean = openSessions.contains(sessionId)

        fun sessionIdOf(file: File): String? {
            val name = file.name
            if (!name.startsWith(FILE_PREFIX) || !name.endsWith(FILE_SUFFIX)) return null
            return name.removePrefix(FILE_PREFIX).removeSuffix(FILE_SUFFIX).takeIf { it.isNotEmpty() }
        }

        internal fun deleteSessionFile(file: File): Boolean {
            var deleted = file.delete()
            for (suffix in arrayOf("-journal", "-wal", "-shm")) {
                if (File(file.absolutePath + suffix).delete()) deleted = true
            }
            return deleted
        }
    }
}
