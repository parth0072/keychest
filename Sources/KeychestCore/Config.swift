import Foundation
import Yams

/// Where secret values are fetched from at generation time.
public enum BackendKind: String, Decodable {
    case keychain
    case env
    case onepassword = "1password"
}

/// Which language the generated code is written in.
public enum Platform: String, Equatable {
    case swift
    case kotlin

    /// Parses names such as `swift` and `kotlin`, rejecting anything else with a readable message.
    public static func parse(_ names: [String]) throws -> [Platform] {
        try names.map { name in
            guard let platform = Platform(rawValue: name) else {
                throw KeychestError.invalidConfig("Unknown platform '\(name)'. Use swift or kotlin.")
            }
            return platform
        }
    }
}

/// Parsed `.keychest.yml`. The config only ever contains key *names*, never values,
/// so it is safe to commit.
public struct Config: Equatable {
    public struct Output: Equatable {
        /// Directory the generated Swift package is written to.
        public var path: String
        /// Name of the generated Swift package / library product (what you `import`).
        public var packageName: String
        /// Name of the top-level generated namespace, e.g. `Secrets`.
        public var typeName: String
        /// Write a `.gitignore` into the output directory so generated code is never committed.
        public var gitignore: Bool

        public init(path: String = "KeychestKeys",
                    packageName: String = "KeychestKeys",
                    typeName: String = "Secrets",
                    gitignore: Bool = true) {
            self.path = path
            self.packageName = packageName
            self.typeName = typeName
            self.gitignore = gitignore
        }
    }

    public struct OnePassword: Equatable, Decodable {
        public var vault: String
        public var item: String
        public init(vault: String, item: String) {
            self.vault = vault
            self.item = item
        }
    }

    public struct Kotlin: Equatable {
        /// Directory the generated Gradle module is written to.
        public var path: String
        /// Package of the generated code, e.g. `com.example.keys`.
        public var packageName: String
        /// Name of the top-level generated object, e.g. `Secrets`.
        public var typeName: String
        /// Write a `.gitignore` into the output directory so generated code is never committed.
        public var gitignore: Bool

        public init(path: String = "keychest-keys",
                    packageName: String = "keychest.keys",
                    typeName: String = "Secrets",
                    gitignore: Bool = true) {
            self.path = path
            self.packageName = packageName
            self.typeName = typeName
            self.gitignore = gitignore
        }
    }

    /// Settings for Android projects that use the Keychest Gradle plugin.
    ///
    /// A build variant uses the environment found by looking at its name, then its product flavors, then
    /// its build type, in that order (see `environment(forBuildType:flavors:)`). Each of the three tables
    /// below says which environment a name uses when it is not simply the environment with the same name.
    public struct Android: Equatable {
        /// Maps a build type to the environment it uses, for example `staging: Release`. A build type
        /// that is not listed uses the environment with the same name, ignoring case (`debug` uses `Debug`).
        public var buildTypes: [String: String]
        /// Maps a product flavor to the environment its variants use, for example `acme: Acme`. A flavor
        /// that is not listed uses the environment with the same name, if there is one.
        public var flavors: [String: String]
        /// Maps a build variant to the environment it uses, for example `acmeStaging: AcmeRelease`. A
        /// variant that is not listed uses the environment with the same name, if there is one.
        public var variants: [String: String]

        public init(buildTypes: [String: String] = [:],
                    flavors: [String: String] = [:],
                    variants: [String: String] = [:]) {
            self.buildTypes = buildTypes
            self.flavors = flavors
            self.variants = variants
        }
    }

    public var backend: BackendKind
    /// Keychain service name (keychain backend only). Reverse-DNS is recommended.
    public var service: String?
    public var onePassword: OnePassword?
    /// Build configurations, e.g. `Debug`, `Release`, `Staging`.
    public var environments: [String]
    /// Secrets that have a different value per environment. Stored as `<key><Environment>`.
    public var environmentSecrets: [String]
    /// Secrets shared by every environment. Stored as `<key>`.
    public var globalSecrets: [String]
    public var output: Output
    /// Languages to generate code for. Defaults to Swift only.
    public var platforms: [Platform]
    /// Settings for the Kotlin (Android / JVM) module, used when `platforms` includes `kotlin`.
    public var kotlin: Kotlin
    /// Settings for the Android Gradle plugin.
    public var android: Android

