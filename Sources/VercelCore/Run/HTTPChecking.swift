import Foundation

/// What an address answered when it was asked from outside: its status code, the first of its words, the server it
/// names. `error` is why nothing answered.
public struct HTTPAnswer: Sendable, Equatable {
    public var status: Int?
    public var body: String
    public var server: String?
    public var error: String?

    public init(status: Int? = nil, body: String = "", server: String? = nil, error: String? = nil) {
        self.status = status; self.body = body; self.server = server; self.error = error
    }
}

/// Asks an address once. The door every live check goes through, so tests answer with recorded pages.
public protocol HTTPChecking: Sendable {
    func get(_ url: URL, seconds: Double) async -> HTTPAnswer
}

/// The real check: one GET in a session that keeps nothing (no cookies, no cache, no credentials), so a deployment is
/// seen as a visitor sees it. The body is read up to 16 KB.
public struct URLSessionChecker: HTTPChecking {
    public init() {}

    public func get(_ url: URL, seconds: Double) async -> HTTPAnswer {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = seconds
        configuration.timeoutIntervalForResource = seconds
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.setValue("VercelAgent/1 (+https://github.com/rao-craft/VercelAgent)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            return HTTPAnswer(status: http?.statusCode, body: String(decoding: data.prefix(16_384), as: UTF8.self),
                              server: http?.value(forHTTPHeaderField: "Server"))
        } catch {
            return HTTPAnswer(error: error.localizedDescription)
        }
    }
}
