// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "PocketDevCore", products: [.library(name: "PocketDev", targets: ["PocketDev"])], targets: [.target(name: "PocketDev", path: "Sources"), .testTarget(name: "PocketDevTests", dependencies: ["PocketDev"], path: "Tests")])
