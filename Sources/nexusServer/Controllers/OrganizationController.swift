//
//  OrganizationController.swift
//  nexusServer
//
//  Created by Victor Munera on 09/12/2026.
//

import Fluent
import Vapor
import NexusShared

// MARK: - OrganizationController

/// Gestiona la organización del usuario autenticado.
///
/// Las rutas están protegidas por `JWTMiddleware`.
/// El identificador de organización se obtiene exclusivamente
/// del contexto de autenticación validado por el servidor.
struct OrganizationController: RouteCollection {
    // MARK: - Routes
    func boot(routes: any RoutesBuilder) throws {
        let org = routes.grouped("api", "organization")
        org.get(use: get)
        org.put(use: update)
    }
}

// MARK: - Get

extension OrganizationController {
    
    /// Obtiene los datos de la organización del usuario autenticado.
    ///
    /// GET /api/organization
    ///
    /// Disponible para cualquier usuario autenticado de la empresa,
    /// sin requerir permisos adicionales.
    ///
    /// - Throws: `404 Not Found` si la organización no existe.
    @Sendable
    func get(req: Request) async throws -> OrganizationDTO {
        let actor = try req.authenticatedUser
        
        guard let organization = try await Organization.query(on: req.db)
            .filter(\.$id == actor.organizationID)
            .first()
        else {
            throw Abort(.notFound, reason: "Organización no encontrada.")
        }
        
        return try organization.toDTO()
    }
}

// MARK: - Update

extension OrganizationController {
    
    /// Actualiza el nombre de la organización del usuario autenticado.
    ///
    /// PUT /api/organization
    ///
    /// Requiere el permiso `organizationManage`.
    ///
    /// - Throws:
    ///   - `400 Bad Request` si la petición está vacía o es inválida.
    ///   - `403 Forbidden` si el usuario carece del permiso requerido.
    ///   - `404 Not Found` si la organización no existe.
    @Sendable
    func update(req: Request) async throws -> OrganizationDTO {
        let actor = try req.authenticatedUser
        
        guard actor.hasPermission(.organizationManage) else {
            throw Abort(.forbidden, reason: "No tienes permiso para editar la organización.")
        }
        
        let input = try req.content.decode(UpdateOrganizationRequest.self)
        try input.validate()
        
        guard !input.isEmpty else {
            throw Abort(.badRequest, reason: "No hay campos para actualizar.")
        }
        
        let normalized = input.normalized()
        
        guard let organization = try await Organization.query(on: req.db)
            .filter(\.$id == actor.organizationID)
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
