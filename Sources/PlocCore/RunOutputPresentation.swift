import Foundation

public struct RunLogPreview: Sendable {
    public let text: String
    public let truncated: Bool
}

/// Display-only projection. Stored output, hashes, and handoff evidence remain unchanged.
public enum RunOutputPresentation {
    public static func response(_ run: AgentRun) -> String? {
        guard var text = run.assistantResponse, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if ExperienceLearning.extract(text) != nil,
           let regex = try? NSRegularExpression(pattern: #"(?m)^\h*PLOC_LESSON:"#),
           let match = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).last,
           let range = Range(match.range, in: text) {
            text = String(text[..<range.lowerBound])
        }
        let visible = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return visible.isEmpty ? "응답의 경험 후보는 ‘경험 초안’에서 확인할 수 있습니다." : visible
    }

    public static func log(_ text: String) -> RunLogPreview {
        let bytes = Data(text.utf8)
        let truncated = bytes.count > 24_576
        return RunLogPreview(text: truncated ? "[앞부분 생략 · 저장된 전체 기록을 펼쳐 확인하세요]\n" + String(decoding: bytes.suffix(24_576), as: UTF8.self) : text,
                             truncated: truncated)
    }
}
