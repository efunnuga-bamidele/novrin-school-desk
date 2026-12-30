// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "novrin-school-desk",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../novrin-kit")],
    targets: [
        // Fast also in a debug build: the tests work with many marks
        .target(name: "SchoolCore", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .executableTarget(name: "NovrinSchoolDesk", dependencies: [
            "SchoolCore", .product(name: "NovrinKit", package: "novrin-kit"), .product(name: "NovrinUI", package: "novrin-kit"),
        ]),
        .testTarget(name: "SchoolCoreTests", dependencies: ["SchoolCore"], resources: [.copy("averages.json")]),
        .testTarget(name: "NovrinSchoolDeskTests", dependencies: ["NovrinSchoolDesk", "SchoolCore"]),
    ],
    swiftLanguageModes: [.v6]
)
