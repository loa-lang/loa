// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Loa",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "Loa", targets: ["Loa"]),
        .executable(name: "loa_generate", targets: ["LoaGenerate"]),
    ],
    dependencies: [
        .package(url: "https://github.com/swift-lco/Errors.git", branch: "master"),
        .package(url: "https://github.com/lco-langs/Frame.git", branch: "master"),
        .package(url: "https://github.com/swift-langs/Grammar.git", branch: "master"),
        .package(url: "https://github.com/swift-langs/Parsing.git", branch: "master"),
        .package(url: "https://github.com/swift-lco/Position.git", branch: "master"),
        .package(url: "https://github.com/swift-lco/Writers.git", branch: "master"),
    ],
    targets: [
        .target(
            name: "Loa",
            dependencies: [
                .product(name: "Errors", package: "Errors"),
                .product(name: "Frame", package: "Frame"),
                .product(name: "Grammar", package: "Grammar"),
                .product(name: "GrammarPrimitives", package: "Grammar"),
                .product(name: "GrammarParsing", package: "Parsing"),
                .product(name: "Parsing", package: "Parsing"),
                .product(name: "Position", package: "Position"),
            ]
        ),
        .executableTarget(
            name: "LoaGenerate",
            dependencies: [
                "Loa",
                .product(name: "GrammarTreeSitter", package: "Grammar"),
                .product(name: "Writers", package: "Writers"),
            ]
        ),
    ]
)
