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
    private let userAgent: String

    public init(
        session: URLSession = .shared,
        userAgent: String = URLSessionHTTPClient.defaultUserAgent()
    ) {
        self.session = session
        self.userAgent = userAgent
    }

    /// Explicit `User-Agent`. Without one, CFNetwork builds it from
    /// `CFBundleName` percent-encoded ("Models%20Usage/15 CFNetwork/…"),
    /// which reads badly in server logs. This gives e.g.
    /// "ModelsUsage/0.3.3 (build 15; macOS 27.0.0)".
    public static func defaultUserAgent(
        bundle: Bundle = .main,
        osVersion: OperatingSystemVersion =
            ProcessInfo.processInfo.operatingSystemVersion
    ) -> String {
        userAgent(
            version: bundle.object(
                forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            build: bundle.object(
                forInfoDictionaryKey: "CFBundleVersion") as? String,
            osVersion: osVersion)
    }

    static func userAgent(
        version: String?, build: String?, osVersion: OperatingSystemVersion
    ) -> String {
        let os = "macOS \(osVersion.majorVersion).\(osVersion.minorVersion)"
            + ".\(osVersion.patchVersion)"
        var details = [os]
        if let build, !build.isEmpty { details.insert("build \(build)", at: 0) }
        let v = (version?.isEmpty == false) ? version! : "dev"
        return "ModelsUsage/\(v) (\(details.joined(separator: "; ")))"
    }

    public func get(
        url: URL,
        headers: [String: String],
        timeout: TimeInterval
    ) async throws -> (data: Data, status: Int) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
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
