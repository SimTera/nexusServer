//
//  AuthenticationService.swift
//  nexusServer
//
//  Created by Victor Munera on 31/12/2026.
//

import Foundation
import Fluent
import NexusShared

// MARK: - AuthenticationService

/// Servicio sin estado que centraliza la lógica de autenticación de usuarios.
///
/// Se implementa como un `enum` sin casos para evitar instanciaciones accidentales.
/// Sus métodos son puramente de lectura: no escriben en la base de datos ni
/// inspeccionan credenciales ni tokens JWT.
enum AuthenticationService {

    // MARK: - Autenticación principal

    /// Localiza al usuario en base de datos y construye su contexto de autenticación.
    ///
    /// La consulta filtra simultáneamente por `userID` y `organizationID` para evitar
    /// accesos cruzados entre organizaciones. Las relaciones `organization` y `role`
    /// se cargan en la misma operación mediante eager loading.
    ///
    /// - Parameters:
    ///   - userID: Identificador único del usuario.
    ///   - organizationID: Identificador de la organización a la que debe pertenecer.
    ///   - database: Conexión a la base de datos sobre la que ejecutar la consulta.
    /// - Returns: El valor ``AuthenticatedUser`` listo para adjuntar a la petición.
    /// - Throws: ``APIError/tokenInvalid`` si no existe ningún usuario que coincida
    ///   con la combinación `userID` + `organizationID`.
    static func authenticate(
        userID: UUID,
        organizationID: UUID,
        on database: any Database
    ) async throws -> AuthenticatedUser {

        guard let user = try await User.query(on: database)
            .filter(\.$id == userID)
            .filter(\.$organization.$id == organizationID)
            .with(\.$organization)
            .with(\.$role)
            .first()
        else {
            throw APIError.tokenInvalid
        }

        return try makeAuthenticatedUser(
            user: user,
            organization: user.organization,
            role: user.role
        )
    }

    // MARK: - Construcción del contexto

    /// Construye un ``AuthenticatedUser`` a partir de los modelos Fluent ya cargados.
    ///
    /// Valida que los tres modelos forman un triángulo de relaciones coherente antes
    /// de construir el contexto, protegiéndose así de un uso incorrecto del método
    /// desde cualquier controlador futuro:
    ///
    /// 1. El usuario debe pertenecer a la organización indicada.
    /// 2. El rol recibido debe ser el asignado al usuario.
    /// 3. El rol debe pertenecer a la organización o ser un rol de sistema.
    /// 4. El usuario debe estar activo (`isActive == true`).
    /// 5. La organización debe estar activa (`active == true`).
    ///
    /// El campo `mustChangePassword` se conserva tal cual; no bloquea el acceso en
    /// este punto — esa responsabilidad recae sobre el middleware o el controlador.
    ///
    /// - Parameters:
    ///   - user: Modelo `User` con las relaciones ya resueltas.
    ///   - organization: Modelo `Organization` propietario del usuario.
    ///   - role: Modelo `Role` asignado al usuario.
    /// - Returns: El valor ``AuthenticatedUser`` completamente inicializado.
    /// - Throws: ``APIError/forbidden()`` si las relaciones son inconsistentes o la
    ///   organización está desactivada, ``APIError/userInactive`` si el usuario está
    ///   desactivado.
    static func makeAuthenticatedUser(
        user: User,
        organization: Organization,
        role: Role
    ) throws -> AuthenticatedUser {

        let userID         = try user.requireID()
        let organizationID = try organization.requireID()
        let roleID         = try role.requireID()

        // El usuario debe pertenecer a la organización recibida.
        guard user.$organization.id == organizationID else {
            throw APIError.forbidden()
        }

        // El rol recibido debe ser el asignado al usuario.
        guard user.$role.id == roleID else {
            throw APIError.forbidden()
        }

        // El rol debe ser coherente con la organización.
        try validateRole(role, organizationID: organizationID)

        // El usuario debe estar activo.
        guard user.isActive else {
            throw APIError.userInactive
        }

        // La organización debe estar activa. Se usa forbidden() en lugar de
        // userInactive porque la cuenta del usuario no está desactivada: es el
        // acceso completo a la organización el que está suspendido.
        guard organization.active else {
            throw APIError.forbidden()
        }

        let isOwner = organization.$owner.id == userID

        return AuthenticatedUser(
            userID: userID,
            organizationID: organizationID,
            roleID: roleID,
            roleCode: role.code,
            permissions: role.permissions,
            mustChangePassword: user.mustChangePassword,
            isOwner: isOwner
        )
    }

    // MARK: - Validación de rol

    /// Verifica que la relación entre el rol y la organización es coherente.
    ///
    /// - Los roles de sistema (`isSystem == true`) deben tener `organizationID` nulo.
    /// - Los roles personalizados (`isSystem == false`) deben pertenecer exactamente
    ///   a la organización indicada.
    ///
    /// - Parameters:
    ///   - role: Modelo `Role` a validar.
    ///   - organizationID: Identificador de la organización del usuario.
    /// - Throws: ``APIError/forbidden()`` si la relación es inconsistente.
    private static func validateRole(
        _ role: Role,
        organizationID: UUID
    ) throws {

        if role.isSystem {
            // Un rol de sistema no debe estar vinculado a ninguna organización.
            guard role.$organization.id == nil else {
                throw APIError.forbidden()
            }
        } else {
            // Un rol personalizado debe pertenecer exactamente a esta organización.
            guard role.$organization.id == organizationID else {
                throw APIError.forbidden()
            }
        }
    }
}
