#!/usr/bin/env bash
# End-to-end check for the Android sample and the Keychest Gradle plugin. While Gradle builds the debug and
# release APKs, the plugin runs `keychest generate` with fake values from the env backend. Checks that each
# variant holds only its own environment, that the generated files are owner-only, that no plaintext secret
# ends up in either APK, and that a missing secret fails the build without printing any value.
# Needs a JDK (17+), the Android SDK (ANDROID_HOME) and network access for Gradle.
# Set KEYCHEST_BIN to use an existing keychest binary instead of building one.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

if [ -z "${ANDROID_HOME:-}" ]; then
  for candidate in "$HOME/Library/Android/sdk" /opt/homebrew/share/android-commandlinetools; do
    if [ -d "$candidate/platforms" ]; then ANDROID_HOME="$candidate"; break; fi
  done
fi
[ -d "${ANDROID_HOME:-}" ] || { echo "Android SDK not found: set ANDROID_HOME" >&2; exit 1; }
export ANDROID_HOME

if [ -n "${KEYCHEST_BIN:-}" ]; then
  BIN="$KEYCHEST_BIN"
else
  swift build --package-path "$ROOT" >/dev/null
  BIN="$(swift build --package-path "$ROOT" --show-bin-path)/keychest"
fi

# The plugin runs `keychest` from the PATH, like an app would.
mkdir "$WORK/bin"
ln -s "$(cd "$(dirname "$BIN")" && pwd)/$(basename "$BIN")" "$WORK/bin/keychest"
export PATH="$WORK/bin:$PATH"

# Work on copies so the repository stays clean. The sample finds the plugin at ../../gradle-plugin, so keep
# that layout. Leave out local IDE files such as the daemon JVM pin Android Studio generates, so every
# machine builds the same way.
EXCLUDES=(--exclude build --exclude .gradle --exclude .kotlin --exclude .idea
          --exclude local.properties --exclude gradle-daemon-jvm.properties)
mkdir -p "$WORK/Examples"
rsync -a "${EXCLUDES[@]}" "$ROOT/gradle-plugin/" "$WORK/gradle-plugin/"
rsync -a "${EXCLUDES[@]}" "$ROOT/Examples/keychest-sample-android/" "$WORK/Examples/keychest-sample-android/"
cd "$WORK/Examples/keychest-sample-android"

# The sample's own config with the env backend, so no Keychain is involved and the two cannot drift apart.
sed -e 's/^backend:.*/backend: env/' .keychest.yml > .keychest.env.yml
mv .keychest.env.yml .keychest.yml
export clientID=ci-client-id apiKeyDebug=ci-debug-key-111 apiKeyRelease=ci-release-key-222

./gradlew --no-daemon --console=plain -q :app:assembleDebug :app:assembleRelease

GENERATED="app/build/generated/keychest"
SOURCE_PATH="dev/keychest/sample/keys/Secrets.kt"

for variant in debug release; do
  apk="app/build/outputs/apk/$variant/app-$variant.apk"
  [ -f "$apk" ] || fail "$apk was not built"
  unpacked="$WORK/unpacked-$variant"
  mkdir -p "$unpacked"
  unzip -q "$apk" -d "$unpacked"
  if grep -rlaF -e ci-client-id -e ci-debug-key-111 -e ci-release-key-222 "$unpacked"; then
    fail "plaintext secret found in the $variant APK"
  fi

  # The generated folder holds the encoded values next to their salt, so only its owner may read it.
  folder="$GENERATED/$variant"
  [ -f "$folder/$SOURCE_PATH" ] || fail "$folder/$SOURCE_PATH was not generated"
  ls -ld "$folder" | grep -q '^drwx------' || fail "$folder is not owner-only"
  [ -z "$(find "$folder" -type f ! -perm 0600)" ] || fail "files in $folder are not owner-only"
done

# Each variant holds only its own environment, so a debug build never ships the Release key.
debug_source="$GENERATED/debug/$SOURCE_PATH"
release_source="$GENERATED/release/$SOURCE_PATH"
grep -q 'object Debug' "$debug_source" || fail "the debug build has no Debug environment"
grep -q 'object Release' "$debug_source" && fail "the debug build holds the Release environment"
grep -q 'object Release' "$release_source" || fail "the release build has no Release environment"
grep -q 'object Debug' "$release_source" && fail "the release build holds the Debug environment"
grep -q 'val current: SecretsEnvironment' "$debug_source" || fail "the debug build has no Secrets.current"

# A missing secret fails the build, names the secret, and shows no value.
set +e
output="$(env -u apiKeyRelease ./gradlew --no-daemon --console=plain :app:assembleRelease 2>&1)"
status=$?
set -e
[ "$status" -ne 0 ] || fail "the release build passed without apiKeyRelease"
echo "$output" | grep -q 'apiKeyRelease' || fail "the error does not name the missing secret"
if echo "$output" | grep -qF -e ci-client-id -e ci-debug-key-111 -e ci-release-key-222; then
  fail "a secret value was printed"
fi

echo "e2e android OK"
