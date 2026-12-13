// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PlaneChat",
    platforms: [.macOS("14.0")],
    products: [
        .executable(name: "PlaneChat", targets: ["PlaneChatApp"]),
        .library(name: "PlaneChatCore", targets: ["PlaneChatCore"]),
    ],
    targets: [
        .target(name: "PlaneChatCore"),
        .executableTarget(name: "PlaneChatApp", dependencies: ["PlaneChatCore"]),
        .testTarget(name: "PlaneChatCoreTests", dependencies: ["PlaneChatCore"]),
    ]
)
