// swift-tools-version: 6.0
import PackageDescription

// BikarEngine: Bikar's graphics and game engine. It builds a ride's world from a map (BikarCore's map format: its
// roads, ground, water, villages, cities, landmarks and life), draws the riders on it as a ride or a race feeds them
// (`SceneFeed`), and draws the map table. It holds no map and no model: the apps bring those (Content and
// community maps), and it reads them as data.
//
// BikarModelKit is the part that reads models, textures and materials (OBJ, PNG, materials.json), with no UIKit, so
// Bikar Models (a Mac app) can use it on its own.
let package = Package(
    name: "BikarEngine",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "BikarEngine", targets: ["BikarEngine"]),
        .library(name: "BikarModelKit", targets: ["BikarModelKit"]),
        .library(name: "BikarWorld", targets: ["BikarWorld"]),
    ],
    dependencies: [.package(path: "../BikarCore")],
    targets: [
        .target(
            name: "BikarModelKit",
            dependencies: [.product(name: "BikarCore", package: "BikarCore")],
            // Optimised in Debug too, as the app's own code is: worlds are built on the phone, and unoptimised Swift is
            // far too slow for it.
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]
        ),
        .target(
            name: "BikarWorld",
            dependencies: [.product(name: "BikarCore", package: "BikarCore")],
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]
        ),
        .target(
            name: "BikarEngine",
            dependencies: ["BikarModelKit", "BikarWorld", .product(name: "BikarCore", package: "BikarCore")],
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]
        ),
    ]
)
