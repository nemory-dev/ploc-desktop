# M7 A3 후속 — workspace client·정확한 paging·전체 호환 archive

작성일: 2026-10-25 KST. 실제 모델 호출 없이 임시 합성 저장소·Git·provider fixture로 검증한다. 일반 앱과 개인 저장소의 기본 모드는 legacy다.

## 2026-11-14 대형 스냅샷 시험의 시작 명령 응답 지연

- 기존 실패의 `RuntimeWorkspaceCommandFailure`에 명령 ID가 있었다. 대형 snapshot의 `payloadTooLarge` 응답과 페이지 조회 뒤 전송한 `.start`의 execute 응답에서 실패했다. 새 관측에서 execute 왕복은 단독 0.392초, 기본 동시 2.421초였다. 기본 동시의 2.344초는 두 번의 직렬 Git 상태 캡처였고 요청은 약 10ms에 서버에 도착했다. 이 무주입 기본 동시는 대상을 포함해 전체 553 통과·실제 CLI 2 건너뜀이었다.
- 12개×100,000바이트 이력을 유지하고 합성 Git 호출마다 240ms를 추가했다. 클라이언트의 3초 타이머가 먼저 동작했고 서버는 호출 뒤 약 4.646초에 원래 ID를 접수했다. 늦은 reply도 도착했고 같은 연결의 원래 ID 조회에서 `observed`, 실행 파일의 효과 파일에서 `x` 한 개를 확인했다. 타이머와 별개인 XPC 전송 오류는 이 대조에서 관측되지 않았다. 과거 실패에는 당시 타이머/서버 시각이 없다.
- 첫 캡처의 결과에서 쓴 값은 canonical Git 루트뿐이었다. 이를 루트 조회로 바꿔 시작 경로의 Git 호출을 16회에서 9회로 줄였다. 작업 공간 잠금 뒤 전체 상태·diff·미추적 파일 근거를 캡처하고 루트 일치를 확인한다. XPC 3초 기한, 1 MiB 응답 제한, command ID·receipt·재전송 계약은 그대로다.
- 같은 하위 폴더 fixture와 240ms 지연에서 수정 전 `connectionLost` 1개 실패(3.353초), 수정 후 1개 통과(5.213초)였다. 테스트 전체 시간에는 명령 응답 뒤 최종 Git 캡처와 수거가 포함된다. fixture에는 0700 하위 폴더에서 시작해 루트의 변경 근거, 원래 receipt, 실행 효과 1개를 검사하는 회귀를 남겼다. 임시 지연과 시각 계측은 제거했다.
- 임시 지연을 제거한 최종 관련 Swift 55개 통과(55.577초), 전체 기본 동시 555개 중 553 통과·실제 CLI 2 건너뜀·실패 0(84.745초). 대상은 전체에서 3.519초에 통과했다. 승인 p99는 70.867/64.896/85.278ms였다. Python 118 통과·실제 연동 2 건너뜀, `scripts/build-macos.sh`로 macOS release 앱·helper 빌드 및 서명 검증을 완료했다.
- 실행별 로그는 `/private/tmp/ploc-xpc-snapshot-20261114.1HQmpk`의 `trace-alone.log`, `trace-full.log`, `controlled-red.log`, `matched-red.log`, `matched-green.log`, `final-related.log`, `final-full.log`에 있다.

## 2026-11-05 병렬 XPC 시험의 파일 복원 시점

병렬 작업 화면 시험은 Codex 합성 실행 파일을 손상시킨 뒤 시도하고, 원본으로 복원해 다음 작업을 실행한다. 기존 시험은 화면에 오류가 있고 작업 목록이 비어 있으면 파일 검증이 끝났다고 판단했다. 기본 동시 실행에서 첫 요청은 `connectionLost`, 두 번째 요청은 다른 ID의 `workspaceBusy`였다. 직접 호출 대조에서 첫 응답은 `invalidScope`였다.

