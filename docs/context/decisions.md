# Decisions — ploc-desktop

- 2026-10-29 Phase0 구현 고정: [API·quota·오류·manifest 계약과 실제 시험](../m7-mobile-workspace-phase0-contract.md). 224/32 threshold를 채택하며 무제한 응답은 보장하지 않는다. body 이전 admission 거절과 transaction 실패를 구분한다. root/standalone compile·Swift8/JVM3 통과 뒤 병렬 worker3개에 독점 소유권을 넘겼다. 이후 구현/결과는 REMOTE-029를 따른다.

## REMOTE-030: checkpoint commit과 연결된 물리 Android G6 재개

- 2026-10-30 사용자가 현재까지 작업의 로컬 커밋과 연결한 휴대폰이 필요한 검증을 명시 요청했다. ADB의 기기1대/device 상태를 확인했고, 커밋 후 같은 checkout의 새 local/xhigh 채팅에서 수행한다. 기존 G6 실기 보류는 이 범위에서 해제한다.
- Ploc 앱의 QR/기기 승인·Keystore·LAN·권한·조회/응답/중단·복구를 합성 작업으로 검증한다. 실제 모델/설치CLI·개인 프로젝트·외부 서비스/계정/OS 보안·배포/push/PR 승인은 아니다. 폰의 다른 앱/개인 화면·카메라 원영상은 수집하지 않는다. 기존 app data/Keystore를 지우거나 전역 설정을 변경하지 않는다.
- 기존 emulator-only driver의 방어를 삭제하지 않는다. 물리 기기용 경로를 명시 분리하며 USB reverse/loopback 결과를 실LAN/물리 QR 속도 성공으로 바꾸지 않는다. 실제 수행·미수행을 나눠 별도 G6 기록으로 남긴다.

## REMOTE-029: 새 연결 작업 공간과 Android 영속 접수 조회

- 적용: 2026-10-30, [승인된 계획](../m7-mobile-workspace-implementation-plan.md)·[실제 구현/검증](../m7-mobile-workspace-implementation.md). 기존 checkout/개인 기록을 보존하고 Phase0 계약 고정 뒤 worker3개와 owner를 통합했다. 새 workspace 한 개/프로젝트 한 개·Codex 단일 작업이며 legacy/병렬 자동 이전과 경험 재사용은 OFF다.
- 앱 coordinator의 engine/facade 정본 하나를 Mac과 LAN gateway가 함께 사용한다. macOS14 최소 target 유지, LAN API만15+. 등록/재시작은 CLI0/listener OFF다. 등록 실행은 로컬 identity+FD5 manifest로 분리하며 기존 합성 방어를 해제하지 않는다.
- 기기 identity 등록과 workspace ACL을 분리하고 read/respond/interrupt를 Mac이 저장한다. 최종 receipt/claim transaction의 동기 admission이 현재 권한/generation/공유 세션을 검사한다. 접수 뒤 회수는 기존 효과의 취소가 아니다. 미접수 증명과 uncertain을 구분하며 같은 ID in-flight도 uncertain이다.
- shared payload/receipt scheme·17 오류/acceptance·224/32 누적 여유·binary manifest는 Phase0를 따른다. Android pending은 noBackup metadata만 저장하고 본문/secret/재전송 body는0이다. 현재 인증 host/store/workspace/mode와 tuple이 확인되기 전 해제하지 않으며 자동 execute 재전송은0이다.
- Quit는 영구 gate 차단과 실제 저장 실패 sticky를 분리하고 진행 정책 작업을 기다린 뒤 drain한다. 실패하면 Mac 읽기 관찰을 복구하고 원격은 차단한다. ACL/identity 두 파일의 원자성을 주장하지 않는다.
- G0~G5 실제 결과는 구현 문서로 한정한다. G6·실제 모델·설치 CLI/개인 프로젝트·기기 실기/화면·ADB/AVD·외부 서비스/OS 설정·배포 인증/공증/마켓 게시·commit/push/PR은 실행하지 않는다. LAN만으로 최종 출시 범위를 확정하지 않았다.

## REMOTE-028: Claude 계획 검토 후 새 세션 병렬 구현

- 2026-10-29 사용자는 상세 계획을 Claude에게 검토받고 문제가 해소되면 새 세션에서 병렬로 구현하도록 요청했다. 최신 구현 승인은 [계획](../m7-mobile-workspace-implementation-plan.md) 범위와 [Claude 검토](../m7-mobile-workspace-claude-review.md)의 차단 문제 해소를 조건으로 한다. REMOTE-027의 계획만 작성하던 단계와 구분한다.
- 실제 Claude CLI(`claude-opus-5-5`) 최초 검토는 READY_WITH_FIXES였으며 질문 receipt HMAC/모바일 goal 원문/오류의 접수 판정/병렬 소유권을 보완한 뒤 **재검토 READY·구현 시작 차단 없음**을 확인했다. Bridge 요청은 최초 `18f37bef-783d-47a8-9502-3a5c4be14f92`·재검토 `d80fce98-cd61-45be-9a3d-a2c64e844b97`이며 원문을 검토 문서에 보존했다. 추가5개는 계획 §14.5의 Phase0 계약으로 고정한 뒤 worker를 배정한다. 이는 제품 구현/시험 통과 판정이 아니다.
- 새 세션은 같은 checkout을 쓰고 기존 미커밋 변경을 보존한다. 전체 대화 fork/새 worktree/Git 게시는 하지 않는다. 공통 계약을 owner가 먼저 고정하고 runtime·pairing·Android subagent를 독립 파일 범위로 병렬 진행한다. 새 세션 생성 뒤 원 채팅은 파일 수정을 멈춘다.
- 실제 모델/개인 프로젝트/휴대폰 실기·화면/영상/ADB UI 읽기·서비스 등록/OS 보안/외부 비용/서명·배포/commit·push·PR 보류는 유지한다. 사용자가 요청한 독립 Claude 계획 검토는 기존 Claude 구독 로그인으로 허용된 별도 검토이며 제품의 실제 모델 실행 gate를 해제하지 않는다.

## REMOTE-027: Android 실기 보류 중 다음 개발 단위 계획

- 2026-10-29 사용자는 지금 Android 연결을 시험할 수 없어 다음 개발 단위의 상세 구현 계획만 작성하도록 요청했다. [일반 Mac 새 작업의 Android LAN 공유 계획](../m7-mobile-workspace-implementation-plan.md)을 작성한다. 현재 요청은 제품 소스·빌드/CI·서비스/키/계정/외부 비용·모델/개인 프로젝트·Git 게시·실기의 실행 승인이 아니다.
- 계획의 기본안은 기존 legacy/병렬 기록을 보존한 채 별도 새 작업 공간에 공통 엔진을 연결하고, Codex 단일 작업·workspace별 기기 조회/응답/중단 권한·접수 조회 복구를 먼저 검증하는 것이다. 이는 문서의 설계 제안이며 기존 기록 전체 이전이나 LAN만으로 정식 출시 범위를 확정한 결정이 아니다.
- 후속 구현은 순차 체크리스트와 합성 G0~G5/실기 G6를 구분한다. 실제 폰 QR 속도/초점·화면/영상/ADB UI 읽기 거부와 기존 모델/개인 프로젝트·서비스/외부 비용/배포 보류는 유지한다. 계획을 작성한 것을 구현·검증 완료로 표현하지 않는다.

## REMOTE-026: QR 추가 실기 보류와 Android 마켓 출시 목표

