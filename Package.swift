// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DatacircleAnyLanguageModel",
    platforms: [.macOS(.v14), .macCatalyst(.v17), .iOS(.v17), .tvOS(.v17), .watchOS(.v10), .visionOS(.v1)],
    products: [
        .library(name: "DatacircleAnyLanguageModel", targets: ["DatacircleAnyLanguageModel"]),
    ],
    dependencies: [
        .package(url: "https://github.com/huggingface/AnyLanguageModel.git", from: "1.0.0"),
    ],
    targets: [
        .target(name: "DatacircleAnyLanguageModel", dependencies: [
            .product(name: "AnyLanguageModel", package: "AnyLanguageModel"),
        ]),
        .testTarget(name: "DatacircleAnyLanguageModelTests", dependencies: ["DatacircleAnyLanguageModel"]),
    ]
)
