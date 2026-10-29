# Ploc Mac–Android QR 페어링

회원가입 없이 **같은 네트워크의 Mac 프로세스와 Android 앱을 실제 TLS로 연결**하는 합성 작업 전용 호스트다. Mac에서 QR을 만들고 기기를 승인·회수하며, 기존 `InProcessRuntimeHost`의 작업·승인·접수 기록을 사용한다. 실제 Codex/Claude·모델은 호출하지 않는다.

루트 PlocDesktop 앱과 같은 엔진 소스를 읽는 별도 실행 파일이다. 루트 앱의 기존 실행·개인 저장소를 전환하지 않는다. 이 패키지의 `.build`도 별도다.

## 일반 Mac 앱의 새 연결 작업 공간 — 2026-10-30

PairingCore를 루트 앱 target에서도 사용한다. PlocDesktop의 **Android 연결**에서 프로젝트·Codex CLI·별칭을 명시 등록하면 새 `ConnectedWorkspace/v1`을 만들고, 앱 coordinator의 엔진 하나를 Mac 화면과 `WorkspacePairingBridge`가 함께 사용한다. 등록/재시작은 listener OFF·CLI 시작0이다. 공유 ON 뒤 QR로 기기를 등록하고 read/respond/interrupt를 별도로 저장한다. 공유 OFF는 Mac 실행을 유지한다. Quit는 admission/listener를 먼저 닫고 owner가 drain하며 실패를 성공으로 표시하지 않는다.

`WorkspaceAccessGate`는 device/storage/workspace/generation과 공유 세션을 최종 receipt/claim transaction 안에서 다시 확인한다. 회수 전에 이미 접수된 효과를 취소한다고 보장하지 않는다. 새 기기는 ACL0, 회수 뒤 같은 키를 재등록해도 ACL0이다. 정책 손상·저장 실패는 listener를 중지하며, 실제 저장 실패 sticky 상태와 Quit의 의도한 영구 차단을 구분한다. 원문은 공유 사용자가 허용한 출력이며 비밀 자동 제거를 보장하지 않는다.

standalone 기본 호스트는 기존 합성 동작을 유지한다. 추가 `--connected-synthetic`은 자동 검증 전용이다. 새 loopback driver는 전용0700 temp·127.0.0.1·인접 소유 helper를 검사하며, TLS pin/nonce/서명·응답 유실 후 조회만 복구·재시작 OFF·회수를 검증한다.

```bash
swift test --package-path mobile/mac-pairing --scratch-path /private/tmp/ploc-pairing-check --no-parallel
python3 mobile/mac-pairing/scripts/verify-local-workspace.py \
  --host /private/tmp/ploc-pairing-check/arm64-apple-macosx/debug/PairingHost
python3 -m unittest discover -s mobile/mac-pairing/scripts/tests -v
```

새 Mac native UI·Android/Keystore/실LAN은 이번에 실행하지 않았다. 세부 결과·격리 build 명령·G6는 [구현 기록](../../docs/m7-mobile-workspace-implementation.md)을 따른다. 아래 standalone UI/Android 검증 이력과 구분한다.

## 전제 조건

- Mac: **macOS 15 이상**, Xcode/Swift 6. TLS identity를 키체인에 영구 등록하지 않는 `kSecImportToMemoryOnly` API를 사용한다. 기존 PlocDesktop의 macOS 14 지원과 별개다.
- Android: API 26 이상. APK 빌드는 [Android README](../android/README.md)를 따른다.
- 두 기기가 같은 Wi-Fi/LAN에 있고 Mac의 선택한 IP/포트에 접근할 수 있어야 한다. LTE·relay·잠자기·앱 완전 종료 중 연결은 지원하지 않는다.

## Mac 실행

저장소 루트에서 빌드한다. 외부 Swift 패키지를 추가하지 않고 기존 엔진 소스를 상대 symlink로 읽는다.

```bash
cd /Users/hyun/dev/ploc-desktop
bash mobile/mac-pairing/scripts/build-app.sh

PLOC_PAIR_STATE=$(mktemp -d /private/tmp/ploc-pairing.XXXXXX)
PLOC_PAIR_IP=$(ipconfig getifaddr en0)
mobile/mac-pairing/.build/PlocPairing.app/Contents/MacOS/PairingHost \
  --storage-directory "$PLOC_PAIR_STATE" \
  --bind "$PLOC_PAIR_IP" --advertise "$PLOC_PAIR_IP" --port 8765 --ui
```

