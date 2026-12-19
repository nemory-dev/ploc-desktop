import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

public struct WorkflowMeasurementPackage: Equatable, Sendable {
    public let files: [String: Data]
    public init(files: [String: Data]) { self.files = files }
}

/// Explicit public allowlist. Never serialize a workflow, provider record, retrospective or local study directly.
public enum WorkflowMeasurementExport {
    private static let names: Set<String> = ["study.json", "trials.csv", "metrics.csv", "coverage.json", "method.md", "summary.md", "manifest.json"]
    private static let maximumBytes = 32 * 1_024 * 1_024

    public static func make(_ source: WorkflowMeasurementDataset) throws -> WorkflowMeasurementPackage {
        _ = try WorkflowComparison.calculate(source)
        var ids: [UUID: UUID] = [:], signatures: [String: String] = [:]
        func pseudonym(_ id: UUID) -> UUID {
            if let value = ids[id] { return value }
            let value = UUID(); ids[id] = value; return value
        }
        func signature(_ original: String?) -> String? {
            guard let original else { return nil }
            if let value = signatures[original] { return value }
            let value = WorkflowDigest.hash(Data(UUID().uuidString.utf8)); signatures[original] = value; return value
        }
        // Reconstruct every public field; future private fields cannot silently enter this package.
        let dataset = WorkflowMeasurementDataset(metricVersion: source.metricVersion, studyID: pseudonym(source.studyID), source: source.source,
            expectedProviders: source.expectedProviders,
            blocks: source.blocks.map {
                .init(id: pseudonym($0.id), pairID: pseudonym($0.pairID), condition: $0.condition,
                    commonHumanMinutes: $0.commonHumanMinutes, humanCoverage: $0.humanCoverage,
                    allocationFixedBeforeStart: $0.allocationFixedBeforeStart)
            }, assignments: source.assignments.map { .init(id: pseudonym($0.id), blockID: pseudonym($0.blockID)) },
            observations: source.observations.map { value in
                .init(trialID: pseudonym(value.trialID), outcome: value.outcome, humanMinutes: value.humanMinutes,
                    humanCoverage: value.humanCoverage, isSettled: value.isSettled,
                    usage: value.usage.map {
                        .init(provider: $0.provider, inputTokens: $0.inputTokens, outputTokens: $0.outputTokens,
                            expectedCalls: $0.expectedCalls, completeCalls: $0.completeCalls, preDispatchRejections: $0.preDispatchRejections,
                            ledgerComplete: $0.ledgerComplete, scopeVerified: $0.scopeVerified,
                            configurationDigest: signature($0.configurationDigest), source: $0.source)
                    }, survey: .init(satisfaction: value.survey.satisfaction, managementBurden: value.survey.managementBurden, reuse: value.survey.reuse),
                    quality: .init(observedDays: value.quality.observedDays, exposed: value.quality.exposed,
                        severeDefects: value.quality.severeDefects, regressions: value.quality.regressions, reopenings: value.quality.reopenings))
            })
        var files = try contents(dataset)
        files["manifest.json"] = try json([
            "schemaVersion": 1, "metricVersion": dataset.metricVersion,
            "datasetHash": WorkflowDigest.hash(files["study.json"]!),
            "files": files.mapValues(WorkflowDigest.hash)
        ])
        let package = WorkflowMeasurementPackage(files: files)
        _ = try verify(package)
        return package
    }

