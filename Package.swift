// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AtenaPrinter",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AtenaPrinter", path: "Sources/AtenaPrinter"),
        .testTarget(name: "AtenaPrinterTests", dependencies: ["AtenaPrinter"])
    ]
)
