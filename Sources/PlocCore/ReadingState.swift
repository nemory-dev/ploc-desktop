import CSQLite
import Foundation

public struct ReadingState: Codable, Sendable, Equatable {
    public let snapshotID: String?
    public let eventID: String?
    public let query: String
    public let requestsOnly: Bool

    public init(snapshotID: String? = nil, eventID: String? = nil, query: String = "", requestsOnly: Bool = false) {
        self.snapshotID = snapshotID
        self.eventID = eventID
        self.query = query
        self.requestsOnly = requestsOnly
    }
}

extension SnapshotStore {
    public func readingState() throws -> ReadingState? {
        let database = try Database(directory: directory)
        let statement = try database.prepare("SELECT value FROM app_state WHERE key='reading_state'")
        defer { sqlite3_finalize(statement) }
        let code = sqlite3_step(statement)
        if code == SQLITE_DONE { return nil }
        guard code == SQLITE_ROW else { throw PlocError.storageFailure }
        do { return try JSONDecoder().decode(ReadingState.self, from: Data(columnText(statement, 0).utf8)) }
        catch { throw PlocError.corruptEvidence }
    }

    public func saveReadingState(_ state: ReadingState) throws {
        try Task.checkCancellation()
        let database = try Database(directory: directory)
        let statement = try database.prepare("INSERT INTO app_state(key,value) VALUES ('reading_state',?) ON CONFLICT(key) DO UPDATE SET value=excluded.value")
        defer { sqlite3_finalize(statement) }
        try bind(String(decoding: JSONEncoder().encode(state), as: UTF8.self), to: statement, at: 1)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw PlocError.storageFailure }
    }
}
