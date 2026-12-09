//
//  RoleController.swift
//  nexusServer
//
//  Created by Victor Munera on 09/12/2026.
//

import Fluent
import Vapor
import NexusShared

struct RoleController: RouteCollection {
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
    
    /// Lista todos los roles disponibles (sistema + organización)
    /// GET /api/roles
    @Sendable
    func list(req: Request) async throws -> [RoleDTO] {
        let payload = try req.jwtPayload
        
        // Roles de sistema + roles de la organización
        let roles = try await Role.query(on: req.db)
            .group(.or) { group in
                group.filter(\.$isSystem == true)
                group.filter(\.$organization.$id == payload.organizationID)
            }
            .all()
        
        return try roles.map { try $0.toDTO() }
    }
}

// MARK: - Create

extension RoleController {
    
    /// Crea un rol personalizado en la organización
    /// POST /api/roles
    @Sendable
    func create(req: Request) async throws -> RoleDTO {
        let payload = try req.jwtPayload
        
        guard try await hasPermission(req: req, payload: payload, permission: .rolesManage) else {
            throw Abort(.forbidden, reason: "No tienes permiso para crear roles.")
        }
        
        let input = try req.content.decode(CreateRoleRequest.self)
        try input.validate()
        let normalized = input.normalized()
        
        // Verificar que el nombre no existe ya en la organización
        let existing = try await Role.query(on: req.db)
            .filter(\.$name == normalized.name)
            .filter(\.$organization.$id == payload.organizationID)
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
            organizationID: payload.organizationID
        )
        try await role.save(on: req.db)
        
        return try role.toDTO()
    }
}

// MARK: - Update

extension RoleController {
    
    /// Actualiza un rol personalizado
    /// PUT /api/roles/:roleID
    @Sendable
    func update(req: Request) async throws -> RoleDTO {
        let payload = try req.jwtPayload
        
        guard try await hasPermission(req: req, payload: payload, permission: .rolesManage) else {
            throw Abort(.forbidden, reason: "No tienes permiso para editar roles.")
        }
        
        guard let roleID = req.parameters.get("roleID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "ID de rol inválido.")
        }
        
        guard let role = try await Role.query(on: req.db)
            .filter(\.$id == roleID)
            .first()
        else {
            throw Abort(.notFound, reason: "Rol no encontrado.")
        }
        
        // No se pueden editar roles de sistema
        guard !role.isSystem else {
            throw APIError.systemRoleProtected
        }
        
        // Solo puede editar roles de su organización
        guard role.$organization.id == payload.organizationID else {
            throw Abort(.forbidden, reason: "No tienes permiso para editar este rol.")
        }
        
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
    
    /// Elimina un rol personalizado
    /// DELETE /api/roles/:roleID
    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        let payload = try req.jwtPayload
        
        guard try await hasPermission(req: req, payload: payload, permission: .rolesManage) else {
            throw Abort(.forbidden, reason: "No tienes permiso para eliminar roles.")
        }
        
        guard let roleID = req.parameters.get("roleID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "ID de rol inválido.")
        }
        
        guard let role = try await Role.query(on: req.db)
            .filter(\.$id == roleID)
            .first()
        else {
            throw Abort(.notFound, reason: "Rol no encontrado.")
        }
        
        // No se pueden eliminar roles de sistema
        guard !role.isSystem else {
            throw APIError.systemRoleProtected
        }
        
        // Solo puede eliminar roles de su organización
        guard role.$organization.id == payload.organizationID else {
            throw Abort(.forbidden, reason: "No tienes permiso para eliminar este rol.")
        }
        
        // Verificar que no hay usuarios con este rol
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

// MARK: - Helpers

extension RoleController {
    
    private func hasPermission(req: Request, payload: NexusJWTPayload, permission: Permission) async throws -> Bool {
        guard let role = try await Role.query(on: req.db)
            .filter(\.$code == payload.roleCode)
            .first()
        else {
            return false
        }
        return role.permissions.contains(permission)
    }
}
