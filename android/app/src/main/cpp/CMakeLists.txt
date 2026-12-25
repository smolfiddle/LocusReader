cmake_minimum_required(VERSION 3.22.1)
project(locus_pdfium_shim)

# D87: app-owned JNI shim that resolves libpdfium.so from the pinned AAR at
# runtime and calls FPDF_LoadCustomDocument with a SeekableSource m_GetBlock.
add_library(locus_pdfium_shim SHARED pdfium_shim.cpp)
target_link_libraries(locus_pdfium_shim log dl)
