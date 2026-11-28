# M7-R1 G0 — 무모델 실행 기반

## 2026-11-01 등록 launcher 준비 실패 후속

`RegisteredManifestTests.registeredGateTimeoutAndClosedGateHaveNoEffect`의 **시험 관측 순서만 수정**했다. 제품의 `OwnedProcess`/C launcher와 50ms gate·3초 READY poll·2초 종료 대기·exit124/125·manifest/UID/path/inode/FD5·소유 자식/FD 방어는 유지한다. 아래 G0 구현 상태는 2026-10-22 당시 이력이다.

### 원인 근거와 수정

- 착수 단독은 **1 PASS·0.099초**였다. 임시 단계 계측의 기본 동시553개에서도 대상은 **0.918초 PASS**였다. 직전 채팅의 자연 실패 순간에는 상세 계측이 없었으므로 당시 syscall 결과까지 소급해 확정하지 않는다.
- 실제 C spawn/launcher로 **50ms timeout 종료를 `waitid(WEXITED | WNOWAIT)`로 먼저 관측**하면 READY `R`은 pipe에 남아 있지만 `getpgid`/`proc_pidinfo`는 `ESRCH`로 정체성을 반환하지 않았다. waitid와 waitpid 모두 **exit124**, marker0이었다. 종료한 자식은 아직 수거하지 않아 PID 재사용도 없다.
- 같은 관측 순서를 임시로 `prepareRegistered`의 spawn 직후에 넣은 원본 시험은 **1 test/1 issue RED·0.064초**였다. `poll=1`, `revents=17`, `read=1`, `byte=82`, `getpgid=-1/ESRCH`, identity 없음, waitid `CLD_EXITED/124`에서 기존 readiness 오류가 발생했다. 이는 EOF·READY 누락·poll EINTR·manifest 거절이 아니라 **gate가 끝난 뒤 살아 있는 identity를 기대하는 시험 전제**의 결정적 재현이다. 임시 대기와 trace는 제거했다.
- timeout 검사는 실제 등록 manifest를 FD5로 전달하는 `ploc_spawn_registered` 경계에서 수행한다. 2초 안에 실제 종료를 관측한 뒤 남아 있는 READY·소멸한 identity·늦은 GO의 `EPIPE`·정확한124·1회 수거/이후 `ECHILD`·marker0을 검사한다. 대기 polling은 기존 collect와 같은10ms이며 통과를 위한 지연/timeout 연장이 아니다.
- 기본 gate의 준비→`abandonGate`→collect exit125는 기존 `OwnedProcess.prepareRegistered` 경로를 유지하고 FD0 검사/실패 시 정리를 추가했다. 정상 등록 GO·실행 파일 교체·잘못된 manifest10조건·FD5 없는 환경 플래그 거절은 기존 관련 시험으로 함께 검증한다. raw timeout 시험도 실패/취소 시 **자기 소유의 미수거 자식만** 종료·수거하고 모든 descriptor를 닫는다.

### 회귀 검증

| 검증 | 실제 결과 |
|---|---|
| 원본 + 종료 선관측 | readiness 오류1 issue RED·0.064초 |
| 수정 + 등록/manifest 관련6개 | PASS·0.171초 |
| timeout 반환124→125 임시 변이 | waitid/waitpid 기대2 issues RED·0.313초 |
| READY `R`→`X` 임시 변이 | READY byte/기본 준비2 issues RED·0.317초 |
| 모든 제품 변이 원복 뒤 관련48개 | PASS·3.544초; 등록·bootstrap·승인/receipt·in-process 수명 포함 |
| 최종 기본 동시553개 | **549 PASS·실제CLI2 SKIP·별도2시험2 issues·97.689초·exit1**; 대상 launcher0.374초 PASS |
| 남은2개 축소 실행 | 2 PASS·2.422초; 전체 동시 통과를 대신하지 않음 |

전체 동시의 남은 실패는 `approvalCommitsStayResponsiveDuringOneFourEightProducerBursts`의 p99 **276.333ms > 기존250ms**(4/8 생산자는188.297/45.166ms)와 `syntheticProcessesReceiveIdenticalPromptButSeparateFixtureCwdsAndNoAmbientSecrets`의 비교 상태 대기다. 같은2개 축소 실행은 p99 **38.609/31.407/29.499ms**, 비교2.415초 PASS다(`separate-failures.log`). 원인은 이번 범위에서 조사/수정하지 않았으며 launcher와 합치지 않는다.

