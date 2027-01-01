//
//  RoleController.swift
//  nexusServer
//
//  Created by Victor Munera on 09/12/2026.
//

import Fluent
import Vapor
import NexusShared

// MARK: - RoleController

/// Gestiona los roles disponibles para la organización autenticada.
///
/// Los roles de sistema son globales y están protegidos frente
/// a modificaciones y eliminaciones.
///
/// Los roles personalizados pertenecen exclusivamente a la
/// organización que los crea.
struct RoleController: RouteCollection {

    // MARK: - Routes
    func boot(routes: any RoutesBuilder) throws {
        let roles = routes.grouped("api", "roles")
        roles.get(use: list)
        roles.post(use: create)
        roles.put(":roleID", use: update)
        roles.delete(":roleID", use: delete)
    }
}

// MARK: - List

extension RoleController {

    /// Obtiene los roles disponibles para la organización autenticada.
    ///
    /// GET /api/roles
    ///
    /// Incluye los roles globales del sistema y los personalizados
    /// de la propia organización.
    ///
    /// Disponible para cualquier usuario autenticado, sin requerir
    /// permisos adicionales.
    @Sendable
    func list(req: Request) async throws -> [RoleDTO] {
        let actor = try req.authenticatedUser

        let roles = try await Role.visibleQuery(for: actor, on: req.db).all()

        return try roles.map { try $0.toDTO() }
    }
}

// MARK: - Create

extension RoleController {

    /// Crea un rol personalizado en la organización autenticada.
    ///
    /// POST /api/roles
    ///
    /// Requiere el permiso `rolesManage`.
    ///
    /// El servidor genera el código del rol y asigna la organización
    /// del usuario autenticado. Esta operación únicamente permite
    /// crear roles personalizados.
    ///
    /// - Throws:
    ///   - `400 Bad Request` si los datos son inválidos.
    ///   - `403 Forbidden` si faltan permisos.
    ///   - `409 Conflict` si el nombre ya existe en la organización.
    @Sendable
    func create(req: Request) async throws -> RoleDTO {
        let actor = try req.authenticatedUser

        guard actor.hasPermission(.rolesManage) else {
            throw Abort(.forbidden, reason: "No tienes permiso para crear roles.")
        }

        let input = try req.content.decode(CreateRoleRequest.self)
        try input.validate()
        let normalized = input.normalized()

        // Comprobar si ya existe un rol con el mismo nombre en la organización.
        let existing = try await Role.query(on: req.db)
            .filter(\.$name == normalized.name)
            .filter(\.$organization.$id == actor.organizationID)
            .first()

        guard existing == nil else {
            throw APIError.roleNameAlreadyInUse
        }

        let role = Role(
            code: "custom_\(UUID().uuidString.lowercased())",
            name: normalized.name,
            description: "",
            permissions: normalized.permissions,
            isSystem: false,
            organizationID: actor.organizationID
        )

        try await role.save(on: req.db)

        return try role.toDTO()
    }
}

// MARK: - Update

extension RoleController {

    /// Actualiza un rol personalizado de la organización autenticada.
    ///
    /// PUT /api/roles/:roleID
    ///
    /// Requiere el permiso `rolesManage`.
    /// Los campos ausentes conservan su valor actual.
    ///
    /// - Throws:
    ///   - `400 Bad Request` si la petición o el identificador son inválidos.
    ///   - `403 Forbidden` si faltan permisos.
    ///   - `404 Not Found` si el rol no existe o pertenece a otra organización.
    ///   - `409 Conflict` si es un rol protegido del sistema.
    @Sendable
    func update(req: Request) async throws -> RoleDTO {
        let actor = try req.authenticatedUser

        guard actor.hasPermission(.rolesManage) else {
            throw Abort(.forbidden, reason: "No tienes permiso para editar roles.")
        }

        let role = try await requireManageableRole(from: req, actor: actor)

        let input = try req.content.decode(UpdateRoleRequest.self)
        try input.validate()

        guard !input.isEmpty else {
            throw Abort(.badRequest, reason: "No hay campos para actualizar.")
        }

        let normalized = input.normalized()

        if let name = normalized.name {
            role.name = name
        }

        if let permissions = normalized.permissions {
            role.permissions = permissions
        }

        try await role.save(on: req.db)

        return try role.toDTO()
    }
}

// MARK: - Delete

extension RoleController {

    /// Elimina un rol personalizado de la organización autenticada.
    ///
    /// DELETE /api/roles/:roleID
    ///
    /// Requiere el permiso `rolesManage`.
    /// Los roles de sistema y los asignados a usuarios están protegidos.
    ///
    /// - Returns: `204 No Content` cuando se elimina correctamente.
    ///
    /// - Throws:
    ///   - `400 Bad Request` si el identificador es inválido.
    ///   - `403 Forbidden` si faltan permisos.
    ///   - `404 Not Found` si el rol no existe o pertenece a otra organización.
    ///   - `409 Conflict` si el rol está protegido o en uso.
    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        let actor = try req.authenticatedUser

        guard actor.hasPermission(.rolesManage) else {
            throw Abort(.forbidden, reason: "No tienes permiso para eliminar roles.")
        }

        let role = try await requireManageableRole(from: req, actor: actor)
        let roleID = try role.requireID()

        let usersWithRole = try await User.query(on: req.db)
            .filter(\.$role.$id == roleID)
            .count()

        guard usersWithRole == 0 else {
            throw APIError.roleInUse
        }

        try await role.delete(on: req.db)

        return .noContent
    }
}

// MARK: - Private Helpers

private extension RoleController {

    /// Recupera un rol personalizado de la organización autenticada.
    ///
    /// El llamador debe verificar previamente el permiso `rolesManage`.
    /// Los roles de otras organizaciones se consideran inexistentes
    /// para evitar revelar su existencia.
    func requireManageableRole(
        from req: Request,
        actor: AuthenticatedUser
    ) async throws -> Role {

        guard let roleID = req.parameters.get("roleID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "ID de rol inválido.")
        }

        guard let role = try await Role.visibleQuery(for: actor, on: req.db)
            .filter(\.$id == roleID)
            .first()
        else {
            throw Abort(.notFound, reason: "Rol no encontrado.")
        }

        guard !role.isSystem else {
            throw APIError.systemRoleProtected
        }

        return role
    }
}
