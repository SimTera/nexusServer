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

// MARK: - AuthController

/// Gestiona el registro, la autenticación y la renovación
/// de sesiones de los usuarios.
///
/// La emisión de credenciales requiere un contexto de
/// autenticación validado por `AuthenticationService`.
///
/// Las operaciones de cierre de sesión y cambio de contraseña
/// están protegidas por `JWTMiddleware`.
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

    /// Registra una organización y crea su usuario administrador inicial.
    ///
    /// POST /api/auth/register
    ///
    /// El administrador inicial recibe el rol global de administrador
    /// y se establece como propietario de la organización.
    ///
    /// La organización, el administrador y el refresh token se guardan
    /// dentro de una misma transacción.
    ///
    /// - Returns: Una nueva sesión con las credenciales y los datos
    ///   del usuario registrado.
    /// - Throws:
    ///   - `400 Bad Request` si los datos son inválidos.
    ///   - `409 Conflict` si el correo electrónico ya está registrado.
    ///   - `500 Internal Server Error` si no existe el rol administrador
    ///     del sistema.
    @Sendable
    func register(req: Request) async throws -> AuthResponse {
        let input = try req.content.decode(
            CreateOrganizationRequest.self
        )
        try input.validate()

        let normalized = input.normalized()

        let passwordHash = try Bcrypt.hash(
            normalized.adminPassword
        )

        return try await req.db.transaction { database in

            let existingUser = try await User.query(on: database)
                .filter(\.$email == normalized.adminEmail)
                .first()

            guard existingUser == nil else {
                throw APIError.emailAlreadyInUse
            }

            guard let adminRole = try await Role.query(on: database)
                .filter(\.$code == "admin")
                .filter(\.$isSystem == true)
                .filter(\.$organization.$id == Optional<UUID>.none)
                .first()
            else {
                throw APIError.internal
            }

            let organization = Organization(
                name: normalized.organizationName
            )

            try await organization.save(on: database)

            let user = User(
                organizationID: try organization.requireID(),
                name: normalized.adminName,
                email: normalized.adminEmail,
                passwordHash: passwordHash,
                roleID: try adminRole.requireID(),
                isActive: true,
                mustChangePassword: false
            )

            try await user.save(on: database)

            // El administrador inicial es también el propietario
            // de la organización.
            organization.$owner.id = try user.requireID()
            try await organization.save(on: database)

            let actor = try AuthenticationService.makeAuthenticatedUser(
                user: user,
                organization: organization,
                role: adminRole
            )

            return try await generateAuthResponse(
                user: user,
                actor: actor,
                req: req,
                on: database
            )
        }
    }
}

// MARK: - Login

extension AuthController {

    /// Autentica a un usuario mediante su correo electrónico y contraseña.
    ///
    /// POST /api/auth/login
    ///
    /// Tras verificar las credenciales, valida el estado del usuario,
    /// su organización y la coherencia del rol asignado.
    ///
    /// - Returns: Una nueva sesión con las credenciales y los datos
    ///   del usuario autenticado.
    /// - Throws:
    ///   - `400 Bad Request` si los datos son inválidos.
    ///   - `401 Unauthorized` si las credenciales son incorrectas.
    ///   - `403 Forbidden` si el contexto de autenticación
    ///     no permite el acceso.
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

        guard try Bcrypt.verify(
            normalized.password,
            created: user.passwordHash
        ) else {
            throw APIError.invalidCredentials
        }

        let actor = try AuthenticationService.makeAuthenticatedUser(
            user: user,
            organization: user.organization,
            role: user.role
        )

        return try await generateAuthResponse(
            user: user,
            actor: actor,
            req: req,
            on: req.db
        )
    }
}

// MARK: - Refresh

extension AuthController {

