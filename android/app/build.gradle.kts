plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}
android {
    namespace = "app.classplus.nativeapp"
    compileSdk = 35
    ndkVersion = "27.0.12077973"
    defaultConfig {
        resValue("string","cp_fcm_app_id",System.getenv("FCM_APP_ID") ?: "")
        resValue("string","cp_fcm_api_key",System.getenv("FCM_API_KEY") ?: "")
        resValue("string","cp_fcm_sender_id",System.getenv("FCM_SENDER_ID") ?: "")
        resValue("string","cp_fcm_project_id",System.getenv("FCM_PROJECT_ID") ?: "")
        if (listOf("FCM_APP_ID","FCM_API_KEY","FCM_SENDER_ID","FCM_PROJECT_ID").all { !System.getenv(it).isNullOrBlank() }) {
            resValue("string","google_app_id",System.getenv("FCM_APP_ID"))
            resValue("string","google_api_key",System.getenv("FCM_API_KEY"))
            resValue("string","gcm_defaultSenderId",System.getenv("FCM_SENDER_ID"))
            resValue("string","project_id",System.getenv("FCM_PROJECT_ID"))
        }
        applicationId = "app.classplus.nativeapp"
        minSdk = 26
        targetSdk = 34
        versionCode = 51
        versionName = "3.1.0"
        ndk { abiFilters += "arm64-v8a" }
        externalNativeBuild { cmake { arguments += listOf("-DANDROID_STL=c++_static", "-DCMAKE_BUILD_TYPE=Release") } }
    }
    externalNativeBuild { cmake { path = file("../../native/CMakeLists.txt"); version = "3.22.1" } }
    buildTypes { release { isMinifyEnabled = false; signingConfig = signingConfigs.getByName("debug") } }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    implementation("io.livekit:livekit-android:2.15.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("com.google.firebase:firebase-messaging:24.1.2")
}