- 합성 서버가 첫 파일 검증을 시작한 뒤 응답 기한을 넘도록 보류했다. 기존 시험은 첫 응답이 시간 초과된 뒤 파일을 복원했다. 서버는 복원된 바이트를 읽었고, 첫 ID의 receipt는 `written`, 두 번째 ID는 `notFound`였다. 과거 실행 전체에 이 접수 순서가 같았다고 단정할 수는 없다.
- 시험의 검증 클로저에서 실제 바이트 불일치를 기록하고, lane의 작업 종료·빈 작업 목록·활성 run 부재·첫 ID의 receipt 부재를 확인한 뒤 파일을 복원한다. 관측용 대기는 5초로 제한했다. 제품의 파일 검증, 3초 IPC 기한과 원래 명령의 재전송 정책은 기존 동작을 사용한다.
- 같은 시점에 검증을 해제한 대조에서 수정 전에는 정상 바이트를 읽어 XPC 검사 4개가 실패했고, 수정 후에는 손상 바이트를 거절해 직접 호출·XPC 두 조건이 모두 통과했다(1개 매개변수화 시험, 11.006초). 임시 지연과 로그를 제거한 최종 기본 동시 실행에서도 대상 시험이 통과했다(33.016초).
- 대조 자료는 `/private/tmp/ploc-p99-writer-20261105/`의 `projection-controlled.log`, `projection-equal-{red,green}.log`, `xpc-observed-full/`, `fixed-full/`에 있다. 전체 회귀 상태와 별도 실패는 [승인 지연·전체 동시 대조](m7-a3-output-validation.md#2026-11-05-승인-지연-추적과-전체-동시-대조)에 기록한다.

## 구현 범위

- `RuntimeWorkspaceClient`가 `RuntimeHost`를 통해 읽기·단일/병렬 mutation·승인·입력·중단·출력 삭제를 전달한다. 기존 `AgentWorkspaceModel`/`ParallelWorkspaceModel`의 선택·초안·표시는 MainActor에 남고, 숨김 합성 경로의 mutation은 facade를 거친다. 엔진 직접 호출은 로컬 초기화·명시 Quit의 수명 관리다.
- UI 폴더 경로의 repository UUID 등록은 trusted local `RuntimeOperationsHost.registerRepository`다. canonical 임시 경로·소유권·권한을 확인하고 같은 경로에는 같은 ID를 반환한다. wire에는 등록·CLI/argv/env·임의 파일 API가 없다.
- `workspacePage`는 정렬 JSON 문서의 최대 256 KiB 원시 byte를 반환한다. envelope/base64 포함 1 MiB 한도는 유지한다. UTF-8/ANSI·응답·출처·patch를 조용히 자르지 않으며 문서가 완성된 뒤 decode한다.
- cursor는 storage/workspace/epoch/revision/event sequence/route와 문서 전체의 길이 구분 SHA-256·document index·byte offset에 고정한다. 읽기 전후 commit이 다르면 partial 전체를 버린다. client는 순수 읽기만 최대 3회 시도하고 같은 위치 반복·잘못된 offset·다른 scope·이전 epoch/revision을 거절한다.
- `workspaceScope`는 원문 없는 ID/revision/event sequence만 반환한다. 첫 페이지의 `RuntimeWorkspaceStatus`는 run ID/세대/명령 ID/상태/PID/출력 coverage·승인만 반환한다. 긴 목표·응답·provider log 경로를 별도 전체 snapshot으로 다시 보내지 않는다. client의 `snapshot` 속성은 이 명시적 상태 요약이며, 정확한 목표/응답/근거는 task 문서에 있다. 기존 전체 `snapshot`/`workspaceState`의 크기 초과 거절은 유지한다.
- client 조립은 문서별 64 MiB·전체 128 MiB·4096문서로 제한하며 초과는 명시 실패다. 대규모 저장소의 선택 문서만 가져오는 목록/summary UI와 성능 gate는 후속이다. 현재 host는 각 페이지에서 정본을 다시 읽고 encode/hash하므로 대형 기록의 지속 갱신 비용을 검증 완료로 보지 않는다.
- 원래 command ID와 전체 payload hash·scope·최종 revision 검사·접수 원자성은 유지한다. 명령 자동 재실행·새 UUID 감싸기·메모리 receipt cache는 없다. UI의 ‘명령 접수 확인’은 보관한 같은 ID의 receipt 조회다.
- 접수 이후 오류는 `RuntimeWorkspaceCommandFailure`에 호출 당시 ID와 원인만 담는다. 뒤의 명시 요청이 `lastCommandID`를 바꾸더라도 이전 오류의 조회 대상은 바뀌지 않는다. 명령 payload/원문·비밀값을 오류에 보관하지 않는다.
- root와 lane client는 한 handshake를 공유해 다른 lane을 처음 열 때 기존 입력 lease를 초기화하지 않는다. raw 입력은 기존 sequence/lease와 replay 방어를 유지한다.
- `RuntimeRollbackArchive`는 trusted local API다. 두 facade의 접수 중 명령이 없을 때 새 mutation을 잠시 차단하고, 두 저장소의 실행/통합/UNKNOWN/미해소 PID·저장 상태·원본을 함께 검사한다. 새 경로의 single/parallel archive를 각각 decode/readback하고 두 저장소의 revision·원본을 다시 검사한 뒤 검증 manifest를 쓴다.
- archive 실패는 runtime 경로를 유지하고 명령 처리를 다시 허용한다. 부분 사본은 `rollback-incomplete`가 남는다. 원본 덮어쓰기·자동 downgrade·legacy writer 활성화는 없으며, 원래 journal/receipt·원본은 보존한다. 기존 호환 export 계약대로 raw output은 사본에서 제외하고 assistant 응답·hash·patch·worktree 절대 경로는 유지한다.

## 확인한 실패 경계

- 새 page/client/화면 연결/archive API의 미구현 실패를 확인한 뒤 같은 회귀로 수정했다. 최초 Swift 실행의 홈 캐시 쓰기 제한과 sandbox 안에서 기존 oversized 회귀도 `storageBlocked`였던 환경 실패는 제품 RED와 구분했다. 쓰기 가능한 cache와 sandbox 밖 합성 실행에서는 기존 회귀가 통과하고 새 API만 `unsupported`였다.
- 큰 한국어·ANSI 문서의 exact 복원, 잘못된/오래된 cursor, 반복 cursor, 접수 후 응답 유실의 실행 1회·같은 ID 조회, 로컬 repository 등록/symlink 거절, root/lane handshake 1회를 확인한다.
- 합성 run 12개의 각 100000 byte 목표로 기존 XPC `snapshot`이 `payloadTooLarge`인 상태를 만들었다. 새 status/page 읽기와 새 command scope는 성공하고 정본의 12개 전체 목표는 보존한다. 최초 보존 assertion은 최신 run이 맨 앞에 오는 정렬을 잘못 가정해 실패했으며, 순서에 의존하지 않고 보존한 12개 전체를 검사하도록 고쳤다.
- 같은 단일 UI의 시작→재개→교차 검토→원래 세션 수정·경험 확인·출력 삭제, 승인 재접속·결정 중복 효과 0, PTY detach/replay/오래된 callback/정확한 END 1회를 in-process/XPC에 적용한다.
- 같은 병렬 UI의 lane hash 방어·확인→통합→검토→재구성→이전 검토 읽기를 양쪽 transport에 적용한다. XPC handler는 caller TaskLocal을 상속하지 않으므로 테스트 주입 adapter 안에서 정확 fixture/launcher만 허용한다. production 실행 정책은 변경하지 않는다.
- 형제 lane의 준비/출력이 공통 revision을 바꾸면 다른 lane의 접수를 거절한다. 자동으로 최신 revision/새 ID로 바꾸지 않는다. 새 동작은 실패 안내를 보인 뒤 사용자가 명시적으로 실행한다. 자동 두 lane 시작에서 이 거절이 발생할 수 있어 전체 병렬 UX gate를 닫지 않는다.
- 전체 archive의 성공/readback·원본 불변, 두 번째 저장소 export 실패 후 미완료 표시·두 facade 재사용, UNKNOWN의 사본 생성 전 차단을 확인한다.
- 실행 중 병렬 Quit에서 실제 프로세스를 수거했는데도 분리된 자식 화면의 cached active ID 때문에 실패로 표시하던 회귀를 RED→수정했다. 자식 client는 detach만 하고 로컬 root의 실제 drain 결과로 종료를 판단한다. 같은 PID의 생존 전제와 종료 뒤 PID 부재를 검사한다.

## 수정 파일

| 책임 | 파일 |
| --- | --- |
| scope/page/status DTO·wire | [workspace 계약](../Sources/PlocRuntimeProtocol/RuntimeWorkspaceContracts.swift), [Host](../Sources/PlocRuntimeProtocol/RuntimeHost.swift), [envelope](../Sources/PlocRuntimeProtocol/RuntimeContracts.swift), [XPC](../Sources/PlocRuntimeProtocol/RuntimeXPC.swift) |
| client·등록·paging | [client](../Sources/PlocRuntime/RuntimeWorkspaceClient.swift), [facade](../Sources/PlocRuntime/RuntimeOperationsHost.swift) |
| 전체 호환 archive | [coordinator](../Sources/PlocRuntime/RuntimeRollbackArchive.swift), [단일](../Sources/PlocRuntime/RuntimeWorkspaceEngine.swift), [병렬](../Sources/PlocRuntime/RuntimeParallelEngine.swift) |
| 화면·접수 확인·Quit | [단일 모델](../Sources/PlocDesktop/AgentWorkspaceModel.swift), [병렬 모델](../Sources/PlocDesktop/ParallelWorkspaceModel.swift), [단일 화면](../Sources/PlocDesktop/TaskWorkspaceView.swift), [병렬 화면](../Sources/PlocDesktop/ParallelWorkspaceView.swift) |
| 합성 회귀 | [client/wire](../tests/PlocRuntimeTests/RuntimeOperationsTests.swift), [archive](../tests/PlocRuntimeTests/RuntimeParallelTests.swift), [화면](../tests/PlocDesktopTests/RuntimeWorkspaceProjectionTests.swift) |

## 검증과 남은 gate

최종 Swift 전체는 **372개 집계/370 pass·실제 CLI 2 skip(211.580초), 실패 0**이다. 최종 소스의 Python은 **120개/118 pass·2 skip(0.767초)**, iOS 독립 package는 **25 pass(0.005초)**이며 iOS 17 target/Simulator 18.1 SDK의 공유 계약·client·SwiftUI·예제 컴파일은 exit 0이다.

최종 release 앱 **33.52초**/helper **1.03초**/launcher **0.06초**, 기존 로컬 ad-hoc strict 및 추가 deep/strict 서명은 exit 0이다. helper 직접 AppKit/SwiftUI/SwiftTerm 의존성은 0이고 합성 runtime test/ui root를 사용하는 잔존 프로세스는 0이다. 서비스 등록이나 실제 모델·계정/보안 설정은 실행하지 않았다.

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  CLANG_MODULE_CACHE_PATH=/private/tmp/ploc-client-clang-cache \
  SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/ploc-client-swift-cache \
  swift test --disable-sandbox --cache-path .build/SwiftPMCache \
    --config-path .build/SwiftPMConfig --security-path .build/SwiftPMSecurity --no-parallel
python3 -m unittest discover -s tests -v
swift test --package-path mobile/ios
bash mobile/ios/scripts/verify-ios-sdk.sh /private/tmp/ploc-client-ios-sdk-final
bash scripts/build-macos.sh
```

캐시/sandbox 제한은 합성 실행 환경에서 구분했다. 첫 iOS SDK 실행도 `sandbox_apply: Operation not permitted`로 Observation macro가 실패했으며 동일한 최종 소스를 sandbox 밖에서 재컴파일해 통과했다. 제품 `ReviewSandbox`/실행 allowlist·정책을 완화한 결과가 아니다. 최종 수정 전 Swift369 통과(208.936초)는 `ploc-client-full.log`이며 최종 결과에 섞지 않는다. 집중 24/25 통과와 마지막 경계 3 통과도 전체 gate 대신 사용하지 않는다.

로그는 `/private/tmp/ploc-client-full-final.log`, `ploc-client-python-final.log`, `ploc-client-ios-final.log`, `ploc-client-ios-sdk-final.log`, `ploc-client-build.log`다. RED와 중간 결과는 `ploc-client-*-red*.log`, `ploc-client-focused*.log`, `ploc-client-last-boundaries.log`에 분리한다. 문서/ctx·링크·공백 검증을 수행하며 기존 미커밋/untracked를 보존했다. commit/push/PR은 하지 않았다.

- 네이티브 UI 도구는 Mac 잠금으로 앱 접근에 실패했다. 사용자에게 잠금 해제를 요청했으며 삭제 dialog·일반 화면·닫기/재열기·명시 Quit의 이번 native 확인은 미완료다. 이전 native 결과를 새 client 경로의 결과로 표시하지 않는다.
- 호환 archive는 구현·합성 gate이며 UI 모드 전환/실제 개인 저장소 rollback을 활성화한 것이 아니다. G4a/G4b 전체와 개인 저장소 전환은 열어 둔다.
- iOS는 공유 Foundation DTO/schema 1~6 읽기와 합성 client 호환을 검증한다. 실제 Mac 연결·페어링/relay/E2EE·모바일 고수준 mutation UI는 없다. Android/Kotlin 우선은 유지한다.
- 실제 모델·개인 원문/DB·credential·인증서/키체인/계정/보안 설정·서비스 register/unregister·외부 relay/요금/공개 listener·commit/push/PR은 실행하지 않는다.
