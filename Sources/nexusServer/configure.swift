//
//  configure.swift
//  nexusServer
//

import NIOSSL
import Fluent
import FluentPostgresDriver
import Leaf
import Vapor
import JWT

/// Configura los servicios de la aplicación Vapor.
///
/// ServerConfiguration centraliza la lectura y validación
/// de las variables de entorno antes de inicializar los servicios.
func configure(_ app: Application) async throws {

    // MARK: - Server Configuration

    let config = try ServerConfiguration(
        environment: app.environment
    )

    // MARK: - Database

    app.databases.use(
        DatabaseConfigurationFactory.postgres(
            configuration: .init(
                hostname: config.databaseHost,
                port: config.databasePort,
                username: config.databaseUsername,
                password: config.databasePassword,
                database: config.databaseName,
                tls: .prefer(
                    try .init(configuration: .clientDefault)
                )
            )
        ),
        as: .psql
    )

    // MARK: - Migrations

    // Mantener el orden de las dependencias entre tablas.
    app.migrations.add(CreateOrganization())
    app.migrations.add(CreateRole())
    app.migrations.add(CreateUser())
    app.migrations.add(CreateRefreshToken())

    // MARK: - JWT

    await app.jwt.keys.add(
        hmac: .init(stringLiteral: config.jwtSecret),
        digestAlgorithm: .sha256
    )

    // MARK: - Views

    app.views.use(.leaf)

    // MARK: - Routes

    try routes(app)
}
