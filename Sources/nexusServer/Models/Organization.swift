//
//  Organization.swift
//  nexusServer
//
//  Created by Victor Munera on 01/11/2026.
//

import Fluent
import Foundation
import NexusShared

final class Organization: Model, @unchecked Sendable {
    static let schema = "organizations"
    
    @ID(key: .id)
    var id: UUID?
    
    @Field(key: "name")
    var name: String
    
    @OptionalParent(key: "owner_id")
    var owner: User?
    
    @Field(key: "is_active")
    var active: Bool
    
    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?
    
    // Required empty initializer
    init() { }
    
    // Convenience initializer
    init(id: UUID? = nil, name: String, ownerID: UUID? = nil, active: Bool = true) {
        self.id = id
        self.name = name
        self.$owner.id = ownerID
        self.active = active
    }
}

// MARK: - DTO

extension Organization {
    func toDTO() throws -> OrganizationDTO {
        try OrganizationDTO(
            id: requireID(),
            name: name,
            createdAt: createdAt ?? Date()
        )
    }
}
