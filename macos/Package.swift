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
        // scripts/build-rust.sh tarafından üretilen Universal (arm64 + x86_64) Rust XCFramework
        .binaryTarget(
            name: "letcodence_coreFFI",
            path: "Frameworks/letcodence_coreFFI.xcframework"
        ),
        // UniFFI tarafından otomatik üretilen Swift sarmalayıcı katmanı
        .target(
            name: "LetCodenceCore",
            dependencies: ["letcodence_coreFFI"],
            path: "Sources/LetCodenceCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreFoundation"),
            ]
        ),
        // Native macOS IDE arayüzü (Swift 6 Strict Concurrency + SwiftUI + AppKit)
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
