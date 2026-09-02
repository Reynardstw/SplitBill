import Foundation

struct AuthConfiguration: Sendable {
    let accessTokenTTL: TimeInterval
    let refreshTokenTTL: TimeInterval

    static func fromEnvironment() -> Self {
        let accessSeconds = ProcessInfo.processInfo.environment["ACCESS_TOKEN_TTL_SECONDS"]
            .flatMap(TimeInterval.init) ?? 900
        let refreshSeconds = ProcessInfo.processInfo.environment["REFRESH_TOKEN_TTL_SECONDS"]
            .flatMap(TimeInterval.init) ?? 2_592_000
        return .init(accessTokenTTL: accessSeconds, refreshTokenTTL: refreshSeconds)
    }
}
