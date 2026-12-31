// swift-tools-version:6.3
import PackageDescription

let package = Package(
    name: "nexusServer",
    platforms: [
       .macOS(.v14)
    ],
    dependencies: [
        // 💧 A server-side Swift web framework.
        .package(url: "https://github.com/vapor/vapor.git", from: "4.121.4"),
        // 🗄 An ORM for SQL and NoSQL databases.
        .package(url: "https://github.com/vapor/fluent.git", from: "4.13.0"),
        // 🐘 Fluent driver for Postgres.
        .package(url: "https://github.com/vapor/fluent-postgres-driver.git", from: "2.12.0"),
        // 🗄️ SQLKit para consultas SQL directas en testing.
        .package(url: "https://github.com/vapor/sql-kit.git", from: "3.36.0"),
        // 🍃 An expressive, performant, and extensible templating language built for Swift.
        .package(url: "https://github.com/vapor/leaf.git", from: "4.5.1"),
        // 🔵 Non-blocking, event-driven networking for Swift. Used for custom executors
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.101.0"),
        // 🔑 JWT para autenticación
        .package(url: "https://github.com/vapor/jwt.git", from: "5.0.0"),
        // 📦 Modelos compartidos entre servidor y app
        .package(path: "/Users/terinami/Developer/Proyects/Swift/NexusShared"),
    ],
    targets: [
        .executableTarget(
            name: "nexusServer",
            dependencies: [
                .product(name: "Fluent", package: "fluent"),
                .product(name: "FluentPostgresDriver", package: "fluent-postgres-driver"),
                .product(name: "Leaf", package: "leaf"),
                .product(name: "Vapor", package: "vapor"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NexusShared", package: "NexusShared"),
                .product(name: "JWT", package: "jwt"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "nexusServerTests",
            dependencies: [

                .target(name: "nexusServer"),

                .product(
                    name: "VaporTesting",
                    package: "vapor"
                ),

                .product(
                    name: "Vapor",
                    package: "vapor"
                ),

                .product(
                    name: "Fluent",
                    package: "fluent"
                ),

                .product(
                    name: "SQLKit",
                    package: "sql-kit"
                ),
            ],
            swiftSettings: swiftSettings
        )
    ]
)

var swiftSettings: [SwiftSetting] { [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("ImmutableWeakCaptures"),
] }
