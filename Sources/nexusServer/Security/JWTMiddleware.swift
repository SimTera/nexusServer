//
//  JWTMiddleware.swift
//  nexusServer
//
//  Created by Victor Munera on 08/12/2026.
//

import Vapor
import Fluent
import JWT
import NexusShared

/// Middleware que verifica el token JWT en cada petición protegida.
///
/// Realiza las siguientes operaciones en orden:
/// 1. Extrae y valida la presencia del Bearer token.
/// 2. Verifica la firma y la expiración del JWT.
/// 3. Recupera el contexto completo del usuario mediante ``AuthenticationService``.
/// 4. Registra al usuario en `req.auth` para que los controladores puedan
///    acceder a él mediante `req.authenticatedUser`.
///
/// - Note: La compatibilidad con `req.jwtPayload` se mantendrá hasta el bloque 1B.6,
///   en el que todos los controladores habrán migrado a `req.authenticatedUser`.
struct JWTMiddleware: AsyncMiddleware {

    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {

        // MARK: Paso 1 — Extraer el Bearer token

        guard
            let token = req.headers.bearerAuthorization?.token,
            !token.isEmpty
        else {
            throw Abort(.unauthorized, reason: "Token de autenticación requerido.")
        }

        // MARK: Paso 2 — Verificar el token JWT

        let payload = try await verifyToken(token, on: req)

        // MARK: Paso 3 — Recuperar el contexto de autenticación

        // AuthenticationService valida las relaciones entre modelos, el estado
        // del usuario y de la organización. Sus errores se propagan sin capturar.
        let authenticatedUser = try await AuthenticationService.authenticate(
            userID: payload.userID,
            organizationID: payload.organizationID,
            on: req.db
        )

        // MARK: Paso 4 — Comprobar coherencia del roleCode
        // TODO: Eliminar en el bloque 1B.6 junto con el resto de compatibilidad con jwtPayload.

        // Comprobación temporal: impide que los controladores que aún leen
        // payload.roleCode operen con un rol obsoleto respecto al que tiene
        // asignado el usuario en base de datos en este momento.
        guard payload.roleCode == authenticatedUser.roleCode else {
            throw APIError.tokenInvalid
        }

        // MARK: Paso 5 — Registrar al usuario autenticado

        req.auth.login(authenticatedUser)

        // MARK: Paso 6 — Compatibilidad temporal con req.jwtPayload
        // TODO: Eliminar en el bloque 1B.6 cuando todos los controladores
        //       hayan migrado a req.authenticatedUser.

        req.storage[NexusJWTPayload.PayloadStorageKey.self] = payload

        // MARK: Paso 7 — Continuar la cadena de middleware

        return try await next.respond(to: req)
    }
}

// MARK: - Verificación privada del token

private extension JWTMiddleware {

    /// Verifica la firma y la expiración del token JWT.
    ///
    /// Normaliza todos los errores de verificación como ``APIError/tokenInvalid``,
    /// conservando únicamente la cancelación de tareas para respetar el modelo
    /// de concurrencia estructurada de Swift.
    ///
    /// - Parameters:
    ///   - token: Cadena del Bearer token extraída de la cabecera `Authorization`.
    ///   - req: La petición entrante, usada para acceder al verificador JWT de Vapor.
    /// - Returns: El ``NexusJWTPayload`` decodificado y verificado.
    /// - Throws: ``APIError/tokenInvalid`` si el token es inválido o ha expirado,
    ///   `CancellationError` si la tarea fue cancelada.
    func verifyToken(
        _ token: String,
        on req: Request
    ) async throws -> NexusJWTPayload {
        do {
            return try await req.jwt.verify(token, as: NexusJWTPayload.self)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIError.tokenInvalid
        }
    }
}

// MARK: - Request Extension

extension Request {

    /// Payload del JWT del usuario autenticado.
    ///
    /// Solo disponible en rutas protegidas por `JWTMiddleware`.
    ///
    /// - Note: Propiedad de compatibilidad temporal. Será eliminada en el bloque
    ///   1B.6 cuando todos los controladores hayan migrado a `req.authenticatedUser`.
    // TODO: Eliminar en el bloque 1B.6.
    var jwtPayload: NexusJWTPayload {
        get throws {
            guard let payload = storage[NexusJWTPayload.PayloadStorageKey.self] else {
                throw Abort(.unauthorized, reason: "No autenticado.")
            }
            return payload
        }
    }
}
