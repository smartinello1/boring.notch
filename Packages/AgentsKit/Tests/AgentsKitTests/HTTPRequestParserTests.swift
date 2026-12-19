import XCTest
@testable import AgentsKit

final class HTTPRequestParserTests: XCTestCase {
    let body = #"{"session_id":"s1"}"#

    var fullPost: Data {
        Data("POST /claude HTTP/1.1\r\nHost: 127.0.0.1:47474\r\nContent-Type: application/json\r\nX-Git-Remote: git@github.com:o/r.git\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)".utf8)
    }

    func test_fullPost_complete() {
        guard case let .complete(req, consumed) = HTTPRequestParser.parse(fullPost) else { return XCTFail() }
        XCTAssertEqual(req.method, "POST")
        XCTAssertEqual(req.path, "/claude")
        XCTAssertEqual(req.body, Data(body.utf8))
        XCTAssertEqual(req.headers["x-git-remote"], "git@github.com:o/r.git")
        XCTAssertEqual(consumed, fullPost.count)
    }

    func test_cutInHeaders_incomplete() {
        XCTAssertEqual(HTTPRequestParser.parse(fullPost.prefix(30)), .incomplete)
    }

    func test_cutInBody_incomplete() {
        XCTAssertEqual(HTTPRequestParser.parse(fullPost.dropLast(5)), .incomplete)
    }

    func test_getWithoutBody_complete() {
        let d = Data("GET /health HTTP/1.1\r\nHost: x\r\n\r\n".utf8)
        guard case let .complete(req, _) = HTTPRequestParser.parse(d) else { return XCTFail() }
        XCTAssertEqual(req.method, "GET")
        XCTAssertEqual(req.path, "/health")
        XCTAssertTrue(req.body.isEmpty)
    }

    func test_malformedRequestLine_invalid() {
        XCTAssertEqual(HTTPRequestParser.parse(Data("HELLO\r\n\r\n".utf8)), .invalid)
    }

    func test_bodyTooLarge_invalid() {
        let d = Data("POST /claude HTTP/1.1\r\nContent-Length: 2000000\r\n\r\n".utf8)
        XCTAssertEqual(HTTPRequestParser.parse(d), .invalid)
    }

    func test_badContentLength_invalid() {
        XCTAssertEqual(HTTPRequestParser.parse(Data("POST /c HTTP/1.1\r\nContent-Length: abc\r\n\r\n".utf8)), .invalid)
    }

    func test_chunked_invalid() {
        XCTAssertEqual(HTTPRequestParser.parse(Data("POST /c HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n".utf8)), .invalid)
    }

    func test_headerNamesCaseInsensitive() {
        let d = Data("POST /c HTTP/1.1\r\ncontent-length: 2\r\nX-GIT-REMOTE: r\r\n\r\nok".utf8)
        guard case let .complete(req, _) = HTTPRequestParser.parse(d) else { return XCTFail() }
        XCTAssertEqual(req.headers["x-git-remote"], "r")
        XCTAssertEqual(req.body, Data("ok".utf8))
    }

    func test_queryStringStripped() {
        let d = Data("GET /health?x=1 HTTP/1.1\r\n\r\n".utf8)
        guard case let .complete(req, _) = HTTPRequestParser.parse(d) else { return XCTFail() }
        XCTAssertEqual(req.path, "/health")
    }
}
