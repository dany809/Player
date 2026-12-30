// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "lookup",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../Player-Yattee/Vendor/YouTubeKit")],
    targets: [.executableTarget(name: "lookup", dependencies: [.product(name: "YouTubeKit", package: "YouTubeKit")])]
)
