//
//  UserController.swift
//  nexusServer
//
//  Created by Victor Munera on 09/12/2026.
//

import Fluent
import Vapor
import NexusShared

/// Gestiona los usuarios de la organización autenticada.
///
/// Las bajas de usuarios son reversibles mediante `isActive`.
/// Se conserva el registro del usuario y su historial dentro
/// de la organización.
///
/// La eliminación física de usuarios queda reservada a la
/// eliminación definitiva de su organización.
struct UserController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let users = routes.grouped("api", "users")
        users.get(use: list)
        users.post(use: create)
        users.get(":userID", use: get)
        users.put(":userID", use: update)
    }
}

// MARK: - List

extension UserController {
    
    /// Obtiene los usuarios de la organización autenticada.
    ///
    /// GET /api/users
    ///
    /// Requiere el permiso `usersView`.
    ///
    /// - Throws: `403 Forbidden` si faltan permisos.
    @Sendable
    func list(req: Request) async throws -> [UserDTO] {
        let actor = try req.authenticatedUser

        guard actor.hasPermission(.usersView) else {
            throw Abort(.forbidden, reason: "No tienes permiso para ver usuarios.")
        }
        
        return try await User.query(on: req.db)
            .filter(\.$organization.$id == actor.organizationID)
            .all()
            .map { try $0.toDTO() }
    }
}

// MARK: - Get

extension UserController {

    /// Obtiene un usuario de la organización autenticada.
    ///
    /// GET /api/users/:userID
    ///
    /// Requiere el permiso `usersView`.
    ///
    /// - Throws:
    ///   - `400 Bad Request` si el identificador es inválido.
    ///   - `403 Forbidden` si faltan permisos.
    ///   - `404 Not Found` si el usuario no está disponible.
    @Sendable
    func get(req: Request) async throws -> UserDTO {

        let actor = try req.authenticatedUser

        guard actor.hasPermission(.usersView) else {
            throw Abort(
                .forbidden,
                reason: "No tienes permiso para ver usuarios."
            )
        }

        let user = try await requireOrganizationUser(
            from: req,
            actor: actor
        )

        return try user.toDTO()
    }
}

// MARK: - Create

extension UserController {

    /// Crea un usuario en la organización autenticada.
    ///
    /// POST /api/users
    ///
    /// Requiere el permiso `usersManage`.
    /// El usuario se crea activo y con cambio de contraseña
    /// obligatorio.
    ///
    /// - Throws:
    ///   - `400 Bad Request` si los datos son inválidos.
    ///   - `403 Forbidden` si faltan permisos.
    ///   - `404 Not Found` si el rol no está disponible.
    ///   - `409 Conflict` si el email ya está registrado.
    @Sendable
    func create(req: Request) async throws -> UserDTO {

        let actor = try req.authenticatedUser

        guard actor.hasPermission(.usersManage) else {
            throw Abort(
                .forbidden,
                reason: "No tienes permiso para crear usuarios."
            )
        }

        let input = try req.content.decode(CreateUserRequest.self)
        try input.validate()

        let normalized = input.normalized()

        // El email identifica una única cuenta en todo el sistema.
        let existing = try await User.query(on: req.db)
            .filter(\.$email == normalized.email)
            .first()

        guard existing == nil else {
            throw Abort(
                .conflict,
                reason: "El email ya está registrado."
            )
        }

        let role = try await requireVisibleRole(
            roleID: normalized.roleID,
            actor: actor,
            on: req.db
        )

        let passwordHash = try Bcrypt.hash(
            normalized.temporaryPassword
        )

        let user = User(
            organizationID: actor.organizationID,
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

    /// Actualiza un usuario de la organización autenticada.
    ///
    /// PUT /api/users/:userID
    ///
    /// Requiere el permiso `usersManage`.
    /// Los campos ausentes conservan su valor actual.
    /// Permite desactivar y reactivar usuarios mediante `isActive`.
    /// Un usuario no puede desactivar su propia cuenta.
    ///
    /// - Throws:
    ///   - `400 Bad Request` si la petición es inválida.
    ///   - `403 Forbidden` si faltan permisos.
    ///   - `404 Not Found` si el usuario o el rol no están disponibles.
    @Sendable
    func update(req: Request) async throws -> UserDTO {

        let actor = try req.authenticatedUser

        guard actor.hasPermission(.usersManage) else {
            throw Abort(
                .forbidden,
                reason: "No tienes permiso para editar usuarios."
            )
        }

        let input = try req.content.decode(UpdateUserRequest.self)
        try input.validate()

        guard !input.isEmpty else {
            throw Abort(
                .badRequest,
                reason: "No hay campos para actualizar."
            )
        }

        let normalized = input.normalized()

        let user = try await requireOrganizationUser(
            from: req,
            actor: actor
        )

        let userID = try user.requireID()

        if normalized.isActive == false,
           userID == actor.userID {

            throw Abort(
                .badRequest,
                reason: "No puedes desactivarte a ti mismo."
            )
        }

        if let roleID = normalized.roleID {

            let role = try await requireVisibleRole(
                roleID: roleID,
                actor: actor,
                on: req.db
            )

            user.$role.id = try role.requireID()
        }

        if let name = normalized.name {
            user.name = name
        }

        if let isActive = normalized.isActive {
            user.isActive = isActive
        }

        try await user.save(on: req.db)

        return try user.toDTO()
    }
}

// MARK: - Private Helpers

private extension UserController {

    /// Recupera un usuario perteneciente a la organización
    /// del usuario autenticado.
    ///
    /// El llamador debe comprobar previamente el permiso
    /// correspondiente a la operación.
    ///
    /// Los usuarios de otras organizaciones se consideran
    /// inexistentes para evitar revelar su existencia.
    func requireOrganizationUser(
        from req: Request,
        actor: AuthenticatedUser
    ) async throws -> User {

        guard let userID = req.parameters.get(
            "userID",
            as: UUID.self
        ) else {
            throw Abort(
                .badRequest,
                reason: "ID de usuario inválido."
            )
        }

        guard let user = try await User.query(on: req.db)
            .filter(\.$id == userID)
            .filter(\.$organization.$id == actor.organizationID)
            .first()
        else {
            throw Abort(
                .notFound,
                reason: "Usuario no encontrado."
            )
        }

        return user
    }
    
    /// Recupera un rol global o perteneciente a la organización
    /// del usuario autenticado.
    ///
    /// Los roles de otras organizaciones se consideran inexistentes.
    /// La autorización para delegar permisos se comprobará
    /// mediante la política de autorización correspondiente.
    func requireVisibleRole(
        roleID: UUID,
        actor: AuthenticatedUser,
        on database: any Database
    ) async throws -> Role {

        guard let role = try await Role.visibleQuery(
            for: actor,
            on: database
        )
        .filter(\.$id == roleID)
        .first()
        else {
            throw Abort(
                .notFound,
                reason: "Rol no encontrado."
            )
        }

        return role
    }
}
