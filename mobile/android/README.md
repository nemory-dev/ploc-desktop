# Ploc Android — Mac QR 연결과 합성 작업

2026-10-30 실기 후속: **SM-S908N/API36에서 실제 같은 LAN·Keystore·권한별 제어·새 프로세스 receipt 조회 복구·공유OFF/호스트 재시작/회수의 합성 계측2개를 통과했다.** native 카메라·최종 화면 확인은 [G6 실제 기록](../../docs/m7-mobile-workspace-g6-validation.md)을 따른다. 기존 emulator-only runner 대신 명시 opt-in 물리 runner를 사용했으며 실제 모델/개인 프로젝트는 실행하지 않았다.

회원가입 없이 **Mac QR → Mac의 기기 승인 → 기기 키로 재접속**하는 Kotlin/Compose 앱이다. 같은 네트워크의 실제 Mac 프로세스에 TLS로 연결해 합성 작업·출력·승인·중단·접수 기록 조회를 수행한다. 실제 Codex/Claude·모델·개인 프로젝트는 실행하지 않는다. 기기 안에서만 동작하는 오프라인 합성 모드도 유지한다.

## 새 Mac 연결 작업 공간 — 2026-10-30

일반 PlocDesktop의 **Android 연결 → 새 연결 작업 공간 등록 → LAN 공유 켜기**로 연결할 수 있는 경로를 구현했다. Mac이 명시 선택한 한 Git 프로젝트의 새 Codex 작업만 공유한다. 기기를 등록한 뒤 Mac에서 조회·응답·중단 권한을 별도로 저장한다. 조회 전용 기기는 목록·출력을 볼 수 있고, 새 작업 시작은 Mac에서 한다. 기존 standalone 합성 호스트와 오프라인 합성 체험도 유지한다.

명령 전송 전에 `noBackupFilesDir`의 최대64KiB 파일에 접수 조회용 메타데이터를 atomic 저장한다. 목표·답변 본문·secret·재전송 body는 저장하지 않는다. 앱 재생성/응답 유실 뒤 같은 ID의 접수 기록만 조회한다. 인증·host/store/workspace/mode/receipt tuple을 확인하지 못하면 pending을 유지한다. 저장 실패/중단 때 POST0, 정리 실패는 로컬 정리만 재시도한다. Mac에서 확인한 뒤 사용자가 명시적으로 미확인을 버릴 수 있다.

이번은 JVM62+앱20 테스트·APK/lint와 Mac 합성 loopback 결과다. **새 native Mac 화면·Android 폰/Keystore·실LAN(G6)은 미실행**이다. 실제 모델·개인 프로젝트를 실행하지 않았다. [구현/명령/한계](../../docs/m7-mobile-workspace-implementation.md)를 따른다. 아래 설치·에뮬레이터/과거 실기 절차는 이번 실행 결과가 아니다.

## 빌드와 설치

JDK 17 이상, Android SDK Platform 36, Build Tools 35.0.0이 필요하다. 로컬 검증은 Android Studio의 JBR 21·Gradle 8.13으로 수행했다. 최초 빌드는 공식 Gradle/Google/Maven 저장소에 접근한다. QR 인식은 기기 안에서 동작한다.

```bash
cd /Users/hyun/dev/ploc-desktop
export JAVA_HOME='/Applications/Android Studio.app/Contents/jbr/Contents/Home'
export ANDROID_HOME="$HOME/Library/Android/sdk"
./mobile/android/gradlew -p mobile/android \
  :client:test :app:testDebugUnitTest :app:verifySyntheticApk :app:lintDebug :app:assembleDebugAndroidTest
```

- 앱 APK: `app/build/outputs/apk/debug/app-debug.apk`
- 계측 APK: `app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk`
- debug 앱 ID: `dev.nemory.ploc.android.synthetic`, 최소 Android 8.0/API 26.
- JVM 보고서: `client/build/reports/tests/test/index.html`, `app/build/reports/tests/testDebugUnitTest/index.html`.
- lint: `app/build/reports/lint-results-debug.html`.

`verifySyntheticApk`는 **최종 APK 안의** 오프라인 표본이 공통 fixture와 같은지 검사한다. 기존 Mac 빌드/CI·DB·공유 fixture는 수정하지 않는다.

## Mac 연결

먼저 [Mac 페어링 호스트 실행](../mac-pairing/README.md)을 따른다. 별도 Mac 호스트는 macOS 15 이상이며, 기존 PlocDesktop 앱의 개인 저장소와 분리된다.

