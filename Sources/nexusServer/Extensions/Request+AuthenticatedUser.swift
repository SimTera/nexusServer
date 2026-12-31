//
//  Request+AuthenticatedUser.swift
//  nexusServer
//
//  Created by Victor Munera on 31/12/2026.
//

import Vapor

// MARK: - Request + AuthenticatedUser

extension Request {

    /// Devuelve el usuario autenticado asociado a la petición actual.
    ///
    /// El valor es almacenado previamente por el autenticador correspondiente
    /// a través del sistema nativo de autenticación de Vapor (`req.auth`).
    ///
    /// - Throws: `Abort(.unauthorized)` (HTTP 401) si no existe ningún usuario
    ///   autenticado en el contexto de la petición.
    /// - Returns: La instancia de ``AuthenticatedUser`` vinculada a esta petición.
    var authenticatedUser: AuthenticatedUser {
        get throws {
            try auth.require(AuthenticatedUser.self)
        }
    }
}
