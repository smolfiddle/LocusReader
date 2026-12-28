// D87/D96: app-owned JNI shim over libmodpdfium.so from the pinned AAR.
// PdfiumCore is deliberately bypassed because it is hard-coded to pread and cannot
// serve SeekableSource / ChunkResolver (D53) (D80).
#include <jni.h>

#include <android/log.h>
#include <dlfcn.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <limits>
#include <mutex>
#include <unordered_map>

namespace {

constexpr const char* kLogTag = "locus_pdfium_shim";
constexpr const char* kShimClass = "dev/smolfiddle/locusreader/render/PdfiumShim";
constexpr unsigned long kMaxBlock = 4UL * 1024UL * 1024UL;
// D176/D188/D220: on-demand zoom raster budget (4096 px per dimension, 16 MP).
constexpr int kMaxDimension = 4096;
constexpr int64_t kMaxPixels = 16000000;
constexpr double kMaxDimensionDouble = static_cast<double>(kMaxDimension);
constexpr double kMaxPixelsDouble = static_cast<double>(kMaxPixels);
// D186: pinch zoom ceiling is 4x.
constexpr double kMaxZoomScale = 4.0;
// D276: FPDF_REVERSE_BYTE_ORDER (fpdfview.h) yields RGBA for Android ARGB_8888
// without a BGRA→RGBA native conversion buffer.
constexpr int kReverseByteOrder = 0x10;
constexpr int kBitmapAlpha = 1;

using FPDF_InitLibrary_fn = void (*)();
using FPDF_LoadCustomDocument_fn = void* (*)(void* fileAccess, const char* password);
using FPDF_GetPageCount_fn = int (*)(void* document);
using FPDF_LoadPage_fn = void* (*)(void* document, int index);
using FPDF_GetPageWidthF_fn = float (*)(void* page);
using FPDF_GetPageHeightF_fn = float (*)(void* page);
using FPDF_RenderPageBitmap_fn = void (*)(void* bitmap, void* page, int start_x, int start_y,
                                           int size_x, int size_y, int rotate, int flags);
using FPDFBitmap_Create_fn = void* (*)(int width, int height, int alpha);
using FPDFBitmap_FillRect_fn = void (*)(void* bitmap, int left, int top, int width, int height,
                                        uint32_t color);
using FPDFBitmap_GetBuffer_fn = unsigned char* (*)(void* bitmap);
using FPDFBitmap_GetStride_fn = int (*)(void* bitmap);
using FPDFBitmap_Destroy_fn = void (*)(void* bitmap);
using FPDF_ClosePage_fn = void (*)(void* page);
using FPDF_CloseDocument_fn = void (*)(void* document);

// Binary layout of pdfium's FPDF_FILEACCESS; m_FileLen and m_GetBlock use unsigned long
// so the ABI matches both 32-bit and 64-bit Android targets.
struct FPDF_FILEACCESS {
    unsigned long m_FileLen;
    int (*m_GetBlock)(void* param, unsigned long position, unsigned char* pBuf, unsigned long size);
    void* m_Param;
};

struct GetBlockContext {
    jlong handle;
    unsigned long fileLen;
};

JavaVM* g_vm = nullptr;
jclass g_shim_class = nullptr;
jmethodID g_read_block_method = nullptr;
jmethodID g_short_read_method = nullptr;

std::once_flag g_init_flag;
bool g_ready = false;
void* g_pdfium_handle = nullptr;

// D87/D278: FPDF_LoadCustomDocument keeps m_Param for the document lifetime, so the
// per-document GetBlockContext lives on the heap until nativeClose frees it.
std::mutex g_doc_contexts_mutex;
std::unordered_map<void*, GetBlockContext*> g_doc_contexts;

FPDF_InitLibrary_fn g_init_library = nullptr;
FPDF_LoadCustomDocument_fn g_load_custom_document = nullptr;
FPDF_GetPageCount_fn g_get_page_count = nullptr;
FPDF_LoadPage_fn g_load_page = nullptr;
FPDF_GetPageWidthF_fn g_get_page_width_f = nullptr;
FPDF_GetPageHeightF_fn g_get_page_height_f = nullptr;
FPDF_RenderPageBitmap_fn g_render_page_bitmap = nullptr;
FPDFBitmap_Create_fn g_bitmap_create = nullptr;
FPDFBitmap_FillRect_fn g_bitmap_fill_rect = nullptr;
FPDFBitmap_GetBuffer_fn g_bitmap_get_buffer = nullptr;
FPDFBitmap_GetStride_fn g_bitmap_get_stride = nullptr;
FPDFBitmap_Destroy_fn g_bitmap_destroy = nullptr;
FPDF_ClosePage_fn g_close_page = nullptr;
FPDF_CloseDocument_fn g_close_document = nullptr;

template <typename Fn>
bool resolve(void* handle, const char* name, Fn& out) {
    out = reinterpret_cast<Fn>(dlsym(handle, name));
    if (out == nullptr) {
        __android_log_print(ANDROID_LOG_ERROR, kLogTag, "missing symbol %s", name);
        return false;
    }
    return true;
}

void initPdfium() {
    g_ready = g_pdfium_handle != nullptr && g_init_library != nullptr;
    if (g_ready) return;

    // D96: the pinned oothp/pdfium-android AAR ships libmodpdfium.so.
    g_pdfium_handle = dlopen("libmodpdfium.so", RTLD_NOW | RTLD_LOCAL);
    if (g_pdfium_handle == nullptr) {
        g_pdfium_handle = dlopen("libpdfium.so", RTLD_NOW | RTLD_LOCAL);
    }
    if (g_pdfium_handle == nullptr) {
        __android_log_print(ANDROID_LOG_ERROR, kLogTag, "dlopen failed: %s", dlerror());
        return;
    }
    bool ok = resolve(g_pdfium_handle, "FPDF_InitLibrary", g_init_library) &&
              resolve(g_pdfium_handle, "FPDF_LoadCustomDocument", g_load_custom_document) &&
              resolve(g_pdfium_handle, "FPDF_GetPageCount", g_get_page_count) &&
              resolve(g_pdfium_handle, "FPDF_LoadPage", g_load_page) &&
              resolve(g_pdfium_handle, "FPDF_GetPageWidthF", g_get_page_width_f) &&
              resolve(g_pdfium_handle, "FPDF_GetPageHeightF", g_get_page_height_f) &&
              resolve(g_pdfium_handle, "FPDF_RenderPageBitmap", g_render_page_bitmap) &&
              resolve(g_pdfium_handle, "FPDFBitmap_Create", g_bitmap_create) &&
              resolve(g_pdfium_handle, "FPDFBitmap_FillRect", g_bitmap_fill_rect) &&
              resolve(g_pdfium_handle, "FPDFBitmap_GetBuffer", g_bitmap_get_buffer) &&
              resolve(g_pdfium_handle, "FPDFBitmap_GetStride", g_bitmap_get_stride) &&
              resolve(g_pdfium_handle, "FPDFBitmap_Destroy", g_bitmap_destroy) &&
              resolve(g_pdfium_handle, "FPDF_ClosePage", g_close_page) &&
              resolve(g_pdfium_handle, "FPDF_CloseDocument", g_close_document);
    if (!ok) {
        dlclose(g_pdfium_handle);
        g_pdfium_handle = nullptr;
        return;
    }
    g_init_library();
    g_ready = true;
}

void recordShortRead(JNIEnv* env, jlong handle) {
    if (g_shim_class == nullptr || g_short_read_method == nullptr) return;
    env->CallStaticVoidMethod(g_shim_class, g_short_read_method, handle);
    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }
}

