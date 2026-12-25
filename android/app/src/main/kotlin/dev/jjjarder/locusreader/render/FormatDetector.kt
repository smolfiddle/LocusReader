package dev.jjjarder.locusreader.render

/** D17/D45/D58: maps the static manifest claims and tree grants to the P0 format set. */
object FormatDetector {
    private const val UNSUPPORTED = "unsupported"

    fun detect(mime: String?, name: String?): String {
        val cleanMime = mime?.substringBefore(';')?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }
        val cleanName = name?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }

        // D45/D61: only an explicit directory MIME or tree-root name implies an image folder;
        // blank MIME and name are an unsupported intent, not a folder grant (D17/D45).
        if (isDirectoryMime(cleanMime) || cleanName?.endsWith('/') == true) {
            return "image_folder"
        }

        val byMime =
            when (cleanMime) {
                "application/epub+zip" -> "epub"
                "application/pdf" -> "pdf"
                "application/vnd.comicbook+zip", "application/x-cbz" -> "cbz"
                "application/vnd.comicbook-rar", "application/x-cbr" -> "cbr"
                "text/plain" -> "txt"
                "text/html", "application/xhtml+xml" -> "html"
                "text/markdown", "text/x-markdown", "application/x-markdown" -> "markdown"
                else -> UNSUPPORTED
            }
        if (byMime != UNSUPPORTED) return byMime

        // Providers often label .cbz/.cbr as application/zip or application/octet-stream.
        return detectByExtension(cleanName)
    }

    private fun isDirectoryMime(mime: String?): Boolean =
        mime == "inode/directory" ||
            mime == "application/x-directory" ||
            mime == "application/vnd.android.document" ||
            mime == "application/vnd.android.tree" ||
            mime == "application/vnd.android.tree-uri" ||
            mime == "vnd.android.document/directory" ||
            mime == "text/directory"

    private fun detectByExtension(name: String?): String {
        if (name.isNullOrEmpty()) return UNSUPPORTED
        val file = name.substringAfterLast('/').substringBefore('?').substringBefore('#')
        val dot = file.lastIndexOf('.')
        if (dot < 0 || dot == file.lastIndex) return UNSUPPORTED
        return when (file.substring(dot + 1)) {
            "epub" -> "epub"
            "pdf" -> "pdf"
            "cbz" -> "cbz"
            "cbr" -> "cbr"
            "txt", "text" -> "txt"
            "html", "htm", "xhtml" -> "html"
            "md", "markdown", "mdown" -> "markdown"
            else -> UNSUPPORTED
        }
    }
}
