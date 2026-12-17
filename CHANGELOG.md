# Changelog

All notable changes are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- `gradle-plugin/`: a Keychest Gradle plugin for Android apps (`dev.keychest.android`, a preview that is not published yet). It runs `keychest generate` for each build variant and compiles the result into that variant, so there is no `keychest-keys` module to include and no manual `generate` step. A debug build holds only the Debug values and a release build only the Release ones. It has its own unit tests and a CI job.
- `keychest generate --build-type <name>` reads only the environment an Android build type uses, and `--sources-only` writes just the Kotlin source file instead of a Gradle module. The `android.build_types` setting in `.keychest.yml` maps a build type to an environment; a build type with no entry uses the environment with the same name, ignoring case.
- Kotlin output that holds exactly one environment (generated with `--environments`, `--build-type` or the plugin) has `Secrets.current`, the same name in every build type.
- Product flavors, for white-label apps: `keychest generate --flavors acme,free` (with `--build-type`) and `android.flavors` and `android.variants` in `.keychest.yml`. A build variant uses the first environment it finds, looking at its own name (`acmeRelease`), then its flavors (`acme`), then its build type (`release`), so an app whose flavors carry no secrets works as before. The plugin passes each variant's flavors on.
- `Examples/android.keychest.yml` and `Examples/android-flavors.keychest.yml`, and CLI checks for the new options in `Scripts/e2e.sh`.

### Changed
- `Examples/keychest-sample-android` uses the Gradle plugin instead of the generated module. `Scripts/e2e-android.sh` now also checks that each variant holds only its own environment, that the generated files are owner-only, and that a missing secret fails the build without printing any value. It then gives a copy of the sample product flavors and builds variants that find their environment by their own name, their flavor and their build type. It accepts `KEYCHEST_BIN` to use an existing binary.
- `current` is reserved and can no longer be an environment name.

### Fixed
- The Android sample's README named an old Gradle version.

## [1.2.1] - 2026-11-18

### Added
- `Examples/keychest-sample-android`: an Android app that uses the generated Kotlin module with Android Gradle plugin 9.5. It builds in debug and release (R8) and has been run on an emulator.
- `Scripts/e2e-android.sh` and a CI job that build the sample and check that no plaintext secret ends up in the APKs.
- `docs/PRODUCTION.md`: what belongs in an app, keeping environments apart, protecting the generated folders, and installing Keychest safely.
- Signed build provenance for release archives (from this release on), Dependabot for the Swift package, GitHub Actions and the Android sample, and a pull request template.

### Changed
- Rewrote the README around one setup path with a short section each for iOS and Android. Commands, config options, backends and CI moved to `docs/REFERENCE.md`.
- Updated Yams to 6.2.2 and the Android sample's Gradle wrapper to 9.9.1. GitHub Actions are pinned to commit SHAs, and CI runs with a read-only token.

### Security
- Generated files and folders are now owner-only (0600 and 0700), and the output folder is excluded from backups on macOS. Before, they used the default permissions, so other users on the same Mac could read them if the project folder allowed it. Run `keychest generate` again to tighten a folder from an earlier run.

## [1.2.0] - 2026-11-13

### Added
- A prebuilt universal (arm64 + x86_64) macOS binary is attached to every release by a new Release workflow, and the Homebrew formula installs it, so installing no longer builds from source or needs Xcode.

### Changed
- Keys written in SCREAMING_SNAKE_CASE now generate idiomatic camelCase properties: `API_KEY` becomes `apiKey` and `MAPS_API_KEY` becomes `mapsApiKey`. They used to become `aPI_KEY` and `mAPS_API_KEY`, so update any call sites that used the old names. Keys that contain lowercase letters keep their names.

### Fixed
- Keys that would become the same property (for example `Foo` and `foo`, or `API_KEY` and `apiKey`) are now rejected with a clear message instead of generating code that does not compile.

## [1.1.0] - 2026-11-09

### Added
- Kotlin output for Android and other JVM projects: `platforms: [swift, kotlin]` and a `kotlin:` block in `.keychest.yml`, a `--platforms` option for `keychest generate`, and a generated Gradle module with the same API shape as the Swift package.
- `Examples/kotlin.keychest.yml` and a Gradle end-to-end check, `Scripts/e2e-kotlin.sh`.

### Fixed
- Swift output no longer refers to a missing `SecretsEnvironmentProtocol` when `environments` are declared without any `environment_secrets`.

## [1.0.0] - 2026-11-04

### Added
- `Examples/keychest-sample`: a SwiftUI sample app that uses Keychest.
- Homebrew install: `brew install parth0072/tap/keychest`.

### Changed
- `BackendKind` now conforms to `Decodable` only (it was `Codable, CaseIterable`).
- Shorter README with a quick start, and a License section.

### Removed
- Unused public API in `KeychestCore`: `Obfuscator.decode(_:salt:)` and `Obfuscator.randomSalt(using:)`.

## [0.1.0] - 2026-11-03

### Added
- Initial release: `init`, `set`, `remove`, `generate`, `check` commands.
- Backends: macOS Keychain, environment variables (CI), 1Password CLI (read-only).
- Generated dependency-free Swift package with per-environment and global secrets,
  protocols for dependency injection, and per-run random salt.
- `--environments` filter to keep other environments' secrets off a machine.
