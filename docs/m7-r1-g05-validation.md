# M7-R1 G0.5 — 합성 등록·서명·환경 검증

## 2026-10-24 P2 재검토와 다음 작업 — 새 checkout·삭제 소유권 보완

최신 직접 요청의 P2 F3~F7 재검토에서 **추가 P2 2건을 합성 환경으로 재현**했다. 검토 결과를 먼저 알린 뒤 ‘다음 작업’으로 기존 P2 범위의 고정 회귀와 최소 수정을 진행했다. 새 worktree/병렬 agent/외부 AI 리뷰는 사용하지 않았고 같은 checkout의 기존 변경을 보존했다. **인증서 준비·실제 서비스 등록/해제·G1 이후는 계속 보류하며 G0.5 live gate는 미통과**다.

### 발견과 수정

1. **P2 · 새 checkout의 prepare 사전 검사 차단 (신뢰도 10/10).** [harness_lock](../tools/runtime_spike.py)의 `os.open`은 `.build` 부모가 이미 있어야 했다. [shell prepare](../scripts/validate-runtime-local.sh)는 디렉터리 생성/Swift 빌드보다 먼저 Python preflight를 호출하므로 새 checkout에서 `ENOENT`로 실패했다. 새 임시 `.build` 경로와 서명 조회 mock으로 실제 `execute → main → preflight` 진입 실패를 재현했다. 이제 부모를 0700으로 생성하고 기존 directory identity/UID/권한·symlink 검사를 통과한 뒤 lock을 연다. 기존 디렉터리 권한을 바꾸거나 서명 요구를 완화하지 않는다.
2. **P2 · 체크포인트 전 교체 디렉터리를 삭제 대상으로 수용 (신뢰도 10/10).** [persist_removal_manifest](../tools/runtime_spike.py)는 unregister/잔존 검사 뒤 device/inode를 처음 읽었다. 처음 검증한 root/bundle/build가 그 사이 같은 설정의 다른 디렉터리로 교체되면 새 inode가 체크포인트에 들어가 삭제됐다. 합성 잔존 검사 직후 각 경로를 이동·복사하고 marker를 넣는 세 조합에서 재현했다. 이제 서비스 호출 전 식별값을 보존하고 체크포인트 직전 다시 비교한다. 변경되면 체크포인트/파일 삭제를 거절한다. 초기 식별 조회 오류는 수집하되 정확한 전용 unregister 시도는 이어가고 파일은 보존한다.

수정 파일은 [Python harness](../tools/runtime_spike.py)와 [고정 회귀](../tests/test_runtime_spike.py)다. Swift fixture·제품 RuntimeHost/IPC·schema·build/CI·shell 스크립트는 이번에 변경하지 않았다. root/bundle/build 교체, symlink/다른 사용자 쓰기 가능 lock 부모, 초기 build 소유권 오류, 기존 정상/부분 삭제 재시도를 함께 검사한다. 전체 동일 사용자 악의적 경합·전원 장애에 대한 보안/내구성 증명은 아니며 디렉터리를 자동 강제 삭제하지 않는다.

### 이번 실제 검증

| 검사 | 결과 |
|---|---|
| 수정 전 기존 Python 전체 | 116개 실행, 114개 통과/2개 skip, 0.778초. 기존 테스트에 두 조건이 빠져 있었다 |
| 별도 합성 재현 | 수정 전 2개 모두 기대 동작 단언 실패 → 수정 후 2개 통과(0.007초). 실제 서비스/서명 명령은 0회 |
| 고정 회귀 추가 후, 수정 전 | harness 51개 실행에서 failure 6개: 새 checkout 1 + lock 부모 2 + 경로 교체 3. error 0 |
| lock 수정 직후 | evidence 집중 11개 통과, 0.012초 |
| 두 수정 직후 | harness 51개 통과, 0.316초. 이후 초기 build 소유권 오류 검사를 추가했다 |
| 최종 Python 전체 | **120개 실행, 118개 통과/2개 skip, failure/error 0, 0.813초**. harness 52개 포함 |
| Swift 집중 | **19개 통과, 실패 0, 2.055초**. RuntimeBootstrapTests와 실제 익명 RuntimeSpikeDrainTests(3개 함수/6개 입력 조합), drain suite 0.287초 |
| 문서/정적 검사 | shell 구문 3개·Python AST 2개·context status·문서 5개/로컬 링크 151개/코드 fence·diff/직접 변경 파일 공백 검사 통과 |
| 전용 artifact 확인 | spike 번들·비교 build·removal manifest 부재. 합성 child/FD 수거는 테스트 단언으로 확인했으며 이번에 실제 OS 등록/프로세스 전수 조회를 수행한 것은 아님 |

Swift 첫 시도는 sandbox의 사용자 compiler cache 쓰기 제한으로 시작되지 않았다. 필요한 로컬 빌드 권한으로 재실행한 결과가 위 19개다. 이번 수정은 Python/문서에 한정하므로 전체 Swift/release 빌드는 반복하지 않았으며, 앞선 250개 통과/2개 skip·release/서명 결과는 이전 작업의 검증으로 구분한다.

```sh
env -u PLOC_RUN_INTEGRATION -u PLOC_M1_LIVE -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  python3 -m unittest discover -s tests -v
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel --filter 'RuntimeSpikeDrainTests|RuntimeBootstrapTests'
```

`process_guard`·합성 launcher/true allowlist·named requirement/UID는 유지했다. OS command·서비스 호출·identity 조회는 mock이며 실제 파일 동작은 새 소유 임시 디렉터리뿐이다. 실제 spike prepare/run/cleanup CLI·인증서/키체인/보안 설정·실제 CLI/모델·개인 DB·commit/push/PR은 실행하지 않았다. 비공유 재현/실행 로그는 `/private/tmp/ploc-g05-p2-rereview-*`다.

### 모바일 연결 상태와 다음 gate

| 단계 | 현재 코드 기준 상태 | 다음 완료 조건 |
|---|---|---|
| R1 Mac 실행 서비스 | G0 bootstrap·XPC·합성 프로세스 기반과 G0.5 시험 harness만 구현. RuntimeCoordinator의 execute/snapshot은 notReady, receipt/events/terminal은 unsupported. 데스크톱의 Codex/Claude 실행은 아직 앱이 소유 | 사용자 인증서 준비 재개 후 G0.5 실제 등록/재등록·양방향 인증·ACK·해제, 이어 G1 저장/receipt → G2 승인/복구 → CLI/앱 이전 |
| R2 중계·페어링 | 설계만 있으며 기기 grant·암호화 중계 구현 없음 | R1 선행 gate 및 별도 구현 지시, 키 보관/회수·중계/운영 계약 확정 |
| R3 모바일 작업 UI | 새 작업·명령/출력·승인·재접속 UI 미구현 | R2 뒤 모바일 전체 흐름 구현/실기 |

