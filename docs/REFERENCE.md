# Keychest reference

The [README](../README.md) shows the quick path. This page has the details.

## Commands

| Command | What it does |
| --- | --- |
| `keychest init` | Create `.keychest.yml`. |
| `keychest set <name> [-e Env]` | Store a secret. Hidden prompt, or `--stdin` for scripts. The value is never a command-line argument. |
| `keychest remove <name> [-e Env]` | Delete a secret. |
| `keychest check` | Show which secrets exist. Never prints values. Exits `1` if any are missing. |
| `keychest generate` | Write the Swift package and/or Kotlin module. `--platforms swift,kotlin` picks one or both. |

Every command takes `-c <path>` to use another config file. `check` and `generate` take `--environments Release` to read only some environments.

`generate` has two more options, made for the [Android Gradle plugin](#android-gradle-plugin):

- `--build-type debug` reads only the environment that Android build type uses (see `android.build_types` below), instead of `--environments`. The two cannot be combined.
- `--sources-only` writes just the Kotlin source file, in folders named after its package, instead of a Gradle module. It needs `--platforms kotlin`.

When the generated Kotlin holds exactly one environment, as it does with either option, it also has `Secrets.current`, which is that environment. That is why `current` cannot be an environment name.

## Config options

```yaml
backend: keychain          # keychain | env | 1password
platforms: [swift]         # swift, kotlin or both

output:                    # the Swift package (all optional)
  path: KeychestKeys
  package_name: KeychestKeys

kotlin:                    # the Kotlin module (all optional)
  path: keychest-keys
  package: com.yourcompany.yourapp.keys

android:                   # only for the Android Gradle plugin (optional)
  build_types:
    staging: Release       # the staging build type uses the Release environment
```

Names use letters, digits and underscores and start with a letter. `MySecretKey` becomes the property `mySecretKey`, and `MAPS_API_KEY` becomes `mapsApiKey`. More examples are in [`Examples/`](../Examples).

A build type uses the environment with the same name, ignoring case: `debug` uses `Debug`. List a build type under `android.build_types` when it has no such environment, or should use another one. A config without `environment_secrets` needs no mapping, because every build type gets the same values.

## Android Gradle plugin

The plugin (`dev.keychest.android`, in [`gradle-plugin/`](../gradle-plugin)) is a preview. It runs `keychest generate` for each build variant of an Android app and compiles the result into that variant, so there is no `keychest-keys` module to include and no manual `generate` step. A debug build holds only the Debug values and a release build only the Release ones. It is not published yet, so apps outside this repository can use it from a checkout:

```kotlin
// settings.gradle.kts
pluginManagement {
    includeBuild("path/to/keychest/gradle-plugin")
}

// app/build.gradle.kts
plugins {
    id("com.android.application")
    id("dev.keychest.android")
}
```

Then `Secrets.Global.clientID` is the same everywhere and `Secrets.current.apiKey` is the value for the build's own environment. The [Android sample](../Examples/keychest-sample-android) shows all of it. The `kotlin.package` setting in `.keychest.yml` says where the `Secrets` object lives.

Both settings of the optional `keychest { }` block have a default:

```kotlin
keychest {
    configFile.set(file("../.keychest.yml"))          // default: .keychest.yml in the root project folder
    executable.set("/opt/homebrew/bin/keychest")      // default: keychest, found on the PATH
}
```

Things to know:

- **Keychest must be installed** where Gradle runs. IDEs started from the Dock may not see your shell's PATH: set `executable` to a full path if the build cannot find it.
- **It runs on every build** (the task is never up to date, because Gradle cannot see when a secret changes), and every build gets a new random salt, so the Kotlin compile and the packaging steps run again too. That costs a few seconds.
- **The Keychain** is read by the `keychest` command that Gradle starts. macOS may ask for permission the first time: choose Always Allow. In CI, use the `env` backend as shown [below](#ci).
- **A missing secret** fails the build and names the secret. No value is ever printed.
- **The generated source** is in `app/build/generated/keychest/<variant>/`, readable by its owner only. Treat `build/` like the generated folders in [production](PRODUCTION.md#3-protect-the-generated-folders).
- **Not there yet:** product flavors (the build type decides the environment), `BuildConfig` fields and manifest placeholders.

## Backends

| Backend | Read | Write | Notes |
| --- | :-: | :-: | --- |
| `keychain` | ✅ | ✅ | macOS login keychain. macOS may ask for permission the first time: choose Always Allow. |
| `env` | ✅ | – | Reads environment variables. Meant for CI, and works on Linux. |
| `1password` | ✅ | – | Reads from 1Password with the `op` CLI. Needs an `onepassword:` section with `vault` and `item`. |

To add a backend, see [CONTRIBUTING.md](../CONTRIBUTING.md).

## CI

CI machines have no Keychain, so use the `env` backend. Keep a copy of your config with `backend: env` (say `ci.keychest.yml`) and give the CI your secrets under the same names. `apiKeyRelease` is the Release value of `apiKey`:

```yaml
- run: keychest generate --config ci.keychest.yml --environments Release
  env:
    apiKeyRelease: ${{ secrets.API_KEY_RELEASE }}
    clientID: ${{ secrets.CLIENT_ID }}
```

`--environments Release` keeps the other environments' secrets off that machine.
