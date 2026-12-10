plugins {
    `java-gradle-plugin`
    id("org.jetbrains.kotlin.jvm") version "2.4.21"
}

group = "dev.keychest"
version = "1.2.1"

// Gradle 9 itself needs Java 17, so the plugin does not need to run on anything older.
java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

dependencies {
    // The Android Gradle plugin is on the classpath of the app that applies this plugin.
    compileOnly("com.android.tools.build:gradle-api:9.5.1")

    testImplementation(kotlin("test"))
    // Gradle 9 no longer supplies the JUnit launcher itself.
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

gradlePlugin {
    plugins {
        create("keychestAndroid") {
            id = "dev.keychest.android"
            implementationClass = "dev.keychest.gradle.KeychestPlugin"
            displayName = "Keychest for Android"
            description = "Runs keychest before each Android build variant and compiles the generated secrets into the app."
        }
    }
}

tasks.test {
    useJUnitPlatform()
}
