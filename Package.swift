// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "MenuBarLiveActivity",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        // The status item pill, with optional native Live Activity support.
        // Link this from the app target.
        .library(
            name: "MenuBarLiveActivity",
            targets: ["MenuBarLiveActivity"]
        ),
        // Ready-made `ActivityConfiguration` for native Live Activities
        // (macOS 27.3+). Link this from the app's widget extension.
        .library(
            name: "MenuBarLiveActivityWidget",
            targets: ["MenuBarLiveActivityWidget"]
        ),
    ],
    targets: [
        .target(
            name: "MenuBarLiveActivity",
            dependencies: ["MenuBarLiveActivityShared"]
        ),
        .target(
            name: "MenuBarLiveActivityWidget",
            dependencies: ["MenuBarLiveActivityShared"]
        ),
        // Activity attributes shared by the app and its widget extension.
        .target(
            name: "MenuBarLiveActivityShared"
        ),
        .testTarget(
            name: "MenuBarLiveActivityTests",
            dependencies: ["MenuBarLiveActivity"]
        ),
    ]
)
