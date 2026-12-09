import Fluent
import Vapor

func routes(_ app: Application) throws {
    // Rutas públicas
    app.get { req async throws in
        try await req.view.render("index", ["title": "Hello Vapor!"])
    }

    app.get("hello") { req async -> String in
        "Hello, world!"
    }

    // Auth — público (register, login)
    try app.register(collection: AuthController())

    // Rutas protegidas con JWT
    let protected = app.grouped(JWTMiddleware())
    try protected.register(collection: UserController())
    try protected.register(collection: OrganizationController())
    try protected.register(collection: RoleController())

    // Todo (ejemplo, eliminar después)
    try app.register(collection: TodoController())
}
