// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "RelocCore",
  platforms: [.iOS(.v16), .macOS(.v13)],
  products: [.library(name: "RelocCore", targets: ["RelocCore"])],
  targets: [
    .target(name: "RelocCore"), .testTarget(name: "RelocCoreTests", dependencies: ["RelocCore"]),
  ]
)