수정 전 임시 계측 기본 동시는545 PASS·실제CLI2 SKIP·6시험8 issues·97.739초였다. burst3 issues, 비교4시험4 issues, 전역 FD1 issue가 있었고 대상 launcher는 PASS였다. 이때와 최종 실행의 실패 수 차이를 해결 건수로 해석하지 않는다. 기존 승인 출력·burst·handoff 등의 구현은 보존하며 이번 비재현만으로 모든 동시 실패가 해결됐다고 하지 않는다.

명령은 기존 pinned `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`의 `test --filter registeredGateTimeoutAndClosedGateHaveNoEffect`, `test --filter 'RegisteredManifestTests|RegisteredProcessTests|RuntimeBootstrapTests|RuntimeApprovalTests|InProcessRuntimeTests'`, 기본 `test`다. 남은2개는 `test --filter 'approvalCommitsStayResponsiveDuringOneFourEightProducerBursts|syntheticProcessesReceiveIdenticalPromptButSeparateFixtureCwdsAndNoAmbientSecrets'`로 확인했다. wrapper는 live opt-in을 끄고 기존 cache를 사용한다. 로그 접두사는 `/tmp/ploc-launcher-ready-`이며 `alone.log`, `trace-parallel.log`, `probe.log`, `order-red.log`, `focused.log`, `exit-mutation.log`, `byte-mutation.log`, `related.log`, `parallel.log`, `separate-failures.log`를 구분한다. `probe.c`/실행 파일은 `/tmp`에만 있다.

제품·의존성·build/CI·public API/DB 변경0이며 이번 최종 시험 변경에 release/Python/모바일/수동 UI는 재실행하지 않는다. 필요 시 `bash scripts/build-macos.sh`, `python3 -m unittest discover -s tests -v`를 사용한다. 실제 CLI/auth/모델·개인 자료·USB/G6·계정/OS/외부 서비스/비용·Git 게시 보류는 유지한다.

최종 보호 검사는 착수401개 중 의도한5개 변경·396개 동일·삭제0·범위 밖 변경0이다. ctx 문법/status·diff 공백·로컬 문서 링크365개·잔존 합성 프로세스0을 확인했다. `/tmp/ploc-launcher-ready-final-hashes.json`401개와 `final-status.txt`에 후속 기준을 저장했다.

## 2026-10-22 G0 구현 기록

