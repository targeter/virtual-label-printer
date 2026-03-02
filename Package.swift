// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "VirtualLabelPrinter",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "VirtualLabelPrinter", targets: ["VirtualLabelPrinter"])
    ],
    targets: [
        .executableTarget(
            name: "VirtualLabelPrinter",
            path: "Sources/VirtualLabelPrinter",
            exclude: ["AGENTS.md"]
        )
    ]
)
