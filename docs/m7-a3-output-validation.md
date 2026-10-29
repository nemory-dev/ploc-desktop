# M7 A3 후속 — 출력 삭제·읽기 lease·저장 예산

작성일: 2026-10-25 KST. 실제 모델 호출 없이 별도 합성 runtime 저장소만 변경했다. 일반 앱/개인 저장소는 legacy 경로다.

## 구현 범위

- 별도 journal만 schema 5로 이전한다. `output_status`와 run별 event index를 추가하고, schema 4의 출력 byte 수를 migration transaction에서 한 번 계산한다. 원문 SQLite·legacy JSON은 수정하지 않는다.
- run별 `complete/partial/unknown/purged`, 보존/미보존 byte 수, 이유·삭제 command ID·WAL checkpoint 결과를 보존한다. raw byte와 resize는 기존 전역 event sequence를 유지한다.
- 기본 raw 한도는 run당 64 MiB, runtime 저장소 1 GiB, 제어 기록 reserve 16 MiB다. DB 할당 page·WAL·SHM과 미commit 쓰기의 보수적 WAL 여유를 계산한다. 과거에 할당한 DB free page도 파일 크기로 센다. 실제 빈 디스크 공간/OS 오류까지 무손실을 보장하는 예약은 아니다.
- 일반 입력/실행은 기존 256 receipt 한도를 유지한다. 중단·명시 삭제는 별도 여유를 포함한 512 receipt까지 기록할 수 있다. receipt와 재전송 방지 key를 삭제해 용량을 비우지 않는다.
- 출력 transaction이 한도를 넘으면 해당 chunk 전체를 rollback하고 제어 reserve에 누락 범위/이유를 기록한다. 새 입력/실행을 차단하고 producer를 중단한다. reserve에도 기록할 수 없으면 저장 오류로 차단하며 성공 ACK를 만들지 않는다. 종료가 확인된 quota 실패는 `failed + partial`이며 실제 프로세스 미확인 `unknown`과 구분한다.
- `purgeRunOutput`은 full scope·expectedRevision·같은 command ID의 receipt 재사용을 따른다. 실행/UNKNOWN·생존 또는 확인 불가능한 PID/PGID·입력/출력 reader lease가 있으면 거절한다. 작업 기록 확정에 걸친 reader는 시작 접수와 함께 잡고 확정/실패 뒤 해제한다.
- 명시 삭제는 출력 event를 **같은 sequence의 내용 없는 tombstone**으로 바꾸고 snapshot 응답·task 출력/응답·연결된 검토 요청문/경험 발췌·병렬 고정 응답을 비운다. task/run/receipt·출처 해시·불변 patch는 유지한다. 관련 후속 실행은 `outputContentUnavailable`로 차단하고, 오래된 task/manifest 저장으로 원문을 되살리는 것도 거절한다.
- 병렬 확인은 응답 원문 대신 ID/hash/지문을 메모리에 보유한다. 통합 직전에 현재 task를 재검사하고 reader를 확보한다. 삭제된 출처로 통합/재구성/통합 검토를 이어가지 않는다. 관련 현재/이전 검토의 저장 요청문도 비운다.
- 삭제와 tombstone/receipt/revision은 한 transaction이다. `secure_delete=ON`, WAL truncate를 시도하고 `complete/blocked/pending`을 표시한다. SQLite reader가 정리를 막으면 성공으로 꾸미지 않는다. 같은 삭제 command의 명시 재시도는 새 삭제/receipt 없이 checkpoint를 다시 확인한다.
- wire/XPC에 출력 읽기 lease를 추가했다. 연결별 소유권·disconnect/rehandshake·늦은 attach 해제를 유지한다. 이 추가만으로 고수준 workspace/parallel wire facade가 완성된 것은 아니다.
- 숨김 합성 UI에 종료된 run의 삭제 확인과 WAL 정리 상태를 추가했다. 화면/terminal cache도 tombstone에서 비운다. iOS는 공유 DTO 링크를 추가하고 schema 1~5 읽기/미래 6 차단·삭제 cache 무효화만 지원한다. 모바일 삭제 명령 UI·실제 Mac 연결은 추가하지 않았다.

## 재현과 검증

먼저 실패한 assertion/동작을 확인한 뒤 같은 회귀를 통과시켰다.

- 종료된 run의 purge가 `unsupported`인 실패 → scope/revision·영수증·tombstone 구현.
- raw journal 삭제 뒤 task/검토 prompt/경험 발췌가 남고, 오래된 task가 재저장되는 실패 → 사본 제거·출처 해시 유지·후속/재수화 차단.
- 병렬 manifest의 고정 응답이 남는 실패 → 응답 제거·hash/patch 보존·stale manifest 차단. 별도 실제 합성 lane 두 개의 확인 뒤 purge→통합 거절도 확인한다.
- run당 한도에서 chunk가 계속 저장되는 실패 → whole-chunk rollback·정확한 미보존 byte·제어 상태 저장.
- 한도 초과 후 자식이 종료돼도 UNKNOWN으로 남아 삭제가 불가능한 실패 → 확인된 종료와 출력 누락을 분리한다.
- 공간 부족으로 finalizer가 실패한 뒤 active workspace lease가 삭제를 막는 실패 → 종료가 확인된 quota 실패만 lease를 해제하고 명시 삭제 후 상태를 재검사한다.
- 256 receipt 뒤 삭제 영수증을 기록할 수 없는 실패 → 일반 입력과 중단/삭제의 count reserve 분리.
- terminal/iOS cache에 삭제된 문자열이 계속 남는 실패 → tombstone과 purged snapshot에서 cache 무효화.
- schema 5의 iOS 연결 거절 → 현재 호환 schema만 확대하고 미래 6 차단 유지.

