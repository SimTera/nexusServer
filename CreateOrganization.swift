//
//  CreateOrganization.swift
//  nexusServer
//
//  Created by Victor Munera on 27/11/2026.
//

import Fluent

struct CreateOrganization: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("organizations")
            .id()
            .field("name", .string, .required)
            .field("owner_id", .uuid)
            .field("is_active", .bool, .required)
            .field("created_at", .datetime)
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("organizations").delete()
    }
}
