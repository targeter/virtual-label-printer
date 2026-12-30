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
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.2")
    ],
    targets: [
        .executableTarget(
            name: "VirtualLabelPrinter",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: ".",
            exclude: [
                "AGENTS.md",
                "App/AGENTS.md",
                "App/Resources",
                "BrowserTest",
                "Casks",
                "README.md",
                "Tests",
                "dist",
                "VirtualLabelPrinter.xcodeproj",
                "scripts"
            ],
            sources: ["App", "Core"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path"
                ])
            ]
        ),
        .testTarget(
            name: "VirtualLabelPrinterTests",
            dependencies: ["VirtualLabelPrinter"],
            path: "Tests/VirtualLabelPrinterTests"
        )
    ]
)
