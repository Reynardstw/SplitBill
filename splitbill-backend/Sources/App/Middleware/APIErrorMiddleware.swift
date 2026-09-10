import Vapor

struct APIErrorMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        do {
            return try await next.respond(to: request)
        } catch let error as APIError {
            return try makeResponse(status: error.status, code: error.code, message: error.message)
        } catch let error as any AbortError {
            return try makeResponse(
                status: error.status,
                code: "request_failed",
                message: error.reason
            )
        } catch {
            request.logger.report(error: error)
            return try makeResponse(
                status: .internalServerError,
                code: "internal_error",
                message: "An internal error occurred."
            )
        }
    }

    private func makeResponse(status: HTTPResponseStatus, code: String, message: String) throws -> Response {
        let response = Response(status: status)
        try response.content.encode(APIErrorResponse(error: .init(code: code, message: message)))
        return response
    }
}
