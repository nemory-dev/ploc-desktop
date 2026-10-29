# QR·기기 인증 구현 계획 — 2026-10-25

목표: 회원가입 없이 실제 Mac 프로세스와 Android 앱을 같은 네트워크에서 연결하고, 실제 모델 없이 공통 RuntimeHost의 합성 작업·승인·조회 복구를 검증한다. 인계의 구현 승인을 따른다.

## 설계와 영향

- `mobile/mac-pairing` 독립 Swift package가 기존 PlocCore/Runtime/Protocol/ProcessSupport 소스를 상대 symlink로 읽는다. 루트 Package·엔진·공유 fixture·맥락 문서는 다른 Mac 채팅 소유이므로 수정하지 않는다. 독립 `.build` 사용.
- TLS 1.2 이상, Mac마다 생성한 P-256 인증서, QR에 endpoint·인증서·120초 일회용 제안을 담는다. Android는 QR 인증서만 신뢰하는 TrustManagerFactory와 기본 hostname 검증을 사용한다. 인증서 변경은 자동 수용하지 않는다.
- Android Keystore의 비추출 P-256 키가 서버의 30초 일회용 nonce와 요청 body SHA-256을 서명한다. 자체 암호 알고리즘은 만들지 않는다. 모든 RPC는 TLS 안에서 서명을 검증하고 Mac의 저장된 기기 grant를 재검사한다. 키 ID는 공개키 DER SHA-256이다.
- QR 소비 뒤 Mac에서 이름·기기 지문 확인 후 명시 승인. 승인 전에는 pairing 상태만 조회 가능. grant 저장 실패는 승인 실패. 기기 회수 후 새 요청은 차단하며 이미 접수된 작업을 자동 재실행하지 않는다.
- 합성 전용 단일 저장소·start/interrupt/answer·snapshot/events/receipt만 allowlist한다. 경로·실행파일·provider 로그인·개인 저장소를 원격 명령으로 받지 않는다.
- QR 카메라 스캔은 JourneyApps ZXing Embedded(4.3.0)를 추가한다. 카메라/인식기를 직접 구현하는 것보다 범위가 작으며 스캐너는 로컬에서 동작한다. 취소/권한 거부에는 연결을 만들지 않는다. QR 텍스트 붙여넣기도 지원한다.
- Android 연결 정보에는 endpoint·공개 인증서만 저장하고 QR token은 승인 후 폐기한다. 키는 Keystore, 원문/secret은 저장하지 않는다. 자동 재전송 없이 기존 RuntimeClient의 조회 복구를 사용한다.

## 실행 체크리스트

- [x] 조사: 기존 계약·스키마·공식 Android Keystore/TLS·Apple Network 문서 확인.
- [x] 실패 회귀 → 인증 authority: QR 만료/소비, 승인 전 접근, 서명/nonce 재전송/변조, 키 교체·회수·재시작·저장 실패.
- [x] 독립 Mac TLS listener/QR·승인 UI·합성 RuntimeHost 연결. 요청/응답/연결수/시간 예산 적용.
- [x] Kotlin QR/인증 transport·Keystore·Compose 연결 화면 및 재접속 구현. 기존 합성 모드 보존.
- [x] Swift/Kotlin 회귀·APK/lint와 격리 arm64 에뮬레이터의 실제 TLS 연결·합성 실행/승인·단절/조회 복구 검증.
- [x] README/IMPLEMENTATION에 실행 명령·실제 결과·미검증 범위 기록. commit/push/외부 서비스/실제 모델 호출 없음.

TLS만 사용하는 수동 bearer token은 기기 키를 보장하지 못하므로 제외했다. 외부 relay 방식은 이번 동일 네트워크 범위 밖이다. LTE·잠자기·실제 휴대폰 성공은 해당 환경에서 검증 전 주장하지 않는다.

최종 결과(2026-10-26): Swift9·Kotlin31·ViewModel2·실제 Android 계측2 통과. Mac UI 프로세스 TLS/drain 통과, 잠금으로 Mac 시각 검증은 미완료. [상세](IMPLEMENTATION.md).
