plugins {
    id("com.android.application") version "9.2.1"
    // Has to match the Kotlin version that comes with the Android plugin above.
    id("org.jetbrains.kotlin.plugin.compose") version "2.2.10"
}

android {
    namespace = "local.relay.companion"
    compileSdk = 37
    defaultConfig {
        applicationId = "local.relay.companion"
        minSdk = 34
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
    }
    buildTypes {
        // Signed with this Mac's own debug key, which is enough for a personal app.
        release { signingConfig = signingConfigs.getByName("debug") }
    }
    buildFeatures { compose = true }
    // Relay has no fragments. The code scanner brings an old version of them along, which this check is about.
    lint { disable += "InvalidFragmentVersionForActivityResult" }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    // The connection to the Mac over the internet.
    implementation("com.squareup.okhttp3:okhttp:5.5.1")
    // Scans the pairing code without needing camera permission.
    implementation("com.google.android.gms:play-services-code-scanner:16.1.0")
    // Scans pages into a PDF, also without camera permission.
    implementation("com.google.android.gms:play-services-mlkit-document-scanner:16.0.0")
    // The screens. Newer Compose versions need Android SDK 37.1.
    implementation(platform("androidx.compose:compose-bom:2026.09.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.13.1")
}
