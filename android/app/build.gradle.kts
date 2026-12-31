plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
}

// The same settings file as the iPhone app, so there is one place to fill in. Without it there is no sign-in.
val config = rootProject.file("../app/Config.xcconfig").takeIf { it.exists() }?.readLines().orEmpty()
    .filter { '=' in it && !it.trim().startsWith("//") }.associate { it.substringBefore('=').trim() to it.substringAfter('=').trim().replace("/\$()/", "//") }

android {
    namespace = "app.clo"
    compileSdk = 36
    defaultConfig {
        applicationId = "app.clo"
        minSdk = 28
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"
        // Every phone sold here is ARM, and MediaPipe's native code is most of the download.
        for (key in listOf("NEON_AUTH_URL", "NEON_API_URL")) buildConfigField("String", key, "\"${(findProperty(key) as String?) ?: config[key].orEmpty()}\"")
        ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a") }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { compose = true; buildConfig = true }
    // Signed with the debug key until there is a store key, so testers' phones can update from either build.
    buildTypes { release { signingConfig = signingConfigs.getByName("debug") } }
}

dependencies {
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.foundation)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.mediapipe.tasks.vision)
    testImplementation(libs.junit)
    testImplementation(libs.json)
    debugImplementation(libs.androidx.compose.ui.tooling)
}
