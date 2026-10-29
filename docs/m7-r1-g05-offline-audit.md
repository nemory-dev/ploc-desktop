# M7-R1 G0.5 인증서 없는 실패 경로 감사

2026-10-24 KST. 현재 checkout의 검토·재현 결과다. **실제 서비스 등록과 인증서 준비, G1 이후는 계속 보류한다. G0.5 gate는 통과하지 않았다.**

## 이번 결과와 범위

인증서 없이도 harness의 제어 흐름과 실패 기록을 추가로 검사할 수 있었다. 일회용 Python 감사의 **50개 관찰 검사, 실패 0·오류 0·skip 0, 0.132초**를 확인했다. 이 수에는 **문제 동작이 그대로 발생한다는 것을 확인한 검사**도 포함한다. 제품 회귀 테스트 50개 통과나 결함 수정 완료라는 뜻이 아니다.

우선 보완할 곳은 controller의 timeout/중단 후 수거, 등록 시도 직후 오류의 cleanup 진입, cleanup 관측·기록 오류의 처리다. 반대로 엄격한 drain ACK 판정, 다른 UUID root의 ACK 배제, `requiresApproval` 보존, 파일 타입에 따른 rg 탐색 경계는 아래 범위에서 확인했다.

- 기존 소스·테스트·설정·`docs/context`·기존 validation 문서는 수정하지 않았다. 이 보고서만 추가했다.
- `tests/process_guard.py`를 harness보다 먼저 import했다. `allow_command`와 `live_probe`는 사용하지 않았다. 허가되지 않은 `subprocess.run` 요청이 `test_process_not_allowed`로 실행 전에 차단되는 것도 확인했다.
- harness의 command 결과, `Popen`, `select`, signal, 복사/교체/삭제, 서명, label/PID 조회를 mock으로 바꿨다. 허용 목록 밖 command, 예상하지 않은 파일 읽기·쓰기·mkdir는 assertion으로 실패시켰다. 별도 audit hook으로 실제 signal/fork와 소유 임시 root 밖 쓰기도 차단했다.
- 실제 파일 동작은 새 0700 감사 root 내부의 합성 rg 파일·symlink·FIFO·손상 JSON에 한정했다. rg 내용은 실행 가능한 프로그램이 아닌 합성 문자열이며 실행하지 않았다.
- `prepare`, `run`, `cleanup`은 **격리한 Python 함수에 대한 mock 호출**만 했다. 실제 spike 명령·SMAppService·launchctl·codesign·security·ps·Swift·SwiftPM·앱 UI·실제 CLI/모델을 실행하지 않았다. 실제 상태·과거 `.build` evidence·개인 DB·원문·키체인도 읽지 않았다. 개인 환경값은 출력·기록·외부 전송하지 않았다.
- 다른 병렬 세션의 Swift/Python suite 결과나 과거 통과 수를 이번 결과에 합산하지 않았다.

첫 감사 실행은 42개 중 오류 1개였다. NUL을 실제 `os.environ`에 넣으려다 Python 자체가 거절한 **감사 스크립트의 주입 오류**이며 harness 결함으로 계산하지 않았다. 환경 사전 객체를 mock하는 방식으로 고치고, 추가 관찰을 포함한 50개 검사를 **새 UUID root**에서 실행했다. 소스 수정은 없었다.

## 재현한 문제

아래 우선순위는 G0.5 전용 시험 harness의 정리·근거 신뢰도에 대한 것이다. 기존 앱 전체의 결함이나 OS 서명 우회 성공을 뜻하지 않는다. 모든 개선안은 제안이며 이번에는 구현하지 않았다.

### F1 · P1 — controller timeout·중단 시 자식 수거가 보장되지 않음

위치: [runtime_spike.py](../tools/runtime_spike.py) 304–333행, 특히 `finally`의 323–324행.

