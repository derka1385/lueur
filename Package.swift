// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Lueur",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Lueur",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        )
    ]
)
