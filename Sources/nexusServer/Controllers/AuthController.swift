//
//  AuthController.swift
//  nexusServer
//
//  Created by Victor Munera on 08/12/2026.
//

import Fluent
import Vapor
import JWT
import NexusShared

// MARK: - Controller

struct AuthController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let auth = routes.grouped("api", "auth")
        auth.post("register", use: register)
        auth.post("login", use: login)
    }
}

// MARK: - Register

extension AuthController {
    
    @Sendable
    func register(req: Request) async throws -> AuthResponse {
        let input = try req.content.decode(CreateOrganizationRequest.self)
        try input.validate()
        let normalized = input.normalized()
        
        let existingUser = try await User.query(on: req.db)
            .filter(\.$email == normalized.adminEmail)
            .first()
        
        guard existingUser == nil else {
            throw Abort(.conflict, reason: "El email ya está registrado.")
        }
        
        guard let adminRole = try await Role.query(on: req.db)
            .filter(\.$code == "admin")
            .filter(\.$isSystem == true)
            .first()
        else {
            throw Abort(.internalServerError, reason: "Rol de administrador no encontrado.")
        }
        
        let organization = Organization(name: normalized.organizationName)
        try await organization.save(on: req.db)
        
        let passwordHash = try Bcrypt.hash(normalized.adminPassword)
        let user = User(
            organizationID: try organization.requireID(),
            name: normalized.adminName,
            email: normalized.adminEmail,
            passwordHash: passwordHash,
            roleID: try adminRole.requireID(),
            isActive: true,
            mustChangePassword: false
        )
        try await user.save(on: req.db)
        
        organization.$owner.id = try user.requireID()
        try await organization.save(on: req.db)
        
        return try await generateToken(user: user, organization: organization, role: adminRole, req: req)
    }
}

// MARK: - Login

extension AuthController {
    
    @Sendable
    func login(req: Request) async throws -> AuthResponse {
        let input = try req.content.decode(LoginRequest.self)
        try input.validate()
        let normalized = input.normalized()
        
        guard let user = try await User.query(on: req.db)
            .filter(\.$email == normalized.email)
            .with(\.$role)
            .with(\.$organization)
            .first()
        else {
            throw Abort(.unauthorized, reason: "Email o contraseña incorrectos.")
        }
        
        guard user.isActive else {
            throw Abort(.forbidden, reason: "El usuario está desactivado.")
        }
        
        guard try Bcrypt.verify(normalized.password, created: user.passwordHash) else {
            throw Abort(.unauthorized, reason: "Email o contraseña incorrectos.")
        }
        
        return try await generateToken(user: user, organization: user.organization, role: user.role, req: req)
    }
}

// MARK: - Helpers

extension AuthController {
    
    private func generateToken(user: User, organization: Organization, role: Role, req: Request) async throws -> AuthResponse {
        let payload = NexusJWTPayload(
            userID: try user.requireID(),
            organizationID: try organization.requireID(),
            roleCode: role.code,
            expiration: .init(value: Date().addingTimeInterval(60 * 60 * 24 * 7))
        )
        let token = try await req.jwt.sign(payload)
        return AuthResponse(token: token, user: try user.toDTO())
    }
}
