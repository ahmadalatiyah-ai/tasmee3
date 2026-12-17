// swift-tools-version: 5.9
// Tilawa's iOS SDK (github.com/yazinsai/tilawa 2.3, MIT, see LICENSE), copied here with one change for
// Tasmee3: `TilawaOptions.extraAyahs`, texts besides the Qur'an (du'a, ziyarat) added to its reference so
// that Tilawa follows them as it follows a surah. Marked «Tasmee3» where changed.
import PackageDescription

let package = Package(
    name: "Tilawa",
    platforms: [.iOS("15.4"), .macOS(.v14)],
    products: [.library(name: "Tilawa", targets: ["Tilawa"])],
    targets: [
        .target(
            name: "Tilawa",
            dependencies: ["COnnxRuntime"],
            path: "Sources/Tilawa",
            resources: [.copy("Resources/tilawa-embedded.js")]
        ),
        .target(
            name: "COnnxRuntime",
            dependencies: ["onnxruntime"],
            path: "Sources/COnnxRuntime",
            linkerSettings: [.linkedLibrary("c++"), .linkedFramework("CoreML")]
        ),
        .binaryTarget(
            name: "onnxruntime",
            url: "https://github.com/yazinsai/tilawa/releases/download/deps-onnxruntime-c-1.24.3/pod-archive-onnxruntime-c-1.24.3.zip",
            checksum: "b7eedc45932bac758ffd057cac0feb3f682269e47750b159e4c865145cbf0a8e"
        ),
    ]
)
