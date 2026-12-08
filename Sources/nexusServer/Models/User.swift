//
//  User.swift
//  nexusServer
//
//  Created by Victor Munera on 01/11/2026.
//

import Fluent
import Foundation
import NexusShared

final class User: Model, @unchecked Sendable {
    static let schema = "users"
    
    @ID(key: .id)
    var id: UUID?
    
    @Parent(key: "organization_id")
    var organization: Organization
    
    @Field(key: "name")
    var name: String
    
    @Field(key: "email")
    var email: String
    
    @Field(key: "password_hash")
    var passwordHash: String
    
    @Parent(key: "role_id")
    var role: Role
    
    @Field(key: "is_active")
    var isActive: Bool
    
    @Field(key: "must_change_password")
    var mustChangePassword: Bool
    
    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?
    
    init() {  }
    
    init(id: UUID? = nil, organizationID: UUID, name: String, email: String, passwordHash: String, roleID: UUID, isActive: Bool = true, mustChangePassword: Bool = true) {
        self.id = id
        self.$organization.id = organizationID
        self.name = name
        self.email = email
        self.passwordHash = passwordHash
        self.$role.id = roleID
        self.isActive = isActive
        self.mustChangePassword = mustChangePassword
    }
}

// MARK: - DTO

extension User {
    func toDTO() throws -> UserDTO {
        try UserDTO(
            id: requireID(),
            name: name,
            email: email,
            roleID: $role.id,
            isActive: isActive,
            mustChangePassword: mustChangePassword,
            createdAt: createdAt ?? Date()
        )
    }
}
