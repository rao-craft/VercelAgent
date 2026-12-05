// swift-tools-version:6.0
// VercelAgent: Vercel, through its own CLI, as a Granite agent package. On Vercel going live is a push, so the agent's
// main work is to watch: it finds the deployment a commit made, waits until it is ready or failed, then checks the live
// address and a health route, and reads a failed build's log. It also says where a site stands and what a plan needs
// (the team, the project, the env names with their types and targets, whether a push deploys), and does the steps a
// person would otherwise be handed back: an env value set from a file without the value ever riding the call, the
// redeploy that makes it live, a link that leaves .gitignore and .env.local as they were. It lists all four phases of
// a host's work and says it needs the internet. The machinery is a library of its own, VercelCore (no Granite): every
// process and every HTTP request sits behind a small protocol, so the tests run on recorded outputs.

import PackageDescription

let package = Package(
    name: "VercelAgent",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "VercelAgent", targets: ["VercelAgent"]),
        .library(name: "VercelCore", targets: ["VercelCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/riteshpakala/Granite.git", branch: "main"),
    ],
    targets: [
        // The machinery, extractable on its own: routing, the CLI's commands and outputs, the watch, the actions.
        .target(
            name: "VercelCore",
            swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(
            name: "VercelAgent",
            dependencies: ["VercelCore", .product(name: "GraniteAgents", package: "Granite")],
            swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(
            name: "VercelCoreTests",
            dependencies: ["VercelCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(
            name: "VercelAgentTests",
            dependencies: ["VercelAgent", "VercelCore", .product(name: "GraniteAgents", package: "Granite")],
            swiftSettings: [.swiftLanguageMode(.v6)]),
    ]
)
