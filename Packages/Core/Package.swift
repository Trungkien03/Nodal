// swift-tools-version: 6.2
// Tầng Core: kiểu domain, CRDT, hình học. Chỉ dùng Foundation + simd (TDD §2.2).
import PackageDescription

let package = Package(
    name: "Core",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "NodalCore", targets: ["NodalCore"]),
        .library(name: "NodalCRDT", targets: ["NodalCRDT"]),
        .library(name: "Geometry", targets: ["Geometry"]),
    ],
    targets: [
        .target(name: "NodalCore"),
        .target(name: "NodalCRDT", dependencies: ["NodalCore"]),
        .target(name: "Geometry"),

        .testTarget(name: "NodalCoreTests", dependencies: ["NodalCore"]),
        .testTarget(name: "NodalCRDTTests", dependencies: ["NodalCRDT"]),
        .testTarget(name: "GeometryTests", dependencies: ["Geometry"]),
    ]
)
