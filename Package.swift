// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Grimoire",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "Grimoire",
            path: "Sources/Grimoire",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