    public init(backend: BackendKind = .keychain,
                service: String? = nil,
                onePassword: OnePassword? = nil,
                environments: [String] = [],
                environmentSecrets: [String] = [],
                globalSecrets: [String] = [],
                output: Output = Output(),
                platforms: [Platform] = [.swift],
                kotlin: Kotlin = Kotlin(),
                android: Android = Android()) {
        self.backend = backend
        self.service = service
        self.onePassword = onePassword
        self.environments = environments
        self.environmentSecrets = environmentSecrets
        self.globalSecrets = globalSecrets
        self.output = output
        self.platforms = platforms
        self.kotlin = kotlin
        self.android = android
    }
}

extension Config: Decodable {
    private enum CodingKeys: String, CodingKey {
        case backend, service, onepassword, environments, output, platforms, kotlin, android
        case environmentSecrets = "environment_secrets"
        case globalSecrets = "global_secrets"
    }

    private struct OutputDTO: Decodable {
        var path: String?
        var packageName: String?
        var typeName: String?
        var gitignore: Bool?
        enum CodingKeys: String, CodingKey {
            case path, gitignore
            case packageName = "package_name"
            case typeName = "type_name"
        }
    }

    private struct KotlinDTO: Decodable {
        var path: String?
        var packageName: String?
        var typeName: String?
        var gitignore: Bool?
        enum CodingKeys: String, CodingKey {
            case path, gitignore
            case packageName = "package"
            case typeName = "type_name"
        }
    }

    private struct AndroidDTO: Decodable {
        var buildTypes: [String: String]?
        var flavors: [String: String]?
        var variants: [String: String]?
        enum CodingKeys: String, CodingKey {
            case buildTypes = "build_types"
            case flavors, variants
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.backend = try c.decodeIfPresent(BackendKind.self, forKey: .backend) ?? .keychain
        self.service = try c.decodeIfPresent(String.self, forKey: .service)
        self.onePassword = try c.decodeIfPresent(OnePassword.self, forKey: .onepassword)
        self.environments = try c.decodeIfPresent([String].self, forKey: .environments) ?? []
        self.environmentSecrets = try c.decodeIfPresent([String].self, forKey: .environmentSecrets) ?? []
        self.globalSecrets = try c.decodeIfPresent([String].self, forKey: .globalSecrets) ?? []
        let defaults = Output()
        if let o = try c.decodeIfPresent(OutputDTO.self, forKey: .output) {
            self.output = Output(
                path: o.path ?? defaults.path,
                packageName: o.packageName ?? defaults.packageName,
                typeName: o.typeName ?? defaults.typeName,
                gitignore: o.gitignore ?? defaults.gitignore
            )
        } else {
            self.output = defaults
        }
        if let names = try c.decodeIfPresent([String].self, forKey: .platforms) {
            self.platforms = try Platform.parse(names)
        } else {
            self.platforms = [.swift]
        }
        let kotlinDefaults = Kotlin()
        if let k = try c.decodeIfPresent(KotlinDTO.self, forKey: .kotlin) {
            self.kotlin = Kotlin(
                path: k.path ?? kotlinDefaults.path,
                packageName: k.packageName ?? kotlinDefaults.packageName,
                typeName: k.typeName ?? kotlinDefaults.typeName,
                gitignore: k.gitignore ?? kotlinDefaults.gitignore
            )
        } else {
            self.kotlin = kotlinDefaults
        }
        if let a = try c.decodeIfPresent(AndroidDTO.self, forKey: .android) {
            self.android = Android(buildTypes: a.buildTypes ?? [:],
                                   flavors: a.flavors ?? [:],
                                   variants: a.variants ?? [:])
        } else {
            self.android = Android()
        }
    }
}

// MARK: - Loading & validation

extension Config {
    public static let defaultFileName = ".keychest.yml"

    public static func load(from path: String) throws -> Config {
        guard let data = FileManager.default.contents(atPath: path),
              let text = String(data: data, encoding: .utf8) else {
            throw KeychestError.configNotFound(path)
        }
        return try parse(text)
    }

    public static func parse(_ yaml: String) throws -> Config {
        let config: Config
        do {
            config = try YAMLDecoder().decode(Config.self, from: yaml)
        } catch let error as KeychestError {
            throw error
        } catch let error as DecodingError {
            // Yams wraps errors thrown while decoding; surface ours unchanged.
            if case .dataCorrupted(let context) = error, let inner = context.underlyingError as? KeychestError {
                throw inner
            }
            throw KeychestError.invalidConfig("\(error)")
        } catch {
            throw KeychestError.invalidConfig("\(error)")
        }
        try config.validate()
        return config
    }

