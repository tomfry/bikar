// swift-tools-version: 6.0
import PackageDescription

// BikarApp: the app itself, as two libraries that Bikar and Bikar Maps both link, so a map rides in Bikar Maps exactly as
// it does in Bikar without either compiling the other's files.
//
// - BikarApp is what the app does: its model (AppModel: your profile, settings, rides, progress and the services that
//   reach the outside world), a ride on your own (RideEngine) and with others (MultiplayerSession), the maps you add,
//   the soundtrack and the riders' voices, and what's kept on the device and in iCloud. No screens and no drawing: it
//   never imports BikarUI, BikarEngine, UIKit, SceneKit or SwiftUI, so another front end (an Android app, say) could
//   drive it. Of the engine's package it uses only BikarWorld (the world's data and what a ride tells the scene), and
//   what it needs of the device's screens it asks through `AppPlatform`, which BikarUI fills in at launch.
// - BikarUI is what you see: every screen and its parts (Theme, the home screen, the ride screen, the summaries,
//   Settings), drawn from BikarApp's model.
//
// Each app brings the rest: its @main, its Info.plist and its resources (the languages, the asset catalog, the kit's
// jerseys, Content), which the code reads from the app's own bundle.
let package = Package(
    name: "BikarApp",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "BikarApp", targets: ["BikarApp"]),
        .library(name: "BikarUI", targets: ["BikarUI"]),
    ],
    dependencies: [
        .package(path: "../BikarCore"),
        .package(path: "../BikarTrainers"),
        .package(path: "../BikarEngine"),
        // Free on-device neural voices (Kokoro, Apache-2.0) for the riders.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.2"),
    ],
    targets: [
        .target(
            name: "BikarApp",
            dependencies: [
                .product(name: "BikarCore", package: "BikarCore"),
                .product(name: "BikarTrainers", package: "BikarTrainers"),
                // The world's data and what a ride tells the scene, with no drawing in it: never BikarEngine itself.
                .product(name: "BikarWorld", package: "BikarEngine"),
                .product(name: "FluidAudio", package: "FluidAudio"),
            ],
            // Optimised in Debug too, as the other packages are: rides and worlds are worked out on the phone, and
            // unoptimised Swift is far too slow for it.
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]
        ),
        .target(
            name: "BikarUI",
            dependencies: [
                "BikarApp",
                .product(name: "BikarCore", package: "BikarCore"),
                .product(name: "BikarTrainers", package: "BikarTrainers"),
                .product(name: "BikarEngine", package: "BikarEngine"),
            ],
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]
        ),
    ]
)
