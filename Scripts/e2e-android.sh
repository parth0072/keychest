#!/usr/bin/env bash
# End-to-end check for the Android sample and the Keychest Gradle plugin. While Gradle builds the debug and
# release APKs, the plugin runs `keychest generate` with fake values from the env backend. Checks that each
# variant holds only its own environment, that the generated files are owner-only, that no plaintext secret
# ends up in either APK, and that a missing secret fails the build without printing any value. Then it gives
# the copy of the sample product flavors (a white-label app) and checks that each flavored variant finds its
# environment by its own name, by its flavor, or by its build type, and needs only that environment's secrets.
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

GENERATED="app/build/generated/keychest"
SOURCE_PATH="dev/keychest/sample/keys/Secrets.kt"

# An APK holds none of the given plaintext secrets, and the folder generated for its variant is owner-only,
# because it holds the encoded values next to their salt.
check_build() { # variant, APK, plaintext secrets that must not be in it...
  local variant="$1" apk="$2" folder="$GENERATED/$1" unpacked="$WORK/unpacked-$1" patterns=() secret
  shift 2
  [ -f "$apk" ] || fail "$apk was not built"
  mkdir -p "$unpacked"
  unzip -q "$apk" -d "$unpacked"
  for secret in "$@"; do patterns+=(-e "$secret"); done
  if grep -rlaF "${patterns[@]}" "$unpacked"; then
    fail "plaintext secret found in the $variant APK"
  fi
  [ -f "$folder/$SOURCE_PATH" ] || fail "$folder/$SOURCE_PATH was not generated"
  ls -ld "$folder" | grep -q '^drwx------' || fail "$folder is not owner-only"
  [ -z "$(find "$folder" -type f ! -perm 0600)" ] || fail "files in $folder are not owner-only"
}

# A variant's generated source holds the one environment it uses, and says so in Secrets.current.
check_environment() { # variant, the environment it holds, all the environments of the config
  local source="$GENERATED/$1/$SOURCE_PATH" other
  grep -q "object $2 " "$source" || fail "the $1 build has no $2 environment"
  for other in $3; do
    [ "$other" = "$2" ] || ! grep -q "object $other " "$source" || fail "the $1 build holds the $other environment"
  done
  grep -q 'val current: SecretsEnvironment' "$source" || fail "the $1 build has no Secrets.current"
}

./gradlew --no-daemon --console=plain -q :app:assembleDebug :app:assembleRelease

# Each variant holds only its own environment, so a debug build never ships the Release key.
for variant in debug release; do
  check_build "$variant" "app/build/outputs/apk/$variant/app-$variant.apk" ci-client-id ci-debug-key-111 ci-release-key-222
done
check_environment debug Debug "Debug Release"
check_environment release Release "Debug Release"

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

# Flavors: a white-label app. `acme` has secrets of its own for debug builds (the variant acmeDebug is named
# like the environment AcmeDebug), `beta` has one set for every build type (its flavor is named like the
# environment Beta), and `gamma` has none of its own, so it uses the secrets of its build type.
cat >> app/build.gradle.kts <<'KTS'

android {
    flavorDimensions += "brand"
    productFlavors {
        create("acme")
        create("beta")
        create("gamma")
    }
}
KTS
sed -e 's/^environments:.*/environments: [AcmeDebug, Beta, Debug, Release]/' .keychest.yml > .keychest.flavors.yml
mv .keychest.flavors.yml .keychest.yml
export apiKeyAcmeDebug=ci-acme-key-333 apiKeyBeta=ci-beta-key-444

# Only the secrets of the environments these variants use are needed, so the Release key is left out.
env -u apiKeyRelease ./gradlew --no-daemon --console=plain -q :app:assembleAcmeDebug :app:assembleBetaDebug :app:assembleGammaDebug

ALL_SECRETS=(ci-client-id ci-debug-key-111 ci-acme-key-333 ci-beta-key-444)
ENVIRONMENTS="AcmeDebug Beta Debug Release"
for flavor in acme beta gamma; do
  check_build "${flavor}Debug" "app/build/outputs/apk/$flavor/debug/app-$flavor-debug.apk" "${ALL_SECRETS[@]}"
done
check_environment acmeDebug AcmeDebug "$ENVIRONMENTS"   # the variant's own name
check_environment betaDebug Beta "$ENVIRONMENTS"         # the flavor's name
check_environment gammaDebug Debug "$ENVIRONMENTS"       # neither: the build type decides

echo "e2e android OK"
