// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DaikinAir",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "DaikinAir", targets: ["DaikinAir"])
    ],
    targets: [
        .executableTarget(
            name: "DaikinAir",
            path: "Sources/DaikinAir",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