근거: [현재 RuntimeCoordinator](../Sources/PlocRuntime/RuntimeCoordinator.swift), [서비스 진입점](../Sources/PlocRuntimeService/main.swift), [R1 계획](m7-r1-implementation-plan.md), [모바일 설계](remote-access-design.md). R0의 모바일 실기는 기존 Orca transport의 비교 검증이며 Ploc 자체 모바일 연결 성공이 아니다. 다음 실제 의존 단계는 기존 보류 재개와 identity 준비가 필요하며 일반적인 ‘다음 작업’ 지시로 해제하지 않았다.

## 2026-10-24 P2 후속 — cleanup 단계·helper lifetime·증거/삭제 복구·응답 검증

최신 요청의 **무등록 감사 F3~F7을 수정하고 고정 회귀로 검증**했다. 이번 작업은 같은 checkout에서 순차 수행했으며 기존 미커밋 변경과 독립 감사 보고서를 보존했다. **인증서 준비·실제 register/unregister·LaunchAgent ACK·G1은 계속 보류하며 G0.5 live gate는 미통과**다. 아래 P1 절의 ‘남은 범위’는 그 작업 당시 상태다.

### 원인과 수정

- **F3:** cleanup의 status/service evidence/기록 실패·KeyboardInterrupt가 해제를 건너뛰었다. 전용 bundle 식별자·정확한 label/plist·root UUID·소유 UID·권한·symlink 경계를 확인한 뒤 상태 관측 → 현재 helper drain → unregister → 잔존 확인 → 근거 보존 → 파일 제거를 분리했다. 각 단계의 오류와 취소를 모으므로 관측/기록 실패에도 해제를 시도하며 성공으로 숨기지 않는다. 실제 상태 응답과 저장 오류를 분리해 `requiresApproval`은 기록 실패 때도 보존한다. 해제·잔존·근거/체크포인트 저장이 확인되지 않으면 파일은 보존한다. 손상된 전체 report로 독립 cleanup에 진입해도 기존 ACK를 비우고 소유권 확인부터 다시 수행한다.
- **F4:** root 단위 `any` 비교를 제거했다. 시험 fixture의 `SpikeState`마다 UUID `helperLifetime`을 만들고 named `service-start`, 실제 XPC handshake/drain 응답, controller-ready에 연결한다. 최신 service-start 이후의 성공 drain과 같은 root/lifetime의 최신 client receipt가 함께 있어야 재사용한다. 새 시도/실패는 이전 receipt를 무효화한다. ACK 수신 후 lifetime을 다시 확인하며 다른 root·이전 helper·늦은 ACK·재기동을 성공으로 합치지 않는다. 제품 RuntimeHost/G1 계약은 바꾸지 않았다.
- **F5:** evidence는 schema/일반 파일·소유권·symlink 검사를 거쳐 기존 이력을 유지한다. 0600 임시 파일 → flush/fsync → atomic replace로 저장하며 직렬화/저장/rename 실패 때 원본을 보존한다. 임시 파일 수거까지 실패하면 두 오류를 함께 반환한다. 손상 원문은 덮어쓰지 않고 별도 0600 `*.failure-*.json`에 실패 원인 트리를 저장한다. 이것도 실패하면 stderr에 명시한다. Python CLI는 같은 evidence lock을 잡은 한 실행만 허용한다.
- **F6:** 등록/프로세스 소멸과 evidence 보존 뒤 `.build/runtime-spike-cleanup.json`에 제거 대상의 정확한 경로·UID·device/inode·관찰 PID·이전 오류를 atomic 저장한다. 삭제 일부가 실패하면 다음 cleanup은 이 체크포인트로 **서비스 명령 없이** 파일 제거만 재개한다. 모든 남은 디렉터리와 삭제 직전 식별 정보를 확인하며 label/PID/번들 프로세스 잔존을 다시 읽기 전용 검사한다. root/config가 없어도 재개 가능하지만 교체된 디렉터리·symlink·손상 manifest는 거절한다. 체크포인트가 남으면 새 prepare/run을 차단한다. shell 변경은 이 준비 전 차단과 도움말에 한정하며 빌드 설정은 그대로다.
- **F7:** 응답 object, 실제 Bool `ok`, 요청별 operation/detail, PID/UID/child 시작 시각, 도구 Bool, lifetime을 검증한다. probe→handshake 매핑을 명시하며 controller-ready PID는 실제 소유 Popen PID와 비교한다. controller 출력은 같은 lifetime의 hold→drain 두 응답이어야 한다. `ok=true`와 nonzero exit는 `check=False`에서도 실패다. register 실패 후 확인된 사용자 승인 대기는 기존대로 보존한다.

### 실패 회귀와 실제 검증

| 단계 | 수정 전 실패 | 수정 후 |
|---|---|---|
| F3 | 5개 시험에서 failure 6개: 관측/취소/기록 오류 후 unregister 누락, 승인 대기 제거 | 당시 harness 집중 22개 통과 |
| F4 | 8개 시험에서 failure 4·error 2: 이전 ACK 재사용·늦은 ACK 허용·재시도 미분리 | 당시 Python 집중 25개 통과, 실제 익명 XPC 3개 통과 |
| F5 | 6개 시험에서 failure 6·error 3: 손상/기존 이력 덮어쓰기·atomic/잠금/구조화 오류 미지원 | 당시 집중 31개 통과 |
| F6 | 3개 시험에서 failure 2·error 2: root/config 삭제 뒤 재시도 차단·label 미검증 | 당시 집중 34개 통과 |
| F7 | 5개 시험에서 failure 17·error 5: 잘못된 schema·exit 불일치 허용 | 당시 집중 39개 통과 |
| 추가 조합 | 손상 report의 cleanup 차단·잔존 검사 중 디렉터리 교체·임시 파일 수거의 오류 가림·evidence symlink·체크포인트 후 새 실행·승인 대기 종료 코드 누락을 각각 실패 재현 | 아래 최신 전체에 포함 |
| 최신 Python 전체 | `python3 -m unittest discover -s tests -v` | **116개 실행, 114개 통과·2개 skip, failure/error 0, 0.723초**. harness 48개(기존 17+이번 31) |
| 최신 Swift 전체 순차 | `swift test --no-parallel` | **252개 집계, 250개 통과·2개 skip, 실패 0, 141.518초**, 컴파일 error/warning 0 |
| 실제 익명 XPC | 위 Swift 전체에 포함 | 정상/실패/timeout·취소·단절 3개 시험 함수 통과(6개 입력 조합), suite 0.280초. handshake와 drain의 lifetime 일치 추가 확인 |

Swift 최초 sandbox 시도는 사용자 compiler cache 쓰기 제한으로 실패했다. 필요한 로컬 권한으로 다시 실행해 새 lifetime 필드가 없다는 컴파일 실패를 확인한 뒤 수정했다. 이 환경 실패와 기능 회귀를 구분한다. 실제 XPC는 같은 테스트 프로세스의 익명 endpoint이며 별도 프로세스 named 서비스 인증/ACK 성공을 뜻하지 않는다.

