import Foundation

/// How Vercel stores a variable: `config` can be read back, `secret` (sensitive) never can.
public enum EnvType: String, Codable, Sendable, Equatable {
    case config, secret
}

/// The type a variable's name and target need. The rule lives here, so every project has it:
///
/// - A name with a public prefix (`NEXT_PUBLIC_`, `VITE_`, …) is compiled into the pages a visitor loads. Vercel refuses
///   to store it as a secret, so it is `config`, never `secret`.
/// - Vercel keeps no secret in `development`, so there a variable is `config`.
/// - Everything else is a `secret`.
public enum EnvRule {
    /// The prefixes Vercel's own CLI treats as public.
    public static let publicPrefixes = ["NEXT_PUBLIC_", "VUE_APP_", "REACT_APP_", "GATSBY_", "GRIDSOME_", "NUXT_PUBLIC_", "STORYBOOK_", "VITE_", "PUBLIC_",
                                        "EXPO_PUBLIC_", "NG_APP_", "REDWOOD_ENV_"]
    public static let targets = ["production", "preview", "development"]

    public static func publicPrefix(of name: String) -> String? {
        let upper = name.uppercased()
        return publicPrefixes.first(where: upper.hasPrefix)
    }

    public static func type(for name: String, target: String) -> EnvType {
        publicPrefix(of: name) != nil || target == "development" ? .config : .secret
    }

    /// The targets grouped by the type each needs: one `env add` a group.
    public static func plan(name: String, targets: [String]) -> [(type: EnvType, targets: [String])] {
        [EnvType.secret, .config].compactMap { type in
            let group = targets.filter { self.type(for: name, target: $0) == type }
            return group.isEmpty ? nil : (type, group)
        }
    }

    public static func isName(_ name: String) -> Bool { name.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil }

    static func type(of row: EnvRow) -> EnvType {
        if let visibility = row.visibility { return visibility == "secret" ? .secret : .config }
        return ["sensitive", "secret"].contains(row.type ?? "") ? .secret : .config
    }
}