// Pdfium invokes m_GetBlock on its own worker thread; attach that thread to the JVM
// before calling PdfiumShim.readBlock, which delegates to SeekableSource.read (D53).
int getBlockCallback(void* param, unsigned long position, unsigned char* pBuf, unsigned long size) {
    if (param == nullptr || g_vm == nullptr || g_shim_class == nullptr ||
        g_read_block_method == nullptr || pBuf == nullptr || size == 0) {
        return 0;
    }
    const GetBlockContext* ctx = static_cast<const GetBlockContext*>(param);
    const unsigned long remaining = position < ctx->fileLen ? ctx->fileLen - position : 0UL;
    // D278: clamp to source size before requiring a full read.
    const unsigned long expected = std::min(
        {size, remaining, kMaxBlock,
         static_cast<unsigned long>(std::numeric_limits<jsize>::max())});
    if (expected == 0) return 0;
    JNIEnv* env = nullptr;
    bool attached = false;
    if (g_vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) != JNI_OK) {
        if (g_vm->AttachCurrentThread(&env, nullptr) != JNI_OK) return 0;
        attached = true;
    }
    int result = 0;
    jbyteArray buffer = env->NewByteArray(static_cast<jsize>(expected));
    if (buffer != nullptr) {
        result = env->CallStaticIntMethod(
            g_shim_class, g_read_block_method,
            ctx->handle, static_cast<jlong>(position),
            buffer, static_cast<jint>(expected));
        if (env->ExceptionCheck()) {
            env->ExceptionDescribe();
            env->ExceptionClear();
            result = 0;
        }
        // D278: result must equal the clamped size; a short read records SourceException
        // in the active call scope and returns 0 so Pdfium aborts instead of parsing corruption.
        if (result != static_cast<int>(expected) || env->ExceptionCheck()) {
            if (env->ExceptionCheck()) {
                env->ExceptionDescribe();
                env->ExceptionClear();
            }
            recordShortRead(env, ctx->handle);
            result = 0;
        } else {
            env->GetByteArrayRegion(buffer, 0, result, reinterpret_cast<jbyte*>(pBuf));
            if (env->ExceptionCheck()) {
                env->ExceptionDescribe();
                env->ExceptionClear();
                recordShortRead(env, ctx->handle);
                result = 0;
            }
        }
        env->DeleteLocalRef(buffer);
    } else if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }
    if (attached) g_vm->DetachCurrentThread();
    return result;
}

