# 모바일 작업 UX 상세 설계·실행 계획 — 2026-10-29

목표: 기존 합성/LAN 프로토콜과 의존성을 유지하면서 작업 탐색·출력·응답·복구를 하나의 사용 흐름으로 만든다. [2차 검토](UI_UX_REVIEW.md)의 추천을 구체화한다. 사용자 요청에 따라 같은 checkout에서 순차 실행하며 추가 설계 승인, worktree, 병렬 agent, Git 게시는 하지 않는다.

## 화면과 이동

| 화면 | 내용·주 행동 | 이동·복원 |
|---|---|---|
| 연결 전/연결 관리 | 같은 Wi-Fi 안내, Mac QR 스캔, 펼친 QR 텍스트, 보조 합성 체험. 연결 후 endpoint/전체 기기 지문·로컬 연결 잊기 | 상단 Mac 상태에서 관리. 뒤로 가면 원래 목록/상세. QR/token은 saveable·로그에 넣지 않음 |
| 스캔 | QR 전체/흰 여백을 담는 정사각 프레임, 취소·조명. AUTO 기본, CONTINUOUS는 비교 후보 | 권한 거부·취소·카메라 실패를 구분. 해독 직후 완료 피드백. 화면 중단 시 카메라/기존 조회 취소 |
| 페어링 진행 | QR 확인 → 로컬 검증/키 → LAN 접수 → Mac 승인 대기 → 첫 상태. 전체 기기 지문 | pending부터 단조 시계 120초 deadline. 취소는 로컬 대기만 종료하며 Mac 권한 회수가 아님. 공통403은 거부 원인을 추정하지 않음 |
| 작업 목록 | 확인 필요, 이어서 보기, 최근 작업 순서. 같은 run 중복 없음. 상단 연결 관리·새 요청 | 새 진입은 목록. 마지막 사용자가 선택한 ID를 이어보기로 제공. 자동으로 첫 run 선택하지 않음 |
| 작업 상세 | 목표·실행 상태·해당 run의 원문 출력·선택 작업의 요청. 다른 작업 요청은 이동 가능한 알림 행 | 목록/상세 스크롤을 saveable로 보존. 저장소 ID가 바뀌면 선택 범위도 무효. 사라진 run은 이유와 목록 복귀. 백그라운드 복귀는 같은 상세 유지 |
| 요청 검토 | 대상/영향(detail) 필수, 질문/선택지·비밀 입력, 펼친 scope/hash. 거절·이번 요청 허용 | 상세에서 요청 검토 진입. secret은 remember만 사용, 만료·단절·ON_STOP·화면 제거·전송에서 제거. 표시 중 FLAG_SECURE |
| 새 합성 요청 | 목표 입력·바이트 제한·실행 범위 설명 | 별도 화면. 4KiB/공백/NUL·64 run·활성/미확인 run 차단. 전송 중 중복 누름 차단. 접수 후 해당 run 상세 |

하단 두 탭·모델/프로젝트 선택·가짜 채팅/도구 카드는 없다. 상세의 고정 하단은 작은 화면/큰 글자에서 본문 공간을 과도하게 먹지 않도록 짧은 상태와 버튼 하나를 우선한다. 긴 요청 검토는 스크롤 본문에 둔다.

## 상태와 실패 복구

정본은 RuntimeClient의 frame/receipt다. 화면은 목적지·선택ID·스크롤만 복원하고 frame/출력/secret/QR/pending command를 SavedState에 복사하지 않는다. 프로세스 종료 후 pending ID는 유실될 수 있으며 영속 outbox가 있다고 표시하지 않는다.

- 연결 축: 최초 연결/연결됨/마지막 기록/인증·호환 차단. 조회 신선도: 마지막 성공 조회의 로컬 시각·조회 중·자동 조회 중지. 실행 축: preparing/running/stopping/exited/failed/interrupted/unknown. 확인 축: run에 묶인 승인/질문/만료.
- 상세 주 행동 우선순위: BLOCKED → 연결 관리, pending command → 접수 조회, 단절/조회 중지 → 다시 조회, 유효 요청 → 요청 검토, 그 외 → 최신 출력 보기. 중단은 부차 동작이다.
- `written/observed/notDispatched` 접수와 `unknown/dispatching` 미확인을 구분한다. 정상 receipt를 unknown으로 바꾸지 않는다. 접수는 작업 성공이 아니다. commandID와 payloadHash를 정확히 대조한다.
- 미확인 복구는 state/events/동일 ID receipt만 조회한다. 새 execute POST는 0. pending이 있어도 AUTHENTICATION/INVALID_DATA/INCOMPATIBLE/HOST_CHANGED/EVENT_GAP을 가리지 않고 BLOCKED로 즉시 중단한다.
- 승인 UI는 `scope.runID == selectedRun.id`만 표시한다. 최종 scope/epoch/generation/revision/hash/expiry 검사는 client/host가 유지한다. 처리/만료 뒤 입력 제거. 유효기간이 지나도 마지막 기록의 요청은 만료로 읽을 수 있다.
- 출력은 run당128KiB·전체512KiB 보존과 부분 누락 안내를 유지한다. 화면은 줄 청크로 렌더링한다. 하단을 읽을 때만 따라가며 과거 위치에서는 새 출력 버튼을 제공한다. `exited`를 성공으로 단정하지 않는다.