- 2026-10-29 사용자는 직전 안내의 남은 확인(실제 폰 QR 속도·초점 비교)을 일단 보류하고, 지금 더 필요한 작업을 물으며 Android 앱의 마켓 출시 의사를 밝혔다. 이 실기는 사용자 재개 전까지 진행하지 않는다. 실제 폰 화면/카메라 영상/ADB UI 읽기 거부도 유지한다.
- 다음은 현재 구현과 공식 마켓 요건에 근거한 출시 준비 검토·우선순위 제안이다. 우선 Google Play를 가정하되 스토어/계정 유형·개설일/출시 국가/과금은 미확정이다. 이 목표를 실제 모델/일반 프로젝트 활성화·영속 outbox·relay/푸시 구현, release/CI 설정·서명 키·개발자 계정/외부 비용·마켓 게시의 실행 승인으로 확대하지 않는다.
- 누적된 구현·검증 뒤 새 요청 경계에서 프로젝트의 새 세션 인계 규칙을 적용한다. 같은 checkout/미커밋 변경을 보존하고 전체 이력 fork·새 worktree·병렬 agent 없이 검토를 이어간다. 제품 코드를 임의 수정하거나 과거 테스트를 이번 재실행으로 표시하지 않는다.

## REMOTE-025: 작업 목록·상세와 전경 조회·QR 단계 UX

