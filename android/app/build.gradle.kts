plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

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

    defaultConfig {
        applicationId = "dev.jjjarder.locusreader"
        minSdk = 30
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
        }
    }
}

dependencies {
    // D80: pinned permissive PDF engine; PdfiumCore (pread-only) is bypassed (D87).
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
