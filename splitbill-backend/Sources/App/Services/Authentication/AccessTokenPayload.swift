import JWT

struct AccessTokenPayload: JWTPayload {
    enum CodingKeys: String, CodingKey {
        case subject = "sub"
        case expiration = "exp"
        case issuedAt = "iat"
        case tokenType = "typ"
    }

    let subject: SubjectClaim
    let expiration: ExpirationClaim
    let issuedAt: IssuedAtClaim
    let tokenType: IDClaim

    func verify(using _: some JWTAlgorithm) async throws {
        try expiration.verifyNotExpired()
        guard tokenType.value == "access" else {
            throw JWTError.claimVerificationFailure(failedClaim: tokenType, reason: "wrong token type")
        }
    }
}
