//
//  UserController.swift
//  nexusServer
//
//  Created by Victor Munera on 09/12/2026.
//

import Fluent
import Vapor
import NexusShared

struct UserController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let users = routes.grouped("api", "users")
        users.get(use: list)
        users.post(use: create)
        users.get(":userID", use: get)
        users.put(":userID", use: update)
        users.delete(":userID", use: delete)
    }
}

// MARK: - List

extension UserController {
    
    /// Lista todos los usuarios de la organización del usuario autenticado
    /// GET /api/users
    @Sendable
    func list(req: Request) async throws -> [UserDTO] {
        let payload = try req.jwtPayload
        
        // Solo puede listar si tiene permiso usersView
        guard try await hasPermission(req: req, payload: payload, permission: .usersView) else {
            throw Abort(.forbidden, reason: "No tienes permiso para ver usuarios.")
        }
        
        return try await User.query(on: req.db)
            .filter(\.$organization.$id == payload.organizationID)
            .all()
            .map { try $0.toDTO() }
    }
}

// MARK: - Get

extension UserController {
    
    /// Obtiene un usuario por ID
    /// GET /api/users/:userID
    @Sendable
    func get(req: Request) async throws -> UserDTO {
        let payload = try req.jwtPayload
        
        guard try await hasPermission(req: req, payload: payload, permission: .usersView) else {
            throw Abort(.forbidden, reason: "No tienes permiso para ver usuarios.")
        }
        
        guard let userID = req.parameters.get("userID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "ID de usuario inválido.")
        }
        
        // Solo puede ver usuarios de su organización
        guard let user = try await User.query(on: req.db)
            .filter(\.$id == userID)
            .filter(\.$organization.$id == payload.organizationID)
            .first()
        else {
            throw Abort(.notFound, reason: "Usuario no encontrado.")
        }
        
        return try user.toDTO()
    }
}

// MARK: - Create

extension UserController {
    
    /// Crea un nuevo usuario en la organización
    /// POST /api/users
    @Sendable
    func create(req: Request) async throws -> UserDTO {
        let payload = try req.jwtPayload
        
        guard try await hasPermission(req: req, payload: payload, permission: .usersManage) else {
            throw Abort(.forbidden, reason: "No tienes permiso para crear usuarios.")
        }
        
        let input = try req.content.decode(CreateUserRequest.self)
        try input.validate()
        let normalized = input.normalized()
        
        // Verificar que el email no existe
        let existing = try await User.query(on: req.db)
            .filter(\.$email == normalized.email)
            .first()
        
        guard existing == nil else {
            throw Abort(.conflict, reason: "El email ya está registrado.")
        }
        
        // Verificar que el rol existe
        guard let role = try await Role.query(on: req.db)
            .filter(\.$id == normalized.roleID)
            .first()
        else {
            throw Abort(.notFound, reason: "Rol no encontrado.")
        }

        // El rol debe ser de sistema o pertenecer a la misma organización
        if !role.isSystem {
            guard role.$organization.id == payload.organizationID else {
                throw Abort(.forbidden, reason: "El rol no pertenece a tu organización.")
            }
        }
        
        let passwordHash = try Bcrypt.hash(normalized.temporaryPassword)
        let user = User(
            organizationID: payload.organizationID,
            name: normalized.name,
            email: normalized.email,
            passwordHash: passwordHash,
            roleID: try role.requireID(),
            isActive: true,
            mustChangePassword: true
        )
        try await user.save(on: req.db)
        
        return try user.toDTO()
    }
}

// MARK: - Update

extension UserController {
    
    /// Actualiza un usuario existente
    /// PUT /api/users/:userID
    @Sendable
    func update(req: Request) async throws -> UserDTO {
        let payload = try req.jwtPayload
        
        guard try await hasPermission(req: req, payload: payload, permission: .usersManage) else {
            throw Abort(.forbidden, reason: "No tienes permiso para editar usuarios.")
        }
        
        guard let userID = req.parameters.get("userID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "ID de usuario inválido.")
        }
        
        let input = try req.content.decode(UpdateUserRequest.self)
        try input.validate()
        
        guard !input.isEmpty else {
            throw Abort(.badRequest, reason: "No hay campos para actualizar.")
        }
        
        // Solo puede editar usuarios de su organización
        guard let user = try await User.query(on: req.db)
            .filter(\.$id == userID)
            .filter(\.$organization.$id == payload.organizationID)
            .first()
        else {
            throw Abort(.notFound, reason: "Usuario no encontrado.")
        }
        
        // Un usuario no puede desactivarse a sí mismo
        if let isActive = input.isActive, !isActive, userID == payload.userID {
            throw Abort(.badRequest, reason: "No puedes desactivarte a ti mismo.")
        }
        
        if let name = input.name {
            user.name = name
        }
        if let roleID = input.roleID {
            user.$role.id = roleID
        }
        if let isActive = input.isActive {
            user.isActive = isActive
        }
        
        try await user.save(on: req.db)
        return try user.toDTO()
    }
}

// MARK: - Delete

extension UserController {
    
    /// Elimina (desactiva) un usuario
    /// DELETE /api/users/:userID
    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        let payload = try req.jwtPayload
        
        guard try await hasPermission(req: req, payload: payload, permission: .usersManage) else {
            throw Abort(.forbidden, reason: "No tienes permiso para eliminar usuarios.")
        }
        
        guard let userID = req.parameters.get("userID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "ID de usuario inválido.")
        }
        
        // No puede eliminarse a sí mismo
        guard userID != payload.userID else {
            throw Abort(.badRequest, reason: "No puedes eliminarte a ti mismo.")
        }
        
        guard let user = try await User.query(on: req.db)
            .filter(\.$id == userID)
            .filter(\.$organization.$id == payload.organizationID)
            .first()
        else {
            throw Abort(.notFound, reason: "Usuario no encontrado.")
        }
        
        try await user.delete(on: req.db)
        return .noContent
    }
}

// MARK: - Helpers

extension UserController {
    
    /// Verifica si el usuario autenticado tiene el permiso requerido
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