**mock 재현:** `controller.communicate(timeout=15)`에 `TimeoutExpired` 또는 `KeyboardInterrupt`를 주입하면 외부 `cleanup()`은 호출되지만, controller에 대한 `terminate`·`kill`·`wait`·`poll` 호출은 모두 0회다. fake controller는 alive 상태로 남는다. GO 파일 `touch()`의 권한 오류는 `communicate()` 자체를 건너뛴다. 실제 남은 프로세스가 있는지는 이번에 실행하지 않았으므로 주장하지 않는다.

cleanup도 실제 함수로 통과시키되 `ps` 응답에 합성 controller를 남긴 조합에서는 `unregister` 시도 뒤 `Bundle process remains after unregister`로 실패하고 파일 삭제는 0회였다. **살아 있는 자식을 무시하고 삭제하지 않는 방어는 작동하지만, 그 자식을 수거하는 경로가 빠져 있다.**

정상 출력·JSON 손상 출력 모두 `communicate`가 정상 반환한 경우에는 fake controller가 수거된 상태였다. 출력 해석 실패를 자식 수거 실패와 동일하게 보지 않았다. readiness timeout 뒤 `communicate`가 정상 종료한 경우도 수거됐지만, readiness 실패 자체는 유지됐다.

**추가 정적 관찰:** 306행의 `select`는 읽을 바이트가 있다는 사실만 검사한다. 이어지는 308행 `readline()`에는 별도 deadline/길이 제한이 없어, 줄바꿈 없는 일부 출력 뒤 멈추는 경우 6초 제한이 전체 ready frame에 적용되지 않는다. 실제 pipe를 멈추는 실험은 하지 않았다. 준비 실패 시에도 `finally`는 GO를 만들므로 Swift controller가 뒤늦게 `hold-true`/`drain`에 진입할 수 있다([SpikeMain.swift](../tests/fixtures/runtime/spike/SpikeMain.swift) 320–330행). 이는 GO로 true를 실행한다는 뜻은 아니며, `hold-true`는 launcher를 GO 전 상태로 준비한다.

사용자 영향: 중단한 시험의 controller/pipe가 남거나 cleanup이 잔존 검사에서 멈출 수 있다. 후속 실패가 readiness 원인을 가릴 수도 있다.

최소 수정안·추가 검사:

- controller 소유권을 생성 직후부터 `finally`로 감싸고, GO 파일 오류와 별개로 bounded 종료·수거·pipe close를 보장한다. `TimeoutExpired`/중단에서도 이미 소유한 `Popen`만 대상으로 처리한다.
- ready frame은 총 deadline과 바이트 상한이 있는 읽기로 바꾼다. 준비 실패는 controller의 정상 검증 진행과 구분한다.
- `communicate` timeout/중단, GO 파일 오류, partial line/EOF, 수거 실패를 mock으로 검사한다. 이후 별도 승인된 합성 프로세스 검사에서 실제 FD·자식 소멸을 확인해야 한다.

### F2 · P1 — 등록 이후 예외가 자동 cleanup 범위 밖에 있음

위치: [runtime_spike.py](../tools/runtime_spike.py) 261–275행. cleanup을 보장하는 `try/finally`는 275행 이후에만 적용된다.

**mock 재현:** 최초 상태 `notRegistered`에서 다음을 각각 주입했다.

| 주입 | 관찰 |
|---|---|
| register command timeout/KeyboardInterrupt | register 시도 뒤 cleanup 0회. 최상위 실행을 통과시키면 exit 1·`failed` 기록 |
| register stdout 손상 JSON/`ok` 필드 누락 | 예외, cleanup 0회 |
| register 직후 status stdout 손상 | register 시도 뒤 예외, cleanup 0회 |
| register 후 상태 `unknown` | `Unexpected registration status`, cleanup 0회 |
| 정상 JSON `ok=false`, 상태 `notRegistered` | cleanup 1회 뒤 `Registration failed` — 이 경로는 문제 없음 |
| 상태 `requiresApproval` | exit 3·`blocked`, probe/cleanup/unregister 0회 — 의도된 사용자 대기 |

