import XCTest
@testable import AgentsKit

final class DeviceFlowTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func parse(_ json: String) -> TokenPollResult {
        parseTokenResponse(Data(json.utf8), now: t0)
    }

    func test_decodeDeviceCode() throws {
        let json = #"{"device_code":"dc","user_code":"ABCD-1234","verification_uri":"https://github.com/login/device","expires_in":899,"interval":5}"#
        let c = try JSONDecoder().decode(DeviceCode.self, from: Data(json.utf8))
        XCTAssertEqual(c.user_code, "ABCD-1234")
        XCTAssertEqual(c.verification_uri.absoluteString, "https://github.com/login/device")
        XCTAssertEqual(c.interval, 5)
    }

    func test_success_withRefresh() {
        let r = parse(#"{"access_token":"ghu_x","expires_in":28800,"refresh_token":"ghr_y","refresh_token_expires_in":15897600,"token_type":"bearer","scope":""}"#)
        XCTAssertEqual(r, .success(GitHubTokens(accessToken: "ghu_x", refreshToken: "ghr_y",
                                                accessExpiresAt: t0.addingTimeInterval(28800),
                                                refreshExpiresAt: t0.addingTimeInterval(15897600))))
    }

    func test_success_classicToken() {
        XCTAssertEqual(parse(#"{"access_token":"gho_x","token_type":"bearer","scope":"repo"}"#),
                       .success(GitHubTokens(accessToken: "gho_x", refreshToken: nil, accessExpiresAt: nil, refreshExpiresAt: nil)))
    }

    func test_pending() {
        XCTAssertEqual(parse(#"{"error":"authorization_pending"}"#), .pending)
    }

    func test_slowDown_usesInterval_elsePlus5() {
        XCTAssertEqual(parse(#"{"error":"slow_down","interval":10}"#), .slowDown(newInterval: 10))
        XCTAssertEqual(parse(#"{"error":"slow_down"}"#), .slowDown(newInterval: nil))
    }

    func test_expired_denied_other() {
        XCTAssertEqual(parse(#"{"error":"expired_token"}"#), .expired)
        XCTAssertEqual(parse(#"{"error":"access_denied"}"#), .denied)
        XCTAssertEqual(parse(#"{"error":"incorrect_client_credentials","error_description":"bad"}"#), .failure("bad"))
        XCTAssertEqual(parse("not json"), .failure("Risposta non valida da GitHub"))
    }
}
