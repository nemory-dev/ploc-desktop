# M7 A3 후속 — 고수준 작업 명령과 XPC facade

작성일: 2026-10-25 KST. 실제 모델 호출 없이 임시 합성 저장소·Git 저장소·fixture 프로세스로 검증한다. 일반 앱과 개인 저장소는 아직 legacy 경로다.

## 구현 범위

- `RuntimeWorkspaceMutation`은 시작·재개·교차 검토·원래 세션 수정·diff 갱신·경험 확인/제외·피드백을 표현한다. `RuntimeParallelMutation`은 생성·lane 확인·통합·새 공간 재구성·충돌 해결 뒤 계속하기를 표현한다.
- repository UUID는 신뢰하는 로컬 코드에서 경로에 등록한다. wire에는 CLI 경로·argv·환경·임의 파일 읽기/쓰기 API가 없다. lane/group·이전 통합 index는 저장된 정체성으로 해석한다. 통합 검토 프롬프트는 UI와 엔진이 같은 `ParallelIntegrationReview`를 사용하며, 실제 검토 정책은 기존 provider factory가 적용한다.
- `RuntimeOperationsHost`는 동일한 `RuntimeHost` API로 in-process 호출·`RuntimeWireSession`·기존 익명 same-process XPC를 연결한다. 서비스 bootstrap과 named LaunchAgent를 활성화하지 않는다. 각 XPC 연결은 같은 facade/엔진을 참조하며 지원하지 않는 low-level synthetic start capability는 노출하지 않는다.
- 호출자가 보낸 command ID와 sorted JSON의 전체 hash를 그대로 사용한다. 최초 scope/epoch/revision 검사와 준비 이후 최종 접수 검사를 모두 수행한다. task/run binding·receipt·revision·event는 같은 transaction이다. 별도 UUID 명령으로 바꿔 시작하거나 메모리 receipt cache로 재실행을 막는 방식이 아니다.
- 같은 ID/같은 payload는 stale revision/이전 epoch에서도 저장된 receipt를 반환하고 추가 실행하지 않는다. 다른 payload는 conflict다. 접수 저장 실패에는 task/run/receipt/event가 함께 rollback되어 GO가 없다. 접수 뒤에는 기존 dispatch intent→GO→written/observed/UNKNOWN 경계를 유지한다.
- 별도 journal만 schema 6으로 이전한다. `operation_receipts`와 응답 원문 없는 `parallel_confirmations`를 추가한다. 제어 event의 대상이 imported run 또는 group일 수 있게 event FK만 넓히며 기존 sequence·payload·AUTOINCREMENT 연속성을 보존한다. 원문 DB/legacy JSON은 수정하지 않는다.
- 실행 없는 task 수정은 task·revision·event·observed receipt를 원자 저장한다. imported task를 위해 가짜 runtime run을 만들지 않는다. `RuntimeReceipt.taskID/groupID`가 대상 binding이다. 병렬 receipt의 `runID`는 group anchor이며 실제 CLI run으로 해석하지 않는다.
- 병렬 Git 작업은 receipt·dispatch intent를 먼저 저장하고 기존 stage journal을 실행한다. SQLite와 Git 사이의 원자성은 주장하지 않는다. 결과 저장 실패/중단 뒤 receipt는 UNKNOWN이며 같은 명령의 재시도는 조회만 한다. 새 ID의 명시 복구는 기존 불변 patch·새 공간 절차를 따른다.
- 병렬 확인은 task/run/provider·응답 hash·Git 지문만 저장한다. 재시작 뒤에도 현재 원문과 지문을 검사하며 삭제된 출처를 다시 사용할 수 없다. 엔진 초기화에서 중단된 creating/apply stage를 복구 상태로 정리한 뒤 외부에 노출하며 자동 적용하지 않는다.
- 실행·입력과 operation receipt는 같은 256개 일반 한도를 사용한다. stop/purge 512개 제어 여유를 보존한다. 출력 schema 5의 budget·tombstone·lease·사본/cache 삭제는 유지한다.
- 작업 projection은 typed task/group의 JSON을 문서별 Data로 반환한다. base64와 envelope를 포함해 1 MiB를 넘으면 `payloadTooLarge`로 명시 실패한다. 원문을 짧게 바꿔 성공으로 표시하지 않는다. 큰 저장소용 paging/summary 계약은 일반 UI gate의 후속이다.
- 현재 엔진이 소유한 활성 PID를 ‘이전 CLI 프로세스’로 경고하던 UI 판단을 고쳤다. 같은 ID의 활성 실행만 제외하며 이전 실행·UNKNOWN·신원 불확실 차단은 유지한다.

## 수정 파일