jintArray newIntArray(JNIEnv* env, int a, int b) {
    jintArray out = env->NewIntArray(2);
    if (out != nullptr) {
        jint values[2] = {a, b};
        env->SetIntArrayRegion(out, 0, 2, values);
    }
    return out;
}

}  // namespace

extern "C" JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM* vm, void*) {
    g_vm = vm;
    JNIEnv* env = nullptr;
    if (vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) != JNI_OK || env == nullptr) {
        return JNI_ERR;
    }
    jclass local = env->FindClass(kShimClass);
    if (local == nullptr) return JNI_ERR;
    g_shim_class = static_cast<jclass>(env->NewGlobalRef(local));
    env->DeleteLocalRef(local);
    if (g_shim_class == nullptr) return JNI_ERR;
    g_read_block_method = env->GetStaticMethodID(g_shim_class, "readBlock", "(JJ[BI)I");
    if (g_read_block_method == nullptr) return JNI_ERR;
    g_short_read_method = env->GetStaticMethodID(g_shim_class, "recordShortRead", "(J)V");
    if (g_short_read_method == nullptr) return JNI_ERR;
    return JNI_VERSION_1_6;
}

extern "C" JNIEXPORT void JNICALL JNI_OnUnload(JavaVM*, void*) {
    if (g_vm != nullptr && g_shim_class != nullptr) {
        JNIEnv* env = nullptr;
        if (g_vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) == JNI_OK &&
            env != nullptr) {
            env->DeleteGlobalRef(g_shim_class);
        }
    }
    g_shim_class = nullptr;
    g_read_block_method = nullptr;
    g_short_read_method = nullptr;
    g_vm = nullptr;
}

extern "C" JNIEXPORT jlong JNICALL
Java_dev_smolfiddle_locusreader_render_PdfiumBridge_nativeOpen(JNIEnv*, jclass, jlong handle,
                                                             jlong fileLen) {
    std::call_once(g_init_flag, initPdfium);
    if (!g_ready || handle == 0 || fileLen <= 0 ||
        static_cast<uint64_t>(fileLen) >
            static_cast<uint64_t>(std::numeric_limits<unsigned long>::max())) {
        return 0;
    }
    auto* context = new GetBlockContext{handle, static_cast<unsigned long>(fileLen)};
    FPDF_FILEACCESS access{};
    access.m_FileLen = context->fileLen;
    access.m_GetBlock = &getBlockCallback;
    access.m_Param = context;
    void* doc = g_load_custom_document(&access, nullptr);
    if (doc == nullptr) {
        delete context;
        return 0;
    }
    {
        std::lock_guard<std::mutex> lock(g_doc_contexts_mutex);
        g_doc_contexts[doc] = context;
    }
    return reinterpret_cast<jlong>(doc);
}

extern "C" JNIEXPORT jint JNICALL
Java_dev_smolfiddle_locusreader_render_PdfiumBridge_nativePageCount(JNIEnv*, jclass, jlong doc) {
    if (!g_ready || doc == 0) return 0;
    return g_get_page_count(reinterpret_cast<void*>(static_cast<uintptr_t>(doc)));
}

