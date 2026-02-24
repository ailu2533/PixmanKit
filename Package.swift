// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "PixmanKit",
    products: [
        .library(
            name: "PixmanKit",
            targets: ["PixmanKit"]
        ),
        .executable(
            name: "PixmanKitDirtyUnionBench",
            targets: ["PixmanKitDirtyUnionBench"]
        ),
    ],
    targets: [
        .target(
            name: "PixmanKit",
            dependencies: ["CPixmanDirtyBridge"]
        ),
        .target(
            name: "CPixmanRegion32Vendor",
            cSettings: [
                .headerSearchPath("include"),
                .headerSearchPath("../../pixman/pixman/pixman"),
                .define("PACKAGE", to: "\"pixman\""),
                .define("PIXMAN_NO_TLS", to: "1"),
            ]
        ),
        .target(
            name: "CPixmanDirtyBridge",
            dependencies: ["CPixmanRegion32Vendor"],
            cSettings: [
                .headerSearchPath("include"),
                .headerSearchPath("../../pixman/pixman/pixman"),
                .headerSearchPath("../CPixmanRegion32Vendor/include"),
            ]
        ),
        .executableTarget(
            name: "PixmanKitDirtyUnionBench",
            dependencies: ["PixmanKit"]
        ),
        .testTarget(
            name: "PixmanKitTests",
            dependencies: ["PixmanKit"],
            resources: [
                .copy("Fixtures/dirty_union_oracle_v1.json"),
                .copy("Fixtures/dirty_union_step_oracle_v1.json"),
            ]
        ),
    ]
)