최종 추가 확인:

- release fixture: `swift build -c release --product PlocRuntimeSpike` exit 0, 5.73초.
- release 앱/helper: 기존 `scripts/build-macos.sh` exit 0. 앱·서비스·launcher 빌드와 strict 서명 검사 통과. 기존 로컬 ad-hoc 번들 빌드이며 Apple identity 검증이나 서비스 등록 성공을 뜻하지 않는다.
- shell 구문 3개, Python AST 2개, context status, 변경 문서 4개/내부 파일 링크 125개/코드 fence, `git diff --check` 통과.
- 읽기 전용 `launchctl print`는 정확한 전용 label 부재를 반환했다. `ps`는 sandbox 조회가 차단돼 읽기 전용 권한으로 다시 확인했으며 runtime/fixture 이름 일치 0개였다. 전용 spike 번들·비교 빌드·removal checkpoint와 이번 합성 root/evidence/artifact 임시 디렉터리 잔존 0개를 확인했다. 일반 Python 프로세스 전체를 이름으로 추적한 것은 아니며 합성 child PID/FD 수거는 고정 테스트의 직접 단언으로 확인했다.

### 검증 명령과 실행 경계

```sh
env -u PLOC_RUN_INTEGRATION -u PLOC_M1_LIVE -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  python3 -m unittest discover -s tests -v
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel
swift build -c release --product PlocRuntimeSpike
env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all bash scripts/build-macos.sh
```

- 수정: [harness](../tools/runtime_spike.py), [Python 회귀](../tests/test_runtime_spike.py), [Swift fixture](../tests/fixtures/runtime/spike/SpikeMain.swift), [익명 drain 시험](../tests/PlocRuntimeTests/RuntimeSpikeDrainTests.swift), [준비 guard/도움말](../scripts/validate-runtime-local.sh), 이 기록과 기존 context 문서.
- Python의 SMAppService/launchctl/ps 관측·helper 재기동은 전부 mock/합성 이벤트다. 실제 파일 시험은 새 0700 UUID 임시 디렉터리만 만들고 수거했다. 기존 `process_guard`와 합성 Python child의 정확한 allowlist를 유지한다. Swift named 양방향 requirement/UID, launcher/true allowlist와 늦은 ACK/소유 child·FD 수거 검사를 유지했다.
- 원본 손상/권한 때문에 evidence·체크포인트를 보존할 수 없거나 잔존/소유권이 불확실하면 파일 제거는 미완료로 남긴다. PID 숫자만 관찰하는 잔존 검사는 재사용 PID도 보수적으로 차단할 수 있으며 그 PID에 종료 signal을 보내지 않는다. 디렉터리 교체 검사와 atomic replace는 동일 사용자 악의적 경합이나 전원 장애에 대한 보안/내구성 증명을 뜻하지 않는다.
- `requiresApproval`은 독립 cleanup에서도 보존하고 대기 종료 코드 3을 반환한다. run 종료 시 새로 관찰한 대기도 3으로 전달하며 완료 코드 0으로 합치지 않는다. 사용자 결정 없이 해제하지 않는다. 과거 helper 기록에 lifetime이 없으면 현재 ACK로 인정하지 않는다. CLI lock은 Python harness 실행 범위이며 별도 외부 명령 전체를 직렬화하지 않는다.
- 실제 서비스 등록/해제, 인증서/키체인/신뢰/OS 보안 설정, spike prepare/run/cleanup CLI, 실제 Codex/Claude/모델, 개인 DB/원문 전환, G1, commit/push/PR은 실행하지 않았다. 다음 live 검증은 사용자 재개 요청과 유효 identity 준비 이후다.

로컬 비공유 로그는 `/private/tmp/ploc-g05-p2-*.log`에 있다. 이번 실패/통과 수는 과거 감사의 관찰 50건이나 P1 결과와 합산하지 않는다.

## 2026-10-24 구현 후속 — controller 수거·등록 오류 cleanup·익명 drain

최신 사용자 요청으로 무등록 감사의 **F1/F2 두 P1을 수정하고 실제 익명 XPC drain 시험을 추가**했다. 아래 이전 감사/정리의 ‘미구현’은 당시 상태다. **인증서 준비·실제 서비스 등록/재등록·LaunchAgent drain ACK·G1은 계속 보류하며 G0.5 live gate는 미통과**다.

### 변경과 원인

- Python controller는 원래 timeout/중단 시 `communicate()` 예외를 전파하면서 종료·수거 경로를 건너뛰었다. `owned_controller`가 생성 직후부터 소유권을 갖고, 실패 때 TERM → bounded communicate → 필요 시 KILL/재수거 → pipe close를 수행하도록 했다. 이미 종료된 PID는 다시 signal하지 않고, 종료와 signal 사이의 자연 종료도 처리한다. 수거 실패를 성공으로 숨기지 않는다.
- ready 응답은 총 deadline·64 KiB 상한이 있는 byte 읽기로 바꿨다. `select` 뒤 무기한 `readline` 대기와 준비 실패 뒤 무조건 GO 파일을 생성하던 경로를 제거했다. 정상 준비 및 재빌드 거절 검사가 끝난 뒤에만 controller를 hold/drain 단계로 보낸다.
- 등록 요청이 `try/finally` 밖에 있어 응답 손상/유실·timeout·취소가 cleanup을 건너뛰었다. 등록 요청 **직전**부터 정리 책임을 표시하고 성공/실패에 공통 finalizer를 적용했다. 실제 등록은 전부 mock으로만 검사했다.
- 응답 유실 후 `requiresApproval`이 확인되면 사용자 대기를 보존한다. 후속 상태 조회도 실패하면 cleanup을 시도하고 관측 오류를 보존한다. 본 작업과 cleanup이 모두 실패하면 두 오류를 `BaseExceptionGroup`으로 유지하고 최상위 실패 문구에도 원인을 남긴다. preflight 실패·기존 다른 label의 거절은 새 정리 책임을 만들지 않는다.
- `SpikeServer`/`SpikeClient`에 내부 listener/connection 주입 지점, `SpikeState`에 drain 직전 대기/오류와 evidence sink를 넣었다. named 기본 생성자는 기존 bundle 경계·static 서명 pin을 검증하고 양방향 requirement와 UID 검사를 그대로 설정한다. 실행 환경변수로 인증을 끄는 기능은 없다.
- 실제 익명 endpoint에서도 같은 fixture drain/export 코드를 사용한다. 신규 접수 중단 → 소유 child close/FD 수거 → 기존 연결의 ACK 수신 → 후속/중복 요청 거절을 검사한다. client의 timeout·취소·연결 종료와 늦은 reply를 한 번만 완료하도록 continuation을 보호하고, 취소는 `CancellationError`로 반환한다.
- test target에 `PlocRuntimeSpike` executable module 의존성 하나를 추가했다. 기존 제품 RuntimeHost/IPC·저장 schema·실행 경로는 바꾸지 않았다. 새 라이브러리는 없다.