command의 응답이 유실됐어도 OS에는 등록됐을 가능성이 있다. 위 시험은 **등록 시도를 나타내는 mock 호출 후 cleanup이 누락됨**을 증명한다. 실제 등록 잔존을 재현한 것은 아니다.

최소 수정안·추가 검사: 이번 실행의 등록 시도 여부를 기록하고, 그 시점부터 실패 정리 범위에 넣는다. `requiresApproval`은 명시적으로 보존한다. 기존 label을 교체하지 않는 경계와 등록 전 preflight 실패의 무변경 동작은 유지한다. register 성공/실패/응답 유실 × 후속 status 성공/실패 × cleanup 성공/실패 조합을 고정 회귀로 만든다.

### F3 · P2 — cleanup의 관측·기록 오류가 unregister 시도를 막음

위치: [runtime_spike.py](../tools/runtime_spike.py) 207–224행.

**mock 재현:** status JSON 손상, `service_events()` JSON 손상, drain 실패 기록 중 `OSError`를 각각 주입하면 unregister 0회다. drain 중 `KeyboardInterrupt`도 `except Exception`에 잡히지 않아 unregister 0회였다. 반면 일반 drain 오류 또는 누락 ACK는 `drain-failed`를 남긴 뒤 unregister·잔존 검사·삭제까지 시도하고, 마지막에 graceful drain 실패를 반환했다.

사용자 영향: 오류 기록이나 상태 조회가 실패한 경우 cleanup 명령 자체로 시험 등록 해제에 도달하지 못할 수 있다. 파일을 무작정 지우지 않고 보존하는 것은 적절하다.

최소 수정안·추가 검사: 신뢰할 수 있는 전용 번들/root/label의 소유권 검증을 유지하면서 **상태 관측, drain, unregister, 잔존 검사, 파일 제거**를 별도 결과로 모은다. 단순 관측·로그 쓰기 오류가 확인 가능한 해제 시도를 우발적으로 건너뛰지 않게 한다. 소유권을 확인할 수 없는 경우에는 자동 강행하지 말고 그 조건과 수동 복구에 필요한 근거를 보존한다. 단계별 오류·취소와 evidence 저장 실패 조합을 테스트한다.

### F4 · P2 — UUID root는 구분하지만 같은 root의 helper 재기동은 구분하지 않음

위치: [runtime_spike.py](../tools/runtime_spike.py) 211–216행, 333행.

**문제 없음:** 과거 **다른 root**의 `drain-ack`를 REPORT에 넣고 현재 helper에 drain 기록만 주면 graceful drain 실패를 유지했다. 현재 root 문자열을 비교하므로 다른 시험의 ACK를 단순히 현재 성공으로 가져오지 않는다.

**mock 재현한 한계:** 같은 root의 과거 ACK와 `service-start → drain → 새 service-start → hold-true` 이벤트를 주면 cleanup은 새 drain을 호출하지 않고 unregister·잔존 검사 뒤 `cleanup-verified`까지 기록한다. `already_drained`와 `ack_received`가 각각 전체 이력의 `any` 검사여서 현재 helper 실행 세대/마지막 service-start와 대응하지 않기 때문이다. 같은 root의 ACK 뒤 `drain-failed` 기록을 넣어도 과거 ACK를 그대로 사용했다.

발생 전제: 매회 새 root로 정상 준비·완전 삭제하는 경로가 아니라, 정리 실패나 helper 재기동 등으로 **동일 root가 계속 남아 있는 경우**다. 실제 OS helper 재기동은 미실행이다. unregister가 잔존 프로세스를 끝냈더라도 새 helper의 graceful drain ACK가 있었다는 뜻은 아니다.

최소 수정안·추가 검사: ACK를 현재 시험/현재 helper lifetime에 연결한다. 시험용 실행 ID 또는 마지막 service-start의 식별값·이벤트 경계와 ACK를 함께 기록하고, 오래된 ACK만으로 현재 drain을 생략하지 않는다. 다른 root·같은 root의 이전 helper·실패 뒤 재시도·중복 ACK를 구분하는 회귀를 추가한다. 제품 G1 계약을 바꿀 필요는 없는 spike 범위 제안이다.

