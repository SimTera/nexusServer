//
//  nexusServerTests.swift
//  nexusServerTests
//
//  Created by Victor Munera on 09/12/2026.
//

@testable import nexusServer

import Foundation
import Testing
import Vapor
import VaporTesting
import Fluent

// MARK: - Nexus Server Tests

/// Pruebas iniciales de infraestructura de nexusServer.
///
/// Todas las pruebas utilizan exclusivamente el entorno
/// de testing y su base de datos independiente.
///
/// TestDatabaseGuard debe validar la conexión antes
/// de ejecutar cualquier migración.
@Suite("Nexus Server - Infrastructure", .serialized)
struct NexusServerTests {

    // MARK: - Application Helper

    /// Crea y configura una aplicación Vapor de pruebas.
    ///
    /// Las migraciones únicamente se ejecutan después de
    /// verificar la identidad real de PostgreSQL.
    ///
    /// Las tablas permanecen disponibles entre ejecuciones.
    /// No se realizan reversiones automáticas.
    
    // MARK: - Testing Environment

    /// Carga explícitamente las variables del entorno de pruebas.
    ///
    /// La ruta se calcula desde el archivo fuente para evitar
    /// depender del directorio de trabajo utilizado por Xcode.
    private func loadTestingEnvironment(
        _ app: Application
    ) async throws {

        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let testingEnvURL = projectRoot
            .appendingPathComponent(".env.testing")

        guard FileManager.default.isReadableFile(
            atPath: testingEnvURL.path
        ) else {

            throw ConfigurationError.testingPolicyViolation(
                reason: "No se encuentra o no se puede leer .env.testing"
            )
        }

        try await DotEnvFile.load(
            path: testingEnvURL.path,
            fileio: app.fileio,
            overwrite: true
        )
    }
    
    private func withApp(
        migrate: Bool = false,
        _ test: (Application) async throws -> Void
    ) async throws {

        let app = try await Application.make(.testing)

        do {
            
            // 1. Cargar explícitamente .env.testing.
            try await loadTestingEnvironment(app)

            // 2. Configuración de Vapor.
            try await configure(app)

            // 3. Verificar la identidad de PostgreSQL.
            try await TestDatabaseGuard.validate(app)

            // 4. Ejecutar migraciones cuando sean necesarias.
            if migrate {
                try await app.autoMigrate()
            }

            // 5. Ejecutar la prueba.
            try await test(app)

        } catch {

            // Cerrar la aplicación conservando el error original.
            try? await app.asyncShutdown()

            throw error
        }

        // 5. Finalizar correctamente la aplicación.
        try await app.asyncShutdown()
    }

    // MARK: - Environment Tests

    @Test("Application uses testing environment")
    func testingEnvironment() async throws {

        try await withApp { app in

            #expect(app.environment == .testing)
        }
    }

    // MARK: - Database Tests

    @Test("Testing database connection is authorized")
    func databaseIdentity() async throws {

        try await withApp { app in

            // El helper ha validado previamente la identidad.
            // Comprobar también la configuración seleccionada.

            let config = try ServerConfiguration(
                environment: app.environment
            )

            #expect(config.isTesting)

            #expect(
                config.databaseHost ==
                TestingDatabasePolicy.host
            )

            #expect(
                config.databasePort ==
                TestingDatabasePolicy.port
            )

            #expect(
                config.databaseName ==
                TestingDatabasePolicy.name
            )

            #expect(
                config.databaseUsername ==
                TestingDatabasePolicy.username
            )
        }
    }

    // MARK: - Migration Tests

    @Test("Database migrations create Nexus tables")
    func databaseMigrations() async throws {

        try await withApp(migrate: true) { app in

            let organizationCount = try await Organization
                .query(on: app.db)
                .count()

            let roleCount = try await Role
                .query(on: app.db)
                .count()

            let userCount = try await User
                .query(on: app.db)
                .count()

            let refreshTokenCount = try await RefreshToken
                .query(on: app.db)
                .count()

            #expect(organizationCount >= 0)
            #expect(roleCount >= 3)
            #expect(userCount >= 0)
            #expect(refreshTokenCount >= 0)
        }
    }

    // MARK: - System Roles Tests

    @Test("Default system roles exist")
    func defaultSystemRoles() async throws {

        try await withApp(migrate: true) { app in

            let roles = try await Role.query(on: app.db)
                .filter(\.$isSystem == true)
                .all()

            let codes = Set(roles.map(\.code))

            let expectedCodes: Set<String> = [
                "admin",
                "technician",
                "operator"
            ]

            #expect(roles.count == 3)
            #expect(codes == expectedCodes)

            for role in roles {
                #expect(role.$organization.id == nil)
            }
        }
    }

    // MARK: - HTTP Tests

    @Test("GET /hello returns the expected response")
    func helloWorld() async throws {

        try await withApp { app in

            try await app.testing().test(
                .GET,
                "hello",
                afterResponse: { response async in

                    #expect(response.status == .ok)

                    #expect(
                        response.body.string == "Hello, world!"
                    )
                }
            )
        }
    }
}


