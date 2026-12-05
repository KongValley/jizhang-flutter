import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

fun signingProp(propKey: String, envKey: String): String? =
    keystoreProperties.getProperty(propKey)?.takeIf { it.isNotBlank() }
        ?: System.getenv(envKey)?.takeIf { it.isNotBlank() }

val releaseStoreFilePath = signingProp("storeFile", "JIZHANG_KEYSTORE_PATH")
val releaseStorePassword = signingProp("storePassword", "JIZHANG_KEYSTORE_PASSWORD")
val releaseKeyAlias = signingProp("keyAlias", "JIZHANG_KEY_ALIAS")
val releaseKeyPassword = signingProp("keyPassword", "JIZHANG_KEY_PASSWORD")
val hasReleaseSigning =
    releaseStoreFilePath != null &&
        releaseStorePassword != null &&
        releaseKeyAlias != null &&
        releaseKeyPassword != null

android {
    namespace = "com.jizhang.jizhang_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.jizhang.jizhang_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = rootProject.file(releaseStoreFilePath!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // Configure android/key.properties (or JIZHANG_KEYSTORE_* env vars)
            // for production releases so updates keep a consistent signature.
            val requireSigning =
                (project.findProperty("requireReleaseSigning")?.toString() == "true") ||
                (System.getenv("REQUIRE_RELEASE_SIGNING") == "true") ||
                (System.getenv("CI") == "true")
            if (!hasReleaseSigning) {
                if (requireSigning) {
                    val appProjectPath = project.path
                    val releaseSigningTasks = Regex("""^(assemble|bundle|package|validateSigning|sign).*Release""")
                    gradle.taskGraph.whenReady {
                        val buildingRelease = allTasks.any { task ->
                            task.project.path == appProjectPath &&
                                releaseSigningTasks.containsMatchIn(task.name)
                        }
                        if (buildingRelease) {
                            throw GradleException(
                                "Release signing keystore not configured. Set android/key.properties or JIZHANG_KEYSTORE_*."
                            )
                        }
                    }
                } else {
                    logger.warn(
                        "WARNING: android/key.properties or JIZHANG_KEYSTORE_* is missing; falling back to debug signing."
                    )
                }
            }
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