    /// Hashes detect byte changes; recalculation also rejects a summary rewritten with a new valid hash.
    /// This verifies internal consistency, not the truth of observations or authenticity of a publisher.
    public static func verify(_ package: WorkflowMeasurementPackage) throws -> WorkflowMeasurementDataset {
        guard Set(package.files.keys) == names,
              package.files.values.allSatisfy({ $0.count <= maximumBytes }),
              package.files.values.reduce(0, { $0 + $1.count }) <= maximumBytes,
              let manifestBytes = package.files["manifest.json"], let study = package.files["study.json"]
        else { throw WorkflowError.invalidValue }
        do {
            guard let manifest = try JSONSerialization.jsonObject(with: manifestBytes) as? [String: Any],
                  Set(manifest.keys) == Set(["schemaVersion", "metricVersion", "datasetHash", "files"]),
                  let hashes = manifest["files"] as? [String: String], Set(hashes.keys) == names.subtracting(["manifest.json"]),
                  manifest["datasetHash"] as? String == WorkflowDigest.hash(study),
                  hashes.allSatisfy({ name, hash in WorkflowDigest.isValid(hash) && package.files[name].map(WorkflowDigest.hash) == hash })
            else { throw WorkflowError.invalidValue }
            let dataset = try JSONDecoder().decode(WorkflowMeasurementDataset.self, from: study)
            // Canonical regeneration rejects extra fields (JSONDecoder alone would ignore them).
            let expected = try contents(dataset)
            guard expected.allSatisfy({ package.files[$0.key] == $0.value }),
                  try json(manifest) == json(["schemaVersion": 1, "metricVersion": dataset.metricVersion,
                    "datasetHash": WorkflowDigest.hash(study), "files": expected.mapValues(WorkflowDigest.hash)])
            else { throw WorkflowError.invalidValue }
            return dataset
        } catch { throw WorkflowError.invalidValue }
    }

