import XCTest
@testable import WakaTime

// The browser-extension check sent [settings] api_key to api.wakatime.com in the URL even when the
// config points at another server (WAKA-13).
final class UserAgentsRequestTests: XCTestCase {
    func testUsesConfiguredApiUrl() throws {
        let request = try XCTUnwrap(Dependencies.userAgentsRequest(apiUrl: "http://100.64.0.1:3010/api/v1/", apiKey: "secret"))

        XCTAssertEqual(request.url?.absoluteString, "http://100.64.0.1:3010/api/v1/users/current/user_agents")
    }

    func testFallsBackToWakaTimeWithoutApiUrl() throws {
        for apiUrl in [nil, "", "  "] as [String?] {
            let request = try XCTUnwrap(Dependencies.userAgentsRequest(apiUrl: apiUrl, apiKey: "secret"))

            XCTAssertEqual(request.url?.absoluteString, "https://api.wakatime.com/api/v1/users/current/user_agents")
        }
    }

    func testSendsKeyInHeaderNotUrl() throws {
        let request = try XCTUnwrap(Dependencies.userAgentsRequest(apiUrl: nil, apiKey: "secret"))

        XCTAssertFalse(request.url?.absoluteString.contains("secret") ?? true)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Basic " + Data("secret".utf8).base64EncodedString())
    }
}