### 수정 파일과 시험 경계

- [Python harness](../tools/runtime_spike.py), [고정 Python 회귀](../tests/test_runtime_spike.py).
- [G0.5 Swift fixture](../tests/fixtures/runtime/spike/SpikeMain.swift), [익명 drain 시험](../tests/PlocRuntimeTests/RuntimeSpikeDrainTests.swift), 공통 `RuntimeFixture`의 test 내부 재사용을 위한 [기존 시험 파일](../tests/PlocRuntimeTests/RuntimeBootstrapTests.swift), [test 의존성](../Package.swift).
- Python의 register/status/cleanup은 mock 호출이다. `tests/process_guard.py`는 계속 실제 CLI/OS 명령을 차단하며 합성 Python controller의 정확한 명령만 시험 범위에서 허용한다. 줄바꿈 없는 partial ready, EOF/손상 응답, GO 파일 오류 후 실제 소유 controller PID 소멸과 pipe close도 검사했다.
- 익명 XPC는 같은 테스트 프로세스에서 실제 통신하고 `/usr/bin/true` 직전의 실제 launcher를 준비·수거한다. launcher/true allowlist와 새 0700 임시 root를 유지하며 true에 GO를 보내지 않는다. 테스트 프로세스 자체의 서명 requirement를 양쪽에 설정한다. 프로세스 간 OS 서명 enforcement를 검증한 것으로 보지 않는다.
- 익명 시험은 정상 ACK, drain 직전 주입 오류(실제 close 실패와 구분), evidence 저장 실패, timeout/cancel/disconnect, 후속/중복 요청 거절과 중복 invalidate를 검사한다. timeout/cancel 뒤에도 연결이 유지된 경우 실제 client reply callback 도착을 기다려 중복 continuation 완료가 없음을 확인한다.

### 실패 재현과 검증 기록

- 첫 Python 고정 회귀는 **14개 실행 중 failure 5·error 4**로 등록 오류 뒤 cleanup 0회와 미구현 controller 소유 경로를 드러냈다. 본/정리 오류의 최종 문구와 등록/상태 응답 이중 유실 검사도 각각 실패 후 수정했다.
- 첫 Swift 시험은 private fixture 타입/주입 생성자 부재로 compile 실패했다. seam 추가 중 `Evidence` 접근 범위 오류는 fileprivate initializer로 한정해 해결했다.
- 익명 XPC의 과거 순서인 **ACK 전 listener.invalidate**를 임시 주입하자 정상 ACK 시험이 `connectionLost`로 실제 실패했다. `finally`로 즉시 소스를 복원한 뒤 Runtime 집중 **25개 통과(1.708초)**를 확인했다. 이는 단순 응답 dict mock이 아니라 실제 익명 XPC 응답 유실의 부정 대조군이다.
- 늦은 client reply 관찰 지점 추가 전 compile 실패도 확인했다. 최신 전체 Swift·Python·build 결과는 아래 최종 검증 항목에 기록한다. 과거 감사의 50개 관찰이나 이전 전체 결과를 새 결과로 합산하지 않는다.

### 최종 검증

