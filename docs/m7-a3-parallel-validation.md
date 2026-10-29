# M7 A3 후속 — 병렬 정본과 숨김 합성 UI

작성일: 2026-10-25 KST. CLI 어댑터·승인·앱 UI 이전의 후속 구현이다. 같은 checkout의 모든 기존 미커밋/untracked를 보존한다. 실제 모델·개인 저장소·서비스 등록·외부 relay·Git 배포 작업은 포함하지 않는다.

## 구현 범위

- `ParallelWorktreeManager`에 `ParallelManifestStore`를 주입한다. 일반 앱은 기존 JSON 경로를 유지하고, 숨김 합성 모드는 `RuntimeParallelEngine`의 DB adapter를 사용한다. manager의 작업 중 재진입도 차단한다.
- 별도 runtime journal만 schema 4로 이전한다. `parallel_manifest`, `parallel_import`, `parallel_events`를 추가한다. stage manifest·전체 revision·변경 event를 같은 transaction에서 저장한다. event에는 manifest hash·group stage·통합 경로·patch hash만 담으며 매번 binary patch 전체를 복제하지 않는다. 원문 DB migration은 없다.
- 병렬 group의 모든 lane·현재/이전 통합 검토는 **공통 host와 하나의 journal**을 사용한다. workspace별 실행/출력/승인/경험 projection을 분리한다. 실제 프로세스는 엔진이 소유하고 UI는 새 lane JSON writer나 provider process를 만들지 않는다.
- 두 lane의 동시 시작은 worktree 검증을 공유한다. 한 lane 중단은 형제를 중단하지 않는다. group 생성/통합/복구/export는 실행·준비·미확인 프로세스와 경합하지 못하게 한다.
- 확인된 최신 task/run·실제 provider·현재 지문을 다시 검사해 두 patch를 고정한다. 적용 intent와 cursor는 DB에 먼저 저장한다. 중간 연결/저장 실패 뒤 자동 재적용하지 않고 `attention`으로 읽어 새 공간에 고정 patch로 복구한다. 기존 충돌 해결/stage 후 계속하기와 이전 경로 보존 알고리즘을 재사용한다.
- 원문 manifest와 모든 알려진 lane/review `tasks.json`을 하나의 import transaction에서 저장한다. source 경로/hash/count, 합계 64 MiB, ID 중복·경로·불변 patch·미해소 PID를 검사하고 정렬한 legacy storage lock을 수명 동안 보유한다. 알 수 없는 task store·symlink·읽기 오류는 생략하지 않고 차단한다. DB commit 후 marker 누락은 재조정하고 marker만 있으면 import를 차단한다.
- 시작/입력/승인과 준비 뒤 GO 직전에 원문 전체 hash를 다시 검사한다. 새로 만든 작업 공간은 0700으로 보호한다. 기존 소유자/임시 root/명령 실행 정책/정확한 launcher allowlist를 완화하지 않는다.
- `exportLegacy(to:)`는 실행·준비·UNKNOWN이 없는 때만 새 경로에 호환 manifest와 모든 lane/이전 review JSON을 만든다. 기존 decoder로 재읽고 raw output을 제외한다. 실패 시 incomplete marker가 남는다. worktree의 원래 절대 경로를 보존하는 **호환 archive**이며, 다른 경로에서 즉시 실행하거나 원문을 덮는 자동 downgrade는 아니다.

## 화면과 합성 fixture 경계

숨김 옵션은 [단일 경로 문서](m7-a3-workspace-validation.md)의 네 옵션과 임시 `--storage-directory`를 그대로 사용한다. 병렬 화면은 같은 임시 root 안의 clean Git 프로젝트만 받는다. 설정한 두 fixture는 선택한 프로젝트 안에 **추적된 실행 파일**이어야 하며 worktree의 같은 상대 경로/동일 byte hash만 허용한다. 앱이 fixture를 임의로 복사하거나 설치 CLI를 탐색하지 않는다. 테스트에서는 각 worktree fixture 경로까지 정확히 grant해야 한다.

`ParallelWorkspaceModel`은 선택/초안·상태 projection을 유지한다. group mutation·사용자 확인 정본·lane 실행·이전 검토 읽기는 엔진으로 보낸다. lane의 `AgentWorkspaceModel`은 이미 엔진이 소유한 workspace를 주입받으며 legacy store를 열어 쓰지 않는다. 일반 앱/개인 저장소는 자동 전환하지 않는다.

창 닫기와 명시 Quit는 다르다. 숨김 모드의 창 닫기는 앱/실행을 유지하고 명시 Quit는 공통 host의 모든 소유 실행을 drain/수거한다. 앱 완전 종료 후 실행 유지, 잠금/잠자기, 실제 모바일 연결은 보장하지 않는다.

## 재현과 검증

