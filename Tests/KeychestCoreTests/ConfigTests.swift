import XCTest
@testable import KeychestCore

final class ConfigTests: XCTestCase {
    func testParsesValidConfigWithDefaults() throws {
        let config = try Config.parse(sampleYAML)
        XCTAssertEqual(config.backend, .keychain)
        XCTAssertEqual(config.service, "com.example.test")
        XCTAssertEqual(config.environments, ["Debug", "Release"])
        XCTAssertEqual(config.output, Config.Output())
    }

    func testBundledTemplateIsValid() throws {
        XCTAssertNoThrow(try Config.parse(ConfigTemplate.contents))
    }

    func testKeychainBackendRequiresService() {
        let yaml = "global_secrets: [a]"
        XCTAssertThrowsError(try Config.parse(yaml))
    }

    func testOnePasswordBackendRequiresSection() {
        XCTAssertThrowsError(try Config.parse("backend: 1password\nglobal_secrets: [a]"))
        XCTAssertNoThrow(try Config.parse("""
        backend: 1password
        onepassword: { vault: Dev, item: App }
        global_secrets: [a]
        """))
    }

    func testEnvBackendNeedsNoService() throws {
        let config = try Config.parse("backend: env\nglobal_secrets: [a]")
        XCTAssertEqual(config.backend, .env)
    }

    func testRejectsEnvironmentSecretsWithoutEnvironments() {
        XCTAssertThrowsError(try Config.parse("backend: env\nenvironment_secrets: [a]"))
    }

    func testRejectsNoSecrets() {
        XCTAssertThrowsError(try Config.parse("backend: env"))
    }

    func testRejectsDuplicatesAcrossScopes() {
        XCTAssertThrowsError(try Config.parse("""
        backend: env
        environments: [Debug]
        environment_secrets: [a]
        global_secrets: [a]
        """))
    }

    func testRejectsReservedGlobalEnvironmentName() {
        XCTAssertThrowsError(try Config.parse("""
        backend: env
        environments: [Global]
        environment_secrets: [a]
        """))
    }

    func testRejectsInvalidKeyNames() {
        XCTAssertThrowsError(try Config.parse("backend: env\nglobal_secrets: ['bad-name']"))
    }

    func testRequiredAccounts() throws {
        let config = try Config.parse(sampleYAML)
        XCTAssertEqual(config.requiredAccounts(), ["clientID", "apiKeyDebug", "apiKeyRelease"])
        XCTAssertEqual(config.requiredAccounts(environments: ["Debug"]), ["clientID", "apiKeyDebug"])
    }

    func testPlatformsDefaultToSwiftAndKotlinHasDefaults() throws {
        let config = try Config.parse(sampleYAML)
        XCTAssertEqual(config.platforms, [.swift])
        XCTAssertEqual(config.kotlin, Config.Kotlin())
    }

    func testParsesPlatformsAndKotlinSettings() throws {
        let config = try Config.parse(sampleYAML + """

        platforms: [swift, kotlin]
        kotlin:
          path: android/keys
          package: com.acme.app.keys
          type_name: Keys
          gitignore: false
        """)
        XCTAssertEqual(config.platforms, [.swift, .kotlin])
        XCTAssertEqual(config.kotlin, Config.Kotlin(path: "android/keys", packageName: "com.acme.app.keys",
                                                    typeName: "Keys", gitignore: false))
    }

    func testRejectsUnknownEmptyOrDuplicatePlatforms() {
        for platforms in ["[java]", "[]", "[kotlin, kotlin]"] {
            XCTAssertThrowsError(try Config.parse(sampleYAML + "\nplatforms: \(platforms)"), platforms)
        }
    }

    func testUnknownPlatformMessageIsReadable() {
        XCTAssertThrowsError(try Config.parse(sampleYAML + "\nplatforms: [java]")) { error in
            XCTAssertEqual(error as? KeychestError, .invalidConfig("Unknown platform 'java'. Use swift or kotlin."))
        }
    }

    func testRejectsInvalidKotlinSettings() {
        for setting in ["package: com..keys", "package: 1com.keys", "package: com.example.class",
                        "package: com.example.new", "type_name: object", "type_name: 'my-type'"] {
            XCTAssertThrowsError(try Config.parse(sampleYAML + "\nkotlin:\n  \(setting)"), setting)
        }
    }