### F5 · P2 — cleanup 오류가 원인을 가리고, 손상 evidence를 덮어씀

위치: [runtime_spike.py](../tools/runtime_spike.py) 34–38행, 322–343행, 348–349행, 372–375행.

**mock 재현:** probe 실패 뒤 cleanup 실패를 주입하면 최종 `failed.reason`에는 cleanup 오류만 남았다. controller readiness 실패 뒤 빈 ACK 출력도 최종 오류를 `Missing successful client drain ACK`로 바꿨다. Python exception의 `__context__`에는 원인이 있지만 최상위 저장은 `str(error)`만 사용한다.

**소유 임시 파일 재현:** 합성 evidence를 손상 JSON으로 만들고 원래 최상위 예외 처리와 `record()`를 실행했다. 서비스 동작은 0회였고 exit 1이었지만, 손상 원문은 `failed` 이벤트 한 개의 새 JSON으로 덮어써졌다. 실제 `.build/runtime-spike-evidence.json`은 읽거나 수정하지 않았다.

추가 정적 관찰: `write_text` 전체 덮어쓰기는 atomic replace가 아니다. 저장 도중 중단 및 두 harness의 동시 갱신은 이번에 재현하지 않았다.

최소 수정안·추가 검사: primary failure와 controller/cleanup failure를 별도 필드·사건으로 보존한다. 파싱 불가 evidence는 원문을 보존하고 별도 복구 기록을 쓴다. 임시 파일+atomic replace 등 중단 시 보존 방식을 검토하며, 저장 실패가 안전 정리를 막지 않도록 분리한다. truncate/write/rename 실패와 두 오류 동시 발생을 회귀로 추가한다.

### F6 · P2 — 파일 제거 중간 실패 뒤 cleanup 재시도가 막힘

위치: [runtime_spike.py](../tools/runtime_spike.py) 207행, 242–245행 및 `root_path()` 55–62행. [SpikeMain.swift](../tests/fixtures/runtime/spike/SpikeMain.swift) 284–292행도 status/unregister에 앞서 config/root를 확인한다.

**mock 재현:** unregister·잔존 검사 성공 뒤 root 삭제는 성공하고 bundle 삭제가 `PermissionError`인 경우, build 삭제와 `artifacts-removed` 기록에 도달하지 않는다. 다음 cleanup에 삭제된 root의 `FileNotFoundError`를 주입하면 status에도 진입하지 못한다. 실제 시험 번들·파일 삭제는 하지 않았다.

사용자 영향: 등록 해제는 확인됐는데 파일 일부만 남고, 제공된 cleanup 명령으로 나머지 제거를 재시도하기 어려워진다. 이때 `cleanup-verified`는 **등록/프로세스 정리 확인**이며 파일 제거 완료가 아니다.

최소 수정안·추가 검사: 검증 완료된 전용 artifact의 제거를 재개 가능하게 만들고, 각 단계 존재 여부/실패를 보존한다. root/config가 이미 없어도 소유권을 안전하게 확인할 별도 manifest 또는 제한된 파일 정리 단계를 마련한다. 경로 접두어만으로 임의 삭제하도록 완화하지 않는다. root/bundle/build 각각의 삭제 실패·재시도를 검사한다.

### F7 · P2 — drain 외 응답은 성공 schema 검사에 빈틈이 있음

위치: [runtime_spike.py](../tools/runtime_spike.py) 42–51행, 265–267행, 276–278행, 308–311행.

**mock 재현:**

