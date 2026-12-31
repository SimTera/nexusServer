//
//  AuthenticatedUser.swift
//  nexusServer
//
//  Created by Victor Munera on 31/12/2026.
//

import Foundation
import Vapor
import NexusShared

// MARK: - AuthenticatedUser

/// Representa al usuario autenticado en el contexto de una petición.
///
/// Este valor es inmutable, ligero y no contiene credenciales ni modelos Fluent.
/// Se obtiene tras verificar el token de sesión y se propaga a través del ciclo
/// de vida de la petición mediante el sistema de autenticación de Vapor.
struct AuthenticatedUser: Authenticatable, Sendable {

    // MARK: - Identity

    /// Identificador único del usuario.
    let userID: UUID

    // MARK: - Organization

    /// Identificador de la organización a la que pertenece el usuario.
    let organizationID: UUID

    // MARK: - Role

    /// Identificador del rol asignado al usuario.
    let roleID: UUID

    /// Código legible del rol (p. ej. `"admin"`, `"technician"`).
    let roleCode: String

    // MARK: - Permissions

    /// Conjunto de permisos efectivos del usuario, derivados de su rol.
    let permissions: Permissions

    // MARK: - Flags

    /// Indica si el usuario debe cambiar su contraseña en el próximo inicio de sesión.
    let mustChangePassword: Bool

    /// Indica si el usuario es el propietario (owner) de la organización.
    let isOwner: Bool

    // MARK: - Permission Checks

    /// Evalúa si el usuario dispone del permiso indicado.
    ///
    /// - Parameter permission: El permiso a verificar.
    /// - Returns: `true` si el permiso está incluido en el conjunto del usuario.
    func hasPermission(_ permission: Permission) -> Bool {
        permissions.contains(permission)
    }
}
