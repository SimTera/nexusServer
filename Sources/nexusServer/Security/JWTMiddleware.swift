//
//  JWTMiddleware.swift
//  nexusServer
//
//  Created by Victor Munera on 08/12/2026.
//

import Vapor
import JWT

/// Middleware que verifica el token JWT en cada request protegido.
///
/// Extrae el payload del token y lo almacena en `req.jwtPayload`
/// para que los controllers puedan acceder al usuario autenticado.
struct JWTMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        // Extraer el token del header Authorization: Bearer <token>
        guard let token = req.headers.bearerAuthorization?.token else {
            throw Abort(.unauthorized, reason: "Token de autenticación requerido.")
        }
        
        // Verificar y decodificar el token
        let payload = try await req.jwt.verify(token, as: NexusJWTPayload.self)
        
        // Almacenar el payload en el request para usarlo en los controllers
        req.storage[NexusJWTPayload.PayloadStorageKey.self] = payload
        
        return try await next.respond(to: req)
    }
}

// MARK: - Request Extension

extension Request {
    /// Payload del JWT del usuario autenticado.
    /// Solo disponible en rutas protegidas por `JWTMiddleware`.
    var jwtPayload: NexusJWTPayload {
        get throws {
            guard let payload = storage[NexusJWTPayload.PayloadStorageKey.self] else {
                throw Abort(.unauthorized, reason: "No autenticado.")
            }
            return payload
        }
    }
}
