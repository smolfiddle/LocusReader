package dev.jjjarder.locusreader.render

/** D17/D100: single dispatch point from a detected format to its SeekableSource renderer. */
object RendererFactory {
    fun forFormat(format: String): PageRenderer? =
        when (format) {
            "epub" -> EpubRenderer()
            "pdf" -> PdfiumBridge
            "cbz" -> CbzRenderer()
            "cbr" -> CbrRenderer()
            "txt", "html", "markdown" -> TextRenderer(format)
            else -> null
        }
}
