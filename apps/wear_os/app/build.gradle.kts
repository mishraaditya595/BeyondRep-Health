import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Release signing (upload key), same as the phone app so Play App Signing gives both the same
// app signing key (a Data Layer requirement). Nothing secret is committed:
// - Locally: apps/wear_os/key.properties (gitignored) with storeFile, storePassword, keyAlias
//   and keyPassword.
// - Codemagic: the android_signing keystore reference sets CM_KEYSTORE_PATH,
//   CM_KEYSTORE_PASSWORD, CM_KEY_ALIAS and CM_KEY_PASSWORD.
// Without either, release builds fall back to the debug key, unless
// BEYONDREP_REQUIRE_RELEASE_SIGNING=true, which the Play job sets.
val keyPropertiesFile = rootProject.file("key.properties")
val signingSource: Map<String, String?> =
    if (keyPropertiesFile.exists()) {
        val properties = Properties()
        keyPropertiesFile.inputStream().use { properties.load(it) }
        listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
            .associateWith { properties.getProperty(it) }
    } else {
        mapOf(
            "storeFile" to System.getenv("CM_KEYSTORE_PATH"),
            "storePassword" to System.getenv("CM_KEYSTORE_PASSWORD"),
            "keyAlias" to System.getenv("CM_KEY_ALIAS"),
            "keyPassword" to System.getenv("CM_KEY_PASSWORD"),
        )
    }
val uploadSigning: Map<String, String>? =
    if (signingSource.values.all { !it.isNullOrBlank() }) {
        signingSource.mapValues { it.value!! }
    } else {
        if (keyPropertiesFile.exists()) {
            throw GradleException(
                "apps/wear_os/key.properties must set storeFile, storePassword, keyAlias and keyPassword.",
            )
        }
        null
    }
val requireReleaseSigning = System.getenv("BEYONDREP_REQUIRE_RELEASE_SIGNING") == "true"
if (requireReleaseSigning && uploadSigning == null) {
    throw GradleException(
        "Release signing required but no upload key found: set apps/wear_os/key.properties " +
            "or the Codemagic android_signing keystore reference.",
    )
}

// The watch build has its own versionCode in the shared Play listing: the Play job passes the
// phone's build number + 1 (-Pbeyondrep.versionCode / -Pbeyondrep.versionName).
val watchVersionCode = providers.gradleProperty("beyondrep.versionCode").orNull?.toInt() ?: 1
val watchVersionName = providers.gradleProperty("beyondrep.versionName").orNull ?: "0.1.0"

android {
    namespace = "in.beyondrep.wear"
    compileSdk = 35

    defaultConfig {
        applicationId = "in.beyondrep.app"
        minSdk = 30
        targetSdk = 35
        versionCode = watchVersionCode
        versionName = watchVersionName
    }

    signingConfigs {
        if (uploadSigning != null) {
            create("upload") {
                storeFile = file(uploadSigning.getValue("storeFile"))
                storePassword = uploadSigning.getValue("storePassword")
                keyAlias = uploadSigning.getValue("keyAlias")
                keyPassword = uploadSigning.getValue("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig =
                if (uploadSigning != null) {
                    signingConfigs.getByName("upload")
                } else {
                    signingConfigs.getByName("debug")
                }
        }
    }

    buildFeatures {
        compose = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    testOptions {
        unitTests {
            // Robolectric needs the merged resources and manifest.
            isIncludeAndroidResources = true
        }
    }
}

// Robolectric reads one Android jar per SDK the tests run on (targetSdk, and each
// @Config(sdk = [...])). Left alone it downloads them from Maven Central into ~/.m2 while the
// tests run, which CI does not cache, and a refused download fails most of the suite. Gradle
// resolves them here instead (with ~/.gradle, which CI caches from main runs) and the tests read them
// offline. tool/test_wear_robolectric_offline.py pins the list; on a Robolectric upgrade, take the
// versions from that release's DefaultSdkProvider.
val robolectricAndroidAll = mapOf(
    34 to "14-robolectric-10818077-i7",
    35 to "15-robolectric-12650502-i7",
)
// The jars are versions of one module, and Gradle keeps only the newest version of a module in a
// configuration, so each jar gets a configuration of its own.
val robolectricAndroidJars = robolectricAndroidAll.map { (sdk, version) ->
    configurations.create("robolectricAndroidJar$sdk") {
        isCanBeConsumed = false
        isTransitive = false
    }.also { dependencies.add(it.name, "org.robolectric:android-all-instrumented:$version") }
}
val robolectricJarDir = layout.buildDirectory.dir("robolectric-android-all")
val syncRobolectricAndroidJars by tasks.registering(Sync::class) {
    from(robolectricAndroidJars)
    into(robolectricJarDir)
}
tasks.withType<Test>().configureEach {
    dependsOn(syncRobolectricAndroidJars)
    // The jars are inputs, so a changed jar runs the tests again instead of reusing results.
    inputs.files(syncRobolectricAndroidJars).withPropertyName("robolectricAndroidJars")
        .withNormalizer(ClasspathNormalizer::class)
    systemProperty("robolectric.offline", "true")
    systemProperty("robolectric.dependency.dir", robolectricJarDir.get().asFile.absolutePath)
}

dependencies {
    implementation(project(":core"))
    implementation(platform("androidx.compose:compose-bom:2025.04.01"))
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.wear.compose:compose-material3:1.5.0")
    implementation("androidx.wear.compose:compose-foundation:1.5.0")
    implementation("androidx.wear.compose:compose-navigation:1.5.0")
    implementation("androidx.navigation:navigation-compose:2.10.2")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    // Wear Data Layer link to the phone (stage 2). Same version as the phone app.
    implementation("com.google.android.gms:play-services-wearable:19.0.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-play-services:1.11.0")
    // Workout recording (stage 3a): a Health Services exercise session in a foreground service.
    implementation("androidx.health:health-services-client:1.1.0")
    implementation("androidx.wear:wear-ongoing:1.1.1")
    implementation("androidx.core:core-ktx:1.20.0")
    // Ambient mode for the workout screens.
    implementation("androidx.wear:wear:1.4.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-guava:1.11.0")
    // Watch face complications and Tiles (#83 PR 4). Latest stable releases that build with
    // compileSdk 35 (versions and sources in the commit body).
    implementation("androidx.wear.watchface:watchface-complications-data-source-ktx:1.3.0")
    implementation("androidx.wear.tiles:tiles:1.6.2")
    implementation("androidx.wear.protolayout:protolayout:1.4.2")
    implementation("androidx.wear.protolayout:protolayout-expression:1.4.2")
    // Midnight refresh and passive re-registration after a reboot.
    implementation("androidx.work:work-runtime-ktx:2.12.0")

    testImplementation(kotlin("test"))
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.18.1")
    testImplementation("androidx.test:core:1.6.1")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
    testImplementation(platform("androidx.compose:compose-bom:2025.04.01"))
    testImplementation("androidx.compose.ui:ui-test-junit4")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}
