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
    namespace = "dev.smolfiddle.locusreader"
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
                // D165: OEM installers such as Tecno HiOS require META-INF/*.RSA
                // JAR certificates, so all three schemes are enabled explicitly.
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    defaultConfig {
        applicationId = "dev.smolfiddle.locusreader"
        minSdk = 30
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
            // Low-memory host: R8 minification exceeds 15 min here; the local
            // release candidate is signed without shrinking (Stage 6/9 note).
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    packaging {
        jniLibs {
            // D399: compressed native libraries keep the universal APK small
            // and avoid OEM installer parse failures on uncompressed 16 KB
            // page-aligned .so entries (Tecno HiOS and similar ROMs).
            useLegacyPackaging = true
        }
    }

    // D46/SEC-02: never emit a silent unsigned release APK.
    gradle.taskGraph.whenReady(
        org.gradle.api.Action<org.gradle.api.execution.TaskExecutionGraph> {
            val releaseRequested = allTasks.any {
                it.project == project && it.name.contains("Release", ignoreCase = true)
            }
            if (releaseRequested && signingConfigs.findByName("release") == null) {
                throw GradleException(
                    "Release signing requires LOCUS_KEYSTORE and LOCUS_STORE_PASSWORD",
                )
            }
        },
    )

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
