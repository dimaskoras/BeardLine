// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "MaskCore", targets: [
    .target(name: "MaskCore", path: "MaskCore"),
    .testTarget(name: "CoreTests", dependencies: ["MaskCore"], path: "Tests")
])