1. Mac과 Android를 같은 Wi-Fi/LAN에 연결하고 Mac에서 QR을 만든다.
2. 설치한 **Ploc 앱 안에서 Mac QR 스캔**을 누른다. 기본 카메라로 읽으면 ‘처리할 앱이 없음’ 안내가 나올 수 있다. 이 QR은 웹 링크가 아닌 Ploc 전용 데이터다. 카메라를 허용하지 않거나 취소하면 연결하지 않는다. QR 텍스트 붙여넣기도 지원한다.
3. Android와 Mac의 **전체 기기 지문**이 일치하는지 확인하고 Mac에서 `이 기기 승인`을 누른다. QR 120초·1회, 기기 승인 대기 120초다.
4. `인증된 Mac 연결됨`을 확인한 뒤 새 합성 요청을 보낸다. Mac의 고정 합성 자식이 이번 요청의 결정을 한 번 기록한다. 승인과 기기 권한 부여는 별개다.
5. 단절 후 `다시 조회`를 누르면 최신 snapshot·receipt를 조회한다. 미확인 명령을 자동 재전송하지 않는다. 화면 중단에서도 진행 중인 challenge 이후 새 명령 POST를 차단한다.
6. Mac에서 기기 권한을 회수하면 이후 요청이 거부되고 Android 입력이 차단된다. Android의 `연결 잊기`는 로컬 연결 정보만 지우므로 분실 기기의 권한 회수는 Mac에서 한다.

Mac 재시작 후에는 같은 저장소·인증서·IP·포트로 실행해야 한다. 임시 저장소 삭제·IP/인증서 변경·앱 재설치 후에는 새 QR이 필요하다. 같은 허용 기기 키는 새 QR로 로컬 연결 정보를 복구할 수 있다. LTE/5G·relay·push·Mac 잠자기/완전 종료 중 동작은 지원하지 않는다.

`오프라인 합성 체험`은 네트워크 없이 기존 표본으로 실행·승인·단절·복구 흐름을 확인한다. 실제 Mac 연결과 화면 표시를 구분한다.

## 작업 화면과 자동 조회

- 연결 후 첫 화면은 **확인 필요 → 이어서 보기 → 최근 작업**이다. 같은 작업은 한 곳에만 표시한다. 작업을 누르면 해당 작업의 원문 출력과 요청만 확인한다. 연결 관리는 상단 Mac/오프라인 상태를 누른다.
- 상세의 주 행동은 상태에 따라 요청 검토·접수 기록 조회·다시 조회·연결 관리로 바뀐다. `접수 확인`과 `프로세스 종료`는 작업 성공을 뜻하지 않는다. 실행 중 대화 이어쓰기는 지원하지 않으며 새 요청은 목록에서 별도 화면으로 연다.
- 전경에서 실행/승인/미확인 작업은2초, 그 외는10초 간격으로 조회한다. 실패 뒤2/4/8초 재시도 후 자동 중지한다. 인증/프로토콜/저장소/기록 누락 차단은 즉시 자동 중지한다. 수동 조회와 명령 전송은 겹치지 않고 백그라운드에서는 취소한다.
- 상세를 읽다가 다른 화면/백그라운드에서 돌아와도 선택을 바꾸지 않는다. 과거 출력을 읽을 때는 따라가기를 멈추고 `새 출력 보기`로 돌아간다. 선택한 작업이 사라지면 다른 작업을 자동 선택하지 않는다.
- 질문 답변은 화면 제거·만료·단절·화면 중단·전송에서 지운다. 비밀 질문이 있는 동안 `FLAG_SECURE`를 적용한다. QR 텍스트도 저장/복원하지 않는다.

## QR·연결 시간 진단

해독 후에는 QR 확인 완료 → 인증서/기기 키 → LAN 접수 → Mac 승인 → 첫 작업 조회를 구분한다. 승인 대기는 네트워크 시간을 포함한120초 deadline이며 다시 조회해도 연장하지 않는다. 공통403만으로 거절/회수/만료 중 하나를 추정하지 않는다.

연결 관리의 **연결 시간 진단**에서 비밀값 없는 구간/밀리초/결과를 볼 수 있다. 카메라 준비는 권한 dialog를 제외하며, preview→해독은 사용자의 정렬 시간도 포함한다. 스캔 전체에는 권한/정렬 시간이 포함된다. 사람 승인 대기·개별 승인 상태 조회·첫 상태·Compose 프레임 콜백은 따로 표시한다. 구간당 최대20개, 반복 조회는5개, 전체200개 이하의 메모리 기록이며 디스크/로그로 자동 내보내지 않는다.

