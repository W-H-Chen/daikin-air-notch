// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Skylight",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Skylight", targets: ["Skylight"])
    ],
    targets: [
        .executableTarget(
            name: "Skylight",
            path: "Sources/DaikinAir",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
