//
//  ServerConfiguration.swift
//  nexusServer
//
//  Created by Victor Munera on 28/12/2026.
//

import Foundation
import Vapor

// MARK: - ConfigurationError

/// Errores de arranque del servidor.
///
/// Los mensajes son descriptivos pero nunca revelan el valor
/// de la variable para no filtrar secretos en los logs.
enum ConfigurationError: Error, CustomStringConvertible, Sendable {

    case missingEnvironmentVariable(name: String)
    case invalidEnvironmentVariable(name: String, reason: String)
    case unknownEnvironment(name: String)
    case testingPolicyViolation(reason: String)

    var description: String {
        switch self {
        case .missingEnvironmentVariable(let name):
            return """
                [ConfigurationError] Variable de entorno obligatoria no encontrada: '\(name)'. \
                Configura esta variable antes de arrancar el servidor.
                """
        case .invalidEnvironmentVariable(let name, let reason):
            return """
                [ConfigurationError] Valor inválido para '\(name)': \(reason). \
                Revisa la configuración del servidor.
                """
        case .unknownEnvironment(let name):
            return """
                [ConfigurationError] Entorno '\(name)' no reconocido. \
                Los entornos válidos son: development, testing, production.
                """
        case .testingPolicyViolation(let reason):
            return """
                [ConfigurationError] Violación de política de testing: \(reason). \
                Revisa la configuración del entorno de pruebas.
                """
        }
    }
}

// MARK: - TestingDatabasePolicy

/// Valores esperados del entorno local de pruebas.
///
/// Centraliza las restricciones de la base de datos de testing para
/// que ningún entorno (development, production) pueda usar
/// accidentalmente los recursos reservados para pruebas, y para
/// que el entorno testing tenga que declarar exactamente estos valores.
///
/// No contiene contraseñas ni secretos.
enum TestingDatabasePolicy {
    static let host     = "127.0.0.1"
    static let port     = 5433
    static let name     = "nexus_testing"
    static let username = "nexus_test_user"
}

// MARK: - ServerConfiguration

/// Centraliza la lectura y validación de las variables de entorno.
///
/// Vapor es la única fuente de verdad sobre el entorno activo.
/// Cada entorno (development, testing, production) requiere su propia
/// clave JWT y sus propias credenciales de base de datos.
/// Los entornos no reconocidos rechazan el arranque.
struct ServerConfiguration: Sendable {
    
    // MARK: Environment
    
    let isDevelopment: Bool
    let isTesting: Bool
    let isProduction: Bool
    
    // MARK: JWT
    
    let jwtSecret: String
    
    // MARK: Database
    
    let databaseHost: String
    let databasePort: Int
    let databaseUsername: String
    let databasePassword: String
    let databaseName: String
    
    // MARK: - Init
    
    /// Longitud mínima de la clave HMAC-SHA256.
    /// RFC 7518 §3.2: la clave debe tener al menos tantos bits como
    /// el digest del algoritmo (SHA-256 → 256 bits → 32 bytes).
    private static let minimumJWTSecretLength = 32
    
