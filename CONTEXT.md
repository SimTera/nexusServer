# Nexus Project — Contexto del Proyecto

## Descripción
Nexus es una aplicación para gestión de organizaciones, usuarios y roles. Permite a empresas registrarse, gestionar sus usuarios y asignarles roles con permisos específicos.

## Arquitectura
El proyecto está dividido en tres partes:
1. **nexusServer** — Backend en Vapor (Swift) — este proyecto
2. **NexusShared** — Librería SPM compartida entre servidor y app
3. **NexusApp** — App iOS/macOS (pendiente de desarrollar)

---

## NexusShared
Paquete SPM local en `/Users/terinami/Developer/Proyects/Swift/NexusShared`

### DTOs
- `OrganizationDTO` — id, name, createdAt
- `UserDTO` — id, name, email, roleID, isActive, mustChangePassword, createdAt
- `RoleDTO` — id, name, permissions, isSystem

### Permisos
- `Permission` (enum) — `organization.manage`, `users.view`, `users.manage`, `roles.manage`
- `Permissions` (struct) — wrapper de `Set<Permission>` con decodificación tolerante hacia adelante
- Presets: `.adminRole` (todos), `.technicianRole` ([.usersView]), `.operatorRole` ([])

### Requests — Auth
- `CreateOrganizationRequest` — organizationName, adminName, adminEmail, adminPassword
- `LoginRequest` — email, password
- `RefreshRequest` — refreshToken
- `ChangePasswordRequest` — currentPassword, newPassword

### Requests — Users
- `CreateUserRequest` — name, email, roleID, temporaryPassword
- `UpdateUserRequest` — name?, roleID?, isActive?

### Requests — Roles
- `CreateRoleRequest` — name, permissions
- `UpdateRoleRequest` — name?, permissions?

### Requests — Organization
- `UpdateOrganizationRequest` — name?

### Responses
- `AuthResponse` — token, refreshToken, user (UserDTO)
- `RefreshResponse` — token, refreshToken

### Errores
- `APIError` — code (APIErrorCode), message
- `APIErrorCode` — validationFailed, invalidCredentials, tokenExpired, tokenInvalid, userInactive, passwordChangeRequired, forbidden, notFound, emailAlreadyInUse, roleNameAlreadyInUse, lastAdministrator, systemRoleProtected, roleInUse, internal

### Validación
- `Validation` — métodos estáticos para validar email, nombre, contraseña, etc.

---

## nexusServer
Backend en Vapor 4 + Fluent + PostgreSQL

### Stack
- Vapor 4.121.4
- Fluent + FluentPostgresDriver
- JWT 5.2.0
- NexusShared (local SPM)

### Base de datos
PostgreSQL corriendo en Docker:
```
docker run --name nexus-postgres \
  -e POSTGRES_USER=vapor_username \
  -e POSTGRES_PASSWORD=vapor_password \
  -e POSTGRES_DB=vapor_database \
  -p 5432:5432 \
  -d postgres
```

### Modelos
- `Organization` — id, name, owner (OptionalParent→User), isActive, createdAt
- `User` — id, organizationID, name, email, passwordHash, roleID, isActive, mustChangePassword, createdAt
- `Role` — id, code, name, description, permissions, isSystem, organizationID?, createdAt
- `RefreshToken` — id, token, userID, expiresAt, isRevoked, createdAt

### Migraciones (en orden)
1. `CreateOrganization`
2. `CreateRole` — incluye seed de 3 roles de sistema (admin, technician, operator)
3. `CreateUser`
4. `CreateRefreshToken`

### Roles de sistema (seeded)
| code | name | permissions |
|------|------|-------------|
| admin | Administrador | todos |
| technician | Técnico | users.view |
| operator | Operador | ninguno |

⚠️ **Pendiente revisar**: los permisos del técnico y operario no están bien definidos aún para el caso de uso final (crear modelos y manuales).

### Autenticación
- JWT con HMAC SHA256
- Access token: 1 hora
- Refresh token: 30 días (con rotation — se revoca al usarse)
- Middleware: `JWTMiddleware` — protege rutas, almacena payload en `req.jwtPayload`
- Payload: `NexusJWTPayload` — userID, organizationID, roleCode, expiration

### Endpoints

#### Auth (públicos)
- `POST /api/auth/register` → `AuthResponse`
- `POST /api/auth/login` → `AuthResponse`
- `POST /api/auth/refresh` → `RefreshResponse`

#### Auth (protegidos con JWT)
- `POST /api/auth/change-password` → `AuthResponse`
- `POST /api/auth/logout` → 204

#### Users (protegidos)
- `GET /api/users` → `[UserDTO]` — requiere `users.view`
- `POST /api/users` → `UserDTO` — requiere `users.manage`
- `GET /api/users/:userID` → `UserDTO` — requiere `users.view`
- `PUT /api/users/:userID` → `UserDTO` — requiere `users.manage`
- `DELETE /api/users/:userID` → 204 — requiere `users.manage`

#### Organization (protegidos)
- `GET /api/organization` → `OrganizationDTO`
- `PUT /api/organization` → `OrganizationDTO` — requiere `organization.manage`

#### Roles (protegidos)
- `GET /api/roles` → `[RoleDTO]` — devuelve roles de sistema + roles de la org
- `POST /api/roles` → `RoleDTO` — requiere `roles.manage`
- `PUT /api/roles/:roleID` → `RoleDTO` — requiere `roles.manage`
- `DELETE /api/roles/:roleID` → 204 — requiere `roles.manage`

### Reglas de negocio importantes
- Un usuario solo puede ver/modificar datos de su propia organización
- Los roles de sistema (`isSystem = true`) no se pueden modificar ni eliminar
- Un rol no se puede eliminar si tiene usuarios asignados
- Un usuario no puede desactivarse ni eliminarse a sí mismo
- Al cambiar contraseña se revocan todos los refresh tokens
- Al hacer logout se revocan todos los refresh tokens

### Estructura de carpetas
```
Sources/nexusServer/
├── Controllers/
│   ├── AuthController.swift
│   ├── UserController.swift
│   ├── OrganizationController.swift
│   └── RoleController.swift
├── Extensions/
│   └── NexusSharedContent.swift  ← conformances Content de Vapor
├── Middleware/
│   └── JWTMiddleware.swift
├── Migrations/
│   ├── CreateOrganization.swift
│   ├── CreateRole.swift
│   ├── CreateUser.swift
│   └── CreateRefreshToken.swift
├── Models/
│   ├── Organization.swift
│   ├── Role.swift
│   ├── User.swift
│   └── RefreshToken.swift
├── configure.swift
├── routes.swift
├── entrypoint.swift
└── JWTPayload.swift
```

---

## Pendiente
- [ ] Revisar permisos de roles del sistema (técnico y operario) cuando se definan los modelos y manuales
- [ ] Implementar modelos y manuales (Entregable 2)
- [ ] Tests de los endpoints
- [ ] Configuración para producción (variables de entorno, SSL, etc.)
