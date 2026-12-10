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
    public struct Android: Equatable {
        /// Maps a build type to the environment it uses, for example `staging: Release`. A build type
        /// that is not listed uses the environment with the same name, ignoring case (`debug` uses `Debug`).
        public var buildTypes: [String: String]

        public init(buildTypes: [String: String] = [:]) {
            self.buildTypes = buildTypes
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
        enum CodingKeys: String, CodingKey {
            case buildTypes = "build_types"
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
            self.android = Android(buildTypes: a.buildTypes ?? [:])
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

        for (buildType, environment) in android.buildTypes.sorted(by: { $0.key < $1.key }) {
            guard !buildType.isEmpty, !buildType.contains(where: \.isWhitespace) else {
                throw KeychestError.invalidConfig("`android.build_types` has the invalid build type name '\(buildType)'.")
            }
            guard environments.contains(environment) else {
                let declared = environments.isEmpty ? "none" : environments.joined(separator: ", ")
                throw KeychestError.invalidConfig("`android.build_types` maps '\(buildType)' to '\(environment)', which is not in `environments` (declared: \(declared)).")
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

    /// The environment an Android build type uses: its entry in `android.build_types`, otherwise the
    /// environment with the same name (an exact match first, then ignoring case). Returns `nil` when the
    /// project has no environment secrets, because then every build type gets the same values.
    public func environment(forBuildType buildType: String) throws -> String? {
        guard !environmentSecrets.isEmpty else { return nil }
        if let mapped = android.buildTypes[buildType] { return mapped }
        if environments.contains(buildType) { return buildType }

        let matches = environments.filter { $0.caseInsensitiveCompare(buildType) == .orderedSame }
        if matches.count == 1 { return matches[0] }

        let declared = environments.joined(separator: ", ")
        let example = environments.contains("Release") ? "Release" : (environments.first ?? "Release")
        let mapping = "\n  android:\n    build_types:\n      \(buildType): \(example)"
        if matches.isEmpty {
            throw KeychestError.invalidConfig("The build type '\(buildType)' has no matching environment (declared: \(declared)). Map it in your config, for example:\(mapping)")
        }
        throw KeychestError.invalidConfig("The build type '\(buildType)' matches several environments (\(matches.joined(separator: ", "))). Say which one it uses in your config, for example:\(mapping)")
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
