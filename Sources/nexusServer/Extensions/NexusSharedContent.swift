//
//  NexusSharedContent.swift
//  nexusServer
//
//  Created by Victor Munera on 08/12/2026.
//

import Vapor
import NexusShared

// Estos wrappers permiten usar los tipos de NexusShared directamente
// en Vapor sin conformances retroactivas problemáticas en Swift 6

extension CreateOrganizationRequest: @retroactive Content {}
extension LoginRequest: @retroactive Content {}
extension AuthResponse: @retroactive Content {}
extension RefreshResponse: @retroactive Content {}
extension CreateUserRequest: @retroactive Content {}
extension UpdateUserRequest: @retroactive Content {}
extension UserDTO: @retroactive Content {}
extension OrganizationDTO: @retroactive Content {}
extension UpdateOrganizationRequest: @retroactive Content {}
extension RoleDTO: @retroactive Content {}
extension CreateRoleRequest: @retroactive Content {}
extension UpdateRoleRequest: @retroactive Content {}
extension ChangePasswordRequest: @retroactive Content {}

extension APIError: @retroactive AbortError {
    public var status: HTTPResponseStatus {
        HTTPResponseStatus(statusCode: code.httpStatusCode)
    }
    
    public var reason: String {
        message
    }
}
