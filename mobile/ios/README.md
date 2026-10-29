# Ploc iOS 합성 클라이언트

현재 산출물은 **iOS 17+ SwiftUI UI 라이브러리와 합성 transport**다. 서명·설치된 iPhone 앱이나 실제 Mac 원격 연결이 아니다. 첫 화면에 `합성 연결 · 실제 기기 연결 미구현`을 표시한다. Android·Kotlin 우선 방향은 유지한다.

`PlocRuntimeWire`는 저장소 루트의 Foundation-only 계약 파일 5개를 상대 symlink로 직접 컴파일한다. XPC, 데스크톱 앱, 루트 `Package.swift`, SwiftTerm을 가져오지 않는다. `Fixtures/client-state.json`도 공유 fixture의 symlink다. SwiftPM이 resource symlink를 그대로 복사하는 제약을 피하기 위해 작은 로컬 build plugin이 원본 JSON을 읽어 빌드 디렉터리에 `Data` 상수를 만든다. DTO·fixture 사본을 별도 관리하지 않는다. 새 외부 패키지는 없다.

## 검증

macOS Apple Silicon, Swift 6/Xcode 16 이상의 환경에서 저장소 루트에서 실행한다. 테스트와 빌드는 개인 DB·원문·네트워크·모델을 사용하지 않는다.

```bash
CLANG_MODULE_CACHE_PATH=/private/tmp/ploc-ios-clang-cache \
SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/ploc-ios-module-cache \
swift test --package-path mobile/ios \
  --scratch-path /private/tmp/ploc-ios-build \
  --cache-path /private/tmp/ploc-ios-cache

bash mobile/ios/scripts/verify-ios-sdk.sh /private/tmp/ploc-ios-sdk
```

두 번째 명령은 설치된 iPhoneSimulator SDK로 공유 계약·client·SwiftUI·예제 App 진입점을 `arm64-apple-ios17.0-simulator` 대상으로 컴파일한다. 서명·계정 로그인·Simulator 부팅·기기 설치는 하지 않는다. `swift test`는 macOS host에서 상태와 합성 transport를 검증하며 iOS 실기 검증을 대신하지 않는다.

## 화면 확인

`Examples/PlocSyntheticApp.swift`에 `@main App`과 SwiftUI Preview가 있다. Xcode에서 별도 iOS App 프로젝트를 만든 뒤 이 디렉터리를 local package로 추가하고 `PlocMobileUI` product를 연결하면 된다. 기본 App 파일 대신 예제 파일을 앱 target에 넣고 Preview를 연다. 기존 앱에서는 아래 화면을 직접 넣을 수 있다.

```swift
import PlocMobileUI

PlocSyntheticWorkspace()
```

패키지만 열었을 때 실행할 `.app` bundle은 없다. 예제 App 프로젝트 생성·서명·설치는 이 작업에서 수행하지 않았다.

## 현재 동작과 경계

- 합성 작업 목록·선택·중단·새 작업, 승인·선택 질문, 읽기 전용 최근 64 KiB 출력, 동일 명령 접수 기록 조회를 제공한다. 실제 CLI나 모델을 시작하지 않는다.
- 현재 공통 wire DTO와 호환되는 journal schema 1~6을 허용하고, 알 수 없는 미래 schema는 연결을 차단한다. 출력 삭제 상태를 읽고 purged event/snapshot에서 화면 cache를 비운다. 고수준 workspace DTO도 공유하지만 모바일 작업/삭제 실행 UI·실제 transport/페어링/relay 구현을 뜻하지 않는다.
- 연결 상태와 실행 상태를 분리한다. 단절은 기존 실행을 UNKNOWN으로 바꾸지 않는다. 재접속은 handshake → snapshot → 이후 이벤트 조회 순서이며 실행 명령을 만들지 않는다. scope/epoch/실행 세대/승인 revision이 달라지면 선택·승인 초안을 무효화한다.
- 승인 동작은 raw wire ID가 아닌 불투명 UUID `approvalID`와 전체 scope를 사용한다. 숫자 `0`과 문자열 `"0"`, Foundation `Date` 기준 timestamp를 공유 DTO 그대로 보존한다. 오래된 fixture의 선택 필드 `snapshot.approvals == nil`도 지원한다.
- 합성 결정의 receipt는 기본 `notDispatched`다. `decided`는 합성 메모리의 결정 관찰만 의미한다. 실제 승인 전달·도구 성공·사용자 목표 완료로 표시하지 않는다. UNKNOWN fixture는 명시적으로 주입할 수 있으며 자동 재전송하지 않는다.
- 비밀 질문은 입력·보관하지 않고 Mac 확인을 안내한다. 일반 질문 답변은 현재 메모리에만 둔다. raw PTY 입력, 오프라인 승인 큐, 자격 증명 저장소, 실제 네트워크, grant/페어링/E2EE, APNs, durable 모바일 저장소는 없다.
- 출력은 SwiftUI 텍스트로만 표시하며 터미널 응답·링크 실행·클립보드 효과를 만들지 않는다. 누락/잘못된 이벤트 sequence는 연결을 차단하고 snapshot 재확인을 요구한다. 재접속 전 과거 출력 전체 복구는 현재 snapshot 계약에 포함되지 않는다.

실제 transport를 추가할 때는 기기 인증·grant 회수·암호화·프로젝트 권한·요청 timeout·백그라운드 복구를 별도로 구현해야 한다. 현재 UI 검증을 해당 보안·원격 연결 완료로 확대하지 않는다.
