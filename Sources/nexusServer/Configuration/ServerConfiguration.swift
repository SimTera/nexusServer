//
//  ServerConfiguration.swift
//  nexusServer
//
//  Created by Victor Munera on 28/12/2026.
//

import Foundation
import Vapor

// MARK: - Configuration Errors

/// Errores de arranque del servidor.
/// Los mensajes son descriptivos pero nunca revelan el valor de la variable.
enum ConfigurationError: Error, CustomStringConvertible, Sendable {
    case missingEnvironmentVariable(name: String)
    case invalidEnvironmentVariable(name: String, reason: String)
    case unknownEnvironment(name: String)

    var description: String {
        switch self {
        case .missingEnvironmentVariable(let name):
            return "[ConfigurationError] Variable de entorno obligatoria no encontrada: '\(name)'. Configura esta variable antes de arrancar el servidor."
        case .invalidEnvironmentVariable(let name, let reason):
            return "[ConfigurationError] Valor inválido para '\(name)': \(reason). Revisa la configuración del servidor."
        case .unknownEnvironment(let name):
            return "[ConfigurationError] Entorno '\(name)' no reconocido. Los entornos válidos son: development, testing, production."
        }
    }
}

// MARK: - ServerConfiguration

/// Centraliza la lectura y validación de las variables de entorno.
///
/// Vapor es la única fuente de verdad sobre el entorno activo.
/// Cada entorno (development, testing, production) requiere su propia
/// clave JWT y sus propias credenciales de base de datos.
/// Los entornos no reconocidos aplican las validaciones más estrictas
/// o rechazan el arranque.
struct ServerConfiguration: Sendable {

    // MARK: JWT

    let jwtSecret: String

    // MARK: Database

    let databaseHost: String
    let databasePort: Int
    let databaseUsername: String
    let databasePassword: String
    let databaseName: String

    // MARK: Environment flags

    let isProduction: Bool
    let isTesting: Bool
    let isDevelopment: Bool

    // MARK: - Init

    /// Longitud mínima de la clave HMAC-SHA256.
    /// RFC 7518 §3.2: la clave debe tener al menos tantos bits como
    /// el digest del algoritmo (SHA-256 → 256 bits → 32 bytes).
    private static let minimumJWTSecretLength = 32

    init(environment: Environment) throws {

        // ── Identificación del entorno ─────────────────────────────────────
        // Vapor es la única fuente de verdad. No se consulta ninguna
        // variable de entorno adicional para determinar el modo de ejecución.
        switch environment {
        case .development:
            self.isDevelopment = true
            self.isTesting     = false
            self.isProduction  = false
        case .testing:
            self.isDevelopment = false
            self.isTesting     = true
            self.isProduction  = false
        case .production:
            self.isDevelopment = false
            self.isTesting     = false
            self.isProduction  = true
        default:
            // Entorno desconocido: rechazar el arranque. Es más seguro que
            // asumir un modo permisivo ante una configuración no prevista.
            throw ConfigurationError.unknownEnvironment(name: environment.name)
        }

        // ── JWT — obligatorio en todos los entornos ────────────────────────
        // Cada entorno debe tener su propia clave. No existen claves
        // predeterminadas en el código fuente.
        let secret = try Self.require("JWT_SECRET")
        guard secret.utf8.count >= Self.minimumJWTSecretLength else {
            throw ConfigurationError.invalidEnvironmentVariable(
                name: "JWT_SECRET",
                reason: "debe tener al menos \(Self.minimumJWTSecretLength) bytes para HMAC-SHA256 (RFC 7518 §3.2)"
            )
        }
        self.jwtSecret = secret

        // ── Base de datos ──────────────────────────────────────────────────
        // Host, usuario y contraseña son comunes a todos los entornos.
        // El nombre de la base de datos es independiente por entorno para
        // evitar que autoRevert() en tests elimine tablas de desarrollo
        // o producción.
        self.databaseHost     = try Self.require("DATABASE_HOST")
        self.databaseUsername = try Self.require("DATABASE_USERNAME")
        self.databasePassword = try Self.require("DATABASE_PASSWORD")

        if environment == .testing {
            let testDB   = try Self.require("TEST_DATABASE_NAME")
            let regularDB = try? Self.require("DATABASE_NAME")

            // Validar que la base de datos de pruebas es distinta de la habitual.
            if let regularDB, testDB == regularDB {
                throw ConfigurationError.invalidEnvironmentVariable(
                    name: "TEST_DATABASE_NAME",
                    reason: "debe ser distinta de DATABASE_NAME para evitar que los tests destruyan datos reales"
                )
            }
            self.databaseName = testDB
        } else {
            self.databaseName = try Self.require("DATABASE_NAME")
        }

        // ── Puerto ────────────────────────────────────────────────────────
        // El puerto 5432 es el predeterminado de PostgreSQL. Si se
        // proporciona DATABASE_PORT se valida que sea un puerto TCP válido.
        if let raw = Environment.get("DATABASE_PORT") {
            guard let port = Int(raw), (1 ... 65535).contains(port) else {
                throw ConfigurationError.invalidEnvironmentVariable(
                    name: "DATABASE_PORT",
                    reason: "debe ser un entero entre 1 y 65535"
                )
            }
            self.databasePort = port
        } else {
            self.databasePort = 5432
        }
    }

    // MARK: - Private helpers

    /// Extrae una variable de entorno obligatoria.
    ///
    /// Rechaza valores ausentes y valores compuestos únicamente por
    /// espacios en blanco. Devuelve el valor original sin recortar,
    /// porque una contraseña o secreto puede contener espacios legítimos.
    private static func require(_ name: String) throws -> String {
        guard
            let value = Environment.get(name),
            !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw ConfigurationError.missingEnvironmentVariable(name: name)
        }
        return value
    }
}
