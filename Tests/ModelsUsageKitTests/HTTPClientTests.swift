import Foundation
import Testing
@testable import ModelsUsageKit

@Suite struct HTTPClientTests {
    private let os = OperatingSystemVersion(
        majorVersion: 27, minorVersion: 0, patchVersion: 1)

    @Test func userAgentHasNoSpacesInProductToken() {
        let ua = URLSessionHTTPClient.userAgent(
            version: "0.3.3", build: "15", osVersion: os)
        #expect(ua == "ModelsUsage/0.3.3 (build 15; macOS 27.0.1)")
        #expect(!ua.contains("%20"))
    }

    @Test func userAgentFallsBackWhenUnbundled() {
        // `swift run` / tests: no Info.plist version keys.
        let ua = URLSessionHTTPClient.userAgent(
            version: nil, build: nil, osVersion: os)
        #expect(ua == "ModelsUsage/dev (macOS 27.0.1)")
    }

    @Test func recordingClientRecordsRequests() async throws {
        let client = RecordingHTTPClient(returning: Data("ok".utf8))
        let url = URL(string: "https://example.test/api/usage")!
        let (data, status) = try await client.get(
            url: url, headers: ["Authorization": "Bearer x"])
        #expect(status == 200)
        #expect(data == Data("ok".utf8))
        #expect(client.requests == [
            .init(url: url, headers: ["Authorization": "Bearer x"])
        ])
    }
}
