# M7 A2 — 엔진 소유 Claude PTY와 터미널 재생

2026-10-25. REMOTE-014의 구현 요청에 따라 실제 모델 없이 Claude PTY 어댑터와 화면 projection을 구현했다. **기존 앱의 ClaudeTerminalSession/개인 저장소를 전환한 결과가 아니다.** A3의 단일·병렬 실행/저장 정본 이전과 legacy import/rollback은 남아 있다. 이전 [Codex 검증](m7-a2-codex-validation.md), [실행 계획](m7-r1-implementation-plan.md)을 함께 따른다.

## 구현 범위

- [ClaudeRuntimeExecution](../Sources/PlocRuntime/ClaudeRuntimeExecution.swift)은 정확한 UUID·구독 auth status·CLIConfiguration settings/manual 또는 plan 정책·ReviewSandbox·ClaudeResponseReader cursor를 사용한다. 임시 합성 root/정확한 CLI·launcher allowlist만 허용한다. 실제 CLI 탐색·개인 HOME/Claude 기록·API fallback은 없다. 응답 파일도 주입한 합성 root 내부만 읽는다.
- 정확한 세션 UUID와 응답 cursor의 파일·offset·identity를 **host의 dispatch intent transaction에 함께 저장한 뒤 GO**를 보낸다. 새 세션과 정확한 `--resume UUID`를 구분하며 `--last`를 사용하지 않는다. 종료 후 현재 cursor 뒤의 해당 세션 assistant 응답만 읽고, snapshot에는 UTF-8 경계의 최대 4096 byte 미리보기/잘림 표시만 저장한다. 전체 응답의 원문 파일은 보존하며 A3가 이를 이어 읽어야 한다. 구조화 응답을 확인할 수 없으면 notice를 남긴다. PTY 화면을 assistant 응답으로 추측하지 않는다.
- [ClaudePTYAdapter](../Sources/PlocRuntime/ClaudePTYAdapter.swift) actor가 OwnedProcess의 PTY 읽기/쓰기·입력 lease·sequence를 소유한다. client 0개에서도 raw byte를 journal에 기록하고, 초기 크기/resize intent와 byte event 순서를 보존한다. raw 키를 구조화 승인으로 등록하지 않는다. 세대별 adapter 한 개와 host run/lease 매핑이 입력 범위를 제한한다.
- 한 lease만 허용한다. 새 lease의 sequence는 1부터 연속이어야 한다. 마지막 검사와 nonblocking write/ioctl 사이에 await가 없다. 부분 전달/would-block/오류는 UNKNOWN·연결 종료이며 키를 큐에 넣거나 재전송하지 않는다. receipt를 먼저 durable 저장하며 raw 키·일반 SHA digest 대신 epoch 메모리 HMAC만 기록한다. PTY 자체가 키를 echo하면 해당 원문이 출력에 들어갈 수 있는 경계는 별개다.
- raw 입력 receipt는 프로세스 종료만으로 observed로 승격하지 않는다. restart 시 dispatching 입력은 UNKNOWN, 이전 epoch raw mutation은 거절하고 receipt 조회만 허용한다. 같은 commandID 재조회는 추가 write 0이며 새 ID/같은 sequence도 거절한다.
- [RuntimeWireSession](../Sources/PlocRuntimeProtocol/RuntimeXPC.swift)은 lease를 연결 incarnation에 묶는다. 다른 연결의 입력/release를 거절한다. 재handshake·disconnect·XPC interruption/invalidation은 입력권만 회수하며 CLI를 종료하지 않는다. attach 도중 disconnect/interrupt의 재진입도 검사한다. 명시 interrupt/drain은 별도 경로다.
- 중단은 lease 회수 → identity/PGID를 매번 재확인하는 SIGINT/TERM/KILL 순서 → waitpid 수거로 진행한다. leader 수거 뒤 자식이 남으면 UNKNOWN이며 retired PGID로 무조건 신호를 보내지 않는다. 저장 불가 중 소유 자식을 중단하고, 진행 중 입력/승인 delivery의 journal 정리가 끝나기 전에 DB를 닫지 않는다.
- 합성 검토에 필요한 `sandbox-exec -p profile <root 내부 합성 CLI>`만 기존 C launcher allowlist에 추가했다. Swift 정책과 C launcher가 wrapped target을 대조하며 임의 외부 CLI는 계속 차단한다. 별도 서비스/등록 경로를 활성화하지 않는다.
- [RuntimeTerminalProjection](../Sources/PlocDesktop/RuntimeTerminalView.swift)은 `TerminalView`만 소유하고 프로세스를 만들지 않는다. replay 동안 장치 응답·resize callback 0, OSC clipboard 읽기/쓰기·링크 열기·bell 효과 0을 유지한다. live 장치 응답도 명시 inputEnabled가 있어야 전달하고 사용자 키와 callback을 나눈다. byte gap은 입력권을 끄고 conflict로 표시한다. 새 데스크톱 의존성은 기존 로컬 PlocRuntimeProtocol뿐이며 새 외부 패키지는 없다.
- DTO에는 terminalInput/size·입력 receipt sequence·client 필요 관측·구조화 응답/notice·cursor 선택 필드만 추가했다. sidecar schema 2와 원문 DB/legacy JSON을 유지한다. 공유 iOS는 같은 세 파일을 symlink로 읽는다.
- `terminalLeases` capability로 bootstrap의 미지원 응답과 실행 host의 연결별 lease 검사를 구분한다. PTY가 없는 run에 attach하면 계속 unsupported다.

