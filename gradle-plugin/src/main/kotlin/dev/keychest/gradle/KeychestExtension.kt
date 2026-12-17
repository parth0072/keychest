package dev.keychest.gradle

import org.gradle.api.file.RegularFileProperty
import org.gradle.api.provider.Property

/**
 * The `keychest { }` block of an Android app module. Both settings have a default, so most projects
 * never write the block.
 */
abstract class KeychestExtension {
    /** The Keychest config. Defaults to `.keychest.yml` in the root project folder. */
    abstract val configFile: RegularFileProperty

    /**
     * The `keychest` command: a name found on the PATH, or a full path. Defaults to `keychest`.
     * Set it when Gradle does not see the PATH of your shell, which happens for IDEs started from the Dock.
     */
    abstract val executable: Property<String>
}
