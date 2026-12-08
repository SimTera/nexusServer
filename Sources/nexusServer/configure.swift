import NIOSSL
import Fluent
import FluentPostgresDriver
import Leaf
import Vapor
import JWT

/// configures your application
func configure(_ app: Application) async throws {
    // uncomment to serve files from /Public folder
    // app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory))

    app.databases.use(DatabaseConfigurationFactory.postgres(configuration: .init(
        hostname: Environment.get("DATABASE_HOST") ?? "localhost",
        port: Environment.get("DATABASE_PORT").flatMap(Int.init(_:)) ?? SQLPostgresConfiguration.ianaPortNumber,
        username: Environment.get("DATABASE_USERNAME") ?? "vapor_username",
        password: Environment.get("DATABASE_PASSWORD") ?? "vapor_password",
        database: Environment.get("DATABASE_NAME") ?? "vapor_database",
        tls: .prefer(try .init(configuration: .clientDefault)))
    ), as: .psql)

    // Migrations - ORDER MATTERS!
    // 1. Organizations (independiente, debe ir ANTES de Roles para la FK)
    app.migrations.add(CreateOrganization())
    
    // 2. Roles (puede referenciar organizations)
    app.migrations.add(CreateRole())
    
    // 3. Users (depende de roles y organizations)
    app.migrations.add(CreateUser())
    
    // 4. Ejemplo Todo (puedes eliminarlo después)
    app.migrations.add(CreateTodo())

    // JWT - clave secreta desde variable de entorno
    let secret = Environment.get("JWT_SECRET") ?? "nexus-dev-secret-change-in-production"
    await app.jwt.keys.add(hmac: .init(stringLiteral: secret), digestAlgorithm: .sha256)

    app.views.use(.leaf)

    // register routes
    // register routes
    try routes(app)
}
