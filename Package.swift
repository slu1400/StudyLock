// swift-tools-version:5.9
// منطق الحالات المشترك (StateCore) واختباراته. التطبيق نفسه يُبنى من StudyLock.xcodeproj.
// للتجربة: swift test
import PackageDescription

let package = Package(
    name: "StateCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "StateCore", targets: ["StateCore"])],
    targets: [
        .target(name: "StateCore", path: "Shared/StateCore"),
        .testTarget(name: "StateCoreTests", dependencies: ["StateCore"], path: "Tests/StateCoreTests"),
    ]
)