    func testRejectsKeysThatBecomeTheSameProperty() {
        for global in ["[API_KEY, apiKey]", "[Foo, foo]", "[API_KEY, API__KEY]"] {
            XCTAssertThrowsError(try Config.parse("backend: env\nglobal_secrets: \(global)"), global)
        }
        XCTAssertThrowsError(try Config.parse("backend: env\nenvironments: [Debug]\nenvironment_secrets: [API_KEY, apiKey]"))
    }

    func testCollisionMessageNamesBothKeys() {
        XCTAssertThrowsError(try Config.parse("backend: env\nglobal_secrets: [API_KEY, apiKey]")) { error in
            XCTAssertEqual(error as? KeychestError,
                           .invalidConfig("'API_KEY' and 'apiKey' both become the property 'apiKey'. Rename one of them."))
        }
    }

    func testGlobalAndEnvironmentSecretsMayShareAPropertyName() {
        // They live in different generated types, so the names cannot clash.
        XCTAssertNoThrow(try Config.parse("backend: env\nenvironments: [Debug]\nenvironment_secrets: [API_KEY]\nglobal_secrets: [apiKey]"))
    }

    func testRejectsAnEnvironmentNamedCurrent() {
        XCTAssertThrowsError(try Config.parse("backend: env\nenvironments: [current]\nenvironment_secrets: [a]")) { error in
            XCTAssertEqual(error as? KeychestError, .invalidConfig("'current' is reserved and cannot be used as an environment name."))
        }
    }

    // MARK: - Android build types

    func testAndroidDefaultsToNoMappings() throws {
        XCTAssertEqual(try Config.parse(sampleYAML).android, Config.Android())
    }

    func testParsesBuildTypeMappings() throws {
        let config = try Config.parse(sampleYAML + "\nandroid:\n  build_types:\n    staging: Release\n    benchmark: Release")
        XCTAssertEqual(config.android.buildTypes, ["staging": "Release", "benchmark": "Release"])
    }

    func testAndroidSectionWithoutBuildTypesIsValid() throws {
        XCTAssertEqual(try Config.parse(sampleYAML + "\nandroid: {}").android, Config.Android())
    }

    func testRejectsABuildTypeThatMapsToAnUnknownEnvironment() {
        XCTAssertThrowsError(try Config.parse(sampleYAML + "\nandroid:\n  build_types:\n    staging: Prod")) { error in
            XCTAssertEqual(error as? KeychestError,
                           .invalidConfig("`android.build_types` maps 'staging' to 'Prod', which is not in `environments` (declared: Debug, Release)."))
        }
    }

    func testRejectsInvalidBuildTypeNames() {
        for name in ["''", "'two words'"] {
            XCTAssertThrowsError(try Config.parse(sampleYAML + "\nandroid:\n  build_types:\n    \(name): Release"), name)
        }
    }

    func testABuildTypeUsesTheEnvironmentWithTheSameNameIgnoringCase() throws {
        let config = try Config.parse(sampleYAML)
        XCTAssertEqual(try config.environment(forBuildType: "debug"), "Debug")
        XCTAssertEqual(try config.environment(forBuildType: "release"), "Release")
        XCTAssertEqual(try config.environment(forBuildType: "Debug"), "Debug")
    }

    func testAMappingWinsOverTheName() throws {
        let config = try Config.parse(sampleYAML + "\nandroid:\n  build_types:\n    debug: Release\n    staging: Release")
        XCTAssertEqual(try config.environment(forBuildType: "debug"), "Release")
        XCTAssertEqual(try config.environment(forBuildType: "staging"), "Release")
    }

    func testAnUnmappedBuildTypeSaysHowToMapIt() throws {
        let config = try Config.parse(sampleYAML)
        XCTAssertThrowsError(try config.environment(forBuildType: "staging")) { error in
            XCTAssertEqual(error as? KeychestError, .invalidConfig("""
                The build type 'staging' has no matching environment (declared: Debug, Release). Map it in your config, for example:
                  android:
                    build_types:
                      staging: Release
                """))
        }
    }

    func testAnExactNameBeatsACaseInsensitiveMatch() throws {
        let config = try Config.parse("backend: env\nenvironments: [Debug, DEBUG]\nenvironment_secrets: [a]")
        XCTAssertEqual(try config.environment(forBuildType: "DEBUG"), "DEBUG")
        XCTAssertThrowsError(try config.environment(forBuildType: "debug")) { error in
            XCTAssertTrue("\(error)".contains("matches several environments (Debug, DEBUG)"), "\(error)")
        }
    }

