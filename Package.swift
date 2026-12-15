// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "P900Print",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "CLcms2",
            path: "Sources/CLcms2",
            exclude: ["LICENSE-lcms2.txt"],
            cSettings: [.define("CMS_NO_REGISTER_KEYWORD")]
        ),
        // The Mac's printing library. Used in-process so the app never has to run command-line tools,
        // which the App Store sandbox does not allow.
        .systemLibrary(
            name: "CCups",
            path: "Sources/CCups"
        ),
        .executableTarget(
            name: "P900Print",
            dependencies: ["CLcms2", "CCups"],
            path: "Sources/P900Print"
        ),
        // `swift test` (needs Xcode). build.sh only builds the app, so it still works with just the
        // Command Line Tools.
        .testTarget(
            name: "PrintStudioTests",
            dependencies: ["P900Print"],
            path: "Tests/PrintStudioTests",
            exclude: ["Fixtures"]
        ),
    ]
)
