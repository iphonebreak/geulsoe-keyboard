// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KeyboardCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "KeyboardCore", targets: ["KeyboardCore"])
    ],
    dependencies: [
        .package(path: "../HangulEngine"),
        .package(path: "../TadakDomain")
    ],
    targets: [
        .target(
            name: "KeyboardCore",
            dependencies: ["HangulEngine", "TadakDomain"]
        ),
        .testTarget(
            name: "KeyboardCoreTests",
            dependencies: ["KeyboardCore"],
            // 고정 기대값·나랏글 삼성 기준표 — 시험 전용(키보드에 들어가지 않는다)
            resources: [.copy("Resources")]
        )
    ]
)