    func testBuildTypesAreIgnoredWithoutEnvironmentSecrets() throws {
        let config = try Config.parse("backend: env\nenvironments: [Debug]\nglobal_secrets: [a]")
        XCTAssertNil(try config.environment(forBuildType: "staging"))
    }

    // MARK: - Android flavors and variants

    /// A white-label app: `acme` has its own release secrets, `beta` has one set for every build type,
    /// and every other flavor (`gamma`) uses the secrets of its build type.
    private let whiteLabelYAML = "backend: env\nenvironments: [AcmeRelease, Beta, Debug, Release]\nenvironment_secrets: [apiKey]\nglobal_secrets: [clientID]"

    func testParsesFlavorAndVariantMappings() throws {
        let config = try Config.parse(sampleYAML + "\nandroid:\n  flavors:\n    free: Debug\n  variants:\n    acmeStaging: Release")
        XCTAssertEqual(config.android.flavors, ["free": "Debug"])
        XCTAssertEqual(config.android.variants, ["acmeStaging": "Release"])
        XCTAssertEqual(config.android.buildTypes, [:])
    }

    func testRejectsAFlavorOrVariantThatMapsToAnUnknownEnvironment() {
        XCTAssertThrowsError(try Config.parse(sampleYAML + "\nandroid:\n  flavors:\n    acme: Acme")) { error in
            XCTAssertEqual(error as? KeychestError,
                           .invalidConfig("`android.flavors` maps 'acme' to 'Acme', which is not in `environments` (declared: Debug, Release)."))
        }
        XCTAssertThrowsError(try Config.parse(sampleYAML + "\nandroid:\n  variants:\n    acmeStaging: Prod")) { error in
            XCTAssertEqual(error as? KeychestError,
                           .invalidConfig("`android.variants` maps 'acmeStaging' to 'Prod', which is not in `environments` (declared: Debug, Release)."))
        }
    }

    func testRejectsInvalidFlavorAndVariantNames() {
        for table in ["flavors", "variants"] {
            for name in ["''", "'two words'"] {
                XCTAssertThrowsError(try Config.parse(sampleYAML + "\nandroid:\n  \(table):\n    \(name): Release"), "\(table) \(name)")
            }
        }
        XCTAssertThrowsError(try Config.parse(sampleYAML + "\nandroid:\n  flavors:\n    '': Release")) { error in
            XCTAssertEqual(error as? KeychestError, .invalidConfig("`android.flavors` has the invalid flavor name ''."))
        }
    }

    func testAVariantUsesTheEnvironmentWithTheSameName() throws {
        let config = try Config.parse(whiteLabelYAML)
        XCTAssertEqual(try config.environment(forBuildType: "release", flavors: ["acme"]), "AcmeRelease")
    }

    func testAFlavorUsesTheEnvironmentWithTheSameNameInEveryBuildType() throws {
        let config = try Config.parse(whiteLabelYAML)
        XCTAssertEqual(try config.environment(forBuildType: "debug", flavors: ["beta"]), "Beta")
        XCTAssertEqual(try config.environment(forBuildType: "release", flavors: ["beta"]), "Beta")
    }

    func testAVariantFallsBackToItsBuildType() throws {
        let config = try Config.parse(whiteLabelYAML)
        XCTAssertEqual(try config.environment(forBuildType: "debug", flavors: ["acme"]), "Debug")
        XCTAssertEqual(try config.environment(forBuildType: "release", flavors: ["gamma"]), "Release")
    }

    func testFlavorsThatMatchNothingChangeNothing() throws {
        // An app whose flavors carry no secrets (free and paid) works as if it had none.
        let config = try Config.parse(sampleYAML)
        XCTAssertEqual(try config.environment(forBuildType: "debug", flavors: ["free"]), "Debug")
        XCTAssertEqual(try config.environment(forBuildType: "release", flavors: ["free", "paid"]), "Release")
        XCTAssertEqual(try config.environment(forBuildType: "debug", flavors: []), try config.environment(forBuildType: "debug"))
    }

    func testAMappingWinsOverANameAtEveryLevel() throws {
        let config = try Config.parse(whiteLabelYAML + "\nandroid:\n  variants:\n    acmeRelease: Release\n  flavors:\n    beta: Debug\n  build_types:\n    release: Debug")
        XCTAssertEqual(try config.environment(forBuildType: "release", flavors: ["acme"]), "Release")
        XCTAssertEqual(try config.environment(forBuildType: "release", flavors: ["beta"]), "Debug")
        XCTAssertEqual(try config.environment(forBuildType: "release", flavors: ["gamma"]), "Debug")
    }