정상/경계/실패 검사에는 schema 4→5 byte/ANSI 보존, active/UNKNOWN/실제 생존 PID 거절, 연결별 reader 탈취 거절·disconnect 해제, SQLite read transaction의 checkpoint 차단/재시도, purge 중 저장 오류의 원문/receipt/revision 원자 rollback이 포함된다. single M2/M3 재개·검토·수정 후 purge와 재개 0도 화면 모델로 확인한다.

`RuntimeOutputLoadTests`는 실제 SQLite journal을 한 actor에 두고 1/4/8 producer가 각 32 KiB chunk를 16회 보낸다. 각 producer는 commit을 기다린 뒤 다음 chunk를 보낸다. 동시에 승인 등록+claim 두 transaction의 왕복 지연 32개를 측정한다. p50/p95/p99와 대기 출력 최대치를 출력하고 초기 목표 250ms/8MiB를 검사한다. 이 값은 해당 로컬 journal 합성 부하의 관측이며 전체 CLI/RPC frame·UI·모바일 네트워크 지연이나 상시 우선순위 queue의 증명이 아니다. 별도 batching/DB 분리는 도입하지 않았다.

## 실행 명령과 결과

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel
swift test --package-path mobile/ios
bash mobile/ios/scripts/verify-ios-sdk.sh /private/tmp/ploc-output-ios-sdk
bash scripts/build-macos.sh
```

최종 Swift 전체는 **349개 집계/347 pass·실제 CLI 2 skip(186.534초)**다. 출력 suite 12개, load 1개, terminal purge 1개, 병렬 cached confirmation 차단 1개, workspace finalizer quota 1개가 추가됐고 기존 single M2/M3 화면 모델에도 purge·재개 0을 연결했다. 앞선 전체 347개(213.394초)는 마지막 migration counter/복구 보완 전 결과이며 최종 결과로 재사용하지 않는다.

최종 부하 관측은 다음과 같다. 대기량은 이 harness의 commit 대기 raw chunk만 센다.

| producer | p50(ms) | p95(ms) | p99(ms) | 대기 출력 peak |
| --- | --- | --- | --- | --- |
| 1 | 3.359 | 7.184 | 7.193 | 32 KiB |
| 4 | 7.866 | 21.520 | 28.053 | 128 KiB |
| 8 | 3.108 | 49.037 | 55.193 | 256 KiB |

Python 전체는 **120개 실행/118 pass·2 skip(0.788초)**, iOS 독립 package는 **25 pass(0.006초)**, iOS 17 Simulator target의 DTO/client/UI/예제 컴파일은 exit 0이다. release 앱 **42.30초**, helper **1.03초**, launcher **0.06초**와 기존 로컬 ad-hoc/strict 서명·추가 deep/strict 검증을 통과했다. helper 직접 AppKit/SwiftUI/SwiftTerm 링크는 0이며 합성 임시 경로의 잔존 프로세스도 0이다. 모델 호출·서비스 등록은 없다. 로그는 `/private/tmp/ploc-output-*.log`이며 최종 Swift는 `ploc-output-verification-final.log`, release는 `ploc-output-build.log`다.

## 남은 경계

- 고수준 single/parallel wire payload/XPC facade·일반 UI/전체 rollback gate와 개인 저장소 전환은 남는다. 실제 모델·서비스 등록·모바일 연결·인증서/계정/보안 설정·외부 relay/요금·Git 배포 작업은 실행하지 않았다.
- 삭제는 앱이 소유한 선택 run의 원문/알려진 사본 범위다. provider 로그·원래 legacy 파일·Git/worktree 파일·patch·사용자 수동 사본·APFS/외부/기존 백업을 지우지 않으며 물리적 완전 삭제를 주장하지 않는다. 다른 모델 응답 안에 재서술된 임의 문자열까지 추적/제거하는 기능은 아니다.
- 기존 legacy import task에는 새 runtime run row가 없으므로 이 UI의 삭제 대상이 아니다. 원본 보존 규칙을 유지한다. 초과 크기의 기존 저장소에 대한 일반 전환/복구와 모든 디스크 고장/전원 차단은 별도 gate다.
- 새 확인 dialog의 실제 native 조작은 이번 단위에서 아직 검증하지 않았다. 화면 모델/TerminalView·release compile 검증과 구분한다. 기존 현재 PID의 ‘이전 CLI 프로세스’ 안내 문제는 일반 UI 활성화 전 후속이다.
