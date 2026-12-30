// swift-tools-version:5.9
// Nur für die Logik-Tests ohne Xcode. Die App selbst entsteht aus project.yml.
import PackageDescription
let package = Package(name: "Core", targets: [
    .target(name: "Core", path: "Core"),
    .testTarget(name: "CoreTests", dependencies: ["Core"], path: "Tests")
])
