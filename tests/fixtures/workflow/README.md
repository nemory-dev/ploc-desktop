# Workflow P0 합성 프로토콜 입력

2026-12-07 P3-C: `claude-review-cases.json` 6건을 `WorkflowClaudeReviewer.decodeSynthetic`에 넣어 정상/부분 coverage/실패/구조화 누락/다른 binding/중단을 검증했다. normalized schema와 CLI-shaped 합성 envelope 검증이며 설치 CLI transcript/실효 권한 검증은 아니다. Codex/Claude usage collector는 아직 미구현이다. 아래 P0 설명은 당시 결과다.

모든 ID·토큰 수·내용은 직접 작성한 합성 값이다. 실제 세션/개인 transcript를 복사하지 않았다. 이 폴더는 P3 parser/collector 회귀의 입력 계약이며 **현재 제품 parser가 이 입력을 처리했다는 뜻이 아니다**.

- `codex-token-usage-0.163.0.schema.json`: 설치 `codex-cli 0.163.0`의 `app-server generate-json-schema`가 생성한 원본 스키마. 모델 호출 없이 생성했다.
- `codex-usage-cases.json`: 누적 중복, counter reset, 필수 필드 누락, 다른 thread, 최종 경계 미확인 5건. `total`/`last` 모양은 스키마에 근거하지만 누적 의미·완료 뒤 이벤트 순서·cache 포함 범위는 실제로 확인해야 한다.
- `claude-review-cases.json`: 완결 검토, coverage 누락, 한도 실패, 구조화 결과 누락, binding 불일치, 중단 6건. CLI envelope는 설치 help/공식 JSON 출력 계약을 참고했고 `structured_output` 내용은 앱이 정의할 normalized 계약이다. 예시 subtype만으로 모든 실제 CLI 실패 형식을 지원한다고 주장하지 않는다.
- `manifest.json`: JSON 파일의 SHA-256. 입력/기대값을 수정하면 함께 갱신한다.

손계산 기준: Codex 누적 100 → 100 → 150은 입력 150이며 350이 아니다. Claude 입력은 20 + cache 생성 30 + cache 읽기 50 = 100이다. `modelUsage`를 다시 더하거나 출력 40의 thinking 20을 더하지 않는다. 누락/중단은 null이며 모델 사용량 0으로 채우지 않는다. `synthetic_complete`는 합성 경계의 상태이며 실제 usage coverage가 아니다.

P0 검증은 JSON 파싱·manifest hash·스키마 필수 필드/유형·위 손계산의 일치 확인이다. P3에서 fixture를 실제 수집기/검토 parser에 넣고 11개 정상/경계/실패 판정과 음성 대조를 검증한다. 실행 명령/현재 결과/남은 gate는 [validation](../../../docs/workflow-mvp-validation.md)을 따른다.