    /// Throws `KeychestError.invalidConfig` / `.invalidKeyName` when the config is unusable.
    public func validate() throws {
        for name in globalSecrets + environmentSecrets + environments {
            try Naming.validate(name)
        }
        try Self.requireUnique(globalSecrets + environmentSecrets, label: "secret")
        try Self.requireUnique(environments, label: "environment")
        try Self.requireUniqueProperties(globalSecrets)
        try Self.requireUniqueProperties(environmentSecrets)

        if environments.contains("Global") {
            throw KeychestError.invalidConfig("'Global' is reserved and cannot be used as an environment name.")
        }
        if environments.contains("current") {
            throw KeychestError.invalidConfig("'current' is reserved and cannot be used as an environment name.")
        }
        if !environmentSecrets.isEmpty && environments.isEmpty {
            throw KeychestError.invalidConfig("`environment_secrets` requires at least one entry in `environments`.")
        }
        if globalSecrets.isEmpty && environmentSecrets.isEmpty {
            throw KeychestError.invalidConfig("Declare at least one secret under `global_secrets` or `environment_secrets`.")
        }

        try Naming.validate(output.packageName)
        try Naming.validate(output.typeName)

        if platforms.isEmpty {
            throw KeychestError.invalidConfig("`platforms` must list at least one of: swift, kotlin.")
        }
        try Self.requireUnique(platforms.map(\.rawValue), label: "platform")
        try Naming.validatePackage(kotlin.packageName)
        try Naming.validateKotlinTypeName(kotlin.typeName)

        let androidTables = [
            (key: "build_types", noun: "build type", mappings: android.buildTypes),
            (key: "flavors", noun: "flavor", mappings: android.flavors),
            (key: "variants", noun: "variant", mappings: android.variants),
        ]
        for table in androidTables {
            for (name, environment) in table.mappings.sorted(by: { $0.key < $1.key }) {
                guard !name.isEmpty, !name.contains(where: \.isWhitespace) else {
                    throw KeychestError.invalidConfig("`android.\(table.key)` has the invalid \(table.noun) name '\(name)'.")
                }
                guard environments.contains(environment) else {
                    let declared = environments.isEmpty ? "none" : environments.joined(separator: ", ")
                    throw KeychestError.invalidConfig("`android.\(table.key)` maps '\(name)' to '\(environment)', which is not in `environments` (declared: \(declared)).")
                }
            }
        }

        switch backend {
        case .keychain:
            guard let service, !service.isEmpty else {
                throw KeychestError.invalidConfig("The keychain backend requires a `service` (e.g. com.example.myapp).")
            }
        case .onepassword:
            guard onePassword != nil else {
                throw KeychestError.invalidConfig("The 1password backend requires an `onepassword:` section with `vault` and `item`.")
            }
        case .env:
            break
        }
    }

    private static func requireUnique(_ names: [String], label: String) throws {
        var seen = Set<String>()
        for name in names where !seen.insert(name).inserted {
            throw KeychestError.invalidConfig("Duplicate \(label) name '\(name)'.")
        }
    }

    /// Two keys in the same scope must not become the same property, or the generated code would not compile.
    /// Global and environment secrets live in different types, so they may share a property name.
    private static func requireUniqueProperties(_ keys: [String]) throws {
        var seen: [String: String] = [:]
        for key in keys {
            let property = Naming.baseName(key)
            if let other = seen[property] {
                throw KeychestError.invalidConfig("'\(other)' and '\(key)' both become the property '\(property)'. Rename one of them.")
            }
            seen[property] = key
        }
    }