- 일반 `call()`은 `{"ok":"false","operation":"error"}`처럼 truthy인 문자열을 성공으로 받는다. operation 대응도 확인하지 않는다.
- controller ready가 `{"operation":"controller-ready","ok":false}`여도 교체 단계로 진행했고, 나머지 mock이 정상일 때 run은 0을 반환했다.
- probe에 같은 uid만 있고 pid가 없어도 separate-process 검사에 통과했고 run이 0을 반환했다.
- register의 exit가 1인데 JSON `ok=true`, 후속 status가 enabled면 run이 0을 반환했다. `check=False`에서 얻은 exit 정보는 record에만 있고 이후 분기에서는 response만 사용한다.

한계: 현재 정상 Swift emitter는 Bool `ok`를 인코딩하고 controller-ready/probe PID를 설정한다. 위 결과는 **손상·불일치 응답을 거부하는 시험 harness의 경계 누락**이며 정상 emitter가 이런 응답을 실제 보냈다는 증거가 아니다. 프로세스 간 서명 검증을 우회한 것도 아니다.

최소 수정안·추가 검사: response가 object인지, `ok is True`, 기대 operation/detail, 필수 정수 PID/UID를 확인한다. `probe`의 실제 operation은 `handshake`이므로 요청 이름과 기계적으로 일치시키지 말고 명시 매핑을 사용한다. register는 `requiresApproval`로 남겨야 하는 오류만 별도 처리하고 exit/JSON 불일치를 성공으로 합치지 않는다. drain의 기존 엄격한 검사를 다른 응답에도 맞는 형태로 적용한다.

## 문제 없음을 확인한 경계와 미확인 경계

| 항목 | 이번 직접 관찰 또는 코드 근거 | 한계 |
|---|---|---|
| drain ACK | 정확한 `operation=drain`, Bool `ok=true`, `detail=drained-no-owned-child`만 허용. 빈 응답·다른 operation/detail·false/숫자/문자열 ok 거절. controller nonzero exit도 실패 | ACK의 실제 XPC 수신은 미실행. dict가 아닌 JSON은 명확한 schema 오류 대신 AttributeError |
| helper drain만 있는 경우 | cleanup이 graceful drain 실패를 유지. unregister/잔존 검사/파일 제거를 mock으로 끝낸 뒤에도 실패 반환 | helper 내부 기록은 client ACK가 아님 |
| 정상 순서 | 원래 run+cleanup을 함께 통과시킨 mock에서 ACK 기록 → unregister → root 제거 순서 확인 | 실제 OS teardown 순서는 미실행 |
| 인증서 preflight | identity 예외가 prepare의 mkdir 전에 차단. run의 identity/서명 검사 예외는 status/register 전에 중단. 최상위 exit 1·failed 기록 | 이번에 identity 목록이나 유효 인증서 개수를 조회하지 않음. 기존 등록이 있다면 preflight 실패가 그것을 해제하지는 않음 |
| 기존 label | `notRegistered`인데 label present이면 register/cleanup 모두 호출하지 않음 | 다른 등록을 덮어쓰지 않는 동작 유지 |
| 사용자 승인 대기 | `requiresApproval`은 exit 3·blocked. probe·자동 unregister 없음 | OS 승인 UI·BTM의 실제 승인 상태는 미실행 |
| 해제/잔존 확인 실패 | unregister 오류, 남은 label/PID/bundle process 각각에서 파일 삭제 0회 | 잔존 검사는 mock. 실제 PID 재사용/권한 오류는 추가 확인 필요 |
| 시작하지 못한 helper | 이벤트 없음·notRegistered에서 drain 없이 unregister와 잔존 검사 진행 | 실제 unregister는 실행하지 않음 |
| Swift `OwnedProcess` | readiness 실패에서 kill/waitpid/FD close, collect의 defer close, close의 정체성 검사·bounded reap 존재(88–95, 143–154, 196–216행) | Python controller의 별도 `Popen` 수거를 대신하지 않음. Swift 실행/취소·실제 OS 수거는 이번 미실행 |

### 명시 rg·부모 PATH 경계

위치: [runtime_spike.py](../tools/runtime_spike.py) 94–103행, [RuntimeLaunchEnvironment.swift](../Sources/PlocRuntime/RuntimeLaunchEnvironment.swift) 5–47행.

