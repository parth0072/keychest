package dev.keychest.gradle

import org.gradle.api.GradleException
import org.gradle.api.internal.project.ProjectInternal
import org.gradle.testfixtures.ProjectBuilder
import org.junit.jupiter.api.io.TempDir
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * Runs the task against a stand-in `keychest` shell script, so these tests need no Swift, no Keychain
 * and no Android SDK. The real command and the real Android Gradle plugin are covered by
 * Scripts/e2e-android.sh.
 */
class KeychestGenerateTaskTest {
    @TempDir
    lateinit var dir: File

    private val config get() = File(dir, ".keychest.yml").also { if (!it.exists()) it.writeText("backend: env\n") }
    private val out get() = File(dir, "out")

    /** A `keychest` that runs [body] as a POSIX shell script. */
    private fun fakeKeychest(body: String): String {
        val script = File(dir, "fake-keychest")
        script.writeText("#!/bin/sh\n$body\n")
        script.setExecutable(true)
        return script.absolutePath
    }

    private fun task(
        executable: String,
        configFile: File = config,
        flavors: List<String>? = null,
        variantName: String? = null,
    ): KeychestGenerateTask {
        val project = ProjectBuilder.builder().withProjectDir(dir).build()
        return project.tasks.register("keychestGenerateDebug", KeychestGenerateTask::class.java) {
            it.executable.set(executable)
            it.configFile.set(configFile)
            it.buildType.set("debug")
            flavors?.let(it.flavors::set)
            variantName?.let(it.variantName::set)
            it.outputDir.set(out)
        }.get()
    }

    @Test
    fun `runs keychest for the build type and writes into the output folder`() {
        val args = File(dir, "args.txt")
        val exe = fakeKeychest("printf '%s\\n' \"\$@\" > '${args.absolutePath}'")

        task(exe).generate()

        assertEquals(
            listOf(
                "generate", "--config", config.absolutePath, "--platforms", "kotlin", "--sources-only",
                "--build-type", "debug", "--output", out.absolutePath,
            ),
            args.readLines(),
        )
    }

    @Test
    fun `passes the flavors of the variant, in order, before the output folder`() {
        val args = File(dir, "args.txt")
        val exe = fakeKeychest("printf '%s\\n' \"\$@\" > '${args.absolutePath}'")

        task(exe, flavors = listOf("acme", "free")).generate()

        assertEquals(
            listOf(
                "generate", "--config", config.absolutePath, "--platforms", "kotlin", "--sources-only",
                "--build-type", "debug", "--flavors", "acme,free", "--output", out.absolutePath,
            ),
            args.readLines(),
        )
    }

    @Test
    fun `an empty list of flavors passes none`() {
        val args = File(dir, "args.txt")
        val exe = fakeKeychest("printf '%s\\n' \"\$@\" > '${args.absolutePath}'")

        task(exe, flavors = emptyList()).generate()

        assertFalse("--flavors" in args.readLines(), args.readText())
    }

    @Test
    fun `starts from an empty output folder`() {
        File(out, "stale/Old.kt").apply { parentFile.mkdirs(); writeText("stale") }
        // The stand-in refuses to run if the folder is still there, and creates it like keychest does.
        val exe = fakeKeychest(
            "for last; do :; done\n" +
                "if [ -e \"\$last\" ]; then echo 'the output folder still exists' >&2; exit 3; fi\n" +
                "mkdir -p \"\$last/com/example\" && echo new > \"\$last/com/example/Secrets.kt\"",
        )

        task(exe).generate()

        assertFalse(File(out, "stale/Old.kt").exists())
        assertTrue(File(out, "com/example/Secrets.kt").exists())
    }

    @Test
    fun `a failure shows the error message and never the normal output`() {
        val exe = fakeKeychest(
            "echo 'printed-on-stdout'\n" +
                "echo 'error: Missing 1 secret(s) in the Keychain backend: apiKeyDebug' >&2\n" +
                "exit 1",
        )

        val message = assertFailsWith<GradleException> { task(exe).generate() }.message.orEmpty()

        assertTrue("'debug' variant" in message, message)
        assertTrue("Missing 1 secret(s) in the Keychain backend: apiKeyDebug" in message, message)
        assertFalse("printed-on-stdout" in message, message)
    }

    @Test
    fun `a failure names the variant, not just its build type`() {
        val exe = fakeKeychest("echo 'error: no environment' >&2\nexit 1")

        val message = assertFailsWith<GradleException> {
            task(exe, flavors = listOf("acme"), variantName = "acmeDebug").generate()
        }.message.orEmpty()

        assertTrue("'acmeDebug' variant" in message, message)
        assertFalse("'debug'" in message, message)
    }

    @Test
    fun `a failure without a message still says what happened`() {
        val message = assertFailsWith<GradleException> { task(fakeKeychest("exit 7")).generate() }.message.orEmpty()
        assertTrue("exit code 7" in message, message)
    }

    @Test
    fun `a missing keychest command explains how to install it`() {
        val message = assertFailsWith<GradleException> { task(File(dir, "no-such-command").absolutePath).generate() }
            .message.orEmpty()

        assertTrue("Could not run" in message, message)
        assertTrue("brew install parth0072/tap/keychest" in message, message)
        assertTrue("executable" in message, message)
    }

    @Test
    fun `a missing config file says where it looked`() {
        val missing = File(dir, "nowhere/.keychest.yml")
        val message = assertFailsWith<GradleException> { task(fakeKeychest("exit 0"), missing).generate() }
            .message.orEmpty()

        assertTrue(missing.path in message, message)
        assertTrue("keychest init" in message, message)
    }

    @Test
    fun `the keychest block has defaults`() {
        val project = ProjectBuilder.builder().withProjectDir(dir).build()
        project.pluginManager.apply("dev.keychest.android")

        val keychest = project.extensions.getByType(KeychestExtension::class.java)
        assertEquals("keychest", keychest.executable.get())
        assertEquals(File(dir, ".keychest.yml"), keychest.configFile.get().asFile)
    }

    @Test
    fun `the plugin refuses a module that is not an Android app`() {
        val project = ProjectBuilder.builder().withProjectDir(dir).build()
        project.pluginManager.apply("dev.keychest.android")

        val failure = assertFailsWith<Exception> { (project as ProjectInternal).evaluate() }

        val messages = generateSequence<Throwable>(failure) { it.cause }.mapNotNull { it.message }.joinToString("\n")
        assertTrue("com.android.application" in messages, messages)
    }
}
