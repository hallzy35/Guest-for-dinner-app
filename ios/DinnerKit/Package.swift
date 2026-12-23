// swift-tools-version:5.9
// DinnerKit: the app's rules, with no UI and no storage. A line-for-line port of the web app's
// js/logic.js, so planning checks, search, the recipe index, merging and imports behave the same.
// Builds on Linux too, so its tests run on every push in seconds.
import PackageDescription

let package = Package(
    name: "DinnerKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "DinnerKit", targets: ["DinnerKit"])],
    targets: [
        .target(name: "DinnerKit"),
        .testTarget(name: "DinnerKitTests", dependencies: ["DinnerKit"]),
    ]
)