- **이번 합성 파일 검사:** 실행 권한 있는 일반 파일로 향하는 설치 형태의 symlink 허용, 대상 실행 권한 제거 거절, 실행 권한 있는 FIFO 거절, 누락 경로 거절을 확인했다. 도구 실행은 0회다. 상대 경로·빈 값·`..`·`.`·콜론·다른 파일명·NUL도 거절했다. NUL은 실제 OS 환경에 들어갈 수 없어 최종 감사에서는 사전 객체 mock으로만 주입했다.
- **부모 PATH:** Python은 명시 변수가 없으면 `{}`를 반환했고 부모 PATH의 도구를 고르지 않았다. Swift는 고정 searchPath와 검증된 명시 경로의 디렉터리로 자식 PATH를 만들며 부모 PATH를 대체한다. `SSH_AUTH_SOCK`도 제거한다. 이는 정적 대조이며 이번 Swift 실행 결과가 아니다.
- **기존 테스트가 이미 검사하는 것:** [RuntimeSigningTests.swift](../tests/PlocRuntimeTests/RuntimeSigningTests.swift) 36–98행은 credentials/부모 PATH, override 소멸·fallback 거절, FIFO·설치 symlink·실행 권한을 검사한다. [RuntimeBootstrapTests.swift](../tests/PlocRuntimeTests/RuntimeBootstrapTests.swift) 140–160행은 실제 합성 child가 받은 PATH와 credential/socket 제외를 검사한다. **해당 Swift 테스트는 이번 세션에서 실행하지 않았다.**
- **아직 없는/별도 검사:** symlink loop·끊긴 중간 경로·디렉터리 탐색 권한 오류, 탐색과 spawn 사이 대상 교체, 두 명시 도구 디렉터리의 중복/우선순위, 허용되지 않은 tool key, 명시 rg 디렉터리의 동명 git/node가 다른 도구 탐색을 가리는 경우. 실행 권한 검사는 실제 버전·아키텍처·정상 동작을 보장하지 않는다.
- 명시 경로와 설치 symlink를 허용하는 현 계약에는 owner/부모 디렉터리 쓰기 권한을 고정하는 검사가 없다. 곧바로 결함으로 단정하지 않고 도구 선택 정책으로 따로 결정할 사항이다. 현재 합성 child의 실행 대상은 절대경로 `/usr/bin/true`이고 allowlist가 있으므로 PATH 우선순위의 미래 위험을 현재 도구 실행 우회로 표현하지 않는다.

[RuntimeDevelopmentIdentity.swift](../Sources/PlocRuntime/RuntimeDevelopmentIdentity.swift) 13–31, 50–68행은 유효 static code와 identifier+cdhash, bundle 내부의 regular file·소유권·group/world 쓰기 금지·symlink 경계를 다룬다. 도구 설치 symlink 허용과 **bundle peer의 symlink 금지**는 서로 다른 정책이다. 기존 signing test는 `/usr/bin/true`/`false` 대조와 symlink/쓰기/번들 밖 거절을 포함한다. 이번에는 Security API를 실행하지 않았으며 이를 Apple identity·BTM 승인·실제 XPC peer 인증 통과로 해석하지 않는다.

## 인증서 없이 가능한 익명 XPC drain 시험

**현재 코드 그대로는 G0.5 drain 순서를 익명 XPC로 검증할 진입점이 없다.**

