import Fluent
import JWT
import Vapor

struct AccessTokenAuthenticator: AsyncBearerAuthenticator {
    func authenticate(bearer: BearerAuthorization, for request: Request) async throws {
        let payload = try await request.jwt.verify(bearer.token, as: AccessTokenPayload.self)
        guard let userID = UUID(uuidString: payload.subject.value),
              let user = try await User.find(userID, on: request.db)
        else {
            throw APIError.unauthorized
        }
        request.auth.login(user)
    }
}
