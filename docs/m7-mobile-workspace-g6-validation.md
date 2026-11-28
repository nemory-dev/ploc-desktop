# 연결된 물리 Android G6 검증

작성: 2026-10-30. [구현 정본](m7-mobile-workspace-implementation.md)·[REMOTE-030](context/decisions.md#remote-030-checkpoint-commit과-연결된-물리-android-g6-재개)에 따른 실제 결과다. **물리 Android 합성 LAN 계측 2개와 native 카메라 연결·조회·회수·재시작 OFF·정상 Quit를 확인했다. 실제 CLI/모델과 남은 항목을 포함한 G6 전체 완료를 뜻하지 않는다.**

## 환경과 보존 경계

- 시작 HEAD: `6007894 feat: integrate runtime workspaces and authenticated Android LAN sharing`. 시작 작업 트리는 깨끗했다. 이번 변경은 추가 commit/push/PR하지 않았다.
- 지정된 물리 기기 1대: SM-S908N, Android 16/API 36. Mac과 휴대폰의 WLAN 주소가 같은 /24 사설 LAN임을 확인했다. serial·IP·전체 기기 지문·QR/token/키는 공유 문서에 기록하지 않는다.
- debug 앱 `dev.nemory.ploc.android.synthetic`, 앱 버전 `0.2.0-pairing`. 기존 pinned JBR/SDK/Gradle을 사용했다. APK는 `install -r`로 업데이트하고 uninstall·pm clear·Keystore 삭제·전역 설정 변경은 하지 않았다.
- 네트워크는 실제 RFC1918 LAN + production TLS pin/호스트명 검사 + Keystore 서명이다. `adb reverse`/에뮬레이터는 사용하지 않았다. USB는 APK 설치·계측 제어·이번 시험 파일 접근에만 사용했다.
- 앱의 저장된 Mac 연결·기존 pending 파일을 변경하지 않는 별도 `noBackupFilesDir/ploc-g6-<UUID>`를 사용했다. 성공 계측 전후 두 기존 파일의 hash/부재 상태가 같았다. 비밀키는 추출하지 않았으며 같은 키의 인증 신원이 새 프로세스에도 유지됨을 검증했다. 하드웨어 보안 수준/StrongBox를 측정한 결과는 아니다.
- Mac은 새 0700 `/private/tmp/ploc-physical-g6-*` 저장소·명시 고정 합성 executable·기존 공통 엔진을 사용했다. 실제 설치 CLI·모델·개인 프로젝트·외부 서비스 호출은 0이다.

## 물리 LAN 자동 계측 — 통과

| 항목 | 실제 근거 |
|---|---|
| 등록 전 인증 거절 | 같은 휴대폰의 Keystore 서명이라도 Mac 승인 전 state 조회 거절 |
| 기기 등록과 공유 분리 | 등록 완료 뒤 workspace 권한 0에서는 연결 성공으로 표시하지 않음 |
| 조회 전용 | sharedWorkspace 목록/목표/승인을 실제 수신. 모바일 start·응답·중단의 client command POST 0 |
| 권한별 제어 | read/respond에서는 interrupt POST 0, read/interrupt에서는 answer POST 0. 권한 거절의 BLOCKED 상태를 확인하고 명시 재조회 후 허용 작업 진행 |
| 응답 유실 | production TLS에서 호스트 접수/응답 수신 후 시험 transport가 응답을 client에 넘기지 않음. 실제 cable/Wi-Fi packet drop을 재현한 것은 아님 |
| 프로세스 재생성 | 별도 계측 invocation의 Android PID가 달라짐. 같은 Keystore 신원·파일 pending을 사용해 원래 command의 receipt를 조회. execute 재전송 0, tuple 일치 뒤 pending 해제 |
| 결과·효과 | `SYNTHETIC COMPLETE`·종료를 실제 조회. 첫 작업의 합성 효과 정확히 1줄. 둘째 작업은 승인 없이 중단하며 효과를 추가하지 않음 |
| 공유 OFF | listener 종료 뒤 phone 조회가 연결 성공이 아님. 새 command POST 없음 |
| Mac 호스트 재시작 | 같은 저장소/인증서/포트. 시작 시 listener가 닫혀 있고, 명시 listener-on 후에도 공유는 OFF. 명시 sharing-on 후 같은 storage/workspace·2개 run과 달라진 epoch 확인 |
| 과거 receipt | 재시작 뒤 원래 command의 acceptedServiceEpoch 보존 |
| 기기 회수 | 인증 거절과 응답/중단 입력 비활성. 추가 command POST/합성 효과 없음 |
| 기존 앱 상태 | 성공 시험 전후 저장 연결과 production pending hash/부재 일치. 성공 시험의 휴대폰 전용 파일·Mac 시험 키/QR·프로세스 정리 |

최종 성공 로그는 `/private/tmp/ploc-physical-g6-i0a4s98g/`의 두 계측 로그와 `summary.json`이다. 각각 **1 test 통과(4.185초, 4.706초)**이며 두 번의 실행을 2개로 센다. 기존 G0~G5·이전 휴대폰 결과를 합산하지 않았다. driver 실행 로그는 `/private/tmp/ploc-connected.AMx8JQ/physical-final.log`다.

## native Mac·물리 카메라 — 실제 확인

- 기존 release 앱을 `/private/tmp/ploc-connected.AMx8JQ/native/storage`로 격리 실행했다. 별도 빈 Git root와 실행하지 않는 `exit 86` 시험 파일을 등록했다. 실제 Codex는 등록/실행하지 않았다.
- UI로 새 공간 등록, 기본 공유 OFF, 명시 LAN 공유 ON, QR/전체 Mac 지문/스크롤 배치를 확인했다. SQLite의 run/receipt/operation_receipt는 모두 0이다.
- 같은 bundle ID의 다른 빌드를 UI 도구가 선택해 처음에는 저장 인자가 없는 창이 열렸다. 작업·공유를 시작하지 않고 해당 창들을 정상 종료한 뒤, 유지되는 foreground process와 화면의 임시 저장 경로를 확인하고 진행했다.
- 사용자가 실제 Ploc 카메라로 스캔했고 승인 대기라고 응답했다. 이후 Mac에는 SM-S908N 등록·전체 권한 저장 상태가 보였으며, agent가 UI에서 조회 전용으로 변경해 `저장됨: 조회`를 확인했다. 등록/전체 권한 버튼 조작의 주체는 이 관찰만으로 확정하지 않는다.
- 첫 시도에서 사용자는 계속 `Mac 승인 대기`라고 응답했고 Mac에는 등록 완료로 표시됐다. 사용자가 알려준 기기 지문 앞부분은 Mac과 일치했다. agent가 새 QR을 만들고 사용자가 기존 대기 취소→재스캔한 뒤 **연결됨/작업 목록 이동을 확인**했다. Mac에서도 실제 `최종 조회` 시각의 갱신을 확인했다. 첫 정체의 정확한 원인은 확정하지 않았으며, 이를 수정 완료된 제품 버그로 표시하지 않는다. 수동 전체64자리 대조/정량 스캔 시간 측정 결과도 아니다.
- agent가 native `기기 등록·공유 회수`를 실행했고 Mac 목록/ACL이 비었다. 사용자가 phone `다시 조회` 뒤 인증/연결 안내와 입력 차단을 확인했다.
- 명시 메뉴 `Quit Ploc` 뒤 정상 exit0과 listener 종료를 확인했다. 같은 격리 저장소로 다시 실행해 별칭/등록 공간 유지·**공유 OFF**를 UI로 확인하고 두 번째 정상 exit0으로 종료했다. 최종 SQLite run/receipt0·기기 등록/ACL0이며 생성한 native gateway 키를 제거했다. 합성 호스트와 시험 앱 잔존 프로세스0을 확인했다.
- 마지막 창 Close/작업 창 열기 메뉴를 조작한 뒤 같은 PID와 listener/공간 유지까지 관찰했지만, UI 도구가 계속 같은 창 tree를 반환해 **마지막 창의 완전 숨김/재표시 자체는 확정하지 못했다.** 실행 중 창 닫기/Quit drain은 실제 모델로 검증하지 않았다.
- 카메라 permission 거부/취소·만료 QR 재스캔·AUTO/CONTINUOUS 각 10회·TalkBack·속도 개선은 미수행이다. Mac의 만료 QR 이미지 제거/안내는 관찰했지만 이를 휴대폰의 만료 QR 거절 시험으로 세지 않는다.
- 실제 Wi-Fi 인터페이스 단절/복귀·IP/인증서 교체 뒤 phone 재페어링은 미수행이다. 자동 시험의 listener OFF/ON·호스트 재시작과 같은 인증서의 새 QR 재스캔으로 이 항목을 대체하지 않는다.
- 자동 계측 종료 뒤 USB 기기가 ADB 목록에서 사라졌다. 성공 계측의 phone 시험 파일은 정리됐지만 **첫 실패 실행의 별도 `ploc-g6-<UUID>` 메타데이터 잔존 확인/정리는 미수행**이다. 이 파일은 production pending과 분리된 비밀값/execute body 없는 시험 자료다. 추후 USB 연결 시 이 시험 prefix만 확인/정리한다. 사용자가 직접 스캔해 저장한 회수된 시험 연결 정보는 자동 삭제하지 않았다.

## 실패와 수정·검증

- 최초 Swift build는 sandbox의 공용 ModuleCache 쓰기 차단으로 실패했다. 별도 scratch를 유지하고 승인된 cache 접근으로 build를 통과했다.
- 최초 Gradle offline build는 기본 사용자 캐시에 pinned AGP가 없어 실패했다. 이전 검증의 `GRADLE_USER_HOME=/private/tmp/ploc-android-gradle-cache`를 사용해 같은 버전으로 통과했다. dependency/SDK 버전을 바꾸지 않았다.
- 첫 물리 실행의 첫 계측은 통과했지만 둘째는 권한 거절 뒤 interrupt POST 기대에서 실패했다. production client는 `ACCESS_CHANGED` 후 BLOCKED로 전환하며 재조회 전에 다음 입력을 막는다. 새 시험이 이 재조회를 생략한 것이 원인이었다. BLOCKED/오류를 명시 단언하고 재조회 뒤 허용 중단을 수행하도록 **시험만 수정**했다. 새 임시 저장소의 재실행 2개가 통과했다. 실패 로그는 `/private/tmp/ploc-physical-g6-wznht85u/`에 남겼다.
- standalone Swift 페어링 34개, 기존 TLS loopback driver, Python driver 4개, host 입력 방어 3조건이 통과했다. host는 loopback 모드의 LAN 입력·물리 모드의 loopback/잘못된 prefix를 저장소/listener 생성 전에 거절했다.
- 기존 emulator-only `verify-ui.py`·`verify-android.py`를 변경하거나 물리 폰에 실행하지 않았다. 새 기능/라이브러리/빌드 설정·production Android 동작 변경은 없다.
- 성공 실행 이후 runner의 저장 연결/pending hash 검사를 APK 업데이트 전후에도 수행하도록 보강했다. 이 추가 체크 자체를 포함한 물리 재실행은 USB 연결0으로 수행하지 못했다. 성공 결과는 당시 실행한 계측 2개와 계측 전후 상태 보존으로 한정한다.

## 승인 대기 정체 조사 — 2026-10-30 후속

**최초 native 정체의 원인은 아직 미확정이다. 제품 코드는 수정하지 않았다.** 시작 HEAD `6007894`와 기존 모바일/Happy 미커밋 변경을 확인하고 보존했다. 아래는 이전 물리 계측2·native 카메라 결과와 별도로 이번에 수행한 조사다.

- Android `pair`는 LAN 응답 뒤에만 `pendingTransport`와 최초 120초 deadline을 보관한다. `finishPairing`은 승인 조회 성공 뒤 저장·최신 작업 조회로 이동한다. `ON_STOP`은 작업/요청을 취소하며 pending과 deadline은 유지하고, `ON_START`의 `connect`가 같은 대기를 재개한다. 스캔 중에는 저장 연결 자동 복구를 미루며 스캔 결과 콜백이 페어링을 시작한다.
- Mac은 같은 공유 session의 `PairingAuthority`를 UI coordinator와 router가 사용한다. `approveDevice`의 기기 등록 저장과 `savePermissions`의 작업 공간 ACL 저장은 별도다. 같은 authority·전체 서명 키를 사용한 새 통합 시험에서 `pending`→명시 등록 승인→권한0에서도 `approved`→read 추가/제거 뒤에도 `approved`→기기 회수 뒤 거절을 확인했다. 이 조건에서 권한 저장 지연만으로 계속 `pending`이 되는 현상은 재현되지 않았다. 최초 native 시도의 동일 endpoint/authority·전체 지문을 소급 확정한 결과는 아니다.
- 새 JVM 시험은 대기 취소 뒤 조회/완료가 멈추고 원래 deadline으로 재개할 수 있음, 인증 거절이 timeout까지 반복되지 않고 즉시 종료됨을 확인했다. 기존 deadline 시험도 포함한다. 이 helper 시험을 실제 `MainActivity`·카메라 수명의 검증으로 확대하지 않는다.
- 실제 ViewModel의 격리 물리 시험 `PhysicalDeviceWorkspaceTest#approvalLifecycle`과 runner `--approval-scenario`를 추가했다. `foreground`, `scan-result-before-start`, `background`, `permissions-after`, `cancel`의 5가지다. 실제 TLS/Keystore·같은 endpoint·전체 기기 지문 대조, 메모리 전용 저장 연결/전용 pending 경로, 재전경의 pair 재전송0, 취소 뒤 자동 완료0·새 QR의 명시 재시도, 권한 없는 최신 조회 실패와 명시 재조회 복구를 단언한다. 카메라/Activity 화면을 띄우지 않으며 수명 콜백을 시험이 직접 호출한다.
- USB는 처음0대→사용자 재연결 후 지정 폰1대와 같은 /24 LAN 확인→곧 다시0대였다. 90초의 제한된 재확인도0대여서 **새 물리 승인 시험은 실행되지 않았다**. APK/계측 컴파일 통과를 실기 성공으로 세지 않는다. 이전 실패의 알려진 phone 시험 UUID 디렉터리는 목록에1개 있었지만, 해당 디렉터리 내부 이름 조회 직전에 기기가 사라져 잔존 파일 확인/정리를 수행하지 못했다. production 저장 연결/pending·Keystore를 초기화하지 않았다.
- 추가 재연결 응답 뒤에도 ADB0대를 확인했다. 이때 macOS USB registry의 Samsung vendor 장치도0개이고 로컬 ADB5037 listener는 실행 중이며 별도 ADB 서버 override도 없었다. 앱 승인 상태와 USB 인식 문제를 동일 원인으로 취급하지 않는다. 사용자의 데이터 케이블/Mac 직결 확인을 요청했으며 USB 설정 변경·ADB 서버 초기화·앱 데이터 삭제는 하지 않았다.
- 사용자가 “지금은 USB 시험을 보류할게”라고 응답해 연결 대기 프로세스를 즉시 중단했다(대기 sleep 중 KeyboardInterrupt/exit130). 이는 시험 실패가 아니라 사용자 요청에 따른 대기 중단이다. 새 물리 host/계측/APK 설치는 시작되지 않았으며, USB 시험은 명시 재개 전까지 보류한다. 아래 재현 명령은 재개 후 사용할 절차다.

이번 실제 검증: Android client JVM62·app JVM22 pass, `assembleDebugAndroidTest`·`verifySyntheticApk`·`lintDebug` exit0(lint 오류0·기존 경고7), standalone PairingCore34 pass, Mac ConnectedWorkspace9 pass, TLS loopback 회귀(합성 효과1·실제 모델0) pass, Python driver5 pass다. 로그는 `/private/tmp/ploc-connected.N6Ms1w/`에 분리했다. 이번 변경은 시험/runner/맥락 기록이며 제품 동작·권한·deadline·의존성·빌드 설정을 바꾸지 않았다.

남은 원인 확인은 사용자의 USB 시험 보류 해제와 지정 폰의 안정적인 연결 뒤 아래5개 계측 실행과 최초 native 조건의 재현이다. 재발 시 phone의 phase·busy·승인 조회 outcome/횟수·전경/취소 타이밍, Mac의 등록/ACL 저장 순서와 최종 조회 변화, 동일 endpoint 및 전체 지문 일치 여부만 확인한다. endpoint/전체 지문·QR/token·카메라 원영상·개인 화면·답변 본문은 공유 기록에 남기지 않는다. 최초 실패의 원인을 확정하기 전 자동 승인·명령 재전송·deadline 연장·권한 완화로 우회하지 않는다.

## 재현 명령

아래는 승인된 지정 폰과 같은 LAN에서 실행한다. `PLOC_TEST_SERIAL`/`PLOC_LAN_IP`는 현장에서 확인하고 저장소에 기록하지 않는다. native 수동 스캔/접속 중에는 계측을 겹쳐 실행하지 않는다. 계측은 Ploc 대상 프로세스를 재생성한다.

```bash
PLOC_CHECK_ROOT=$(mktemp -d /private/tmp/ploc-connected.XXXXXX)
swift build --package-path mobile/mac-pairing \
  --scratch-path "$PLOC_CHECK_ROOT/pairing" --product PairingHost
swift test --package-path mobile/mac-pairing \
  --scratch-path "$PLOC_CHECK_ROOT/pairing" --no-parallel
GRADLE_USER_HOME=/private/tmp/ploc-android-gradle-cache \
JAVA_HOME='/Applications/Android Studio.app/Contents/jbr/Contents/Home' \
ANDROID_HOME="$HOME/Library/Android/sdk" \
./mobile/android/gradlew --offline --no-daemon -p mobile/android \
  :app:assembleDebugAndroidTest :app:verifySyntheticApk
python3 mobile/mac-pairing/scripts/verify-physical-workspace.py \
  --serial "$PLOC_TEST_SERIAL" --lan-ip "$PLOC_LAN_IP" \
  --allow-physical-synthetic \
  --host "$PLOC_CHECK_ROOT/pairing/arm64-apple-macosx/debug/PairingHost"
python3 -m unittest discover -s mobile/mac-pairing/scripts/tests -v
```

새 runner는 명시 opt-in·물리 serial·RFC1918 주소·전용 scratch binary를 요구한다. 자동 방화벽/카메라 권한 수락·기기 잠금 해제·개인 화면/카메라 원영상·광범위 logcat 수집을 하지 않는다. 생성한 이번 시험 경로만 정리하고 bounded 합성 결과 로그를 남긴다.

승인 정체 조사만 실행하려면 같은 runner에 아래 옵션을 추가한다. `PLOC_APPROVAL_SCENARIO`를 `foreground`, `scan-result-before-start`, `background`, `permissions-after`, `cancel`로 바꿔 각각 실행한다. 각 실행은 새 격리 호스트/phone 시험 디렉터리를 사용하며 작업/모델을 시작하지 않는다. `permissions-after`는 등록 승인 뒤 권한0의 조회 실패를 먼저 확인하고, read 저장 뒤 명시 재조회한다. 시험에서만 전체 지문이 일치하는 새 합성 호스트의 기기를 승인한다.

```bash
PLOC_APPROVAL_SCENARIO=background
python3 mobile/mac-pairing/scripts/verify-physical-workspace.py \
  --serial "$PLOC_TEST_SERIAL" --lan-ip "$PLOC_LAN_IP" \
  --allow-physical-synthetic --approval-scenario "$PLOC_APPROVAL_SCENARIO" \
  --host "$PLOC_CHECK_ROOT/pairing/arm64-apple-macosx/debug/PairingHost"
```

실제 설치 CLI/모델·개인 프로젝트·macOS14 실행·잠금/잠자기·앱 완전 종료 후 실행·서비스 등록·LTE/relay/푸시·마켓/배포/공증은 미수행이다. native 일반 작업의 실제 모델 실행과 합성 엔진 시험을 동일시하지 않는다.
