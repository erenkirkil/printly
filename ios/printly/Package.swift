// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "printly",
    platforms: [
        // Keep in sync with printly.podspec (`s.platform`) — the two
        // manifests describe the same sources for the SPM and CocoaPods
        // consumers respectively.
        .iOS("15.0")
    ],
    products: [
        .library(name: "printly", targets: ["printly"])
    ],
    // No explicit Flutter dependency: the Flutter tooling injects the
    // framework for SPM builds on every version we support (>=3.44). Keeping
    // `dependencies` empty avoids coupling the manifest to a generated
    // `FlutterFramework` relative path until an explicit path dependency is
    // evaluated and verified separately.
    dependencies: [],
    targets: [
        .target(
            name: "printly",
            dependencies: [],
            resources: [
                // printly's native code uses no required-reason APIs
                // (CoreBluetooth only), so no PrivacyInfo.xcprivacy is
                // bundled. If one becomes necessary, add it under
                // Sources/printly/ and uncomment:
                // .process("PrivacyInfo.xcprivacy"),
            ]
        )
    ]
)
