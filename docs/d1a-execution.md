# D1a 실행 계획

2026-10-07. 사용자의 다음 작업 실행·병렬 처리·검증 후 커밋 요청에 따른 실행 단위다.
설계 기준은 [전체 계획](plan.md)의 D1a와 [검색·근거 계약](ux-memory-design.md)이다.

목표: Codex 단일 파일을 로컬에서 검색하고, 연속 대화와 검증한 원문으로 이동한다.
SwiftUI·시스템 SQLite·기존 저장 actor를 유지하며 라이브러리와 네트워크 기능을 추가하지 않는다.

## 조사 → 수정 → 검증 → 정리

- [x] 기존 v1 저장·파서·취소·UI·테스트 및 미커밋 파일 확인.
- [x] 기준 구현 검증: Swift/Python 전체 테스트, macOS release 빌드, ctx 상태, diff 검사.
- [x] 현재 Codex helper 버전 호환성: 합성 자료의 실제 조회 계약 확인 후 명시 버전만 허용.
- [x] 병렬 A: `SnapshotSelection.swift`와 회귀 테스트. 동일/append/과거/분기/부분 입력 및 v1 단일 계열 선택.
- [x] 병렬 B: `EvidenceAnchor.swift`와 회귀 테스트. JSON Pointer·원본 UTF-8 범위·NFC 변환·해시 검증·전체 레코드 fallback.
- [x] 저장 통합: `SnapshotStore.swift`의 원자적 v2 migration, 완성된 색인 세대 공개, 활성 리비전 선택과 기존 원문 보존.
- [x] 검색: `SearchIndex.swift`의 NFC 부분 일치·FTS5/trigram 사용 가능성 검사·짧은 입력 보완·대화별 묶음.
- [x] 화면: 검색 입력 200ms 지연·취소·늦은 응답 무시, `ConversationView.swift`의 연속 읽기·전체 펼침·근거 이동·검색 복귀.
- [x] 전체 회귀·migration 롤백/복구·검색 경계·합성 성능·격리 UI 확인 후 문서 갱신 및 D1a 커밋.
- [x] 다음 D1b: Claude Code 단일 파일 계약 조사 → 어댑터·합성 표본 → 공통 검색/표시 연결 → 전체 자동 검증 → 커밋. [결과와 남은 UI 확인](claude-source-contract.md).

동시에 수정하는 파일을 분리하며 저장소 통합과 UI는 공통 API가 준비된 뒤 진행한다.
테스트가 실패하면 다음 커밋으로 넘기지 않고 원인과 수정부터 확인한다. 기존 P2 앱·맥락 문서는 D1a의 기반이므로 이번 검증된 체크포인트에 함께 보존한다.

검증 명령: `swift test`, `PLOC_RUN_INTEGRATION=1 python3 -m unittest discover -s tests -q`,
`bash scripts/build-macos.sh`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`.
중첩 sandbox의 Swift 테스트는 로컬 module cache와 `--disable-sandbox`를 사용하고,
macOS OS 격리 통합 테스트와 표준 release 스크립트는 허용된 sandbox 밖에서 실행한다.

Ploc D3/D4는 인증·재호출 계약이 미확정이므로 이번 로컬 작업에 포함하지 않는다.
실제 개인 원문의 원본 UI 대조와 제품 가치 확인은 사람의 별도 검증으로 남긴다.