    /// The environment an Android build variant uses. Going from the most specific name to the least, the
    /// first of these that gives an answer wins:
    ///
    /// 1. the variant, such as `acmeRelease`: its entry in `android.variants`, otherwise the environment with that name,
    /// 2. its product flavors, such as `acme`: their entries in `android.flavors`, otherwise environments with those names,
    /// 3. its build type, such as `release`: its entry in `android.build_types`, otherwise the environment with that name.
    ///
    /// A name matches an environment exactly first, then ignoring case. A variant without flavors goes straight
    /// to its build type, and so does one whose name and flavors match nothing, so flavors that do not carry
    /// secrets (`free` and `paid`) can be ignored. Returns `nil` when the project has no environment secrets,
    /// because then every variant gets the same values.
    public func environment(forBuildType buildType: String, flavors: [String] = []) throws -> String? {
        guard !environmentSecrets.isEmpty else { return nil }

        let variant = Self.variantName(buildType: buildType, flavors: flavors)
        if !flavors.isEmpty {
            switch lookup(variant, mappings: android.variants) {
            case .found(let environment):
                return environment
            case .several(let matches):
                throw KeychestError.invalidConfig("The variant '\(variant)' matches several environments (\(matches.joined(separator: ", "))). Say which one it uses in your config, for example:\(mappingExample("variants", variant, matches[0]))")
            case .none:
                break
            }

            var used: [(flavor: String, environment: String)] = []
            for flavor in flavors {
                switch lookup(flavor, mappings: android.flavors) {
                case .found(let environment):
                    used.append((flavor, environment))
                case .several(let matches):
                    throw KeychestError.invalidConfig("The flavor '\(flavor)' matches several environments (\(matches.joined(separator: ", "))). Say which one it uses in your config, for example:\(mappingExample("flavors", flavor, matches[0]))")
                case .none:
                    break
                }
            }
            var distinct: [String] = []
            for environment in used.map(\.environment) where !distinct.contains(environment) {
                distinct.append(environment)
            }
            if distinct.count == 1 { return distinct[0] }
            if distinct.count > 1 {
                throw KeychestError.invalidConfig("The flavors \(Self.quoted(used.map(\.flavor))) use different environments (\(distinct.joined(separator: ", "))), so the variant '\(variant)' has no single one. Say which one it uses in your config, for example:\(mappingExample("variants", variant, distinct[0]))")
            }
        }

        switch lookup(buildType, mappings: android.buildTypes) {
        case .found(let environment):
            return environment
        case .several(let matches):
            throw KeychestError.invalidConfig("The build type '\(buildType)' matches several environments (\(matches.joined(separator: ", "))). Say which one it uses in your config, for example:\(mappingExample("build_types", buildType, exampleEnvironment))")
        case .none:
            let declared = environments.joined(separator: ", ")
            if flavors.isEmpty {
                throw KeychestError.invalidConfig("The build type '\(buildType)' has no matching environment (declared: \(declared)). Map it in your config, for example:\(mappingExample("build_types", buildType, exampleEnvironment))")
            }
            let noun = flavors.count == 1 ? "flavor" : "flavors"
            throw KeychestError.invalidConfig("The variant '\(variant)' has no matching environment (declared: \(declared)). It looked for '\(variant)', then the \(noun) \(Self.quoted(flavors)), then the build type '\(buildType)'. Map it in your config, for example:\(mappingExample("variants", variant, exampleEnvironment))")
        }
    }

    private enum Lookup {
        case found(String)
        case several([String])
        case none
    }

    /// The environment a name stands for: its entry in `mappings`, otherwise the environment with that name
    /// (an exact match first, then ignoring case).
    private func lookup(_ name: String, mappings: [String: String]) -> Lookup {
        if let mapped = mappings[name] { return .found(mapped) }
        if environments.contains(name) { return .found(name) }
        let matches = environments.filter { $0.caseInsensitiveCompare(name) == .orderedSame }
        switch matches.count {
        case 0: return .none
        case 1: return .found(matches[0])
        default: return .several(matches)
        }
    }

    /// The name the Android Gradle plugin gives a variant: its flavors, then its build type, in camel case
    /// (`acme` + `free` + `debug` is `acmeFreeDebug`).
    private static func variantName(buildType: String, flavors: [String]) -> String {
        let words = flavors + [buildType]
        return (words.prefix(1) + words.dropFirst().map { word in
            word.first.map { $0.uppercased() + word.dropFirst() } ?? word
        }).joined()
    }

    /// `'a'`, `'a' and 'b'`, `'a', 'b' and 'c'`.
    private static func quoted(_ names: [String]) -> String {
        let quoted = names.map { "'\($0)'" }
        guard quoted.count > 1 else { return quoted.joined() }
        return quoted.dropLast().joined(separator: ", ") + " and " + quoted[quoted.count - 1]
    }

    /// An environment to use in the example of how to map a name: `Release` when there is one.
    private var exampleEnvironment: String {
        environments.contains("Release") ? "Release" : (environments.first ?? "Release")
    }

    private func mappingExample(_ table: String, _ name: String, _ environment: String) -> String {
        "\n  android:\n    \(table):\n      \(name): \(environment)"
    }

    /// Every backend account this config needs, optionally limited to some environments.
    public func requiredAccounts(environments only: [String]? = nil) -> [String] {
        var accounts = globalSecrets.map { Naming.account(key: $0, environment: nil) }
        for env in environments where only?.contains(env) ?? true {
            accounts += environmentSecrets.map { Naming.account(key: $0, environment: env) }
        }
        return accounts
    }
}
