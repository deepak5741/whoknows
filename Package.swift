// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WhoKnows",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "WhoKnows",
            path: "Sources/GhostTeach",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("Speech"),
            ]
        )
    ]
)
