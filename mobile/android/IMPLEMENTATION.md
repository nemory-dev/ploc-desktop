# Android QR·기기 인증 — 2026-10-28

## 새 연결 작업 공간·영속 pending 구현 — 2026-10-30

[상세 구현/실제 검증](../../docs/m7-mobile-workspace-implementation.md)·[계획](../../docs/m7-mobile-workspace-implementation-plan.md)을 따른다. 아래 10-29의 출시 준비 검토에서 제안한 새 Mac 연결 공간, 기기별 workspace 권한, 영속 접수 조회 메타데이터를 구현했다. 출시 범위·키/계정/배포를 확정한 것은 아니다.

- Mac과 Android는 같은 workspace 엔진의 task/run/approval/receipt를 사용한다. shared mode는 모바일 start 없이 read/respond/interrupt를 기능별로 표시한다. 기존 synthetic remote는 명시 mode에서 start를 유지하며, 예전 SHA receipt 호환은 그 mode에만 허용한다.
- pending 파일은 noBackupFilesDir/64KiB/원자적 저장·readback·엄격 decode다. 전송 전 저장과 lifecycle 재검사, 프로세스 재생성 후 조회만 복구, secret/본문 비저장, authority error 뒤 현재 인증 host/store/workspace/mode 확인, tuple 불일치·403·notFound 보존, clear 실패의 로컬 정리만 재시도를 구현했다. tombstone/purged는 다음 read 실패에도 cache를 즉시 제거한다.
- 최종 XML: client62 + app20, 실패/오류/skip0. `:app:verifySyntheticApk :app:lintDebug` 성공, lint 오류0·경고7(업데이트 제안5·기존 UseKtx2). 기존 pinned dependency/SDK를 유지했다.
- 캐시 손상으로 같은 고정 버전만 복구한 뒤 최종 offline Gradle 검증을 수행했다. 기존 코드로 되돌린 mutation 시험 한 건은 자동 승인 검토에서 거부되어 실행하지 않았다. 보호된 실제 `sendShared` 경로와 파일/클라이언트 seam 회귀로 검증했으며 거부된 시험을 RED 근거로 세지 않는다.
- ADB/AVD·폰·카메라/native UI·실제 모델·개인 프로젝트·마켓 서명 AAB/계정/게시를 실행하지 않았다. **G6는 보류**다. Python TLS loopback은 Android Keystore/카메라/실LAN 성공 근거가 아니다.


## 마켓 출시 준비 검토 — 2026-10-29

