plugins { id("com.android.application") version "9.2.1" }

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
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    // Scans the pairing code without needing camera permission.
    implementation("com.google.android.gms:play-services-code-scanner:16.1.0")
}
