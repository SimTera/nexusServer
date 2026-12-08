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
