//
//  JWTPayload.swift
//  nexusServer
//
//  Created by Victor Munera on 08/12/2026.
//

import JWT
import Vapor
import Foundation

/// Payload del token JWT
struct NexusJWTPayload: JWTPayload {
    
    /// ID del usuario
    var userID: UUID
    
    /// ID de la organización
    var organizationID: UUID
    
    /// Código del rol ("admin", "technician", "operator")
    var roleCode: String
    
    /// Fecha de expiración del token
    var expiration: ExpirationClaim
    
    func verify(using key: some JWTAlgorithm) async throws {
        try expiration.verifyNotExpired()
    }
}
// MARK: - Storage Key

extension NexusJWTPayload {
    struct PayloadStorageKey: StorageKey {
        typealias Value = NexusJWTPayload
    }
}

