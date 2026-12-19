import XCTest
@testable import AgentsKit

final class SmokeTests: XCTestCase {
    func test_version() {
        XCTAssertEqual(AgentsKit.version, "0.1.0")
    }
}