| 책임 | 주요 파일 |
| --- | --- |
| wire 계약/전달 | [Workspace DTO](../Sources/PlocRuntimeProtocol/RuntimeWorkspaceContracts.swift), [envelope](../Sources/PlocRuntimeProtocol/RuntimeContracts.swift), [RuntimeHost](../Sources/PlocRuntimeProtocol/RuntimeHost.swift), [XPC](../Sources/PlocRuntimeProtocol/RuntimeXPC.swift), [receipt/event](../Sources/PlocRuntimeProtocol/RuntimeExecutionContracts.swift) |
| 실행/저장 정본 | [facade](../Sources/PlocRuntime/RuntimeOperationsHost.swift), [host](../Sources/PlocRuntime/InProcessRuntimeHost.swift), [journal](../Sources/PlocRuntime/RuntimeJournal.swift), [workspace](../Sources/PlocRuntime/RuntimeWorkspaceEngine.swift), [parallel](../Sources/PlocRuntime/RuntimeParallelEngine.swift) |
| 공통 로직/UI | [통합 검토](../Sources/PlocCore/ParallelIntegrationReview.swift), [group ID 주입](../Sources/PlocCore/ParallelWorktrees.swift), [현재 PID 안내](../Sources/PlocDesktop/AgentWorkspaceModel.swift), [검토 호출](../Sources/PlocDesktop/ParallelWorkspaceModel.swift) |
| 합성 회귀 | [고수준 계약](../tests/PlocRuntimeTests/RuntimeOperationsTests.swift), [병렬](../tests/PlocRuntimeTests/RuntimeParallelTests.swift), [출력 migration](../tests/PlocRuntimeTests/RuntimeOutputTests.swift), [quota](../tests/PlocRuntimeTests/RuntimeWorkspaceTests.swift), [PTY checkpoint](../tests/PlocRuntimeTests/ClaudePTYTests.swift), [RPC 진단](../tests/PlocRuntimeTests/CodexAdapterTests.swift), [화면 projection](../tests/PlocDesktopTests/RuntimeWorkspaceProjectionTests.swift) |
| iOS | [schema 호환](../mobile/ios/Sources/PlocMobileClient/RuntimeClientModel.swift), [읽기/미래 schema 차단 테스트](../mobile/ios/Tests/PlocMobileClientTests/RuntimeClientTests.swift), [공유 DTO symlink](../mobile/ios/Sources/PlocRuntimeWire/RuntimeWorkspaceContracts.swift) |

## 실패 재현과 검증

RED→최소 수정→같은 회귀를 확인했다.

- 고수준 시작이 malformed/unsupported → 원래 명령 ID로 task/run/receipt 접수.
- 여러 run이 있는 작업의 이전 경험 확인/피드백 receipt가 최신 run으로 향하는 실패 → mutation의 실제 run 또는 경험 evidence run을 선택하고 task/run 존재를 검사해 같은 transaction에 바인딩. in-process/XPC 양쪽에서 이전 run 피드백과 imported 경험을 확인한다.
- imported 경험 수정과 병렬 생성이 unsupported → task 수정 원자 receipt 및 병렬 intent 저장.
- lane 시작이 원본 repository 경로로 실행되어 invalidScope → 등록된 repository의 저장된 lane 경로만 선택.
- 통합 검토가 unsupported → 엔진이 생성한 출처/patch/Git 맥락과 review purpose로 시작.
- 이전 통합 index 조회가 invalidScope → 해당 group의 보존 경로만 조회. 다른 group·음수 index 거절.
- in-process 큰 projection이 성공하는 반면 XPC는 한도 초과 → 양쪽에 같은 명시 크기 실패.
- XPC caller의 테스트 TaskLocal 허용 목록이 handler로 전달되지 않아 fixture 준비 실패 → 서버에 주입한 **테스트 어댑터**가 정확한 fixture/launcher만 로컬 허용. production 실행 정책과 wire 권한은 변경하지 않았다.
- 현재 active PID의 이전 프로세스 경고 → 활성 소유 실행과 잔존 실행을 구분.
- 재시작 직후 group이 integrating으로 노출 → 초기화에서 attention으로 정리. 자동 Git apply 없음.

추가 검증은 scope/stale revision·같은 ID의 다른 payload·재시작 receipt 조회·GO 전 접수 오류·경험 수정 저장 오류의 전체 rollback·병렬 receipt 저장 오류의 Git 효과 0·통합 후 결과 저장 실패와 같은 명령 재적용 0·schema 4/5→6의 UTF-8/ANSI/cursor/receipt 보존·미완료 operation의 UNKNOWN 회복이다. 단일 재개→검토→수정·경험 재사용/피드백은 같은 테스트를 in-process와 익명 XPC 양쪽에서 실제 합성 프로세스로 실행한다.

전체 검증 중 작은 quota fixture는 새 schema의 초기 migration WAL 때문에 접수 단계에서 실패했다. schema를 먼저 닫아 초기화 비용을 분리하고, health 오류만 보고 삭제하지 않고 **finalizer 실패와 active lease 해제**를 기다리게 했다. 예산/production quota는 완화하지 않았다. 두 번째 전체의 PTY 원문 비저장 회귀는 비동기 UTF-8 꼬리/ACK가 snapshot revision을 바꾸는 시점에 입력해 stale로 거절됐다. fixture가 해당 출력 commit을 관측한 뒤 새 snapshot으로 다음 키를 보내도록 바꿨고 같은 회귀 3회가 통과했다. raw 키 자동 재전송/production revision 완화는 없다.

