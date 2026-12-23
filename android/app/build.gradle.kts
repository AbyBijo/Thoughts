import com.android.build.api.dsl.ApplicationExtension
import java.io.FileInputStream
import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    // AGP 9 built-in Kotlin: no kotlin-android plugin.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: android/key.properties is NEVER committed. Until
// the owner creates signing secrets, CI builds release-mode APKs
// signed with the debug key for testing only (THOUGHTS_TEST_RELEASE=1)
// and publishes no GitHub Release. A real release build without
// key.properties fails instead of silently falling back.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
val releaseStoreFile = keystoreProperties.getProperty("storeFile")
    ?.let { rootProject.file(it) }

configure<ApplicationExtension> {
    namespace = "com.thoughts.app"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.thoughts.app"
        minSdk = 24
        targetSdk = 37
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = releaseStoreFile
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            } else if (System.getenv("THOUGHTS_TEST_RELEASE") == "1") {
                signingConfig = signingConfigs.getByName("debug")
            }
        }
    }
}

tasks.configureEach {
    if (name == "packageRelease" && !keystorePropertiesFile.exists() &&
        System.getenv("THOUGHTS_TEST_RELEASE") != "1") {
        doFirst {
            throw GradleException(
                "Release signing not configured: android/key.properties is missing. " +
                "Release builds never fall back to debug signing."
            )
        }
    }
}

flutter {
    source = "../.."
}

kotlin {
    compilerOptions {
        jvmTarget = JvmTarget.JVM_17
    }
}
