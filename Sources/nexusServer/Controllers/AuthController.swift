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

struct AuthController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let auth = routes.grouped("api", "auth")
        auth.post("register", use: register)
        auth.post("login", use: login)
    }
}

// MARK: - Register

extension AuthController {
    
    /// Crea una organización nueva y su usuario administrador
    /// POST /api/auth/register
    @Sendable
    func register(req: Request) async throws -> TokenResponse {
        let input = try req.content.decode(RegisterRequest.self)
        
        // Validaciones básicas
        try RegisterRequest.validate(content: req)
        
        // Comprobar que el email no existe ya
        let existingUser = try await User.query(on: req.db)
            .filter(\.$email == input.email)
            .first()
        
        guard existingUser == nil else {
            throw Abort(.conflict, reason: "El email ya está registrado.")
        }
        
        // Buscar el rol de administrador del sistema
        guard let adminRole = try await Role.query(on: req.db)
            .filter(\.$code == "admin")
            .filter(\.$isSystem == true)
            .first()
        else {
            throw Abort(.internalServerError, reason: "Rol de administrador no encontrado.")
        }
        
        // Crear la organización (sin owner todavía)
        let organization = Organization(name: input.organizationName)
        try await organization.save(on: req.db)
        
        // Crear el usuario administrador
        let passwordHash = try Bcrypt.hash(input.password)
        let user = User(
            organizationID: try organization.requireID(),
            name: input.name,
            email: input.email,
            passwordHash: passwordHash,
            roleID: try adminRole.requireID(),
            isActive: true,
            mustChangePassword: false
        )
        try await user.save(on: req.db)
        
        // Actualizar el owner de la organización
        organization.$owner.id = try user.requireID()
        try await organization.save(on: req.db)
        
        // Generar token JWT
        return try await generateToken(user: user, organization: organization, role: adminRole, req: req)
    }
}

// MARK: - Login

extension AuthController {
    
    /// Login con email y contraseña
    /// POST /api/auth/login
    @Sendable
    func login(req: Request) async throws -> TokenResponse {
        let input = try req.content.decode(LoginRequest.self)
        
        // Buscar usuario por email
        guard let user = try await User.query(on: req.db)
            .filter(\.$email == input.email)
            .with(\.$role)
            .with(\.$organization)
            .first()
        else {
            throw Abort(.unauthorized, reason: "Email o contraseña incorrectos.")
        }
        
        // Verificar que está activo
        guard user.isActive else {
            throw Abort(.forbidden, reason: "El usuario está desactivado.")
        }
        
        // Verificar contraseña
        guard try Bcrypt.verify(input.password, created: user.passwordHash) else {
            throw Abort(.unauthorized, reason: "Email o contraseña incorrectos.")
        }
        
        return try await generateToken(user: user, organization: user.organization, role: user.role, req: req)
    }
}

// MARK: - Helpers

extension AuthController {
    
    private func generateToken(user: User, organization: Organization, role: Role, req: Request) async throws -> TokenResponse {
        let payload = NexusJWTPayload(
            userID: try user.requireID(),
            organizationID: try organization.requireID(),
            roleCode: role.code,
            expiration: .init(value: Date().addingTimeInterval(60 * 60 * 24 * 7)) // 7 días
        )
        let token = try await req.jwt.sign(payload)
        return TokenResponse(token: token, user: try user.toDTO())
    }
}

// MARK: - Request / Response DTOs (solo servidor)

struct RegisterRequest: Content, Validatable {
    let organizationName: String
    let name: String
    let email: String
    let password: String
    
    static func validations(_ validations: inout Validations) {
        validations.add("organizationName", as: String.self, is: !.empty)
        validations.add("name", as: String.self, is: !.empty)
        validations.add("email", as: String.self, is: .email)
        validations.add("password", as: String.self, is: .count(8...))
    }
}

struct LoginRequest: Content {
    let email: String
    let password: String
}

struct TokenResponse: Content {
    let token: String
    let user: UserDTO
}
