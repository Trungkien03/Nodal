// swift-tools-version: 6.2
// Tầng Engine. Các module Engine không phụ thuộc lẫn nhau, trừ
// SyncEngine → DocumentStore và Interop → LayoutEngine (TDD §2.2).
// Tools/check-dependencies.sh kiểm tra quy tắc này trong CI.
import PackageDescription

let core: [Target.Dependency] = [.product(name: "NodalCore", package: "Core")]
let crdt: Target.Dependency = .product(name: "NodalCRDT", package: "Core")
let geometry: Target.Dependency = .product(name: "Geometry", package: "Core")

let package = Package(
    name: "Engine",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "DocumentStore", targets: ["DocumentStore"]),
        .library(name: "LayoutEngine", targets: ["LayoutEngine"]),
        .library(name: "RenderEngine", targets: ["RenderEngine"]),
        .library(name: "SyncEngine", targets: ["SyncEngine"]),
        .library(name: "LiveSession", targets: ["LiveSession"]),
        .library(name: "SearchIndex", targets: ["SearchIndex"]),
        .library(name: "Knowledge", targets: ["Knowledge"]),
        .library(name: "Interop", targets: ["Interop"]),
        .library(name: "Intelligence", targets: ["Intelligence"]),
    ],
    dependencies: [
        .package(path: "../Core"),
    ],
    targets: [
        .target(name: "DocumentStore", dependencies: core + [crdt]),
        .target(name: "LayoutEngine", dependencies: core + [geometry]),
        .target(name: "RenderEngine", dependencies: core + [geometry]),
        .target(name: "SyncEngine", dependencies: core + [crdt, "DocumentStore"]),
        .target(name: "LiveSession", dependencies: core + [crdt]),
        .target(name: "SearchIndex", dependencies: core),
        .target(name: "Knowledge", dependencies: core),
        .target(name: "Interop", dependencies: core + [crdt, geometry, "LayoutEngine"]),
        .target(name: "Intelligence", dependencies: core),

        .executableTarget(name: "RenderBench", dependencies: ["RenderEngine", geometry], path: "Benchmarks/RenderBench"),

        .testTarget(name: "DocumentStoreTests", dependencies: ["DocumentStore", crdt]),
        .testTarget(name: "SearchIndexTests", dependencies: ["SearchIndex"]),
        .testTarget(name: "InteropTests", dependencies: ["Interop", crdt]),
        .testTarget(name: "LayoutEngineTests", dependencies: ["LayoutEngine", geometry] + core),
        .testTarget(name: "SyncEngineTests", dependencies: ["SyncEngine", "DocumentStore", crdt]),
        .testTarget(name: "RenderEngineTests", dependencies: ["RenderEngine", geometry]),
        .testTarget(name: "LiveSessionTests", dependencies: ["LiveSession", "DocumentStore", crdt] + core),
    ]
)