초점은 기존 **AUTO**가 기본이다. 진단의 `연속 초점 비교 후보`는 CONTINUOUS 요청을 표시하며 실제 기기 지원 여부에 따라 라이브러리의 fallback이 적용될 수 있다. 동일 기기/QR/거리/조명/배율에서 AUTO10회와 후보10회, 실패수와 시간을 직접 비교한다. `프로세스 첫 진입/재진입`을 실제 카메라의 cold/warm으로 단정하지 않는다. 물리 폰을 직접 조작해 비밀값 없는 수치만 기록하고, 새 허가 없이 폰 화면·영상·ADB UI를 읽지 않는다. 아직 물리 카메라 속도 개선 효과는 측정하지 않았다.

## 실제 휴대폰·Mac 창 검증 절차

아래는 **실행할 절차이며 통과 기록이 아니다.** 시험할 휴대폰을 사용자가 지정하고 Mac을 직접 잠금 해제한 뒤 진행한다. 잠긴 Mac에서는 화면 도구를 재시도하거나 잠금을 자동 해제하지 않는다. 개인 저장소 대신 [Mac README](../mac-pairing/README.md)의 새 `/private/tmp` 저장소와 실제 LAN IP를 사용한다.

USB 설치는 지정한 기기가 ADB 목록에 허용 상태로 보일 때만 실행한다. 기존 앱 데이터는 지우지 않는다. ADB에 보이지 않으면 사용자에게 기기 연결 상태를 확인하며 OS 설정을 자동 변경하지 않는다.

```bash
ADB="$HOME/Library/Android/sdk/platform-tools/adb"
"$ADB" devices -l
PLOC_TEST_SERIAL='사용자가 지정한 시험 기기의 serial'
"$ADB" -s "$PLOC_TEST_SERIAL" install -r \
  mobile/android/app/build/outputs/apk/debug/app-debug.apk
"$ADB" -s "$PLOC_TEST_SERIAL" shell am start \
  -n dev.nemory.ploc.android.synthetic/dev.nemory.ploc.android.MainActivity
```

저장소 루트에서 실행한다. 설치 서명이 다르면 삭제·재설치로 우회하지 말고 기존 설치의 출처를 먼저 확인한다. `verify-android.py`는 전용 에뮬레이터만 허용하므로 휴대폰 시험에 사용하지 않는다.

| 직접 조작 | 통과 기준 |
|---|---|
| Android `Mac QR 스캔` → 뒤로 가기. 첫 권한 요청에서는 거부 경로도 확인 | 새 페어링·기기 승인 대기·작업 실행이 생기지 않는다. 권한 거부 시험을 위해 OS 설정을 자동 변경하지 않는다. |
| Mac QR·설명·승인 대기·허용 기기 영역을 스크롤하고 창 크기를 조절 | QR이 선명하고 버튼·전체 64자리 기기 지문을 잘림 없이 읽고 조작할 수 있다. |
| Android 카메라로 Mac QR 촬영 → 두 화면 지문 대조 → Mac `거절` | 승인 전 작업을 읽거나 실행할 수 없고, 거절 후에도 작업 입력은 비활성 상태다. |
| Mac `새 QR 만들기` → 다시 촬영 → 지문 대조 → `이 기기 승인` | Android에 `인증된 Mac 연결됨`, Mac에 동일 기기가 허용 목록으로 표시된다. |
| 새 합성 요청 1개 → 필요하면 `다시 조회` → `이번 요청 허용` → 다시 조회 | 승인 대기가 해소되고 `SYNTHETIC COMPLETE`와 프로세스 종료가 표시된다. 해당 새 저장소의 `synthetic-effects.jsonl`은 1줄이다. |
| Android `단절 시험`·화면 나갔다 돌아오기·`다시 조회`, Mac 종료 후 같은 경로/IP/포트로 재실행 | 연결을 복구해도 새 실행이 생기지 않고 기존 작업·출력을 조회한다. |
| Mac `기기 권한 회수` → Android `다시 조회` | 인증 거부 안내와 입력 차단을 확인한다. 회수 전에 접수된 작업의 자동 취소로 해석하지 않는다. |
| 새 QR을 2분 넘게 둔 뒤 촬영 → Mac에서 새 QR 생성 | 만료 QR로 승인 대기가 생기지 않고 새 QR로 다시 진행할 수 있다. |

