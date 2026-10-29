import Foundation

/// One bounded HTTP/1.1 POST per TLS connection. No chunking, redirects or pipelining.
public struct HTTPMessage {
    public let path: String
    public let body: Data
    public static func parse(_ data: Data) throws -> HTTPMessage? {
        guard data.count <= 108_192 else { throw PairingError.capacity }
        guard let boundary = data.range(of: Data("\r\n\r\n".utf8)) else {
            guard data.count <= 8192 else { throw PairingError.capacity }; return nil
        }
        guard boundary.lowerBound <= 8192, let text = String(data: data[..<boundary.lowerBound], encoding: .utf8) else { throw PairingError.malformed }
        let lines = text.components(separatedBy: "\r\n")
        guard let first = lines.first else { throw PairingError.malformed }
        let words = first.split(separator: " ")
        guard words.count == 3, words[0] == "POST", words[2] == "HTTP/1.1",
              ["/v1/challenge", "/v1/request"].contains(String(words[1])) else { throw PairingError.malformed }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { throw PairingError.malformed }
            let name = line[..<colon].lowercased()
            guard !name.isEmpty, headers[name] == nil else { throw PairingError.malformed }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil, headers["expect"] == nil,
              let lengthText = headers["content-length"], lengthText.allSatisfy(\.isNumber),
              let length = Int(lengthText), length <= 100_000 else { throw PairingError.malformed }
        let body = Data(data[boundary.upperBound...])
        if body.count < length { return nil }
        guard body.count == length else { throw PairingError.malformed }
        return HTTPMessage(path: String(words[1]), body: body)
    }
}
