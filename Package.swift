// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HearMe",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "HearMeObjC", path: "Sources/HearMeObjC"),
        .executableTarget(
            name: "HearMe",
            dependencies: ["HearMeObjC"],
            path: "Sources/HearMe",
            swiftSettings: [.unsafeFlags(["-parse-as-library"])]
        ),
        .testTarget(
            name: "HearMeTests",
            dependencies: ["HearMe", "HearMeObjC"],
            path: "Tests/HearMeTests"
        ),
    ],
    swiftLanguageVersions: [.v5]
)
