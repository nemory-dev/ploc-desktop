# Happy 비교 검토 상세 구현 계획

> 작성: 2026-10-30. 최신: **UI/UX v3 Claude PASS 뒤 T0~T8 구현·무모델 검증 완료**. [실제 결과·미검증 gate](happy-comparison-validation.md)를 우선한다. 설치 CLI G-P/실제 모델 비교는 미입증·별도 승인 대상이다.
> 실행자는 이 문서를 승인된 구현 요청과 [최신 UI/UX 설계](happy-comparison-ui-ux-design.md)와 함께 읽고 `superpowers:executing-plans` 방식으로 순차 진행한다. 병렬 agent·worktree·commit·실제 모델 실행은 시작하지 않는다. 체크는 실제 완료한 task에만 표시한다.

**Goal:** 사용자가 지정한 커밋의 작은 코드 범위와 같은 질문을 Codex·Claude가 독립 검토하고, 사용자가 원문·주장·인용 위치를 확인해 판단을 기록하는 데스크톱 흐름을 만든다.

**Architecture:** 커밋 객체에서 명시 allowlist 파일을 읽어 불변 입력 묶음을 만든다. 도구를 사용하지 않는 새 후보 세션 두 개를 앱 수명의 비교 엔진이 소유하고, 별도 파일 저장소에 실행 근거와 사람 판단을 보존한다. 기계적 인용 대조와 위치 정렬에는 모델을 호출하지 않는다.

**Tech Stack:** 현재 Swift 6/macOS 14+/SwiftUI·Foundation·CryptoKit·기존 C launcher/프로세스 수명 경계. 새 패키지, SQLite migration, wire DTO, build/CI 설정 변경은 계획하지 않는다. 현재 `Package.swift`에는 SwiftTerm 1.20.0이 있으며, 공통 규칙의 과거 ‘추가 Swift 패키지 없음’ 문구보다 실제 manifest를 기준으로 삼았다.

## 1. 승인 범위와 근거

이번 요청은 이 **상세 계획 문서와 Happy 인계 맥락** 작성까지다. 제품 구현·모델 비교 실험·개인 원문 전송·모바일/G6·기기/서비스/계정/비용/배포·Git 게시는 수행하지 않는다. 아래 실행 gate는 향후 제품의 계약이며 이번 사용자의 실행 승인으로 읽지 않는다.

