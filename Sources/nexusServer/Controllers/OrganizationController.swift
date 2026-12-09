//
//  OrganizationController.swift
//  nexusServer
//
//  Created by Victor Munera on 09/12/2026.
//

import Fluent
import Vapor
import NexusShared

struct OrganizationController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let org = routes.grouped("api", "organization")
        org.get(use: get)
        org.put(use: update)
    }
}

// MARK: - Get

extension OrganizationController {
    
    /// Obtiene los datos de la organización del usuario autenticado
    /// GET /api/organization
    @Sendable
    func get(req: Request) async throws -> OrganizationDTO {
        let payload = try req.jwtPayload
        
        guard let organization = try await Organization.query(on: req.db)
            .filter(\.$id == payload.organizationID)
            .first()
        else {
            throw Abort(.notFound, reason: "Organización no encontrada.")
        }
        
        return try organization.toDTO()
    }
}

// MARK: - Update

extension OrganizationController {
    
    /// Actualiza los datos de la organización
    /// PUT /api/organization
    @Sendable
    func update(req: Request) async throws -> OrganizationDTO {
        let payload = try req.jwtPayload
        
        // Solo el admin puede editar la organización
        guard try await hasPermission(req: req, payload: payload, permission: .organizationManage) else {
            throw Abort(.forbidden, reason: "No tienes permiso para editar la organización.")
        }
        
        let input = try req.content.decode(UpdateOrganizationRequest.self)
        try input.validate()
        
        guard !input.isEmpty else {
            throw Abort(.badRequest, reason: "No hay campos para actualizar.")
        }
        
        let normalized = input.normalized()
        
        guard let organization = try await Organization.query(on: req.db)
            .filter(\.$id == payload.organizationID)
            .first()
        else {
            throw Abort(.notFound, reason: "Organización no encontrada.")
        }
        
        if let name = normalized.name {
            organization.name = name
        }
        
        try await organization.save(on: req.db)
        return try organization.toDTO()
    }
}

// MARK: - Helpers

extension OrganizationController {
    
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
