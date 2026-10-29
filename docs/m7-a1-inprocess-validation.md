# M7 A1 — 앱 내부 공통 엔진 첫 구현과 합성 검증

2026-10-25. [REMOTE-013](context/decisions.md#remote-013-인증서-없는-앱-내부-실행과-향후-서비스-분리)에 따라 인증서/서비스 등록을 앱 내부 구현의 선행 조건에서 분리했다. 사용자는 자체 모바일을 **Android·Kotlin 우선**으로 선택했다.

## 변경과 실제 적용 범위

- [공통 계약](../Sources/PlocRuntimeProtocol/RuntimeExecutionContracts.swift): storage/workspace/epoch/revision, command ID/hash, receipt delivery, run generation/프로세스 정체성, snapshot/event page. wire에 실행 파일/argv/env를 받지 않는다.
- [InProcessRuntimeHost](../Sources/PlocRuntime/InProcessRuntimeHost.swift): UI/transport와 무관한 actor가 단일 writer·명령 접수·준비/GO/수거/중단·drain 수명을 소유한다. 같은 ID/동일 payload는 receipt 조회만 하며 새 프로세스를 만들지 않는다. 바뀐 payload·오래된 epoch/revision·다른 scope는 차단한다.
- [RuntimeJournal](../Sources/PlocRuntime/RuntimeJournal.swift): 별도 SQLite schema 1의 metadata/runs/receipts/events. receipt/run/revision/event를 같은 transaction으로 저장한다. dispatch intent commit 뒤에만 GO를 보내고, GO 이후 불확실성은 UNKNOWN으로 남긴다. 미완료 기동 복구는 UNKNOWN/quarantine이며 자동 spawn/kill하지 않는다.
- [실행기 경계](../Sources/PlocRuntime/SyntheticRuntimeExecution.swift): trusted host 측 `RuntimeExecution`/`PreparedRuntimeExecution` 주입. 현재 어댑터는 기존 `OwnedProcess.prepareSynthetic`의 임시 root/launcher/실행 파일 allowlist를 유지한다. `start/stop`은 동기 호출이므로 최종 세대 검사와 GO 사이에 actor hop이 없다.
- WAL/FULL/fullfsync/checkpoint_fullfsync/FK readback, 0700 root/0600 DB·WAL·SHM, symlink/hardlink/다른 소유권 차단, backup 제외 설정/readback와 디렉터리 fsync를 적용한다. 시스템 CSQLite를 PlocRuntime에 직접 연결하며 외부 패키지는 추가하지 않는다.
- 출력은 **합성 자식 수거 후** stdout/stderr 각각 최대 1 MiB를 32 KiB chunk/256 KiB 이하 page로 조회한다. 잘린 출력은 `outputTruncated=true`, run은 failed로 표시한다. 현 개발 경로는 자식 수거 timeout 5초, root 하나/workspace 하나, 최대 run 64개/receipt 256개이며 초과 시 quotaExceeded다. 자동 삭제는 없다.
- 기존 서비스 `RuntimeCoordinator`는 bootstrapOnly를 유지한다. 데스크톱 단일/병렬 UI·Codex/Claude 소유권·AgentTasks JSON·원문 DB·build 스크립트는 이번에 전환하지 않았다. 새 엔진은 **명시한 임시 합성 root에서만** 만들 수 있으며 앱 첫 실행에서 활성화되지 않는다.

## 실패 재현과 보완

[고정 회귀](../tests/PlocRuntimeTests/InProcessRuntimeTests.swift)는 실제 SQLite 파일·소유 합성 자식과 gate를 사용한다. 서비스/모델/개인 데이터는 사용하지 않는다.

| 단계 | 실제 확인 |
|---|---|
| 최초 RED | 새 host/DTO 부재로 컴파일 실패. assertion 실패와 구분한다. sandbox compiler cache 오류는 별도 환경 실패로 기록했다 |
| 최초 실행 | 5개 시험이 invalidScope로 실패. Foundation이 기존 `/private/var` 경로를 standardizedFileURL에서 `/var`로 바꾸는 것을 짧은 별도 Swift 실행으로 확인하고 canonical 입력 비교를 수정했다 |
| 기본 GREEN | 동일 명령/재접속 spawn 1회, scope/revision/hash 충돌, 동시 시작, reopen receipt, writer/symlink/corrupt 차단 5개 통과 |
| 저장/취소/출력 확장 | receipt INSERT trigger 오류에서 receipt/run/event/revision 원자 rollback, 준비 중 취소 GO 0, 900,000/1,100,000 byte 출력 page/명시 truncation, seeded crash 경계의 UNKNOWN·자동 spawn 0을 검사했다 |
| 추가 RED | 저장 실패 뒤 explicit stop이 실행되지 않음 1건, tail event 삭제의 빈 성공/순번 재사용 2건, symlink lock 디렉터리 수용/외부 lock 생성 2건으로 14개 시험 중 단언 5개 실패 |
| 보완 | scoped stop은 저장 오류에도 수거하고 성공 receipt 없이 원래 저장 오류를 반환한다. AUTOINCREMENT high-water로 순번 재사용을 막고 누락은 storageBlocked로 처리한다. lock 디렉터리를 취득 전에 검사한다. 같은 14개 시험 통과 |
| drain RED → GREEN | 준비 대기 중 두 번째 shutdown이 수거 전에 반환하는 실패를 재현했다. draining/closed와 waiters를 분리해 모든 호출이 같은 수거를 기다리게 했다. dispatch commit 실패의 GO 0/child 수거도 확인했다 |
| 그룹 종료 RED → GREEN | 부모 수거 뒤 잔존 합성 자식이 있어도 stop=true인 실패 1개를 추가 재현했다. 새 어댑터의 stop은 부모 수거와 그룹 소멸을 모두 요구한다. 테스트는 해당 자식의 start time/PGID를 확인해 별도로 수거하며, 이전 PGID만으로 자동 signal하지 않는다 |
| 최종 집중 | **36개 통과, 실패 0, 4.667초.** 새 엔진 17개 + 기존 RuntimeBootstrapTests/RuntimeSpikeDrainTests 19개. parameterized 입력 수와 시험 함수 수를 합산하지 않는다 |

재시작 복구는 durable active/dispatching 행을 직접 seed한 경계 시험이다. 실제 프로세스 crash/전원 차단·저장 매체 고장을 검증했다고 확대하지 않는다. 저장 실패 시험은 실제 SQLite trigger의 ABORT이며 물리 디스크 full 실기는 아니다. 잠금/symlink 검사는 같은 사용자 악의적 경합 전체에 대한 보안 증명이 아니다.

## 전체 검증

- Python: **120개 실행, 118개 통과/2개 skip, 실패 0, 0.812초.** process_guard 유지.
- 최종 Swift 전체: **269개 집계, 267개 통과/실제 CLI 2개 skip, 실패 0, 127.859초**. 마지막 그룹 종료 판정 보완을 포함한다. 직전 268개 집계/136.056초는 보완 전 결과로 구분한다. compiler error/warning은 없었다.
- 최종 release: `scripts/build-macos.sh` exit 0. 앱 3.12초·runtime helper 3.10초·launcher 0.06초, 번들/helper의 기존 로컬 ad-hoc 서명·strict 검증 통과. Apple 발급 identity나 서비스 등록 성공은 아니다.
- UI 분리: Runtime/Protocol 소스의 AppKit/SwiftUI/SwiftTerm·MainActor 직접 의존성 0, 최종 helper `otool -L`에도 직접 UI framework 0. 실제 CLI 어댑터/UI 이전 완료를 뜻하지 않는다.
- 문서/맥락/공백: shell 구문 3개·ctx status·문서 11개/내부 파일 링크 283개/코드 fence·tracked diff와 직접 변경 Swift 6개 공백 검사 통과.

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  python3 -m unittest discover -s tests -v
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

로컬 비공유 실행 로그는 `/private/tmp/ploc-a1-*.log`다. Swift 캐시 접근을 위한 로컬 실행 권한을 사용했고 실제 CLI opt-in은 모두 해제했다. 생성한 합성 root/child/FD는 테스트가 수거한다. 서비스 등록/인증서·키체인/보안 설정·spike prepare/run/cleanup·외부 네트워크/배포·commit/push/PR은 실행하지 않았다.

## 남은 동작과 다음 구현 단위

A1은 서비스로 옮길 수 있는 공통 엔진의 첫 단위이며 모바일 연결 완료가 아니다.

1. A2: Codex/Claude 어댑터의 UI 의존성을 제거하고 이 엔진으로 연결한다. 승인 full scope/typed wire ID/현재 provider writer의 최종 검사·secret 비저장·정확한 세션 재개·live 출력/PTY와 복구/예산을 검증한다. A1의 `answerApproval`, `terminalInput` 등 미지원 명령은 unsupported이며 승인 전달/늦은 승인 방어가 완성된 것이 아니다.
2. A3: 단일/병렬·경험/검토/인계의 저장 writer를 통합하고 legacy import/rollback을 합성 검증한다. 개인 저장소 전환 전 별도 확인한다. 창 닫기는 앱 유지, 명시적 앱 종료는 drain/엔진 종료로 구분한다. 현재 앱은 마지막 창을 닫으면 종료되는 기존 동작이다.
3. R2/R3: Android·Kotlin 앱, 검증된 암호화 프로토콜/키 보관·기기 grant/회수·중계/재연결을 구현한다. 공급자/리전/예산·UI 프레임워크는 미확정이다. 외부 배포/요금·실제 기기 검증은 별도 경계다.
4. S: 기존 G0.5 인증서/실제 등록·상호 인증/drain ACK와 서비스 부모/TCC 실기를 통과한 후 같은 엔진을 별도 프로세스에서 소유한다. 보류된 서비스 실기는 재개하지 않았다.

앱 완전 종료 시 연결/실행 유지, 화면 잠금 중 새 Ploc 실행, 잠자기/덮개 닫힘 지원은 이번 합성 결과로 보장하지 않는다. 새 엔진의 `ready`는 합성 엔진 준비 상태이고 실제 CLI 인증·사용자 목표 완료·모바일 도달 성공이 아니다.
