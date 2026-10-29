# M7 A2 — Codex headless provider와 실제 합성 stdio

2026-10-25. REMOTE-014의 구현 승인에 따라 실제 모델 호출 없이 Codex 실행 경계를 추가했다. **앱 UI/개인 저장소는 아직 전환하지 않았고 A2/A3 전체 완료가 아니다.** 후속 [Claude PTY/재생 검증](m7-a2-claude-validation.md)을 구현했다. 이 문서의 Claude 미구현은 당시 이력이며 A3 앱 전환은 여전히 남아 있다. 이전 승인 단위는 [A2 승인 검증](m7-a2-approval-validation.md), 다음 작업은 [실행 계획](m7-r1-implementation-plan.md)을 따른다.

## 구현과 실행 경계

- [CodexRuntimeExecution](../Sources/PlocRuntime/CodexRuntimeExecution.swift)은 host의 GO gate를 쓰는 명시적 합성 어댑터다. launcher·실행 파일 allowlist/임시 root·최소 환경은 그대로다. 실행 파일/설정은 trusted 생성자에서 주입하며 사용자 wire command에 추가하지 않았다. 실제 CLI 탐색·개인 데이터 활성화·API fallback이 없다.
- [CodexProvider](../Sources/PlocRuntime/CodexProvider.swift) actor 하나가 실제 stdio 소유 handle, RPC parser/request continuation·timeout, provider connection generation, 정확한 thread/turn, 승인 registry, 단일 송신 큐와 최종 nonblocking write를 소유한다. 승인 검사와 syscall 사이에 await/다른 actor 호출이 없다. would-block 뒤에도 같은 검사를 반복한다. **별도 승인 actor를 FD actor에 연결한 구조가 아니다.**
- 기존 CodexSession/RPC의 ChatGPT 구독 확인, read-only/approval never의 실제 정책 확인, hooks/apps/plugins/notify 비활성 확인, MCP 이름 검증·설정 덮어쓰기·비활성 상태 확인을 유지했다. thread/resume ID 불일치·기존 inProgress turn이면 prompt를 보내지 않는다.
- [RuntimeExecutionContext](../Sources/PlocRuntime/SyntheticRuntimeExecution.swift)는 full run scope와 Sendable trusted callbacks를 전달한다. 정확한 session ID를 [host/journal](../Sources/PlocRuntime/InProcessRuntimeHost.swift)에 저장한 뒤 turn/start를 보낸다. `RuntimeRunSnapshot.providerSessionID`는 선택 필드이므로 기존 DTO/JSON을 읽을 수 있다. 별도 sidecar schema는 2를 유지하며 원문 DB migration은 없다.
- [CodexApprovalRegistry](../Sources/PlocRuntime/CodexApprovalRegistry.swift)는 기존 승인 원본 hash·질문/secret projection 검증을 actor 내부 값 상태로 분리했다. 기존 승인 전용 `CodexApprovalWriter`도 같은 검증을 쓴다. 기존 승인·HMAC·receipt·restart 보장은 유지한다.
- 수신 frame 8 MiB, 1회 read 256 KiB, 1회 parse 2048 frame, 송신 frame/대기 256 KiB, 이른 승인 32개/256 KiB, run text 출력 1 MiB로 제한한다. 요청 timeout/전송 오류는 자동 재전송하지 않는다. native stderr는 계정 정보 노출을 막기 위해 drain 후 버린다.
- assistant/tool text delta는 run 종료를 기다리지 않고 bounded output event로 transaction 저장한다. 저장 실패는 provider를 닫고 UNKNOWN으로 남긴다. 현재는 text delta/event 기반이며 **assistant reset·item metadata·최종 응답 UI projection과 출력 purge/import/전체 예산 정책은 A3/Task 1의 남은 작업**이다.
- 승인 등록 실패는 provider 종료/소유 process 수거와 pending 무효화로 연결한다. 승인 만료/명시 중단은 pending을 먼저 무효화하고 정확한 thread/turn에 interrupt를 보낸다. ACK 뒤에도 완료 이벤트 timeout을 확인한다. turn ID가 아직 없으면 소유 프로세스를 정리한다. 부분 JSON이 전달된 뒤 무효화되면 연결을 닫고 UNKNOWN이며 tail을 보내지 않는다.
- `observed`는 allow한 commandExecution 승인에 대해 같은 thread/turn/itemId의 `item/started`(commandExecution)를 관측한 경우만 기록한다. 저장 중 callback 경합도 처리한다. 다른 승인 종류·거절·단순 turn/process 종료는 자동 승격하지 않는다. 이는 provider 진행 근거이며 사용자의 목표/도구 결과 성공을 보증하지 않는다.

## 실패 재현과 합성 검증

[CodexAdapterTests](../tests/PlocRuntimeTests/CodexAdapterTests.swift)는 allowlist Python 자식의 실제 stdin/manifest/효과 파일과 journal을 대조한다. 실제 계정/모델을 호출하지 않는다.

