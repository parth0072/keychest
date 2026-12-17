#!/usr/bin/env bash
# End-to-end check: generate a package with the env backend, make sure no plaintext
# leaks into it, then compile it and confirm the decoded values round-trip.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

swift build --package-path "$ROOT" >/dev/null
BIN="$(swift build --package-path "$ROOT" --show-bin-path)/keychest"

cd "$WORK"
cat > .keychest.yml <<'YAML'
backend: env
environments: [Debug, Release]
environment_secrets: [apiKey]
global_secrets: [clientID, MAPS_API_KEY]
YAML

export clientID='cid-ünï-$p€cial "q" \ ` x' apiKeyDebug=dbg-key-123 apiKeyRelease=rel-key-456 MAPS_API_KEY=maps-key-789

"$BIN" check
"$BIN" generate

if grep -rE "dbg-key-123|rel-key-456|maps-key-789|cid-" KeychestKeys; then
  echo "FAIL: plaintext secret found in generated code" >&2
  exit 1
fi

mkdir -p consumer/Sources/consumer
cat > consumer/Package.swift <<'SWIFT'
// swift-tools-version:5.5
import PackageDescription
let package = Package(
    name: "consumer",
    dependencies: [.package(path: "../KeychestKeys")],
    targets: [.executableTarget(name: "consumer",
                                dependencies: [.product(name: "KeychestKeys", package: "KeychestKeys")])]
)
SWIFT
cat > consumer/Sources/consumer/main.swift <<'SWIFT'
import KeychestKeys
print(Secrets.Global().clientID)
print(Secrets.Debug().apiKey)
print(Secrets.Release().apiKey)
print(Secrets.Global().mapsApiKey)
SWIFT

ACTUAL="$(swift run --package-path consumer consumer)"
EXPECTED="$(printf '%s\n%s\n%s\n%s' "$clientID" "$apiKeyDebug" "$apiKeyRelease" "$MAPS_API_KEY")"
if [ "$ACTUAL" != "$EXPECTED" ]; then
  echo "FAIL: decoded values differ from originals" >&2
  exit 1
fi

# The Android Gradle plugin asks for the Kotlin source of one build type at a time. (Scripts/e2e-android.sh
# runs the plugin itself.) Each build type must get only its own environment, and no Gradle module.
fail() { echo "FAIL: $*" >&2; exit 1; }

check_sources() { # build type, the environment it holds, the environment it must not hold
  local dir="sources-$1" file="sources-$1/keychest/keys/Secrets.kt"
  "$BIN" generate --platforms kotlin --sources-only --build-type "$1" --output "$dir" >/dev/null
  [ -f "$file" ] || fail "$file was not generated"
  [ ! -e "$dir/build.gradle.kts" ] || fail "--sources-only wrote a Gradle module"
  grep -q "object $2 " "$file" || fail "the $1 sources have no $2 environment"
  if grep -q "object $3 " "$file"; then fail "the $1 sources hold the $3 environment"; fi
  grep -q "val current: SecretsEnvironment" "$file" || fail "the $1 sources have no Secrets.current"
  if grep -rE "dbg-key-123|rel-key-456|maps-key-789|cid-" "$dir"; then fail "plaintext secret found in the $1 sources"; fi
}
check_sources debug Debug Release
check_sources release Release Debug

expect_failure() { # a fragment of the error message, then the command that must fail
  local fragment="$1" output status=0
  shift
  output="$("$@" 2>&1)" || status=$?
  [ "$status" -ne 0 ] || fail "this should have failed: $*"
  echo "$output" | grep -qi -- "$fragment" || fail "expected '$fragment' in the error: $output"
}
expect_failure "no matching environment" "$BIN" generate --platforms kotlin --sources-only --build-type staging --output sources-staging
expect_failure "not both" "$BIN" generate --platforms kotlin --build-type debug --environments Debug --output sources-both
expect_failure "kotlin" "$BIN" generate --sources-only --output sources-swift

# Flavors: a variant looks for an environment named like itself, then like its flavors, then like its build type.
cat > flavors.keychest.yml <<'YAML'
backend: env
environments: [AcmeRelease, Beta, Debug, Release]
environment_secrets: [apiKey]
global_secrets: [clientID, MAPS_API_KEY]
YAML
export apiKeyAcmeRelease=acme-rel-key-111 apiKeyBeta=beta-key-222

check_variant() { # build type, flavors, the environment the variant holds
  local name="$1-${2//,/-}" other
  local dir="variant-$name" file="variant-$name/keychest/keys/Secrets.kt"
  "$BIN" generate --config flavors.keychest.yml --platforms kotlin --sources-only --build-type "$1" --flavors "$2" --output "$dir" >/dev/null
  [ -f "$file" ] || fail "$file was not generated"
  grep -q "object $3 " "$file" || fail "the $name sources have no $3 environment"
  for other in AcmeRelease Beta Debug Release; do
    [ "$other" = "$3" ] || ! grep -q "object $other " "$file" || fail "the $name sources hold the $other environment"
  done
  grep -q "val current: SecretsEnvironment" "$file" || fail "the $name sources have no Secrets.current"
  if grep -rE "acme-rel-key-111|beta-key-222|dbg-key-123|rel-key-456" "$dir"; then fail "plaintext secret found in the $name sources"; fi
}
check_variant release acme AcmeRelease  # the variant's own name
check_variant debug beta Beta           # a flavor's name, in every build type
check_variant release beta Beta         # ... even when the build type has an environment too
check_variant debug acme Debug          # nothing is named AcmeDebug or Acme: the build type decides
check_variant release gamma Release
check_variant debug acme,free Debug     # several flavors

expect_failure "looked for 'gammaStaging'" "$BIN" generate --config flavors.keychest.yml --platforms kotlin --sources-only --build-type staging --flavors gamma --output variant-staging
expect_failure "goes with --build-type" "$BIN" generate --config flavors.keychest.yml --platforms kotlin --sources-only --flavors acme --output variant-none

echo "e2e OK"
