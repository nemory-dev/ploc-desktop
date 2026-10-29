# M7 A3 첫 단위 — 단일 작업 정본과 합성 UI

후속 병렬 정본/숨김 UI와 schema 4의 실제 범위는 [병렬 검증](m7-a3-parallel-validation.md)을 따른다. 아래 병렬 차단/단일 importer 문구는 이 첫 단위 당시 상태다.

작성일: 2026-10-25 KST. 최신 직접 요청은 CLI 어댑터·승인·앱 UI 이전의 실제 구현과 무모델 합성 검증이다. 같은 checkout의 기존 미커밋/untracked를 보존했다. 이 문서는 **단일 작업의 숨김 합성 경로**이며 A3 전체/G4a·G4b gate 통과나 개인 저장소 전환을 뜻하지 않는다.

## 변경과 정본

- [RuntimeWorkspaceEngine](../Sources/PlocRuntime/RuntimeWorkspaceEngine.swift)가 작업 시작/정확한 세션 재개/검토/수정·Git 수집·경험 확인/제외/feedback·workspace lease·종료 정리를 소유한다. UI 선택/입력 초안은 [AgentWorkspaceModel](../Sources/PlocDesktop/AgentWorkspaceModel.swift)에 남긴다. 일반 앱의 기존 실행 경로는 유지한다.
- 숨김 경로는 앱의 `PlocRuntime` 의존성을 추가했다. runtime/helper는 Foundation/Core/SQLite 경계를 유지하며 AppKit/SwiftUI/SwiftTerm을 직접 의존하지 않는다. 새 외부 패키지는 없다.
- 별도 runtime journal만 schema 2→3으로 이전한다. `workspace_tasks`·`workspace_runs`·`workspace_import`를 추가했다. 원문 SQLite schema와 legacy JSON은 바꾸지 않는다. trusted local workspace 시작은 작업/run 바인딩·receipt·revision·event를 한 transaction에서 저장한 뒤 준비/GO한다.
- Codex는 assistant 시작 시 reset하고 마지막 assistant 응답을 도구 출력과 구분한다. item 시작/완료 metadata는 로그에 보존한다. Claude의 4096 byte snapshot 미리보기와 별개로, 정확한 cursor에서 읽은 전체 응답을 작업 기록에 저장한다. 경험 추출에 미리보기를 사용하지 않는다.
- 단일 `tasks.json`은 원본 path/hash/count를 import manifest로 기록하고, 같은 lockDirectory의 legacy store lock을 엔진 수명 동안 보유한다. DB commit 이후 owner marker가 없으면 재조정하며 marker만 있고 DB manifest가 없으면 차단한다. 원본 변경은 다음 시작/승인/입력/호환 export를 막고, CLI 준비가 끝난 **GO 직전**에도 다시 검사한다.
- 종료된/프로세스가 해소된 기록만 새로운 export 디렉터리에 호환 JSON으로 내보내고 기존 decoder로 재읽는다. raw output은 생략한다. 기존 JSON·journal·명령 receipt는 보존한다. 이것은 호환 export gate이며 개인 데이터의 writer 전환/구버전 downgrade 전체 완료가 아니다.

## 화면과 수명

[RuntimeSyntheticLaunch](../Sources/PlocDesktop/RuntimeSyntheticLaunch.swift)는 아래 옵션을 모두 명시해야 한다. 누락/잘못된 경로에서 legacy 개인 저장소로 fallback하지 않는다. root/작업 공간/fixture는 임시 합성 경로이고 CLI는 명시한 fixture만 사용한다. installed CLI 검색·개인 Claude 로그 읽기·API 과금 fallback이 없다.

```sh
.build/PlocDesktop.app/Contents/MacOS/PlocDesktop \
  --storage-directory "$fixture_root" \
  --runtime-synthetic-root "$fixture_root" \
  --runtime-synthetic-launcher "$PWD/.build/PlocDesktop.app/Contents/Helpers/PlocPTYLauncher" \
  --runtime-synthetic-codex "$fixture_root/repo/fixture-codex" \
  --runtime-synthetic-claude "$fixture_root/repo/fixture-claude"
```

