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
            path: ".",
            exclude: [
                "AGENTS.md",
                "App/AGENTS.md",
                "App/Resources",
                "Casks",
                "README.md",
                "Tests",
                "dist",
                "VirtualLabelPrinter.xcodeproj",
                "scripts"
            ],
            sources: ["App", "Core"],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path"])
            ]
        ),
        .testTarget(
            name: "VirtualLabelPrinterTests",
            dependencies: ["VirtualLabelPrinter"],
            path: "Tests/VirtualLabelPrinterTests"
        )
    ]
)