- G0의 [RuntimeXPCListener.swift](../Sources/PlocRuntime/RuntimeXPCListener.swift) 15–43행은 같은 PID의 anonymous endpoint를 지원하지만, [RuntimeContracts.swift](../Sources/PlocRuntimeProtocol/RuntimeContracts.swift) 56–58행에는 drain operation이 없다. 기존 `anonymousXPCEchoAndRejectedConnections`는 health/handshake/거절을 검사한다.
- G0.5의 `SpikeServer`와 `SpikeClient`는 private 타입이고 named service listener/connection을 직접 생성한다([SpikeMain.swift](../tests/fixtures/runtime/spike/SpikeMain.swift) 122–141, 211–227행). `SpikeState`도 bundle launcher 검증과 구체 `OwnedProcess`에 결합돼 있다. 기존 Runtime 테스트 target은 spike fixture를 직접 사용하는 구조가 아니다([Package.swift](../Package.swift) 29행).
- 실제 drain 흐름은 admission 중단 → child close/FD 확인 → helper evidence 저장 → reply다(110–116, 162–188행). `stopAdmission()`은 listener를 invalidate하지 않으므로 ACK 전에 연결을 끊던 과거 순서를 코드상 제거했다. **실제 전달이 성공했다는 확인은 남아 있다.**

최소 시험 seam 제안:

1. spike에 한정해 listener/connection 생성자와 evidence sink, child close 결과를 주입할 수 있게 한다. 테스트에서는 anonymous endpoint·메모리 evidence·fake child를 사용한다. named 기본 경로의 서명/UID 요구는 그대로 유지하고, 런타임 환경변수로 인증을 끄는 우회는 만들지 않는다.
2. private spike의 drain/admission/export 핵심을 테스트가 참조할 수 있는 작은 내부 fixture로 분리한다. 제품 `RuntimeHost`에 drain을 추가하거나 G1 계약을 바꿀 필요는 없다.
3. close를 일시 정지시키는 latch로 **신규 접수 거절 → close 완료 → 기존 연결의 ACK callback → client 수신 후 정리** 순서를 단언한다. listener가 ACK 전에 invalidate되지 않았는지 함께 확인한다.
4. close 실패/취소, evidence 저장 실패, 연결 끊김, timeout 이후 늦은 reply·중복 reply에서 성공 ACK가 생기지 않고 continuation이 한 번만 완료되는지도 검사한다. 실제 자식 없이 fake close만 사용한다.

이 시험으로 설명할 수 있는 것은 같은 프로세스의 메시지 순서·상태 전이·오류 전파다. **프로세스 간 OS 서명 강제, SMAppService 등록/재등록, BTM 승인, Launch Constraint, 실제 LaunchAgent의 ACK는 대체할 수 없다.** 이번에는 Swift 빌드·테스트·seam 구현 모두 하지 않았다.

## 후속 검증 순서와 재현 정보

인증서가 없는 동안 가능한 우선순위는 다음과 같다. 이번은 검토 전용이므로 아래 코드/테스트 변경은 후속 작업 제안이다.

1. F1/F2/F3의 순수 Python 실패 주입을 `tests/test_runtime_spike.py`에 회귀로 옮기고, controller 소유권과 등록/정리 단계를 최소 수정한다. 각 단계에서 실제 command는 fail-closed mock으로 차단한다.
2. F4/F5/F6의 현재 helper/ACK 대응, 두 오류 보존, 손상 evidence 보존, 부분 제거 후 재시도를 검사한다. 파일 시험은 새 0700 UUID 임시 root에 한정한다.
3. F7의 typed response 검사와 rg 경계 누락 사례를 추가한다. Swift의 설치 symlink/FIFO 회귀가 이미 있다는 사실을 반영해 중복 검사만 늘리지 않는다.
4. 별도 작업 범위가 정해지면 위 익명 XPC seam으로 drain 순서를 확인한다. certificate-free 결과는 live gate와 별도로 기록한다.
5. 인증서 준비와 실제 등록은 사용자 재개 요청 뒤에만 한다. 그 전에는 실제 ACK·재등록 안정성 통과, G1 진입으로 상태를 바꾸지 않는다.

이번 감사 실행 명령은 다음과 같다. 일회용 스크립트·합성 파일은 정리 완료했으므로 **이 경로를 지속적인 테스트 명령으로 사용하지 않는다.** 전체 50개 검사는 저장소 회귀 테스트에 추가되지 않았다. 위 finding마다 입력·예외·관찰 호출을 기록했으며, 후속 회귀 작성 시 이를 사용한다.