결과에는 기기 모델/API·앱 버전·같은 Wi-Fi 여부와 각 항목의 관찰/실패/미실행을 기록한다. QR 원문·토큰·인증서/키·전체 개인 화면은 공유 기록에 넣지 않는다. 이번 호스트를 정상 종료하고 해당 시험의 임시 키/QR만 정리한다. 카메라 촬영과 휴대폰 Wi-Fi 경로는 PNG 해독·에뮬레이터 TLS 통과로 대체하지 않는다.

## 구조와 보안 경계

| 위치 | 책임 |
|---|---|
| `client/.../RuntimeModels.kt`, `RuntimeCodec.kt` | typed request ID·Swift 2001 기준 Date·공통 DTO·JSON/출력 제한 |
| `client/.../RuntimeClient.kt` | scope/revision/만료·중복 입력 차단, 명령 직렬 처리, event/receipt 조회 복구 |
| `client/.../PairingProtocol.kt` | QR 버전·사설 IPv4 HTTPS·짧은 만료·인증서 검증 |
| `client/.../DeviceRequestExchange.kt` | 호스트 지문·nonce·body에 묶은 서명, IO 큐/단절/취소 시 최종 POST 차단 |
| `client/.../AuthenticatedRuntimeTransport.kt` | QR 인증서만 신뢰하는 TLS·인증서 전체 pin·기본 호스트명 검증·네트워크 예산 |
| `client/.../SyntheticRuntimeTransport.kt` | 오프라인 합성 host. 실제 Mac과 같은 승인 runID 검사를 적용 |
| `app/.../AndroidDeviceIdentity.kt` | 비밀키 비추출 Keystore 서명, 공개 연결 정보 저장·조회·삭제 직렬화 |
| `app/.../WorkspaceViewModel.kt` | 연결/페어링/단일 전경 polling·명령/수명 직렬화 |
| `WorkspacePresentation.kt`, `WorkspaceScreen.kt`, `ApprovalScreen.kt` | 작업별 projection·목록/상세/새 요청/연결 관리·승인/질문 |
| `MainActivity.kt`, `PairingScanActivity.kt`, `PairingMetrics.kt` | theme/lifecycle·로컬 QR 스캔·비밀값 없는 시간 진단 |
| `app/src/androidTest/.../PairingNetworkTest.kt` | 실제 Android Keystore·Mac TLS·QR PNG·합성 자식 E2E와 화면 시작/종료 |

- QR 인증서를 유일한 trust anchor로 사용한다. trust-all·호스트명 검증 우회·HTTP fallback을 허용하지 않는다.
- 요청 서명은 Mac 인증서 SHA-256·30초 일회용 nonce·정확한 body SHA-256에 묶는다. 서버는 승인된 기기 키와 허용 작업을 매번 확인한다. 모바일 검사는 최종 Mac 승인 검사를 대체하지 않는다.
- 기기 비밀키는 Android Keystore에 두며 export·백업하지 않는다. host endpoint/공개 인증서만 앱 내부 SharedPreferences에 저장한다. QR token·provider 로그인·승인 답변/secret은 디스크에 저장하지 않는다.
- secret 입력은 휘발성 UI 메모리에 두고 단절·만료·화면 제거 때 비운다. 표시 중에는 screenshot 방지 flag를 적용한다.
- 조회 timeout 5초, HTTP connect/read 각 3.5초, JSON 최대 1 MiB. 실제 gateway 명령은 65,000 bytes 제한을 알리며 client가 전송 전에 검사한다. run당 출력 128 KiB·전체 512 KiB를 메모리에 보존하고 누락을 표시한다.
- 인증한 Mac의 미확인 command는 **noBackup 메타데이터 파일**로 복구한다. 프로세스 종료 뒤 같은 host/store/workspace/mode에서 receipt만 조회하며 명령을 자동 재전송하지 않는다. 목표·답변·secret·execute body를 저장하는 outbox는 제공하지 않는다. 고수준 workspace/diff/PTY·relay·알림은 후속 범위다.
- 지원한 공통 저장소 schema는 1/4/5/6이며 알 수 없는 버전·이벤트 gap·저장소 교체는 입력을 차단한다. 공통 스키마가 올라가면 DTO와 실제 E2E를 다시 확인해야 한다.

