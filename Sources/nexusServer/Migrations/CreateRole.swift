//
//  CreateRole.swift
//  nexusServer
//
//  Created by Victor Munera on 27/11/2026.
//

import Fluent
import NexusShared

struct CreateRole: AsyncMigration {
    func prepare(on database: any Database) async throws {
        // 1. Crear la tabla
        try await database.schema("roles")
            .id()
            .field("code", .string, .required)
            .field("name", .string, .required)
            .field("description", .string, .required)
            .field("permissions", .array(of: .string), .required)   // Array de strings JSON
            .field("is_system", .bool, .required)
            .field("organization_id", .uuid)                        // NULL = rol del sistema
            .field("created_at", .datetime)
            .unique(on: "code", "organization_id")                  // Combinación única
            .foreignKey("organization_id", references: "organizations", "id", onDelete: .cascade)
            .create()
        
        // 2. Insertar los 3 roles del SISTEMA (is_system = true)
        let adminRole = Role(
            code: "admin",
            name: "Administrador",
            description: "Acceso completo dentro de su organización. Gestiona usuarios, configuración y todos los recursos.",
            permissions: .adminRole,
            isSystem: true,
            organizationID: nil  // NULL = disponible para todas las orgs
        )
        
        let technicianRole = Role(
            code: "technician",
            name: "Técnico",
            description: "Puede crear y modificar tareas. Acceso de lectura a usuarios y organización.",
            permissions: .technicianRole,
            isSystem: true,
            organizationID: nil
        )
        
        let operatorRole = Role(
            code: "operator",
            name: "Operador",
            description: "Puede actualizar estado de tareas. Acceso limitado de solo lectura.",
            permissions: .operatorRole,
            isSystem: true,
            organizationID: nil
        )
        
        try await adminRole.save(on: database)
        try await technicianRole.save(on: database)
        try await operatorRole.save(on: database)
    }

    func revert(on database: any Database) async throws {
        try await database.schema("roles").delete()
    }
}