extern "C" JNIEXPORT jintArray JNICALL
Java_dev_smolfiddle_locusreader_render_PdfiumBridge_nativeRenderPage(JNIEnv* env, jclass, jlong doc,
                                                                   jint index, jfloat scale,
                                                                   jbyteArray outBytes) {
    if (!g_ready || doc == 0 || index < 0 || outBytes == nullptr) return newIntArray(env, -1, 0);
    void* document = reinterpret_cast<void*>(static_cast<uintptr_t>(doc));
    void* page = g_load_page(document, index);
    if (page == nullptr) return newIntArray(env, -1, 0);
    const double widthPoints = static_cast<double>(g_get_page_width_f(page));
    const double heightPoints = static_cast<double>(g_get_page_height_f(page));
    if (!(widthPoints > 0.0) || !(heightPoints > 0.0)) {
        g_close_page(page);
        return newIntArray(env, -1, 0);
    }
    const int pointWidth = std::max(1, static_cast<int>(std::lround(widthPoints)));
    const int pointHeight = std::max(1, static_cast<int>(std::lround(heightPoints)));
    double factor = std::isfinite(static_cast<double>(scale)) && scale > 0.0f
        ? std::min(static_cast<double>(scale), kMaxZoomScale) : 1.0;
    double width = pointWidth * factor;
    double height = pointHeight * factor;
    double longest = std::max(width, height);
    double budget = std::min(kMaxDimensionDouble / longest,
                             std::sqrt(kMaxPixelsDouble / (width * height)));
    if (budget < 1.0) {
        width *= budget;
        height *= budget;
    }
    int pxWidth = std::min(kMaxDimension, std::max(1, static_cast<int>(std::lround(width))));
    int pxHeight = std::min(kMaxDimension, std::max(1, static_cast<int>(std::lround(height))));
    // Guard against rounding drift above 16 MP after scaling.
    while (static_cast<int64_t>(pxWidth) * pxHeight > kMaxPixels) {
        if (pxWidth >= pxHeight) {
            pxWidth = std::max(1, pxWidth - 1);
        } else {
            pxHeight = std::max(1, pxHeight - 1);
        }
    }
    const int64_t required64 = static_cast<int64_t>(pxWidth) * pxHeight * 4;
    if (required64 <= 0 || required64 > std::numeric_limits<jsize>::max()) {
        g_close_page(page);
        return newIntArray(env, -1, 0);
    }
    const jsize required = static_cast<jsize>(required64);
    if (env->GetArrayLength(outBytes) < required) {
        // Negative dimensions request a caller-side buffer of (-width, -height, RGBA).
        g_close_page(page);
        return newIntArray(env, -pxWidth, -pxHeight);
    }

    void* bitmap = g_bitmap_create(pxWidth, pxHeight, kBitmapAlpha);
    if (bitmap == nullptr) {
        g_close_page(page);
        return newIntArray(env, -1, 0);
    }
    g_bitmap_fill_rect(bitmap, 0, 0, pxWidth, pxHeight, 0xFFFFFFFFu);
    // D276: reverse byte order gives RGBA straight from PDFium's bitmap buffer.
    g_render_page_bitmap(bitmap, page, 0, 0, pxWidth, pxHeight, 0, kReverseByteOrder);
    unsigned char* src = g_bitmap_get_buffer(bitmap);
    const int stride = g_bitmap_get_stride(bitmap);
    const jsize rowBytes = static_cast<jsize>(pxWidth) * 4;
    bool copied = src != nullptr && stride >= pxWidth * 4;
    if (copied) {
        // D276: write RGBA rows directly into the caller's jbyteArray; no std::vector.
        for (int y = 0; y < pxHeight && copied; ++y) {
            env->SetByteArrayRegion(
                outBytes, static_cast<jsize>(static_cast<size_t>(y) * rowBytes), rowBytes,
                reinterpret_cast<const jbyte*>(src + static_cast<size_t>(y) * stride));
            if (env->ExceptionCheck()) {
                env->ExceptionDescribe();
                env->ExceptionClear();
                copied = false;
            }
        }
    }
    // D276: destroy the native FPDFBitmap before returning the caller's buffer.
    g_bitmap_destroy(bitmap);
    g_close_page(page);
    return newIntArray(env, copied ? pxWidth : -1, copied ? pxHeight : 0);
}

extern "C" JNIEXPORT void JNICALL
Java_dev_smolfiddle_locusreader_render_PdfiumBridge_nativeClose(JNIEnv*, jclass, jlong doc) {
    if (g_ready && doc != 0) {
        void* document = reinterpret_cast<void*>(static_cast<uintptr_t>(doc));
        g_close_document(document);
        GetBlockContext* context = nullptr;
        {
            std::lock_guard<std::mutex> lock(g_doc_contexts_mutex);
            auto it = g_doc_contexts.find(document);
            if (it != g_doc_contexts.end()) {
                context = it->second;
                g_doc_contexts.erase(it);
            }
        }
        delete context;
    }
}
