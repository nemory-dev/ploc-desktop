import Foundation

/// JSONDecoder accepts duplicate keys. ACL files reject them, including equivalent escaped keys.
enum StrictJSONKeys {
    static func validate(_ data: Data) throws {
        var reader = Reader(bytes: Array(data))
        try reader.value(depth: 0); reader.space()
        guard reader.index == reader.bytes.count else { throw PairingError.storage }
    }
    private struct Reader {
        let bytes: [UInt8]
        var index = 0
        mutating func space() { while index < bytes.count && [9, 10, 13, 32].contains(bytes[index]) { index += 1 } }
        mutating func take(_ byte: UInt8) throws {
            space(); guard index < bytes.count, bytes[index] == byte else { throw PairingError.storage }; index += 1
        }
        mutating func string() throws -> String {
            space(); let start = index
            try take(34)
            while index < bytes.count {
                let byte = bytes[index]; index += 1
                if byte == 92 {
                    guard index < bytes.count else { throw PairingError.storage }; index += 1
                } else if byte == 34 {
                    return try JSONDecoder().decode(String.self, from: Data(bytes[start..<index]))
                }
            }
            throw PairingError.storage
        }
        mutating func value(depth: Int) throws {
            space(); guard depth < 32, index < bytes.count else { throw PairingError.storage }
            switch bytes[index] {
            case 123:
                index += 1; space(); var keys: Set<String> = []
                if index < bytes.count, bytes[index] == 125 { index += 1; return }
                while true {
                    guard keys.insert(try string()).inserted else { throw PairingError.storage }
                    try take(58); try value(depth: depth + 1); space()
                    guard index < bytes.count else { throw PairingError.storage }
                    if bytes[index] == 125 { index += 1; return }
                    try take(44)
                }
            case 91:
                index += 1; space()
                if index < bytes.count, bytes[index] == 93 { index += 1; return }
                while true {
                    try value(depth: depth + 1); space()
                    guard index < bytes.count else { throw PairingError.storage }
                    if bytes[index] == 93 { index += 1; return }
                    try take(44)
                }
            case 34: _ = try string()
            default:
                let start = index
                while index < bytes.count && ![9, 10, 13, 32, 44, 93, 125].contains(bytes[index]) { index += 1 }
                guard index > start else { throw PairingError.storage }
                _ = try JSONSerialization.jsonObject(with: Data(bytes[start..<index]), options: .fragmentsAllowed)
            }
        }
    }
}
