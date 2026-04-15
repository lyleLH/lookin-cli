// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "lookin-cli",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "LookinShared",
            path: "Sources/LookinShared",
            publicHeadersPath: ".",
            cSettings: [
                .headerSearchPath("."),
                .define("SHOULD_COMPILE_LOOKIN_SERVER", to: "1"),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
            ]
        ),
        .executableTarget(
            name: "lookin-cli",
            dependencies: ["LookinShared"],
            path: "Sources/LookinCLI"
        ),
    ]
)
