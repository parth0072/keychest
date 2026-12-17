package dev.keychest.gradle

import com.android.build.api.variant.ApplicationAndroidComponentsExtension
import org.gradle.api.GradleException
import org.gradle.api.Plugin
import org.gradle.api.Project

/**
 * Runs `keychest generate` before each build variant of an Android app and compiles the result into
 * that variant. A debug build gets the Debug secrets and a release build gets the Release ones, so
 * neither ships the other's keys.
 *
 * The generated code is `Secrets.current` (the variant's environment) and `Secrets.Global`.
 */
class KeychestPlugin : Plugin<Project> {
    override fun apply(project: Project) {
        val keychest = project.extensions.create("keychest", KeychestExtension::class.java)
        keychest.configFile.convention(project.rootProject.layout.projectDirectory.file(".keychest.yml"))
        keychest.executable.convention("keychest")

        var androidApplied = false
        project.pluginManager.withPlugin("com.android.application") {
            androidApplied = true
            val android = project.extensions.getByType(ApplicationAndroidComponentsExtension::class.java)
            android.onVariants { variant ->
                val generate = project.tasks.register(
                    "keychestGenerate" + variant.name.replaceFirstChar { it.uppercase() },
                    KeychestGenerateTask::class.java,
                ) { task ->
                    task.group = "keychest"
                    task.description = "Generates the Keychest secrets for the ${variant.name} variant."
                    task.executable.set(keychest.executable)
                    task.configFile.set(keychest.configFile)
                    task.variantName.set(variant.name)
                    task.buildType.set(variant.buildType ?: variant.name)
                    // One flavor per dimension. Keychest uses them to find the environment, if any is named like them.
                    task.flavors.set(variant.productFlavors.map { (_, flavor) -> flavor })
                    task.outputDir.set(project.layout.buildDirectory.dir("generated/keychest/${variant.name}"))
                }
                variant.sources.kotlin?.addGeneratedSourceDirectory(generate, KeychestGenerateTask::outputDir)
            }
        }

        project.afterEvaluate {
            if (!androidApplied) {
                throw GradleException(
                    "The dev.keychest.android plugin works with Android app modules. " +
                        "Apply com.android.application to ${project.path} as well."
                )
            }
        }
    }
}
