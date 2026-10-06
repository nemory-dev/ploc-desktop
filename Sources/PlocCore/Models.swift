import CryptoKit
import Foundation

public enum PlocError: Error, LocalizedError, Equatable {
    case invalidMetadata, unsupportedVersion, unsupportedHistory
    case unreadableFile, sourceChanged, fileTooLarge, recordTooLarge
    case storageFailure, unsupportedDatabase, corruptEvidence, notFound, deletionCleanupFailure

    public var errorDescription: String? {
        switch self {
        case .invalidMetadata: "Codex 세션 정보를 읽을 수 없습니다. JSONL 파일을 확인해 주세요."
        case .unsupportedVersion: "지원하지 않는 Codex 기록 버전입니다. 0.155.0-alpha.9.2 또는 0.158.0-alpha.2가 필요합니다."
        case .unsupportedHistory: "paginated 방식의 Codex 기록만 지원합니다."
        case .unreadableFile: "파일을 읽을 수 없습니다. 일반 파일을 다시 선택하고 접근 권한을 확인해 주세요."
        case .sourceChanged: "읽는 동안 원본이 변경되었습니다. 기록이 끝난 뒤 다시 가져와 주세요."
        case .fileTooLarge: "파일이 실험 한도인 64 MiB를 넘습니다."
        case .recordTooLarge: "한 레코드가 실험 한도인 16 MiB를 넘습니다."
        case .storageFailure: "로컬 저장소에 접근하지 못했습니다. 여유 공간과 쓰기 권한을 확인하고 다시 시도해 주세요. 기존 데이터를 초기화하지 않았습니다."
        case .unsupportedDatabase: "더 새로운 저장소 형식입니다. 이 앱으로 열거나 변경할 수 없습니다."
        case .corruptEvidence: "저장된 원문의 무결성을 확인하지 못했습니다. 이 기록은 표시할 수 없습니다."
        case .notFound: "저장된 기록을 찾을 수 없습니다. 목록을 다시 불러와 주세요."
        case .deletionCleanupFailure: "수집 데이터 행은 삭제했지만 저장소 정리를 완료하지 못했습니다. 전체 삭제를 다시 실행해 주세요."
        }
    }
}

func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

public struct RecordCounts: Codable, Sendable, Equatable {
    public var events = 0
    public var duplicates = 0
    public var ignored = 0
    public var unsupported = 0
    public var errors = 0
    public var incomplete = 0
    public var rawRecords: Int { events + duplicates + ignored + unsupported + errors + incomplete }
}

public struct Locator: Sendable, Equatable {
    public let line: Int
    public let offset: Int
    public let length: Int
    public let digest: String
}

public struct EvidenceEvent: Identifiable, Sendable, Equatable {
    public let id: String
    public let threadID: String
    public let turnID: String
    public let itemID: String
    public let kind: String
    public let textParts: [String]
    public let occurredAtMS: Int64?
    public let itemJSON: String
    public let locator: Locator
    public let inherited: Bool
    public let supersedes: String?

    public var title: String {
        switch kind {
        case "UserMessage": "사용자 요청"
        case "AgentMessage": "에이전트 응답"
        case "CommandExecution": "명령 실행 기록"
        case "FileChange": "파일 변경 기록"
        case "Reasoning": "추론 기록"
        case "unsupported": "미지원 항목 · 원문만 보존"
        default: kind
        }
    }
}

public struct Inspection: Sendable {
    public let sourceVersion: String
    public let threadID: String
    public let inputDigest: String
    public let events: [EvidenceEvent]
    public let counts: RecordCounts
    public let limitations: [String]

    public func rawRecord(for id: String, in raw: Data) throws -> String {
        guard digest(raw) == inputDigest, let event = events.first(where: { $0.id == id }) else {
            throw PlocError.corruptEvidence
        }
        let locator = event.locator
        guard locator.offset >= 0, locator.length > 0,
              locator.offset <= raw.count, locator.length <= raw.count - locator.offset else {
            throw PlocError.corruptEvidence
        }
        let record = raw.subdata(in: locator.offset..<(locator.offset + locator.length))
        guard digest(record) == locator.digest, let text = String(data: record, encoding: .utf8) else {
            throw PlocError.corruptEvidence
        }
        return text
    }
}

public struct Snapshot: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let sourceName: String
    public let importedAt: Date
    public let sourceVersion: String
    public let threadID: String
    public let eventCount: Int
    public let limitations: [String]
}

public struct ImportResult: Sendable {
    public let snapshot: Snapshot
    public let duplicate: Bool
}

public struct LoadedSnapshot: Sendable {
    public let snapshot: Snapshot
    public let raw: Data
    public let inspection: Inspection
}
