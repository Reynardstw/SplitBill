import Fluent
import JWT
import SQLKit
import Vapor

struct AuthService: Sendable {
    private enum RefreshRotationResult: Sendable {
        case success(user: User, opaqueToken: String, refreshExpiry: Date)
        case invalid
    }

    private let configuration: AuthConfiguration

    init(configuration: AuthConfiguration) {
        self.configuration = configuration
    }

    func register(_ input: RegisterRequest, on request: Request) async throws -> AuthResponse {
        let email = normalize(email: input.email)
        let displayName = input.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard email.contains("@"), displayName.count >= 2, input.password.count >= 10 else {
            throw APIError(status: .badRequest, code: "invalid_registration", message: "Invalid registration data.")
        }
        guard try await User.query(on: request.db).filter(\.$email == email).first() == nil else {
            throw APIError(status: .conflict, code: "email_in_use", message: "Email is already in use.")
        }

        let passwordHash = try await request.password.async.hash(input.password).get()
        let user = User(email: email, displayName: displayName, passwordHash: passwordHash)
        try await request.db.transaction { database in
            try await user.save(on: database)
            let userID = try user.requireID()
            try await Participant(userID: userID, createdBy: userID).save(on: database)
        }
        return try await issueSession(for: user, familyID: UUID(), on: request)
    }

    func login(_ input: LoginRequest, on request: Request) async throws -> AuthResponse {
        let email = normalize(email: input.email)
        guard let user = try await User.query(on: request.db).filter(\.$email == email).first(),
              try await request.password.async.verify(input.password, created: user.passwordHash).get()
        else {
            throw APIError.invalidCredentials
        }
        return try await issueSession(for: user, familyID: UUID(), on: request)
    }

    func refresh(_ opaqueToken: String, on request: Request) async throws -> AuthResponse {
        let tokenHash = TokenHasher.hash(opaqueToken)
        let now = Date()
        let rotation = try await request.db.transaction { database -> RefreshRotationResult in
            guard let sql = database as? any SQLDatabase else {
                throw APIError(status: .internalServerError, code: "database_capability_missing", message: "Database does not support token rotation.")
            }
            try await sql.raw("SELECT pg_advisory_xact_lock(hashtextextended(\(bind: tokenHash), 0))").run()

            guard let current = try await RefreshToken.query(on: database)
                .filter(\.$tokenHash == tokenHash)
                .with(\.$user)
                .first()
            else {
                return .invalid
            }

            if current.revokedAt != nil {
                try await RefreshToken.query(on: database)
                    .filter(\.$familyID == current.familyID)
                    .filter(\.$revokedAt == (nil as Date?))
                    .set(\.$revokedAt, to: now)
                    .update()
                return .invalid
            }
            guard current.expiresAt > now else {
                current.revokedAt = now
                try await current.update(on: database)
                return .invalid
            }

            let replacementOpaqueToken = TokenHasher.makeOpaqueToken()
            let replacementExpiry = now.addingTimeInterval(configuration.refreshTokenTTL)
            let replacement = RefreshToken(
                userID: try current.user.requireID(),
                tokenHash: TokenHasher.hash(replacementOpaqueToken),
                familyID: current.familyID,
                expiresAt: replacementExpiry
            )
            try await replacement.save(on: database)
            current.revokedAt = now
            current.replacedByID = try replacement.requireID()
            try await current.update(on: database)
            return .success(user: current.user, opaqueToken: replacementOpaqueToken, refreshExpiry: replacementExpiry)
        }

        switch rotation {
        case let .success(user, replacementToken, refreshExpiry):
            return try await makeResponse(
                for: user,
                opaqueToken: replacementToken,
                refreshExpiry: refreshExpiry,
                issuedAt: now,
                on: request
            )
        case .invalid:
            throw APIError.invalidRefreshToken
        }
    }

    func logout(_ opaqueToken: String, userID: UUID, on database: any Database) async throws {
        let tokenHash = TokenHasher.hash(opaqueToken)
        guard let token = try await RefreshToken.query(on: database)
            .filter(\.$tokenHash == tokenHash)
            .filter(\.$user.$id == userID)
            .first()
        else {
            return
        }
        token.revokedAt = Date()
        try await token.update(on: database)
    }

    func logoutAll(userID: UUID, on database: any Database) async throws {
        try await RefreshToken.query(on: database)
            .filter(\.$user.$id == userID)
            .filter(\.$revokedAt == (nil as Date?))
            .set(\.$revokedAt, to: Date())
            .update()
    }

    private func issueSession(for user: User, familyID: UUID, on request: Request) async throws -> AuthResponse {
        let now = Date()
        let refreshExpiry = now.addingTimeInterval(configuration.refreshTokenTTL)
        let opaqueToken = TokenHasher.makeOpaqueToken()
        let userID = try user.requireID()
        let refresh = RefreshToken(
            userID: userID,
            tokenHash: TokenHasher.hash(opaqueToken),
            familyID: familyID,
            expiresAt: refreshExpiry
        )
        try await refresh.save(on: request.db)

        return try await makeResponse(
            for: user,
            opaqueToken: opaqueToken,
            refreshExpiry: refreshExpiry,
            issuedAt: now,
            on: request
        )
    }

    private func makeResponse(
        for user: User,
        opaqueToken: String,
        refreshExpiry: Date,
        issuedAt now: Date,
        on request: Request
    ) async throws -> AuthResponse {
        let accessExpiry = now.addingTimeInterval(configuration.accessTokenTTL)
        let userID = try user.requireID()
        let payload = AccessTokenPayload(
            subject: .init(value: userID.uuidString),
            expiration: .init(value: accessExpiry),
            issuedAt: .init(value: now),
            tokenType: .init(value: "access")
        )
        return try await AuthResponse(
            user: .init(user: user),
            accessToken: request.jwt.sign(payload),
            accessTokenExpiresAt: accessExpiry,
            refreshToken: opaqueToken,
            refreshTokenExpiresAt: refreshExpiry
        )
    }

    private func normalize(email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
