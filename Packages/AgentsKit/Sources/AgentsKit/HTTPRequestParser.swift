import Foundation

public struct HTTPRequest: Equatable, Sendable {
    public let method: String
    public let path: String
    /// Header names are lowercased.
    public let headers: [String: String]
    public let body: Data
}

public enum HTTPParseResult: Equatable, Sendable {
    case incomplete
    case complete(HTTPRequest, consumed: Int)
    case invalid
}

/// Just enough HTTP/1.1 to receive hook POSTs: Content-Length bodies, no chunked encoding.
public enum HTTPRequestParser {
    static let separator = Data("\r\n\r\n".utf8)

    public static func parse(_ buffer: Data, maxBodyBytes: Int = 1_048_576) -> HTTPParseResult {
        let buffer = Data(buffer)  // normalize slice indices to 0
        guard let sepRange = buffer.range(of: separator) else {
            return buffer.count > 16_384 ? .invalid : .incomplete
        }
        guard let head = String(data: buffer[..<sepRange.lowerBound], encoding: .utf8) else { return .invalid }
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count == 3, requestLine[2].hasPrefix("HTTP/1.") else { return .invalid }

        var headers: [String: String] = [:]
        for line in lines where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { return .invalid }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }
        if headers["transfer-encoding"]?.lowercased().contains("chunked") == true { return .invalid }

        var length = 0
        if let raw = headers["content-length"] {
            guard let n = Int(raw), n >= 0 else { return .invalid }
            length = n
        }
        guard length <= maxBodyBytes else { return .invalid }

        let bodyStart = sepRange.upperBound
        guard buffer.count - bodyStart >= length else { return .incomplete }
        let body = buffer[bodyStart..<(bodyStart + length)]
        let path = String(requestLine[1].split(separator: "?", maxSplits: 1).first ?? "")
        return .complete(
            HTTPRequest(method: String(requestLine[0]), path: path, headers: headers, body: Data(body)),
            consumed: bodyStart + length)
    }
}
