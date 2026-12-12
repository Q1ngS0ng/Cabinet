// swift-tools-version: 6.2
import PackageDescription
import Foundation

var targets: [Target] = [
    .executableTarget(name: "Cabinet", dependencies: [.product(name: "Sparkle", package: "Sparkle")],
                      // Only Sources is watched for structural changes; a root path would make every
                      // build scan local records and caches in the checkout.
                      path: "Sources",
                      resources: [.copy("Resources/Localization"), .copy("Resources/Help"), .copy("Resources/MenuBarIcons")],
                      linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])])
]
if FileManager.default.fileExists(atPath: Context.packageDirectory + "/Tests/CabinetTests") {
    targets.append(.testTarget(name: "CabinetTests", dependencies: ["Cabinet", .product(name: "Sparkle", package: "Sparkle")]))
}

let package = Package(
    name: "Cabinet",
    defaultLocalization: "en",
    platforms: [.macOS("27.0")],
    products: [.executable(name: "Cabinet", targets: ["Cabinet"])],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.0")],
    targets: targets,
    swiftLanguageModes: [.v5]
)
