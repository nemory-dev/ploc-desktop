# Android 원격 작업 UI/UX·QR 지연 개선안

2026-10-29. 최신 상태: **Android 상세 설계·구현·합성 검증 완료**. [상세 설계/실행 계획](UI_UX_IMPLEMENTATION.md)과 [이번 실제 결과·남은 실기](IMPLEMENTATION.md#모바일-ux-상세-설계구현합성-검증--2026-10-29)를 따른다.
아래는 구현 전 조사·시안·합성 기준 측정의 기록이다. 당시 미구현/다음 작업 표현과 기준 수치를 현재 코드나 개선 효과로 해석하지 않는다. Mac QR 표시/인증 프로토콜은 이번에도 유지했다.
이 문서는 [인계](IMPLEMENTATION.md#새-세션-인계--인식-속도모바일-전체-uiux-개선)를 구체화한다.

사용자 후속 요청에 따라 [2차 검토·새 세션 인계](UI_UX_REVIEW.md)를 추가했다. 최신 추천은 **작업 목록 기반+이어서 보기, 상단 연결 관리**다. 기존 두 HTML 시안은 비교용이며 하단 두 탭·승인 뒤 항상 unknown으로 가는 단순화·가변 길이 phone frame은 실제 앱 설계로 그대로 사용하지 않는다. 새 세션에서 상세 설계를 구체화하고 구현한다.

## 1. 공개 레퍼런스와 적용 범위

2026-10-28 공식 페이지와 연결된 실제 이미지까지 열어 확인했다.

| 근거 | 실제 확인한 내용 | Ploc에 적용할 판단 |
|---|---|---|
| [ChatGPT Remote 공식 글](https://learn.chatgpt.com/blog/mastering-codex-remote-for-engineering), [프로젝트 선택 화면](https://learn.chatgpt.com/images/blog/mastering-codex-remote-for-engineering.jpg) | Codex 제목 아래 Projects·Recents를 둔 탐색 화면 | 연결 설정을 반복 노출하기보다 작업 탐색을 첫 화면에 배치 |
| [같은 글의 선택 텍스트 화면](https://learn.chatgpt.com/images/blog/mastering-codex-remote-side-chat.jpg) | 읽을 수 있는 본문과 해당 내용의 동작을 가까이 배치 | 선택 작업의 출력·관련 요청을 상세 화면에서 함께 확인 |
| [ChatGPT 연결 안내](https://learn.chatgpt.com/docs/remote-connections) | 호스트 연결·기기 연결 관리 절차 설명 | 연결 설정과 작업 화면의 책임 분리. 현재 문서는 iOS의 Codex 진입과 기존 Remote 표기를 함께 설명하므로 화면 이름을 고정 사실로 일반화하지 않음 |
| [Orca 공식 모바일 문서](https://www.onorca.dev/docs/mobile), [공식 Android 화면](https://www.onorca.dev/whats-new/posters/orca-mobile.jpg) | 호스트 Connected 상태, Resume 영역, Pair Desktop 동작을 구분한 홈 | 연결 상태를 지속 노출하고 이어볼 작업으로 빠르게 이동 |

위 자료는 **확인 가능한 특정 공개 화면**이다. 모든 최신 Android 화면·승인 dialog·오류 화면을 직접 본 것은 아니다. 아래 연결 대기·승인·단절 시안은 Ploc의 현재 계약과 안전 경계를 바탕으로 새로 설계한 것이다.

ChatGPT의 프로젝트/worktree 선택, Orca의 계정 사용량·PR 통계·터미널·relay를 그대로 옮기지 않는다. 현재 Ploc Android는 단일 합성 저장소만 지원하므로 프로젝트/호스트 다중 선택·파일/diff·raw PTY·일반 채팅·푸시 메뉴를 만들지 않는다. 공개 화면의 서비스 범위를 Ploc가 지원한다고 표시하지 않는다.

## 2. 현재 코드에서 확인한 사용 흐름 문제

| 현재 위치 | 확인된 구조 | 사용자 영향 |
|---|---|---|
| `app/.../MainActivity.kt:WorkspaceScreen` | 연결 설정·QR 붙여넣기·연결 상태·작업·모든 승인·선택 출력·새 요청이 같은 LazyColumn | 연결 후에도 설정을 지나야 작업을 확인. 목록 선택과 상세 읽기가 분리되지 않음 |
| 같은 화면의 approvals loop | 선택 run과 관계없이 모든 요청을 작업 목록 아래 표시 | 현재 읽는 작업과 승인 대상의 대응을 이해하기 어려움. 실제 client의 scope 검사는 존재하므로 권한 우회라고 주장하지 않음 |
| 같은 화면의 출력 Text | 전체 출력 하나를 렌더링. 최신 출력 이동·읽는 위치 관리 없음 | 긴 출력에서 현재 진행과 예전 기록을 구별하기 어려움 |
| `WorkspaceViewModel`·`RuntimeClient` | start/answer/수동 connect 후 조회. 실행 출력/새 승인의 주기적 조회 없음 | 합성 자식의 상태가 바뀌어도 사용자가 다시 조회해야 함 |
| `ConnectionScreenState` | remote/synthetic/busy와 자유 문자열 | 카메라·QR 검증·LAN·사람 승인 대기를 같은 진행 상태로 느끼기 쉬움 |
| `awaitApproval` | 요청 뒤 1초 delay를 120회 반복 | 승인 감지는 조회 시간+1초 간격의 영향을 받음. 횟수 기반이라 전체 대기 벽시계 시간이 120초보다 길어질 수 있음 |
| `AuthenticatedRuntimeTransport`·`TLSServer` | 각 논리 요청마다 challenge+signed request. Mac은 HTTP 응답 후 연결 종료 | TLS/서명의 고정 비용이 있음. 실제 LAN의 병목인지는 미측정 |
| 스캔 옵션 | QR 전용·UTF-8·beep off는 이미 적용 | 이것을 새 최적화라고 주장할 수 없음 |

## 3. 비교한 구성과 추천

1. **작업 목록 기반+이어서 보기 — 2차 검토 추천.** 상단에 연결 상태/관리, 본문에 확인 필요/이어서 보기/최근 작업, 작업을 누르면 상세. 하단 두 탭은 제거하는 방향이다. 여러 작업의 상태와 승인 대상을 놓치지 않으면서 보던 작업에 빠르게 돌아간다. 같은 run은 한 영역에만 표시한다.
2. **최근 작업 중심.** 연결 후 가장 최근에 읽은 작업의 출력으로 바로 진입하고 목록으로 돌아간다. 단일 작업에는 빠르지만 다른 승인 요청이나 작업 탐색을 놓치기 쉽다. 시안의 두 번째 대안이다.
3. **호스트 대시보드 중심.** 여러 Mac·프로젝트를 관리할 때 유리하다. 현재 단일 호스트/합성 저장소에서 단계만 늘어나므로 이번에는 채택하지 않는다.

색상만 바꾸는 변경이 아니라 **목록과 상세의 분리, 작업별 승인, 전경 읽기 갱신, 복구 행동**을 한 단위로 구현한다.

## 4. 추천안의 화면과 상태

### 연결 전 → 카메라 → Mac 승인 → 작업

- 연결 정보가 없으면 `Mac QR 스캔`을 유일한 주 행동으로 둔다. 같은 Wi-Fi·Mac에서 페어링 창 열기 안내는 짧게 노출한다.
- `QR 텍스트로 연결`은 펼침 영역, `오프라인 합성 체험`은 보조 행동이다. QR/token은 저장하거나 뒤로 가기 후 복원하지 않는다.
- 스캐너는 현재 ZXing Embedded를 유지하고 취소 버튼·정사각 프레임·QR 전체/흰 여백 안내를 준다. 권한 거부 시 거부 원인을 표시하고 텍스트 연결/뒤로 가기 제공. OS 권한 설정을 자동 변경하지 않는다.
- 해독 콜백 즉시 카메라를 닫고 `QR 확인 → 인증한 Mac에 연결 → Mac 기기 승인 대기 → 최신 작업 조회` 단계로 전환한다. 새 라이브러리나 프로토콜 변경은 첫 단위에 넣지 않는다.
- Mac 승인 대기 화면에는 **전체 기기 지문**을 선택/복사 가능하게 표시한다. 짧은 지문으로 대조를 대체하지 않는다. 대기 시간은 monotonic deadline으로 제한하고 사람 확인 시간은 기계 처리 지연과 따로 센다.
- 실제 인증 조회가 성공한 뒤에만 작업 목록으로 이동한다. QR 해독·pair 접수만으로 연결 완료라 하지 않는다.
- QR 로컬 만료는 `새 QR 필요`로 분리한다. 서버의 공통 HTTP 403만으로 회수/거절/만료 중 하나를 단정하지 않는다.

### 작업 목록

- 새로운 진입은 목록이 기본이고, 잠깐 백그라운드에 갔다 돌아오면 기존 상세/읽는 위치를 보존한다. 상단 `연결됨 / 조회 중 / 연결 끊김 / 인증 확인 필요`와 합성 모드를 지속 표시한다. 상세 입력은 최신 상태 확인 뒤 활성화한다.
- `확인 필요` 작업을 먼저, 나머지는 현재 snapshot의 순서대로 표시한다. API에 없는 수정 시각·프로젝트·모델 이름을 만들어 넣지 않는다.
- 한 행은 목표 2줄·상태·필요한 경우 승인 수만 표시한다. 합계 통계/장식 카드/빈 탭을 추가하지 않는다.
- 행 전체를 눌러 `runID`가 고정된 상세로 이동한다. 조회 후 해당 run이 없어지면 다른 run으로 조용히 바꾸지 않고 목록 복귀 안내를 표시한다.
- 작업이 없으면 새 합성 요청을 제안한다. active/unknown run·64개 한도·입력 차단 상태에서는 새 요청 비활성 이유를 버튼 근처에 표시한다.

### 작업 상세·출력·승인

- 상단은 뒤로 가기·목표·run 상태, 본문은 원래 요청과 이 run의 원문 출력, 하단은 갱신 상태/중단이다.
- 출력은 source가 제공한 text를 읽기 전용 monospace로 보여준다. 실제 채팅 메시지·assistant 결론을 임의로 생성하지 않는다.
- `request.scope.runID == selectedRun.id`인 승인만 같은 상세에 배치한다. 나머지 승인은 목록의 해당 작업으로 연결한다. 최종 epoch/generation/revision/hash/만료 검사는 현재 client/host가 계속 담당한다.
- 긴 출력에 승인이 묻히지 않도록 하단에 `승인 요청 보기`를 두고 해당 요청으로 이동한다. 목록/상세의 상태에도 승인 대기를 표시한다.
- 거절/이번 요청 허용은 항상 구체적 작업·요청 대상과 함께 표시한다. 질문형은 기존 secret/password·옵션·빈칸 검증을 보존한다. 만료/단절/화면 제거 시 답변 메모리를 비우고 FLAG_SECURE 범위를 보존한다.
- 전송 중 중복 누름을 차단한다. receipt가 unknown/dispatching이면 성공 표시 대신 `전달 결과 미확인`과 조회 복구를 제시한다.
- 사용자가 하단을 보고 있을 때만 새 출력으로 따라간다. 이전 기록을 읽을 때 위치를 보존하고 `새 출력 보기`를 제공한다. UI에 보존한 128 KiB/run·512 KiB 전체 한도 및 누락 표시를 유지한다.
- `exited`는 `프로세스 종료 · 결과 확인 필요`. `SYNTHETIC COMPLETE` 원문이 보이는 것과 일반 작업 성공을 구분한다.
- 새 요청은 목록에서 별도 화면으로 연다. 실행 중 대화 이어쓰기/방향 수정 기능을 가장하는 composer는 만들지 않는다.

### 단절·미확인·인증 거부·연결 잊기

| 상태 | 읽기 | 입력·복구 |
|---|---|---|
| 조회 중 | 마지막 출력을 유지하며 갱신 중 표시 | mutation 중복 누름 차단 |
| 단절 | 마지막 성공 조회 시각과 stale 안내 | `다시 조회`, 승인/새 요청 비활성 |
| 전달 결과 미확인 | 해당 작업·출력 유지 | 동일 command ID의 receipt와 snapshot만 조회. 새 start/answer 자동 재전송 없음 |
| 인증 거부 | 마지막 기록임을 명확히 표시 | 자동 갱신 중지, `연결 관리`. Mac에서 승인·회수 상태 확인. 인증 복구 전 입력 차단 |
| QR/승인 대기 만료 | 연결 성공으로 표시하지 않음 | 새 QR 안내. 무한 spinner 없음 |
| 저장소/프로토콜/이벤트 gap | 호환 불가 원인을 노출 | 현행 BLOCKED 유지. 다른 호스트/저장소를 자동 수용하지 않음 |
| 연결 잊기 | 로컬 연결 정보 제거 뒤 연결 전 화면 | 로컬 삭제와 Mac 권한 회수를 구분. 현재 승인 범위의 명시 동작 유지 |

## 5. 시각 체계·접근성

- Compose Material3를 유지한다. 흰색/짙은 회색 바탕·중립 주요 버튼·얇은 행 구분선. warning/error는 해당 상태에서만 사용한다. 시스템 밝게/어둡게 테마를 따른다.
- 바깥 여백 20dp, 본문 15~16sp, 제목 22~24sp, 행 목표 16sp. 행동은 최소 48dp 터치 영역. status는 색과 문구를 함께 표시한다.
- 작은 기기 320dp·보통 390dp·큰 글자 1.3/2.0배에서 줄바꿈/키보드/insets를 검증한다. 전체 지문과 오류의 필수 내용을 말줄임하지 않는다.
- 목록 선택·뒤로 가기·재조회 후 선택 유지·TalkBack 읽기 순서·네트워크 실패 focus를 검증한다. 스캔 Activity와 메인 Activity 전환으로 ON_STOP이 발생하는 현재 취소 경계도 보존한다.
- 시안에는 로컬 상태 전환만 있다. 카메라 이미지·QR payload·실제 호스트·개인 작업을 포함하지 않는다. HTML 시안은 Compose 구현/기기 검증 완료가 아니다.

## 6. QR·연결 지연 조사 결과

### 이번 실제 기준 측정

Apple Silicon Mac, 현재 `PairingHost`의 새 0700 임시 저장소, `127.0.0.1` 전용 TLS. Python 표준 TLS+OpenSSL 임시 합성 기기 서명. Android 앱/Keystore·물리 카메라·Wi-Fi를 사용하지 않았다. 합성 기기를 로컬 승인하고 읽기만 측정했으며 끝에 회수·grant0·호스트 정상 종료·키/QR 삭제를 확인했다. 모델0·run0.

| 구간 | 표본 | p50 | p95 | 해석 |
|---|---:|---:|---:|---|
| 원본 738×738 QR PNG 일반 ZXing 3.4.1 해독 | warmup10 + 50 | 2.171ms | 3.659ms | QR 전용·UTF-8, PURE_BARCODE/TRY_HARDER 없음. 디스크 읽기·JVM 시작·카메라 제외 |
| TLS challenge 요청 | warmup5 + 30 | 1.322ms | 1.616ms | loopback, 실제 인증서 검증/호스트명 검사 사용 |
| OpenSSL 서명 subprocess | 같은30 | 3.390ms | 4.173ms | Android Keystore의 속도가 아님 |
| signed state POST·응답 | 같은30 | 2.088ms | 2.280ms | 실제 호스트 grant 검증·빈 snapshot |
| challenge→서명→state 응답 전체 | 같은30 | 6.842ms | 7.674ms | 위 구간의 합. 각 구간의 percentile을 합산한 값이 아님 |

호스트 준비 433.997ms·pair 최초 접수 16.226ms는 **각1회 관측**이며 p95가 아니다. 사람 승인 대기와 앱 렌더링은 제외했다. 최종 수치는 10-29 재측정이다. 최초 조사 스크립트의 p95 순위 내림을 `ceil(p*n)` nearest-rank로 바로잡고 같은 절차를 새 합성 호스트에서 다시 실행했다. state 원시 시간 표본도 보존한다. 원시 숫자/환경은 Git 제외 `app/build/uiux-research/baseline.json`, 재현 스크립트는 같은 디렉터리의 `baseline.py`·`DecodeBench.java`다. 이 결과만으로 실제 카메라/초점이 병목이거나 새로운 구현이 더 빠르다고 결론낼 수 없다. 개선 후 비교는 아직 없다.

로컬 재현은 현재 Mac 호스트 빌드·Android Studio JBR·기존 Gradle 캐시의 ZXing 3.4.1 jar가 있는 상태에서 `python3 mobile/android/app/build/uiux-research/baseline.py`다. 새 임시 loopback 호스트/키만 사용한다. 이 조사 스크립트는 Git 제외 경로이므로 장기 성능 회귀 도구로 배포한 것은 아니다.

### 구현 때 측정할 구간

모든 Android 구간은 `elapsedRealtimeNanos` 기반 단조 시계로 잰다. 원문·QR·지문·주소·secret은 계측 로그에 넣지 않고 구간/소요시간/성공·취소·실패·환경만 남긴다. 폰 화면은 읽지 않는다.

| 구간 | 시작→끝 | 현재 미측정 항목과 검증 |
|---|---|---|
| 카메라 준비 | 카메라 권한 확인 후 scan 시작→preview 준비 | cold/warm 분리. 최초 권한 dialog와 사용자가 QR을 찾는 시간 제외 |
| 광학 해독 | QR을 정렬한 첫 preview frame→해독 callback | 실제 기기/거리/화면배율·밝기·조명 고정, 미해독도 실패 표본으로 기록. 사생활 보호상 첫 frame의 QR 존재는 영상 저장 없이 사용자 정렬 확인을 기준으로 기록하며 정확한 영상 기반 ground truth라고 하지 않음 |
| QR/키 준비 | 해독 callback→로컬 offer/인증서 검증·Keystore 준비 완료 | 신규 키 생성/기존 키 사용 분리 |
| LAN pair | 로컬 준비 완료→pending/approved 응답 | challenge/TLS·서명·signed request 구간도 분리 |
| 사람 승인 | pending 화면 표시→Mac의 승인 기록 | 기계 지연 합계에서 제외. 실기 사용자 조작, 합성에서는 로컬 명시 승인 시각 사용 |
| 승인 감지 | Mac 승인 기록→Android approved 감지 | 두 기기 절대 시계 차이로 단순 뺄셈하지 않음. 합성 host 관측 또는 한쪽의 bounded polling 관측 범위로 측정 |
| 첫 상태 | approved 감지→snapshot/events UI 표시 | 네트워크 read와 Compose 표시를 분리 |

### 개선 후보와 채택 기준

1. **카메라 전용 화면과 계측을 먼저 추가.** 기존 ZXing Embedded 유지. 현재 QR-only 설정은 보존한다. 전체 QR이 프레임에 들어가는 정사각 framing과 preview 해상도/회전·focus를 관측한다.
2. **연속 초점은 A/B 후보.** [현재 사용 버전 CameraSettings](https://github.com/journeyapps/zxing-android-embedded/blob/v4.3.0/zxing-android-embedded/src/com/journeyapps/barcodescanner/camera/CameraSettings.java)는 기본 AUTO, continuous 옵션을 제공한다. 지원 기기에서만 CONTINUOUS와 기존 AUTO를 같은 QR로 비교하고 실패 시 fallback한다. 첫10회 baseline·후10회 candidate의 성공률/실패수/p50/p95와 cold/warm을 기록한다. 표본10의 p95는 사실상 최댓값에 가깝다고 함께 표시한다. 에뮬레이터 PNG 해독으로 광학 성능 향상을 주장하지 않는다.
3. **승인 대기는 단계 분리+deadline.** 사람 확인을 건너뛰지 않는다. 120회 loop 대신 실제120초 deadline을 적용한다. 승인 감지가 실제 병목이면 전경 대기 초반만 500ms 간격을 검토하고 이후1초로 되돌린다. 요청량이 최대 두 배가 되므로 이번 초기 기본값은1초 유지. 효과가 입증되기 전 무조건 polling을 빠르게 하지 않는다.
4. **Mac QR 정수 픽셀·흰 여백 유지.** 기존 340pt 결함 수정을 다시 적용하지 않는다. 인증서/payload·ECC를 줄여 QR을 간소화하는 프로토콜 변경은 첫 단위에서 하지 않는다.
5. **TLS 연결 재사용·새 인식 엔진은 후순위.** 현재 `Connection: close` 설계와 nonce/최종 writer 경계를 바꿀 수 있다. 실제 LAN 수치로 비용이 큰 것을 확인한 뒤 별도 영향 설명과 설계를 거친다. pin·Keystore·명시 승인·회수·receipt·자동 재전송 금지는 유지한다.

## 7. 구현 단위·실패 복구·검증

설계 확인 뒤 다음 순서로 진행한다. 외부 서비스·DB migration·공통 DTO·새 의존성·빌드/CI·일반 Mac 앱에는 변경이 필요하지 않다.

1. **작업별 화면 projection.** `MainActivity`는 theme/lifecycle/navigation만 조정하고 Compose 연결/목록/상세를 Android 전용 파일로 분리한다. 현재 `ClientState`와 host가 정본이며 화면 state는 선택 runID·목적지·로컬 조회 시각만 소유한다. 화면 복원은 `rememberSaveable`, secret은 제외한다.
2. **전경 읽기 갱신.** ViewModel 소유 Job1개. ON_START/선택 전환에서 시작, ON_STOP/forget/회수에서 취소·기존 generation 무효화. mutation busy와 겹쳐 refresh를 큐에 쌓지 않는다. 연결 상태에서 active run/대기 승인이 있으면2초 간격, idle은10초. 실패는2→4→8초 후 자동 중지하고 수동 다시 조회를 제시한다. AUTH/BLOCKED는 즉시 자동 중지. pending command는 receipt/snapshot 조회만 허용한다. 읽기 갱신도 전송 수·지연을 계측한다.
3. **스캔 상태·측정·원인별 UX.** 기존 dependency의 custom capture 화면/preview listener로 계측한다. QR 성공·취소·권한 거부·뒤로 가기를 구분한다. 기존 최종 POST generation 검사와 identity 저장 직렬화는 유지한다. AUTO/CONTINUOUS 비교가 가능한 준비 뒤 검증된 옵션만 채택한다.
4. **회귀·합성 에뮬레이터.** 서로 다른 run의 승인 미노출, 선택 run 유지/삭제, secret 제거, 읽는 위치 보존, refresh 직렬화·background 취소·새 명령 POST0·unknown receipt 조회·403 중지·만료 deadline을 검증한다. 새 테스트는 이 동작을 실제로 실패시킨 뒤 고정한다.
5. **허용된 실기.** 사용자 직접 조작으로 동일 QR/조건의 비교 수치를 받는다. 새 허가 없이 휴대폰 screenshot·카메라 영상·UI tree를 읽지 않는다. 기기 설치/조작이 필요하면 지정 기기와 기존 승인 범위를 먼저 확인한다. 실제 모델·개인 프로젝트·relay/LTE·푸시·서비스 등록·요금·OS 보안·Git 게시 없음.

서비스 준비 완료 조건은 별도다. 이 단계는 합성 원격 앱의 핵심 흐름을 사용 가능하게 만드는 범위이며 일반 프로젝트/영속 outbox/배포·운영 준비까지 완료했다고 표현하지 않는다.

## 8. 이번 검증과 남은 결정

- `swift test --package-path mobile/mac-pairing`: **11 pass, 0.008s**. 최초 sandbox 실행은 기본 module cache 권한으로 실패했고 권한 허용 후 같은 명령을 실제 재실행했다.
- Android `--offline --no-daemon :client:test :app:testDebugUnitTest --rerun-tasks`: **31+2 pass**, 실패/오류/skip0, 29 task 실제 실행·22초. 기존 URL deprecation·nullable fixture 경고2건은 남는다.
- ADB 기기 목록은 sandbox에서 daemon listener 권한 오류로 조회하지 못했다. 이를 기기0개로 해석하지 않았고 우회·휴대폰 설치·화면 읽기는 하지 않았다.
- 이번 APK/lint/Android 계측·카메라 실기·개선 후 속도 비교는 미실행. 제품 코드가 아직 바뀌지 않아 기준 회귀까지만 수행했다.
- 브라우저에서 시안의 목록→상세→승인→미확인→다시 조회→같은 작업 유지, 인증 거부→입력 비활성→연결 관리 상태 유지, 두 안 전환과 다크 테마 렌더링을 직접 확인했다. 처음 발견한 시안의 복구 후 다른 제목 표시를 고쳤다. 실제 Compose/폰의 검증으로 확대하지 않는다.
- 사용자 후속 요청으로 추가 서비스/UX 재검토를 수행했다. [최신 보완 방향과 작업 순서](UI_UX_REVIEW.md)를 기준으로 같은 checkout의 **새 채팅에서 상세 설계 후 구현·검증**한다. 현재 채팅은 인계 뒤 작업을 멈춘다. commit/push/PR 없음.

설계 점검: 현재 지원하지 않는 기능 메뉴·추정 데이터·보안 완화·성능 개선 완료 표현이 없는지 확인했다. 실패/만료/미확인/다른 run/배경 취소·검증 한계를 위에 명시했다.
