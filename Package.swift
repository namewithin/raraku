// swift-tools-version: 6.0
import PackageDescription

// The app target is called RarakuApp, not Raraku: on a case-insensitive disk a product "Raraku" would
// overwrite the CLI product "raraku". scripts/bundle.sh installs it as Raraku.app/Contents/MacOS/Raraku.
// -S drops the debug map from linked programs: it holds the absolute path of this checkout.
let noDebugMap: [LinkerSetting] = [.unsafeFlags(["-Xlinker", "-S"])]

let package = Package(
    name: "Raraku",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "raraku", targets: ["raraku"]),
        .executable(name: "RarakuApp", targets: ["RarakuApp"]),
    ],
    targets: [
        .target(name: "RarakuCore"),
        .executableTarget(name: "raraku", dependencies: ["RarakuCore"], linkerSettings: noDebugMap),
        .executableTarget(name: "RarakuApp", dependencies: ["RarakuCore"], linkerSettings: noDebugMap),
        .testTarget(name: "RarakuCoreTests", dependencies: ["RarakuCore"]),
    ],
    swiftLanguageModes: [.v5]
)
