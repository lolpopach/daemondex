// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "daemondex",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "DaemondexCore", resources: [.embedInCode("services.json")]),
        .executableTarget(name: "daemondex", dependencies: ["DaemondexCore"]),
        .testTarget(name: "DaemondexCoreTests", dependencies: ["DaemondexCore"], resources: [.copy("Fixtures")]),
    ]
)