첫 전체에서 기존 Codex 500-token burst가 한 번 timeout이었다. timeout을 늘리지 않고 최종 상태/승인 개수/실패 이유 진단을 보강했다. 같은 바이너리의 집중 회귀 2회·추가 3회와 두 번째 전체에서는 재현되지 않았다. 세 번째 전체는 timeout 모드에서 `rpc-manifest` 생성 전에 종료됐다. 테스트 어댑터가 Python 입력 루프 준비 marker를 관측한 뒤 기존 0.5초 RPC timeout으로 검증하도록 시작 단계만 분리했다. production 정책/timeout은 변경하지 않았다. 첫 burst의 원인을 별도의 product 버그로 확정하지 않는다. 초기/두 번째/세 번째 실패 로그는 `ploc-wire-verification-initial.log`·`ploc-wire-verification-second.log`·`ploc-wire-verification-third.log`로 보존한다.

## 실행과 결과

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel
python3 -m unittest discover -s tests -v
swift test --package-path mobile/ios
bash mobile/ios/scripts/verify-ios-sdk.sh /private/tmp/ploc-wire-ios-sdk
bash scripts/build-macos.sh
```

최종 Swift 전체는 **360개 집계/358 pass·실제 CLI 2 skip(189.937초), 실패 0**이다. 이전 run 바인딩 수정 전 전체 360개 통과(186.255초)는 `ploc-wire-verification-before-target.log`에 따로 보존하며 최종 결과로 재사용하지 않는다. 새 고수준 계약 suite 7개 함수(단일 전체 흐름은 in-process/XPC 두 인자)·병렬 wire 4개 함수와 기존 단일/병렬/출력/승인/복구 회귀를 포함한다.

Python은 **120개 실행/118 pass·2 skip(0.784초)**, iOS 독립 package는 **25 pass(0.010초)**, iOS 17 Simulator target의 계약/client/SwiftUI/예제 컴파일은 exit 0이다. 최종 release 앱 **15.57초**/helper **0.58초**/launcher **0.06초**와 기존 로컬 ad-hoc strict 서명을 통과했다. 로그는 `/private/tmp/ploc-wire-verification-final.log`, `ploc-wire-python.log`, `ploc-wire-ios-final.log`, `ploc-wire-ios-sdk.log`, `ploc-wire-build.log`다.

추가 `codesign --verify --deep --strict`는 exit 0이고 helper의 직접 AppKit/SwiftUI/SwiftTerm 링크는 0이다. 종료 뒤 `ploc-runtime-test-*`·`ploc-runtime-ui-*` 경로에 일치하는 합성 프로세스는 0이다. 새 삭제 dialog/native 화면을 이번 단위에서 직접 조작한 결과로 확대하지 않는다.

관련 문서 8개·로컬 링크 대상 289개·fence 검사, ctx status/shell syntax·`git diff --check`를 통과했다. 새 소스의 후행 공백도 확인했다. 기존 미커밋/untracked 변경은 보존하고 commit/push/PR은 하지 않았다.

동일한 로컬 journal 1/4/8 producer 관측에서 승인 commit p99는 **7.938/23.846/40.770 ms**, 대기 raw chunk peak는 **32/128/256 KiB**다. 전체 CLI/UI/모바일 latency나 상시 제어 우선순위의 증명이 아니다.

## 남은 gate

- 일반 UI의 mutation을 facade/client에 연결하고 큰 projection의 paging/summary·저장/조회 실패와 동일 command 재조회 UX를 검증한다. 현재 숨김 UI는 기존 trusted engine API를 사용한다. 두 UI/전체 rollback gate 전 개인 저장소를 자동 전환하지 않는다.
- 전체 single+parallel drain·호환 archive 재읽기·원본 불변·실패 시 mode 유지·구버전 writer 경계를 검증한다. 기존 export는 새 경로에만 만들며 journal/receipt는 보존한다.
- 새 삭제 dialog의 native 실제 조작과 일반 single/parallel 화면·닫기/재열기/명시 Quit를 확인한다. 현재 PID 안내 수정은 화면 모델 회귀이며 이번 native 재검증과 구분한다.
- iOS는 공유 DTO와 schema 1~6 읽기만 호환한다. 미래 7은 차단한다. 고수준 모바일 명령 UI·실제 Mac 연결·페어링/relay/E2EE는 없다. Android/Kotlin 우선을 유지한다.
- 실제 모델·개인 원문/DB·인증서/키체인/계정/보안 설정·서비스 register/unregister·외부 relay/요금/공개 listener·commit/push/PR은 실행하지 않는다. 앱 완전 종료 후 유지·잠금/잠자기의 성공을 이 합성 결과로 주장하지 않는다.
