//
//  Organization.swift
//  nexusServer
//
//  Created by Victor Munera on 01/11/2026.
//

import Fluent
import Foundation

final class Organization: Model, @unchecked Sendable {
    static let schema = "organizations"
    
    @ID(key: .id)
    var id: UUID?
    
    @Field(key: "name")
    var name: String
    
    @Parent(key: "owner_id")
    var owner: User
    
    @Field(key: "is_active")
    var active: Bool
    
//    @Timestamp(key: "created_at", on: .create)
//    var createdAt: Date?
//    
//    @Timestamp(key: "updated_at", on: .update)
//    var updatedAt: Date?
    
    // Required empty initializer
    init() { }
    
    // Convenience initializer
    init(id: UUID? = nil, name: String, owner: User, active: Bool) {
        self.id = id
        self.name = name
        self.owner = owner
        self.active = active
    }
    
    
    
    
    
}
