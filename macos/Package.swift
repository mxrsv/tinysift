// swift-tools-version: 6.2
import PackageDescription
import Foundation

let generated = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Generated").path

let package = Package(
    name: "TinyNative",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Tiny", targets: ["Tiny"])],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.0")
    ],
    targets: [
        .systemLibrary(name: "tiny_ffiFFI", path: "Generated"),
        .target(name: "TinyEngine", dependencies: ["tiny_ffiFFI"], linkerSettings: [
            .unsafeFlags(["-L", generated, "-ltiny_ffi"]),
            .linkedFramework("CoreFoundation"), .linkedFramework("CoreServices"), .linkedFramework("IOKit"),
            .linkedLibrary("objc"), .linkedLibrary("iconv"),
            .linkedLibrary("System"), .linkedLibrary("c"), .linkedLibrary("m")
        ]),
        .executableTarget(name: "Tiny", dependencies: [
            "TinyEngine", .product(name: "Sparkle", package: "Sparkle")
        ], linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])])
    ]
)
