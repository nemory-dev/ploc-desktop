# Happy 벤치마킹 제안 — Claude 검토와 취합

작성: 2026-10-30. [검토 대상 제안](happy-harness-proposal.md)을 검토하고 새 세션의 상세 구현 계획으로 인계하는 기록이다. 제품 구현·모델 비교 실험·기기 시험을 수행한 결과가 아니다.

## 검토 범위와 실행 경계

- 사용자는 직전 제안을 Claude에게 검토받고 의견을 취합한 뒤 새 세션에서 상세 구현 계획을 작성하도록 요청했다.
- 최초 Bridge 제출은 내부 M5/연결 작업 공간 문서를 첨부하려 해 자동 승인 검토에서 거부됐다. 사유는 해당 내부 payload와 외부 목적지에 대한 명시적 승인 근거 부족이었다. 거부된 내부 첨부는 전송하지 않았다.
- 대안은 사용자가 요청한 직전 제안과 공개 Happy 링크만 전달했다. 저장소 밖 빈 작업 디렉터리에서 제출했으며 contextDocuments/contextDocs/instructions가 모두 빈 상태임을 Bridge 응답으로 확인했다.
- Bridge 요청 ID: `b2c7c993-8af6-40b1-9bb3-694d5d8dfdc4`. 사용한 스킬은 `cross-review`이며 승인된 직전 제안을 다른 AI에게 검토 요청하는 경로다.
- 실제 Claude CLI는 도구0·safe/restricted·MCP0·hooks0·세션 영속화OFF로 실행한다. CLI/API key/provider override를 전달하지 않고 기존 로그인 사용을 시도한다. 기본 sandbox 실행은 API 호출0·Not logged in으로 종료했고, 승인된 동일 공개 payload의 기존 로그인 실행을 위해 sandbox 밖에서 재실행했다.
- Claude는 내부 소스와 공개 링크를 직접 읽지 않는다. 따라서 Claude 의견은 제안의 논리/범위 검토이며 저장소 감사·코드 적합성 입증이 아니다. 아래 내부 대조는 Codex가 로컬에서 별도 수행했다.

## Codex의 로컬 코드 대조