## 실패 재현과 합성 시험

[ClaudePTYTests](../tests/PlocRuntimeTests/ClaudePTYTests.swift)는 allowlist Python CLI의 실제 PTY·stdin effect 파일과 journal을 대조한다. [연결 경합 시험](../tests/PlocRuntimeTests/RuntimeConnectionLeaseTests.swift)은 메모리 host로 정확한 actor hop을 제어한다. [RuntimeTerminalTests](../tests/PlocDesktopTests/RuntimeTerminalTests.swift)는 native TerminalView에 합성 escape/UTF-8 split/resize event를 재생한다.

| 경계 | 확인한 결과 |
|---|---|
| 최초 host PTY 연결 | `unsupported`로 실패 → lease/입력/live event 연결 뒤 통과 |
| replay DSR/DA | 재생 중 실제 응답 callback 4회 assertion 실패 → replay guard 추가 뒤 0회 |
| 입력 journal 실패 | INSERT trigger 실패 뒤 자식이 살아 있는 assertion 실패 → 해당 저장 오류 분기의 stopOwnedRun 뒤 전달 0·자식 수거 |
| durable cursor | run cursor offset nil vs 기존 파일 119 byte assertion 실패 → GO 전 파일/offset/identity 저장 뒤 같은 회귀 통과 |
| 큰 응답 | 100,000 byte 합성 응답에서 무제한 snapshot/잘림 표시 누락 assertion 실패 → 4096 byte 미리보기·명시 표시, 전체 원문 보존 |
| 연결 재진입 | rehandshake가 lease 해제를 기다리는 중 disconnect하면 옛 호출이 연결을 되살리는 assertion 2건 → 해제 시작 generation 보존 뒤 차단 |
| attach 중 저장 손상 | 최종 run 조회 오류에서 미공개 lease 잔존·health 미차단 assertion 2건 → catch에서 lease 회수·storageBlocked·소유 중단 |
| bootstrap 호환성 | 첫 전체 309개에서 release의 unsupported가 invalidScope로 바뀐 1건 실패 → terminalLeases capability로 기존 미지원 응답과 연결 검사를 분리 |
| 세션/auth/검토 | fake CLI가 GO 직후 DB의 정확한 UUID/running 상태 확인, API 인증/잘못된 UUID/dispatch 저장 실패는 prompt 0; review sandbox의 쓰기 거절 |
| 입력/연결 | 단독 lease, 다른 연결·옛 lease·중복 sequence 거절, detach/rehandshake 중 프로세스 유지·spawn 추가 0 |
| 부분 쓰기/재시작 | 65,536 byte를 읽지 않는 실제 PTY에 전달 → UNKNOWN, 재시작 receipt 조회만·effect 0·재전송 0 |
| 원문/응답 | UTF-8 split·alternate screen/final byte 보존; 기존 응답/sidechain 제외, 정확 cursor 뒤 NEW만 응답으로 기록 |
| 입력 비저장 | echo 없는 합성 키는 runtime.sqlite에 없음; effect 파일에는 단 한 번, run 종료 뒤 receipt는 written 유지 |
| 중단/고아 | SIGINT 무시 CLI 수거·부모 그룹 신호 0, leader 종료 뒤 같은 그룹 child 잔존은 UNKNOWN; fixture가 identity 일치 child만 별도 수거 |
| 화면 | 두 projection의 동일 byte/크기 재생 결과 일치, replay 장치/resize write 0, live 응답은 입력권 필요, byte gap 시 입력 차단 |

SwiftTerm의 buffer API는 CJK 글자의 두 번째 셀을 공백으로 반환한다. 화면 비교는 셀 버퍼 기준이며 PTY byte 보존은 별도 raw event 시험으로 확인한다. 실제 디스크 full/전원 장애·실제 Claude의 무인 headless 성공·실제 XPC 서비스 등록/잠금 지원을 이 시험으로 보장하지 않는다.

## 실제 검증 결과

