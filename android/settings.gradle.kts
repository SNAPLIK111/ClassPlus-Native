pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
        // LiveKit 2.15.0's pinned AudioSwitch dependency is published on JitPack.
        maven {
            url = uri("https://jitpack.io")
            content { includeModule("com.github.davidliu", "audioswitch") }
        }
    }
}
rootProject.name = "ClassPlusNative"
include(":app")
