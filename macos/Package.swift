// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LetCodence",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "LetCodenceApp",
            targets: ["LetCodenceApp"]
        ),
        .library(
            name: "LetCodenceCore",
            targets: ["LetCodenceCore"]
        ),
    ],
    targets: [
        .binaryTarget(
            name: "letcodence_coreFFI",
            path: "Frameworks/letcodence_coreFFI.xcframework"
        ),
        .target(
            name: "LetCodenceCore",
            dependencies: ["letcodence_coreFFI"],
            path: "Sources/LetCodenceCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedLibrary("c++"),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreFoundation"),
            ]
        ),
        .executableTarget(
            name: "LetCodenceApp",
            dependencies: ["LetCodenceCore"],
            path: "Sources/LetCodenceApp",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
    ]
)