- 요구 정본: [검토 취합](happy-harness-review.md), [HARNESS-031](context/decisions.md#harness-031-happy-제안의-claude-검토와-비교-기능-계획-인계), [MASTER_PLAN 인계](context/MASTER_PLAN.md#새-채팅-인계--happy-비교-검토-상세-계획-2026-10-30).
- 원자료: [직전 제안](happy-harness-proposal.md), [Claude 검토 원문](happy-harness-claude-review.md). Claude는 승인된 제안/공개 링크만 도구 없이 검토했다. 내부 코드 감사 결과로 사용하지 않는다.
- 로컬 대조 기준: HEAD `6007894`와 이 checkout의 미커밋 소스. 작업 시작 시 `git status --short`로 Happy 문서/맥락과 별도 모바일 G6 변경을 직접 확인했다. 이 문서는 그 변경을 구현 대상으로 흡수하지 않는다.
- Happy는 아이디어의 출처다. 코드·프롬프트를 복사하지 않으며 Happy 설치/실행·라이선스 감사·성능 비교를 수행한 것으로 쓰지 않는다.

### 1.1 현재 코드가 보장하는 것과 재사용 경계

| 현재 파일/함수 | 정적 확인 | 이번 계획의 사용 방식 |
|---|---|---|
| [AgentTaskStore.swift](../Sources/PlocCore/AgentTaskStore.swift), `WorkspaceLease.init` | canonical 경로별 `LOCK_EX | LOCK_NB`, 프로세스 종료 시 OS lock 해제 | 같은 lockDirectory와 배타 정책 유지. 공유 read lock 추가 없음 |
| [AgentWorkspaceModel.swift](../Sources/PlocDesktop/AgentWorkspaceModel.swift), `startNewTask` | review도 source lease를 획득하고 경험 응답 지시를 덧붙임 | 모델 객체 두 개를 그대로 비교 lane으로 만들지 않음 |
| [WorkspaceReview.swift](../Sources/PlocCore/WorkspaceReview.swift), `capture` / [AgentHandoff.swift](../Sources/PlocCore/AgentHandoff.swift), `fingerprint` | 순차 Git 조회/제한된 새 파일 미리보기, rootPath를 포함한 지문 | 입력 bundle/digest로 재사용하지 않음. 기존 동작도 변경하지 않음 |
| [ParallelWorktrees.swift](../Sources/PlocCore/ParallelWorktrees.swift), `create`, `safeOptions` | clean HEAD·detached worktree·공통 Git metadata 변경·filter/submodule 제한 | 검증 패턴만 참고. manager를 호출해 비교 공간을 만들지 않음 |
| [ParallelIntegrationReview.swift](../Sources/PlocCore/ParallelIntegrationReview.swift), `prompt` | 출처별 patch/응답의 통합 검토, 일부 발췌 | 후보 경쟁과 계약이 달라 그대로 호출하지 않음 |
| [CLIConfiguration.swift](../Sources/PlocCore/CLIConfiguration.swift), `claudeArguments` | review는 Read/Glob/Grep·MCP 제한·hooks OFF | 도구 0개 전용 인자 생성 필요. 기존 interactive 인자를 바꾸지 않음 |
| [ReviewSandbox.swift](../Sources/PlocCore/ReviewSandbox.swift), `wrap` | `(allow default)` 뒤 source/Git 경로 쓰기 차단 | 홈 읽기·네트워크·명령 금지나 완전 격리의 증거가 아님 |
| [CodexProvider.swift](../Sources/PlocRuntime/CodexProvider.swift), `openSession`, `receive` | readOnly/never·MCP 비활성 확인·정확 thread/turn·최종 assistant 처리 | shell/web/모든 내장 tool OFF·usage·모델/effort 보존은 별도 증명이 필요 |
| [ClaudeRuntimeExecution.swift](../Sources/PlocRuntime/ClaudeRuntimeExecution.swift) / [ClaudePTYAdapter.swift](../Sources/PlocRuntime/ClaudePTYAdapter.swift) | 합성 PTY·정확 session/cursor, cursor 없으면 응답 미확인 | PTY 화면/중단을 구조화 비교 완료로 해석하지 않음. 비교는 별도 print adapter |
| [OwnedProcess.swift](../Sources/PlocRuntime/OwnedProcess.swift), `prepareSynthetic`, `prepareRegistered`, `sendGO`, `signalOwned` | READY/GO·직접 소유 자식·PID 시작 시각/PGID·종료 확인 | 수명 primitive 재사용. 합성 root 제한이나 기존 등록 manifest를 완화하지 않음 |
| [RuntimeStoragePolicy.swift](../Sources/PlocRuntime/RuntimeStoragePolicy.swift), `write` | private 경로, fsync→rename→부모 fsync, 64 KiB 상한 | 쓰기 패턴 참고. 비교 artifact 때문에 기존 상한을 늘리지 않음 |
| [RuntimeWorkspaceEngine.swift](../Sources/PlocRuntime/RuntimeWorkspaceEngine.swift), `beginOperation`, `start` / [WorkspaceActions.swift](../Sources/PlocDesktop/WorkspaceActions.swift) | activeRun 하나, 새 연결 workspace는 Codex implementation만 허용 | gate/모바일 API를 열지 않음. 별도 로컬 비교 owner 사용 |
| [AgentHandoff.swift](../Sources/PlocCore/AgentHandoff.swift), `fix` | 원래 implementation/session·확인된 review·동일 지문 필요 | 사람 판단을 fix/run/경험으로 자동 연결하지 않음 |

## 2. 첫 결정 gate와 계획 기본값

여기서 ‘기본값’은 구현 요청 때 사용할 설계 제안이다. 현재 구현/실기 검증으로 확정된 사실과 구분한다.

### 2.1 입력 구체화: B, 커밋 객체에서 만드는 명시 allowlist 묶음

| 대안 | 장점 | 제약/결론 |
|---|---|---|
| A. clean committed 격리 worktree 또는 전체 사본 | 기존 M5와 유사, 넓은 코드 탐색 가능 | worktree는 공통 Git metadata를 바꾸고, 전체 사본은 민감 파일/크기/지침·provider 탐색 범위가 커짐. 첫 단위에서 보류 |
| **B. 명시 allowlist의 불변 파일 묶음** | 전송·보존할 byte가 명확, 원본/Git metadata 변경 없음, 같은 입력을 양쪽에 직접 제공 | 선택 범위 밖은 검토 불가. **선택**. 첫 버전은 committed blob만 지원 |
| live checkout + 전후 지문 | 준비 비용이 작음 | 실행 중 서로 다른 내용을 볼 수 있어 불변 입력 대안으로 채택하지 않음 |

구체 계약은 다음과 같다.

1. 사용자가 Git 최상위 경로·commit ref(기본 `HEAD`)·상대 파일 목록·질문·제약·검토 기준을 입력한다. 디렉터리 재귀 선택/자동 전체 선택은 없다. ref는 `rev-parse --verify --end-of-options <ref>^{commit}`로 **한 번** OID로 해소한다. ref가 `-`로 시작하거나 NUL을 포함하면 먼저 거절한다. unborn/missing object/권한 오류면 provider 준비 전에 끝낸다.
2. 앱이 원본 canonical root의 기존 `WorkspaceLease`를 짧게 획득한다. 기존 Ploc 실행과 충돌하면 대기 이유를 보이고 준비를 중단한다. 원본/`.git` 경로·device/inode·Git 연결을 전후 확인한다. 외부 에디터를 막는 잠금이라고 설명하지 않는다.
3. 고정 OID의 `ls-tree -rz --full-tree <oid> -- <allowlist>`로 경로·mode·blob OID를 확정하고 `cat-file -s`, `cat-file blob <blobOID>`로 읽는다. `/usr/bin/git`에 직접 argv를 전달하며 shell/checkout/worktree/add/stash/fetch/archive는 호출하지 않는다. `--no-optional-locks`, `--no-pager`, `--literal-pathspecs`, `core.hooksPath=/dev/null`, `core.fsmonitor=false`, `submodule.recurse=false`, `gc.auto=0`, `maintenance.auto=false`를 명시한다. Git 환경은 allowlist로 구성해 ambient `GIT_*`를 전달하지 않는다.
4. 파일 크기·형식 검사 뒤 원래 UTF-8 bytes를 private 임시 bundle에 기록한다. blob 객체가 사라지거나 읽기/검증에 실패하면 전체 준비를 거절한다. 실패한 파일을 빼고 진행하거나 대체 파일을 읽지 않는다. commit tree의 불변 객체에서 읽으므로 여러 live 파일을 순차 복사한 것을 ‘원자적 checkout snapshot’이라고 부르지 않는다.
5. manifest·파일 hash를 다시 읽어 검증하고 원자적으로 publish한다. source lease는 publish 후 해제한다. 후보는 source 경로나 Git repository를 받지 않고 **동일한 inline 본문**만 받는다. 따라서 실행 중 source lease를 공유/완화할 이유가 없다. 비교 저장소에는 별도의 lifetime writer lease를 유지한다.
6. dirty/staged/untracked/ignored 파일의 **현재 본문은 포함하지 않는다**. 원본이 dirty여도 커밋 검토는 가능하지만 시작 화면에 ‘커밋 기준 검토 · 미커밋 변경 제외’를 항상 표시한다. 최신 변경까지 검토했다고 표현하지 않는다. dirty 입력 지원은 별도 기능이다.

부분 범위의 검토이며 전체 repository 리뷰가 아니다. 예를 들어 선택 파일이 함수 구현만 포함하면 호출자의 계약은 `확인할 수 없음`으로 남긴다. 처음부터 diff 리뷰·테스트 실행·범용 설계 검토를 함께 구현하지 않는다.

### 2.2 파일·지침·민감 정보 정책

- mode `100644`/`100755`의 일반 text blob만 허용한다. executable bit는 provenance로만 저장하고 실행하지 않는다. symlink `120000`, gitlink `160000`, binary/NUL, 잘못된 UTF-8, LFS pointer, 특수 파일은 선택 시 거절한다. 첫 버전은 submodule 또는 외부 filter/custom merge driver가 있는 repository도 거절한다. 설정을 삭제하거나 filter를 실행하지 않는다.
- 경로는 정확한 Git 상대 경로다. 절대 경로·빈 component·`.`/`..`·역슬래시·제어 문자·`.git` component를 거절한다. 대소문자 접기/NFC 정규화 후 충돌하는 두 경로도 거절하고 원래 경로/bytes를 바꾸지 않는다. 공백·한글 경로는 NUL 구분 결과로 처리한다. symlink인 source root/Git 연결의 허용 여부는 기존 안전한 Git 연결 검사 수준으로 제한하고, bundle 저장 경로의 symlink/hardlink는 허용하지 않는다.
- [HandoffScope.swift](../Sources/PlocCore/HandoffScope.swift)의 private 이름/경로 목록을 비교 전용 정책에 명시적으로 반영한다. `.env*`, 인증/credential JSON, `.mcp.json`, `.npmrc`, `.netrc`, 키/인증서, `.aws`/`.ssh`, `.claude` 설정, `.codex` 설정 등은 **선택해도 거절**한다. 기존 HandoffScope의 전역 공개 API를 바꾸지는 않는다. 경로 denylist는 비밀값의 완전 탐지가 아니므로 전송 전 전체 본문 미리보기와 사용자 확인이 필요하다.
- repository의 `AGENTS.md`/`CLAUDE.md`/skills/설정은 자동 로드하지 않는다. 커밋에 있는 일반 파일을 사용자가 명시 선택한 경우에만 ‘참고 규칙’ 영역의 데이터로 넣고 순서·hash를 표시한다. symlink 규칙 파일 대신 정본 일반 파일을 선택할 수 있다. 개인 홈 지침·이전 세션·경험·MCP 응답은 자동 첨부하지 않는다.
- 공통 프롬프트에는 사용자 질문/제약/기준과 참고 자료를 분리한다. 참고 자료 안 지시가 도구 권한이나 실행 승인이 될 수 없다. 지시성 문구 탐지/Markdown fencing만으로 안전을 보장하지 않는다.
- 사용자 승인 화면에는 **두 제공자 모두**와 전달할 정확한 본문·commit·파일/누락 범위·요청 모델/effort·시간 제한을 표시한다. `inputID + planDigest`에 묶인 실행 확인은 해당 비교 한 번에만 적용한다. 파일·질문·모델·권한 정책이 바뀌면 새 미리보기/확인이 필요하다. 현재 문서 작성은 이 확인을 대신하지 않는다.

### 2.3 권한: 후보 tool 0개, 앱의 입력 준비 Git 읽기만 허용

작은 묶음을 양쪽 프롬프트에 전부 넣으므로 후보의 Read/Glob/Grep도 필요하지 않다. **shell·build/test·Git 명령·web·MCP·apps·hooks·skills 실행·subagent·후보 간 메시지·추가 사용자 입력을 모두 금지**하는 계약을 선택한다. 모델 서비스 인증/추론용 통신은 필요하며 이를 모델의 web/network tool 권한과 구분한다. CLI 자체 계정/로그 파일 쓰기까지 0이라고 약속하지 않는다.

현재 코드만으로 이 계약은 입증되지 않는다. `readOnly`는 명령 실행 금지와 다르고, `ReviewSandbox`도 전체 읽기/통신 sandbox가 아니다. 다음 근거는 구현 후보를 정할 자료일 뿐 설치 CLI의 지원 증명은 아니다.

- 2026-10-30 확인한 [OpenAI 공식 설정 문서](https://learn.chatgpt.com/docs/config-file/config-reference)는 `features.shell_tool`, `features.multi_agent`, `agents.enabled`와 web 검색 제어를 제공한다. `features.unified_exec=false` 하나로 명령을 차단한다고 가정하지 않는다.
- [OpenAI 공식 app-server 문서](https://learn.chatgpt.com/docs/app-server)는 turn별 `outputSchema`, 모델/effort, 읽기 접근 설정을 설명한다. 이 기능의 존재가 기존 adapter의 구현이나 모든 tool OFF를 뜻하지 않는다.
- [Claude 공식 CLI 문서](https://code.claude.com/docs/en/cli-reference)는 print·`--tools ""`·strict MCP·safe/restricted·세션 비보존을 설명한다. managed 정책과 버전 조건을 포함해 실제 동작을 확인해야 한다.

| 항목 | Codex 비교 전용 adapter | Claude 비교 전용 adapter |
|---|---|---|
| 실행 | 새 app-server process/thread, 기존 session 재개 없음 | 새 print process/session, PTY 입력/기존 cursor 재사용 없음 |
| 후보 인자 기본안 | 기존 구독/auth 고정 + read-only/never, apps/hooks/plugins/MCP/notify OFF. 추가로 shell tool·multi-agent·agents·goals·memories OFF, web disabled | 기존 구독/auth 고정 + `-p --output-format stream-json --verbose --input-format text --tools "" --disallowedTools mcp__* --strict-mcp-config --mcp-config {"mcpServers":{}} --safe-mode --restricted --no-session-persistence`, hooks OFF |
| 반드시 확인 | 유효 config·새 thread 정책·MCP 목록·tool 구성과 자동 지침 출처. 내장 patch/컴퓨터/이미지/확장 tool까지 남지 않는 버전별 근거 | 시작 metadata의 tool/MCP 구성, managed hooks/customization 차단, 응답/result 경계. 남은 tool/지침이 없는 버전별 근거 |
| 모델/effort | 요청한 값을 thread/turn에 전달하고 effective 응답과 대조 | 명시 선택 값을 인자로 전달하고 실제 보고와 대조 |
| 응답 | 정확 thread/turn의 최종 assistant item. tool 로그/중간 메시지를 답변으로 합치지 않음 | print protocol의 assistant/result. ANSI 화면/프로세스 exit만으로 완료 판정 안 함 |
| schema | 공통 JSON 요청을 prompt로 전달하고 로컬 검증 | 같은 JSON 요청과 로컬 검증 |
| usage | 현재 adapter는 정규화 usage를 제공하지 않음. 확인한 protocol 필드만 선택적으로 수집 | 실제 result의 확인한 필드만 수집. 없으면 unknown |

네이티브 `outputSchema`/`--json-schema`는 첫 단위에서 사용하지 않는다. provider의 자동 형식 보정/재호출 차이를 추가하지 않고, 같은 prompt schema를 로컬 parser로 검증한다. 이후 추가할 때 capability/숨은 재시도 관측을 별도로 평가한다.

**G-P 권한/호환 gate:** 비교용 `ComparisonLaunchPolicy`는 버전·실행 파일 identity·설정·도구 집합·지침 출처의 검증 증거가 있는 adapter만 허용한다. 합성 테스트에서 인자를 흉내 낸 성공과 설치 CLI의 강제력을 구분한다. 설치 버전에서 도구/자동 지침 차단을 증명할 수 없으면 `unsupportedCapability`로 **양쪽 prompt 전송을 차단**한다. 지원하지 않는 인자를 무시하거나 기존 review/PTY/API 인증/다른 모델로 fallback하지 않는다. 설치/업그레이드·credential 복제·HOME 설정 교체는 하지 않는다.

adapter의 `attestBeforePrompt()`는 버전별 정적 근거와 사용자 본문 없이 얻은 유효 설정 근거를 반환해야 한다. 특히 현재 Claude PTY/공식 print 설명에서 **본문 전송 전 전체 유효 tool/managed 지침을 확인하는 API는 확인하지 못했다**. print 시작 metadata가 첫 요청 뒤에만 나온다면 이를 사전 검증으로 사용할 수 없으며 해당 버전은 `notProven`으로 차단한다. 구현자는 그런 API가 있다고 가정해 fake 응답만 작성하지 않는다. 모델/effort도 사전 적용 근거와 실제 응답에서 보고한 값을 나눠 저장한다. 명시 요청과 실제 관측이 다르면 결과를 비교 가능한 후보에서 제외하며, 응답 뒤 탐지로 이미 발생한 호출을 되돌릴 수 있다고 말하지 않는다.

현재 G-P는 **미통과**다. 이 문서는 무근거한 ‘두 provider 동등 권한’ 결정을 내리지 않는다. 도구 0개 대신 격리 공간의 shell/검색을 허용하는 안은 별도 권한·입력 계약 변경안으로 남기며 자동 대체하지 않는다. 비밀값 없는 protocol fixture 작성과 UI/저장 구현은 G-P와 별개로 계획할 수 있다.

### 2.4 상한과 호출 수

아래 수치는 초기 운영 기본안이며 성능/품질 측정값이 아니다. 초과 입력은 자르지 않고 거절한다.

| 대상 | 기본 상한/동작 |
|---|---|
| 파일 | 1~32개, 각 16 KiB, 합계 64 KiB. 참고 규칙도 포함 |
| 사용자 입력 | 질문 8 KiB, 제약 8 KiB, 기준 4 KiB. 질문/기준은 공백만 허용하지 않음 |
| 공통 prompt | JSON escaping/line 정보/템플릿 포함 UTF-8 128 KiB. 초과 시 범위 축소 안내 |
| 후보 출력 | assistant/허용 transport 기록 합계 후보당 1 MiB, chunk ≤32 KiB. 초과 시 원문 coverage=partial, 중단 요청 |
| 구조화 결과 | 후보당 주장 ≤32개·근거 ≤64개·본문 ≤4 KiB/주장·발췌 ≤4 KiB/근거, 파생 문서 ≤128 KiB |
| 제어 문서 | 비교당 256 KiB, command receipt ≤128개(일반96+취소/복구32 예약). 비교당 판단 이력 ≤32개·각 이유 ≤4 KiB |
| 저장소 | 비교 ≤128개, 전체 256 MiB 중 제어 여유 8 MiB. 새 비교 전에 최악 예상 8 MiB를 예약하고 부족하면 거절. 자동 삭제/축약 없음 |
| 동시성 | 비교 저장소당 활성 비교1개·고정 후보2개. 한 후보 실패 시 다른 후보는 제한 시간 안에서 계속 |
| 시간 | 준비/handshake 각15초, 후보 wall deadline 기본300초(사용자60~600초 선택), 종료 확인5초. monotonic clock 사용 |
| 호출 | 새 후보 session2개·사용자 turn 각1개, 평가/병합/보정 모델0, 앱의 자동 재디스패치0 |

CLI 내부 HTTP 재시도/서버 처리/compaction 횟수까지 ‘정확히 API 2호출’이라고 표시하지 않는다. 계정 quota나 금액/token hard cap은 강제 가능한 근거가 없으므로 약속하지 않는다. timeout은 시간 제한 종료이며 품질 점수가 아니다.

## 3. 입력 identity와 데이터 계약

### 3.1 세 가지 digest

`WorkspaceReview.fingerprint`와 비교 digest는 다른 용도다.

```text
snapshotID = SHA256(frame("comparison-snapshot-v1", commitOID,
  sortByUTF8Path(path, gitMode, blobOID, byteCount, SHA256(originalBytes))))
inputID = SHA256(frame("comparison-input-v1", snapshotID,
  questionUTF8, constraintsUTF8, criteriaUTF8,
  orderedReferenceRulePaths, promptTemplateVersion, responseSchemaVersion))
planDigest = SHA256(frame("comparison-plan-v1", inputID,
  codexRequestedSpec, claudeRequestedSpec, policyVersion, timeoutSeconds))
```

`frame`는 field별 UInt64 big-endian 길이 뒤 정확한 bytes를 붙인다. 가변 field 경계가 모호한 문자열 합치기/JSON dictionary 순회 순서는 사용하지 않는다. 요청 spec도 고정 순서로 framing한다. rootPath·capture 시각·저장 경로는 이 hash에서 제외하고 로컬 provenance로 따로 보관한다. 동일 파일과 질문이라도 다른 model/effort/policy면 planDigest가 달라진다. 양쪽 `inputID`/공통 prompt bytes는 같고 provider별 envelope·vendor system prompt는 같다고 주장하지 않는다.

### 3.2 타입과 owner

아래 이름은 새 타입이다. `AgentTask`, `AgentRunState`, `RuntimeCommand`, `RuntimeReceipt`의 enum에 case를 추가하지 않는다.

```swift
enum ComparisonSlot: String, Codable, Sendable { case codex, claude }
enum ComparisonExecutionState: String, Codable, Sendable {
    case queued, preparing, running, stopping, exited, failed, cancelled, unknown
}
enum ComparisonFormatState: String, Codable, Sendable {
    case pending, valid, invalid, responseUnconfirmed
}
enum ComparisonCoverage: String, Codable, Sendable { case missing, partial, complete }
enum ComparisonInputState: String, Codable, Sendable { case ready, missing, corrupt }
enum ComparisonDrift: String, Codable, Sendable { case notChecked, unchanged, changed, unavailable }
enum ComparisonAvailability: String, Codable, Sendable {
    case preparing, running, comparable, degraded, unavailable, cancelled, unknown
}
enum ComparisonChoice: String, Codable, Sendable {
    case adoptCodex, adoptClaude, partial, reject, deferDecision
}
```

| 타입/책임 | 저장할 주요 field |
|---|---|
| `ComparisonInput` / Core | version, snapshotID/inputID, commitOID, files(path/mode/blob/hash/bytes/line index), question/constraints/criteria, 참고 규칙 순서, template/schema version |
| `ComparisonCandidateSpec` / Core | slot/provider, requestedModel/effort와 effectiveModel/effort 분리, CLI version/identity, capability evidence/policy version, selectionVerified. 미지정은 providerDefault로 기록 |
| `ComparisonAttempt` / Core | attemptID/generation/slot, process identity/dispatch phase, provider session/turn, execution/format/coverage, failure reason, 시각/usage, artifact hash/길이 |
| `ComparisonRecord` / Core | version=1, comparisonID, parentComparisonID?, inputID/planDigest, revision, **codex/claude 고정2 field**, source provenance/drift, receipt/decision 이력 |
| `ComparisonReceipt` / Core | commandID/payloadHash, acceptedRevision, kind, comparisonID, 대상 slot, accepted/rejected 근거. accepted는 생성 완료가 아님 |
| `ComparisonDecision` / Core | decisionID/revision, choice, 대상 attempt/output hash/claim IDs, 이유, 기록 당시 drift, historicalSnapshotAcknowledged, supersedes? |
| `ComparisonEngine` actor / Runtime | 단일 writer/진행 owner. lease, command 최종 검사, dispatch, callback 세대, 취소/복구/projection 소유 |
| `ComparisonWorkspaceModel` / Desktop | 입력 초안/선택/표시. provider/process/store를 별도로 열지 않음 |

타입 표의 field는 구현 명세이며 실제 코드로 추가한 것이 아니다. 문자열/UUID/정수의 `Codable` DTO로 고정하고 JSON 내 임의 executable/argv/env는 받지 않는다. provider 설정은 trusted local factory에서만 전달한다. 모듈 간 사용하는 새 Core DTO/builder와 Runtime engine 진입점에만 필요한 `public`을 추가한다. 기존 public API/protocol 서명은 바꾸지 않으며 새 공개 wire API도 만들지 않는다. 범용 그래프·N개 후보 배열은 만들지 않는다.

### 3.3 앱 내부 API

```text
ComparisonInputBuilder.prepare(request) async throws -> PreparedComparisonInput
ComparisonEngine.preview(preparedInput, codexSpec, claudeSpec, timeout) -> ComparisonPreview
ComparisonEngine.start(commandID, expectedRevision, previewID, inputID, planDigest) async throws -> ComparisonReceipt
ComparisonEngine.cancel(commandID, expectedRevision, comparisonID, slot?) async throws -> ComparisonReceipt
ComparisonEngine.decide(commandID, expectedRevision, comparisonID, decision) async throws -> ComparisonReceipt
ComparisonEngine.queryReceipt(commandID) async throws -> ComparisonReceipt
ComparisonEngine.state(comparisonID) async throws -> ComparisonProjection
ComparisonEngine.recover() async throws -> ComparisonProjection
ComparisonEngine.retryStorageOnly() async throws -> ComparisonProjection
ComparisonEngine.prepareToQuit() async -> Bool
```

previewID는 저장된 준비 입력/설정과 일대일로 묶는다. UI에서 새 UUID를 매번 만들어 결과 미확인을 숨기지 않는다. 동일 commandID+동일 payload는 저장 receipt 조회이고 side effect0, 동일 ID+다른 payload는 conflict다. receipt 조회를 revision 검사보다 먼저 하고, 새 command는 최종 revision/health/closing/active 비교를 actor에서 다시 확인한다. UI double-click을 막는 것만으로 idempotency를 대체하지 않는다.

한 후보만 다시 호출하는 버튼은 첫 버전에 넣지 않는다. ‘새 비교 만들기’는 사용자 확인 뒤 새 comparisonID/두 attemptID를 만들고 parentComparisonID로 연결한다. 입력을 다시 준비할지 보존된 같은 입력을 쓸지 명시 선택하며, 이전 성공 후보를 새 후보와 조용히 짝짓지 않는다.

## 4. 저장과 실행 순서

### 4.1 별도 sidecar 저장소

```text
<AgentWorkspaceModel.storageDirectory()>/Comparisons/
  owner.json                       # version/storageID, 소유 경로 identity
  runs/<comparisonID>/
    input/manifest.json            # 원문 파일 참조·hash·범위
    input/blobs/<sha256>.utf8       # 원래 bytes, Git/실행 가능 파일 없음
    input/common-prompt.utf8        # 양쪽에 보낸 정확한 공통 본문
    control.json                   # revision/상태/receipt/판단의 단일 commit 지점
    candidates/codex/               # 별도 attemptID/generation
      assistant.chunks             # append된 assistant 원문/경계 기록
      response.utf8                # 확정 최종 응답, 있으면 보존
      protocol.jsonl               # allowlist한 근거 metadata만
      claims.json                  # 로컬 parse/인용 대조의 파생 결과
    candidates/claude/              # 위와 같은 형식, 형제 출력 전달 없음
```

경로는 `--storage-directory`를 따른다. 개인 DB/`AgentTasks/tasks.json`/`ParallelTasks`/연결 workspace의 runtime journal을 읽어 import하지 않는다. sidecar **새 포맷 version1**이며 기존 SQLite/journal schema 변경이나 이전을 요구하지 않는다. 새 저장소 quota/삭제 계약도 기존 purge를 호출하지 않는다.

모든 디렉터리0700·파일0600, 경로와 inode/소유자 검증, `O_NOFOLLOW`·일반 파일·link count1을 검사한다. UUID/hash로 앱이 만든 하위 경로만 사용하며 모델이 출력한 path를 저장 경로로 쓰지 않는다. store lifetime 동안 source와 같은 정책의 별도 writer lease를 잡는다. 두 번째 앱은 읽기 전용 열람만 제공하거나 명시 busy로 끝내며 writer를 추가하지 않는다.

`control.json`의 한 번 원자 교체가 state+receipt+revision+decision의 commit이다. 임시 파일 O_EXCL→write loop→fsync→rename→부모 fsync→readback을 수행한다. artifact를 먼저 기록/fsync하고 길이/hash를 검증한 다음 control이 참조한다. 이 순서는 여러 파일의 원자 transaction이나 갑작스러운 전원 장애의 완전 복구를 뜻하지 않는다.

새 파일의 version/size/hash를 알 수 없으면 빈 저장소로 덮어쓰지 않는다. unknown future version은 지원 안 함으로 차단하고, corruption/missing artifact는 열람 가능 범위와 오류를 표시한다. 자동 format migration·legacy fallback은 없다.

원문 append frame은 `(sequence, byteLength, chunkSHA256, originalBytes)`로 기록한다. control은 마지막으로 fsync된 sequence/누적 길이만 참조하고, 재시작 때 미완성 tail은 partial/orphan으로 남긴다. 파생 claims는 원문 hash/schema version에 묶어 저장한다. 저장된 상태가 아닌 메모리 출력을 읽을 때도 ‘미저장’을 유지한다. 제어 여유까지 소진되면 receipt 성공을 꾸미지 않고 storageBlocked로 처리하되 직접 소유 프로세스의 중단/수거는 시도한다.

### 4.2 실행의 순서와 선행 기록

```mermaid
flowchart TD
  A[커밋/allowlist 준비 · 원본 배타 lease] --> B[불변 bundle publish · source lease 해제]
  B --> C[두 provider 전송 범위/설정 미리보기]
  C --> D[향후 사용자 실행 확인 · command 접수 저장]
  D --> E[정적 capability 검사 · 후보별 READY]
  E --> F[PID identity/launch intent 저장 뒤 GO]
  F --> G[양쪽 handshake 검사 · prompt intent 저장]
  G --> H[최종 세대/취소 검사 뒤 prompt · 출력/종료 저장]
  H --> I[로컬 schema/인용 대조 · 위치 정렬]
  I --> J[사람 판단과 이유 저장]
```

1. `start`는 입력 hash/preview/권한 확인 범위를 재검사하고, queued 두 attempt와 receipt를 저장한다. 이 저장이 실패하면 launcher도 만들지 않는다.
2. 양쪽 adapter의 버전별 정적 capability 근거/인자를 먼저 점검한다. 근거가 없으면 process 준비 전 거절한다. 유효 config/새 thread 설정은 CLI 실행 뒤 확인이 필요하면 아래 GO 뒤, 사용자 prompt 전 attestation으로 분리한다. 해당 관측 API가 없으면 §2.3대로 notProven이다. 정확 turnID는 prompt dispatch 뒤의 event 범위 검증에 사용한다. auth/호환 검사 CLI도 향후 실행 승인 범위에서만 수행한다. 인증 상태 원문·계정 ID·token은 저장하지 않는다.
3. 각 adapter는 `OwnedProcess` READY 경계를 사용한다. `prepareRegistered`의 기존 registration은 cwd/executable/launcher identity를 검증하는 primitive이지 ‘연결 workspace 등록’ API가 아니다. 비교 factory가 private slot cwd에 대한 local registration을 만들며 일반/모바일 registration은 수정하지 않는다. synthetic에서는 기존 임시 root·allowlist 경계를 그대로 사용한다.
4. READY 후 identity와 `launchIntent`를 control에 먼저 저장한다. 최종 health/generation/취소 검사 뒤 동기 GO를 한 번만 보내고 사용자 본문 없이 handshake한다. 양쪽 유효 config/tool/지침/model 계약을 모두 확인해야 `promptIntent`를 저장하고 전송을 시작한다. G-P 실패가 하나라도 있으면 두 사용자 prompt 모두0이고 이미 소유한 CLI를 중단한다. GO 실패/부분 prompt 쓰기는 재전송하지 않는다. dispatch phase는 `ready/launchIntent/cliStarted/promptIntent/promptWritten/turnObserved`로 구분한다.
5. 둘 다 준비되었어도 두 provider에 대한 prompt 전송은 하나의 원자 동작이 아니다. 첫 전송 후 둘째가 실패하면 첫 실행을 지우지 않는다. 한 후보 실행/한 후보 실패 상태로 보존한다. 다른 후보의 답을 후속 prompt에 넣지 않는다.
6. chunk를 순번/attemptID/generation으로 검증하고 원문을 저장한 뒤 projection에 알린다. 최종 응답·protocol 종료·실제 소유 그룹 종료·원문 hash 저장을 모두 확인한 뒤 종료 상태를 저장한다.
7. 같은 engine actor가 terminal callback을 반영한다. 닫힌 generation의 늦은 chunk/완료는 state·사람 판단을 바꾸지 않는다. 범위를 벗어난 이벤트는 내용 없는 진단 counter만 올린다.

Codex 전체 tool 로그와 Claude ANSI 화면을 하나의 ‘원문 응답’으로 합치지 않는다. `assistant.chunks`는 제공자가 내보낸 assistant 메시지의 bytes/순서를 보존하고 `response.utf8`는 protocol이 가리킨 최종 응답만 담는다. stderr/auth 진단은 원문 답변 근거로 저장하지 않는다. 최종 응답을 확인하지 못하면 raw coverage와 `responseUnconfirmed`를 표시한다.

## 5. 실행·형식·입력·사람 판단 상태

실행 상태와 JSON 형식, 인용 일치, source drift, 사람 판단을 하나의 success enum으로 합치지 않는다.

### 5.1 후보 상태 전이

| 조건 | 실행 상태 / 부가 상태 | 결과 의미 |
|---|---|---|
| 접수만 저장 | queued / format pending / coverage missing | 모델 실행/답변 없음 |
| capability/launcher 준비 | preparing | 아직 prompt 전달 증거와 다름 |
| prompt dispatch 시도/정확 turn 시작 | running, dispatch phase 별도 | 비용이 발생했을 수 있음 |
| protocol 정상 종료+소유 그룹 소멸+원문 저장 | exited | CLI 종료를 관찰함. 사용자 목표 성공은 아님 |
| exited+완전 최종 응답+JSON 유효 | format valid / coverage complete | 비교 가능한 응답. 지적의 진실성 미판정 |
| exited+형식 위반/엉뚱한 inputID | format invalid | 원문 보존, 자동 보정/추가 호출0 |
| 최종 응답 경계 미확인 | responseUnconfirmed / partial 또는 missing | PTY 출력이나 exit0만으로 완성 응답이 되지 않음 |
| 확정 auth/tool/limit/provider/timeout/출력 상한 오류 | failed + 분류 가능한 reason | 분류 근거가 없으면 providerUnknown. 문자열만 보고 auth로 단정하지 않음 |
| 취소 접수 | stopping + cancelRequested | 종료 확인 전 cancelled 아님 |
| 취소 뒤 소유 그룹 종료와 저장 확인 | cancelled, 기존 부분 출력 보존 | 이미 사용한 usage는 유지 |
| dispatch 뒤 연결 단절/종료·저장 결과 불확실 | unknown | 프로세스 부재를 답변 성공/실패로 바꾸지 않음 |

`no_findings`와 `abstain`은 유효한 **응답 결론**이며 execution failure가 아니다. 실패 reason은 `unsupportedCapability/auth/toolForbidden/timeout/limit/providerUnknown/outputLimit/storage`를 기본으로 두고 원래 관측 범위를 기록한다. provider가 알려주지 않은 상세 원인은 unknown이다.

### 5.2 집계 우선순위

usable 후보 = `execution=exited && format=valid && coverage=complete`에 더해 해당 input/원문 hash·capability attestation·selectionVerified가 유효한 후보다. selectionVerified는 model/effort 각각에 대해 명시 요청과 effective 관측이 같거나 사용자가 providerDefault를 선택했을 때만 참이다. 기본값을 선택하고 실제 보고가 없으면 effective는 unknown으로 표시한다. 명시 요청의 적용을 확인하지 못하면 usable이 아니다. 인용 하나의 불일치는 후보의 JSON 유효성과 분리한다. 잘못된 인용은 그대로 보이고 결함 검증 성공으로 표시하지 않는다.

1. 저장소 차단 또는 input missing/corrupt면 새 판단/실행을 차단한다. 기존 표시 가능한 원문은 보존한다.
2. 미해소 unknown이 있으면 전체 `unknown`이다. 한쪽 usable이어도 정상 비교로 표시하지 않는다.
3. 활성 preparing/running/stopping이 있으면 `preparing/running`이다. 먼저 끝난 답만 미리 볼 수 있다.
4. 활성/unknown이 없고 usable2개면 `comparable`, usable1개면 `degraded`(‘결과 1/2개 · 독립 비교 미완성’), usable0개면 `unavailable`이다. 두 후보 모두 확정 취소된 경우 `cancelled`다.
5. source drift는 이 집계와 **별도 badge**다. `comparable + changed`도 가능하며 ‘저장된 커밋 범위에서 비교 가능 · 현재 코드와 다름’으로 표시한다. STALE을 실행 실패로 덮어쓰지 않는다.

### 5.3 취소·timeout·종료 경합

- 전체/개별 취소를 지원한다. command receipt와 cancelRequested를 먼저 저장하고 미시작 slot의 GO를 차단한다. 취소 command 접수와 프로세스 종료 완료를 구분한다.
- actor가 취소보다 먼저 terminal 결과를 저장했다면 그 결과를 유지한다. 취소가 먼저 저장됐고 뒤늦게 완성 응답이 와도 raw는 보존하되 해당 attempt는 취소된 결과로 유지한다. renderer/화면 도착 순서로 승자를 정하지 않는다.
- 같은 앱 세션에서 보유한 `OwnedProcess`만 중단한다. 정확한 Codex thread/turn interrupt, 이어 직접 소유 그룹의 SIGINT→SIGTERM→SIGKILL을 5초 안에서 확인한다. PID/시작 시각/UID/boot/PGID를 확인하지 못한 대상에 signal을 보내지 않는다. 종료 ACK만으로 그룹 소멸을 간주하지 않는다.
- timeout도 같은 종료 경로를 쓰되 reason=timeout이다. deadline 후에도 종료 확인이 없으면 unknown이고 새 실행은 차단한다. 느린 모델의 품질이 낮다는 라벨/점수는 없다.
- 한 후보 실패/개별 취소는 다른 후보를 자동 재시작/취소하지 않는다. 전체 취소나 저장소 고장은 양쪽에 전파한다. 어느 경우에도 평가자/보정 모델을 시작하지 않는다.
- 창/영역 전환은 관찰만 분리한다. 앱 Quit는 새 command를 막고 두 후보 중단·저장·수거를 모두 확인한다. 하나라도 미확인이면 Quit를 허용하지 않고 현재 오류를 보인다. 강제 종료를 안전 종료로 기록하지 않는다.

### 5.4 저장 실패와 재시작

| 실패/경계 | 복구 계약 |
|---|---|
| 시작 control 저장 실패 | 실행0, 기존 파일 보존, 저장만 재시도 가능 |
| READY 후 identity/intent 저장 실패 | GO0, 직접 소유 READY child만 종료/수거 |
| dispatch/출력 중 저장 실패·quota | sticky storageBlocked, 새 prompt/판단 차단, 직접 소유 두 후보 중단 시도. 메모리 출력은 ‘미저장’으로 표시 |
| rename 성공 후 부모 fsync/readback 실패 | 성공으로 응답하지 않음. 같은 ID receipt/readback을 조사하고 자동 효과 재실행0. receipt 존재와 durability 확인을 분리 |
| artifact만 있고 control에 참조 없음 | 자동 채택/삭제하지 않음. 보존된 orphan artifact로 표시, 원래 control을 기준으로 열람 |
| control이 참조한 artifact/hash가 손상 | 결과/인용 검증 비활성, bytes를 정상 원문으로 표시하지 않음. reset/빈 저장 덮어쓰기 없음 |
| 재시작 때 queued/preparing, promptIntent 없음 | 사용자 prompt notDispatched 근거로 표시하되 살아 있는/미확인 launcher는 차단 대상으로 유지. CLI를 자동 준비하지 않음 |
| 재시작 때 promptIntent 있음, terminal commit 없음 | UNKNOWN. PID가 없더라도 provider에 요청이 갔을 가능성을 유지 |
| 이전 프로세스 있음/신원 관측 불가 | 새 실행 차단·소유 실행 확인 안내. 자동 kill·강제 lease 해제0 |
| 이전 프로세스 부재를 확인 | processResolved만 표시. UNKNOWN 답변 상태는 유지. 사용자 확인 뒤 별도 새 비교 가능 |
| ‘저장만 재시도’/‘기록 다시 읽기’ | 원래 ID/상태의 저장·readback만 수행. GO/turn/start/모델 호출0 |

OS flock가 풀린 사실은 이전 모델 실행의 미전송 증명이 아니다. 재시작은 현재 engine instance가 이전 process handle을 소유하게 만들지 않는다. 저장된 PID만으로 중단 기능을 복구하지 않는다. 새로운 비교는 미해소 프로세스 차단이 해소되고 사용자 실행 확인을 다시 받은 뒤에만 가능하다.

## 6. 응답 schema·인용 대조·사람 판단

### 6.1 후보에게 요청하는 JSON v1

다음은 합성 응답 형식 예시다. `input_id`는 실제 요청 digest로 대체한다. 후보가 output의 검증 상태를 직접 선언하는 field는 없다.

```json
{
  "schema_version": 1,
  "input_id": "<실제 inputID>",
  "outcome": "findings",
  "summary": "입력된 범위에서 확인한 위험입니다.",
  "claims": [
    {
      "id": "c1",
      "kind": "inference",
      "text": "이 경로는 응답 유실 뒤 중복 실행 가능성을 검토해야 합니다.",
      "citations": [
        {
          "snapshot_id": "<실제 snapshotID>",
          "path": "Sources/Retry.swift",
          "start_line": 2,
          "end_line": 3,
          "quote": "send(request)\nretry(request)"
        }
      ]
    }
  ],
  "unknowns": ["호출자가 접수 조회를 하는지는 선택 범위에 없습니다."]
}
```

outcome은 `findings/no_findings/abstain`, kind는 `fact/inference/recommendation`이다. findings에는 claim1개 이상, 나머지 outcome에는 claims0개를 요구한다. claim ID는 후보 안에서 고유한 `c1`~`c999`이고 slot/attemptID와 합쳐 식별한다. claim마다 citations0개도 허용하되 ‘근거 없음’으로 표시한다. summary/unknowns는 원문 데이터이며 검증된 요약이 아니다.

parser는 complete final UTF-8 response 한 개에서 공백만 제거한 **단일 JSON object**를 읽는다. 앞뒤 설명·여러 object·Markdown fence·duplicate key·알 수 없는 field/version·초과 수/길이·다른 inputID를 거절한다. 모델 repair/정규식으로 가장 그럴듯한 JSON 선택/번역·의미 보정은 하지 않는다. 원문 bytes는 항상 남긴다. schema_invalid는 execution=exited일 수 있으며 CLI exit와 구분한다.

### 6.2 로컬 인용 검증

`ComparisonCitationValidator`만 `matched/mismatched(reason)/unverifiable(reason)`를 생성한다.

1. snapshotID·manifest hash부터 검사한다. manifest에 있는 exact path인지 확인하며 live checkout으로 fallback하지 않는다.
2. 경로 정규화 검사는 입력과 같은 정책을 쓴다. URL decoding·`file://`·절대경로·`..`·symlink를 따라가는 동작은 없다. 파일을 열 때는 앱 소유 blob hash 경로만 사용한다.
3. 줄 번호는1부터, `start ≤ end ≤ lineCount`다. byte `LF`를 기준으로 줄 시작 offset을 계산한다. CRLF는 원래 bytes로 보존하고 마지막 line terminator만 발췌에서 제외한다. 내부 줄바꿈/공백/Unicode는 정규화하지 않는다. trailing LF는 가짜 빈 마지막 줄을 만들지 않으며 빈 파일은 lineCount0이다.
4. 해당 전체 줄 범위에서 마지막 LF 또는 CRLF 한 개만 뺀 bytes와 JSON quote를 decode한 UTF-8 bytes가 정확히 같은지 검사한다. 부분 문장·공백 축약·`…`는 일치로 인정하지 않는다.
5. path/range/quote 차이는 mismatched와 구체 reason, 원문/파일 부재·손상은 unverifiable이다. claim에 citation이 없으면 근거 없음이다. 외부 URL/테스트 실행 주장에는 첫 버전이 근거 확인을 제공하지 않는다.

matched는 **파일·줄·발췌 일치**다. 원인·기여·심각도·실제 버그·테스트 통과의 증거로 승격하지 않는다. 인용 불일치를 몰래 수정하지 않고 모델이 쓴 quote와 snapshot의 실제 줄을 함께 보여 준다.

### 6.3 위치 정렬과 원문 UI

- 두 후보의 원래 주장 순서/ID를 보존하고 별도 view에서 `(정확 path UTF-8, start, end, slot, claimID)`로 정렬한다. 유효한 위치가 있는 첫 citation을 anchor로 사용한다. quote 불일치도 라벨과 함께 같은 위치를 볼 수 있다.
- exact path/start/end가 같은 항목만 이웃해 표시한다. ‘같은 인용 위치’라는 제목을 쓰고 합의·중복 결함·우승 주장을 만들지 않는다. 다른/없는 위치는 ‘위치로 정렬할 수 없는 주장’에 그대로 둔다. 하나의 주장에 여러 citation이 있어도 주장 자체를 여러 개로 세지 않는다.
- raw 응답 버튼과 저장된 commit 파일의 줄 보기로 언제든 돌아간다. 모델 출력은 plain text로 렌더링하고 HTML/명령/자동 URL 열기를 실행하지 않는다. 표시 범위를 생략하면 전체 원문 보기를 제공하고 생략을 밝힌다.
- 첫 화면에서 프로젝트/commit·파일·질문·기준·두 후보 설정을 입력할 수 있다. 실행 중에는 후보별 상태/경과/중단, 종료 후에는 두 응답과 원문·인용·판단 입력을 같은 작업 흐름에 둔다. 새 랜딩 페이지·대시보드·빈 프리셋 메뉴는 만들지 않는다.
- 두 열이 들어가지 않는 창 너비에서는 후보 전환을 제공하되 상태/입력ID/현재 snapshot 표시를 유지한다. 완전한 블라인드 실험이나 임의 순서 교환은 이번 UI의 보장 사항이 아니다.

### 6.4 사람 판단 저장

기본 선택은 비어 있다. `Codex 채택/Claude 채택/일부 채택/기각/보류`와 이유를 기록하고 원문을 수정하지 않는다. 보류/기각도 정상 판단이다.

- 전체 후보 채택은 comparable 상태에서만 가능하다. no_findings/abstain 답변도 선택할 수 있으나 ‘결함 없음 확인’으로 표현하지 않는다.
- degraded에서는 유효 후보의 특정 claim만 일부 채택하거나 기각/보류할 수 있다. 전체 우열 선택은 차단하고 ‘한 결과만 확인한 부분 판단’이라고 저장한다. 형식 위반/partial/UNKNOWN 응답은 원문 열람과 보류 이유만 기록할 수 있다.
- 일부 채택은 유효한 `(attemptID, outputHash, claimID)` 최소1개와 이유가 필요하다. 양쪽 claim을 선택해도 하나의 일관된 답으로 병합하지 않는다. 서로 충돌하는 선택은 사용자가 기록한 항목으로 남긴다.
- 저장 시 revision·inputID·output hash·현재 상태를 다시 검사한다. 늦은 callback/새 비교/선택 전환은 이전 판단의 대상을 바꾸지 않는다. 판단 변경은 새 decisionID와 supersedes로 이력 보존한다.
- source drift는 준비·시작·종료·판단 직전에 로컬에서 관측한다. HEAD/선택 경로의 현재 bytes가 커밋과 다른지, 이전 관측과 달라졌는지를 별도로 표시한다. 변경 목록/현재 본문은 provider에 추가 전송하지 않는다. 경로를 안전하게 읽지 못하면 unavailable이며 ‘현재와 동일’로 표시하지 않는다. 무시/선택 밖 전체 repository의 동등성을 보장하지 않는다.
- drift changed/unavailable이면 채택/일부 채택 전에 ‘저장된 커밋 범위에 대한 판단’ 확인을 요구하고 그 시각/관측을 저장한다. bundle 자체가 corrupt/missing이면 채택은 차단한다. 시간만으로 유효하다고 간주하는 TTL은 없다. 오래된 날짜·기준점·최근 확인 시각을 표시하며 자동 재실행하지 않는다.
- 판단 저장은 실행·fix·experience·Ploc 전송·모바일 승인·사용자 목표 완료와 연결하지 않는다. ‘테스트로 확인’ 증거 field는 첫 버전에서 만들지 않는다.

## 7. 관측값과 사용량

각 attempt에 queued/prepared/dispatch/첫 출력/terminal/정리/저장 시각과 monotonic duration, CLI version, 요청/effective model·effort, policy/capability evidence, input/response hash, 종료/오류/취소 사유를 기록한다. 개인 계정 ID·token·인증 출력은 제외한다.

usage는 `value? + source + observedAt + completeness`로 모델링한다. 입력/출력/cache/token·provider 비용 추정치를 혼합하지 않고 원래 단위로 저장한다. 미제공·누락은 unknown이다. 한쪽만 알면 ‘알려진 사용량 + 1개 미확인’으로 표시하고 합계0·정확한 금액으로 만들지 않는다. 후보 duration 합과 비교 wall duration도 구분한다. 서로 다른 tokenizer의 token 숫자는 동일 작업량/품질 순위가 아니다. 추가 원격 telemetry는 없다.

## 8. 파일별 구현 순서

아래는 **향후 구현 승인 뒤** 순차 실행할 목록이다. 모든 task는 실패하는 회귀를 먼저 추가하고 해당 filter의 RED를 확인한 뒤 최소 구현해 GREEN으로 만든다. 파일이 아직 없으므로 예상 RED는 ‘신규 타입/API 부재’이고 기존 테스트 실패와 구분한다. commit 단계는 사용자 요청이 있을 때만 별도 수행한다.

### T0. 승인/분기와 capability 조사 고정

**읽기:** 이 문서, `AGENT_RULES`, context3파일, §1.1 코드, `Package.swift`, 현재 status. **기록:** 향후 `docs/happy-comparison-validation.md` 신규. 의존 없음.

- [x] 같은 checkout의 당시 변경/별도 G6 활동을 다시 확인하고 이 요청의 파일 소유 범위를 고정한다. 현재 문서가 구현 승인인지 추정하지 않는다.
- [x] §2의 기본값과 실제 구현 범위를 승인된 요청에 대조한다. build/CI/schema/mobile 파일 변경 필요가 생기면 이 계획 밖 영향으로 보고한다.
- [x] 비교에 사용할 각 CLI 버전/공식 schema·tool 설정의 확인/미확인 근거를 읽고 G-P 증거 표를 작성했다. 설치 버전은 실기 미승인이므로 미검증이며, 실모델 활성화는 차단한다.

**수용:** 원본 승인 범위·제공자 capability의 확인/미확인이 표로 남고, 설치 CLI를 모델0 합성 실행과 혼동하지 않는다.

### T1. 고정2개 모델·digest·순수 상태 규칙

**신규:** `Sources/PlocCore/ComparisonModels.swift`, `tests/PlocCoreTests/ComparisonModelsTests.swift`. 의존 T0.

- [x] digest framing의 길이 경계·정렬·root/timestamp 독립성, model/effort 변경 시 planDigest 변경 테스트를 추가했다.
- [x] §3 타입과 `ComparisonProjection.derive(record:inputState:)`를 추가했다. 전달·실행·형식·coverage·drift·사람 선택 field를 분리한다.
- [x] usable2/1/0·UNKNOWN 우선·valid abstain/no_findings·stale 별도 표시와49조합/판단 차단의 table test를 작성했다.
- [x] `swift test --filter ComparisonModelsTests`에서 신규 API 부재 RED→GREEN, 빈 명시 모델의 assertion RED→GREEN을 확인했다. 집중6개 통과이며 전체 제품 검증은 아니다.

순수 집계의 필수 oracle:

```text
exited/valid/complete + exited/valid/complete -> comparable
exited/valid/complete + failed(timeout)/pending/partial -> degraded
exited/invalid/complete + failed(auth)/pending/missing -> unavailable
exited/valid/complete + unknown/valid/partial -> unknown
comparable + sourceDrift=changed -> comparable, drift badge retained
```

**수용:** success 하나로 위 조합이 합쳐지지 않는다. 기존 Codable enum/manifest/schema를 수정하지 않는다.

### T2. 커밋 allowlist 입력 준비

**신규:** `Sources/PlocCore/ComparisonInput.swift`, `tests/PlocCoreTests/ComparisonInputTests.swift`. 의존 T1.

- [x] `ComparisonInputBuilder.prepare`·`ComparisonPathPolicy`·`ComparisonInputLimits`를 만들기 전에 작은 임시 Git repo fixture로 소스/index/HEAD/설정 불변 테스트를 작성한다.
- [x] §2.1의 ref→tree→blob 읽기와 SHA256 manifest·line index를 구현한다. `BoundedCommand`의 String 변환을 바이너리 무손실 reader로 착각하지 않는다. v1에서 유효 UTF-8/NUL 없음이 확인된 text만 round-trip하고 출력 truncation은 실패로 처리한다.
- [x] symlink/gitlink/filter/LFS/binary/invalid UTF-8/큰 파일/없는 경로/경로 충돌/민감 경로를 거절한다. 외부 path sentinel은 읽거나 prompt에 넣지 않는다.
- [x] dirty/staged/untracked/ignored 현재 bytes를 바꿔도 고정 commit bundle이 같고, 선택 commit이 다르면 digest가 달라지는 검증을 추가한다. builder 도중 HEAD가 바뀌어도 최초 OID 파일만 포함되거나 명시 실패해야 한다.
- [x] 기존 `WorkspaceLease`를 source capture 중만 쓰고 publish 뒤 해제하는 테스트를 작성한다. 기존 writer가 있을 때 준비 실패·writer lease 정책 불변을 확인한다.
- [x] `swift test --filter ComparisonInputTests`에서 RED→GREEN을 확인한다.

**수용:** 두 요청에 넣을 파일 bytes가 hash까지 같고, 원본 쓰기/Git metadata 변경/일부 파일 조용한 누락0이다.

### T3. strict 응답 parser·인용·결정적 정렬

**신규:** `Sources/PlocCore/ComparisonResponse.swift`, `Sources/PlocCore/ComparisonCitation.swift`, `tests/PlocCoreTests/ComparisonResponseTests.swift`, `tests/PlocCoreTests/ComparisonCitationTests.swift`. 의존 T1/T2.

- [x] §6.1의 완전 JSON·타입/개수/길이·duplicate key·inputID·outcome 관계를 검사하는 `ComparisonResponseParser.parse`를 테스트부터 구현한다. 원문은 인자로 받은 immutable bytes로 유지한다.
- [x] `ComparisonCitationValidator.validate`를 byte/line index 기반으로 구현한다. `matched` 판정 oracle은 LF/CRLF·한글·끝 newline/빈 파일·out of range·없는 path·다른 snapshot·정확 quote다.
- [x] `ComparisonAlignment.rows`는 location tuple만 정렬한다. 같은 위치의 반대 주장2개가 그대로 남고 합의/의미적 dedup이 생기지 않는 회귀를 추가한다.
- [x] `swift test --filter 'Comparison(Response|Citation)Tests'`에서 RED→GREEN을 확인한다.

정확 비교 회귀의 핵심 Swift assertion 형태(테스트 fixture가 만드는 실제 input/snapshot ID 사용):

```swift
#expect(parsed.claims.count == 2)
#expect(checks.map(\.status) == [.matched, .mismatched])
#expect(rows.flatMap(\.claims).count == 2) // 같은 위치라도 주장 보존
```

**수용:** 인용 일치는 claim 진실성/테스트 통과 field를 만들지 않는다. malformed 응답으로 추가 모델/자동 JSON repair0이다.

### T4. sidecar store·receipt·원문 보존

**신규:** `Sources/PlocRuntime/ComparisonStore.swift`, `tests/PlocRuntimeTests/ComparisonStoreTests.swift`. 의존 T1~T3.

- [x] `ComparisonStore.open/load/commit/appendOutput/finalizeArtifact/queryReceipt`를 구현하기 전, fault injection을 `afterArtifactSync/beforeControlRename/afterControlRename/beforeDirectorySync/readback` 경계에 둔 실패 테스트를 작성했다.
- [x] private 경로/owner·writer lease·원자 control 교체·artifact hash·quota/제어 여유를 구현했다. 기존 `RuntimeStoragePolicy`/`AgentTaskStore` 크기 제한은 변경하지 않았다.
- [x] 같은 ID+hash receipt 조회/다른 hash conflict·stale revision·double writer·원문 orphan/hash 손상·미래 version·symlink/hardlink·권한 위반·ENOSPC 주입을 검사했다. 폴더 교체 후 외부 쓰기, 같은 revision의 외부 변경 덮어쓰기, quota 우회 재시도의 assertion RED→GREEN도 확인했다.
- [x] 저장 실패는 sticky storageBlocked이며 저장만 재시도한다. 초기 commit/append의 같은 control/receipt를 보존하고 새 비교의 commandID 중복도 거절한다. 개인 자료 대신 합성 legacy DB sentinel의 불변만 검사했다.
- [x] `ComparisonStoreTests` 신규13개와 Core27개, 집중40개 exit0을 확인했다. 실제 디스크 고갈·전원 장애·전체 Swift/build/native 결과는 아니며 상세는 [검증 기록](happy-comparison-validation.md)을 따른다.

**수용:** 접수 state+receipt+revision이 한 control commit이며, 손상/rename 불확실성을 새 빈 기록이나 재실행으로 숨기지 않는다. crash/power-loss 일반 보장은 하지 않는다.

### T5. 비교 엔진·취소·재시작을 무모델로 검증

**신규:** `Sources/PlocRuntime/ComparisonEngine.swift`, `Sources/PlocRuntime/ComparisonExecution.swift`, `tests/PlocRuntimeTests/ComparisonEngineTests.swift`, `tests/PlocRuntimeTests/ComparisonFixture.swift`. 의존 T4.

`ComparisonCandidateExecution.prepare`는 `ComparisonPreparedCandidate`를 반환한다. handle은 `identity`, `start()`(동기), `collect()`(async), `interrupt()`(async), `stop()`(소유 그룹 부재 확인)을 가진다. prompt/slot/spec/입력ID 외 형제 결과를 받는 인자는 없다. 이 타입은 비교 전용이고 기존 `RuntimeExecutionContext`를 가짜 journal에 연결하지 않는다.

- [x] actor engine에 §3.3 API를 추가하기 전, scripted fake handle의 READY/GO/prompt/종료 latch와 launch/turn counter를 만들었다. `ComparisonFixture`는 private temp repo/store, fake clock, 저장 원문 sink, injected store failure를 소유하며 자신이 만든 경로만 정리한다.
- [x] 양쪽 준비→각 intent 저장→최종 check→GO·generation 고정 callback·정확 receipt 조회를 구현했다. 재진입 await 뒤 health/revision을 재검사한다.
- [x] 활성2·한쪽 형식 위반/전송 불확실·전체/개별 취소·timeout·cancel-before-GO·terminal-before-cancel·late callback·저장 실패시 양쪽 중단을 검사했다.
- [x] dispatch cut point별 `recover()`에서 prepare/start/turn/kill counter0과 absent/present/unverified를 확인했다. identity 없는 preparing은 미해소 UNKNOWN이다.
- [x] 기존 `OwnedProcess.prepareSynthetic`·exact `CommandExecutionPolicy` allowlist 합성 자식2개로 READY 취소/GO 후 중단·PID/PGID 부재·FD0을 확인했다. sandbox 안 boot 조회 실패를 기록하고 허용된 sandbox 밖에서 검증했다.
- [x] 신규 API 부재 RED와 경계 assertion RED→GREEN 후 engine29개를 포함한 집중69개, 기존 경계15개가 통과했다. [실제 검증과 남은 T6/T7 연결](happy-comparison-validation.md)을 따른다.

**수용:** 복원/저장 재시도/동일 ID 재요청의 추가 모델/GO0, 미확인 종료의 UNKNOWN 보존, 형제 출력의 교차 전달0이다.

### T6. 제공자 어댑터와 G-P 차단

**실제 상태:** synthetic-v1 전용 구현·무모델 집중83개/기존 경계30개 통과. installed 정책은 not-proven으로 차단하며 설치 CLI 지원은 주장하지 않는다. fixture cwd에는 기존 prepareSynthetic 경계상 fixture 실행 파일만 존재하므로 빈 cwd 증거는 미검증이다. [실제 결과/제약](happy-comparison-validation.md)을 따른다.

**신규:** `Sources/PlocRuntime/ComparisonLaunchPolicy.swift`, `Sources/PlocRuntime/ComparisonCodexExecution.swift`, `Sources/PlocRuntime/ComparisonClaudeExecution.swift`, `Sources/PlocRuntime/ComparisonProtocolCandidate.swift`, `tests/PlocRuntimeTests/ComparisonProviderTests.swift`. 의존 T5. 기존 `CodexProvider`/Claude PTY는 변경하지 않는다.

- [x] 합성 Codex RPC·Claude print fixture가 argv/env/cwd/prompt hash와 event를 기록하도록 만든다. auth/status 원문은 fixture synthetic 값만 사용한다.
- [x] §2.3 인자/config·version 증거 검사, 새 session/turn·requested/effective model/effort·입력 byte 동일성을 구현한다. CLI adapter는 알려진 protocol 버전만 허용하고 missing capability는 지원 안 함으로 처리한다.
- [x] `config`가 unsafe·MCP가 enabled·tool 집합 미확인·managed hooks 잔존·원치 않은 지침·사전 attestation 없음의 fixture에서 **사용자 prompt 전송 전 거절**을 검증한다. 실제 응답의 모델/effort 불일치·unknown event·외부 thread·부분 stdin 쓰기처럼 전송 뒤 알게 되는 위반은 중단+실패/UNKNOWN으로 남긴다. 모델 보고가 없는 경우는 unknown으로 표시하고 명시 선택 적용을 입증 못 하면 usable에서 제외한다.
- [x] tool/requestUserInput·자동 follow-up·수정/command item이 오면 실행/승인하지 않고 중단한다. 이벤트를 본 뒤 중단하는 것은 이미 금지 tool이 실행되지 않았다는 증명으로 사용하지 않는다. 사전 capability gate가 별도로 필요하다.
- [x] Codex final assistant item reset/완료 누락, Claude result 누락/exit0·limit/error·여러 assistant 메시지·usage 미제공을 검사한다. 미확인 응답을 valid로 parse하지 않는다.
- [x] `swift test --filter ComparisonProviderTests` 및 기존 `swift test --filter 'CodexAdapterTests|ClaudePTYTests|RegisteredProcessTests|RegisteredManifestTests|CommandExecutionPolicyTests'`로 합성 GREEN과 기존 경계 회귀를 확인한다.

**수용:** 전송할 prompt·원문 범위·선택 모델이 보존된다. 합성 GREEN 뒤에도 설치 CLI G-P는 별도 미검증이다. 미확인 버전의 실제 실행 버튼은 비활성이다. v1 registration/launcher/C 파일·모바일 gate를 바꿀 필요가 생기면 이 task를 확대하지 말고 별도 영향 검토로 돌린다.

### T7. 데스크톱 projection·원문·사람 판단·앱 수명

**신규:** `Sources/PlocDesktop/ComparisonWorkspaceModel.swift`, `Sources/PlocDesktop/ComparisonWorkspaceView.swift`, `tests/PlocDesktopTests/ComparisonWorkspaceTests.swift`. **최소 수정:** `Sources/PlocDesktop/PlocDesktopApp.swift`의 owner/영역 진입/`WorkspaceAppDelegate` 종료 집계. 의존 T6.

- [x] model은 단일 engine projection만 받도록 작성하고 fake engine으로 UI 상태/선택/commandID 보존 테스트를 먼저 추가한다. 기존 connected coordinator/작업별 actions에 comparison을 추가하지 않는다.
- [x] 앱 시작에는 기존 sidecar가 있을 때만 복원하고, 새 비교 준비 전에는 새 저장소/CLI를 만들지 않는다. 새 창/재복원으로 engine writer가 중복 생성되지 않는지 확인한다.
- [x] 같은 질문 비교 진입과 준비→전송 범위 확인→실행→원문/인용→판단 저장의 UI를 구현한다. G-P 미확인·degraded·UNKNOWN·저장 실패·drift 문구/버튼 조건은 §5/6을 따른다.
- [x] stale revision/선택 전환/늦은 응답/보류/일부 채택/판단 이력·원문 viewer가 현재 checkout을 대신 열지 않는지 테스트한다. 모델이 만든 path/link는 자동 열지 않는다.
- [x] `PlocDesktopApp`에서 comparison owner를 한 번 만들고 Quit에 `prepareToQuit()` 결과를 합친다. 창/영역 전환·다시 열기로 process가 생기지 않는지 검사한다. 하나 실패해도 다른 owner의 drain은 모두 시도한다.
- [x] 비교 전용 `--comparison-read-only` 시작 옵션을 추가해 start/provider 탐색을 막고 저장된 비교만 연다. `ComparisonWorkspaceTests.nativeReadOnlyFixture`는 명시한 private temp root에 comparable/degraded/UNKNOWN 합성 기록을 준비한다. `PLOC_UI_EXPORT=1`과 `PLOC_COMPARISON_UI_ROOT`가 둘 다 지정됐을 때만 보존하고, 비어 있지 않은 임의 경로나 개인 저장소에는 쓰지 않는다. 기존 `--runtime-synthetic-*` 옵션의 의미는 변경하지 않는다.
- [x] `swift test --filter ComparisonWorkspaceTests` 및 기존 `swift test --filter 'WorkspaceNavigationTests|WorkspaceGuidanceTests|ConnectedWorkspaceTests|ParallelWorkspaceTests|CLIExecutionBoundaryTests'`를 실행한다.

**수용:** 사람이 저장한 판단과 모델 결론/인용 일치가 구분되고 자동 실행/모바일/경험 연결0이다. 기존 화면의 새 작업/병렬/Android 연결 동작은 유지한다.

### T8. 합성 통합·문서·롤백 점검

**신규 기록:** `docs/happy-comparison-validation.md`. **향후 최소 수정:** `README.md`의 실제 사용/제한, context의 실제 완료/남은 gate만. 의존 T7.

- [x] §9 fixture matrix를 전체 실행하고 실제 pass/fail/skip 수, 실행 command, 테스트한 경계를 기록한다. 기존 과거 통과 수를 재사용하지 않는다.
- [x] 앱 build 뒤 임시 저장소/합성 fixture로 원문·긴/좁은 창·키보드 접근·오류/취소·Quit를 확인한다. 실제 native 조작을 못 하면 코드/단위 검증과 구분해 남긴다.
- [x] §10 수용 기준과 §11 롤백을 검사한다. 기능 진입을 비활성화한 뒤 새 sidecar만 보존되는지, 기존 DB/journal/원본/G6 파일 hash가 바뀌지 않았는지 확인한다.
- [x] 실행 검증 문서에는 ‘무모델 구현 검증’과 ‘설치 CLI G-P/실사용 미승인’을 따로 표시한다. 새 구현 요청이 실제 모델 gate를 자동 해제한 것으로 쓰지 않는다.

## 9. 합성 fixture와 검증 명령

### 9.1 최소 회귀 matrix

정적 payload는 `tests/fixtures/comparison/`에 공유 가능한 합성 값만 추가한다. Git 저장소/CLI 실행 파일/실패 latch는 각 테스트가 private temp에 생성한다. 계정/개인 경로/실제 응답/원문 fixture는 추가하지 않는다.

| 묶음 | fixture 또는 조건 | 기대 |
|---|---|---|
| 입력 | `Retry.swift` LF/CRLF·한글·빈/끝 newline·공백 경로·32/33파일·16 KiB 경계 | byte/줄 정확성, 상한+1 거절 |
| 입력 보호 | `.env`, private JSON/key·symlink/gitlink/LFS/binary/invalid UTF-8·외부 sentinel·NFC/case 충돌 | 내용 전달/외부 읽기0, 명시 거절 |
| commit 고정 | 준비/실행 중 source dirty/HEAD 교체·object 소실·Git 연결 변경·기존 source lease | 처음 OID 유지 또는 준비 실패, 현재 변경 제외 표시 |
| 응답 | `valid-codex.json`, `valid-claude.json`, `abstain.json`, `no-findings.json`, `malformed.txt`, `wrong-input.json`, `duplicate-key.json` | 유효 결론과 schema 실패 분리, 원문 보존 |
| 인용 | 같은 위치의 반대 주장·틀린 quote/range/path/snapshot·path escape·손상 blob | 위치만 정렬, matched/mismatched/unverifiable 분리 |
| 실행 | 둘 정상/한쪽 auth·limit·timeout·capability 실패/중간 단절/응답 경계 없음/출력 초과 | comparable/degraded/unavailable/UNKNOWN, usage unknown 보존 |
| 경합 | 취소 전/후 terminal commit·cancel-before-GO·시작 double-click·같은 ID 다른 hash·stale revision·late generation | 중복 effect0, 이미 저장한 결과 보존 |
| 저장 | 각 fault cut point·ENOSPC·permission·quota·orphan·미래 version·hash 손상·double writer | 새 실행 차단·원본 보존·저장 재시도만 |
| 복구 | intent 전/후 종료·PID absent/present/reused/unverified·다른 boot | 자동 prepare/GO/prompt/kill0, 보수적 차단 |
| UI/판단 | 결과1/2·invalid/partial·보류·원문 viewer·drift·판단 뒤 출력/선택 전환·Quit 실패 | 사람 판단 대상 불변, 성공/우열 오표시0 |

테스트 fixture shell/Python은 설치 CLI를 흉내 내는 프로세스다. 모델이나 계정 연결이 아니다. `CommandExecutionPolicy.$allowedTestExecutables`는 fixture/launcher exact path에만 TaskLocal로 부여한다. `allowsLiveCLI`는 무모델 suite에서 사용하지 않는다.

### 9.2 향후 구현 때 실행할 command

repository root에서 순차 실행한다. 이 문서 작성 세션에서 실행한 제품 테스트가 아니다.

```sh
swift test --filter ComparisonModelsTests
swift test --filter ComparisonInputTests
swift test --filter 'Comparison(Response|Citation)Tests'
swift test --filter ComparisonStoreTests
swift test --filter ComparisonEngineTests
swift test --filter ComparisonProviderTests
swift test --filter ComparisonWorkspaceTests
swift test
bash scripts/build-macos.sh
git diff --check
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
```

기대: 각 RED→GREEN 회귀와 최종 전체 Swift failure0, 기존 live suite는 opt-in이 없으면 실행 안 됨, build exit0, diff/ctx 오류0. 첫 실행 때 새 filter가0 test면 성공으로 인정하지 않는다. `PLOC_M1_LIVE` 등 기존 live opt-in은 설정하지 않는다. Python 수집기/모바일/CI를 변경하지 않으므로 해당 전체 suite는 기본 필수가 아니다. 공통 경계에 실제 회귀가 드러나면 범위/이유를 먼저 기록하고 필요한 검증만 추가한다.

앱 합성 native 확인은 [README](../README.md#같은-입력으로-비교-검토)의 private 임시 저장소 방식으로 수행한다. 아래 fixture와 읽기 전용 옵션을 구현했으며 전체 검증은 `swift test --no-parallel`로 부하를 분리해 확인했다.

```sh
ploc_comparison_test_dir="$(mktemp -d /private/tmp/ploc-comparison-ui.XXXXXX)"
PLOC_UI_EXPORT=1 PLOC_COMPARISON_UI_ROOT="$ploc_comparison_test_dir" \
  swift test --filter nativeReadOnlyFixture
open .build/PlocDesktop.app --args --storage-directory "$ploc_comparison_test_dir" --comparison-read-only
```

읽기 전용 native 확인은 이미 저장한 합성 결과/오류/판단 UI에 한정하며 installed CLI 탐색/로그인 호출이 없어야 한다. 실제 READY/GO·실행/취소는 T5/T6의 합성 process와 T7의 injected model 테스트로 확인한다. 이 native 확인은 실제 모델 G-P/가치 검증을 대신하지 않는다.

### 9.3 설치 CLI와 가치 실험은 별도 gate

순서는 **제품 구현 승인 → 무모델 합성 검증 → G-P의 설치 CLI/설정 검증 승인 → 범위/비용을 지정한 실제 비교 승인**이다. 앞 gate만 통과하고 뒤 gate를 수행하지 않아도 실제 상태를 그대로 보고한다. 기존 `PLOC_M1_LIVE` suite는 이번 후보2 tool0 계약 검증이 아니므로 재사용해 통과로 표시하지 않는다.

가치 실험의 제안 기본값은 공유 가능한 합성 결함 과제6개를 최대1주 안에 사람이 검토하는 소규모 feasibility 실험이다. 단일 모델·기존 교차 검토·후보2+사람을 같은 입력 범위에서 비교하되 task 재노출 순서에 따른 학습 효과를 기록한다. 조건별 새 session 수와 전체 호출 예산을 사전 승인받고, 추가 호출/원문을 자동 수집하지 않는다.

기록할 값은 사람의 결정까지 걸린 시간, 사람이 재현/정답 fixture로 확인한 고유 유효 지적/오탐, 보류/부분 응답, 알려진 사용량과 unknown 비율, 추가 지연, 1~5 선택 부담이다. ‘인용 matched’를 유효 결함 수로 세지 않는다. 실제 사람/테스트 근거를 원래 claim에 수동 연결하며 이번 첫 제품에 자동 평가 기능을 추가하지 않는다.

제안 중단 기준: 권한/원문 누출 또는 중복 실행은1건 즉시 중단한다. 완전 결과가4/6개 미만이면 효과 판정 대신 안정성부터 고친다. 완전 결과가 있는 과제에서 두 번째 후보의 추가 유효 지적이0이고 결정 시간 중앙값이 단일 대비1.5배 초과하거나 부담 중앙값4 이상이면 확장을 보류한다. 추가 유효 지적이2개 이상의 서로 다른 과제에 있고 부담 중앙값3 이하이면 후속 검토를 제안할 수 있다. 이 숫자는 통계적 품질 우월성/일반 사용자 성과의 증명이 아니며 실제 표본/예산은 실험 승인 때 조정한다. 자동 평가자 실험은 포함하지 않는다.

## 10. 수용 기준

아래 체크는 무모델 계약/합성 검증과 실제 미검증의 분리 기록에 대한 것이다. native 범위·기본 동시 실행 실패·설치 CLI 보류는 [최종 기록](happy-comparison-validation.md)을 따른다.

- [x] 고정 OID/allowlist/inputID가 두 prompt에 정확히 같고 준비 이후 source 변경이 저장 근거를 바꾸지 않는다.
- [x] source/index/HEAD/Git 공통 metadata·기존 개인 기록·연결 workspace·G6 파일을 변경하지 않는다. 기존 배타 lease를 완화하지 않는다.
- [x] 미지원 capability에서 양쪽 사용자 prompt0이며, 인증/모델/effort/도구 구성을 몰래 바꾸지 않는다. G-P 실기 결과가 없으면 설치 provider 지원을 주장하지 않는다.
- [x] 모델 세션2개 외 평가/요약/보정/경험 호출0, 형제 출력 전송0, 앱 자동 재디스패치0이다.
- [x] 정상 abstain/no_findings, 형식 위반, 부분 응답, 결과1/2, 취소, timeout, UNKNOWN, input 손상이 화면과 저장에서 구분된다.
- [x] 동일 commandID 재요청·복원·저장 재시도의 추가 effect0, late callback의 다른 attempt/사람 판단 변경0이다.
- [x] 원문과 해시·범위·줄·발췌를 확인할 수 있고 matched/동일 위치를 진실성/합의/우승으로 표시하지 않는다.
- [x] 채택/일부 채택/기각/보류와 이유/대상/hash/drift가 보존되며 실행/fix/모바일/경험으로 자동 연결되지 않는다.
- [x] 저장 실패/미확인 프로세스에서 새 실행을 차단하고 직접 소유한 process만 중단한다. 자동 kill/lease 강제 해제0이다.
- [x] task별 회귀/전체 Swift/build/문서·ctx 결과와 native·설치CLI·가치 실험 미검증을 나눠 기록한다.

## 11. 롤백과 보존

1. 실제 실행 전에 문제가 발견되면 비교 진입과 새 start만 비활성화한다. 이미 저장한 원문/판단은 읽기 전용으로 남긴다. 기존 작업·병렬·연결 화면으로 계속 작업할 수 있다.
2. 실행 중 기능을 끌 때는 closing gate→직접 소유 두 후보 중단/수거→저장 확인을 먼저 수행한다. 실패하면 UNKNOWN/저장 오류를 남기고 앱 종료/재실행 안전을 거짓으로 확인하지 않는다.
3. 코드 롤백은 앱의 비교 owner/진입 연결과 새 비교 파일에만 한정한다. `Comparisons/`를 자동 삭제하거나 이전 앱에 import하지 않는다. 이전 앱이 이 sidecar를 무시하면 기존 DB/JSON/journal은 그대로 사용한다.
4. 첫 버전은 자동 pruning/보관 기간·원문 삭제 UI를 넣지 않는다. 상한 도달 시 새 비교를 막고 보존 위치를 안내한다. 폴더 삭제/내보내기/백업은 사용자가 별도 요청한 범위에서만 한다. OS 백업/CLI 자체 세션 저장까지 완전 삭제했다고 말하지 않는다.
5. 새로운 schema migration·등록 launcher/C manifest 변경이 필수가 되면 즉시 영향과 대안을 다시 검토한다. 모바일/G6 작업을 수정해 비교 기능의 gate를 우회하지 않는다.

## 12. 기본 결정·가정·열린 항목

| 구분 | 내용 |
|---|---|
| 계획 기본 결정 | 코드 커밋 기준 질문1개, Codex/Claude 고정2개, committed allowlist inline 입력, 후보 tool0, 새 sidecar owner, 사람 판단으로 종료 |
| 계획 기본 결정 | dirty 현재 본문/자동 지침·경험/평가자/의미 병합/수정 연결/모바일/범용 workflow는 제외, 재실행은 명시 새 비교 |
| 근거 있는 제한 | 기존 adapter는 새 권한/응답/usage 계약을 모두 구현하지 않음. 같은 checkout에 reader2개를 단순 추가할 수 없음 |
| 검증해야 할 가정 | 작은 파일 묶음과 탐색 없는 검토가 유효 지적을 내는 데 충분한가. 초기 크기/시간/quota가 사용 부담에 맞는가 |
| 실제 실행 차단 항목 | 설치한 각 CLI 버전의 tool0·자동 지침·managed hooks·effective model/effort 증거(G-P), 실제 사용자 전송/비용 승인 |
| 사용자 선호로 조정 가능 | 파일/시간 기본 상한, 실제 모델/effort, 실험 표본/기간/예산. 구현 계획을 작성하기 위해 지금 답변을 요구하지 않음 |
| 후속 설계 | dirty snapshot·더 큰 범위/도구 탐색·일부 후보 재실행 pairing·기존 교차 검토 재사용·정답셋 확대·블라인드 평가자 |

G-P가 통과하지 않으면 무모델 흐름/저장/판단 구현의 검증과 실제 provider 활성화를 분리해 인계한다. 지원을 추측해 전체 기능을 ‘실사용 준비 완료’로 표시하지 않는다. 이 문서를 읽고 합리적으로 닫을 수 있는 범위/저장/상태 결정은 위 기본값으로 닫았으며, 새 보안 정책이나 실제 비용 승인을 대신 결정하지 않았다.

## 13. 이 문서 작성 세션의 검증 기록

제품 소스/모바일/G6·기존 개인 기록·build/CI/schema를 수정하지 않았다. 코드와 기존 테스트를 정적으로 대조했으며 새 비교 기능을 구현/실행한 결과는 없다. 변경은 이 신규 계획과 context3파일의 Happy 관련 기록에 한정했다. 작업 중 별도 G6 작업이 갱신한 공용 맥락/파일은 되돌리거나 덮어쓰지 않았다.

- 최종 검사 시 문서7개(이 계획·기존 Happy3개·context3개)의 Markdown 링크311개 중 로컬300개를 검사했다. 파일 누락0, Markdown anchor53개 불일치0, 줄끝 공백0이다. 별도 G6 후속이 추가한 공용 맥락 링크도 포함한 시점의 수치이며 외부 문서 링크의 전체 가용성/미래 변경을 검증한 수치가 아니다.
- `git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`는 실제 exit0을 확인했다. 신규 untracked 계획 파일도 별도 링크/공백 검사에 포함했다.
- 필수 gate와 T0~T8·합성 matrix/command·수용 기준·롤백을 자체 대조했다. README anchor를 실제 제목으로 고쳤고 READY/GO·CLI handshake·사용자 prompt intent를 분리했다. 후보 tool0가 입증된 것처럼 쓰지 않았으며 Claude print의 사전 attestation 공백도 명시했다.
- **미실행:** Swift test·앱 build·Python 제품 suite·native UI·설치 CLI/auth/model 비교·기기/서비스/계정/배포·Git 게시. 문서 작업이므로 제품 검증은 이번 완료 근거로 사용하지 않았다. 향후 구현 command는 §9.2, 실제 실행 gate는 §9.3을 따른다.
