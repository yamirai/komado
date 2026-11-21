// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

let package = Package(
    name: "Komado",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "KomadoAPI", targets: ["KomadoAPI"]),
        .library(name: "KomadoCore", targets: ["KomadoCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-generator", from: "1.14.4"),
        .package(url: "https://github.com/apple/swift-openapi-runtime", from: "1.13.4"),
        .package(url: "https://github.com/apple/swift-openapi-urlsession", from: "1.4.0"),
        .package(url: "https://github.com/LebJe/TOMLKit", from: "0.6.0"),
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
        .testTarget(name: "KomadoAPITests", dependencies: ["KomadoAPI"]),
        .testTarget(
            name: "KomadoCoreTests",
            dependencies: ["KomadoCore", .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime")]
        ),
    ]
)
