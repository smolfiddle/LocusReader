package dev.jjjarder.locusreader

/** D15: frozen MethodChannel contract shared by Kotlin platform and Dart client. */
object LocusChannel {
    const val NAME = "locus/bridge"
    const val EPUB_VIEW_TYPE = "locus/EpubView"

    object Method {
        const val OPEN = "open"
        const val GET_PAGE = "getPage"
        const val GET_TOC = "getToc"
        const val UPDATE_PROGRESS = "updateProgress"
        const val TOGGLE_BOOKMARK = "toggleBookmark"
        const val ADD_ANNOTATION = "addAnnotation"
        const val GET_ANNOTATIONS = "getAnnotations"
        const val CLOSE = "close"
        const val RECENTS = "recents"
        const val EXPORT_METADATA = "exportMetadata"
        const val CLEAR_RECENTS = "clearRecents"
        const val TAKE_TREE_GRANT = "takeTreeGrant"
        const val ENABLED_FORMATS = "enabledFormats"
        const val SET_ENABLED_FORMATS = "setEnabledFormats"
        const val LOGS = "logs"
        const val REPICK = "repick"
        const val RELOAD = "reload"
        const val PICK_FILE = "pickFile"
        const val BANNER_DISMISSED = "bannerDismissed"
        const val SET_BANNER_DISMISSED = "setBannerDismissed"
        const val SET_CACHE_CAP = "setCacheCap"
        const val GET_CACHE_CAP = "getCacheCap"
        const val PAGE_FOR_LOCATOR = "pageForLocator"
        const val IS_BOOKMARKED = "isBookmarked"
    }

    object Arg {
        const val URI = "uri"
        const val TREE_GRANT = "treeGrant"
        const val SESSION_ID = "sessionId"
        const val PAGE_INDEX = "pageIndex"
        const val PROGRESS = "progress"
        const val LOCATOR = "locator"
        const val NOTE = "note"
        const val HIGHLIGHT = "highlight"
        const val FORMATS = "formats"
        const val NEW_URI = "newUri"
        const val SESSION_UUID = "sessionUuid"
        const val CACHE_CAP_MB = "cacheCapMb"
        const val CONFIRM = "confirm"
    }

    object Result {
        const val SESSION_ID = "sessionId"
        const val SESSION_UUID = "sessionUuid"
        const val TIER = "tier"
        const val FORMAT = "format"
        const val TITLE = "title"
        const val PAGE_COUNT = "pageCount"
        const val SIZE = "size"
        const val HASH = "hash"
        const val PROGRESS = "progress"
        const val LOCATOR = "locator"
        const val NOTICE = "notice"
        const val ERROR = "error"
        const val DATA = "data"
        const val KIND = "kind"
        const val WIDTH = "width"
        const val HEIGHT = "height"
        const val CHAPTER = "chapter"
        const val CFI = "cfi"
    }
}
