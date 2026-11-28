// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PDFConversion",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(name: "PDFConversion", targets: ["PDFConversion"])
    ],
    targets: [
        .target(
            name: "PDFConversionCore",
            path: "Sources/PDFConversionCore"
        ),
        .executableTarget(
            name: "PDFConversion",
            dependencies: ["PDFConversionCore"],
            path: "Sources/PDFConversionApp"
        ),
        .testTarget(
            name: "PDFConversionCoreTests",
            dependencies: ["PDFConversionCore"],
            path: "Tests/PDFConversionCoreTests"
        )
    ]
)