```sh
python3 -B /private/tmp/ploc-g05-offline-audit-e55909d9-f4b2-4527-aba1-fc0ec5fd9645/audit.py
# Ran 50 tests in 0.132s / OK
# failures=0, errors=0, skipped=0
# audited_source_unchanged=true
```

주요 감사 시나리오명:

| 검토 지점 | 재현 시나리오 |
|---|---|
| F1 | `communicate_timeout_leaves_controller_unreaped`, `go_file_failure_skips_communicate_and_reaping`, `keyboard_interrupt_during_communicate_not_reaped`, `controller_timeout_plus_residual_ps_preserves_files_masks_reason` |
| F2 | `register_timeout_has_no_automatic_cleanup`, `register_malformed_or_missing_ok_has_no_cleanup`, `post_registration_status_corruption_has_no_cleanup`, `registration_keyboard_interrupt_has_no_cleanup` |
| F3 | `cleanup_status_failure_blocks_unregister_preserves_artifacts`, `cleanup_corrupt_service_events_blocks_unregister`, `record_failure_during_drain_failure_blocks_unregister`, `cleanup_interrupt_during_drain_skips_unregister` |
| F4 | `old_root_ack_does_not_hide_current_missing_ack`, `new_service_generation_same_root_old_ack_skips_drain` |
| F5 | `cleanup_exception_masks_primary_error_in_saved_reason`, `malformed_evidence_is_overwritten_by_main_error_record` |
| F6 | `partial_removal_leaves_bundle_without_root`, `partial_deletion_cannot_retry_when_root_is_missing` |
| F7 | `ready_false_ok_is_accepted_by_operation_only`, `probe_missing_pid_is_accepted_with_uid`, `call_accepts_truthy_nonboolean_and_wrong_operation`, `nonzero_registration_exit_with_ok_true_is_accepted` |
| 정상/방어 대조군 | `run_then_cleanup_full_mock_order`, `requires_approval_returns_three_keeps_pending_state`, `helper_only_cleanup_keeps_failure_after_removal`, `rg_synthetic_filesystem_regular_symlink_fifo_missing_permission` |

감사 스크립트 SHA-256: `a26d376bbe7bfe42b583e7031d86ae0ca2de12cf7204fa8e27bb2d96a00ddee5`.

조사한 소스/테스트/스크립트 10개의 SHA-256은 감사 전후 동일했다. 주요 판정 대상 버전은 다음과 같다. 병렬 작업의 이후 변경과 구분하기 위한 로컬 내용 지문이며 commit 식별자가 아니다.

| 파일 | SHA-256 |
|---|---|
| `tools/runtime_spike.py` | `fea1f5e4dcdd3ba3daeec24e4e1b24b0b6eb66376bcdc727fe348b27a9d3472e` |
| `tests/fixtures/runtime/spike/SpikeMain.swift` | `24563de7afbef3968996095f5b8124d8e543e655d6eb5566f0ce5275be7c90e8` |
| `Sources/PlocRuntime/RuntimeLaunchEnvironment.swift` | `edbb07054606e2fd14911951c91ff09d4bed15a0b722cce38d38b07a54cf6aad` |

실제 서명·등록/해제·named XPC·OS 승인·앱 UI·모델 호출·개인 데이터 검증은 전부 미실행이다. 이번 결과로 기존 [G0.5 validation](m7-r1-g05-validation.md)의 live 미통과 판정을 변경하지 않는다.

문서 검증: 내부 링크 19개 존재, 코드 fence 균형·후행 공백 오류 0, Python AST 검사 및 `git diff --check` 통과. 조사 대상 10개 파일의 내용 지문 동일을 재확인했다. 생성한 두 0700 감사 root는 소유권·정확한 파일 목록을 확인한 뒤 소유 파일만 제거했고 두 root의 부재를 확인했다. 다른 병렬 세션의 산출물은 수정하지 않았다.