| 검사 | 이번 실제 결과 |
|---|---|
| 최신 전체 Swift 순차 | exit 0, 252개 집계 중 **250개 통과·2개 skip·실패 0**, 132.605초. 컴파일 error/warning 0 |
| 새 익명 XPC drain | 위 전체 실행 안의 3개 시험 함수 통과. 정상 1 + drain 직전/evidence 오류 2조합 + timeout/cancel/disconnect 3조합. suite 0.270초 |
| Python 전체 | exit 0, **85개 실행 중 83개 통과·2개 skip**, 실패/오류 0, 0.656초. 기존 7개+새 lifecycle 10개가 harness 고정 회귀 |
| release fixture | `swift build -c release --product PlocRuntimeSpike` exit 0, 6.92초 |
| release 앱/helper | 기존 `scripts/build-macos.sh` exit 0. 앱·서비스·launcher 빌드/strict 서명 검사 통과. G0의 기존 ad-hoc 번들링이며 Apple identity/live 서비스 검증은 아님 |
| shell/Python/문서 | shell 구문·Python AST·맥락 상태·문서 내부 링크/코드 fence·diff 공백 검사 |
| 종료 확인 | 테스트 소유 child PID/pipe/FD 수거 단언 통과. 읽기 전용 조회에서 runtime/시험 이름 일치 0, 전용 launchd label 부재·spike 번들/비교 빌드/root 0. 모든 일반 interpreter PID의 전수 추적을 뜻하지 않음 |

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel
env -u PLOC_RUN_INTEGRATION -u PLOC_M1_LIVE python3 -m unittest discover -s tests -v
swift build -c release --product PlocRuntimeSpike
env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all bash scripts/build-macos.sh
```

Swift skip은 실제 Codex/Claude 구독 2개, Python skip은 opt-in 통합 2개다. 실제 서비스 register/unregister·인증서/키체인/계정/신뢰 설정·실제 모델·개인 DB·Mac 잠금/모바일은 실행하지 않았다. 기존 미커밋 변경을 보존했고 commit/push/PR은 하지 않았다.
로컬 비공유 로그는 `/private/tmp/ploc-g05-p1-{red,detail-red,status-red,runtime-final,swift-final,python-final,spike-release,app-release}.log`, `/private/tmp/ploc-g05-drain-{red,invalidation-red,late-red}.log`에 남겼다. 이전 자동 회귀 249개와 이번 252개를 구분한다.

### 남은 범위

감사의 P2 전체를 해결한 것은 아니다. 독립 cleanup의 status/evidence/기록 오류가 unregister를 막는 경우(F3), 같은 root의 이전 helper ACK 대응(F4), 손상 evidence/atomic 보존과 원인 기록의 나머지(F5), 부분 artifact 제거 후 재시도(F6), 일반 응답 schema의 나머지(F7)는 후속으로 남긴다. controller ready의 엄격한 ok 검사와 본/정리 오류 보존처럼 두 P1에 직접 연결된 부분만 함께 보완했다.
중복 정리 검사는 controller owner의 재수거 및 server/client invalidate에 한정한다. 삭제된 root로 독립 `cleanup` 명령을 재시도하는 F6 전체를 해결한 것이 아니다. Swift controller CLI의 기존 오류 후 drain 재시도 경로도 이번 두 P1 수정 범위에서 변경하지 않았다.
실제 OS가 서비스 기동/재등록을 허용하는지, 별도 프로세스 peer 인증과 LaunchAgent ACK·unregister가 성공하는지는 이번에 실행하지 않았다. 익명 시험 성공으로 인증서 준비나 live gate를 대체하지 않는다.

## 이전: 인증서 보류 중 가능한 추가 검증 정리 — 2026-10-24

사용자는 인증서 없이 가능한 검증 정리와 독립 작업의 새 세션 병렬 실행을 요청했다. **실제 서비스 등록/재등록·LaunchAgent drain ACK·G1은 계속 보류**한다. 무등록 검증 결과로 G0.5 전체 gate를 통과 처리하지 않는다.

| 검증 | 인증서 없이 가능한 범위 | 현재 코드의 지원 / 추가 작업 |
|---|---|---|
| 최신 전체 회귀 | 마지막 FIFO 보완을 포함한 Swift 전체·Python·구문/공백 검사 | 기존 명령으로 가능. 보완 전 248개/이후 집중 22개와 새 전체 결과를 구분 |
| 도구 탐색과 자식 환경 | 명시 rg 경로·누락·권한·symlink/FIFO·부모 PATH와 credential 제외·합성 child에 전달된 PATH | 기존 `environment` 모드, RuntimeSigningTests/RuntimeBootstrapTests로 가능. 실제 launchd 환경 검증은 아님 |
| static 서명 pin과 번들 경계 | 기존 시스템 바이너리의 정확한 identifier/hash 일치, 다른 코드 거절, 번들 밖/symlink/쓰기 권한 차단 | 기존 RuntimeSigningTests로 가능. 별도 프로세스의 동적 OS peer 인증·Apple Development 서명 성공을 뜻하지 않음 |
| 익명 XPC와 실행 안전 경계 | 같은 프로세스의 handshake·버전/입력 제한·주입 UID/서명 거절, GO 전 효과 없음·timeout·부모 종료·FD/소유 자식 정리 | 기존 RuntimeBootstrapTests로 가능. 주입 policy와 실제 OS 서명 enforcement를 구분 |
| harness 실패 처리 | ACK 누락/오류·과거 root evidence·controller timeout/출력 손상·requiresApproval·등록/정리 실패의 결과와 cleanup 순서 | 기존 Python mock은 일부만 검사. OS 호출·프로세스 생성·파일 삭제를 모두 mock으로 막고 추가 재현 가능 |
| drain의 응답 순서 | 신규 접수 중단 후 기존 연결에 ACK 전달, 이후 요청 거절·소유 자식 수거 | 추가 익명 listener 시험 경로가 필요. 현재 SpikeServer는 named listener를 고정 생성하고 별도 G0 익명 listener에는 spike drain 계약이 없어 기존 검사만으로 검증할 수 없음 |

우선순위는 **harness 실패 처리의 무등록 재현 → 최소 시험 seam을 통한 익명 drain 순서 회귀**다. 익명 drain 검증을 구현하려면 시험 fixture에만 listener/connection 주입 지점을 두고 named 서비스의 requirement를 유지해야 한다. 이번 요청의 정리 단계에서는 해당 코드를 변경하지 않는다.

새 채팅 두 개에서 같은 checkout의 독립 작업을 병렬 수행하고 완료했다. 최종 회귀 채팅만 Swift/SwiftPM을 사용했고, harness 검토 채팅은 정적 분석과 Python mock만 사용했다. 소스/테스트/설정은 양쪽 모두 수정하지 않고 보고서 파일을 각각 분리했다.

- [최종 회귀 결과](m7-r1-g05-offline-regression.md): 마지막 FIFO 보완을 포함한 새 전체 실행과 종료 확인.
- [harness 무등록 검토](m7-r1-g05-offline-audit.md): 실제 모의 재현/정적 판단/미검증·최소 수정안.

최종 회귀 채팅은 완료됐다. [새 전체 결과](m7-r1-g05-offline-regression.md)는 Swift 249개 집계 중 **247개 통과·2개 skip·실패 0**, Python 75개 중 **73개 통과·2개 skip·실패 0**이며 shell 구문/공백 검사도 통과했다. 원본 로그를 이 정리 채팅에서도 확인했다. 종료 시 runtime 이름 조회 잔존 0·정확한 launchd label 부재를 확인했으며 소스/테스트/설정은 그대로다.
harness 검토도 완료됐다. 50개 모의 관찰 검사는 문제 동작의 재현을 포함하며, **P1 2건·P2 5건의 보완점**을 기록했다. 우선할 P1은 controller timeout/중단 뒤 수거 누락과 등록 직후 응답 오류 시 cleanup 누락이다. P2는 cleanup의 관측/기록 오류, 같은 root의 이전 helper ACK 재사용, 원인/손상 evidence 보존, 부분 파일 제거 후 재시도, 응답 schema 검사다. 이 정리 채팅에서도 보고서와 관련 제어 흐름을 대조했다. 감사의 소유 임시 파일은 정리됐다. 보완 코드는 이번 정리 범위에서 변경하지 않았으며, 고정 회귀 편입과 수정은 후속 후보로 남긴다.

인증서 준비 뒤에도 남는 항목은 실제 `SMAppService` 승인 상태·Launch Constraint를 통과한 helper 기동·별도 프로세스의 양방향 서명·재빌드/재등록·launchd 환경·실제 drain ACK·unregister 후 소멸이다. TCC/구독 인증·잠금/모바일은 기존 후속 범위다.

## 2026-10-24 후속 — 명시 도구 경로·서명 사전 검사

**판정: rg 탐색/실패 처리는 수정·로컬 검증했으며, G0.5 전체와 실제 drain ACK는 미통과다.**
현재 사용자 키체인에 유효한 코드 서명 identity가 없어 새 등록을 시작하지 않았다. 아래 2026-10-22 성공/실패를 이번 실행 결과로 재사용하지 않는다.

### 서명 조사와 변경

- sandbox 안과 승인된 로컬 실행에서 `security find-identity -v -p codesigning`의 **유효 identity 0개**를 확인했다. 공개 메타데이터의 개수/종류만 읽었고 인증서·개인키를 출력/복제/외부 전송하지 않았다.
- 기존 harness는 모든 바이너리와 bundle을 `codesign --sign -`로 서명했다. 과거 OS 로그는 helper 코드 진입 전 Launch Constraint Violation 및 ad-hoc/인증서 체인 진단을 보여 준다. **BTM 내부 cache가 정확히 어떤 이유로 거절했는지는 여전히 미확정**이다.
- [Apple DTS 답변](https://developer.apple.com/forums/thread/799910)은 앱과 embedded helper에 동일한 Apple 발급 code-signing identity를 사용하도록 안내하며 ad-hoc 사용 시 등록 유지 문제가 생길 수 있다고 설명한다. [Apple의 SMAppService 예제 안내](https://developer.apple.com/forums/thread/802443)는 macOS 15.6.1/Xcode 26.0에서 앱/helper의 team 서명을 사용한다. 로컬 SDK `SMAppService.h`의 코드 서명 필수·실행 파일 변경 시 unregister/register 권고도 대조했다.
- 시험 harness는 기존 Apple Development/Mac Developer/Developer ID Application identity를 선택한다. 여러 개면 `PLOC_SPIKE_SIGNING_IDENTITY`로 공개 SHA-1 선택값을 명시한다. 없는/잘못된 identity와 ad-hoc 요청은 등록 전에 실패한다. 신규 발급·키체인 신뢰 변경·자동 설치는 하지 않는다.
- 준비한 서명 경로는 같은 identity로 helper→앱을 서명하고 Apple anchor·동일 TeamIdentifier·strict validity를 확인한 뒤 등록하도록 했다. 이 새 인증서 서명 경로의 **실제 성공은 identity 준비 후 검증해야 한다**. XPC의 양방향 identifier+cdhash pin과 UID 비교는 그대로다.
- 실제 `prepare`는 identity 부재로 exit 1을 반환했다. 새 root/시험 번들/비교 빌드 생성 0, 정확한 launchd label 없음, 시험 프로세스 0을 확인했다. 이번에는 register/unregister를 호출하지 않았으므로 새 해제 성공으로 표현하지 않는다.

### rg와 drain 검증 보강

- 현재 `/opt/homebrew/bin/rg`, `/usr/local/bin/rg`, `/usr/bin/rg`는 없으며 `/Applications/ChatGPT.app/Contents/Resources/rg`가 있다. 앱 경로를 코드의 기본값으로 추가하지 않았다.
- `PLOC_SPIKE_RG_PATH`로 명시한 절대 경로만 signed fixture 설정에 넣는다. 같은 resolver가 도구 탐색과 합성 child PATH 구성에 쓰이며, 부모 PATH/셸 rc를 읽어 도구를 자동 선택하지 않는다. 자식 credential/SSH agent socket 제외와 launcher/true allowlist를 유지한다.
- `environment` 진단 모드는 helper와 같은 Swift 탐색 코드를 로컬에서 실행한다. 도구 실행·서비스 등록은 하지 않는다. 실제 bundled rg 경로 지정 시 git/rg/node=true, 합성 누락 도구=false와 exit 0을 확인했다. 기본 PATH·없는 rg·상대 경로는 rg=false, `environmentNeedsAttention`, exit 1이다. **이 결과는 LaunchAgent에서 실행한 결과가 아니다.**
- 명시 도구의 디렉터리는 자식 PATH에 포함하고, 명시 경로가 사라지거나 잘못되면 다른 PATH의 실행 파일로 대체하지 않는다. 앱 업데이트로 경로가 사라질 수 있으므로 다시 선택해야 한다. 도구의 실제 동작/버전 호환성은 이 탐색 검사로 증명하지 않는다.
- 실제 서비스 harness에는 정상 환경과 누락 rg의 부정 검사를 추가했다. drain은 controller가 받은 `ok=true`, `operation=drain`, `detail=drained-no-owned-child` 응답을 확인하고 해당 root의 `drain-ack`로 기록한다. helper 내부 기록만 있고 ACK가 없으면 cleanup도 graceful drain 실패를 보존한다.
- 실제 서비스의 수정 drain ACK·서명 거절·재빌드·해제 전체 흐름은 인증서 부재로 **이번에는 미실행**이다.

### 이번 자동 검증

- 새 Python 회귀는 미구현 함수 오류로 실패한 뒤 통과했다. identity 부재/잘못된 선택/여러 후보, prepare의 파일 생성 전 차단, Apple chain/team 불일치, 잘못된 rg, ACK 누락을 검사한다. 전체 `python3 -m unittest discover -s tests -v`: **75개 실행, 실패 0, 2개 skip**.
- 최초 Swift sandbox 실행은 컴파일 캐시 권한 때문에 중단됐다. 승인된 로컬 실행에서 새 도구 API 미구현 compile 실패를 확인한 뒤 수정했다.
- `env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all swift test --no-parallel`: **248개 통과, 105.229초**, 실제 구독 CLI 2개는 비활성. 합성 자식이 받은 명시 PATH와 credential/SSH socket 제외도 직접 검사했다.
- 그 뒤 추가한 FIFO 경계 테스트는 실행 권한만 있는 FIFO를 실행 파일로 오인하는 assertion 실패를 재현했다. 일반 파일만 허용하도록 수정하고 설치 symlink/실행 권한 제거를 함께 검사했다. 최신 `swift test --filter 'Runtime(Bootstrap|Signing)Tests'`: **22개 통과, 2.181초**. 248개 전체 결과는 이 마지막 보완 전이며 최종 전체 249개 통과로 바꿔 기록하지 않는다.
- 같은 Git fixture 환경의 `bash scripts/build-macos.sh`: 최신 release 앱/서비스/launcher 빌드 및 각 strict 서명 검사 통과. 기존 G0 release의 ad-hoc 번들링이며, 새 G0.5 Apple identity 서명/등록 성공을 뜻하지 않는다.
- shell 구문·Python AST 구문·ctx 상태·`git diff --check`를 확인했다. 새 의존성·DB migration·기존 앱 실행 경로 변경·실제 모델 호출은 없다.
- 로컬 비공유 로그: `/private/tmp/ploc-g05-followup-{red-local,filetype-red,runtime-final,swift-full,python-full,environment,release}.log`; 사전 검사 실패는 기존 `.build/runtime-spike-evidence.json` 뒤에 보존했다. 비밀값/개인 원문을 공유 문서에 넣지 않았다.

### 필요한 사용자 조치와 재개 명령

2026-10-24 사용자는 “인증서 준비는 지금 보류할게요”를 선택했다. 아래 절차는 사용자의 재개 요청 이후에만 수행한다. 현재 수정사항과 검증 결과는 보존하며 실제 등록/재등록·drain ACK 검증 및 G1 이후는 보류한다.

기존 identity가 없으므로, 사용자가 Xcode **Settings → Accounts → 본인 team → Manage Certificates → + → Apple Development**에서 개발용 인증서를 준비해야 한다. 계정 로그인이 필요하면 사용자가 직접 수행한다. 새 인증서 발급/계정 변경은 이번 자동 실행 범위에 포함하지 않았다. [Apple 인증서 관리 안내](https://help.apple.com/xcode/mac/current/en.lproj/dev154b28f09.html).

```sh
# identity 없이도 가능한 읽기 전용 로컬 환경 확인
PLOC_SPIKE_RG_PATH=/Applications/ChatGPT.app/Contents/Resources/rg \
  bash scripts/validate-runtime-local.sh environment

