// swift-tools-version: 6.0
import PackageDescription

// BikarTrainers: smart trainers, heart-rate sensors, power meters and shifters, over Bluetooth or the network. The
// standard trainers (FTMS: power, ERG target power, simulation grade; Cycling Power; Heart Rate) need nothing more. A
// trainer with Bluetooth calls of its own has a driver, one file in Sources/BikarTrainers/Drivers (its README says how
// to add one); one without FTMS, its maker's control (Sources/BikarTrainers/MakerControls). CoreBluetooth stays in
// BLEManager and ShifterManager, the network in DirectConnectManager; everything else talks to the trainer through a
// `TrainerLink`, so the tests run without a radio: `swift test` in this folder.
let package = Package(
    name: "BikarTrainers",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "BikarTrainers", targets: ["BikarTrainers"])],
    dependencies: [.package(path: "../BikarCore")],
    targets: [
        .target(
            name: "BikarTrainers",
            dependencies: [.product(name: "BikarCore", package: "BikarCore")],
            exclude: ["Drivers/README.md"]
        ),
        .testTarget(
            name: "BikarTrainersTests",
            dependencies: ["BikarTrainers", .product(name: "BikarCore", package: "BikarCore")]
        ),
    ]
)
