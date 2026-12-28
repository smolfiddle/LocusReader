# D63/D80: P0 ZIP/EPUB/CBR paths do not use Commons Compress optional codecs.
-dontwarn org.tukaani.xz.**
-dontwarn com.github.luben.zstd.**
-dontwarn com.github.luben.zstd.util.**

# D87: app-owned Pdfium JNI shim resolves symbols dynamically via dlopen.
-keep class dev.smolfiddle.locusreader.render.PdfiumShim { *; }
