package dev.jjjarder.locusreader.render

/** D17/D45/D58: maps the static manifest claims and tree grants to the P0 format set. */
object FormatDetector {
    private const val UNSUPPORTED = "unsupported"

    fun detect(mime: String?, name: String?): String {
        val cleanMime = mime?.substringBefore(';')?.trim()?.lowercase()
        val cleanName = name?.trim()?.lowercase()

        // D45/D61: a granted tree root carries no single-file MIME or display name.
        if (isDirectoryMime(cleanMime) || cleanName?.endsWith('/') == true ||
            (cleanMime == null && cleanName == null)
        ) {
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