`en0`가 현재 Wi-Fi가 아니면 실제 LAN 인터페이스의 사설 IPv4 주소를 사용한다. IPv6·DNS 이름·공인 IP·`0.0.0.0` 바인딩은 받지 않는다. OS 방화벽이나 계정 설정을 자동 변경하지 않는다.

1. Android에 설치한 **Ploc 앱 안의 `Mac QR 스캔`**으로 표시한 QR을 읽는다. 기본 카메라의 ‘처리할 앱이 없음’ 안내는 Ploc 전용 QR 데이터를 열 때 나올 수 있으므로 앱 내부 스캐너를 사용한다. 카메라 권한을 허용하지 않거나 취소하면 연결을 만들지 않는다. `pairing-qr.txt`의 텍스트를 직접 붙여넣을 수도 있다.
2. Mac의 승인 대기에 나타난 이름과 **전체 기기 지문**을 Android와 대조하고 `이 기기 승인`을 누른다. QR은 120초·1회용이며 대기 승인도 120초다.
3. Android에서 새 합성 요청을 보낸 뒤 이번 요청을 허용한다. 고정된 합성 자식 프로세스가 결정을 한 번 기록하고 종료한다. 사용자 목표는 shell/argv로 실행하지 않는다.
4. Android의 단절/재조회는 snapshot·receipt를 조회한다. 미확인 명령을 자동 재실행하지 않는다.
5. Mac의 `기기 권한 회수` 후 새 요청은 거부된다. 회수 전에 이미 접수된 작업과 도착 중인 응답이 자동 취소된다는 뜻은 아니다. 작업 중단과 기기 회수는 별도 동작이다.

다시 실행할 때는 **같은 저장소 경로·advertise IP·포트**를 지정해야 기존 Android 연결 정보로 재접속할 수 있다. 임시 디렉터리가 삭제되거나 IP/인증서가 바뀌면 새 저장소와 QR로 페어링한다. 인증서는 30일 유효하며 만료 시 새 저장소·QR이 필요하다. 이미 허용한 같은 기기 키는 새 QR로 잃어버린 로컬 연결 정보를 복구할 수 있다. 회수된 키는 Mac 승인을 다시 받아야 한다.

`--ui`를 빼면 터미널에서 제어한다. QR PNG/텍스트는 지정한 전용 디렉터리에 생성된다.

```text
pending
approve <전체 64자리 기기 ID>
reject <전체 기기 ID>
devices
revoke <전체 기기 ID>
qr
quit
```

호스트 종료는 `quit`, Ctrl-C 또는 Mac 창 닫기를 사용한다. 종료 시 listener를 닫고 소유한 합성 실행을 drain한다.

## 인증·저장 경계

- QR의 자체 서명 P-256 인증서만 Android trust anchor로 사용하고, 인증서 전체 일치와 기본 HTTPS 호스트명/SAN 검증을 모두 수행한다. trust-all·호스트명 검증 우회·HTTP fallback은 없다.
- Android 비밀키는 Keystore의 비추출 P-256 키다. 요청은 **호스트 인증서 SHA-256 + 30초 일회용 nonce + 정확한 요청 bytes SHA-256**을 `SHA256withECDSA`로 서명한다. Mac은 CryptoKit으로 검증한다. TLS 1.2 이상에서만 전송한다.
- Mac의 명시 승인 전에는 pairing 상태만 조회할 수 있다. 허용 기기 16개, nonce 128개, TLS 연결 16개, 연결 10초, 서명 body 64 KiB 제한을 둔다. Gateway는 Android에 명령 한도 65,000 bytes를 알린다.
- grant는 원자적 파일 교체 후 메모리에 반영한다. 손상·권한 오류를 빈 허용 목록이나 성공으로 처리하지 않는다. 재시작 시 grant와 journal은 복구하고 nonce/미승인 QR은 복구하지 않는다.
- Mac TLS 비밀키는 지정한 **합성 임시 디렉터리의 0600 파일**, 디렉터리는 0700이다. OS 키체인/인증서 신뢰 설정은 바꾸지 않는다. 이 디렉터리를 Git·공유 폴더·클라우드에 복사하지 않는다.
- 원격 허용 범위는 이 합성 저장소의 state/events/receipt와 start/interrupt/approval뿐이다. 개인 프로젝트·원문·실행파일 경로·provider credential·raw PTY 입력은 받지 않는다.
- Android의 연결 잊기는 로컬 공개 연결 정보만 지운다. 기기 권한 회수는 Mac에서 한다. 승인 대상 입력/secret과 QR token을 Android 디스크에 저장하지 않는다. 미확인 command ID는 앱 프로세스 메모리에만 유지한다.

