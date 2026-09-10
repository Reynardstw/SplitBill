import Foundation

extension Notification.Name {
    static let apiClientSessionExpired = Notification.Name("APIClientSessionExpired")
}

actor APIClient {
    private let baseURL: URL
    private let session: URLSession
    private let tokenStore: any TokenStore
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(baseURL: URL, session: URLSession = .shared, tokenStore: any TokenStore) {
        self.baseURL = baseURL
        self.session = session
        self.tokenStore = tokenStore
        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601
    }

    func send<Response: Decodable & Sendable, Body: Encodable & Sendable>(
        _ method: String,
        path: String,
        body: Body?,
        authorized: Bool
    ) async throws -> Response {
        let credentials = authorized ? try await validCredentials() : nil
        do {
            return try await perform(method, path: path, body: body, accessToken: credentials?.accessToken)
        } catch let error as APIError where authorized && error.statusCode == 401 {
            let refreshed = try await refresh(using: credentials)
            return try await perform(method, path: path, body: body, accessToken: refreshed.accessToken)
        }
    }

    func send<Response: Decodable & Sendable>(
        _ method: String,
        path: String,
        authorized: Bool
    ) async throws -> Response {
        try await send(method, path: path, body: Optional<String>.none, authorized: authorized)
    }

    func sendWithoutBody<Response: Decodable & Sendable>(
        _ method: String,
        path: String,
        authorized: Bool
    ) async throws -> Response {
        try await send(method, path: path, body: Optional<String>.none, authorized: authorized)
    }

    func sendWithoutResponse<Body: Encodable & Sendable>(
        _ method: String,
        path: String,
        body: Body?,
        authorized: Bool
    ) async throws {
        let credentials = authorized ? try await validCredentials() : nil
        do {
            _ = try await performData(method, path: path, body: body, accessToken: credentials?.accessToken)
        } catch let error as APIError where authorized && error.statusCode == 401 {
            let refreshed = try await refresh(using: credentials)
            _ = try await performData(method, path: path, body: body, accessToken: refreshed.accessToken)
        }
    }

    func sendNoContent(_ method: String, path: String, authorized: Bool) async throws {
        try await sendWithoutResponse(method, path: path, body: Optional<String>.none, authorized: authorized)
    }

    func absoluteURL(path: String) -> URL? {
        URL(string: path, relativeTo: baseURL)?.absoluteURL
    }

    func save(response: AuthResponse) async throws {
        try await tokenStore.save(.init(response: response))
    }

    func clearCredentials() async throws {
        try await tokenStore.clear()
    }

    func storedCredentials() async throws -> AuthCredentials? {
        try await tokenStore.load()
    }

    private func validCredentials() async throws -> AuthCredentials {
        guard let credentials = try await tokenStore.load(), credentials.refreshTokenExpiresAt > Date() else {
            notifySessionExpired()
            throw APIError(statusCode: 401, code: "session_expired", message: "Session expired.")
        }
        if credentials.accessTokenExpiresAt > Date().addingTimeInterval(30) {
            return credentials
        }
        return try await refresh(using: credentials)
    }

    private func refresh(using credentials: AuthCredentials?) async throws -> AuthCredentials {
        guard let credentials, credentials.refreshTokenExpiresAt > Date() else {
            try await tokenStore.clear()
            notifySessionExpired()
            throw APIError(statusCode: 401, code: "session_expired", message: "Session expired.")
        }
        do {
            let response: AuthResponse = try await perform(
                "POST",
                path: "auth/refresh",
                body: RefreshRequest(refreshToken: credentials.refreshToken),
                accessToken: nil
            )
            let refreshed = AuthCredentials(response: response)
            try await tokenStore.save(refreshed)
            return refreshed
        } catch {
            try await tokenStore.clear()
            notifySessionExpired()
            throw error
        }
    }

    private func notifySessionExpired() {
        NotificationCenter.default.post(name: .apiClientSessionExpired, object: nil)
    }

    private func perform<Response: Decodable & Sendable, Body: Encodable & Sendable>(
        _ method: String,
        path: String,
        body: Body?,
        accessToken: String?
    ) async throws -> Response {
        let data = try await performData(method, path: path, body: body, accessToken: accessToken)
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw APIError.invalidResponse
        }
    }

    private func performData<Body: Encodable & Sendable>(
        _ method: String,
        path: String,
        body: Body?,
        accessToken: String?
    ) async throws -> Data {
        guard let endpoint = URL(string: path, relativeTo: baseURL)?.absoluteURL else {
            throw APIError.invalidResponse
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = try encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let accessToken {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if let envelope = try? decoder.decode(APIErrorEnvelope.self, from: data) {
                throw APIError(statusCode: http.statusCode, code: envelope.error.code, message: envelope.error.message)
            }
            throw APIError(statusCode: http.statusCode, code: "request_failed", message: "Request failed.")
        }
        return data
    }
}
