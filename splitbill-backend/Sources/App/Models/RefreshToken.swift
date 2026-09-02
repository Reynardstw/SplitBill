import Fluent
import Foundation

final class RefreshToken: Model, @unchecked Sendable {
    static let schema = "refresh_tokens"

    @ID(key: .id) var id: UUID?
    @Parent(key: "user_id") var user: User
    @Field(key: "token_hash") var tokenHash: String
    @Field(key: "family_id") var familyID: UUID
    @OptionalField(key: "replaced_by_id") var replacedByID: UUID?
    @OptionalField(key: "revoked_at") var revokedAt: Date?
    @Field(key: "expires_at") var expiresAt: Date
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(
        id: UUID? = nil,
        userID: UUID,
        tokenHash: String,
        familyID: UUID,
        expiresAt: Date
    ) {
        self.id = id
        self.$user.id = userID
        self.tokenHash = tokenHash
        self.familyID = familyID
        self.expiresAt = expiresAt
    }
}
