# keychest-sample-android

A minimal Android app showing how to use [Keychest](../../README.md) to keep API keys out of a repository. The real values live in your macOS Keychain. This folder only contains their *names*.

It uses the [Keychest Gradle plugin](../../docs/REFERENCE.md#android-gradle-plugin) (a preview, built from this repository), which runs Keychest for every build variant. It uses the same secret names and Keychain service as the [iOS sample](../keychest-sample), so if you already ran that one, your values are stored and you can skip straight to building.

## Run it

You need Keychest, a JDK 17 or newer, and the Android SDK with platform 36 and build-tools 36 (Android Studio installs these):

```bash
brew install parth0072/tap/keychest
```

Clone Keychest and move into this folder:

```bash
cd Examples/keychest-sample-android
```

Typing is hidden, so press Return after each value. Use fake values: the app prints them on screen.

```bash
keychest set apiKey
```

`apiKey` is asked twice, for Debug and then Release.

```bash
keychest set clientID
```

There is no `keychest generate` step: the plugin runs it for you. Open this folder in Android Studio and run the `app` configuration, or, with an emulator or device connected:

```bash
./gradlew installDebug
```

The screen shows `clientID` and the `apiKey` for the build type. Switch the build variant to `release` to see the Release value.

If the build says it could not run `keychest`, your IDE does not see your shell's PATH. Put the full path in `app/build.gradle.kts`:

```kotlin
keychest { executable.set("/opt/homebrew/bin/keychest") }
```

## How it fits together

- `.keychest.yml` lists the secret names and environments, and the package of the generated code (`platforms: [kotlin]`). No values, so it is safe to commit.
- `settings.gradle.kts` includes the plugin from `../../gradle-plugin`. An app outside this repository would apply a released version instead.
- `app/build.gradle.kts` applies `dev.keychest.android`. For each variant the plugin runs `keychest generate`, writes the Kotlin source into `app/build/generated/keychest/<variant>/` (owner-only, never committed) and compiles it into that variant.
- A debug build holds only the Debug values and a release build only the Release ones. `Secrets.current` is the build's own environment, so `MainActivity.kt` is the same in both.
- Until you have stored the values with `keychest set`, the build stops and names the missing secrets.

## Notes

- Built with Android Gradle plugin 9.5.1, Gradle 9.9.1 (the wrapper downloads it) and Kotlin 2.4.21 for the plugin. The release build uses R8, and is signed with the debug key so you can install it.
- Values are stored in your login Keychain under the service `com.example.myapp`. Remove them with `keychest remove apiKey` and `keychest remove clientID`.
- Anything shipped inside an app can be extracted: tools such as jadx can recover these values from the APK. See the [threat model](../../docs/THREAT_MODEL.md).

Part of Keychest, released under the [MIT License](../../LICENSE).