    init(environment: Environment) throws {
        
        // ── Entorno ────────────────────────────────────────────────────────
        // Vapor es la única fuente de verdad. No se consulta ninguna
        // variable adicional para determinar el modo de ejecución.
        switch environment {
        case .development:
            isDevelopment = true
            isTesting     = false
            isProduction  = false
        case .testing:
            isDevelopment = false
            isTesting     = true
            isProduction  = false
        case .production:
            isDevelopment = false
            isTesting     = false
            isProduction  = true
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
        jwtSecret = secret
        
        // ── Base de datos ──────────────────────────────────────────────────
        // Host, usuario y contraseña son obligatorios en todos los entornos.
        // El nombre de la base de datos es independiente por entorno para
        // evitar que autoRevert() en tests destruya datos reales.
        databaseHost     = try Self.require("DATABASE_HOST")
        databaseUsername = try Self.require("DATABASE_USERNAME")
        databasePassword = try Self.require("DATABASE_PASSWORD")
        
        // ── Nombre de base de datos y puerto ──────────────────────────────
        // En testing ambos son obligatorios y se validan contra
        // TestingDatabasePolicy. No se aplica ningún valor predeterminado.
        if environment == .testing {
            // Ambas variables son obligatorias en testing.
            let testDB    = try Self.require("TEST_DATABASE_NAME")
            let regularDB = try Self.require("DATABASE_NAME")
            
            // La base de datos de pruebas debe ser distinta de la habitual.
            guard testDB != regularDB else {
                throw ConfigurationError.invalidEnvironmentVariable(
                    name: "TEST_DATABASE_NAME",
                    reason: "debe ser distinta de DATABASE_NAME para evitar que los tests destruyan datos reales"
                )
            }
            databaseName = testDB
            
            // El puerto es obligatorio en testing, sin valor predeterminado.
            let rawPort = try Self.require("DATABASE_PORT")
            guard let port = Int(rawPort), (1...65535).contains(port) else {
                throw ConfigurationError.invalidEnvironmentVariable(
                    name: "DATABASE_PORT",
                    reason: "debe ser un entero entre 1 y 65535 (obligatorio en entorno testing)"
                )
            }
            databasePort = port
            
        } else {
            databaseName = try Self.require("DATABASE_NAME")
            
            // El puerto 5432 es el predeterminado de PostgreSQL.
            // Si se proporciona DATABASE_PORT se valida que sea un puerto TCP válido.
            if let raw = Environment.get("DATABASE_PORT") {
                guard let port = Int(raw), (1...65535).contains(port) else {
                    throw ConfigurationError.invalidEnvironmentVariable(
                        name: "DATABASE_PORT",
                        reason: "debe ser un entero entre 1 y 65535"
                    )
                }
                databasePort = port
            } else {
                databasePort = 5432
            }
        }
        
        // ── Validación de política de testing ─────────────────────────────
        // Se ejecuta una vez inicializadas todas las propiedades.
        // Garantiza que el entorno testing use exactamente los recursos
        // reservados, y que development y production no los usen nunca.
        try Self.validateTestingPolicy(
            environment: environment,
            host: databaseHost,
            port: databasePort,
            username: databaseUsername,
            name: databaseName
        )
    }
    
    // MARK: - Private Helpers
    
    /// Comprueba que la configuración de base de datos respeta
    /// la política de testing en ambas direcciones:
    ///
    /// - En testing: host, puerto, usuario y nombre deben coincidir
    ///   exactamente con `TestingDatabasePolicy`.
    /// - En development y production: ninguno de los valores reservados
    ///   para testing puede aparecer en la configuración.
    ///
    /// No imprime ni registra valores de contraseñas ni secretos.
    private static func validateTestingPolicy(
        environment: Environment,
        host: String,
        port: Int,
        username: String,
        name: String
    ) throws {
        if environment == .testing {
            guard host == TestingDatabasePolicy.host else {
                throw ConfigurationError.testingPolicyViolation(
                    reason: "DATABASE_HOST debe ser '\(TestingDatabasePolicy.host)' en entorno testing"
                )
            }
            guard port == TestingDatabasePolicy.port else {
                throw ConfigurationError.testingPolicyViolation(
                    reason: "DATABASE_PORT debe ser \(TestingDatabasePolicy.port) en entorno testing"
                )
            }
            guard username == TestingDatabasePolicy.username else {
                throw ConfigurationError.testingPolicyViolation(
                    reason: "DATABASE_USERNAME debe ser '\(TestingDatabasePolicy.username)' en entorno testing"
                )
            }
            guard name == TestingDatabasePolicy.name else {
                throw ConfigurationError.testingPolicyViolation(
                    reason: "TEST_DATABASE_NAME debe ser '\(TestingDatabasePolicy.name)' en entorno testing"
                )
            }
        } else {
            // En development y production los recursos de testing son zona restringida.
            if name == TestingDatabasePolicy.name {
                throw ConfigurationError.testingPolicyViolation(
                    reason: "DATABASE_NAME '\(TestingDatabasePolicy.name)' está reservada para el entorno testing"
                )
            }
            if username == TestingDatabasePolicy.username {
                throw ConfigurationError.testingPolicyViolation(
                    reason: "DATABASE_USERNAME '\(TestingDatabasePolicy.username)' está reservado para el entorno testing"
                )
            }
            if port == TestingDatabasePolicy.port {
                throw ConfigurationError.testingPolicyViolation(
                    reason: "DATABASE_PORT \(TestingDatabasePolicy.port) está reservado para el entorno testing"
                )
            }
        }
    }
    
    /// Extrae una variable de entorno obligatoria.
    ///
    /// Rechaza valores ausentes y valores compuestos únicamente por
    /// espacios en blanco. Devuelve el valor original sin recortar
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
