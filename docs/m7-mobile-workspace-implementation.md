# 새 Mac 연결 작업 공간·Android LAN 공유 구현

2026-10-30 후속: checkpoint `6007894` 이후 **물리 Android의 실제 LAN 합성 계측2개와 native 카메라 연결·조회·회수·재시작 OFF/정상 Quit를 확인**했다. 첫 승인 대기 정체의 원인미확정/남은 항목은 [G6 실제 결과/미수행](m7-mobile-workspace-g6-validation.md)을 따른다. 아래 G6 미실행은 G0~G5 구현 종료 당시의 기록이다.

작성: 2026-10-30. [구현 계획](m7-mobile-workspace-implementation-plan.md)·[Phase0 계약](m7-mobile-workspace-phase0-contract.md)·[REMOTE-029](context/decisions.md#remote-029-새-연결-작업-공간과-android-영속-접수-조회)의 실제 구현 기록이다. **G0~G5 코드·합성 검증 완료, G6는 미실행**이다. 기존 checkout의 미커밋 변경을 보존했고 commit/push/PR을 만들지 않았다.

## 구현 범위

- Mac에서 프로젝트 1개·Codex CLI·선택 tool 경로·별칭을 명시 등록한다. 등록만으로 CLI/모델 실행0, 네트워크 listener0이다. 기존 개인·단일·병렬 기록을 import하거나 자동 전환하지 않는다.
- `ConnectedWorkspaceCoordinator`가 앱 수명 동안 engine/facade/등록 repository/listener를 각각 하나만 소유한다. Mac ViewModel은 주입받은 client로 같은 정본을 관찰한다. 지원 작업은 새 Codex 시작·승인/질문 응답·중단이다. 미지원 resume/review/fix/경험/PTY/purge 버튼을 노출하지 않는다.
- PairingCore를 루트 target에서 재사용한다. 원문 runtime snapshot을 전송하지 않고 allowlist mobile DTO를 만든다. 목표는 `AgentTask.goal`에서 읽는다. 내부 context·프로젝트/CLI 설정을 자동 노출하지 않는다. 사용자가 공유한 출력 본문에 경로나 비밀값이 있을 수 있으며 자동 제거를 보장하지 않는다.
- TLS pin·단일 nonce·기기 서명을 검증한 principal에 workspace ACL을 결합한다. 기기 등록과 `read/respond/interrupt` 공유는 별개다. 새 기기/동일 키 재등록은 권한0, read 없이 제어 불가다.
- Android는 기능별 action을 표시한다. shared mode의 새 작업은 Mac에서 시작한다. 기존 standalone synthetic remote와 오프라인 합성 체험은 유지하며 예전 SHA receipt 호환은 명시 synthetic mode에만 한정한다.
- Android pending은 송신 전에 최대64KiB noBackup 파일에 저장한다. 재생성/응답 유실 후 조회만 복구하고 execute를 자동 재전송하지 않는다.

## 저장·실행·접수 경계

기본 root는 앱의 `--storage-directory` 또는 기존 앱 storage root 아래 `ConnectedWorkspace/v1`이다. `workspace.json`은 등록 identity와 journal ID 결합, `workspace-initializing.json`은 초기화 intent, `runtime/`은 새 journal, `gateway/`는 TLS/기기 identity, `access.json`은 ACL version1이다. journal schema6·기존 DB는 유지한다. 보호 디렉터리0700·파일0600과 일반 프로젝트0755를 구분한다.

`RuntimeLocalWorkspace`는 canonical 경로·UID·dev/inode를 등록한다. marker/ID 불일치·중단된 초기화·교체된 프로젝트/CLI·unsafe 파일은 기존 bytes를 보존하며 차단한다. 등록된 Codex는 기존 provider를 사용하되 별도 FD5/native binary manifest v1(최대4096B)와 `--stdio-registered`로 준비한다. READY 전과 GO 뒤 identity를 재검사한다. 기존 STDIO/PTY 합성 방어를 해제하지 않는다. 등록 모드는 PLOC_TEST_*를 읽지 않으며 API key/SSH/부모 agent 환경을 넘기지 않는다. 같은 UID 공격자와 exec 사이 TOCTOU, shim interpreter/의존 파일 전체 sandbox는 범위 밖이다.

원격 명령의 최종 receipt/approval claim transaction을 `RuntimeCommandAdmission.commit`으로 감싼다. 짧은 동기 gate lock 안에서 현재 device/storage/workspace/accessGeneration/공유 세션을 다시 확인한다. lock 안에 await/provider 송신은 없다. 회수 완료 뒤 새 접수0이며, **회수 전에 접수된 명령은 이후 배송될 수 있다.** 중단 권한 거절은 receipt/정지/provider 효과0이다. transaction을 시도한 뒤 실패하면 uncertain을 유지한다. 동일 ID의 아직 접수되지 않은 로컬 start가 진행 중이어도 원격에 잘못된 미접수 확정을 반환하지 않는다.

오류는 code/commandID/acceptance로 표현한다. 미인증403과 인증 뒤 typed envelope를 구분한다. unknown code/acceptance는 uncertain이다. 승인에 다른 command ID가 이미 결정됐다면 `alreadyDecided`를 반환하고 원래 receipt를 새 명령 성공으로 반환하지 않는다. SHA receipt와 epochKeyed receipt의 tuple 검증을 나누며 secret/hash 원문은 pending에 저장하지 않는다.

크기 제한은 목표4096 UTF8 bytes·누적64 run이다. 새 start는 누적 receipt224/approval224/approval bytes224KiB에 이르면 중지한다. hard256/256KiB까지 최대32 응답 여유와 별도512 control reserve를 둔다. 자동 pruning 없이 hard limit에서도 현재 소유 실행의 중단 경로를 유지한다. 무제한 작업 저장소로 확대하지 않는다.

## 수명·실패 복구

공유 OFF는 gate/listener부터 닫고 Mac 작업과 기록을 유지한다. 권한 축소/OFF는 accessGeneration을 회전한다. 앱 재시작은 listener OFF·CLI 자동 시작0이며 같은 storage/workspace를 연다. 숨김 합성 옵션/잘못된 합성 launch에서는 일반 연결 저장소도 열지 않는다.

창 닫기는 owner engine을 종료하지 않는다. 명시 Quit는 영구 admission 차단 → listener 종료 → 진행 정책 작업 대기 → projection detach → engine drain/저장 확인이다. 종료 중 gate가 새로 생기지 않게 await 전후를 검사한다. 실패 시 원격은 영구 차단한 채 Mac 읽기 관찰을 다시 연결하고 종료 재시도를 안내한다. 실제 정책 저장 실패 sticky 상태는 의도한 shutdown blocked 상태와 분리한다.

ACL/devices 저장은 서로 다른 파일이다. 먼저 ACL을 제거한 뒤 기기 identity를 회수한다. 중간 실패는 공유를 닫고 성공으로 표시하지 않는다. 손상 파일을 빈 성공으로 덮지 않는다. IP/identity 변경은 공유 OFF에서 명시 초기화하고 이전 gateway identity를 보호된 retired 폴더에 보존한다. 작업 journal은 삭제하지 않는다. 이는 자동 인증서 갱신 기능이 아니다.

Android pending은 host fingerprint/storage/workspace/mode/command ID/run/kind/approval/접수 epoch와 필요한 SHA hash만 가진다. 목표·답변·secret·execute body는 저장하지 않는다. 저장/취소 실패면 POST0이다. notFound·403·tuple 불일치·다른 host/store/mode·unknown error는 pending을 유지한다. authoritative rejectedBeforeCommit도 현재 인증 state를 다시 읽고 scope가 같은 경우에만 해제한다. clear 실패는 파일 정리만 재시도한다. 화면은 미확인을 덮는 연결/모드 전환을 막고, Mac에서 확인 후 명시적으로 버리는 동작을 제공한다. purged/tombstone은 다음 조회 실패에도 캐시를 즉시 지운다.

## 사용 절차와 G6 경계

다음은 구현된 경로의 절차이며 이번 세션에서 설치 CLI/개인 프로젝트를 실행했다는 뜻이 아니다. 실제 사용 확인은 사용자가 재개한 G6에서 수행한다.

1. 앱을 격리 `--storage-directory`로 열고 **Android 연결**에서 새 Git 프로젝트·Codex CLI·별칭을 등록한다. Node shim이면 Node 경로도 선택한다. 자동 설치/로그인/shell 설정 읽기는 없다.
2. **연결 작업 열기**에서 새 Codex 작업을 시작한다. 기존 로컬/병렬 화면은 그대로 남는다.
3. macOS15+에서 같은 LAN의 사설 IPv4를 입력하고 **LAN 공유 켜기**를 누른다. QR은 메모리에만 만들며120초/1회다.
4. Android 앱 내부 스캐너로 QR을 읽고 전체 기기 지문을 비교한다. Mac에서 기기를 등록한 뒤 해당 공간의 목표·출력·앞으로 생기는 작업에 read와 필요한 respond/interrupt를 별도로 저장한다.
5. 단절/앱 재생성 후 **다시 조회**로 접수 여부를 확인한다. 미확인 명령은 자동 재송신하지 않는다. 공유 OFF/기기 회수/작업 중단은 각각 다른 동작이다.

macOS14는 기존 최소 deployment/컴파일·링크를 유지한다. LAN TLS API만15+ availability다. macOS14 실제 실행, 새 native 창/QR 배치·재열기/Quit 직접 조작, Android 폰/카메라/Keystore/실Wi-Fi, 실제 설치 CLI·모델 호출은 미검증이다. loopback은 이 증거를 대체하지 않는다. LTE/relay/E2EE/푸시, 잠금·잠자기/앱 완전 종료 중 유지, 여러 workspace/모바일 start/Claude raw PTY, 마켓 AAB·배포 인증/공증은 별도 후속이다.

## 문제 해결

- 공유가 저장 오류로 차단되면 Mac 실행/기록을 유지하고 기존 파일을 보존한다. 파일 권한·남은 디스크 공간을 확인한 뒤 앱을 다시 시작한다. 재시작도 공유OFF이며, 손상 정책을 자동으로 빈 권한 성공으로 바꾸지 않는다.
- 프로젝트/CLI/launcher를 옮기거나 교체해 등록 identity가 달라지면 기존 실행을 자동 시작하지 않는다. 현재 UI는 공간 전환/등록 복구 도구를 제공하지 않으므로 이전 기록을 보존하고 별도 `--storage-directory`의 새 공간에서 명시 등록한다. 이 제한은 일반 업데이트/일상 사용의 G6에서 검토할 대상이다.
- Android에 미확인이 남으면 같은 Mac 연결에서 다시 조회한다. 인증/권한/범위가 달라졌다면 Mac에서 원래 실행을 확인한다. 로컬 pending 버리기는 이미 발생한 원격 효과를 취소하지 않는다.

## 실제 검증

최종 결과는 실제 로그/Android XML로 세며 과거 이력을 합산하지 않는다. 루트 전체 뒤 마지막 owner의 OFF/Quit 회계 보완에는 집중12개를 다시 실행했다.

| 검증 | 결과 |
|---|---|
| Phase0 Swift/Kotlin 계약 | Swift8·JVM3 통과, 기존 client-state fixture 보존 |
| Mac 새 owner/model/통합 | 12 테스트 통과(인자화 저장 실패2조건 포함), 최종 전체에 재포함 |
| 루트 Swift 전체 | 명시 `--no-parallel`:415개 집계·실패0·실제CLI2 skip(219.191초), 마지막 owner 수정 뒤 집중12개 재통과(2.003초) |
| standalone PairingCore | sticky 경계 반영 뒤34 통과(0.103초) |
| Android | client62 + app20, 실패/오류/skip0; APK 검증/lint 성공, 오류0·경고7 |
| Python | 120 실행/118 통과·2 skip, driver 자체2 통과 |
| iOS 호환 | 25 통과; 이번 추가 mobile DTO 호환 검증이며 iOS 원격 구현 확장이 아님 |
| TLS loopback | 실제 TLS pin·기기 서명·같은 새 엔진·응답 유실 후 receipt만 조회·재시작 listener/공유OFF·회수 통과; 합성 효과1·모델0·driver 정상 종료/소유 프로세스 수거 |
| release 앱/helper/launcher | build 및 기존 로컬 ad-hoc strict 서명 성공; 앱 minos14.0, plist 검증 성공, runtime helper 직접 AppKit/SwiftUI 링크0 |
| 문서·ctx·공백·기존 변경 보존 | bash 문법/ctx status/로컬 문서 링크/git diff --check 통과, 시작 hash 목록의 누락0·범위 밖 변경0, 기존 client-state fixture·Core/DB/빌드 버전 보존 |

최초 루트 전체는 suite 동시 실행 중 기존250ms latency·전역 FD count·Codex burst timeout 검사3개에서 총7 issue로 실패했다. 다른 suite가 파일/자식을 함께 사용하는 영향을 구분하기 위해 최종 전체는 **명시 `--no-parallel`**로 실행해 모두 통과했다. 실패 기록을 과거 통과로 대체하지 않는다.

회귀로 재현한 수정은 metadata/프로젝트 교체·quota/잔여 응답·권한 없는 interrupt 효과0·같은 ID in-flight acceptance·동시 결정 최대1·alias 재시작·합성 launch의 개인 저장소 접근·의도한 Quit 취소의 잘못된 저장 오류다. Android는 save/clear 실패·프로세스 재생성·취소·scope 변경·purge cache·기존 synthetic remote 호환을 실제 client/file seam에서 확인했다. mutation으로 보호 코드를 되돌리는 시험1건은 자동 승인 검토에서 거부되어 실행하지 않았고 RED로 세지 않았다. 실제 코드 경로의 안전한 회귀로 완료했다.

### 재현 명령

각 Swift 명령은 분리 scratch를 사용하며 같은 package의 빌드와 소스 편집을 겹치지 않는다. 로컬 최종 실행은 `/private/tmp/ploc-connected.n6hDDd/{owner,pairing,ios,logs}`에 기록했다. 캐시는 실행 환경 자료이며 저장소에 넣지 않는다.

```bash
PLOC_CHECK_ROOT=$(mktemp -d /private/tmp/ploc-connected.XXXXXX)
swift test --scratch-path "$PLOC_CHECK_ROOT/owner" --no-parallel
swift test --package-path mobile/mac-pairing --scratch-path "$PLOC_CHECK_ROOT/pairing" --no-parallel
python3 mobile/mac-pairing/scripts/verify-local-workspace.py \
  --host "$PLOC_CHECK_ROOT/pairing/arm64-apple-macosx/debug/PairingHost"
python3 -m unittest discover -s tests -v
python3 -m unittest discover -s mobile/mac-pairing/scripts/tests -v
swift test --package-path mobile/ios --scratch-path "$PLOC_CHECK_ROOT/ios" --no-parallel
PLOC_SWIFT_SCRATCH_PATH="$PLOC_CHECK_ROOT/owner" bash scripts/build-macos.sh
```

`build-macos.sh`는 기존 bundle 복사·helper/app 로컬 ad-hoc strict 서명을 유지하며 선택 scratch 옵션만 추가했다. 기본 output은 기존 `.build/PlocDesktop.app`이고 지정 시 해당 scratch 아래다. 서비스 등록/외부 배포/배포용 서명은 실행하지 않는다. dependency는 기존 SwiftTerm/ArgumentParser를 유지하고 새 외부 라이브러리를 추가하지 않았다.

```bash
JAVA_HOME='/Applications/Android Studio.app/Contents/jbr/Contents/Home' \
ANDROID_HOME="$HOME/Library/Android/sdk" \
./mobile/android/gradlew --offline --no-daemon -p mobile/android \
  :client:test :app:testDebugUnitTest :app:verifySyntheticApk :app:lintDebug
bash -n scripts/ctx.sh scripts/build-macos.sh
bash scripts/ctx.sh status
git diff --check
```

Android 캐시가 손상되어 기존 pinned 버전만 복구한 뒤 offline 최종 검증을 통과했다. SDK/Gradle/AGP/Kotlin 버전·계정·OS 설정을 바꾸지 않았다. G6를 재개하기 전 별도 실제 모델 사용/기기 조작 승인을 이번 합성 결과로 대신하지 않는다.
