// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AgentQuotaWidget",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "QuotaCore"),
        .executableTarget(name: "AgentQuotaWidget", dependencies: ["QuotaCore"]),
        .testTarget(name: "QuotaCoreTests", dependencies: ["QuotaCore", "AgentQuotaWidget"])
    ]
)