    /// Renueva las credenciales mediante un refresh token vigente.
    ///
    /// POST /api/auth/refresh
    ///
    /// Valida nuevamente el contexto de autenticación.
    /// La revocación del token anterior y el almacenamiento del
    /// nuevo se realizan dentro de una misma transacción.
    ///
    /// - Returns: Una nueva pareja de tokens de acceso y renovación.
    /// - Throws:
    ///   - `400 Bad Request` si los datos son inválidos.
    ///   - `401 Unauthorized` si el token es inválido, ha expirado
    ///     o ha sido revocado.
    ///   - `403 Forbidden` si el contexto de autenticación
    ///     no permite el acceso.
    ///   - `404 Not Found` si el usuario asociado no está disponible.
    @Sendable
    func refresh(req: Request) async throws -> RefreshResponse {
        let input = try req.content.decode(RefreshRequest.self)
        try input.validate()

        return try await req.db.transaction { database in

            guard let refreshToken = try await RefreshToken
                .query(on: database)
                .filter(\.$token == input.refreshToken)
                .first()
            else {
                throw APIError.tokenInvalid
            }

            guard !refreshToken.isRevoked else {
                throw APIError.tokenInvalid
            }

            guard !refreshToken.isExpired else {
                throw APIError.tokenExpired
            }

            guard let user = try await User.query(on: database)
                .filter(\.$id == refreshToken.$user.id)
                .with(\.$role)
                .with(\.$organization)
                .first()
            else {
                throw APIError.notFound
            }

            let actor = try AuthenticationService.makeAuthenticatedUser(
                user: user,
                organization: user.organization,
                role: user.role
            )

            // Si falla la emisión de las nuevas credenciales,
            // la transacción revierte la revocación del token anterior.
            refreshToken.isRevoked = true
            try await refreshToken.save(on: database)

            return try await generateRefreshResponse(
                for: actor,
                req: req,
                on: database
            )
        }
    }
}

// MARK: - Logout

extension AuthController {

    /// Revoca todos los refresh tokens del usuario autenticado.
    ///
    /// POST /api/auth/logout
    ///
    /// La revocación afecta a todas las sesiones del usuario.
    /// Los tokens de acceso existentes permanecen válidos hasta
    /// su expiración, salvo que falle alguna validación del middleware.
    ///
    /// - Returns: `204 No Content` tras completar la revocación.
    /// - Throws: `401 Unauthorized` si el usuario no está autenticado.
    @Sendable
    func logout(req: Request) async throws -> HTTPStatus {
        let actor = try req.authenticatedUser

        try await RefreshToken.query(on: req.db)
            .filter(\.$user.$id == actor.userID)
            .filter(\.$isRevoked == false)
            .set(\.$isRevoked, to: true)
            .update()

        return .noContent
    }
}

// MARK: - Change Password

extension AuthController {