`fixture_root`는 0700 임시 디렉터리다. `repo`에는 합성 Git 프로젝트와 실행 가능한 가짜 CLI가 필요하다. 현재 adapter의 경계상 CLI fixture는 해당 작업 공간 아래에 있어야 한다. 옵션은 일반 CLI/개인 데이터 사용을 여는 스위치가 아니다.

- 같은 [TaskWorkspaceView](../Sources/PlocDesktop/TaskWorkspaceView.swift)에서 새 engine projection/승인 패널을 표시한다. 화면이 provider process를 만들지 않는다. raw PTY는 의미적 승인으로 등록하지 않는다.
- 터미널 연결 해제/뷰 제거는 입력권만 회수한다. 재연결은 저장된 byte/size를 replay하며 DSR/DA/clipboard/link 효과를 다시 만들지 않는다. 이전 화면의 callback은 원래 lease에 고정해 새 lease에 입력하지 못하게 한다. 입력 실패/불명/중첩은 재전송하지 않고 입력권을 회수한다.
- 숨김 모드의 마지막 창 닫기는 앱/실행을 유지한다. `윈도우 → 작업 창 열기`/⌘1로 다시 연다. 명시 Quit는 in-process 엔진을 drain하고 소유 프로세스 수거와 저장을 확인한다. 앱 완전 종료 뒤 유지·잠금/잠자기/로그인 자동 시작을 보장하지 않는다.
- 숨김 모드의 병렬 화면은 명시적으로 차단한다. 기존 기본 모드의 M5 동작은 유지하되 **병렬 정본 이전 성공으로 계산하지 않는다.**

## 실패 재현과 회귀

실제 fixture 자식과 SQLite를 사용하며 모델/네트워크 호출은 없다.

| 재현 | 관측한 실패 | 수정/단언 |
|---|---|---|
| Codex assistant reset 후 final message + tool item | snapshot 응답 nil, item metadata 누락 | 최종 assistant만 보존, tool metadata는 로그 |
| 새 journal 작업 table | table 부재 count=0 | schema 3의 별도 작업 정본 |
| 분리된 터미널 callback을 새 연결 뒤 호출 | 자식이 `STALE`을 받음 | 원래 lease 비교 뒤 폐기, 실제 자식에는 `END`만 1회 |
| CLI 준비 대기 중 원본 JSON 생성/변경 | child 실행/효과 x, receipt observed | 준비 뒤 원본 해시 검사, 효과 0·notDispatched |
| workspace binding INSERT에 저장 오류 주입 | transaction abort | task/run/receipt/event 모두 0·GO 0 |
| DB import만 commit하고 marker 미작성 / marker만 존재 | 부분 활성화 위험 | 재조정 / fail closed |
| 실행 중 UI 조회/분리/재연결 | 동일 PID/승인 ID 유지 | provider 추가 시작 0, 중복 결정 자식 효과 1회 |
| Claude 100000 byte 응답 | snapshot은 4096 byte | task 정본에 전체 100000 byte와 정확 cursor |
| 승인 대기 중 UI 로그 | durable `BEFORE_APPROVAL`이 화면에 없음 | UI event cursor/cache로 즉시 표시, 최종 assistant reset과 구분 |
| workspace 승인 scope | 시작 command ID가 taskID로 노출 | journal의 실제 task/run 바인딩에서 taskID를 읽고 UI의 작업 ID와 대조 |

전체 재검증 중 기존 `inputJournalFailureStopsRunWithoutDeliveringKeys`의 파일 부재 단언이 한 번 실패했다. 원래 fixture는 `os.read`가 EOF 0 byte를 반환해도 `input-effect`를 생성했다. 같은 EOF 동작에서 파일 존재/크기 0을 별도로 재현했고, fixture가 EOF에서 바로 종료하도록 보완했다. 저장 실패 시 입력 효과 0·자식 소멸 단언을 완화하지 않았으며 해당 회귀를 5회 연속 통과했다. 삭제된 최초 임시 fixture의 byte 내용을 확인한 것으로 확대하지 않는다.

## 실제 네이티브 확인

개인 저장소와 분리한 0700 임시 root·가짜 CLI만 사용하는 release 앱을 직접 열었다. CUA로 다음을 확인했다.