    /// Creates a new private local directory. Existing files/directories are never overwritten.
    /// manifest.json is written last; an interrupted package must pass verify before use.
    public static func write(_ package: WorkflowMeasurementPackage, toNewDirectory url: URL) throws {
        _ = try verify(package)
        guard url.isFileURL, url.path == RuntimePath.canonical(url), !url.path.utf8.contains(0),
              mkdir(url.path, 0o700) == 0 else { throw WorkflowError.conflict }
        let directory = Darwin.open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw RuntimeFailure.storageBlocked }
        defer { Darwin.close(directory) }
        var identity = stat()
        guard fstat(directory, &identity) == 0, identity.st_uid == getuid(), identity.st_mode & 0o077 == 0
        else { throw RuntimeFailure.storageBlocked }
        for name in names.subtracting(["manifest.json"]).sorted() + ["manifest.json"] {
            guard let bytes = package.files[name] else { throw WorkflowError.invalidValue }
            let fd = openat(directory, name, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw RuntimeFailure.storageBlocked }
            do {
                var offset = 0
                while offset < bytes.count {
                    let written = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!.advanced(by: offset), $0.count - offset) }
                    if written < 0 && errno == EINTR { continue }
                    guard written > 0 else { throw RuntimeFailure.storageBlocked }
                    offset += written
                }
                guard fsync(fd) == 0 else { throw RuntimeFailure.storageBlocked }
                Darwin.close(fd)
            } catch { Darwin.close(fd); throw error }
        }
        var current = stat()
        guard fsync(directory) == 0, lstat(url.path, &current) == 0,
              current.st_dev == identity.st_dev, current.st_ino == identity.st_ino,
              current.st_mode & S_IFMT == S_IFDIR else { throw RuntimeFailure.storageBlocked }
    }

    public static func csvCell(_ raw: String) -> String {
        // Whitespace/BOM/control prefixes can be stripped by spreadsheet importers.
        let ignorable = CharacterSet.whitespacesAndNewlines.union(.controlCharacters).union(CharacterSet(charactersIn: "\u{FEFF}"))
        let trimmed = raw.trimmingCharacters(in: ignorable)
        let dangerous = raw.first.map { "\t\r\n".contains($0) } == true || trimmed.first.map { "=+-@".contains($0) } == true
        let value = (dangerous ? "'" : "") + raw
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func contents(_ dataset: WorkflowMeasurementDataset) throws -> [String: Data] {
        let result = try WorkflowComparison.calculate(dataset)
        var trialRows = [["trial", "block", "condition", "outcome", "exclusive_human_minutes", "allocated_common_minutes", "human_minutes", "human_complete", "settled"]]
        trialRows += result.trials.map {
            [$0.trialID.uuidString, $0.blockID.uuidString, $0.condition.rawValue, $0.outcome.rawValue,
             number($0.exclusiveHumanMinutes), number($0.allocatedCommonMinutes), number($0.humanMinutes), String($0.humanComplete), String($0.isSettled)]
        }
        var metricRows = [["condition", "provider", "assigned", "accepted", "failed", "cancelled", "deadline_exceeded", "unknown", "unsettled",
            "observed_human_minutes", "human_complete_trials", "human_minutes_per_accepted", "completion_rate",
            "observed_input_tokens", "observed_output_tokens", "input_tokens_per_accepted", "complete_calls", "expected_calls", "pre_dispatch_rejections", "incomplete_trial_ledgers"]]
        for value in result.conditions {
            let prefix = [value.condition.rawValue, "", String(value.assigned), String(value.accepted), String(value.failed), String(value.cancelled),
                String(value.deadlineExceeded), String(value.unknown), String(value.unsettled), number(value.observedHumanMinutes),
                String(value.humanCompleteTrials), number(value.humanMinutesPerAccepted), number(value.completionRate)]
            metricRows.append(prefix + Array(repeating: "", count: 7))
            for provider in value.providers {
                metricRows.append([value.condition.rawValue, provider.provider.rawValue] + Array(repeating: "", count: 11) + [
                    integer(provider.observedInputTokens), integer(provider.observedOutputTokens), number(provider.inputTokensPerAccepted),
                    String(provider.completeCalls), String(provider.expectedCalls), String(provider.preDispatchRejections), String(provider.incompleteTrialLedgers)])
            }
        }
        let coverage: [[String: Any]] = result.conditions.map { condition in
            ["condition": condition.condition.rawValue, "assigned": condition.assigned,
             "humanCompleteTrials": condition.humanCompleteTrials, "unsettled": condition.unsettled,
             "qualityMature": condition.qualityMature, "qualityUnexposed": condition.qualityUnexposed, "qualityUnknown": condition.qualityUnknown,
             "satisfactionResponses": condition.satisfaction.responded, "burdenResponses": condition.managementBurden.responded,
             "providers": condition.providers.map {
                 ["provider": $0.provider.rawValue, "expectedCalls": $0.expectedCalls, "completeCalls": $0.completeCalls,
                  "preDispatchRejections": $0.preDispatchRejections, "incompleteTrialLedgers": $0.incompleteTrialLedgers,
                  "callCoverage": nullable($0.callCoverage)] as [String: Any]
             }]
        }
        return ["study.json": try datasetJSON(dataset), "trials.csv": csv(trialRows), "metrics.csv": csv(metricRows),
                "coverage.json": try json(["metricVersion": dataset.metricVersion, "conditions": coverage]),
                "method.md": Data(method.utf8), "summary.md": Data(summary(dataset, result).utf8)]
    }

    private static func datasetJSON(_ d: WorkflowMeasurementDataset) throws -> Data {
        let blocks: [[String: Any]] = d.blocks.map {
            ["id": $0.id.uuidString, "pairID": $0.pairID.uuidString, "condition": $0.condition.rawValue,
             "commonHumanMinutes": nullable($0.commonHumanMinutes), "humanCoverage": $0.humanCoverage.rawValue,
             "allocationFixedBeforeStart": $0.allocationFixedBeforeStart]
        }
        let assignments = d.assignments.map { ["id": $0.id.uuidString, "blockID": $0.blockID.uuidString] }
        let observations: [[String: Any]] = d.observations.map { o in
            let usage: [[String: Any]] = o.usage.map {
                ["provider": $0.provider.rawValue, "inputTokens": nullable($0.inputTokens), "outputTokens": nullable($0.outputTokens),
                 "expectedCalls": $0.expectedCalls, "completeCalls": $0.completeCalls, "preDispatchRejections": $0.preDispatchRejections,
                 "ledgerComplete": $0.ledgerComplete, "scopeVerified": $0.scopeVerified,
                 "configurationDigest": nullable($0.configurationDigest), "source": $0.source.rawValue]
            }
            return ["trialID": o.trialID.uuidString, "outcome": o.outcome.rawValue, "humanMinutes": nullable(o.humanMinutes),
                "humanCoverage": o.humanCoverage.rawValue, "isSettled": o.isSettled, "usage": usage,
                "survey": ["satisfaction": nullable(o.survey.satisfaction), "managementBurden": nullable(o.survey.managementBurden), "reuse": nullable(o.survey.reuse?.rawValue)],
                "quality": ["observedDays": nullable(o.quality.observedDays), "exposed": nullable(o.quality.exposed),
                    "severeDefects": nullable(o.quality.severeDefects), "regressions": nullable(o.quality.regressions), "reopenings": nullable(o.quality.reopenings)]]
        }
        return try json(["metricVersion": d.metricVersion, "studyID": d.studyID.uuidString, "source": d.source.rawValue,
                         "expectedProviders": d.expectedProviders.map(\.rawValue),
                         "blocks": blocks, "assignments": assignments, "observations": observations])
    }

    private static func summary(_ dataset: WorkflowMeasurementDataset, _ result: WorkflowMetricComparison) -> String {
        var lines = ["# 성과 측정 초안", "", "metric version: \(dataset.metricVersion) · 출처: \(dataset.source.rawValue)", "",
            dataset.source == .synthetic ? "합성 검증 자료입니다. 실제 생산성·사용자 만족도·청구 비용의 증거가 아닙니다." : "관측 자료의 기술 요약입니다. 인과 효과나 일반 사용자 평균을 뜻하지 않습니다.", ""]
        if dataset.assignments.isEmpty { lines += ["배정된 측정 자료가 없습니다.", ""] }
        for c in result.conditions {
            lines += ["## \(c.condition == .manual ? "A · 수동 관리" : "B · Workflow")", "",
                "K2: accepted \(c.accepted) / 전체 배정 \(c.assigned) · 완료율 \(display(c.completionRate.map { $0 * 100 }, unit: "%"))",
                "실패 \(c.failed) · 취소 \(c.cancelled) · 기한 초과 \(c.deadlineExceeded) · 판정 미확인 \(c.unknown) · 비용 정산 미완료 \(c.unsettled)",
                "관측 사람 시간 \(display(c.observedHumanMinutes, unit: "분")) · 완전 기록 \(c.humanCompleteTrials)/\(c.assigned)",
                "K1: \(display(c.humanMinutesPerAccepted, unit: "분/accepted"))", ""]
            for p in c.providers {
                lines += ["\(p.provider.rawValue): 관측 입력 \(integer(p.observedInputTokens, missing: "미확인")) / 출력 \(integer(p.observedOutputTokens, missing: "미확인")) tokens",
                    "K3: \(display(p.inputTokensPerAccepted, unit: "입력 tokens/accepted")) · 확인 호출 \(p.completeCalls)/\(p.expectedCalls) · 호출 전 거절 \(p.preDispatchRejections) · 불완전 ledger trial \(p.incompleteTrialLedgers)", ""]
            }
            lines += ["만족도 응답 \(c.satisfaction.responded)/\(c.assigned), 중앙값 \(display(c.satisfaction.median, unit: "점")), 1~5점 분포 \(c.satisfaction.distribution)",
                "관리 부담 응답 \(c.managementBurden.responded)/\(c.assigned), 중앙값 \(display(c.managementBurden.median, unit: "점"))",
                "품질 7일 관찰/노출·항목 확인 \(c.qualityMature)/\(c.assigned) · 노출 없음 \(c.qualityUnexposed) · 미성숙/미확인 \(c.qualityUnknown)",
                "관측 중대 결함 \(c.observedSevereDefects.map(String.init) ?? "미확인") · 회귀 \(c.observedRegressions.map(String.init) ?? "미확인") · 재오픈 \(c.observedReopenings.map(String.init) ?? "미확인")", ""]
        }
        lines += ["## A 대비 B의 관측 차이", "",
            "K1 감소율 \(display(result.humanReductionPercent, unit: "%")) · 절대 차이 B−A \(display(result.humanAbsoluteDifference, unit: "분/accepted"))",
            "K2 차이 B−A \(display(result.completionDifferencePercentagePoints, unit: "퍼센트포인트"))"]
        for p in result.providerComparisons { lines += ["\(p.provider.rawValue) K3 감소율 \(display(p.reductionPercent, unit: "%")) · 절대 차이 B−A \(display(p.absoluteDifference, unit: "입력 tokens/accepted"))"] }
        lines += ["", "누락·미정산·비교 불가능한 모델 조건·accepted 0건은 계산 불가입니다. 감소율의 음수는 악화입니다.",
            "원래 근거와 모델/평가 프로토콜: 로컬 근거, 공개 패키지 미포함. 숫자와 hash는 원자료의 진실성·독립 평가·익명성을 보증하지 않습니다.", ""]
        return lines.joined(separator: "\n")
    }

    private static let method = """
    # 측정 방법 · metric version 1

    study.json이 재계산용 숫자 dataset입니다. 배정 전체를 분모로 삼고 관측 누락은 unknown으로 남깁니다.
    K1 = 모든 block의 관측 작업 전용 시간과 공통 시간 합 / accepted 수. 완전 기록·정산 전에는 확정값을 내지 않습니다.
    공통 시간은 block당 한 번만 더하며, trial 보조 값에는 사전 고정된 균등 배분만 넣습니다. 두 합계를 다시 더하지 않습니다.
    K2 = 기한 내 고정 기준 accepted / 전체 배정. 실패·취소·기한 초과·판정 미확인을 분모에 포함합니다.
    K3 = 제공자별 전체 관측 입력 / accepted. 모든 호출 ledger·scope·최종 usage·정산 확인 시만 확정합니다.
    K1/K3 감소율 = 100 × (A−B) / A. A가 0이거나 accepted가 0이면 계산 불가입니다.
    K3 비교는 동일 제공자·동일 configuration 가명인 경우에만 계산합니다. 모델/CLI/usage 의미의 동일성은 로컬 프로토콜로 확인해야 합니다.
    K2 차이 = 100 × (B 완료율−A 완료율), 단위는 퍼센트포인트입니다. 프로젝트별 비율 평균이 아닙니다.
    호출 coverage = 최종 범위 확인 호출 / 발생·미확인 호출. 호출 전 거절은 별도입니다. 미계측 호출 수는 알려지지 않을 수 있어 불완전 ledger trial 수도 함께 봅니다.
    수기 usage는 관측량에만 포함하며 provider 완전 기록으로 승격하지 않습니다. 누락은 0이 아니고 설문 미응답도 0점이 아닙니다.
    사분위수는 정렬 후 (n−1)×p 위치의 선형 보간입니다. 원자료·block/pair를 유지하며 호출을 독립 실험 표본으로 세지 않습니다.
    품질은 동일 7일 창, 노출 있음, 결함/회귀/재오픈 항목이 모두 확인된 경우만 성숙 관찰입니다. 노출 없음의 0건은 실사용 품질 증거가 아닙니다.
    CSV 공백은 미확인/해당 없음입니다. formula 시작 문자열은 작은따옴표로 보호하고 모든 셀을 인용합니다.
    manifest.json의 datasetHash와 파일별 SHA-256을 확인한 뒤 study.json에서 모든 파생 파일을 재계산합니다.
    공개 자료에는 가명 ID·숫자·enum만 포함합니다. 원문·경로·계정·답변·수동 이유·오류·회고·보관/개선 근거는 포함하지 않습니다.
    모델 명칭·고정 평가표·프로토콜·원래 근거는 로컬에만 있습니다. 이 패키지만으로 사전 배정·평가의 타당성이나 관측의 진실성을 증명하지 않습니다.
    가명은 패키지마다 새로 생성됩니다. 작은 표본의 수치 자체로 재식별될 가능성을 제거했다는 뜻은 아닙니다. 외부 게시를 수행하지 않습니다.

    """
    private static func nullable<T>(_ value: T?) -> Any { value.map { $0 as Any } ?? NSNull() }
    private static func json(_ value: Any) throws -> Data { try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]) }
    private static func csv(_ rows: [[String]]) -> Data { Data((rows.map { $0.map(csvCell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n").utf8) }
    private static func number(_ value: Double?) -> String { value.map { String($0) } ?? "" }
    private static func integer(_ value: Int64?, missing: String = "") -> String { value.map(String.init) ?? missing }
    private static func display(_ value: Double?, unit: String) -> String { value.map { "\($0) \(unit)" } ?? "계산 불가" }
}
