// swift-tools-version: 6.2
import Foundation
import PackageDescription

let xcodePluginsPath = "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins"
var targetSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v5)
]
if FileManager.default.fileExists(atPath: xcodePluginsPath) {
    targetSwiftSettings.append(.unsafeFlags(["-plugin-path", xcodePluginsPath]))
}

let package = Package(
    name: "AnimeDlpMac",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .executable(name: "AnimeDlpMac", targets: ["AnimeDlpMac"])
    ],
    dependencies: [
        .package(url: "https://github.com/pvieito/PythonKit.git", branch: "main")
    ],
    targets: [
        .executableTarget(
            name: "AnimeDlpMac",
            dependencies: [
                .product(name: "PythonKit", package: "PythonKit")
            ],
            exclude: [
                "Resources/__pycache__"
            ],
            resources: [
                .copy("Resources/macos_bridge.py")
            ],
            swiftSettings: targetSwiftSettings
        )
    ]
)
