# Workflow MVP 단계별 검증

> 2026-12-06 · 기준 HEAD `b042386`, branch `feat/codex-collection-probe`.
> P0 정적·합성과 P1 모델·저장 기반의 실제 검증 결과를 기록한다. 제품 실제 CLI gate·전체 workflow 완료·효율 개선 측정과 구분한다.

[설계](workflow-mvp-design.md) · [구현 계획](workflow-mvp-implementation-plan.md) · [Claude 검토/반영](workflow-mvp-claude-review.md) · [측정 계약](workflow-mvp-evaluation.md)

## 1. 착수 상태와 보존

착수 시 tracked 미커밋은 `docs/context/{MASTER_PLAN,decisions,backlog}.md`, `docs/m7-a3-output-validation.md` 4개, untracked는 workflow 설계·계획·측정 문서 3개였다. 같은 checkout에서 단일 agent로 진행했다. 기존 지연 조사와 제품 소스는 덮어쓰지 않는다. commit/push/PR·새 worktree·서비스/계정·개인 DB 전환은 수행하지 않는다.

환경: macOS 15.6.1 (24G90), arm64, Swift 6.0.2, `Package.swift`의 SwiftTerm 1.20.0. 설치 CLI는 Codex 0.163.0, Claude Code 2.1.332다. 이 버전은 이번 확인 대상이며 다른 버전 호환을 보장하지 않는다.

로컬 근거는 Git 제외 `.build/workflow-mvp-p0-20261206/`에 있다. 착수 tracked 파일 hash, status, CLI help/schema, 실제 명령/exit/log를 보존한다. 과거 `.build/diagnostics` 자료는 사용/전송/수정하지 않았다. 사용자용 날짜는 Asia/Seoul 기준이다.

## 2. Claude 문서 검토 — 실제 모델 실행

문서 3개만 Cross Review Bridge에 제출하고 설치 CLI로 실제 응답을 받아 Bridge에 완료 저장했다. 최초 `revise` → 조건부 `accept` → 조건 반영 후 최종 `accept`이며 3회 모두 Bridge completed를 확인했다. 지적별 대조/재검토 원문은 [검토 기록](workflow-mvp-claude-review.md)을 따른다. 도구 없는 문서 리뷰의 성공은 제품의 read-only capability나 악성 입력 방어·실제 failure smoke를 통과한 것으로 세지 않는다.

기존 `claude.ai`/first-party 구독 로그인 상태만 확인했으며 credential 본문은 출력하지 않았다. 샌드박스 내부에서 로그인 없음으로 보인 상태는 샌드박스 밖 조회와 구분했다. 새 로그인·API fallback·기기 설정 변경은 없었다.

## 3. 기존 합성 기준선 — 실제 테스트 실행

| 실행 | 실제 결과 | 범위 |
| --- | --- | --- |
| `CodexAdapterTests\|RuntimeApprovalTests\|RuntimeLocalWorkspaceTests` | 27 tests 통과, 실패/skip 0, 테스트 9.286초 (build 포함 명령 23.111초) | 합성 app-server/정확 승인·중단/등록 identity/저장 실패 |
| `parallelWorktree` | 13 tests 통과, 실패/skip 0, 테스트 3.865초 (명령 4.680초) | 임시 Git의 두 lane/불변 patch/충돌/원본 보존 |

두 filter는 순차 실행했고 각 실행은 기본 Swift Testing 동시 설정이다. 새 `Workflow*Tests`는 아직 없으며 0건 실행을 통과로 보고하지 않는다. 테스트가 만든 임시 worktree와 사용자의 개발 checkout을 분리한다. 이 결과는 임의 N개 DAG·실제 모델·전체 부하·과거 250ms 초과 해결의 증거가 아니다.

재현 명령(두 번째 실행은 filter만 `parallelWorktree`로 변경):

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache" \
  SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/ModuleCache" \
  swift test --disable-sandbox --cache-path .build/SwiftPMCache \
    --config-path .build/SwiftPMConfig --security-path .build/SwiftPMSecurity \
    --filter 'CodexAdapterTests|RuntimeApprovalTests|RuntimeLocalWorkspaceTests'
```

README의 프로젝트 캐시 절차와 기존 합성 실행 권한을 사용했다. 제품의 `ReviewSandbox`·실행 allowlist·지연 기준을 끄거나 완화하지 않았다. 로그는 `runtime-baseline.log`, `worktree-baseline.log`, 명령/exit는 `baseline-results.json`이다.

## 4. 로컬 등록·계획·후속 실행 — 코드/스키마 대조

| 기능 | 현재 근거 | P0 판정/새 경로 계약 |
| --- | --- | --- |
| 등록 | `RuntimeLocalWorkspace.open`은 system Git 루트 조회와 identity/metadata/journal만 준비 | 등록 자체 모델 호출 없음. synthetic 등록/복원 시험 통과 |
| 새 구현 | `RuntimeWorkspaceEngine.start`의 local guard는 Codex/implementation만 허용, goal 4096 bytes | 현재 로컬 기능. 이 guard를 제거해 계획/Claude를 허용하지 않음 |
| 계획/검토 | `CodexProvider`의 read-only/never·MCP/config 검증은 있으나 등록 constructor는 reviewing=false | workflow 전용 role/policy 등록 및 내부 execution 연결 필요. 기존 등록에서는 미지원 |
| 후속 실행 | `RuntimeWorkspaceEngine.next`는 localRegistration이 있으면 unsupported; local factory도 resuming 거절 | 정확 resume 미지원. 명시 새 Attempt + 고정 context로 후속 수행, 원 세션 재개라고 표시하지 않음 |
| 승인·중단 | provider의 session/turn/generation scope, 정확 `turn/interrupt`, 저장 후 승인 전달 | 합성 회귀 통과. 실제 설치 CLI의 모든 승인/중단 변형을 검증한 것은 아님 |
| 프로세스/receipt | journal accept 후 prepare, dispatch 저장 후 GO; restore는 unknown | 기존 pattern 재사용. workflow intent의 cross-store 복구는 P1/P3 신규 |
| 병렬 | 기존 ParallelWorktrees는 Codex/Claude 두 lane | N개 Codex·diamond·sink artifact는 신규, 13개 기준선으로 확장 완료를 주장하지 않음 |

새 `WorkflowRegistration`은 workflow/project/attempt ID, role/provider, 정확한 repository/export/worktree identity, executable/launcher identity와 검증한 CLI version, 정책/config version, 허용 argv/environment·capabilities를 로컬에서 고정한다. 원격 DTO에는 등록/임의 argv를 추가하지 않는다. planner/reviewer/retrospective는 read-only, implementer는 승인된 attempt worktree만 workspace-write다. 모델 요청 전에 유효 정책과 정확 context를 검증하고 미지원 capability·교체 경로·auth 실패를 typed failure로 차단한다. 기존 `OwnedProcess.prepareRegistered`·환경 allowlist·READY/GO/PGID 수명은 유지하고 P3 내부 연결에서 조합한다.

## 5. 설치 CLI help/schema — 모델 없는 정적 실행

`codex --version`, `codex app-server --help`, `codex app-server generate-json-schema --help`, `codex app-server generate-json-schema --out <로컬 근거>/codex-schema`, `claude --version`, `claude --help`는 모두 exit 0이다. Codex의 PATH alias 쓰기 경고가 있었지만 schema 생성은 성공했고 PATH/설정을 변경하지 않았다. schema 생성은 app-server 모델 세션 실행이 아니다.

Codex schema에서 `ThreadStartParams`의 sandbox/approvalPolicy/modelProvider, `ThreadResumeParams.threadId`, `TurnStartParams`의 input/threadId와 정책 override를 확인했다. `ThreadTokenUsageUpdatedNotification` 필수 값은 threadId/turnId/tokenUsage이며 tokenUsage의 total/last에 input/cached/output/reasoning/total, 선택 cacheWriteInputTokens가 있다. **필드 존재와 누적·최종 경계 의미는 별개**다.

현재 `CodexProvider.receive`에는 `thread/tokenUsage/updated` 분기가 없고 완료 후 연결을 닫는다. P3 collector는 지연/순서 역전된 최종 usage 경계도 다뤄야 하며 마지막 관측 snapshot만으로 전체 coverage를 확정할 수 없다. resume/compaction/counter reset·cache와 output subset·내부 모델 호출 범위는 live 미검증이다.

Claude help에서 print·json/stream-json·json-schema·도구 목록·strict MCP·setting sources·safe mode·permission prompts·no-session-persistence를 확인했다. `--bare`는 OAuth/keychain을 읽지 않으므로 구독 경로 후보에서 제외한다. safe mode도 관리 정책 예외가 있으므로 flags 존재만으로 전역 설정/권한 배제를 증명하지 않는다. 이번 문서 리뷰는 도구 0개로 완료됐지만 제품의 OS 쓰기 방어·선택 파일 읽기 범위를 실행 검증하지 않았다.

현재 `ClaudeRuntimeExecution`/PTY와 `ReviewSandbox`는 수명/지정 source·Git 쓰기 제한 pattern일 뿐 구조화 reviewer adapter가 아니다. `ComparisonLaunchPolicy.installed`는 실행을 차단하고 synthetic만 지원한다. 비교 parser의 `ComparisonUsage`는 input/output/cache-read 일부만 보존하므로 workflow 전체 사용량 계산에 그대로 재사용하지 않는다.

공식 [Claude 비대화형 실행](https://code.claude.com/docs/en/headless)은 JSON의 result와 구조화 출력의 존재 확인을 설명하고, [cache usage](https://platform.claude.com/docs/en/build-with-claude/prompt-caching)는 input + cache creation + cache read를 전체 입력으로 정의한다. CLI 최종 집계/streaming/modelUsage를 서로 중복 가산하지 않는다. 공식 필드 의미를 제품 adapter의 완전성 검증으로 대체하지 않는다.

## 6. 합성 프로토콜 자료

[fixture 설명](../tests/fixtures/workflow/README.md)에 Codex 5건·Claude 6건과 설치 Codex schema snapshot/hash manifest를 둔다. 정상·중복·다른 scope·reset·누락·한도 실패·binding/coverage 불일치를 구분한다. 입력과 기대값의 정적 검증 결과는 아래 최종 점검에 기록한다. **제품 parser/usage 수집기는 아직 이 fixture를 실행하지 않았다.**

## 7. 남은 gate와 진행 조건

| Gate | 현재 판정 | 필요한 다음 검증 |
| --- | --- | --- |
| P0 정적/합성 조사 | 관련 40개 통과, 기능 제한과 계약 기록 | Claude 최종 accept와 fixture 정적 검사 완료; 실제 gate는 별도 |
| 실제 Codex 계획/후속/usage | 미검증 | P3 adapter 구현 뒤 허용된 일회용 저장소에서 실제 실행/중단/usage 경계 |
| 실제 Claude 제품 reviewer | 차단 | 허용 범위 확정 뒤 정상/쓰기 차단/자동 설정 배제/중단/불완전/한도·auth 실패 smoke |
| 전체 usage·K3 절감 | 차단 | 양 provider 및 수동 A ledger의 집계 범위/누락/실효 모델 확인 |
| 기존 250ms 초과·관측 영향 | 미해결 유지 | 기존 진단 계획의 근거 있는 작은 대조. 이번 기준선으로 해결 처리하지 않음 |
| P1 이후 합성 구현 | P0와 문서 검토 결과를 기준으로 진행 가능 | 별도 sidecar/model부터 단계별 회귀, 실제 adapter 활성화는 보류 |

추가 실제 모델 smoke·선택 코드 전송/비용·서비스/기기/계정·사용자 대상 브랜치 변경은 이번 문서 리뷰 승인에 포함하지 않는다. P1의 순수 모델/별도 저장소 합성 구현은 이 live gate와 독립적이다. 소스 변경 없는 P0에서는 release build·Python 전체·전체 Swift 부하·native UI를 반복하지 않았으며 해당 기능 변경 시 계획의 검증 명령을 사용한다.

## 8. P0 최종 점검

- fixture JSON 4개 파싱, manifest 3개 hash, Codex breakdown 정상 15개/의도적 필드 누락 1개, 11사례와 손계산 입력 150/100·출력 40을 확인했다. 최초 음성 fixture 생성에서 total/last가 같은 dict를 공유해 두 필드가 함께 빠진 오류를 검사로 발견했고 last를 독립 사본으로 고쳐 통과했다. 제품 코드 실패나 제품 parser 검증이 아니다.
- CLI help/schema 명령은 모두 exit 0이며 관련 Swift 40 tests가 통과했다. `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`는 exit 0이다. 최종 로컬 링크 529개와 맥락 3개 외 착수 tracked 399개 hash(소스/기존 시험 204개 포함)가 일치했고 기존 맥락 본문도 보존했다.
- P0 정적·합성 범위를 마쳤다. 실제 제품 smoke, 전체 성능/지연, P1 이후 구현은 이 결과에 포함하지 않는다. 다음은 검토된 P1 업무 모델·별도 저장·계측 기반이다.

## 9. P1 모델·저장·복구·측정 기반 (2026-12-06)

### 구현과 저장 경계

같은 checkout의 단일 agent가 `executing-plans`·TDD·검증 스킬로 진행했다. Claude 문서 검토를 다시 요청하지 않았고 소스/개인 자료를 외부로 전송하지 않았다. 새 파일은 Core 3개·Runtime 1개·시험 3개다.

- [모델](../Sources/PlocCore/Workflow/WorkflowModels.swift): Project/Workflow/PlanVersion/Step/Attempt, 불변 ID·plan digest·참조 검사, 기대 revision/허용 상태 전이, Request·validation evidence·복구 5값. 실제 등록 검증/프로세스 관측은 P3 책임이며 이 값 계약만으로 runtime 증거를 얻었다고 하지 않는다.
- [정책](../Sources/PlocCore/Workflow/WorkflowPolicy.swift): Codex 2/Claude 1, 재시도 최대 2, 역할별 timeout/작업 기한 상한. 실제 슬롯 배정·재시도 소비는 P2에서 연결한다.
- [측정](../Sources/PlocCore/Workflow/WorkflowMeasurement.swift): study/trial·event schema/source/coverage, UTC와 clock epoch 구분, 실패/취소/미확인 trial을 남기는 순수 집계. 없는 값은 nil/coverage 0으로 복원하고 미확인을 성공이나 사용량 0으로 바꾸지 않는다. 이는 trial 수준 기반이며 block 공통 사람 시간 배분·실제 provider usage 수집/정규화·전체 K3 비교는 P3/P7/P8에 남는다.
- [저장소](../Sources/PlocRuntime/Workflow/WorkflowStore.swift): `Workflows/v1/workflow.sqlite`, private `artifacts`와 기존 WorkspaceLease 패턴의 writer 잠금. WAL/FULL/fullfsync·backup 제외·0600/0700·지속 inode/owner binding·schema/application ID·행/이벤트 binding·command payload hash를 확인한다. schema 1에서 plans/steps/attempts는 workflow payload 안의 검증된 aggregate로 저장하며 기존 DB/runtime schema/모바일 DTO/guard를 수정하지 않는다. 후속 단계의 별도 artifact/review/usage 저장은 아직 없다.

intent·상태 변경·event 순번은 같은 SQLite transaction에 남는다. runtime 제출 시작 전에 unknown을 영속화하고 재시작으로 새 command를 생성하지 않는다. 같은 ID/같은 payload는 원래 의도를 돌려주고 다른 payload는 거절한다. 복구 관측도 payload hash·기대 revision을 검사한다. `acceptedNotDispatched`는 완전한 dispatch 이력이 있어야 판정하며 준비 자식 종료/미생성 증거 없이는 슬롯을 유지한다. 제출 미착수 표지만 있는 prepared intent도 journal의 완전한 미제출 증거를 얻기 전 슬롯을 유지한다. `sending` 요청은 재시작 시 revision/event와 함께 unknown으로 복구한다.

저장 오류·COMMIT 이후 결과 미확인은 해당 store를 차단한다. 재열기로 실제 durable 결과를 조회하며 자동 실행 재시도는 하지 않는다. SQLite page 한도와 읽기 event 한도를 쓰기에도 적용한다. 최초 비합성 프로젝트 또는 study/trial 저장의 migration 경계 표지를 보존하고 자동 DB 폐기/migration은 하지 않는다. 비합성 등록이 기본이며 합성 여부는 명시해야 한다.

### 실제 실행 결과

| 검증 | 결과 | 근거/범위 |
| --- | --- | --- |
| P1 새 회귀 | **31 tests 통과**, 실패/skip 0 | [모델 9](../tests/PlocCoreTests/WorkflowModelTests.swift), [측정 4](../tests/PlocCoreTests/WorkflowMeasurementTests.swift), [저장 18](../tests/PlocRuntimeTests/WorkflowStoreTests.swift). 저장 중단 시험 하나는 3개 checkpoint 인자를 각각 실행 |
| 기존 관련 회귀 | **42 tests 통과**, 실패/skip 0 | CodexAdapter/RuntimeApproval/RuntimeLocalWorkspace/RuntimeFileProtection/parallelWorktree |
| 최종 결합 실행 | **73 tests 통과**, 실패/skip 0, 시험 8.920초 | 마지막 슬롯 수정까지 반영한 `final-combined.log`. XCTest의 별도 0건 요약이 아닌 Swift Testing 실제 발견/실행 결과 |
| macOS release | **3제품 build + ad-hoc/strict 서명 exit 0** | 최종 `final-release.log`; 서비스 등록·앱 실행 없음 |
| 보존·정적 검사 | 새 Swift 7개 공백 검사·기존 fixture 3개 JSON hash 통과 | 최종 문서/맥락 보존 검사는 아래 인계 점검에 기록 |

정상 저장/복원, 중복 명령·다른 payload 충돌, stale revision, 누락 참조, request unknown, 첫 migration 표지, 두 writer, 손상/미지원 schema, symlink/DB 및 디렉터리 교체, 권한/backup 보호, 부분 transaction·COMMIT 후 오류·SQLite `max_page_count` 용량 부족을 시험했다. 임시 저장소의 기존 tasks/source/runtime sentinel 파일은 그대로다.

처음에는 미구현 API로 컴파일 실패를 확인했다. 첫 실행의 저장 시험 실패는 fixture가 존재하지 않는 임시 경로의 `/var`를 `/private/var`로 정규화하지 못한 원인이었고 기존 `RuntimePath.canonical` 패턴으로 고쳤다. 테스트 `#require`의 `try` 누락도 수정했다. 이 두 문제를 제품 결함으로 세지 않는다. 이후 **새 P1 구현의 계약 누락 8건**을 실제 assertion 실패로 확인하고 수정했다.

| 실제 실패 계약 | 수정/회귀 |
| --- | --- |
| 전송 중 요청이 재시작 후 sending으로 남음 | unknown/revision/event 원자 복구 |
| 마지막 event 삭제를 탐지하지 못함 | AUTOINCREMENT high-water와 복원 순번 대조 |
| command payload 변경을 탐지하지 못함 | 별도 저장 payload hash·scope 대조 |
| 등록 기본값이 synthetic | 기본 비합성·시험에서 합성 명시 |
| 저장된 study metric version 미검증 | 지원 version/digest 재검사 |
| event envelope와 DB source key 불일치 허용 | sequence/ID/workflow/source/key binding 검사 |
| 수동 측정 event 출처를 runtime/synthetic으로 표시 | trial의 명시 source 보존 |
| 미제출 증거 없는 prepared intent가 슬롯 반환 | 증거 없는 의도도 슬롯 유지 |

추가로 자체 코드 대조에서 복구 관측의 기대 revision을 보완했고 stale 관측 거절/같은 관측 중복 제거 시험을 통과했다. 단일 agent의 자체 점검이며 독립 Claude 코드 리뷰를 수행했다고 하지 않는다.

재현은 §3의 합성 전용 환경/프로젝트 캐시 명령에서 filter를 다음과 같이 사용한다.

```sh
# 새 기반만
swift test --filter 'WorkflowModelTests|WorkflowStoreTests|WorkflowMeasurementTests'
# 최종 검증에 사용한 결합 filter (전체 부하 suite가 아님)
swift test --filter 'WorkflowModelTests|WorkflowStoreTests|WorkflowMeasurementTests|CodexAdapterTests|RuntimeApprovalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree'
bash scripts/build-macos.sh
```

로컬 근거는 Git 제외 `.build/workflow-mvp-p1-20261206/`의 `before-hashes.json`, 각 red/green log, `final-combined.log`, `final-release.log`, `results.json`이다. 기본 sandbox 실행은 Swift 사용자 캐시 접근 제한으로 실패했고 허용된 로컬 합성 실행으로 검증했다. Debug link에는 기존 cache의 PCM 경로 누락 경고가 있었으나 최종 시험은 exit 0이며 release에는 해당 경고가 없었다. cache 삭제·build 설정 변경은 하지 않았다.

### 다음 gate와 한계

P1 gate는 CLI 없이 업무 저장/복원·중복 의도 1건·미측정 nil/coverage 0으로 충족했다. 다음은 P2 DAG·scheduler·coordinator와 합성 두 프로젝트다. 아직 앱 UI나 실제 runtime host와 연결하지 않았으며 P0 프로토콜 fixture를 제품 parser가 처리한 결과도 아니다. Python 변경이 없어 Python suite는 실행하지 않았고 필요 시 `python3 -m unittest discover -s tests -v`를 사용한다. UI 변경/연결이 없어 native UI 검증은 수행하지 않았다. 전체 Swift 부하를 반복하지 않았으며 기존 **250ms 초과/관측 영향은 미해결**이다.

제품 read-only reviewer·usage 완전성·실제 모델 smoke·개인 자료/비용·서비스/기기/계정·사용자 브랜치 반영/게시 gate는 유지한다. commit/push/PR/merge·배포는 없다.

### P1 인계 점검

최종 shell 문법·ctx status·`git diff --check`는 exit 0이다. 로컬 링크 540개·새 Swift 7개 공백 검사·기존 fixture JSON 3개 hash가 통과했다. 착수 407개 중 의도한 문서 5개를 제외한 **402개 hash가 일치**하며 기존 제품 소스/시험 **204개**와 지연 조사 문서도 보존했다. 맥락 3개는 새 절을 제거하면 착수 본문 hash와 일치한다. 최종 release 경고는 0개다. `final-check.json`에 수치를 보존했다.

P1 구현·검토·회귀가 누적된 단계 경계에서 같은 프로젝트 local/xhigh 새 채팅으로 P2를 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 점검 뒤 파일 편집을 멈추며, 새 채팅은 모든 미커밋을 직접 확인하고 보존한다.

## 10. P2 그래프·스케줄러·코디네이터 (2026-12-06)

같은 checkout/단일 agent로 승인된 P2를 구현했다. Claude 문서 재검토·실제 모델·외부 코드 전송은 수행하지 않았다. HEAD `b042386`, branch `feat/codex-collection-probe`와 모든 착수 미커밋을 보존한다.

### 구현과 P3 연결 계약

- [WorkflowGraph](../Sources/PlocCore/Workflow/WorkflowGraph.swift): plan의 순환/누락 참조 거절, 위상 순서, 선행 artifact·정확한 attempt/digest/검증 ID/출처/parent 계보 검사, ready 집합, 실패 후손과 독립 branch 분리. P2 artifact는 **typed reference**이며 실제 Git commit/ref/파일을 생성·검증한 결과가 아니다.
- [WorkflowScheduler](../Sources/PlocRuntime/Workflow/WorkflowScheduler.swift): 기본 Codex 2/Claude 1 전역 슬롯, 프로젝트별 순환 배정. provider별 마지막 배정 event 순번을 workflow 이력에서 읽어 새 작업/재시작으로 순번을 초기화하지 않는다. 질문 대기·prepared intent·생존 불명 실행도 슬롯을 점유한다. 기존 `WorkspaceLease`와 같은 common Git directory/lock namespace를 쓰는 `withGitResource` 배타 primitive를 추가했다. 실제 common directory identity 확인과 Git 실행에 감싸는 연결은 P3/P6 책임이다.
- [WorkflowCoordinator](../Sources/PlocRuntime/Workflow/WorkflowCoordinator.swift): `activateSynthetic`은 명시 synthetic 프로젝트만 시작한다. 같은 프로젝트 또는 같은 repository identity의 활성 workflow 중복을 거절한다. pause는 새 예약만 막고, stop은 정확한 command binding을 driver에 전달한 뒤 종료/미실행 증거까지 `stopping`과 슬롯을 유지한다. 실제 PID 조회·kill은 이 코드에서 수행하지 않는다.
- [WorkflowStore](../Sources/PlocRuntime/Workflow/WorkflowStore.swift)의 `updateWorkflow`는 기대 revision과 plan/attempt/reservation/result 이력 보존을 검사한다. 선택·슬롯 예약·새 attempt·command intent·event를 store lock/동일 SQLite transaction으로 묶고 제출 시작 전에 unknown을 저장한다. 세 checkpoint의 실패/COMMIT 후 불명에서 자동 제출하지 않는다.
- 실행 정보는 [WorkflowModels](../Sources/PlocCore/Workflow/WorkflowModels.swift)의 optional `execution`에 저장한다. schema 1의 기존 P1 payload는 필드가 없으면 nil로 읽는다. SQL schema·version·기존 runtime schema 6/모바일 DTO/guard/Package를 변경하지 않는다. 재시도 한도는 저장된 최초+최대 2개 attempt에서 계산하며 새 command 예약을 commit해야 소비된다.
- 복원은 새 실행을 pause하고 명시 resume를 기다린다. unknown은 증거로 슬롯이 반환되어도 자동 재실행되지 않으며, 명시 `retryStep`과 남은 예산이 있어야 새 ID를 만든다. `observe`는 payload binding과 **expectedCommandRevision**을 요구한다. driver await 사이 더 최신 관측이 저장되면 늦은 callback을 채택하지 않고 새 조회가 필요하다. 종료 증거를 늦은 running 관측으로 덮어쓰거나 reached를 과거 notReached로 되돌리지 않는다.
- 선행 재시도 때 후손의 원래 attempt/result를 덮어쓰지 않고 `execution.invalidatedAttemptIDs`에 stale을 누적한다. running 후손은 정확한 binding으로 중단 요청하되 종료 전 슬롯을 유지한다. 완료/늦은 성공 후손도 자동 재사용하지 않으며 단계별 명시 재개가 필요하다. UI/adapter는 attempt outcome 하나만 보고 유효한 성공으로 판정하면 안 된다.
- 작업 deadline은 활성화 시 고정되어 Claude 큐 대기도 포함한다. scheduler 호출에 전달된 시각으로 workflow/attempt 만료를 검사하며, 시간 초과 중단 요청 후 늦은 성공은 failed로 보존한다. **실제 주기 호출·시계/프로세스 관측·소유 실행 timeout은 P3 이후 연결 대상**이다. 모든 단계의 산출물이 만족되어도 P6 통합/E2E 전 workflow 전체를 completed로 표시하지 않는다.

### 실제 실행 결과

| 검증 | 결과 | 근거/범위 |
| --- | --- | --- |
| P2 새 회귀 | **28 tests 통과**, 실패/skip 0, 2.739초 | [Graph 1](../tests/PlocCoreTests/WorkflowGraphTests.swift), [Scheduler 10](../tests/PlocRuntimeTests/WorkflowSchedulerTests.swift), [Recovery 17](../tests/PlocRuntimeTests/WorkflowRecoveryTests.swift). 부분 저장 시험은 3 checkpoint 인자를 각각 실행 |
| P1·기존 관련 결합 | **101 tests 통과**, 실패/skip 0, 11.842초 | P2 28 + P1 31 + 기존 관련 42. `final-combined.log`의 Swift Testing 실제 발견/실행 결과 |
| macOS release | **3제품 build + ad-hoc/strict 서명 exit 0** | `final-release.log`; warning 0. 앱 실행/서비스 등록/배포 없음 |

두 프로젝트 diamond를 root 두 개 → 각 프로젝트 branch → 실패 1회 → 실제 sidecar 재열기/pause/resume → 역순/중복 완료 → 각 join 1회로 구동했다. 총 9개 실행(8개 단계 + 실패 재시도 1개)을 확인했다. provider 한도, 동시에 8개 예약 요청의 2개만 commit, 프로젝트 활성 중복, Claude 순환 배정, live 질문 대기, 다른 Git 자원 진행/같은 자원 거절/예외 시 lease 반환, 실제 writer 재열기, 원자 예약과 intent, 예산 소진, 잘못된 결과/계보, unknown/미dispatch/미제출, pause/stop/제출 중 stop, 오래된 관측, timeout·대기 기한, 후손 stale을 포함한다.

**assertion으로 확인하고 수정한 8개 계약**은 아래와 같다. 미구현 API의 초기 컴파일 실패나 fixture 컴파일 오류를 제품 결함 개수로 세지 않는다.

| 실패 계약 | 수정 |
| --- | --- |
| plan의 A→B→A 순환 허용 | plan 검증에 위상 정렬/순환 거절 |
| 종료 뒤 늦은 running 관측으로 슬롯 재점유 | 반환 근거 유지·관측 revision 검사 |
| attempt timeout 뒤 늦은 성공 채택 | 영속 timeout 표지에 따라 failed 기록 |
| aggregate API에서 종료 근거 없이 성공 저장 | terminal 전이에 command 종료 관측 요구 |
| 부모 artifact ID가 실제 선행 결과를 참조하지 않음 | 선행 step/성공 attempt/예약 순번/parent 집합 검증 |
| 오래된 미dispatch 관측이 running 슬롯 반환 | expectedCommandRevision·dispatch milestone 역행 거절 |
| 새 workflow가 프로젝트의 큐 순번 초기화 | 이전 workflow를 포함한 provider별 배정 이력 사용 |
| 매핑되지 않은 unknown intent가 있는 workflow 활성화 | 미해결 command가 있으면 활성화 거절 |

첫 sandbox 실행은 backupd XPC/백업 제외 보호 접근으로 `storageBlocked`였고, 다음 sandbox helper가 시작 뒤 정체되어 해당 PID/부모 관계를 확인해 그 시험 두 프로세스만 TERM했다. SwiftPM 잠금 대기 뒤 허용된 sandbox 밖 합성 실행으로 검증했다. 보호/timeout/기준을 완화하지 않았다. 추가 시험의 Swift 배타적 접근 컴파일 오류 1건은 fixture의 index 읽기/쓰기를 분리해 수정했다. Debug link의 기존 PCM cache 경고는 남았고 성공 결과와 구분한다.

재현은 §3의 합성 전용 환경/프로젝트 캐시 명령에서 다음 filter를 사용한다.

```sh
swift test --filter 'WorkflowGraphTests|WorkflowSchedulerTests|WorkflowRecoveryTests'
swift test --filter 'WorkflowGraphTests|WorkflowSchedulerTests|WorkflowRecoveryTests|WorkflowModelTests|WorkflowStoreTests|WorkflowMeasurementTests|CodexAdapterTests|RuntimeApprovalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree'
bash scripts/build-macos.sh
```

로컬 근거는 Git 제외 `.build/workflow-mvp-p2-20261206/`의 착수 hash/status, `red-*`/`green-*`, `final-combined.log`, `final-release.log`다. 최종 보존 검사는 아래 인계 점검에 기록한다.

### 다음 gate와 한계

P2 gate는 합성 스케줄링/복구까지만 충족했다. 다음은 P3 runtime binding/등록 정책/제공자 capability·artifact 공간/고정 검증 runner/ContextManifest/구조화 review/usage collector의 합성 구현이다. 새 실제 구현 승인을 기다리는 상태가 아니다. P2 driver의 typed evidence를 실제 journal·프로세스 관측으로 대체하고, 저장 실패·관측 revision·unknown 슬롯·후손 stale 계약을 그대로 이어받는다. 실제 모델/자료 전송이 필요하지 않은 정적·합성 작업은 계속한다.

제품 actual reviewer/usage 완전성·추가 모델 smoke·개인 자료/비용·기기/서비스/계정·사용자 브랜치 반영/게시 gate는 유지한다. 기존 **250ms 초과와 관측 영향은 미해결**이며 이번 관련 101개 통과로 닫지 않는다. 전체 Swift 부하·Python suite·native UI·실제 CLI는 이번 실행 대상이 아니다. Python/UI/기존 runtime 경로를 수정하지 않았고 필요 시 각각 `python3 -m unittest discover -s tests -v`, README의 임시 `--storage-directory`로 별도 검증한다. commit/push/PR/merge·새 개발 worktree·subagent·배포는 없다.

### P2 인계 점검

shell 문법·ctx status·`git diff --check` exit 0, 로컬 링크 554개와 변경 Swift 8개의 공백 검사를 통과했다. 착수 419개 중 의도한 소스 2개·문서 5개를 제외한 **412개 hash가 일치**하며, 그중 Sources/tests 경로 214개와 기존 지연 조사 문서도 보존했다. 맥락 3개의 새 절을 제거하면 기존 본문 hash가 일치한다. 새 소스 3개·시험 3개는 untracked 상태다. 최종 local `final-check.json`·`final-hashes.json`에 보존 기준을 남긴다.

여러 구현·회귀·검토가 누적된 P2 단계 경계에서 사전 승인된 같은 프로젝트 local/xhigh 새 채팅으로 P3를 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 점검/인계 후 파일 편집을 멈추며 전체 이력을 fork하지 않는다. 다음 채팅은 MASTER_PLAN 상단·WORKFLOW-055·backlog 최신 절·이 §10 및 정본의 P3부터 읽는다.

## 11. P3-A runtime 복구 연결 (2026-12-06)

같은 checkout/단일 agent로 P3의 첫 단위인 **합성 runtime 연결·복구·등록 경계**를 구현했다. P3 전체 gate나 실제 모델 adapter 완료를 뜻하지 않는다. HEAD `b042386`, branch `feat/codex-collection-probe`와 착수 미커밋을 유지한다. Claude 문서 재검토, 실제 모델, 외부 자료 전송, 새 개발 worktree는 없다.

### 구현과 사용 계약

- [WorkflowRuntimeBinding](../Sources/PlocRuntime/Workflow/WorkflowRuntimeBinding.swift)은 예약된 attempt마다 기존 `InProcessRuntimeHost` 하나를 소유한다. 별도 `Workflows/v1/runtimes/<attempt UUID>/`에 원래 dispatch/command/등록 정보, runtime schema 6 journal, 제출 시작 표지와 준비 자식 identity를 보존한다. 업무 intent와 runtime command는 같은 ID이며 payload hash, journal storage/workspace ID·DB 파일 identity, task/run/generation을 검증한다. 확인된 runtime reference는 P1 attempt에 기대 revision으로 기록한다.
- **binding을 새 예약 전에 생성한다.** 열 때 이미 존재한 command는 관측만 허용한다. binding 파일이 없거나 이번 객체에서 제출을 시도한 command도 자동 재실행하지 않는다. 기존 binding의 미제출 확정도 새 command로 자동 전환하지 않는다. 명시 retry는 P2의 예산·예약·intent transaction을 따른다. 복원한 command의 epoch/revision을 최신 값으로 바꿔 재제출하지 않는다.
- [WorkflowRegistration](../Sources/PlocRuntime/Workflow/WorkflowRegistration.swift)은 명시 synthetic 프로젝트·private 임시 공간·그 안의 실행 파일만 등록한다. 파일 identity와 실행 파일/launcher SHA-256을 재검사하며 같은 inode의 내용 변경도 차단한다. [WorkflowProviderCapabilities](../Sources/PlocRuntime/Workflow/WorkflowProviderAdapter.swift)는 역할/구조화 결과/승인/질문/재개/usage 지원을 구분하고 미지원을 typed failure로 반환한다. **현재 binding의 실행기는 합성 implementation fixture만 허용한다.** planning/review의 read-only adapter와 actual 활성화는 아직 없다. legacy local/mobile의 Codex implementation guard를 넓히지 않았다.
- [WorkflowTrackedExecution](../Sources/PlocRuntime/Workflow/WorkflowTrackedExecution.swift)은 준비 자식 identity를 기록한 뒤 host에 반환한다. 기존 `accept → prepare → dispatch intent → GO` 순서와 소유 프로세스 검사를 유지한다. 종료 증거 쓰기 실패는 성공으로 취급하지 않는다. 경로가 바뀌어 관측/새 입력이 차단돼도 이미 소유한 host의 중단은 수행하고 관측 오류는 그대로 반환한다. 복원한 unknown PID를 자동 signal하지 않는다. 동시 shutdown 호출은 같은 자식 정리가 끝날 때까지 기다린다.
- [WorkflowRuntimeRecovery](../Sources/PlocRuntime/Workflow/WorkflowRuntimeRecovery.swift)는 runtime 영수증·이력·준비 자식의 run/generation/프로세스 근거를 대조한다. `acceptedNotDispatched` 슬롯 반환은 완전한 미dispatch 이력과 자식 종료를 함께 요구한다. 현재 boot·PID/PGID·시작 시각이 맞지 않거나 종료/제출이 불명확하면 unknown을 보존한다. 종료 관측은 artifact 성공을 뜻하지 않는다.
- 기존 [InProcessRuntimeHost](../Sources/PlocRuntime/InProcessRuntimeHost.swift)에 **로컬 내부 읽기 메서드만** 추가했다. receipt/snapshot/최대 한 페이지(64 events, journal의 240 KiB budget)를 같은 actor turn에서 읽고 나머지가 있으면 부분 이력으로 표시한다. wire DTO, runtime schema 6, 기존 source DB, Package/build/CI는 변경하지 않았다. 이 상한은 250ms 성능을 검증한 결과가 아니다.
- `observe`는 관측 결과를 반환한다. 호출자는 관측을 시작할 때의 command revision으로 P2 coordinator에 전달해야 한다. 주기 polling/timeout 호출, provider 승인 projection, ContextManifest/검증 runner/실제 artifact와의 자동 연결은 후속이다. 현재 UI에는 연결하지 않았다.

### 실제 검증

| 검증 | 결과 | 범위 |
| --- | --- | --- |
| 신규 회귀 | **16 tests 통과**, 실패/skip 0 | [Adapter 3](../tests/PlocRuntimeTests/WorkflowAdapterTests.swift), [RuntimeRecovery 13](../tests/PlocRuntimeTests/WorkflowRuntimeRecoveryTests.swift). 두 checkpoint 시험은 각각 3개 인자를 실행 |
| 결합 회귀 | **138 tests 통과**, 실패/skip 0, 12.119초 | P1/P2 59 + 신규 16 + 이전 관련 42 + InProcessRuntime/RegisteredProcess 21 |
| 최종 release | **3제품 build + ad-hoc/strict 서명 exit 0**, warning 0 | 마지막 shutdown 수정 후 `final-release-shutdown.log`; 앱 실행/서비스 등록/배포 없음 |

동일 command 재접수·journal 재열기·동시 12개 제출에서 합성 자식은 한 번만 실행됐다. 두 프로젝트의 다른 fixture 디렉터리/출력/runtime workspace ID가 섞이지 않았고 프로세스 exit 0만으로 단계가 성공하지 않았다. 등록 거절/교체 경로·내용 변경·두 번째 writer·wrong hash/generation·부분 이력·unknown 슬롯과 여섯 checkpoint(준비 binding/제출 시작/runtime 접수/준비 자식/GO 직전/직후)를 확인했다.

Checkpoint는 **실제 합성 자식에 대한 예외 주입**이다. workflow 부모의 SIGKILL·전원 손실을 실행한 시험으로 부르지 않는다. 기존 runtime 소유 자식 회귀도 함께 통과했으나 workflow 전체의 부모 사망 복구는 별도 후속이다. provider 승인/Claude/usage 분리까지 검증했다고 확대하지 않는다.

assertion 실패로 확인 후 수정한 계약은 capability 미지원·actual 등록/경로 교체 차단, 완전 이력+종료가 필요한 미dispatch 복구, 실행 파일의 같은 inode 내용 변경, 같은 UUID인 DB 교체 차단, 경로 교체 후 소유 중단, binding 없는 복원 intent 재실행 금지, 준비 자식/GO 실패 경계, 관측 이력 상한, 동시 종료 대기다. Swift fixture의 `try` 누락 및 제품의 두 번째 throwing guard `try` 누락은 컴파일 오류로 기록하며 제품 assertion 결함과 구분한다.

재현은 §3의 synthetic 전용 환경/프로젝트 캐시 옵션과 다음 filter를 사용한다. backupd/보호 정책을 완화하지 않고 허용된 sandbox 밖 합성 실행을 사용했다. Debug 링크의 기존 PCM cache 경고는 통과 여부와 별도로 남긴다.

```sh
swift test --filter 'Workflow|CodexAdapterTests|RuntimeApprovalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree|InProcessRuntimeTests|RegisteredProcessTests'
bash scripts/build-macos.sh
```

로컬 근거는 Git 제외 `.build/workflow-mvp-p3a-20261206/`의 착수 hash/status, `red-*`/`green-*`, `final-combined-shutdown.log`, `final-release-shutdown.log`다. 전체 Swift 부하·Python·native UI·실제 CLI는 이번 검증 대상이 아니다. 해당 실행 경로의 변경이 생기면 `python3 -m unittest discover -s tests -v`와 README의 임시 `--storage-directory` 절차로 별도 검증한다.

### 남은 P3와 인계

P3를 완료 표시하지 않는다. 다음은 `WorkflowCodexAdapter`/`WorkflowClaudeReviewer`의 역할별 정책과 파서, Core `WorkflowContext`/`WorkflowReview`, N개 artifact worktree/불변 commit/ref/common Git identity·lease, 고정 검증 runner, usage observer/collector다. `WorkflowRuntimeLaunch`는 지금 prompt와 합성 실행만 연결하므로 ContextManifest를 저장/검증하는 전송 경계를 먼저 더해야 한다. 준비 자식·journal 조회 실패/보존 한도·부모 SIGKILL의 workflow 단위 복구와 주기 관측/소유 timeout 연결도 남았다.

실제 모델·코드 전송·추가 비용·기기/서비스/계정·사용자 브랜치 반영/게시와 기존 **250ms 초과/관측 영향 미해결**을 유지한다. actual gate와 무관한 정적·합성 P3 후속은 새 승인 없이 진행한다. 정확한 컨텍스트 비율은 조회하지 않았으며, 여러 구현/검토/회귀가 누적된 runtime 단위 경계에서 사전 허용된 같은 프로젝트 local/xhigh 새 채팅으로 나머지 P3를 인계한다. 원 채팅은 최종 점검 후 편집을 멈춘다.

### P3-A 인계 점검

`bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check` exit 0이다. 변경 문서의 로컬 링크 554개·변경 Swift 8개의 공백 검사와 맥락 3개의 이전 본문 보존을 확인했다. 착수 425개 중 의도한 기존 소스 1개·문서 5개를 제외한 **419개 hash가 일치**한다. 새 소스 5개·시험 2개는 untracked 상태이며 기존 P0/P1/P2 파일과 지연 조사 문서는 보존했다. 로컬 `final-check.json`/`final-hashes.json`에 기준을 남긴다. 요청 없는 commit/push/PR/merge·배포는 없다.


## 12. P3-B 부모 종료 복구·주기 관측 (2026-12-06)

같은 checkout/단일 agent로 P3-A 뒤 runtime 복구와 관측을 보강했다. **P3 전체는 미완료**다. 실제 모델·외부 전송·새 개발 worktree·Git 게시를 실행하지 않았다.

### 수정한 계약과 원인

- [WorkflowRuntimeRecovery](../Sources/PlocRuntime/Workflow/WorkflowRuntimeRecovery.swift): 부모 재시작이 receipt delivery를 `unknown`으로 바꿔도, 완전한 commandAccepted/preparing + recovery 이력에 durable running/dispatch intent가 없으면 미dispatch를 판정한다. 자식 종료 근거가 없거나 이력이 부분이면 슬롯을 유지한다. 현재 상태 문자열만으로 미dispatch를 추정하지 않는다.
- [WorkflowRecoveryEvidence](../Sources/PlocCore/Workflow/WorkflowModels.swift)의 optional `runtimeSubmissionNeverStarted`는 **workflow 드라이버 호출 시작과 runtime 제출 시작을 분리**한다. 기존 `submissionNeverStarted`의 의미와 store guard를 유지한다. 기존 schema-1 JSON에서 새 필드가 없으면 nil로 읽는다. 실제 부모 종료 시험에서 P3-A의 `notSubmitted` 관측을 P2 store에 기록할 때 `invalidValue`가 발생한 연결 결함을 수정했다.
- [WorkflowRuntimeBinding](../Sources/PlocRuntime/Workflow/WorkflowRuntimeBinding.swift): 메모리에 소유한 정확한 dispatch는 저장 루트가 교체/손상돼도 먼저 중단한다. 이후 관측 오류는 그대로 반환한다. 다른 dispatch는 거절하고, 재열어 복원한 PID는 signal하지 않는다. `start`가 진행 중일 때는 runtime 제출 표지가 없어도 미제출 확정으로 슬롯을 반환하지 않는다.
- [WorkflowCoordinator](../Sources/PlocRuntime/Workflow/WorkflowCoordinator.swift): attempt timeout·workflow deadline·stopping에서 첫 중단이 실패해도 다음 점검에서 held command를 다시 중단한다. 이미 timeout 표시한 ID를 영원히 제외하거나 deadlineExceeded를 다음 점검에서 건너뛰던 결함을 수정했다. 재시도는 같은 소유 실행의 중단이며 새 attempt/command 제출이 아니다.
- `WorkflowObservationDriver`와 `pollRuntime(now:)`는 기존 held intent만 관측한다. 관측 시작 시 command revision을 보존해 늦은 결과를 거절하고 중복 poll을 차단한다. deadline 처리를 종료 관측보다 먼저 수행해 지연된 완료가 timeout 표시를 우회하지 않게 한다. 프로젝트별 조회/중단 오류는 `WorkflowObservationReport.failures`로 반환하며 다른 프로젝트 관측을 계속한다. 저장소 전체 열기 실패는 throw한다.
- `observeContinuously`는 기본 1초 간격의 **호출자 소유·취소 가능한 Task**다. 신규 예약/실행/resume를 하지 않고 한 coordinator의 중복 지속 관측을 차단한다. 현재 제품 UI에서 시작하지 않으며 report의 영속 진단/사용자 표시 연결도 후속이다. 한 tick의 실행 시간 뒤 간격만큼 대기하므로 실시간 deadline 보장이나 250ms 성능 증거가 아니다.

### 실제 검증

- 신규 **9 tests**: [RuntimeRecovery 2](../tests/PlocRuntimeTests/WorkflowRuntimeRecoveryTests.swift), [RuntimeCrash 2](../tests/PlocRuntimeTests/WorkflowRuntimeCrashTests.swift), [Model 1](../tests/PlocCoreTests/WorkflowModelTests.swift), [Recovery 1](../tests/PlocRuntimeTests/WorkflowRecoveryTests.swift), [Observation 3](../tests/PlocRuntimeTests/WorkflowObservationTests.swift). timeout 시험은 attempt/workflow 2개 인자를 실행한다.
- 최종 **151 tests 통과**, 실패/skip 0, **13.906초**. 기존 P3-A 결합 138 + 신규 9 + 기존 ApprovalJournal/부모 종료 추가 4다. 로그는 `.build/workflow-mvp-p3b-20261206/final-combined.log`다.
- 별도 Swift 시험 프로세스의 **실제 부모 SIGKILL 7경계**: binding 저장 후, runtime 제출 표지 후, receipt 접수 후, 준비 자식 기록 후, GO 직전, GO 직후, runtime 종료 관측 후 업무 반영 전. 새 store/binding/coordinator로 재열고 재실행 없음·한 attempt·pause·원래 intent·미확인 슬롯·완전 이력/종료에 따른 반환을 확인했다. GO 직후 살아 있는 복원 자식에 interrupt를 요청해도 signal하지 않음을 확인하고, fixture release로 자연 종료를 관측했다. 접수 직후는 비동기 prepare와 경합하므로 단일 결과를 강제하지 않는다. 전원 손실·fsync의 하드웨어 내구성 시험은 아니다.
- 영수증/이력 payload를 같은 합성 DB inode에서 손상시켜 실제 조회 오류를 만들었다. workflow 명령/revision/슬롯이 보존됐고 DB 내용을 복원한 뒤 관측만 재시도해 종료를 기록했다. 제품이 DB 손상을 자동 수리한다는 의미는 아니다.
- 주기 관측의 소유 자식 timeout 중단·취소 후 추가 callback 없음·신규 실행 없음, 다른 프로젝트 조회 실패 격리, await 중 최신 종료 근거 저장 후 늦은 running 거절, 중복 poll 거절을 검증했다. exit 0이나 슬롯 반환만으로 artifact/단계 성공이 되지 않는다.

실패를 구분한다. 최초 sandbox 기준선의 14 issues는 macOS backupd/파일 보호 호출 차단이며 같은 합성 시험을 sandbox 밖 기존 절차로 실행해 16 tests 통과했다. 보호 검사를 완화하지 않았다. `red-*`는 미dispatch 복구/루트 교체 소유 중단/업무 반영 경계/timeout 재중단의 실제 실패와 새 관측 API stub의 실패 기준선이다. 초기 crash fixture의 `try` 누락·없는 CommandResult 필드 참조는 컴파일 오류였으며, SIGKILL 요청 후 fixture가 반환해 GO를 보낼 수 있던 문제는 신호 뒤 진행을 막아 수정했다. 제품 결함과 구분한다. Debug PCM cache 링크 경고도 별도로 남는다.

최종 release 결과는 아래 P3-B 인계 점검에 기록한다. 재현은 §3의 합성 환경/캐시 옵션과 다음 명령을 따른다.

```sh
swift test --filter 'Workflow|CodexAdapterTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree|InProcessRuntimeTests|RegisteredProcessTests|crashedParentBeforeGONeverExecutes'
bash scripts/build-macos.sh
```

### 남은 P3와 인계

다음은 정본 P3의 역할별 Codex/read-only Claude adapter·ContextManifest 전송 경계·normalized review, N개 artifact 공간/불변 commit/ref/common Git identity·WorkspaceLease, 고정 검증 runner와 usage observer/collector다. generic 실행은 여전히 synthetic implementation fixture뿐이다. 관측 API는 추가했으나 UI·provider 승인 projection·usage 귀속·실제 Git artifact와 연결하지 않았다. 기존 runtime schema 6/모바일 DTO/legacy guard/Package와 실제 모델·개인 자료·비용·서비스/기기/계정·사용자 브랜치 반영/게시 경계를 유지한다. **250ms 초과/관측 영향은 미해결**이며 무가설 전체 부하 반복이나 기준 완화는 하지 않았다.

여러 runtime 결함·부모 종료·관측 회귀를 완료한 단위 경계에서 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 이 절과 최신 맥락 상단만 읽고 코드/Git을 직접 확인하며 긴 과거 본문을 다시 읽지 않는다. 승인된 합성 후속에 새 승인을 요구하지 않는다.


### P3-B 인계 점검

최종 release 3제품 build·ad-hoc/strict 서명은 exit 0이며 `final-release.log`에 warning 0이다. 앱/서비스 실행·등록·배포는 하지 않았다. Swift 변경 범위이므로 Python/전체 부하/native UI/실제 CLI 시험은 실행하지 않았다. 관련 경로를 수정할 때는 `python3 -m unittest discover -s tests -v`와 README의 임시 `--storage-directory` UI 절차를 별도로 실행한다.

착수 432개 파일의 hash와 맥락 원문을 `.build/workflow-mvp-p3b-20261206/`에 보존했다. 최종 의도한 기존 소스 4·기존 시험 3·문서 5 외 **420개 hash 일치**, 맥락 3개의 이전 본문 보존, 새 시험 파일 2개만 추가한 것을 확인했다. 실제 점검 결과는 로컬 `final-check.json`/`final-hashes.json`에 있다. `git diff --check`, ctx shell 문법/status는 exit 0이고 변경 파일 공백/문서 로컬 링크 567개도 통과했다. Git commit/push/PR/merge는 없다.

## 13. P3-C 역할별 adapter·입력·검토 경계 (2026-12-07)

같은 checkout/단일 agent로 P3-B 뒤 역할별 합성 실행·전송 입력·검토 결과를 연결했다. **P3 전체/actual provider gate는 미완료**다. 외부 모델·개인 원문 전송·새 개발 worktree·Git 게시를 실행하지 않았다.

### 구현과 경계

- [WorkflowContext](../Sources/PlocCore/Workflow/WorkflowContext.swift)는 필수 목표/지침·버전·project/workflow/attempt/role/plan·선행 artifact refs·선택 입력의 digest/UTF-8 bytes·명시 생략을 포함한다. 호스트가 사전에 정한 requirement와 실제 입력을 대조하고, 필수 plan/diff/validation을 optional로 낮추거나 잘라 보내지 않는다. 다른 프로젝트·중복/추가 ID·빈 필수 지침·전체 32 KiB 초과·decode 뒤 본문 변경도 거절한다.
- [WorkflowRuntimeBinding](../Sources/PlocRuntime/Workflow/WorkflowRuntimeBinding.swift)은 manifest와 실제 저장 계획 canonical JSON, 업무 목표·예약된 원래 선행 artifact를 대조한 뒤 binding에 저장한다. 기존 fixture binding에 optional adapter/context/reviewBinding을 추가해 이전 schema-1 binding의 관측을 유지한다. 새 예약 전 binding 개방·원래 command/hash/epoch·journal/자식 identity·unknown 슬롯·재실행 금지 계약은 바꾸지 않았다.
- [WorkflowCodexAdapter](../Sources/PlocRuntime/Workflow/WorkflowCodexAdapter.swift)는 계획/회고 read-only/never, 구현 workspace-write/on-request를 사용한다. 기존 CodexProvider의 구독/정책/MCP handshake·정확한 승인/중단을 재사용하며 새 세션으로 시작한다. capability는 역할별로 제한하고 exactResume/usage를 광고하지 않는다. 기존 legacy/mobile 등록 guard는 그대로다.
- [WorkflowClaudeReviewer](../Sources/PlocRuntime/Workflow/WorkflowClaudeReviewer.swift)는 고정 JSON schema·도구 0개·strict MCP/설정 배제 flags·attempt UUID 세션·stdin/EOF를 사용하는 별도 합성 실행이다. [WorkflowReadOnlySandbox](../Sources/PlocRuntime/Workflow/WorkflowReadOnlySandbox.swift)는 파일 쓰기/네트워크를 차단하며 프로젝트 자료 읽기도 막는다. 시스템 runtime과 pinned fixture 읽기만 예외다. [OwnedProcess](../Sources/PlocRuntime/OwnedProcess.swift)에 입력 EOF 메서드를 추가했으며 출력/자식 소유권은 유지한다.
- CLI-shaped envelope의 실패/권한 거절·session/binding·필수 구조화 결과·엄격한 Boolean을 확인한다. provider가 보고하지 않은 실효 모델은 nil로 남기고 usage는 수집하지 않는다. 원시 stdout/stderr/exit/truncation은 attempt 아래 `provider-response.json`에 저장한다. `reviewResult`는 정확한 성공 runtime/session과 journal에 저장한 전체 normalized 응답까지 대조한다. 중단/unknown/응답 변경은 결과 성공으로 노출하지 않는다.
- [WorkflowReview](../Sources/PlocCore/Workflow/WorkflowReview.swift)는 plan/base/지침/검증 설정/manifest, 변경 검토에서는 candidate/target binding도 검증한다. coverage·필수 validation evidence·지적 처리를 모두 요구한다. high/blocking의 applied 표시나 agent 기각으로 gate를 열지 않는다. 사람이 기각한 결정도 정확한 review digest에 묶어 같은 finding ID가 재사용된 새 지적에 적용하지 않는다. 이 Core 함수는 **적격성 검사**이며 실제 테스트 실행·사람 인증·업무 완료/승인 처리는 후속 계층의 책임이다.

### 검증과 발견한 결함

새 시험은 [Context 3](../tests/PlocCoreTests/WorkflowContextTests.swift), [Review 3](../tests/PlocCoreTests/WorkflowReviewTests.swift), [Provider 9](../tests/PlocRuntimeTests/WorkflowProviderTests.swift), 총 **15개**다. interpreter 두 종류와 Codex 세 역할은 각 시험 안에서 검사한다.

- 입력 bytes/hash·생략 round-trip과 누락/잘림/다른 프로젝트/중복/과대 입력, decode 뒤 변조를 확인했다. 저장 계획 해시만 맞추고 다른 본문을 넣던 구현 결함을 assertion 실패로 재현한 뒤 canonical 계획 대조로 차단했다.
- 검토 binding/coverage·실패/누락/다른 attempt/중복 validation·high 지적 처리를 확인했다. 같은 finding ID에 과거 사람 기각을 재사용하던 결함을 결과 digest로 막았다. 마지막 수정본에도 현재 binding의 새 검토가 필요하다.
- P0 Claude 합성 6사례를 제품 parser로 실행했다. 추가로 숫자 `0`을 Boolean `false`처럼 받아들이던 bridging을 typed decoder로 차단했다. 누락된 `--json-schema`와 attempt 세션 고정을 실제 자식 argv/stdin으로 검증했다. 실제 CLI transcript나 live schema 호환성 검증은 아니다.
- 합성 Codex가 세 역할의 정책과 정확한 JSON prompt를 받았고 새 session이 runtime에 귀속됐다. 합성 Claude의 source/config/hooks 파일 쓰기와 source 추가 읽기는 OS에서 거절됐으며 원본 내용이 보존됐다. 검토 재열기/중복 start는 재실행하지 않았다. plain `accept`·소유 중단 뒤 부분 출력은 review가 되지 않는다.
- 성공한 raw result만 남고 runtime을 unknown으로 바꾼 경우, 그리고 raw normalized 응답이 journal 최종 응답과 달라진 경우를 assertion 실패 → 수정 → 통과로 확인했다. 원시 파일 존재/exit 0/transport 종료·슬롯 반환을 성공 근거로 대체하지 않는다.

환경/fixture 문제를 구분한다. 최초 샌드박스 실행의 4 issues는 기존 macOS backupd XPC/파일 보호 호출 차단이므로 보호를 유지하고 같은 시험을 sandbox 밖에서 실행했다. 읽기 전용 자식의 초기 exit 134는 dyld 초기화였고 루트 디렉터리 자체의 읽기만 허용해 해결했다. `/usr/bin/python3`는 이 기기의 Xcode shim을 거치므로 fixture는 이미 설치된 `/Library/Developer/CommandLineTools/usr/bin/python3`로 고정했다. 프로젝트 자료 접근 권한을 넓히지 않았다. Codex fixture의 누락된 `turn/started`와 추가 검토 fixture의 누락된 보호 대상 파일도 수정했다. 초기 새 API 미정의/`try` 누락 컴파일 오류와 제품 assertion 실패는 별개다. Debug PCM cache 경고가 남으며 release 경고와 구분한다.

### 최종 검증

- 집중 새 **15 tests 통과**, 실패/skip 0, 3.504초: `.build/workflow-mvp-p3c-20261206/final-focused.log`.
- 기존 P3-B 151 + 새 15 = **166 tests 통과**, 실패/skip 0, **14.723초**: `final-combined.log`.
- `bash scripts/build-macos.sh`: release **PlocDesktop/PlocRuntimeService/PlocPTYLauncher** build·ad-hoc/strict 서명 exit 0: `final-release.log`. 서비스 등록·앱 실행·배포는 하지 않았다.
- 재현은 §3의 합성 환경/캐시 옵션과 다음 명령을 따른다. `PLOC_TEST_MODE=1`과 live flags unset을 유지한다.

```sh
swift test --filter 'Workflow|CodexAdapterTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree|InProcessRuntimeTests|RegisteredProcessTests|crashedParentBeforeGONeverExecutes'
bash scripts/build-macos.sh
```

Swift 내부 연결 변경이므로 Python unittest/전체 부하/native UI/실제 CLI smoke는 실행하지 않았다. 해당 영역 변경 때 `python3 -m unittest discover -s tests -v`와 README의 임시 `--storage-directory` UI 절차를 별도로 실행한다. 기존 250ms 초과/관측 영향은 미해결이다.

### 남은 P3와 인계

현재 registration은 합성 전용이다. 실제 CLI의 구독 인증·관리 설정/자동 지침/hooks/plugins/MCP 배제·실효 권한/모델·usage 전체 범위는 미검증이며 합성 OS sandbox/문서 리뷰 성공으로 actual gate를 열지 않는다. 일반 Codex/Claude 구조화 응답 지원이나 운영 비용·성능 개선을 주장하지 않는다.

다음은 N개 artifact 공간/common Git identity·WorkspaceLease·불변 commit/ref·allowlist export, 고정 validation runner, usage observer/collector와 실패 회귀다. 현재 manifest는 **로컬 호출자가 선택한 문자열/참조**를 검증하며 Git에서의 원본 export, base/candidate/target OID·전체 diff·실제 검증 증거의 올바름은 아직 연결하지 않았다. provider 승인/usage 귀속·UI 관측 수명/report·업무 review gate/router도 남았다. 전체 P3 gate 뒤 이후 승인된 계획을 이어간다.

기존 소스 수정은 `WorkflowRuntimeBinding`·`OwnedProcess` 2개이며 새 제품 소스 5·시험 3개다. 기존 문서 수정은 맥락 3개·구현 계획·validation·fixture README다. 착수 434개 hash와 맥락 원문을 `.build/workflow-mvp-p3c-20261206/`에 보존했다. 보존/공백/문서 링크/ctx 검사 결과는 같은 디렉터리의 `final-check.json`과 `final-hashes.json`을 따른다.

여러 구현·회귀를 마친 단위 경계에서 사전 허용된 같은 프로젝트 local/xhigh 새 채팅으로 나머지 P3를 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅에는 이 절·WORKFLOW-058·MASTER_PLAN 상단/다음 작업만 전달하며 전체 대화를 fork하지 않는다. 원 채팅은 최종 보존 점검 후 편집을 멈춘다. 새 개발 worktree·subagent·commit/push/PR/merge·배포는 없으며 모든 기존 미커밋과 실제 자료/비용/기기/서비스/계정/사용자 브랜치 반영·게시 경계를 유지한다.

최종 보존 점검: 의도한 기존 소스 2·문서 6 외 **426개 착수 hash 일치**, 새 제품 소스 5·시험 3개만 추가했다. 맥락 3개의 이전 본문은 MASTER_PLAN 갱신 날짜 외 그대로 보존했다. 문서 로컬 링크 **582개**, 변경 파일 공백 검사, `git diff --check`, ctx shell 문법/status가 모두 통과했다. release warning은 0이며 최종 HEAD/branch는 `b042386`/`feat/codex-collection-probe`다.

## 14. P3-D 합성 Git artifact·계보·allowlist export (2026-12-07)

같은 checkout/단일 agent에서 P3-C 이후 artifact 계층을 구현했다. 새 제품 소스는 [WorkflowArtifacts](../Sources/PlocRuntime/Workflow/WorkflowArtifacts.swift)·[WorkflowGit](../Sources/PlocRuntime/Workflow/WorkflowGit.swift), 새 시험은 [WorkflowArtifactTests](../tests/PlocRuntimeTests/WorkflowArtifactTests.swift)다. 기존 제품 소스/시험·Package·runtime schema 6/업무 schema 1은 수정하지 않았다. **P3 전체는 미완료**이며 이 API는 아직 runtime dispatch/고정 runner/업무 완료에 자동 연결되지 않는다.

### 구현 계약

- `openSynthetic`는 synthetic 프로젝트와 private 임시 저장소만 받는다. 등록된 프로젝트 경로·계획·현재 branch/base OID·repository/common Git/admin/objects/refs inode·config/marker digest·저장/잠금 디렉터리를 고정한다. clean source, linked worktree 역방향 등록, Git 버전과 실행 설정을 재검사한다. 모든 작업은 기존 `WorkspaceLease`의 같은 lockDirectory namespace에서 artifact root와 **공통 Git 디렉터리**를 잠근다. 호출자는 기존 엔진과 같은 lockDirectory를 전달해야 한다. 외부 Git 도구까지 통제하는 잠금은 아니다.
- `prepare(dispatch)`는 프로젝트/workflow/plan/role/attempt/reservation·정확한 선행 artifact 집합을 대조한다. 승인 계획의 위상 순서/Step ID 순서로 합성하며 각 합성의 parent OID 순서·merge-base·전략·결과 OID를 저장한다. 서로 다른 재시도의 공통 조상이 섞이면 tree가 같아도 거절한다. UUID별 detached worktree와 생성 intent를 보존하며 interrupted intent/기존 미확인 경로는 자동 재실행하지 않는다.
- `finalize`는 별도 index로 전체 최종 tree를 만들고 입력 대비 변경 경로가 step scope 안인지 검사한다. worker의 commit 이력은 채택하지 않고 **기록된 입력 commit을 단일 parent로 가진 commit**을 만든다. 고정 author/committer/email/timestamp/message와 Git 옵션을 사용한다. commit/tree OID·patch digest·생산 attempt·선행 IDs를 저장하고 `refs/ploc/workflow/<workflowID>/<attemptID>`에 zero-old-value CAS/`--no-deref`로 보존한다. 이미 저장된 결과를 덮어쓰지 않는다.
- artifact 조회는 저장한 생성 intent/space/결과의 계보, ref/OID/tree/parent/patch를 대조한다. ref 누락·교체는 incomplete이며 새 ref 생성으로 복구하지 않는다. 생성 intent와 ref 사이의 실패에서 남은 디렉터리/객체/기록은 보존한다. 이 단위의 중단 시험은 **합성 잔여 상태**이며 실제 부모 SIGKILL/전원 손실 시험은 아니다.
- `candidate(artifactIDs:)`는 **현재 구현상 모든 step이 implementation인 계획**만 지원한다. 전체 step의 artifact 집합·공통 조상 일관성을 확인한 뒤 code sink만 한 번 합성하고 별도 candidate ref를 보존한다. 이는 Git 후보이지 검증/검토/완료된 workflow가 아니다. 문서 typed artifact·문서/코드 혼합 DAG·최신 attempt/stale 여부는 후속 workflow 연결 책임이다. 기존 결과를 삭제하거나 성공 상태를 수정하지 않는다.
- `export`/`exportCandidate`는 base/후보/target OID, base부터 후보까지의 **전체 diff**, 선택 파일의 before/after UTF-8 bytes를 Git 객체에서 읽는다. 모든 변경 경로를 allowlist에 명시해야 하며 삭제·이름 변경의 양쪽을 포함한다. 원본의 미커밋 bytes를 섞지 않는다. binary/비UTF-8/누락/전체 export 24 KiB 초과는 자르지 않고 차단한다. 결과는 필수 `.diff` ContextRequirement/입력으로 만들 수 있고 기존 packet의 전체 32 KiB 제한도 별도로 적용된다. 실제 validation evidence는 아직 생성하지 않는다.
- Git 실행은 shell 없는 고정 argv·분리한 global/system config·30초 제한·stdout/stderr 각 2 MiB 한도를 사용하고 취소한 소유 Process를 정리한다. 실제 모델/CLI를 실행하지 않는다. 사용자 config를 변경하지 않으며 hook/fsmonitor/외부 diff/textconv를 사용하지 않는다.

### 지원 범위와 남은 경계

첫 합성 구현은 보수적으로 일반 파일 tree와 기본 local Git config만 지원한다. `.gitattributes`/`.gitmodules`, symlink/hardlink, submodule, skip-worktree/assume-unchanged, filter/custom driver/include/추가 local config, alternates/grafts/shallow 등을 거절한다. 이는 모든 일반 저장소를 지원한다는 뜻이 아니다. 실제 프로젝트 활성화 전에 지원 정책/권한 경계를 별도로 검증해야 한다.

Git 작업 공간 분리는 OS 보안 격리가 아니다. 기존 Claude read-only sandbox는 그대로이며, 이 Git 계층의 전후 검사·잠금은 외부 프로세스의 동시 변경을 완전히 방지하는 증명이 아니다. artifact가 존재해도 runtime 종료·필수 검증·현재 검토가 없으면 업무 완료로 채택할 수 없다. 과거 artifact 보존과 최신 선행 선택은 별개이며 coordinator가 유효 reservation/후손 invalidation을 적용해야 한다.

### 실제 검증과 발견한 결함

새 시험 **20개**가 다음을 검사한다.

- 정확한 ancestor commit의 자식 전달, N개 UUID 공간, 두 프로젝트 분리, linked checkout의 공통 Git 잠금.
- diamond 공통 조상 1회, parent 순서 독립 재조립, 단일/다중 sink, merge-base/전략 기록, 고정 metadata의 동일 OID, gc 이후 artifact/candidate ref 보존.
- dirty source/config/filter/attributes/index flags·잘못된 프로젝트/actual 등록·target 이동·worktree/marker/objects 교체·scope 이탈·충돌 거절과 source index/HEAD/bytes 보존.
- immutable 결과 재조회, metadata 계보 변조·누락/변경 ref·중복 prepare에서 선행 ref 변경·중단 잔여 intent의 재실행 차단.
- committed bytes export, 전체 allowlist coverage, binary/과대 입력 차단, 삭제/추가 양쪽 bytes와 ContextManifest round-trip.

실제 assertion 실패 5건을 수정했다. (1) worker commit을 정상화하지 못하고 HEAD 변경으로 거절함, (2) 서로 다른 공통 조상 attempt를 섞음, (3) 저장된 artifact의 parent IDs 변조를 허용함, (4) 중복 prepare에서 바뀐 선행 ref를 재검사하지 않음, (5) 공통 objects 디렉터리의 symlink 교체를 허용함이다. 각각 `red-boundaries.log`, `red-integrity.log`, `red-common-git.log`와 후속 green/final log로 확인한다. 새 API 미정의 컴파일 실패(`red-api.log`, `red-candidate-api.log`)는 이 assertion 실패와 구분한다.

- 집중 **19 tests 통과**, 실패/skip 0, 17.602초: `.build/workflow-mvp-p3d-20261207/final-focused.log`. 이후 삭제/추가 export·packet 시험 1개를 추가하고 결합 실행에서 검증했다.
- 기존 166 + 새 20 = **186 tests 통과**, 실패/skip 0, **25.395초**: `final-combined.log`. 기본 Swift Testing 동시 설정이며 성능 비교 실험이 아니다.
- `bash scripts/build-macos.sh`: release **PlocDesktop/PlocRuntimeService/PlocPTYLauncher** 및 ad-hoc/strict 서명 exit 0, release warning 0: `final-release.log`. 서비스 등록·앱 실행·배포는 하지 않았다.
- 재현은 §3의 환경/캐시 옵션에 아래 filter를 사용한다. live flags unset과 `PLOC_TEST_MODE=1`을 유지한다.

```sh
swift test --filter 'Workflow|CodexAdapterTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree|InProcessRuntimeTests|RegisteredProcessTests|crashedParentBeforeGONeverExecutes'
bash scripts/build-macos.sh
```

Debug PCM cache 경고는 별도로 남는다. Swift 내부 합성 Git 계층 변경이므로 Python/전체 부하/native UI/실제 provider smoke는 실행하지 않았다. 해당 변경 시 `python3 -m unittest discover -s tests -v` 및 README의 임시 `--storage-directory` UI 절차를 따른다. **250ms 초과/관측 영향은 미해결**이며 이번 결과로 해결 처리하지 않는다.

### 후속과 인계

다음은 고정 validation runner의 소유 실행/timeout/취소/정확한 artifact digest·로그·실패 evidence → artifact/export와 ContextManifest/runtime dispatch 연결 → usage observer/collector 및 provider 승인/usage 귀속이다. Git 후보 생성으로 검증 gate를 대신하지 않는다. 전체 P3 gate 뒤 P4 이후 승인된 계획을 이어간다. 실제 provider gate·모델/개인 자료 전송·비용·서비스/기기/계정·사용자 브랜치 반영/게시는 그대로 별도 경계다.

여러 구현·회귀 뒤 artifact 단위 경계에서 사전 허용된 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 사용량은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-059·backlog 최신 절·이 §14와 관련 코드/시험만 확인하고, 긴 과거 맥락/Claude 리뷰를 반복하지 않는다. 기존 binding 개방 시점·원래 command/hash/epoch·journal/child identity·unknown 슬롯·예산·후손 invalidation 계약을 유지한다. 원 채팅은 최종 점검 후 편집을 멈춘다.

착수 파일 hash 442개와 이전 맥락 본문을 `.build/workflow-mvp-p3d-20261207/`에 보존했다. 기존 파일 변경은 맥락 3개·구현 계획·validation뿐이며 새 소스 2개·시험 1개를 추가했다. 최종 보존/문서/ctx 검사 결과는 `final-check.json`·`final-hashes.json`을 따른다. 개발 checkout의 HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 미커밋을 보존하며 commit/push/PR/merge·새 개발 worktree·subagent·배포는 수행하지 않았다. 시험의 Git commit/worktree/ref는 합성 임시 저장소에서만 만들었다.

최종 보존 검사: 허용한 문서 5개 외 **437개 착수 파일 hash 일치**, 새 제품 소스 2·시험 1개만 추가했다. 이전 맥락 3개 본문은 그대로 보존했다. 변경 문서의 로컬 링크 **588개**, 공백·`git diff --check`·ctx shell 문법/status가 통과했다. `.build/workflow-mvp-p3d-20261207/final-check.json`과 `final-hashes.json`에 결과를 남겼다.

## 15. P3-E 고정 명령 검증 실행기 (2026-12-07)

P3-D 이후 같은 checkout/단일 agent에서 [WorkflowValidationRunner](../Sources/PlocRuntime/Workflow/WorkflowValidationRunner.swift)와 [WorkflowValidationTests](../tests/PlocRuntimeTests/WorkflowValidationTests.swift)를 추가했다. 기존 `WorkflowArtifacts`에는 검증용 Git 객체 읽기, `WorkflowRegistration`에는 pinned 파일 digest의 내부 재사용, `OwnedProcess`에는 부분 출력/종료 관측을 보존하는 내부 수집 경로를 더했다. 기존 수집기의 기본 출력 한도·runtime schema 6/업무 schema 1·Package·wire DTO는 유지한다. **P3 전체는 미완료**이며 workflow 완료·runtime dispatch·검토 gate에 자동 연결하지 않았다.

### 구현 계약

- `openSynthetic`는 private 임시 저장 공간과 명시 synthetic 프로젝트만 받는다. 원본 저장소 내부/상위 공간을 검증 저장소로 등록하지 못하게 하고 canonical 경로·directory inode/소유권/권한을 확인한다. 등록은 명령 ID·고정 executable/argv·상대 cwd·허용 locale 환경·timeout, launcher/executable identity와 SHA-256, 프로젝트·계획을 저장한다. 재열기는 같은 설정만 허용한다. 실행 요청에는 새 명령/환경/기한을 받을 수 없다. 실제 CLI/모델 gate는 열지 않는다.
- `WorkflowArtifacts.validationInput`은 저장된 artifact/ref/계보와 step의 validation ID를 대조하고 Git tree/blob에서 **전체 파일 bytes와 executable mode**를 읽는다. worker의 변경 중인 폴더를 복사하지 않는다. 새 실행 UUID의 폴더로 materialize하며 tracked 파일 bytes/mode를 실행 전후 다시 대조한다. artifact의 commit 기반 reference digest를 P1 `WorkflowValidationEvidence.targetDigest`와 연결한다. 실행 후 source artifact/ref도 재확인한다.
- 실행 폴더는 **`.git` 없는 스냅샷**이다. cwd는 등록된 상대 하위 디렉터리만 허용한다. build 출력 등 새 파일은 허용하지만 tracked 입력 변경·삭제·symlink/hardlink 교체·cwd identity 변경은 실패다. 첫 범위는 P3-D의 regular-file tree에 최대 1,024개 파일/전체 16 MiB, Git 한 호출 2 MiB 제한을 적용한다. Git metadata에 의존하는 검증이나 candidate/E2E는 아직 지원했다고 보지 않는다.
- 원래 `OwnedProcess.prepareRegistered`의 READY/GO·identity/PGID 확인을 재사용한다. 같은 lockDirectory namespace의 `WorkspaceLease`로 runner 저장소를 단일 소유하며 두 프로젝트는 분리한다. 명령에는 ambient HOME/API key/agent 설정을 전달하지 않는다. 등록 locale과 고정 PATH/PWD/TERM 등 **실효 환경**을 결과에 기록한다. 모델이 작성한 통과 요약으로 검증을 대신하지 않는다.
- durable intent → prepared child identity → dispatch intent → GO → 수집/사후 대조 → 최종 결과를 기록한다. 같은 실행 ID는 원래 결과만 조회하고 새 실행하지 않는다. `active.json`을 intent보다 먼저 저장하며 이전 미완료/종료 미확인 실행이 있으면 **다른 새 실행 ID도 차단**한다. 활성 포인터 손상/누락도 자동 초기화하지 않는다. intent/prepared/running만 남거나 저장 경로/등록이 교체되면 incomplete/오류이며 자동 재실행하거나 복원 PID에 신호를 보내지 않는다. 저장 실패를 성공으로 반환하지 않는다. `state`는 마지막 기록 단계이며 복원 프로세스의 생존 증명이 아니다. 미해결 활성 실행을 자동 해제하는 API는 없으며, 전체 P3 연결에서 정확한 종료 근거/사람 확인에 따른 해제를 별도로 설계·검증해야 한다.
- timeout은 GO 직전의 monotonic deadline 기준이다. 취소/timeout은 확인된 소유 프로세스 그룹만 중단하고 취소되지 않는 수집 작업에서 부분 stdout/stderr와 실제 exit를 보존한다. 그룹 종료 확인과 부모 exit는 별도 필드다. 부모만 종료하고 자식이 남으면 exit 0이어도 실패이며, 이미 회수한 PGID에 signal하지 않는다. timeout·취소 flags도 각각 보존한다.
- stdout/stderr는 binary `Data`로 각각 **16 KiB**까지 보존한다. 한도를 넘으면 `truncated`를 표시하고 실패 처리한다. JSON/private 0600 결과에 원문 bytes·실행 설정·artifact·시각·process identity·실패 사유와 결과 digest를 함께 저장한다. 조회 시 digest와 등록 argv/cwd/환경/timeout을 대조한다. raw exit 0이어도 취소·timeout·변조·부분 로그·종료 미확인이면 `evidence.passed`가 되지 않는다.

### 실제 검증과 수정

신규 **15 tests**는 정상/비정상 종료·정확한 argv/환경·artifact digest·stdout/stderr·timeout/취소·중복/재열기·중단 intent·등록 변경·실제 gate 거절·파일/저장 경로/ref 교체·잔여 자식·두 프로젝트/동시 요청·하위/누락 cwd·binary/로그 한도를 확인한다.

실제 음성 회귀에서 (1) 저장 결과의 로그/환경/cwd 변조를 허용함, (2) 잔여 자식이 있을 때 부모의 raw exit를 잃음, (3) 원본 저장소를 저장 경로로 등록하면 파일을 작성함을 재현하고 수정했다. `red-integrity.log`·`red-registration.log`와 후속 green/final log가 근거다. 결과 대조 중 Foundation URL의 디렉터리 표시 차이로 정상 재조회가 거절되는 실패도 확인해 실제 파일 경로로 대조했다(`green-integrity.log`의 실패 → `green-path.log` 통과).

처음 sandbox 안의 실행은 프로세스 준비에 실패했다. 취소 시험의 무제한 대기를 중단하고 제한/종료 조건을 추가한 뒤 기존 합성 실행 권한으로 검사했다. GO 이후 고정 50ms에 취소하던 시험은 fixture 실행 전 취소될 수 있어 실제 시작 marker를 기다리도록 변경했다. 이는 제품 timeout/250ms 성능 기준을 완화한 것이 아니다. API 미정의/시험 문자열 컴파일 실패는 assertion 회귀와 구분한다.

- 활성 슬롯 보강 전 집중 **15 tests 통과**, 실패/skip 0, **13.727초**: `.build/workflow-mvp-p3e-20261207/final-focused.log`.
- 보강 전 결합 **217 tests 통과**, 실패/skip 0, **31.266초**: `before-unknown-final-combined.log`.
- 공유 수집 경로의 기존 `RegisteredManifestTests` **3 tests 통과**, 실패/skip 0, **0.136초**: `final-manifest.log`.
- 활성 슬롯 보강 집중 **3 tests 통과**, 실패/skip 0, **5.661초**: `green-unknown.log`.
- **최종 결합 220 tests 통과**, 실패/skip 0, **33.206초**: `final-combined.log`. 기존 186 + 신규 15 + `RuntimeBootstrapTests` 16 + `RegisteredManifestTests` 3이다.
- `bash scripts/build-macos.sh`: 최종 release **PlocDesktop/PlocRuntimeService/PlocPTYLauncher**와 ad-hoc/strict 서명 exit 0, release warning 0: `final-release.log`. 서비스 등록·앱 실행·배포는 하지 않았다.

§3의 env/cache 옵션과 live flags unset·`PLOC_TEST_MODE=1`로 재현한다.

```sh
swift test --filter 'Workflow|CodexAdapterTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree|InProcessRuntimeTests|RegisteredProcessTests|RegisteredManifestTests|RuntimeBootstrapTests|crashedParentBeforeGONeverExecutes'
swift test --skip-build --filter RegisteredManifestTests
bash scripts/build-macos.sh
```

Debug PCM cache 경고는 남는다. Swift 내부 실행/저장 단위라 Python/전체 부하/native UI/실제 provider smoke는 실행하지 않았다. 해당 변경 시 `python3 -m unittest discover -s tests -v`와 README의 임시 `--storage-directory` UI 절차를 따른다. **250ms 초과/관측 영향은 미해결**이며 이 결과로 닫지 않는다.

기존 `InProcessRuntimeTests.concurrentStartsUseOneRevisionAndOneWorkspace`의 경합도 최종 결합에서 발견했다. 준비 중 snapshot 뒤 READY/GO가 revision을 갱신하면 `workspaceBusy`보다 선행하는 `staleRevision` 검사가 실패하는데, 시험이 이를 기다리지 않았다. 제품 guard와 기대 오류를 그대로 두고 출력 없이 sleep하는 fixture의 `running` 상태를 확인한 뒤 busy 검사한다. `red-existing-start-combined.log`의 220개 중 1개 실패와 `green-existing-start.log`의 집중 1개 통과가 근거이며 최종 결합 220개에서 통과했다. 이 시험 파일 외 기존 시험은 수정하지 않았다.

### 남은 연결·지원 한계

현재 API는 신뢰하는 고정 합성 명령을 실행하는 단위다. 스냅샷과 전후 검사는 OS sandbox나 외부 프로세스 동시 변경에 대한 보안 증명이 아니다. 결과/metadata digest는 무결성 검사이며 같은 사용자 권한의 악의적 기록 전체 재작성에 대한 서명은 아니다. 이번 interrupted 시험은 합성 잔여 상태이며 **새 runner 자체의 부모 SIGKILL/전원 손실 검증을 완료한 것은 아니다**. 기존 P3-B runtime 부모 종료 검증과 구분한다.

`result`/중복 `run`은 원래 실행의 역사적 결과를 반환한다. 이후 최신 artifact/stale 여부·현재 검토/검증 설정 변경과의 대조·workflow 상태/슬롯 반영은 후속 연결 책임이다. runner 결과가 있어도 runtime 종료·현재 유효 선행·필수 validation ID 전체·검토 gate를 만족하지 않으면 업무 완료가 아니다. candidate/E2E·Git 의존 검증·더 큰 로그 저장 정책은 후속 단계에서 별도 검증한다.

다음은 artifact/export와 ContextManifest/runtime dispatch 및 고정 runner evidence 연결, 문서 typed artifact/혼합 DAG·현재 attempt/stale 선택, usage observer/collector·provider 승인/usage 귀속이다. UI 관측 수명/report·검토 gate/router와 전체 P3 gate 뒤 승인된 이후 계획도 남았다. 합성 후속에 새 승인을 요구하지 않는다. 실제 모델/개인 자료 전송·비용·서비스/계정/기기·사용자 브랜치 반영/게시/배포는 별도 경계다.

### 보존과 인계

착수 445개 파일 hash와 이전 맥락 본문은 `.build/workflow-mvp-p3e-20261207/`에 보존했다. 변경은 기존 소스 3개·기존 시험 1개·문서 5개와 새 소스/시험 각 1개뿐이다. 허용한 변경 외 **436개 착수 파일 hash 일치**를 최종 확인했다. 기존 소스/시험 4개에서도 이번 추가 부분만 제거해 계산한 hash가 착수 값과 일치했다(`preserved-code.json`). 이전 맥락 3개 본문과 P3-E 이전 validation/계획을 보존한다. 최종 문서/공백/ctx/보존 검사는 `final-check.json`, 전체 파일 hash는 `final-hashes.json`을 따른다.

여러 실패 회귀·복구 점검을 마친 단위 경계에서 사전 승인된 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-060·backlog 최신 절·이 §15와 관련 코드/시험만 읽으며 긴 이전 맥락/Claude 리뷰를 반복하지 않는다. 원 채팅은 최종 보존 점검 뒤 편집을 멈춘다. HEAD `b042386`/branch `feat/codex-collection-probe`·기존 미커밋과 원래 binding/복구/슬롯/예산/후손 invalidation 계약을 유지한다. commit/push/PR/merge·새 개발 worktree·subagent·배포는 수행하지 않았다.

최종 문서 검사: 로컬 링크 **594개**의 대상, 변경 파일 공백, `git diff --check`, ctx shell 문법/status가 모두 통과했다. 예상하지 않은 변경/추가 파일은 없다.

## 16. P3-F 코드 산출물·runtime·검증 근거 연결 (2026-12-07)

P3-E 이후 [WorkflowArtifactBridge](../Sources/PlocRuntime/Workflow/WorkflowArtifactBridge.swift)와 [WorkflowArtifactBridgeTests](../tests/PlocRuntimeTests/WorkflowArtifactBridgeTests.swift)를 추가했다. 기존 `WorkflowArtifacts`·`WorkflowRuntimeBinding`·`WorkflowCodexAdapter`·`WorkflowCoordinator`에는 선택형 연결만 추가했다. runtime schema 6/업무 schema 1·기존 공개 호출의 기본값·모바일 DTO·Package와 이전 시험은 유지한다. **코드 단계의 합성 연결 단위이며 P3 전체는 미완료다.**

### 연결 계약과 호출 순서

1. `WorkflowRuntimeBinding(store:artifacts:launch:)`을 **새 예약 전에 연다**. 기존 command는 여전히 관측만 하고 재제출하지 않는다. 예약된 정확한 dispatch에 `WorkflowArtifactBridge.prepare`를 호출한다.
2. `prepare`는 저장 계획·현재 최신 attempt·선행의 현재 만족 결과·stale/retry/timeout/control을 확인한다. 승인 계획 JSON과 실제 Git 객체의 전체 diff/선택 파일 bytes로 ContextManifest를 만든다. 전체 diff를 포함하지 않는 allowlist, 필수 선택 파일 부재, 32 KiB 초과는 거절한다. `allowedPaths`는 각 선행 export에서 실제 존재해야 하는 **명시적 파일 선택**이며, 미래에 생길 경로 패턴이 아니다.
3. 최초 준비물(등록 공간·입력 OID/계보·manifest·선택 경로)을 sidecar `artifacts/preparation-<attemptID>.json`에 고정한다. `WorkflowCodexAdapter.launch(registration:preparation:)`은 그 공간만 받는다. runtime은 저장된 준비물·Git 재export·깨끗한 작업 폴더/index·실행 파일 등록을 다시 대조하고 준비물을 기존 binding에 optional 필드로 보존한다. 근거 없는 diff나 준비 연결 없는 Codex 선행 입력은 제출하지 않는다. 기존 무선행 합성 fixture 호출은 유지한다.
4. GO 직전에도 최신 attempt·선행·기한을 다시 확인한다. 이 검사에 실패한 준비 자식은 기존 소유 실행의 중단/종료 기록 경로로 정리한다. freshness를 공통 `sourceCheck`에 섞지 않으므로 stale/기한 경과 후에도 원래 runtime은 관측·정리할 수 있다.
5. 호출자는 소유 runtime 종료를 관측한 뒤 기존 `artifacts.finalize`와 고정 `runner.run`을 실행한다. `bridge.finish(...validationRunIDs:)`는 **저장된 실행 ID만 조회**한다. 검증 명령을 새로 만들거나 자동 재실행하지 않는다. 정확한 runtime binding/종료, artifact와 보존된 모든 선행 ref, 현재 지침·검증 설정, 필수 validation ID 전체, 정확한 artifact/종료 확인을 대조한다. 검증 실패 또는 runtime 실패는 원래 근거를 남기고 단계 실패로 반영한다. 누락·중복·다른 프로젝트/시도·미종료 근거는 채택하지 않는다.
6. 최초 채택 선택은 `artifacts/completion-<attemptID>.json`에 dispatch/runtime reference·manifest digest·validation 실행 ID와 전체 결과 digest·단계 결과/판정으로 보존한다. 짧은 공통 WorkspaceLease로 여러 bridge 인스턴스의 기록을 직렬화한다. 다른 실행 ID로 같은 통과 evidence를 다시 제시해도 원래 선택을 교체하지 않는다. 이 기록 뒤 aggregate 갱신이 실패하면 같은 근거로 재조회/CAS만 수행할 수 있고 새 실행하지 않는다. 기록 존재 자체는 workflow 반영 성공을 뜻하지 않는다.
7. 모든 비동기 조회 뒤 record revision을 잡고, 코디네이터 actor에서도 현재성과 기한을 다시 대조한 뒤 기존 `finish`/CAS를 쓴다. 선행 재시도·후손 invalidation 시 과거 artifact/runner 결과는 그대로 보존하며 현재 성공으로 다시 채택하지 않는다. 전체 workflow 완료·검토 승인·candidate 반영은 수행하지 않는다.

### 실패 회귀와 검증

- `red-unbound.log`: Git 증명 없는 diff가 binding까지 들어가는 **2개 assertion 실패**를 확인했다. 초기 시험의 Swift `try` 누락과 sandbox 파일 보호 오류는 이 기능 결함과 구분한다. 기존 합성 실행 권한으로 재실행해 결함을 재현했다.
- 첫 연결 시험의 자식 준비 실패는 아직 없는 `b.txt`를 필수 export로 선택한 fixture 오류였다. `diagnose-child.log`·`diagnose-prepare.log`에서 current/space 이후 export 경계를 확인했고 기존 필수 파일 거절을 유지하며 실제 선행 파일 선택을 수정했다. 임시 진단 출력은 제거했다.
- `red-completion.log`·`red-lineage-config.log`: 동일 통과 값의 다른 실행 ID 채택, 현재 설정 변경, 선행 ref 교체 후 완료 허용을 재현했다. 최초 선택 기록·설정 대조·재귀 계보 검증으로 수정했다.
- `red-deadline.log`·`red-instruction.log`: 관측 전 기한 경과와 자체 hash는 일치하지만 바뀐 준비 지침을 허용하는 실패를 확인했다. 현재 기한 검사와 최초 준비 기록 대조로 수정했다.
- `red-before-go.log`: GO 직전 invalidation 뒤에도 실제 GO가 전송된 **1개 assertion 실패**를 확인했다. GO 직전 현재성을 다시 검사하도록 수정했다.
- 신규 집중 **10 tests 통과**, 실패/skip 0, **16.751초**: `.build/workflow-mvp-p3f-20261207/final-focused.log`. 입력 위조 시험은 diff/지침 두 인자를 사용한다. 코드의 실제 부모→자식 파일 전달, 고정 검증과 workflow 결과 연결, runtime 미관측/실패, 검증 실패/누락/중복/외부 자료, 재열기·선행 재시도·원래 결과 보존을 포함한다.

- 최종 결합 **230 tests 통과**, 실패/skip 0, **39.289초**: `.build/workflow-mvp-p3f-20261207/final-combined.log`. P3-E의 관련 220개와 신규 10개다.
- `bash scripts/build-macos.sh`: release **PlocDesktop/PlocRuntimeService/PlocPTYLauncher** 빌드와 ad-hoc/strict 서명 exit 0, release warning 0: `final-release.log`. 앱 실행·서비스 등록·배포는 하지 않았다.
- Debug PCM cache 경고는 기존처럼 남는다. Swift 내부 연결 범위라 Python/전체 부하/native UI/actual provider smoke는 실행하지 않았다. 해당 변경의 후속 검증은 `python3 -m unittest discover -s tests -v`와 README의 임시 `--storage-directory` UI 절차를 따른다.

재현은 §3의 live flags unset/cache 옵션/`PLOC_TEST_MODE=1`과 다음 filter를 사용한다.

```sh
swift test --filter 'Workflow|CodexAdapterTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree|InProcessRuntimeTests|RegisteredProcessTests|RegisteredManifestTests|RuntimeBootstrapTests|crashedParentBeforeGONeverExecutes'
bash scripts/build-macos.sh
```

### 남은 범위와 인계

이 bridge는 implementation/code 전용이다. 문서 typed artifact·문서/코드 혼합 DAG·현재 artifact 집합의 candidate/검토 binding 연결이 다음이다. 저수준 P2 합성 `finish`는 기존 fixture API로 남으며 제품 router/UI는 이 증명 경로를 사용하도록 후속 연결해야 한다. 자동 finalize/validation 스케줄링·복구 UI, runner 자체 부모 SIGKILL/전원 손실·미해결 실행 해제, usage observer/collector·provider 승인 귀속, UI 관측 수명/report·review/router, 전체 P3 gate와 이후 승인된 단계도 남았다. 이번 gate를 실제 모델·실사용 완료로 확대하지 않는다.

새 연결은 synthetic Codex fixture와 private 임시 Git만 사용했다. actual 등록·모델/개인 자료 전송·비용·서비스/기기/계정·사용자 브랜치 반영/게시/배포는 그대로 별도 경계다. snapshot/digest/metadata는 OS 보안 격리나 같은 사용자 권한의 악의적 전체 기록 재작성 방어가 아니다. 선택한 불변 artifact 근거의 연결이며 검토 승인·전체 workflow 성공을 뜻하지 않는다. **250ms 초과/관측 영향 미해결**도 유지한다.

여러 음성 회귀와 연결 검증을 마친 단위 경계에서 사전 승인된 같은 프로젝트 local/xhigh 새 채팅으로 나머지 P3를 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-061·backlog 최신 절·이 §16과 실제 코드/시험을 읽고 긴 이전 맥락/Claude 리뷰를 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존하며 원 채팅은 최종 보존 검사 후 편집을 멈춘다.

### 보존 점검

착수 **447개 파일** hash와 이전 맥락 3개 본문을 `.build/workflow-mvp-p3f-20261207/`에 저장했다. 허용한 기존 소스 4개·문서 5개 외 **438개 착수 파일 hash 일치**, 새 소스/시험 각 1개만 추가했다. 기존 소스 4개에서 이번 연결 부분을 제거한 hash도 착수와 일치한다(`preserved-code.json`). 이전 맥락은 새 절 삽입만 했고 본문을 삭제/교체하지 않았다. 로컬 문서 링크 **600개**, 공백·`git diff --check`·ctx shell 문법/status 검사도 통과했다. `final-check.json`·`final-hashes.json`이 최종 보존 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 보존하며 commit/push/PR/merge·새 개발 worktree·subagent·배포는 수행하지 않았다.


## 17. P3-G 문서·혼합 DAG·현재 candidate 검토 연결 (2026-12-07)

P3-F의 코드 bridge를 문서 산출물과 현재 candidate 검토 입력으로 확장했다. 신규 소스는 Core `WorkflowDocument`, Runtime `WorkflowDocumentArtifact`·`WorkflowDocumentBridge`·`WorkflowCandidateBridge`·`WorkflowRuntimeRecordStorage`다. 기존 `WorkflowArtifacts`·`WorkflowArtifactBridge`·`WorkflowCodexAdapter`·`WorkflowClaudeReviewer`·`WorkflowRuntimeBinding` 5개만 연결했다. 신규 시험은 `WorkflowDocumentArtifactTests`·`WorkflowCandidateBridgeTests`·`WorkflowRuntimeRecordTests`다. **P3 전체는 미완료**이며 실제 모델/승인/통합 검증/반영의 gate를 열지 않는다.

### 문서·혼합 계보 계약

- `WorkflowDocument`는 planning/retrospective 역할, schemaVersion 1, title과 ID/text section의 최대 16 KiB JSON이다. 알 수 없는 필드·중복/빈 section·역할 불일치·과대 응답을 거절한다. `WorkflowDocumentContract`는 앱에서 선택한 필수 section 검사이며 승인 계획의 **해당 단계 validation ID**로 고른다. 같은 역할의 다른 단계 계약을 합쳐 보내지 않는다.
- `WorkflowArtifactBridge(...documentContracts:)`의 `prepare`가 문서 출력 schema와 선택 계약을 필수 ContextManifest 입력으로 고정한다. 기존 read-only Codex sandbox를 사용한다. 지침/검증 버전/선택 경로/계약이 바뀌면 원래 준비물을 교체하지 않는다.
- `finishDocument`는 정확한 종료 runtime의 **전체 journal 응답**을 읽는다. 4 KiB snapshot 미리보기나 호출자가 전달한 문서를 완료 근거로 쓰지 않는다. 형식 오류·필수 section 누락·runtime 실패는 단계 실패다. 원문은 runtime에, 응답 digest·선택 계약·결과는 최초 completion 기록에 남는다. 구조 검사는 내용의 정확성·사람 승인·Claude 검토 통과를 뜻하지 않는다.
- 문서는 별도 typed sidecar와 content digest로 보존하고, inherited input OID를 로컬 ref로 유지한다. 문서 단계는 코드 commit을 만들지 않는다. 코드→문서→코드 및 문서→코드 두 갈래→문서 sink에서도 선행 코드의 합성 상태를 이어받는다. 문서 원문과 상속한 코드 diff/선택 파일을 후속 입력에 모두 포함한다.
- prepare·완료·재조회·candidate export에서 문서/코드 공통 계보를 대조한다. 이미 저장된 문서를 다시 finalize할 때도 재귀 선행 ref를 확인한다. 과거 artifact/검증 결과를 지우지 않으며 최신 attempt·retry·invalidation·기한과 coordinator의 최종 CAS 경계를 유지한다.

### 현재 candidate와 검토 연결

1. 모든 코드/문서 producer가 현재 만족 결과를 가져야 `prepareReview(reviewDispatch)`가 진행된다. review 노드는 producer 집합에서 제외한다. 저장된 원래 completion/준비물·command/runtime reference·지침/검증 버전과 runner 실행 ID/전체 결과 digest 또는 문서 계약을 대조한다. 저수준 P2 fixture 결과만으로 이 경로를 통과할 수 없다.
2. candidate는 producer 전체의 정확한 artifact 집합과 sink 계보로 만든다. 필수 입력에는 승인 계획, 문서 원문, base→candidate 전체 diff/선택 파일, 원래 검증 결과·계약·completion digest가 들어간다. `allowedPaths`는 실제 존재하는 명시적 파일 선택이며 전체 diff coverage와 기존 24 KiB export/32 KiB context 한도는 유지한다.
3. 최초 `review-preparation-<attemptID>.json`을 고정한다. `WorkflowRuntimeBinding(...candidateBridge: bridge, launch: ...)`은 **예약 전에 열고**, `WorkflowClaudeReviewer.launch(registration:preparation:)`을 사용한다. 준비물·현재 artifact 집합을 재구성해 대조한 뒤 exact candidate/base/target OID·manifest digest의 binding을 read-only synthetic reviewer에 연결한다.
4. GO 직전에는 await 없이 현재 review attempt·선행 결과와 최초 completion digest 집합을 재검사한다. 변경된 producer만 표시되고 review attempt 자체에 invalidation이 아직 없어도 GO가 차단된다. freshness는 원래 runtime 관측/중단용 sourceCheck에 섞지 않는다.
5. `currentReviewResult`는 조회 전후에 현재 선택을 재검사한 **원래 normalized review**를 반환한다. 재시도 후에는 현재 결과로 채택하지 않지만 `runtime.reviewResult`의 역사적 근거는 보존한다. 이 API는 review 단계 성공·disposition 처리·통합 candidate 검증·workflow 완료·반영 승인을 하지 않는다. 의미적 검토/사람 확인 및 exact candidate validation은 별도 후속 gate다.

### 큰 runtime binding의 저장

합성 검토 packet은 전송 한도 안이었으나 command/task/context/preparation에 중복 직렬화된 binding은 **109,968/109,976 bytes**로 기존 64 KiB 파일 한도를 넘었다(`red-binding-size.log`). `RuntimeStoragePolicy`의 한도를 올리지 않고 binding만 `WorkflowRuntimeRecordStorage`로 보존한다.

64 KiB 이하 기존 inline binding은 그대로 읽는다. 더 큰 기록은 최대 총 512 KiB, 16 KiB 원문 조각별 hash와 전체 hash/byte count를 가진 manifest로 저장한다. 각 파일은 기존 64 KiB/0600/no-follow 정책을 사용한다. 모든 조각을 쓴 뒤 manifest를 공개하며, 누락/손상/심볼릭 링크/미완성은 오류로 남긴다. 원래 command/hash/epoch·DB/journal/run/generation/child identity를 재작성하거나 unknown을 자동 해제하지 않는다. 이 기록 형식은 runtime DB schema 6·업무 schema 1·모바일 DTO 변경이 아니다. snapshot/digest를 OS 격리 또는 같은 사용자 권한의 악의적 전체 기록 재작성 방어로 확대하지 않는다.

### 실패 회귀와 실제 검증

- `red-document.log`: planning 준비 거절을 재현한 뒤 문서 공간과 코드 finalize 금지를 연결했다.
- `red-document-binding.log`: 실제 합성 실행 권한에서 문서 bridge 연결 부재를 확인했다. sandbox 내부의 macOS 파일 보호 `storageBlocked`는 별도 환경 오류였다.
- `red-candidate.log`·`red-review-unbound.log`: 현재 혼합 artifact의 candidate 구성과 reviewer runtime 연결 부재를 재현했다.
- `review-and-malformed.log`: JSON 파싱 오류가 문서 실패 결과로 정리되지 않는 결함을 수정했다. 원래 응답을 보존하며 decoding만 실패로 바꾼다.
- `red-binding-size.log`: 큰 binding 저장 실패와 실제 크기를 확인했다. `WorkflowRuntimeRecordTests`는 기존 inline 형식, byte 보존/상한, 손상/누락/심볼릭 링크를 검사한다.
- `red-freshness-format.log`: 문서 재finalize의 선행 ref 누락, 필수 출력 형식 누락, GO 전 검사를 제거했을 때 무효 후보가 실제 GO에 도달하는 실패를 확인했다. 해당 검사는 복원/보강했고 진단 출력은 제거했다.
- `red-step-contract.log`→`green-step-contract.log`: 같은 planning 역할에 서로 다른 validation ID가 있는 단계들을 구분하도록 수정했다.
- 종료한 runtime을 참조한 복원 시험, 등록 cwd 밖 reviewer fixture, `permission_denials`가 없는 fixture 응답은 제품 guard를 유지하고 시험 구성을 바로잡았다. 실제 CLI 호환성 근거로 사용하지 않는다.

신규 초기 집중 **11 tests 통과**, 실패/skip 0, **65.885초**(`focused.log`), 추가 단계별 계약 **1 test 통과**(`green-step-contract.log`)다. 최종 결합은 기존 230+신규 12 = **242 tests 통과**, 실패/skip 0, **95.860초**(`final-combined.log`)다. 아래 명령은 §3의 live flags unset/cache 옵션과 `PLOC_TEST_MODE=1`을 사용했다.

```sh
swift test --filter 'Workflow|CodexAdapterTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree|InProcessRuntimeTests|RegisteredProcessTests|RegisteredManifestTests|RuntimeBootstrapTests|crashedParentBeforeGONeverExecutes'
bash scripts/build-macos.sh
```

`bash scripts/build-macos.sh`는 release **PlocDesktop/PlocRuntimeService/PlocPTYLauncher** 빌드와 ad-hoc·strict 서명까지 exit 0, release warning 0으로 완료했다(`final-release.log`). 앱 실행·서비스 등록·배포는 하지 않았다.

Debug PCM cache 경고는 기존처럼 남는다. Swift 내부 연결 범위이므로 Python/전체 부하/native UI/actual provider smoke는 실행하지 않았다. 필요 시 `python3 -m unittest discover -s tests -v`와 README의 임시 `--storage-directory` UI 절차를 따른다. 이 시험 시간은 **기존 250ms 초과/관측 영향 미해결**을 해소한 성능 결과가 아니다.

### 남은 범위와 인계

다음은 자동 finalize/validation orchestration과 runner 자체 부모 SIGKILL/전원 손실·미해결 실행 해제/사람 확인, usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·review/router와 전체 P3 gate다. 이후 승인된 계획도 계속한다. 현재 review 단계의 완료/지적 처리/승인과 통합 candidate validation은 자동화하지 않았다. 문서 역할은 승인 계획 안의 typed 결과이며 새 workflow 계획 생성·사람 승인 UI를 구현한 것은 아니다.

P3-G 단위의 여러 실패 회귀·복원 검증을 마쳤으므로 AGENTS.md의 사전 허용에 따라 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-062·backlog 최신 절·이 §17과 실제 코드/시험만 읽고 이전 Claude 검토/P0~P3-F 전문을 반복하지 않는다. 같은 checkout/단일 agent와 모든 미커밋을 보존하며 기존 채팅은 최종 보존 검사 뒤 편집을 멈춘다. 실제 모델/추가 개인 자료 전송·비용·서비스/계정/기기·사용자 브랜치 반영/게시/배포는 별도 경계다.


### 보존 점검

착수 **449개 파일** hash와 편집 대상의 이전 본문을 `.build/workflow-mvp-p3g-20261207/`에 보존했다. 허용한 기존 소스 5개·문서 5개 외 **439개 착수 파일 hash가 일치**하고, 새 소스 5개·시험 3개만 추가했다. 기존 맥락/계획/검증 문서 본문은 순서와 내용을 유지하며 새 절만 추가했다. 로컬 문서 링크 **604개**, 공백·`git diff --check`·ctx shell 문법/status도 확인했다. `final-check.json`·`final-hashes.json`을 최종 근거로 사용한다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 보존하며 commit/push/PR/merge·새 개발 worktree·subagent·배포는 하지 않았다.

## 18. P3-H 자동 finalize/validation orchestration (2026-12-07)

새 `WorkflowArtifactOrchestrator`와 `WorkflowOrchestrationTests`를 추가하고 기존 `WorkflowValidationRunner`·`OwnedProcess`에 선택형 현재성 검사만 연결했다. 기존 `WorkflowValidationTests`의 취소/다른 프로젝트 검증 순서 한 곳을 수정했다. **P3 전체는 미완료**이며 실제 모델·통합 candidate validation·review 승인·전체 workflow 완료의 gate를 열지 않는다.

### 동작과 저장 경계

- 호스트가 `finalizePending(workflowID:)`를 호출하면 최신 producer attempt 중 결과 없는 단계를 처리한다. 정확한 runtime 종료가 아직 없으면 pending으로 남긴다. 각 단계의 완료 기록/오류를 분리하며, 완료 목록에는 실패 결과로 기록된 단계도 포함한다. 신규 provider 제출이나 UI 관측 loop의 수명을 소유하지 않는다.
- 코드 단계는 원래 runtime/preparation·설정·현재 선행을 확인하고 artifact를 고정한 뒤 필수 validation ID 전체를 실행한다. 고정 runner 결과의 실행 ID·전체 digest·정확한 artifact·종료 확인을 기존 `bridge.finish`에 전달한다. 검증 실패도 원래 evidence와 단계 실패로 남긴다. 문서 단계는 기존 `finishDocument`의 전체 journal 응답/해당 단계 계약만 사용한다.
- `artifacts/finalization-selection-<attempt>.json`에 최초 선택을 먼저 고정하고 `finalization/<attempt>.json`에 제출 시작/결과 digest를 보존한다. 미완료 runner 호출은 재시도하지 않는다. 제출 후 결과 없음·종료 미확인·진행 파일 누락은 오류이며 새 ID를 만들지 않는다. 같은 workflow의 과거 미해결 제출은 다른 attempt/재시도의 신규 검증도 막는다. selection과 진행 파일 사이 중단도 보수적으로 미해결이다.
- actor 재진입 guard와 공유 파일 lease로 중복 orchestration을 막는다. 완료 sidecar가 aggregate CAS보다 먼저 저장된 경우 원래 completion의 ID 선택을 유지한다. stale/retry/기한/중단은 계속 현재성 검사로 거절하고 역사적 근거를 지우지 않는다.
- `WorkflowValidationRunner.run(...validateCurrent:)`은 선택형 확장이고 기존 호출 기본값은 nil이다. 등록 검증/실행 준비/GO 직전과 `OwnedProcess.collectValidation`의 100ms 간격 검사에서 현재성을 확인한다. 무효화·중단·기한/조회 실패 시 소유 자식 그룹만 중단한다. 결과의 raw exit/실패/종료 확인은 원래 runner에 보존하며 복원 PID에 signal하지 않는다.
- 취소와 다른 오류가 겹쳐도 `CancellationError`를 우선 전달한다. 이미 저장한 runner 결과를 삭제하거나 재실행하지 않는다. 업무 schema 1/runtime schema 6·모바일 DTO·Package·원래 runtime binding/unknown 슬롯·예산·후손 invalidation은 그대로다.

### 실패 회귀와 실제 검증

- `red-orchestration-authorized.log`: 종료 provider 이후 단계가 unknown에 남고 artifact/검증/완료가 연결되지 않는 실패. 최초 sandbox 내부의 `storageBlocked`와 시험 컴파일/fixture 인자 오류는 별도 실행 문제로 바로잡았으며 제품 guard를 낮추지 않았다.
- `red-stale.log`: 제출 경계에서 이미 무효화한 단계가 실제 검증 프로세스를 실행/통과한 실패. GO 전 현재성 콜백을 연결했다.
- `red-owned-validation.log`: 실행 중 무효화/중단 후에도 검증의 후속 marker가 만들어지는 실패. 소유 수집 중 현재성 검사·중단을 연결했다.
- `red-missing-record.log`·`red-unknown-slot.log`: 진행 기록 누락에 새 ID 실행, 이전 미해결 제출에도 다른 attempt 실행이 가능한 실패. 별도 최초 selection과 과거 제출 검사로 차단했다.
- 제출 직후/결과 저장 후/완료 직전 checkpoint 예외와 재열기에서 원래 ID/결과만 채택했다. 다른 preparation·필수 복수 검사 실패·잘못된 문서·문서→코드→review 경계도 검사했다. 이 checkpoint 예외는 runner 자체 부모 SIGKILL/전원 손실 시험이 아니다.
- `combined-before-wait-fix.log`: 관련 252 tests 중 신규 대기 경계와 기존 취소 순서에서 3 issues. 신규 시험은 artifact 준비를 검증 자식 시작 대기에 포함했고, 기존 3초 timeout 시험은 다른 프로젝트 실행을 기다린 뒤 취소했다. 제출 신호 이후의 별도 시작 대기와 취소 관측을 먼저 하는 순서로 수정했다. 제품 timeout·검사 기준은 유지했다.
- `combined-before-cancel-fix.log`: 252 tests 중 취소/종료 미확인에서 2 issues. 종료 미확인 guard가 만든 오류가 호출자 취소를 일반 실패 보고서로 바꾸는 결함은 `red-cancel-priority.log`에서 결정적으로 재현/수정했다. 소유 중단 자체를 검사하는 새 fixture는 shell+sleep 자식 대신 단일 Python 프로세스로 구성했다. 잔여 자식 그룹을 미해결로 두는 기존 runner 시험/guard는 유지했다.

최종 집중 **26 tests 통과**, 실패/skip 0, **23.271초**(`focused-final.log`). 최종 결합은 기존 242+신규 11 = **253 tests 통과**, 실패/skip 0, **107.986초**(`final-combined.log`)다. §3의 live flags unset/cache 옵션과 `PLOC_TEST_MODE=1`로 아래 명령을 실행했다.

```sh
swift test --filter 'Workflow|CodexAdapterTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree|InProcessRuntimeTests|RegisteredProcessTests|RegisteredManifestTests|RuntimeBootstrapTests|crashedParentBeforeGONeverExecutes'
bash scripts/build-macos.sh
```

release **PlocDesktop/PlocRuntimeService/PlocPTYLauncher** 빌드와 ad-hoc·strict 서명까지 exit 0, release warning 0이다(`final-release.log`). 앱 실행·서비스 등록·배포는 하지 않았다. Debug PCM cache 경고는 남는다. Swift 내부 연결이므로 Python/전체 부하/native UI/actual provider smoke는 실행하지 않았다. 필요 시 `python3 -m unittest discover -s tests -v`와 README의 임시 `--storage-directory` UI 절차를 따른다. 새 100ms 관측은 성능 검증이 아니며 **기존 250ms 초과/관측 영향 미해결**을 해소하지 않는다.

### 보존과 후속 인계

착수 457개 파일 중 허용 소스/시험 3개·문서 5개 외 **449개 hash가 일치**하며 새 소스/시험 각 1개만 추가했다. 이전 문서 본문은 순서/내용을 보존하고 새 절만 추가했다. `.build/workflow-mvp-p3h-20261207/initial-hashes.json`·`final-hashes.json`·`final-check.json`을 근거로 사용한다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 보존했으며 commit/push/PR/merge·새 개발 worktree·subagent·배포는 하지 않았다.

다음은 runner 자체 부모 SIGKILL/전원 손실 검증 가능 범위와 미해결 runner/finalization 제출 해제·사람 확인, usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·review/router와 전체 P3 gate 뒤 승인 계획이다. 복원 PID를 signal하거나 unknown을 자동 해제하지 않는다. 실제 모델/추가 개인 자료 전송·비용·서비스/기기/계정·사용자 브랜치 반영/게시/배포는 별도다. snapshot/hash를 OS 격리나 악의적 로컬 전체 기록 재작성 방어로 확대하지 않는다.

여러 구현/실패 회귀 뒤 단위 경계에서 AGENTS.md의 사전 허용에 따라 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-063·backlog 최신 절·이 §18과 실제 Git/관련 코드·시험만 읽고 이전 Claude 검토/P0~P3-G 전문을 반복하지 않는다. 기존 채팅은 최종 보존 검사 뒤 편집을 멈춘다.


## 19. P3-I runner 부모 종료·명시적 제출 해제 (2026-12-07)

`WorkflowValidationRecovery` 값 계약과 runner/orchestrator의 복구 조회·사람 확인 API를 추가했다. 기존 업무 schema 1/runtime schema 6·wire DTO·Package를 변경하지 않았다. 이 단위는 **합성 검증 슬롯 복구**이며 P3 전체/actual gate·UI 사람 확인 화면·provider 승인/usage 귀속의 완료가 아니다.

### 복구와 사람 확인 계약

- `WorkflowValidationRunner.recovery(id:artifact:validationID:)`는 등록 digest·정확한 artifact/검증 ID·원래 record digest/부재·process identity·현재 종료 관측을 반환한다. 조회는 복원 PID/PGID에 종료 신호를 보내지 않는다. `kill(..., 0)`은 존재/권한 관측만 한다. boot 불일치·identity 없음은 unknown이며 자동 해제하지 않는다.
- `confirmTermination(snapshot, confirmation:)`은 명시적인 `processesStopped`와 비어 있지 않은 확인 사유를 요구한다. 호출자는 실제 사람 확인을 받은 로컬 host여야 하며 provider 응답·모델 도구에서 호출하면 안 된다. 저장 상태가 달라진 확인, 다른 등록/프로젝트, 살아 있는 리더와 같은 boot의 남은/조회 불가 그룹, 진행 중 소유 실행/다른 writer는 거절한다. PID 재사용 그룹도 보수적으로 차단하고 signal하지 않는다.
- `release-<run>.json`은 원래 snapshot·확인·시각을 별도로 보존한다. 원래 result/log/exit/terminationConfirmed를 바꾸거나 성공 evidence를 만들지 않는다. `terminationRelease(id:)`로 원래 해제 기록을 조회한다. 해제한 ID는 재실행하지 않으며 다음 **새 ID**의 슬롯만 열 수 있다. active.json이 다음 ID로 바뀐 뒤에도 해제 기록의 원래 binding을 검증한다. 누락된 active.json·손상 기록은 확인으로 우회하지 않는다.
- `WorkflowArtifactOrchestrator.recovery(workflowID:attemptID:)`는 최초 selection과 준비물·dispatch/runtime·artifact·검증 목록/결과 digest·진행 파일의 존재 여부를 대조한다. 진행 파일 누락은 조회할 수 있지만 최초 selection이 없거나 손상되면 해제하지 않는다. 스냅샷 비교는 관측값 변화와 원래 저장 기록의 변화를 구분한다.
- `confirmAbandonment(snapshot, confirmation:)`은 artifacts의 불변 `finalization-abandonment-<attempt>.json`을 먼저 보존한 뒤 미해결 runner ID를 각각 해제한다. 중간 실패는 원래 snapshot/확인으로 이어가며, 남은 미해결 ID가 있으면 다른 attempt의 검증도 계속 막힌다. 진행 파일과 selection은 다시 만들거나 바꾸지 않는다. 이미 통과한 검증 결과는 그대로 남으며 최초 선택을 폐기한 attempt를 finish할 수 없다. completion sidecar/업무 결과가 이미 있는 attempt는 포기 처리하지 않는다.
- 해제는 자동 retry·provider 슬롯 반환·단계 성공이 아니다. provider는 원래 runtime 종료 evidence로 별도 관측하고, retry는 기존 coordinator의 명시적 retry·예산·후손 invalidation 경계를 거친다. 새 attempt만 새 검증 ID로 진행한다. UI/report/router에서 사람 확인과 원래 확인 기록의 재개를 연결하는 작업은 후속이다.

### 실패 회귀와 검증 범위

- `red-release-guard.log`: 해제 기록을 무시하는 이전 active 슬롯 검사로 잠시 되돌렸을 때 새 ID 실행이 `incomplete`로 실패했다. 실행 후 소스를 자동 복원했다. 최초 sandbox 내부 시험은 합성 자식이 실행되지 않아 회귀 근거에서 제외하고, 이후 실제 성공 선행 조건과 기존 합성 권한으로 확인했다.
- `red-finalization.log`: 제출 시작/최초 selection만 저장/진행 파일 누락 3경계에서 사람 확인 경로가 없는 실패. `red-completed-release.log`: 이미 완료한 attempt까지 포기 기록을 쓸 수 있었던 실패. `red-saved-result-gap.log`: 원래 runner 결과는 있지만 진행 파일이 없는 미완료 attempt의 포기 처리를 거절한 실패. 각각 정확한 완료·기록 경계로 수정했다.
- `red-live-group.log`: 리더가 종료하고 후손 그룹이 남은 unknown에서 사람 확인만으로 해제되던 실패. 같은 boot의 그룹 존재/권한 관측을 추가했고 리더가 사라졌다는 사실만으로 해제하지 않는다. 기존 결과는 종료 미확인으로 보존한다.
- 신규 12개 시험은 실제 runner 부모 SIGKILL 7경계(active 저장/intent 저장/준비 자식/GO 전/GO 후/결과 저장 전/후), 생존 자식 거절·자연 종료·재열기·같은 ID 재실행 금지, boot 불일치·active 누락·다른 등록/오래된 확인/손상, finalization의 부분 해제·결과 보존·명시 retry를 다룬다. runner crash fixture는 별도 Swift Testing 프로세스를 종료한다. 최초 fixture는 임시 cwd에서 상대 launcher 경로가 깨져 `storageBlocked`였으며 기존 bundle 기반 탐색으로 수정했다.
- **실제 전원 손실/기기 재부팅은 수행하지 않았다.** 저장은 기존 temp 파일 fsync → rename → 부모 디렉터리 fsync를 그대로 사용한다. SIGKILL·누락/손상 주입·다른 boot 표본은 OS/디스크 전원 차단 내구성 보증이 아니다. 최종화 해제 중간점 시험은 checkpoint 예외이며 실제 최종화 부모 SIGKILL로 확대하지 않는다.

### 동시 timeout 대조 — 미해결

`focused.log`의 집중 동시 36 tests는 4개 시험/8 issues로 실패했다. 기존 `workflowValidationBindsArtifactCommandAndBothLogs`, `workflowValidationUsesRegisteredSubdirectoryAndMissingCWDFailsClosed`와 신규 `workflowValidationChangedHistoryRejectsStaleHumanConfirmation`, `workflowValidationMissingRecordNeedsExactExplicitConfirmation`에서 3초 timeout·출력 없음이 관측됐다. 제품 timeout·종료 guard·테스트 동시 실행 기준을 바꾸지 않았다.

`failure-subset.log`는 이 4개와 live-group 회귀를 묶은 5 tests가 6.986초에 통과했다. `diagnostic-focused.log`의 임시 계측 집중 38 tests는 49.498초에 통과했고, 수집 48표본의 GO→수집 시작 최대 117.692ms/수집 예약→실행 최대 117.689ms였다. timeout 1건은 원래 의도한 2초 timeout fixture였다. `diagnose.py`, `traces/`, `diagnostic-summary.json`이 근거다. 계측 소스는 자동 복원했다. **이 대조에서 실패가 재현되지 않았으므로 앞선 3초 timeout 원인은 미확정이다.** 전체 반복으로 해결 처리하지 않으며 기존 250ms 초과/관측 영향 미해결·H의 100ms 관측 성능 미평가와도 구분한다.

### 최종 코드 검증

임시 계측을 제거한 최종 코드에서 기존 관련 253+신규 12 = **265 tests 통과**, 실패/skip 0, **123.000초**(`final-combined.log`)다. §3의 live flags unset/cache 옵션과 `PLOC_TEST_MODE=1`로 다음 filter를 실행했다.

```sh
swift test --filter 'Workflow|CodexAdapterTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree|InProcessRuntimeTests|RegisteredProcessTests|RegisteredManifestTests|RuntimeBootstrapTests|crashedParentBeforeGONeverExecutes'
bash scripts/build-macos.sh
```

전체 앱/UI·Python·actual provider smoke·전원 차단은 실행하지 않았다. Swift 내부 연결에 대한 검증이며, 필요 시 Python은 `python3 -m unittest discover -s tests -v`, UI는 README의 개인 DB와 분리한 임시 `--storage-directory` 절차를 따른다.

release **PlocDesktop/PlocRuntimeService/PlocPTYLauncher** 빌드와 ad-hoc·strict 서명은 exit0, warning0이다(`final-release.log`). 앱 실행·서비스 등록·배포는 하지 않았다. debug PCM cache 경고는 남는다. `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`도 통과했다.

### 보존과 후속 인계

착수459개 중 허용한 소스3·시험1·문서5 외 **450개 hash**를 보존했고 신규 소스1·시험3개만 추가했다. 기존 문서 본문은 순서/내용을 보존하고 새 절만 추가했다. `.build/workflow-mvp-p3i-20261207/initial-hashes.json`·`final-hashes.json`·`final-check.json`을 근거로 사용한다. HEAD `b042386`/branch `feat/codex-collection-probe`를 유지하고 commit/push/PR/merge·새 개발 worktree·subagent·배포는 하지 않았다. 기존 `OwnedProcess`의 임시 계측도 착수 hash로 복원했다.

간헐적3초 timeout은 원인 미확정 상태로 보존한다. 이후 usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·원래 사람 확인 기록의 조회/재개·review/router·통합 candidate validation과 전체 P3 gate 뒤 승인 계획을 계속한다. 합성 후속에 새 승인은 필요 없으며 actual 모델/개인 자료 전송·비용·기기/서비스/계정·사용자 브랜치 반영/게시/배포 경계는 유지한다. snapshot/hash를 OS 격리나 악의적 로컬 전체 기록 재작성 방어로 확대하지 않는다.

여러 구현/실패 회귀·검증을 마친 단위 경계에서 AGENTS.md의 사전 허용에 따라 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-064·backlog 최신 절·이 §19와 실제 Git/관련 코드·시험만 읽고 이전 Claude 검토/P0~P3-H 전문을 반복하지 않는다. 원 채팅은 최종 보존 검사 후 편집을 멈춘다.

## 20. P3-J 사용량 관측·보존·귀속 (2026-12-07)

신규 `WorkflowUsageCollector.swift`와 `WorkflowUsageTests.swift`, 기존 `CodexProvider`·`WorkflowCodexAdapter`·`WorkflowClaudeReviewer`·`WorkflowRuntimeBinding`의 선택형 관측 연결을 추가했다. 기존 일반 실행은 observer 기본값 nil을 유지한다. runtime schema6/업무 schema1·wire DTO·Package를 바꾸지 않았고 **P3 전체/actual gate는 미완료**다.

### 관측·정규화·보존 계약

- 보고는 원래 dispatch(프로젝트/업무/단계/시도/역할/provider/command), 등록·원래 command를 포함하는 binding digest, storageID/원래 serviceEpoch와 runtime workspace/run/generation에 묶인다. provider의 동일 session/turn 이름으로 다른 프로젝트나 새 attempt를 합치지 않는다. 조회는 journal의 run/session/generation과 source identity를 다시 확인하며, 재열기로 command의 epoch/hash를 교체하거나 실행하지 않는다.
- Codex는 명시 등록된 session과 정확 turn만 받고 total/last의 원래 numeric fields, context window, counter epoch/표본 순번/시각/source digest를 보존한다. total의 마지막 합법 값을 사용하며 중복 snapshot/last·cache/reasoning을 더하지 않는다. 처음부터 빈 합성 session·확인된 turn/start와 합성 completed 경계가 있어야 complete다. 시작값 불명·reset·중단/최종 미확인·완료 뒤 알림은 확정 합계를 내지 않는다. 알림 자체에 포함된 임의 문자열/도구 인수는 usage 파일에 저장하지 않는다.
- Claude는 최종 result envelope의 session을 대조하고 input_tokens + cache_creation_input_tokens + cache_read_input_tokens만 전체 입력으로 합친다. streaming/modelUsage를 중복 합산하지 않는다. 출력/추론은 별도이며 추론을 출력에 더하지 않는다. 실패 result의 유효한 usage도 보존하고 검토 통과/업무 완료와 구분한다. 모델 없는 경우 unknown, Codex thread 모델은 reportedModel, Claude modelUsage key는 effectiveModel 근거가 아니다.
- 누락은 0으로 보정하지 않는다. bool/문자/소수/음수/정수 overflow·필수 필드/부분 응답을 검사하며 정상 숫자는 원래 필드명으로 남긴다. malformed/foreign/reset/64표본 초과는 불완전 사유를 남긴다. source는 synthetic이며 실제 모델 전체 소모·CLI/subagent/compaction 범위나 청구액으로 해석하지 않는다. `.usage` capability는 아직 광고하지 않는다.
- 콜백은 제한된 메모리 버퍼만 갱신하고 승인 writer에서 파일 저장/actor 대기를 하지 않는다. 준비 전 초기 기록·prepare의 정확 runtime binding·기존 관측·collect 반환/실패에서 `usage.json`을 저장한다. 메모리 잠금과 저장 잠금을 분리하고 저장 시 원래 기록/체크섬을 대조한다. live writer가 누락/다른 파일을 덮어쓰지 않는다. 저장 실패는 오류로 전파한다.
- `WorkflowRuntimeBinding.usage(dispatch)`는 역사적 사용량을 읽는다. legacy/미수집/파일 누락은 nil이며 UI는 이를 unknown으로 표시해야 한다. 손상/다른 binding·runtime/session은 오류다. failed/stale 시도 소모는 원래 시도에 남으며 workflow 결과·예산·provider 슬롯을 바꾸지 않는다. 부모 종료 전 마지막 저장 이후 알림 유실은 가능하며, 이번 partial 재열기 시험을 실제 usage 부모 SIGKILL/전원 내구성 검증으로 확대하지 않는다.

### 실패 회귀와 실제 검증

- `red-binding.log`: 기존 실행 종료 후 usage 파일이 없다는 1개 시험/1issue를 확인했다.
- `usage-first.log`·`usage-integration.log`는 신규 코드/시험의 throws 표시와 optional UUID/테스트 macro 컴파일 오류다. 기능 회귀 근거와 구분한다.
- `usage-integration-fixed.log`의 두 실패는 다른 저장소 조회 오류를 invalidBinding만으로 기대한 시험, review의 필수 plan 입력을 빠뜨린 새 fixture였다. 기존 제품 guard를 유지하고 fixture를 수정했다.
- `red-scope.log`: thread 설정 모델의 잘못된 effective 표시, 부분 숫자 소실, 완료 뒤 알림의 잘못된 확정 합계 3개/4issues를 재현해 수정했다. `usage-scope-fixed.log`는 관련36 tests/7.828초 통과다.
- `combined-before-empty-session-guard.log`: 당시280 tests/123.556초 통과 후 정적 점검에서 세션 미등록 nil==nil 귀속 가능성을 발견했다. `red-empty-session.log`의 좁힌1개/2issues로 재현하고 명시 session을 요구하도록 수정했다. 후속 결합은 이 새 변경 검증이며 과거 timeout 해결용 반복이 아니다.
- **최종 코드: 기존265+신규16 = 281 tests 통과**, 실패/skip0, **123.818초**다(`final-combined.log`). §3의 live flags unset/cache 옵션과 PLOC_TEST_MODE=1로 아래 filter를 사용했다. 표본은 합성뿐이며 actual CLI/모델·개인자료를 사용하지 않았다.

```sh
swift test --filter 'Workflow|CodexAdapterTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree|InProcessRuntimeTests|RegisteredProcessTests|RegisteredManifestTests|RuntimeBootstrapTests|crashedParentBeforeGONeverExecutes'
bash scripts/build-macos.sh
```

release 3제품 PlocDesktop/PlocRuntimeService/PlocPTYLauncher와 ad-hoc·strict 서명은 exit0, warning0이다(`final-release.log`). debug PCM cache 경고는 남는다. 앱/UI·Python·실제 provider smoke·usage 수집 성능/실제 부모 종료·전원 차단은 실행하지 않았다. Python 수정이 없고 이번 변경은 Swift runtime 관측 경로다. 필요 시 `python3 -m unittest discover -s tests -v`, UI는 README의 임시 `--storage-directory` 방식으로 개인 DB와 분리한다.

### 보존·후속 인계

착수463개 중 허용 소스4·문서5 외 **454개 hash**와 이전 문서 본문을 보존했고 신규 소스1·시험1만 추가했다. `.build/workflow-mvp-p3j-20261207/initial-hashes.json`·`final-hashes.json`·`final-check.json`이 근거다. `OwnedProcess`와 이전 runner/복구/API 기록을 유지했다. `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`도 통과했다. HEAD `b042386`/branch `feat/codex-collection-probe`, 모든 기존 미커밋을 보존하고 commit/push/PR/merge·새 개발 worktree·subagent·배포는 하지 않았다.

남은 순서는 provider 승인/질문의 업무 귀속·정확 응답/복원, UI 관측 수명/report·usage 측정/원래 P3-I 사람 확인 기록 조회·재개·review/router, 통합 candidate validation 및 전체 P3 gate 뒤 승인 계획이다. 합성 후속에 새 승인은 필요 없다. 실제 모델/추가 개인 전송·비용·기기/서비스/계정·사용자 브랜치 반영/게시/배포는 별도다. I의3초 timeout4개/8issues·기존250ms·H100ms·새 usage 관측 영향은 각각 원인 미확정/미평가로 남는다. hash/snapshot을 OS 격리나 악의적인 로컬 전체 기록 재작성 방어로 확대하지 않는다.

여러 구현·실패 회귀를 마친 경계에서 AGENTS.md의 사전 허용에 따라 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 다음 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-065·backlog 최신 절·이 §20과 관련 코드/시험만 읽고 이전 검토/P0~P3-I 전문은 반복하지 않는다. 원 채팅은 최종 보존 검사 후 편집을 멈춘다.

## 21. P3-K provider 승인·질문 귀속과 응답·복원 (2026-12-07)

### 범위와 계약

P3-J 다음 승인된 합성 단위를 같은 checkout/단일 agent로 이어갔다. `WorkflowRequestRouter`와 runtime binding의 provider 요청 조회/정확 응답/receipt-only 조회를 연결했다. **P3 전체와 actual gate는 미완료**다. 계획/merge/복구 사람 확인의 업무 승인이나 UI, 실제 모델 실행은 이번 단위에 포함하지 않는다.

- Runtime host가 한 journal revision에서 원래 승인과 연결된 receipt를 읽는다. 원래 start command/hash/epoch·binding digest·project/workflow/step/attempt와 storage/workspace/task/run/generation/session을 대조한다. 연결 세대·wire ID의 숫자/문자 구분·turn·target hash·approval revision·기한도 원래 요청에 남는다. 같은 세션/turn/wire ID를 쓰는 두 프로젝트와 한 store/한 binding 내부의 두 프로젝트를 분리한다.
- WorkflowStore에는 원래 승인 ID/runtime 참조·불변 대상 digest·종류/기한/상태만 투영한다. 본문과 질문/답변 정본은 runtime이다. 답변은 기존 epoch-keyed digest 경로를 쓰며 Workflow 파일/이벤트에 원문을 저장하지 않는다. 기존 `WorkflowRequest`에 optional `runtimeRevision`을 더해 늦은 관측의 상태 역전을 차단했다. 필드 없는 이전 payload를 읽고 SQL schema1/runtime schema6·모바일 wire DTO·Package는 변경하지 않았다.
- 기존 승인 writer의 실제 전달 경로를 재사용한다. Runtime claim 직전에 store lock 안에서 현재 계획/최신 attempt·선행 artifact·stale/retry/기한/중단을 다시 확인한다. 두 DB의 원자 transaction/exactly-once를 주장하지 않는다. 호출자가 원래 commandID와 snapshot revision을 유지하며, 동일 payload 재요청은 원래 receipt만 읽고 변경 payload·다른 scope·동시 두 번째 결정은 거절한다. 새 답변 ID/epoch/revision을 자동으로 만들어 재전송하지 않는다.
- `dispatching`은 sending, `written`/`unknown`은 결과 미확인, `observed`는 요청의 transport 관측으로 투영한다. `resolved`는 workflow/도구의 업무 성공이 아니다. 복원 pending은 runtime의 기존 invalidation을 따르고, 복원된 dispatching receipt는 unknown이다. 비밀 답변의 이전 epoch 재전송을 거절하되 답변 없이 원래 receipt를 조회할 수 있다.
- 관측은 `WorkflowRuntimeBinding.observe`와 coordinator의 기존 poll에 연결했다. 새 router의 `refresh`는 여러 workflow의 원래 명령을 조회하고 실패 목록을 반환한다. 이미 알려진 승인 행/binding 누락·손상/다른 source를 빈 요청함으로 표시하지 않는다. 활성 승인 대기 슬롯·예산/후손 invalidation은 바꾸지 않는다.

### 실패 회귀와 검증 기록

근거 디렉터리는 Git 제외 `.build/workflow-mvp-p3k-20261207/`다.

- `red-projection.log`는 새 시험의 throws 표기 컴파일 오류다. `red-projection-fixed.log`는 sandbox의 backupd/백업 제외 보호 실패 `storageBlocked`다. 기존 보호 조건을 유지한 로컬 합성 실행 `red-projection-local.log`에서 요청 0건/귀속 nil/상태 없음 **1개 시험·3 issues**를 재현했다.
- `requests-first.log`·`requests-compiled.log`·`combined-compile.log`·`combined-compile-try.log`는 새 코드/시험의 optional revision·없는 오류 enum·private 호출·macro 내부 try 표기 오류다. 제품 회귀와 구분하고 타입/공개 경로에 맞춰 수정했다.
- `red-projection-order.log`에서 늦은 pending 관측이 resolved를 되돌리는 문제와 알려진 승인 행 누락을 빈 목록으로 반환하는 문제 **2개 시험·3 issues**를 재현했다. runtime revision watermark와 알려진 요청 집합 대조 후 `requests-regression.log`의 관련 **60 tests/9.801초**가 통과했다.
- `red-missing-binding.log`에서 재열기 시 알려진 binding 디렉터리 누락을 빈 요청함으로 반환하는 문제 **1개 시험·1issue**를 재현해 수정했다. 같은 로그의 두 프로젝트 fixture 권한 실패는 새 디렉터리의 0700 누락이며 기존 제품 guard를 유지해 바로잡았다.
- `combined-timing-and-fixture.log`는 **294 tests 중4개·7issues 실패/129.176초**다. 새 시험은 실행 접수를 provider 준비 완료로 가정한 2초 대기(3issues), 각 허용 디렉터리 밖 실행 파일을 등록한 fixture(1issue)였다. 새 관측 시험은 실제 runtime 승인 등록을 기존 fixture와 같은 최대8초 준비 대기로 기다린 뒤 단일 observe의 투영을 검사하도록 바꿨다. 실행 파일도 각 합성 디렉터리 안에 두었다. 제품 timeout/기존 시험 기준은 바꾸지 않았다.
- 같은 결합의 **기존 두 실패는 별도 기록**한다. `malformedManifestNeverReachesREADYOrExecutable(utf8)`는 1초 poll=0 뒤 시험이 SIGKILL하여 exit137(기대77), `workflowValidationRetiredLeaderDoesNotAllowLiveGroupRelease`는 4초 sleep 후손의 recovery 관측이 unknown 대신 exited였다. 실패 시점의 상세 시간 계측은 없어 원인을 확정하지 않는다. 수정한 새 시험13개와 이 두 경로를 좁힌 `focused-timing.log`의 **15 tests/7.969초 통과**로 해결을 주장하지 않는다.

- 이후 `combined-retired-leader.log`는 새13개를 포함한294 tests 중 기존 후손 수명 시험만1issue로 실패했다(127.075초). 해당 fixture는 4초 자연 종료를 가정해, 올바른 exited 관측도 실패시켰다. `WorkflowValidationRecoveryTests`의 이 시험만 **명시 release 파일까지 후손을 유지**하도록 바꾸었다. 시험 실패 시 디렉터리 제거와 bounded watchdog으로 끝나며, 기존 해제 거절·결과 보존 단언/종료 뒤6초 대기는 유지했다. 제품 runner/종료 guard/timeout을 변경하지 않았다. `retired-leader-controlled.log`의 좁힌1개/2.779초가 통과했다. 이 fixture 수정은 기존 manifest 1초/이전3초·250ms 성능 문제를 해소한 증거가 아니다.

### 최종 관련 회귀와 한계

- **경고 정리 전 마지막 관련 결합294 tests: 293 통과·1 실패·skip0, 127.193초, exit1**이다(`final-combined.log`). 신규13개는 모두 통과했다. 명시 release로 바꾼 후손 수명 시험도 결합에서 통과했다.
- 남은 실패는 기존 `RuntimeApprovalTests.storageReadFailureStillRevokesBlockedWriterDuringShutdown`의113행이다. shutdown 시작 뒤40ms 시점에 writer.pendingCount가0이 아니었다. 해당 시험/제품 경로의 기준은 변경하지 않았다. 이후 단독 `approval-shutdown-focused.log`의1개/0.108초는 통과했지만 결합의 지연 원인은 미확정이며 전체 gate를 통과로 표시하지 않는다. 이전 결합의 manifest1초 실패도 후속 통과만으로 닫지 않는다.
- 새 provider 응답의 claim/write 경계 실제 부모 SIGKILL·전원 차단, UI·측정 집계·실제 provider/model smoke는 실행하지 않았다. 이번 restored dispatching 시험은 journal 상태 주입/재열기이며 실제 crash의 완전한 대체가 아니다. 포함된 기존 P3-B/I 부모 종료 시험과 구분한다. Python 변경이 없어 Python 전체는 실행하지 않았으며 필요 시 `python3 -m unittest discover -s tests -v`다. UI는 README의 임시 `--storage-directory` 방법을 따른다.

재현은 §3의 live flags unset/cache 환경에서 다음 filter를 사용했다.

```sh
swift test --filter 'Workflow|CodexAdapterTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeLocalWorkspaceTests|RuntimeFileProtectionTests|parallelWorktree|InProcessRuntimeTests|RegisteredProcessTests|RegisteredManifestTests|RuntimeBootstrapTests|crashedParentBeforeGONeverExecutes'
swift test --filter storageReadFailureStillRevokesBlockedWriterDuringShutdown
bash scripts/build-macos.sh
```

release 빌드/서명 결과와 최종 보존 검사는 아래 기록을 따른다.

### 수정 파일과 보존 범위

- 신규 Runtime: `Sources/PlocRuntime/Workflow/WorkflowRequestRouter.swift`.
- 기존 연결: `Sources/PlocCore/Workflow/WorkflowModels.swift`, `Sources/PlocRuntime/Workflow/WorkflowStore.swift`, `WorkflowRuntimeBinding.swift`, `Sources/PlocRuntime/InProcessRuntimeHost.swift`.
- 신규 시험: `tests/PlocRuntimeTests/WorkflowProviderRequestTests.swift`(13개). 기존 시험은 `WorkflowValidationRecoveryTests.swift`의 후손 수명 fixture/명시 release만 변경했다.
- 문서: 이 validation, 구현 계획, MASTER_PLAN, decisions, backlog. 이전 문서 본문을 보존하고 새 결과/인계만 추가한다.

release 첫 실행은 exit0이지만 새 binding 복원 guard의 미사용 지역 변수 경고1개가 있었다(`release-before-warning-cleanup.log`). 이 우발적인 변수/조건 추가를 원래 guard로 되돌리고, 요청/복원 관련 집중 회귀와 release를 다시 검증했다. 이 작은 정리 뒤 전체294개를 다시 실행하지 않으며 위 결합 결과는 정리 직전의 실제 결과다.

경고 정리 후 **최종 소스 집중31 tests/8.444초/exit0**다(`final-focused.log`). 새 요청13개와 binding 복원15개·기록 저장3개를 포함하며 전체 결합의40ms 실패를 닫는 근거가 아니다.

최종 release 3제품 PlocDesktop/PlocRuntimeService/PlocPTYLauncher·ad-hoc/strict 서명은 **exit0·warning0**이다(`final-release.log`, `post-cleanup-results.json`). 빌드는 앱/서비스 등록·실행·배포를 하지 않는다.

착수465개 중 허용 소스4·시험1·문서5 외 **455개 hash**와 이전 문서 본문을 보존했다. 신규 소스1·시험1만 추가했다. `initial-hashes.json`·`final-hashes.json`·`final-check.json`을 따른다. 최종 `git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`를 수행했다. 전체 문자 단위 문서 비교는 오래 걸려 중단하고, 줄 단위 비교로 이전 본문이 삭제/수정되지 않고 삽입만 됐음을 확인했다. HEAD `b042386`/branch `feat/codex-collection-probe`·미커밋을 보존하며 commit/push/PR/merge·새 개발 worktree·subagent·배포는 하지 않았다.

다음 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-066·backlog 최신 절·이 §21만 먼저 읽고 이전 검토/P0~P3-J 전문을 반복하지 않는다. 새 미해결 승인40ms/manifest1초의 좁힌 조사, provider 응답 실제 부모 종료 경계, UI 관측/report·usage 측정·P3-I 사람 확인/원래 기록 조회·재개·업무 review/router·통합 candidate validation/전체 P3 gate 뒤 승인 계획을 이어간다. 실제 모델/추가 개인 전송·비용·서비스/기기/계정·사용자 브랜치 반영/게시 경계와 이전250ms/H100ms/I3초·관측 성능 미평가를 유지한다. 합성 후속에 새 승인 질문은 필요 없다. 여러 구현·회귀를 마친 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어가며 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 검사 후 편집을 멈춘다.


## 22. P3-L 종료 순서 조사·provider 응답 부모 종료 (2026-12-07)

### 조사와 수정 범위

P3-K 인계의 승인40ms/manifest1초 실패를 단독 통과로 닫지 않고, 좁힌 계측과 순서 회귀를 진행했다. **P3 전체는 미완료**다. 같은 checkout/단일 agent로 기존 미커밋을 보존했다. 근거는 Git 제외 `.build/workflow-mvp-p3l-20261207/`다.

- `shutdown`/workspace drain은 기존에 job 취소 → 동기 `handle.stop()` → 승인 writer 무효화 순서였다. `OwnedProcess.close()`는 mutex 안에서 최대100회×5ms reaping을 기다릴 수 있다. 새 `RuntimeShutdownOrderingTests`는 실제 Codex writer의 차단 입력/손상 journal과 종료 probe를 사용해 두 경로의 `stop, stop, revoked, revoked` 순서를 결정적으로 재현했다(`red-shutdown-order.log`, 1 parameterized test/2 issues). 종료 지연과 승인 무효화를 결합하는 순서 결함은 확인했지만 **과거40ms 실패의 실제 원인/비중은 미확정**이다.
- closing/draining을 먼저 설정하고 메모리의 승인 writer를 무효화한 뒤 job 취소와 소유 자식 stop을 수행한다. drain 중 prepare가 재개돼도 GO를 보내지 않도록 최종 검사에 workspaceDraining을 포함했다. journal 오류가 있어도 queued input을 취소하고 flush로 tail을 보내지 않는 경계를 유지한다. 원래40ms 시험/제품 timeout/프로세스 identity 검사는 변경하지 않았다.
- `instrumented-local.log`의28 tests에서는 대상40ms/manifest가 재현되지 않았다. shutdown 요청→진입0.497ms, stop9.720ms, 요청→revoked18.248ms, 45.309ms 시점 pending0이었다. manifest10표본은 poll4.632~14.512ms, launcher 진입→거절0~1ms였다. 성공 표본이므로 과거1초 실패/성능 gate를 닫는 근거가 아니다.
- 해당 임시 launcher stderr 계측이 고정 로그 비교 두 시험에4 issues를 발생시켰다. 계측 영향과 제품 실패를 구분한다. sandbox의 backupd 확인 차단으로 중단한 최초 실행은 `instrumented-narrow.log`다. 임시 host/launcher 출력은 모두 제거하고 원래 C launcher/OwnedProcess/기존40ms 시험의 bytes를 보존했다.
- manifest 시험의1초 poll과 기대 exit77/실행 marker 부재는 유지했다. 실패 때 spawn·poll 구간/errno/revents와 cleanup SIGKILL **전** waitid(WNOWAIT) 상태를 남긴다. 기존 관측 loop 시험에도 준비/관측 구간과 실제 report 수의 실패 진단만 추가했다. 정상 실행의 debug 로그는 없다.

### provider 응답 실제 부모 종료 계약

- 내부 전용 동기 checkpoint를 claim 직전/직후, dispatching 저장 후 write 직전, writer 반환 직후, receipt settlement 직후에 연결했다. 기본 동작은 no-op이며 public API/schema/wire capability는 확장하지 않았다. 기존 Workflow checkpoint fault 경로를 재사용한다.
- 신규 `WorkflowProviderRequestCrashTests`는 별도 Swift 테스트 부모를 실제 SIGKILL한다. 승인/비밀 질문 각5경계(총10)의 원래 request·command ID·revision·epoch·binding을 보존해 같은 저장소를 재연다. checkpoint 연결 전에는 첫 경계가 부모를 종료하지 않아 실패했다(`red-request-crash.log`). associated-value enum의 Equatable 컴파일 보완은 `request-crash-checkpoints.log`에 구분한다. 연결 후10경계가 `request-crash-compiled.log`의1 test/6.422초로 통과했다.
- claim 전 pending은 invalidated/receipt 없음, claim 후 write intent 전은 notDispatched, dispatching/write 후 settlement 전은 unknown, settlement 후는 written/업무 unknown을 유지한다. 실제 provider가 읽은 응답은 write 전0개/후1개다. 같은 비밀 없는 응답 재요청은 원래 receipt 조회이며 새 commandID/이전 epoch 비밀 답변 재전송은 거절한다. 비밀 원문이 workflow/runtime 영속 파일에 없고 업무 성공/슬롯 반환으로 승격되지 않는지 검사한다.
- 복원 launch factory 호출을 실패로 검사하고, 복원 PID를 signal하지 않으며 원래 fixture의 release/종료를 관측한다. 실제 전원 손실/재부팅, write syscall 내부의 partial-write crash, 실제 provider/model·과금은 이 시험 범위가 아니다. 기존 부분 write/무효화 회귀와 구분한다.

### 결합 회귀와 최종 검증

- 종료 순서 수정 직후 `green-shutdown-order.log`: 신규 순서/기존40ms·승인/manifest **11 tests/0.918초 통과**. 기준을 변경하지 않았다.
- 최초 확장 결합 `final-combined.log`: **321 tests 중2 tests/3 issues 실패, 131.265초/exit1**. 신규 순서 시험의 두 argument가 readiness3초 마감을 실행 준비와 승인 대기에 재사용해 pending 관측 전에 실패했다. 신규 fixture에 각 준비 구간의 별도3초 마감과 실패 시 host 종료를 적용했다. 제품 timeout·기존40ms/1초/4초와 동시 설정은 그대로다.
- 같은 결합의 기존 `workflowObservationLoopCancelsAndStopsOwnedTimeoutWithoutNewDispatch`는 report 수≥2 단언1issue로 실패했다. 이 시험도 실행 준비와 보고 대기에 같은4초 마감을 쓰지만, 당시 구간별 계측이 없어 원인은 미확정이다. 기준을 바꾸지 않고 실패 메시지에 준비/관측 기간·report 수만 추가했다. 후속 통과만으로 해결 처리하지 않는다.
- 실제 provider 응답 부모 종료10경계는 위 결합에서도24.219초로 통과했다. 기존40ms/manifest도 통과했지만 과거 실패/성능 gate는 계속 미해결이다. 최초 빌드에는 기존 debug ModuleCache .pcm 부재와 기존 Desktop test의 불필요 try 경고가 있었으며 제품 소스 새 경고로 분류하지 않는다.

- 신규 readiness 수정 후 동일 filter/동시 설정의 `final-combined-readiness.log`: **321 tests 중318통과·3실패·skip0, 6 issues, 130.788초/exit1**. 신규 순서와 provider crash는 통과했다. 기존 관측 loop는 준비/설정3.398초+관측0.911초/report1(취소 후에도1)로 공유4초 마감에 도달했다. 이 관측은 준비 시간이 보고 대기 예산을 소비했다는 근거이며 준비/실행 지연의 근본 원인은 아니다. 기존4초는 유지했다.
- 나머지 기존 실패는 `workflowOwnedChildFailureBoundariesNeverReplay(afterGO)`의 acceptedNotDispatched(기대 terminationObserved)1issue와 `outputPagesAreBoundedAndTruncationIsExplicit(1100000)`의 unknown/출력0/페이지1(기대 failed/1MiB/다중 페이지)4issues다. 당시 실제 checkpoint 도달/원래 run 오류가 로그에 없으므로 원인은 확정하지 않는다. 각각 **실제로 도달한 checkpoint/시각**, **exitCode/responseNotice**를 실패 진단에만 추가했다. 기준·제품 실행/수집 timeout은 그대로다. 이 진단 추가 뒤 전체 결합은 반복하지 않고 관련 집중 검증을 한다.

- 최종 진단 소스의 `final-focused.log`도 **44 tests 중43통과·1실패/2issues, 9.937초/exit1**다. afterGO 시험은 실제 checkpoint를0.119초에 도달했으나5초 관측 뒤 child unknown/undecidable·슬롯 보존이었다. 이는 앞선 결합의 **acceptedNotDispatched와 다른 관측**이므로 같은 원인으로 합치지 않는다. 다른43개(신규 순서·provider 실제 부모 종료10경계·기존40ms/manifest·관측 loop/대량 출력 포함)는 통과했다.
- afterGO에 대해서만 실패 시 해당 합성 PGID의 PID/PPID/PGID/state/실행명 조회를 추가했다. 인자/환경/전체 시스템 프로세스는 조회하지 않고 복원 PID를 signal하지 않는다. 목적은 이미 종료된 leader 뒤 남은 그룹인지/조회 실패인지 구분하는 것이다. 좁힌 검증과 release 결과는 아래를 따른다. 후속 통과로 위 결합/집중 실패나 과거40ms/manifest/3초/250ms를 닫지 않는다.


`owned-group-diagnostic.log`의 최종 진단 소스 **2 tests/6.499초/exit0**는 afterGO3경계와 provider 응답10부모 종료를 포함한다. 해당 실행은 그룹 unknown을 재현하지 않아 그룹 조회가 실행되지 않았다. 따라서 orphan 후손/boot·identity/조회 실패 중 원인을 확정하지 않는다. 앞선44개 집중 실패와321개 결합 실패는 계속 유효한 미해결 기록이다.

최종 `bash scripts/build-macos.sh`의 release3제품(PlocDesktop/PlocRuntimeService/PlocPTYLauncher) 빌드와 ad-hoc/strict 서명 검증은 **exit0·warning0**이다(`final-release.log`). 앱/서비스를 등록·실행·배포하지 않았다. `git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`도 통과했다. 테스트 결합/집중의 실패와 빌드 통과를 구분한다.

### 보존·재현·다음 작업

- 제품 변경은 `InProcessRuntimeHost.swift`와 `WorkflowRuntimeBinding.swift` 두 파일이다. 신규 시험은 `RuntimeShutdownOrderingTests.swift`, `WorkflowProviderRequestCrashTests.swift`다. 기존 시험5개는 manifest/관측/GO/출력 실패 진단과 usage fixture의 선택형 checkpoint 전달만 변경했다. docs5개는 이전 본문을 보존하고 결과/다음 작업을 추가했다.
- 착수467개 중 허용 소스2·기존 시험5·문서5 외455개 hash와 이전 문서 전체 줄을 보존했다. `initial-hashes.json`/최종 보존 기록을 따른다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 유지한다. 새 개발 worktree·subagent·commit/push/PR/merge·배포는 없다.
- 관련 Swift 실행 환경은 §3과 같다. 최종 집중 filter는 `RuntimeShutdownOrderingTests|WorkflowProviderRequestTests|WorkflowProviderRequestCrashTests|RuntimeApprovalTests|RegisteredManifestTests|WorkflowUsageTests|workflowObservationLoopCancelsAndStopsOwnedTimeoutWithoutNewDispatch|workflowOwnedChildFailureBoundariesNeverReplay|outputPagesAreBoundedAndTruncationIsExplicit`다. 결합321개는 §21 filter에 `RuntimeShutdownOrderingTests|RuntimeOperationsTests|RuntimeConnectionLeaseTests|RuntimeTerminalTests|RemoteAdmissionTests`를 더했다. 동시 설정을 줄이거나 제품 timeout을 변경하지 않았다.
- Python 변경과 UI 구현이 없어 Python 전체/UI 수동 검증은 수행하지 않았다. 필요 시 `python3 -m unittest discover -s tests -v`, UI는 README의 임시 `--storage-directory`를 사용한다. 실제 모델/전송/비용·외부 서비스/기기/계정·사용자 브랜치 반영/게시 경계는 유지한다.
- 다음은 실패 원인의 좁힌 계측과 UI 관측 수명/report·usage 측정·P3-I 사람 확인/원래 해제 기록 조회·재개·업무 review/router·통합 candidate validation/전체 P3 gate 뒤 승인 계획이다. 합성 후속에 새 승인은 필요 없다. 정확한 컨텍스트 비율은 조회하지 않았고 여러 조사·구현·회귀의 작업 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어간다. 다음 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-067·backlog 최신 절·이 §22만 먼저 읽고 이전 전문을 반복하지 않는다. 최종 보존 검사 뒤 원 채팅은 편집을 멈춘다.

## 23. P3-M 사용량 조회·측정 연결 (2026-12-07)

### 실패 조사와 유지한 경계

P3-L의 세 실패를 기준 변경 없이 먼저 조사했다. `narrow-baseline.log`의 원래 관측 loop/GO 경계/대량 출력 **3 tests/0.961초/exit0**은 재현 실패이며 기존 결합321개·집중44개 실패를 닫지 않는다. `OwnedProcess.collectStep`의 leader 회수 뒤 남은 그룹 오류와 GO 직후 shell의 후손 생성/중단 경합을 가설로 좁혔다. 기존 GO 시험을 임시로 afterGO 8표본·checkpoint 뒤1ms 지연으로 실행한 `fork-window-probe.log`는 **1 parameterized test/8표본/1.991초/exit0**이었다. unknown을 재현하지 않아 기존 그룹 진단은 실행되지 않았고 원인은 미확정이다. 임시 시험을 착수 bytes로 복원했다.

제품 프로세스/관측 코드를 바꾸지 않았으며 기존4초·40ms·manifest1초·제품 timeout/동시 설정을 유지했다. 준비 지연 원인, 과거250ms/H100ms/I3초와 새 usage/관측 부하 영향도 미해결이다. 무가설 전체 결합 반복을 하지 않았다. 새 조회는 기존 주기 관측/일반 실행에 자동 연결하지 않는다.

### 구현한 조회·측정 계약

- 신규 `WorkflowUsageMeasurement`와 `WorkflowUsageReader`는 기존 `WorkflowRuntimeBinding.usage`를 읽는다. 하나의 store lock 아래 workflow/project/모든 command를 읽고, await 뒤 같은 snapshot을 재확인한다. workflow 또는 command만 바뀌어도 conflict로 다음 조회를 요구한다. 비용 조회가 새 command/실행·retry·승인·업무 완료를 만들지 않는다.
- 최신 성공만 선택하지 않고 실패·취소·이전 retry·무효화된 후손도 원래 attempt/command/plan digest로 묶는다. 다른 프로젝트/업무의 보고와 raw record에서 재계산한 값이 아닌 보고를 거절한다. binding reader는 원래 runtime storage/epoch/session/generation을 계속 검증한다. 복원 기록 조회 중 launch factory가 호출되지 않는지 검사했다.
- Codex/Claude를 별도 집계한다. 각 report에는 원래 scope/counter epoch/숫자·digest·모델/coverage가 남는다. 누적 sample을 다시 합하지 않고 attempt의 마지막 정규화 관측만 더하며 Int64 overflow를 거절한다. 실제 관측0과 nil을 구분한다. 누락과 read error는 별도 행 상태이고 오류 하나가 다른 시도 관측을 숨기지 않는다. 취소는 오류 행으로 삼키지 않는다.
- `WorkflowUsageSummary.trial`은 원래 trialID·studyID·별도 평가 outcome·사람 시간을 받아 기존 Core 측정값으로 변환만 한다. 종료된 workflow·모든 provider 슬롯 반환·전체 시도의 complete usage 전에는 partial/unknown으로 남겨 완료당 사용량을 확정하지 않는다. usage complete와 업무 성공을 구분하며 trial/event 자동 저장은 없다. 빈 workflow/실행하지 않은 provider의 사용량은 nil이다.
- synthetic 프로젝트만 지원한다. runtime schema6/업무 schema1·wire DTO·Package·provider capability와 실제 모델 gate를 바꾸지 않았다. 이 complete는 합성 oracle 범위이며 actual CLI/과금/전체 모델 소모/생산성 개선의 근거가 아니다. `sampledAt`의 조회 결과이며 두 DB 원자 snapshot을 주장하지 않는다.

### 실제 검증

- API 골격의 `red-measurement.log`: 신규8 tests/23 issues/0.783초/exit1. 빈 집계·오류/취소 누락·기존 사용량 미연결을 확인한 뒤 구현했다. 컴파일 오류가 아닌 assertion 실패다.
- `green-measurement.log`: **8 tests/0.710초/exit0**. `combined-measurement.log`: **90 tests/11.534초/exit0**.
- command만 바뀌는 경합·관측된0·actual gate 음성 회귀3개를 보완한 최종 `final-measurement.log`: **93 tests/11.815초/exit0, 실패/skip0**. 신규11개와 기존 usage/Core 측정/store/스케줄러/복구/관측/provider 요청을 포함한다. debug 링크의 기존 ModuleCache .pcm 부재 경고는 남으며 제품 소스 새 경고/시험 실패로 분류하지 않는다.
- 재현 환경은 §3을 유지하고 filter는 `WorkflowUsageMeasurementTests|WorkflowUsageTests|WorkflowMeasurementTests|WorkflowStoreTests|WorkflowSchedulerTests|WorkflowRecoveryTests|WorkflowObservationTests|WorkflowProviderRequestTests`다. 로그는 Git 제외 `.build/workflow-mvp-p3m-20261207/`에 있다. 전체321/전체 P3 gate를 실행하거나 통과했다고 표시하지 않는다.

### 남은 작업과 인계

UI 관측 수명/report와 새 summary 표시·P3-I 사람 확인/원래 해제 기록 조회·재개·업무 review/router·통합 candidate validation/전체 P3 gate와 승인된 이후 계획을 계속한다. UI는 정본의 P4/P5 화면·수명 연결과 함께 다루고, 새 조회 API가 화면 구현 완료를 뜻하지 않는다. human interval/block/익명 export·actual usage 계측도 남았다. 합성 후속에 새 승인은 필요 없다. 실제 모델/추가 전송·비용·외부 서비스/기기/계정·사용자 브랜치 반영/게시는 별도 경계다.

같은 checkout/단일 agent·HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지했다. 신규 소스1/시험1과 기존 `WorkflowStore.swift`의 내부 snapshot 조회, 문서6개만 변경했다. Python/UI 변경이 없어 해당 전체 시험·수동 UI 검증은 실행하지 않았다. 후속 명령은 `python3 -m unittest discover -s tests -v`, UI는 README의 임시 `--storage-directory`를 따른다. release/문서·보존 최종 결과는 아래에 기록한다.

최종 `bash scripts/build-macos.sh`는 **release3제품/ad-hoc·strict 서명 exit0·warning0**이다(`final-release.log`). 앱/서비스 실행·등록·배포는 하지 않았다. `git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`와 변경 문서의 로컬 링크632개 검사가 통과했다. 착수469개 중 허용된 기존 source1·문서6 외 **462개 hash**가 일치하고, GO 임시 계측 시험은 착수 bytes와 일치한다(`preservation.json`). 신규 source1/시험1 외 의도하지 않은 파일 변경은 없다.

여러 조사·구현·회귀를 마친 경계에서 AGENTS.md의 사전 허용에 따라 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-068·backlog 최신 절·이 §23과 관련 코드/시험을 먼저 읽고, 실패 원본이 필요할 때만 §22를 읽는다. 원 채팅은 최종 검사 뒤 파일 편집을 멈춘다.


## 24. P3-N 통합 후보 검증·검토 근거 연결 (2026-12-07)

### 범위와 계약

합성 통합 후보의 고정 검증 실행·복구와 현재 후보 검토의 자격 판정을 연결했다. **P3 전체와 P4/P5 화면은 미완료**다. 개별 producer 검증 통과와 통합 후보 자체의 검증 통과를 구분한다.

- `WorkflowCandidateValidationTarget`은 전체 `WorkflowGitCandidate`(project/workflow/plan/base/commit/tree/전체 artifact·sink 계보/ref)와 원래 review step/attempt를 묶는다. `WorkflowValidationRunner.runCandidate`는 등록한 review 단계의 validation ID만 받고, 검증된 Git tree의 일반 파일을 전용 snapshot에 구성한다. 원래 checkout/ref/index는 바꾸지 않는다.
- 기존 runner의 고정 argv/cwd/환경/timeout·실행 파일 pin·READY/GO·출력 상한·취소/중단/종료 확인을 공유한다. code/candidate는 같은 active slot을 사용한다. 미해결 후보가 있으면 새 후보뿐 아니라 code 검증도 막고, 원래 ID는 재실행하지 않는다. 명시적인 로컬 사람 확인 뒤에도 원래 결과/unknown을 성공으로 바꾸지 않고 새 ID만 허용한다. 복원 PID/PGID에는 종료 신호를 보내지 않는다.
- 기존 code result/recovery/release의 API 이름은 generic typealias로 유지하고 내부 target의 code 인코딩을 기존 JSON과 동일하게 둔다. candidate는 별도 nested key로 저장하고 typed 조회를 분리한다. 다른 종류/attempt/프로젝트·설정·ref 교체를 거절한다. SQL schema1/runtime schema6·remote wire·Package/CI는 변경하지 않았다. 전체 기록을 같은 사용자 권한으로 재작성하는 공격에 대한 서명을 제공하는 것은 아니다.
- `candidateValidationTarget`은 현재 전체 producer와 원래 completion/validation 근거를 다시 확인한다. `prepareReview(validationRunIDs:)`는 원래 후보·review attempt·필수 validation ID 전체에 정확히 맞는 종료된 결과만 필수 manifest 입력으로 넣고 고정한다. 실패 결과도 보존한다. 누락/중복/다른 대상/미해결 결과는 거절한다. legacy 무검증 preparation은 읽을 수 있지만 새 자격 판정에서 validation blocker를 유지한다.
- runner record의 불변 digest와 저장 디렉터리 identity를 preparation에 묶는다. GO 직전 동기 검사와 결과 재조회 때 원래 검증 기록의 누락/손상/교체를 거절한다. `assessCurrentReview`는 실제 runtime의 현재 구조화 검토와 기존 Core blocker 판정만 연결한다. 모델의 accept·사람의 지적 기각으로 필수 검증 실패/coverage 누락/잘못된 binding을 면제하지 않는다. 업무 승인·disposition 저장·review 단계 완료·전체 workflow 완료는 수행하지 않는다.
- 검증은 여전히 synthetic 전용이다. snapshot/전후 검사·고정 명령 등록을 새 OS sandbox 보장으로 확대하지 않는다. 실제 CLI/전송/과금/제품 생산성·새 경로의 성능 gate도 열지 않는다.

### 실패 회귀와 검증

로컬 로그는 Git 제외 `.build/workflow-mvp-p3n-20261207/`에 보존한다. 재현 환경/캐시 옵션은 §3을 따른다. sandbox의 `kern.bootsessionuuid` 조회는 `Operation not permitted`였고 초기 `green.log`의 24 tests/62 issues는 이 실행 환경 차단을 포함한다. 기존 승인된 sandbox 밖 합성 절차로 대조했으며 프로세스 식별 보호는 완화하지 않았다.

- API 골격의 `red-assertions.log`: 4 tests 중 새 실행/재조회/복구 3개가 `invalidBinding`으로 실패했다(8.043초). 앞선 `red.log`의 Swift `try` 누락 컴파일 오류와 구분한다.
- `green-authorized.log`: 후보/기존 runner/복구 **24 tests 통과**, 17.748초/exit0.
- `red-bridge.log`: 검토 연결 1개 parameterized test의 성공/실패/누락 3표본이 미구현 `incomplete`로 실패했다(26.930초). `green-bridge.log`: 새 연결과 기존 mixed candidate 2 tests/5표본 통과, 79.943초/exit0.
- `red-snapshot.log`: 검증 기록을 손상시켜도 GO 동기 근거 검사가 거절하지 않던 1개 assertion 실패를 확인했다(5.328초). record digest/identity 검사를 연결했다.
- 첫 `combined.log`: 관련69개 중68통과·새 취소 시험1실패/2issues, 139.847초. 후보 Git snapshot 준비를 실행 시작 대기의5초에 함께 포함해 자식 준비 전에 cancel되어 `CancellationError`가 전파됐다. 새 시험만 준비 관측(최대30초)과 기존 실행 시작 관측5초를 분리하고 실패 cleanup을 추가했다. 제품 timeout·기존 시험·동시 설정은 유지했다. 기존 code와 새 candidate의 실제 runner 부모 SIGKILL 각각7경계는 이 실행에서 통과했다.

- 새 취소 시험의 진단 메시지에서 async actor 조회를 Swift Testing autoclosure 밖 지역 변수로 이동했다(`final-compile.log`의 컴파일 오류). 제품 코드는 변경하지 않았다.
- 최종 `final-combined.log`: **신규9개 포함 관련69 tests/140.510초/exit0·실패/skip0**. 후보 combined tree·다른 프로젝트/attempt/검증 ID/ref·실패/변조·취소/timeout·공유 unknown slot·명시 해제·기존 JSON bytes/digest·GO 기록 snapshot·검토 성공/실패/누락/후손 stale와 실제 부모 SIGKILL7경계를 다룬다. 기존 producer runner/bridge/orchestration/recovery·문서/혼합 candidate·Core review도 포함한다.
- filter는 `WorkflowCandidateValidationTests|WorkflowCandidateValidationCrashTests|WorkflowCandidateReviewValidationTests|WorkflowValidationTests|WorkflowValidationRecoveryTests|WorkflowValidationCrashTests|WorkflowCandidateBridgeTests|WorkflowArtifactBridgeTests|WorkflowDocumentArtifactTests|WorkflowOrchestrationTests|WorkflowFinalizationRecoveryTests|WorkflowReviewTests`다. Debug link의 기존 ModuleCache .pcm 누락 경고는 남는다. release 검증 결과는 아래에 기록한다.

이 결과를 기존 P3-L 결합321개/집중44개 실패, 40ms/manifest1초·공유4초·250ms/H100ms/I3초 및 새 관측 성능 미평가의 해결로 사용하지 않는다.

### 남은 범위

후보 검증 실행은 원래 run ID를 지정하는 primitive와 근거 연결까지다. 자동 candidate validation의 최초 선택/제출 기록·중단 복구 orchestration, 업무 review/router의 결정 보존·review 단계 완료, P3-I 사람 확인/원래 해제 기록의 UI 조회·재개, P4/P5 명시 workflow 진입/관측 수명/report·사용량 summary, 전체 P3 gate 및 승인된 이후 계획은 남아 있다. 준비/조회 API를 화면 구현 완료로 표시하지 않는다. 합성 후속은 새 승인 불필요이며 실제 모델/추가 전송·비용·외부 서비스/기기/계정·사용자 브랜치 반영/게시 경계를 유지한다.


### 수정 파일과 보존

기존 소스는 `WorkflowArtifacts.swift`, `WorkflowValidationRunner.swift`, `WorkflowValidationRecovery.swift`, `WorkflowCandidateBridge.swift` 네 개다. 신규 소스는 `WorkflowCandidateValidation.swift`, 신규 시험은 `WorkflowCandidateValidationTests.swift`, `WorkflowCandidateValidationCrashTests.swift`, `WorkflowCandidateReviewValidationTests.swift` 세 개다. 기존 시험 파일은 변경하지 않았다. 문서는 이 validation·implementation plan·MASTER_PLAN·decisions·backlog 다섯 개를 갱신했다.

Python/UI 변경이 없어 Python 전체 시험과 native UI 검증은 수행하지 않았다. 필요한 후속 명령은 `python3 -m unittest discover -s tests -v`, UI는 README의 임시 `--storage-directory` 절차다. 앱/서비스 실행·등록·배포, 실제 모델 호출·추가 전송·Git 게시도 수행하지 않았다.


최종 `bash scripts/build-macos.sh`는 **release3제품/ad-hoc·strict 서명 exit0·warning0**이다(`final-release.log`). `git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`와 변경 문서의 로컬 링크632개 검사가 통과했다. 착수462개 일반 파일 중 허용 source4·문서5 외 **453개 hash** 및 심볼릭 링크15개를 보존했다(`preservation.json`). 신규 source1·시험3 외 새 저장소 파일은 없다.

여러 구현·실패 회귀·검증을 마친 작업 경계에서 AGENTS.md의 사전 허용에 따라 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-069·backlog 최신 절·이 §24와 관련 코드/시험만 읽으며 이전 Claude 검토/P0~P3-M 전문은 반복하지 않는다. 같은 checkout/단일 agent·HEAD `b042386`/branch `feat/codex-collection-probe`·기존 미커밋과 실제 실행/전송/비용/외부 변경/게시 경계를 유지한다. 이 채팅은 최종 보존 검사 후 파일 편집을 멈춘다.


## 25. P3-O 후보 검증 선택·제출·중단 복구 orchestration (2026-12-07)

### 범위와 계약

`WorkflowArtifactOrchestrator.prepareCandidateReview`가 원래 review attempt의 통합 후보 검증 ID를 자동 선택하고, 등록한 고정 검증을 실행해 검토 입력까지 보존한다. provider 제출·업무 review/router 결정·review 단계 완료·전체 workflow 완료는 수행하지 않는다. **P3 전체와 P4/P5 화면은 미완료**다.

- 최초 전체 후보/producer completion 근거·입력 지침·검증 설정·runner 등록 digest와 검증 ID 목록을 불변 selection에 먼저 저장한다. 별도 진행 기록의 제출 시작을 저장한 뒤 runner를 호출한다. 미제출은 같은 ID로 진행하고, 제출 후에는 원래 결과만 조회한다. 결과 없음·손상·기록 누락·stale·기한·provider 선제 제출은 새 ID나 성공으로 바꾸지 않는다.
- 코드 finalization과 후보 준비/복구는 같은 actor busy/파일 lease를 공유한다. runner 기록이 생성되기 전 중단도 보존하며, 미해결 후보는 다음 코드/후보 orchestration을 막는다. runner 자체의 code/candidate 공통 active slot·복원 PID/PGID 무신호 원칙은 유지한다.
- 후보 `candidateRecovery`·typed `confirmAbandonment`·`candidateAbandonment`가 원래 snapshot·사람 확인·일부 해제 결정을 조회/재개한다. 포기 결정을 먼저 불변 저장하고 미해결 runner만 해제한다. 이미 종료된 결과는 보존하고, 준비 완료/이미 provider 제출된 review는 포기하지 않는다. 사람 확인은 검증 성공·provider slot 반환·retry 승인이 아니다.
- 검토 preparation에 selection/progress digest와 진행 디렉터리 identity를 묶고 GO 직전과 재조회에 확인한다. 하위 `prepareReview`로 다른 검증 ID나 legacy 무검증 입력을 선택해 orchestration 기록을 우회할 수 없다. 준비와 포기는 같은 artifacts lease 안에서 서로 배제한다. orchestration 시작 전의 기존 primitive preparation/API는 유지한다.
- 문서 전용 후보는 producer runner 결과가 없으므로 원래 runner 설정이 간접적으로 고정되지 않았다. 새 음성 회귀로 다른 runner 디렉터리/timeout에서 같은 선택을 실행·복구하는 문제를 재현했고, 최초 등록 digest를 직접 고정했다. 같은 사용자 권한으로 모든 기록을 재작성하는 공격의 서명 보장은 아니다.
- 기존 code record JSON/digest와 SQL/runtime schema·remote wire·Package/CI·제품 timeout은 변경하지 않았다. 새 snapshot 필드는 optional이며 기존 무선택 preparation을 읽는다. 실제 CLI/추가 원문 전송·과금·사용자 브랜치 반영/게시·외부 서비스/기기/계정 변경은 없다.

### 회귀와 실패 기록

로그는 Git 제외 `.build/workflow-mvp-p3o-20261207/`에 있다. 명령 환경/캐시는 §3과 같은 기존 승인된 sandbox 밖 synthetic 절차다.

- `red-assertions.log`: orchestration 미구현으로 3 tests/20 issues 실패, 11.886초. `green-selection-assertions.log`: 최초 선택/결과 보존·중단·누락/손상/지침 변경 3 tests 통과, 24.338초.
- `red-recovery.log`: 새 복구 API 미구현 3 tests/6 issues 실패, 12.162초. `green-recovery.log`: 선택+복구 6 tests 통과, 33.298초.
- `red-boundaries.log`: runner 반환 직후와 검토 입력 저장 직후 checkpoint 미연결 2 issues를 확인했다. `red-registration-binding.log`: 문서 전용 후보의 runner 교체 실행/복구/실행 횟수 3 issues를 재현했다(8.895초).
- `green-orchestration.log`: 11 tests 중9통과·2실패/3 issues, 49.268초. 새 crash fixture가 임시 cwd에서 기존 helper의 상대 launcher 경로를 찾지 못했다. 해당 fixture의 cwd만 저장소 실행 위치로 고정하고, 부모 종료 상태를 manifest 읽기보다 먼저 검사한다. 새 취소 fixture의 shell+sleep 그룹은 종료 미확인 결과를 남겼다. 단일 소유 실행의 취소 회귀는 기존 candidate 시험처럼 단일 Python 프로세스로 구성하고, 제품은 runner 결과 수신 후 취소를 전파하면서 미확인 원래 결과를 보존한다. 그룹 종료 보장을 강화했다고 주장하지 않는다.
- `red-selection-binding.log`: 선택 우회/GO 기록 누락 4 issues를 확인했다. 같은 실행의 새 취소3표본과 실제 orchestration 부모 SIGKILL9경계는 통과했다(전체4 tests 중2실패, 118.879초). selection·intent·submission·runner 반환·결과 저장·준비 전/후·포기 저장·해제 뒤의9경계다. 실제 전원 손실·부분 write syscall crash는 별도 미검증이다.
- 초기 `red.log`의 시험 try 누락, `green-selection.log`의 guard별 try 누락, `red-registration.log`의 비공개 helper/throwing autoclosure, `combined.log`의 closure self 누락은 컴파일 오류다. 실행한 회귀 결과와 구분한다. 문서 전용 fixture가 존재하지 않는 a.txt를 export에 넣었던 `red-registration-assertions.log`도 최초 runner 교체 재현 결과로 사용하지 않는다.

### 확장 결합 결과 — 미해결

`final-combined.log`: **82 tests 중68통과·14실패/27 issues, 181.058초/exit1**다. 신규13개 중11개는 통과했지만 새 취소 관측과 새 orchestration 부모 종료가 실패했다. 전체 실패 목록/시간은 `combined-results.json`에 보존한다. **전체 통과로 표시하지 않는다.**

- 기존 후보 runner 부모 종료30초와 새 orchestration 부모 종료45초 마감이 초과됐다. 기존 provider 문서 관측8초도 실패했고 이후 incomplete/storageBlocked로 이어졌다.
- 기존 runner 검증/복구에서는 timedOut·exit137·stdout/stderr0 및 종료/저장소 교체 단언 실패가 관측됐다. 원인은 미확정이다. 후속 좁힌 실행 통과로 이 결합 실패를 닫지 않는다.
- 새 취소 시험은 submission checkpoint 뒤 Git snapshot 준비까지 실행 시작5초에 포함했다. 새 시험에만 runner prepared/running/finished 관측(최대30초)을 분리하고 그 뒤 기존 실행 시작5초를 유지했다. 실패 cleanup/진단을 보강했다. 기존 시험·전역 동시 설정·제품 timeout은 바꾸지 않았다.
- P3-L 결합321개/집중44개 실패와 기존40ms/manifest1초·공유4초·250ms/H100ms/I3초·관측 성능 미평가는 계속 미해결이다. 이번 변경/좁힌 통과로 해결됐다고 표시하지 않는다.

### 남은 범위

최종 집중/release·보존 결과는 아래 후속 기록을 따른다. 다음 작업은 이번 결합14실패의 좁힌 진단과 업무 review/router 결정 보존·review 단계 완료, P3-I 기존 code/finalization 사람 확인·원래 해제 기록의 UI 조회/재개, P4/P5 명시 workflow 진입·관측 수명/report·usage summary, 전체 P3 gate 및 승인된 이후 계획이다. 후보 준비 API를 화면 완료로 표시하지 않는다. 같은 checkout/단일 agent·기존 미커밋을 유지하며 합성 후속에 새 승인은 필요 없다.

### 최종 집중 진단

- `focused-boundaries.log`: 새 취소/stop/invalidation과 실제 orchestration 부모 SIGKILL9경계 **2 tests 통과, 113.810초/exit0·실패/skip0**. 준비 관측과 실행 시작5초를 분리한 최종 시험이다. 신규13개 중 나머지11개는 위82개 결합에서 통과했다. 이것을 새13개가 같은 최종 결합에서 모두 통과한 결과로 합쳐 쓰지 않는다.
- `focused-existing-diagnostic.log`: 기존 고정 명령/로그, 저장소 교체, 문서 완료, 후보 검토 성공/실패/누락의 대표4개 경로 **4 tests 통과, 76.749초/exit0·실패/skip0**. 실행 범위를 좁히면 재현되는지 확인한 진단이다. 선택한4개의 통과는 앞선14실패의 원인 규명이나 해결 근거가 아니다. 제품 timeout/기존 assertion·동시 설정을 변경하지 않았다.
- 다음 조사는 `combined-results.json`의 실패별로 원래 runner 준비/GO 도달, validator marker·결과 timedOut/종료 확인, 문서 provider 원래 evidence를 관측하는 좁힌 가설에서 시작한다. 무가설82/전체 반복이나 기존 시간 기준 완화는 하지 않는다.

### 변경 파일과 보존

기존 source4(`WorkflowArtifactOrchestrator`, `WorkflowArtifactBridge`, `WorkflowCandidateBridge`, `WorkflowValidationRunner`)와 문서5(validation·implementation plan·MASTER_PLAN·decisions·backlog)를 변경했다. 신규 source2(`WorkflowCandidateOrchestrator`, `WorkflowCandidateOrchestrationRecovery`)와 신규 test3(동일 orchestration·recovery·crash)을 추가했다. 기존 시험 파일은 수정하지 않았다.

Python/UI 변경이 없어서 Python 전체/실제 native UI 검증은 실행하지 않았다. 필요 시 명령은 `python3 -m unittest discover -s tests -v`, UI는 README의 임시 `--storage-directory` 절차를 따른다. 실제 모델/전송/비용/외부 서비스·기기·계정/앱 실행·배포/Git 게시를 수행하지 않았다.


최종 `bash scripts/build-macos.sh`는 **release3제품/ad-hoc·strict 서명 exit0·warning0**이다(`final-release.log`). `git diff --check`, 신규5파일 공백 검사, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`와 문서 로컬 링크636개 검사가 통과했다. 착수466개 일반 파일 중 허용 source4·문서5 외 **457개 hash**와 심볼릭 링크15개를 보존했다(`preservation.json`). 신규 source2·시험3 외 새 저장소 파일은 없다. HEAD `b042386`/branch `feat/codex-collection-probe`를 유지했다.

여러 구현·실패 회귀·검증을 마친 작업 경계에서 AGENTS.md의 사전 허용에 따라 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-070·backlog 최신 절·이 §25와 관련 코드/시험만 읽고 이전 Claude 검토/P0~P3-N 전문은 반복하지 않는다. 이 채팅은 최종 보존 확인 뒤 파일 편집을 멈추며 새 채팅과 동시에 수정하지 않는다. 기존 미커밋과 실제 모델/전송·비용/외부 서비스·기기·계정/사용자 브랜치 반영·게시 경계를 유지한다.


## 26. P3-P 업무 review 결정 보존·단계 완료와 실패 경계 진단 (2026-12-07)

### 범위와 계약

`WorkflowReviewRouter`가 현재 통합 후보의 원래 Claude 검토를 명시적인 로컬 업무 결정에 연결한다. `request`는 검토/후보/검증/원래 runtime에 고정된 요청, `decide`는 최초 선택 보존과 review 단계 반영, `decision`은 원래 기록 조회, `recovery`는 선택/기록/반영 상태 조회다. **전체 workflow 완료, merge/계획 승인, provider 제출·응답, 자동 보완·retry, P4/P5 UI는 수행하지 않는다. P3 전체도 미완료다.**

- 원래 dispatch·runtime reference·review digest·preparation digest와 디렉터리 identity, runtime binding/전체 response digest를 요청 snapshot에 고정한다. 결정 직전 원래 runtime의 완결된 검토를 다시 읽고 candidate/검증을 재대조한다. 완료 직전에는 동기 검증과 store 잠금 안에서 현재 attempt/기한/중단/후손 무효화와 파일 근거를 확인한 뒤 기존 coordinator CAS로 반영한다.
- 최초 decision ID·action·정렬한 dispositions·이유·시각·정확한 step result를 불변 intent에 먼저 저장하고 동일한 decision 기록을 남긴다. 선택만 저장/결정 기록/업무 결과 반영을 구분한다. 중단 뒤 같은 선택으로만 재개하며 ID나 내용을 바꾸지 않는다. 모든 필수 검증을 통과하고 기존 검토 blockers가 없어야 approve가 성공한다. requestChanges는 review를 failed로 남기며 원래 검증 결과를 보존하고 새 실행을 승인하지 않는다.
- blocking/high 지적은 정확한 review digest·이유가 있는 사람의 기각만 기존 blocker를 해소한다. 반영 주장·agent 기각·다른 검토 digest·불완전 입력·필수 검증 실패를 승인으로 면제하지 않는다. 합성 시험의 사람 선택은 실제 사용자의 업무 승인을 대신한 것이 아니다.
- historical recovery의 `applied`는 원래 결과가 기록되었다는 뜻이며 현재 gate 자격이 아니다. stale/중단/기한 초과 뒤 원래 결정은 조회할 수 있지만 재반영은 현재성 검사에서 거절된다. 누락/손상된 request·intent·decision·runtime source를 빈 요청이나 다른 선택으로 바꾸지 않는다. intent만 남은 부분 저장은 원래 ID/내용으로 재개한다.
- 성공한 review reference는 검증한 통합 후보 target digest를 가리키며 원래 검증 evidence를 다시 생성하거나 다른 digest로 덮어쓰지 않는다. 원래 provider slot은 종료 evidence로만 정산한다. 복원 PID/PGID에는 신호를 보내지 않는다. 이 API는 기존 candidate 검토 경로용이며 계획 검토/임의 review 후속 artifact 지원으로 확장한 것이 아니다.
- 기존 SQL/runtime schema, code JSON, remote wire, Package/CI, 제품 timeout과 전역 동시 설정을 유지한다. 실제 모델·추가 원문 전송·비용·외부 서비스/기기/계정·사용자 브랜치 반영·Git 게시는 없다.

### 실패 경계의 좁힌 진단

로그는 Git 제외 `.build/workflow-mvp-p3p-20261207/`에 있다. 실행 환경은 §3의 기존 승인된 sandbox 밖 synthetic 절차다.

`runner-boundaries.log`는 기존 문서 완료·후보 runner 부모 SIGKILL7경계·후보 orchestration 부모 SIGKILL9경계와 임시 runner 계측12표본을 결합한 **4 tests/118.501초/exit0**다. 12표본은 모두 준비→GO와 명령 시작 marker·stdout/stderr·종료를 확인했다. childPrepared→afterGO는 약1.9~9.9ms였다. GO→beforeResult의 약0.874~2.351초에는 실행 뒤 Git 검증도 포함되므로 명령 자체 지연으로 해석하지 않는다. 실제 결과/타임스탬프는 `lane-*.json`, 요약은 `diagnostic-results.json`이다. 임시 시험 파일은 `.build`에 보존하고 소스 트리에서는 제거했다.

이 좁힌 실행에서 원래 실패는 재현되지 않았다. **P3-O 82개 결합의14실패/27 issues, 기존 P3-L 결합321개/집중44개와40ms/manifest1초·공유4초·250ms/H100ms/I3초·관측 성능 미평가는 계속 미해결**이다. 이번 통과를 원인 규명·해결이나 전체 성능 gate 통과로 쓰지 않는다. 무가설82/전체 반복·기준/동시 설정 완화는 하지 않았다.

### 회귀와 구현 근거

- `red-review.log`는 신규 시험의 throwing autoclosure 컴파일 오류다. `red-review-assertions.log`와 `red-fixture-evidence.log`는 예약 뒤 runtime을 다시 연 신규 fixture가 기존 복원 제출 차단에 걸린 결과다. evidence는 undecidable/원래 binding 없음이었다. fixture를 처음부터 같은 runtime 수명을 유지하도록 고쳤고 제품 복원 규칙은 바꾸지 않았다. 이 신규 fixture 문제를 원래 P3-O 실패의 원인으로 쓰지 않는다.
- `red-review-api.log`: 준비를 정상 통과한 새3개가 결정 API 미구현 incomplete로 실패했다. `green-review.log`의 private Record 접근 컴파일 오류 뒤 snapshot 검증을 원래 runtime 타입 안으로 옮겼다. `green-review-api.log`: 기본3 tests/41.525초/exit0.
- `red-missing-choice.log`: 저장된 decision 파일 누락을 nil로 읽고 다른 decision ID/내용으로 review를 끝내는 결함을1 test/3 issues로 재현했다(30.537초). 최초 불변 intent와 recorded/applied 복구 상태, 누락된 요청 재생성 차단으로 수정했다.
- `green-recovery.log`: 정상/검증 실패/사람 기각, 선택·기록·완료 전후 재열기, 파일 누락, 완료 직전 무효화/근거 변경, 동시 결정의 **7 tests/70.050초/exit0**다. 이 결과는 이후 추가한 세 시험과 실제 부모 SIGKILL 시험까지 포함한 결과가 아니다.
- `red-missing-runtime.log`: 이미 표시된 요청의 runtime 디렉터리가 사라진 뒤 nil을 반환하는 결함을1 test/1 issue로 재현했다(17.549초). 알려진 요청/선택/결정 또는 업무 결과가 있으면 missing source를 명시적인 오류로 남기도록 수정했다.

### 첫 결합의 신규 crash fixture 실패

`final-combined.log`는 **75 tests 중74통과·1실패/1 issue, 144.981초/exit1**이다. 실패는 새 review decision 부모 종료 시험의45초 제한이었다. 남은 합성 파일에서 child 생성 뒤 약38.66초에 review provider response가 저장됐으며, review-request/decision intent는 아직 없었다(`combined-before-crash-fixture-fix.json`). 제한 안에 Git/provider 준비와 요청 구성까지 함께 넣은 신규 fixture 문제였다.

새 시험만 합성 Git/provider 준비와 최초 요청을 호출 부모에서 끝내고, 별도 decision host를 열어 기존45초 안에서 결정 복구/선택 경계에 도달하도록 바꿨다. 최초 intent·결정 기록·완료 직전·완료 뒤의 실제 SIGKILL은 별도 decision host에 그대로 적용한다. 제품 timeout, 기존 시험의30/45초, 전역 동시 설정을 바꾸지 않았다. 이 신규 fixture 원인을 P3-O/P3-L의 원래 실패 원인으로 일반화하지 않는다.

### 최종 검증

`final-regression.log`: 동일 관련 **75 tests 통과, 실패/skip0, 235.078초/exit0**다. 새11개와 기존 store/coordinator/recovery/provider request/candidate review/core review 회귀를 포함한다. 실제 decision host 부모 SIGKILL은 intentSaved·decisionSaved·beforeCompletion·completionSaved의4경계이며 원래 선택/기록/반영 상태와 provider/validator 재실행 없음, 동일 선택 재개를 확인했다. 실제 전원 손실·write syscall 도중 부분 기록·actual provider 내구성은 검증하지 않았다.

최종 결합 명령은 §3 환경에서 `swift test --disable-sandbox --cache-path .build/SwiftPMCache --config-path .build/SwiftPMConfig --security-path .build/SwiftPMSecurity --filter 'WorkflowReviewDecision|WorkflowReviewTests|WorkflowCandidateReviewValidationTests|WorkflowCandidateBridgeTests|WorkflowProviderRequestTests|WorkflowSchedulerTests|WorkflowStoreTests|WorkflowRecoveryTests'`다. debug link의 기존 ModuleCache PCM 경로 경고24건은 남아 있다(착수 진단에서도 관측). source compile error는 없으며 debug 무경고로 표시하지 않는다.

`final-release.log`: `bash scripts/build-macos.sh`의 **release3제품/ad-hoc·strict 서명 exit0·warning0**이다. 앱/서비스 실행·설치·배포는 하지 않았다. `git diff --check`, 새5파일/문서 공백 검사, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`와 로컬 문서 링크1073개 확인이 통과했다. `results.json`과 `preservation.json`에 실제 결과를 보존한다.

기존 source3(`WorkflowRuntimeBinding`, `WorkflowCoordinator`, `WorkflowStore`)·문서5(validation·implementation plan·MASTER_PLAN·decisions·backlog)를 변경했고 새 source2(`WorkflowReviewRouter`, `WorkflowReviewDecision`)·시험3(결정·복구·실제 부모 종료)을 추가했다. 착수471개 일반 파일 중 허용8개 외 **463개 hash**와 심볼릭 링크15개를 보존했다. 기존 시험/Package/schema/wire 파일은 그대로다. HEAD `b042386`/branch `feat/codex-collection-probe`를 유지했고 commit/push/PR/새 worktree/subagent는 만들지 않았다.

Python/UI 변경이 없어 Python 전체와 native UI 검증은 실행하지 않았다. 후속 확인 명령은 `python3 -m unittest discover -s tests -v`, native UI는 README의 임시 `--storage-directory` 절차다. 관련75개 통과는 P3 전체 또는 과거 P3-O/P3-L 결합 실패 해결을 의미하지 않는다.

### 남은 범위와 후속

P3-I 기존 code/finalization 사람 확인·원래 해제 기록의 UI 조회/재개, P4/P5 명시 workflow 진입·계획 승인·검토 결정 화면·관측 수명/report·usage summary, 전체 P3 gate와 승인된 이후 계획을 계속한다. 이 API 구현을 화면 완료나 계획/merge 승인 구현으로 표시하지 않는다. 검토 요청을 만드는 경로는 Git/검증 재대조를 포함하므로 UI 주기 관측의 비용/지연은 별도 검증한다. 과거 결합 실패의 다음 진단은 실패 당시 준비/GO/marker·provider evidence를 확보하는 좁힌 가설에서 시작한다.


여러 구현·실패 재현·관련 회귀 검증의 작업 경계에서 AGENTS.md의 사전 허용에 따라 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단/Next Actions·WORKFLOW-071·backlog 최신 절·이 §26과 관련 코드/시험부터 읽고 이전 Claude 검토/P0~P3-O 전문은 반복하지 않는다. 원 채팅은 최종 보존 확인 뒤 편집을 멈춘다.


## 27. P3-Q 복원 조회·사람 확인 화면과 앱 관측 수명 (2026-12-07)

### 범위와 계약

명시적인 `Workflow` 앱 영역에 저장된 단계/의존 관계·실행 관측·사용량·후보 검토 결정·기존 code/candidate 제출 해제 조회/재개를 연결했다. `WorkflowWorkspace`는 기존 저장소와 runtime을 한 수명으로 소유하는 **복원 전용** 경로다. 새 계획 작성/Claude 계획 검토/계획 승인/실행 제출, provider 답변 전송, merge·전체 workflow 완료는 아직 연결하지 않았다. P3 전체와 P4/P5 gate는 미완료다.

- `WorkflowAppModel`은 앱 수명의 관측 task를 한 번만 유지한다. 탭 이동에 실행 수명을 묶지 않고, 종료 시 관측 취소/대기 뒤 runtime/store를 닫는다. 진행 중인 상세/명령/관측이 있으면 종료를 보류한다. 다른 영역의 종료 실패 뒤 이미 열려 있던 Workflow만 다시 복원한다.
- 주기 조회는 기존 `pollRuntime`과 상태/명령 snapshot이다. Git·검토 원본·runner·사용량의 상세 대조는 사용자의 별도 조회다. 늦게 도착한 상세가 다른 프로젝트를 덮지 않으며, 관측 실패는 마지막 snapshot과 오류를 함께 남긴다. 현재 버전과 상세 조회 버전·시각을 구분한다. event sequence 기반 증분 그래프와 성능 gate는 후속이다.
- `WorkflowArtifactOrchestrator.abandonment`가 기존 code finalization의 원래 사람 확인을 조회한다. 후보와 동일하게 선택·진행·runner snapshot·확인 내용/시각을 대조한다. 부분 해제 재개는 원래 snapshot/확인으로만 한다. 결과 확정(`resolved`)과 제출 해제 기록을 UI에서도 분리하며, 사람 확인으로 unknown/실패를 성공으로 만들지 않는다. 원래 validation ID·PID/PGID·그룹 관측도 표시한다.
- 후보 검토는 P3-P router의 request/intent/decision/result를 그대로 사용한다. 이유·지적별 사람 판단을 명시 입력하며 필수 검증/불완전 입력은 승인할 수 없다. 저장/반영 미확인 때 같은 ID·선택을 보존한다. historical applied는 재승인 자격이 아니다. provider 요청은 복원된 이력/접수 관측만 표시하고 답변 전송 버튼은 없다.
- 일반 진입은 기존 `Workflows`가 없으면 파일/DB를 만들지 않는다. 부분 저장소·설정/원본 누락은 오류로 남긴다. 숨김 `--workflow-synthetic-config`는 명시한 임시 `--storage-directory` 안 설정과 이미 존재하는 artifact/runner 등록을 검증한다. 새 runner 등록이나 actual adapter 활성화가 아니다. 설정 오류는 개인 저장소로 fallback하지 않는다.
- 새 shell/provider 실행·retry는 이 UI 경로에 없다. SQL/runtime schema, 기존 code JSON, remote wire, Package/CI와 복원 runner/provider PID 무신호는 유지했다. UI 진단용으로 직접 띄운 별도 앱/osascript 프로세스 종료와 저장된 runner PID에 대한 신호는 구분한다.

### 시험과 실패를 해석하는 범위

로그/보존 자료는 Git 제외 `.build/workflow-mvp-p3q-20261207/`에 있다.

- `red-abandonment.log`: sandbox의 Swift module cache 쓰기 거절로 시험 전 종료. 기존 승인된 로컬 합성 절차로 실행한 `red-abandonment-test.log`는 미구현 조회가 두 partial-release 경계에서 nil인 실패를 확인했다. `green-abandonment.log`는 같은 시험1개/두 인자 경계가12.953초에 통과했다.
- `red-workspace.log`: 미구현 복원 소유자3개가 invalidTransition으로 실패했다. 초기 연결 컴파일 오류를 정리한 `green-workspace-api.log`는2통과·1실패였다. 실패는 새 화면 시험이 사람 해제 후 원래 runner의 `resolved`도 true여야 한다고 잘못 기대한 것이다. 결과 확정과 해제 기록을 별도 조회/표시하고 원래 unresolved가 유지되는 단언을 추가했다. 원래 P3-O/P3-L 실패의 원인으로 해석하지 않는다.
- `red-ui-model.log`: 관측/선택/재개 미구현으로5개 중4개 실패. `green-ui-model.log`는 새 연결8개/28.415초/exit0. 새 fixture의 private 타입 가시성 오류를 고친 뒤 `workspace-regression-final.log`는17개/36.722초/exit0이다.
- **`final-regression.log`: 관련69 tests/116.609초/exit0·실패/skip0.** 새 Workspace5개/Progress7개, 기존 code finalization·candidate recovery·review decision/recovery·usage measurement·observation·store·앱 navigation을 포함한다. unknown의 슬롯 보존/중복 제출 없음, 누락 사용량, 오래된 상세 폐기, 명령 중복 클릭/원래 선택 보존, 진행 중 종료 보류, 부분 해제/원래 결정 복원·원본 누락을 확인했다. debug 링크의 기존 PCM 경로 경고24건은 남는다.
- `ui-fixture.log`: 개인 자료 없는 임시 합성 Git/provider로 검토·부분 해제 사례를 만들고 설정으로 재개방한1개/24.027초/exit0이다. README에 같은 생성/실행 절차를 추가했다. fixture에는 업무/시도 기한이 있으며 시간을 늘리지 않았다.
- 첫 `release.log`는 빌드 중 화면 소스 수정으로 컴파일러가 중단했다. 제품 회귀 실패로 해석하지 않으며 소스 고정 뒤의 최종 release 결과를 별도로 기록한다.

### 네이티브 화면 확인의 한계

별도 식별자의 합성 앱을 실제로 열었고 CoreGraphics로1320×860 창 존재를 확인했다. CUA는 두 번 `unknown or expired node_repl continuation`, macOS 접근성 조회는 무응답, 창 캡처는 `could not create image from window`로 실패했다. 실제 버튼/키보드/접근성 이동을 검증했다고 표시하지 않는다. 이 도구 대기 중 기존 합성 fixture 기한이 경과했고 복원 관측이 실패/검토 자격 차단으로 표시했다. 제품 timeout을 바꾸지 않았다.

별도 임시 진단 시험에서 NSHostingView를1280×800으로 렌더링했다(`native-render.log`:1개/3.329초). 최초 cacheDisplay 이미지의 투명 배경/네이티브 버튼 내용은 완전한 실제 화면 캡처가 아니므로 시각적 완료 근거로 확대하지 않는다. 밝은 appearance로 재렌더한 `native-render-light.log`는1개/3.016초/exit0이며 `render-review.png`/`render-recovery.png`에서 기한 경과 검토 차단·원래 확인 재개 버튼·미확인 사용량의 배치를 확인했다. 이는1280×800 point(2× bitmap)의 정적 렌더이고 실제 클릭 검증은 아니다. 진단 소스는 `.build`로 이동해 기본 시험에 남기지 않았다. 실제 UI 상호작용·큰 글씨·키보드·다른 프로젝트 요청 처리 gate는 후속이다.

### 남은 범위

P4의 실제 프로젝트/새 작업 입력 → read-only 계획 작성/보완/Claude 검토 → 정확한 현재 계획의 명시 승인 → 합성 단계 시작을 다음으로 연결한다. P5는 live owner의 제공자 답변·관측/요청 이력·event sequence 진행 화면과 실사용 UI 확인이 남았다. 현재 복원 전용 화면을 P4/P5 전체 완료로 표시하지 않는다. 이후 P6~P8과 실제 실행 경계도 원래 계획을 따른다.

P3-O82개14실패, P3-L321개/44개 및40ms/manifest1초·공유4초·250ms/H100ms/I3초·관측/usage 성능 미평가는 그대로 미해결이다. 이번69개 통과·뷰 렌더링으로 닫거나 기준/동시 설정을 완화하지 않았다. 실제 모델/추가 원문 전송·비용·서비스/기기/계정/브랜치 반영·게시와 Git commit/push/PR·새 개발 worktree·subagent는 수행하지 않았다.


### 최종 빌드·보존과 인계

- `final-release.log`: 기존 `bash scripts/build-macos.sh`의 PlocDesktop/PlocRuntimeService/PlocPTYLauncher release3제품과 각 ad-hoc·strict 서명 **exit0·warning0**. 이후 제품 소스는 변경하지 않았다. Python 코드/ctx 스크립트는 수정하지 않아 Python 전체 시험은 실행하지 않았다.
- `git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`는exit0이다. 변경된 문서6개는 기존 행을 보존했다. 로컬 문서 링크1109개에 누락은 없다.
- 시작491개 중 허용한 기존 source3·test1·문서6 외 **일반 파일466개 hash와 심볼릭 링크15개를 보존**했다. 신규 source4(Desktop 모델/뷰, Runtime 복원 소유자/설정)·test2를 추가했다. 임시 네이티브 렌더 시험은 소스에서 제거해 `.build`에만 보존했다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 유지했다. `preservation.json`이 상세 근거다.
- 여러 구현·회귀·UI 도구 장애/렌더 점검을 마친 경계에서 AGENTS.md의 사전 허용에 따라 같은 프로젝트 local/xhigh 새 채팅으로 P4 실제 사용자 흐름부터 계속한다. 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 문서/보존 검사 뒤 파일 편집을 멈춘다. 새 채팅은 상단 P3-Q/Next Actions·WORKFLOW-072·backlog 최신 절·이 §27과 관련 코드/시험만 읽고 이전 Claude 검토/P0~P3-P 전문을 반복하지 않는다.

## 28. P4-A 새 작업·계획 검토·명시 승인·합성 시작 (2026-12-07)

### 구현한 사용자 흐름과 경계

P3-Q의 복원 전용 Workflow를 확장했다. 명시 합성 설정의 `planningProjects`에 등록된 임시 프로젝트 선택/목표 입력 → read-only Codex 형식 계획 → Claude 형식 구조화 검토 → 범위 내 최대2회 보완·마지막 계획 재검토 → 현재 계획/검토 원본 확인 → 명시 승인 → 임시 실행 worktree에서 합성 구현 시작을 연결했다. **실제 모델 호출이 아니며 P4 전체·P3 전체·P5 gate 완료는 아니다.**

- `WorkflowPlanningScope/Invocation/State/PlanGate`를 Core에 추가했다. 기존 schema1 `WorkflowRecord` payload에 optional `planning`만 확장했다. SQL migration·runtime/wire schema·Package/CI는 변경하지 않았다. 기존 계획/검토 공통 조건을 `contentBlockers`로 분리하여 계획 구조 검사와 실행한 코드 검증 근거를 혼동하지 않는다.
- `WorkflowPlanningService`가 현재 scope·원래 callID·버전별 검토·보완 횟수를 보존한다. 빈 계획·순환·외부 경로/미등록 검증ID·지원하지 않는 단계 역할을 거절한다. 이 구간의 생성 단계는 implementation만 지원한다. 선행 관계 수정은 새 계획 버전으로 저장하며 재검토해야 한다. 부분 검토·잘못된 binding·실패를 승인으로 바꾸지 않는다. blocking/high 이견은 현재 review digest에 묶인 사람 판단/이유가 있어야 한다.
- `WorkflowPlanningRuntime`은 기존 read-only sandbox, Codex/Claude adapter, `InProcessRuntimeHost`, child identity와 usage collector를 재사용한다. `planning-calls/<callID>`의 원래 invocation/registration/journal/child/response/result/usage를 보존한다. 기존 directory가 있으면 같은 호출을 재제출하지 않는다. 검토 승인은 성공한 정확한 runtime과 원문을 다시 대조한다. 종료/결과를 확정하지 못한 호출은 activeCallID를 남기고 다른 프로젝트의 새 계획/승인 제출도 막는다. 이 미확인 호출을 해제/복구하는 UI는 아직 없다.
- `WorkflowPlanningProject`는 명시한 임시 프로젝트/고정 provider와 검증 명령만 허용한다. 계획 scope에 target base·지침 버전·검증 설정/실행파일 digest·허용 경로를 묶는다. 새 실행 직전에 clean checkout과 현재 scope를 다시 대조한다. 임의 개인 프로젝트 등록 UI나 설치 CLI 활성화는 하지 않았다.
- 계획 승인은 current workflow revision·plan·scope·review·사람 판단과 함께 execution 활성화 transaction에 저장된다. 기존 저수준 `activateSynthetic`도 planning record의 검토 우회를 거절한다. 승인된 작업의 최초 준비/제출과 원래 승인 접수 확인을 분리했다. 같은 승인 재확인은 이후 외부 파일 변경이 있어도 원래 기록만 확인하며 새 예약/제출을 하지 않는다. 승인 저장 후 최초 제출 전 중단을 이 확인만으로 자동 복구하지 않는다.
- `WorkflowWorkspace`의 기존 소유자/화면을 확장했다. 새 작업의 artifact/runner는 명시 승인 뒤에 등록하며 현재 소유자의 준비된 실행만 제출한다. 각 프로젝트의 artifact manager를 기존 runtime launch에 전달한다. 복원은 기존 runner/artifact 등록만 열고 누락/손상은 차단한다. 원본 target ref/index/worktree에 결과를 반영하지 않는다.
- `WorkflowProjectView/WorkflowPlanView`는 목표·전송 범위·고정 검증 명령·허용 경로·중간 artifact 커밋/반복/시간 한도·최신 검토·선행 관계와 읽기 전용 의존 preview를 보여준다. 새 작업과 승인 준비만으로 구현은 시작하지 않는다. 중복 클릭/명령 중 종료/다른 선택으로 교체를 차단하고 미확인 승인 결과는 원래 요청으로만 재확인한다.
- 계획/검토 usage 원본은 각 호출에 보존한다. 기존 `WorkflowUsageMeasurement`의 단계 합계와 합산은 아직 연결하지 않았으며 UI와 README에 집계 범위를 표시했다. 사용량 누락을0으로 만들지 않는다. 후속 전체 계측에는 계획 실패/보완/검토 호출도 포함해야 한다.

### 실패 회귀와 최종 검증

로그는 Git 제외 `.build/workflow-mvp-p4-20261207/`에 있다. 처음 일반 sandbox에서 실행한 `red-gate.log`는 사용자 Swift module cache 쓰기 제한으로 시험 전 실패했다. 기존 로컬 합성 절차대로 승인된 build 권한으로 재실행했다. 새 fixture의 Swift Testing throwing-autoclosure/타입 가시성 컴파일 오류도 수정한 뒤, 실제 미구현/회귀 실패를 확인했다.

- `red-gate-test.log`: 새 계획 gate 미구현으로5개 중2개 실패. `green-gate.log`: 기존 review 포함8개/0.009초/exit0.
- `red-planning.log`: 계획 호출/보완/unknown 보존 미구현으로4개 중3개 실패. `green-planning.log`: 관련30개/0.616초/exit0.
- `red-planning-runtime.log`: 읽기 전용 호출 소유자 미구현1개 실패. `green-planning-runtime.log`: 관련5개/0.992초/exit0. 두 provider의 OS 쓰기 거절·원래 응답 대조·같은 callID 재제출 거절·복원 원문 손상 차단을 확인했다.
- `red-activation.log`: 기존 activate가 검토를 우회한 실패와 새 명시 활성화 미구현을 확인했다. `red-workspace.log`: 새 프로젝트 연결 미구현 실패. `green-workspace.log`: 관련17개/17.375초/exit0.
- `red-planning-ui.log`: 새 작업 선택/명시 승인 준비/중복 클릭 미구현으로2개 실패. `green-planning-ui.log`: 화면 모델·기존 복원·실제 합성 시작11개/4.281초/exit0.
- `red-recovery.log`: 미확인 계획 호출 뒤 다른 프로젝트 제출과 복원 runner 등록 손상 대조 누락을2개/3issues로 확인했다. 둘을 보완한 첫 결합 `final-regression.log`는79개/38.164초/exit0이었다.
- `red-approval-receipt.log`: 승인 접수 뒤 외부 checkout 변경 때문에 원래 접수 확인까지 거절된1개 실패. 원래 승인 확인을 새 제출과 분리했다.
- **최종 `final-regression-after-receipt.log`: 79 tests/37.561초/exit0·실패/skip0.** 명령은 `swift test --filter 'WorkflowPlanGateTests|WorkflowPlanningServiceTests|WorkflowPlanningRuntimeTests|WorkflowPlanningWorkspaceTests|WorkflowPlanningTests|WorkflowReviewTests|WorkflowStoreTests|WorkflowProgressTests|WorkflowWorkspaceTests|WorkflowArtifactBridgeTests|WorkflowProviderTests|WorkflowSchedulerTests'`다. debug 링크의 누락 PCM 경로 경고47건(컴파일 오류0)은 남는다.
- 합성 end-to-end는 승인 전 명령0개 → 현재 승인/활성화 → 기존 artifact 준비/정확한 provider 입력 → implementation1회 종료 관측을 확인했다. 준비와 제출 사이 test executable grant만 시험 환경에서 별도로 부여했다. 같은 dispatch의 중복 제출을 거절하고 원래 승인 재확인으로 호출이 늘지 않았다. 원본 HEAD와 clean status를 대조하고 이후 외부 변경도 접수 조회가 덮지 않음을 확인했다. **단계 종료 관측을 workflow 전체 완료로 승격하지 않았다.**
- `final-release.log`: `bash scripts/build-macos.sh`로 PlocDesktop/PlocRuntimeService/PlocPTYLauncher release3제품과 기존 ad-hoc·strict 서명 검사 exit0·warning0. 이후 제품 소스는 변경하지 않았다.
- `ui-fixture.log`: `PLOC_WORKFLOW_PLANNING_UI_EXPORT=... swift test --skip-build --filter WorkflowPlanningWorkspaceTests.workflowPlanningFixtureCanReopenBeforeInput`는1개/0.245초/exit0이다. `planning-ui.json`은 개인 자료 없는 임시 프로젝트/설정 경로를 기록한다. SwiftPM이 release build와 같은 build directory의 lock을 기다렸으며 제품 timeout을 바꾸지 않았다. README에 새 fixture 생성/앱 실행/확인 절차를 추가했다.

### 실제 UI와 남은 gate

CUA `getState`는 응답했지만 native app 조회가 **Mac 잠금 및 자동 잠금해제 실패**로 차단됐다. 브라우저 목록은 native UI 검증 근거가 아니다. 앱 클릭·키보드·1280×800/큰 글씨·두 프로젝트 조작을 확인하지 않았으며 반복 CUA/접근성 우회나 실제 화면을 대신한 완료 표시는 하지 않았다. 이 구간에는 새 static render도 생성하지 않았다. Mac 잠금 해제 후 README의 임시 fixture에서 실제 UI 확인이 필요하다.

다음은 원래 계획 호출의 완료/실패/unknown/aggregate 저장 실패를 대조해 안전하게 복구하는 화면, 승인 미접수와 이미 접수된 기록의 구분, 계획/보완/검토 usage 전체 귀속/집계다. 현재 activeCallID는 자동 replay를 막지만 사용자 복구 경로는 미완료다. 초기 계획 승인 뒤 준비/제출 전에 중단된 경우도 원래 승인 확인과 실제 새 제출은 별도 후속으로 다뤄야 한다. P5 live provider 답변·event sequence·자동 finalize/후속 단계, P6 통합/merge/E2E, P7 회고, P8 성과/export도 남는다.

P3-O82개14실패·P3-L321개/44개 및40ms/manifest1초·공유4초·250ms/H100ms/I3초·관측/usage 성능 미평가는 기존 근거 그대로 남긴다. 이번79개는 해당 실패를 해결한 증거가 아니며 전체 `swift test`/성능 gate를 통과했다고 표시하지 않는다. Python/ctx 실행 코드를 바꾸지 않아 Python 전체 시험은 실행하지 않았다. 실제 모델/추가 개인 원문 전송·비용·외부 서비스/기기/계정/사용자 브랜치 반영·게시, commit/push/PR·새 개발 worktree·subagent는 수행하지 않았다.

### 인계

`git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`는 exit0이다. 변경 문서6개의 로컬 링크680개와 변경/신규 Swift·Markdown의 행 끝 공백/마지막 개행을 검사했다. 기존 변경 파일 중 이번 범위의 source9개·문서6개 외 **일반 파일467개 hash와 심볼릭 링크15개 target을 보존**했다. 시작 hash 수집에서 directory symlink6개가 제외돼 있었으므로 해당6개는 시작/현재 Git 상태와 HEAD target을 별도로 대조했다. 신규 source6개·test5개를 추가했다. `preservation.json`이 상세 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지했다.

여러 구현·실패 회귀·결합 시험과 release 빌드를 마친 경계에서 AGENTS.md의 사전 허용에 따라 같은 프로젝트 local/xhigh 새 채팅으로 계속한다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단 P4-A/최신 Next Actions·WORKFLOW-073·backlog 최신 절·이 §28과 실제 코드/시험만 읽는다. 이전 Claude 검토/P0~P3-Q 전문은 반복하지 않는다. 원 채팅은 최종 보존 검사 뒤 편집을 멈춘다.

## 29. P4-B 계획 호출·승인 후 최초 제출 복구와 전체 usage (2026-12-07)

### 구현 범위와 사용자 흐름

P4-A의 현재 Workspace/AppModel/계획 화면을 확장했다. 원래 계획 호출의 완료 결과 반영, 실패·명시 미접수 확인, 종료 근거+사람 확인에 따른 미확인 결과 포기, 승인 접수 전용 조회, 승인 저장 뒤 미제출 최초 시작 재개를 연결했다. 계획·보완·검토 usage도 기존 실행 시도와 합산한다. **실제 모델을 호출하지 않았으며 P4 전체·P3 전체·P5/actual gate 완료는 아니다.**

- `WorkflowPlanningRuntime`은 원래 invocation/registration/directory/journal identity와 receipt hash·run generation·child 종료·응답 원본·결과를 대조한다. result sidecar나 aggregate 저장 전에 중단돼도 정확한 완료 응답에서 결과만 복원한다. 같은 호출ID로 provider를 재실행하지 않는다. 누락 파일을 새 journal로 바꾸거나 부재만으로 미접수라고 판단하지 않는다.
- 원래 journal의 접수·run·event·child가 없는 경우에만 명시 미접수다. 실패/잘린 응답/잘못된 계획은 성공으로 바꾸지 않는다. 원래 child의 종료가 관측됐어도 결과가 unknown이면 사람의 종료 확인과 포기 이유가 필요하다. 살아 있는 프로세스나 원본 누락은 계속 차단하며 복원 PID에 신호를 보내지 않는다.
- 복구 요청은 workflow revision·callID·원래 근거 digest에 묶인다. `WorkflowPlanningService`가 완료 결과와 해제 이력을 같은 aggregate update에 반영하고 optional `planning.resolutions`를 append-only로 보존한다. 같은 선택의 접수 확인은 멱등이며 다른 이유/선택·오래된 근거는 거절한다. 결과 포기와 실패 확인은 승인이나 새 호출이 아니다.
- `원래 승인 결과 다시 확인`은 승인 명령을 재전송하지 않는다. 미접수이면 현재 계획을 다시 명시 승인해야 한다. 승인 접수와 실행 시작을 구분한다. 이미 승인된 초기 실행 재개는 `승인 후 최초 제출 상태 확인`에서 별도 확인한다.
- 최초 시작 재개는 원래 승인/검토·scope·workflow revision·예약/기한·준비물과 **durable submissionStarted=false 및 Runtime 자원 부재**를 함께 확인한다. 기본 Runtime 복원 명령은 계속 관측 전용이다. 이 명시 경로만 검증된 미제출 예약의 최초 제출을 허용하며 원래 command/attemptID를 유지한다. marker가 true이면 runtime이 없더라도 재실행하지 않는다. 다른 프로젝트 슬롯도 계속 계산한다. 준비 intent만 남거나 손상된 자원을 지우고 재생성하지 않는다.
- `WorkflowUsageMeasurement`가 계획·보완·검토 ledger의 호출 전부를 실행 시도와 합산한다. 원래 binding/storage/epoch/run/session/role을 대조하며 잘못된 귀속·손상은 표시한다. 실패·미확인·미접수 호출도 누락 여부를 보존한다. 모르는 사용량은0이 아니며 coverage가 부족하면 완전한 합계/효율 지표를 만들지 않는다.
- 실제 화면에 복구 조회/원래 선택 재확인/이력·미제출 시작 재개·전체 usage 범위와 호출별 누락을 표시한다. 중복 클릭·늦은 다른 선택·불명확한 승인 응답은 새 제출로 바꾸지 않는다. 새 정적 렌더는 만들지 않았다.

Core payload의 optional 복구 이력과 Runtime/Desktop 코드만 확장했다. SQL/runtime/wire schema·Package/CI는 바꾸지 않았다. 실제 프로젝트/CLI 활성화·원본 checkout 반영은 수행하지 않았다.

### 실패 근거와 검증

로그는 Git 제외 `.build/workflow-mvp-p4b-20261207/`에 있다. 기본 sandbox의 `red-recovery.log`는 Swift module cache 쓰기 제한으로 시험 전 실패했다. 기존 합성 검증에 필요한 build 권한으로 재실행했다. 초기 `red-*.log`의 새 타입/API 미구현 컴파일 실패와 Swift 독점 접근/async/throwing-autoclosure 수정 기록은 실제 실행 회귀와 구분한다.

- `green-recovery.log`: 계획 완료·실패·미접수·unknown/실행 중·stale와 기존 계획 서비스13개/1.106초 통과.
- `green-ui.log`: usage 합산과 승인/복구 화면·기존 workspace 포함37개/5.477초 통과.
- 초기 `green-start-recovery.log` 및 `persistence-regression.log`: 예약/준비 뒤 재시작2표본에서 복구 조회가 `conflict`로 실패했다. 원인은 Runtime 생성자가 기존 모든 명령을 `attemptedCommands`에 넣어 미제출 예약도 관측 전용으로 묶은 것이다. `observationOnlyCommands`를 구분하고 원래 승인·미제출 근거를 검증한 명시 재개에서만 최초 제출 자격을 부여했다. 일반 복원/이미 제출된 ID의 차단을 유지했다. `recovery-regression.log`: 관련69개/8.245초/exit0.
- `red-invalid-result.log`: 종료된 원래 응답이 scope를 벗어나면 저장된 result가 있다는 이유로 복구 조회도 throw해, 실패 확인을 제공하지 못한1개 실패다. 원래 응답/result 일치 검사와 계획 유효성 검사를 분리해 잘못된 계획은 실패로 확인할 수 있게 했다. 최종 결합에 해당 회귀를 포함한다.
- `crash-regression.log`: 실제 부모 SIGKILL6경계(계획 제출 전/완료 후, 승인 저장 후/예약 후/준비 후/제출 시작 marker 후)와 관련10개/17.202초/exit0. 원래 call/command ID·미접수/완료/unknown·원본 clean checkout을 대조했다. 최초3개 구현 준비 중단은 원래 예약을 재개하고 marker 이후는 계속 차단한다. 이 시험은 전체 workflow 성공을 입증하지 않는다.
- `WorkflowPlanningPersistenceTests`는 실제 store commit 전/후 실패를 주입해 원래 완료 응답 보존과 aggregate만 복구/이미 저장된 결과 확인을 검증한다. `WorkflowPlanningRuntimeTests`는 재시작 후 원래 planning usage120토큰을 대조하고 손상된 usage를 거절한다. 합성 usage 수치를 실제 과금으로 해석하지 않는다.
- **최종 제품 소스 관련 `final-regression.log`: 123 tests/44.452초/exit0·실패/skip0.** 명령은 `swift test --filter 'WorkflowPlanning|WorkflowUsageMeasurementTests|WorkflowProgressTests|WorkflowSchedulerTests|WorkflowRuntimeRecoveryTests|WorkflowRuntimeRecordTests|WorkflowPlanGateTests|WorkflowReviewTests|WorkflowStoreTests|WorkflowWorkspaceTests|WorkflowArtifactBridgeTests|WorkflowProviderTests'`다. debug PCM 경로 경고47건과 신규 시험의 불필요한 try 경고2표시가 있었다. 이후 test의 불필요한 try만 제거하고 fixture export 분기를 추가했다. 제품 소스는 변경하지 않았다.
- `release.log`: `bash scripts/build-macos.sh`로 PlocDesktop/PlocRuntimeService/PlocPTYLauncher release3제품·기존 ad-hoc/strict 서명 exit0·warning0. 같은 `.build`의 SwiftPM lock을 기다린 뒤 실행했으며 timeout/기준/동시 설정을 완화하지 않았다.
- test 정리/fixture export 추가 뒤 `final-fixture-ui.log`: 화면 모델·commit 전후 실패·초기 시작 복구 **6 tests/4.673초/exit0·실패/skip0**, debug PCM 경로 경고24건·불필요한 try 경고0이다. `PLOC_WORKFLOW_RECOVERY_UI_EXPORT="$PWD/.build/workflow-mvp-p4b-20261207/recovery-ui.json" swift test --filter 'WorkflowPlanningTests|WorkflowPlanningPersistenceTests|WorkflowPlanningWorkspaceTests.workflowInitialApprovalRecoversOnlyUnsubmittedOriginalWork'`로 실행했다. `recovery-ui.json`에 개인 자료 없는 임시 설정/저장소 경로를 보존했다. export된 준비 후 중단 fixture는 재개 전 상태이며, README에 생성·앱 실행·확인 절차를 추가했다. 시간 경과 후 기존 단계 기한을 늘리지 말고 새 fixture를 생성한다.

### 실제 UI·남은 작업·인계

CUA `getState`를 한 번 호출해 가용성을 확인했지만 native 앱 목록은 **Mac 잠금 및 자동 잠금해제 실패**로 차단됐다. 반복 접근·우회는 하지 않았다. 실제 클릭/키보드/1280×800/큰 글씨/두 프로젝트 조작은 미검증이다. README의 임시 fixture에서 잠금 해제 후 확인해야 한다.

다음은 현재 owner의 P5 provider 답변·event sequence/gap 복원·자동 finalize/후속 단계·확인할 일 화면이다. 기존 request router/bridge/orchestrator를 재사용하고 조회 API만 추가한 것을 완료로 표시하지 않는다. P6 통합/검토/반영/E2E, P7 회고/사람 측정, P8 성과/export도 계속한다. 합성 후속에는 추가 승인 질문이 필요 없다.

P3-O82개14실패·P3-L321개/44개 및40ms/manifest1초·공유4초·250ms/H100ms/I3초·관측/usage 성능 미평가는 원래 근거 그대로 남긴다. 이번123개로 과거 실패·전체 `swift test`·성능 gate를 닫지 않는다. Python/ctx 실행 코드를 변경하지 않아 Python 전체 시험은 실행하지 않았다. 실제 모델/추가 전송·비용·외부 서비스/기기/계정·사용자 브랜치 반영·게시, commit/push/PR/merge·새 개발 worktree·subagent는 수행하지 않았다.

`git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`는 exit0이다. 변경 문서6개의 로컬 링크684개·Swift/Markdown 행 끝 공백/마지막 개행을 검사했다. 시작 상태508개 중 이번 범위 source12개·test4개·문서6개 외 **일반 파일471개 hash와 심볼릭 링크15개 target을 보존**했다. 신규 source1개·test3개를 추가했다. `baseline.json`·`preservation.json`이 상세 근거이며 누락 파일0개, HEAD `b042386`/branch `feat/codex-collection-probe` 그대로다.

여러 구현·실패 회귀·실제 부모 중단·결합 검증을 마친 경계에서 AGENTS.md의 사전 허용대로 같은 프로젝트 local/xhigh 새 채팅에 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅은 MASTER_PLAN 상단 P4-B/최신 Next Actions·WORKFLOW-074·backlog 최신 절·이 §29와 관련 코드/시험만 읽고 이전 전문을 반복하지 않는다. 원 채팅은 최종 보존 검사 뒤 편집을 멈춘다.

## 30. P5-A 확인할 일·이벤트 갱신·소유 실행 후속 검토 (2026-12-07)

### 구현 범위와 사용자 흐름

현재 Workspace/AppModel/화면에 제공자 요청함과 자동 후속 진행을 연결했다. **합성 기능 확장이며 P5 전체·P3/P4 전체·actual gate 완료가 아니다.** 실제 모델·개인 원문 전송·사용자 브랜치 반영은 하지 않았다.

- `확인할 일`이 Workflow의 기본 화면이다. 모든 프로젝트/프로젝트 필터·검색·실행 시작순 목록·완료/기한 경과 이력·긴 요청 본문·질문 선택지/직접 입력/비밀 입력과 계획/단계 검토 진입을 제공한다. 원래 요청 scope·run generation·binding·runtime revision으로 기존 `WorkflowRequestRouter`에 전달한다. 상태는 접수/전달 중/전달됨/효과 관측/미확인으로 나누며 효과 관측도 작업 성공은 아니다.
- 중복 클릭을 막고, 불명확한 응답은 원래 요청·command ID만 보존해 접수 전용 조회를 한다. 비밀 답변은 model 이력·workflow event에 저장하지 않으며 오류 문구에도 포함하지 않는다. 접수 조회 실패/원본 누락을 빈 요청함이나 승인으로 바꾸지 않는다. 실제 소유 요청만 답변할 수 있고 복원 epoch의 요청은 관측 전용이다.
- 전역 event sequence와 같은 store lock 안의 업무 projection을 읽는다. 256개 이하의 연속 delta는 변경된 작업/명령만 적용하고, 커서 불일치·gap은 snapshot을 다시 읽는다. 너무 오래된 커서는 bounded 전체 snapshot으로 복원한다. 저장 event 자체의 gap은 오류이며 실행 재제출로 복원하지 않는다. 진행 화면에 의존 단계와 최근 상태 이력을 표시한다. 출력 전체를 주기적으로 읽거나 LLM 상태 요약을 하지 않는다.
- 명시 제출된 workflow만 현재 Workspace 수명의 별도 task에서 `ArtifactOrchestrator`로 결과/고정 검증을 확정하고 기존 scheduler로 후속 단계를 선택한다. 전체 프로젝트의 held slot과 공정성을 유지한다. `CandidateOrchestrator`로 후보를 검증한 뒤 원래 reviewer 등록으로 시작한다. Runtime launch의 실행별 bridge를 재검증하며 일반/복원 명령의 replay 금지는 유지한다. 사람 검토 결정은 기존 `ReviewRouter`에서 수행하고 전체 workflow 완료나 target 반영으로 승격하지 않는다.
- 일시정지는 실행 중 자식에 종료 신호를 보내지 않으며 결과 확정은 계속한다. 새 단계는 `새 단계 재개`로 원래 승인/검토·scope·기한·준비물을 대조한 뒤 진행한다. 재시작 기본값은 paused이며 자동 재개하지 않는다. 이 owner에서 완성된 미제출 준비물만 일반 재개할 수 있고, 복원된 부분 준비물은 전용 복구 경로가 필요하다. 원래 예약/명령은 새 ID로 바꾸지 않는다. 종료 시 진행 task를 취소·회수한 뒤 runtime/store를 닫는다.
- `WorkflowPlanningProject`와 scope에 optional `reviewEnabled`를 추가했다. 없는 기존 설정의 인코딩/구현 전용 의미는 유지한다. 명시 true인 새 등록에서만 모든 구현 결과를 포함하는 최종 review 1개를 허용한다. 중간/누락/중복 review는 계획 검증에서 거절한다. SQL/runtime/wire schema·Package/CI는 변경하지 않았다.
- 계획의 디렉터리 scope와 기존 exact-file export를 구분한다. 계획 경로는 승인 범위 안 실제 변경 파일만 선택해 불변 context를 만들고, 기존 명시 파일 export는 그대로 유지한다. `src`/`sr` 경계와 명시 디렉터리를 파일명으로 잘못 전달한 경우를 회귀로 확인한다.

### 조사와 검증

로그/합성 fixture는 Git 제외 `.build/workflow-mvp-p5a-20261207/`에 있다. 처음 `red-inbox.log`는 sandbox의 Swift module cache 쓰기 제한으로 실행 전 실패했고, 허용된 합성 build 권한으로 재실행했다. `red-inbox-build`, `red-events`, `red-resume`, `red-bounds`의 미구현 타입/API compile 실패는 실행 회귀와 구분한다. `green-events.log`의 Desktop에서 internal snapshot initializer 접근 실패는 Runtime의 검증된 `applying(to:)`로 이동해 수정했다. 빌드 중 파일 갱신이 겹친 `red-progression-missing.log` compile 실패 뒤에는 소스를 고정하고 다시 검증했다.

- `green-inbox.log`: 새7개/2.808초/exit0. 원래 generation·중복 답변/접수 조회·비밀 입력 비보존·unknown 표시·일시정지·기한 경과·원본 조회 오류를 확인했다. 기존 두 프로젝트 router 시험도 Workspace 요청함/답변 경로로 확장했다.
- `red-progression-stable.log`: 구현 provider 종료 뒤 명령1개·결과0개로 남는 실제 누락을 재현했다. `green-progression.log`는 코드 결과가 확정된 뒤 후보 export가 `invalidBinding`으로 실패했다. `diagnose-candidate.log`에서 candidate selection 이전 실패를 확인했고, 계획의 디렉터리 scope를 exact-file export에 넘긴 원인을 수정했다. `green-scoped-progression.log`: 관련19개/31.764초/exit0.
- `green-resume.log`: 관련14개/96.978초/exit0. 정상/일시정지/재시작 뒤 명시 재개의 3경로에서 코드 결과·후속 검토 각각1회, 사람 검토 단계 반영, 원본 checkout 보존을 확인했다. 새 시험의 불필요한 await 경고는 제거했다.
- `red-review-shape.log`: 일부 구현 누락·중간 검토·중복 검토를 허용하던 새 scope 시험1개/3issues를 재현한 뒤 최종 review 구조를 제한했다. owner 선택 대상에서 제외된 다른 프로젝트의 slot도 보존하는 시험은 통과했다.
- `regression.log`: 125 tests 중 새 진행 시험1개/6issues 실패, 129.955초/exit1. 후보 준비가 끝나기 전 shared15초 대기가 끝난 것이며 기존 나머지124개는 통과했다. 새 시험만 코드 결과 확정/예약/후보 준비/제공자 종료의 각15초 대기로 분리하고 실패 시 owner cleanup을 추가했다. 제품 timeout·기존 시험 기준·전역 동시 설정은 바꾸지 않았다. 이 결과를 기존 P3-O/P3-L 실패의 재현이나 해결로 합치지 않는다.
- `final-regression.log`: 같은125개에서 새 진행 시험2표본이 일시적인 실행 관측 `conflict`를 즉시 실패로 처리해1개/2issues 실패, 128.101초/exit1이다. 기존 관측기는 조회 사이 더 최신 근거가 저장되면 늦은 결과를 버리고 충돌을 보고한다(`WorkflowObservationTests`의 기존 계약). 제품의 이 보고를 숨기지 않고 새 시험만 각15초 안에서 다음 안정된 관측을 기다리게 했다. 지속 오류는 여전히 실패다.
- 슬롯 대기 중 승인된 workflow를 owner 목록에 등록하지 않는 누락을 코드에서 확인했다. 승인 재조회와 새 승인을 구분해 최초 제출0개인 새 승인도 대기 목록에 넣었다. `red-queued-start.log`/`final-regression-2.log`의 새 대기 fixture는 종료 근거에 journal/history/child 필드가 빠져 슬롯을 실제로 반환하지 못한 시험 오류였다. 후자는126개 중 해당1개/1issue 실패, 148.237초/exit1이며 정상/일시정지/재시작 진행3경로는 통과했다. 이 두 로그를 제품 누락의 유효한 재현으로 사용하지 않는다. fixture에 정확한 `notSubmitted` 근거와 slot 반환 단언을 넣은 `red-stale-inbox.log`에서 대기 시험은1.800초에 통과했다.
- `red-stale-inbox.log`의 다른1개는 receipt 조회 후에도 오래된 화면 snapshot이 남으면 새 command ID로 다시 answer를 호출하는 UI 회귀를 재현했다. Runtime의 기존 중복 방지는 유지되지만 UI에도 확인된 receipt를 보존해 재답변을 차단했다. 답변 내용은 보존하지 않는다.
- `final-regression-3.log`: 최종 관련 **126 tests/145.185초/exit0·실패/skip0**. 정상/일시정지/재시작 뒤 명시 재개, 슬롯 대기 승인, stale 화면의 receipt 중복 차단을 포함한다. debug PCM 경고47건이 있으며 새 시험의 불필요한 await 경고는0건이다. 이 실행 후 제품/test 소스를 바꾸지 않았다.
- 같은 실행에서 `progress-ui.json`을 생성했다. `configuration`/`storage`가 모두 존재하는 임시 합성 경로임을 확인했다. 실제 모델 호출은 없고 fixture 기한은 원래 값을 유지한다. 재생성 명령과 앱 실행은 README를 따른다.
- `bash scripts/build-macos.sh`: `release.log`, exit0·warning0. `PlocDesktop`89.16초/`PlocRuntimeService`1.38초/`PlocPTYLauncher`0.07초이며 helper와 앱의 ad-hoc·strict 서명 검증까지 통과했다. 앱 launch/실사용 UI 검증 결과는 아니다.
- 시작512개 중 이번 허용 변경20개(기존 source11·test3·문서6) 외 **일반 파일477개 hash·심볼릭 링크15개**를 보존했다. 신규 source3·test4를 포함해 최종519개다. `baseline.json`/`preservation.json`/`final-files.json`에 근거를 남겼다. HEAD `b042386`/branch `feat/codex-collection-probe`·기존 미커밋을 유지했고 삭제/허용 밖 변경은0개다.
- 변경 문서의 로컬 파일 링크688개·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status`·`git diff --check`를 통과했다. Python 제품 코드 변경은 없어 Python suite는 실행하지 않았다. 전체 `swift test`와 기존 미해결 성능 시험을 이번 관련126개로 대체했다고 해석하지 않는다.

최종 회귀 명령:

```bash
PLOC_WORKFLOW_PROGRESS_UI_EXPORT="$PWD/.build/workflow-mvp-p5a-20261207/progress-ui.json" \
  swift test --filter 'WorkflowRequestTests|WorkflowProviderRequestTests|WorkflowInboxTests|WorkflowEventFeedTests|WorkflowProgressionTests|WorkflowProgressTests|WorkflowPlanning|WorkflowSchedulerTests|WorkflowArtifactTests|WorkflowArtifactBridgeTests|WorkflowCandidateBridgeTests|WorkflowCandidateReviewValidationTests|WorkflowReviewDecisionTests|WorkflowStoreTests'
```

### 남은 범위와 인계

CUA 가용성을 한 번 확인했으나 **Mac 잠금/자동 해제 실패**였다. 반복 접근/우회는 하지 않았다. 실제 클릭/키보드/1280×800/큰 글씨/두 프로젝트 조작은 미검증이고 새 정적 렌더도 없다. README의 `PLOC_WORKFLOW_PROGRESS_UI_EXPORT`로 원래 검토 결과가 있는 임시 fixture를 만들 수 있다. 기한이 지난 fixture를 연장하지 말고 다시 생성한다.

다음은 P5의 원문 열기·요청 도착 시간순·두 프로젝트/diamond owner E2E와 새 진행 owner의 취소/부모 종료/준비 중 일시정지 경계, 실사용 UI와 성능 확인이다. 현재 목록은 실행 시작순이며 실제 요청 생성 시각순을 구현했다고 하지 않는다. 이어 P6 통합·검토/보완·명시 반영/E2E, P7 회고·사람 측정, P8 성과/export를 같은 계획에서 계속한다. 실제 저장소 반영·모델/추가 전송·비용/외부 서비스/기기·계정/게시 경계는 유지하며 합성 후속은 추가 승인 불필요다.

P3-O82개14실패·P3-L321개/44개·40ms/manifest1초/공유4초·250ms/H100ms/I3초·관측/usage 성능 미평가는 원래 근거와 별도로 남는다. 이번 회귀로 전체 `swift test`나 과거 성능 gate를 닫지 않는다.


## 31. P5-B 요청 원문·접수 시각과 두 프로젝트 owner 경계 (2026-12-07)

### 구현 범위

- Runtime 내부 승인 payload에 optional `receivedAt`을 추가해 최초 접수 트랜잭션에 저장한다. SQL user_version·외부 RuntimeApproval/wire 형식은 그대로이며, 이전 기록은 nil이다. 기한·실행 예약 시각·첫 UI 조회 시각으로 과거 도착을 추정하지 않는다. 요청함은 접수 시각순, 미상 기록은 마지막에 안정 정렬한다.
- `요청 원문 열기`는 Workspace/AppModel에서 기존 binding·원래 scope·현재 저장 요청·target hash를 다시 대조하고 저장된 정규화 JSON 매개변수를 별도 읽기 전용 창으로 연다. 답변을 제출하지 않으며, 비밀 답변도 저장하지 않는다. 바뀐 요청·누락된 binding·닫힌 model은 원본 성공으로 표시하지 않는다.
- 실제 owner의 두 프로젝트 diamond(A→B/C→D→최종 review), 원래 scope의 질문8개, 고정 코드/후보 검증, 합성 Claude 검토, 명시 검토 결정, 재시작과 대상 HEAD/index/worktree 보존을 새 시험에서 다룬다. 전체 workflow 완료·대상 반영을 뜻하지 않는다.
- RuntimeBinding internal initializer에 기본값이 항등인 execution decoration을 추가했다. 새 시험만 이미 허용된 임시 원본과 identity·digest가 일치하는 정확한 provider 복사본을 해당 prepare 호출에 허용한다. `allowsLiveCLI`, 폴더 전체 허용, 실제 모델, Package/CI 설정 변경은 없다.
- 소유 실행의 취소/close는 실제 child 종료와 후속 제출0개를 검사한다. 후보 검증 실행 중 pause한 뒤 원래 완성 준비물을 명시 resume하는 경계를 추가했다. 별도 부모 SIGKILL 시험은 후속 review의 예약/준비/제출 marker/GO 전후를 검사한다.

### 조사와 실제 실행 기록

로그는 Git 제외 `.build/workflow-mvp-p5b-20261207/`에 있다.

- `red-arrival.log`: Swift cache 쓰기 제한으로 실행 전 실패. 허용된 합성 build 권한으로 다시 실행한 `red-arrival-build.log`는 새1개/0.559초/exit1이며, 최초 접수 payload의 receivedAt 누락을 재현했다.
- `red-source.log`와 `red-owner.log`는 새 원문 API/시험 연결부 부재의 compile 실패다. 동작 회귀 통과/실패로 세지 않는다.
- `green-inbox.log`: 원문·도착순과 기존 요청/승인 **26 tests/9.169초/exit0**. runtime decoration 추가 뒤 같은 제품 source를 빌드한 바이너리의 `inbox-current-binary.log`는 `--skip-build`로 **26 tests/8.955초/exit0**. 이후 추가된 legacy/model 원문 회귀는 이26개에 포함되지 않는다.
- `owner-first.log`: 새 diamond1개/101.597초/exit1. 예약9/결과8/답변8에서 새 시험의20초 진행 확인 제한에 걸렸다. `owner-observe.log`는 재빌드 없는 같은 바이너리의 계측 실행으로1개/96.162초/exit1, 예약9/결과7/답변8이었다. 유효한 sidecar 관측에서 예약→후보 선택→검증 실행/완료→review preparation이17.359초 동안 진행됐으나 시험은 예약/결과/답변 개수만 셌다. 새 시험이 불변 준비 단계와 제출 시작도 진행으로 세도록 보완했고20초/제품 timeout/전역 동시 설정은 유지했다. `owner-phases.log`는 관측 writer 두 개의 겹침으로39개 유효 행과1개 손상 행이 있어 완전한 trace가 아니다. `owner-phase-summary.json`은 유효 행만 사용한 제한적 진단이다.
- `owner-boundaries.log`: 최신 경계 시험 compile 중 `No space left on device`로 실패했다. 당시 남은 공간173MiB였다. 파일 정리 허용을 질문했으나 삭제는 하지 않았다. 후속 실행에만 `--disable-index-store -Xswiftc -gnone`을 사용해 재빌드했고, 프로젝트 설정 파일·테스트 논리는 바꾸지 않았다. 일반 디버그 심볼/index 포함 전체 검증으로 대체했다고 하지 않는다.
- `owner-compact-build.log`: **3 tests/248.497초/exit0**. stop/close2표본8.773초, 준비 중 pause/resume15.218초, 두 프로젝트 diamond224.502초다. 이때 부모 SIGKILL 시험은 아직 포함되지 않았다. debug 전체 재빌드 경고48건은 기존 source/PCM 관련이며 새 경고 여부는 최종 로그와 구분한다.
- diamond 실행 지연 조사 중 `owner-sample.txt`에1초 stack을 보존했다. `WorkflowWorkspace.inspect → candidateRecoverySnapshot → WorkflowArtifacts.candidate/validateAncestry/readArtifact → Git` 반복 조회가 관측됐다. 기능 통과를 실제 UI 성능 gate의 해결로 쓰지 않는다. 원래 P3-O/P3-L·250ms 등의 미해결과도 분리한다.

### 최종 검증과 남은 범위

- `parent-and-inbox.log`: **29 tests/81.961초/exit0·warning0**. 새 legacy/model 원문 회귀와 후속 review의 실제 부모 SIGKILL5경계를 포함한다. 부모 시험 자체81.956초이며 각 격리 호출45초다. 후속 미제출의 일반 재개 거절, 복원 paused·같은 명령ID 유지·기존 제출 replay0개를 검사했다. 이후 기존 원본 누락 시험에 원문 조회 거절 단언1개를 추가했다.

- `final-regression.log`: 최종 제품/test source의 **142 tests/393.657초/exit0·실패/skip0·warning0**. P5-A 관련126개에 새 원문/도착 시각/owner 및 기존 RuntimeApproval 회귀를 결합했다. 후속 부모 SIGKILL5경계145.303초·기존 계획 부모 종료6경계·stop/close2표본8.683초·준비 중 pause/resume16.218초·두 프로젝트 diamond223.449초를 포함한다. 이 실행 후 제품/test source는 바꾸지 않았다. `--disable-index-store -Xswiftc -gnone`을 사용했으며 일반 debug/전체 swift test·과거 성능 gate의 통과가 아니다.

최종 회귀 명령:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowRequestTests|WorkflowProviderRequestTests|WorkflowInboxTests|WorkflowEventFeedTests|WorkflowProgressionTests|WorkflowProgressTests|WorkflowPlanning|WorkflowSchedulerTests|WorkflowArtifactTests|WorkflowArtifactBridgeTests|WorkflowCandidateBridgeTests|WorkflowCandidateReviewValidationTests|WorkflowReviewDecisionTests|WorkflowStoreTests|WorkflowOwnerTests|RuntimeApprovalTests'
```

- `bash scripts/build-macos.sh`: 기본 release 설정의3제품 build와 앱/helper ad-hoc·strict 서명 검증 **exit0·warning0** (`release.log`). 이 실행에는 debug용 축소 옵션을 쓰지 않았다. 앱 launch/실제 UI 조작 검증을 뜻하지 않는다. 파일 정리 승인 없이 빌드를 마쳤으며 기존 빌드·진단 자료 삭제는 하지 않았다.
- 시작519개 중 이번 source7·기존 test3·문서6을 제외한 **일반 파일488개 hash·심볼릭 링크15개**를 보존했다. 신규 `WorkflowOwnerTests.swift`1개를 포함한 최종520개다. 허용 밖 변경/삭제0개이며 `.build/workflow-mvp-p5b-20261207/baseline.json`, `preservation.json`, `final-files.json`에 근거를 남겼다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지했다.
- 변경 문서 로컬 파일 링크·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status`·`git diff --check`를 확인했다. Python 제품 코드 변경이 없어 Python suite는 실행하지 않았다. 전체 `swift test`, 일반 debug 심볼/index 포함 재빌드와 기존 미해결 성능 시험은 이번142개로 대체하지 않는다.

 실제 Mac은 CUA 가용성1회 확인에서 잠금/자동 해제 실패였고, 반복 접근·우회는 하지 않았다. 실제 클릭/키보드/1280×800/큰 글씨/두 프로젝트 UI 및 새 정적 렌더는 미검증이다.

P5 전체·P3/P4 전체·actual gate는 미완료다. 다음은 P6 통합 후보 검토/보완·명시 합성 반영/E2E, P7 회고/보관·사람 측정, P8 성과/export다. 실제 사용자 checkout 반영·모델/추가 개인 전송·비용/외부 서비스·기기/계정·게시 경계를 유지한다. 부모 종료 시험이 다루지 않은 crash 위치/전원 손실 내구성·부분 준비물 복구 UX는 별도다.

## 32. P6-A 후보 diff·검증 근거와 등록 대상 조회 (2026-12-07)

### 구현 범위

- 새 `WorkflowIntegration.preview`는 원래 review dispatch/preparation/원문 source snapshot, 현재 producer 근거와 후보, 원래 사람 결정의 기록/단계 반영을 대조한다. 파일 범위는 기존 명시 파일 export와 planning scope export를 각각 재사용한다. failed validation도 원래 exit/outcome/stdout/stderr로 제공하며 재검증·provider 제출은 하지 않는다.
- `WorkflowArtifacts.integrationTarget`은 기존 Git 공통 lease와 repository 검사를 재사용한다. 등록 checkout/ref/expected OID/index tree·directory identity·registration/index digest를 함께 고정한다. target branch가 다른 checkout에도 열려 있거나 dirty/ignored 파일·HEAD 이동·sparse/filter·skip-worktree/assume-unchanged이면 거절한다. 조회 중 index refresh/write-tree를 실행하지 않으며 실제 Workspace 시험에서 HEAD/index 원문 bytes/worktree 보존을 확인했다.
- `WorkflowChangesView`를 기존 후보 검토 결정 화면에 연결했다. 명시 `후보 diff·검증 근거 열기`에서 전체 diff, 변경 전후 파일, 등록 검증 명령, exit/timeout/종료 확인/출력 생략/로그를 펼친다. `로컬 반영 전`과 E2E 미실행을 표시한다. 조회가 무겁기 때문에 주기 관측이나 전체 inspect에 추가하지 않았다.
- AppModel은 원래 선택/dispatch에 묶인 조회만 게시하고 중복 조회를 막는다. 프로젝트 전환 뒤 늦은 결과/오류를 버리고 조회 중 Quit을 보류한다. 상세·revision이 바뀌면 이전 preview를 제거한다. 이 preview는 durable merge intent나 반영 승인이 아니다.

### 실제 실행 기록

Git 제외 `.build/workflow-mvp-p6a-20261207/`에 로그와 보존 근거가 있다. 모든 Swift 테스트 실행은 디스크 제약 때문에 `--disable-index-store -Xswiftc -gnone`을 사용했다. Package/CI/제품 timeout/전역 동시 설정 변경이나 기존 파일 삭제는 없다.

- `red-preview.log`: Swift cache 쓰기 제한으로 manifest compile 이전 실패. 허용된 합성 build 권한의 `red-preview-build.log`는 실제 새1개/13.799초/exit1이며 아직 구현하지 않은 preview의 `incomplete`를 확인했다. 이전 source 시험의 nonthrowing-try 경고40행이 포함됐다.
- `green-preview.log`: 후보 근거 조회의 새2개/46.865초/exit0. 두 번째 시험은 dirty·HEAD 이동·retry·중복 checkout·skip-worktree·assume-unchanged·filter의7표본이다. 경고6행은 기존 `WorkflowOrchestrationTests`의 nonthrowing-try다.
- `red-changes-model.log`: 새 화면 모델1개/0.007초/exit1. 조회가 호출되지 않고 오류가 표시되지 않는2단언 실패를 재현했다. `green-ui.log`는17개/50.994초/exit0으로 화면 모델2개와 기존 관측/Workspace를 결합했다. 두 로그는 각각 경고30행이며, 기존 시험의 nonthrowing-try와 새 시험의 불필요한 await3곳(진단 행 반복)이 포함됐다. 새 await3곳은 최종 시험 소스에서 제거했다.
- `final-regression.log`: 제품 최종 source의45개/137.196초/exit0·실패/skip0·warning0. 이후 제품 source는 변경하지 않았고 새 시험의 불필요한 await3곳만 제거했다. 새 정상 시험은 실제 Workspace API와 종료 후 거절을 사용한다. 실패 검증 표시1개 및 sparse/detached를 더한9표본과 기존 후보/검토 검증을 포함한다.
- `final-clean-regression.log`: 불필요한 await를 제거한 최종 제품/test source의 **45 tests/136.563초/exit0·실패/skip0·warning0**. 이 실행 이후 제품/test source는 수정하지 않았다. 대상 변경 거절 시험은9표본이며, 새 Runtime3개·Desktop2개를 포함한다.
- 실행 로그가 한동안 갱신되지 않아 PID가 일치하는 테스트 프로세스의1초 stack을 읽었다(`regression-sample.txt`, `sample-command.log`). 기존 `WorkflowCandidateReviewValidationTests → assessCurrentReview/validateReview/makeReview → WorkflowArtifacts → Git`과 retry/관측 경로가 진행 중이었다. 프로세스를 종료하거나 제한을 늘리지 않았고 해당 실행은137.196초에 정상 종료했다. 원인 확정·교착 해결·성능 gate 통과의 근거가 아니다.

관련 회귀 명령:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowIntegrationTests|WorkflowChangesTests|WorkflowProgressTests|WorkflowWorkspaceTests|WorkflowReviewDecisionTests|WorkflowCandidateBridgeTests|WorkflowCandidateReviewValidationTests|WorkflowArtifactTests'
```

- `bash scripts/build-macos.sh`: 기본 release3제품과 앱/helper ad-hoc·strict 서명 검증 exit0·warning0(`release.log`). 앱67.69초/service1.38초/launcher0.07초다. debug용 축소 옵션을 사용하지 않았다. 빌드 직전 여유289MiB, 완료 후340MiB였고 기존 빌드/진단 자료를 삭제하지 않았다.
- 시작520개 중 변경 source4·문서6 외 일반 파일495개 hash·심볼릭 링크15개를 보존했다. 신규 source2/test2를 포함한 최종524개이며 실제 최종 검사 수치는 `preservation.json`/`final-files.json`을 따른다. 새 source는 `WorkflowIntegration.swift`, `WorkflowChangesView.swift`, 새 시험은 `WorkflowIntegrationTests.swift`, `WorkflowChangesTests.swift`다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지했다. 허용 밖 변경/삭제0개다.
- 변경 문서의 로컬 파일 링크·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status`·`git diff --check`를 확인했다. Python 제품 변경은 없다.

### 남은 실행과 gate

**P6 전체·후보 보완 실행·반영 승인/CAS·두 tree 갱신·복구·반영 후 E2E는 미완료**다. 계획의 `workflowIntegrationFreezesReviewedCandidate` 이름을 사용한 이번 시험은 읽기 전용 preview 결합만 검증하며 실제 반영의 gate를 통과시킨 것이 아니다. P7 회고/보관·사람 측정과 P8 성과/export도 남는다.

다음은 설계 §7.2를 구현한다. 현재 `WorkflowArtifacts.validateRepository/openSynthetic`와 planning scope 복원은 원래 base HEAD를 요구하고, `WorkflowValidationRunner`도 실행 후 원래 artifacts를 다시 검증한다. 이를 전역 완화하지 말고 원래 명시 승인·candidate/ref/expected/review·명령/자식 identity·반영 checkpoint에 묶인 별도 관측/복원 경계로 연결한다. CAS 성공 뒤 파일 갱신 실패를 미반영으로 바꾸지 않고, 동일 index/worktree 원상태 증명과 새 사람 승인 없이는 복구 쓰기를 하지 않는다. 보완은 현재 일반 retry와 구분해 직전 artifact 입력의 새 attempt/후보·재검증/재검토로 연결한다.

Mac 잠금은 이전 인계의 제한으로 유지했고 이번에는 CUA를 다시 시도하지 않았다. 실제 클릭/키보드/1280×800/큰 글씨 및 새 정적 렌더는 미검증이다. 전체 `swift test`·일반 debug 심볼/index 포함 검증은 실행하지 않았다. Python 제품 코드 변경이 없어 Python suite도 실행하지 않았다. 기존 P3-O/P3-L 실패·성능 및 P5-B diamond 지연을 이번 통과로 닫지 않는다. 실제 사용자 checkout/모델/추가 개인 전송·비용/외부 서비스/기기·계정/게시 경계를 유지한다.

## 33. P6-B 명시 합성 반영·소유 Git 자식·중단 복구 (2026-12-07)

### 구현 범위

- `WorkflowIntegration.apply`는 화면의 후보/대상/검토/사람 결정/검증을 다시 대조하고 별도 `WorkflowMergeIntent`를 보존한다. 원래 dispatch·candidate/ref/expected/index digest·review 결정과 launcher/실제 Git identity·hash를 묶는다. 조회 snapshot 자체를 승인으로 재사용하지 않는다.
- 공통 Git lease 안에서 고정 argv의 CAS `update-ref`와 두 tree `read-tree -m -u`를 별도 명령으로 기록한다. 명령 intent→READY 자식 identity→GO 요청→종료/exit/timeout/출력을 보존한다. 부모 종료·취소·기록 누락은 상태 관측으로 돌리고 자동 reset/reapply/revert하지 않는다. 원래 index bytes와 commit의 파일 bytes/mode를 대조하며 stat cache만으로 원상태를 확정하지 않는다.
- `OwnedProcess.prepareWorkflowGit`는 기존 등록 launcher를 사용한다. `/usr/bin/git`은 이 Mac에서 hard link78개의 shim이라 단일 링크 실행 파일 검사를 통과하지 않았다. 해당 검사를 완화하지 않고 격리된 `git --exec-path`가 가리키는 실제 Git 실행 파일을 찾아 승인에 고정한다. 일반 provider 실행·C manifest 검사는 유지한다.
- `WorkflowArtifacts.openIntegration`은 기존 intent·registration·review 근거에 묶인 별도 관측 복원이다. 원래 open/prepare/finalize/validation의 base HEAD 검사는 유지한다. planning 복원은 원래 configuration scope와 원래 base를 대조한다. 반영 후 상세에서 이미 완료된 후보를 원래 base로 재구성하던 경계를 분리하여 검토/복구 행을 보존한다. 새 쓰기는 여전히 원래 현재성/기한을 검사한다.
- Workspace/AppModel/ChangesView에 정확한 후보의 명시 반영과 관측 전용 재조회, `브랜치만 반영됨 · 파일 갱신 필요 · 이 상태로 커밋하지 마세요` 및 새 이유/승인에 의한 파일 갱신을 연결했다. 기존 진행 중 후속 처리가 끝난 뒤 반영하며, 반영 intent가 생긴 작업은 기존 후속 실행 루프에서 제외한다. 프로젝트 전환 뒤 늦은 결과·오류를 버리고 요청 중 종료를 보류한다. E2E는 미실행으로 표시한다.

### 조사·검증 기록

Git 제외 `.build/workflow-mvp-p6b-20261207/`가 근거다. 모든 Swift 테스트는 디스크 제약을 고려해 실행에만 `--disable-index-store -Xswiftc -gnone`을 사용했다. Package/CI/제품 timeout/전역 동시 설정을 변경하지 않았고 기존 빌드·진단 파일을 삭제하지 않았다.

- `red-merge.log`: 캐시 쓰기 권한으로 manifest 단계 실패. 허용된 합성 테스트 실행의 `red-merge-build.log`는 새1개/30.502초/exit1이며 아직 구현하지 않은 반영의 `incomplete`를 확인했다.
- `green-merge.log`·`green-merge-2.log`: Swift async autoclosure/Sendable 컴파일 진단을 수정했다. `green-merge-ui.log`의5개/44.248초/exit1은 Git shim의 hard link를 launcher가 거절해 `storageBlocked`가 발생했으며 대상은 미반영 상태였다.
- `green-resolved-git.log`: 실제 Git identity를 고정한 뒤6개/59.863초/exit0. 정상 반영, CAS 뒤 중단과 명시 파일 복구, 승인 전/dirty/이동 대상 거절, CAS 뒤 외부 ref·파일과 index lock 보존을 포함한다. 이 실행은 후속 상세 복원 수정 전 근거다.
- `crash-merge.log`: 실제 부모 SIGKILL6경계(intent/childPrepared/beforeGO/afterGO/afterCAS/afterFiles)의1개/233.616초/exit0. 최종 시험에는 지정 checkpoint 도달 marker와 출력 비생략 검사도 추가했다.
- `combined-regression.log`: 확장45개/306.566초/exit1·2 issues. 새 계획 작업의 반영 후 상세 검토 행 누락과 기존 `workflowOwnedExecutionFinalizesAndStartsReviewedSuccessorOnce(.running)`의15초 대기 실패가 있었다. 새 상세 결함은 원래 base를 요구하는 후보 복구 조회 때문에 발생하여 별도 intent 역사 조회로 수정했다. 기존 진행 실패는 별도 대조하며 이 수정으로 해결했다고 보지 않는다. 이 실행의 불필요한 try 경고1곳은 최종 소스에서 제거했다.
- `focused-final.log`: 상세 수정 전 집중19개/72.943초/exit1·2 issues. 완료 반영의 검토 행 누락과, 부분 반영 시도에서 후속 처리 경합으로 intent 이전에 거절된 상태를 구분했다. Workspace가 진행 중 후속 처리의 종료를 기다리고 반영 intent 작업을 기존 후속 루프에서 제외하도록 수정했다.
- `combined-sample.txt`/`sample-command.log`: 결합 실행 출력 지연 때 해당 테스트 PID의1초 stack을 보존했다. 샘플은 main run loop와 idle worker를 보였으며 특정 교착 원인·성능 해결 근거가 아니다. 해당 실행은306.566초에 종료됐다.

- `final-regression.log`:20개/266.283초/exit1·2 issues. 검토 행은 복원됐지만 원래 base에 묶인 완료 producer의 복구 조회가 상세 오류로 남았다. intent가 가리키는 원래 completion digest/result를 모두 대조한 producer만 역사 조회로 분리했다.
- `progression-isolated.log`: 기존 결합15초 실패 시험을 동일 제한으로 단독 대조해1개(3모드)/97.049초/exit0·warning0. 결합 지연 해결·성능 gate 통과로 해석하지 않는다. 동시 부하/진행 루프 영향은 미확정이며 새 변경과 무관하다고 단정하지 않는다.
- `final-clean-regression.log`: 제품 최종 소스의 **23 tests/295.029초/exit0·실패/skip0·warning0**. 계획 입력→실행/검토→명시 반영→완료/부분 반영 재시작→사람 승인 파일 갱신, 기존 검토 행/완료 근거 복원, 미확인 자식 차단, hook 차단, tracked/untracked 사용자 bytes에 대한 두 tree 명령 자체의 거절과 원래 index bytes 보존을 포함한다. 이후 제품 소스는 변경하지 않았고 부모 종료 시험만6→13경계로 확장했다.

- `final-crash-all-boundaries.log`: 최종 시험 소스의 **1 test/509.565초/exit0·실패/skip0·warning0**. 실제 부모 SIGKILL을 intent 저장과 CAS/파일 갱신 각각의 명령 저장·자식 준비·GO 전/후·결과 저장, CAS 후·파일 갱신 후의13경계에서 수행했다. 지정 경계 도달 marker와 출력 비생략을 확인하고, 재시작 조회의 무변경·미확인 자식 차단·가능한 부분 반영의 별도 사람 승인 복구를 검증했다. 제품 소스는 위23개 통과 시점과 같고 최종 source/test14개 hash도 그대로다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowMergeTests|WorkflowMergeCrashTests|WorkflowIntegrationTests|WorkflowChangesTests|WorkflowPlanningWorkspaceTests|RegisteredManifestTests|RegisteredProcessTests'
swift test --disable-index-store -Xswiftc -gnone --filter WorkflowMergeCrashTests
bash scripts/build-macos.sh
```

- `release.log`: 기본 release3제품과 앱/helper ad-hoc·strict 서명 검증 **exit0·warning0**. 앱71.44초/service3.05초/launcher0.07초다. SwiftPM은 동일 `.build`의 시험과 빌드를 잠금으로 순차 처리했다. debug용 축소 옵션은 release에 사용하지 않았다. 완료 후 여유 공간은 약880MiB였으며 기존 빌드·진단 자료를 삭제하지 않았다.
- 시작524개 중 변경 source10·기존 test1·문서6 외 일반 파일492개 hash·심볼릭 링크15개를 보존했다. 신규 source1/test2를 포함한 최종527개이며 허용 밖 변경/삭제0개다. 신규 파일은 `WorkflowMerge.swift`, `WorkflowMergeTests.swift`, `WorkflowMergeCrashTests.swift`다. `baseline.json`·`preservation.json`·`final-files.json`이 근거이며 HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 보존했다.
- 변경 문서의 로컬 링크·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status`·`git diff --check`를 확인했다. Python 제품 변경이 없어 Python suite는 실행하지 않았다. 일반 debug/전체 Swift suite 통과나 P6 전체 gate를 뜻하지 않는다.

### 남은 실행과 gate

**P6 전체·반영 후 E2E·후보 보완·P7/P8은 미완료**다. E2E는 정확한 반영 commit의 전용 검증 worktree에서 고정 등록 명령을 실행하고 등록 checkout 전후 불변·별도 결과/로그를 보존해야 한다. 현재 `WorkflowValidationRunner`의 실행 후 원래 base 대조를 전역 완화하거나 기존 후보 검증을 E2E 결과로 사용하지 않는다. worktree 준비 Git 명령도 자식 identity/GO/종료/중단 근거가 필요하다.

미반영 intent의 명시 취소/새 승인, 종료 미확인 또는 원래 기한이 지난 복구의 추가 UX도 남는다. 현재는 상태를 보존하고 쓰기를 차단한다. 후보 보완은 직전 artifact를 입력으로 하는 새 attempt/후보·재검증·재검토로 구성하며 일반 `retryStep`으로 대체하지 않는다. 이어 P7 회고/보관·사람 측정, P8 성과/export를 진행한다.

Mac 잠금은 이전 인계의 제한으로 유지하며 접근을 반복하지 않았다. 실제 클릭/키보드/큰 글씨·새 정적 렌더, 일반 debug/전체 suite는 미검증이다. 기존 P3-O/P3-L·성능 및 P5-B diamond 지연은 유지한다. 실제 사용자 checkout/모델/개인 원문 전송·비용/외부 서비스/기기·계정/게시 경계를 유지한다.

## 34. P6-C 정확한 반영 commit의 전용 E2E 실행 (2026-12-07)

### 구현 범위

- 합성 등록에 optional `e2eCommand`를 추가했다. 기존 단계/candidate 검증과 다른 ID의 별도 명령이며, executable identity/hash·argv·cwd·환경·timeout을 runner 등록 및 planning configuration scope에 고정한다. 기존 등록에 필드가 없으면 **E2E 미설정**이고 후보 검증 통과를 E2E로 승격하지 않는다. 승인 이후 설정을 바꾸어 기존 권한을 재사용하지 않는다.
- `WorkflowE2E.swift`는 정확한 merge intent·원래 merge journal digest·runner 등록·반영 checkout의 index digest/파일 권한을 불변 E2E intent에 묶는다. Artifact/common Git lease 안에서 새 private 디렉터리 identity를 저장하고, 고정 Git `worktree add --detach <전용 경로> <candidate OID>` 뒤 별도 등록 E2E 명령을 실행한다. 준비 디렉터리 교체/파일 삽입·HEAD/index/file/config 이동·실행 파일 교체를 GO 전에 대조한다.
- 준비 Git와 검증 명령 각각의 command intent→READY child identity→GO 요청→exit/timeout/취소/출력/종료 확인을 보존한다. 중단 기록은 관측만 하며 같은 intent를 자동 재전송하지 않는다. 미확인 E2E는 같은 runner의 code/candidate/E2E 새 실행도 막는다. 전용 worktree와 결과를 자동 삭제하지 않는다. 원래 artifact/open/prepare/finalize/validation의 base HEAD 검사는 유지했다.
- 검증 cwd는 정확한 candidate의 detached 전용 worktree다. 등록 checkout은 실행 전후 commit/ref·raw index·파일 bytes/mode를 다시 대조한다. 검증 worktree의 HEAD·index·tracked bytes도 대조한다. Git hook/fsmonitor/외부 설정 차단 정책과 실제 Git binary identity/hash·일반 launcher 검사는 유지한다. worktree가 OS 보안 격리라는 의미는 아니다.
- 실행 중 원래 dispatch의 현재성·기한을 검사하고 최종 결과 저장 전 승인 근거를 다시 검사한다. exit 0 뒤 현재성이 없어져도 통과하지 않는다. 반영과 E2E의 미설정/미실행/미확인/통과/실패/시간 초과/취소를 분리한다. E2E 실패는 기존 반영을 자동 reset/reapply/revert하지 않는다.
- Workspace/AppModel/ChangesView에 별도 등록 명령 확인→전용 worktree E2E 실행→결과/준비·검증 로그와 checkout 보존 확인→재시작 조회를 연결했다. 중복 실행과 선택 변경 뒤 늦은 응답을 차단하며, Workspace 종료는 E2E 취소/종료 결과를 기다린 뒤 store를 닫는다. native UI 조작은 검증하지 않았다.

### 조사·검증 기록

Git 제외 `.build/workflow-mvp-p6c-20261207/`가 근거다. Swift tests에만 `--disable-index-store -Xswiftc -gnone`을 사용했다. Package/CI/제품 timeout/전역 동시 설정을 변경하지 않았다.

- `red.log`: SwiftPM 사용자 캐시 쓰기 권한 때문에 manifest 단계 실패. `red-build.log`: 실행 권한 확보 후 1 test(3모드)/43.476초/exit1로 미구현 E2E의 `incomplete`를 확인했다. 초기 전면 테스트 재컴파일에는 기존 unrelated unused-try 경고가 있었으며 최종 로그와 구분한다.
- `green.log`/`green-2.log`: async autoclosure 및 누락된 try 컴파일 오류. `diagnostic.log`: SwiftUI 조건부 ShapeStyle 타입 오류. 해당 코드를 수정했다.
- `green-3.log`/`diagnostic-2.log`: 생성 전후 worktree URL의 디렉터리 표기가 달라 GO 전 기록 대조에서 `invalidBinding`으로 거절됐다. `isDirectory: true`로 고정했다. `green-url.log`의 남은 1 issue는 timeout이 출력 전 발생할 수 있는데 시험이 출력을 요구한 문제였다. 상태·종료/timeout 검사는 유지하고 이 기대만 수정했다.
- `expanded.log`: 관련 6 tests/84.917초/exit0. 정상/실패/timeout·외부 ref/file/index/worktree/executable 변화·후보 검증을 E2E로 오인하지 않는 경계·기존 화면 모델 회귀를 확인했다.
- `red-directory-workspace.log`: 준비 디렉터리를 같은 경로의 다른 inode로 바꿔도 실행되는 결함을 재현했다. Workspace의 계획→실행/검토→반영→재시작→별도 E2E→재시작 조회는 통과했다. 디렉터리 identity와 빈 상태를 GO 전 검사하도록 수정한 `green-directory-ui.log`는 7 tests/43.139초/exit0이다.
- `final-related.log`: 38 tests/127.822초/exit0. 기존 code/candidate runner·등록 manifest·후보 조회·E2E 및 화면 모델을 포함한다. 이후 현재성/취소 보완 전 결과이므로 최종 소스의 전체 근거로 사용하지 않는다.
- `red-stale-workspace.log`: exit 0 직후 원래 attempt가 무효화됐는데 통과하던 결함을 재현했다. Workspace 정상/실행 중 close 취소의 두 모드는 통과했다. `red-intent-cancel.log`는 intent 직후 취소를 실패로 표시하는 결함을 1 test/41.247초/exit1로 재현했다. 실행 중/최종 승인 재검사와 독립 취소 기록으로 수정했다.

- `final-clean-related.log`: 현재성/취소 보완 후 40 tests/138.151초/exit0. 이후 공유 runner 슬롯 검사 보완 전 결과다.
- `red-slot-workspace.log`: 미완료 E2E 뒤 외부 도구가 target을 원래 base로 돌리면 일반 code validation이 실행되던 결함을 재현했다. Workspace의 정상/close 취소 두 모드는 통과했다. E2E intent와 journal을 확인해 같은 runner의 모든 새 검증 종류를 차단하도록 수정했다. 시험의 불필요한 try 경고 1곳도 제거했다.

- `final-slot-related.log`: 제품 최종 소스의 **41 tests/143.113초/exit0·실패/skip0**. 기존 `WorkflowOrchestrationTests.swift:311`의 unused-try 1곳이 진단3회(문맥 포함6줄) 출력됐으며 해당 파일을 변경하지 않았다. 이전 중간 집계와 구분한다. 성공/실패/timeout/출력 생략·hook 차단·외부 변경/승인 무효화·준비 디렉터리 교체·intent 직후 취소·미확인 E2E 공유 슬롯·UI 늦은 응답/중복/조회 실패와 기존 code/candidate runner 및 등록 manifest를 포함한다.
- `final-workspace.log`: 최종 소스의 **1 test(정상/close 취소 2모드)/58.606초/exit0·실패/skip0·warning0**. 계획/검토→승인 실행→후보 검토→반영→재시작→별도 E2E/종료 중 취소→재시작 원래 결과 조회를 확인했다. 기존 provider 명령은 추가 제출하지 않는다.
- `final-crash.log`: 최종 소스/시험의 **1 test/149.034초/exit0·실패/skip0·warning0**. intent 저장, 준비 Git 및 검증 각각의 commandSaved/childPrepared/beforeGO/afterGO/resultSaved, worktreeReady/beforeResult/finished의 실제 부모 SIGKILL14경계를 검증했다. 지정 경계 marker·child 출력 비생략·재시작 조회 무변경·같은 실행 재전송 차단·원래 checkout HEAD/index/파일 보존을 확인했다. 14개 관측 marker가 모두 로그에 있다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'workflowE2EFailureRemainsMergedFailure|workflowE2EExternalChangesNeverPassOrOverwrite|workflowE2EMissingConfigurationNeverUsesCandidateValidation|workflowE2EPreparationPinsDirectoryBeforeGO|workflowE2EStaleAuthorityCannotPassAfterExitZero|workflowE2ECancellationAfterIntentKeepsDistinctEvidence|workflowE2EUnknownRunBlocksOtherValidationKinds|WorkflowChangesTests|WorkflowIntegrationTests|WorkflowValidationTests|WorkflowCandidateValidationTests|RegisteredManifestTests'
swift test --disable-index-store -Xswiftc -gnone --filter workflowE2EPlanningWorkspaceRestoresAndRunsSeparateCommand
swift test --disable-index-store -Xswiftc -gnone --filter WorkflowE2ECrashTests
bash scripts/build-macos.sh
```

실제 최종 실행은 위 명령처럼 `final-slot-related.log`의41개, Workspace, 부모 종료를 순차 분리했다. 전체 결합·성능 gate를 통과했다고 해석하지 않는다. 최종 source/test11개는 `final-source-freeze.json`으로 고정했다.

- `release.log`: 기본 release **3제품/앱 및 helper strict 서명 검증 exit0·warning0**. 앱73.06초/service1.36초/launcher0.07초다. debug 시험 축소 옵션을 release에는 사용하지 않았다. 완료 후 디스크 여유는 약868MiB였으며 기존 빌드/진단 파일을 삭제하지 않았다.
- 시작527개 중 source7·기존 test1·문서6 외 일반 파일498개 hash와 심볼릭 링크15개를 보존했다. 신규 source1/test2를 포함한 최종530개이며 허용 밖 변경/삭제0개다. `baseline.json`·`preservation.json`·`final-files.json`과 source/test11개 `final-source-freeze.json`이 근거다. HEAD `b042386`/branch `feat/codex-collection-probe` 및 기존 미커밋을 보존했다.
- 문서6개 로컬 링크·맥락 스크립트 구문/상태와 `git diff --check`를 확인했다. Python 제품 변경이 없어 Python suite는 실행하지 않았다. 일반 debug/전체 Swift suite 및 native UI 통과를 뜻하지 않는다. 여러 구현/회귀/최종 검증을 마친 작업 경계에서 같은 프로젝트 local/xhigh 새 채팅에 핵심 문서만 인계하며 원 채팅은 최종 보존 뒤 편집을 멈춘다. 정확한 컨텍스트 사용률은 조회하지 않았다.

### 남은 실행과 gate

**P6 전체·후보 보완·P7/P8은 미완료**다. 다음은 명시 선택한 직전 artifact 입력의 새 attempt·새 후보·재검증/검토와 실패 근거에 묶인 후속 초안 중복 방지다. 일반 retry를 보완 입력 선택으로 쓰지 않는다. 미반영 intent 취소/새 승인, E2E/merge 미확인 또는 기한 경과의 사람 확인 복구, 반영/E2E 이후 전체 진행 상태와 재개 UX도 남는다.

Mac 잠금 접근을 반복하지 않았다. 실제 클릭/키보드/큰 글씨·새 정적 렌더, 일반 debug/전체 Swift suite와 Python suite는 이번 결과에 포함하지 않는다. 기존 P3-O/P3-L·성능과 P5-B diamond 지연을 해결로 표시하지 않는다. 실제 checkout/모델/개인 원문 전송·비용/외부 서비스/기기·계정/게시 경계를 유지한다.


## 35. P6-D 명시 artifact 보완·재시작·새 후보 검토 (2026-12-07)

### 구현 범위

- `WorkflowRefinement.swift`가 표시한 후보·diff·검토/결정·검증·target을 재조회하고 현재 성공 코드 artifact 하나와 보완 지시를 선택한다. 반영 intent·기한/현재성 상실·미종료/미확인 제공자·영향받는 단계의 시도 한도 초과는 거절한다. 기존 base HEAD 검사를 완화하지 않는다.
- 같은 artifact/common Git lease와 store CAS 안에서 선택 이력·후손/기존 검토 무효화·명시 재시도 허용·일시정지를 함께 기록한다. 사용자의 재개 전에는 새 실행을 예약하지 않는다. 보완 지시/직전 artifact reference/원래 dependency IDs/review attempt·digest는 새 예약과 ContextPacket에 묶인다.
- 새 worktree의 입력 commit은 선택한 artifact commit이고, 최종 결과는 이를 parent로 가진 새 immutable artifact다. 원래 dependency 목록은 계속 대조한다. 같은 단계의 과거 artifact는 명시 보완 계보로만 통과하며, 분기된 이력·오래된 후손과 새 조상을 섞는 입력은 거절한다. 이전 artifact/검증/검토/사용량을 보존한다.
- 선택 필드는 optional이고 기존 nil 인코딩을 유지한다. SQL/schema migration·Package/CI/전역 동시 설정은 바꾸지 않았다. 기존 일반 retry는 원래 입력을 재시도하며 직전 출력 선택으로 바뀌지 않는다.
- Workspace/AppModel/ChangesView/ProgressView에 artifact 선택·지시 입력→확정/일시정지→저장 이력/이전 결과 표시→명시 재개→새 검증/검토를 연결했다. 재시작은 선택을 복원하고 자동 제출하지 않는다. 중복/늦은 UI 응답을 차단하고 close는 보완 task를 취소·대기한다.
- 변경 요청으로 실패한 review가 같은 후보를 자동 재검토하던 스케줄러 경로를 차단했다. 새 보완이나 명시 retry가 있어야 재예약되며 최초+정책상 최대2회 제한은 유지한다. 현재 후보 gate의 모든 제공자가 종료됐을 때만 보완을 받으므로 미확인 실행을 무효화만 하고 슬롯을 반환하지 않는다.

### 실제 실행과 검증

Git 제외 `.build/workflow-mvp-p6d-20261207/`에 로그를 보존했다. Swift tests에만 `--disable-index-store -Xswiftc -gnone`을 사용했다. 첫 실행은 SwiftPM 사용자 캐시 쓰기 권한 때문에 manifest에서 실패했고 실행 권한을 확보한 뒤 검증했다. auto-review 거절은 없었다.

- `red-build.log`: 보완 미구현 stub에서 1 test/18.984초/exit1, `invalidTransition`을 확인했다. `green.log`의 node attemptID 컴파일 오류를 reference 경로로 수정했다. `green-2.log`의 `invalidBinding`은 fixture가 아직 존재하지 않는 b.txt를 export하도록 요구한 문제였다. 기존 export 검사를 유지하고 fixture의 보완 모드가 같은 a.txt를 쓰도록 수정했다. `green-3.log`: 1 test/37.508초/exit0.
- `red-ui.log`: 보완 메서드 미구현으로 호출0을 확인했다. `red-workspace.log`의 시작 지연은 테스트에서 새 worktree 실행 파일 권한을 주지 않은 구성 문제였고, 기존 `OwnerFixtureExecution`의 원본 identity/hash 대조 뒤 정확한 복사본만 허용하는 패턴을 재사용했다. 내부 open 경로에 기존 runtime decorator를 전달하며 public open/default 실행은 그대로다. `red-workspace-2.log`의 일시적인 관측 conflict는 기존 조건 대기 방식으로 다뤘다. `red-workspace-green-ui.log`에서 Workspace 미구현 `invalidTransition`과 화면 모델 통과를 각각 확인했다.
- `green-workspace-ui.log`: 8 tests/75.380초/exit0. 보완 선택→재개방→명시 재개→새 후보 검토와 기존 E2E/변경 조회 화면 모델을 확인했다. 최종 review 재예약 수정 전 중간 기록이다.
- `red-review-retry.log`: 사람 변경 요청/실패 review가 같은 후보로 자동 예약 가능했던 결함을 결정적 회귀로 재현했다. `readySteps`에서 review 실패의 자동 반복을 제거했다.
- `related.log`: **59 tests/49.703초/exit0·실패/skip0·warning0**. 보완 입력/새 artifact/새 후보 검증·중복/외래/빈·과대·NUL 지시/취소·stale review 거절, legacy nil round-trip, 오래된 후손과 새 조상 혼합 차단, 기존 graph/scheduler/store/Git artifact/화면 모델을 포함한다.
- `final-workspace.log`: **1 test/83.125초/exit0·실패/skip0·warning0**. 실제 Workspace의 계획→구현/검토→변경 요청→선택 확정→close/reopen→자동 제출 없음→명시 재개→새 artifact/후보 검증/새 검토 승인, 원래 HEAD/raw index/clean 파일 유지와 중복 차단을 확인했다.

- `final-boundaries.log`: **36 tests/73.069초/exit0·실패/skip0·warning0**. 기존 artifact bridge의 입력/GO/기한/결과 귀속, 검토 결정의 외래·위조·취소·검증 실패·사람 이견, 반영 target의 dirty/ref 이동/다른 checkout/지원하지 않는 설정, 기존 retry·복구를 확인했다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowRefinementTests|WorkflowGraphTests|WorkflowSchedulerTests|WorkflowStoreTests|WorkflowArtifactTests|WorkflowChangesTests'
swift test --disable-index-store -Xswiftc -gnone --filter WorkflowRefinementWorkspaceTests
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowArtifactBridgeTests|WorkflowReviewDecisionTests|WorkflowIntegrationTests|WorkflowRecoveryTests'
bash scripts/build-macos.sh
```

위 시험들은 순차 실행한 별도 집합이다. 전체 Swift suite나 전체 결합 gate를 통과했다고 해석하지 않는다. 제품 소스와 시험16개 hash는 `final-source-freeze.json`에 고정했다.

- `release.log`: 기본 release **3제품/앱·helper strict 서명 exit0·warning0**. 앱93.29초/service1.39초/launcher0.07초다. tests의 index/debug 심볼 축소 옵션을 release에는 사용하지 않았다. 완료 후 여유 공간은 약815MiB이며 기존 파일은 삭제하지 않았다.
- 시작530개 중 source9·기존 test4·문서6 외 **일반 파일496개 hash·심볼릭 링크15개를 보존**했다. 신규 source1/test2를 포함해 최종533개, 허용 밖 변경/삭제0개다. `baseline.json`·`preservation.json`·`final-files.json`·`final-source-freeze.json`이 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 보존했다.
- 문서6개의 로컬 링크, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`를 확인했다. Python 코드는 바꾸지 않아 Python suite를 실행하지 않았다. 새 development worktree·subagent·commit/push/PR/merge를 만들지 않았다.
- 여러 구현/실패 분석/검증이 누적된 경계에서 같은 프로젝트 local/xhigh 새 채팅에 핵심 문서와 남은 요청만 인계한다. 전체 대화 fork는 하지 않고 이 채팅은 최종 보존 후 편집을 멈춘다. 정확한 컨텍스트 사용률은 조회하지 않았다.


### 남은 범위

**P6 전체·P7/P8은 미완료**다. 다음은 실패 fingerprint와 원래 artifact에 묶인 후속 초안 중복 방지, 반영/E2E 이후 전체 상태·후속 재개, 미반영 intent 취소/새 승인과 미확인/기한 경과의 사람 확인 복구 UX다. 이후 P7 회고/보관·사람 측정, P8 성과/export를 이어간다. 조회 API 추가로 사용자 흐름을 대체하지 않는다.

native UI/키보드/큰 글씨·새 정적 렌더는 미검증이며 Mac 잠금 접근을 반복하지 않았다. 보완 자체의 실제 부모 SIGKILL 경계는 이번에 시험하지 않았다. 일반 debug/전체 Swift suite·Python suite 통과를 주장하지 않는다. 이전 P3-O/P3-L·성능·P5-B diamond 지연과 P6-B 결합15초 실패는 별도 미해결로 유지한다. 실제 모델/사용자 checkout 반영·추가 개인 원문 전송·비용·외부 서비스/기기/계정·게시 gate도 유지한다.

## 36. P6-E E2E 실패 후속 초안·불변 출처·중복 방지 (2026-12-07)

### 구현 범위와 사용자 흐름

- 실패/시간 초과 E2E에 `이 실패로 후속 초안 만들기`를 연결했다. 종료 및 등록 checkout 보존이 확인되어야 한다. Workspace가 표시한 snapshot을 원래 runner·merge·E2E intent/journal과 다시 대조한다. 성공/미실행/미설정/취소/미확인 종료와 외래/변경된 표시 근거는 새 초안을 만들지 않는다.
- `WorkflowFailureOrigin`은 원래 작업/계획/검토 attempt·merge·candidate·artifact 목록·E2E ID·전체 intent/journal digest·실패 fingerprint를 보존한다. fingerprint는 등록 명령과 결과 상태/exit/timeout/truncation/출력 hash/오류에 묶이며, deduplication key는 원래 작업·candidate·artifact 목록까지 포함한다. 같은 E2E ID의 다른 근거도 거절한다.
- `WorkflowRecord.failureOrigin`은 optional immutable 필드다. 기존 nil JSON과 호출의 기본값을 유지하고 SQL/schema migration·Package/CI·전역 동시 설정은 바꾸지 않았다. store 잠금 안에서 중복·source revision을 대조하고 기존 초안/생성 이벤트 트랜잭션으로 저장한다. 일반 `createWorkflow` 우회와 재개방의 중복/외래 source도 거절한다.
- 신규 초안은 현재 반영 상태와 clean target을 확인한 candidate 기준 새 planning scope를 가진다. 이미 저장된 초안은 이력을 다시 대조해 연다. 원래 workflow 기한/횟수·반영/E2E 결과를 갱신하거나 자동 revert/반영/E2E 재실행하지 않는다.
- 초안 자체는 모델을 호출하거나 구현을 제출하지 않는다. 기존 계획 화면에서 사용자가 `계획 작성·검토`를 시작하며, 실패 발췌·불변 출처가 필수 goal/ContextPacket 입력에 보존된다. 원인은 미확정으로 표시하며 원래 작업의 전체 E2E 로그로 돌아가는 동작을 제공한다. 긴 목표/실패 발췌는 접어서 계획 동작을 가리지 않는다.
- 화면의 중복 요청·선택 변경 후 늦은 응답을 차단한다. 저장 성공 뒤 목록 갱신이 실패하면 원래 실패 근거를 유지하고 오류를 표시한다. 같은 실패로 다시 요청하면 저장된 초안을 확인한다. Workspace는 진행/반영/E2E와 직렬화하고 await 뒤 close/cancellation을 확인한다. 새 실행 자식은 만들지 않는다.

### 선행 실패와 실제 검증

Git 제외 `.build/workflow-mvp-p6e-20261207/`에 로그를 보존했다. Swift tests에만 `--disable-index-store -Xswiftc -gnone`을 사용했다. 일반 debug/전체 Swift/Python suite 통과를 주장하지 않는다.

- 첫 `red-workspace.log`는 SwiftPM 사용자 캐시 쓰기 권한으로 manifest에서 실패했다. 필요한 권한으로 재실행했고 auto-review 거절은 없었다. `red-workspace-2.log`는 fixture의 원래 구현 실행 파일을 허용하지 않은 구성, `-3.log`는 실제 fixture에 없는 `a.txt`를 읽은 검사 문제였다. 기존 `OwnerFixtureExecution`의 원본/등록 복사본 identity·hash 검사 패턴과 실제 `src/result.txt` 보존 검사로 수정했다.
- `red-workspace-ui.log`의 actor property 접근 컴파일 오류를 수정했다. `red-workspace-ui-2.log`는 **2 tests/52.364초/exit1**이며 Workspace 미구현 `invalidTransition`과 화면 모델 전달0건을 확인한 실제 선행 회귀다.
- `green.log`: 중간 구현 **29 tests/56.110초/exit0**. 기존 unrelated unused-try warning 위치4곳(CodexSessionTests149, ParallelWorkspaceTests252, WorkflowOrchestrationTests311, WorkflowPlanningRuntimeTests49)이 재컴파일에서 출력됐다. 해당 파일은 수정하지 않았다.
- `boundaries.log`는 새 시험의 `#require` 내부 `try` 누락으로 컴파일 실패했다. 수정한 `boundaries-2.log`는48 tests 중 저장 후 화면 갱신 실패가 원래 근거를 버리는 회귀를 재현했다. `red-recovery.log`는 **2 tests/0.137초/exit1**이며 이 UI 문제와 일반 생성 경로 중복 우회를 함께 재현했다. 일반 생성/복원 검사와 UI 갱신 실패 처리로 수정했다.
- `related.log`: 최종 제품 소스 **48 tests/54.561초/exit0·실패/skip0·warning0**. 실제 E2E 통과/실패/timeout과 원래 candidate/artifact 귀속, 외래/바뀐 snapshot·미확인 종료 거절, 동시8요청의 단일 초안/이벤트, 저장 전/후 fault와 재개방, 일반 생성 우회 차단, stale source·legacy nil, 화면 정상/저장 결과 미확인/갱신 실패/중복/늦은 선택 및 기존 모델·계획 회귀를 포함한다.
- `final-workspace.log`: **2 tests/55.384초/exit0·실패/skip0·warning0**. 실제 Workspace의 계획→구현/검토→반영→E2E 실패→초안→중복 요청→close/reopen→같은 초안→명시 계획 생성/새 검토 대기를 확인했다. 원래 HEAD/raw index/`src/result.txt`와 반영/E2E 기록·제공자 명령2개를 보존했고, 새 계획 ContextPacket에도 failure fingerprint/candidate base가 유지됐다. 별도 parameter5개의 malformed/외래 source 음성 시험을 포함한다.
- `final-existing.log`: **13 tests/75.650초/exit0·실패/skip0·warning0**. 기존 후보 고정/검토·대상 변경 거절/실패 검증 보존, E2E 통과/실패/timeout/출력 생략, 계획 저장 fault, 진행 화면 관측/이벤트/늦은 응답을 확인했다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowFailureFollowUpTests|WorkflowStoreTests|WorkflowChangesTests|WorkflowModelTests|WorkflowPlanningServiceTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowFailureFollowUpWorkspaceTests|workflowFailureOriginRejectsMalformed'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowIntegrationTests|workflowE2EFailureRemainsMergedFailure|WorkflowPlanningPersistenceTests|WorkflowProgressTests'
bash scripts/build-macos.sh
```

위 시험은 순차 별도 집합이며 전체 결합/성능 gate가 아니다. 소스/시험16개는 `source-freeze.json` hash에 고정했고,48개 실행 뒤 제품 수정 없이 malformed 시험1개(5parameter)를 추가한 최종 시험을 별도로 실행했다.

- `release.log`: 기본 release **3제품/앱·helper strict 서명 exit0·warning0**. 앱91.78초/service1.41초/launcher0.07초이며 테스트의 index/debug 심볼 축소 옵션을 release에 쓰지 않았다. 완료 후 여유 공간은 약818MiB이고 기존 파일은 삭제하지 않았다.
- 시작533개 중 기존 source9·test3·문서6 외 **일반 파일500개 hash·심볼릭 링크15개를 보존**했다. 신규 source2/test2를 포함한 최종537개이며 허용 밖 변경/삭제0개, 소스/시험16개 hash 변경0개다. `baseline.json`·`source-freeze.json`·`preservation.json`·`final-files.json`이 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 보존했다.
- 문서6개의 로컬 링크, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`를 확인했다. Python/ctx 구현을 바꾸지 않아 Python suite는 실행하지 않았다. 실제 native UI는 시험하지 않았고 build/서명 성공으로 승격하지 않는다.


### 남은 범위와 인계

**P6 전체·P7/P8은 미완료**다. 다음은 반영/E2E 이후 전체 진행 상태·후속 재개, 미반영 intent 취소/새 승인과 미확인 자식 또는 기한 경과의 사람 확인 복구 UX다. 이어 P7 회고/보관·지침 개선·사람 측정, P8 성과/export를 계속한다. 조회 API만 늘려 실제 사용자 흐름을 대신하지 않는다.

이번 초안 저장 자체의 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더는 미검증이다. Mac 잠금에 접근을 반복하거나 우회하지 않았다. 이전 P3-O/P3-L 실패·성능·P5-B diamond 지연·P6-B 결합15초 실패는 별도 미해결로 유지한다. 실제 모델/사용자 checkout 반영·추가 원문 전송·비용·외부 서비스/기기/계정·게시 gate는 유지한다.

여러 구현/선행 실패/저장·재시작·기존 경계 검증이 누적된 작업 경계다. 최종 보존/문서 검사를 마친 뒤 같은 프로젝트 local/xhigh 새 채팅에 핵심 문서와 다음 요청만 인계하고 기존 채팅은 편집을 멈춘다. 정확한 컨텍스트 비율은 조회하지 않았으며 전체 대화 fork·새 개발 worktree·subagent·commit/push/PR/merge를 만들지 않는다.

## 37. P6-F 전체 진행 판정·명시 E2E·실패 후속 재개 (2026-12-07)

### 구현 범위와 사용자 흐름

- `WorkflowWorkspace.inspect`가 원래 반영 intent와 현재 대상 상태, 등록 E2E·명령/결과, 실패 출처에 맞는 저장된 후속 ID를 함께 조회한다. `WorkflowDeliveryProgress`는 저장하지 않는 관측값이다. 구현 aggregate/control·기한·시도 횟수·반영/E2E 결과와 JSON/SQL/schema를 변경하지 않는다. 명시 상세 조회에만 Git 대조를 추가했으며 주기 feed는 유지한다.
- 진행 화면 상단에 전체 진행 확인·결과·후속 동작을 제공한다. E2E 실행은 기존 별도 승인 경로, 실패 후속 열기는 P6-E의 원래 근거 재대조/중복 방지 경로를 사용한다. 저장된 후속 작업을 열고 기존 계획 작성·검토를 명시 시작할 수 있다. 원래 실패와 새 작업은 분리한다.
- 정확한 후보 반영과 E2E의 등록 명령·전용 worktree·두 명령의 GO/자식/종료/exit·checkout 보존이 확인되어야 `반영·E2E 완료`다. 미설정·미실행·미확인·실패·시간 초과·취소·브랜치만 반영·대상 변경을 구분한다. 조회 실패를 미반영/미실행으로 간주하지 않는다. 현재 checkout이 바뀌면 원래 E2E 통과 기록과 현재 반영 확인 필요 상태를 따로 보여준다.
- 화면은 구현 기록/control/원래 기한과 전체 결과·마지막 상세 대조 시각을 따로 표시한다. 요청 처리 중 표시와 중복 차단, 선택별 View 상태, 외래 근거와 늦은 응답 차단을 적용했다. 외부 변경을 주기적으로 Git 대조한다고 주장하지 않으며 명시 `전체 진행 확인`으로 다시 조회한다.
- 반영 intent가 있는 작업의 기존 pause/resume/stop이 이력을 바꾸지 못하도록 Workspace와 화면에서 차단한다. 반영 intent가 아직 미반영 상태여도 기존 구현 제어를 우회 복구로 쓰지 않는다. 해당 intent의 전용 취소/새 승인 및 미확인/기한 경과 복구는 후속이다. 일반 구현 실행 제어의 승인·기한 gate는 유지했다.

### 선행 실패와 실제 검증

Git 제외 `.build/workflow-mvp-p6f-20261207/`에 로그를 보존했다. Swift tests에만 `--disable-index-store -Xswiftc -gnone`을 사용했으며 Package/CI와 전역 동시 설정은 바꾸지 않았다.

- `red-ui.log`: 첫 기본 권한 실행은 SwiftPM/Clang 사용자 캐시 쓰기 제한으로 manifest에서 실패했다. 필요한 빌드 권한으로 재실행했으며 자동 승인 심사 거절은 없었다.
- `red-progress.log`: **2 tests/55.819초/exit1·7 issues**. 실제 Workspace가 반영/E2E/저장된 후속을 진행 상세에 전달하지 않는 문제와 화면 모델 전달 누락을 재현했다. `green-progress.log`의 중간 구현은20 tests/57.042초/exit0이다. 두 컴파일에서 기존 unrelated unused-try warning3위치(ParallelWorkspaceTests252, WorkflowOrchestrationTests311, WorkflowPlanningRuntimeTests49)가 각각44진단 출력됐다. 해당 기존 파일은 수정하지 않았다.
- `red-controls.log`: **2 tests/50.793초/exit1·3 issues**. 반영 후 기존 일시정지가 원래 aggregate/control을 바꾸는 것을 재현했다. Workspace의 반영 intent 존재 검사·제어 직렬화와 화면 차단으로 수정했다.
- `red-foreign.log`: **2 tests/0.008초/exit1·1 issue**. 다른 작업의 반영 근거가 상세 응답으로 들어오는 문제를 재현했고 workflow/project/merge/candidate 연결 검사를 추가했다.
- `red-incomplete.log`: **2 tests/50.431초/exit1·6 issues**. 명령/worktree가 빠진 성공2경우와 종료 미확인인 실패/timeout/취소3경우를 재현했다. 남은1건은 손상 journal을 예외로 기대한 시험 오류로, 기존 `integrationObservation` 계약의 `.unknown`을 검사하도록 고쳤다. intent 자체 손상의 조회 오류도 별도로 확인했다.
- `final-related.log`: **24 tests/62.536초/exit0·실패/skip0·warning0**. 실제 E2E 통과 근거와13가지 누락/변경 근거 거절, terminal3종의 종료 미확인 우선 처리, 모든 반영/E2E 상태 구분, 손상 journal/intent의 비파괴 조회, 반영 후 제어 거절과 원래 기록 보존을 확인했다. 실제 Workspace의 실패 후속 재시작/같은 초안/명시 새 계획 흐름과 화면 외래/오류/중복/늦은 응답도 포함한다.
- `final-existing.log`: **27 tests/53.692초/exit0·실패/skip0·warning0**. 기존 Workspace 검토/해제/누락 usage·부분 반영/완전 반영의 재시작 권한 복원과 화면 회귀를 확인했다.
- `final-controls.log`: **24 tests/99.523초/exit0·실패/skip0·warning0**. 최종 View 식별/처리 중 표시까지 컴파일한 소스에서 실행 중 stop/close, 후보 준비 중 pause 후 원래 미제출 검토 재개, running/paused/restored 모드의 후속 실행 및 화면 회귀를 확인했다. 이전 P6-B 결합15초 실패를 해결한 성능 gate로 해석하지 않는다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowDeliveryProgressTests|WorkflowChangesTests|WorkflowProgressTests|WorkflowFailureFollowUpWorkspaceTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowWorkspaceTests|workflowMergedPlanningWorkspaceRestoresOriginalAuthority|WorkflowChangesTests|WorkflowProgressTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'workflowOwnerStopAndCloseDrainActiveChildWithoutSuccessor|workflowPauseDuringCandidatePreparationRetainsUnsubmittedReview|workflowOwnedExecutionFinalizesAndStartsReviewedSuccessorOnce|WorkflowChangesTests|WorkflowProgressTests'
bash scripts/build-macos.sh
```

위 시험은 중복을 포함한 순차 별도 집합이며75개 고유 시험이나 전체 결합/성능 gate가 아니다. runtime/모델의 핵심 변경 검증 뒤 View 식별/처리 중 표시를 보완했고 마지막 제어/화면 검증과 release는 최종 소스를 사용한다. 실제 native UI 조작은 이 시험에 포함되지 않는다.

### 릴리스·보존 확인

- `release.log`: 기본 release **3제품/앱·helper strict 서명 exit0·warning0**. 앱76.93초/service1.40초/launcher0.07초다. tests의 index/debug 심볼 축소 옵션은 release에 사용하지 않았다. 빌드 후 여유 공간은 약774MiB이며 기존 파일을 삭제하지 않았다.
- 시작537개 중 기존 source4·test2·문서6 외 **일반 파일510개 hash·심볼릭 링크15개를 보존**했다. 신규 source1/test1을 포함해 최종539개이며 허용 밖 변경/삭제0개다. 소스/시험8개는 `source-freeze.json`과 일치한다. `baseline.json`·`preservation.json`·`final-files.json`이 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지했다.
- 문서6개의 로컬 링크, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`와 수정 소스/시험 whitespace를 확인했다. 전체 Swift/Python/native UI 검증과는 구분한다.

### 남은 범위와 인계

**P6 전체·P7/P8은 미완료**다. 다음은 미반영 intent 취소/새 승인과 미확인 자식 또는 기한 경과의 사람 확인 복구 UX다. 이어 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다. 전체 진행은 관측값이며 aggregate terminal/보관 전이를 새로 만들지 않았다. 해당 후속 전이는 원래 실행·반영·E2E 근거와 현재성을 별도로 대조해야 한다. 기존 base/현재성/기한/검토 gate를 전역 완화하지 않는다.

이번 조회/제어 변경의 실제 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더는 미검증이다. Mac 잠금 접근을 반복하거나 우회하지 않았다. 일반 debug `swift test`/전체 Swift suite와 `python3 -m unittest discover -s tests -v`는 실행하지 않았다. 디스크 여유가 작아 앞선 세션의 tests 전용 축소 옵션을 유지했으며 Python/ctx 구현은 변경하지 않았다. 이전 P3-O/P3-L 실패·성능·P5-B diamond 지연·P6-B 결합15초 실패는 별도 미해결로 유지한다. 실제 모델/사용자 checkout 반영·추가 원문 전송·비용·외부 서비스/기기/계정·게시 gate도 유지한다.

여러 구현/선행 실패/복원·제어 검증이 누적된 작업 경계다. 최종 문서/보존 검사를 마친 뒤 같은 프로젝트 local/xhigh 새 채팅에 핵심 문서와 다음 요청만 인계하며 기존 채팅은 편집을 멈춘다. 정확한 컨텍스트 비율은 조회하지 않았고 전체 대화 fork·새 개발 worktree·subagent·commit/push/PR/merge를 만들지 않는다.

## 38. P6-G 미반영 승인 취소·근거 보존·새 승인 (2026-12-07)

### 구현 범위와 사용자 흐름

- 변경 사항 화면의 `미반영` 상태에서 이유 입력 → `이 미반영 승인 취소…`를 제공한다. `WorkflowWorkspace.cancelMerge`는 작업 직렬화·진행 drain 이후 소유 Git 잠금 안에서 표시한 intent/journal digest와 현재 checkout/index/파일·자식 종료를 다시 대조한다. 정확한 미반영만 취소하고 부분 반영·외부 변경·미확인/손상 journal을 우회하지 않는다.
- 취소 전에 원래 intent를 `merge-intent-history-<id>.json`으로 보존하고, intent·journal digest·이유·시각을 `merge-cancellation-<id>.json`에 저장한다. 원래 journal·aggregate/control·기한·예약/시도 횟수·결과는 바꾸지 않는다. 취소 직후에는 현재 intent 파일도 그대로다.
- 취소 뒤에는 `후보 diff·검증 근거 열기`로 명시 재조회한 다음 별도로 반영을 승인한다. 기존 base·현재성·기한·검토를 재검사하며 새 intent/새 journal을 사용한다. optional `supersedesIntentID`는 직전 취소 승인을 연결한다. 직전 취소와 같은 후보·대상·검토인지 잠금 안에서 다시 검사하고, 새 journal이 저장된 뒤 현재 intent를 교체한다. 원래 intent/history와 journal은 남는다. 기존 nil 레코드와 SQL/schema·Package/CI는 유지한다.
- 진행 화면의 `반영 승인 취소됨`은 E2E 취소나 작업 종료와 별개다. 반영 intent가 존재하므로 기존 구현 pause/resume/stop은 계속 차단한다. 취소 결과 오류·외래 journal·중복 클릭·다른 작업 선택 뒤 늦은 응답을 성공으로 채택하지 않는다.
- 기한 경과 후에도 정확한 미반영 승인만 취소할 수 있다. 새 승인은 원래 기한·현재성 gate로 거절하며 기한을 늘리지 않는다. 미확인 자식과 기한 경과 후 계속 진행하는 사람 확인 복구 UX는 아직 구현하지 않았다.

### 선행 실패와 실제 검증

Git 제외 `.build/workflow-mvp-p6g-20261207/`에 로그를 보존했다. tests에만 `--disable-index-store -Xswiftc -gnone`을 사용했다.

- `red-cancel.log`: 기본 권한의 첫 실행은 SwiftPM/Clang 사용자 캐시 쓰기 제한으로 manifest에서 실패해 테스트가 시작되지 않았다. 필요한 빌드 권한으로 재실행했으며 자동 승인 심사 거절은 없었다.
- `cancel-initial.log`: 초기 취소/재승인 구현 **2 tests/67.200초/exit0**. 초기 컴파일에 기존 unused-try 경고와 새 시험의 불필요한 try 경고가 포함됐다. 새 시험의 try는 제거했고 기존 unrelated 경고 위치는 수정하지 않았다.
- `red-renewal.log`: 재승인 허용 변경만 일시 제외한 회귀 검사 **2 tests/54.309초/exit1·1 issue**. 취소 후 새 승인 시 기존 intent 존재 gate의 `conflict`를 재현했다. 화면 시험은 통과했고 재승인 변경을 복원했다. 초기 캐시 실패를 기능 회귀 재현으로 계산하지 않는다.
- `green-cancel.log`: **28 tests/78.768초/exit1·1 issue**. 기한 경과 시험이 중간 control `deadlineExceeded`를 기대한 것이 원인이었다. 기존 coordinator는 자식 종료 확인 뒤 `stopped + failed`로 정리하므로 제품 코드 변경 없이 시험을 그 계약에 맞췄다. 원래 deadline 보존도 검사한다.
- `final-cancel.log`: **28 tests/78.547초/exit0·실패/skip0·warning0**. 실제 Workspace 취소/재승인·원래 intent/journal/aggregate 보존·기한 경과 취소와 재승인 거절·손상 archive·부분 반영/외부 변경/미확인 journal 거절, 등록 Workspace 재개방, 화면의 명시 재조회·중복/오류/외래/늦은 응답과 기존 진행/E2E/실패 후속 흐름을 확인했다.
- `final-existing.log`: **9 tests/108.088초/exit0·실패/skip0·warning0**. 기존 반영·CAS 후 외부 파일/ref/index 잠금·부분 파일 갱신·재시작·기존 구현 제어 차단·정확한 E2E 판정의 회귀를 확인했다. 취소/새 승인 이후 새 intent를 등록 Workspace에서 재개방하고 별도 E2E를 실행해 전체 완료를 조회하는 검사를 추가했으며 이 실행은 해당 최종 시험을 사용한다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowMergeCancellationTests|WorkflowChangesTests|WorkflowProgressTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowMergeTests|WorkflowDeliveryProgressTests|workflowCancelledApprovalRestoresThroughRegisteredWorkspace'
bash scripts/build-macos.sh
```

두 최종 집합은 중복을 포함한 순차 별도 실행이며37개 고유 시험이나 전체 결합/성능 gate가 아니다. 마지막 집합에 새 승인 후 E2E 재시작 검사를 추가했으며 프로덕션 소스는 두 최종 집합 사이에 변경하지 않았다. 실제 native UI 조작은 포함하지 않는다.

### 릴리스·문서·보존 확인

- `release.log`: 기본 release **3제품/앱·helper strict 서명 exit0·warning0**. tests의 index/debug 심볼 축소 옵션은 release에 사용하지 않았다. 빌드 뒤 여유 공간은 약757MiB이며 기존 파일을 삭제하지 않았다.
- 시작539개에서 최종540개다. 기존 source7/test1/문서7을 수정하고 `WorkflowMergeCancellationTests.swift`를 추가했다. 허용 밖 변경/삭제0개, 일반 파일509개 hash·심볼릭 링크15개와 최종 소스/시험9개 고정 hash를 확인했다. `baseline.json`·`source-freeze.json`·`preservation.json`·`final-files.json`이 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지했다.
- 문서7개의 로컬 링크735개·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status`·`git diff --check`와 수정 소스/시험 whitespace를 확인했다. 전체 Swift/Python/native UI 검증과 구분한다.

### 남은 범위와 인계

**P6 전체·P7/P8은 미완료**다. 다음은 미확인 반영/E2E 자식과 기한 경과 후 계속 진행하는 사람 확인 복구 UX다. 기존 취소는 확인된 미반영만 다루며, 취소된 승인으로 기한·base·현재성·검토 gate를 우회할 수 없다. 이후 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다. 취소/새 승인 이력까지 포함해 원래 실행·반영·E2E 근거와 현재성을 다시 대조해야 한다. aggregate terminal/보관 전이는 아직 없다.

이번 취소/재승인 구간의 실제 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더는 미검증이다. Mac 잠금 접근을 반복하거나 우회하지 않았다. 전체 Swift/Python suite는 실행하지 않았다. 디스크 여유가 작아 tests 전용 축소 옵션을 유지했으며 Python/ctx 구현은 변경하지 않았다. 이전 P3-O/P3-L 실패·성능·P5-B diamond 지연·P6-B 결합15초 실패는 별도 미해결로 유지한다. 실제 모델/사용자 checkout 반영·추가 개인 원문 전송·비용·외부 서비스/기기/계정·게시 gate도 유지한다.

구현·선행 실패·기한 계약 대조·재시작/화면 검증이 누적된 작업 경계다. 최종 문서/보존 검사 뒤 같은 프로젝트 local/xhigh 새 채팅에 핵심 문서와 다음 요청만 인계한다. 정확한 컨텍스트 비율은 조회하지 않았으며 기존 채팅은 인계 후 편집을 멈춘다. 전체 대화 fork·새 개발 worktree·subagent·commit/push/PR/merge는 만들지 않는다.


## 39. P6-H 미확인 반영·E2E 자식 종료 확인과 명시 새 실행 (2026-12-07)

### 구현 범위와 사용자 흐름

- 변경 사항 화면에서 미확인 반영/E2E의 실행 ID·PID/그룹/부팅·시작 identity와 관측값을 열고, 종료 확인 체크박스·확인 방법/이유·별도 확인 대화상자로 사람의 판단을 저장한다. `WorkflowWorkspace.deliveryRecoveries`와 `confirmDeliveryTermination`은 기존 owner 직렬화/drain, artifact Git 잠금 또는 runner lease 안에서 원래 intent/명령·journal digest를 재대조한다.
- `delivery-termination-<kind>-<id>.json`은 원래 근거와 사람 확인·시각을 보존한다. 반영은 명령별로, E2E는 원래 intent/journal 전체에 묶인다. 살아 있는 자식·같은 부팅의 살아 있거나 접근 불가한 그룹은 차단한다. 원래 기록 누락/손상·바뀐 digest·외래 ID도 차단하며, 프로세스에 신호를 보내거나 원래 exit/종료/성공 필드를 바꾸지 않는다.
- 반영 자식 확인 후 실제 checkout/ref/index/파일을 다시 관측한다. 정확한 미반영은 기존 취소 → 새 승인으로, 원래 파일이 유지된 브랜치만 반영은 별도 파일 갱신 승인으로 이어진다. 새 파일 갱신 명령을 추가할 때 이전 명령은 보존하며 GO 직전에도 종료 확인의 유효성을 재검사한다. 외부 변경/불일치를 자동 reset하지 않는다. 화면에 저장된 종료 확인 이유/시각을 표시한다.
- E2E 종료 확인 후에도 원래 결과는 `incomplete`다. 일반 `runE2E`는 재실행하지 않으며 별도 `restartE2E`가 표시한 원래 snapshot·release와 현재 후보/검토/기한/대상을 다시 확인한다. `e2e-history-<id>.json`으로 이전 intent를 보존하고 새 journal을 저장한 뒤 현재 intent를 교체한다. optional `supersedesIntentID`와 화면의 이전 실행 ID로 계보를 연결하고 새 전용 worktree에서 같은 등록 명령을 실행한다. 기존 journal/worktree를 삭제하거나 덮어쓰지 않는다.
- 종료 확인만으로 자동 실행하지 않는다. 화면의 중복·늦은 응답·외래 근거·저장 오류는 새 실행 권한이 되지 않는다. 원래 SQL/schema·aggregate/control·기한·예약/시도 횟수·결과를 유지한다. 기한 경과 후 새 E2E는 기존 gate로 계속 차단한다. 기한 경과 후 계속 진행하는 별도 사람 승인 UX는 후속이다.

### 선행 실패와 실제 검증

로그는 Git 제외 `.build/workflow-mvp-p6h-20261207/`에 보존한다. tests에만 `--disable-index-store -Xswiftc -gnone`을 사용하며 Package/CI·동시 설정을 바꾸지 않았다.

- `red-api.log`: 첫 기본 권한 실행은 SwiftPM/Clang 사용자 캐시 쓰기 제한으로 manifest에서 실패했다. 필요한 빌드 권한으로 재실행했다. `red-api-permitted.log`는 새 API 부재 컴파일 실패로, 기능의 선행 실패 재현으로 계산하지 않는다. 자동 승인 심사 거절은 없었다.
- `initial-runtime.log`, `initial-connected.log`, `related-recovery.log`: throwing `||` 및 테스트의 actor 프로퍼티 접근에 필요한 `try`/`await` 누락을 발견해 수정했다. 테스트나 제품 조건을 완화하지 않았다.
- `green-initial.log`: 초기 Workspace/화면 연결 **3 tests/52.989초/exit0**. `green-boundaries.log`: 미반영/부분 반영, 실제 살아 있는 준비 자식, journal 손상·바뀐 digest·외래 ID·외부 파일·기한 경과와 화면 실패/중복/늦은 응답 **23 tests/55.278초/exit0**.
- `red-release.log`: 종료 확인을 반영 관측에 적용하는 분기만 일시 제외한 실제 회귀 대조. **1 test(미반영/부분 반영 2 parameter)/40.212초/exit1·4 issues**로, 확인 후에도 `.unknown`이 남고 취소/파일 갱신이 거절됨을 재현했다. 원래 코드를 복원했다.
- `final-recovery.log`: **32 tests/86.517초/exit0·실패/skip0·warning0**. 등록 Workspace에서 종료 확인 저장 → 재개방 → 취소/새 승인 → E2E 종료 확인 → 재개방 → 별도 새 E2E → 다시 재개방/전체 완료 조회를 확인했다. 원래 미확인 journal은 byte 단위로 보존된다. 이 시험의 E2E 종료 기록 유실은 합성 journal 변경으로 재현했으며 실제 부모 SIGKILL로 표현하지 않는다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowDeliveryRecoveryTests|WorkflowChangesTests|WorkflowProgressTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowMergeTests|WorkflowMergeCancellationTests|WorkflowDeliveryProgressTests|WorkflowChangesTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowE2ECrashTests|workflowE2EFailureRemainsMergedFailure|workflowE2EUnknownRunBlocksOtherValidationKinds'
bash scripts/build-macos.sh
```

최종 복구 검증 뒤 화면의 관측값을 한국어로 표시하고 미사용 import를 제거했다. 이후 기존 회귀/릴리스는 이 최종 소스를 사용한다. 각 집합은 중복을 포함한 순차 별도 실행이며 전체 suite/성능 gate가 아니다.

### 기존 반영 결합 회귀의 미해결 실패

- `final-merge.log`: **32 tests/121.452초/exit1·1 issue**. 31개 통과, `workflowCancelledApprovalRestoresThroughRegisteredWorkspace`가 `WorkflowMergeCancellationTests.swift:63`의 `detail.reviews.first?.request`에서 실패했다. 기존 시험의 30초 관측 루프 뒤 검토 행이 없었으며 반영 승인·새 종료 확인·취소 경로에 진입하기 전이다. 같은 집합의 반영·부분 반영 복구·외부 변경·취소/재승인·기한·화면 및 전체 진행 판정은 통과했다.
- 이 실패는 코드/기한/동시 설정을 바꾸지 않은 단독 대조로 좁힌다. 현재 증거만으로 동시 부하나 기존 성능 문제라고 확정하지 않으며 결합 실패를 후속 통과로 닫지 않는다. 기존 P3-O/P3-L·P5-B·P6-B 실패와도 임의로 하나의 원인으로 합치지 않는다.
- 해당 재컴파일에서 기존 `ParallelWorkspaceTests.swift:252`, `WorkflowOrchestrationTests.swift:311`, `WorkflowPlanningRuntimeTests.swift:49`의 unused-try 경고가 총22개 compiler diagnostic으로 출력됐다. 이 기존 파일은 수정하지 않았고 새 소스/시험의 경고는 없었다.

- `isolated-existing-cancellation.log`: 동일 소스·동일30초 조건의 단독 대조 **1 test/70.179초/exit0·실패/skip0·warning0**. 실패했던 검토 요청을 얻고 취소/새 승인·재개방·E2E까지 통과했다. 제품 코드/시험 조건을 수정하지 않았다. 결합 실패의 원인 확정이나 해결을 뜻하지 않는다.

- `final-e2e.log`: **3 tests/164.310초/exit0·실패/skip0·warning0**. pass/fail/timeout/출력 생략4 parameter와 미확인 E2E의 다른 검증 슬롯 차단, 기존 E2E 부모 SIGKILL14경계(intent/준비 Git/검증 GO/결과)를 확인했다. 원래 checkout/index/파일·journal 보존과 자동 재실행 차단을 검증했다. 새 종료 확인 파일 쓰기/새 intent 교체 자체의 SIGKILL과 구분한다. 로그는 stdout 수집이 늦게 반영됐지만 프로세스 완료와 exit0를 확인했다.


### 릴리스·문서·보존 확인

- `release.log`: 기본 release **3제품/앱·helper strict 서명 exit0·warning0**. 앱77.90초/service1.41초/launcher0.07초다. 테스트의 index/debug 심볼 축소 옵션을 release에 사용하지 않았다. 완료 뒤 여유 공간은 약734MiB이며 기존 파일을 삭제하지 않았다.
- 시작540개에서 최종542개다. 기존 source7/test1/문서7을 수정하고 `WorkflowDeliveryRecovery.swift`, `WorkflowDeliveryRecoveryTests.swift`를 추가했다. 허용 밖 변경/삭제0개, 기존 일반 파일510개 hash·심볼릭 링크15개와 최종 소스/시험10개 고정 hash를 확인했다. `baseline.json`·`source-freeze.json`·`preservation.json`·`final-files.json`에 근거를 보존한다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 유지했다.
- 문서7개의 로컬 링크741개, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`와 수정 소스/시험 whitespace를 확인했다. 전체 Swift/Python/native UI 검증과 구분한다.

### 남은 범위와 인계

**P6 전체·P7/P8은 미완료**다. 다음은 기한 경과 후 계속 진행하는 사람 승인 복구 UX다. 현재 종료 확인은 원래 기한/control/결과/횟수를 바꾸지 않으며 새 반영/파일 갱신/E2E는 기존 gate를 통과해야 한다. 별도 승인 범위와 새 실행의 현재성을 명확히 하고 기존 gate를 전역 완화하지 않는다. 이후 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다. 조회 API만으로 사용자 흐름을 대신하지 않는다. 전체 진행은 관측값이며 aggregate terminal/보관 전이는 아직 없다.

이번 새 종료 확인 저장·E2E intent 교체 구간의 실제 부모 SIGKILL, native UI/키보드/큰 글씨·새 정적 렌더는 미검증이다. 등록 Workspace 시험의 합성 terminal 유실과 기존 E2E SIGKILL14경계를 이 새 경계의 검증으로 확대하지 않는다. Mac 잠금 접근을 반복하거나 우회하지 않았다. 전체 Swift/Python suite는 실행하지 않았다. 디스크 여유가 작아 tests 전용 축소 옵션을 유지했고 Python/ctx 구현은 바꾸지 않았다. 필요한 전체 검사 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다.

이번 결합32개 중 기존 취소 시험1개 실패/단독1개 통과와 기존 P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패를 각각 미해결로 유지한다. 실제 모델/사용자 checkout 반영·추가 개인 원문 전송·비용·외부 서비스/기기/계정·게시 gate도 유지한다. commit/push/PR/merge·새 개발 worktree·subagent를 만들지 않았다.

구현·실패 대조·재개방·결합 실패 진단이 누적된 작업 경계다. 최종 문서/보존 검사 후 같은 프로젝트 local/xhigh 새 채팅으로 핵심 문서와 다음 요청만 인계한다. 정확한 컨텍스트 비율은 조회하지 않았으며 전체 대화 fork는 하지 않는다. 원 채팅은 인계 전에 파일 편집을 종료한다.


## 40. P6-I 반영 intent 이후 기한 경과의 별도 실행 승인 (2026-12-07)

### 구현 범위와 실제 사용자 흐름

- **원래 반영 intent가 있는 작업**에서 `계속 진행할 근거 확인`으로 원래 전체/검토 기한·후보 diff·검토 이유·대상을 대조한다. 미반영 취소 후 새 반영, 브랜치만 반영된 후보의 파일 갱신, 반영 commit의 미실행/종료 확인 E2E 중 하나를 이유·확인 체크박스·확인 대화상자로 승인한다. 새 기한은 UI에서5분/15분/1시간이며 runtime은1~3600초를 검증한다. 진행 화면도 기한 경과 전용 승인 위치로 연결한다.
- `delivery-continuation-<id>.json`에 원래 intent/journal·workflow digest, 원래 전체/검토 기한, 작업 종류, 새 execution ID, 이유와 승인/만료 시각을 고정한다. 소유 Git 잠금/runner lease에서 현재 기록을 대조한 뒤 저장한다. 새 반영 intent, 파일 갱신 명령 또는 새 E2E intent의 optional continuation으로 근거를 연결한다. 같은 승인은 다른 작업/실행 ID에 쓸 수 없고, 오래된 snapshot과 중복 실행을 거절한다.
- 기존 현재성 검사의 구조 근거 대조를 내부 helper로 공유한다. 기존 실행 API는 원래 기한/control gate를 유지한다. 새 승인은 정확한 workflow digest·현재 plan/attempt/dependency/artifact·검토/검증 근거·대상을 다시 대조하고, GO 직전/자식 수집 중 및 E2E 결과 저장 전에 새 기한을 검사한다. 새 승인은 원래 aggregate/control·deadline·예약/시도 횟수·결과와 SQL/schema를 수정하지 않는다.
- 원래 미확인 자식은 기존 별도 종료 확인이 선행돼야 한다. 새 반영은 취소한 intent/history를, 파일 갱신은 원래 intent와 journal prefix를, 새 E2E는 원래 intent/history·journal을 보존한다. 만료한 승인도 역사 조회에서는 읽을 수 있지만 새 실행 권한으로 재사용하지 않는다. 화면에서 승인 ID·새 실행 ID·이유·새 기한을 확인할 수 있다.
- 화면의 외래/늦은 응답·중복 클릭·저장/조회 오류는 실행 권한이 되지 않는다. 오류 후에는 현재 상태를 명시 재조회하며 자동 재실행하지 않는다. 실제 모델 호출·개인 checkout 반영·전송·게시를 추가하지 않았다.

### 선행 실패·기한 시험과 검증

Git 제외 `.build/workflow-mvp-p6i-20261207/`에 로그를 보존했다. tests에만 `--disable-index-store -Xswiftc -gnone`을 사용했으며 Package/CI·동시 설정을 변경하지 않았다.

- `red.log`: 기본 권한의 첫 실행은 SwiftPM/Clang 사용자 캐시 쓰기 제한으로 manifest에서 실패했다. 필요한 빌드 권한으로 재실행했고 자동 승인 심사 거절은 없었다.
- `red-permitted.log`: 새 API가 명시 거절하는 상태의 선행 시험 **1 test/39.583초/exit1·1 issue**다. 기한 경과 후 새 승인 근거 조회가 `invalidTransition`으로 실패했다. 컴파일 실패를 기능 재현으로 계산하지 않는다.
- 초기 재컴파일의 `red-permitted.log`와 `green-initial.log`에는 기존 unused-try3위치(`WorkflowOrchestrationTests:311`, `WorkflowPlanningRuntimeTests:49`, `ParallelWorkspaceTests:252`)에서 각각22 compiler diagnostics가 출력됐다. `green-connected.log`에는 기존 `ParallelWorkspaceTests:252`, `CodexSessionTests:149`에서6 diagnostics가 출력됐다. 문맥 중복 행은 진단 수로 세지 않으며 이 기존 파일들을 수정하지 않았다.
- `green-initial.log`: 초기 E2E 새 승인·원래 기록 보존 **1 test/53.132초/exit0**. `green-connected.log`: 새 반영/파일 갱신·E2E와 화면 **25 tests/58.763초/exit0**.
- `final-continuation.log`: **35 tests/88.712초/exit1·1 issue**. 새 기한1초인 시험의 비손상 parameter가 의도한 checkpoint의 실패 결과를 얻기 전에 `invalidTransition`으로 거절됐다. 이 오류를 반환할 수 있는 호출 지점은 intent 저장 전의 새 기한 검사다. 다른 복구·화면·등록 Workspace 재개방은 통과했다. `expiry-diagnosis.log`의 같은1초 단독 대조 **1 test(2 parameter)/47.367초/exit0**는 재현하지 못했다. 결합 부하/성능 원인을 확정하지 않는다.
- 이 시험은 기한을30초로 부여한 뒤 실제 준비된 자식의 `beforeGO` checkpoint에서 **저장한 만료 시각까지 기다리도록** 고쳤다. 승인 시각을 다시 시작하거나 제품 기한을 늘리는 변경은 아니다. 저장 승인 손상도 같은 checkpoint에서 검사한다. 두 경우 모두 GO 요청 기록은 남되 명령 exit는 없고 자식 종료가 확인되며 E2E marker는 생성되지 않아야 한다. 임시 진단 출력은 제거했다.
- `final-continuation-v2.log`: **35 tests/88.913초/exit0·실패/skip0·warning0**. 정상 승인·빈 이유/잘못된 기한·외래 실행/범위·중복·외부 파일·손상 검토/승인·실제 GO 직전 만료/손상 차단과 원래 workflow/intent/journal 보존을 확인했다. 등록 Workspace에서 종료 확인→취소→기한 경과 관측→재개방→새 반영 승인→재개방→별도 E2E 승인→종료 확인→재개방→새 E2E 승인→재개방/전체 완료를 확인했다. 이 시험의 기한 경과는 coordinator에 미래 관측 시각을 주며, E2E terminal 유실은 합성 journal 변경이다. 실제 부모 SIGKILL로 표현하지 않는다.

이후 화면에서 기한 경과한 일반 실행 대신 전용 승인 위치를 안내하도록 다듬었다. 아래 후속 회귀/릴리스는 최종 소스로 검증한다. 위 집합들은 중복을 포함한 순차 별도 실행이며 전체 suite/성능 gate가 아니다.

### 최종 회귀·릴리스·보존

- `final-currentness.log`: 최종 화면 소스를 포함한 **38 tests/77.329초/exit0·실패/skip0·warning0**. 원래 기한의 취소 후 재승인 거절, 현재 후보/artifact·검토 근거의 외래/취소/불완전 coverage/실패 검증 거절과 기존 화면을 확인했다.
- `final-delivery-regression.log`: 기존 반영/취소/종료 확인/E2E **22 tests/214.070초/exit1·6 issues**.18개 시험은 통과했고4개 시험이 실패했다. `workflowMergedPlanningWorkspaceRestoresOriginalAuthority`의2 parameter는 `incomplete` 오류이며 정확한 throw 위치는 이 로그로 확정하지 않는다(시험의 기존 단계 관측 helper는20초다). `workflowDeliveryConfirmationReopensThroughRegisteredWorkspace`는20초 관측 뒤 review nil, `workflowE2EPlanningWorkspaceRestoresAndRunsSeparateCommand`는20초 관측 뒤2 parameter 모두 review nil, `workflowCancelledApprovalRestoresThroughRegisteredWorkspace`는30초 관측 뒤 review nil이다. 세 nil 실패는 반영/새 승인에 진입하기 전이다. compiler warning은0이다.
- 동일 소스·기한·설정의 순차 단독 대조는 모두 통과했다. `isolated-merge.log`: **1 test(2 parameter)/50.648초**, `isolated-recovery.log`: **1 test/77.203초**, `isolated-e2e.log`: **1 test(2 parameter)/59.270초**, `isolated-cancellation.log`: **1 test/72.839초**. 각각 exit0·실패/skip0·warning0이며 `isolated-summary.json`에 종료 코드를 보존한다. 단독 통과로 결합 실패를 닫지 않으며 부하/성능 원인으로 확정하지 않는다. 이전 세션의 실패와 동일 원인으로 합치지 않는다.
- `release.log`: 기본 release **3제품/앱·helper strict 서명 exit0·warning0**. 앱80.48초/service1.42초/launcher0.07초다. tests 전용 index/debug 심볼 축소 옵션은 release에 사용하지 않았다. 빌드 뒤 여유 공간은 약665MiB이며 기존 파일을 삭제하지 않았다.
- 시작542개에서 최종545개다. 기존 source11/test1/문서7을 수정하고 `WorkflowDeliveryContinuation.swift`, `WorkflowDeliveryContinuationTests.swift`, `WorkflowDeliveryContinuationWorkspaceTests.swift`를 추가했다. 허용 밖 변경/삭제0개, 기존 일반 파일508개 hash·심볼릭 링크15개, 최종 소스/시험15개 고정 hash를 확인했다. `baseline.json`·`source-freeze.json`·`preservation.json`·`final-files.json`·`final-status.txt`가 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 유지했다.
- 문서7개의 로컬 링크746개·ctx script 구문/상태·`git diff --check`와 수정 소스/시험 whitespace를 확인했다. 전체 Swift/Python suite·native UI 검증으로 확대하지 않는다.

재현 명령(단독 대조는 각 시험 이름을 개별 `--filter`로 지정):

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowDeliveryContinuationTests|WorkflowChangesTests|WorkflowProgressTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowReviewDecisionTests|WorkflowCandidateBridgeTests|workflowExpiredApprovalCanBeCancelledButCannotBeRenewed|WorkflowChangesTests|WorkflowProgressTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowMergeTests|WorkflowMergeCancellationTests|WorkflowDeliveryRecoveryTests|WorkflowE2ETests'
bash scripts/build-macos.sh
```

### 남은 범위

**P6 전체·P7/P8은 미완료**다. 반영 intent가 생기기 전 기한 경과 작업은 이 승인 API의 범위가 아니며, 원래 기한/control/결과를 되돌리지 않는 후속 사용자 흐름이 필요하다. 이후 P7 회고/보관·지침/사람 측정과 P8 성과/export를 이어간다. 새 continuation 파일·intent/명령의 연결까지 원래 실행 근거와 함께 대조해야 한다. aggregate terminal/보관 전이는 아직 없다.

이번 새 승인 저장/명령·intent 연결 경계의 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더·전체 Swift/Python suite는 미검증이다. 기존 P6-H의 종료 확인/E2E 교체 crash 미검증과 기존 P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패·P6-H 결합30초 review nil 실패를 각각 유지한다. 관련 단독/다른 집합 통과로 이 실패들을 닫지 않는다. Mac 잠금 접근을 반복하거나 우회하지 않았다. 전체 검사 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다.

구현·기한 경계 실패 대조·재개방·기존 결합 실패/단독 대조까지 누적된 작업 경계다. 프로젝트 규칙의 사전 허용에 따라 최종 문서/보존 검사 후 같은 프로젝트 local/xhigh 새 채팅에 핵심 문서와 다음 요청만 인계한다. 정확한 컨텍스트 비율은 조회하지 않았고 전체 대화 fork는 하지 않는다. 원 채팅은 인계 전에 파일 편집을 종료한다. commit/push/PR/merge·새 개발 worktree·subagent를 만들지 않았다.

## 41. P6-J 기한 경과·검토 승인 후보의 최초 반영 (2026-12-07)

### 구현 범위와 경계

- 반영 intent가 아직 없는 기한 경과 작업에서 **현재 후보의 검토가 이미 승인된 경우만** 최초 반영을 별도 승인한다. Workspace/변경 사항/기존 진행 화면의 근거 영역에서 명시 조회 → diff/검증/원래 사람 결정·대상·원래 기한 대조 → 이유·체크박스·5분/15분/1시간 기한·확인 대화상자 → 실제 합성 checkout 반영으로 연결했다.
- `WorkflowInitialDeliveryApproval`은 dispatch/candidate/target/decision·workflow digest·원래 전체/검토 기한, 새 execution ID, 이유·승인/만료 시각을 `initial-delivery-<id>.json`에 고정한다. 소유 Git 잠금에서 다시 대조하고 승인 파일 → journal → 최초 merge intent 순서로 보존한다. `WorkflowMergeIntent.initialApproval`은 optional이다. 기존 `WorkflowDeliveryContinuation`의 기존 intent/history 전제와 일반 API의 기한/control gate를 유지한다.
- 각 GO 직전과 자식 수집 중 승인 파일/새 기한·현재 근거를 대조한다. 미승인/변경 요청, 원래 미종료·미확인 제공자, 외래/오래된 근거, 파일·ref/index 변경, 손상과 중복을 거절한다. 원래 aggregate/control·deadline·예약/시도 횟수·결과와 SQL/schema/Package/CI는 변경하지 않았다. 새 반영 성공은 원래 실패를 성공으로 바꾸지 않는다.
- 새 승인은 최초 반영 한 번에만 적용된다. 기존 일반 보완/구현/API와 E2E까지 승인하지 않는다. 재개방 후 E2E는 P6-I의 별도 새 실행 승인을 거친다. 화면은 조회 전/확인 전 실행·중복·늦은/외래 응답·오류 후 자동 재실행을 차단하고 승인 ID/실행 ID/기한·이유를 보존해 보여준다.
- **미완료·미승인 작업에서 새 구현을 시작하는 출처 연결 후속 초안은 아직 미구현**이다. 이 분기와 P7 회고/보관·지침/사람 측정, P8 성과/export를 이어간다. 기존 계획·구현을 되살리거나 전역 기한을 늘리지 않는다. 전체 P6 완료로 표시하지 않는다.

### 선행 실패와 검증 방법

로그는 Git 제외 `.build/workflow-mvp-p6j-20261207/`에 보존한다. tests에만 `--disable-index-store -Xswiftc -gnone`을 사용하며 기본 release 설정은 유지한다.

- `red.log`: 기본 권한의 SwiftPM/Clang 캐시 접근 제한으로 manifest에서 실패했다. 필요한 권한으로 재실행했으며 자동 승인 심사 거절은 없었다.
- `red-permitted.log`: 명시 거절 stub을 둔 최초 반영 사용자 흐름 **1 test/25.220초/exit1·1 issue**. 기한 경과 새 근거 조회의 `invalidTransition` 실패다. `green-initial.log`에서 구현 후 같은 흐름 **1 test/31.470초/exit0**를 확인했다. 두 빌드 각각 기존 unused-try 경고22 diagnostics이며 기존 시험은 수정하지 않았다.
- `red-ui.log`: 새 UI 시험 fixture에 실제 enum 이름 `accept` 대신 `approve`를 사용한 컴파일 오류다. 이를 기능 실패 재현으로 세지 않는다. 기존 warning6 diagnostics가 함께 출력됐다. fixture를 수정한 `red-ui-v2.log`는 **2 tests/0.015초/exit1·4 issues**로 조회 결과 미표시·실행/오류 처리 미연결을 재현했다. `green-ui.log`는 **26 tests/31.913초/exit0·warning0**이다.
- `final-initial.log`: 당시 소스의 최초 반영/현재성·GO 경계/화면 **36 tests/63.971초/exit0·warning0**. 새 기한30초를 부여하고 실제 준비된 자식의 `beforeGO`에서 저장된 만료 시각까지 기다린다. 제품 기한을 완화하거나 다시 시작하지 않는다. 손상/만료 모두 GO 요청 journal은 남되 exit는 없고 HEAD/raw index·원래 workflow가 보존된다. 이 시험은 부모 SIGKILL이나 실제 실행 종료 성공을 증명하지 않는다.
- `registered-workspace.log`: **1 test/51.402초/exit0·warning0**. 등록 Workspace에서 원래 검토 승인 → close → coordinator 미래 시각으로 기한 경과 관측 → reopen → 검토 행/최초 반영 근거 조회 → 별도 최초 반영 → reopen → 일반 E2E 거절/별도 continuation E2E → reopen/전체 진행 완료 및 원래 workflow 보존을 확인했다. 원래 기한은 실제 벽시계 대기 대신 coordinator 미래 관측이며 새 승인 기한은 실제 시각이다.

위 집합들은 중복을 포함한 순차 별도 실행이다. 아래 최종 회귀 수치와 구분하며 전체 suite/성능/native·actual gate로 확대하지 않는다.

### 최종 회귀

- `final-currentness.log`: 최초 반영·미승인/변경 요청 거절과 기존 검토/화면 **43 tests/81.069초/exit0·실패/skip0·warning0**. 이후 화면의 최초 반영 안내 조건을 runtime과 맞춰 수동 중단·취소를 기한 경과로 안내하지 않도록 좁혔다.
- `delivery-regression.log`: 기존 일반 반영·중단 복구·대상 변경·기한 경과 취소 뒤 일반 재승인 거절과 기존 intent 이후 새 반영/파일 갱신/E2E continuation **6 tests/77.311초/exit0·실패/skip0·warning0**. parameter 실행을 포함하며 기존 전체 반영22개 집합을 재실행한 결과가 아니다.
- `final-ui.log`: 최종 안내 조건을 포함한 화면 **34 tests/0.025초/exit0·실패/skip0·warning0**. native UI 실조작·화면 렌더 검증은 아니다. runtime 소스와 기존 시험은 앞선 집합과 동일하며 최종 소스/시험10개 hash를 고정했다.

재현 명령:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowInitialDeliveryTests|WorkflowChangesTests|WorkflowProgressTests|WorkflowReviewDecisionTests'
swift test --disable-index-store -Xswiftc -gnone --filter WorkflowInitialDeliveryWorkspaceTests
swift test --disable-index-store -Xswiftc -gnone --filter 'workflowMergeAppliesOnlyApprovedCandidate|workflowMergeRecoveryObservesBeforeRetry|workflowChangedTargetInvalidatesMergeApproval|workflowExpiredApprovalCanBeCancelledButCannotBeRenewed|expiredMergeContinuationKeepsOriginalHistory|expiredDeliveryRequiresFreshBoundedApprovalAndPreservesExecution'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowChangesTests|WorkflowProgressTests'
bash scripts/build-macos.sh
```

### 릴리스·보존·인계

- `release.log`: 프로젝트 기본 release **3제품/앱·helper strict 서명 exit0·warning0**. 앱80.65초/service1.42초/launcher0.07초다. tests 전용 옵션은 release에 적용하지 않았다. 빌드 뒤 여유 공간은 약713MiB이며 기존 파일을 삭제하지 않았다.
- 시작545개에서 최종548개다. 기존 source6/test1/문서7을 수정하고 `WorkflowInitialDelivery.swift`, `WorkflowInitialDeliveryTests.swift`, `WorkflowInitialDeliveryWorkspaceTests.swift`를 추가했다. 허용 밖 변경/삭제0개, 기존 일반 파일516개 hash·심볼릭 링크15개와 최종 source/test10개 고정 hash를 확인했다. `baseline.json`·`source-freeze.json`·`preservation.json`·`final-files.json`·`final-status.txt`가 근거다. source freeze 전후 화면 안내 조건의 구분은 `source-freeze-before-final-display.json`에 보존한다.
- 문서7개의 로컬 링크752개와 ctx script 구문/상태를 확인했다. 마지막 diff 검사에서 발견한 README 한 줄의 새 trailing space를 제거하고 다시 검사했다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 유지했다.
- 구현·선행 실패/GO·등록 재개방·회귀·릴리스가 누적된 작업 경계다. 정확한 컨텍스트 비율은 조회하지 않았다. 최종 문서/보존 확인 후 같은 프로젝트 local/xhigh 새 채팅에 핵심 문서와 다음 구현 요청을 인계하고 기존 채팅은 파일 편집을 멈춘다. 전체 대화 fork·새 개발 worktree·subagent는 사용하지 않는다.

### 남은 범위와 이전 실패

미완료/미승인 작업의 새 구현 초안·출처/중복 방지·새 계획 승인과 P7/P8을 계속한다. 현재 새 승인은 이미 검토 승인된 후보만 반영하며, 원래 구현의 재시도·보완·계획 재승인을 허용한 것이 아니다. 원래 deadline/control/결과·예약/시도 횟수와 기존 base·검토/현재성 gate를 전역 완화하지 않는다.

최초 승인 파일→journal/intent의 부모 SIGKILL, 이번 UI의 native/키보드/큰 글씨·새 정적 렌더, 전체 Swift/Python suite·actual gate는 미검증이다. 앞선 P6-I 승인 저장/연결·P6-H 종료 확인/E2E 교체 crash 미검증도 유지한다. 전체 검사 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다.

§40의 기존 반영22개 중4실패/6 issues와 각 단독 통과, 초기1초 새 기한 시험을 분리 유지한다. P3-O/P3-L·성능·P5-B diamond·P6-B15초·P6-H30초 실패와 원인을 합치거나 이번 통과로 닫지 않는다. 실제 모델·사용자 checkout 반영·추가 개인 원문 전송·비용/외부 서비스/기기/계정·게시를 실행하지 않았고 Mac 잠금 접근을 반복하거나 우회하지 않았다. commit/push/PR/merge·새 개발 worktree·subagent도 만들지 않았다.


## 42. P6-K 기한 경과 작업의 새 구현 초안 (2026-12-07)

### 구현 범위와 경계

- 반영 intent가 없는 기한 경과·미완료/미승인 작업에서 명시 근거 조회 → 새 목표/확인 → 새 ID의 초안 저장 → 별도 계획 작성/검토/구현 승인을 Workspace/진행·계획 화면에 연결했다. 기존 `새 작업` 메뉴나 조회 API만으로 대신하지 않는다. 원래 작업당 초안 하나이며 기존 초안/원래 작업으로 돌아갈 수 있다.
- optional `WorkflowRestartOrigin`은 원래 작업/계획·revision·전체/현재 검토 기한·예약 수·시도/산출물/검토 결과 ID와 source/실행 근거/새 scope digest를 고정한다. source digest는 집합만 정렬하고 순서 있는 계획·시도 이력은 유지한다. 기존 nil payload와 SQL/schema·Package/CI는 유지했다.
- 새 초안/생성 이벤트는 기존 store 잠금/트랜잭션으로 저장한다. 동시 요청·일반 생성 우회·다른 출처·오래된 원래 기록을 거절하고 저장 전/후 장애·응답 미확인·재개방 뒤 같은 ID를 찾는다. 사용자 목표와 출처는 새 계획의 필수 goal 입력으로 전달되며 초안 저장 자체는 모델/구현/반영/E2E를 실행하지 않는다.
- 제공자 슬롯/원래 runtime 관측, validation active/record/release와 선택/완료/검토 결정, Git artifact/candidate, 현재 scope를 조회와 저장 직전에 다시 대조한다. 미종료/미확인·손상·외래/오래된 근거·dirty/이동한 scope를 차단한다. 원래 aggregate/control·전체/검토 기한·실패/결과·예약/시도 횟수는 보존한다. 이전 산출물을 새 구현 입력으로 자동 사용하지 않는다.
- 현재 HEAD가 바뀐 만료 작업은 역사 조회용으로만 복원한다. 새 초안은 현재 clean checkout의 scope를 가지며 기존 구현·반영 API의 원래 base·기한/검토 gate를 유지한다. 일반 `openSynthetic`/실행 검사를 전역 완화하지 않았다. 변경 요청의 검토 결과 참조는 코드 artifact 파일이 아니라 원래 검토 결정/응답 근거로 확인한다.
- UI는 원래 근거·전체/검토 기한·예약/시도/현재 scope, 새 목표·확인과 기존 초안 열기를 제공한다. 조회 전/확인 전·빈 목표·중복 클릭, 늦은/외래 응답과 저장 후 목록 갱신 실패를 처리한다. 이 동작의 native 실조작·키보드·큰 글씨·새 정적 렌더를 수행한 것은 아니다.

### 선행 실패와 원인 대조

로그는 Git 제외 `.build/workflow-mvp-p6k-20261207/`에 보존한다. tests만 `--disable-index-store -Xswiftc -gnone`을 사용하며 release는 프로젝트 기본 설정이다.

- `red-workspace.log`: 기본 권한에서 SwiftPM/Clang 캐시 접근이 제한돼 manifest 실패. 필요한 권한으로 실행했으며 자동 승인 심사 거절은 없었다. `red-workspace-permitted.log`는 명시 거절 stub에서 **1 test/2.281초/exit1·1 issue**의 `invalidTransition`. `green-workspace.log`의 타입/actor 호출 컴파일 오류를 수정한 `green-workspace-v2.log`는 **1 test/3.584초/exit0**다.
- `red-ui.log`: 근거 조회 미연결로 **1 test(4 parameter)·4 issues·exit1**. `green-ui.log`는 조회/저장 응답 미확인/갱신 실패·늦은 응답/중복 차단 **2 tests/0.013초/exit0**다.
- `red-source-digest.log`: 시험 코드의 불변 필드/throwing 매크로 컴파일 오류. 수정한 `red-source-digest-v2.log`는 같은 실행의 집합 decode 순서 때문에 **1 test/0.011초/exit1·20 issues**. source 전용 digest가 집합만 정렬하도록 수정했다. 기존 delivery digest나 저장 형식을 바꾼 것이 아니다.
- `red-new-base.log`: 저장·정규화 집합은 통과했으나 현재 base 이동 조건의 재개방 `invalidBinding`으로 **4 tests/3.920초/exit1·1 issue**. 만료 작업의 역사 조회를 기존 실행 gate와 분리해 해결했다.
- `green-restart.log`: 새 시험의 throwing 매크로 컴파일 오류. 수정한 `green-restart-v2.log`는 **7 tests/32.552초/exit1·1 issue**이며 변경 요청 조건의 `storageBlocked`. `diagnose-rejected.log`에서 **1 test/31.471초/exit1·1 issue**로 만료 작업 재개방 단계임을 재현했다. 검토 결과의 가상 artifact 참조를 producer artifact 파일로 읽던 새 코드의 오류였다. 코드 artifact와 검토 결정 근거를 구분한 `green-restart-v3.log`는 **7 tests/37.809초/exit0·warning0**다.
- `red-review-deadline.log`: 중첩 시험 매크로 컴파일 오류. 이를 분리한 `red-review-deadline-v2.log`에서 전체 기한 전 현재 검토 기한이 지난 분기의 **1 test/0.123초/exit1·1 issue**를 확인했다. 현재 검토 기한도 포함하되 무효화/보완·새 시도 승인된 이전 검토는 제외했다. 원래 기한과 state는 변경하지 않았다.

초기 재컴파일의 기존 unused-try 경고도 보존한다. `red-workspace-permitted.log`48, `green-workspace-v2.log`56, `red-ui.log`/`green-ui.log`각14, `red-new-base.log`12 diagnostics다. 기존 `ParallelWorkspaceTests.swift:252`, `CodexSessionTests.swift:149`, `WorkflowPlanningRuntimeTests.swift:49`, `WorkflowOrchestrationTests.swift:311`의 반복 출력이며 이 파일들은 수정하지 않았다.

위 결과와 아래 최종 집합은 중복을 포함한 별도 실행이며 전체 suite나 실제 제품 성능/생산성 결과가 아니다.

### 최종 검증과 남겨 둔 기존 실패

- `final-restart-ui-store.log`: 당시 초안/화면·저장/모델 **74 tests/39.054초/exit0·실패/skip0·warning0**. 이후 현재 검토 기한 분기를 보강했다.
- `final-restart-ui-store-v2.log`: 최종 소스의 **75 tests/39.379초/exit0·실패/skip0**. 재컴파일에서 기존 `WorkflowOrchestrationTests.swift:311` unused-try 한 위치가6회 출력되어 총12 warning diagnostics(위치+표시행)가 기록됐다. 해당 기존 시험은 수정하지 않았다.
- 등록 Workspace 시험은 원래 미완료/미승인·변경 요청, coordinator 미래 시각으로 전체 기한 경과 관측, close/reopen, 출처 연결 초안 저장, 명시 계획/검토와 새 승인/예약을 확인한다. 원래 aggregate와 실패·결과/횟수를 보존하고 새 실행은 새 기한/시도를 갖는다. 새 승인 뒤 구현 자식을 실제 실행 완료/반영한 시험은 아니다.
- 원래 현재 검토 기한만 경과한 경우는 주입 시각의 순수 자격 판정 시험이다. 미확인 검증 자식 음성 조건은 active marker를 존재하지 않는 run ID로 바꾼 합성 장애이며 실제 살아 있는 프로세스를 강제 종료한 시험은 아니다. 새 초안 저장 전/후 fault는 예외 주입이며 부모 SIGKILL은 아니다.
- `existing-regression.log`: 기존 최초 반영/기한 경과 승인·E2E 실패 후속·계획/base·Git artifact 집합 **31 tests 중30통과·1실패/79.194초/exit1·1 issue·warning0**. `WorkflowInitialDeliveryWorkspaceTests.swift:30`의 기존20초 관측 후 review 행 nil이며 새 역사 재개방 진입 전이다. 다른 실패/timeout과 원인을 합치지 않는다.
- `initial-delivery-standalone.log`: 검토 기한 보강 후 최종 소스에서, **기존 시험과20초 관측 조건을 그대로 둔 단독 대조 1 test/51.267초/exit0·warning0**. 결합 집합의 소스 hash와 완전히 같은 버전이라는 뜻은 아니며 결합 실패를 해결로 닫지 않는다.

재현 명령:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowRestartDraft|WorkflowChangesTests|WorkflowProgressTests|WorkflowStoreTests|WorkflowModelTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowInitialDeliveryWorkspaceTests|WorkflowFailureFollowUpWorkspaceTests|WorkflowInitialDeliveryTests|workflowNewTaskReachesReviewedPlanAndRejectsChangedBase|WorkflowPlanningTests|WorkflowArtifactTests'
swift test --disable-index-store -Xswiftc -gnone --filter initialDeliveryReopensBeforeAndAfterFirstApplication
bash scripts/build-macos.sh
```

### 릴리스·보존 검사

- `release.log`: 기본 release **3제품/앱·helper strict 서명 exit0·warning0**. 앱99.96초/service1.43초/launcher0.07초다. tests 전용 옵션을 release에 적용하지 않았다. 완료 후 여유 공간 약693MiB이며 기존 파일을 삭제하지 않았다. 다음 빌드 전에 다시 확인한다.
- 시작548개에서 최종554개다. 기존 source9/문서7을 수정하고 source3/test3를 추가했다. 허용 밖 변경/삭제0개와 기존 일반 파일517개·심볼릭 링크15개, 최종 source/test15개 고정 hash를 확인했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`에 보존했다. HEAD `b042386`/branch `feat/codex-collection-probe`를 유지한다.
- 문서7개의 로컬 링크757개와 ctx 구문/상태·diff·whitespace 검사를 통과했다. 발견한 기존 §36 한 줄의 끝 공백1개를 정리했다. 허용 밖 변경/삭제와 끝 공백은0개이며 최종 검사 수치는 `preservation.json`을 따른다.

### 남은 범위와 인계

다음은 P7 회고/보관·지침 개선·사람 측정, 이후 P8 성과/export다. 전체 P6·P7/P8 완료로 표시하지 않는다. 원래 실행/control/deadline/결과·시도 횟수와 일반 base·검토 gate를 유지한다. 전체 aggregate terminal/보관 전이와 회고/성과 UI는 아직 후속이다.

이번 초안 저장의 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더·전체 Swift/Python·actual gate는 미검증이다. 전체 검사 명령은 `swift test`, `python3 -m unittest discover -s tests -v`이며 이번에는 Swift 변경에 맞는 선택 집합을 실행했다. P6-J 최초 승인 저장/연결·P6-I 승인·P6-H 종료 확인/E2E 교체의 crash 미검증도 유지한다. §40의22개 중4실패/6 issues·각 단독 통과와 초기1초 시험 및 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 이번 결과와 분리한다.

같은 checkout/단일 agent·기존 미커밋을 유지했다. 실제 모델/개인 원문 전송·사용자 checkout 반영·비용/외부 서비스/기기/계정/게시·Git 협업·새 개발 worktree/subagent를 실행하지 않았다. Mac 잠금 접근을 반복하지 않았다. 여러 구현·선행 실패/원인 수정·재개방·회귀의 작업 경계이며 정확한 컨텍스트 사용 비율은 조회하지 않았다. 최종 릴리스/문서/보존 검사 뒤 핵심 문서와 P7 요청만 같은 프로젝트 local/xhigh 새 채팅에 인계하고 기존 채팅은 편집을 멈춘다.

## 43. P7-A 사람 타이머·선택 설문·보정 이력 (2026-12-07)

### 구현 범위와 경계

- P7 중 사람 측정을 작업 상세 상단의 **시작/중지 → 구간/원기록 조회 → 실제 구간/이유 보정 → 선택 설문 저장**으로 연결했다. 별도 `WorkflowHumanMeasurementModel`과 View가 기존 AppModel/Workspace engine을 사용한다. 실제 목록/상세를 대신하는 조회 API만 추가한 것이 아니다. 회고 생성·보관·개선 diff/지침 version과 P8은 아직 후속이다.
- `WorkflowHumanLedger`는 명령 ID·측정 revision·작업 ID·UTC/epoch/단조 시간·원구간과 보정 이유/시각/로컬 작성자, 설문 변경 이력을 보존한다. 기존 metadata에 명령별 행을 추가하며 기존 Workflow 이벤트와 같은 잠금/트랜잭션으로 저장한다. SQL/schema·Package/CI 및 원래 workflow/control/기한/결과/시도/명령은 변경하지 않았다.
- 같은 저장소에서 타이머는 하나만 실행한다. 다른 프로젝트/작업·초기 설정/작업 시간의 중복을 거절한다. 보정은 종료된 원구간에만 추가하고 빈 이유/외래 구간/미래·역전 범위/다른 구간과 겹침을 차단한다. 원기록은 삭제·교체하지 않는다. 재개방 epoch 단절 또는 UTC/단조 시간 불일치는 미확인으로 남기며 중지 후 명시 보정까지 새 타이머를 차단한다.
- 만족도/관리 부담은1~5 또는nil, 재사용은예/아니오/판단 보류 또는nil이다. 전부 미응답인 저장도 정상이며 선택 응답이 실행 종료를 막지 않는다. 기록 없음/미확인 시간과 사용자가 명시 보정한0분을 구분한다. 앱 포커스·앱 종료 시각으로 실제 사람 시간을 자동 확정하지 않는다.
- 화면은 저장 응답 미확인 시 새 쓰기를 막고 원래 요청 ID를 보존한다. `다시 조회`는 재제출 없이 저장됨/기록 없음을 대조한다. 저장소는 동시/중복·오래된 revision·저장 전후 장애·재개방·손상 기록/이벤트 불일치를 다룬다. API를 통한 실제 Workspace와 화면 모델의 기록/재개방을 검증했다. native 클릭·키보드·큰 글씨를 직접 조작한 시험은 아니다.
- 표시값은 **기록된 구간의 합계**이며 빠짐없는 전체 사람 시간/K1 확정값이 아니다. P8 block 공통 시간/사전 배분·수동 A 입력/수동 시간 import·성과/export는 미구현이다. 전체 생산성·K1/K3 개선을 주장하지 않는다. 보정 사유는 로컬 개인 메모이며 이후 공개 export allowlist에서 제외해야 한다.

### 선행 실패와 검증

로그는 Git 제외 `.build/workflow-mvp-p7a-20261207/`에 보존한다. tests만 `--disable-index-store -Xswiftc -gnone`을 사용하며 release는 기본 설정이다.

- `red-core.log`: 기본 sandbox의 SwiftPM/Clang 캐시 접근 제한으로 manifest가 실패했다. 필요한 실행 권한으로 다시 시도했으며 자동 승인 심사 거절은 없었다. `red-core-permitted.log`는 명시 거절 stub에서 **5 tests/0.004초/exit1·5 issues**다.
- `red-store-green-core.log`: 새 이벤트 case의 기존 화면 switch 누락으로 컴파일 실패. 표시 분기를 추가했다. `red-store-green-core-v2.log`: 새 시험의 throwing `#expect` 결합 단언 오류. 단언을 분리한 `red-store-green-core-v3.log`는 **9 tests/0.154초/exit1·16 issues**이며 순수 계산5개 통과·저장4개 미구현 실패다.
- `red-ui-green-store.log`: **11 tests/0.186초/exit1·13 issues**. 계산/저장9개는 통과했고 화면 모델2개가 미연결로 실패했다. 취소된 지연 조회 시험은 이 선행 집합에 포함하지 않았다.
- `green-human-ui.log`: 새 화면 모델의 catch 변수 이름과 프로퍼티 이름 충돌로 컴파일 실패. `self.error`로 명시한 `green-human-ui-v2.log`는 **16 tests/0.349초/exit0·실패/skip0**다. 실제 Workspace 재개방, 저장 전후3경계 예외 주입, 두 프로젝트 동시 시작, 손상3종, UTC 변경·보정, nil/0 구분, 외래/취소된 UI 응답·중복을 포함한다.
- `final-human-regression.log`: 실제 Workspace를 사용하는 화면 모델 시험1개를 더한 최종 소스의 **81 tests/1.865초/exit0·실패/skip0·warning0**다. 신규17개와 기존 측정/usage·저장/모델·진행/계획/새 초안 UI 및 unknown 실행 Workspace 회귀64개다. 전체 Swift suite는 아니다.
- 재컴파일에서 기존 unused-try 경고가 나왔다. red-core-permitted/red-ui-green-store 각58, green-human-ui-v2는14 warning diagnostics다. 기존 CodexSessionTests:149·ParallelWorkspaceTests:252·WorkflowPlanningRuntimeTests:49·WorkflowOrchestrationTests:311 위치이며 해당 시험은 수정하지 않았다. 최종 집합은warning0이다. 중복을 포함한 순차 별도 실행을 합산해 총 테스트 수로 표시하지 않는다.

재현 명령:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowHumanMeasurement|WorkflowMeasurementTests|WorkflowUsageMeasurementTests|WorkflowStoreTests|WorkflowModelTests|WorkflowProgressTests|WorkflowPlanningTests|WorkflowRestartDraftUITests|workflowWorkspaceShowsUnknownWithoutReplayingAndKeepsMissingUsage'
bash scripts/build-macos.sh
```

### 기존 실패·미검증과 다음 작업

- 기존 §42 최초 반영 회귀31개 중1실패/단독 통과와 §40의22개 중4실패/6 issues·각 단독 통과, P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패는 이번 사람 측정 집합과 별개다. 이번에는 이 실패를 재실행하거나 해결하지 않았다.
- 신규 저장 장애는 예외 주입이며 실제 부모 SIGKILL은 아니다. native UI/키보드/큰 글씨·새 정적 렌더·전체 Swift/Python 및 actual provider gate는 미검증이다. 전체 검증 명령은 `swift test`, `python3 -m unittest discover -s tests -v`이며 이번 변경은 Swift 사람 측정의 한정 범위여서 전체 집합은 실행하지 않았다. actual gate는 실제 모델/전송·비용 경계가 유지되어 실행하지 않았다. Mac 잠금 접근은 반복하지 않았다.
- 다음은 P7 회고 근거/요약·같은 작업 usage·회고 실패만 재시도·결과/회고 저장과 모든 자식 종료 확인 뒤 보관·개선 diff/미래 지침 version이다. P7-A 완료를 전체 P7 또는 aggregate terminal/보관 전이 완료로 표시하지 않는다. 이후 P8 성과/비교 측정/수동 A/block 공통 시간/익명 export를 이어간다.

### 릴리스·보존·인계

- `release.log`: 기본 release **3제품/앱·helper strict 서명 exit0·warning0**다. 앱97.31초/service1.42초/launcher0.07초이며 tests 전용 옵션을 release에 적용하지 않았다.
- 시작554개에서 최종560개다. 기존 source6/문서8을 수정하고 source3/test3를 추가했다. 허용 밖 변경/삭제0개, 기존 일반 파일525개·링크15개 및 최종 source/test12개 고정 hash를 확인했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`에 보존한다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 이전 미커밋을 유지한다.
- 문서8개의 로컬 링크767개와 ctx 구문/상태·diff/whitespace 검사가 통과했다. 기존 파일을 삭제하지 않았으며 다음 빌드 전 여유 공간을 다시 확인한다.
- 저장·재개방·UI/실패 처리·회귀·릴리스까지 끝난 작업 경계다. 정확한 컨텍스트 비율은 조회하지 않았다. 최종 문서/보존 검사 뒤 동일 프로젝트 local/xhigh 새 채팅으로 핵심 문서와 남은 P7/P8 요청만 전달하고 이 채팅은 편집을 멈춘다. 단일 agent/현재 checkout을 유지하며 Git 협업·새 개발 worktree/subagent·실제 모델/개인 전송·비용·사용자 checkout 반영·외부 서비스/기기/계정/게시를 수행하지 않는다.


## 44. P7-B 회고 근거 수집·저장·목록/상세 (2026-12-07)

### 구현 범위와 경계

- 실제 `회고` 메뉴 → 합성 작업 선택/현재 근거 수집 → 작업명·기간·수집 당시 상태/오류 필터 → 상세 근거 펼침/원래 작업 열기를 연결했다. `WorkflowRetrospectiveRecord`는 관찰 근거 모음이며 Codex 회고 초안이 아니다. 원인 가설/개선안 생성·개선 diff/적용·보관은 아직 없다. 전체 P7/P8 완료로 표시하지 않는다.
- 수집 요청 ID·project/workflow·원래 revision/state·수집 시각·source digest, 각 근거의 ID/출처/hash/내용을 보존한다. 결과/실패/취소·실행 명령/종료 관측·검증/검토·사람 결정/시간/설문·이벤트·원래 전달 manifest·계획/실행 usage/coverage와 조회 오류를 담는다. 현재/과거 시도와 nil/0을 구분한다. provider 답변 본문은 복제하지 않고 원래 요청/접수 참조를 남긴다. 다른 작업의 사람 기록 본문은 복사하지 않는다.
- 기존 metadata에 불변 회고 기록을 추가하고 전용 이벤트와 같은 잠금/트랜잭션으로 저장한다. 저장 직전 workflow/commands/requests/events/human revision을 대조한다. 동일 요청은 같은 결과로 수렴하고, 같은 ID의 다른 요청/오래된 원본·손상 기록/이벤트 불일치는 거절한다. 회고 이벤트를 다음 source population에서 제외해 회고가 자기 자신을 계속 복사하지 않게 했다.
- 원래 workflow/control/기한/결과/시도/명령·ContextManifest와 SQL/schema/Package/CI는 변경하지 않았다. 원래 binding의 manifest를 읽기 전용으로 대조하며 준비/제출하지 않는다. 원문/worktree를 삭제하지 않는다. 본문/경로/이유/오류는 개인 로컬 자료이며 공개 export가 아니다. 기존1MiB payload/근거512KiB 한도 초과는 저장 실패이며 조용히 자르지 않는다.
- 진행 중/미확인/실패 자료를 역사적으로 저장할 수 있다. 저장 성공이나 기존 usage의 `isFinal`은 전체 작업 성공·자식 종료·보관 승인 근거가 아니다. 이번은 일부 조회의 시점 표본이며 모든 runtime/Git 저장소를 묶은 원자적 snapshot이나 보관 직전 종료 gate가 아니다.
- UI는 저장 미확인 때 새 쓰기를 막고 원래 요청을 유지한다. `다시 조회`는 재제출하지 않고 같은 요청/작업/프로젝트/목표/상태를 대조한다. 오류면 마지막 조회 자료를 표시하고 최신 결과인 것처럼 보이지 않게 한다. 취소된 응답과 중복 클릭을 처리한다. 실제 화면 코드는 빌드했고 Workspace를 사용한 화면 모델 재개방을 시험했다. native 클릭/키보드/큰 글씨를 직접 조작한 검증은 아니다.

### 선행 실패와 검증

로그는 Git 제외 `.build/workflow-mvp-p7b-20261207/`에 보존한다. tests만 `--disable-index-store -Xswiftc -gnone`을 사용하며 release는 기본 설정이다.

- `red-core.log`: 기본 sandbox에서 SwiftPM/Clang 캐시 접근 제한으로 manifest가 실패했다. 필요한 실행 권한으로 재시도했고 자동 승인 심사 거절은 없었다. `red-core-permitted.log`는 명시 거절 stub에서 **3 tests/0.006초/exit1·3 issues**다.
- `red-store-green-core.log`: 계산3개 통과, 저장 미구현으로 **7 tests/0.115초/exit1·8 issues**다. `red-workspace-green-store.log`는 저장 통과/Workspace 미구현으로 **8 tests/0.281초/exit1·1 issue**다. `red-ui-green-workspace.log`는 Workspace 재개방까지 통과/화면 미연결로 **10 tests/0.296초/exit1·12 issues**다. 지연 취소 UI 시험은 이 red 집합에 넣지 않았다.
- `green-ui.log`: **11 tests/0.299초/exit1·2 issues**다. 새 UI fixture의 `/var` 경로가 기존 저장소의 canonical `/private/var` 규칙을 따르지 않아 `storageBlocked`였고, 가짜 응답의 임의 project/goal/state가 화면의 요청 대조에 걸렸다. fixture를 기존 정규 경로와 동일 작업 식별로 고친 `green-ui-v2.log`는 **11 tests/0.307초/exit0**다. 제품의 경로/외래 응답 gate를 완화하지 않았다.
- `red-pending-project.log`: 저장 미확인 후 읽기에서 요청 ID만 대조하고 다른 프로젝트 자료를 받아들이는 신규 회귀를 **14 tests/0.598초/exit1·2 issues**로 재현했다. 최초 요청의 작업 정보를 보존해 재조회에서도 project/goal/state를 대조하도록 고쳤다. `green-regression.log`는 **87 tests/2.003초/exit0**다.
- 원래 합성 runtime 재개방·manifest/usage와 binding 바이트 불변 시험을 추가한 `final-regression.log`는 **88 tests/2.258초/exit0·실패/skip0·warning0**다. 새15개와 기존73개이며 저장 전후3경계 예외·손상3종·동일 요청/상태 충돌·실패/취소/검증/usage 누락·다른 프로젝트 사람 자료 배제·실제 Workspace/화면 재개방·외래/취소 응답/중복을 포함한다. 전체 Swift suite가 아니다. 순차 집합의 중복 실행을 합산해 총 테스트 수로 표시하지 않는다.
- 재컴파일의 기존 unused-try 경고는 red-core-permitted58, red-store-green-core58, red-workspace-green-store50, red-ui-green-workspace60, green-ui16 diagnostics다. 기존 CodexSessionTests:149·ParallelWorkspaceTests:252·WorkflowPlanningRuntimeTests:49·WorkflowOrchestrationTests:311 위치이며 해당 시험을 수정하지 않았다. 최종 집합은warning0이다.

재현 명령:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowRetrospectiveTests|WorkflowRetrospectiveStoreTests|WorkflowRetrospectiveViewTests|WorkflowHumanMeasurement|WorkflowUsageMeasurementTests|WorkflowStoreTests|WorkflowModelTests|WorkflowProgressTests|WorkflowPlanningTests'
bash scripts/build-macos.sh
```

### 기존 실패·미검증과 다음 작업

- 이전 §42의 최초 반영31개 중1실패/단독 통과, §40의22개 중4실패/6 issues·각 단독 통과 및 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 이번 검사로 해결하거나 재실행하지 않았다.
- 저장 장애 시험은 예외 주입이며 부모 SIGKILL은 아니다. native UI·키보드·큰 글씨·새 정적 렌더·전체 Swift/Python·actual provider gate는 미검증이다. 한정 Swift 회고 범위라 전체 집합은 실행하지 않았으며 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다. actual gate는 실제 모델/전송·비용 경계를 유지해 실행하지 않았다. Mac 잠금 접근을 반복하지 않았다.
- 다음은 **합성 Codex 회고 초안·관찰/원인 가설·유효한 근거 인용·같은 작업 회고 usage 귀속·회고만 재시도**다. 현재 usage에는 회고 호출이 없으며 관련 집계를 후속에서 확장해야 한다. 저장된 과거 표본을 새 실행 권한으로 사용하지 않는다.
- 이어 결과/회고 저장과 모든 제공자/검증/반영/E2E 자식 종료 확인 뒤 보관, 개선 diff·적용/보류/제외·미래 지침 version을 실제 사용자 흐름에 연결한다. 원래 실패/기한/횟수·ContextManifest·원문/worktree를 유지한다. 이후 P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export를 진행한다.

### 릴리스·보존·인계

- `release.log`: 기본 release **3제품/앱·helper strict 서명 exit0·warning0**다. 앱102.97초/service1.48초/launcher0.07초이며 tests 전용 옵션을 release에 적용하지 않았다.
- 시작560개에서 최종567개다. 기존 source7/문서7을 수정하고 source4/test3를 추가했다. 허용 밖 변경/삭제0개, 기존 일반 파일531개·링크15개와 최종 source/test14개 고정 hash를 확인했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`에 보존한다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 유지한다.
- 문서7개의 로컬 링크768개와 ctx 구문/상태·diff·변경 파일 whitespace 검사가 통과했다. release 후 여유 공간은 약629MiB이며 다음 빌드 전에 다시 확인한다. 기존 파일은 삭제하지 않았다.
- 근거 수집/저장·Workspace/화면·실패 수정·회귀/릴리스까지 끝난 작업 경계다. 정확한 컨텍스트 비율은 조회하지 않았다. 프로젝트의 새 세션 규칙에 따라 같은 프로젝트 local/xhigh 새 채팅으로 핵심 문서와 P7 생성 이후 요청만 인계하고 이 채팅은 편집을 멈춘다. 전체 대화 fork·새 개발 worktree/subagent·실제 모델/전송·비용·사용자 checkout 반영/외부 서비스/게시·Git 협업·Mac 잠금 접근을 하지 않는다.


## 45. P7-C 합성 Codex 회고 초안·인용 검증·usage·실패만 재시도 (2026-12-07)

### 구현 범위와 경계

- 실제 `회고` 화면에서 저장된 근거 선택 → `합성 Codex 초안 생성` → 관찰/미확정 원인 가설 → 인용 근거 펼침을 연결했다. 실패한 회고만 재시도하며 원래 작업/계획/실행 명령·결과·기한·횟수·ContextManifest를 수정하지 않는다. 입력 한도를 포함한 부분 구현이며 P7 전체/P8 완료가 아니다.
- Core의 별도 request/call/draft는 근거 record ID/digest와 요청 ID/실패한 이전 호출을 고정한다. 관찰별 citation은 근거 ID/hash와 body의 정확한 구절을 확인하고 가설은 유효한 관찰 ID만 참조한다. 자동 검사는 출처와 구절의 일치이며 주장의 의미·인과를 검증하지 않는다. 원래 근거를 성공/완료로 바꾸지 않는다.
- Runtime의 별도 generator/runtime은 기존 합성 Codex 읽기 전용 어댑터·OS sandbox·usage collector를 이용한다. 명시된 회고 registration만 허용하고 실제 모델/개인 원문 전송·비용 경계는 유지한다. 기존 launch 설정에 optional `retrospectiveRegistrations`를 추가했으며 기존 project/scope/manifest의 바이트나 SQL/schema를 변경하지 않는다.
- 호출 예약·해결과 전용 이벤트를 기존 metadata의 같은 트랜잭션에 저장한다. 같은 ID는 다시 실행하지 않으며 새 retry는 같은 근거의 실패한 호출에만 연결한다. active/unknown은 예약·새 계획/단계 제출을 차단한다. 저장 미확인 뒤에는 원래 요청을 조회한다.
- 원래 binding·journal identity·receipt·run/child identity·종료·원래 응답을 대조해 회고 완료/실패/미접수를 판단한다. 응답 저장 직전 예외는 원래 journal 응답에서 복구한다. binding/자식 부재나 미확인 상태는 자동 재제출/강제 해제하지 않는다. 부모 SIGKILL과 수동 미확인 해제 UX는 이번 시험/구현이 아니다.
- 실패·재시도를 포함한 회고 usage를 같은 workflow에 집계하고 호출별 원기록/coverage를 보존한다. Workspace 상세/사용량 화면과 다음 회고 근거 수집에도 포함한다. 실패 후 정상 재시도 fixture의120+120=240 입력 토큰을 확인했다. 누락은0이 아니며 `usage.isFinal`은 전체 자식 종료·보관 승인과 별개다.
- **입력은 기존32KiB 한도**다. 저장 가능한 근거가 이를 넘으면 전체 근거를 보존한 채 예약/호출 전에 실패하며 자르지 않는다. 큰 workflow의 분할 생성/부분 초안 합성은 미구현이다. 한도 이내 fixture 성공을 대형 완료 작업의 전체 회고 성공으로 일반화하지 않는다. 호출 기한은 새600초이며 단조 대기 시간도600초 이하로 제한한다. 벽시계 역행 자체의 시간 주입 시험은 수행하지 않았다.
- 새로운 초안/근거·가설·오류·경로·수동 이유는 개인 로컬 자료다. 공개 export/게시를 하지 않았으며 후속 allowlist serializer에서 제외해야 한다. 원문/worktree 파일 삭제·원래 실패 제거·전체 aggregate terminal/archived 전이는 없다.

### 선행 실패와 검증

로그는 `.build/workflow-mvp-p7c-20261207/`에 있다.

- 기본 sandbox의 `red-core.log`는 기존 Swift module cache 쓰기 거절로 manifest 단계에서 실패했다. 승인된 검증의 캐시 접근으로 재실행했다. 기능 실패나 실제 테스트 실행으로 해석하지 않는다.
- `red-core-permitted.log`는 아직 없는 request/draft API, `red-runtime.log`는 아직 없는 retrospective usage reader 인자, `red-workspace.log`는 아직 없는 Workspace 생성 메서드의 **컴파일 실패**다. `red-generation.log`/`green-generation.log`는 Swift Testing 매크로의 throwing property autoclosure 배치, `green-workspace.log`/`red-ui.log`는 short-circuit `||` 전체의 `try` 누락을 고친 기록이다. 이 로그들은 실행된 red assertion/행동 회귀로 주장하지 않는다.
- `green-runtime.log`: **8 tests/1.156초/exit0**, `green-ui.log`: **27 tests/1.742초/exit0**, `regression.log`: **123 tests/11.197초/exit0**, `final-regression.log`: **124 tests/10.921초/exit0**다. 모두 실제 실행 실패/skip0이며 순차 집합의 중복을 합산하지 않는다.
- 단조 대기 시간을 벽시계 잔여와600초 중 작은 값으로 제한한 최종 `final-timeout-regression.log`는 **124 tests/10.720초/exit0·실패/skip0·warning0**다. 새16개와 기존108개다. 실제 합성 Codex 읽기 전용 프로세스·정상/잘못된 인용/usage 누락·응답 저장 전 예외·미접수·재개방·실패/재시도240토큰·원래 작업 불변, 실제 등록 Workspace와 UI 모델, 예약/결과 각 저장 전후3경계 예외, 손상3종, 미확인 호출·중복/외래·취소 응답·초과 입력 보존·기존 실행과의 제출 차단을 포함한다.
- 기존 unused-try 재컴파일 경고는 `red-core-permitted`8, `red-runtime`64, `green-runtime`50, `green-ui`16 diagnostics다. 기존 CodexSession/ParallelWorkspace/WorkflowPlanningRuntime/WorkflowOrchestration 시험 위치이며 해당 코드를 수정하지 않았다. 최종 관련 두124개 집합과123개 집합은warning0이다.

재현 명령:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowRetrospective|WorkflowUsageMeasurementTests|WorkflowSchedulerTests|WorkflowPlanningServiceTests|WorkflowPlanningWorkspaceTests|WorkflowProgressTests|WorkflowPlanningTests|WorkflowHumanMeasurement|WorkflowStoreTests|WorkflowModelTests'
bash scripts/build-macos.sh
```

### 기존 실패·미검증과 다음 작업

- 이전 §42 최초 반영31개 중1실패/단독 통과, §40의22개 중4실패/6 issues·각 단독 통과 및 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패는 재실행하거나 해결하지 않았다.
- 저장 장애는 예외 주입이며 부모 SIGKILL이 아니다. UI 모델 시험은 native 클릭/키보드/큰 글씨/정적 렌더가 아니다. 전체 Swift/Python suite와 actual provider gate는 미검증이다. 재현 명령은 `swift test`, `python3 -m unittest discover -s tests -v`이며 이번 한정 Swift 변경에는 관련 회귀를 실행했다. actual gate는 실제 모델·전송·비용 경계로 실행하지 않았다. Mac 잠금 접근도 하지 않았다.
- 다음은 결과/회고 저장과 모든 provider/검증/반영/E2E·**새 회고 runtime** 자식 종료 근거 뒤 보관이다. pending 회고·사용량 정산을 전체 종료로 오해하지 않는다. 이어 개선 diff·적용/보류/제외·미래 지침 version을 실제 화면에 연결하고 P8 성과/비교·수동 A/block 시간·사전 배분·익명 export를 진행한다.

### 릴리스·보존·인계

- `release.log`는 첫124개 회귀 뒤 기본 release3제품/앱·helper strict서명 exit0·warning0이다. 단조 제한의 마지막 보정 뒤 `final-release.log`로 다시 검증한다. 최종 결과와 보존 검사는 아래에 기록한다.

- `final-release.log`: 최종 기본 release **3제품/앱·helper strict서명 exit0·warning0**다. 앱43.72초/service1.04초/launcher0.07초이며 tests 전용 옵션을 release에 적용하지 않았다. 첫 release는 앱107.16초/service1.53초/launcher0.07초였으며 반복 시간을 합산해 성능 수치로 쓰지 않는다.
- 시작567개에서 최종576개다. 기존 source/test11개·문서7개를 수정하고 source5/test4개를 추가했다. 허용 밖 변경/삭제0개, 기존 일반 파일534개·링크15개 및 최종 source/test20개 고정 hash를 확인했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`에 보존한다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다.
- 문서7개의 로컬 링크773개·ctx 구문/상태·diff·변경 파일 whitespace 검사도 통과했다. 최종 release 후 여유 공간은 약606MiB이며 다음 빌드 전 다시 확인한다. 기존 파일을 삭제하지 않았다.
- 회고 생성/usage·재시도·Workspace/화면·회귀/릴리스/보존을 마친 작업 경계다. 정확한 컨텍스트 비율은 조회하지 않았다. 프로젝트 규칙에 따라 같은 프로젝트 local/xhigh 새 채팅으로 핵심 문서와 남은 P7/P8 요청만 인계하고 이 채팅은 편집을 멈춘다. 전체 대화 fork·새 개발 worktree/subagent·실제 모델/전송·비용·사용자 checkout 반영·외부 서비스/기기/계정/게시·Git 협업·Mac 잠금 접근을 하지 않는다.

## 46. P7-D 명시 보관·종료 근거 대조·활성/보관 목록 (2026-12-07)

### 구현 범위와 경계

- 실제 회고 상세의 `보관 조건 확인 → 세션 보관`, 좌측 `활성 / 보관됨` 목록을 Workspace/저장소에 연결했다. 보관 후에도 원래 작업·회고·usage 상세를 연다. 이번에는 **명시 보관**이며 설계의 완료 후 자동 보관은 아직 연결하지 않았다. P7 전체/P8 완료가 아니다.
- `WorkflowArchivePreview`는 같은 workflow/revision·근거 record/완료 회고 call ID와 digest·현재 source digest·반영 intent/journal·E2E·종료 proof를 고정한다. 저장된 근거가 현재 workflow/반영/E2E와 일치해야 한다. 반영과 E2E가 정확히 완료되지 않았거나 회고가 없거나 실패/진행/unknown이면 보관하지 않는다. usage final·citation 성공으로 전체 종료를 대신하지 않는다.
- 계획의 모든 호출, 원래 실행 command, 코드/후보 검증과 과거 runner 기록, 반영 intent 교체 이력, 현재/교체된 E2E, 모든 회고 호출의 원래 종료 근거를 조회한다. 미접수는 원래 binding/journal 증거로만 인정한다. 기존 사람 종료 확인은 정확한 원기록에 묶여야 하며 살아 있는 자식을 해제하지 않는다.
- `WorkflowArchiveRecord`와 이벤트를 기존 metadata 트랜잭션으로 저장한다. SQL/schema·원래 aggregate/control/기한/횟수/결과·ContextManifest는 바꾸지 않는다. 저장 전 다시 대조한 preview와 source CAS를 사용하고 같은 작업의 보관은 기존 receipt로 수렴한다. 저장 예외는 store를 기존 정책대로 격리하며 재개방/원래 저장 조회로 확인한다. 파일 삭제·원래 실패의 성공 변경은 없다.
- 보관 작업은 새 예약/회고 호출·기한 관측·재개방의 일시정지 복원에서 제외한다. feed는 보관 ID와 이벤트/작업을 같은 store lock에서 읽고 활성 목록만 필터링한다. 보관 목록·원래 상세/회고/usage·사람 측정 이력은 남는다.
- 화면 모델은 요청 ID·원래 preview/작업과 응답을 대조한다. 불확실한 쓰기/취소는 저장 성공으로 표시하지 않고 재조회 전 재제출을 차단한다. 다른 작업으로 연결된 같은 요청 ID도 수용하지 않는다.
- **기존 회고 입력32KiB 한도는 그대로다.** 정상 보관 통합 시험은 원래 workflow/반영/E2E를 담은 작은 시험 전용 근거를 저장한 뒤 실제 합성 회고 프로세스를 호출했다. 전체 collector의 모든 기록을 넣은 대형 완료 workflow의 생성/보관 성공이 아니다. 제품에서 전체 근거가 한도를 넘으면 이전과 같이 예약 전에 거절하며 자르지 않는다.
- 보관 receipt/proof는 원래 결과·로컬 경로·이유를 포함할 수 있는 개인 로컬 자료다. 공개 export를 하지 않았고 후속 allowlist serializer에서 제외해야 한다.

### 실제 검증과 선행 실패

로그는 `.build/workflow-mvp-p7d-20261207/`에 있다.

- `red-api.log`는 기본 sandbox의 Swift module cache 쓰기 거절이며 시험 실행이 아니다. `red-api-permitted.log`는 새 API 부재 컴파일 실패다. `green-api`, `green-workspace`, `green-archive`~`green-archive3`의 컴파일 실패는 메서드 삽입 위치/`try` 누락·시험 fixture의 타입 추론/사용할 수 없는 memberwise 초기화 문제를 고친 과정이다. 행동 assertion red로 주장하지 않는다.
- 첫 `green-workspace2.log`는 **3 tests 중2통과·1실패/54.715초/exit1·1 issue**, `archive-diagnostic.log`는 같은 **3 tests 중2통과·1실패/54.430초/exit1·2 issues**다. 두 번째의 추가 issue는 실패 단계 진단이다. 원인은 fixture가 첫 재개방의 정상 일시정지 복원 전에 근거를 저장한 것이었다. workflow/revision이 바뀐 오래된 근거는 gate가 거절하는 것이 맞다. 정상 시험을 실제 복원 후 근거 수집으로 바꾸었으며 현재성 gate를 완화하지 않았다.
- 위 두 재컴파일 로그의 기존 unused-try 경고는 각각62/8 diagnostics다. 기존 CodexSession/ParallelWorkspace/WorkflowPlanningRuntime/WorkflowOrchestration 등 위치이며 해당 시험을 수정하지 않았다. 최종 새/관련 집합에는 warning이 없다.
- `green-archive4.log`: **8 tests/57.970초/exit0·실패/skip0·warning0**. 정상 보관/재개방·저장 전후3경계 예외·손상3종·pending/오래된 source·화면 중복/외래/취소를 확인했다. parameter cases는 Swift Testing이 보고한 test 수와 별도로 표기하며 중복 실행 수를 합산하지 않는다.
- `regression.log`: **119 tests/67.643초/exit0·실패/skip0·warning0**. 실제 등록 Workspace에서 합성 계획/구현/검토·반영/E2E·회고를 실행한 뒤, 계획 child·구현 child·회고 child·validation record·반영 journal·E2E journal의6종 근거를 각각 임시 이동하면 저장이 차단되는지 확인했다. 원래 파일을 되돌린 정상 경로는 보관/재개방 후 원래 결과와 회고 호출을 유지했다. 이는 합성 fixture 파일 누락 시험이며 부모 SIGKILL이 아니다.
- 추가 `red-foreign-workflow.log`: **2 tests 중1통과·1실패/0.011초/exit1·1 issue·warning0**다. UI가 재조회 시 같은 요청 ID의 다른 workflow 응답을 무시하고 pending을 해제하는 **행동 assertion 실패**를 재현했다. 요청 ID/원래 preview 대조를 추가하여 미확인 상태를 유지하도록 수정했다.
- 수정 후 최종 `final-regression.log`: **119 tests/67.155초/exit0·실패/skip0·warning0**. 새8개 test 함수(매개변수 사례 포함)와 기존111개이며 위 외래 workflow·6종 근거 누락·저장/재개방을 포함한다. 회고·usage·event feed·store/model·계획 service·진행/반영 상태·사람 측정 회귀를 함께 실행했다.

재현 명령:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowArchive|WorkflowRetrospective|WorkflowUsageMeasurementTests|WorkflowEventFeedTests|WorkflowStoreTests|WorkflowModelTests|WorkflowPlanningServiceTests|WorkflowProgressTests|WorkflowDeliveryProgressTests|WorkflowHumanMeasurement'
bash scripts/build-macos.sh
```

### 남은 범위

- 자동 보관과 보관 오류/회고 결과의 분리·화면 갱신, 개선 diff·적용/보류/제외·미래 지침 version, P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export는 미구현이다. 대형 근거의 분할 회고 생성/검증·usage 귀속과 미확인 회고 호출의 명시 복구 UX도 후속이다.
- 이전 §42 최초 반영31개 중1실패/단독 통과, §40의22개 중4실패/6 issues·각 단독 통과 및 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 이번 통과로 해결하거나 합치지 않는다.
- native 클릭/키보드/큰 글씨/새 정적 렌더·부모 SIGKILL·전체 Swift/Python suite·actual provider gate는 실행하지 않았다. 관련 Swift 변경 범위의 합성 회귀를 실행했다. 전체 재현 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다. 실제 모델/추가 개인 원문 전송·비용·사용자 checkout 반영·외부 서비스/기기/계정/게시·Git 협업 경계를 유지하고 Mac 잠금 접근을 하지 않았다.

### 릴리스·보존·인계

- `release.log`: 최종 기본 release **3제품/앱·helper strict서명 exit0·warning0**다. 앱108.76초/service1.49초/launcher0.08초이며 tests 전용 옵션을 release에 적용하지 않았다. 이후 소스/시험을 수정하지 않았고19개 고정 hash를 대조했다.
- 시작 대조 파일570개에서576개다. 이번 source3/test3개를 추가하고 기존 source13개·문서7개를 수정했다. 초기 목록에서 제외된 디렉터리 심볼릭 링크6개는 직전 P7-C `final-files.json`과 현재 target을 별도로 대조했다(`directory-link-preservation.json`). 이를 포함한 전체 경로는 **576→582개**이며 허용 밖 변경/삭제0개다. 기존 일반 파일541개와 링크15개를 보존했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`에 대조 근거를 남겼다.
- 문서7개 로컬 링크778개·ctx 구문/상태·diff·변경 파일 whitespace 검사가 통과했다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다. 최종 release 후 여유 공간은 약574MiB이므로 다음 빌드 전 다시 확인한다. 기존 파일은 삭제하지 않았다.
- 구현·실패 원인 대조·회귀·릴리스·보존을 마친 작업 경계에서 프로젝트 규칙에 따라 같은 프로젝트 local/xhigh 새 채팅으로 남은 자동 보관·개선/P8을 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 기존 채팅은 파일 편집을 멈추며 전체 대화 fork·새 개발 worktree/subagent·실제 모델/전송·비용·사용자 checkout 반영·외부 서비스/기기/계정/게시·Git 협업·Mac 잠금 접근을 하지 않는다.

## 47. P7-E 완료 회고 후 자동 보관·결과 분리·화면 갱신 (2026-12-07)

### 구현 범위와 경계

- Workspace의 회고 생성/원래 호출 확인에서 완료 회고를 얻은 뒤 P7-D의 같은 gate로 자동 보관한다. 원래 workflow/revision·저장된 결과/반영/E2E·완료 회고·모든 계획/구현/검증/반영/E2E/회고 자식 종료 proof를 그대로 대조한다. 자동 요청은 회고 call ID를 사용하고 명시 보관과 같은 저장 경로/기존 receipt로 수렴한다.
- 보관 예외는 이미 저장된 회고와 개발 결과를 실패로 바꾸지 않는다. 완료 call을 반환하고 별도 Workspace issue로 보관 확인을 안내한다. 저장 격리 오류가 발생하면 회고/보관 조회에 오류를 표시하며 재개방 후 원래 call/receipt를 확인한다. 오류를0건/성공 보관으로 처리하지 않는다. 자동 보관 오류 안내는 세션 내 관측값이며 영속 실패 이력은 아니다.
- 초안 모델이 보관 모델을 소유하고 실제 SwiftUI 보관 뷰가 관측한다. 생성/호출 조회/종료 확인 뒤 receipt를 다시 읽는다. 이전 보관 조회 중 새 요청이 도착하면 버리지 않고 완료 후 다시 읽는다. 보관 조회 실패는 회고 성공 표시를 바꾸지 않는다. 활성/보관 목록은 기존 Workspace feed/snapshot 경로로 갱신한다.
- 읽기 전용 load/open은 제공자·자동 보관 쓰기를 재실행하지 않는다. 회고 저장과 보관 사이에서 앱이 중단되었거나 저장이 미확인이면 원래 call/receipt를 조회한 뒤 기존 명시 보관으로 복구한다. 명시적인 원래 완료 호출 refresh는 동일 gate로 보관만 재시도할 수 있다.
- SQL/schema·공개 메서드 반환형·원래 aggregate/control/결과/기한/횟수·ContextManifest는 바꾸지 않는다. 원문/worktree 삭제가 없다. 내부 등록 Workspace open에 기존 store fault closure를 전달할 수 있게 하여 실제 보관 저장 장애를 시험했다. 기본 closure는 no-op이다.
- 기존32KiB 회고 입력 한도는 그대로다. 정상 완료 통합 시험은 P7-D처럼 원래 workflow/반영/E2E를 담은 작은 시험 전용 근거를 사용했다. 전체 collector의 큰 완료 근거 생성 성공을 주장하지 않는다. 초과 입력은 자르지 않고 예약 전에 거절한다.

### 실제 검증과 선행 실패

로그는 `.build/workflow-mvp-p7e-20261207/`에 있다.

- `red.log`: 기본 sandbox에서 Swift 사용자 캐시 접근이 거절되어 manifest 컴파일에 실패했다(exit1). 행동 테스트 실행이 아니다. 기존 캐시 접근을 허용한 아래 명령으로 이어갔다.
- `red-permitted.log`: **4 tests 중2통과·2실패/63.363초/exit1·5 issues·warning0**. 자동 보관 receipt 부재와 보관 실패 안내 부재, 회고 화면의 receipt 재조회 누락을 행동 assertion으로 재현했다. issues 중1개는 같은 실패의 통합 단계 진단이다.
- 최초 수정의 `green.log`: **12 tests/63.429초/exit0·실패/skip0·warning0**. 실제 합성 자동/명시 보관, 원래 결과/재개방, 저장소/화면 회귀가 통과했다.
- `red-ui-race.log`: **4 tests 중3통과·1실패/0.014초/exit1·1 issue·warning0**. 오래된 보관 조회를 중단점에서 대기시키고 그 사이 회고를 완료하면, busy guard가 새 조회 요청을 버려 보관 표시가 비어 있는 동시성 문제를 재현했다. 새 조회를 대기시켜 기존 조회 뒤 다시 읽도록 수정했다.
- `green-ui.log`: **8 tests/0.020초/exit0·실패/skip0·warning0**. 위 겹친 조회, 완료/처리 중 회고의 refresh, 보관 조회 오류와 회고 성공 분리, 기존 외래 응답/취소/미확인 UI 회귀를 확인했다.
- 최종 `regression.log`: **123 tests/84.480초/exit0·실패/skip0·warning0**. 기존119개와 새 UI test 함수4개다. Swift Testing의 parameter 사례는 별도 실행 수로 합산하지 않는다. 실제 등록 Workspace의 계획/구현/검토·반영/E2E·회고 후 자동 보관, 명시 보관, 원래 call 중복/재개방을 확인했다.
- 같은 통합 시험에서 계획 child·구현 child·회고 child·validation record·반영 journal·E2E journal의6종 근거 누락을 명시 보관과 자동 보관 모두에서 차단했다. 회고 call은 완료로 유지된다. 누락 파일을 복구한 뒤 보관은 한 receipt로 수렴하고 별도 보관 오류가 지워진다.
- 등록 Workspace의 보관 저장 `afterRecordWrite / beforeCommit / afterCommit`3경계에 예외를 주입했다. 원래 완료 call의 refresh는 그대로 성공 결과를 반환하고, 격리된 저장소의 조회는 실패했다. 재개방 후 원래 workflow/회고를 보존하며 commit 전에는 보관0건, commit 후에는1건을 확인했다. 이는 예외 주입이며 부모 SIGKILL이 아니다.
- 실제 `WorkflowArchiveView`를 같은 모델에 연결해 생성 전/후 정적 이미지를 비교하고, AppModel refresh 후 활성0/전체1/보관 ID 유지도 검사했다. `archive-before.png`, `archive-after.png`에서 보관 안내→날짜/보관됨·원래 기록 보존 문구로 바뀌는 것을 직접 확인했다. **ImageRenderer는 기본 macOS 버튼/진행 표시를 placeholder로 출력했다.** 따라서 문구/상태 정적 갱신 범위이며 native 버튼 외형·클릭·키보드/큰 글씨 통과가 아니다.

재현 명령:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowArchive|WorkflowRetrospective|WorkflowUsageMeasurementTests|WorkflowEventFeedTests|WorkflowStoreTests|WorkflowModelTests|WorkflowPlanningServiceTests|WorkflowProgressTests|WorkflowDeliveryProgressTests|WorkflowHumanMeasurement'
# 이미 존재하는 출력 디렉터리를 지정하면 정적 문구 렌더 PNG도 보존한다.
PLOC_WORKFLOW_ARCHIVE_RENDER_DIRECTORY="$PWD/.build/workflow-mvp-p7e-20261207" swift test --disable-index-store -Xswiftc -gnone --filter archiveViewRendersSavedReceiptAndAppRefreshesActiveList
bash scripts/build-macos.sh
```

### 남은 범위

- P7의 개선 diff·적용/보류/제외·미래 지침 version과 P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export는 미구현이다. 대형 근거의 분할 회고 생성/검증·usage 귀속과 미확인 회고 호출의 명시 복구 UX도 후속이다. 회고/초안/보관 receipt/proof·원문/경로/수동 이유/오류는 공개 export에서 제외한다.
- 이전 §42 최초 반영31개 중1실패/단독 통과, §40의22개 중4실패/6 issues·각 단독 통과 및 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 이번 통과로 닫지 않는다.
- native UI 외형/클릭/키보드/큰 글씨·부모 SIGKILL·전체 Swift/Python suite·actual provider gate는 실행하지 않았다. 관련 Swift 변경의 합성 회귀를 실행했다. 전체 재현 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다. 실제 모델/추가 개인 원문 전송·비용·사용자 checkout 반영·외부 서비스/기기/계정/게시·Git 협업·Mac 잠금 접근은 하지 않았다.

### 릴리스·보존·인계

- `release.log`: 최종 기본 release **3제품/앱·helper strict서명 exit0·warning0**다. 앱86.01초/service1.52초/launcher0.09초이며 tests 전용 옵션을 release에 적용하지 않았다. 이후 소스/시험을 수정하지 않았다. `source-freeze.json`에 이번 source7/test3개의 hash를 고정했다.
- 시작/최종 경로는582개로 같다. 이번 source7/test3·문서7개만 수정했으며 새 source/시험 파일은 없다. 허용 밖 변경/삭제0개이며 기존 일반 파일550개·심볼릭 링크15개를 보존했다. `baseline.json`, `preservation.json`, `final-files.json`, `final-status.txt`로 대조했다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다.
- 문서7개 로컬 링크783개, ctx 구문/상태·diff·변경 파일 whitespace 검사가 통과했다. 릴리스 직후 여유 공간은 약571MiB이며 다음 빌드 전 다시 확인한다. 기존 파일을 삭제하지 않았다.
- 구현·동시성 재현/수정·장애 회귀·릴리스 검증이 누적된 작업 경계에서 프로젝트 규칙에 따라 같은 프로젝트 local/xhigh 새 채팅에 개선/미래 지침·P8을 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 기존 채팅은 파일 편집을 종료하고 모든 미커밋을 보존한다. 새 개발 worktree/subagent·실제 모델/추가 전송·비용·사용자 checkout/외부 서비스/기기/계정/게시·Git 협업·Mac 잠금 접근은 하지 않는다.


## 48. P7-F 회고 개선 diff·판단 이력·미래 작업 지침 버전 (2026-12-07)

### 구현 범위와 경계

- 실제 회고 상세에 근거 선택 → 사람이 추가 절차/제안 이유 작성 → 개선안 저장 → 현재 프로젝트 추가 절차와의 diff → 확인 체크 후 적용/보류/제외를 연결했다. 모델이 개선안을 자동 제안하는 기능은 추가하지 않았다. 적용된 절차는 누적되며 기존 필수 지침/권한을 교체하지 않는다. 적용/제외는 해당 개선안의 최종 판단이며 기존 적용문 수정/철회는 후속이다.
- 제안은 프로젝트/원래 작업/회고 ID·회고 digest·선택 근거 ID/digest에 묶인다. 별도 immutable 명령/판단·시각/요청 ID와 이벤트를 기존 metadata 트랜잭션으로 저장한다. 프로젝트별 revision CAS·중복 요청·참조/손상 검증을 사용한다. SQL/schema와 원래 workflow/control·결과/시도/기한·ContextManifest를 수정하지 않는다.
- 적용된 제안 순서가 프로젝트 추가 절차 v1/v2가 된다. 새 작업/실패 후속/만료 작업 초안을 만들 때 그 시점의 버전을 `WorkflowPlanningScope.improvementVersion`에 고정한다. nil은 기존 등록 지침 그대로다. 원래 등록 configuration digest/경로/검증 ID/reviewEnabled와 필수 지침을 유지하고 추가 절차만 덧붙인다. 계획/검토·실행 bridge·재개방에서 저장 버전의 같은 prefix를 재구성해 대조한다. 새 제안 적용이 기존 작업의 scope/manifest를 바꾸지 않는다.
- 화면은 외래 응답·취소·저장 미확인·역행 조회를 차단한다. 결과 미확인 뒤 쓰기를 재제출하지 않고 원래 ID를 조회한다. 저장 확인 시 입력 폼을 비워 같은 제안을 실수로 다시 저장하는 경로도 막았다. 프로젝트 등록이 없으면 저장 이력만 읽는다. 재개방/조회는 모델 호출이나 지침 적용을 재실행하지 않는다.
- 제안 본문/이유는 각각4KiB 한도다. 누적된 추가 절차도 기존32KiB context 한도에 포함되며 초과분을 자르지 않는다. 권한/허용 경로/도구/검증 gate는 코드로 유지한다. 추가 문구의 의미적 타당성이나 상호 모순을 자동 판정하지 않으며 사람이 diff를 확인한다. 이력·본문·이유·원래 회고/근거/경로는 공개 export에서 제외해야 한다.

### 실제 검증과 선행 실패

로그는 `.build/workflow-mvp-p7f-20261207/`에 있다.

- `red.log`: 기본 sandbox의 Swift 사용자 캐시 쓰기 거절로 manifest 컴파일 실패(exit1). 테스트 실행이 아니다. 기존 캐시 접근을 허용한 `red-permitted.log`는 **1 test/1실패·1 issue/0.006초/exit1**로 저장된 새 버전 필드가 Codable 왕복에서 유실되는 행동을 확인했다.
- 첫 `green-core-store.log`는 새 event의 SwiftUI switch 분기와 시험 fault enum 이름 누락으로 컴파일 실패했다. 이를 보완한 `red-workspace.log`는 **6 tests/5통과·1실패·2 issues/4.360초/exit1**로 실제 새 작업에 추가 절차/버전이 전달되지 않는 것을 확인했다.
- `green-workspace.log`: **10 tests/6.641초/exit0**, `green-ui.log`: **13 tests/4.331초/exit0**다. 원래 작업 보존·새 계획/실행 manifest·재개방과 기존 계획 회귀, 화면 저장/판단/미확인 복구를 검증했다.
- 확장 `regression.log`: **151 tests/150통과·1실패·1 issue/120.155초/exit1·warning0**다. `workflowFailureFollowUpCreatesOneDraftAndRestoresWithoutExecution`가 기존30초 후보 검토 대기 뒤 `detail.reviews.first?.request == nil`로 실패했다(49.528초). 새 후속 초안/지침 생성 전의 실패다. 동일 소스의 `followup-isolated.log`는 **1 test/57.115초/exit0·warning0**다. 단독 통과만으로 결합 실패의 원인을 확정하거나 해결했다고 하지 않는다. 시간 제한/검사/제품 코드는 이 실패 때문에 완화하지 않았다.
- `red-unregistered.log`: **1 test/1실패·2 issues/0.007초/exit1**로 등록 없는 프로젝트의 저장 UI 활성화를 재현했다. 지원 프로젝트 조회/읽기 전용 표시를 연결한 `final-focused.log`는 **64 tests/7.758초/exit0**다.
- `red-readback-form.log`: **1 test/1실패·1 issue/0.008초/exit1**로 저장 확인 뒤에도 원래 입력이 남아 다시 저장 가능한 경계를 재현했다. 저장 확인 시 폼을 비우고 원래 제안을 선택하도록 수정했다.
- 최종 `final-regression.log`: **64 tests/7.379초/exit0·실패/skip0·warning0**다. 신규12개와 기존52개다. parameter 사례는 별도 테스트 수로 합산하지 않는다. 신규 검사는 같은 revision의 동시 명령1회 저장, 같은 ID 재조회, 보류/제외/적용, 근거 변조/외래 프로젝트·손상 이력, 저장 `afterRecordWrite/beforeCommit/afterCommit`3경계 예외, 외래/취소 응답·역행 조회·등록 부재·미확인 복구를 포함한다.
- 등록 Workspace에서 v1 적용 전 작업의 scope 보존, v1의 실제 합성 계획·검토/구현 준비 manifest, v2 적용 후 v1 manifest/재개방 불변과 새 v2 작업을 확인했다. 합성 provider/시험용 Git 공간만 사용했다. 확장 회귀의 기존 planning 부모 SIGKILL 시험은 통과했지만 **신규 개선 이력 저장의 부모 SIGKILL 검증은 아니다**.
- `improvement-before.png`, `improvement-after.png`에서 실제 SwiftUI의 추가 diff → 적용 버전/판단 시각 변화를 직접 확인했다. 기본 macOS 버튼/toggle이 ImageRenderer placeholder이므로 문구/상태 정적 확인이며 native 외형·클릭/키보드/큰 글씨 통과가 아니다.

재현 명령:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowImprovement|WorkflowContextTests|WorkflowPlanningWorkspaceTests|WorkflowRetrospectiveViewTests|WorkflowRetrospectiveDraftViewTests|WorkflowArchiveViewTests|WorkflowStoreTests|WorkflowModelTests'
swift test --disable-index-store -Xswiftc -gnone --filter workflowFailureFollowUpCreatesOneDraftAndRestoresWithoutExecution
# 기존 출력 디렉터리를 지정하면 정적 문구 PNG를 보존한다.
PLOC_WORKFLOW_IMPROVEMENT_RENDER_DIRECTORY="$PWD/.build/workflow-mvp-p7f-20261207" swift test --disable-index-store -Xswiftc -gnone --filter improvementViewRendersDiffAndAppliedVersion
bash scripts/build-macos.sh
```

### 남은 범위

- 다음은 P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export다. 실제 모델 smoke/파일럿·개인 원문 전송/비용/사용자 checkout 반영·서비스/기기/계정/게시 경계는 그대로다. 새 개발 worktree/subagent·commit/push/PR/merge는 만들지 않았다.
- P7의 기존32KiB 초과 대형 회고 분할/생성·usage 귀속, binding 부재/unknown 호출의 명시 복구 UX는 남아 있다. 추가 절차를 자동 생성하거나 이미 적용한 절차를 수정/철회하는 UI도 이번 범위가 아니다. 전체 P7/P8 완료로 확대하지 않는다.
- 위151개 결합 실패 및 이전 §42·§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패는 미해결이다. native UI·신규 저장 부모 SIGKILL·전체 Swift/Python suite·actual provider gate는 미검증이다. 전체 재현은 `swift test`, `python3 -m unittest discover -s tests -v`다. Python 소스/시험 변경은 없다.


### 릴리스·보존·인계

- `release.log`: 기본 release3제품·앱/helper strict서명 **exit0·warning0**다. 앱110.68초/service1.53초/launcher0.07초이며 테스트 전용 compiler 옵션을 release에 적용하지 않았다. 최종 소스/시험14개의 hash는 `source-freeze.json`에 고정했다.
- 시작582→최종589개 경로다. 기존 source7·문서7개를 수정하고 source3/test4개를 추가했다. 삭제/허용 밖 변경0, 기존 일반 파일553개·심볼릭 링크15개와 고정한 source/test14개를 보존했다. `baseline.json`, `preservation.json`, `final-files.json`, `final-status.txt`가 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다.
- 문서7개의 로컬 링크789개·ctx 구문/상태·diff·변경 파일 whitespace 검사가 통과했다. 릴리스 뒤 여유 공간 약537MiB이며 다음 빌드 전에 다시 확인한다. 기존 파일은 삭제하지 않았다.
- 구현·회귀·저장/UI 경계 수정과 릴리스 검증이 누적된 작업 경계에서 프로젝트 규칙에 따라 같은 프로젝트 local/xhigh 새 채팅에 P8을 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 이 채팅은 편집을 종료하며 미커밋을 보존한다. 새 개발 worktree/subagent·실제 모델/개인 전송/비용/사용자 checkout/외부 서비스/기기/계정/게시·Git 협업·Mac 잠금 접근은 하지 않는다.

## 49. P8-A 비교 계산·관측값 변환·가명 공개 패키지 (2026-12-07)

### 구현 범위

- `WorkflowComparison.swift`에 metric v1의 study 숫자 dataset·배정/block·관측·expected provider·설문/품질과 순수 집계를 추가했다. 관측이 없거나 실패/취소/기한 초과인 배정도 분모에 남긴다. K1은 전용 시간과 block 공통 시간을 한 번만 더하고, trial 보조 값에는 사전 동일 배분 규칙을 적용한다. 합계/분자/분모·원래 trial/block/pair·분포를 보존한다. 사분위수는 `(n−1)×p` 선형 보간이다.
- K1/K3는 시간/usage 누락·정산 전·accepted 0이면 확정값을 내지 않는다. 기준값 0이면 감소율은 nil이다. K2 차이는 퍼센트포인트다. provider를 섞지 않고 configuration digest가 서로 다르거나 누락되면 K3 비교를 차단한다. 전체 누락 provider도 expected provider 목록으로 남긴다.
- 확인 호출/알려진 전체 호출·호출 전 거절·불완전 trial ledger를 분리한다. 일부 호출만 누락되어도 이미 확인된 다른 호출의 coverage는 남긴다. 수기 usage는 관측 합계에만 포함하며 provider 완전성으로 승격하지 않는다. 기존 `WorkflowMeasurement.aggregate`도 manual+complete를 완전 usage로 인정하지 않도록 수정했다. 기존 손계산 fixture에는 실제 합성 출처를 명시했다.
- 만족도/부담 1~5점과 응답 n/N·재사용 선택/미응답을 보존한다. 품질은 7일/노출 있음/결함·회귀·재오픈 항목이 모두 있어야 성숙 관찰이며, 노출 없음과 미성숙/미확인을 별도로 표시한다. 누락·0·무노출을 같은 의미로 만들지 않는다.
- `WorkflowMeasurementProjection`은 기존 검증된 합성 usage/사람 ledger를 숫자로 변환한다. 계획/실행/회고 호출의 중복·귀속·원래 report 재계산과 기존 합계를 대조하며 누적 sample을 다시 합하지 않는다. 실패/취소 비용과 원래 기록을 보존한다. 업무 상태에서 accepted를 추정하지 않고 `ledgerComplete=false`, `isSettled=false`, `configurationDigest=nil`, 사람 시간 partial을 유지한다. 후속 study/평가/정산 근거 gate가 확정할 항목이다.
- `WorkflowMeasurementExport`는 `study.json`, `trials.csv`, `metrics.csv`, `coverage.json`, `method.md`, `summary.md`, `manifest.json`을 명시 allowlist로 생성한다. 원래 study/trial/block/pair ID와 configuration hash는 패키지마다 새 가명으로 바꾼다. 원문/경로/계정/답변/이유/오류·회고/초안·보관 proof/receipt·개선 이력/본문은 받거나 복사하지 않는다. CSV formula 시작, 앞 whitespace/BOM, 따옴표/줄바꿈을 처리한다.
- package verify는 고정 파일 집합·32MiB 전체 한도·hash와 같은 metric/dataset의 canonical 재계산을 대조한다. hash를 다시 만든 위조 요약과 추가 비공개 JSON 필드도 거절한다. 원래 모델/고정 평가표/protocol은 로컬 근거이며 공개 패키지에 없다. verify는 내부 일관성을 검사할 뿐 실제 관측의 참/사전 등록/독립 평가/완전 익명성을 보증하지 않는다.
- 로컬 writer는 새0700 디렉터리와0600 파일만 생성하고 manifest를 마지막에 저장한다. 기존 디렉터리/파일/심볼릭 링크 덮어쓰기를 거절한다. 실패하면 불완전한 새 디렉터리가 남을 수 있으며 성공으로 표시하지 않는다. 게시/원본 삭제가 없다.

기존 workflow/control·결과/시도/기한·ContextManifest·SQL/schema·Package/CI는 변경하지 않았다. 계산 입력의 `allocationFixedBeforeStart` 검사는 실제 사전 등록 증명이 아니다. **전체 P8/성과 화면의 완료가 아니며** 이번 구현은 계산·변환·패키지 라이브러리다.

### 실제 검증과 선행 실패

로그는 `.build/workflow-mvp-p8a-20261207/`에 있다.

- `red.log`: 기본 sandbox의 Swift 사용자 캐시 쓰기 거절로 manifest 컴파일 실패(exit1). 테스트 실행이 아니다. 기존 캐시 접근을 허용한 `red-permitted.log`는 **1 test/1실패·2 issues/0.004초/exit1**로 수기 숫자가 K3 완전 사용량/coverage 1로 표시되는 행동을 재현했다.
- `core.log`: **11 tests/9통과·2실패·2 issues/0.006초/exit1**. 기존 fixture의 기본 manual provenance를 합성으로 명시했고, 감소율 산식을 문서의 `(A−B)/A×100` 순서로 맞췄다. 실제 계산 기준을 낮추거나 실패 trial을 제외하지 않았다.
- 새 export 회귀는 구현 전에 작성했다. `red-export.log`는 미구현 API의 컴파일 실패이며 행동 실패로 세지 않는다. 최초 `export.log`는 오류 타입 import 누락/Double→String overload 모호성으로 컴파일 실패했다. 수정한 `export-fixed.log`는 **15 tests/0.028초/exit0**다.
- `red-missing-provider.log`: **7 tests/6통과·1실패·2 issues/0.032초/exit1**로 전체 누락 provider가 집계에서 사라지는 것을 확인했다. dataset의 사전 expected provider 목록으로 보완했다.
- `red-projection.log`는 새 관측값 변환 API의 미구현 컴파일 실패다. 구현 뒤 `projection.log`는 **31 tests/1.208초/exit0**다.
- `red-partial-projection.log`: **1 test/1실패·2 issues/0.237초/exit1**로 부분 누락 trial 안의 확인 호출 coverage까지0으로 사라지는 것을 재현했다. pinned 합성 collector의 scope와 개별 호출 확인 수를 분리해 확인된1/전체2를 유지하고 전체 ledger 미확정/절감률 차단을 유지했다.
- 최종 `regression.log`: **94 tests/4.997초/exit0·실패/skip0·warning0**. 신규17개와 기존77개다. 손계산·빈/0/0 accepted·실패 비용·공통 시간·누락/미응답·7일/무노출·provider/출처/버전·중복/외래/overflow·개인 필드 제외·패키지별 가명·hash 재작성 변조·CSV·실제 private 디렉터리 저장/재계산·덮어쓰기/심볼릭 링크 거절을 포함한다. 기존 합성 프로세스 usage/회고 재개방·사람 시간/저장소 회귀도 통과했다.

재현:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowMeasurementTests|WorkflowComparisonTests|WorkflowMeasurementExportTests|WorkflowUsageMeasurementTests|WorkflowUsageTests|WorkflowHumanMeasurementTests|WorkflowHumanMeasurementStoreTests|WorkflowRetrospectiveRuntimeTests|WorkflowRetrospectiveGenerationTests|WorkflowStoreTests'
bash scripts/build-macos.sh
git diff --check
```

### 남은 범위와 인계

- 다음 P8-B는 사전 study manifest·배정/동일 배분·고정 평가표·base/candidate/검증 결과 근거·지연 평가/정산의 영속 gate다. 그 뒤 수동 A provider collector/import·block 공통 타이머/중복 방지·성과의 사용 기록/비교 측정·원자료/빈 상태/명시 export UI·두 프로젝트 diamond 전체 fixture를 연결한다. 숫자 dataset을 raw import하여 accepted/complete를 신뢰하면 안 된다.
- 기존 projection은 관측값까지만 제공하며 고정 protocol·원래 호출/평가·종료/usage 근거 대조가 필요하다. 이번 합성 집계를 실제 생산성·모델 scope/과금·파일럿 성과로 확대하지 않는다. 실제 모델 smoke/파일럿·전송/비용/사용자 checkout/외부 서비스·기기·계정·게시 허용 경계를 유지한다.
- export writer의 부모 SIGKILL/저장 도중 fault, native 화면·키보드/큰 글씨·전체 Swift/Python suite는 미검증이다. 전체 재현은 `swift test`, `python3 -m unittest discover -s tests -v`다. Python 변경은 없으며 이번 검증은 위 관련 suite 범위다.
- P7 대형 회고32KiB 분할·unknown 복구/적용문 수정·철회와 §48 결합1실패/단독통과·§42·§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패는 그대로 남아 있다. 현재 통과로 이전 실패를 닫지 않는다.
- 기본 `release.log`는 release3제품/앱·helper strict서명 **exit0·warning0**다. 앱105.26초/service1.51초/launcher0.07초다. 테스트 전용 compiler 옵션을 release에 적용하지 않았다. 이후 여유 공간 약476MiB이며 기존 파일을 삭제하지 않았다.
- 구현·회귀·export 경계 수정·릴리스 검증이 누적된 작업 경계에서 같은 프로젝트 local/xhigh 새 채팅으로 남은 P8을 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 기존 채팅은 인계 전 파일 편집을 종료하고 새 채팅이 같은 checkout의 미커밋을 보존하며 전담한다. 새 개발 worktree/subagent·commit/push/PR/merge는 만들지 않는다.
- 보존 검사는 **589→594개 경로**, 기존 source1/test2·문서7개 수정과 source3/test2개 추가다. 삭제/허용 밖 변경0·기존 일반 파일564개/링크15개·고정 source/test8개 hash를 확인했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`에 근거를 보존했다. HEAD `b042386`/branch `feat/codex-collection-probe`를 유지했다.
- 문서7개 로컬 링크762개·ctx 구문/상태·`git diff --check`·변경 파일 trailing whitespace 검사가 통과했다. 별도 README/앱 화면 변경이나 임의 commit/push/PR/merge는 없다.

## 50. P8-B1 사전 study·평가·정산 gate 기반 (2026-12-07)

### 구현과 근거 경계

- `WorkflowStudy.swift`는 protocol 본문/version·app version·배정 seed, A/B 대응 block의 동일 시간 예산/동일 인원 배정·균등 공통 시간 배분, trial/workflow/project·base OID·요구/평가표 version·고정 evaluator command/file digest를 보존한다. 등록은 draft·호출/사람 기록 부재와 source를 대조하며 manifest 교체·중복 workflow 배정을 거절한다. 시작은 block 전체의 동일 시각을 고정하고 scheduler를 호출하지 않는다.
- 기존 metadata에 study와 append 이력을 저장한다. 각 prefix의 hash 이벤트를 같은 트랜잭션에 기록하고 요청 ID/revision으로 중복·동시 변경을 처리한다. 등록/시작 저장 미확인 뒤 재개방은 원래 영속 결과를 읽는다. payload/event 삭제·손상은 빈 데이터가 아니다. 원래 workflow/control·결과·기한·시도·ContextManifest·SQL/schema·Package/CI는 변경하지 않았다.
- `WorkflowStudyMeasurement`는 사람이 고정한 한 후보·요구별 판정/수용을 저장하고 실제 Git 후보의 base/commit/tree·고정 evaluator와 의존 파일·원래 runner 결과/snapshot을 대조한다. 모든 검증과 사람 판정이 기한 안이어야 accepted다. exit0/merge/업무 완료를 accepted로 바꾸지 않는다. 늦은 평가 저장은 허용하지만 기한 뒤 끝난 검증은 deadlineExceeded다. 누락은 unknown이며 거절/검증 실패는 failed다. 개발자 본인 평가이며 독립/블라인드 증명이 아니다.
- 정산은 전체 계획/실행/회고 호출 목록, 원래 numeric usage·슬롯·모든 관련 자식 종료 근거와 외부 호출 부재의 사람 선언을 대조한다. 외부 미계측/미확인·빈 호출 ledger를 완전0으로 만들지 않는다. 기존 실패/취소 비용도 같은 trial에 남긴다. 저장된 정산과 현재 원래 기록/usage/종료 digest가 다르면 미정산으로 돌아간다. 전체 human ledger 변경도 보수적으로 무효화한다.
- Workspace에 명시 등록/시작/사람 평가/원래 검증 평가/정산·dataset API를 연결했다. 조회 중 모든 source를 마지막에 재대조하며 앞선 workflow가 뒤쪽 usage 조회 중 바뀌면 conflict다. evaluation 파일도 마지막에 재대조한다. 데이터 getter는 실행/재호출/반영을 하지 않는다.
- 숫자 projection은 영속 study와 원래 관측값에서 구성한다. decoded 임의 study를 저장하는 public API나 공개 package import는 없다. 고정 protocol·평가표·후보·검증 stdout/stderr·로컬 경로·원래 ID 등은 기존 allowlist export에 들어가지 않는다. 공개 hash가 실제 관측의 참/사전 등록/독립 평가를 보증하지는 않는다.

**미확정:** protocol의 모델/effort/CLI·지침/검토/한도를 아직 구조화·실효 adapter 근거와 대조하지 않았다. `configurationDigest=nil`을 유지한다. 사람 시간도 기록된 구간뿐이며 전체 포착/공통 시간의 complete를 만들지 않는다. K1/K3 비교 절감률을 주장하지 않는다. 한 후보/사람 평가를 고정한 뒤 수정하는 UX, 1MiB metadata payload를 넘는 대형 study의 분할 저장은 후속이다. 저장 크기 오류는 트랜잭션 전에 거절한다.

### 실제 검증

로그: `.build/workflow-mvp-p8b-20261207/`.

- `red.log`: 기본 sandbox의 Swift 사용자 캐시 쓰기 거절로 manifest 단계 exit1. 테스트 실행이 아니다. 기존 캐시 접근을 허용한 `red-permitted.log`는 신규 API 미구현 컴파일 실패(exit1)이며 행동 실패로 세지 않는다.
- `registration.log`/`red-evaluation.log`: 새 이벤트 enum의 기존 진행 화면 switch 누락으로 컴파일 실패. 진행 문구 한 case를 추가했다. `evaluation.log`는 throwing 조건식, `evaluation-fixed.log`는 Testing key-path 매크로의 컴파일 오류였다. `red-settlement.log`는 private 기존 시험 helper 접근/신규 정산 API 미구현 단계다. `gates.log`는 mutating popLast/throwing autoclosure의 Testing 매크로 컴파일 오류였으며 직접 값으로 분리했다. 기준/기한을 완화하지 않았다.
- `combined.log`: **7 tests/9.423초/exit0**. 사전 등록/기록/원래 검증 경로가 처음 통과했다. 전체 재컴파일에 기존 `WorkflowOrchestrationTests.swift:311`와 `WorkflowPlanningRuntimeTests.swift:49` unused-try 경고가 있었다. 해당 기존 시험은 수정하지 않았다.
- `red-race.log`: **10 tests/9통과·1실패/9.771초/exit1**. 새 fixture가 같은 프로젝트 두 작업을 활성화해 기존 project conflict를 받은 시험 준비 실패였다. 두 프로젝트로 분리한 `red-race-fixed-fixture.log`는 **1 test/0.483초/exit0**였으며 전역 human revision 변경은 기존 검사에서 잡혔다.
- 앞선 workflow 상태만 바꾼 `red-race-workflow.log`: **1 test/1실패·1 issue/0.510초/exit1**. 뒤쪽 usage 조회 중 앞선 workflow 변경을 놓쳐 dataset을 반환하는 실제 행동을 재현했다. 전체 조회 뒤 모든 source/평가 파일을 다시 대조하도록 수정했다. `race-fixed.log`: **10 tests/9.210초/exit0**.
- 최종 `regression.log`: **115 tests/12.772초/exit0·실패/skip0·warning0**. 새13개와 기존102개다. 합성 Git 후보/실제 합성 검증 프로세스의 통과·사람 거절·검증 실패·누락·고정 파일 변경, 사전 배정/불변 manifest/원래 workflow 보존, 등록/시작 저장 전후3경계·중복·동시 revision·손상, Workspace 재개방/숫자 export·비공개 필드 제외, 지연 기록/기한 초과, 실패 비용/미계측 차단/정산 변경/조회 경합을 포함한다. 기존 계산·export·usage·사람 시간·회고·Store·진행 화면 회귀도 통과했다.

재현:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowStudyTests|WorkflowMeasurementTests|WorkflowComparisonTests|WorkflowMeasurementExportTests|WorkflowUsageMeasurementTests|WorkflowUsageTests|WorkflowHumanMeasurementTests|WorkflowHumanMeasurementStoreTests|WorkflowRetrospectiveRuntimeTests|WorkflowRetrospectiveGenerationTests|WorkflowStoreTests|WorkflowProgressTests'
bash scripts/build-macos.sh
git diff --check
```

### 남은 범위와 후속

- 실제 Workspace의 전체 종료 근거 정산 성공/미확인 통합·정산 후 늦은 usage, 평가/정산 저장 before/after fault·재개방/취소·부모 SIGKILL은 미검증이다. 정산 성공 시험은 injected synthetic termination oracle을 사용했다. 등록/시작 fault를 평가·정산 저장 검증으로 확대하지 않는다. 기한/지연 경계는 원래 실제 검증 결과를 사용하는 순수 시간 경계 시험이며 wall-clock 장기 실행이 아니다.
- 구조화 protocol/실효 모델·effort·CLI/지침/검토/제한 대조, 수동 A collector/import·block 공통 타이머/보정·P7 시간과 중복 방지, 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export UI, 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고·export 전체 fixture는 남아 있다. 수동 A 실행 순서·입력·의존 전달은 사람이 정한다. 전체 P8 완료가 아니다.
- 실제 모델 smoke/파일럿·원문 전송/비용·사용자 checkout/외부 서비스/기기/계정/게시·Git 경계를 유지한다. P7 대형 회고/unknown 복구/개선 수정·철회와 §48 결합 실패/단독 통과·§42/§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패는 미해결이다.
- native UI·전체 Swift/Python suite·public export writer의 부모 SIGKILL/저장 중 fault는 미검증이다. Python 소스/시험 변경은 없다. 전체 재현 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다.

### 릴리스·보존·새 세션 인계

- `release.log`: 기본 release3제품과 앱/helper strict서명 **exit0·warning0**. 앱113.89초/service1.55초/launcher0.07초다. 테스트 전용 옵션을 release에 적용하지 않았다. 릴리스 뒤 공간 약453MiB이며 기존 파일을 삭제하지 않았다.
- 시작594→최종597개 경로다. 기존 source5·문서6개 수정, source2/test1개 추가이며 삭제/허용 밖 변경0이다. 기존 일반 파일568개·심볼릭 링크15개와 고정 source/test8개 hash를 보존했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`가 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 미커밋을 유지했다.
- 문서6개의 로컬 링크742개·ctx 구문/상태·diff/변경 파일 trailing whitespace 검사를 통과했다. commit/push/PR/merge·새 개발 worktree/subagent는 만들지 않았다. Git 합성 fixture는 시험 전용이다.
- 구현·실패 원인 분리/회귀·릴리스·문서/보존을 마친 작업 경계에서 프로젝트 인계 규칙에 따라 같은 local/xhigh 새 채팅에 P8-B 후속과 나머지 P8을 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 전체 이력 fork 없이 최신 상태/결정/미해결과 새 요청만 전달하고 기존 채팅의 파일 편집을 종료한다.

## 51. P8-B2 구조화 조건·보관 종료 정산·저장 장애 (2026-12-07)

### 구현과 발견한 회귀

- `WorkflowStudyConfiguration`을 optional 사전 assignment에 추가했다. 역할별 provider/requested model/effort/CLI version·실행 파일 SHA-256, 지침 version/본문 목록 hash, 계획/후보 검토, 기존 WorkflowPolicy 한도, cache 상태 선언을 고정한다. 전체 study의 provider/모델/정책/검토 조건은 같아야 하며 지침은 프로젝트별이다. 누락/중복 role·부적합 provider·빈/과대 문자열·잘못된 digest·검토 누락·혼합 nil·다른 모델·원래 policy/고정 planning 지침 불일치를 거절한다. legacy nil은 encoding에서 생략되어 기존 prefix hash 형식을 유지한다.
- 선언을 실효 관측으로 승격하지 않는다. 원래 adapter/collector의 CLI/effort/requested/effective model·호출별 지침/검토/한도 대조는 **미구현**이며 공개 `configurationDigest`는 nil이다. Codex reportedModel은 실제 처리 모델의 증명이 아니다. cacheState도 사전 선언이다. 공개 allowlist에 로컬 조건·모델명/CLI/effort·지침 hash를 추가하지 않았다.
- 실제 Workspace 정산 회귀를 재현했다. 반영·E2E·회고/보관을 마친 작업은 원래 execution 상태를 재개방 후 paused로 유지하지만, P8-B1 정산은 terminal workflow만 허용해 `invalidTransition`이었다. `WorkflowStudySource`에 optional 원래 보관 record를 포함하고 같은 workflow·완료 delivery·현재 전체 종료 digest와 보관 당시 digest를 대조한다. 기존 terminal 경로와 함께 정산하되 모든 원래 호출/usage·종료/외부 호출 선언을 요구한다. 원래 상태/control·결과·기한·시도·ContextManifest·SQL/schema·Package/CI는 바꾸지 않았다. accepted는 여전히 독립된 사람 평가/원래 검증 gate다.
- 평가/정산의 metadata 트랜잭션은 기존 경로다. before/after 저장 오류와 재개방·동일 요청 중복 방지·취소를 시험했다. source/usage/보관/종료 근거가 바뀌면 미정산 또는 읽기 오류이며 빈 값이나 완전0으로 바꾸지 않는다.

### 실제 검증

로그: `.build/workflow-mvp-p8b2-20261207/`.

- `red-configuration.log`: sandbox의 기존 Swift/Clang 사용자 캐시 쓰기 거절로 manifest 단계 exit1. 테스트 실행이 아니다. 기존 캐시 사용을 허용한 `red-configuration-permitted.log`는 새 API 부재의 컴파일 실패(exit1)이며 행동 실패로 세지 않는다.
- `configuration.log`: **17 tests/9.861초/exit0**. 새4개·기존13개였다. 전체 재컴파일에서 기존 시험의 unused-try 경고가 반복됐다. 기존 시험의 해당 줄은 수정하지 않았다. 최종 회귀는 warning0이다.
- `persistence.log`: **3 tests/11.469초/exit0·warning0**. assessment/evaluation 각각 저장3지점, settlement 저장3지점·재개방·동일 요청·늦은 사용량과 평가 전 취소를 확인했다. 이후 평가 취소·종료 proof 대기 중 정산 취소를 추가해 최종 회귀에 포함했다. 이 파일의 정산은 synthetic 종료 oracle 단위 시험이다.
- `workspace.log`: 검증 command의 존재하지 않는 `.digest`를 쓴 시험 준비 컴파일 오류였다. 기존 RegisteredCommand의 실제 executable identity/hash와 같은 인코딩으로 고쳤다.
- `workspace-compiled.log`: **1 test/1실패·2 issues/55.907초/exit1**. 반영·E2E·회고 뒤 정산의 `invalidTransition`을 재현한 행동 실패다. 별도 보관과 terminal 실행 상태를 혼동한 위 원인을 수정했다.
- `workspace-archive-gate.log`: **21 tests/20통과·1실패·2 issues/65.893초/exit1**. 정산 성공/재개방 검사는 지나갔지만 종료 누락 시험이 E2E 파일을 artifacts 직하에 있다고 가정해 `storageBlocked`였다. 기존 runner 경로의 파일을 선택하도록 시험 준비를 고쳤다. 기준이나 timeout은 완화하지 않았다.
- `workspace-fixed-fixture.log`: **7 tests/64.908초/exit0·warning0**. 새 조건6개와 실제 Workspace1개다. 원래 합성 provider collector의 Codex 계획/구현/회고3호출 입력360, Claude 계획/후보 검토2호출 입력260을 대조했다. 업무 결과는 수용 평가가 없으므로 unknown이다. 전체 종료 근거6종(계획/구현/회고 child·검증·반영·E2E) 누락은 정산/조회가 차단됐다. 지연 usage는 원래 비용을 남기고 미정산이며 원본 복원 후 다시 조회된다.
- 최종 `regression.log`: **132 tests/102.158초/exit0·실패/skip0·warning0**. 새10개와 기존122개다. 실제 Workspace 정산 저장3지점도 추가하여 오류 후 재개방·원래 상태 보존·같은 요청 재시도를 확인했다. 이전 study13개·비교/export/usage/사람 시간/회고/Store/진행 화면과 보관/계획 Workspace 회귀를 포함한다. parameterized argument는 별도 test 개수로 더하지 않았다.

재현:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowStudyTests|WorkflowStudyConfigurationTests|WorkflowStudyPersistenceTests|WorkflowStudyWorkspaceTests|WorkflowMeasurementTests|WorkflowComparisonTests|WorkflowMeasurementExportTests|WorkflowUsageMeasurementTests|WorkflowUsageTests|WorkflowHumanMeasurementTests|WorkflowHumanMeasurementStoreTests|WorkflowRetrospectiveRuntimeTests|WorkflowRetrospectiveGenerationTests|WorkflowStoreTests|WorkflowProgressTests|WorkflowArchiveTests|WorkflowPlanningWorkspaceTests'
bash scripts/build-macos.sh
git diff --check
```

### 남은 범위

- 실효 adapter 조건 대조·수동 A 동일 collector/import·block 공통 시간/보정·P7 타이머와 중복 방지·성과/명시 export UI·두 프로젝트 diamond 전체 fixture는 남았다. 사람 전체 시간 partial/unknown·configurationDigest nil을 유지한다. 수동 A의 실행 순서·입력·의존 전달은 사람이 정한다.
- Workspace 시험은 원래 합성 실행/collector·실제 로컬 자식 종료와 저장 복구를 사용한다. 다만 기존 archive 시험처럼 작은 완료 회고 근거를 저장하므로 전체 collector의 대형 회고 생성 성공은 아니다. native UI·부모 SIGKILL·실제 모델/전송/파일럿·전체 Swift/Python suite는 미검증이다. 필요 시 전체 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다. Python 변경은 없다.
- metadata1MiB 한도, 전체 human ledger 변경 시 정산 무효화, 고정 후보/사람 평가 수정 UX와 P7 대형 회고/unknown 복구/개선 수정·철회는 남았다. 이전 §48 결합 실패/단독 통과·§42/§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패는 해결하지 않았다. 새 테스트의 통과로 확대하지 않는다.
- 실제 모델/비용/원문·사용자 checkout/외부 서비스·기기·계정·게시/Git 경계를 유지한다. commit/push/PR/merge·개발 worktree/subagent는 만들지 않았다. Git fixture는 시험 전용이다.

### 릴리스·보존·새 세션 인계

- `release.log`: 기본 release3제품/앱·helper strict서명 **exit0·warning0**. 앱92.65초/service1.56초/launcher0.07초다. release에 테스트 전용 플래그를 적용하지 않았다. 종료 후 여유 공간 약443MiB이며 기존 파일을 삭제하지 않았다.
- 경로597→601, 기존 source3/test2/문서6 수정·source1/test3 추가다. 삭제/허용 밖 변경0, 기존 일반 파일571개/심볼릭 링크15개·고정 source/test9개 hash를 보존했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`가 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다.
- 문서6개 로컬 링크747개·ctx 구문/상태·diff/변경 파일 trailing whitespace 검사를 통과했다. 관련 없는 기존 변경·규칙·Package/CI는 수정하지 않았다.
- 여러 구현·실패 원인 분석·회귀/릴리스 뒤 단위 경계에서 프로젝트 규칙의 사전 허용에 따라 같은 local/xhigh 새 채팅으로 남은 P8을 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 최신 상단/Next Actions·WORKFLOW-096·backlog·§51와 새 코드/시험부터 읽고 과거 전문을 복제하지 않는다. 원 채팅은 최종 보존 확인 뒤 파일 편집을 멈추며 새 채팅만 후속을 전담한다.

## 52. P8-B3 원래 호출 조건 근거·읽기 전용 대조 (2026-12-07)

### 구현과 비교 경계

- `WorkflowConfigurationEvidence`를 새 `WorkflowUsageRecord`의 optional 필드로 연결했다. 원래 등록의 실행 파일 SHA-256·실제 전달 ContextManifest/지침 hash·instruction version·지침 범위·계획/후보 검토 지점을 기록한다. 계획·일반 실행·회고의 세 collector 경로 모두 사용하며, 조회 시 원래 binding/context와 재대조한다. envelope hash를 다시 계산한 다른 조건도 거절한다.
- legacy nil은 encoding에서 생략하고 기존 usage/settlement hash를 유지한다. 과거 자료를 읽으면서 근거를 새로 채우지 않는다. SQL/schema·원래 업무 state/control·결과/기한/시도·ContextManifest와 provider 요청 형식은 바꾸지 않았다. registration의 이미 고정된 executableDigest를 모듈 내부에서 읽도록 접근 범위만 보강했다.
- `WorkflowStudyConfigurationAudit`와 Workspace의 `measurementConfigurationAudits`는 원래 호출 전체를 포함하는 로컬 읽기 전용 진단이다. 등록 부재·역할/검토 지점 누락·usage 없음/읽기 실패·조건 근거 없음과 실행 파일/지침/저장 policy/Claude 합성 최종 모델의 관측 불일치를 구분한다. 취소·study 변경·앞서 읽은 다른 trial의 source 변경을 확인하고 관측값이나 업무 상태를 저장하지 않는다.
- 새 진단의 self-review에서 legacy 호출의 근거 부재가 이미 관측한 Claude 모델 불일치까지 가리는 조기 반환을 발견했다. 1개/2issues의 선행 실패를 재현하고, 독립된 모델 비교를 binding 조건 누락 검사 앞으로 이동했다. 누락 상태와 모델 불일치를 모두 보존한다.
- 현재 adapter는 requested model/effort를 명시적으로 고정하지 않고 CLI 버전도 독립 수집하지 않는다. Codex thread reportedModel은 effectiveModel이 아니다. 회고는 프로젝트 지침 대신 `retrospective-draft-contract`를 사용하므로 지침 비교 범위를 미확인으로 둔다. 저장 policy 대조를 실제 한도 준수 전체의 증명으로 쓰지 않으며 cache도 증명하지 않는다. **hasMismatch=false는 동일성/완전성 증명이 아니고 configurationDigest는 계속 nil**이다.
- 공개 package는 기존 allowlist를 유지한다. 원래 ID/config hash·조건 근거/모델명·실행/지침 hash·원문/경로/응답/수동 이유·회고/초안/보관/개선/평가·검증 본문은 공개하지 않는다. 원래 usage·별도 보관 정산과 accepted의 독립 사람 평가/고정 검증은 그대로다.

### 실제 검증

로그: `.build/workflow-mvp-p8b3-20261207/`.

- `red-evidence.log`: 기존 Swift/Clang 사용자 캐시 쓰기의 sandbox 거절로 manifest 단계 exit1이며 시험 실행이 아니다. `red-evidence-permitted.log`는 새 시험의 throwing 표현을 `#expect` 비교 RHS에 넣은 컴파일 오류였다. 값 계산을 분리했으며 행동 실패로 세지 않는다.
- `red-evidence-compiled.log`: **1 test/1실패·1issue/0.618초/exit1**. 원래 runtime usage의 configurationEvidence 부재를 재현한 선행 행동 실패다.
- `evidence.log`: **17 tests/2.027초/exit0**. 새1개와 기존 usage16개다. `audit.log`: **26 tests/4.114초/exit0**. 새4개와 기존22개이며 변조6종·legacy encoding/hash·관측/미확인 구분을 포함한다. 두 재컴파일 로그의 warning58은 기존 `ParallelWorkspaceTests`·`WorkflowOrchestrationTests`·`WorkflowPlanningRuntimeTests`의 unused-try 반복 출력이며 해당 파일은 수정하지 않았다.
- `red-audit.log`: 새 API 부재의 컴파일 실패(exit1)다. 행동 실패로 세지 않는다.
- `integration.log`: **20 tests/77.046초/exit0·warning0**. 취소/교차 trial source·study 조회 경합, missing/unreadable의 분모 보존, 실제 합성 Workspace5호출의 네 역할/두 검토 지점·회고 지침 범위·재개방·export 제외와 원래 계획/회고 runtime을 확인했다. 명령 종료 직전 로그가 buffer에 남아 있었고 최종 완료 요약을 다시 읽어 확인했다.
- `red-legacy-model.log`: **1 test/1실패·2issues/0.154초/exit1**. 조건 근거가 없는 legacy Claude 호출에서 관측 모델 불일치가 누락되는 실패다. 위 조기 반환 순서를 수정했다.
- 최종 `regression.log`: **144 tests/106.186초/exit0·실패/skip0·warning0**. 새7개와 기존137개이며 parameterized argument 수를 별도 test 수로 더하지 않는다. 이전132개 회귀에 기존 PlanningRuntime5개를 더했고, 새 조건 근거/대조·study/평가/정산 저장 장애·실제 Workspace·usage/비교/export/사람 시간/보관/회고/Store/진행 화면을 포함한다.

재현:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowConfigurationEvidenceTests|WorkflowStudyConfigurationAuditTests|WorkflowStudyTests|WorkflowStudyConfigurationTests|WorkflowStudyPersistenceTests|WorkflowStudyWorkspaceTests|WorkflowMeasurementTests|WorkflowComparisonTests|WorkflowMeasurementExportTests|WorkflowUsageMeasurementTests|WorkflowUsageTests|WorkflowHumanMeasurementTests|WorkflowHumanMeasurementStoreTests|WorkflowRetrospectiveRuntimeTests|WorkflowRetrospectiveGenerationTests|WorkflowStoreTests|WorkflowProgressTests|WorkflowArchiveTests|WorkflowPlanningWorkspaceTests|WorkflowPlanningRuntimeTests'
bash scripts/build-macos.sh
git diff --check
```

### 남은 범위

- 요청 model/effort의 실제 adapter 연결·독립 CLI 버전/실효 모델 근거·한도/회고 지침 비교 계약을 보강해야 한다. 사전 선언·reportedModel만으로 configurationDigest를 만들지 않는다. 이어 수동 A 동일 collector/allowlist import·누락/중복/외래 귀속, block 공통 시간/보정·P7 중복 방지, 성과 UI/명시 export, 두 프로젝트 diamond 전체 fixture를 계속한다. 수동 A 순서/입력/의존 전달은 사람이 정한다.
- 전체 P8과 사람 시간 완전성은 미완료다. 새 Workspace 시험은 기존 작은 회고 근거 fixture이며 전체 대형 회고 생성 성공으로 확대하지 않는다. 전체 Swift/Python·native UI·부모 SIGKILL·actual provider gate/파일럿은 미검증이다. 필요 시 전체 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다. Python 변경은 없다.
- metadata1MiB·전체 human ledger 변경 시 정산 무효화·고정 후보/평가 수정 UX, P7 대형 회고/unknown 복구/개선 수정·철회, 이전 §48 결합 실패/단독 통과·§42/§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 미해결로 유지한다. 실제 모델/원문 전송/비용·사용자 checkout/외부 서비스·기기/계정/게시/Git 경계를 유지한다.

### 릴리스·보존·새 세션 인계

- `release.log`: 기본 release3제품/앱·helper strict서명 **exit0·warning0**. 앱94.44초/service1.57초/launcher0.07초다. release에 시험 전용 compiler 옵션을 적용하지 않았다. 종료 후 여유 공간 약424MiB이며 기존 파일은 삭제하지 않았다.
- 경로601→605, 기존 source7/test2/문서6 수정·source2/test2 추가다. 삭제/허용 밖 변경0·기존 일반 파일571개/심볼릭 링크15개·고정 source/test13개 hash를 보존했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`가 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 유지한다.
- 문서6개 로컬 링크752개·ctx 구문/상태·diff/변경 파일 trailing whitespace 검사를 통과했다. 관련 없는 파일·규칙·Package/CI는 수정하지 않았다. commit/push/PR/merge·새 개발 worktree/subagent를 만들지 않았다. Git fixture는 합성 시험 전용이다.
- 구현·self-review 수정·회귀·릴리스/보존을 마친 경계에서 프로젝트의 사전 허용에 따라 같은 local/xhigh 새 채팅으로 남은 P8-B를 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 최신 상단/Next Actions·WORKFLOW-097·backlog·§52와 해당 코드/시험만 전달하며 전체 이력을 fork하지 않는다. 이 채팅은 최종 보존 확인 후 파일 편집을 종료하고 새 채팅만 후속을 전담한다.

## 53. P8-B4 명시 모델·effort 요청과 전달 관측 (2026-12-07)

### 구현과 비교 경계

- `WorkflowRegistration.modelRequest`에 optional `WorkflowModelRequest`를 고정한다. 모델 식별자와 제공자별 지원 effort 구문을 검증하고 Codex thread/turn RPC 및 Claude `--model`/`--effort` 인자에 연결한다. 기존 nil은 encoding에서 생략되며 기존 기본 요청/등록 hash를 유지한다. 실제 모델 지원 조합을 조회하거나 actual gate를 열지 않는다.
- `WorkflowUsageRecord.modelRequest`는 Codex turn frame 전체 쓰기, Claude prompt 전체 쓰기/입력 종료 뒤에만 남는다. 사전 study 선언을 복사하지 않는다. 전송 전 거절은 nil, 요청을 쓴 뒤 거절은 전달 근거를 보존하며 제공자의 수락/실효 모델·effort를 추정하지 않는다. collector callback은 동기 메모리 갱신이고 승인 writer에서 I/O/await를 추가하지 않았다.
- 계획·실행·회고의 세 reader가 새 관측을 원래 registration/runtime attribution과 대조한다. 새 선택으로 재개방해도 원래 binding을 사용하며, usage envelope hash를 다시 만든 외래 model/effort를 거절한다. Workspace의 구현용 격리 디렉터리 등록에도 원래 요청을 전달한다. 원래 업무 상태/control·결과·기한/시도·ContextManifest·SQL/schema는 유지한다.
- 로컬 configuration audit는 요청 누락과 요청 model/effort 불일치를 구분한다. Codex reportedModel을 effectiveModel로 바꾸지 않으며 CLI 버전·실효 설정·전체 한도/회고 지침 비교·cache는 미확정이다. `configurationDigest=nil`과 기존 공개 숫자 allowlist를 유지한다. 모델 요청/조건 근거는 공개 패키지에 없다.
- 요청 필드는 [Codex App Server](https://developers.openai.com/codex/app-server/)의 turn model/effort·thread config 계약과 [Claude CLI reference](https://code.claude.com/docs/en/cli-reference)의 model/effort 인자를 2026-12-07 확인했다. 이는 문서 형식 확인과 합성 시험이며 설치된 실제 CLI 호환성/모델 사용의 검증이 아니다.

### 실제 검증

로그: `.build/workflow-mvp-p8b4-20261207/`.

- `red-request.log`: Swift/Clang 사용자 캐시 쓰기 sandbox 거절로 manifest 단계 exit1이며 시험 실행이 아니다. 기존 캐시 접근을 허용받아 재실행했다.
- `red-request-permitted.log`: **1 test/1실패·2issues/0.631초/exit1**. 모델/effort 미전달(관측 input50, 기대150)과 요청 근거 부재를 실제 합성 프로세스로 재현했다. `request.log`: 기존 usage/조건 근거를 포함한 **22 tests/4.501초/exit0**.
- `red-audit.log`: **7 tests/6통과·1실패·7issues/4.285초/exit1**. 요청 관측을 무시한 미확인 표시와 요청 model/effort 불일치 누락을 재현했다. 수정 후 `audit.log`: **39 tests/5.777초/exit0·warning0**. 요청/기존 조건 근거·provider·usage를 포함한다.
- `integration.log`: **20 tests/83.994초/exit0·실패/skip0·warning0**. Workspace의 legacy/명시 요청 두 조건에서 계획·구현·두 Claude 검토·회고 전체5호출, 원래 정산/재개방·공개 export 제외와 공통 Codex adapter를 확인했다. provider fixture가 실제 thread model/config effort·turn model/effort·Claude 인자를 검사한다. parameterized argument를 별도 test 수로 더하지 않는다.
- 최종 `regression.log`: **196 tests/116.585초/exit0·실패/skip0·warning0**. 새7개와 기존189개이며 P8 이전144개에 공통 Codex adapter/승인 writer·workflow provider/질문·승인 경로를 포함했다. 초기 `request.log` 재컴파일 warning58은 기존 ParallelWorkspaceTests·WorkflowOrchestrationTests·WorkflowPlanningRuntimeTests의 unused-try 반복이며 해당 경고 행은 수정하지 않았다.

재현:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowModelRequestTests|WorkflowConfigurationEvidenceTests|WorkflowStudyConfigurationAuditTests|WorkflowStudyTests|WorkflowStudyConfigurationTests|WorkflowStudyPersistenceTests|WorkflowStudyWorkspaceTests|WorkflowMeasurementTests|WorkflowComparisonTests|WorkflowMeasurementExportTests|WorkflowUsageMeasurementTests|WorkflowUsageTests|WorkflowHumanMeasurementTests|WorkflowHumanMeasurementStoreTests|WorkflowRetrospectiveRuntimeTests|WorkflowRetrospectiveGenerationTests|WorkflowStoreTests|WorkflowProgressTests|WorkflowArchiveTests|WorkflowPlanningWorkspaceTests|WorkflowPlanningRuntimeTests|WorkflowAdapterTests|WorkflowProviderTests|WorkflowProviderRequestTests|CodexAdapterTests|CodexApprovalWriterTests'
bash scripts/build-macos.sh
git diff --check
```

전체 Swift/Python·native UI·부모 SIGKILL·actual provider/파일럿은 미검증이다. 필요 시 전체 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다. 변경 관련 회귀를 실행했고 Python 변경은 없다.

### 남은 범위

- 독립 CLI 버전 근거와 실효 모델/effort·전체 한도·회고 지침 비교 계약이 먼저 남는다. 전송 근거·CLI가 보고한 model·선언 hash만으로 실효 조건이나 비교 가능성을 확정하지 않는다. 이어 수동 A 동일 collector/allowlist import·누락/중복/외래 귀속, block 공통 시간/보정·P7 중복 방지, 성과 UI/명시 export, 두 프로젝트 diamond 전체 fixture를 진행한다.
- 수동 A 순서/입력/의존 전달은 사람이 결정한다. 공개 export는 기존 숫자 allowlist만 사용한다. 전체 P8·사람 시간 coverage·actual 파일럿은 미완료이며 실제 모델/원문 전송/비용/서비스·사용자 checkout·기기·계정·게시/Git 경계를 유지한다.
- metadata1MiB·전체 human ledger 변경의 정산 무효화·평가 수정 UX, P7 대형 회고/unknown 복구·개선 수정/철회, §48/§42/§40 및 이전 미해결 실패는 그대로다. 작은 완료 회고 fixture를 전체 대형 회고 생성 검증으로 확대하지 않는다.

### 릴리스·보존·새 세션 인계

- `release.log`: 기본 release3제품/앱·helper strict서명 **exit0·warning0**. 앱91.88초/service1.56초/launcher0.07초다. release에는 시험 전용 compiler 옵션을 쓰지 않았다. 종료 후 여유 공간 약421MiB이며 기존 파일은 삭제하지 않았다.
- 경로605→607, 기존 source11/test3/문서6 수정·source1/test1 추가다. 삭제/허용 밖 변경0·기존 일반 파일570개/심볼릭 링크15개·고정 source/test16개 hash를 보존했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`가 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다.
- 문서6개 로컬 링크757개·ctx 구문/상태·diff/변경 파일 trailing whitespace 검사를 통과했다. 규칙·Package/CI와 관련 없는 변경은 없다. commit/push/PR/merge·새 개발 worktree/subagent를 만들지 않았다. Git commit/worktree는 합성 시험 fixture만 사용했다.
- 구현·요청/진단의 선행 실패 수정·self-review·회귀·릴리스/보존을 마친 경계에서 프로젝트의 사전 허용에 따라 같은 local/xhigh 새 채팅으로 남은 P8을 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 상단/Next Actions·WORKFLOW-098·backlog·§53 및 관련 코드/시험만 전달하며 과거 대화나 검토 전문을 fork하지 않는다. 이 채팅은 최종 보존 확인 후 편집을 종료하고 새 채팅만 후속을 전담한다.

## 54. P8-B5 독립 CLI 버전 근거와 소유 경계 (2026-12-07)

### 구현과 비교 경계

- `WorkflowCLIVersionProbe`는 합성 등록에만 명시 `--version`을 실행한다. 별도 lease와 기존 `InProcessRuntimeHost`/`WorkflowTrackedExecution`의 READY·원래 자식 저장·journal dispatch·GO·종료 순서를 재사용한다. 네트워크/쓰기 차단·빈 stdin·5초 한도를 유지하며 provider prompt/모델 호출은 없다. 재개방은 관측만 하고 복원 PID를 제어하지 않는다.
- consumed ID는 재실행하지 않으며 이전 probe의 종료가 미확인이면 같은 저장소의 새 ID도 시작하지 않는다. 원래 binding 없는 디렉터리를 미접수/성공으로 바꾸지 않는다. 접수 전 원래 journal의 비어 있는 run/receipt와 자식 부재를 확인한 경우와 실제 종료를 별도로 다룬다. `terminationConfirmed`는 유효 버전 응답과 독립적이다.
- `WorkflowRegistration.cliVersionEvidence`와 `WorkflowConfigurationEvidence.cliVersionEvidence`는 optional이다. 원래 프로젝트/provider/실행 파일 hash·binding/command/receipt/전체 이벤트·bounded 응답·자식 종료를 대조한다. 같은 byte hash의 구현 디렉터리 복사에도 근거를 전달한다. 원래 계획/실행/회고 reader가 새 선택이 아닌 원래 registration을 사용하며 legacy nil encoding/hash를 유지한다.
- version은 exit0·잘림 없음·빈 stderr·최대256바이트의 한 줄 printable ASCII banner다. 마지막 LF/CRLF 하나만 제거하고 숫자 버전을 추정하지 않는다. raw 응답 저장은 stream당4KiB로 제한한다. 누락/실패/손상·경합·취소는 버전 성공으로 바꾸지 않는다. audit는 `cliVersionUnobserved`/`cliVersionMismatch`를 구분한다.
- 실행 파일 byte의 **합성 독립 관측**이다. 설치 CLI/동적 의존성·실효 model/effort·전체 정책 한도/회고 지침·cache의 증명이 아니다. `configurationDigest=nil`, Codex reportedModel의 비실효 의미를 유지한다. 기존 업무 상태/control·결과·기한/시도·ContextManifest·SQL/schema·Package/CI·provider 요청 형식은 변경하지 않는다. 버전/요청/조건 근거·원문·경로/hash는 공개 숫자 allowlist에 추가하지 않는다.
- `--version` 사용법은 [OpenAI 지원 문서](https://help.openai.com/en/articles/20001607-using-daybreak-in-codex-cli)와 [Claude CLI reference](https://code.claude.com/docs/en/cli-reference)를 2026-12-07 확인했다. 실제 설치 CLI 실행·버전/모델 호환성 검증이 아니며 actual gate는 계속 닫혀 있다.

### 실제 검증

로그: `.build/workflow-mvp-p8b5-20261207/`.

- `red.log`는 기존 Swift/Clang 사용자 캐시 접근 sandbox 거절이며 시험 실행이 아니다. 허용 후 `red-permitted.log`에서 **1 test/1실패·1issue/0.010초/exit1**: 근거 없는 버전 필드가 등록 decode/validate에서 무시됨을 재현했다.
- 초기 `red-audit.log`/`diagnostic.log`는 fixture 오류를 포함한다. shell fixture의 read-only getcwd 경고 때문에 stderr gate가 거절했고, runtime 생성 전에 reserve한 fixture는 기존 재실행 방지 규칙에 걸렸다. Python fixture와 원래 생성 순서로 수정했으며 sandbox/재실행 규칙을 완화하지 않았다. `red-audit-corrected2.log`의 **2 tests/2실패·11issues/1.266초** 중6개는 shell 경고,5개는 실제 usage 버전 누락/audit 미관측·불일치 누락이다. `red-audit-corrected.log`는 fixture의 함수 호출 누락으로 컴파일 실패이며 실행된 시험이 아니다.
- 수정 후 `audit.log`: **18 tests/5.728초/exit0**. `lifecycle.log`는 시험 import 누락 컴파일 실패, 수정 후 `lifecycle2.log`: **8 tests/4.292초/exit0**. 정상 Codex/Claude banner·정확한 인자·빈/다중행/제어문자/초과/비정상 종료/stderr·4개 저장/GO 경계·취소/timeout/동시 close·근거4종 변조·외래 프로젝트/provider/hash·중복 owner·legacy와 재개방을 포함한다.
- `integration.log`: **9 tests/1실패·1issue/85.236초/exit1**. Workspace 전체 경로는 버전 관측을 전달했으나 기존 ‘미관측5개’ assertion이 명시 버전 조건에 남아 실패했다. 조건별 기대값을 수정했다. 작은 완료 회고 근거 fixture이며 대형 회고 생성 성공으로 확대하지 않는다.
- 자체 검토로 이전 미확인 probe를 새 ID로 우회하는 실행을 발견했다. `red-owner.log`는 Swift Testing closure의 throws 추론 컴파일 오류, 수정 후 `red-owner2.log`: **1 test/1실패·2issues/0.280초/exit1**에서 실제 새 실행과 디렉터리 생성을 재현했다. 기존 probe 전체 종료 대조를 시작 전에 추가했다.
- 최종 `regression.log`: **205 tests/122.684초/exit0·실패/skip0·warning0**. 새9개+기존196개다. Workspace의 legacy/명시 버전 두 조건·계획/구현/Claude 두 검토/회고5호출·정산/재개방·공개 export 제외와 P8 이전/공통 Codex adapter·승인 writer·질문/승인 회귀를 포함한다. parameterized argument는 별도 test로 더하지 않는다. 초기 `probe.log`의 warning58은 기존 ParallelWorkspaceTests·WorkflowOrchestrationTests·WorkflowPlanningRuntimeTests unused-try 반복이며 `audit.log`의 warning4는 기존 `WorkflowPlanningRuntimeTests.swift:49` 반복이다. 해당 경고 행은 수정하지 않았다.

재현:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowCLIVersionTests|WorkflowModelRequestTests|WorkflowConfigurationEvidenceTests|WorkflowStudyConfigurationAuditTests|WorkflowStudyTests|WorkflowStudyConfigurationTests|WorkflowStudyPersistenceTests|WorkflowStudyWorkspaceTests|WorkflowMeasurementTests|WorkflowComparisonTests|WorkflowMeasurementExportTests|WorkflowUsageMeasurementTests|WorkflowUsageTests|WorkflowHumanMeasurementTests|WorkflowHumanMeasurementStoreTests|WorkflowRetrospectiveRuntimeTests|WorkflowRetrospectiveGenerationTests|WorkflowStoreTests|WorkflowProgressTests|WorkflowArchiveTests|WorkflowPlanningWorkspaceTests|WorkflowPlanningRuntimeTests|WorkflowAdapterTests|WorkflowProviderTests|WorkflowProviderRequestTests|CodexAdapterTests|CodexApprovalWriterTests'
bash scripts/build-macos.sh
git diff --check
```

전체 Swift/Python·native UI·새 probe의 부모 SIGKILL/재부팅·actual provider/파일럿은 미검증이다. 전체 명령은 `swift test`, `python3 -m unittest discover -s tests -v`이며 이번에는 변경 관련 회귀를 수행했다. Python 제품 변경은 없다.

### 남은 범위

- 실효 model/effort·전체 실행 한도·별도 회고 지침 비교 계약이 다음이다. 버전과 요청값을 실효 조건으로 승격하지 않는다. 이어 수동 A 동일 collector/allowlist import·누락/중복/외래 귀속, block 공통 시간/보정·P7 중복 방지, 성과 UI/명시 export, 두 프로젝트 diamond 전체 fixture를 진행한다.
- probe API는 합성 명시 실행 기반이며 자동 actual 설치 CLI 활성화/UI가 아니다. 미확인 과거 probe는 새 ID로 우회하지 못하고 사람 확인 복구 UX는 후속이다. 기존 업무/provider 슬롯의 종료나 `WorkflowUsageSummary.isFinal`을 전역 변경하지 않는다.
- 수동 A 순서/입력/의존 전달은 사람이 정한다. 전체 P8·사람 전체 시간 coverage·actual 파일럿은 미완료다. 실제 모델/원문 전송/비용·사용자 checkout/외부 서비스/기기/계정/게시/Git 경계와 metadata1MiB·human ledger 변경 무효화·평가 수정 UX·P7 대형 회고/unknown 복구·개선 수정/철회 및 이전 §48/§42/§40/과거 미해결 실패는 유지한다.

### 릴리스·보존·새 세션 인계

- `release.log`: 기본 release3제품/앱·helper strict서명 **exit0·warning0**. 앱93.56초/service1.65초/launcher0.07초다. 시험 전용 compiler 옵션을 release에 쓰지 않았다. 종료 후 여유 공간 약390MiB이며 기존 파일은 삭제하지 않았다.
- 경로607→609·기존 source4/test3/문서6 수정+source1/test1 추가다. 삭제/허용 밖 변경0·기존 일반 파일579개/링크15개·고정 source/test9개 hash를 보존했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`가 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다.
- 문서6개 로컬 링크762개·ctx 구문/상태·diff/변경 파일 trailing whitespace 검사를 통과했다. 규칙·Package/CI 및 관련 없는 파일 변경은 없다. commit/push/PR/merge·새 개발 worktree/subagent를 만들지 않았다. Git commit/worktree는 기존 합성 fixture에서만 사용했다.
- 구현·fixture 원인 분석·새 소유 경계 선행 실패/수정·self-review·회귀/릴리스/보존을 마친 경계에서 프로젝트 사전 허용에 따라 같은 local/xhigh 새 채팅으로 남은 P8을 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 상단/Next Actions·WORKFLOW-099·backlog·§54/측정 계약§5.4 및 해당 코드/시험만 전달하며 과거 대화/검토 전문을 fork하지 않는다. 이 채팅은 최종 보존 확인 뒤 편집을 종료하고 새 채팅만 후속을 전담한다.

## 55. P8-B6 실효 조건·예약 기한·별도 회고 계약 (2026-12-07)

### 구현과 근거 범위

- `WorkflowStudyConfiguration.executionBounds`는 계획/계획 검토와 별도 회고 호출 한도, `retrospectiveInstructions`는 회고 전용 version/digest의 optional 사전 선언이다. 대응 조건에서 같은 값이어야 하며 한쪽만 누락/다른 값·잘못된 범위를 거절한다. 현재 회고 지침 조회 API는 원래 지침 문자열/ContextManifest를 그대로 사용한다. 프로젝트 지침과 회고 계약을 서로 대체하지 않는다.
- `WorkflowConfigurationEvidence.callBounds`가 원래 예약 시각/기한을 보존한다. 새 planning binding은 reservation을 함께 고정한다. 계획·실행·회고 reader는 원래 binding/dispatch/call을 대조한다. 구현 기한의 비교는 workflow 기한과 역할별 제한의 최솟값이다. callBounds 누락/한도 선언 누락/불일치를 구분한다. **기한 예약 근거이며 실제 전체 실행 한도 준수의 증명이 아니다.** 실행 방식·원래 기한/시도·policy는 변경하지 않는다.
- Claude의 기존 합성 effectiveModel은 원래 `provider-response.json`과 usage source digest를 재대조한다. usage 모델 교체·응답 교체/부재를 읽기 실패로 남기며, Codex에 위조한 effectiveModel도 허용하지 않는다. 서로 충돌하거나 외래 scope인 응답의 모델은 audit에서 미확인으로 남긴다. 숫자 usage가 손상돼도 별도로 유효한 모델 불일치를 숨기지 않는다. 실패 응답의 관측 소모/모델은 업무 성공과 별개다.
- 실효 effort 수집 계약이 없으므로 `effectiveEffortUnobserved`, 준비→정리의 전체 budget·RPC/승인·동시 수·재시도 준수의 통합 근거가 없으므로 `executionLimitsUnverified`를 명시한다. Codex reportedModel·요청값·CLI 버전/예약/선언 일치를 실효 근거로 승격하지 않는다. `hasMismatch=false`로 비교를 허용하지 않고 **configurationDigest=nil**을 유지한다. actual provider 필드·실행을 추가하지 않았다.
- legacy nil의 encoding/hash와 구형 planning binding의 재개방을 유지한다. 근거를 소급 생성하지 않는다. 원래 업무 상태/control·결과/정산·평가·ContextManifest·SQL/schema·Package/CI·provider 요청 형식과 공개 숫자 allowlist를 보존한다. 새 선언/모델/지침/기한·원문/경로/hash를 공개 export에 추가하지 않는다.

### 실제 검증

로그: `.build/workflow-mvp-p8b6-20261207/`.

- `red.log`는 기존 Swift/Clang 사용자 캐시 sandbox 접근 거절이며 시험이 실행되지 않았다. 허용 후 `red-permitted.log`: **3 tests/3실패·6issues/1.333초/exit1**. 단계별 선언 필드 무시/대응 조건 미구분3개, 실효 effort/전체 한도 진단 누락2개, Claude 모델값 교체 허용1개를 재현했다.
- `red-boundaries.log`: **4 tests/3실패·5issues/1.460초/exit1**. 사전 선언 저장은 추가한 상태이며 호출 기한 근거·진단 누락3개, planning usage 기한 교체 허용1개, Claude 모델값 교체 허용1개를 확인했다.
- `conditions.log`: **22 tests/4.887초/exit0**. warning58은 기존 `WorkflowOrchestrationTests.swift:311`, `WorkflowPlanningRuntimeTests.swift:49`, `ParallelWorkspaceTests.swift:252`의 unused-try 반복이다. 해당 행은 수정하지 않았다. `integration.log`/`integration2.log`는 새 시험의 WorkflowStep 생성자/throwing 함수 try 누락 컴파일 오류이고 실행된 시험이 아니다.
- 자체 검토 중 모델 근거를 손상 usage 숫자와 함께 미확인으로 만드는 오류를 발견했다. `red-model-scope.log`: **1 test/1실패·2issues/0.273초/exit1**. malformed counter와 foreign/conflicting 응답을 구분하도록 수정했다. `integration3.log`: **29 tests/88.423초/exit0·warning0**. 실제 합성 Workspace5호출·legacy/명시 조건·정산/재개방/export 제외를 포함한다.
- `boundaries.log`: **16 tests/1실패·2issues/5.039초/exit1**. 구형 fixture를 JSONSerialization로 재인코딩한 순서가 원래 Swift canonical encoder와 달랐다. `legacy-diagnostic.log`는 진단 코드의 Sequence API 컴파일 오류이고, `legacy-diagnostic2.log`는 **1 test/1실패·2issues/0.411초/exit1**에서 `instructionVersion`/`instructionsDigest` 키 순서 차이를 확인했다. 날짜 차이라는 초기 가설은 근거가 아니었다. 구형 Binding 타입을 원래 Swift 인코더로 저장하도록 fixture만 수정하고 임시 진단 출력은 제거했다. `boundaries2.log`: **16 tests/5.127초/exit0·warning0**.
- 최종 `regression.log`: **223 tests/124.095초/exit0·실패/skip0·warning0**. 새9개+기존205개+관련 Core9개다. 사전 선언 유효성/대응 조건, 실제 계획/실행/Claude 두 검토/회고5호출, 모델/응답/기한 근거 변조·부재, 회고 지침/기한 누락·불일치, 구형 planning binding/usage byte 보존·재개방, 원래 정산/export 제외 및 기존 요청/승인 writer·질문 경로를 포함한다. parameterized argument는 test 수에 별도로 더하지 않는다.

재현:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowExecutionConditionTests|WorkflowContextTests|WorkflowRetrospectiveTests|WorkflowRetrospectiveDraftTests|WorkflowCLIVersionTests|WorkflowModelRequestTests|WorkflowConfigurationEvidenceTests|WorkflowStudyConfigurationAuditTests|WorkflowStudyTests|WorkflowStudyConfigurationTests|WorkflowStudyPersistenceTests|WorkflowStudyWorkspaceTests|WorkflowMeasurementTests|WorkflowComparisonTests|WorkflowMeasurementExportTests|WorkflowUsageMeasurementTests|WorkflowUsageTests|WorkflowHumanMeasurementTests|WorkflowHumanMeasurementStoreTests|WorkflowRetrospectiveRuntimeTests|WorkflowRetrospectiveGenerationTests|WorkflowStoreTests|WorkflowProgressTests|WorkflowArchiveTests|WorkflowPlanningWorkspaceTests|WorkflowPlanningRuntimeTests|WorkflowAdapterTests|WorkflowProviderTests|WorkflowProviderRequestTests|CodexAdapterTests|CodexApprovalWriterTests'
bash scripts/build-macos.sh
git diff --check
```

전체 Swift/Python·native UI·부모 SIGKILL/재부팅·actual CLI/파일럿은 미검증이다. 전체 명령은 `swift test`, `python3 -m unittest discover -s tests -v`이며 이번에는 변경 관련 회귀를 수행했다. Python/화면 코드는 변경하지 않았다. Workspace 완료 회고 시험은 기존 작은 근거 fixture이고 대형 회고 성공이 아니다.

### 남은 범위

- 다음 구현은 수동 A 동일 provider collector/allowlist import·누락/중복/외래 귀속이다. 순서·입력·의존 전달은 사람이 정하며 scheduler 자동 실행/context 선택을 쓰지 않는다. 이어 block 공통 시간/보정·P7 중복 방지 → 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export → 두 프로젝트 diamond·두 검토 gate·질문/승인·E2E 실패·재시작·회고·export 전체 fixture를 진행한다.
- 실효 effort·Codex 실효 모델·전체 한도 준수와 actual CLI 관측 계약은 미확인으로 유지한다. 같은 선언을 관측으로 복사하거나 실제 gate를 열어 이 미확인을 우회하지 않는다. 전체 P8·사람 전체 시간 coverage·actual 파일럿은 미완료이며 accepted는 별도 사람 평가/원래 고정 검증이다. 정산/보관/merge/exit0는 수용 판정이 아니다.
- probe 미확인 종료의 사람 확인 복구 UX·metadata1MiB·전체 human ledger 변경의 정산 무효화·평가 수정 UX, P7 대형 회고/unknown 복구·개선 수정/철회 및 §48/§42/§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 미해결을 유지한다. 실제 모델/원문 전송/비용·사용자 checkout/외부 서비스/기기/계정/게시/Git·Mac 잠금 경계를 유지한다.

### 릴리스·보존·새 세션 인계

- `release.log`: 기본 release3제품/앱·helper strict서명 **exit0·warning0**. 앱112.15초/service1.59초/launcher0.07초다. 시험 전용 compiler 옵션은 release에 쓰지 않았다. 릴리스 뒤 여유 공간 약362MiB이며 기존 파일을 삭제하지 않았다.
- 경로609→610·기존 source8/test3/문서6 수정+test1 추가다. 삭제/허용 밖 변경0·기존 일반 파일577개/링크15개·고정 source/test12개 hash를 보존했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`가 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다.
- 문서6개의 로컬 링크768개·ctx 구문/상태·diff/변경 파일 trailing whitespace 검사를 통과했다. 규칙·Package/CI·관련 없는 파일 변경은 없다. commit/push/PR/merge·새 개발 worktree/subagent를 만들지 않았다. Git commit/worktree는 기존 합성 시험 fixture에서만 사용했다.
- 구현·선행 실패/fixture 원인 분석·회귀/릴리스/보존을 마친 작업 경계에서 프로젝트의 사전 허용에 따라 같은 local/xhigh 새 채팅으로 수동 A부터 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 상단/최신 Next Actions·WORKFLOW-100·backlog 최신·이 §55·측정 계약 §5.5와 해당 코드/시험만 전달하고 과거 대화/검토 전문을 fork하지 않는다. 이 채팅은 최종 보존 검사 후 편집을 종료하고 새 채팅만 후속을 전담한다.


## 56. P8-B7 수동 A 명시 호출·로컬 usage import 기반 (2026-12-07)

### 구현과 경계

- 사람이 제공한 호출 계획을 시작하고 단계/의존 artifact/ID를 명시 예약한 뒤 전체 ContextPacket·등록을 기존 runtime에 제출한다. 수동 배정은 자동 planner/scheduler에서 제외한다. 기존 command/slot·재시도 상한·의존 currentness를 사용하며 reservation 기한에 block 기한도 적용한다. 원래 workflow 기한/정책/결과를 바꾸지 않는다.
- optional `dispatch.manualMeasurement`가 study/trial·manifest digest·선택 revision·block 기한을 고정한다. legacy nil encoding/hash를 보존한다. 재개방한 기존 예약은 일반 수동 제출에서 상태 변경 전에 거절한다. 수동 resume는 이전 호출이나 다음 단계를 실행하지 않는다. 사용자 입력을 원래 context와 먼저 대조하고, 실제 제출/소유/질문/승인/종료는 기존 adapter 경계를 유지한다.
- `WorkflowManualUsageEnvelope`는 최대512KiB·512호출·호출당64표본의 canonical local allowlist다. 원래 전체 call/command·runtime/epoch/session/turn·counter epoch·scope·hash·모델/CLI·예약·숫자를 다시 대조한다. 누락/중복/외래·바뀐 provider 숫자·알 수 없는/중복 키·다른 version을 거절하고 읽지 못한 호출을 제거하지 않는다. raw prompt/경로/임의 JSON/결과 수용은 import하지 않는다.
- source=manual은 별도 수기 receipt이며 원래 collector 숫자를 덮어쓰지 않는다. `matchesOriginalCollector`는 저장된 합성 원본과의 대응 표시이지 actual provider attestation/완전 coverage가 아니다. 부분 usage는 그대로 남긴다. import 저장은 기존 study metadata/event·revision/request ID/prefix hash를 사용하며 SQL/schema를 추가하지 않았다.
- 수동 정산은 최신 원래 source/collector 대응과 모든 호출의 완전 usage/종료·외부 호출 확인을 요구한다. 원래 산출물 준비/결과·등록 bridge가 있으면 기존 artifact/validation/전체 runner 종료 근거도 확인하고, bridge가 없으면 실패한다. merge 이력도 원래 gate로 읽는다. import/프로세스 exit0/취소 비용 정산은 accepted가 아니다. 수용은 기존 고정 검증과 명시 사람 평가다. `WorkflowUsageSummary.isFinal`은 변경하지 않았다.
- 수동 계획·계획 검토·회고의 audit 단계를 구분하고 block/실행 기한과 별도 회고 지침을 대조한다. 실효 effort·Codex 실효 모델·전체 한도 준수는 계속 미확인이며 configurationDigest=nil이다. 공개 export는 기존 숫자 allowlist/가명 패키지 그대로이고 새 로컬 식별자/모델/원래 시각/digest·수기 값은 추가하지 않는다.

### 실제 검증

로그: `.build/workflow-mvp-p8b7-20261207/`.

- `red.log`는 기존 Swift/Clang 사용자 캐시 sandbox 접근 거절이며 테스트 실행이 아니다. 허용 후 `red-permitted.log` **1 test/1실패·2issues/0.233초**에서 수동 배정이 자동 스케줄러에 선택되고 command가 생김을 재현했다.
- `reservation.log`는 새 코드의 throwing `&&` 식에 `try` 누락, `manual.log`는 테스트의 잘못된 `detail` API명, `manual2.log`는 fixture 초기화 중 self capture의 컴파일 실패다. 실제 API/초기화 순서에 맞춰 수정했으며 실행된 시험으로 세지 않는다.
- `manual3.log` **5 tests/1실패·6issues/34.927초**, `diagnostic.log` **1 test/1실패·2issues/8.518초**, `manual4.log` **8 tests/1실패·2issues/8.806초**는 구현용 fixture에 읽기 전용 `config/read`·`mcpServerStatus/list` 응답/안전 설정 확인이 없었던 문제다. 원래 reader 전체와 journal의 실행 중·session 미등록을 확인하고 fixture만 보완했다. runtime의 읽기 전용 안전 조건/시간 한도를 완화하지 않았다. 임시 진단 출력은 제거했다.
- `red-reopen.log` **1 test/1실패·3issues/0.385초**에서 이전 예약의 재제출이 실제 실행 없이 command를 제출 미확인으로 바꿈을 재현했다. 일반 수동 제출에서 observation-only ID를 거절하도록 수정했다. `manual5.log` **40 tests/14.758초/exit0**는 수동11개와 기존 스케줄러/계획/측정 회귀다. warning10은 기존 `WorkflowOrchestrationTests.swift:311` unused-try 반복이며 해당 행은 수정하지 않았다.
- `boundaries.log` **14 tests/8.726초/exit0**는 수동 질문/승인·원래 입력/usage 누락·예약/import 저장3경계·실행 중단3경계·재개방·취소/조회 경합·외래/중복/수기 구분을 포함한다. `red-phases.log` **1 test/1실패·1issue/4.788초**에서 수동 계획/계획 검토/회고를 실행 단계로 취급해 잘못된 별도 한도3개를 놓침을 재현했다. 단계 분리 뒤 `conditions.log` **41 tests/10.135초/exit0·warning0**다.
- 첫 확대 `regression.log`는 **259 tests/7실패·14issues/135.314초/exit1**이다. 새 수동6개와 기존 `workflowUsageMeasurementReadsOriginalRuntimeAfterReopen`이 원래8초 대기 중 요청/종료를 얻지 못했다. 동시 fixture 부하 영향은 가설이며 시스템 수준 원인은 확정하지 않았다. 새 수동 suite만 기존 provider suite처럼 `.serialized`로 만들었고,8초/RPC/제품 기한은 변경하지 않았다. 이 결과를 제품 성능 문제 해결로 주장하지 않는다.
- `red-artifact.log` **1 test/1실패·2issues/1.268초**에서 산출물 결과가 있어도 원래 bridge/검증 근거 없이 비용 정산이 됨을 재현했다. 원래 runtime의 artifact 준비와 결과를 확인하고 기존 artifact/runner/merge 종료 reader를 요구하도록 수정했다. `artifact-owner.log` **17 tests/18.299초/exit0**는 새16개와 앞서 실패한 기존 usage 재개방1개다.
- 최종 `regression2.log`: **260 tests/135.882초/exit0·실패/skip0·warning0**. 새16개+기존223개+추가 스케줄러/계획 서비스/Workspace21개다. 앞서 실패한 재개방 usage/수동 범위와 B의 계획·구현·Claude 두 검토·회고5호출, legacy/명시 조건·정산/재개방/export 및 기존 질문/승인을 포함한다. parameterized argument는 별도 test로 더하지 않는다. 수동 suite는 순차 실행이며 제품 성능/무제한 병렬 검증으로 확대하지 않는다.

재현:

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowManualMeasurementTests|WorkflowSchedulerTests|WorkflowPlanningServiceTests|WorkflowWorkspaceTests|WorkflowExecutionConditionTests|WorkflowContextTests|WorkflowRetrospectiveTests|WorkflowRetrospectiveDraftTests|WorkflowCLIVersionTests|WorkflowModelRequestTests|WorkflowConfigurationEvidenceTests|WorkflowStudyConfigurationAuditTests|WorkflowStudyTests|WorkflowStudyConfigurationTests|WorkflowStudyPersistenceTests|WorkflowStudyWorkspaceTests|WorkflowMeasurementTests|WorkflowComparisonTests|WorkflowMeasurementExportTests|WorkflowUsageMeasurementTests|WorkflowUsageTests|WorkflowHumanMeasurementTests|WorkflowHumanMeasurementStoreTests|WorkflowRetrospectiveRuntimeTests|WorkflowRetrospectiveGenerationTests|WorkflowStoreTests|WorkflowProgressTests|WorkflowArchiveTests|WorkflowPlanningWorkspaceTests|WorkflowPlanningRuntimeTests|WorkflowAdapterTests|WorkflowProviderTests|WorkflowProviderRequestTests|CodexAdapterTests|CodexApprovalWriterTests'
bash scripts/build-macos.sh
git diff --check
```

### 남은 범위

- **수동 A의 명시 호출/collector/import API 기반**이다. 정상 candidate commit/tree 제출·고정 평가·의존 산출물 전달/보완·Claude 후보 검토·완료 회고까지의 실제 합성 Workspace 결합은 다음 범위다. 이번4역할 fixture는 의존 없는 명시 호출과 취소 비용 정산이며 전체 수동 개발 성공/accepted의 증명이 아니다. 산출물 근거 누락 차단은 검증했으나 수동 artifact 전체 정산 성공은 아직 검증하지 않았다.
- 수동 제출은 자동 진행 task를 시작하지 않으며 지속 관측/종료·기한 처리는 호출자의 `snapshot/updates` polling을 전제로 한다. 이번 fixture도 명시 polling을 사용했다. 다음 Workspace 결합에서 관측 task의 소유/수명·취소·중지/기한·재개방을 검증한다. 관측과 사람이 선택해야 하는 다음 단계/입력/실행은 별개이며 전체 자율 기한 처리 완료로 주장하지 않는다.
- 이어 block 공통 시간/보정·P7 중복 방지 → 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export → 두 프로젝트 diamond·두 검토 gate·질문/승인·E2E 실패·재시작·회고·export 전체 fixture다. 같은 provider/모델의 관측 비용만으로 비교 가능성을 확정하지 않는다.
- actual CLI/실효 effort·전체 한도/파일럿·native UI·부모 SIGKILL/재부팅·전체 Swift/Python은 미검증이다. Python 제품 코드는 변경하지 않았다. 전체 검사 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다. full scope 완료로 확대하지 않는다.
- probe 사람 확인 복구 UX·metadata1MiB·전체 human ledger 변경의 정산 무효화·평가 수정 UX, P7 대형 회고/unknown 복구·개선 수정/철회, §48/§42/§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 미해결을 유지한다. 실제 모델/원문 전송/비용·사용자 checkout/외부 서비스/기기/계정/게시/Git·Mac 잠금 경계는 변함없다.

### 릴리스·보존·인계

- `release.log`: 기본 release3제품/앱·helper strict서명 **exit0·warning0**. 앱105.74초/service1.58초/launcher0.07초다. 시험 전용 compiler 옵션은 release에 쓰지 않았다. 릴리스 뒤 여유 공간은 약341MiB이며 기존 파일을 삭제하지 않았다.
- 경로610→612·기존 source8/문서6 수정+source1/test1 추가다. 삭제/허용 밖 변경0·기존 일반 파일581개/링크15개·최종 회귀 전 고정한 source/test415개 hash를 보존했다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`가 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다.
- 문서6개의 로컬 링크775개·ctx 구문/상태·diff/변경 파일 trailing whitespace 검사를 통과했다. 규칙·Package/CI·관련 없는 파일 변경은 없다. commit/push/PR/merge·새 개발 worktree/subagent를 만들지 않았다. Git commit/worktree는 기존 합성 시험 fixture에서만 사용했다.
- 구현·선행 실패/fixture 원인 분석·회귀/릴리스/보존을 마친 경계에서 프로젝트의 사전 허용에 따라 같은 local/xhigh 새 채팅으로 나머지 수동 전체 흐름부터 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 상단/최신 Next Actions·WORKFLOW-101·backlog 최신·이 §56·측정 계약 §5.6·P8 구현 계획과 해당 코드/시험만 전달하고 과거 대화/검토 전문을 fork하지 않는다. 이 채팅은 최종 보존 확인 뒤 파일 편집을 종료하고 새 채팅만 후속을 전담한다.


## 57. P8-B8 수동 A 후보·보완·완료 회고 Workspace 결합 (2026-12-07)

### 구현과 경계

- 명시 수동 제출을 기록한 Workspace가500ms 관측 task를 소유한다. 화면 조회와 원래 runtime polling을 공유하고 close에서 취소/대기한다. 호출자가 취소돼도 이미 소유한 자식의 종료/기한 확인을 계속한다. 관측은 artifact 확정/검증·다음 단계/맥락/재시도를 선택하지 않는다. 재개방/수동 resume는 자동 제출하지 않는다.
- 수동 예약에 원래 명시 refinement를 연결한다. 사람이 보완 대상 단계와 이전 artifact ID를 공급해야 하며 현재 의존 artifact와 원래 refinement 선택을 대조한다. 이전 의존 입력으로 보완 선택을 우회하거나 자동 실행하지 않는다.
- 별도 완료 회고는 기존 P7 request/invocation/reader와600초 계약을 유지한다. 수동 block 시작 전·전체600초 예약이 block 밖이면 제출 전에 거절한다. 기존 기한을 바꾸지 않으며 남은 시간이600초보다 짧을 때 축소 호출 UX는 없다. 전체 준비→정리 budget·RPC/승인·동시/재시도 준수는 여전히 미확인이다.
- 수동 envelope/import는 원래 완료 회고 call/usage를 포함한다. 원래 invocation을 수동 dispatch로 소급 복사하지 않는다. 누락 회고/읽기 실패를 작은 호출 목록으로 숨기지 않고 원래 source가 달라지면 현재 정산으로 보지 않는다. 보관 후 정산은 보관 gate와 동일한 회고·artifact/runner·merge 전체 종료 proof를 재계산한다. accepted는 고정 검증과 명시 사람 평가에서만 온다.
- 보완 후 회고에서 발견한 `Set<UUID>` 직렬화 순서 문제를 수정했다. 집합은 순서가 없어 decode 후 같은 내용의 배열 순서가 달라졌고 source hash가 바뀌어 `corrupt`가 됐다. `WorkflowExecutionState`는 기존 세 ID 배열의 읽은 순서를 내부에 보존하고 구성원이 바뀐 집합만 정렬해 encode한다. 의미상 equality는 원래 Set 비교이며 중복 ID 배열은 거절한다. 기존 JSON key/SQL/schema·nil encoding·저장된 순서/hash를 유지한다.
- configurationDigest=nil·actual gate 폐쇄·`WorkflowUsageSummary.isFinal`·공개 숫자 allowlist를 유지한다. 새 모델/로컬 ID/시각/hash·원문·보완 지시는 공개 패키지에 넣지 않는다. 새 public 필수 인자·DB migration·Package/CI 변경은 없다.

### 실제 검증

로그: `.build/workflow-mvp-p8b8-20261207/`.

- `red-observation.log`는 새 시험의 throwing `&&` 구문 오류로 실행 전 컴파일 실패다. 수정 뒤 `red-observation2.log` **1 test/1실패·1issue/8.384초/exit1**에서 화면 polling 없이 종료한 호출이 슬롯을 계속 점유함을 재현했다. 관측 task/공유 polling 연결 뒤 `observation.log` **20 tests/18.990초/exit0·warning0**다.
- `red-workspace.log`는 파일 내부 전용 시험 fixture 참조의 컴파일 실패다. fixture 접근을 공유하도록 바꿨다. `red-workspace2.log` **4 tests/1실패·6issues/13.865초**, `diagnostic-producer.log` **1 test/1실패·4issues/13.165초**에서 Python 헤더 생성기에 셸 검증 본문을 준 fixture 오류를 확인했다. 검증 결과가 실패여서 다음 의존 단계가 막혔으며 제품 gate를 완화하지 않았다.
- `red-workspace3.log` **1 test/1실패·4issues/15.792초**, `diagnostic-candidate.log` **5 tests/2실패·5issues/16.176초**는 첫 산출물에 아직 없는 파일을 literal allowlist에 넣은 fixture와 호출자 취소가 아닌 자식 checkpoint를 기대한 시험 문제다. 합성 base의 명시 파일과 실제 호출자 checkpoint를 맞췄다.
- `red-workspace4.log` **5 tests/1실패·4issues/155.089초/exit1**: 정상 분기는 완료 회고까지 진행했지만 전체 import에서 `invalidReference`, 보완 분기는 선택한 이전 artifact의 수동 예약에서 `invalidReference`였다. 보완 입력과 별도 회고 reader/정산 proof를 연결했다. 관측4개는 통과했다.
- `red-retrospective-window.log` **1 test/1실패·4issues/0.279초/exit1**에서 미시작 block과 block 밖으로 끝나는 회고 예약이 저장됨을 재현했다. 기존600초 계약 전체가 등록 block에 들어오도록 admission을 추가했다.
- `workspace.log` **6 tests/1실패·2issues/246.405초/exit1·warning0**: 정상 candidate/평가/수용/반영/E2E/회고/import/정산/재개방 분기와 관측/회고 기한 검사는 진행했으나, 보완 분기의 완료 회고에서 `corrupt`가 발생했다. 이 실행을 전체 결합 통과로 세지 않는다.
- `red-encoding.log` **2 tests/2실패·49issues/0.011초/exit1**에서 세 실행 Set의 decode/encode 순서·해시 변화를 작은 Core 시험으로 재현했다. 기존 순서 보존/변경 집합 정렬 뒤 `encoding.log` **24 tests/12.007초/exit0**다. warning18은 기존 `WorkflowOrchestrationTests.swift:311` unused-try 진단의 반복이며 해당 파일은 수정하지 않았다.
- `manual-final.log`: **26 tests/263.290초/exit0·실패/skip0·warning0**. 수동17개(기존16+회고 기한1), 관측5개, 실행 인코딩3개, 정상/보완 두 인자의 Workspace 결합1개다. 정상/보완 후보·현재 의존 입력/기존 입력 거절·고정 검증/명시 수용·합성 반영/E2E·완료 회고·전체 import/정산·재개방·누락 회고 import 거절·원래 회고 usage 누락 시 미정산과 복구를 확인했다. 숫자는 각각 Codex320/420·Claude100/200으로 원래 합성 호출 합계와 일치하고 configurationDigest는 nil이다.
- 첫 확대 `regression.log`: **327 tests/4실패·8issues/202.034초·warning0**. 기존 관측 loop는 fixture 준비9.5625초가 자체4초 deadline을 지나 관측0회/자식 alive·slot 보유·timeout 미기록4issues였고, 기존 usage 재개방은8초 내 종료 미관측1issue, 기존 보완 Workspace는 종료 대기와 `incomplete`2issues였다. 수동 partial-usage 조회에는 `conflict`1issue가 있었다. 실행 세션 종료 코드는 회수하지 못했으며 Swift Testing의 최종 실패 요약을 근거로 기록한다.
- `isolated.log`: 위4개 그대로 **4 tests/84.660초/exit0·warning0**. 첫 확대의 실패를 지우거나 제품 성능 해결로 주장하지 않는다. 동시 fixture 부하 영향은 가설이다. 수동 조회의 정확한 throw 지점은 첫 로그만으로 확정하지 않았다. 코드상 미제출 예약의 첫 관측도 command revision/source를 바꾸며 원래 reader는 읽는 중 source 변경을 `conflict`로 거절한다. 해당 partial-usage 시험에 새 예약 후 명시 `snapshot()`을 넣어 첫 관측을 마친 뒤 모집단/숫자를 검사한다. 제품의 재검증 guard·기한·시험 대기는 바꾸지 않았고 기존 command-only 관측 경합 거절 시험을 유지한다.
- `baseline-regression.log`: §56의 기존 묶음에 회고 block 시험1개가 추가된 **261 tests/139.055초/exit0·실패/skip0·warning0**다. 수동17개·원래 command-only source 변경 거절·기존 usage 재개방·B 전체5호출/평가/정산/재개방/export를 포함한다. `manual-final.log` 이후 제품 코드는 그대로이며 partial-usage 시험의 첫 관측 순서만 명시했다.
- `additional-regression.log`: 직접 영향 Core/보완/산출물/후보/회고/관측/복구 **66 tests/65통과·1실패·2issues/87.091초/exit1·warning0**. 기존 `workflowRefinementWorkspaceRestoresSelectionAndRerunsReview`가 첫2개 command의30초 종료 대기에서 다시 실패했고 snapshot의 issues는 비어 있었다. 기존 시험/대기 조건은 변경하지 않았다. 해당 시험은 앞의4개 묶음에서 통과했으나 추가 병렬 묶음의 실패는 미해결로 남긴다.
- `refinement-isolated.log`: 기존 보완 Workspace 그대로 **1 test/84.281초/exit0·실패/skip0·warning0**. 단독 통과는 추가 병렬 묶음의 실패를 해소한 결과가 아니다. 병렬 성능/타이밍 한계는 후속 기록에 유지한다. 전체 Swift/Python 검증은 실행하지 않았다.

재현: 기존261개 묶음은 §56의 회귀 명령과 같다. 아래 추가 영향 묶음의 병렬 실패와 단독 결과를 구분해서 해석한다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowManualMeasurementTests|WorkflowManualObservationTests|WorkflowManualWorkspaceTests|WorkflowExecutionEncodingTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowGraphTests|WorkflowModelTests|WorkflowRefinementTests|WorkflowRefinementWorkspaceTests|WorkflowArtifactBridgeTests|WorkflowCandidateOrchestrationTests|WorkflowRetrospectiveStoreTests|WorkflowObservationTests|WorkflowArchiveStoreTests|WorkflowRecoveryTests'
swift test --disable-index-store -Xswiftc -gnone --filter WorkflowRefinementWorkspaceTests
bash scripts/build-macos.sh
git diff --check
```

### 남은 범위

- 수동 A의 두 producer 의존 경로·후보 검토·보완·평가와 작은 원래 완료 근거 fixture다. 모든 단계/ID/입력/실행 순서와 완료 회고 요청은 시험의 사람 역할이 명시한다. 원래 bridge/runner를 명시 호출하며 자동 planner/scheduler/context 선택은 쓰지 않는다. 전체 계획 검토와 두 프로젝트 diamond fixture를 대신하지 않는다.
- 완료 회고는 기존 B fixture처럼 원래 workflow·merge·E2E 세 근거를 사용한다.32KiB 초과 전체 회고·unknown 복구 UX는 해결하지 않았다. 정상/보완/종료 비용 합성 수치는 생산성 또는 actual provider 인증이 아니다.
- 다음은 block 공통 시간/사전 배분·보정/P7 중복 방지 → 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export → 두 프로젝트 전체 fixture다. 실제 CLI/실효 effort·전체 budget·파일럿/native UI·부모 SIGKILL/재부팅/전체 Swift/Python은 미검증이다. 전체 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다.
- 기존 probe 사람 확인 복구 UX·metadata1MiB·human ledger 변경 정산 무효화·평가 수정 UX·개선 수정/철회와 §56/§48/§42/§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 미해결을 유지한다. 이번 결합 실행 시간도 성능 해결 근거가 아니다. 실제 전송/모델/비용·사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계는 유지한다.

### 릴리스·보존·인계

- `release.log`: 기본 release3제품/앱·helper strict서명 **exit0·warning0**. 앱121.45초/service1.64초/launcher0.07초다. 시험 전용 compiler 옵션은 release에 쓰지 않았고 서비스/실제 CLI는 실행하지 않았다. 릴리스 뒤 여유 공간은 약280MiB이며 기존 파일을 삭제하지 않았다.
- 경로612→615·기존 제품4/시험2/문서6 수정+시험3 추가다. 삭제/허용 밖 변경0·기존 일반 파일585개/링크15개·최종 고정 source/test406개를 보존했다. `baseline.json`, `source-freeze-before-test-sync.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`가 근거다. 집중26개 이후 제품 변경은 없으며 source freeze 재작성은 partial-usage 시험의 명시 첫 관측3줄뿐이다.
- 문서6개의 로컬 링크782개·ctx 구문/상태·diff/변경 파일 trailing whitespace를 확인했다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다. 규칙·Package/CI·관련 없는 파일·SQL/schema 변경은 없고 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않았다. Git 조작은 기존 합성 fixture의 임시 저장소에만 있었다.
- 구현·실패 원인 분석·집중/분리 회귀·릴리스·보존을 마친 경계에서 프로젝트의 사전 허용에 따라 같은 local/xhigh 새 채팅으로 block 공통 시간/보정·P7 중복 방지부터 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 이 §57·상단/최신 Next Actions·WORKFLOW-102·backlog 최신·측정 계약 §5.7·구현 계획 P8와 관련 코드/시험만 전달한다. 과거 대화/검토 전문을 fork하지 않으며 이 채팅은 최종 보존 확인 뒤 파일 편집을 종료하고 새 채팅만 후속을 전담한다. 병렬 실패·actual/실효 조건·전체 회고/시간 coverage 등 남은 범위를 완료로 표현하지 않는다.

## 58. P8-B9 block 공통 시간·P7 중복 방지 (2026-12-07)

### 구현과 경계

- `WorkflowHumanCommand`의 optional `commonBlock`과 projection을 추가한다. 공통 작업 시작만 study/block 귀속을 가지며 Store가 원래 immutable manifest의 workflow 배정/실제 block 시작을 대조한다. 시작 전/외래 scope·setup/중지/보정/설문의 새 귀속을 거절한다. 기존 nil encoding·이벤트 key·원장/정산 hash를 유지한다.
- P7과 같은 원장에서 단일 활성 타이머·겹침·보정을 검사한다. 공통 구간은 전용 작업/초기 설정 합계에서 제외하며 중지/보정에서 원래 귀속을 바꿀 수 없다. 원래 UTC/epoch/보정 사유를 보존하고 재시작 뒤 미확인 시간을 실제 포착값으로 바꾸지 않는다. block 시작 전 보정은 거절하고 기한 후 정리 비용은 보존한다.
- 새 공통 시작의 이벤트 key에 원래 entry digest를 연결했다. optional scope 삭제가 P7 시간으로 조용히 바뀌는 결함을 선행 시험으로 재현하고 차단했다. 외래 scope/이벤트 불일치는 corrupt이며 로컬 일관성 검사다. 원장과 이벤트를 함께 조작하는 공격에 대한 인증은 아니다.
- study dataset은 공통 원장을 먼저 읽고 모든 원래 trial source와 await 뒤 다시 비교한다. 공통 시간은 block에 한 번 반영하고 기존 metric-v1 계산기가 사전 고정된 전체 배정 수로 균등 배분한다. 실패/미확인 trial도 분모에 남는다. 기록된 값은 partial, 누락/미확정은 unknown이며 명시 0과 누락을 구분한다. configurationDigest=nil·accepted/정산/전체 시간 포착은 별개다.
- 작업 상세는 시작한 등록 block에서만 `공통 조정 시작`과 묶음 기록 분을 제공한다. 원래 중지/보정·다른 작업 이동 경로를 재사용하고 P7 전용 시간과 구분한다. 새 필수 인자·SQL/schema·Package/CI·공개 숫자 allowlist 변경은 없다. 원래 ID/시각/귀속/hash·보정 메모를 공개 export하지 않는다.

### 실제 검증

로그: `.build/workflow-mvp-p8b9-20261207/`.

- `red-core.log`: sandbox의 기존 사용자 Swift/Clang 캐시 쓰기 제한으로 manifest 컴파일 전 exit1. 새 캐시를 복제하지 않고 기존 캐시 접근을 허용받아 재실행했다. 이는 제품 시험 실패가 아니다.
- `red-core-escalated.log`: **1 test/1실패·2issues/0.006초/exit1·warning0**. 공통 scope를 decode하면서 버리고 P7 작업 시간으로 합산하는 것을 재현했다.
- `red-store.log`: **1 test/1실패·2issues/0.112초/exit1**. 아직 시작하지 않은 block의 공통 타이머 저장을 재현했다. warning 표식72회는 기존 CodexSession/ParallelWorkspace/WorkflowOrchestration/WorkflowPlanningRuntime의 unused-try 반복이며 해당 파일을 수정하지 않았다.
- `core-store.log`: **18 tests/0.409초/exit0·실패/skip0**. 공통/P7 동시 타이머·양방향 보정 겹침·재시작/수정·legacy nil encoding과 기존 저장 실패/재개방을 확인했다. 기존 WorkflowOrchestrationTests.swift:311 unused-try warning 표식18회다.
- `red-ui.log`는 새 optional UI 인자 미구현으로 실행 전 컴파일 실패다. signature 추가 후 `red-ui-forwarding.log` **11 tests/1실패·3issues/0.808초/exit1·warning0**에서 UI가 공통 귀속을 command에 전달하지 않는 것을 재현했다. 전달을 연결한 뒤 `focused.log` **55 tests/10.669초/exit0·warning0**다.
- `red-scope-integrity.log`: **1 test/1실패·1issue/0.176초/exit1·warning0**. 외래 block은 거절했으나 scope 삭제가 유효한 P7 기록으로 열리는 경로를 재현했다. 새 공통 시작 key의 entry digest 대조를 추가했다.
- `focused-final.log`: **58 tests/10.968초/exit0·실패/skip0**. 공통4 Core+9 Store 시험과 기존 사람 시간/화면·comparison/export·study를 포함한다. Store는 두 프로젝트/같은 block의 두 배정으로 전체 분모 균등 배분, scope 삭제/외래 변조, 저장3경계·idempotency·동시 시작·Workspace 재개방/명시0 보정·조회 경합·기한 후 정리 비용/수용 상태 보존·공개 메모/ID 제외를 확인했다. 기존 WorkflowOrchestrationTests.swift:311 unused-try warning 표식18회다.
- `regression.log`: **84 tests/94.152초/exit0·실패/skip0·warning0**. 기존 study 조건/audit·평가/정산 저장·Workspace 전체5호출·수동 import·usage·회고·보관·저장소·실행 인코딩을 확인했다. 원래 configurationDigest=nil/정산 현재성·legacy encoding·공개 제외를 유지한다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowCommonHumanMeasurement|WorkflowHumanMeasurement|WorkflowComparisonTests|WorkflowMeasurementExportTests|WorkflowStudyTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowStudyConfigurationTests|WorkflowStudyConfigurationAuditTests|WorkflowStudyPersistenceTests|WorkflowStudyWorkspaceTests|WorkflowManualMeasurementTests|WorkflowUsageMeasurementTests|WorkflowRetrospectiveStoreTests|WorkflowArchiveStoreTests|WorkflowStoreTests|WorkflowExecutionEncodingTests|WorkflowMeasurementTests'
bash scripts/build-macos.sh
git diff --check
```

### 남은 범위

- 다음은 성과 사용 기록/비교·study 사전 조건/배정·수동 입력/import/평가·원자료/coverage/빈 상태·명시 export UI, 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고·export 전체 fixture다. 이번 UI는 작업 상세 타이머 연결이며 전체 성과 화면이나 native UI 실측은 아니다.
- 사람 전체 시간 coverage는 partial/unknown이다. global human ledger의 다른 작업 변경까지 정산을 무효화하는 범위·metadata1MiB·평가 수정 UX·probe 사람 복구·P7 대형32KiB 회고/unknown 복구·개선 수정/철회와 기존 §57/§56/§48/§42/§40·P6-H/P6-B/P5-B/P3-O/P3-L 및 병렬 타이밍/성능 한계를 유지한다. §57의 실패 이력을 이번84개 통과로 해소하지 않는다.
- 실제 CLI/실효 effort·Codex 모델·전체 준비→정리 budget/RPC/승인/동시/재시도 준수·actual 파일럿은 미확인이다. configurationDigest=nil·actual gate 폐쇄를 유지한다. 전체 Swift/Python/native UI·부모 SIGKILL/재부팅은 실행하지 않았다. 전체 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다. 이번 변경은 Swift/문서이며 관련 회귀만 실행했다.
- 실제 모델/원문 전송·비용·사용자 checkout/외부 서비스·기기·계정·게시/Git·Mac 잠금 경계를 유지한다.

### P8-B9 릴리스·보존·인계

- `release.log`: 기본 release3제품/앱·helper strict서명 **exit0·warning0**. 앱114.46초/service1.66초/launcher0.07초다. 시험 전용 compiler 옵션을 release에 사용하지 않았고 서비스/실제 CLI를 실행하지 않았다. release 뒤 여유 공간 약305MiB이며 기존 파일/캐시를 삭제하지 않았다.
- 경로615→617·기존 제품5/시험1/문서6 수정+시험2 추가, 삭제/허용 밖 변경0·기존 일반 파일588개/링크15개를 보존했다. 고정 source/test408개는 최종 집중/회귀 이후 변경하지 않았다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`, `exit-codes.json`이 근거다.
- 문서6개의 로컬 링크789개·ctx 구문/상태·diff/변경 파일 whitespace를 확인했다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다. 규칙·Package/CI·SQL/schema·관련 없는 파일을 바꾸지 않았고 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않았다. Git 조작은 기존 합성 fixture의 임시 저장소 안에서만 있었다.
- 여러 구현·실패 회귀·집중/회귀·릴리스 뒤 작업 경계에서 프로젝트 사전 허용대로 같은 local/xhigh 새 채팅에 성과/명시 export UI부터 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 최신 상단/Next Actions·WORKFLOW-103·backlog·이 §58·측정 계약 §5.8·P8 계획과 필요한 코드/시험만 읽고 이전 전문을 반복하지 않는다. 이 채팅은 최종 보존 확인 뒤 모든 편집/실행을 종료하며 새 채팅만 후속을 전담한다.


## 59. P8-B10 성과 조회·명시 export UI (2026-12-08)

### 구현과 경계

- Workflow 좌측의 `성과`에서 `사용 기록 / 비교 측정`을 연다. 읽기 전용 `measurementUsage`를 기존 collector에 연결했고, API 추가 외에 원래 실행/정산/accepted/SQL/schema·공개 숫자 allowlist 계약을 바꾸지 않았다. 새 라이브러리·Package/CI 변경은 없다.
- 사용 기록은 프로젝트/기간·업무 상태·전용 작업/초기 설정 시간·provider 입력/출력·만족도 분포를 표시한다. 기간은 호출/usage sample/사람 원장/실행 시작의 마지막 계측 활동으로 작업을 선택한 뒤 전체 기록을 표시한다. 시각 미확인은 포함 여부와 수를 따로 보여 주고 역전 기간은 빈 결과다. 업무 완료/보관을 수용으로 바꾸지 않으며 조회 실패도 행에 보존한다. 사람 시간 partial/unknown·명시0/누락 구분과 공통 시간의 비교 전용 배분을 유지한다.
- 비교는 사전 등록 전체 배정과 metric-v1 계산기를 사용한다. 사용 기록 필터로 분모를 바꾸지 않고 조건·A/B 배정/고정 평가표·paired block/작업 원자료·K1/K2/K3·설문/품질 관찰창·정산/coverage·실효 조건 누락/불일치를 펼친다. 목록/비교 조회 실패와 취소/선택 전환의 늦은 응답에서 이전 자료/export 가능 상태를 비운다. 무자료는 빈 상태이며 예시 숫자를 생성하지 않는다.
- 내보내기는 폴더를 명시 선택한 뒤 화면의 dataset/study revision을 다시 대조한다. 변경되면 재조회가 필요하고, 같으면 기존 가명7파일 allowlist package/writer를 사용한다. 기존 폴더를 덮어쓰지 않는다. 원문/조건 본문/개인 경로/원래 ID/수기 메모는 제외하고, 부분 쓰기 실패는 성공으로 표시하지 않는다. 외부 게시·실제 CLI를 실행하지 않는다.
- 여러 행을 읽는 동안 이전 작업의 사람 기록이 바뀌는 경합을 재현했다. 행별 검사에 더해 모든 원장이 같은 버전인지와 마지막 현재성을 대조한다. 전체 사용 기록은 작업별 순차 관측이며 여러 DB에 걸친 원자적 snapshot을 주장하지 않는다. comparison/export는 기존 dataset의 원래 source 재대조도 유지한다.

### 실제 검증

로그: `.build/workflow-mvp-p8b10-20261207/` (시작 날짜의 경로를 유지했다).

- `red-ui.log`: 기존 사용자 Swift/Clang 캐시의 sandbox 쓰기 제한으로 manifest 컴파일 전 exit1. 기존 캐시 접근을 허용받아 재실행했으며 제품 시험 실패가 아니다.
- `red-ui-escalated.log`: **2 tests/2실패·8issues/0.174초/exit1**. 빈 상태의 로드 완료, 사전 배정/미확인 분모와 내보내기 연결이 없는 것을 stub으로 재현했다. 기존 CodexSessionTests/ParallelWorkspaceTests unused-try 경고 표식16회다. `green-model.log`는 새 catch의 error 이름 shadowing에 따른 컴파일 실패/exit1이며 시험 실행 전이다. `self.error`로 바로잡았다.
- `ui-focused.log`: **7 tests/1.351초/exit0·실패/skip0**. 위 기존 unused-try 경고 표식16회다. 실제 빈/두 프로젝트 Workspace·숫자 package 검증/원래 식별값 제외·기존 폴더 충돌·명시0/누락/조회 실패·선택 전환/취소·자료 변경 차단·앱 작업 복귀를 확인했다.
- `red-usage-race.log`: **1 test/1실패·1issue/0.267초/exit1·warning0**. 뒤 작업 조회 직전에 앞 작업의 설문을 바꾸면 행별 검사만으로 서로 다른 사람 원장이 섞이는 것을 재현했다. 전역 대조 뒤 `focused.log` **53 tests/11.548초/exit0·warning0**다.
- `red-date-range.log`: **1 test/1실패·1issue/0.292초/exit1·warning0**. 역전된 기간에 시각 미확인 행이 포함되는 것을 재현하고 필터 전체를 빈 결과로 막았다.
- `focused-final.log`: **54 tests/11.485초/exit0·실패/skip0·warning0**. 새 UI9개와 기존 사람 시간 화면·comparison/export·study·공통 시간 회귀다. 숫자가 같아도 study revision 변경 시 저장 차단, 전역 원장 경합/역전 기간, source 변경·외래 dataset·조회 오류·선택/취소와 가명 package 재계산을 확인했다.
- `regression.log`: **68 tests/93.643초/exit0·실패/skip0·warning0**. 기존 usage·study 선언/audit/평가·정산 저장/전체5호출 Workspace·수동 import·사람 기록·inbox/계획/회고/보관 화면을 확인했다. 전체 회귀 또는 §57 병렬 타이밍 문제 해결을 주장하지 않는다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowMetricsViewTests|WorkflowHumanMeasurementViewTests|WorkflowComparisonTests|WorkflowMeasurementExportTests|WorkflowStudyTests|WorkflowCommonHumanMeasurement'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowUsageMeasurementTests|WorkflowStudyConfigurationTests|WorkflowStudyConfigurationAuditTests|WorkflowStudyPersistenceTests|WorkflowStudyWorkspaceTests|WorkflowManualMeasurementTests|WorkflowHumanMeasurementTests|WorkflowInboxTests|WorkflowRetrospectiveViewTests|WorkflowArchiveViewTests|WorkflowPlanningTests'
bash scripts/build-macos.sh
git diff --check
```

### 남은 범위

- 다음은 study 사전 등록/조건·A/B 배정 편집·block 시작·수동 입력/import·고정 평가/정산 조작 UI다. 현 화면은 기존 합성 API 기록의 읽기/원자료·명시 export다. 수동 A의 단계/ID/입력/실행 순서/보완/회고 요청은 사람이 정하고 자동 planner/scheduler/context 선택으로 대체하지 않는다.
- 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다. 이번 두 프로젝트 UI fixture는 미실행 배정/조회/export이며 전체 실행 fixture나 native UI 조작 실측이 아니다. B8의 두 producer 후보 경로/작은 회고 범위도 유지한다.
- configurationDigest=nil·actual gate 폐쇄다. 실효 effort/Codex 모델·전체 준비→정리 budget/RPC/승인/동시/재시도·사람 전체 시간 포착은 미확인이다. 선언/요청/버전/예약/import 일치·hasMismatch=false를 비교 가능성으로 올리지 않는다. P7 회고의 원래600초/block admission을 유지하고 기한 축소 UX를 추가하지 않는다.
- 기존 metadata1MiB·global human ledger 변경의 다른 작업 정산 무효화·평가 수정 UX·probe 복구·P7 대형32KiB 회고/unknown 복구·개선 수정/철회와 §57/§56/§48/§42/§40·P6-H/P6-B/P5-B/P3-O/P3-L 및 병렬 성능 문제를 유지한다.
- 전체 Swift/Python·native UI·부모 SIGKILL/재부팅·실제 CLI를 실행하지 않았다. 전체 명령은 `swift test`, `python3 -m unittest discover -s tests -v`다. 이번은 Swift UI/문서 변경에 맞는 집중/관련 회귀다. 실제 모델/원문 전송/비용·사용자 checkout/외부 서비스·기기·계정·게시/Git·Mac 잠금 경계를 유지한다.

### P8-B10 릴리스·보존·인계

- `release.log`: 기본 release3제품/앱·helper strict서명 **exit0·warning0**. 앱100.21초/service1.78초/launcher0.07초다. 시험 전용 compiler 옵션을 release에 사용하지 않았고 앱·실제 CLI·서비스를 실행하지 않았다. 빌드 전 약275MiB/후 약270MiB이며 기존 파일/캐시를 삭제하지 않았다.
- 경로617→620·기존 제품3/문서7 수정+제품2/시험1 추가, 삭제/허용 밖 변경0이다. `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`, `exit-codes.json`을 근거로 기존 미커밋과 source/test423개 고정 상태를 확인한다. 기존 일반 파일602개/링크15개를 보존했고 문서7개의 로컬 링크835개·ctx 구문/상태·diff/변경 파일 whitespace 검사를 통과했다.
- HEAD `b042386`/branch `feat/codex-collection-probe`를 유지한다. 규칙·Package/CI·SQL/schema·관련 없는 파일을 바꾸지 않고 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않았다. 기존 synthetic fixture의 임시 저장소 외 Git 변경을 하지 않았다.
- 구현·경합/입력 디버깅·집중/회귀·릴리스 뒤 작업 경계에서 사전 허용대로 같은 local/xhigh 새 채팅에 조작 UI부터 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 상단/Next Actions·WORKFLOW-104·backlog·이 §59·측정 계약 §5.9/§8·P8 계획과 필요한 코드/시험만 읽고 이전 전문을 반복하지 않는다. 이 채팅은 최종 보존 확인 뒤 모든 편집/실행을 종료하며 새 채팅만 후속을 전담한다.


## 60. P8-B11 사전 등록·계측 입력·고정 평가/정산 UI (2026-12-08)

### 구현과 경계

- 성과 비교의 `측정 등록·기록…`에서 초안 조건/A/B 순서·배정·고정 평가표를 편집하고 기존 immutable manifest로 등록한다. block 시작은 시간만 고정한다. 사전 조건은 optional 선언이며 저장된 작업 정책·계획/후보 두 검토 지점·P7 원래600초를 유지한다. 설정 미선언을 일치로 취급하지 않는다.
- 수동 A의 원래 전체 호출 조회·로컬 canonical envelope 파일/텍스트 입력·명시 수기 source·대조 저장을 연결했다. 읽기는 일반 파일/512KiB 제한이고 import의 원래 strict allowlist·귀속·전체 호출/현재성 검증을 사용한다. 수기 값으로 정산/수용을 생성하지 않는다.
- Git 반영 전 사람의 후보 선택/요구 평가·수용 판단과 기존 고정 검증 근거 저장·전체 호출 정산을 연결했다. 초기 판단은 미선택이고 후보 전환 시 미저장 평가는 비운다. 평가는 기존 한 번 고정 계약이며 수정/덮어쓰기를 추가하지 않는다. 외부 호출 선언도 기본 미확인이다.
- 고정 평가가 있으면 반영 후에도 원래 assessment/evaluation과 검증 파일을 조회한다. 새 평가는 반영 전 완료 후보를 사용하고 사전 등록한 check만 선택한다. 조회가 반영·수용 권한을 생성하지 않으며 파일 누락/손상은 실패한다.
- 새 `WorkflowStudyCommand`는 원래 API와 요청 ID/expected revision/action 내용 대조를 연결하는 인터페이스다. 저장 원장·SQL/schema·public export 형식을 바꾸지 않는다. 응답 유실/취소·충돌은 pending 상태로 쓰기를 막고 재조회는 재전송하지 않는다. 같은 ID의 다른 내용·외래 study를 성공으로 받지 않는다. 조회 실패는 이전 자료 표시와 쓰기 차단을 구분한다.
- 수동 입력은 **계측 기록**이다. 수동 A의 단계/계획/ID·prompt·의존 산출물·보완/회고 제출을 사람이 지정하는 실행 UI와 두 프로젝트 전체 diamond fixture는 아직 남는다. 이번 기존 두 producer/작은 회고 fixture를 전체 흐름의 대체로 쓰지 않는다.

### 실제 검증

로그: `.build/workflow-mvp-p8b11-20261208/`. 아래는 실행된 결과만 기록한다.

- `red-ui.log`: stub 상태의 등록/시작 연결 **2 tests·4issues·0.185초·exit1**. `green-model.log`: 동일2개 **0.216초·exit0**. 전체 모듈 재컴파일 때 기존 unused-try 경고가 출력됐다.
- `ui-build.log`: 런타임 내부 전용 `safePath`/memberwise initializer 접근으로 컴파일 실패·exit1. 경로 최종 검증을 기존 Runtime API에 맡기고 수기 source 변환용 공개 메서드로 고쳤다. 시험 실행 전 실패다.
- `red-candidate-selection.log`: **8 tests·1issue·0.615초·exit1**. 후보를 바꾸면 이전 후보의 사람 평가가 남는 문제를 재현했다. 후보 ID 전환 시 평가/수용 입력을 비우도록 수정했다.
- `focused.log`: **34 tests/270.440초/exit0·실패/skip0·warning0**. 등록·시작·응답 유실/충돌·후보 귀속과 기존 Metrics·Study·저장 장애·수동 Workspace 정상/보완·평가/import/정산/재개방을 확인했다. 느린 구간의2초 스택 표본은 기존 runtime 관측/Git 후보 조회 중이었고 기존 §57의263.290초와 같은 수 분 범위였다. 성능 개선이나 §57 타이밍 문제 해결로 주장하지 않는다.
- `focused-final.log`: **63 tests/20.833초/exit0·실패/skip0·warning0**. 추가 후보 명시 선택/늦은 응답·조건 선언과 기존 조건/audit·수동 입력·공통 시간·comparison/export 회귀다.
- `red-historical-candidates.log`: **1 test·정상/보완2분기·2issues/261.683초/exit1**. 저장된 고정 평가를 합성 반영 후 다시 조회하는 연결이 없는 것을 stub으로 확인했다. 조회는 저장된 assessment/evaluation의 원래 파일을 재대조하고, 새 평가·검증은 기존 반영 전 경계를 유지하도록 연결했다. `verified.log`는 마지막 guard의 `try` 누락으로 컴파일 실패/exit1이며 시험 실행 전이다.
- 초기 전역 재컴파일의 warning 표식은 red-ui18/green-model74/red-candidate-selection74/red-historical-candidates62회다. 기존 CodexSessionTests·ParallelWorkspaceTests·WorkflowOrchestrationTests·WorkflowPlanningRuntimeTests의 unused-try 진단이며 이4파일은 수정하지 않았다.

- `verified-final.log`: **90 tests/271.695초/exit0·실패/skip0·warning0**. 최종 UI12개·기존 Metrics/Study/저장 장애·조건/audit·수동 Workspace와 입력·공통 시간·comparison/export를 함께 확인했다. 저장 전/후 응답 유실·저장 뒤 취소·재조회 쓰기 차단·revision 충돌·후보 명시 선택/전환/늦은 응답·조건 미관측·가명 export와 실제 정상/보완 후보의 고정 평가·합성 반영 후 원래 검증 재조회·회고/import/정산·재개방을 포함한다. 이90개를 전체 회귀나 전체 diamond fixture로 확대하지 않는다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowStudyViewTests|WorkflowMetricsViewTests|WorkflowStudyTests|WorkflowStudyPersistenceTests|WorkflowManualWorkspaceTests|WorkflowStudyConfigurationTests|WorkflowStudyConfigurationAuditTests|WorkflowManualMeasurementTests|WorkflowCommonHumanMeasurementTests|WorkflowCommonHumanMeasurementStoreTests|WorkflowComparisonTests|WorkflowMeasurementExportTests'
bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

### 남은 범위

- 수동 실행 조작 UI → 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 합성 fixture가 후속이다. native UI 실측·전체 Swift/Python·부모 SIGKILL/재부팅·실제 CLI 검증은 수행하지 않았다.
- configurationDigest=nil·actual gate 폐쇄, 실효 effort/Codex 모델·전체 준비→정리 budget/RPC/승인/동시/재시도·사람 전체 시간 미확인을 유지한다. 선언/요청/버전/예약/import 일치를 완전성으로 승격하지 않는다.
- metadata1MiB·global human ledger의 다른 작업 정산 무효화·평가 수정 UX·probe 복구·32KiB 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결/성능을 유지한다. 이번 조작 UI는 자동 planner/scheduler/context 선택을 추가하지 않는다.
- 실제 모델/원문 전송/비용·사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계를 유지한다. 단일 agent/같은 checkout이며 기존 파일/캐시를 삭제하거나 새 개발 worktree/commit/push/PR/merge를 만들지 않는다.


### P8-B11 릴리스·보존·인계

- `release.log`: 기본 release3제품/앱·helper strict서명 **exit0·warning0**. 앱104.66초/service1.74초/launcher0.07초다. 시험 전용 compiler 옵션을 release에 넣지 않았고 앱·서비스·실제 CLI를 실행하지 않았다. release 전251MiB/후241MiB이며 기존 캐시/파일을 삭제하지 않았다.
- 경로620→625·기존 제품2/시험1/문서7 수정+제품4/시험1 추가다. 기존 경로·605개 일반 파일/15개 링크가 남고 삭제/허용 밖 변경0이다. 최종시험 시작 때 고정한 `Sources/`·`tests/`416개 해시 변화0이며 전체 기존 파일 보존은 별도 baseline으로 대조한다. 문서7개 로컬 링크843개·ctx 구문/상태·diff/변경 파일 whitespace를 확인했다.
- `baseline.json`, `source-freeze.json`, `preservation.json`, `final-files.json`, `final-status.txt`, `exit-codes.json`이 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 보존한다. 규칙·Package/CI·SQL/schema·관련 없는 파일을 바꾸지 않고 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않았다. Git 실행은 기존 합성 fixture의 임시 저장소에 한정했다.
- 구현·귀속/이력 조회 보완·최종90개/릴리스 검증을 마친 경계에서 사전 허용된 같은 local/xhigh 새 채팅에 수동 실행 UI부터 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. MASTER_PLAN 상단/최신 Next Actions·WORKFLOW-105·backlog 최신·이 §60·측정 계약 §5.10/§8·P8 계획과 필요한 코드/시험만 전달한다. 이 채팅은 최종 보존 확인 뒤 모든 편집/시험/빌드를 종료하고 새 채팅만 후속을 전담한다. 전체 P8/actual·전체 fixture·기존 미해결을 완료로 표현하지 않는다.

## 61. P8-B12 수동 A 사전 등록용 사람 지정 초안 UI (2026-12-08)

### 구현과 경계

- 일반 `새 작업`은 자동 계획의 planning 상태를 생성하지만 수동 begin은 `planning == nil`을 요구한다. `성과 > 비교 측정 > 측정 등록·기록… > 수동 A 작업 초안 만들기…`에서 사람이 목표·작업/계획/단계 UUID·역할·의존·경로/검증을 지정해 기존 draft record로 한 번 저장하도록 연결했다. UI ID는 편집 가능하며 역할/단계는 미선택으로 시작한다.
- `WorkflowManualDraftRequest`와 Workspace 생성/조회 API는 기존 합성 프로젝트·현재 허용 경로/검증·DAG 검사·createWorkflow 트랜잭션을 사용한다. 자동 planner의 topology나 context 선택은 사용하지 않는다. 현재 등록 범위 검사와 base/실효 조건의 고정은 별개이며 후자는 기존 study 사전 등록을 따른다. SQL/schema·원장·Package/CI·actual gate를 바꾸지 않는다.
- 정확한 초기 record로 재사용 ID·응답을 대조한다. 다른 내용/외래 응답·중복 클릭을 막고 응답 유실·저장 뒤 취소·조회 실패는 재조회 전 새 쓰기를 막는다. 재조회는 재제출하지 않는다. pending은 화면 수명 내 상태이며 창/앱 재개방 뒤 기존 계획/ID를 확인한다. 초안 덮어쓰기를 제공하지 않는다.
- 생성한 초안을 사전 study의 A에 배정하고 기존 block 시작/begin/reserve·미제출 재개방까지 합성 시험으로 확인했다. **이것은 예약 API 결합이며 실행 조작 UI가 아니다.** prompt·의존 산출물·실행 순서·보완/회고 제출 화면과 전체 두 프로젝트 실행 fixture는 후속이다. form의 diamond 변환 시험도 실행 fixture의 대체가 아니다.

### 실제 검증

로그: `.build/workflow-mvp-p8b12-20261208/`. 새 Runtime 시험3개·Desktop 시험6개다.

- `red-runtime.log`: 저장/조회 stub에서 **2 tests/2issues/0.324초/exit1**. 사람 지정 계획을 저장하지 못하는 선행 실패다. 구현 후 `red-ui-tests.log`에서 같은 Runtime2개가 통과했다.
- `red-ui.log`: 시험의 actor property await 누락으로 컴파일 실패/exit1이다. 시험 실행 전 실패이며 property별 await로 수정했다. `red-ui-tests.log`: Runtime2개 통과·UI3개 실패, 전체 **5 tests/8issues/0.507초/exit1**로 UI 저장/복구 부재를 확인했다.
- `red-form.log`: 화면 모델3개와 잘못된 입력 거절1개는 통과하고 form 변환 stub의 정상 diamond1개가 실패했다. 전체 **5 tests/1issue/0.008초/exit1**다. `green-draft.log`: 변환/UI 연결 후 **7 tests/0.496초/exit0**다.
- `focused.log`: 추가 사전 배정 시험이 존재하지 않는 `WorkflowValidationCommand.digest`를 사용해 컴파일 실패/exit1이다. 기존 시험처럼 원래 executable identity를 포함한 RegisteredCommand 직렬화 SHA-256으로 수정했다. 연쇄 타입 추론 오류도 함께 사라졌다.
- `focused-final.log`: **55 tests/21.265초/exit0·실패/skip/warning0**. 새9개와 기존 Study UI·Study 저장/평가·Planning UI·ManualMeasurement를 함께 확인했다. 사람 지정 ID/역할·diamond 의존 보존, 순환/중복/없는 의존/범위 밖 입력 거절, 정확한 저장·재개방, 다른 내용의 ID 재사용, 응답 유실 전/후·외래 응답·중복 클릭·저장 후 취소·재조회 실패, 사전 배정/명시 예약·재개방 미제출과 기존 자동 선택 제외를 포함한다.
- 초기 전역 재컴파일의 warning 표식은 red-runtime62회, red-ui18회, red-form18회, green-draft18회다. 기존 CodexSessionTests/ParallelWorkspaceTests/WorkflowOrchestrationTests/WorkflowPlanningRuntimeTests의 unused-try 경고이며 해당 파일을 수정하지 않았다. 최종55개와 release는 warning0이다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowManualDraftViewTests|WorkflowManualDraftWorkspaceTests|WorkflowStudyViewTests|WorkflowStudyTests|WorkflowPlanningTests|WorkflowManualMeasurementTests'
bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

### 남은 범위

- 기존 초안/사전 배정에서 begin/reserve/submitManualMeasurement·request/recovery 조작 UI를 연결한다. prompt·의존 산출물·실행 순서·보완/회고는 사람이 정하며 자동 planner/scheduler/context 선택으로 대체하지 않는다. 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다.
- 전체 Swift/Python·native UI 실측·전체 diamond 실행·부모 SIGKILL/재부팅·실제 CLI는 실행하지 않았다. 새55개 통과로 §57 병렬 성능/타이밍 또는 기존 전체 회귀 문제를 해결했다고 주장하지 않는다.
- configurationDigest=nil·actual gate 폐쇄·실효 effort/Codex 모델·전체 준비→정리 budget/RPC/승인/동시/재시도·전체 사람 시간 미확인과 P7 원래600초/block admission을 유지한다. 선언/요청/버전/예약/import 일치를 완전성으로 올리지 않는다.
- metadata1MiB·global human ledger 정산 무효화·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결·실제 전송/비용/사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계를 유지한다.

### P8-B12 릴리스·보존·인계

- 기본 release3제품/앱·helper strict서명은 `release.log`의 **exit0·warning0**이다(앱104.41초/service1.71초/launcher0.08초). 기본 스크립트를 사용했고 앱/서비스·실제 CLI를 실행하지 않았다. release 전222MiB/후236MiB이며 기존 파일/캐시를 삭제하거나 새 캐시를 복제하지 않았다.
- 경로625→631·기존 제품2/문서7 수정+제품4/시험2 추가, 삭제/허용 밖 변경0이다. 기존 일반 파일610개/링크15개와 검증한 Sources/tests422개 hash를 보존했다. 문서7개 로컬 링크850개·ctx 구문/상태·diff/변경 파일 whitespace를 확인했다. baseline·source-freeze·preservation·final-files·final-status·exit-codes가 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 기존 미커밋을 유지한다. 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않았다. Git 쓰기는 기존 합성 fixture의 임시 저장소에 한정했다.
- 구현·입력/저장/복구·집중55개·릴리스 검증을 마친 단위 경계에서 사전 허용된 같은 local/xhigh 새 채팅으로 실행 제출 UI부터 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. MASTER_PLAN 상단/Next Actions·WORKFLOW-106·backlog 최신·이 §61·측정 계약 §5.11/§8·P8 계획과 관련 코드/시험만 전달한다. 최종 보존 확인 후 이 채팅은 파일 편집/시험/빌드를 종료하고 새 채팅만 후속을 전담한다.

## 62. P8-B13 수동 A 예약·명시 입력 제출 UI (2026-12-08)

### 구현과 경계

- `성과 > 비교 측정 > 측정 등록·기록… > 수동 A 실행 조작…`에서 사람이 계획/단계·호출 UUID·의존 산출물을 지정해 기존 begin/reserve를 호출한다. 단계/입력을 자동 선택하지 않으며 block 미시작·실행 제어·기한·현재 의존·provider slot은 원래 검증을 따른다.
- `WorkflowManualExecutionInput`은 usage envelope와 별도의 canonical 실행 입력(최대512KiB)이다. 사람이 준비한 registration·ContextPacket·review binding·필요한 원래 artifact/candidate preparation을 대조하고 기존 submit/adapter로 전달한다. 원래 project gate·등록 identity/hash·현재 산출물·검토 근거를 재검사한다. 새 자동 planner/scheduler/context 선택·실제 CLI 활성화·SQL/schema·실행 원장·기한/재시도 정책 변경은 없다.
- UI는 선택한 요청/원래 command payload로 시작/예약을 재조회하고 외래 응답·ID 재사용·중복 클릭·조회 오류를 차단한다. 제출 시도 뒤 응답 유실/취소에서도 같은 호출을 재전송하지 않는다. `submissionStarted`는 시작 기록이며 입력 전달·실행 성공이 아니다. pending/허용 예약은 화면 수명 내 상태이며 재개방한 예약은 조회만 가능하다. 기한 후에도 호출 이력을 선택할 수 있다.
- 작업 상세로 이동해 기존 질문·승인/원래 접수·종료/복구·보완·완료 회고를 사용한다. 고정 평가/검증은 반영 전이며 P7 회고는 원래600초 전체가 block 안에 들어와야 한다.
- **이 단위는 준비된 실행 입력의 예약·제출 UI다.** 새 사람 초안부터 prompt/의존 전달을 작성하고 필수 산출물/실행 resource를 준비·재개방하는 전체 편집 흐름은 미완료다. 파일을 만드는 과정이 UI에 연결됐다고 표현하지 않는다. 이를 다음으로 연결한 뒤 두 프로젝트 전체 fixture를 수행한다.

### 실제 검증

로그: `.build/workflow-mvp-p8b13-20261208/`. 새 Runtime2개·Desktop7개이며 parameterized argument 수는 test 수에 더하지 않는다.

- `red-input.log`: 입력 decode/제출 stub에서 **2 tests/2issues/0.596초/exit1**. 정상 Codex/Claude 입력이 거절되는 선행 실패다. 구현 뒤 `red-ui-tests.log`에서 Runtime2개가 통과했다.
- `red-ui.log`: 시험 actor property의 await 누락과 MainActor helper 표기 누락으로 컴파일 실패/exit1이다. 시험 실행 전 오류이며 각 actor property를 별도로 await하고 helper를 MainActor로 고쳤다.
- `red-ui-tests.log`: Runtime2개 통과·UI5개 실패, 전체 **7 tests/24issues/1.812초/exit1**로 조회/명시 시작·예약/응답 복구 부재를 확인했다.
- `green-model.log`: **8 tests/1.984초/exit0**. 입력+화면 모델의 정상/외래 응답·예약 응답 유실 전/후·활성화 응답 유실·중복 클릭·제출 취소·조회 실패·재개방 차단을 확인했다.
- `focused.log`: 화면 연결 후 **53 tests/19.926초/exit0**. 이후 ID 재사용/미시작 block과 이력 조회/시험 대기 한도를 보강했다.
- `focused-final.log`: 새9개 포함 **54 tests/20.988초/exit0·실패/skip/warning0**. 새 입력/모델과 기존 ManualDraft UI·Study UI·Inbox·ManualMeasurement·ManualObservation을 확인했다. 선택한 단계/ID 보존·재전송 금지·모든 역할/usage와 기존 자동 선택 제외·질문/승인·종료 관측 경계를 포함한다.
- `workspace-input.log`: 기존 `WorkflowManualWorkspaceTests`의 producer/후보 검토를 새 입력의 encode→decode→submit 경로로 바꿔 **1 parameterized test(정상/보완 두 조건)/259.793초/exit0·실패/skip/warning0**를 확인했다. 기존 산출물 준비·보완·고정 평가/검증·명시 수용·합성 반영/E2E·작은 완료 회고·전체 import/정산·재개방을 유지한다. 전체 두 프로젝트 diamond 실행의 대체가 아니다.
- 초기 재컴파일의 기존 unused-try 경고 표식은 red-input62회·red-ui20회·focused20회다. CodexSessionTests/ParallelWorkspaceTests/WorkflowOrchestrationTests/WorkflowPlanningRuntimeTests 등 기존 파일을 고치지 않았다. 나머지 시험 로그와 최종54개·Workspace 로그는 warning0이다. 실행 중 상태를 보려던 sandbox `ps` 조회는 거절됐고, 권한 검토를 거친 읽기 전용 조회로 해당 시험의 종료 상태를 확인했다. 시험 실패가 아니다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowManualExecutionInputTests|WorkflowManualExecutionViewTests|WorkflowManualDraftViewTests|WorkflowStudyViewTests|WorkflowInboxTests|WorkflowManualMeasurementTests|WorkflowManualObservationTests'
swift test --disable-index-store -Xswiftc -gnone --filter WorkflowManualWorkspaceTests
bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

### 남은 범위

- 사람 지정 prompt·의존 전달·필수 artifact/candidate/실행 resource 준비·새 draft 재개방의 전체 편집 흐름을 연결한 뒤 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다.
- 전체 Swift/Python/native UI 실측·부모 SIGKILL/재부팅·실제 CLI는 실행하지 않았다. 최종54개와 정상/보완 두 조건의 통과로 §57 병렬 성능/타이밍이나 과거 전체 회귀 문제를 해결했다고 주장하지 않는다.
- configurationDigest=nil·actual gate 폐쇄·실효 effort/Codex 모델·전체 준비→정리 budget/RPC/승인/동시/재시도·전체 사람 시간 미확인을 유지한다. 선언/요청/버전/예약/import 일치를 완전성으로 승격하지 않는다.
- metadata1MiB·global human ledger 정산 무효화·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결·실제 모델/원문 전송/비용·사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계를 유지한다.

### P8-B13 릴리스·보존·인계

- 기본 스크립트의 release3제품/앱·helper strict서명은 `release.log`의 **exit0·warning0**이다(앱112.82초/service1.72초/launcher0.07초). 앱/서비스·실제 CLI를 실행하지 않았다. 빌드 전후 여유 공간은 약2.2GiB이며 파일/캐시 삭제나 새 캐시 복제는 하지 않았다.
- 경로631→636·기존 제품3/시험1/문서7 수정+제품3/시험2 추가다. 기존 일반 파일616개/링크15개를 삭제하지 않았고 허용 밖 변경0이다. 최종 Git 대상 Sources/tests427개를 포함한 전체439개 hash·문서7개 로컬 링크858개·ctx 구문/상태·diff/변경 파일 whitespace를 확인했다. baseline·source-freeze·preservation·final-files·final-status·exit-codes가 근거다. HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 미커밋을 유지하며 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않았다. Git 쓰기는 기존 합성 fixture의 임시 저장소에 한정했다.
- 여러 구현/실패 회귀·결합 시험·릴리스/보존 확인 뒤 작업 경계에서 AGENTS.md의 사전 허용대로 같은 local/xhigh 새 채팅에 남은 작성/준비 UI부터 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 최신 상단/Next Actions·WORKFLOW-107·backlog·이 §62·측정 계약 §5.12/§8·P8 계획과 관련 코드/시험만 전달하고 과거 전문을 fork하지 않는다. 이 채팅은 최종 보존 확인 뒤 모든 편집/시험/빌드를 종료하며 새 채팅만 후속을 전담한다. 남은 전체 UI·전체 fixture·actual/실효 조건과 과거 미해결을 완료로 표현하지 않는다.


## 63. P8-B14 수동 A 실행 자원 준비·재개방 (2026-12-08)

### 구현과 경계

- 수동 A 실행 화면의 `실행 자원 준비`에서 사람 지정 계획의 문서 역할/검증 ID별 필수 섹션을 입력한다. 같은 역할/ID는 같은 계약을 사용하며 빈 값·중복 섹션을 거절한다. 명시 준비는 원래 study/trial/계획/base와 기존 합성 프로젝트 등록의 지침/경로/검증/문서 계약을 보존한다. 일반 자동 planning 승인·기존 명시 launch 등록과 별도로 처리한다.
- `WorkflowManualExecutionResources`의 미완료/준비 기록을 `execution/<workflowID>/manual-resources.json`에 저장한다. 원래 자원 파일과 등록이 맞을 때만 bridge를 다시 연다. 미완료 준비는 UI 조회 뒤 같은 조건으로 명시 계속할 수 있으며, 이미 준비된 자원의 누락/손상·등록 변경은 자동 재생성하지 않는다. runner 등록만 남고 active 기록이 누락된 불완전 상태도 새 active로 복구하지 않는다.
- 재개방은 원래 작업을 일시정지하고 revision을 올린다. 최신 revision의 일시정지 상태에서 자원 준비만 가능하며 작업 재개·provider 제출은 별도다. 작업 기한/block 기한·현재 계획·등록 base를 재대조하고 취소/응답 유실은 재조회 전 쓰기를 차단한다. 준비 API는 호출 예약·실행/검증 명령·provider 제출·자동 단계 선택을 하지 않는다.
- 변경 파일: Runtime의 `WorkflowManualResources.swift`(새), `WorkflowWorkspace.swift`, `WorkflowWorkspaceRegistration.swift`, `WorkflowStore.swift`(기존 manual assignment 검사의 module 내 재사용), `WorkflowPlanningRecovery.swift`(준비 저장 경계 fault); Desktop의 `WorkflowManualResourceForm.swift`/`WorkflowManualResourcesView.swift`(새), `WorkflowManualExecutionModel.swift`/`WorkflowManualExecutionView.swift`; Runtime 새 자원 시험·Desktop 새 form 시험/기존 실행 모델 시험이다.
- **자원과 문서 계약 준비까지이며 전체 작성 UI는 미완료다.** 사람이 prompt를 편집하고 호출별 artifact/candidate preparation·계획 검토 입력을 작성하는 다음 연결이 필요하다. JSON 실행 입력 제출은 B13 경로를 유지한다. 이 구현은 전체 두 프로젝트 diamond·두 gate·질문/승인·E2E 실패·재시작·회고/export fixture가 아니다.
- 기존 `WorkflowPlanningScope.configurationDigest`는 로컬 등록을 대조하는 근거다. 비교 지표의 실효 configurationDigest=nil을 바꾸지 않았고 선언/요청/버전/예약/import 일치를 비교 가능성으로 승격하지 않는다. SQL/schema·별도 실행 원장·기한/재시도 정책을 변경하지 않았다.

### 실제 검증

로그: `.build/workflow-mvp-p8b14-20261208/`. 새 Runtime6개(중단 시험은3조건)·Desktop4개다. argument 수는 test 수에 더하지 않는다.

- `red-resources.log`: 준비 stub에서 **3 tests/2실패·2issues/1.653초/exit1**. `green-resources.log`는 **3 tests/3.290초/exit0**다.
- `red-resource-ui.log`: **14 tests/3실패·10issues/7.126초/exit1**. 미구현 UI의 응답 유실/외래 응답 2개와 재개방 중단 시험1개가 실패했다. `diagnostic-resume.log`의 **1 test(3조건)/9issues/2.962초/exit1**에서 재개방 후 revision3→4·running→paused를 확인했다. 최신 revision으로 자원만 준비하도록 바꾸고 원래 일시정지를 유지했다.
- `green-resource-ui.log`: **14 tests/4실패·9issues/6.883초/exit1**. 추가 파일 확인에 실행 파일용 `RuntimeFileIdentity.capture`를 사용해 비실행 JSON의 X_OK 검사에 걸렸다. metadata를 기존 보호된 `RuntimeStoragePolicy.read`로 읽고 원래 project/plan을 대조하도록 수정했다. 권한/실행 속성을 완화하지 않았다.
- `red-form.log`: **2 tests/2실패·6issues/0.008초/exit1**. 필수 섹션 보존·빈 값/중복/잘못된 값 거절 부재다. 구현과 화면 연결 뒤 `focused.log`는 **27 tests/8.737초/exit0**다.
- `red-expired.log`: 시험에서 존재하지 않는 block 시작 `now` 인자를 사용해 **시험 컴파일 실패/exit1**. 제품 API/기한을 바꾸지 않고 원래 작업 기한/중단 제어를 검사하는 순수 경계 시험으로 고쳤다. `red-deadline.log`는 검사 stub에서 **1 test/4issues/0.547초/exit1**이며 원래 기한 검사 구현 뒤 최종 집중에서 통과했다.
- `focused-final.log`: 새10개 포함 **59 tests/37.697초/exit0·실패/skip/warning0**. 자원 준비/저장3경계·명시 재개·재개방·원래 일시정지/revision·base/등록 변경·누락/중복 계약·누락 runner·기한·UI 응답 유실/외래 응답과 기존 ManualDraft/ExecutionInput/ManualMeasurement/ManualObservation/자동 PlanningWorkspace/명시 Workspace를 검증했다.
- 초기 빌드의 기존 unused-try 경고 표식은 red-resources64회·green-resources64회·red-form20회·focused20회다. 해당 기존 CodexSessionTests/ParallelWorkspaceTests/WorkflowOrchestrationTests/WorkflowPlanningRuntimeTests를 수정하지 않았다. 나머지 시험 로그와 최종59개 로그는 warning0이다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowManualResourceTests|WorkflowManualExecutionViewTests|WorkflowManualResourceFormTests|WorkflowManualDraftViewTests|WorkflowManualDraftWorkspaceTests|WorkflowManualExecutionInputTests|WorkflowManualMeasurementTests|WorkflowManualObservationTests|WorkflowPlanningWorkspaceTests|WorkflowWorkspaceTests'
bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

### 남은 범위

- 사람 지정 prompt 편집·명시 의존 전달·호출별 artifact/candidate preparation·계획 검토 입력을 새 자원 준비 경로에 연결한다. 자동 bridge의 맥락 생성/검토 준비가 사람의 선택을 대신하지 않는지 확인한다. 현재 artifact preparation의 원래 packet 재생성 비교와 candidate의 원래 selection/manifest binding을 보존해야 하므로 prompt를 임의로 덧붙여 대조를 우회하지 않는다. 문서 단계/완료 회고의 서로 다른 입력·검증 계약도 유지한다.
- 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다. 고정 평가/검증은 반영 전이며 P7 원래600초 전체가 block 안에 들어와야 한다. 이번 시험은 실제 부모 SIGKILL/재부팅·native UI 실측·실제 CLI·전체 Swift/Python·전체 Workspace fixture 검증이 아니다.
- actual gate 폐쇄·configurationDigest=nil·실효 effort/Codex 모델·전체 준비→정리 budget/RPC/승인/동시/재시도·전체 사람 시간 미확인을 유지한다. metadata1MiB/global human ledger 정산 무효화·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40과 과거 미해결/성능을 이번 통과로 해결했다고 표현하지 않는다.
- 실제 모델/원문 전송/비용·사용자 checkout/외부 서비스·기기/계정/게시/Git·Mac 잠금 경계를 유지한다.


### P8-B14 릴리스·보존·인계

- 기본 release3제품/앱·helper strict서명은 `release.log`의 **exit0·warning0**이다(앱112.31초/service1.57초/launcher0.08초). 앱/서비스·실제 CLI를 실행하지 않았다. 빌드 전후 여유 공간은 약2.1GiB이며 기존 파일/캐시 삭제·새 캐시 복제는 하지 않았다.
- 경로636→641·기존 제품6/시험1/문서7 수정+제품3/시험2 추가다. 기존 일반 파일621개·링크15개를 삭제하지 않았고 허용 밖 변경0이다. 최종 Git 대상 Sources/tests432개 hash·전체 일반 파일626개/링크15개 목록·문서7개 로컬 링크866개·ctx 구문/상태·diff/변경 파일 whitespace를 확인했다. `baseline.json`/`source-freeze.json`/`preservation.json`/`final-files.json`/`final-status.txt`/`exit-codes.json`을 보존했다. HEAD `b042386`/branch `feat/codex-collection-probe`·모든 미커밋을 유지했고 새 개발 worktree/subagent/commit/push/PR/merge는 만들지 않았다. 시험의 Git 쓰기는 기존 합성 임시 저장소에 한정했다.
- 조사·구현·복구 진단·집중/릴리스 검증을 마친 단위 경계에서 AGENTS.md 사전 허용대로 같은 프로젝트 local/xhigh 새 채팅에 후속을 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 최신 상단/Next Actions·WORKFLOW-108·backlog 최신·이 §63·측정 계약 §5.13/§8·P8 계획과 필요한 현재 코드/시험만 전달하며 과거 대화/Claude 검토 전문을 fork하지 않는다. 최종 문서/보존 확인 뒤 이 채팅의 파일 편집·시험·빌드를 종료하고 새 채팅만 후속을 진행한다. 전체 prompt/산출물 작성 UI·전체 fixture·actual/실효 조건과 과거 미해결은 완료로 표현하지 않는다.


## 64. P8-B15 수동 A 지시문·생산 호출 준비와 명시 확정 (2026-12-08)

### 구현과 경계

- `수동 A 실행 > 지시문 작성·실행 입력 준비`에서 사람이 예약한 Codex 생산 호출의 지시문을 편집하고 필수 packet 입력 `manual-prompt`로 원문을 보존한다. 기존 등록 지침·계획·선택한 의존 산출물·문서 계약을 그대로 사용한다. 전체 packet 32KiB·canonical 입력 512KiB 한도, 자동/기존 준비의 optional nil encoding·hash를 유지한다.
- `WorkflowManualInputPreparation`은 `execution/<workflowID>/manual-inputs/<callID>.json`에 원래 dispatch·prompt와 미완료/준비 입력을 기록한다. 원문을 변경하지 않으며 미완료는 같은 지시로 명시 계속한다. 재개방은 원래 입력을 조회하며 제출 권한을 복구하지 않는다. 누락/손상 preparation·원래 실행 파일을 조회로 재생성하지 않는다. 표시하는 원문과 실제 packet의 필수 입력도 대조한다.
- `ArtifactPreparation.validate`는 저장된 공간·준비 기록과 packet을 읽기 전용으로 재대조한다. 검증 중 `prepare`를 호출해 공간을 만드는 경로를 제거했다. 새 수동 등록의 디렉터리 범위는 원래 자원 scope를 대조하여 기존 `withinScopes` export로 전달한다. 기존 수동 명시 설정의 정확 파일 경로 export는 유지한다.
- 준비/제출과 생산 산출물 확정을 분리한다. 기존 수동 관측은 종료 기록만 남기므로 `이 호출의 산출물 검증·확정`을 명시 실행해야 다음 단계에 전달할 결과가 생긴다. 선택한 호출 하나만 기존 orchestrator에 연결하고 원래 검증 선택·실패·중복 제출 금지·기한/현재성·취소/복구를 유지한다. 다른 호출/다음 단계는 자동 진행하지 않는다. Workspace 닫기는 소유한 확정 task를 취소하고 기다린다.
- UI 준비/확정 응답 유실·외래 응답·취소는 원래 기록 재조회 전 다른 쓰기를 막는다. 호출 변경 시 이전 입력을 비운다. 확정 시도 후 같은 화면에서는 같은 검증을 재실행하지 않는다. 준비 record나 결과 record의 존재를 실행 전달/성공으로 승격하지 않는다. B13의 화면 수명 내 예약/제출 시도·재전송 금지도 유지한다.
- 변경 파일: Runtime 새 `WorkflowManualInputPreparation.swift`, 기존 `WorkflowArtifactBridge.swift`·`WorkflowArtifactOrchestrator.swift`·`WorkflowWorkspace.swift`·`WorkflowPlanningRecovery.swift`; Desktop 새 `WorkflowManualInputView.swift`, 기존 `WorkflowManualExecutionModel.swift`·`WorkflowManualExecutionView.swift`; 새 Runtime 입력 준비 시험·기존 자원 fixture와 Desktop 실행 모델 시험이다. SQL/schema·빌드 설정·의존성·actual gate는 바꾸지 않았다.

### 실제 검증

로그: `.build/workflow-mvp-p8b15-20261208/`. 새 Runtime8개·Desktop3개이며 parameter 수는 test 수에 더하지 않는다.

- `red-preparation.log`: **3 tests/2실패·2issues/3.672초/exit1**. 준비 stub 부재를 재현했다. 구현 뒤 `green-preparation.log`는 **3 tests/7.563초/exit0**다.
- `red-input-ui.log`: **2 tests/2실패·8issues/0.671초/exit1**. 응답 유실/외래 응답·화면 선택 변경·재개방 입력 상태 부재다. 구현 뒤 `green-input-ui.log`는 **14 tests/7.018초/exit0**다.
- `expanded-input.log`: **17 tests/1실패·1issue/25.962초/exit1**. 수동 호출 종료 뒤 산출물 확정까지 자동으로 기다린 시험이 실패했다. `diagnostic-producer.log`의 **1 test/1실패·1issue/10.812초/exit1**에서 자식 종료·원래 terminal proof와 빈 결과를 확인했다. 기존 수동 관측이 종료만 기록하고 기존 fixture는 내부 orchestrator를 명시 호출함을 확인했다. 관측을 자동 확정으로 바꾸거나 기한/8초 대기를 늘리지 않고 사람 선택 호출의 명시 확정 API/UI를 연결했다.
- `red-finalize.log`: 새 확정 stub에서 **1 test/1실패·1issue/3.310초/exit1**. `red-finalize-ui.log`: 종료 근거·응답 유실 UI stub에서 **1 test/1실패·4issues/0.502초/exit1**다.
- `green-finalize.log`: **6 tests/1실패·1issue/20.704초/exit1**. 확정 뒤 의존 입력 준비가 invalidBinding으로 실패했다. `diagnostic-dependency.log`의 **1 test/1실패·2issues/7.153초/exit1**에서 경계를 확인했다. 새 등록의 `src` 디렉터리 범위를 기존 정확 파일명 export에 전달한 원인이며, 원래 자원 범위 검증 뒤 기존 범위 export를 재사용했다. `green-producer-ui.log`는 **18 tests/24.313초/exit0**다.
- `red-binding.log`: **2 tests/2실패·3issues/10.768초/exit1**. 산출물 준비 직후 중단 checkpoint 미연결과 표시 원문/실제 packet 불일치 검사의 부재를 재현해 보강했다.
- 최종 `focused-final.log`: 새11개 포함 **73 tests/100.541초/exit0·실패/skip/warning0**. 원문 보존·문서2역할 준비·저장3경계/재개방·전체 packet 한도·변조·legacy encoding·합성 producer 제출/명시 확정/의존 전달·다른 종료 호출의 미확정 보존·UI 응답 유실/외래 응답/재전송 차단과 기존 artifact/document/candidate/복구/자동 planning 회귀를 포함한다.
- 초기 증분 빌드의 기존 unused-try 경고 표식은 red-preparation64회·green-preparation14회·green-input-ui20회·green-finalize10회·green-producer-ui6회다. 기존 경고 파일은 수정하지 않았다. 나머지 로그와 최종73개 로그는 warning0이다. 시험 컴파일 실패는 없었다. 상세 수치는 `test-results.json`에 보존했다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowManualInputPreparationTests|WorkflowManualExecutionViewTests|WorkflowManualResourceTests|WorkflowArtifactBridgeTests|WorkflowDocumentArtifactTests|WorkflowCandidateBridgeTests|WorkflowOrchestrationTests|WorkflowFinalizationRecoveryTests|WorkflowPlanningWorkspaceTests|WorkflowManualExecutionInputTests|WorkflowManualObservationTests'
bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

### 남은 범위

- **전체 작성 UI는 미완료다.** 다음은 Claude 앞쪽 계획 검토와 전체 후보 검토의 사람 지시문/입력 준비·검토 binding·원래 candidate selection 연결이다. 모든 non-review producer를 요구하는 기존 candidate 준비를 앞쪽 계획 gate에 사용하지 않는다. 보완/완료 회고는 기존 작업 상세에 연결되어 있으며 문서 단계와 P7 완료 회고의 별도 계약을 유지한다.
- 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture다. 고정 평가/검증은 반영 전에 저장하고 P7 원래600초 전체가 block 안에 들어와야 한다. 이번 생산 호출+자식 준비와 독립 두 생산 호출 시험은 전체 fixture가 아니다.
- 전체 Swift/Python/native UI, 실제 부모 SIGKILL/재부팅, 실제 CLI, 전체 Workspace fixture는 미실행이다. 기존 §57 병렬 타이밍 문제를 해결했다고 주장하지 않는다. 실행 미확인/검증 실패의 완전한 사람 복구 UX는 기존 backlog와 함께 유지한다.
- configurationDigest=nil·actual gate 폐쇄·실효 effort/Codex 모델·전체 준비→정리 budget/RPC/승인/동시/재시도·전체 사람 시간 미확인과 metadata1MiB/global human ledger 정산 무효화·평가 수정 UX·probe/32KiB 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결/성능을 유지한다. 새 자원 scope.configurationDigest는 로컬 등록 근거이며 비교 실효 조건의 증명이 아니다.
- 실제 모델/개인 원문 전송/비용·사용자 checkout·외부 서비스/기기/계정/게시/Git·Mac 잠금 경계를 유지한다. 합성 fixture의 임시 Git 조작 외에 새 개발 worktree·subagent·commit·push·PR·merge를 만들지 않았다.


### P8-B15 릴리스·보존·인계

- 기본 release3제품/앱·helper strict서명은 `release.log`의 **exit0·warning0**이다(앱112.05초/service1.53초/launcher0.08초). 앱/서비스·실제 CLI를 실행하지 않았다. 빌드 전후 여유 공간은 약2.1GiB이며 기존 파일/캐시 삭제·복제는 하지 않았다.
- 경로641→644·기존 제품6/시험2/문서7 수정+제품2/시험1 추가다. 기존 일반 파일626개·링크15개를 삭제하지 않았고 허용 밖 변경0이다. 최종 Git 대상 Sources/tests435개 hash·전체629파일/15링크·문서7개의 로컬 링크873개·ctx 구문/상태·diff/변경 파일 whitespace를 확인했다. `baseline.json`·`source-freeze.json`·`test-results.json`·`preservation.json`·`final-files.json`·`final-status.txt`·`exit-codes.json`을 보존한다. HEAD `b042386`/branch `feat/codex-collection-probe`·모든 미커밋을 유지한다.
- 구현·진단·집중/릴리스 검증을 마친 단위 경계에서 AGENTS.md 사전 허용에 따라 같은 프로젝트 local/xhigh 새 채팅에 후속을 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 최신 상단/Next Actions·WORKFLOW-109·backlog 최신·이 §64·측정 계약 §5.14/§8·P8 계획과 필요한 현재 코드/시험만 읽도록 전달한다. 최종 보존 확인 뒤 이 채팅의 파일 편집·시험·빌드를 종료하고 새 채팅만 후속을 진행한다. 전체 입력 작성 UI·전체 fixture·actual/실효 조건과 기존 미해결을 완료로 표현하지 않는다.

## 65. P8-B16 수동 A Claude 계획·후보 검토 입력 준비 (2026-12-08)

### 구현과 경계

- `수동 A 실행 > 지시문 작성·실행 입력 준비`를 Claude에도 표시한다. 사람이 `앞쪽 계획·계획 문서`/`완성된 전체 후보`를 선택하고 지시문을 직접 작성한다. 종류·원문·dispatch의 미완료/준비 기록을 고정하며 `manual-prompt`를 필수 입력으로 유지한다. 자동 계획/맥락/단계 선택을 추가하지 않았다.
- `WorkflowManualPlanReviewPreparation`은 후보와 분리한 `artifacts/plan-review-preparation-<callID>.json`이다. 원래 계획·선택한 계획 문서 의존·scope의 base/지침/버전·manifest binding을 묶고 packet 재구성·원래 파일·현재성을 검사한다. 미래 producer 완료를 요구하지 않고 후보 생성/검증/승인을 하지 않는다. 원래 읽기 전용 Claude 등록·응답 형식으로 명시 제출한다.
- 후보 입력에는 모든 non-review producer의 완료 근거와 전체 후보가 필요하다. 기존 CandidateBridge/Orchestrator의 검증 ID 선택·불변 selection/progress·완료 hash·manifest/binding/currentness를 유지하고 baseline에도 optional manualPrompt를 포함한다. 수동 자원의 원래 디렉터리 scope를 대조한 뒤 `withinScopes` 후보 export를 사용한다. 기존 nil encoding/hash·32KiB 전체 입력·512KiB canonical 입력 한도를 유지한다.
- 후보 준비 버튼은 등록 검증 실행을 포함한다고 명시한다. 소유 task의 취소/Workspace 닫기는 자식 검증의 취소·대기를 거친다. 미완료는 원래 종류·지시문으로만 명시 계속하며, 조회가 준비/선택 파일을 재생성하거나 검증·provider를 재실행하지 않는다. 응답 유실·외래 응답/종류·재개방과 B13 화면 수명/재전송 금지를 유지한다.
- 검토에는 생산 산출물 확정을 허용하지 않는다. 후보의 사람 승인/보완은 기존 router를 그대로 사용한다. **앞쪽 계획 검토 응답의 조회·사람 결정·후속 생산 의존 연결은 아직 미완료**다. 현재 상세/ReviewRouter/ReviewDecision은 후보 전용이며, Graph의 만족한 의존과 실제 Artifact export까지 연결해야 한다. 입력/호출 결과 존재로 성공/다음 단계 권한을 만들지 않는다. 이를 마친 뒤 전체 fixture로 진행한다.
- 수정: Runtime의 ManualInputPreparation/ExecutionInput·Workspace·RuntimeBinding·Artifacts·CandidateBridge/Orchestrator와 새 ManualPlanReview, Desktop의 ManualExecutionModel/View·ManualInputView다. 시험은 새 ManualReviewInput8개·기존 Desktop 새1개와 기존 자원/입력/후보 시험 보완이다. SQL/schema·빌드 설정·의존성·actual gate는 바꾸지 않았다.

### 실제 검증과 진단

로그 정본: `.build/workflow-mvp-p8b16-20261208/`. 새 시험은 Runtime8개·Desktop1개이며 parameter 조건 수를 test 수에 더하지 않는다.

- `red-review.log`: **2 tests/2실패·2issues/7.904초/exit1**. 준비 stub의 invalidTransition을 확인했다. 구현 후 `green-review.log`는 **2 tests/26.877초/exit0**다.
- `red-review-ui.log`: **1 test/1실패·1issue/0.353초/exit1**. 시험의 필수 plan 입력 누락으로 invalidReference가 발생했다. 표본을 보완한 `red-review-ui-corrected.log`에서 **1 test/1실패·5issues/0.500초/exit1**로 검토 입력 준비·종류 보존 부재를 확인했다. 구현 후 `green-review-ui.log`는 **15 tests/27.380초/exit0**다.
- `expanded-review.log`: **36 tests/1실패·1issue/96.866초/exit1**. 새 계획 검토 시험이 usage 없는 합성 응답의 finalBoundary를 true로 기대했다. 원래 fixture/collector를 대조해 검토 응답 성공과 usage 누락을 구분했다. 제품의 계측 규칙은 바꾸지 않았다. `diagnostic-plan-usage.log`는 **1 test/2.878초/exit0**이며 원래 응답 binding/종료와 missingUsage/finalBoundary=false·재개방 원래 envelope를 별도로 확인했다.
- `review-lifecycle.log`: **20 tests/89.082초/exit0**. 후보 준비 중 task 취소/Workspace 닫기 두 조건·원래 selection 보존·준비 완료 후 응답 유실/재개방·계획 저장3경계·packet 한도·누락 파일/조회 재생성 금지·합성 제출/후보 사람 승인·UI 경계를 포함한다.
- `compile-final.log`: 새 legacy encoding assertion의 throwing 식이 Swift Testing의 non-throwing autoclosure에 들어가 컴파일 실패(exit1)했다. `let encoded = try ...`로 먼저 평가한 뒤 동일 조건을 검사하도록 시험만 수정했다.
- `expanded-final.log`: **92 tests/2실패·5issues/207.232초/exit1**. 기존 `selectedFinalizationLeavesOtherTerminatedProducerUnchanged`의 conflict1건과 새 후보 취소 시험2조건의 시작 marker 8초 대기 실패·미저장 intent 조회 실패4건이다. 앞쪽 단독/20개 실행과 구분하며 기한/시험 대기를 늘리지 않았다. 이 확대 실행의 경합/성능 원인을 모두 확정하거나 §57 문제를 해결했다고 주장하지 않는다. 같은 빌드/소스의 작은 묶음 검증 결과는 아래에 별도 기록한다.
- 같은 빌드/기한의 분리 실행은 `focused-final.log` **20 tests/89.302초/exit0**, `producer-final.log` **16 tests/40.542초/exit0**, `runtime-final.log` **33 tests/12.962초/exit0**다. `candidate-final.log`는 **23 tests/22통과·1실패·1issue/164.939초/exit1**이며 기존 mixed-artifact의 invalidateBeforeGO=true 조건에서 conflict가 났다. 변경 없이 해당 시험만 실행한 `candidate-isolated.log`는 **1 parameterized test(2조건)/61.520초/exit0**다. 분리/단독 통과를 확대 동시 실행의 성공으로 합치지 않는다.
- 마지막 코드 대조에서 앞쪽 계획의 빈 의존 입력은 준비된 packet 재사용/제출 때 실제 Git base를 확인하지 않는 것을 발견했다. `red-plan-base.log` **1 test/1실패·3issues/1.744초/exit1**에서 base 변경 뒤 재사용/제출과 child 생성이 가능함을 재현했다. `WorkflowArtifacts.validateReviewBase`가 기존 acquire/저장소 identity·branch/HEAD·index/clean 검사와 원래 base를 대조하도록 연결했다. 새로운 입력 권한/후보 생성은 추가하지 않았다.
- 위 base 검사 보완 뒤의 **최종 `plan-base-final.log`: 새9개 포함21 tests/95.423초/exit0·실패/skip0**다. 기존 unused-try 경고 표식8회는 아래에 구분한다. base 변경 거절과 나머지 검토·UI·취소/재개방·후보 승인 경로를 함께 확인했다. 기존 코드 경로의 분리/단독 회귀는 이 보완 직전의 결과이며 보완은 새 계획 입력 검사에만 적용됐다. `source-freeze-before-base-guard.json`과 최종 `source-freeze.json`을 구분한다.
- 최초 red-review/green-review의 기존 unused-try warning 표식은 각각64회다. 최종 base 보완 재컴파일에서는 수정하지 않은 `WorkflowOrchestrationTests.swift:311`의 동일 경고가4회 출력됐다(원본/인용 줄을 합한 warning 표식8회). 위 나머지 완료 시험 로그는 warning0·skip0이다. `ps`의 sandbox 조회는 한 번 차단됐고 프로세스 이름/경과 시간만 별도 읽기 권한으로 확인했다. 자동 승인 검토의 거절은 아니며 이 진단을 테스트 실패로 세지 않는다.

재현 명령(분리 시험은 직전 컴파일한 동일 시험 바이너리의 `--skip-build` 실행이다. 새 checkout에서는 최초 실행의 `--skip-build`를 제거한다):

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowManualReviewInputTests|WorkflowManualExecutionViewTests'
swift test --skip-build --disable-index-store -Xswiftc -gnone --filter 'WorkflowManualInputPreparationTests|WorkflowManualResourceTests|WorkflowManualExecutionInputTests'
swift test --skip-build --disable-index-store -Xswiftc -gnone --filter 'WorkflowRuntimeRecordTests|WorkflowRuntimeRecoveryTests|WorkflowAdapterTests|WorkflowDocumentArtifactTests|WorkflowPlanningWorkspaceTests'
swift test --skip-build --disable-index-store -Xswiftc -gnone --filter 'WorkflowCandidateBridgeTests|WorkflowCandidateOrchestrationTests|WorkflowCandidateOrchestrationRecoveryTests|WorkflowReviewDecisionTests|WorkflowReviewDecisionRecoveryTests'
swift test --skip-build --disable-index-store -Xswiftc -gnone --filter WorkflowCandidateBridgeTests
bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

### 남은 범위

- 다음은 앞쪽 계획 검토 결과 조회·사람 결정·후속 생산 의존 전달 → 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·P7 회고/export 전체 fixture다. 고정 평가/검증은 반영 전, P7 원래600초 전체가 block 안에 들어와야 한다. 이번 단일 생산→후보와 독립 앞쪽 검토는 전체 fixture가 아니다.
- 전체 Swift/Python/native UI, 실제 부모 SIGKILL/재부팅, 실제 CLI, 전체 Workspace fixture는 미실행이다. configurationDigest=nil·actual gate 폐쇄·실효 effort/Codex 모델·전체 준비→정리 한도/RPC/승인/동시/재시도·전체 사람 시간 미확인을 유지한다. scope.configurationDigest와 선언/요청/버전/예약/import 일치를 비교 실효 완전성으로 승격하지 않는다.
- metadata1MiB/global human ledger 정산 무효화·평가 수정 UX·probe/32KiB 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결/성능은 계속 남는다. 실제 모델/개인 원문 전송/비용·사용자 checkout·외부 서비스/기기/계정/게시/Git·Mac 잠금 경계를 유지한다. 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않았다.

### P8-B16 릴리스·보존·인계

- 기본 release3제품/앱·helper strict서명은 `release.log`의 **exit0·warning0**이다(앱117.04초/service1.63초/launcher0.07초). 앱/서비스·실제 CLI를 실행하지 않았다. Swift 시험과 빌드는 기존 사용자 캐시 권한 때문에 승인된 `require_escalated`로 실행했다. 빌드 전후 여유 공간은 약2.1GiB이며 기존 파일/캐시 삭제·복제는 하지 않았다.
- 경로644→646·기존 제품10/시험4/문서7 수정+제품1/시험1 추가다. 기존 일반629파일·15링크를 삭제하지 않았고 허용 밖 변경0이다. 최종 Git 대상 Sources/tests437개 hash가 마지막 시험 전 고정본과 일치하며 전체631파일/15링크·문서7개의 로컬 링크881개·ctx 구문/상태·diff/변경 파일 whitespace를 확인했다. `baseline.json`·`source-freeze.json`·`test-results.json`·`group-exit-codes.json`·`preservation.json`·`final-files.json`·`final-status.txt`·`exit-codes.json`을 보존한다. HEAD `b042386`/branch `feat/codex-collection-probe`·모든 미커밋을 유지했다. 시험의 Git 쓰기는 기존 합성 임시 저장소에 한정했다.
- 조사·구현·복구 진단·분리/릴리스 검증을 마친 단위 경계에서 AGENTS.md 사전 허용대로 같은 프로젝트 local/xhigh 새 채팅에 후속을 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 최신 상단/Next Actions·WORKFLOW-110·backlog 최신·이 §65·측정 계약 §5.15/§8·P8 계획과 필요한 현재 코드/시험만 전달하며 과거 대화/Claude 검토 전문을 fork하지 않는다. 최종 문서/보존 확인 뒤 이 채팅의 파일 편집·시험·빌드를 종료하고 새 채팅만 앞쪽 계획 검토 결과·사람 결정·의존 전달부터 진행한다. 전체 작성 UX·앞쪽 gate·전체 fixture·actual/실효 조건과 과거 미해결은 완료로 표현하지 않는다.

## 66. P8-B17 앞쪽 계획 검토 결과·사람 결정·후속 의존 전달 (2026-12-08)

### 구현과 경계

- 기존 검토 결정 저장/재개 프로토콜에 `purpose=plan`을 명시해 앞쪽 계획 응답 조회·승인/변경 요청을 연결했다. 원래 plan preparation·manual-prompt·scope/base·manifest·runtime/source와 현재 계획/의존을 대조한다. 후보 preparation/전체 non-review producer·원래 후보 검증 선택을 앞쪽 gate에 요구하거나 우회하지 않는다.
- `WorkflowStepResult.planReview`는 사람 결정의 별도 구조 근거다. 실제 코드 검증 배열은 비워 두며 등록된 코드 검증을 실행/통과했다고 기록하지 않는다. 승인 근거가 있고 Graph의 최신 성공/무효화 조건이 맞을 때에만 후속 의존이 만족된다. 변경 요청은 실패로 기록한다. 기존 nil 직렬화/후보 검증 경로를 보존한다.
- `WorkflowManualPlanReviewArtifact`가 원래 결정 ID/이유/지적 처리·응답/binding·선택 입력과 코드 ancestry를 보존한다. 실제 export와 aggregate reference를 함께 대조하며, 사람이 지정한 후속 호출의 필수 packet 입력으로만 전달한다. 런타임 저장소 경로/내부 source snapshot 대신 검토 내용과 원래 선택 입력을 전달한다. 같은 base의 복수 검토 입력도 artifact별 고유 ID를 사용한다. 32KiB 전체 packet 한도는 유지한다.
- intent/decision/단계 반영 사이 중단은 원래 선택으로만 명시 계속한다. 조회/재개방은 완료·재전송하지 않는다. 이미 적용한 결정의 export가 없어지면 같은 결정 재전송으로 재생성하지 않는다. 결정 직전 현재성/base·기한·원본을 다시 확인하며 Workspace의 앞쪽 결정 task는 취소/닫기에 연결했다. UI는 원래 입력·응답/역사 결정과 후보 반영 동작을 구분한다.
- 이번 합성 경로는 직접 계획 검토→단일 생산→별도 전체 후보 검토 및 독립 계획 검토 두 입력이다. **두 프로젝트 전체 diamond·질문/승인·E2E 실패·재시작·P7 회고/export fixture와 전체 작성 UX 검증은 남아 있다.** 계획 문서 생산을 포함한 전체 작성 결합도 이 작은 시험으로 완료 처리하지 않는다. SQL schema·빌드 설정·의존성·actual gate를 바꾸지 않았다.

### 실제 검증과 진단

로그 정본: `.build/workflow-mvp-p8b17-20261208/`. parameter 조건 수를 test 수에 더하지 않는다.

- `red-plan-decision.log`: **1 test(승인/변경 요청 2조건)/2issues/5.693초/exit1**. 계획 검토 결과가 상세에 없어 사람 결정에 진입할 수 없음을 확인했다.
- `green-plan-decision.log`, `green-plan-decision-2.log`: 각각 throwing 식의 누락된 `try`로 컴파일 실패했다. 시험 성공으로 세지 않는다. 보완 뒤 `green-plan-decision-3.log`는 **1 test/15.224초/exit0**다.
- `decision-boundaries.log`: **4 tests/84.618초/exit0**. 결정 저장4경계·재개방 원래 선택·원본/현재성/base6변경과 별도 구조 근거/legacy nil encoding을 확인했다.
- `red-export-ui.log`: **2 tests/4issues/11.024초/exit1**. 이미 완료한 승인 export를 재생성할 수 있고 계획 검토가 최초 후보 반영 조회에 진입하는 것을 재현했다. 수정 후 `green-export-ui.log`는 **2 tests/7.138초/exit0**다.
- `two-gates.log`: **1 test/37.542초/exit0**. 앞쪽 승인·사람 선택 생산의 실제 합성 제출/검증·확정·별도 전체 후보 검토를 연결했다. 승인 전/자동 후속 제출과 앞쪽 검토의 후보 반영은 차단했다.
- `red-multiple-exports.log`: **2 tests/1issue/18.866초/exit1**. 같은 base를 가진 두 계획 검토의 코드 export 입력 ID가 중복되어 invalidValue가 발생했다. 검토 artifact별 고유 ID로 보완했다. 위조 응답/결정 취소 검사는 이 실행에서 통과했다.
- 위 보완 뒤 `focused-final.log`: **50 tests/156.081초/exit0**. 새9개 포함 계획 결정/그래프/직렬화/기존 검토 규칙·UI 회귀다. 이후 Git 입력 보존 점검과 최종 회귀/릴리스 결과는 아래에 별도 기록한다.

- `red-retention.log`: **1 test/1issue/6.057초/exit1**. 승인한 코드 입력을 고정하는 Git ref가 없음을 확인했다. 결정 후 합성 Git의 별도 `plan-reviews/<attemptID>` ref를 입력 OID에 고정하고, 조회 시 원래 ref가 없거나 다른 commit이면 export를 차단한다. ref를 먼저 보존한 뒤 artifact를 게시하며 읽기/동일 결정 재전송이 누락 참조를 재생성하지 않는다.
- **최종 `retention-final.log`: 새10개 포함51 tests/164.341초/exit0·실패/skip/warning0**다. source-freeze-before-retention과 최종 source-freeze를 분리했다. 위50개 통과와 이51개는 반복 실행이며 서로 더해 고유 시험 수로 쓰지 않는다.

- 같은 최종 빌드의 `candidate-regression.log`: **28 tests/92.858초/exit0·실패/skip/warning0**. 기존 후보 결정/저장 복구·code/document artifact bridge를 포함한다. §65의 다른 확대 실행/단독 mixed-artifact 결과와 별개다.

- 같은 최종 빌드의 `manual-review-regression.log`: **21 tests/94.225초/exit0·실패/skip/warning0**. B16 입력/base·후보 검증 중 취소/닫기·재개방·원래 종류/지시문과 B13~B15 수동 실행 모델을 포함한다.
- 초기 재컴파일 `green-plan-decision-3.log`에는 수정하지 않은 `CodexSessionTests.swift:149`, `ParallelWorkspaceTests.swift:252`, `WorkflowOrchestrationTests.swift:311`, `WorkflowPlanningRuntimeTests.swift:49`의 unused-try 경고가 있다(원본/인용 줄 포함 warning 표식80회). 이후 완료 로그의 warning0과 구분한다. 프로세스 이름/경과 시간 조회는 sandbox에서 한 번 차단돼 별도 읽기 권한으로 확인했다. 자동 승인 검토 거절이나 테스트 실패가 아니다.

- `manual-producer-regression.log`: **16 tests/15통과·1실패·1issue/34.353초/exit1**. 기존 `selectedFinalizationLeavesOtherTerminatedProducerUnchanged`가 conflict로 실패했다. 동일 바이너리의 `producer-isolated.log`도 **1 test/1issue/2.870초/exit1**이다. §65에도 등장한 시험이지만 원인이 같다고 확정하지 않는다.
- 임시 시험 표식의 `producer-diagnostic.log`는 **1 test/1issue/2.780초/exit1**, 실패 위치는 산출물 확정 전 **두 번째 호출의 입력 준비(prepare-1)**다. 원래 API는 준비 전후 expectedRevision을 대조하며 background 관측은 첫 호출 상태를 갱신할 수 있다. 이것은 조사한 경합 가설이며 해당 실패의 revision 차이를 직접 포착하지 못했다.
- revision 비교용 임시 시험의 `producer-revision-diagnostic.log`는 중첩 `#require` 매크로 때문에 컴파일 실패했다. 표현식 분리 뒤 `producer-revision-diagnostic-2.log`와 같은 바이너리의 `producer-revision-repeat.log`는 각각 **1 test/8.566초**, **1 test/8.915초/exit0**다. 진단이 들어간 통과를 원래 시험이나 원인 해결로 확대하지 않는다. 이후 임시 표식/지역 변수를 모두 제거하고 기존 시험 파일의 시작 SHA-256과 일치를 확인했다. 제품 로직·시험 기한/대기·assertion을 바꾸지 않았다.

- 임시 진단 제거·원래 시험 해시 복원 후 `producer-restored.log`: **16 tests/40.383초/exit0·실패/skip/warning0**. 제품/기한 변경 없이 원래 코드가 통과했으며, 앞선 묶음/단독 실패를 해소했다고 주장하지 않는다. 최종 소스의 성공 묶음은 **51+28+21+16개**이며 각 범위를 따로 보고한다. §57/§65 동시성/성능 문제 전체의 해결 근거가 아니다.

재현 명령(새 checkout에서는 최초 컴파일 후에만 `--skip-build`를 사용한다):

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowManualPlanDecisionTests|WorkflowPlanReviewEvidenceTests|WorkflowChangesTests|WorkflowProgressTests|WorkflowExecutionEncodingTests|WorkflowReviewTests|WorkflowGraphTests'
swift test --skip-build --disable-index-store -Xswiftc -gnone --filter 'WorkflowReviewDecisionTests|WorkflowReviewDecisionRecoveryTests|WorkflowArtifactBridgeTests|WorkflowDocumentArtifactTests'
swift test --skip-build --disable-index-store -Xswiftc -gnone --filter 'WorkflowManualReviewInputTests|WorkflowManualExecutionViewTests'
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowManualInputPreparationTests|WorkflowManualResourceTests|WorkflowManualExecutionInputTests'
bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

### 남은 범위

- 다음은 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·P7 회고/export 전체 fixture다. 평가/검증은 실제 합성 반영 전에 고정하고 P7 원래600초 전체가 block 안에 들어와야 한다. 자동 planner/scheduler/context 선택으로 수동 A를 대체하지 않는다.
- configurationDigest=nil·actual gate 폐쇄·실효 effort/Codex 모델·전체 준비→정리 한도/RPC/승인/동시/재시도·전체 사람 시간 미확인을 유지한다. 로컬 scope.configurationDigest와 선언/요청/버전/예약/import 일치를 비교 실효 완전성으로 승격하지 않는다.
- metadata1MiB/global human ledger 정산 무효화·평가 수정 UX·probe/32KiB 회고/unknown 복구·개선 수정/철회·§65 확대 실패/§57/56/48/42/40 및 과거 미해결/성능은 별도다. 실제 모델/개인 원문 전송/비용·사용자 checkout/외부 서비스/기기/계정/게시/Git·Mac 잠금 경계를 유지한다.
- 전체 Swift/Python/native UI·실제 부모 SIGKILL/재부팅·실제 CLI·전체 Workspace fixture는 미실행이다. 이번 집중 통과를 과거 확대 실행 실패 해결로 합치지 않는다.

### P8-B17 릴리스·보존·인계

- 기본 release3제품/앱·helper strict서명은 `release.log`의 **exit0·warning0**다(앱140.28초/service1.60초/launcher0.07초). 앱/서비스·실제 CLI는 실행하지 않았다. Swift 시험/빌드는 기존 사용자 캐시 권한 때문에 승인된 `require_escalated`로 수행했다. 빌드 전후 공간은 약2.0~2.1GiB이며 기존 파일/캐시를 삭제·복제하지 않았다.
- 경로646→649·기존 제품11/시험1/문서7 수정+제품1/시험2 추가다. 시작 일반631파일·15링크를 보존했고 삭제/허용 밖 변경0이다. 최종 Git 대상 Sources/tests440개 hash·전체634파일/15링크·문서7개의 로컬 링크889개·ctx 구문/상태·diff/변경 파일 whitespace를 확인했다. `baseline.json`·`source-freeze.json`·`test-results.json`·`test-exit-codes.json`·`exit-codes.json`·`preservation.json`·`final-files.json`·`final-status.txt`에 실제 결과를 보존한다. 진단했던 기존 생산 시험도 시작 hash와 같다. HEAD `b042386`/branch `feat/codex-collection-probe`·모든 미커밋을 유지한다. 시험의 Git 쓰기/fixture 정리는 기존 합성 임시 저장소 안이다.
- 조사·구현·복구/실패 진단·집중/회귀·릴리스 검증이 누적된 작업 경계에서 AGENTS.md 사전 허용대로 같은 프로젝트 local/xhigh 새 채팅에 전체 fixture 후속을 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 최신 상단/Next Actions·WORKFLOW-111·backlog 최신·이 §66·측정 계약 §5.16/§8·P8 최신과 필요한 현재 코드/시험만 전달하며 과거 대화/Claude 리뷰 전문을 fork하지 않는다. 최종 문서/보존 확인 뒤 이 채팅의 편집·시험·빌드를 종료하며 새 채팅만 후속을 수행한다. 전체 작성 UX/fixture·actual/실효 조건과 기존 간헐 실패/성능을 완료로 표현하지 않는다.

## 67. P8-B18 수동 반영 범위·만료 복원과 전체 크기 회고 한도 (2026-12-08)

### 구현과 경계

- `WorkflowIntegration`·`WorkflowInitialDelivery`의 변경 조회가 자동 `planning.scope`뿐 아니라 원래 `WorkflowManualExecutionResources.scope`도 사용한다. 디렉터리 scope를 bridge 범위와 대조한 뒤 기존 scoped export로 내보낸다. legacy 정확 파일 목록을 일괄 디렉터리로 해석하지 않으며 후보 검증/결정·현재성·base·명시 반영 권한은 그대로다.
- `WorkflowWorkspaceRegistration`은 자동 planning이 있는 만료 작업만 `openRestartHistory`로 복원한다. 자동 계획이 없는 수동 작업은 원래 등록/base를 검사하는 `openSynthetic` 경로다. 새 자원/호출/기한을 만들지 않고, 변경 base는 거절한다. 수동 새 구현 초안이나 변경 base의 역사 복원 전체 지원을 추가한 것은 아니다.
- 새 `WorkflowEndToEndTests`·`manual-e2e-provider.py`는 한 Workspace의 두 합성 프로젝트에서 사람 지정 계획 문서→앞쪽 Claude 검토→독립 두 생산 분기→합류→전체 후보 검토를 연결한다. 각 프로젝트의 질문/명령 승인, 전체 producer·문서 근거, 후보 반영 전 평가/고정 검증, 재개방 재전송 금지, 별도 E2E 성공/실패와 실패 후속 초안을 다룬다. 수동 호출은 순차로 명시 선택하며 자동 planner/scheduler로 대체하지 않는다. 비교 B 두 배정은 실행하지 않는다.
- 최초 전체 크기 실행에서 실제 수집한 회고는 **139,827바이트·117근거**로 기존32KiB 입력 한도에서 예약/제출 전에 거절됐다. 작은 수작업 회고를 넣어 통과시키지 않는다. 후속 시험은 원기록 보존·미제출/P7 호출 없음·성공 보관 없음·정산 거절·전체 배정 분모와 실제 로컬 공개 패키지/재개방의 실패 경계다.
- **성공한 전체 P7 호출/보관/정산 fixture는 미완료**다. 미제출 `WorkflowRetrospectiveCall`의 원래600초가 block 안에 들어오는 계산은 실제600초 계약의 제출/종료 검증이 아니다. 두 프로젝트 동시 실행·실행된 A/B 비교·전체 작성 UX도 완료 처리하지 않는다. 실제 모델/개인 원문/외부 전송·actual gate·실효 조건·configurationDigest=nil·전체 사람 시간과 기존 제한은 그대로다.

### 실제 검증과 진단

로그 정본: `.build/workflow-mvp-p8b18-20261208/`. parameter 조건 수를 test 수에 더하지 않는다.

| 로그 | 실제 결과 | 의미 |
| --- | --- | --- |
| `initial.log` | exit1, 시험 진입 전·warning 표식3회 | 기존 사용자 Swift/Clang 캐시 쓰기가 sandbox에서 차단됨. 이후 승인된 require_escalated를 사용했다. 최종 시험 warning0과 구분한다. |
| `full-red.log`, `full-red-2.log` | 각각 컴파일 실패 | 새 fixture의 let 설정 대입 2곳, generic 반환 누락. 제품 동작 실패로 세지 않는다. |
| `full-red-3.log` | 1 test/2issues/23.792초/exit1 | fixture가 명령 승인에도 질문 답변을 보내 malformed가 발생했다. 요청 종류별 입력으로 정정했다. |
| `full-red-4.log` | 1 test/2issues/294.303초/exit1 | 두 프로젝트의 문서/diamond·두 gate·고정 평가·재개방 뒤 첫 반영 조회에서 invalidBinding. 수동 디렉터리 범위 누락을 확인했다. |
| `scope-red.log` | 1 test(현재/재개방 2조건)/2issues/65.916초/exit1 | 생산 하나와 후보 검토만으로 같은 반영 조회 실패를 재현했다. |
| `scope-green.log` | 1 test/1issue/97.960초/exit1 | 현재/재개방 조건에는 issue가 없었으나 새 명시 중단 조건이 별도 최초 반영의 기한 경과 조건과 달라 incomplete. 시험을 원래 기한 뒤 관측 방식으로 정정했다. |
| `full-scope-fixed.log` | 2 tests/3issues/347.531초/exit1 | 전체 경로는 반영/E2E를 넘고139,827바이트/117근거의 P7 입력에서 invalidValue. 만료 조건은 별도로 invalidBinding. 두 원인을 합치지 않는다. |
| `expired-red.log` | 1 test/1issue/1.161초/exit1 | 생산/검토 호출 없이 만료 수동 자원의 재개방 실패를 분리 재현했다. 자동 계획 전용 복원 guard가 원인이었다. |
| `scope-final.log` | **2 tests/100.964초/exit0·실패/skip/warning0** | 현재/재개방/만료 후 반영 조회 3조건, 만료 자원 보존·자동 계획/호출 없음·변경 base 거절을 확인했다. |
| `full-boundary-final.log` | **1 test/409.874초/exit0·실패/skip/warning0** | 두 프로젝트 문서/diamond·두 gate·질문/승인·반영 전 평가·E2E 성공/실패·실패 후속 초안·큰 회고 제출 전 거절·원기록 보존·정산 거절·실제 로컬 공개 패키지/재개방을 확인했다. |
| `regression-integration.log` | **13 tests/89.186초/exit0·실패/skip/warning0** | 기존 후보/대상 변경 거절·최초 반영 승인/현재성·수동 자원 준비/중단/재개방을 확인했다. |
| `regression-restoration.log` | **3 tests/57.164초/exit0·실패/skip/warning0** | 기존 자동 작업의 만료 역사 복원/새 계획과 최초 반영 전후 재개방을 확인했다. |

앞선 `full-scope-fixed.log`는 첫 프로젝트의 큰 회고 거절에서 끝났으므로 두 번째 E2E 실패·전체 내보내기 완료 결과로 쓰지 않는다. 이를 확인한 최종 결과는 `full-boundary-final.log`이며 성공한 전체 P7 실행 결과와도 구분한다. 제품/시험의 기한·대기 시간을 늘리거나 기존 시험 assertion을 약화하지 않았다. 이전 §66 간헐 prepare-1 conflict나 §65/§57 성능 문제를 해결했다고 주장하지 않는다.

최종 네 묶음은 새3개 포함 **19 tests**이며 각 로그의 실패/skip/warning은0이다. `test-results.json`·`test-exit-codes.json`에 앞선 실패와 최종 결과를 함께 보존한다. `release.log`의 기본 릴리스3제품 빌드와 앱/helper strict 서명은 **exit0·warning0**이다(앱55.91초/service1.09초/launcher0.07초). 앱 실행·서비스 등록은 하지 않았다. 빌드 전 여유 공간은 약2.0GiB이며 기존 파일/캐시를 삭제하거나 복제하지 않았다.

### 보존·인계

- 시작649경로(일반634/링크15)에서 제품3개·문서6개만 수정하고 Swift 시험2개·합성 Python fixture1개를 추가했다. 최종652경로(일반637/링크15)이며 기존 경로 삭제와 허용 밖 변경은0이다. 제품 변경3개를 역치환한 hash가 시작 hash와 일치한다.
- Sources/tests443개는 `source-freeze.json`과 대조한다. 문서6개 로컬 링크851개·추가/수정 파일 whitespace·`git diff --check`·ctx 문법/상태와 HEAD/branch를 확인한다. 정본은 `baseline.json`·`product-diff-review.json`·`preservation.json`·`final-files.json`·`final-status.txt`·`exit-codes.json`이다. 기존 미커밋과 HEAD `b0423860d9a00d59ebccbe3ffebdc87d6cdfc3fd`/branch `feat/codex-collection-probe`를 유지한다.
- 여러 단계의 구현/진단/검증이 누적되어 정확한 컨텍스트 비율을 추정하지 않고 작업 경계에서 전환한다. 최종 보존 검사 뒤 이 채팅의 파일 편집/시험/빌드를 종료하고 사전 허용된 같은 local/xhigh 새 채팅이 후속을 단일 agent로 전담한다. 새 개발 worktree/subagent/commit/push/PR/merge나 이전 단계/Claude 검토 반복은 하지 않는다.

### 재현 명령과 남은 범위

```bash
swift test --disable-index-store -Xswiftc -gnone --filter WorkflowManualIntegrationScopeTests
swift test --skip-build --disable-index-store -Xswiftc -gnone --filter WorkflowEndToEndTests
swift test --skip-build --disable-index-store -Xswiftc -gnone --filter 'WorkflowIntegrationTests|WorkflowInitialDeliveryTests|WorkflowManualResourceTests'
swift test --skip-build --disable-index-store -Xswiftc -gnone --filter 'WorkflowInitialDeliveryWorkspaceTests|WorkflowRestartDraftWorkspaceTests'
bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

새 checkout에서는 최초 컴파일 후에만 `--skip-build`를 사용한다. 전체 Swift/Python/native UI·실제 부모 SIGKILL/재부팅·실제 CLI·성공한 전체 P7 fixture는 이번 범위에서 실행하지 않았다. 실제 P7 전체 입력을 어떻게 다룰지와 성공 보관/정산, 두 프로젝트 동시 실행, 실행된 A/B 비교, 전체 작성 UX는 후속이다. 원래32KiB/600초와1MiB metadata, global human ledger·평가 수정 UX·probe/unknown 복구·개선 수정/철회·§66/65/57/56/48/42/40과 과거 미해결을 유지한다.

## 68. P8-B19 전체 원기록 보존·명시 회고 입력 선택 (2026-12-08)

### 구현과 경계

- `WorkflowRetrospectiveDraftRequest.selectedEvidenceIDs`는 선택적이며 nil은 기존 전체 입력/직렬화/버전1 지침이다. 명시 선택은 비어 있지 않은 정렬·중복 없는 원기록 근거 ID 부분집합만 허용한다. 같은 요청 ID의 선택 변경은 conflict이며, 실패한 호출의 새 명시 재시도만 기존 규칙으로 허용한다.
- `WorkflowRetrospectiveSelectedInput`은 원기록을 대체하지 않는 입력 투영이다. 전체 recordDigest·capture/project/goal/state/time/sourceDigest, 선택 근거의 원문/ID/sourceIDs/digest, 원래 issues를 보존한다. 모든 미전달 ID와 전체 개수·범위 문구도 포함한다. 선택한 본문을 요약하거나 크기로 자동 선택하지 않는다. 전체 원기록의 불변 저장과 기존 archive/settlement 근거 대조는 그대로다.
- 선택 패킷은 버전2 지침을 사용한다. 인용은 선택된 근거의 원래 digest/정확한 quote에 한정하며 고정 범위 문구가 limitations에 없으면 응답을 거절한다. 기존 버전1 선언과의 불일치를 측정에서 남긴다. 이 검사는 출처/문자열 일치이며 해석의 사실성 또는 전체 본문 검토를 보장하지 않는다.
- 화면은 직접 선택을 빈 상태로 시작하고 원문·패킷 크기·선택/전체/미전달 수를 보여 준다. 큰 전체 입력과 빈 선택을 제출 전에 차단한다. 불확실한 저장 중 선택 수정/새 제출을 막고 원래 요청을 조회한다. 저장된 호출의 선택 범위와 모든 미전달 ID도 조회한다. 네이티브 화면을 실제로 조작한 검증과 모델 시험을 구분한다.
- 기존32KiB 패킷/metadata1MiB/원래600초는 변경하지 않았다. 선택한 큰 근거, 큰 미전달 목록 또는 수집 오류도 조용히 줄이지 않는다. 분할 호출/무손실 압축/자동 맥락 선택을 도입하지 않았다. 실제 모델·개인 원문 전송·외부 비용·actual gate·실효 조건/전체 사람 시간·configurationDigest=nil 및 §67 이전 미해결을 유지한다.

### 실제 검증 기록

로그 정본은 `.build/workflow-mvp-p8b19-20261208/`다. 실패 재현/컴파일 정정과 최종 통과를 구분하며 parameter 조건 수를 test 수에 더하지 않는다.

| 로그 | 실제 결과 | 의미 |
| --- | --- | --- |
| `selection-red.log` | 컴파일 실패/exit1 | 새 시험의 throwing property 매크로 표기 오류다. 제품 동작 실패로 세지 않는다. |
| `selection-red-2.log` | 4 tests/7issues/0.010초/exit1 | 기존 구현의 선택 무시·잘못된 선택 ID 허용·미전달 인용/범위 문구 누락 허용을 재현했다. |
| `selection-green.log` | 10 tests/0.015초/exit0 | 첫 선택 계약과 기존 Context/초안 계약을 확인했다. 재빌드 중 변경하지 않은 시험4개 파일의 불필요한 try 경고가 반복되어 warning 표식80회다. |
| `ui-red.log` | 1 test/2issues/0.033초/exit1 | 큰 입력에도 UI가 제출을 시도하는 기존 동작을 확인했다. 새 시험의 불필요한 try 경고 표식4회는 이후 제거했다. |
| `ui-green.log` | 10 tests/0.060초/exit0·warning0 | 선택 입력·UI 사전 차단·불확실 저장/재개방 선택 보존을 확인했다. |
| `runtime-selection.log`, `runtime-selection-2.log`, `runtime-selection-3.log` | 각각 컴파일 실패/exit1 | 새 시험의 throwing 매크로, provider 요청의 workflow 참조, 로컬 변수 중복을 차례로 정정했다. 제품 실행 실패와 구분한다. |
| `runtime-selection-4.log` | 20 tests/2.447초/exit0·실패/skip/warning0 | 선택 인용·원기록/usage·실패 재시도·재개방 재전송 금지·같은 ID 선택 변경 거절·v1/v2 선언 불일치·기존 저장/복구/UI를 확인했다. |
| `full-selection.log` | **1 test/448.918초/exit0·실패/skip/warning0** | 두 프로젝트의 문서/두 gate·diamond·질문/명령 승인·사전 평가·재개방·반영/E2E를 거쳐 실제 큰 원기록의 전체 입력 거절→명시 선택 P7→성공 작업 보관/정산→공개 패키지/재개방을 확인했다. |
| `regression-final.log` | **39 tests/76.965초/exit0·실패/skip/warning0** | 큰 미전달 목록/수집 오류 거절·선택 재시도/저장 범위 UI·기존 Context/원문/수집/저장 원자성·손상 거절·실제 합성 자식 종료/보관 조건·UI를 확인했다. |
| `ui-size-red.log` | 1 test/2issues/0.013초/exit1·warning0 | 종료 미확인 호출의 바이트 표시가 아직 제출하지 않은 retryOf를 포함해53바이트 커지는 문제를 재현했다(2934 대 원래2881). |
| `ui-final.log` | **13 tests/0.103초/exit0·실패/skip/warning0** | 미확인/성공 호출은 원래 요청으로 크기를 계산한다. 실패 호출의 다음 명시 재시도는 새 요청 기준을 유지하며 선택/UI 관련 시험을 다시 통과했다. |

첫 재빌드의 경고 출처는 `WorkflowOrchestrationTests:311`, `WorkflowPlanningRuntimeTests:49`, `CodexSessionTests:149`, `ParallelWorkspaceTests:252`이며 이번에 수정하지 않았다. `compiler-warning-sources.json`과 원래 로그를 보존한다. 증분 최종 시험의 warning0을 전체 저장소 경고 해결로 표현하지 않는다.

최종 네 묶음(runtime-selection-4/full-selection/regression-final/ui-final)의 중복을 제거하면 **51 tests**다. 새9개(코어5/UI4), 확장한 runtime 선택 조건과 전체 fixture를 포함한다. 최종 UI 크기 수정은 Desktop 모델에 한정되므로 영향을 받지 않는448.918초 runtime 전체 경로를 반복하지 않았다. `test-results.json`·`test-exit-codes.json`·`final-test-names.json`에 실제 결과를 남긴다.

### 전체 fixture의 성공과 한계

- 두 프로젝트 모두 실제 수집한 전체 record를 저장하며32KiB 초과 전체 입력을 예약 전에 거절한다. 이어 스크립트의 명시 사람 선택(반영 판정·E2E·usage·후보 결과·이미 답한 두 요청)의 원문만 제출한다. 크기로 자동 선택하거나 작은 새 회고 record로 바꾸지 않는다.
- 실제 두 P7 call은 completed이며 각각 `deadline = startedAt + 600`이다. 전체600초가 기존7200초 block 안에 있고 관측 시점도 원래 call deadline 이내임을 확인한다. usage는 원래 호출의 complete/120 합성 입력 토큰과 버전2 지침으로 대조한다. 이 고정 합성 token 수치는 실제 모델 비용/효율 측정이 아니다.
- 첫 프로젝트는 실제 E2E 통과·자동 보관·전체7호출의 수동 계측 import·정산까지 성공한다. 두 번째는 E2E 실패·실패 후속 초안·선택 회고 초안 저장까지 연결하되 성공 보관과 정산을 거절한다. 실패 작업을 성공으로 바꾸거나 자동 stop으로 정산하지 않는다.
- 공개 패키지는 실제 임시 로컬 디렉터리에 쓰고 다시 읽어 manifest/hash를 검증한다. 전체4배정 중 첫 작업1개만 정산되며 E2E 실패1개/미실행 B2개는 미정산으로 남는다. 재개방 후 데이터/두 회고 호출/성공 보관1개와 명시 요청 재전송 금지를 확인한다. configurationDigest는 모두 nil이다.
- 이는 **선택 범위 회고의 전체 생명주기 검증**이다. 전체 근거 본문을 provider가 읽은 결과, 실제 Claude/Codex CLI·모델 호출, 두 프로젝트 동시 실행, 실행된 A/B 비교 또는 전체 작성 UX 검증이 아니다. 기존 원래600초/전체 한도·scope/두 gate·현재성/반영 경계를 완화하지 않았다.

### 릴리스·보존·재현

- 기본 `bash scripts/build-macos.sh`는 **exit0·warning0**이다. release 앱121.73초/service1.10초/launcher0.08초와 앱/helper strict 서명이 통과했다. 앱 실행·서비스 등록은 하지 않았다. 빌드 전후 여유 공간은 약2.0GiB이며 기존 파일/캐시를 삭제하거나 별도 복제하지 않았다.
- 시작652경로(일반637/링크15)에서 기존 제품3개·시험3개·문서6개를 수정하고 Core 입력 투영1개·코어 시험1개를 추가했다. 최종654경로(일반639/링크15), 기존 경로 삭제/허용 밖 변경0이다. Sources/tests445개 hash와 전체 파일/링크를 대조한다.
- 기존32KiB Context,1MiB 회고 record, Store/Generator/Runtime, Archive/StudyMeasurement, B18 Integration/InitialDelivery/WorkspaceRegistration은 시작 hash와 일치한다. 정본은 `baseline.json`·`source-freeze.json`·`unchanged-boundaries.json`·`preservation.json`·`final-files.json`·`final-status.txt`·`exit-codes.json`이다. 현재 checkout의 기존 미커밋과 HEAD `b0423860d9a00d59ebccbe3ffebdc87d6cdfc3fd`/branch `feat/codex-collection-probe`를 유지했다.
- 문서6개의 로컬 링크 대상859개와 추가/수정 파일 whitespace·`git diff --check`·ctx 문법/상태를 확인했다. 완료 기록을 포함한 최종 대조는 `preservation.json`에 보존한다.

```bash
swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowRetrospectiveSelectionTests|WorkflowRetrospectiveDraftViewTests|WorkflowRetrospectiveRuntimeTests|WorkflowRetrospectiveGenerationTests'
swift test --skip-build --disable-index-store -Xswiftc -gnone --filter WorkflowEndToEndTests
swift test --skip-build --disable-index-store -Xswiftc -gnone --filter 'WorkflowRetrospectiveTests|WorkflowRetrospectiveDraftTests|WorkflowContextTests|WorkflowRetrospectiveStoreTests|WorkflowArchiveTests|WorkflowArchiveStoreTests|WorkflowRetrospectiveViewTests'
bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

새 checkout에서는 먼저 컴파일한 뒤 `--skip-build`를 쓴다. 범위에 맞춘 Swift 시험을 실행했으며 전체 `swift test`, 전체 `python3 -m unittest discover -s tests -v`는 실행하지 않았다(Python 제품/별도 fixture 변경 없음). native UI·실제 부모 SIGKILL/재부팅·실제 CLI/모델·전체 입력 본문 회고·동시 실행·실행된 A/B·전체 작성 UX는 미검증이다. 큰 개별 근거/미전달 목록/issues가32KiB에 안 들어오는 경우와 실패 수동 작업의 종료/정산 UX·global human ledger·평가 수정 UX·probe/unknown 복구·개선 수정/철회·§67/66/65/57/56/48/42/40 등 기존 미해결도 유지한다.

## 69. P8-B20 작성 UX 착수·계획 검토 안내 정정 (2026-12-08, 네이티브 검증 대기)

### 실제 네이티브 확인과 차단

- `cua.getApp("PlocDesktop")`로 실제 앱 접근을 시도했으나 도구가 Mac 잠금 및 자동 잠금 해제 실패를 반환했다. 사용자의 수동 잠금 해제를 요청했다. 화면 조회·클릭·스크린샷은 확보하지 못했으며 아래 코드/화면 모델/API 결과를 네이티브 검증으로 세지 않는다. 잠금을 우회하거나 개인 저장소로 앱을 실행하지 않았다.
- README의 기존 시작 fixture를 새 임시 저장소에 생성했다. `.build/workflow-mvp-p8b20-20261208/planning-ui.json`에 `configuration`과 `storage` 경로를 보존한다. 이 fixture는 새 작업 진입용이며 두 프로젝트 전체 수동 작성 fixture의 대체가 아니다. 앱은 잠금 해제 뒤 해당 경로의 `--storage-directory`와 `--workflow-synthetic-config`로 실행한다.

### 코드로 확인한 안내 불일치와 최소 수정

- `WorkflowManualInputView`는 계획 검토 입력 준비 뒤 “승인 조작은 아직 제공하지 않습니다”라고 안내했다. 실제 `WorkflowRootView`의 계획 검토 상세에는 원래 입력/응답·결정 이유·승인/변경 요청이 있으며, `WorkflowManualExecutionView`에는 승인 산출물을 후속 의존으로 직접 선택하는 경로가 있다. B17의 연결 이후 입력 화면 안내가 남아 있던 문제다.
- 안내를 제출 후 작업 상세 열기 → 원본 대조 → 사람 결정 → 수동 실행에서 후속 의존 직접 선택으로 정정했다. README의 같은 모순과 B19 이전 전체 fixture 미완료 문구도 현재 검증 범위로 고쳤다. 실행 로직·권한·입력 선택·기한·한도는 변경하지 않았다. 문구만 비교하는 새 단위 시험은 추가하지 않았다.
- 코드에서 찾은 별도 미연결: `WorkflowStudyAssignmentDraftView`는 고정 base/등록 명령 SHA-256을 입력받지만, 수동 초안에는 `planning.scope`가 없어 base 자동 표시가 비며, 등록 명령 digest를 읽는 화면 조작도 없다. `WorkflowProjectView`는 명령 이름/인자/기한만 표시한다. `WorkflowValidationRunner.measurementCheck`의 digest는 등록 명령 구조 전체의 canonical encoding 해시여서 실행 파일의 SHA-256과 같지 않다. 현재 화면만으로 사전 등록을 완결할 수 있다고 주장하지 않는다. 이 조회 연결과 실제 화면 재현은 후속으로 남긴다.

### 이번 검증

로그 정본: `.build/workflow-mvp-p8b20-20261208/`.

| 검증 | 실제 결과 | 범위 |
| --- | --- | --- |
| `planning-fixture.log` | exit1 | sandbox가 기존 SwiftPM/Clang 캐시 쓰기를 거절해 manifest 단계에서 실패. 제품 시험 실패가 아니다. |
| `planning-fixture-2.log` | 1 test/0.269초/exit0 | 기존 캐시 접근을 허용한 동일 시험으로 미실행 합성 저장소 생성·재개방 확인. |
| `review-guidance.log` | 14 tests/17.079초/exit0·warning0 | 입력 준비의 검토 종류·응답 유실·재조회/재전송 방지·명시 확정 화면 모델과 계획 승인/거절에 따른 의존 전달 합성 API. |
| `release.log` | exit0·warning0 | 앱46.65초/service0.23초/launcher0.07초, 앱·helper strict서명 통과. 앱 실행/서비스 등록 없음. |

총15 tests는 기존 시험을 이번 수정 범위에 맞춰 실행한 결과다. 기존654경로/15링크를 보존하며 변경은 화면 안내1개·README·맥락/검증 문서3개다. Sources/tests445개 중 안내 파일1개만 변경됐고 나머지444개는 시작 hash와 같다. 로컬 링크594개·ctx 문법/상태·`git diff --check`를 확인했다. 보존 정본은 `baseline.json`·`preservation.json`·`final-status.txt`다. 빌드 전후 여유 공간은 약5.5GiB다.

```bash
PLOC_WORKFLOW_PLANNING_UI_EXPORT="$PWD/.build/workflow-mvp-p8b20-20261208/planning-ui.json" \
  swift test --skip-build --disable-index-store -Xswiftc -gnone \
  --filter WorkflowPlanningWorkspaceTests.workflowPlanningFixtureCanReopenBeforeInput
swift test --disable-index-store -Xswiftc -gnone \
  --filter 'WorkflowManualExecutionViewTests|WorkflowManualPlanDecisionTests.explicitPlanChoiceControlsDependencyWithoutCandidateOrAutomaticDispatch'
bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

이번 수정은 안내 문구에 한정된다. B19 전체 경로448.918초와 전체 Swift/Python 시험은 반복하지 않았다. 실제 네이티브 전체 작성·실제 CLI/모델·동시 실행·실행된 A/B는 미검증이며, 기존 configurationDigest=nil·실효 조건/전체 사람 시간·32KiB/metadata1MiB/원래600초·두 gate/명시 반영·E2E 실패 작업의 성공 보관/정산 거절과 기존 미해결을 유지한다.

## 70. P8-B20 네이티브 진입 오류 수정·부분 작성 경로 확인 (2026-12-09)

### 수정과 회귀

Mac 잠금 해제 후 §69의 보존된 임시 storage/config로 실제 앱을 실행했다. 첫 화면에서 `invalidBinding`으로 열기가 실패했다. 앱의 `AgentWorkspaceModel.storageDirectory`는 `isDirectory: true` URL을 만들고 기존 fixture는 directory hint 없는 URL을 직렬화했다. 같은 canonical 경로여도 URL 동등성은 달라 `launch.storageDirectory == storageDirectory`에서 거절됐다.

`WorkflowWorkspaceRegistration`은 원래 canonical root와 저장된 URL의 directory hint로 만든 로컬 file URL을 비교한다. 경로/파일 정체성·임시 위치·설정 파일 containment·기존 등록/owner 검사는 유지한다. 다른 경로·웹 URL·쿼리 URL은 거절한다. 새 시험의 두 direction 실패를 먼저 재현하고 통과시켰다. 같은 원래 fixture를 복사·재생성하지 않고 수정 앱으로 정상 진입을 확인했다.

수동 초안 화면에 남은 “수동 실행 요청 화면 미제공” 안내도 실제 `측정 등록·기록 → A 배정/block 시작 → 수동 A 실행 조작…` 경로로 정정했다. §69의 계획 검토 안내 수정도 유지한다. 새로운 의존성/public API/DB migration/CI 변경은 없다.

### 실제 네이티브 조작 결과

정본은 `.build/workflow-mvp-p8b20-20261209/native-observations.json`과 도구의 실제 AX/screenshot 결과다. 아래는 화면 모델 시험이 아니라 실제 macOS 앱 조작이다.

| 화면 흐름 | 실제 관찰 | 범위/제한 |
| --- | --- | --- |
| 합성 저장소 열기 | 수정 전 invalidBinding, 수정 후 회고/성과 및 관측 상태 표시 | 동일한 §69 fixture 경로 유지 |
| 새 작업 | 프로젝트/목표 입력 → 계획 작성·검토 → 수용된 v1 계획 표시 | fixture는 구현1단계이며 전체 diamond 아님 |
| 사람 승인/구현 | 현재 원본 확인 → 범위 checkbox → 명시 승인 → 구현 성공·슬롯 반환 | 후보 검토/반영/E2E 완료로 표시하지 않음 |
| 실행 중 조회 | 작업 공간이 다른 실행에서 사용 중이라는 오류 표시 | 종료 뒤 명시 재조회에서 정상 회복. 기존 경합 문제 전체 해결 아님 |
| 수동 초안 | 성과/비교/등록에서 프로젝트·목표·역할·src·test 직접 지정, draft 저장 | provider 미호출·등록 전 상태 |
| A/B 사전 등록 | A 선택 뒤 base/명령 SHA-256은 빈칸, 조회 버튼 없음. B 선택에는 같은 수동 draft만 표시 | 값을 만들어 넣거나 동일 작업을 A/B에 등록하지 않음 |
| 회고 수집 | 진행 중 작업의29근거 수집, 전체 입력 구성 실패/32KiB 안내와 제출 비활성화 | 원기록 보존, 부분 수집/unknown usage 표시 |
| 명시 선택 P7 | 빈 선택0/29 → 산출물 원문/hash 열람 → 그 근거1개만 선택.6615/32768바이트 표시 → 합성 초안 저장 | 선택1/29·미전달28 범위 문구 표시. 전체 원문 회고 아님 |
| 보관 조건 | 자동 보관 storageBlocked, 명시 조건 확인 conflict/조건 미충족 표시 | 반영/E2E 미완료 작업을 성공 보관으로 올리지 않음. 회고 초안은 보존 |

네이티브 생성 작업은 `B1295940-9C67-4427-902D-45943F9BFC05`, 수동 draft는 `9B4FB247-68B4-4257-A108-75030D5B883C`다. 실행 작업은 구현 성공 후에도 전체 상태 running/반영 전이며 수동 draft는 revision0이다. 저장된 study는0개다. 원래 temp 위치/config는 `.build/workflow-mvp-p8b20-20261208/planning-ui.json`에 있으며 원기록을 복사하지 않는다.

종료 확인 시 `getAXState()`가 종료한 앱을 인자 없이 다시 열어 빈 기본 작업 시작 화면을 보인 적이 있다. 즉시 닫았고 해당 화면에서 작업/수집을 실행하지 않았다. 이후 종료는 `listApps()`에서 Ploc 부재로만 확인한다. 이 도구상 재기동을 합성 fixture 결과에 포함하지 않는다.

### 이번 시험·빌드

| 로그 | 실제 결과 |
| --- | --- |
| `launch-red.log` | 새1 test/2 parameter issues/0.083초/exit1, 동일 경로의 URL hint 차이에서 invalidBinding 재현 |
| `launch-green.log` | 10 tests/0.165초/exit0, 양방향 directory hint·잘못된 URL 거절·기존 화면 모델 확인 |
| `launch-release.log` | exit0·warning0, release 앱59.86초/service1.21초/launcher0.08초, strict서명 통과 |
| `regression.log` | 20 tests/35.266초/exit0, 기존 검토/부분 해제 복원·미확인 재전송 금지·수동 draft/화면 모델 포함 |
| `final-release.log` | exit0·warning0, release 앱49.49초/service0.23초/launcher0.08초, strict서명 통과 |

최종 앱을 같은 임시 저장소로 재개방해 실행 일시정지·수동 draft 보존, P7 선택1/29·미전달28·6615바이트·재시도 비활성화, 정정된 수동 초안 안내를 실제 화면에서 확인했다. 재제출 조작은 하지 않았다. DB 재조회도 기존 구현 명령1개/계획2호출·study0을 유지한다. 최초 확인의 running은 재개방 뒤 paused/revision12이며 원래 결과를 완료로 바꾸지 않는다. 최종 종료 첫 시도는 “CLI 종료 또는 기록 저장을 확인하지 못했습니다”로 보류됐고, OK 뒤 명시 종료 재시도로 종료됐다(listApps에서 부재 확인). 조회 중 종료 guard가 원인 후보지만 어느 단계가 false였는지는 확정하지 않았다. 강제 종료하지 않았으며 간헐 종료 안내는 후속 관찰 대상으로 남긴다.

중복 제거한 이번 시험은20개다. 이전 §69의15개는 별도 실행이며 이번20개에 단순 가산하지 않는다. 전체 Swift/Python·B19의448.918초 전체 API 경로는 변경 영향 없는 범위로 반복하지 않았다.

### 남은 실제 연결과 다음 작업

1. 수동 초안에는 `planning.scope`가 없어 등록 화면 base가 비고, 등록 명령의 canonical 구조 digest를 조회할 UI가 없다. 선택 작업의 원래 프로젝트/명령을 읽기 전용으로 대조해 보여 주는 경로가 필요하다. 파일 내용의 SHA-256으로 대체하지 않는다. 고정 기준/검증 항목 선택은 사람이 한다.
2. 일반 새 작업은 `createTask`가 생성 직후 계획 호출까지 수행하므로 사전 등록할 B 작업을 만들 수 없다. 미실행 작업만 저장하는 명시 진입이 필요하며 자동 실행이나 A/B 자동 배정으로 우회하지 않는다.
3. README의 시작 fixture는 구현1단계라 후보 검토·반영/E2E를 이어갈 수 없다. 전체 네이티브 작성에는 계획 문서/두 gate/의존·고정 평가·명시 반영·E2E가 가능한 별도 합성 시작 fixture가 필요하다. 기존 완료 데이터 복제나 B19 전체 API 통과를 실제 UI 통과로 대체하지 않는다.

따라서 **전체 네이티브 작성 UX·수동 prompt/의존 제출·두 gate·반영/E2E·실제 내보내기 조작은 아직 완료되지 않았다.** 실제 CLI/모델·동시 실행·실행된 A/B·configurationDigest=nil/실효 조건/전체 사람 시간·실패 수동 정산과 기존 미해결은 유지한다. 원래32KiB/metadata1MiB/600초·scope/base/전체 producer·명시 사람 결정/반영·재개방 재전송 금지를 완화하지 않는다.


## 71. P8-B21 사전 등록 조회·미실행 B·전체 시작 자료 (2026-12-09, 네이티브 진행 중)

### 구현과 자동 검증

- `WorkflowWorkspace.measurementRegistrationReference`는 선택 draft의 정체성/revision/미실행 상태·원래 등록 프로젝트·clean base를 읽기 전용으로 대조한다. 자동 초안의 저장 scope와 현재 scope가 다르면 거절한다. 수동 초안은 planning.scope가 없으므로 현재 등록 프로젝트의 관측값임을 표시하며, 과거 base를 복원하거나 자동 고정했다고 쓰지 않는다. runner/실행 자원/호출/측정을 만들지 않는다.
- `WorkflowValidationRunner.RegisteredCommand` 생성 로직을 공유하고 원래 canonical encoding의 SHA-256을 반환한다. 실행 파일만의 SHA로 대체하지 않는다. 화면의 조회와 base/지침 사용·개별 검증 채택은 별도 명시 동작이다. 선택 변경 시 이전 입력/조회가 다른 작업으로 넘어가지 않게 하고, 늦은 응답·다른 작업 응답·조회 실패는 표시를 차단한다. 기존 등록 평가/권한/DB 형식은 유지한다.
- 새 작업에 `미실행 B 초안만 저장`을 연결했다. 기존 `계획 작성·검토`는 명시 호출을 유지한다. 자동 A/B 배정이나 호출은 추가하지 않는다.
- `manualAuthoringFixtureCanReopenBeforeInput`은 기존 전체 합성 provider/검증 구성을 새 임시 저장소에 만든다. 두 프로젝트·문서/두 gate/분기·합류·성공/실패 E2E·P7를 지원하는 설정이며 작업/호출/측정/회고/완료 결과는 없다. 두 번 재개방한 빈 상태를 검사한다. README에 실제 입력·의존 선택·고정 평가/반영/P7/export 절차를 기록했다. 생성 시험은 전체 네이티브 통과가 아니다.

정본 디렉터리는 `.build/workflow-mvp-p8b21-20261209/`다. baseline은654경로이며 기존 파일/캐시는 삭제·복제하지 않는다. 이전 §70의 fixture·기한·결과와 이번 새 자료를 분리한다. 새 자료는 `authoring-ui.json`의 configuration/storage/project0/project1 경로에 있으며 block/작업 기한은 실제 시작 조작 시 새로 생성된다.

| 로그 | 실제 결과 |
| --- | --- |
| `draft-red.log` | sandbox의 기존 Swift 캐시 쓰기 권한 거절로 실행 전 실패; 제품 실패로 계산하지 않음 |
| `connections-red.log` | 2 tests/0.473초/exit1: 기존 B 생성의 계획 호출과 조회 API 미구현 실패 |
| `connections-green.log` | 10 tests/1.078초/exit0 |
| `reference-ui-red.log` | 3 tests 중2실패/0.007초/exit1: 다른 작업·늦은 응답 수용을 재현 |
| `connections-regression.log` | 관련46 tests/14.642초/exit0, 기존 등록·수동 초안·runner 경계 포함 |
| `final-connections.log` | 최종13 tests/1.127초/exit0, 실제 runner measurementCheck와 조회 해시 직접 대조·새 시작 자료 생성 |

앞선 재컴파일에는 기존 Desktop 시험 파일의 불필요한 try 경고가 있다. 최종 증분13 tests와 release는 warning0이다. 릴리스는 앱115.87초/service1.61초/launcher0.08초·exit0이며 앱/helper strict서명을 통과했다. 전체 네이티브 완료·실행된 A/B·동시 실행·configurationDigest=nil/전체 사람 시간과 예산 미확인을 해소한 결과로 쓰지 않는다.


### 네이티브 진입 현재 상태

새 `authoring-ui.json`의 임시 storage/config를 명시해 `open .build/PlocDesktop.app --args ...`를 실행했다(exit0). 이후 CUA `listApps()`가 **Mac 잠금 및 자동 해제 실패**를 반환해 화면 조작을 시작하지 못했다. 잠금 해제 요청을 보냈으며, B 저장/A 작성/기준 조회·채택/두 gate·반영/E2E/회고/export의 이번 실제 화면 결과는 아직 없다. §70의 전날부터 이어진 일부 native 결과와 혼합하지 않는다. 현재 자료는 작업 기한을 시작하지 않은 새 시작 자료다.


### 보존·정리

- 기존654경로를 모두 보존했고 현재658경로(새4개)다. 기존 파일14개를 요청 범위에서 수정했고 삭제/허용 밖 변경0·심볼릭 링크15개를 유지했다. `preservation.json`·`final-files.json`·`final-status.txt`에 기록했다.
- Sources/tests449개의 source-freeze 이후 변경0, 수정 문서의 로컬 링크891개 누락0, `bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status`·`git diff --check`는 exit0이다. HEAD/branch는 §70과 같고 commit/push/PR은 하지 않았다.
- 합성 DB의 read-only 조회(`native-before-input.json`)에서 workflows/commands/studies/trials/events0을 확인했다. 이는 실제 화면 검증의 대체가 아니다. Mac 해제 후 같은 새 fixture에서 처음부터 화면 조작을 이어간다.
- 전체 Swift/Python 및 기존 전체448.918초 수동 경로는 변경 영향 없는 범위로 반복하지 않았다. 기존 실효 조건/전체 사람 시간과 예산·동시 실행/실행된 A/B·종료/경합·actual/외부/비용/Git·원문/32KiB/1MiB/600초 경계를 유지한다.