## 조회·동시성·수명

- ViewModel 전경 polling Job은 하나다. 수동 조회·mutation은 polling을 취소/합류한 뒤 실행하며 client mutex가 최종 직렬화한다. 중복 행동을 큐에 쌓지 않는다. 평상시 poll은 CONNECTED를 RECONCILING으로 바꾸지 않고 기존 출력을 유지한다.
- active/미확인 run·pending 승인·pending command는2초, idle은10초. 읽기 실패는2/4/8초 간격의3회 추가 시도 뒤 중지. HTTP403/BLOCKED 즉시 중지. 성공하면 backoff 초기화. 수동 조회와 ON_START가 재개점이다.
- ON_STOP/forget/모드 교체에서 generation 증가·transport invalidation·poll/connection/pair/mutation Job 취소. 스캔 Activity로 나가는 ON_STOP도 동일. 늦은 응답·저장 연결 restore가 새 화면/모드를 덮지 않는다. 선택 변경은 poll을 새로 만들지 않는다.
- pairingStatus 조회·네트워크 시간까지 포함한120초 deadline을 사용한다. retry도 기존 deadline을 늘리지 않는다. 진행 중인 blocking TLS 호출의 정리는 기존 connect/read timeout(각3.5초)을 따르므로 물리 폰의 취소 완료까지 정확히120초라는 보장은 하지 않는다. 저장 실패·취소를 성공으로 표시하지 않는다.

## 계측·QR 후보

원문/주소/QR/token/지문/secret 없이 구간·밀리초·결과만 제한된 메모리에 보존하고 연결 관리의 진단 펼침에서 제공한다. SystemClock.elapsedRealtime 기반 카메라 준비·preview→해독(사용자 정렬 시간 포함)·로컬 검증/키·pair·승인 대기(사람 시간 포함)·첫 상태·첫 Compose 표시·주기 조회를 구분한다. 기기 간 시계 뺄셈으로 승인 감지 지연을 만들지 않는다. timeout/cancel/failure도 표본이다. camera permission dialog는 준비 시간에서 제외한다.

AUTO는 기존값 유지. 같은 기기·QR·거리·조명·배율의10회씩 AUTO/CONTINUOUS와 cold/warm을 비교할 수 있게 스캐너에 후보 선택을 제공한다. 실기 측정 전 CONTINUOUS를 기본으로 채택하거나 속도 개선률을 주장하지 않는다. 실제 휴대폰 화면/영상/ADB UI는 읽지 않는다. Mac QR 표시·pin·Keystore·명시 승인/회수·receipt 경계 유지.

## 실행 계획 (조사 → 수정 → 검증 → 정리)

- [x] 문서/코드/기존 변경·실기 경계·이전 HTML 존재와 Mac QR/테스트를 확인한다.
- [x] `client/.../RuntimeClient.kt`와 회귀: polling/동시 명령·pending 중403·정확한 receipt·취소를 검증하고 수정한다.
- [x] `WorkspaceViewModel.kt`, `WorkspacePresentation.kt`와 JVM 회귀: 전경 Job1개·backoff/STOP·deadline·선택/작업별 요청 projection을 구현한다.
- [x] `MainActivity.kt`, `WorkspaceScreen.kt`, `ApprovalScreen.kt`: theme/lifecycle, 목록/상세/새 요청/연결 관리·출력 위치·secret 경계를 구현한다.
- [x] `PairingScanActivity.kt`, `PairingMetrics.kt`, manifest: 기존 ZXing의 capture/preview API로 단계·취소/권한/카메라 실패·계측·후보 초점을 구현한다. 화면은 native view 코드로 구성하고 별도 XML layout은 만들지 않았다.
- [x] 현재 프로젝트 명령으로 JVM49·APK fixture·lint·계측 APK를 검증했다. 전용 합성 API34 AVD UI3×3조건·network2를 통과했다. 정리/실기 한계와 실제 결과는 IMPLEMENTATION 최신부에 기록한다.
- [x] 실제 결과/미실행 실기·재현 명령을 IMPLEMENTATION/README와 context에 기록했다. `git diff --check`, ctx shell/status·로컬 링크/변경 범위를 확인한다. 이번 전용 AVD/호스트·키/QR 정리 완료, commit/push/PR 없음.

스캐너 구현은 [기존 ZXing4.3.0 CaptureManager](https://github.com/journeyapps/zxing-android-embedded/blob/v4.3.0/zxing-android-embedded/src/com/journeyapps/barcodescanner/CaptureManager.java)의 공개 capture/preview API를 사용한다. 첫 프레임 진단은 Compose 콜백이며 물리 표시 시각이 아니다. 반복 조회 진단은 구간당5개, 나머지는20개, 전체200개 이하로 제한해 긴 승인 대기로 최초 스캔 표본을 모두 밀어내지 않게 했다.

검증 기준: 서로 다른 run 요청 혼합0·단절/STOP 뒤 지연 execute0·미확인 재전송0·중복 행동1회·403 자동 조회 중지·단조 deadline120초(진행 중 IO 정리 별도)·64 run과 출력 예산 보존. 에뮬레이터 성공과 물리 카메라/Wi-Fi 성능은 구분한다.
