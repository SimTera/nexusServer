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
        
        // Rutas públicas
        auth.post("register", use: register)
        auth.post("login", use: login)
        auth.post("refresh", use: refresh)
        
        // Rutas protegidas
        let protected = auth.grouped(JWTMiddleware())
        protected.post("change-password", use: changePassword)
        protected.post("logout", use: logout)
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
            throw APIError.emailAlreadyInUse
        }
        
        guard let adminRole = try await Role.query(on: req.db)
            .filter(\.$code == "admin")
            .filter(\.$isSystem == true)
            .first()
        else {
            throw APIError.internal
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
        
        return try await generateAuthResponse(user: user, organization: organization, role: adminRole, req: req)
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
            throw APIError.invalidCredentials
        }
        
        guard user.isActive else {
            throw APIError.userInactive
        }
        
        guard try Bcrypt.verify(normalized.password, created: user.passwordHash) else {
            throw APIError.invalidCredentials
        }
        
        return try await generateAuthResponse(user: user, organization: user.organization, role: user.role, req: req)
    }
}

// MARK: - Refresh

extension AuthController {
    
    @Sendable
    func refresh(req: Request) async throws -> RefreshResponse {
        let input = try req.content.decode(RefreshRequest.self)
        try input.validate()
        
        // Buscar el refresh token en la DB
        guard let refreshToken = try await RefreshToken.query(on: req.db)
            .filter(\.$token == input.refreshToken)
            .first()
        else {
            throw APIError.tokenInvalid
        }
        
        // Verificar que es válido
        guard refreshToken.isValid else {
            refreshToken.isRevoked = true
            try await refreshToken.save(on: req.db)
            throw APIError.tokenExpired
        }
        
        // Cargar el usuario con sus relaciones
        guard let user = try await User.query(on: req.db)
            .filter(\.$id == refreshToken.$user.id)
            .with(\.$role)
            .with(\.$organization)
            .first()
        else {
            throw APIError.notFound
        }
        
        // Verificar que el usuario sigue activo
        guard user.isActive else {
            throw APIError.userInactive
        }
        
        // Revocar el refresh token usado (rotation)
        refreshToken.isRevoked = true
        try await refreshToken.save(on: req.db)
        
        return try await generateRefreshResponse(
            user: user,
            organization: user.organization,
            role: user.role,
            req: req
        )
    }
}

// MARK: - Logout

extension AuthController {
    
    @Sendable
    func logout(req: Request) async throws -> HTTPStatus {
        let payload = try req.jwtPayload
        
        try await RefreshToken.query(on: req.db)
            .filter(\.$user.$id == payload.userID)
            .filter(\.$isRevoked == false)
            .set(\.$isRevoked, to: true)
            .update()
        
        return .noContent
    }
}

// MARK: - Change Password

extension AuthController {
    
    @Sendable
    func changePassword(req: Request) async throws -> AuthResponse {
        let payload = try req.jwtPayload
        
        let input = try req.content.decode(ChangePasswordRequest.self)
        try input.validate()
        
        guard let user = try await User.query(on: req.db)
            .filter(\.$id == payload.userID)
            .with(\.$role)
            .with(\.$organization)
            .first()
        else {
            throw APIError.notFound
        }
        
        guard try Bcrypt.verify(input.currentPassword, created: user.passwordHash) else {
            throw APIError.invalidCredentials
        }
        
        // Revocar todos los refresh tokens al cambiar contraseña
        try await RefreshToken.query(on: req.db)
            .filter(\.$user.$id == payload.userID)
            .filter(\.$isRevoked == false)
            .set(\.$isRevoked, to: true)
            .update()
        
        user.passwordHash = try Bcrypt.hash(input.newPassword)
        user.mustChangePassword = false
        try await user.save(on: req.db)
        
        return try await generateAuthResponse(user: user, organization: user.organization, role: user.role, req: req)
    }
}

// MARK: - Helpers

extension AuthController {
    
    private func generateAuthResponse(user: User, organization: Organization, role: Role, req: Request) async throws -> AuthResponse {
        let accessToken = try await generateAccessToken(user: user, organization: organization, role: role, req: req)
        let refreshTokenString = try await generateRefreshToken(user: user, req: req)
        return AuthResponse(token: accessToken, refreshToken: refreshTokenString, user: try user.toDTO())
    }
    
    private func generateRefreshResponse(user: User, organization: Organization, role: Role, req: Request) async throws -> RefreshResponse {
        let accessToken = try await generateAccessToken(user: user, organization: organization, role: role, req: req)
        let refreshTokenString = try await generateRefreshToken(user: user, req: req)
        return RefreshResponse(token: accessToken, refreshToken: refreshTokenString)
    }
    
    private func generateAccessToken(user: User, organization: Organization, role: Role, req: Request) async throws -> String {
        let payload = NexusJWTPayload(
            userID: try user.requireID(),
            organizationID: try organization.requireID(),
            roleCode: role.code,
            expiration: .init(value: Date().addingTimeInterval(60 * 60)) // 1 hora
        )
        return try await req.jwt.sign(payload)
    }
    
    private func generateRefreshToken(user: User, req: Request) async throws -> String {
        let tokenString = UUID().uuidString + UUID().uuidString
        let refreshToken = RefreshToken(
            token: tokenString,
            userID: try user.requireID(),
            expiresAt: Date().addingTimeInterval(60 * 60 * 24 * 30) // 30 días
        )
        try await refreshToken.save(on: req.db)
        return tokenString
    }
}