- 2026-10-29 REMOTE-024의 후속 상세 설계·구현을 같은 checkout에서 순차 수행했다. [상세 설계/실행 계획](../../mobile/android/UI_UX_IMPLEMENTATION.md)·[실제 결과](../../mobile/android/IMPLEMENTATION.md#모바일-ux-상세-설계구현합성-검증--2026-10-29)를 따른다. 목록+이어서 보기·상단 연결 관리·선택 run별 요청/원문 출력·상태별 주 행동을 구현했다. 하단 탭·추정 채팅/도구/프로젝트/모델 정보는 추가하지 않는다.
- 단일 전경 polling2/10초·실패2/4/8초 후 중지·BLOCKED 즉시 중지, 명령/읽기 직렬화·ON_STOP/세대·120초 승인 deadline을 사용한다. 정상 접수와 미확인/실행 완료를 구분하며 미확인 복구는 동일 ID receipt/state/events 조회뿐이다. Mac sorted Codable 해시·run 대응, pin/Keystore·Mac 명시 승인/회수와 입력/출력 예산을 유지한다.
- 기존 ZXing/의존성/프로토콜·Mac QR 정수 픽셀 표시를 유지하고 스캔 단계/비밀값 없는 시간 진단을 추가했다. AUTO 기본, CONTINUOUS는 실기 비교 후보다. 전용 합성 AVD의 검증과 실제 폰 속도/초점 개선 효과는 구분한다. 실제 모델·일반 앱/개인 프로젝트·영속 outbox·relay/LTE/푸시·서비스/비용·OS 보안·Git 게시 보류, 폰 화면 읽기 거부는 유지한다.

## REMOTE-024: 모바일 UX 재검토 뒤 새 세션에서 상세 설계·구현

- 2026-10-29 사용자는 추가 UI/UX·참고 서비스 검토 뒤 같은 프로젝트의 새 세션에서 상세 설계하고 구현하는 순서를 요청했다. [2차 검토·인계](../../mobile/android/UI_UX_REVIEW.md)를 새 세션의 출발점으로 삼는다. fork/새 worktree/전체 대화 복제 없이 현재 미커밋 checkout을 보존한다.
- 최신 설계 추천은 작업 목록 기반+이어서 보기, 상단 연결 관리, 상태별 주 행동이다. 이는 검토 결과이며 상세 화면·state/오류/취소·계측·검증의 완료나 제품 구현 성공을 뜻하지 않는다. 현재 채팅은 인계 뒤 구현을 멈춘다.
- 기존 합성/LAN·인증·receipt·재전송 금지와 휴대폰 화면 읽기 거부, 모델/개인 프로젝트·서비스/relay/비용·OS 보안·Git 보류는 유지한다. 새로운 서비스의 연결/설치나 권한 정책 도입 승인으로 해석하지 않는다.

## REMOTE-023: 동일 네트워크 QR·기기 키와 합성 원격 연결

- 2026-10-28 후속 실기에서 Mac QR·기기 버튼을 직접 조작하고 SM-S908N(Android16/API36)의 실제 카메라/LAN·합성 실행1회·단절 조회·회수 뒤 입력 차단을 확인했다. QR 표시의 고정 340pt 축소 실패를 재현해 정수 화면 픽셀 격자로 수정했다. 인증/원격 허용 범위는 유지한다. [실제 관측/남은 항목](../../mobile/android/IMPLEMENTATION.md#실제-휴대폰mac-창-검증-완료--2026-10-28)을 따르며 아래 10-26의 시각 미검증은 당시 이력이다.

- 2026-10-25 사용자 요청의 회원가입 없는 실제 Mac–Android 연결을 같은 LAN 직접 TLS 경로로 구현했다. QR의 120초 일회용 제안·Mac 명시 기기 승인·Android Keystore P-256 키·호스트 인증서/nonce/body에 묶은 서명·저장 grant/회수를 사용한다. TLS 자체 발급 인증서는 Apple 개발자 서명 identity나 OS 신뢰/계정 설정 변경과 구분한다.
- 별도 `mobile/mac-pairing` package는 공통 엔진 소스를 상대 symlink로 읽고 독립 빌드한다. 원격 범위는 임시 합성 저장소의 start/interrupt/approval·state/events/receipt로 제한한다. 기존 Mac 앱/개인 프로젝트를 전환하지 않는다. Mac identity는 메모리 전용 import로 OS 키체인을 수정하지 않으며 별도 호스트는 macOS 15+다.
- 2026-10-26 Swift9·Kotlin31·ViewModel2·실제 Android 계측2와 자식 효과1회, Mac 재시작·권한 회수·응답 유실 조회 복구를 확인했다. Mac native UI 진입점 TLS/drain은 검증했고 시각 배치는 잠금으로 미검증이다. [상세 결과/실행](../../mobile/android/IMPLEMENTATION.md).
- 실제 모델/개인 데이터/외부 relay·비용/서비스 등록/Git 보류는 유지한다. 실제 휴대폰 카메라·Wi-Fi·일반 앱 통합·영속 모바일 명령 원장·LTE/푸시는 후속이다.

## REMOTE-022: 정확한 page·작은 scope/status와 UI client 경계

- 2026-10-25 구현. 숨김 합성 모드의 기존 단일/병렬 화면 mutation은 `RuntimeWorkspaceClient`→동일 `RuntimeHost` facade로 전달한다. UI 초안/선택과 로컬 소유 엔진의 Quit drain은 유지한다. repository UUID 등록은 trusted local이며 wire에 파일/CLI 설정 API를 추가하지 않는다.
- 큰 문서는 exact byte page와 storage/epoch/workspace/revision/event/route/digest cursor로 읽는다. 별도의 작은 scope/status를 사용해 긴 전체 snapshot의 XPC 초과가 조회·새 명령을 막지 않게 한다. client 조립 한도와 대형 목록/선택 문서 UI·성능의 남은 범위는 [검증 정본](../m7-a3-client-validation.md)을 따른다. journal schema는 6이다.
- 오류는 호출 당시의 원래 command ID를 보존하고 해당 ID만 조회한다. 전역 revision 경합을 자동 재전송·새 UUID·최종 검사 완화로 숨기지 않는다. root/lane은 한 handshake를 공유하며 자식 projection의 cached active ID를 로컬 소유 엔진의 drain 증거로 사용하지 않는다.
- 두 facade를 잠시 차단한 전체 호환 archive는 실행/통합/UNKNOWN/미해소 PID 0과 원본·두 revision 최종 검사/readback을 요구한다. 부분 사본의 미완료 표시와 runtime 유지, raw output 제외·원래 journal/receipt 보존을 유지한다. 자동 downgrade나 legacy writer 활성화가 아니다.
- Mac 잠금으로 이번 native 삭제 dialog/닫기/재열기/Quit는 미확인이다. 자동 두 lane 시작의 revision 거절과 대형 기록의 지속 갱신 비용도 남아 G4 전체/개인 저장소 전환은 활성화하지 않는다. 모델/서비스/계정·보안/외부 비용/Git 보류는 유지한다.

## REMOTE-021: 고수준 명령의 동일 ID·durable intent와 XPC 경계

- 2026-10-25 구현. `RuntimeOperationsHost`는 locally 등록한 repository UUID·저장된 group/lane/이전 통합 index만 wire로 선택한다. CLI/argv/env·임의 파일 API는 추가하지 않는다. 일반 UI와 개인 저장소는 전환하지 않는다.
- 호출자의 전체 command ID/hash/scope/revision을 task/run 접수까지 그대로 전달한다. 준비 뒤 최종 revision 검사와 task/run binding·receipt·event는 한 transaction이다. 같은 ID/hash는 저장된 receipt 조회이며 새 UUID로 감싸 재실행하지 않는다.
- 별도 journal schema 6에 operation receipt와 응답 원문 없는 병렬 확인을 추가한다. imported run/group 제어 event를 위해 event 대상 FK만 넓히고 기존 cursor/bytes를 보존한다. 기존 원문 DB와 JSON은 수정하지 않는다.
- 실행 없는 task 수정은 atomic commit의 observed이며 사용자 목표 완료가 아니다. 병렬 Git은 durable intent 뒤 단계 journal을 실행한다. 결과 저장 실패/재시작의 UNKNOWN은 같은 ID로 재적용하지 않으며 새 ID의 명시 복구만 허용한다. Git/SQLite 원자성을 주장하지 않는다.
- in-process/익명 same-process XPC가 같은 facade를 사용한다. 지원하지 않는 저수준 synthetic start capability는 노출하지 않는다. projection은 envelope/base64 포함 1 MiB를 넘으면 명시 실패하며 큰 저장소 paging/summary·일반 UI/전체 rollback은 후속 gate다. [실제 범위/검증/실패 이력](../m7-a3-wire-validation.md).

## REMOTE-020: 출력 삭제의 명시 범위와 제어 여유

- 2026-10-25 구현. 별도 runtime journal만 schema 5로 이전하고 raw 64 MiB/run·1 GiB 저장소·16 MiB 제어 reserve를 적용한다. 일반 입력 receipt 256개와 중단/삭제의 bounded 여유(총 512개)를 분리한다. 초과 chunk는 전부 rollback하고 가능한 누락 근거를 기록하며 새 입력/실행을 차단한다.
- 종료·프로세스 해소·reader 해제·scope/revision 확인 뒤에만 명시 purge한다. 원래 event sequence의 tombstone·receipt/출처 hash/patch를 유지하고, 알려진 task/검토/경험/병렬 응답 사본과 화면 cache를 비운다. stale 저장·삭제 근거의 후속 통합/검토/재개는 차단한다. 일반 모드/개인 저장소는 유지한다.
- secure_delete/WAL 정리의 실제 결과를 별도로 표시한다. provider/legacy 원문·파일/patch·기존 백업/APFS 사본의 삭제나 물리적 완전 삭제를 뜻하지 않는다. 부하 관측은 로컬 journal 1/4/8 producer이며 전체 CLI/UI/모바일 latency gate로 확대하지 않는다.
- wire/XPC 출력 reader lease와 iOS schema 1~5 읽기/미래 6 차단만 추가했다. 고수준 workspace/parallel wire facade·일반 UI/전체 rollback·서비스/모델/모바일 실연결은 후속이다. [구현/실패/검증](../m7-a3-output-validation.md)을 따른다.

## REMOTE-019: 병렬 group·lane·통합 검토의 공통 journal 소유

- 2026-10-25 구현. 숨김 합성 모드에서 `ParallelManifestStore`를 주입하고 `RuntimeParallelEngine`이 group mutation과 사용자 확인·공통 host/journal·독립 lane 엔진을 소유한다. UI는 선택/초안/projection을 유지하며 lane JSON writer/provider를 별도로 열지 않는다. 일반 모드는 기존 경로다.
- 별도 journal만 schema 4다. manifest·revision·변경 event는 한 transaction이고 event는 manifest/patch hash와 stage를 기록한다. 전체 legacy group/lane/현재·이전 review를 불변 hash·정렬 lock 아래 원자 import한다. marker 재조정과 준비 뒤 GO 직전 전체 원본 재검사를 유지한다.
- Git apply 이후 저장 실패/재시작은 자동 재적용하지 않는다. 이전 공간·snapshot을 보존하고 새 통합 공간을 만든다. export는 새 경로의 decoder 검증된 호환 archive이며 원래 worktree 절대 경로를 유지한다. 원문 덮어쓰기·자동 downgrade/개인 저장소 활성화는 없다.
- 합성 fixture는 선택한 임시 root의 clean repo에 추적된 파일이고 lane의 같은 상대 경로/동일 byte hash만 실행한다. 새 소유 worktree를 0700으로 보호하며 실행 정책/launcher allowlist·live opt-in 차단을 유지한다. iOS는 현재 DTO 호환 schema 1~4를 허용하고 미래 schema는 차단한다.
- wire/XPC facade·출력 purge/총 예산·일반 UI/개인 저장소·실제 모델/서비스/모바일 연결 gate는 별도다. Android/Kotlin 우선·기존 iOS/미커밋 변경·Git 보류를 보존한다. [구현/실패/검증](../m7-a3-parallel-validation.md).

## REMOTE-018: A3 단일 작업 정본의 합성 전환과 원본 보존

- 2026-10-25 구현. 숨김 합성 옵션에서 RuntimeWorkspaceEngine이 실행/저장/경험·단일 writer/lease와 수명을 소유한다. UI 선택/초안은 AgentWorkspaceModel에 둔다. 고수준 동작은 trusted local API이며 wire/XPC 이전 완료로 확대하지 않는다.
- 별도 runtime journal만 schema 3으로 이전하고 task/run 바인딩·시작 receipt/revision/event를 함께 commit한다. 단일 legacy tasks.json은 불변 import/hash manifest·같은 storage lock·DB/marker reconciliation·새 경로의 호환 export로 다룬다. CLI 준비 뒤 GO 직전에도 원본 해시를 검사한다. group/lane/integration 전체 import/rollback은 후속이다.
- Codex 최종 assistant reset/item metadata·Claude 전체 응답/정확 cursor를 보존하며 snapshot 미리보기를 경험 근거 전체로 쓰지 않는다. UI 로그는 durable event의 bounded cache이고 새 터미널/승인 패널은 process를 만들지 않는다. 오래된 terminal callback은 원래 lease에 고정하고 raw 입력을 재전송하지 않는다.
- 숨김 모드의 창 닫기는 앱 유지, 명시 Quit는 in-process drain/수거/저장 확인이다. 병렬 화면은 이 모드에서 차단하며 개인 저장소/일반 모드를 자동 전환하지 않는다. 서비스·모바일 실연결·잠금/잠자기·외부 비용·Git 보류를 유지한다. [범위/실패/검증](../m7-a3-workspace-validation.md).

## REMOTE-017: Claude PTY 소유·입력 lease와 화면 재생 분리

- 2026-10-25 구현/합성 검증. ClaudeRuntimeExecution/ClaudePTYAdapter가 실제 PTY와 단독 입력 lease/sequence·최종 nonblocking write/ioctl을 소유한다. 정확한 UUID/응답 cursor를 dispatch intent와 함께 GO 전 저장하며 기존 auth/settings/ReviewSandbox/응답 reader 경계를 유지한다. 입력은 구조화 승인이 아니며 키를 offline queue/replay하지 않는다.
- raw 키는 epoch HMAC/receipt만 durable 저장한다. 부분 전달은 UNKNOWN·연결 종료, 프로세스 종료만으로 raw 키 의미를 observed로 승격하지 않는다. wire 연결별 lease는 disconnect/rehandshake에 회수하며 UI detach는 프로세스를 중단하지 않는다. 최종 attach 저장 오류와 재진입 중 오래된 handshake는 입력권을 남기거나 연결을 되살리지 않는다.
- TerminalView projection은 프로세스를 만들지 않는다. replay 장치 응답/resize 재전송·clipboard/link 효과를 차단하고 gap 시 입력을 끈다. client 0개의 질의를 관측해 client 필요 상태를 기록하며 실제 Claude 무인 headless 지원을 보장하지 않는다. 큰 응답은 snapshot에 4096 byte 미리보기/잘림 표시로 제한하고 전체 원문/정확 cursor를 보존한다.
- 현재 일반 앱/개인 저장소는 legacy 경로를 유지한다. 다음은 A3 실행/저장/승인 정본·새 projection·import/rollback/purge/총 예산과 단일/병렬 gate다. 새 core/iOS 병렬 agent 없이 수행했고 서비스/실제 모델/계정·보안/외부 비용/Git 보류는 유지한다. [실제 결과](../m7-a2-claude-validation.md).

## REMOTE-016: Codex provider의 단일 stdio 소유와 durable 세션

- 2026-10-25 구현/합성 검증. CodexProvider 한 actor가 RPC/frame/request timer·connection/turn·승인 registry·단일 송신 큐와 실제 nonblocking stdin write를 소유한다. 승인 검사 뒤 FD write로 넘어갈 때 actor hop이 없다. 기존 승인 actor와 원본 검증은 값 registry로 공유한다.
- 정확한 thread ID를 sidecar run에 저장한 뒤 turn/start를 보낸다. turn 시작 응답 전 수신한 승인은 한도 내 보류하고 응답 ID 대조 후 등록한다. 저장/등록 실패는 provider를 닫고 UNKNOWN, 부분 frame/재시작은 재전송하지 않는다. 승인 만료/명시 stop은 먼저 무효화하고 정확 turn interrupt한다.
- command 승인 observed는 같은 thread/turn/item의 실행 시작 이벤트로만 승격한다. 단순 종료·다른 승인/거절을 근거 없이 승격하지 않는다. text delta는 종료 전 journal event로 저장한다. 앱/개인 저장소는 기존 경로를 유지하며 합성 opt-in만 연결했다. Claude PTY·A3·import/rollback/purge·세부 UI projection은 후속이다. [실제 결과](../m7-a2-codex-validation.md).

## REMOTE-015: 승인 sidecar와 공통 iOS 합성 계약

- 2026-10-25 승인 첫 단위를 구현했다. 별도 runtime journal만 schema 1→2로 이전하며 원문 DB/legacy JSON은 유지한다. pending/claim/비밀 없는 선택 metadata·epoch 메모리 HMAC/receipt/event를 기록하고, 실제 provider write와 DB commit의 원자성을 주장하지 않는다. 부분 전달·확인 유실은 UNKNOWN이고 자동 재전송하지 않는다.
- 구조화 승인 writer는 scope·원본 method+params hash·질문/secret projection·단일 connection-turn·monotonic deadline과 송신 byte를 함께 소유한다. 후속 전체 CodexAdapter는 이 로직을 실제 FD/queue와 **같은 actor**에 통합한다. 승인 actor만으로 headless 세션/transport 이전 완료를 뜻하지 않는다.
- iOS는 macOS XPC/전체 target을 의존하지 않는 독립 package로 만들고 Foundation-only DTO 3개와 합성 JSON fixture를 symlink로 공유했다. UI 라이브러리/예제 소스·메모리 transport를 제공하며 실제 연결/페어링/E2EE/grant·설치는 없다. Android·Kotlin 우선과 개인 저장소/실제 CLI/서비스/외부 비용 보류를 유지한다. [검증/실제 제한](../m7-a2-approval-validation.md).

## REMOTE-014: CLI·승인·UI 이전 재개와 선택적 iOS 병렬 개발

- 상태: 2026-10-25 후속 직접 요청으로 A2/A3 구현·합성 검증을 승인했다. 실제 모델 호출 없이 기존 CLI 정책/구독/read-only 경계를 보존한다. 현재 개인 저장소 전환·서비스 설치·계정/보안 변경·외부 배포/요금·commit/push/PR 보류는 유지한다.
- Android·Kotlin 우선은 유지한다. 사용자는 가능하면 iOS도 병렬 개발해도 좋다고 했다. 새 코디네이터가 DTO/fixture 계약과 담당 디렉터리를 정하고 독립성을 확인한 뒤 iOS 전용 subagent를 허용한다. 핵심 engine/Package/공통 계약은 코디네이터만 수정하고 충돌/의존성이 있으면 순차 통합한다. 이는 외부 AI 리뷰·새 worktree/fork·별도 사용자 소유 iOS 채팅을 자동 생성하는 요청은 아니다.
- 긴 A1 세션 뒤 작업 경계이므로 기존 checkout/미커밋 변경을 보존한 새 코디네이터 채팅으로 인계한다. 전체 대화 fork 대신 [최신 인계](MASTER_PLAN.md#새-채팅-인계--cli승인ui-이전과-선택적-ios-병렬-개발-2026-10-25)와 정본 문서만 전달한다. 원 채팅은 인계 후 구현을 멈춘다.

## REMOTE-013: 인증서 없는 앱 내부 실행과 향후 서비스 분리

- 상태: 2026-10-25 사용자 명시 승인. 계획 변경·구현 요청이며 아직 새 경로의 구현/검증 완료는 아니다.
- 우선 제공 범위는 **Mac 앱을 실행해 둔 상태의 자체 모바일 연결**이다. Apple 개발자 인증서 발급/서비스 등록을 이 경로의 선행 조건으로 요구하지 않는다. 창 닫기와 앱 완전 종료는 구분하고, 앱 종료 후 유지·로그인 자동 시작은 별도 서비스 경로의 후속이다. 화면 잠금 중 동작 목표는 유지하되 실제 검증이 필요하다.
- 실행·저장·승인·세션·출력의 공통 엔진과 명령/이벤트 계약을 UI/transport에서 분리한다. 당장은 앱 내부 host가 소유하고 향후 같은 엔진을 별도 서비스와 XPC client로 옮길 수 있게 한다. 인증서를 없애기 위해 기기 인증·암호화·권한·늦은/중복 승인 방어를 생략하지 않는다.
- 기존 REMOTE-012의 서비스 분리 우선 순서와 G0.5 live를 앱 내부 구현 전체의 gate로 둔 조건을 변경한다. G0.5 기존 결과·미검증과 서명/등록 보류는 서비스 경로에 보존한다. 서비스의 requirement/UID 검사를 끄거나 실제 등록/인증서 준비를 재개하는 승인이 아니다.
- 사용자는 Ploc 자체 모바일 앱도 만들 의향을 밝혔다. **Android·Kotlin 우선**을 2026-10-25 후속 답변으로 확정했다. UI 프레임워크·중계/암호화·운영 비용은 미확정이다. 기존 Orca/Codex 모바일 앱 재사용이나 외부 서비스 배포 승인으로 해석하지 않는다.
- 같은 checkout의 기존 변경을 보존하며 조사→계획 수정→구현→검증을 진행한다. 외부 AI 리뷰/병렬 agent·서비스 설치/보안/계정 변경·실제 모델/개인 데이터 전환·commit/push/PR의 기존 경계는 유지한다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--인증서-없는-앱-내부-실행과-모바일-연결-2026-10-25).

## REMOTE-012: 모바일 원격 작업 방향과 선행 기술 검증

- 상태: 2026-10-21 사용자 승인 방향/문서 반영 후, 후속 요청으로 10-22 R0 1차 핵심 실기를 마쳤다. 당시 R1~R4 제품 구현 승인은 아니었다. 이후 승인 범위는 아래 후속 결정을 따른다.
- 한 번 페어링한 휴대폰에서 LTE/5G 새 작업/세션·Claude↔Codex 검토/원래 세션 수정·다른 제공자 구현 인계를 목표로 한다.
  첫 정식 원격 버전에는 이 전체 흐름을 포함하며 조회 전용을 완료로 보지 않는다.
- Mac 사용자 실행 서비스를 정본으로 두고 데스크톱 로컬 IPC·모바일 암호화 중계를 연결하는 방향을 선택했다.
  CLI 인증은 Mac에 남긴다. 기기 grant/relay 인증/제공자 로그인/기억 동기화는 별개다.
- 로그인 후 화면 잠금 중 새 실행·승인·재개가 목표다. 잠자기/로그아웃/재부팅 후 첫 로그인 전·GUI 조작은 보장 범위 밖이다.
- 사용자가 Orca에서 쓰던 흐름을 기준선으로 대조하되 사용 경험/공식 설명/고정 소스/실기 결과를 구분한다.
  Orca 성공을 Ploc headless·LaunchAgent·상용 인증 성공으로 확정하지 않는다.
- M7-R0의 잠금 전 대조군·잠금 후 cold start·실제 승인 거절/허용·정확한 세션 재개·단절 복구를 먼저 계획했다.
  실행은 별도 요청 뒤 합성 데이터/기존 구독 범위에서 한다. 기존 M5/M6 후속과 M0 인증 계약은 별도로 유지한다.
- 2026-10-22 후속 검증은 일회용 합성 guard와 고정 설치본 반복으로 구분한다. 추가 입력은 제공자별 최대 6턴, 실행 파일 경로/버전/해시 전후 일치가 필요하다. 전역 업데이트 설정은 바꾸지 않으며 합성 guard 통과를 제품 방어 검증으로 승격하지 않는다.
- 같은 날 사용자 피드백으로 추가 재잠금보다 Orca 코드 분석을 우선했다. 실제 사용은 대조군 각 1턴에서 종료했고 잠금 후 반복은 미실행이다. 기존 실기·합성·정적 근거로 R1 상세 설계를 진행할 수 있으며, 코드로 확인할 수 없는 환경 차이가 구체화될 때 필요한 실기를 별도로 정한다. 제품 구현 승인은 아니다.
- R1 서비스 분리 → R2 중계/페어링 → R3 모바일 전체 흐름 → R4 복구/운영/배포의 의존 순서를 둔다.
  저장 migration·모바일 스택·암호화/키 복구·중계 공급자/비용은 미확정이며 단계별 설계에서 결정한다.
- 2026-10-22 사용자 요청으로 [R1 상세 설계](../m7-r1-runtime-design.md)·[실행 계획](../m7-r1-implementation-plan.md)을 작성하고 문서 전송을 명시 승인받아 Claude 1차 검토를 완료했다. [중요 지적 판단/반영](../m7-r1-claude-review.md)을 문서화했다. LaunchAgent/XPC·신규 runtime DB/import·G0.5 조기 등록·단계별 gate는 보완한 제안이며 구현 승인/완료가 아니다.
- 후속 사용자 요청 “좋아 다음 단계 해줘”로 **G0 무모델 실행 기반**을 구현하고 합성 경계를 검증했다. [실제 결과](../m7-r1-g0-validation.md)를 따른다. G0는 bootstrapOnly이며 기존 앱/데이터 소유권을 전환하지 않는다. 같은 PID 익명 XPC의 주입 거절을 실제 OS 서명 인증 성공으로 확대하지 않는다.
- G0.5 서비스 설치는 별도 승인, G1 이후 이전·실제 CLI 모델 호출·기존 데이터 migration·계정/전역 설정 변경은 현재 범위 밖이다. G0 build는 helper만 번들하고 등록하지 않는다.
- 2026-10-22 후속 요청 “좋아 다음 작업 이어서 해줘. 새 세션 필요하면 열도”는 직전 안내의 G0.5 전용 합성 등록/서명/환경 검증과 시험 뒤 해제 진행 승인으로 적용한다. 정확한 label/번들·cleanup 및 범위 밖 작업은 MASTER_PLAN 최신 인계를 따른다. OS requiresApproval은 사용자가 직접 선택하며 G1 이후 이전·실제 모델 호출 승인은 아니다.
- 정본: [상세 설계/조사](../remote-access-design.md), [R0 실행 계획/통과 조건](../remote-access-validation-plan.md), [로드맵](../plan.md).

### G0.5 실기 이후 경계 — 2026-10-22

- 2026-10-24 P2 재검토 후속: lock 부모가 없으면 0700으로 생성하되 기존 소유 UID/권한·symlink 경계는 유지한다. cleanup은 최초 artifact 식별값을 서비스 호출 전부터 보존하고 체크포인트 직전 다시 비교한다. 교체·식별 불가 경로는 삭제하지 않으며 artifact 관측 오류가 전용 unregister 시도를 막지 않게 한다. 기존 P2 범위의 보완이며 인증서/실제 등록·G1 보류를 해제하지 않는다. [재현·검증](../m7-r1-g05-validation.md).
- 2026-10-24 P2 F3~F7 보완: 소유권 확인 후 cleanup 단계의 오류/취소를 분리해 해제 시도를 보장하며, 확인된 `requiresApproval`은 독립 cleanup에서도 사용자 결정까지 보존한다. 미확인 잔존/증거 저장을 파일 삭제 성공으로 처리하지 않는다.
- helper ACK는 시험 fixture의 UUID lifetime과 최신 service-start/실제 client receipt를 함께 확인한다. 과거/다른 root/실패 뒤 receipt를 재사용하지 않는다. 제품 RuntimeHost/G1 계약과 named requirement/UID·합성 실행 allowlist는 바꾸지 않는다.
- evidence는 손상 원문·원인 트리를 보존하고 atomic replace와 Python CLI 단독 lock을 사용한다. 검증 후 파일 제거는 별도 0600 체크포인트의 정확한 경로·UID·device/inode로만 재개하며 잔존을 다시 확인한다. 체크포인트가 남으면 새 prepare/run을 차단한다. 실제 서비스·인증서·G1은 계속 보류한다. [실제 검증](../m7-r1-g05-validation.md).
- 2026-10-24 최신 요청은 남은 P2의 새 채팅 수정/검증을 허용한다. F3 cleanup 관측·기록 오류와 F4 현재 helper/ACK 대응을 먼저 처리한 뒤 F5/F6/F7 나머지를 작은 단위로 이어간다. 이전 ‘다른 P2 전체로 확대하지 않는다’는 P1 작업 당시 경계이며 이 요청으로 P2 수정은 허용됐다. 인증서 준비·실제 서비스 등록·G1 보류는 그대로다.
- 2026-10-24 최신 직접 요청은 감사 F1/F2의 최소 수정과 익명 XPC drain 시험 구현을 허용한다. controller 수거·등록 요청부터의 cleanup 책임은 고정 Python 회귀로, drain 순서는 G0.5 fixture의 내부 listener/connection seam을 사용하는 실제 익명 XPC로 검사한다. named requirement/UID와 합성 allowlist를 유지하며 실제 등록·인증서 준비·G1 보류는 계속한다. 다른 P2 전체로 확대하지 않는다.
- 2026-10-24 사용자는 남은 서명·rg 탐색 문제의 수정과 drain 응답 재검증을 요청하고 새 채팅 인계를 허용했다. 기존 전용 시험 등록/해제 범위를 이어서 진행하며, 보안 설정 우회 금지와 G1 이후 보류는 유지한다. MASTER_PLAN 최신 인계를 따른다.
- 2026-10-24 후속 사용자 선택: “인증서 준비는 지금 보류할게요.” 인증서 준비와 이에 의존하는 실제 등록/재등록·drain ACK 검증은 재개 요청 전까지 보류한다. 수정사항과 실제 검증 결과는 보존한다.
- 같은 날 추가 요청은 인증서 없는 검증 정리와 독립 작업의 새 세션 병렬 실행을 허용한다. 최종 전체 회귀와 harness 정적/Python mock 검토를 별도 채팅·별도 보고서로 수행하되 공유 소스/테스트 수정·실제 서비스 등록·G1은 진행하지 않는다. 익명 XPC/mock 통과를 LaunchAgent/별도 프로세스 서명/실제 drain ACK 성공으로 확대하지 않는다.
- 후속 조사에서 유효 코드 서명 identity 0개를 확인했다. G0.5 harness는 기존 Apple 발급 identity를 앱/helper에 사용하고 Apple anchor/같은 team을 확인한 뒤 등록한다. 없는 identity를 ad-hoc으로 대체하지 않으며 신규 발급/계정 변경은 사용자가 준비한다. XPC의 identifier+cdhash·UID pin은 유지한다. 실제 재등록 성공은 아직 미검증이다.
- rg는 `PLOC_SPIKE_RG_PATH`의 명시 절대 경로를 시험 설정과 합성 child PATH에 반영한다. 잘못되거나 사라진 경로는 환경 실패로 처리하며 bundled 경로 하드코딩·부모 PATH/셸 rc 상속·자동 설치는 하지 않는다. 로컬 탐색 진단과 실제 LaunchAgent 검증을 구분한다.
- drain 성공은 controller의 실제 ACK 내용을 확인하고 해당 UUID root에 연결해 기록한다. helper 내부 drain만 있으면 cleanup에서 graceful drain 실패를 보존한다. 이 회귀 단언의 통과가 실제 OS 서비스 ACK 성공을 대신하지 않는다.

- [G0.5 시험](../m7-r1-g05-validation.md)은 프로세스 간 개발 pin·서명 거절·환경 관측을 제공했으나 전체 gate는 미통과다. 최초 성공을 재빌드/재등록 안정성으로 확대하지 않는다.
- `SMAppService.status == enabled`는 helper 기동/인증된 handshake의 성공 증거가 아니다. 2차에서 OS Launch Constraint Violation을 관측했으므로 단계별 상태를 분리하고 G1 이전에 서명 경로를 다시 검토한다.
- ad-hoc 제약을 BTM reset·보안 설정 변경·새 label·수동 bootstrap으로 우회하지 않는다. 전용 등록은 unregister하고 상태/label/PID 소멸을 확인한다. OS의 과거 기록 초기화는 포함하지 않는다.
- drain은 신규 접수를 먼저 거절하고 기존 연결의 ACK를 수신한 다음 unregister한다. 1차 내부 drain 기록만으로 ACK 완료를 주장하지 않는다. 수정 코드의 실제 ACK 재검증은 OS 기동 거절로 미완료다.
- 합성 child 환경은 기존 허용 목록에서 SSH_AUTH_SOCK을 제외하고 명시 PATH를 쓴다. agent 앱에 번들된 rg를 암묵적으로 가져오지 않으며 누락 도구를 자동 설치하지 않는다.

## UX-011: M6-A 상태·다음 행동과 복구 진입점

- 적용: 2026-10-21 사용자 승인. [M6-A 계약·검증](../m6a-implementation.md).
- 전체 탐색/데이터 통합에 앞서 상태·다음 행동·입력 경로와 복구 안내를 최소 범위로 정리한다. 기존 JSON/SQLite·CLI 실행/승인·정확한 세션·worktree 경계는 유지한다.
- Codex 구조화 승인과 Claude PTY 연결을 구분한다. Claude 승인/idle을 추정하지 않으며 연결 중 원본 터미널만 입력 경로로 둔다. 종료 확인에 진행 중 작업 중단과 변경 유지의 의미를 표시한다.
- 과거 실행 기록을 보는 동안 다른 실행의 중단 버튼을 표시하지 않는다. 실제 실행으로 돌아가는 동작을 제공하고 실행 ID를 확인한 뒤 중단한다.
- 읽기/쓰기 오류를 메모리에서 구분해 기록만 재시도한다. 저장 복구 시 저장 오류만 해제하고 CLI 재실행은 하지 않는다. 손상 기록은 덮어쓰지 않는다.
- 로컬 Claude 후속 피드백 반영: 재개·검토는 선택 작업의 전체 실행 PID를 확인한다. 현재 Git 변경 갱신은 실행이 없는 최신 기록에만 허용하고 수집 중 새 실행/통합을 막으며 과거 실행의 저장 근거는 보존한다.
- 세션 ID/공간 제한에 맞춰 재개 안내를 표시한다. 저장 재시도는 복구한 저장 오류의 원인/표시 문구만 지우며, 병렬 기록 재읽기는 저장 기록 문제가 있을 때만 노출한다.
- needsReview에서도 이전 통합을 보존하고 원래 patch로 새 공간을 구성할 수 있게 한다. 수동 수정본을 새 검토 기준으로 자동 승격하지 않는다.
- U1: 이전 통합 경로에서 저장된 검토 응답/실행 로그/종료 시점 Git 변경을 읽기 전용으로 연다. 현재 workspace 검증·CLI 실행·기록 저장을 하지 않고 보존 그룹/출처를 확인한다. 빈 파일 위치와 손상 기록을 구분한다.
- U2: `AgentRun`의 선택 `processIdentity` JSON 필드에 커널 시작 시각을 보존한다. PID가 같아도 시작 시각이 다르면 기존 실행으로 간주하지 않으며, EPERM/식별 실패/잘못된 PID는 차단한다. 기존 JSON은 그대로 읽고 시작 정보 없는 생존 PID는 차단하며 재확인은 관측만 갱신한다. DB migration·자동 kill·기록 PID 삭제·강제 해제는 없다.
- 2026-10-21 사용자가 화면 검증 보류를 해제해 U1/U2 합성 네이티브 화면을 확인했다. 실제 구독의 전체 병렬 흐름은 별도다. 코드·자동 테스트·빌드를 사람의 사용성/성장 검증으로 표현하지 않는다.

## RUNTIME-010: M5 worktree 병렬 실행과 불변 결과 통합

- 적용: 2026-10-21 사용자 승인. [M5 계약·검증·미완료](../m5-implementation.md).
- clean committed HEAD에서 두 detached worktree를 만들고 독립 `AgentWorkspaceModel`/task JSON/승인/경험을 소유한다. 형제 경험을 자동 공유하지 않는다.
- 사용자 확인 task/run·응답·Git 지문에 대응하는 full binary patch를 임시 index로 고정한다. 원본/lane index를 바꾸지 않고 새 통합 worktree에서 3-way 적용한다.
- 충돌은 통합 공간의 수동 편집/stage 후 계속한다. 취소/불확실한 적용은 journal·patch·이전 경로를 보존하고 새 공간에서 재시도한다. 자동 재실행·commit·merge·삭제는 없다.
- 통합 검토는 여러 출처를 구분한 독립 읽기 전용 실행이다. 같은 검토 세션 재개는 원래 근거와 사용자 추가 지시를 유지하고 가상의 구현 출처를 만들지 않는다.
- 실행/재개/수집 전 Git 연결·기준 HEAD를 재검증한다. worktree는 OS 보안 sandbox가 아니며 Git 공통 metadata/계정 설정은 공유한다.
- M4 타인 사용과 M5 실제 구독/네이티브 검증은 자동 테스트 통과로 대체하지 않는다. 배포 인증·SQLite/서버 변경은 별도다.

## UX-009: M4에서 발견한 전달 근거와 작업 복귀 개선

- 적용: 2026-10-20~21 작은 실제 코드 작업 파일럿. [관찰·검증·한계](../m4-validation.md).
- 다음 단계는 확보한 실제 assistant 응답을 우선 쓰고 없으면 표시 로그를 쓴다. 화면 일부만으로 검토 내용을 대표하지 않는다. 표시 로그 해시와 선택적 응답 해시를 함께 남기며 기존 JSON은 읽을 수 있다.
- 응답과 상세 실행 로그를 나눠 표시하고, 경험 메타데이터는 표시에서만 분리한다. 경험 초안 준비가 Git 검토 탭을 강제 전환하지 않는다.
- 출처 탐색은 새 입력/기존 실행으로 명시 복귀한다. 목표·프로젝트·CLI·제외 선택과 선택 검토 피드백·재개 입력을 복원하고 일반 선택 변경은 이전 입력을 동기 초기화한다.
- 앱 재시작 후 최근 저장 프로젝트를 새 작업 기본값으로 유지한다. CLI 실행·권한·결과 성공을 자동 확정하지 않는다.
- 확인 클릭/판단 수정/전달을 실제 인간의 부담 감소·학습 성과로 확정하지 않는다. M4 당시 M5는 미구현이었으며 현재 병렬 경계는 RUNTIME-010을 따른다.

## MEMORY-008: 작업 안의 경험 초안과 조건부 재사용

- 적용: 2026-10-20 사용자 승인·구현. [M3 계약·검증·제한](../m3-implementation.md).
- 기존 응답에 짧은 판단/조건/이유 후보를 요청한다. 별도 요약 호출·전체 기록 전송·추가 모델·embedding·서버 동기화는 없다.
- 실제 assistant 응답의 마지막 완결 블록만 미확인 초안으로 보존한다. Claude는 앱 소유 정확한 세션의 실행 전 offset 이후만 읽고 미지원/손상 시 근거만 준비한다.
- 사용자 확인/수정된 판단만 같은 canonical 프로젝트의 다음 작업에 최대 3개 제안한다. 포함 이유·이번 작업 제외·원래 판단 수정/재사용 중지를 제공한다.
- 전달 시점의 내용/버전을 스냅샷으로 보존한다. 조건 불일치 피드백은 같은 작업의 이후 단계에서 제외하며 원래 경험을 자동 덮어쓰지 않는다.
- 사용자 목표·누적 추가 지시는 절단하지 않고 각각 16 KiB 초과 시 단계 전환을 차단한다. M2의 해당 절단 경계를 대체한다.
- 기존 작업 JSON 선택 필드, 0600 atomic 저장/단일 작성자/실패 시 전송 차단을 유지한다. SQLite·서버 migration은 없다.
- 확인·반영·도움됨은 서로 다른 관측이다. 실제 학습/성장/대체 가치는 M4에서 확인하며 점수·의무 회고를 만들지 않는다.

## RUNTIME-007: M2 자동 맥락 전달과 검토 경계

- 적용: 2026-10-20 사용자 승인·구현. [M2 계약·검증](../m2-implementation.md).
- 단계 시작은 사람이 선택한다. 같은 작업의 목표·추가 지시·선택한 출력·현재 Git 발췌를 결정적으로 구성하고 정확한 요청문/출처 해시를 저장한 뒤 보낸다. 별도 요약 호출·전역 규칙 수정·과거 원문 DB 조회는 없다.
- 반대 제공자의 새 검토 세션을 만들고, 수정은 연결된 원래 구현 세션 ID로 재개한다. 결과 미확인/실패·코드 변경·미확인 Claude 검토는 수정 전환을 차단한다.
- Codex는 실제 readOnly/never 정책과 MCP 비활성 상태를 확인한다. Claude는 plan/제한 도구/MCP·hooks 제외와 프로젝트/Git 쓰기 차단을 함께 적용한다. Codex의 내장 macOS sandbox와 바깥 Seatbelt는 충돌하므로 겹치지 않는다.
- Claude 구현·수정은 M1 safe-mode를 해제해 기존 CLAUDE.md·skills·MCP·hooks를 원본 CLI에서 사용한다. 구독 인증용 세션 설정은 API/provider override를 차단한다. 관리 정책 충돌은 지원 성공으로 간주하지 않는다.
- 자동 Git 발췌는 흔한 인증/환경 파일 내용을 제외하지만 임의 비밀값의 완전한 제거를 보장하지 않는다. 지문은 Git 가시 상태이며 모든 파일 시스템 상태의 증명은 아니다.
- 원본 설정/토큰을 복제하거나 수정하지 않는다. M3 경험 재사용·병렬 실행·유료 배포 승인은 별도다.

## RUNTIME-006: M1 사용자 CLI 실행과 로컬 복구

- 적용: 2026-10-18 사용자 승인·구현. [M1 계약·실제 검증](../m1-implementation.md).
- 당시 Codex는 설치된 CLI app-server와 ChatGPT 계정 확인, Claude는 safe-mode 원본 CLI/SwiftTerm 터미널과 구독 auth status를 사용했다. 현재 Claude 설정은 RUNTIME-007을 따른다.
  API key/provider override 환경을 전달하지 않고 인증 미확인은 차단한다. 임의 OAuth/토큰 복제/과금 fallback은 없다.
- Task/Run UUID와 제공자 세션 ID를 분리하고 정확한 ID로만 재개한다. 새 Codex ID는 prompt 전 저장한다.
  앱 재시작은 실행을 자동 복원하지 않고 결과 미확인으로 표시한다.
- 원문 SQLite는 유지한다. 별도 0600 atomic 작업 JSON, 저장소 단일 작성자/프로젝트 잠금, OS realpath 기반 경로 식별을 추가했다.
- 종료 코드와 목표 완료를 구분한다. CLI 소유 그룹 종료 실패는 잠금을 유지하며 닫힌 연결/늦은 승인/불확실한 실행을 자동 재시도하지 않는다.
- 실행 전/현재 Git 변경과 제한된 새 파일 내용을 검토한다. 기존/외부 변경의 작성자를 추정하지 않는다.
- SwiftTerm 1.20.0만 터미널 표시용 의존성으로 추가하고 리소스/라이선스를 앱에 포함한다. SDK로 자체 Claude 인증 UI를 만들지 않는다.
- M0의 미확정 연결 선택 중 이 로컬 M1 경로를 구현한 것이다. 유료 배포 허용·공증·M2 맥락 전달·M3 경험 재사용 완료를 뜻하지 않는다.

## PRODUCT-004: 에이전트 작업 앱과 자동 맥락 관리

- 상태: 사용자 확정·문서 반영 (2026-10-18). 실행 통합 구현 완료를 뜻하지 않는다.
- 목표: Orca를 대체할 첫 범위를 Codex·Claude 순차 실행·결과 검토·수정·재개로 잡는다. 병렬 작업은 이후 확장한다.
- 사용자는 목표/결과에 집중하며 앱이 작업 상태·제공자별 세션·맥락 전달·관련 경험을 관리한다.
  경험 초안/판단 설명/다음 작업 반영으로 성장을 돕고 별도 회고 양식을 필수로 만들지 않는다.
- Task/Run/Workspace/ContextRecord/ExperienceDraft를 분리한다. MVP는 공간별 실행 하나이며 M5에서 worktree로 확장한다.
- 기존 원문·anchor·검색을 유지한다. 로컬 상태는 포인터에서 실행 기록/경험 초안으로 확장하되 DB migration은 후속이다.
  Ploc 동기화는 첫 MVP의 선행 조건이 아니며 서버 저장 후 정본·계정별 연결·인증/재시도 계약은 유지한다.
- 과거의 실행 제외·D1c/D2 우선 순서를 대체한다. 제품 범위는 [product](../product.md), 구현 순서는 [plan](../plan.md).

## RUNTIME-005: M0의 기술 관찰과 배포 인증 분리

- 상태: 조사/합성 실기 결과 기록 (2026-10-18), 배포 연결 방식 미확정.
- 설치 CLI의 기존 구독으로 두 제공자의 합성 응답·새 세션 재개·승인 거절/허용·생성 중 중단 후 재개를 확인했다.
  인증/계정 변경·API key 발급·CLI 업그레이드·개인 원문 입력·제품 runtime 구현은 하지 않았다.
- Codex는 app-server JSON-RPC, Claude는 사용자 CLI 실행과 양방향 스트림의 설치 버전 실험이다.
  Claude 내부 wire를 그대로 안정된 배포 API로 채택하지 않는다. native helper/정식 SDK/터미널 연결 선택은 M1 전 검증한다.
- 로컬 CLI의 구독 실행 성공을 제3자 제품의 구독 로그인 제공 허용으로 해석하지 않는다.
  유료/호스팅 Codex 인증과 Claude 제3자 구독 인증 조건은 [M0 근거·미확정 항목](../m0-runtime-validation.md)을 따른다.
- 후속 Orca 고정 소스/제공자 공식 문서 대조: 원본 CLI·기본 계정·제공자 자체 로그인을 M1 권장 경로로 기록했다.
  Claude 원본 CLI 호스팅은 명시적 조건이 있으나 SDK 자체 채팅의 구독 허용과 동일시하지 않는다.
  Codex 기존 app-server 인증은 유료 배포 근거가 아니며 Sign in with ChatGPT 경로를 별도 확인한다.
  이 조사로 앱의 공개 소스 전환·무료/유료 배포·새 OAuth client 등록을 결정한 것은 아니다.
- 종료 코드 0, 모델 최종 응답 success, 도구 승인, 실제 동작 성공, 사용자 목표 완료를 구분한다.
  중단 경합/응답 유실은 재실행으로 복구하지 않고 먼저 상태 확인한다.

## CTX-001: 공유 가능한 맥락의 단일 정본

- 상태: 적용 (2026-09-29)
- 선택: 로컬 ctx-kit `28b49d7`, CLI 1.1.0의 ctx.sh를 `scripts/ctx.sh`에 복사한다. D1a 커밋의 whitespace 검사를 위해 빈 문서 템플릿 4행의 끝 공백만 제거했다.
- 공통 규칙은 `docs/context/AGENT_RULES.md`. Codex·Claude·Antigravity·Cursor는 상대 심볼릭 링크로 공유한다.
- 프로젝트 맥락 4개 Markdown은 Git 추적 가능한 공유 문서로 둔다. 복제 후 링크가 깨지지 않도록 규칙 정본도 함께 관리한다.
- 생성 bundle·작업 로그·archive는 Git에서 제외한다. 개인 기록은 이 공유 문서에 넣지 않는다.
- `git_sync.enabled=false`, `auto_log=false`, `init --no-hook --no-backfill`. 사용자 승인 없는 커밋을 막는다.
- 대안: 전체 private context 디렉터리를 ignore하면 팀/새 checkout에서 규칙 정본이 빠진다. 이 프로젝트는 공유 규칙과 로컬 파생 기록을 분리한다.

## 기존 제품 결정의 참조

아래는 기존 결정의 출처다. PRODUCT-004가 바꾼 제품 범위·우선순위는 현재 제품/로드맵을 따르고,
기존 원문 보존·근거·Ploc 인증/재시도 계약은 유지한다.

- SwiftUI + 시스템 SQLite, Python 검증 도구: [README](../../README.md), [P2 실험](../p2-macos-experiment.md).
- 개인 원문 로컬 보존, 불변 근거, 부분 수집 표시: [architecture](../architecture.md).
- Ploc 기억 정본 + 데스크톱 로컬 원문/북마크 연결: [회고·검색 설계 §2](../ux-memory-design.md#2-역할-분담-이-mac과-ploc).
- D1a 로컬 우선, D3/D4 인증·재시도 계약 후 착수: [plan](../plan.md).

경험 재사용의 제품 목표는 PRODUCT-004로 확정했다. 경험 검색 알고리즘과 문항 적합성 평가 방식은 아직 제안이다.

## LOCAL-002: 검증된 활성 원문과 파생 검색 색인

- 적용: 2026-10-07 D1a. 기존 원문 BLOB·snapshot ID는 보존하며 로컬 DB v1→v2를 transaction으로 migration한다.
- 동일/append/과거/분기/불완전 입력을 구분한다. 검증된 단일 계열만 자동 활성화하고 모호한 경우 명시 선택한다.
- NFC 파생 텍스트와 선택 가능한 FTS5/trigram을 사용한다. 2음절·특수문자는 같은 의미의 부분 일치로 보완한다.
- 새 색인 세대는 완성 후 공개한다. 실패·취소·동시 작성은 기존 세대를 보존하고 다음 재시도를 허용한다.
- 검색 범위는 추출 텍스트다. 해시·JSON Pointer·UTF-8 범위로 원문을 검증하며 발췌가 불확실하면 전체 레코드로 fallback한다.
- 자세한 지원 범위와 성능 관측은 [실제 결과](../p2-macos-experiment.md#d1a-추가-검증-2026-10-07). 개인 원문과 Ploc 전송은 추가하지 않는다.

## LOCAL-003: Claude Code 단일 파일의 실험 지원

- 적용: 2026-10-07 D1b. 기존 Codex 원문·snapshot ID·anchor ID·로컬 스키마 v2는 보존한다.
- 새 summary sourceKind가 없는 기존 자료는 Codex다. Claude key는 `claude-code:` namespace로 UUID 충돌을 막는다.
- 알려진 메시지 envelope가 있어야 Claude 파일로 가져온다. 요청/응답의 text만 검색하고 tool-only·분기/메타/팀 맥락은 원문으로 보존한다.
- parent 연결·분기·compaction·시간 오류·미지원 범위를 명시한다. timestamp만 잘못되면 본문은 보존하고 시간을 nil로 둔다.
- 항상 실험 형식·선택 파일 범위·완료 미확인을 표시한다. 별도 subagent·계정 조회·SDK/LLM/네트워크는 추가하지 않는다.
- [수집 계약·검증 결과](../claude-source-contract.md). 실제 Claude 버전별 원본 UI 대조는 남아 있다.