    /// Cambia la contraseña del usuario autenticado.
    ///
    /// POST /api/auth/change-password
    ///
    /// Requiere verificar la contraseña actual.
    /// La actualización de la contraseña, la revocación de los
    /// refresh tokens anteriores y la creación de la nueva sesión
    /// se realizan dentro de una misma transacción.
    ///
    /// - Returns: Una nueva sesión con las credenciales actualizadas.
    /// - Throws:
    ///   - `400 Bad Request` si los datos son inválidos.
    ///   - `401 Unauthorized` si la contraseña actual es incorrecta
    ///     o el usuario no está autenticado.
    ///   - `403 Forbidden` si el contexto de autenticación
    ///     no permite el acceso.
    ///   - `404 Not Found` si el usuario no está disponible
    ///     en la organización autenticada.
    @Sendable
    func changePassword(req: Request) async throws -> AuthResponse {
        let actor = try req.authenticatedUser

        let input = try req.content.decode(ChangePasswordRequest.self)
        try input.validate()

        guard let currentUser = try await User.query(on: req.db)
            .filter(\.$id == actor.userID)
            .filter(\.$organization.$id == actor.organizationID)
            .first()
        else {
            throw APIError.notFound
        }

        let currentPasswordHash = currentUser.passwordHash

        guard try Bcrypt.verify(
            input.currentPassword,
            created: currentPasswordHash
        ) else {
            throw APIError.invalidCredentials
        }

        let newPasswordHash = try Bcrypt.hash(input.newPassword)

        return try await req.db.transaction { database in

            guard let user = try await User.query(on: database)
                .filter(\.$id == actor.userID)
                .filter(\.$organization.$id == actor.organizationID)
                .with(\.$role)
                .with(\.$organization)
                .first()
            else {
                throw APIError.notFound
            }

            // Comprobar que la contraseña sigue siendo la misma
            // que se verificó antes de abrir la transacción.
            guard user.passwordHash == currentPasswordHash else {
                throw APIError.invalidCredentials
            }

            try await RefreshToken.query(on: database)
                .filter(\.$user.$id == actor.userID)
                .filter(\.$isRevoked == false)
                .set(\.$isRevoked, to: true)
                .update()

            user.passwordHash = newPasswordHash
            user.mustChangePassword = false

            try await user.save(on: database)

            let updatedActor = try AuthenticationService
                .makeAuthenticatedUser(
                    user: user,
                    organization: user.organization,
                    role: user.role
                )

            return try await generateAuthResponse(
                user: user,
                actor: updatedActor,
                req: req,
                on: database
            )
        }
    }
}

// MARK: - Private Helpers

private extension AuthController {

    /// Construye una respuesta de autenticación con las nuevas
    /// credenciales y los datos públicos del usuario.
    ///
    /// Verifica que `user` y `actor` representan al mismo usuario
    /// antes de emitir credenciales.
    ///
    /// - Throws: ``APIError/internal`` si existe una incoherencia
    ///   entre el modelo y el contexto autenticado.
    func generateAuthResponse(
        user: User,
        actor: AuthenticatedUser,
        req: Request,
        on database: any Database
    ) async throws -> AuthResponse {

        guard try user.requireID() == actor.userID else {
            throw APIError.internal
        }

        let userDTO = try user.toDTO()

        let credentials = try await generateRefreshResponse(
            for: actor,
            req: req,
            on: database
        )

        return AuthResponse(
            token: credentials.token,
            refreshToken: credentials.refreshToken,
            user: userDTO
        )
    }

    /// Genera una nueva pareja de tokens para un contexto
    /// de autenticación previamente validado.
    func generateRefreshResponse(
        for actor: AuthenticatedUser,
        req: Request,
        on database: any Database
    ) async throws -> RefreshResponse {

        let accessToken = try await generateAccessToken(
            for: actor,
            on: req
        )

        let refreshToken = try await generateRefreshToken(
            for: actor,
            on: database
        )

        return RefreshResponse(
            token: accessToken,
            refreshToken: refreshToken
        )
    }

    /// Genera y firma un token de acceso para un contexto
    /// de autenticación previamente validado.
    func generateAccessToken(
        for actor: AuthenticatedUser,
        on req: Request
    ) async throws -> String {

        let payload = NexusJWTPayload(
            userID: actor.userID,
            organizationID: actor.organizationID,
            roleCode: actor.roleCode,
            expiration: .init(
                value: Date().addingTimeInterval(60 * 60)
            )
        )

        return try await req.jwt.sign(payload)
    }

    /// Genera y almacena un refresh token para el usuario autenticado.
    ///
    /// La conexión se recibe explícitamente para permitir su uso
    /// dentro de una transacción.
    func generateRefreshToken(
        for actor: AuthenticatedUser,
        on database: any Database
    ) async throws -> String {

        let tokenString = UUID().uuidString + UUID().uuidString

        let refreshToken = RefreshToken(
            token: tokenString,
            userID: actor.userID,
            expiresAt: Date().addingTimeInterval(60 * 60 * 24 * 30)
        )

        try await refreshToken.save(on: database)

        return tokenString
    }
}
