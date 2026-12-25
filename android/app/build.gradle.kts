plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

// D46/SEC-02: release signing comes from local environment material only;
// no keystore or password is ever committed to the repository.
val releaseKeystore = System.getenv("LOCUS_KEYSTORE")
val releaseStorePass = System.getenv("LOCUS_STORE_PASSWORD")
val releaseKeyAlias = System.getenv("LOCUS_KEY_ALIAS") ?: "locus"
val releaseKeyPass = System.getenv("LOCUS_KEY_PASSWORD") ?: releaseStorePass

android {
    namespace = "dev.jjjarder.locusreader"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    signingConfigs {
        if (releaseKeystore != null && releaseStorePass != null) {
            create("release") {
                storeFile = file(releaseKeystore)
                storePassword = releaseStorePass
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPass
            }
        }
    }

    defaultConfig {
        applicationId = "dev.jjjarder.locusreader"
        minSdk = 30
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = if (releaseKeystore != null && releaseStorePass != null) {
                signingConfigs.getByName("release")
            } else {
                null
            }
            // Low-memory host: R8 minification exceeds 15 min here; the local
            // release candidate is signed without shrinking (Stage 6/9 note).
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
        }
    }
}

dependencies {
    // D80/D96: pinned permissive PDF engine; PdfiumCore (pread-only) is bypassed (D87).
    implementation("io.github.oothp:pdfium-android:1.9.5-beta01")
    // D63/D80: random-access ZIP over SeekableByteChannel.
    implementation("org.apache.commons:commons-compress:1.28.0")
    // D39/D62: RAR4 + RAR5; UnRAR license notice shipped in assets/THIRD_PARTY_NOTICES.md.
    implementation("com.github.junrar:junrar:8.1.1")
    testImplementation("junit:junit:4.13.2")
}

flutter {
    source = "../.."
}
