// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "PocketDevCore",
    products: [.library(name: "PocketDev", targets: ["PocketDev"])],
    targets: [
        .systemLibrary(name: "SQLite3", path: "SQLite3", pkgConfig: "sqlite3", providers: [.apt(["libsqlite3-dev"])]),
        .target(name: "PocketDev", dependencies: ["SQLite3"], path: "Sources"),
        .testTarget(name: "PocketDevTests", dependencies: ["PocketDev"], path: "Tests")
    ]
)
