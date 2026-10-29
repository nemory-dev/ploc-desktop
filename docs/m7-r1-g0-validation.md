# M7-R1 G0 — 무모델 실행 기반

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