# 사용자가 Apple Development identity를 준비한 뒤
PLOC_SPIKE_RG_PATH=/Applications/ChatGPT.app/Contents/Resources/rg \
  bash scripts/validate-runtime-local.sh prepare
bash scripts/validate-runtime-local.sh run

# OS requiresApproval은 사용자가 직접 선택하며 cleanup도 대기를 보존한다. 그 외 실패 시 전용 시험만 정리
bash scripts/validate-runtime-local.sh status
bash scripts/validate-runtime-local.sh cleanup
```

identity가 준비되면 동일 label/번들·매회 새 0700 UUID root로 실제 전체 시험을 진행하고, 재등록 안정성 확인을 위해 정리 후 한 번 더 반복한다. requiresApproval은 우회하지 않는다. BTM reset·SIP/Gatekeeper 변경·새 label·수동 bootstrap·requirement 약화는 사용하지 않는다. 완료 뒤 G0.5에서 멈춘다.

## 2026-10-22 이전 실기 기록

2026-10-22 KST, macOS 15.6.1 (24G90), Apple Silicon. 사용자 후속 요청으로 전용 합성 등록·검증·해제를 실행했다.
**판정: 부분 검증, G0.5 gate 미통과. G1 이후는 보류한다.** 실제 실행 2회의 실패와 성공한 하위 검사를 분리한다.

## 범위와 구현

- 전용 `.build/PlocRuntimeSpike.app`, `dev.nemory.ploc-desktop.runtime-spike` label, 매회 새 0700 UUID 임시 root를 사용했다.
- [시험 실행 파일](../tests/fixtures/runtime/spike/SpikeMain.swift)은 `SMAppService.agent` 등록/상태/해제와 별도 프로세스 named XPC를 제공한다. 기존 앱이나 `PlocRuntimeService`의 기본 실행을 전환하지 않는다.
- [개발 서명 identity](../Sources/PlocRuntime/RuntimeDevelopmentIdentity.swift)는 번들 내부 경로·소유권·쓰기 권한·symlink·유효한 static code를 검사하고, 실행 시점에 peer의 identifier+cdhash requirement를 계산한다. listener/client는 resume 전에 requirement를 설정한다. 자기 번들에서 읽은 개발용 pin이므로 번들 자체 변조를 막는 출시 신뢰점이 아니다.
- [환경 구성](../Sources/PlocRuntime/RuntimeLaunchEnvironment.swift)은 기존 CLIConfiguration의 허용 목록을 사용하되 SSH agent socket을 제외하고 PATH를 명시한다. [OwnedProcess](../Sources/PlocRuntime/OwnedProcess.swift)의 선택적 `environmentSource`에 연결하며 기존 G0 기본 환경은 유지한다. 실행 allowlist는 launcher와 `/usr/bin/true`뿐이다.
- [검증 스크립트](../scripts/validate-runtime-local.sh)와 [관리 harness](../tools/runtime_spike.py)는 원본/실제 재컴파일한 client/다른 identifier의 client를 준비한다. 정상 handshake 대조군 사이에 부정 검사를 수행하고, delegate 접수 수가 증가하지 않는지 검사한다.
- 재빌드 검사는 실행 중인 기존 client를 유지한 채 앱 실행 파일을 새 빌드로 atomic 교체하고 재서명한다. 최종 앱 cdhash를 다시 자기 bundle resource에 삽입하는 순환 서명은 사용하지 않는다.
- 신규 제품 IPC 계약이나 앱 전환은 없다. Package에는 시험 executable만 추가하고 기존 release 빌드 스크립트는 수정하지 않았다. 모델·실제 Codex/Claude·개인 DB·계정·전역 설정·Mac 잠금·휴대폰 조작은 사용하지 않았다.

## 실제 결과

| 검사 | 관측과 판정 |
|---|---|
| 1차 등록 | 최초 `notFound` → register `enabled` → 별도 helper와 handshake. OS `requiresApproval`은 발생하지 않음 |
| 프로세스 간 양방향 서명 | 정상 peer 성공. 다른 identifier client, 같은 identifier의 실제 재컴파일 client 거절·delegate 접수 증가 0. client의 잘못된 service cdhash/identifier requirement도 거절. 매 검사 뒤 정상 peer 성공 |
| UID | 커널이 보고한 동일 사용자 UID 확인. listener/client의 기대 UID를 다르게 지정한 거절 경로 확인. **다른 OS 사용자로 실행한 검증은 아님** |
| 앱 재빌드 교체 | 서비스가 보관한 기존 pin에 새 앱이 거절됨·delegate 접수 증가 0. SMAppService 상태는 계속 `enabled`였으므로 등록 상태만으로 IPC 준비 완료를 판정할 수 없음 |
| 합성 child | `/usr/bin/true` 정상 종료·FD 수거. 재빌드 전부터 살아 있던 controller가 별도의 GO 전 launcher를 준비하고 drain 시 수거 |
| 1차 drain | helper에 `drained-no-owned-child` 근거가 저장됐지만 controller는 응답을 받지 못해 실패. 전체 성공으로 계산하지 않음 |
| 1차 정리 | unregister `notRegistered`, launchd label 없음, 관측한 helper/child PID 없음, 번들 프로세스 없음. 해당 root·번들·비교 빌드 제거 |
| 2차 등록/기동 | 수정본을 새 root에 준비. register/status `enabled`였지만 helper 시작 전 OS가 **Launch Constraint Violation**으로 종료. handshake 실패, service-start 근거 0 |
| 2차 정리 | unregister `notRegistered`, label/번들 프로세스 없음. 해당 root·번들·비교 빌드 제거. 기동 실패 PID도 최종 읽기 전용 점검에서 소멸 확인 |

첫 drain 실패의 원인은 응답 전에 `NSXPCListener.invalidate()`를 호출한 순서로 판단했다. 코드는 신규 접수 거절 flag를 먼저 설정하고 기존 연결의 ACK를 기다린 뒤 unregister하는 방식으로 수정했다.
**수정된 drain ACK의 실제 LaunchAgent 재검증은 2차 OS 기동 거절 때문에 미실행이다.** helper의 내부 drain 기록과 client의 ACK 수신을 같은 성공으로 취급하지 않는다.

2차 OS 로그에서 `amfid`는 ad-hoc/알 수 없는 인증서 체인을 보고했고, `launchd`는 `OS_REASON_CODESIGNING | Launch Constraint Violation`을 기록했다. xpcproxy가 약 17ms 만에 종료됐으며 helper 코드는 시작하지 않았다.
이는 timeout이나 XPC 요청 파싱 오류가 아니다. **이 Mac의 현재 ad-hoc 번들 재빌드/재등록 경로가 안정적으로 동작한다고 결론 내릴 수 없다.** BTM에 남은 항목과 새 helper 서명의 관계는 추가 조사 대상이며, 내부 cache의 정확한 원인은 확정하지 않았다.
BTM reset·SIP/Gatekeeper 변경·label 바꾸기·수동 bootstrap으로 우회하지 않았다. unregister는 실행 등록을 해제하며 OS의 과거 BTM 항목/진단 기록까지 삭제했다는 뜻은 아니다.

Apple의 [SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice)와 로컬 SDK 헤더는 서명된 앱 및 helper 변경 시 unregister/register 경로를 설명한다.
[Apple 환경 제약 설명](https://developer.apple.com/videos/play/wwdc2023/10266/)은 LaunchAgent 기동에도 OS 제약이 적용됨을 설명한다. 실제 차단 판정은 이번 로컬 OS 로그에 근거한다.

## launchd 환경과 도구 탐색

값·개인 환경 전체를 공유 문서에 저장하지 않았다. 아래는 변수 이름과 존재 여부뿐이다.

- launchd에서 관측: HOME, LOGNAME, PATH, PLOC_TEST_MODE, SHELL, SSH_AUTH_SOCK, TMPDIR, USER, XPC_FLAGS, XPC_SERVICE_NAME, __CF_USER_TEXT_ENCODING.
- child에 구성해 전달한 키: COLORTERM, HOME, LANG, LOGNAME, PATH, PLOC_TEST_EXECUTABLE, PLOC_TEST_MODE, PLOC_TEST_ROOT, PWD, SHELL, TERM, TMPDIR, USER.
- 명시 PATH: `/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin`.
- 탐색: **git=true, node=true, rg=false**, 존재하지 않는 합성 도구=false. 발견 여부만 검사했으며 이 도구들을 실행하거나 설치하지 않았다.
- 현재 agent의 `rg`는 ChatGPT 앱의 bundled 경로에 있다. 이를 launchd PATH에 자동 추가하지 않았다. 제품 서비스의 도구 경로 선택/설치 안내가 필요하다.
- shell rc 실행·API/provider override 전달 없음. credential/부모 agent 변수를 넣은 회귀 fixture에서 제외를 확인했다. 환경 값은 `/usr/bin/true`가 출력한 값이 아니라 실제 spawn에 사용한 환경 구성 결과다.
- 도구 누락 시 `environmentNeedsAttention`을 반환하도록 추가했다. 이 표시의 실제 서비스 재실행은 2차 기동 차단으로 미확인이며 도구 부재의 관측은 1차 결과다.

## 자동 검증과 실패 이력

```sh
swift test --filter RuntimeSigningTests
env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all swift test --no-parallel
python3 -m unittest discover -s tests -v
env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all bash scripts/build-macos.sh
```

- 새 서명/환경 3개 테스트 통과. 유효한 서명/다른 코드 거절·symlink/쓰기 권한/번들 밖 차단·환경 credential 제외·도구 탐색 경계를 검사한다.
- 최초 테스트는 새 타입 미구현으로 compile 실패했다. 경로 테스트는 `/private/tmp` 정규화와 디렉터리 URL의 끝 `/` 차이로 실제 실패했다. 원래 경로와 realpath를 비교하고 경계는 path로 비교하도록 수정한 뒤 통과했다. SDK의 미수입 산술 매크로도 Swift 표현으로 수정했다.
- 기준선 시도는 sandbox의 컴파일 캐시 권한 거절로 실패했다. 승인된 실행의 재시도에는 새 테스트 파일이 이미 포함돼 미구현 compile 실패가 발생했다. **새 작업 전 baseline 통과 수로 기록하지 않는다.** 과거 G0 242개 결과도 재사용하지 않았다.
- 변경 후 전체 순차 Swift **245개 통과 (99.209초)**. 실제 구독 CLI 2개는 기본 비활성이다. 이후 미등록 초기 상태의 cleanup guard를 보완하고 최신 spike 재컴파일을 포함한 `swift test --filter 'Runtime(Bootstrap|Signing)Tests'` **18개 통과 (1.284초)**를 확인했다. 이 집중 검사는 OS 등록/기동을 대신하지 않는다.
- Python **68개 실행, 실패 0, 2개 skip**. Python 관리 harness를 추가했으므로 기존 suite를 재실행했다. 이 suite 자체는 OS 등록을 실행하지 않으며 실제 등록 2회는 위 결과와 별개다.
- release 앱/서비스/launcher 빌드 및 각각 strict 서명 검사 통과. `otool -L`에서 서비스에 AppKit/SwiftUI/SwiftTerm 직접 링크 없음. 개발 서명 검사에 필요한 시스템 Security.framework만 추가됐다.
- `bash -n scripts/validate-runtime-local.sh scripts/build-macos.sh scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`, Python harness 구문 검사 통과. 변경 문서 8개·로컬 링크 164개·코드 fence 검사 오류 0.
- 최종 읽기 전용 확인: 정확한 label 부재, 관측한 helper/child/기동 실패 PID 소멸, 이름으로 확인한 runtime/launcher/시험 프로세스 0, 전용 root 3개·시험 번들·비교 빌드 없음. OS crash report나 과거 BTM 이력은 제거하지 않았다.

로컬 비공유 근거: `.build/runtime-spike-evidence.json`, `/private/tmp/ploc-g05-run.log`, `/private/tmp/ploc-g05-run-2.log`, `/private/tmp/ploc-g05-startup-failure.log`, `/private/tmp/ploc-g05-swift-final.log`, `/private/tmp/ploc-g05-runtime-final.log`, `/private/tmp/ploc-g05-python.log`, `/private/tmp/ploc-g05-release.log`.
초기 준비만 하고 등록하지 않은 root 하나도 label 부재 확인 후 제거했다. 실행 기록은 실패 이력을 포함하며 성공한 부분만 선별해 전체 PASS로 바꾸지 않는다.

## 재현·정리와 다음 행동

```sh
# 준비만 수행: 새 합성 root/번들·비교 빌드·서명. 등록하지 않음
bash scripts/validate-runtime-local.sh prepare
# 등록을 포함한 승인된 시험 전용. 현재 ad-hoc 재등록 문제 해소 전 반복 실행하지 않음
bash scripts/validate-runtime-local.sh run
# 승인 대기/실패로 남은 전용 등록 상태를 확인하고 해제할 때
bash scripts/validate-runtime-local.sh status
bash scripts/validate-runtime-local.sh cleanup
```

`requiresApproval`이면 자동 허용하지 않고 exit 3으로 대기 상태를 기록한다. 당시에는 cleanup으로 해제할 수 있었으나, 최신 P2 구현은 독립 cleanup에서도 승인 대기를 보존한다. 사용자의 직접 결정 없이 해제하지 않는다.
일반 실패에서는 정리를 시도하고, drain 실패가 있어도 unregister·label/PID 검사를 수행하되 graceful drain 실패를 성공으로 숨기지 않는다. 정리 검사가 실패하면 근거와 번들을 보존한다.

다음은 개발/배포 서명 방식과 재등록 제약을 검토하고 `rg` 등 의존 도구 탐색 정책을 확정하는 일이다. 새 인증서 발급/계정 변경/설치·보안 설정 변경은 이번에 실행하지 않았다.
G0.5 전체, 수정된 drain ACK, OS 승인 대기 흐름, 실제 다른 사용자 UID, TCC/인증·잠금·모바일은 미완료다. G1 이후 이전 및 실제 모델 실행은 시작하지 않는다.
