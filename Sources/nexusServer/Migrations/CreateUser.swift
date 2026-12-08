//
//  CreateUser.swift
//  nexusServer
//
//  Created by Victor Munera on 27/11/2026.
//

import Fluent

struct CreateUser: AsyncMigration {
    // CREA la tabla users
    func prepare(on database: any Database) async throws {
        try await database.schema("users")
            .id()                                                       // id UUID PRIMARY KEY
            .field("organization_id", .uuid, .required)                 // organization_id UUID NOT NULL
            .field("name", .string, .required)                          // name VARCHAR NOT NULL
            .field("email", .string, .required)                         // email VARCHAR NOT NULL
            .field("password_hash", .string, .required)                 // password_hash VARCHAR NOT NULL
            .field("role_id", .uuid, .required)                         // role_id UUID NOT NULL
            .field("is_active", .bool, .required)                       // is_active BOOLEAN NOT NULL
            .field("must_change_password", .bool, .required)            // must_change_password BOOLEAN NOT NULL
            .field("created_at", .datetime)                             // created_at TIMESTAMP
            .unique(on: "email")                                        // UNIQUE INDEX en email
            .foreignKey("organization_id", references: "organizations", "id", onDelete: .cascade)
            .foreignKey("role_id", references: "roles", "id", onDelete: .restrict)
            .create()
    }

    // ELIMINA la tabla (rollback)
    func revert(on database: any Database) async throws {
        try await database.schema("users").delete()
    }
}
