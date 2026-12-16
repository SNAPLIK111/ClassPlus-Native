import groovy.json.JsonSlurper

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}
// Only client Firebase identifiers belong in the Android build. Admin credentials stay on Render.
val firebaseFile = file("google-services.json")
val firebaseValues: Map<String, String> = if (firebaseFile.isFile) {
    val config = JsonSlurper().parse(firebaseFile) as Map<*, *>
    val project = config["project_info"] as Map<*, *>
    val client = (config["client"] as List<*>).map { it as Map<*, *> }.first {
        val info = it["client_info"] as Map<*, *>
        (info["android_client_info"] as Map<*, *>)["package_name"] == "app.classplus.nativeapp"
    }
    val info = client["client_info"] as Map<*, *>
    val api = (client["api_key"] as List<*>).first() as Map<*, *>
    mapOf(
        "FCM_APP_ID" to (info["mobilesdk_app_id"] as String),
        "FCM_API_KEY" to (api["current_key"] as String),
        "FCM_SENDER_ID" to project["project_number"].toString(),
        "FCM_PROJECT_ID" to (project["project_id"] as String)
    )
} else {
    listOf("FCM_APP_ID","FCM_API_KEY","FCM_SENDER_ID","FCM_PROJECT_ID").associateWith { System.getenv(it).orEmpty() }
}
android {
    namespace = "app.classplus.nativeapp"
    compileSdk = 35
    ndkVersion = "27.0.12077973"
    defaultConfig {
        resValue("string","cp_fcm_app_id", firebaseValues["FCM_APP_ID"].orEmpty())
        resValue("string","cp_fcm_api_key", firebaseValues["FCM_API_KEY"].orEmpty())
        resValue("string","cp_fcm_sender_id", firebaseValues["FCM_SENDER_ID"].orEmpty())
        resValue("string","cp_fcm_project_id", firebaseValues["FCM_PROJECT_ID"].orEmpty())
        if (firebaseValues.values.all { it.isNotBlank() } && firebaseValues.size == 4) {
            resValue("string","google_app_id",firebaseValues.getValue("FCM_APP_ID"))
            resValue("string","google_api_key",firebaseValues.getValue("FCM_API_KEY"))
            resValue("string","gcm_defaultSenderId",firebaseValues.getValue("FCM_SENDER_ID"))
            resValue("string","project_id",firebaseValues.getValue("FCM_PROJECT_ID"))
        }
        applicationId = "app.classplus.nativeapp"
        minSdk = 26
        targetSdk = 34
        versionCode = 55
        versionName = "3.3.0"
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