## 검증 명령

```bash
swift test --package-path mobile/mac-pairing
```

앱과 테스트 APK를 빌드한 뒤, **이름이 `ploc_pair`로 시작하는 별도 에뮬레이터**에서만 실제 네트워크 합성 검증을 실행한다. 기존 AVD나 개인 휴대폰은 스크립트가 거부한다.

```bash
python3 mobile/mac-pairing/scripts/verify-android.py --serial emulator-5582
python3 mobile/mac-pairing/scripts/verify-ui-process.py
```

이 스크립트는 새 임시 Mac 호스트에 대해서만 고정 이름의 합성 테스트 기기를 로컬 stdin으로 승인한다. Mac QR PNG 해독→실제 Keystore/TLS→승인 전 차단→합성 실행·작업 승인→응답 유실 주입·조회 복구→호스트 재시작→기기 회수와 실제 자식 효과 1회를 검사한다. 호스트·키·QR 임시 파일을 정리하고 결과만 Git 제외인 `mobile/android/app/build/pairing-validation/`에 남긴다. 에뮬레이터 생성/종료는 별도다.

실제 휴대폰 카메라·Wi-Fi AP·LTE·배포 서명·개인 프로젝트/모델 실행은 별도 검증 대상이다.

## 문제 해결

- `Pairing host failed`: 저장소가 기존 사용자의 0700 실제 디렉터리인지, 같은 디렉터리의 호스트가 이미 실행 중인지, bind IP가 현재 Mac에 있는지 확인한다. 부분 생성/손상 identity는 자동으로 바꾸지 않으므로 새 전용 디렉터리를 만든다.
- 연결이 안 됨: 같은 네트워크·고정 포트·선택한 인터페이스를 확인한다. Android 에뮬레이터 전용은 `--bind 127.0.0.1 --advertise 10.0.2.2`를 사용한다. 실제 휴대폰에 `10.0.2.2`를 사용하지 않는다.
- 승인 대기/QR 만료: Mac에서 새 QR을 만들고 다시 스캔한다. 승인하지 않은 요청은 실행하지 않는다.
- 회수/인증서 불일치: 자동으로 다른 Mac을 신뢰하지 않는다. Mac의 기기 목록을 확인하고 명시적으로 다시 페어링한다.
- 접수 기록 미확인: 다시 전송하지 말고 다시 조회한다. host 상태나 journal을 확인한다.

근거: [Android Keystore](https://developer.android.com/privacy-and-security/keystore), [Android TLS](https://developer.android.com/privacy-and-security/security-ssl), [Apple TLS Options](https://developer.apple.com/documentation/network/nwprotocoltls/options), [메모리 전용 PKCS#12 import](https://developer.apple.com/documentation/security/ksecimporttomemoryonly), [ZXing Embedded](https://github.com/journeyapps/zxing-android-embedded).

2026-10-28 실제 결과: **SM-S908N(Android 16/API36)의 카메라·LAN 연결·합성 요청/승인·단절 후 조회·회수 뒤 입력 차단**을 사용자 조작과 Mac 저장소로 확인했다. Mac QR·승인/거절/회수 창도 직접 조작했다. 고정 340pt 축소에서 ZXing 해독이 실패하는 결함을 재현해 칸당 정수 화면 픽셀로 표시하며, Swift11 통과·실제 Mac 스크린샷 일반 해독 성공이다. 실행/자식 효과1회, 마지막 허용 기기0·호스트 종료/임시 키·QR 정리를 확인했다. 10-26의 Android JVM31·ViewModel2·격리 계측2 통과는 이전 결과다. [상세 근거·남은 실기](../android/IMPLEMENTATION.md).
