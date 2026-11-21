// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

let package = Package(
    name: "Komado",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "KomadoAPI", targets: ["KomadoAPI"]),
        .library(name: "KomadoCore", targets: ["KomadoCore"]),
        .library(name: "KomadoCache", targets: ["KomadoCache"]),
        .library(name: "KomadoMCP", targets: ["KomadoMCP"]),
        .library(name: "KomadoHook", targets: ["KomadoHook"]),
        .executable(name: "komado-mcp", targets: ["komado-mcp"]),
        .executable(name: "komado-hook", targets: ["komado-hook"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-generator", from: "1.14.4"),
        .package(url: "https://github.com/apple/swift-openapi-runtime", from: "1.13.4"),
        .package(url: "https://github.com/apple/swift-openapi-urlsession", from: "1.4.0"),
        .package(url: "https://github.com/LebJe/TOMLKit", from: "0.6.0"),
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk", from: "0.12.1"),
        // GRDB built with SQLCipher, vendored by scripts/vendor-grdb.sh (D-091).
        .package(path: "Vendor/GRDB"),
    ],
    targets: [
        // Client and types generated at build time from spec/generated/openapi.yaml (D-044).
        .target(
            name: "KomadoAPI",
            dependencies: [
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
            ],
            plugins: [.plugin(name: "OpenAPIGenerator", package: "swift-openapi-generator")]
        ),
        // The app's logic, kept out of the app target so that `swift test` covers it (D-043).
        .target(
            name: "KomadoCore",
            dependencies: [
                "KomadoAPI",
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
                .product(name: "TOMLKit", package: "TOMLKit"),
            ]
        ),
        // The encrypted local cache, used by the app only so komado-mcp and komado-hook do not link
        // SQLCipher (spec 7.1, D-046, D-091).
        .target(name: "KomadoCache", dependencies: ["KomadoCore", "KomadoAPI", .product(name: "GRDB", package: "GRDB")]),
        // The MCP server Claude Code starts (spec 8.1, D-045); the executable only runs it.
        .target(
            name: "KomadoMCP",
            dependencies: ["KomadoCore", .product(name: "MCP", package: "swift-sdk")]
        ),
        .executableTarget(name: "komado-mcp", dependencies: ["KomadoMCP"], path: "Tools/komado-mcp"),
        // The Stop and UserPromptSubmit hooks that hand answers to the asking session (spec 8.4, D-029).
        .target(name: "KomadoHook", dependencies: ["KomadoCore"]),
        .executableTarget(name: "komado-hook", dependencies: ["KomadoHook"], path: "Tools/komado-hook"),
        .testTarget(name: "KomadoAPITests", dependencies: ["KomadoAPI"]),
        .testTarget(name: "KomadoCacheTests", dependencies: ["KomadoCache", "KomadoCore", "KomadoAPI"]),
        .testTarget(name: "KomadoMCPTests", dependencies: ["KomadoMCP", "KomadoCore"]),
        .testTarget(name: "KomadoHookTests", dependencies: ["KomadoHook", "KomadoCore"]),
        .testTarget(
            name: "KomadoCoreTests",
            dependencies: ["KomadoCore", .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime")]
        ),
    ]
)
