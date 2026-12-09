//
//  CreateRefreshToken.swift
//  nexusServer
//
//  Created by Victor Munera on 09/12/2026.
//

import Fluent

struct CreateRefreshToken: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("refresh_tokens")
            .id()
            .field("token", .string, .required)
            .field("user_id", .uuid, .required)
            .field("expires_at", .datetime, .required)
            .field("is_revoked", .bool, .required)
            .field("created_at", .datetime)
            .unique(on: "token")
            .foreignKey("user_id", references: "users", "id", onDelete: .cascade)
            .create()
    }
    
    func revert(on database: any Database) async throws {
        try await database.schema("refresh_tokens").delete()
    }
}
