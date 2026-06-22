import Foundation

/// Minimal async HTTP GET abstraction. Mirrors the protocol+production+
/// mock pattern MacSpoonsTweaks uses for `LuaRunner` / `GitRunner`, so
/// `KixSource` can be exercised with canned responses in tests.
public protocol HTTPClient: Sendable {
    /// Perform a GET. Throws only for transport-level failures (no
    /// connection, timeout, cancellation); HTTP error *statuses* are
    /// returned in the response for the caller to interpret.
    func get(
        url: URL,
        headers: [String: String],
        timeout: TimeInterval
    ) async throws -> (data: Data, status: Int)
}

public extension HTTPClient {
    func get(url: URL, headers: [String: String] = [:]) async throws
    -> (data: Data, status: Int) {
        try await get(url: url, headers: headers, timeout: 10)
    }
}

/// Production client backed by `URLSession`.
public struct URLSessionHTTPClient: HTTPClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func get(
        url: URL,
        headers: [String: String],
        timeout: TimeInterval
    ) async throws -> (data: Data, status: Int) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (data, status)
    }
}

/// Test double: records requested URLs/headers and returns a canned
/// response (or throws a canned transport error).
public final class RecordingHTTPClient: HTTPClient, @unchecked Sendable {
    public struct Request: Sendable, Equatable {
        public let url: URL
        public let headers: [String: String]
    }

    private let lock = NSLock()
    private var _requests: [Request] = []
    private let data: Data
    private let status: Int
    private let error: (any Error)?

    public init(returning data: Data, status: Int = 200) {
        self.data = data
        self.status = status
        self.error = nil
    }

    public init(failing error: any Error) {
        self.data = Data()
        self.status = 0
        self.error = error
    }

    public var requests: [Request] {
        lock.lock(); defer { lock.unlock() }
        return _requests
    }

    public func get(
        url: URL,
        headers: [String: String],
        timeout: TimeInterval
    ) async throws -> (data: Data, status: Int) {
        record(Request(url: url, headers: headers))
        if let error { throw error }
        return (data, status)
    }

    private func record(_ request: Request) {
        lock.lock(); defer { lock.unlock() }
        _requests.append(request)
    }
}
