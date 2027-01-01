//
//  Role+Visibility.swift
//  nexusServer
//
//  Created by Victor Munera on 01/01/2027.
//

import Foundation
import Fluent

// MARK: - Role Visibility

extension Role {

    /// Construye una consulta limitada a los roles visibles
    /// para la organización del usuario autenticado.
    ///
    /// Incluye los roles globales del sistema sin organización
    /// y los roles personalizados de la propia organización.
    ///
    /// La visibilidad de un rol no implica autorización
    /// para modificarlo, eliminarlo o asignarlo.
    static func visibleQuery(
        for actor: AuthenticatedUser,
        on database: any Database
    ) -> QueryBuilder<Role> {

        Role.query(on: database)
            .group(.or) { group in

                group.group(.and) { systemRoles in
                    systemRoles.filter(\.$isSystem == true)
                    systemRoles.filter(
                        \.$organization.$id == Optional<UUID>.none
                    )
                }

                group.group(.and) { organizationRoles in
                    organizationRoles.filter(\.$isSystem == false)
                    organizationRoles.filter(
                        \.$organization.$id == actor.organizationID
                    )
                }
            }
    }
}
