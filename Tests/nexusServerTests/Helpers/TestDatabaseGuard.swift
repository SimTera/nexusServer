//
//  TestDatabaseGuard.swift
//  nexusServer
//
//  Created by Victor Munera on 30/12/2026.
//

@testable import nexusServer

import Vapor
import Fluent
import SQLKit

// MARK: - TestDatabaseGuardError

/// Errores de seguridad relacionados con la identificación
/// de la base de datos utilizada durante las pruebas.
enum TestDatabaseGuardError:
    Error,
    CustomStringConvertible,
    Sendable {

    case invalidEnvironment
    case unsupportedDatabase
    case missingDatabaseIdentity
    case unexpectedDatabase
    case unexpectedUser
    case unexpectedSessionUser

    var description: String {

        switch self {

        case .invalidEnvironment:
            return """
            [TestDatabaseGuard] Entorno no autorizado.
            Las pruebas requieren el entorno testing.
            """

        case .unsupportedDatabase:
            return """
            [TestDatabaseGuard] La conexión configurada
            no permite verificar su identidad mediante SQL.
            """

        case .missingDatabaseIdentity:
            return """
            [TestDatabaseGuard] No se ha podido obtener
            una identidad inequívoca de PostgreSQL.
            """

        case .unexpectedDatabase:
            return """
            [TestDatabaseGuard] Base de datos no autorizada.
            Se ha cancelado la operación de testing.
            """

        case .unexpectedUser:
            return """
            [TestDatabaseGuard] Usuario efectivo no autorizado.
            Se ha cancelado la operación de testing.
            """

        case .unexpectedSessionUser:
            return """
            [TestDatabaseGuard] Usuario de sesión no autorizado.
            Se ha cancelado la operación de testing.
            """
        }
    }
}

// MARK: - TestDatabaseGuard

/// Verifica que la aplicación de pruebas está conectada
/// a la base de datos y al usuario autorizados.
///
/// Debe ejecutarse después de configurar Vapor y antes
/// de realizar migraciones o reversiones automáticas.
enum TestDatabaseGuard {

    // MARK: - Database Identity

    private struct DatabaseIdentity: Decodable, Sendable {

        let databaseName: String
        let databaseUser: String
        let sessionUserName: String

        enum CodingKeys: String, CodingKey {

            case databaseName = "database_name"
            case databaseUser = "database_user"
            case sessionUserName = "session_user_name"
        }
    }

    // MARK: - Validation

    static func validate(
        _ app: Application
    ) async throws {

        // 1. Comprobar el entorno de Vapor.

        guard app.environment == .testing else {
            throw TestDatabaseGuardError.invalidEnvironment
        }

        // 2. Obtener acceso SQL a la base configurada.

        guard let sql = app.db as? any SQLDatabase else {
            throw TestDatabaseGuardError.unsupportedDatabase
        }

        // 3. Consultar la identidad real de PostgreSQL.

        let identities = try await sql.raw("""
            SELECT
                current_database() AS database_name,
                current_user AS database_user,
                session_user AS session_user_name
            """)
            .all(decoding: DatabaseIdentity.self)

        // 4. Exigir un único resultado.

        guard identities.count == 1,
              let identity = identities.first else {

            throw TestDatabaseGuardError.missingDatabaseIdentity
        }

        // 5. Comprobar el nombre de la base de datos.

        guard identity.databaseName ==
                TestingDatabasePolicy.name else {

            throw TestDatabaseGuardError.unexpectedDatabase
        }

        // 6. Comprobar el usuario efectivo.

        guard identity.databaseUser ==
                TestingDatabasePolicy.username else {

            throw TestDatabaseGuardError.unexpectedUser
        }

        // 7. Comprobar el usuario original de la sesión.

        guard identity.sessionUserName ==
                TestingDatabasePolicy.username else {

            throw TestDatabaseGuardError.unexpectedSessionUser
        }
    }
}
