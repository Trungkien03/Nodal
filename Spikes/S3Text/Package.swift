// swift-tools-version: 6.2
// Spike S3 (TDD §11.1): so Fugue tự viết (NodalCRDT.TextCRDT) với Automerge-swift.
// Package riêng, không nằm trong đồ thị phụ thuộc của app.
import PackageDescription

let package = Package(
    name: "S3Text",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(path: "../../Packages/Core"),
        .package(url: "https://github.com/automerge/automerge-swift.git", exact: "0.7.2"),
    ],
    targets: [
        .executableTarget(name: "S3Bench", dependencies: [
            .product(name: "NodalCRDT", package: "Core"),
            .product(name: "Automerge", package: "automerge-swift"),
        ]),
        // Hai binary tối giản để đo phần Automerge làm app nặng thêm.
        .executableTarget(name: "SizeBaseline", dependencies: [.product(name: "NodalCRDT", package: "Core")]),
        .executableTarget(name: "SizeAutomerge", dependencies: [
            .product(name: "NodalCRDT", package: "Core"),
            .product(name: "Automerge", package: "automerge-swift"),
        ]),
    ]
)