1. **같은 checkout의 동시 읽기 전용 실행은 현재 잠금과 충돌한다.** `WorkspaceLease`는 canonical 경로의 hash를 key로 `LOCK_EX | LOCK_NB`를 사용한다([코드](../Sources/PlocCore/AgentTaskStore.swift#L48)). legacy `startNewTask`는 review도 이 잠금을 잡는다([코드](../Sources/PlocDesktop/AgentWorkspaceModel.swift#L424)). runtime도 `beginOperation`에서 하나의 activeRun을 검사하고 `capture`에서 같은 lease를 잡는다([코드](../Sources/PlocRuntime/RuntimeWorkspaceEngine.swift#L133)). 별도 모델 객체만 두 개 만드는 것으로 병렬 비교가 성립하지 않는다. 공유 read lock 도입이나 기존 lease 완화를 기정사실로 하지 않는다.
2. **현재 fingerprint는 불변 파일 snapshot이 아니다.** `WorkspaceReview.capture`는 Git 상태/diff/제한된 새 파일을 순차 조회한다([코드](../Sources/PlocCore/WorkspaceReview.swift#L14)). `fingerprint`는 rootPath/revision/status/diff/truncated의 hash다([코드](../Sources/PlocCore/AgentHandoff.swift#L32)). 전체 파일 content-addressed bundle/atomic filesystem snapshot·무시 파일 완전성·외부 작성자 차단을 보장하지 않는다. 서로 다른 root 경로의 같은 내용도 기존 hash로는 같지 않다. 비교 전용 input digest와 운영용 workspace fingerprint를 구분해야 한다.
3. **새 연결 workspace는 이번 비교 기능의 진입점이 아니다.** [WorkspaceAction.connected](../Sources/PlocDesktop/WorkspaceActions.swift#L6)는 start/respond/interrupt뿐이다. runtime의 localRegistration은 Codex·implementation·contextPrompt nil만 허용한다([코드](../Sources/PlocRuntime/RuntimeWorkspaceEngine.swift#L161)). 새 비교 계획에서 이 gate를 해제하거나 모바일/기존 기록을 자동 이전하지 않는다.
4. **원래 세션으로 수정하는 경로에는 조건이 있다.** `AgentHandoff.fix`는 원래 implementation ID/session, 확인한 review, 같은 fingerprint 등을 검사한다([코드](../Sources/PlocCore/AgentHandoff.swift#L65)). 독립 비교에 원래 구현 세션이 없으면 기존 fix 동작으로 가장할 수 없다. 첫 단위의 사람 선택은 기록으로 끝내고 실행 연결은 별도 계약으로 판단해야 한다.
5. **읽기 전용 경로의 실제 capability를 확인해야 한다.** Claude 검토는 Read/Glob/Grep와 MCP/hooks 제외를 쓰며, Codex는 readOnly/never 및 MCP/부가 기능 비활성을 검사한다([CLI](../Sources/PlocCore/CLIConfiguration.swift), [Codex provider](../Sources/PlocRuntime/CodexProvider.swift#L53)). 리뷰에게 테스트 실행을 요구하거나 두 제공자의 완성/응답 추출/구조화 결과/usage 관측을 같다고 가정하지 않는다. 전체 실기 호환은 이번에 검증하지 않았다.

위 내용은 정적 읽기 결과다. `swift test`·앱 빌드·실제 CLI 제품 테스트는 실행하지 않았다. 상세 계획에서 재현 fixture와 검증 명령을 정할 근거이며 기존 테스트 통과 기록을 이번 결과로 가져오지 않는다.

## Claude 결과와 취합 판정

[Claude 원문](happy-harness-claude-review.md)의 판정은 **NEEDS_SCOPE_CHANGE(경미, BLOCKED 없음)**이다. 실제 기본 선택 모델 `claude-opus-5-5`·effort xhigh·1turn·도구0·exit0·completed·261.030초를 확인했고 Bridge를 completed로 저장했다. 기본 sandbox의 인증 실패(API0)를 성공 검토로 세지 않는다. 내부 코드 대조는 위 Codex 정적 확인만을 근거로 한다.

**상세 계획 작성으로 진행한다.** 아래는 새 계획의 기본 권고와 필수 결정 항목이며 제품 구현 승인이나 사람 사용 효과 검증이 아니다. 당초 후보2+평가1 기본안은 후보2+사람 비교로 축소한다. Claude가 제안한 블라인드 평가자 옵션도 첫 단위에서는 보류한다.

### 필수 반영

| 의견 | 취합 판단과 이유 |
|---|---|
| 후보2 + 사람 비교를 먼저 검증 | 채택. 독립 후보의 효용과 평가 모델의 선별 품질을 분리한다. 후보는 Codex+Claude 각1개를 계획 기본값으로 검토하되 모델/effort를 몰래 변경하거나 새 API 인증을 추가하지 않는다. |
| 주장 schema·원문·결정적 정렬 | 채택하되 의미적 합의는 생성하지 않는다. 후보가 출력한 주장/근거와 원문을 보존하고 같은 인용 위치를 이웃해 보여줄 수 있다. 같은 파일/줄이라는 이유로 같은 주장이거나 합의라고 표시하지 않는다. 추가 모델 병합/요약 호출은0이다. |
| snapshot/권한을 먼저 결정 | 채택. 별도 불변 입력 묶음/읽기 전용 격리 공간을 우선 검토한다. 같은 live checkout에 두 reader를 붙이기 위해 기존 배타 lease를 완화하지 않는다. 입력 digest와 운영 workspace fingerprint를 분리한다. 구체화 방식은 다음 상세 계획의 첫 결정 gate다. |
| 인용의 기계 검증 | 채택. path 정규화/탈출·symlink 방어, 포함 파일/줄 범위/정확한 발췌 일치를 검사한다. 이 검사는 인용의 존재·일치 확인이지 주장·원인·심각도의 진실성 증명이 아니다. 검증 범위/미검증/불일치를 구분한다. |
| 실패와 정상 보류 분리 | 채택. 실행 상태·응답 형식 상태·입력 유효성·사람 판단을 분리한다. 한 후보만 성공/부분 출력/형식 위반을 두 후보의 정상 비교나 품질 승자로 표시하지 않는다. 원문은 보존하고 자동 보정 모델 호출/재시도는 하지 않는다. |
| 사용량·timeout 비대칭 | 채택. 제공자별 capability/관측 시각/제한/종료 사유를 기록한다. usage 미제공은 unknown이지0이 아니다. 시간 한도로 중단된 후보를 품질이 낮다고 판정하지 않는다. 실제로 강제할 수 없는 token/금액 예산을 약속하지 않는다. |
| stub 검증과 실제 가치 실험 분리 | 채택. 상세 계획에는 가짜 제공자/합성 Git fixture 기반 정상·오류·취소·재시작 계약을 넣는다. 실제 모델/개인 데이터 비교 실험은 별도 승인 후 수행한다. 단일 모델/기존 교차 검토 대비 지연·사용량·유효 지적·선택 부담의 관찰 기준을 계획안으로 둔다. |

### 검토할 가치가 있으나 이번 기본 범위에서 보류

- 블라인드 평가자(사람 판단을 먼저 기록한 뒤 추천 공개), 순서 교환 표본, 제공자 계열 선호와 응답 길이 편향 계측. 첫 비교 기능의 원문/선택 기록이 쌓인 뒤 평가한다.
- 기존 교차 검토에 동일한 인용 검증/출처 UI를 재사용하는 것은 바람직하지만 첫 구현에 전체 경로 이전이나 공통 프레임워크 추출을 강요하지 않는다.
- 실제 결함이 있는 합성/공유 가능한 과거 커밋 정답셋. 개인 프로젝트/원문을 자동 반출하거나 추가 모델 호출을 시작하지 않는다.
- 완료 세션 재사용·자동 경험 승격·모바일/Inbox·대시보드·구현 후보 경쟁·프리셋/DSL·N후보/M평가자는 후속이다. 기존 M5의 분담 통합 기능을 제거하거나 재구현하지 않는다.

### 그대로 적용하지 않는 의견

- **미확인 프로세스 자동 정리**: 기존 PID+시작 시각·권한·단일 writer 경계와 다르므로 채택하지 않는다. UNKNOWN을 보존하고 기존 소유 실행 중단/신원 확인 경로만 재사용한다. 자동 kill·강제 lease 해제·재전송은0이다.
- **원 세션으로 곧바로 전달**: 독립 비교에는 원래 implementation session이 없을 수 있다. 첫 단위는 사람의 채택/기각/보류/일부 채택과 이유 기록으로 끝낸다. 실제 구현·fix 실행 연결은 후속 또는 별도 명시 동작 계약으로 남긴다.
- **지시성 문구 감지로 안전 보장**: 탐지는 보조 신호일 뿐 신뢰 경계가 아니다. 후보 출력은 실행 권한/사용자 승인으로 승격하지 않고, 후보에게 다른 후보 출력을 전달하지 않는다. 첫 단위는 평가자가 없어 이 전송 경로 자체가 없다.
- **N개를 담는 범용 모델을 미리 구축**: 고정2개 흐름의 명확한 모델/독립 attempt와 버전 필드면 충분하다. 근거 없는 플러그인/그래프/범용 workflow 추상화는 추가하지 않는다.
- **인용 일치 = 검증된 결함, 같은 위치 = 합의**: 둘 다 성립하지 않는다. 인용/주장/사람 채택/실제 재현 결과는 독립 관측이다.
- **snapshot 구성을 이번 검토에서 해결했다고 주장**: 아직 아니다. 기존 capture/lease 한계를 확인했을 뿐이다. 새 세션에서 구체화 비용·민감 파일·dirty 변경·경로/지침 일관성·복구를 비교해 결정하고 구현 task보다 앞에 둔다.

## 새 세션이 상세 계획에서 닫을 결정

1. 첫 사용 사례를 하나 정한다. 기본 권고는 **사용자가 지정한 코드 기준점과 질문에 대한 두 독립 읽기 전용 코드 검토**다. 범용 설계/디버깅/구현 프리셋은 만들지 않는다.
2. 입력 구체화 대안을 코드와 대조한다: (A) clean committed 기준의 격리 worktree/사본, (B) 명시 allowlist의 불변 파일 묶음. dirty/staged/untracked/ignored·binary·submodule·filter·symlink·외부 변경·AGENTS 지침·크기 상한/거절을 명시한다. live checkout+전후 hash만으로 불변성을 주장하지 않는다. 원본 checkout/index/HEAD를 변경하지 않는다.
3. 후보 실행 capability를 고정한다. 도구 수준의 읽기/검색만 허용하고 후보의 shell·build/test·Git 쓰기·네트워크/MCP는 첫 단위에서 제외하는 안을 검토한다. 현재 Codex/Claude 어댑터가 이 계약을 실제로 강제할 수 있는지 증명하며 불가능하면 제한을 명시하고 별도 선택지로 남긴다. 계정 인증에 필요한 연결과 모델이 사용하는 네트워크 tool을 구분한다.
4. 비교/run/후보 attempt/입력/근거/사람 선택의 state와 저장 owner를 정한다. core/runtime/UI 책임, command receipt/idempotency/revision, 저장 실패/late callback/종료와 취소 경합/재시작/UNKNOWN을 포함한다. 기존 journal/개인 기록의 schema 변경이나 자동 이전이 필요하면 영향과 대안을 먼저 제시한다.
5. 구조화 응답의 schema 위반과 원문 응답 완성을 구분한다. 제공자가 지원하지 않는 schema를 보장한다고 쓰지 말고 가짜 parser/어댑터에서 실제 계약을 검증한다. CLI exit와 사용자 목표 완료를 구분한다.
6. 실행 중/완료 후 source drift와 입력 만료를 표시하되 원래 불변 근거는 열람 가능하게 한다. 채택/일부 채택/기각/보류와 이유는 사람의 판단이며 모델의 품질 순위·정답·경험 자동 승격이 아니다.
7. 각 구현 task의 실제 파일/함수, 의존 순서, fixture와 예상 RED→GREEN, 검증 명령, 수용 기준, rollback/보존 정책을 쓴다. 무모델 합성과 별도 승인 실제 CLI/사람 실험 gate를 구분한다.
8. 후속 효과 관찰의 표본 수/지속·중단 기준은 근거 있는 제안으로 남긴다. 실제 사용자 성과/토큰 비용/지연 개선은 수행 전 확정하지 않는다.

## 인계 범위와 실제 검증

- 사용자 승인은 **제안 검토·취합·새 local/xhigh 세션의 상세 계획 작성**까지다. 제품 구현·실제 모델 비교 실험·개인 기록 반출·기기/G6 재개·Git commit/push/PR·배포는 포함하지 않는다. 이번에 명시 승인한 단발 Claude 제안 검토는 제품의 실제 모델 gate 해제와 다르다.
- 같은 checkout을 유지하고 기존 미커밋 변경/다른 모바일 실기 작업을 보존한다. 새 채팅은 문서/코드/현재 status를 직접 다시 읽는다. 전체 대화 fork·새 worktree·병렬 agent·후속 외부 AI 메시지는 요청하지 않는다.
- 현재 세션의 새 파일: 이 취합 문서, [원 제안](happy-harness-proposal.md), [Claude 원문](happy-harness-claude-review.md). 맥락3파일에는 이 문서를 링크해 핵심 상태/다음 작업만 기록한다.
- 최종 문서6개·로컬 링크268개를 검사해 누락0·줄끝 공백0을 확인했다. `git diff --check`·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status`도 실제 통과했다. Swift/앱/Python 제품 검증은 문서만 변경하므로 이번에 실행하지 않았다.
