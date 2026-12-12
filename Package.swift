// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CopyCove",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "CopyCove", targets: ["CopyCove"])],
    targets: [
        .executableTarget(name: "CopyCove"),
        .testTarget(name: "CopyCoveTests", dependencies: ["CopyCove"])
    ]
)
