pluginManagement {
    // The Keychest Gradle plugin, built from this repository. An app outside it applies a released
    // version instead: plugins { id("dev.keychest.android") version "<version>" }.
    includeBuild("../../gradle-plugin")

    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google.*")
                includeGroupByRegex("androidx.*")
            }
        }
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "keychest-sample-android"

include(":app")
