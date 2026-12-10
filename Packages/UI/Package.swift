// swift-tools-version: 6.2
// Tầng UI: view canvas, design system, các màn hình tính năng.
import PackageDescription

func core(_ name: String) -> Target.Dependency { .product(name: name, package: "Core") }
func engine(_ name: String) -> Target.Dependency { .product(name: name, package: "Engine") }

let package = Package(
    name: "UI",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "CanvasUI", targets: ["CanvasUI"]),
        .library(name: "Features", targets: ["Features"]),
    ],
    dependencies: [
        .package(path: "../Core"),
        .package(path: "../Engine"),
    ],
    targets: [
        .target(name: "DesignSystem"),
        .target(
            name: "CanvasUI",
            dependencies: [
                "DesignSystem",
                core("NodalCore"), core("NodalCRDT"), core("Geometry"),
                engine("RenderEngine"), engine("LayoutEngine"), engine("DocumentStore"), engine("Interop"),
            ]
        ),
        .target(
            name: "Features",
            dependencies: [
                "DesignSystem", "CanvasUI",
                core("NodalCore"), core("NodalCRDT"), core("Geometry"),
                engine("DocumentStore"), engine("SyncEngine"), engine("LiveSession"),
                engine("SearchIndex"), engine("Knowledge"), engine("Interop"),
                engine("Intelligence"),
            ]
        ),

        .testTarget(name: "FeaturesTests", dependencies: ["Features"]),
        .testTarget(name: "CanvasUITests", dependencies: ["CanvasUI", core("NodalCore"), core("NodalCRDT"), core("Geometry"), engine("DocumentStore")]),
    ]
)