- Codex 승인 대기 화면의 대상·허용/거절 버튼, 창 닫기 요청/⌘1 재열기 뒤 같은 provider PID·run 1개·승인 유지, 허용 뒤 효과 파일 `x` 1회·최종 응답/저장된 Git 변경 표시.
- 첫 Claude 실행에서 UI `.task`가 준비 중 attach해 `notReady` 경고를 띄우는 문제를 발견했다. 지연 auth fixture로 동일 단언 RED→running 상태에서만 연결하도록 수정→UI 4개 회귀 통과로 고정했다.
- 수정한 앱을 같은 합성 root로 다시 열어 저장된 상태 복원을 확인했고, 새 Claude 실행에서 수동 클릭 없이 TerminalView/`SYNTHETIC PTY READY`가 렌더링됐다. 실제 붙여넣기 `END`가 자식에 한 번만 도달했고 정상 종료/원문 기록을 확인했다.
- 실행 중 명시 Quit는 앱/자식 PID 소멸과 durable `exited`/`interrupted`를 확인했다. 최종 native run 3개의 상태는 exited/interrupted/exited, 생존 provider 0·앱 0이다. 실제 모델/외부 네트워크·개인 원문을 사용하지 않았다.

CUA가 다시 앱을 활성화할 수 있으므로 마지막 창이 없는 모든 OS 상태를 지속 관찰한 검증으로 확대하지 않는다. 창 닫기 요청/재열기 전후 실행 유지와 명시 Quit의 수거를 확인한 범위다. 전체 해상도/전체 M6 상태·실제 구독/잠금·사람 사용성 gate는 별도다.

## 검증 명령과 실제 결과

- 최종 전체 Swift **323개 집계/321 pass·2 live skip, 138.171초**. 새 workspace 저장 suite 7개·UI projection suite 4개·Codex projection 1개를 추가했다. 마지막 UI 준비 경합 집중 4개는 4.487초에 통과했다. 실제 CLI 2개는 계속 skip한다.
- Python **120개/118 pass·2 skip, 0.781초**. iOS **23 pass, 0.005초**·iOS 17 Simulator target의 DTO/client/SwiftUI/예제 SDK 컴파일 exit 0이다. 최초 기본 sandbox의 SwiftPM/macro 차단과 로컬 권한 재실행을 구분했다.
- 최종 release 앱 **16.88초**, helper **0.19초**, launcher **0.06초**·기존 ad-hoc strict 서명 통과. helper 직접 AppKit/SwiftUI/SwiftTerm 링크 **0**.
- shell/ctx 상태·C `-Wall -Wextra -Werror` 구문·문서 8개/로컬 링크 265개/fence·tracked/untracked 코드/시험 파일 공백·git diff 검사를 통과했다. 합성 시험 프로세스 잔존 0을 확인했고 직접 생성한 native 임시 fixture root만 정리했다.

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  python3 -m unittest discover -s tests -v
bash mobile/ios/scripts/verify-ios-sdk.sh /private/tmp/ploc-a3-ios-sdk
bash scripts/build-macos.sh
```

로그는 `/private/tmp/ploc-a3-*.log`, 최신 전체는 `ploc-a3-verification-final.log`, 최신 release는 `ploc-a3-build-final.log`다. 시작 시 실패를 보인 테스트와 최종 통과를 구분하며 이전 A2 결과를 복사하지 않았다.

## 남은 gate와 제한

- `RuntimeWorkspaceEngine`의 고수준 동작은 trusted in-process API다. `resumeRun`/경험/병렬 명령의 wire payload와 XPC facade를 구현한 것으로 확대하지 않는다. 현재 wire DTO/iOS 범위를 유지한다.
- G4b: 병렬 group/lane/integration의 단일 DB manifest adapter·이전 검토 읽기·multi-store 전체 import/정렬 lock/rollback을 구현해야 한다. 지금 importer는 **단일 tasks.json만** 다룬다.
- 출력 purge/tombstone/읽기 lease·총 저장 예산/reserve·출력 producer 부하 지연 gate는 남았다. 현재 adapter의 기존 bounded output을 유지하며 1 GiB 전체 quota 완성으로 보지 않는다.
- 두 UI gate/원본 보존/rollback 검증 전 개인 저장소 자동 전환을 열지 않는다. 서비스 설치/인증서/계정·보안 설정·relay/E2EE/grant·실제 모델/과금·commit/push/PR은 계속 보류한다.
