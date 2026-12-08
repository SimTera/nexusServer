//
//  Role.swift
//  nexusServer
//
//  Created by Victor Munera on 27/11/2026.
//

import Fluent
import Foundation
import NexusShared

final class Role: Model, @unchecked Sendable {
    static let schema = "roles"
    
    @ID(key: .id)
    var id: UUID?
    
    @Field(key: "code")
    var code: String              // "admin", "technician", "operator", "custom_xxx"
    
    @Field(key: "name")
    var name: String              // "Administrador", "Técnico", "Mi Rol Custom"
    
    @Field(key: "description")
    var description: String       // Qué puede hacer este rol
    
    @Field(key: "permissions")
    var permissions: Permissions  // Permisos asignados al rol
    
    @Field(key: "is_system")
    var isSystem: Bool            // true = NO se puede eliminar, false = creado por usuario
    
    @OptionalParent(key: "organization_id")
    var organization: Organization?  // null = rol del sistema, UUID = rol de una org específica
    
    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?
    
    init() { }
    
    init(id: UUID? = nil, code: String, name: String, description: String, permissions: Permissions, isSystem: Bool = false, organizationID: UUID? = nil) {
        self.id = id
        self.code = code
        self.name = name
        self.description = description
        self.permissions = permissions
        self.isSystem = isSystem
        self.$organization.id = organizationID
    }
}

// MARK: - DTO

extension Role {
    func toDTO() throws -> RoleDTO {
        try RoleDTO(
            id: requireID(),
            name: name,
            permissions: permissions,
            isSystem: isSystem
        )
    }
}