- Swift 전체 순차: **311개 집계, 309개 통과·실제 CLI 2개 skip, 실패 0, 115.648초**. 마지막 TerminalView 공개 feed 경로까지 포함한 최종 실행이다. compiler error/warning은 없었다. 앞선 bootstrap 호환성 1건 실패와 offscreen 검사 실패는 위 수정/아래 검사 한계와 구분한다.
- 새 집중 suite는 Claude PTY 10개(전체 안 5.534초), TerminalView 2개(0.020초), 연결/attach 경합 2개(0.068초)다. parameterized 값은 별도 함수로 합산하지 않는다.
- Python: **120개 실행, 118개 통과·2개 skip, 실패 0, 0.758초**. 실제 CLI opt-in/process_guard를 유지했다.
- iOS host package: **23개 통과, 실패 0, 0.005초**. 최종 공유 DTO의 선택 필드/capability까지 다시 컴파일했다.
- iOS SDK: **exit 0**, iPhoneSimulator18.1 SDK의 `arm64-apple-ios17.0-simulator` DTO/client/SwiftUI/예제 컴파일. 서명·설치·실제 Mac 연결은 하지 않았다.
- C launcher/spawn의 `clang -std=c11 -Wall -Wextra -Werror -fsyntax-only`, shell 구문·ctx status·diff 검사와 Runtime/Protocol의 직접 UI 의존성 0을 확인했다. 전체 시험 뒤 해당 합성 CLI/helper/test 프로세스 잔존 0을 읽기 전용 확인했다.
- release 앱/helper/launcher: **exit 0**, 각각 16.86초/8.55초/0.32초. 기존 로컬 ad-hoc 서명과 strict verify를 통과했다. Apple 발급 identity/서비스 등록 성공을 뜻하지 않는다. 8개 문서의 로컬 링크 238개·fence와 직접 확인한 24개 파일의 공백을 검사했다.

화면 검증은 셀/byte 재생·효과 차단까지다. 추가한 offscreen `NSView.needsDisplay` assertion은 공개 feed 경로에서도 false여서 실제 redraw 지표로 사용할 수 없었다. Swift Testing이 이 실패의 NSView를 reflection하는 과정에서 helper SIGSEGV가 났고 Bool만 검사해 측정의 문제를 분리했다. 해당 부적절한 assertion을 제거하고 일반 창의 시각 QA를 A3에 남겼다. 구현은 표시 갱신을 예약하는 공개 `TerminalView.feed`를 사용한다. 이 결과를 실제 앱 창의 시각 검증 완료로 표시하지 않는다.

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  python3 -m unittest discover -s tests -v
CLANG_MODULE_CACHE_PATH=/private/tmp/ploc-claude-ios-clang-cache \
  SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/ploc-claude-ios-module-cache \
  swift test --package-path mobile/ios --scratch-path /private/tmp/ploc-claude-ios-build \
  --cache-path /private/tmp/ploc-claude-ios-cache
bash mobile/ios/scripts/verify-ios-sdk.sh /private/tmp/ploc-claude-ios-sdk
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  bash scripts/build-macos.sh
clang -std=c11 -Wall -Wextra -Werror -fsyntax-only \
  -I Sources/PlocProcessSupport/include Sources/PlocPTYLauncher/main.c Sources/PlocProcessSupport/spawn.c
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

로그는 `/private/tmp/ploc-claude-*.log`다. sandbox의 Swift cache/manifest/Observation macro 실행 제한은 코드 실패와 구분하고 같은 시험을 로컬 실행 권한으로 재실행했다. 자동 승인 검토가 cursor 편집 명령의 파일 손실 위험을 지적해 원본 보존이 명확한 작은 patch로 분리했다.

## 다음 구현과 보류

1. **A3:** AgentWorkspaceModel/ParallelWorkspaceModel의 실행·저장·승인 정본을 엔진으로 옮긴다. 현재 앱은 기존 CodexSession/RPC/LocalProcessTerminalView 경로를 유지하며 새 projection은 일반 화면에 연결하지 않았다.
2. Codex assistant reset/item metadata/최종 응답 projection, legacy import/hash manifest/단일 writer/rollback, 출력 purge/전체 예산, 단일·병렬 M2/M3/M5/M6 회귀를 연결한다. 두 UI gate와 원문 보존·rollback 검증 전 개인 저장소에 자동 활성화하지 않는다.
3. in-process 앱의 창 닫기/UI detach와 명시 Quit/drain/완전 종료를 구분한다. 서비스 계획의 ‘Quit 뒤 유지’를 아직 서비스가 없는 in-process 구현에 적용하지 않는다. 잠금·잠자기·실제 모바일 연결은 미검증이다.
4. Android/Kotlin 우선과 기존 iOS 합성 23개를 유지한다. 새 iOS agent나 core 병렬 agent는 만들지 않았다.
5. 실제 모델/CLI/API fallback·개인 원문/DB/credential·인증서/키체인/보안/계정 설정·register/unregister/spike 실기·relay/요금/공개 listener·commit/push/PR은 계속 보류한다.
