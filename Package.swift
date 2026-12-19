// swift-tools-version: 6.2
import PackageDescription

let settings: [SwiftSetting] = [.defaultIsolation(MainActor.self)]
let package = Package(
    name: "Komado",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(name: "Komado", path: "App", exclude: ["Info.plist", "Komado.entitlements"], swiftSettings: settings),
        .testTarget(name: "KomadoTests", dependencies: ["Komado"], path: "Tests", swiftSettings: settings),
    ]
)