## 검증과 실패 회귀

최신 실제 결과는 [IMPLEMENTATION.md](IMPLEMENTATION.md) 맨 위를 따른다. 전체 명령·인증 경계는 [PAIRING_PLAN.md](PAIRING_PLAN.md), Mac 네트워크 재현은 [Mac README](../mac-pairing/README.md)에 있다.

테스트는 숫자/문자열 ID, Swift Date, 손상/큰 입력, 만료/잘못된 scope, 승인 runID, 인증 거부 입력 차단, 중복 클릭, 응답 유실 후 receipt 조회, 64-run 한도, IO 진입 전/nonce 대기 중 단절·취소와 늦은 저장 연결 복구를 검사한다.

최신 UX 검증은 JVM **37+12 pass**, APK/lint 오류0·경고3, Swift11, 실제 TLS/Keystore E2E2다. [상세 설계와 실제 결과](IMPLEMENTATION.md#모바일-ux-상세-설계구현합성-검증--2026-10-29)를 따른다. UI는 **3개 회귀를390dp/1.0·320dp/1.3·320dp/2.0 dark에서 각각 통과**했다. 전용 `ploc_pair*` 에뮬레이터를 실행하고 위 빌드 명령을 마친 뒤 저장소 루트에서 재현한다.

```bash
python3 mobile/android/scripts/verify-ui.py --serial emulator-5584
```

실제 휴대폰/다른 이름의 AVD는 거부한다. 이 runner는 선택한 시험 AVD의 화면·글자·night mode를 복원하고 기존 앱 데이터를 초기화하지 않는다. 회귀 준비 중 시험 앱의 로컬 연결 정보만 제거한다. 결과/합성 화면은 Git 제외 `app/build/uiux-validation/`에 저장한다. UI 테스트는 emulator+명시 opt-in 없이 실행하지 않는다. 기존 Mac network driver와 순차 실행한다.

실제 연결 과정에서 다음 결함을 재현하고 고쳤다.

- Mac LibreSSL의 명시적 EC 파라미터 → 표준 named curve로 생성해 Java/Android 인증서 호환 보장.
- 실제 Mac이 요구하는 승인 command의 `runID` 누락 → scope와 같은 runID 포함, 오프라인 host에도 같은 검사 추가.
- 인증 거부 후 입력 활성화 유지 → 명시 BLOCKED 전환.
- IO 큐/nonce 대기 중 단절·취소 뒤 명령 POST → 전환 전 generation 고정·최종 POST 전 재검사.
- 초기 연결 복구가 화면 중단/모드 선택을 덮어씀 → Job 취소·generation 검사.
- 이전 오프라인 asset 누락·동시 클릭·64개 한도는 기존 회귀를 유지한다.

## 문제 해결

- `SDK location not found`: `ANDROID_HOME` 또는 Android Studio SDK 경로를 확인한다.
- QR 만료/소비: Mac에서 새 QR을 만든다. 실제 휴대폰은 Mac의 LAN IP를 사용한다. `10.0.2.2`는 Android 에뮬레이터 전용이다.
- 인증 거부: Mac에서 기기 승인/회수 상태를 확인한다. 다른 인증서나 저장소를 자동 신뢰하지 않는다.
- 접수 기록 미확인: 재전송하지 말고 다시 조회한다. Mac 호스트와 원래 저장소를 유지한다.
- 실제 휴대폰 카메라·Wi-Fi 환경과 Mac native 창의 육안 검증 결과는 에뮬레이터/프로그램 테스트와 구분한다.
- 노란 위치 후보만 보이고 해독되지 않음: 최신 Mac 호스트를 사용한다. 2026-10-28 고정 340pt 표시의 불균일한 픽셀 축소를 재현하고 QR 칸당 정수 픽셀로 표시하도록 수정했다. 같은 SM-S908N에서 수정 뒤 실제 스캔을 확인했다. [실기 결과와 한계](IMPLEMENTATION.md#실제-휴대폰mac-창-검증-완료--2026-10-28)를 따른다.

[Android Keystore](https://developer.android.com/privacy-and-security/keystore), [Android TLS](https://developer.android.com/privacy-and-security/security-ssl), [ZXing Embedded](https://github.com/journeyapps/zxing-android-embedded)를 참고했다. APK에는 `INTERNET`·선택적 `CAMERA` 권한을 추가하며 알림 권한은 없다.
