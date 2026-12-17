# Keychest Gradle plugin

`dev.keychest.android` runs [`keychest generate`](../docs/REFERENCE.md) for each build variant of an Android app and compiles the generated Kotlin into that variant. It is a preview and is not published yet. How to use it is in the [reference](../docs/REFERENCE.md#android-gradle-plugin), and the [Android sample](../Examples/keychest-sample-android) uses it.

## How it works

- `KeychestPlugin` waits for `com.android.application`. For every variant it registers a `keychestGenerate<Variant>` task and adds the task's output folder as a generated Kotlin source folder, through the Android Gradle plugin's variant API. Anything that reads the variant's sources then runs the task first.
- `KeychestGenerateTask` deletes its output folder and runs `keychest generate --platforms kotlin --sources-only --build-type <build type> [--flavors <flavors>] --output <folder>`. The plugin only passes on the variant's build type and product flavors (`--flavors` is left out for an app without flavors). `keychest` picks the environment from them (the variant's name, then its flavors, then its build type), reads its secrets, and writes the source owner-only.
- The task is untracked on purpose: the values live outside the build, so Gradle cannot tell when they change, and the output holds them, so it must never be cached. It drops the command's normal output and shows only its error message when it fails.

## Develop

```bash
./gradlew check
```

The unit tests run the task against a stand-in `keychest` shell script, so they need no Swift and no Android SDK. The real command and the real Android Gradle plugin are covered by [`Scripts/e2e-android.sh`](../Scripts/e2e-android.sh).
