// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ENetRemote",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "ENetKit", targets: ["ENetKit"]), .executable(name: "enet-probe", targets: ["ENetProbe"])],
    targets: [
        .target(name: "ENetKit"),
        .executableTarget(name: "ENetProbe", dependencies: ["ENetKit"]),
        .testTarget(name: "ENetKitTests", dependencies: ["ENetKit"])
    ]
)
