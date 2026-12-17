package dev.keychest.gradle

import org.gradle.api.DefaultTask
import org.gradle.api.GradleException
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.file.RegularFileProperty
import org.gradle.api.provider.ListProperty
import org.gradle.api.provider.Property
import org.gradle.api.tasks.Internal
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.TaskAction
import org.gradle.api.tasks.UntrackedTask
import org.gradle.process.ExecOperations
import java.io.ByteArrayOutputStream
import java.io.OutputStream
import javax.inject.Inject

/**
 * Runs `keychest generate` for one build variant and writes the Kotlin source for it into [outputDir].
 *
 * The task never shows a secret value: the command's normal output is dropped, and only its error
 * message (which names missing secrets, never their values) is shown when it fails.
 */
@UntrackedTask(
    because = "The secret values live outside the build, so Gradle cannot tell when they change, " +
        "and the output holds them, so it must never be cached or shared."
)
abstract class KeychestGenerateTask : DefaultTask() {
    @get:Inject
    protected abstract val execOperations: ExecOperations

    /** The `keychest` command: a name found on the PATH, or a full path. */
    @get:Internal
    abstract val executable: Property<String>

    /** The Keychest config file. */
    @get:Internal
    abstract val configFile: RegularFileProperty

    /** The Android build type of the variant, such as `debug`. Keychest maps it to an environment. */
    @get:Internal
    abstract val buildType: Property<String>

    /**
     * The product flavors of the variant, such as `acme`, one for each flavor dimension and in the order of
     * the dimensions. Empty for an app without flavors. Keychest looks at the variant's name, then its
     * flavors, then its build type, to find the environment.
     */
    @get:Internal
    abstract val flavors: ListProperty<String>

    /** The name of the variant, such as `acmeDebug`, for messages. It is the build type when there are no flavors. */
    @get:Internal
    abstract val variantName: Property<String>

    init {
        variantName.convention(buildType)
        flavors.convention(emptyList())
    }

    /** Where the Kotlin source goes. It is deleted and written again on every run. */
    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun generate() {
        val config = configFile.get().asFile
        if (!config.isFile) {
            throw GradleException(
                "The Keychest config was not found at $config. Run `keychest init` in the project folder, " +
                    "or point keychest { configFile } at it."
            )
        }

        // Start from nothing, so a file left by an earlier package name or build type cannot survive.
        // `keychest` creates the folder again, readable by the current user only.
        val output = outputDir.get().asFile
        output.deleteRecursively()

        val command = executable.get()
        val errors = ByteArrayOutputStream()
        val exitValue = try {
            execOperations.exec { spec ->
                spec.executable = command
                spec.args(
                    "generate",
                    "--config", config.absolutePath,
                    "--platforms", "kotlin",
                    "--sources-only",
                    "--build-type", buildType.get(),
                )
                if (flavors.get().isNotEmpty()) spec.args("--flavors", flavors.get().joinToString(","))
                // The output folder comes last.
                spec.args("--output", output.absolutePath)
                spec.standardOutput = OutputStream.nullOutputStream()
                spec.errorOutput = errors
                spec.isIgnoreExitValue = true
            }.exitValue
        } catch (e: Exception) {
            throw GradleException(
                "Could not run `$command`. Install Keychest (`brew install parth0072/tap/keychest`), " +
                    "or set keychest { executable = \"/full/path/to/keychest\" } in build.gradle.kts.",
                e,
            )
        }

        if (exitValue != 0) {
            val message = errors.toString(Charsets.UTF_8).trim().ifEmpty { "exit code $exitValue" }
            throw GradleException("Keychest could not generate the secrets for the '${variantName.get()}' variant.\n$message")
        }
    }
}