- 새 테이블 count가 1인 RED를 확인한 뒤 schema 4에서 4로 통과했다.
- Git 생성 worktree의 권한이 0700이 아니어서 합성 실행이 거절되는 문제를 권한 단언 RED로 확인했다. 새 소유 worktree만 0700으로 만들었다.
- 두 lane 동시 검증이 manager의 재진입 방어에 걸리는 실패를 관측했다. 검증 Task를 공유한 뒤 같은 동시 실행을 통과했다.
- 실제 합성 자식 두 PID·공통 storage ID·lane별 task/run, 한 lane 중단/형제 생존/명시 종료 수거를 확인한다.
- import 중 DB 오류에서 task/import/manifest 부분 commit 0, stage event 오류에서 manifest/revision 동시 rollback, 원문 hash와 legacy lock 보존을 검사한다.
- `git apply` 직후 cursor 저장에 DB 오류를 주입했다. 이전 통합 공간에는 첫 patch만 남고 재시작은 두 번째 patch를 자동 적용하지 않는다. 새 공간에서는 보존된 두 patch로 복구한다.
- 실제 합성 Codex RPC/Claude adapter를 쓰는 화면 모델에서 두 lane 실행→확인→통합→읽기 전용 검토→새 통합→이전 검토 읽기를 확인한다.
- 큰 추적 binary patch는 정상 저장됐으나 재읽기에서 wire용 1 MiB 한도로 막히는 RED를 확인했다. journal의 병렬 manifest 읽기만 기존 64 MiB 저장 한도에 맞췄다. wire payload 한도는 유지한다. 최초 untracked 큰 파일 fixture는 기존 64 KiB 미리보기 제한에 걸렸으므로, 추적 binary 변경으로 해당 읽기 경계를 분리했다.
- 다른 lane 이벤트를 제거하면 PTY의 공통 sequence가 끊겨 `conflict`가 되는 RED를 확인했다. 다른 lane의 bytes/승인 내용은 숨기고 원래 cursor는 유지한다. 실제 TerminalView replay에서 Claude 출력만 보이며 gap이 없음을 검사한다.
- iOS가 schema 3·4를 거부하는 RED를 확인했다. 현재 wire DTO와 호환되는 1~4만 허용하고 미래 5는 연결 차단/명령 0을 유지한다. relay/실제 연결 구현은 아니다.

첫 전체는 330개 집계로 통과했고 후속 전체 333개 중 기존 `partialInputIsUnknownAndNeverReplayedAfterRestart`에서 `staleRevision` 1건이 발생했다. fixture는 client 필요 표시 후에도 지연된 UTF-8 후반 출력을 냈다. 이 부분 입력 전용 fixture에서 무관한 지연 출력을 제거해 idle 출력 경계에서 command를 만들도록 보완했다. 별도의 UTF-8 split/replay 회귀·제품 revision 검사·raw 키 자동 재전송 금지·부분 전달 UNKNOWN 단언은 유지한다.

### 최종 실제 결과

- Swift **333개 집계/331 pass·실제 CLI 2 skip, 207.086초**. 새 `RuntimeParallelTests`는 9개 함수/26.027초이며 새 병렬 UI 함수는 13.918초다. 위 부분 입력 전용 회귀는 별도로 **5회 연속 통과**했다. 실패했던 333개 실행과 마지막 성공을 구분한다.
- Python **120개/118 pass·2 skip, 0.767초**. iOS 독립 package **24 pass, 0.006초**, iOS 17 Simulator target의 DTO/client/SwiftUI/예제 SDK 컴파일 exit 0이다.
- release 앱 **40.02초**, helper **1.05초**, launcher **0.06초**. 기존 로컬 ad-hoc/strict 서명 통과, helper 직접 AppKit/SwiftUI/SwiftTerm 링크 0이다. 서비스 등록/계정·인증서 변경은 없다.
- release 앱을 CUA로 조작해 새 병렬 group 생성→Codex 승인→저장된 최종 응답/Git 변경→Claude TerminalView 자동 연결/실제 `END` 입력→각 lane 사용자 확인→두 patch 통합→읽기 전용 통합 검토를 확인했다. 새 통합 구성 뒤 이전 검토 sheet에 `SYNTHETIC INTEGRATION REVIEW`와 당시 변경이 보였다.
- 창 닫기 요청/⌘1 재열기 뒤 동일 앱 PID와 run 3개를 확인했다. 명시 Quit 뒤 앱/합성 자식 잔존 0, native run 3개 모두 `exited`다. Claude 효과는 `END` 한 번이고 Codex 결과도 하나다. 이 실행은 종료된 run의 재열기/종료 확인이며 실행 중 개별 중단/공통 drain은 별도 실제 자식 자동 회귀에서 확인했다. 전체 OS 잠금/잠자기나 전체 M6 화면 검증으로 확대하지 않는다.
- native 실행 중 현재 소유 PID에도 기존 ‘이전 CLI 프로세스’ 안내가 붙는 UX를 관찰했다. 승인/입력은 동작했으며 일반 전환 전 현재 run과 이전 run의 안내를 분리하는 회귀가 남았다.
- 문서 링크/fence·shell/ctx·공백 검사와 C `-Wall -Wextra -Werror` 구문 검사를 확인했다. 소유한 native 임시 fixture만 종료 확인 후 정리했다. 합성 시험 프로세스 잔존 0이다.

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  python3 -m unittest discover -s tests -v
swift test --package-path mobile/ios
bash mobile/ios/scripts/verify-ios-sdk.sh /private/tmp/ploc-g4b-ios-sdk
bash scripts/build-macos.sh
```

최종 로그는 `/private/tmp/ploc-g4b-verification-final.log`, `ploc-g4b-build.log`, `ploc-g4b-python.log`, `ploc-g4b-ios.log`, `ploc-g4b-ios-sdk.log`다. RED와 중간 실패는 `ploc-g4b-*-red*.log`, 이전 전체 실패는 `ploc-g4b-full-final.log`, 부분 입력 5회는 `ploc-g4b-partial-1.log`~`5.log`, native 수거 결과는 `ploc-g4b-native-result.json`에 분리했다.

## 남은 경계

고수준 single/parallel API는 trusted in-process 경로다. wire payload/XPC facade·모바일 원격 mutation 전체가 구현된 것은 아니다. 출력 purge/tombstone/읽기 lease·총 1 GiB/control reserve/부하 지연 gate, 일반 저장소 전환과 실제 구독·서비스 실기 gate는 남는다. 두 UI와 전체 rollback 검증 전 개인 저장소를 자동 활성화하지 않는다. Android/Kotlin 우선과 기존 iOS 독립 package를 유지하며 새 agent/별도 iOS 채팅은 만들지 않았다.