**분석·제안이며 출시 범위 확정이나 구현 승인이 아니다.** [REMOTE-026](../../docs/context/decisions.md#remote-026-qr-추가-실기-보류와-android-마켓-출시-목표)에 따라 같은 checkout의 소스·기존 debug APK와 공식 문서를 읽었다. 제품 소스/빌드·CI/서명 키·계정/외부 서비스는 변경하지 않았고 build/test/폰 실기를 재실행하지 않았다. 아래 과거 검증을 이번 결과로 합산하지 않는다.

### 코드에서 확인한 공백과 권장 순서

1. **일반 Mac 작업 연결이 최우선이다.** `PairingHost/HostMain.swift`는 `SyntheticPairingExecution`을 생성하고, `PairingRouter`는 합성 `startTask/interruptRun/answerApproval`과 state/events/receipt만 받는다. 일반 PlocDesktop은 숨김 합성 옵션이 없는 경우 legacy 경로다. Android의 목표만 있는 `StartTask`에는 프로젝트/제공자 선택이나 같은 세션 후속 요청 계약이 없다. 두 앱이 같은 실제 작업 정본을 보도록 통합하고, Mac에서 명시적으로 공유한 프로젝트/작업만 노출하는 경계가 필요하다. 개인 저장소를 자동 전환하거나 임의 경로/CLI 실행 API를 열지 않는다.
2. **첫 출시 권고는 같은 LAN의 Mac companion이다.** Mac 앱이 켜져 있고 깨어 있는 동안, Mac에서 시작한 실제 단일 작업을 Android에서 조회·출력 확인·지원되는 승인/질문 응답·중단하는 흐름부터 닫는다. 현재 Android가 지원하는 구조화 승인과 맞는 Codex를 먼저 연결하는 것이 작은 단위다. Claude의 raw PTY를 구조화 승인으로 간주하지 않으며 지원 범위를 별도로 정한다. 모바일 새 작업/대화 재개·병렬 통합은 이후 확장할 수 있다. 이는 제품 권고이며 Google Play가 특정 CLI·기능을 요구하는 것은 아니다.
3. **프로세스 종료 뒤 명령 결과 복구를 보완한다.** 현재 `RuntimeClient`의 pending ID/hash/run은 메모리뿐이다. POST 직후 앱 프로세스가 종료되면 특정 receipt를 다시 찾을 근거가 사라질 수 있다. 전송 전에 host/storage/task/run·command ID/hash 등 최소 접수 조회 메타데이터를 내구성 있게 기록하는 방식을 검토한다. 원문/secret 답변·재전송 body는 저장하지 않고 복원 후 같은 ID 조회만 한다. 저장 실패 때 송신하지 않으며 자동 재실행은 계속 금지한다. 이것은 제품 안정성 권고로, Play의 outbox 의무 규정은 아니다.
4. **일상적인 재접속과 기록 증가를 처리한다.** 현재는 Mac IP/저장소/인증서가 같아야 복구하며 인증서는 30일이다. IP 변경·인증서 만료/갱신·재설치·회수 시 복구 안내와 명시적 재페어링, 연결 잊기와 Mac 권한 회수의 차이를 제품 흐름에 넣는다. Android의 64 run/1 MiB frame 한도는 일반 작업 목록 연결 전에 paging/선택 조회 또는 명시적 지원 한도로 설계한다. 회전/백그라운드 복귀·인증 실패·저장 오류·동시 승인도 회귀 기준이다.
5. **Android와 Mac의 배포를 함께 준비한다.** 현재 Android 이름은 `Ploc · 합성`, debug ID는 `.synthetic`이고 모든 variant가 합성 fixture asset을 받는다. release용 이름·applicationId·버전·합성 체험 노출을 결정하고 release 검증/서명 AAB를 준비한다. Mac도 개발자용 명령 실행 대신 설치·QR·권한 회수·업데이트 안내를 제공해야 한다. 별도 pairing host는 macOS15+로 루트 앱의 macOS14+와 다르다. 일반 사용자에게 직접 배포할 Mac 앱의 Developer ID/공증은 [Apple 배포 절차](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)를 따르는 별도 준비이며 Google Play의 Android 제출 요건이나 서비스 등록 gate와 동일시하지 않는다.

LTE/relay·푸시·회원가입·결제·Mac 완전 종료/잠자기 중 실행·LaunchAgent 등록은 이 LAN 첫 출시안의 선행 기능으로 권고하지 않는다. 외부 네트워크/백그라운드 알림을 제품 약속에 포함하면 그때 키/회수·E2EE·남용 방지·운영비·권한과 실패 복구 범위를 별도로 설계한다. 실제 모델·개인 프로젝트 활성화 및 보류한 폰 실기는 사용자 재개 전까지 실행하지 않는다. QR 초점 A/B는 개선 판단이며 출시 제출 요건 자체는 아니다. 출시 전 기본 카메라/권한/취소·만료·접속/회수 검증의 면제로 해석하지 않는다.

### Google Play 공식 요건과 이 프로젝트의 상태

2026-10-29 확인한 공개 공식 문서 기준이며 제출 시 다시 확인한다. Google Play 우선 가정이고 스토어/계정 유형·개설일/출시 국가/무료·유료는 미확정이다.

| 구분 | 공식 요건·현재 판단 |
|---|---|
| target API | 공식 안내는 **2026-08-31부터 신규/업데이트 API36+**다. 현재 Gradle과 기존 debug APK가 target36이다. target 숫자만으로 최신 OS 동작 전체를 검증한 것은 아니다. [공식 요구](https://support.google.com/googleplay/android-developer/answer/11926878?hl=en) |
| AAB·서명 | 신규 Play 앱은 AAB와 Play App Signing을 사용하고 업로드 키로 bundle을 서명한다. 현재 outputs에는 debug APK/계측 APK만 있으며 앱 Gradle에 release signingConfig가 없다. 키 생성/등록은 실행하지 않았다. [App Bundle](https://developer.android.com/guide/app-bundle)·[서명](https://developer.android.com/studio/publish/app-signing) |
| 16KB | 공식 페이지는 API35+의 64-bit 기기 16KB 지원을 요구하고 **2027-02-01부터 미지원 업데이트를 출시할 수 없음**을 명시한다. 이전에 기억한 시행일을 현재 문서 대신 적용하지 않는다. Kotlin 소스만 보고 네이티브 코드가 없다고 판단하지 않는다. 기존 APK의 실제 ELF/ZIP 정렬은 아래처럼 검사했으며 최종 AAB와 16KB 환경은 아직이다. [공식 요구·검사법](https://developer.android.com/guide/practices/page-sizes) |
| 개인정보·스토어 정보 | 데이터 미수집 앱도 앱 내부와 스토어에 공개 개인정보처리방침 링크가 필요하다. 현재 앱 내부 링크는 없다. 비공개/공개 테스트와 production은 Data safety 대상이며 internal-only는 예외다. QR 영상 로컬 처리, 기기 키/모델명·주소·목표/답변·출력의 이동/보존/삭제·SDK를 대조해 작성한다. 계정/클라우드가 없다는 이유만으로 미수집을 확정하지 않는다. 로컬 처리·E2EE 예외도 실제 release 흐름과 맞아야 한다. 광고 유무/대상 연령/콘텐츠 등급·지원 연락처·설명/스크린샷도 준비한다. [심사 준비](https://support.google.com/googleplay/android-developer/answer/9859455?hl=en)·[Data safety](https://support.google.com/googleplay/android-developer/answer/10787469?hl=en)·[앱 설정](https://support.google.com/googleplay/android-developer/answer/9859152?hl=en) |
| 심사자 접근 | 인증/위치 등으로 제한된 기능에 접근할 정보가 필요하다. 공식 접근 안내는 항상 사용 가능·재사용 가능·위치 무관·영문 설명을 요구하며 QR은 static URL 제공을 안내한다. 현재 사설 LAN+120초/일회용 QR+Mac 사람 승인만으로 외부 심사가 가능하다고 판단할 수 없다. companion 설치/요구 OS/같은 LAN 조건과 재현 절차를 명시하고 외부 심사자의 접근 경로를 제출 전에 해결한다. 현재 오프라인 합성 체험만으로 실제 원격 기능 심사까지 충분하다고 단정하지 않는다. 이를 이유로 만료/승인/인증을 우회하거나 릴레이를 필수라고 단정하지 않는다. [접근 요구](https://support.google.com/googleplay/android-developer/answer/15748846?hl=en) |
| 계정·테스트 | **2023-11-13 이후 개설한 개인 계정**이면 최소12명·연속14일 opted-in 비공개 테스트 뒤 production 접근을 신청한다. 기간만 지나면 자동 출시되는 것은 아니다. 조직/그 이전 개인 계정에 이 조건을 일괄 적용하지 않는다. 신규 개인 계정의 실제 Android 기기 확인, 조직의 D-U-N-S 등 신원 요건은 계정별로 확인한다. 계정 신규 개설 시 공식 일회 등록비는 US$25이나 지금 결제/개설하지 않는다. [테스트](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en)·[기기 확인](https://support.google.com/googleplay/android-developer/answer/14316361)·[계정 유형](https://support.google.com/googleplay/android-developer/answer/13634885)·[시작/등록비](https://support.google.com/googleplay/android-developer/answer/6112435?hl=en) |

### 이번에 실제 수행한 읽기 검사

- 소스/manifest/Gradle/문서·`git status --short`를 대조했다. 제품 수정/빌드·단위/계측 테스트·ADB/화면 도구는 실행하지 않았다.
- 기존 `app/build/outputs/apk/debug/app-debug.apk`를 ZIP/ELF로 직접 읽었다. `libandroidx.graphics.path.so`가 arm64-v8a/armeabi-v7a/x86/x86_64에 포함돼 있고 각 PT_LOAD의 `p_align`은16384다. AndroidX를 포함하므로 ‘순수 Kotlin라 16KB 확인 불필요’라고 판단하지 않는다.
- `/Users/hyun/Library/Android/sdk/build-tools/35.0.0/zipalign -c -P 16 4 mobile/android/app/build/outputs/apk/debug/app-debug.apk`: **exit0**. 기존 debug APK의 ZIP 정렬 검사만 통과했다. 새 빌드/최종 release AAB/Play가 생성한 split APK/16KB 환경 실행 검증은 아니다.
- 같은 SDK의 `aapt2 dump badging`은 **exit0**, debug applicationId/versionCode1/versionName0.2.0-pairing·target36·앱 이름·네이티브 ABI를 확인했다. APK에 합성 fixture가 실제 포함돼 있다.

권장 다음 단위는 **일반 Mac 공통 엔진/작업 정본과 프로젝트별 공유 권한의 통합 설계 → 실제 단일 작업 조회·지원 응답 → 프로세스 종료 복구 → 배포/심사 경로 → 사용자 재개 후 출시 전 검증**이다. 앱 이름/패키지/키·계정·과금 등 선택과 실제 구현은 아직 실행하지 않았다.

## 모바일 UX 상세 설계·구현·합성 검증 — 2026-10-29

**작업 목록+이어서 보기, 상단 연결 관리, 작업별 상세·요청 검토를 구현했다.** [상세 상태/이동/복구·실행 계획](UI_UX_IMPLEMENTATION.md)이 이번 구현의 정본이다. 아래 인계·검토 시점의 ‘미구현’은 당시 이력이다. 같은 checkout의 기존 변경을 보존했으며 병렬 agent/worktree·commit/push/PR은 사용하지 않았다.

- Compose를 Activity/lifecycle, 화면 탐색·목록/상세/새 요청/연결 관리, 승인/질문, 순수 projection으로 분리했다. 하단 탭·가짜 채팅/프로젝트/모델은 없다. 승인 대상과 영향·원문 출력·접수와 실행 결과를 구분한다. 다른 run의 요청은 해당 작업으로 이동하며 현재 상세에 섞지 않는다. 선택/스크롤 복원·새 출력 이동·실종된 선택의 명시 안내, 큰 글자 상단 두 줄 배치를 추가했다.
- 전경 polling Job 하나, active 2초/idle 10초, 실패 뒤2/4/8초 재시도 후 중지, BLOCKED 즉시 중지다. 수동 조회/명령은 polling 취소·합류 뒤 실행하며 ON_STOP/세대·최종 POST 경계를 보존한다. 승인 대기는 요청 시간을 포함한 단조 시계120초 deadline이고 재조회로 늘어나지 않는다.
- 실패 회귀로 pending 명령이 인증 거부를 가리는 문제, 응답 유실을 연결됨으로 남기는 문제, 다른 payload/run receipt 수용, 출력 청크의 이모지 분할을 재현하고 고쳤다. 만료 요청의 주 행동도 다시 조회로 고정했다. receipt는 Mac의 sorted Codable 명령 해시와 ID/run을 대조한다. 실제 Swift DTO의 UUID/슬래시/인용부호/Unicode·답변 키 golden과 실제 네트워크로 호환성을 확인했다. 원문/답변을 재전송용 state/디스크에 저장하지 않는다.
- QR 전용 스캔 Activity는 기존 ZXing4.3.0을 사용한다. 정사각 프레임·취소·조명·해독 완료 피드백, 권한/카메라 실패 구분, 로컬 검증/키·LAN·기기 승인/승인 조회·첫 상태·Compose 프레임·갱신 시간을 추가했다. AUTO 기본을 유지하고 CONTINUOUS는 같은 조건 비교 후보다. 시간 진단은 메모리의 구간/결과·요청 초점/프로세스 첫 진입 여부만 보존한다. QR/token/주소/지문/secret·영상은 진단에 넣지 않는다.

이번 실제 검증:

| 검증 | 실제 결과 |
|---|---|
| Android JVM `:client:test :app:testDebugUnitTest` | **37+12 pass**, 실패/오류/skip0. 정상/중복/단절·취소/인증/receipt·기록 한도/출력128KiB·총512KiB·선택/질문·deadline/조회 backoff 회귀 |
| `:app:verifySyntheticApk :app:lintDebug :app:assembleDebugAndroidTest` 포함 최종 `--rerun-tasks` | **87 task 실제 실행,30초**. APK 공유 fixture 일치. lint 오류0·기존 경고3(NewerVersionAvailable1/UseKtx2). 기존 ConnectionLifecycleTest의 nullable 경고1은 남음 |
| 새 전용 API34 arm64 AVD UI 회귀 | **3개×3조건=9회 pass**.390dp/1.0·320dp/1.3·320dp/2.0 dark. 목록→상세→승인→정상 접수→같은 작업 재조회, 긴 secret 답변의 화면 제거 시 삭제, 실제 키보드→새 요청→접수 run 이동. 스크린샷에서 큰 글자 제목 말줄임을 발견해 상단을 두 줄로 고쳤고 최종 화면도 직접 확인 |
| 실제 Mac TLS·Android Keystore E2E | **2 pass**, 합성 자식 효과1회, 응답 유실 후 receipt 조회만 복구, Mac 재시작/기기 회수. 실제 모델0. 새0700 저장소·임시 QR/키는 driver가 정리 |
| `swift test --package-path mobile/mac-pairing` | **11 pass/0.018초**. Mac 제품 소스·QR 정수 격자는 이번에 변경하지 않음 |

초기 UI 계측은 클릭 직후 다음 행동을 보내는 경합과 접근성 캐시 때문에 실패했다. 실제 화면/CONNECTED state와 접근성 결과를 대조한 뒤 idle/화면 조건 대기·캐시 갱신으로 도우미를 수정했다. 큰 글자의 화면 밖 요소를 동시에 요구하던 assertion도 현재 목적지/작업 pane 기준으로 수정했다. 통과하지 않은 초기 실행을 최종 통과 수에 합산하지 않았다.

재현: [Android README](README.md)의 빌드 명령, 전용 `ploc_pair*` 에뮬레이터에서 `python3 mobile/android/scripts/verify-ui.py --serial emulator-5584`, [Mac README](../mac-pairing/README.md)의 network driver를 사용한다. UI runner는 휴대폰/다른 AVD를 거부하고 시험 AVD의 배율·글자·night mode를 복원한다. UI 테스트도 emulator+명시 opt-in이 없으면 실행하지 않는다. 결과는 Git 제외 `app/build/uiux-validation/`와 `app/build/pairing-validation/`에 있다. 실행 로그는 `/private/tmp/ploc-ux-final-{android,ui,network}.log`, Swift는 `/private/tmp/ploc-ux-swift.log`다.

정리 완료: 이번 `ploc_pair_ux_20261029`(API34/ranchu)의 이름·PID·전용 임시 경로를 대조하고 종료·삭제했다. 소유 E2E 호스트 잔존0, 시험 키/QR 정리, 기존 AVD/SDK·개인 휴대폰·공용 ADB 보존을 확인했다. 비밀값 없는 정리 결과는 `app/build/uiux-validation/cleanup-summary.json`이다.

**남은 실기/한계:** 실제 폰 카메라·Wi-Fi 지연/초점 A/B·권한 거부/회전·만료·TalkBack 음성 순서·물리 화면의 첫 pixel 표시는 미검증이다. `FIRST_RENDER`는 Compose 프레임 콜백이며 물리 표시 시각이 아니다. `프로세스 첫 진입/재진입`도 하드웨어 cold/warm의 확정 근거가 아니다. 이전 PNG/loopback 수치를 이번 개선 효과로 재사용하지 않는다. 휴대폰 화면·영상·ADB UI는 읽지 않았다. 일반 앱/개인 프로젝트·영속 outbox·relay/LTE/푸시·모델·서비스 등록/비용·OS 보안 설정·Git 게시 보류를 유지한다.

## 새 세션 인계 — 2차 UX 검토 이후 상세 설계·구현 — 2026-10-29

사용자 최신 요청: **“좋아. 더 좋은 Ui/ux 또는 참고할 서비스가 있는지 한번 더 검토해줘. 그리고 그 뒤에 새 세션에서 상세하게 설계한 뒤 구현하는걸로 하자”**. 이 요청에 따라 추가 검토를 마쳤고 같은 checkout의 새 채팅으로 상세 설계·구현을 인계한다. 현재 채팅은 인계 뒤 제품/문서 수정을 멈춘다. fork·worktree·전체 대화 복제·병렬 agent는 사용하지 않는다.

- [UI_UX_REVIEW.md](UI_UX_REVIEW.md)가 최신 검토·새 세션 작업 순서의 정본이다. HAPI 공식 세션 목록/상세 이미지, Happy 공식 모바일/연결 문서와 Android 스토어 Sessions 화면, Claude Remote Control 복구 문서, Android 탐색/설정 배치 지침을 실제 확인했다. Omnara는 공개 소개/작은 홍보 화면만 확인해 핵심 UI 근거로 채택하지 않았다. 가입/설치/페어링/모델 실행 없음.
- 최신 추천: **작업 목록 기반+이어서 보기 / 상단 연결 관리 / 상태별 한 가지 주 행동**. 연결·run 진행·사용자 확인 필요·조회 신선도를 구분한다. 하단 두 탭·가짜 채팅/도구 카드·모든 승인 뒤 unknown으로 가는 기존 시안의 단순화를 실제 설계로 복사하지 않는다.
- 사용자는 재검토 뒤 **새 세션에서 상세 설계하고 이어서 구현**하는 순서를 요청했다. 현재 상세 설계·제품 UI·속도 개선 구현은 아직이다. 새 세션은 문서/현재 코드에서 구체 화면/상태/이동/접수·오류/취소·계측/검증 기준을 닫고 Kotlin/Compose 구현과 가능한 합성 검증까지 이어간다. 기존 요청 범위의 통상적인 배치 선택으로 작업을 다시 허락받는 것으로 끝내지 않는다.
- 먼저 AGENTS·MASTER_PLAN·decisions·backlog·UI_UX_REVIEW·UI_UX_DESIGN·이 문서 최신부·양쪽 README와 실제 Compose/ViewModel/client/QR 코드·테스트·git status를 확인한다. 기존 미커밋 변경을 모두 보존하고 commit/push/PR 없이 같은 checkout에서 작업한다.
- 이전 기준 테스트 Swift11·Android31+2, 최종 PNG p50 2.171ms/p95 3.659ms·loopback state p50 6.842ms/p95 7.674ms는 아래 기록의 실제 결과다. **이번 2차 검토에서 새 제품 테스트/실기/측정은 하지 않았다.** 실제 폰 카메라·Keystore·Wi-Fi 및 개선 효과는 여전히 미측정이다.
- 휴대폰 screenshot·카메라 영상·ADB UI 읽기 거부와 pin·Keystore·Mac 명시 승인/회수·receipt·자동 재전송 금지 경계는 유지한다. 별도 합성 에뮬레이터/사용자 직접 조작을 사용하며 Mac native 화면은 잠금부터 확인한다. 새 실기는 새0700 합성 저장소/QR이 필요하다.
- 실제 모델·일반 앱/개인 프로젝트 통합·영속 outbox·서비스 등록·외부 relay/LTE/푸시·요금·OS 보안 설정 변경·Git 게시는 범위 밖이다. 기존 SDK/AVD/개인 앱 데이터를 보존한다. 새로운 dependency/프로토콜/API 범위 변화가 필요하면 근거·영향·대안을 먼저 제시한다.

## UI/UX 조사·시안·합성 기준 측정 — 2026-10-29

새 채팅에서 [UI_UX_DESIGN.md](UI_UX_DESIGN.md)에 공식 공개 화면 근거·현재 흐름 문제·화면별 상태·구현/측정 순서를 구체화했다. ChatGPT Remote의 프로젝트 선택/본문 화면과 Orca 공식 모바일 홈 이미지를 실제로 열어 확인했다. **작업 목록 중심 추천안과 최근 작업 중심 대안의 조작 가능한 시안**을 준비했다. 연결/스캔/기기 승인·작업별 승인/출력·단절/미확인/인증 거부/만료를 다룬다. 아직 사용자 설계 확인 전이며 제품 Compose/ViewModel/client/Mac 소스는 수정하지 않았다.

- 최종 10-29 재측정: 실제 원본 738px QR PNG의 일반 ZXing3.4.1 해독 warmup10+50회 p50 **2.171ms**, p95 **3.659ms**. 새 loopback TLS 호스트의 인증 state 조회 warmup5+30회 p50 **6.842ms**, p95 **7.674ms**. p95 계산은 nearest-rank로 수정해 재실행하고 state 원시 표본을 보존했다. Python/OpenSSL 서명이며 Android Keystore·카메라·Wi-Fi 수치가 아니다. 휴대폰 실제 인식 병목/개선 효과는 아직 미측정이다.
- 현재 앱의 전경 출력/승인 주기 조회 부재, 전체 승인을 선택 작업과 무관하게 표시하는 구조, 연결 설정·목록·출력 혼합, 횟수 기반 승인 대기 시간을 코드로 확인했다. 보안 우회라고 주장하지 않으며 client/host의 최종 scope·receipt 검사는 유지한다.
- 기준 회귀를 실제 재실행: Swift **11 pass/0.008s**, Android **JVM31+ViewModel2 pass**, 실패/오류/skip0·29 task 실제 실행/22초. 기존 경고2건, 최초 Swift sandbox cache 접근 실패 뒤 권한 허용 재실행을 설계 문서에 기록했다. APK/lint·Android 계측·카메라 실기는 이번 재실행하지 않았다.
- ADB 목록 조회는 sandbox daemon listener 권한 오류로 실패했다. 기기0개로 해석하거나 추가 권한으로 휴대폰을 읽지 않았다. 실제 휴대폰 화면·카메라 영상·개인 앱 데이터는 사용하지 않았다.
- loopback 시험은 합성 run0/model0·최종 grant0·호스트 정상 종료·0700 임시 키/QR 삭제를 확인했다. 비밀값 없는 결과와 재현 코드는 Git 제외 `app/build/uiux-research/`에 있다. 같은 checkout의 기존 변경·실제 모델/개인 프로젝트·relay/LTE/푸시·영속 outbox·서비스/비용·OS 보안·Git 보류를 유지한다.

다음은 시안의 추천 흐름 확인 후 같은 checkout에서 Compose 화면 분리·전경 읽기 갱신·스캔 계측을 구현하고 실패 회귀와 합성 에뮬레이터를 검증하는 것이다. 아래 ‘새 세션 인계’는 이 조사의 출발점이며 조사/시안 미실행 문구는 당시 상태다.

## 새 세션 인계 — 인식 속도·모바일 전체 UI/UX 개선

2026-10-28 실기 후 사용자 요청: **“일단 인식 속도를 더 높여야 할 것 같고, 앱이 아직 서비스 할 수 없는 수준이야. chatgpt 모바일 앱의 remote화면이나 orca모바일 앱 ui를 참고하여 앱의 전체적인 ui와 ux를 개선해야 돼.”** 단순 색상/문구 수정에 한정하지 않고, QR 인식 체감 속도와 모바일의 연결·작업 탐색·출력·승인·복구 흐름 전체를 개선하는 다음 작업이다. 아직 이 요청의 레퍼런스 조사·시안·구현·속도 측정은 수행하지 않았다. 이 채팅은 이 기록 후 구현을 멈추고 같은 checkout의 새 채팅에 인계한다.

- 먼저 AGENTS·MASTER_PLAN·decisions·backlog·양쪽 README·아래 실기 결과와 현재 Compose/ViewModel/client, Mac QR 코드를 확인한다. 기존 tracked/untracked 변경을 전부 보존하며 fork/새 worktree·commit/push/PR 없이 현재 checkout을 쓴다.
- ChatGPT 모바일 remote 화면과 Orca 모바일의 **실제 공개 화면/공식 자료·확인 가능한 기존 참조**를 조사한다. 제품명·화면·기능을 추측하거나 다른 제품의 화면으로 바꾸어 설명하지 않는다. 확인 가능한 레퍼런스를 먼저 제시하고, 꼭 필요한 모호함만 질문한다. 기존 Kotlin/Compose 앱을 유지하며 Android용 정보 구조·주요 상태·시안을 구체화한 뒤 구현한다. 서비스/배포 준비가 완료됐다는 뜻으로 해석하지 않는다.
- QR 속도는 **현재 수치 미측정**이다. 앞선 결함 수정으로 스캔 성공만 확인했다. 카메라 시작·QR 해독·네트워크 페어링/기기 승인 대기·상태 조회 시간을 나누고, 합성 환경/허용된 실기에서 기준값과 개선 결과를 비교한다. 인증서 pin·Keystore·명시적 기기 승인/회수·정확한 receipt·재전송 금지 경계를 성능을 이유로 완화하지 않는다. 스택/의존성/QR 프로토콜 변경은 근거와 영향부터 확인한다.
- 첫 화면에서 연결 여부와 다음 행동이 분명해야 한다. 작업 목록/선택·진행 출력·승인 필요·단절/재조회·권한 회수/만료를 실제 사용 흐름으로 설계한다. 아직 없는 기능을 작동하는 메뉴처럼 노출하지 않는다. 기존 합성 기능과 상태/transport 분리를 보존한다.
- 직전 변경: `PairingQRLayout.swift`·`PairingQRLayoutTests.swift`·`PairingHost/HostMain.swift`의 정수 QR 픽셀 표시/스캔 안내, 양쪽 README와 맥락 문서. 최종 Swift11·Mac 번들 성공, 실제 SM-S908N(Android16/API36)의 카메라/LAN·합성 작업1회·단절 조회·회수 뒤 차단을 확인했다. Android JVM31+ViewModel2·계측2는 10-26 결과이며 이번 재실행이 아니다.
- 실제 휴대폰 화면의 ADB 읽기는 사용자가 거부했다. 새 허가 없이 휴대폰 스크린샷/카메라 영상을 읽지 않는다. 사용자의 직접 조작/결과 확인이나 별도 합성 에뮬레이터·시안으로 검증한다. Mac 화면은 CUA로 확인할 수 있으나 잠금 여부를 먼저 확인하고, 닫힌 앱의 AX timeout을 반복하지 않는다.
- 마지막 회수 시험 후 **허용 기기0, run1/exited·receipt2·효과1**, 소유 Mac 호스트 종료와 임시 키/QR/DB·QR 스크린샷 삭제까지 마쳤다. 새 연결 시험은 새 합성 저장소/QR이 필요하다. 기존 AVD·SDK·개인 앱 데이터는 보존했다. 실제 모델·개인 프로젝트 통합·서비스 등록·외부 relay/LTE/푸시·외부 비용·OS 보안 설정 변경은 계속 범위 밖이다.

## 실제 휴대폰·Mac 창 검증 완료 — 2026-10-28

**Samsung SM-S908N, Android 16/API 36에서 실제 카메라 → LAN TLS 연결 → 합성 작업/승인 → 조회 복구 → 기기 회수를 확인했다.** 사용자가 휴대폰을 직접 조작하고 화면 결과를 확인했으며, Mac 창은 화면 도구로 직접 확인·조작했다. 사용자가 휴대폰 화면 읽기를 원하지 않아 휴대폰 스크린샷·카메라 영상은 읽지 않았다. 아래 10-26의 잠금/기기 미연결·실기 미완료는 당시 기록이다.

### 발견한 결함과 최소 수정

- 기본 카메라는 QR을 인식했으나 처리할 앱이 없다고 표시했다는 사용자 보고가 있었다. QR은 `ploc-pair:v1:` 데이터이고 Android는 앱 내부 `ScanContract`로 읽는다. Mac 안내와 양쪽 README에 **Ploc 앱 안의 ‘Mac QR 스캔’**을 명시했다. 외부 카메라용 deep link나 인증 경로는 추가하지 않았다.
- 앱 내부 카메라는 여러 거리에서도 노란 위치 후보만 보이고 해독하지 못했다. 실제 QR PNG를 앱과 같은 **ZXing core 3.4.1 일반 detector**로 검사했다. 원본 738px는 성공, 기존 340pt의 1x/2x 표시를 재현한 340/680px 축소는 실패, 정수 격자의 246/369/492/615/984px는 성공했다. `PURE_BARCODE`에만 의존하지 않았다.
- 원인은 고정된 340pt에 맞추면서 QR의 작은 칸(module)이 화면 픽셀에 불균일하게 배분되는 표시 방식이었다. `PairingQRLayout`이 실제 module 수와 display scale로 **칸당 정수 픽셀·최소 2px**를 계산한다. SwiftUI는 이 크기를 사용하고 기존 흰 여백·인증서·QR 형식·TLS/기기 승인 경계를 유지한다. 1x의 큰 QR도 최소 창 폭 안에 들어가는 회귀를 추가했다.
- 기존 340pt 동작으로 회귀 2개가 assertion 실패하는 것을 확인한 뒤 수정했다. 최종 **Swift 11개 통과, 0.011초**, Mac 번들 빌드 성공. 수정된 **실제 Mac 창 스크린샷**도 일반 ZXing detector로 해독됐다. 같은 휴대폰 앱을 재설치하지 않고 사용자가 새 QR 스캔 후 승인 단계로 넘어갔다고 확인했다. 다른 모든 카메라/화면 배율의 검증으로 확대하지 않는다.

### 실제 조작과 관측 근거

- Mac 잠금 해제와 USB 연결 기기를 확인하고 지정된 휴대폰에 debug 합성 APK를 `install -r`로 설치했다. 앱 데이터 초기화·다른 앱/OS 설정 변경은 하지 않았다. 이후 휴대폰 UI는 사용자가 조작했다.
- Mac에서 별도 이름의 합성 기기로 **새 QR 생성·승인 대기/전체 지문·승인·거절·회수**를 직접 조작했다. 승인 전 HTTP 403 → 승인 뒤 state 200/실행 0개 → 회수/거절 뒤 403과 목록 제거를 확인했다. 이 합성 기기를 실제 휴대폰의 성공 근거로 섞지 않았다.
- 수정 뒤 실제 휴대폰이 카메라로 QR을 읽었고 Mac에 같은 모델의 허용 기기가 표시됐다. 사용자는 휴대폰에서 합성 요청·이번 요청 허용 후 `SYNTHETIC COMPLETE`를 확인했다. Mac 전용 저장소에서 **run 1개/exited, receipt 2개, 자식 효과 1줄**을 직접 확인했다.
- 사용자가 `단절 시험` → `다시 조회` 후 기존 작업/출력이 유지된다고 확인했다. Mac의 실제 휴대폰 `기기 권한 회수` 버튼을 누르고 목록 제거를 확인했다. 사용자는 이후 조회의 인증 거부 안내와 새 요청 비활성화를 확인했다. 마지막 run/효과는 계속 1개, grant는 0개였다.
- Mac 창 닫기 뒤 소유 호스트 종료를 PID로 확인했다. 닫힌 앱의 화면 재조회는 timeout을 반환했으므로 이를 종료 성공 근거로 삼지 않았다. 이번 0700 임시 저장소의 키·QR·합성 DB와 QR이 담긴 Mac 스크린샷을 정리했다. 휴대폰 화면·개인 프로젝트·모델·서비스/relay·외부 요금·commit/push/PR은 사용하지 않았다.

비밀값 없는 로컬 결과는 Git 제외인 `app/build/pairing-validation/physical-summary-20261028.json`, Swift RED/GREEN과 최종 번들 로그는 `/private/tmp/ploc-pair-20261028-{qr-red,qr-green,final-swift,final-bundle}.log`다. Android 소스는 이번 수정에서 바꾸지 않았으며 10-26의 JVM31+ViewModel2·계측2 결과를 이번 재실행으로 표시하지 않는다. 실제 휴대폰의 권한 거부/스캔 취소·별도 만료 촬영·호스트 재시작 후 재접속·다른 모델/화면 배율은 추가 실기 항목이다. 일반 앱/개인 프로젝트·영속 outbox·LTE/relay/푸시는 계속 범위 밖이다.

## 새 세션 인계 — 실기·Mac 화면 확인

2026-10-26 사용자가 다음 작업을 새 세션에서 수행하도록 요청했다. 다음 단위는 **실제 휴대폰 카메라/Wi-Fi 연결과 Mac QR·기기 승인/회수 창의 시각·직접 조작 검증**이다. 먼저 아래 실제 결과와 `docs/context/MASTER_PLAN.md`·`decisions.md`·`backlog.md`, 양쪽 README를 읽고 현재 코드와 미커밋 변경을 확인한다. 원 세션은 이 기록 뒤 구현을 멈추며 같은 checkout을 새 채팅에 인계한다.

- Mac 화면 도구가 잠금 상태에서 장시간 반환되지 않은 이력이 있다. 잠금 해제 여부를 빠르게 확인하고, 잠겨 있으면 장시간 재시도하거나 자동 해제·보안 설정 변경을 하지 않는다. UI 진입/TLS 성공과 실제 창 시각·클릭 검증을 구분한다.
- 전용 AVD와 임시 키/QR 저장소는 정리됐다. 필요하면 격리 시험 환경을 새로 만든다. 실제 휴대폰은 사용자가 시험할 기기를 지정한 뒤 설치/카메라/Wi-Fi를 검증하며, 필요한 사용자 조작을 짧게 안내한다. 독립적으로 가능한 확인은 계속한다.
- 합성 작업만 사용한다. 일반 앱/개인 프로젝트 연결, 영속 outbox, 외부 relay/LTE/푸시, 모델 호출, 서비스 등록, 요금·OS 보안 변경, commit/push/PR은 이번 인계 범위에 넣지 않는다. 기존 tracked/untracked 변경과 검증 보고서를 보존한다.

### 새 세션에서 실제 확인한 준비 상태 — 2026-10-26

- 현재 checkout과 기존 tracked/untracked 변경을 확인하고 보존했다. `ioreg -n Root -d1`의 `CGSSessionScreenIsLocked=Yes`, `adb devices -l`의 연결 기기 0개를 확인했다. 사용자에게 시험할 휴대폰 모델·같은 Wi-Fi/USB 연결·직접 Mac 잠금 해제를 요청했으며, 기기 지정 전 설치·기기 조작은 하지 않았다. 잠긴 Mac의 화면 도구를 호출하거나 잠금을 자동 해제하지 않았다.
- 현재 소스로 `swift test --package-path mobile/mac-pairing`: **9 pass, 0.008초**. Android `:client:test :app:testDebugUnitTest --rerun-tasks`: **31+2 pass, 실패/오류/skip 0**, 29개 task 실제 실행·16초. 최초 실행의 `UP-TO-DATE`와 구분했다. 테스트 소스의 nullable fixture 경로에 관한 Kotlin 경고 1개는 남아 있다.
- `:app:verifySyntheticApk :app:lintDebug` 성공(다른 요청 task 포함 24초), APK 공유 fixture 일치·lint 오류 0/경고 7. `bash mobile/mac-pairing/scripts/build-app.sh` 성공, `verify-ui-process.py`의 **native UI 진입 TLS 준비·SIGTERM 정상 종료 true, visualLayoutVerified false**를 재확인했다. 이번 세션에서는 에뮬레이터 계측을 다시 실행하지 않았다.
- 로컬 로그: `/private/tmp/ploc-pair-physical-{swift,android,jvm,bundle,ui-entry}.log`. 종료 후 `PairingHost` 프로세스 0개, `ploc-pair-ui-smoke-*` 임시 디렉터리 0개를 확인했다. 새 AVD를 만들지 않았고 기존 SDK/AVD/개인 휴대폰은 변경하지 않았다.
- 새 결함을 재현하지 못해 제품 소스는 수정하지 않았다. [README의 실기 절차](README.md#실제-휴대폰mac-창-검증-절차)에 지정 serial 설치·카메라 취소/거부·만료 QR·지문 대조·Mac 거절/승인/회수·재시작 후 조회의 조작과 판정 기준을 추가했다. **실제 휴대폰 카메라/Wi-Fi와 Mac 창 시각·클릭 검증은 사용자 기기 지정/잠금 해제 전까지 미완료다.** 아래 계측 2개 통과는 이전 세션 결과다.

## 현재 구현·검증 결과 — 2026-10-26

**회원가입 없는 실제 Mac 프로세스↔Android 앱 연결을 구현했다.** 별도 `mobile/mac-pairing` 호스트가 기존 공통 RuntimeHost를 읽어 합성 작업을 실행한다. QR·TLS 인증서 pin·Android Keystore 기기 키·Mac 명시 승인·grant 저장/회수·receipt 조회 복구를 구현했다. 실제 모델/개인 프로젝트/외부 relay/서비스 등록은 사용하지 않았다. 아래 2026-10-25 인계·첫 단위는 구현 전 또는 당시의 이력이다.

### 실제 검증

- `swift test --package-path mobile/mac-pairing`: **9 pass**, 실패 0. QR 만료/소비, 승인 전 차단, 서명·키·재전송·다른 호스트 지문, nonce 만료/한도/재시작, grant 저장 실패/손상/복원/회수, 기존 허용 키의 로컬 연결 복구, HTTP smuggling/크기 제한을 검사했다.
- `:client:test`: **31 pass**, `:app:testDebugUnitTest`: **2 pass**. 기존 22개 회귀를 보존하고 QR·서명 입력·스키마 5/6·승인 runID·인증 거부 입력 차단·IO 큐/nonce 대기 중 단절/취소·늦은 연결 복구를 추가했다.
- `:app:verifySyntheticApk :app:lintDebug :app:assembleDebugAndroidTest`: 성공. APK 공유 fixture 대조 통과, lint **오류 0/경고 7**(의존성 업데이트 5·KTX 제안 2). 경고를 숨기지 않았다.
- 격리 **API 34 arm64 에뮬레이터**의 실제 계측: **2 pass, 4.691초**. Mac QR **PNG 픽셀** 해독→TLS/Keystore 서명→승인 전 조회 차단→Mac 로컬 승인→합성 요청/승인→응답 유실 주입 후 receipt 조회만 복구→전체 출력/중복 승인 차단→잘못된 인증서 거부→Mac 재시작 후 같은 pin/grant/journal 복원→기기 회수 뒤 입력 차단을 확인했다. 실제 합성 자식의 승인 효과는 **1회**, 자동 재전송 0이다. Compose 첫 화면의 QR 버튼·Activity 시작/종료와 스크린샷도 확인했다.
- Mac 앱 번들 빌드·**native UI 진입점의 실제 TLS 준비/SIGTERM 정상 drain** 검증 성공. 시각 배치/마우스 조작은 Mac 잠금으로 미검증이다. 잠금을 해제하거나 보안 설정을 변경하지 않았다.
- 독립 읽기 검토가 찾은 초기 복구·지연 POST·IO 큐 세대 경합을 assertion RED→최소 수정→같은 회귀 통과로 고정하고 재검토했다. 새로운 차단 지적은 없었다.

로컬 결과는 Git 제외인 `app/build/pairing-validation/summary.json`, `instrumentation.log`, `first-screen.png`다. 최신 실행 로그는 `/private/tmp/ploc-pair-20261026-{swift,android,e2e,bundle}.log`, `/private/tmp/ploc-pair-ui-smoke.log`에 있다. Mac 창 검증 도구는 잠금 상태에서 종료되지 않아 시각 검증을 완료하지 못했으며, 반환 뒤 현재 코드로 회귀/E2E를 다시 실행했다. 도구 대기 시간을 구현/테스트 시간으로 표시하지 않는다.

### 변경 범위와 실행

- Mac 새 독립 package: `PairingAuthority`(기기 신뢰)·`TLSIdentity/TLSServer/HTTPMessage`(TLS/예산)·`PairingRouter`(허용 RPC)·`SyntheticPairingExecution`(고정 실제 자식)·`PairingHost`(QR/명시 승인 UI와 CLI). 루트 엔진/Package/fixture는 수정하지 않고 상대 symlink로 읽는다.
- Android: `PairingProtocol`, `DeviceRequestExchange`, `AuthenticatedRuntimeTransport`, `AndroidDeviceIdentity`, `WorkspaceViewModel`, Compose 연결 화면과 JVM/계측 회귀. 로컬 QR 인식에 ZXing Embedded 4.3.0을 추가했다. 카메라 인식기를 직접 만드는 것보다 작으며 외부 인식 서버를 사용하지 않는다.
- Mac TLS identity는 메모리 전용 PKCS#12 import를 위해 **macOS 15+**다. 별도 임시 저장소의 key 0600/디렉터리 0700을 사용하며 Apple 개발자 서명 identity/OS 신뢰 설정/키체인 등록과는 별개다.
- 네트워크 검증 중 LibreSSL EC 명시적 파라미터의 Java 비호환과 승인 command `runID` 누락을 실제로 발견했다. named curve와 정확 runID를 적용하고 합성 host에도 동일 계약 검사를 추가했다.
- 저장소 schema가 다른 Mac 작업에서 4→5→6으로 바뀐 것을 실제 소스로 확인했다. 지원 버전을 명시 검사하고 최종 스키마 6으로 E2E를 다시 통과했다.

[Mac 실행·네트워크 재현](../mac-pairing/README.md), [Android 빌드·화면·복구](README.md), [설계와 체크리스트](PAIRING_PLAN.md)를 따른다. 일반 PlocDesktop의 개인 저장소·고수준 workspace/diff/PTY는 연결하지 않았다. 원격 허용 범위는 전용 합성 저장소의 start/interrupt/approval과 state/events/receipt다.

### 남은 범위

실제 휴대폰 카메라·Wi-Fi AP, Mac 창의 잠금 해제 후 시각/기기 버튼 조작, 일반 앱 통합·개인 프로젝트 권한, 영속 모바일 outbox, relay/LTE/E2EE/푸시, 잠자기/완전 종료 뒤 연결, 배포 서명은 미검증 또는 미구현이다. 네트워크 E2E 성공을 해당 범위로 확대하지 않는다. 새로운 실제 모델/외부 서비스/요금/보안 설정 변경은 수행하지 않는다. commit/push/PR 없음. 전용 AVD `ploc_pair_e2e`와 이번 키/QR 임시 디렉터리를 종료·삭제했고 관련 호스트/자식 프로세스 잔존 0을 확인했다. 기존 AVD·개인 휴대폰·SDK·공용 ADB와 검증 보고서는 유지했다.

---

## 과거 인계 — 회원가입 없는 QR·기기 인증

2026-10-25 사용자 후속 요청: “좋아, 다음은 회원가입 없는 QR 페어링과 기기 인증을 구현해서 Mac과 Android가 실제로 연결되게 해줘. 실제 모델 호출 없이 합성 작업으로 검증해줘.” **실제 Mac–Android 연결·QR·기기 인증 구현과 합성 E2E 검증이 승인됐다.** 과거의 ‘실제 연결 미구현/보류’는 현재 상태이며 이 요청을 다시 승인받을 이유가 아니다. 사용자 지시대로 실제 모델은 호출하지 않는다.

이 채팅은 Android 첫 단위의 구현·경계 회귀·독립 검토·에뮬레이터 검증을 마쳤다. 여러 단계가 누적된 작업 경계에서 새 Android 채팅에 인계한다. 정확한 컨텍스트 비율은 조회할 수 없어 주장하지 않는다. 원 채팅은 이 기록 이후 구현을 멈춘다. 후속 QR/인증 코드는 아직 작성하지 않았다.

- 먼저 `docs/context/MASTER_PLAN.md`, `decisions.md`, `backlog.md`, `mobile/android/README.md`, 이 문서와 실제 Mac RuntimeHost/공통 DTO를 읽는다. 현재 코드/검증이 문서의 과거 이력보다 우선한다.
- 초기 합리적 가정은 **동일 네트워크의 Mac–Android 직접 연결 우선**이다. 회원가입/외부 중계 배포·요금은 추가하지 않는다. QR의 단기 일회용 제안, Mac의 명시적 기기 승인, 호스트 신원 검증과 기기 키 재접속, 기기 권한 회수까지 실제 연결에 필요한 경계를 설계한다. 실제 모델/provider 로그인을 Android로 옮기지 않는다. 공식 OS 보안/네트워크 문서를 확인하고 자체 암호 알고리즘·trust-all TLS·고정 secret으로 우회하지 않는다.
- 다른 사용자 소유 채팅 **‘A3 병렬 실행·저장 정본 이전’**(thread `01a17210-1109-7d93-adbe-59d2cdecb851`, local)이 인계 시점 같은 checkout에서 active다. read-only 상태를 먼저 확인하고 `Package.swift`·Mac 엔진·UI·공통 DTO/fixture·맥락 문서를 동시에 덮어쓰지 않는다. 새 pairing 모듈/Android 전용 파일부터 독립 진행하고, 공통 통합 전 현재 변경을 재확인한다. 이 기록은 다른 채팅에 메시지를 보내는 별도 허가가 아니다.
- 기존 모든 tracked/untracked 변경을 보존한다. commit/push/PR·개인 DB/로그/credential·실제 모델·서비스 등록·외부 배포/요금·OS 보안/계정 설정 변경은 하지 않는다. QR·앱 내부 기기 인증 자체 구현은 최신 요청의 승인 범위다.
- 성공 기준은 메모리 합성 transport 교체만이 아니라 **실제 Mac 프로세스↔Android 앱 간 네트워크 페어링·인증·합성 작업/승인·단절 후 조회 복구**다. 만료/소비된 QR, 잘못된 호스트/기기 키, 위조/재전송, 기기 회수, 응답 유실에서 무단 실행/자동 재실행이 없는지 회귀로 확인한다. 에뮬레이터 결과와 실제 휴대폰/LTE 미검증은 구분한다.

### 실제 완료된 Android 기반

`mobile/android/` 아래 24개 새 소스/설정/문서 파일이 미커밋 상태다. Kotlin JVM client/codec/상태/합성 transport, Compose 화면과 Gradle wrapper를 구현했다. 공유 표본 `tests/fixtures/runtime-wire/client-state.json`은 읽기만 하며 테스트 resource와 APK asset으로 복사한다. Swift Date 2001 기준·숫자/문자열 request ID·scope·만료·입력/출력 예산·receipt 조회 복구·중복 실행 클릭 차단을 보존한다. 실제 페어링/키/네트워크 권한은 아직 없다.

마지막 실제 검증(2026-10-25): `:client:test` **22 pass/0 failure/0 error/0 skip**. `:app:verifySyntheticApk :app:lintDebug` 성공(25초), APK asset과 공유 fixture SHA-256 일치. lint 오류 0·AndroidX 버전 업데이트 안내 4. 격리 API 34 arm64 에뮬레이터에서 최종 APK 첫 실행→단절/승인 비활성화→재조회→승인→중단→새 요청 및 새 fatal crash 0을 확인했다. 이 작업의 AVD만 종료/삭제했고 기존 AVD·개인 휴대폰·SDK/공용 ADB는 유지했다. 독립 읽기 검토의 64-run 누적 결함은 assertion RED 후 전송 전 한도 검사로 고쳤고 재검토했다. asset 미포함·명령 예산·중복 클릭 등 실패 재현도 README에 기록했다.

실행 환경/명령:

```bash
JAVA_HOME='/Applications/Android Studio.app/Contents/jbr/Contents/Home' \
ANDROID_HOME=/Users/hyun/Library/Android/sdk \
GRADLE_USER_HOME=/private/tmp/ploc-android-gradle-cache \
./mobile/android/gradlew --no-daemon -p mobile/android :client:test :app:verifySyntheticApk :app:lintDebug
```

Gradle 8.13·AGP 8.13.2·Kotlin 2.2.20·SDK36/BuildTools35.0.0·JVM17 출력, JBR21 검증. APK는 `mobile/android/app/build/outputs/apk/debug/app-debug.apk`, UI 증거는 Git 제외인 `app/build/ui-validation/`, 전체 최신 빌드 로그는 로컬 `/private/tmp/ploc-android-verified.log`다. 개인 원문 대신 합성 표본만 쓴다. 이어받은 채팅은 상태 조사 후 실제 구현을 진행하고, 같은 방향 확인을 반복하거나 설계만 제시하고 끝내지 않는다.

---

사용자 요청으로 이 채팅은 Android 전용 파일만 수정한다. Mac 엔진/승인/iOS 및 루트 Package·공통 fixture·맥락 문서는 별도 세션의 소유다. Android·Kotlin 우선이며 native Compose를 사용한다.

## 연결 방향과 현재 범위

개인용 첫 버전의 제안은 별도 회원가입 없이 Mac의 QR 제안 → Mac에서 기기 승인 → 기기 키 기반 재접속이다. 계정·기기 권한·모델 제공자 로그인은 별개다. LTE에는 중계 경로가 필요하다. 계정 없는 relay 운영/남용 방지·키 합의/E2EE·키 회수/재설치·푸시 설계는 아직 미확정이다. 이번 구현에는 실제 페어링/키 생성/네트워크/계정/모델 호출을 넣지 않는다.

현재 첫 화면은 합성 모드임을 계속 표시하면서 공통 표본의 작업/출력·승인을 직접 확인한다. 상태·명령·transport를 화면에서 분리한다. 연결이 끊기면 조회 자료는 유지하고 승인/실행 입력을 막는다. 재접속은 snapshot/receipt 조회이며 불확실한 명령을 재전송하지 않는다.

## 구조와 변경 영향

- `client/`: Android 독립 Kotlin/JVM DTO·Swift Date/typed wire ID codec·상태·transport·합성 host. 코루틴으로 작업을 직렬화하고 JSON 입력/출력을 제한한다. Android lifecycle/화면에 의존하지 않는다.
- `app/`: Kotlin·Jetpack Compose 단일 작업 화면. 작업 상태/출력, 승인/질문, 새 합성 요청, 연결/단절/조회 복구를 제공한다. 기기 식별자/내부 프로토콜 값을 제품 화면의 필수 입력으로 노출하지 않는다.
- `../../tests/fixtures/runtime-wire/client-state.json`: 기존 Mac 담당 세션의 공유 표본을 읽기만 한다. Gradle이 테스트 resource와 앱 합성 asset으로 복사한다. 원본을 수정하지 않는다.
- Gradle/AGP/Compose 설정은 이 디렉터리에 한정한다. Swift Package·DB·기존 앱 빌드/CI를 바꾸지 않는다. typed JSON에는 Kotlin serialization, UI에는 AndroidX Compose를 사용한다. 임의 HTTP/WebSocket·QR/암호화 라이브러리는 추가하지 않는다.

## 조사 → 수정 → 검증 → 정리

- [x] 프로젝트 규칙·현재 엔진/fixture·Android SDK/JBR·공식 빌드 호환성 확인.
- [x] codec 실패 테스트: Swift Date의 2001 기준, 숫자 0/문자열 "0" 구분, schema/범위/손상/크기, 알 수 없는 상태 차단.
- [x] 상태 실패 테스트: 조회/재접속의 send 0, 동시 클릭 1회, scope/만료/빈 질문/secret/단절 차단, 응답 유실 후 receipt 조회만 수행.
- [x] transport와 Kotlin 상태를 구현하고 `:client:test` 22개 통과를 확인. 64개 보존 한도 후에도 기존 조회 유지.
- [x] 합성 모드가 명확한 Compose 화면과 APK 표본 회귀 검사 구현. `:app:verifySyntheticApk :app:lintDebug` 통과. lint 오류 0·의존성 업데이트 경고 4.
- [x] 격리 API 34 arm64 에뮬레이터에서 첫 실행·단절·재조회·승인·중단·새 요청 확인. 실제 휴대폰·기존 AVD·외부 listener는 사용하지 않는다.
- [x] `README.md`에 실제 결과·실행 명령·미구현 연결 경계를 기록. commit/push 없음.

## 핵심 회귀 계약

```text
numeric wireID 0 != string wireID "0"
Swift expiresAt seconds are measured from 2001-01-01, not Unix 1970
snapshot/receipt reconnect -> command sends 0
same approval double tap -> command sends 1
old epoch/run generation/target hash/expired/unknown method -> command sends 0
nonempty question answers only, no extra answers, no persisted secret input
write response lost -> outcome unknown, reconnect queries receipt, command sends stays 1
storage replacement/unsupported protocol/event gap -> input blocked, never empty success
```

호스트의 최종 승인/권한 검사를 모바일 검사로 대체하지 않는다. 합성 host의 동작은 실제 Mac/relay/E2EE·기기 연결 성공 근거가 아니다.
