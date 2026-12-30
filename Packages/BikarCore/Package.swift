// swift-tools-version: 6.0
import PackageDescription

// BikarCore: everything in Bikar that isn't a screen, a sound or a Bluetooth radio, shared by the app, Bikar Server
// (the Mac monitor) and the `bikar` command-line tool. Courses, maps and set laps, physics and drafting, solo modes
// and workouts, the calendar and race rules, names, bots, and Bikar's side of the network (PeerNode, over BikarWire). Plain Foundation and
// simd (Profile.swift uses UIKit where there is one), so it builds and tests on the Mac: `swift test` in this folder.
//
// It builds on Linux too, the stand-in for Android and Windows (docs/ARCHITECTURE.md, "BikarCore on Linux"). What only
// Apple has is stood in for there: swift-crypto for CryptoKit and zlib for the Compression framework, both only in a
// Linux build (on Linux, or for Linux from a Mac with BIKAR_LINUX=1 set, as BikarNetwork's manifest has it), so Apple
// apps never depend on either; BikarCore's own simd functions (PortableSimd.swift) and string tables
// (PortableLocalization.swift) for Apple's.
#if os(Linux)
let linux = true
#else
let linux = Context.environment["BIKAR_LINUX"] != nil
#endif

let package = Package(
    name: "BikarCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "BikarCore", targets: ["BikarCore"])],
    // The network, and the wire format Bikar speaks over it: their own repository (bikar-network), here as a submodule.
    dependencies: [.package(path: "../BikarNetwork")]
        + (linux ? [.package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"5.0.0")] : []),
    targets: [
        .target(
            name: "BikarCore",
            dependencies: [.product(name: "BikarNet", package: "BikarNetwork"), .product(name: "BikarWire", package: "BikarNetwork")]
                + (linux ? [.product(name: "Crypto", package: "swift-crypto"), "CZlib"] : []),
            // The workouts that come with the app, one JSON file each (docs/workout-format.md). Copied as a folder, so
            // a file dropped in is in the next build; WorkoutCatalog reads whatever .json files it finds. The training plans
            // likewise (docs/agents/writing-plans.md), read by PlanCatalog.
            resources: [.copy("Resources/Workouts"), .copy("Resources/Plans")],
            // Optimised in Debug too, as the app's own code is: courses, maps and the world are built on the phone,
            // and unoptimised Swift is far too slow for it.
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]
        ),
        .testTarget(
            name: "BikarCoreTests",
            dependencies: ["BikarCore"] + (linux ? [.product(name: "Crypto", package: "swift-crypto")] : []),
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]
        ),
    ] + (linux ? [.systemLibrary(name: "CZlib", path: "Sources/CZlib")] : [])
)