    func testAFlavorMappingIsUsedBeforeTheBuildType() throws {
        let config = try Config.parse(sampleYAML + "\nandroid:\n  flavors:\n    free: Release")
        XCTAssertEqual(try config.environment(forBuildType: "debug", flavors: ["free"]), "Release")
        XCTAssertEqual(try config.environment(forBuildType: "debug", flavors: ["paid"]), "Debug")
    }

    func testSeveralFlavorsUseTheOneThatMatches() throws {
        let config = try Config.parse("backend: env\nenvironments: [Acme, Debug, Release]\nenvironment_secrets: [a]")
        XCTAssertEqual(try config.environment(forBuildType: "debug", flavors: ["acme", "free"]), "Acme")
        XCTAssertEqual(try config.environment(forBuildType: "debug", flavors: ["free", "acme"]), "Acme")
    }

    func testSeveralFlavorsThatAgreeAreFine() throws {
        let config = try Config.parse(sampleYAML + "\nandroid:\n  flavors:\n    acme: Release\n    free: Release")
        XCTAssertEqual(try config.environment(forBuildType: "debug", flavors: ["acme", "free"]), "Release")
    }

    func testSeveralFlavorsThatDisagreeNeedAVariantMapping() throws {
        let yaml = "backend: env\nenvironments: [Acme, Free, Debug]\nenvironment_secrets: [a]"
        XCTAssertThrowsError(try Config.parse(yaml).environment(forBuildType: "debug", flavors: ["acme", "free"])) { error in
            XCTAssertEqual(error as? KeychestError, .invalidConfig("""
                The flavors 'acme' and 'free' use different environments (Acme, Free), so the variant 'acmeFreeDebug' has no single one. Say which one it uses in your config, for example:
                  android:
                    variants:
                      acmeFreeDebug: Acme
                """))
        }
        let mapped = try Config.parse(yaml + "\nandroid:\n  variants:\n    acmeFreeDebug: Debug")
        XCTAssertEqual(try mapped.environment(forBuildType: "debug", flavors: ["acme", "free"]), "Debug")
    }

    func testAVariantThatMatchesNothingSaysWhatItTried() throws {
        let config = try Config.parse(sampleYAML)
        XCTAssertThrowsError(try config.environment(forBuildType: "staging", flavors: ["acme"])) { error in
            XCTAssertEqual(error as? KeychestError, .invalidConfig("""
                The variant 'acmeStaging' has no matching environment (declared: Debug, Release). It looked for 'acmeStaging', then the flavor 'acme', then the build type 'staging'. Map it in your config, for example:
                  android:
                    variants:
                      acmeStaging: Release
                """))
        }
        XCTAssertThrowsError(try config.environment(forBuildType: "staging", flavors: ["acme", "free"])) { error in
            XCTAssertTrue("\(error)".contains("then the flavors 'acme' and 'free', then the build type 'staging'"), "\(error)")
        }
    }

    func testAmbiguousVariantAndFlavorNamesAreRejected() throws {
        let config = try Config.parse("backend: env\nenvironments: [AcmeDebug, ACMEDEBUG, Acme, ACME, Debug]\nenvironment_secrets: [a]")
        XCTAssertThrowsError(try config.environment(forBuildType: "debug", flavors: ["acme"])) { error in
            XCTAssertEqual(error as? KeychestError, .invalidConfig("""
                The variant 'acmeDebug' matches several environments (AcmeDebug, ACMEDEBUG). Say which one it uses in your config, for example:
                  android:
                    variants:
                      acmeDebug: AcmeDebug
                """))
        }
        XCTAssertThrowsError(try config.environment(forBuildType: "release", flavors: ["acme"])) { error in
            XCTAssertTrue("\(error)".contains("The flavor 'acme' matches several environments (Acme, ACME)"), "\(error)")
        }
    }

    func testFlavorsAreIgnoredWithoutEnvironmentSecrets() throws {
        let config = try Config.parse("backend: env\nenvironments: [Debug]\nglobal_secrets: [a]")
        XCTAssertNil(try config.environment(forBuildType: "staging", flavors: ["acme"]))
    }

    func testMissingFileReportsNotFound() {
        XCTAssertThrowsError(try Config.load(from: "/definitely/not/here.yml")) { error in
            XCTAssertEqual(error as? KeychestError, .configNotFound("/definitely/not/here.yml"))
        }
    }
}