| 경계 | 확인한 결과 |
|---|---|
| 구현 전 | 새 provider 타입/선택 필드 부재의 compile RED. assertion RED와 구분 |
| turn/start 응답 전 승인 | pending이 노출되는 assertion 실패 재현 → 32개/256 KiB 이내 보류 후 정확한 응답 ID 확인 뒤 등록 → 동일 회귀 통과 |
| 명시적 failed turn | UNKNOWN/exitCode nil의 assertion 2개 실패 재현 → provider가 보고한 실패는 failed/exitCode 1로 구분; 연결 유실은 UNKNOWN 유지 |
| 승인 대기 중 출력 | journal output이 빈 assertion 실패 재현 → 종료 전 transaction event 저장 → 동일 회귀 통과 |
| 구독·세션·실제 정책 | API 인증/foreign thread/inProgress turn/readOnly downgrade/활성 MCP 모두 prompt 0 |
| 정확한 라우팅 | numeric ID 0·원본 target hash·run/session/turn 연결, foreign 출력 제외, exact command replay에 추가 frame/효과 0 |
| 승인 진행 근거 | 대응 commandExecution item/started만 observed; 단순 종료에 의한 승격 없음 |
| 저장 오류 | session 저장 UPDATE/approval INSERT trigger 오류, 미기록 prompt/승인 효과 0, 소유 process 수거·UNKNOWN |
| 중단·만료 | 정확한 turn interrupt, 승인 무효화·late write 0, 시작 중 중단 뒤 prompt 0 |
| 실제 부분 쓰기 | 200,000 byte 합성 secret 답의 앞 5 byte를 자식에서 관측한 뒤 drain, receipt UNKNOWN·완성된 답변 효과 0, reopen/query만 허용·old epoch mutation/replay 0 |
| I/O | initialize timeout·exit·8 MiB 초과 frame에 추가 prompt/retry 0, 500 token burst 보존 |
| read-only 자동 거절 | allow UI 요청 없이 command escalation decline, 종료 전 text event 보존 |

새 suite는 11개 test 함수 통과다(parameterized 입력을 별도 함수로 합산하지 않음). 최종 전체 실행 안에서 7.937초다. 마지막 failed turn 보완 전 전체 296개/125.290초는 이전 결과다. 저장 오류는 합성 SQLite trigger이며 실제 디스크 full/전원 장애 시험이 아니다. 실제 부분 쓰기 시험은 비밀 답변을 반환/로그하지 않는다.

## 최종 실행 결과

- Swift 전체 순차: **297개 집계, 295개 통과·실제 CLI 2개 skip, 실패 0, 110.154초**. 기존 M2/M3/M5/M6·CLI 실행 경계·승인 회귀를 포함한다. compiler error/warning 없음.
- Python: **120개 실행, 118개 통과·2개 skip, 실패 0, 0.794초**.
- iOS host package: **23개 통과, 실패 0, 0.005초**. 공유 DTO의 선택 필드를 포함해 새 scratch path로 다시 컴파일했다.
- iOS SDK: **exit 0**, iPhoneSimulator18.1 SDK의 `arm64-apple-ios17.0-simulator` DTO/client/SwiftUI/예제 compile/typecheck. Simulator 부팅·설치·실제 host 연결은 미실행이다.
- release 앱/helper/launcher: **exit 0**, 3.09초/8.04초/0.06초. 기존 로컬 ad-hoc/strict 서명을 검증했다. Apple 발급 인증서·서비스 등록 성공을 뜻하지 않는다.
- 문서/맥락: 7개 문서의 로컬 파일 링크 219개·code fence, 직접 변경 소스/테스트/문서 17개의 공백, ctx shell/status·`git diff --check`를 확인했다. Runtime/Protocol의 UI 직접 의존성과 helper의 AppKit/SwiftUI/SwiftTerm 직접 링크는 0이다.
- 전체 시험 뒤 해당 합성 CLI/parent fixture/spike/test 프로세스 잔존 0을 읽기 전용 확인했다. root/child/FD는 각 시험의 소유 수명 안에서 수거했다.

로그는 `/private/tmp/ploc-codex-*.log`다. 첫 sandbox 실행은 Swift cache/manifest sandbox/Observation macro 실행 권한 때문에 실패했으며, 허용된 로컬 실행 권한으로 재실행한 위 결과를 최종으로 사용했다.

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  python3 -m unittest discover -s tests -v
CLANG_MODULE_CACHE_PATH=/private/tmp/ploc-codex-ios-clang-cache \
  SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/ploc-codex-ios-module-cache \
  swift test --package-path mobile/ios --scratch-path /private/tmp/ploc-codex-ios-build \
  --cache-path /private/tmp/ploc-codex-ios-cache
bash mobile/ios/scripts/verify-ios-sdk.sh /private/tmp/ploc-codex-ios-sdk
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

## 남은 작업과 보류

1. ClaudeTerminalSession의 engine-owned PTY/live bytes/resize·lease·replay/DSR·정확한 재개·복구를 구현한다. raw PTY를 구조화 승인으로 표시하지 않는다.
2. A3는 기존 AgentWorkspaceModel/ParallelWorkspaceModel의 실행·저장·승인 정본을 엔진으로 옮기고 UI projection·legacy import/hash manifest/단일 writer/rollback을 연결한다. 현재 앱은 기존 CodexSession/RPC/SwiftTerm 경로를 쓴다. 합성 opt-in 검증부터 하고 개인 저장소를 자동 전환하지 않는다.
3. source DB/legacy JSON·기존 미커밋 변경과 기존 서비스 gate를 보존한다. 실제 모델/CLI/API fallback·개인 원문/DB/credential·인증서/키체인/계정/보안 설정·register/unregister/spike 실기·relay/요금/공개 listener·commit/push/PR은 보류한다. 잠금·잠자기·완전 종료 후 유지도 이번 합성 결과로 보장하지 않는다.
