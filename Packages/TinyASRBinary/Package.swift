// swift-tools-version: 6.0
import PackageDescription

// tinyasr (https://github.com/dkaraush/tinyasr, Apache-2.0), Telegram's on-device speech to text: Rust with a C API.
// The xcframework is not committed. scripts/tinyasr-build.sh builds it from a pinned commit, and XcodeGen runs that
// script before it generates the project (project.yml, preGenCommand). To move the pin, edit the commit in the script.
let package = Package(
    name: "TinyASRBinary",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "CTinyASR", targets: ["CTinyASR"]),
    ],
    targets: [
        .binaryTarget(name: "CTinyASR", path: "CTinyASR.xcframework"),
    ]
)