검증일: 2026-10-22 KST. [실행 계획 Task 0](m7-r1-implementation-plan.md#4-task-0--로컬-실행-기반-최소-검증-g0)의 구현 기록이다.
G0는 앱 실행을 서비스로 전환하지 않는다. 기존 M1~M6 앱 경로·개인 JSON/SQLite와 미커밋 변경을 유지했다.

## 구현한 경계

| 위치 | 동작 |
|---|---|
| `Sources/PlocRuntimeProtocol/` | Codable/Sendable 계약, RuntimeHost, Data envelope 기반 XPC client/session. v1·1 MiB 상한·handshake 선행 검사 |
| `Sources/PlocRuntime/RuntimeCoordinator.swift` | 기존 canonical WorkspaceLease로 root 단일 writer 확보. health는 `bootstrapOnly`이며 실행 가능 상태가 아님 |
| `Sources/PlocRuntime/RuntimeXPCListener.swift` | 같은 PID에서만 접수하는 익명 listener. UID/서명 판정은 주입 거절 경로만 검증 |
| `Sources/PlocRuntime/OwnedProcess.swift` | 임시 합성 root/명시 allowlist, PID·PGID·커널 시작 시각·UID·boot ID, readiness/GO와 descriptor/종료 수거 |
| `Sources/PlocProcessSupport/`, `Sources/PlocPTYLauncher/` | `posix_spawn`의 FD 준비와 단일 thread C launcher의 `setsid`·PTY 제어·GO gate·`execve` |
| `Sources/PlocRuntimeService/main.swift` | 임시 root를 명시한 `--health`/`--handshake` 진단. 일반 기동은 `notReady`/exit 78 |
| `tests/PlocRuntimeTests/`, `tests/fixtures/runtime-parent/` | 합성 회귀 테스트와 GO 전 실제 부모 crash 전용 helper |
| `Package.swift`, `scripts/build-macos.sh` | runtime/launcher target 추가, 앱의 `Contents/Helpers`에 두 바이너리를 넣고 각각 서명 후 앱 서명. 등록 동작 없음 |

실행·snapshot은 `notReady`, receipt/event/terminal은 `unsupported`다. journal이 없으므로 schema major는 `nil`, capability는 `health`만 반환한다. 성공 receipt·빈 성공 snapshot을 만들지 않는다.
향후 durable command scope/receipt 내용은 G1/G2에서 확장한다. G0의 command 종류 예약을 완성된 승인/세대 계약으로 해석하지 않는다.

XPC는 하나의 `request(Data, reply)`에서 열거된 operation으로 분기한다. 같은 `RuntimeHost`를 직접 또는 XPC client로 호출한다.
listener는 서비스 target이 아닌 runtime library에 있어 같은 프로세스 테스트가 재사용한다. endpoint는 객체로만 넘긴다.
이 listener의 PID 제한은 주입 정책으로 해제할 수 없다. 실제 서로 다른 프로세스의 코드 서명 요구·named Mach service는 G0.5에서 별도로 구현/검증한다.

launcher는 stdio/PTY 모두 자신을 session/group leader로 만든 뒤 readiness를 보낸다. 부모의 GO 없이는 exec하지 않으며 EOF는 125, gate timeout은 124, exec 실패는 127로 구분한다.
GO 전달 실패는 자동 재시도하지 않는다. 테스트 모드·합성 root·허용 실행 파일을 자식 환경에 명시하며, 설치된 CLI 탐색이나 실제 CLI fallback은 없다.
기존 `CommandExecutionPolicy`를 변경하지 않았다. 출력은 스트림별 1 MiB로 제한하며 초과 여부를 표시한다. 제품 output journal/PTY 재생·승인 기능은 아직 없다.

## 실제 검증

명령은 저장소 루트에서 실행한다. 합성 프로세스 테스트는 전체 suite에서도 순차 실행했다.

```sh
env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all swift test --no-parallel
swift test --filter RuntimeBootstrapTests
swift build --product PlocRuntimeService
otool -L .build/debug/PlocRuntimeService
env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all bash scripts/build-macos.sh
bash -n scripts/build-macos.sh scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

- 구현 전 baseline: **227 tests passed**, 실제 구독 CLI 테스트 2개 skip. 최초 sandbox 실행은 Swift 홈 모듈 캐시 쓰기 거절로 실패했으며, 승인된 실행 권한으로 재실행했다.
- 구현 전 새 filter: runtime target 소스가 없어 build 실패. 이는 assertion 실패나 0개 테스트 통과가 아니다.
- 첫 구현 실행: 11개 테스트 중 경로 관련 7 issues. XCTest 실행 경로를 제품 경로로 오인한 fixture와 `/var`·`/private/var` 정규화 불일치가 원인이었다. 테스트 번들 위치와 기존 `RuntimePath.canonical`로 수정했다.
- 최신 집중 검증: **15 tests passed** (1.285초). 최종 순차 전체: **242 tests passed** (97.918초), 실제 구독 CLI 테스트 2개 skip. 과거 222개 결과를 재사용하지 않았다.
- 서비스 단독 debug build 및 release 앱 build: 종료 코드 0. 두 helper와 앱 각각 `codesign --verify --strict` 통과. 서비스 debug/release `otool -L`에 AppKit·SwiftUI·SwiftTerm 직접 의존성 없음. launcher는 libSystem만 링크한다.
- `bash -n scripts/build-macos.sh scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check` 통과. 새 의존성/CI 변경·서비스 등록 없음.
- C 두 파일의 `clang -Wall -Wextra -Werror -fsyntax-only` 통과. 변경 문서 9개/로컬 링크 195개·fence 검사 오류 0. 최종 이름 기준 launcher/부모 fixture/service 잔존 프로세스 각각 0.
  프로세스 목록 읽기는 최초 sandbox에서 차단됐으며 읽기 전용 승인 실행으로 확인했다. 개별 테스트의 PID/FD 단언과 별도로 기록한다.

| 검사 | 집중 검증 관측 |
|---|---|
| 주입 UID/서명 거절 | 거절 listener의 접수 0; 허용 peer의 익명 XPC handshake/health 왕복 |
| protocol·payload | major 불일치·잘못된 JSON·1 MiB 초과·handshake 이전 요청 거절. 정확히 1 MiB의 잘못된 JSON은 크기 거절 대신 malformed |
| 미구현 기능 | 직접 host와 XPC 모두 notReady/unsupported, mutation 성공 0 |
| 단일 writer | 같은 프로세스의 두 번째 coordinator와 다른 프로세스의 helper 진단 거절; owner 해제 후 재확보 |
| GO 순서 | stdio/PTY readiness에서 전용 PGID·시작 시각 확인; GO 전 marker 0, GO 후 1 |
| 미exec 종료 | gate EOF/timeout, stdio/PTY 부모 SIGKILL 후 marker 0·launcher PID 소멸 |
| transport | stdio `/usr/bin/true` exit 0, PTY 입력/응답 echo |
| 실패/FD | 중복 GO·GO 전 입력 차단, exec 실패/실행 timeout 수거, 무관 FD 상속 차단, 반복 실행·spawn 실패 후 실제 OS FD 수 증가 0 |

개별 테스트의 descriptor 수와 PID 소멸을 검사한다. 다른 애플리케이션의 프로세스를 검색해 종료하지 않는다.
서비스 crash 후 GO를 이미 통과한 도구가 daemonize하거나 그룹을 벗어나는 경우는 이 검사로 보장하지 않는다. 그런 복구/quarantine은 G2다.

## 미실행과 다음 단계

아래는 G0 종료 당시 이력이다. 2026-10-22 후속 승인으로 [G0.5 시험](m7-r1-g05-validation.md)을 수행했다. 서명/환경 하위 검증과 drain 실패·OS 기동 차단을 분리했으며 시험 등록은 해제했다. G0.5 전체 gate는 미통과다.

G0.5 등록/BTM·프로세스 간 실제 서명·launchd 환경·G1 이후 journal/legacy 이전·실제 모델/구독 호출·Mac 잠금/모바일·앱 UI 전환은 미실행이다.
Python 코드는 이번에 바꾸지 않아 Python suite는 재실행하지 않았다. 필요 시 `python3 -m unittest discover -s tests -v`로 확인한다.
Claude 수정본 재검토도 하지 않았다. 이번 로컬 코드/합성 검증을 Claude 최종 승인이나 R1 전체 완료로 표현하지 않는다.

G0.5 실행 제안은 다음 범위로 제한하며 **별도 설치 승인 전에는 실행하지 않는다**. 아래 harness/plist는 아직 만들지 않았다.

- 전용 번들 `.build/PlocRuntimeSpike.app`, label `dev.nemory.ploc-desktop.runtime-spike`, 매회 새 `/private/tmp/ploc-runtime-spike-<UUID>`만 사용한다.
- 번들의 `Contents/Library/LaunchAgents/dev.nemory.ploc-desktop.runtime-spike.plist`를 `SMAppService.agent(plistName:)`로 등록한다. 합성 helper는 `/usr/bin/true`만 실행한다.
- OS 허용은 사용자가 직접 선택한다. named XPC 양방향 requirement, 다른 cdhash/identifier 거절, 재빌드 후 연결 거절, 명시 환경/도구 탐색을 확인한다.
- 시험 종료 시 신규 접수 중단 → 소유 합성 child 수거 → 해당 `SMAppService`의 `unregister()` → 상태/label/소유 PID 소멸 확인 → 해당 시험의 임시 root/번들만 정리한다. 해제 실패는 잔존 상태로 보고하며 다른 label을 건드리지 않는다.
- G0.5 통과 여부를 기록하기 전 G1~G4의 대규모 이전을 시작하지 않는다. 별도 승인에는 이 등록·OS 허용·해제 범위만 포함하고 실제 CLI 모델 호출은 포함하지 않는다.
