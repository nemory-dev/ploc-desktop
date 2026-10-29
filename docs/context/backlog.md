# Backlog — ploc-desktop

- 2026-10-30 최신 후속: [REMOTE-030](decisions.md#remote-030-checkpoint-commit과-연결된-물리-android-g6-재개)에 따라 현재 누적 작업을 로컬 커밋하고 연결된 물리 Android1대에서 G6를 재개한다. 이전 실기 보류는 이번 범위에서 해제됐다. 합성 작업만 사용하며 실제 모델/개인 프로젝트·push/PR/배포·폰 전역 설정/다른 앱 데이터는 건드리지 않는다. 상세 인계는 MASTER_PLAN의 최신 Next Actions를 따른다.


- 2026-10-30 최신: [새 연결 작업 공간 구현](../m7-mobile-workspace-implementation.md)·[REMOTE-029](decisions.md#remote-029-새-연결-작업-공간과-android-영속-접수-조회). 새 workspace/Codex 단일 owner·기기별 ACL·Android 영속 pending을 구현했다. G0~G5 실제 검증을 마쳐 정본에 기록했고, **G6/native Mac·폰/Keystore/실LAN·실제 CLI는 보류**다. 이전50개 미실행/영속 pending·일반 앱 연결 미구현 문구는 그 시점의 이력이다.
- 남은 제품 경계: 여러 workspace/paging·모바일 start/후속 대화·Claude raw PTY·자동 identity 갱신/보관된 이전 키 정리·LTE/relay/푸시·잠자기/앱 종료 후 실행·AAB/계정/개인정보/배포 인증. 누적64run/224start admission/256hard limit는 명시 지원 상한이며 자동 pruning으로 숨기지 않는다.


2026-10-29 구현 재개: [Phase0 고정 계약](../m7-mobile-workspace-phase0-contract.md)을 작성했다. receipt scheme/tuple·17code/acceptance·typed body 이전 admission·224/32 quota·C FD5/native manifest를 고정했다. Swift 계약8/JVM3 실제 통과, root macOS14 대상 및 standalone compile 성공. runtime/pairing/Android worker3개 배정 후 Mac owner/UI·합성 G1~G5를 이어 진행한다. 아직 G1~G5 완료가 아니며 G6/실모델/개인프로젝트/서비스/배포/Git 보류를 유지한다.

- 2026-10-29 **Claude 재검토 READY·새 세션 병렬 구현 인계**: [REMOTE-028](decisions.md#remote-028-claude-계획-검토-후-새-세션-병렬-구현). [최초 검토](../m7-mobile-workspace-claude-review.md)의 P1 4건/P2를 [계획 §14](../m7-mobile-workspace-implementation-plan.md#14-claude-검토-보완과-병렬-구현-계약)에 반영하고 실제 Claude CLI 재검토에서 시작 차단 없음(READY)을 받았다. 새 owner는 §14.5의5개 조건을 Phase0에서 고정·시험한 뒤 runtime/pairing/Android 독립 병렬→Mac UI/통합 순서로 구현한다.50개 구현 항목은 아직 미실행이다. 실기·제품의 실제 모델 실행·배포와 기존 보류는 유지한다.

- 2026-10-29 **다음 개발 단위의 계획 작성만 진행**: [REMOTE-027](decisions.md#remote-027-android-실기-보류-중-다음-개발-단위-계획)·[상세 계획](../m7-mobile-workspace-implementation-plan.md). 새 연결 작업 공간/Codex 단일 실행·Mac owner·기기별 조회/응답/중단 권한·Android 접수 조회 복구를10개 순차task와 G0~G6로 분리했다. 기존 기록 전체 이전·모바일 새 작업/재개·Claude 입력·기록paging·LTE/푸시/배포는 후속이다. Android 연결 실기와 실제 모델/개인 프로젝트·외부 비용/서비스·Git 보류를 유지하며 새 제품 구현/시험을 수행한 결과는 아니다.

- 2026-10-29 **Android 출시 준비 검토 결과·미확정 제안**: [코드/기존 APK/공식 근거](../../mobile/android/IMPLEMENTATION.md#마켓-출시-준비-검토--2026-10-29). 최우선은 합성 전용 host와 일반 Mac 실제 작업의 정본/공유 권한 통합이다. 같은 LAN 단일 작업 조회·지원 승인/질문/중단부터 시작하고, 최소 접수 메타데이터의 프로세스 종료 복구·IP/인증서 만료·기록 증가·release/AAB/서명·Mac 설치·개인정보/심사 접근을 준비하는 순서를 권고했다. LTE/푸시/계정/결제/서비스 등록은 첫 출시안의 필수가 아니다. 범위/계정 유형·개설일/국가/과금은 미확정이며 제품 구현·모델/개인 프로젝트·폰 실기/서명·계정/외부 서비스/Git 보류를 유지한다.

- 2026-10-29 **Android 마켓 출시 목표·직전 QR 추가 실기 보류**: [REMOTE-026](decisions.md#remote-026-qr-추가-실기-보류와-android-마켓-출시-목표). 현재 질문은 추가 작업과 우선순위 검토다. 제품의 실제 작업 연결/복구·배포 준비·Google Play의 공식 요건을 검토하되 새 구현/서명 키/계정/외부 요금/게시를 실행하지 않는다. 직전 남은 실제 폰 QR 속도·초점 비교는 사용자 재개 전까지 보류하며 출시 전 확인 면제로 해석하지 않는다. 아래 ‘다음 실기’는 보류 전 제안이다.

- 2026-10-29 **Android 작업 UX 구현·합성 검증 완료**: [REMOTE-025](decisions.md#remote-025-작업-목록상세와-전경-조회qr-단계-ux)·[실제 결과](../../mobile/android/IMPLEMENTATION.md#모바일-ux-상세-설계구현합성-검증--2026-10-29). 다음은 사용자 직접 조작의 실제 폰 카메라/같은 Wi-Fi 구간 시간과 AUTO/CONTINUOUS10회씩 비교, 권한/취소·만료/회전·TalkBack 음성 순서다. JVM37+12·UI3×3조건·TLS/Keystore E2E2/효과1·Swift11은 이번 합성 결과이며 폰 속도 개선 근거로 쓰지 않는다. 기존 폰 화면 읽기 거부·모델/개인 프로젝트·영속 outbox/relay/서비스/비용/Git 보류를 유지한다. 아래 상세 설계/구현 예정은 당시 이력이다.

- 2026-10-29 **추가 UX 검토 뒤 새 세션 상세 설계·구현**을 사용자가 요청했다. [2차 검토·인계](../../mobile/android/UI_UX_REVIEW.md)에서 HAPI/Happy 공개 화면·Claude 복구·Android 탐색 지침을 확인해 작업 목록 기반+이어서 보기/상단 연결 관리/상태별 주 행동을 추천했다. 다음은 같은 checkout의 새 채팅에서 상세 state/이동/오류/취소/계측/검증을 닫고 Compose·읽기 갱신·스캔 개선을 구현하는 것이다. 아직 제품 소스 변경/개선 후 비교는 없다. 이전 [합성 기준값](../../mobile/android/UI_UX_DESIGN.md)은 실제 폰 카메라·Wi-Fi 수치와 구분하고 휴대폰 화면 읽기 거부·모델/개인 프로젝트·서비스/비용/Git 보류를 유지한다.

- 2026-10-28 **SM-S908N 실기와 Mac 기기 창 직접 조작을 마쳤다.** QR 표시 격자 결함을 수정하고 실제 카메라/LAN·합성 작업1회·단절 조회·회수 뒤 차단을 확인했다. [실제 결과와 미검증 항목](../../mobile/android/IMPLEMENTATION.md#실제-휴대폰mac-창-검증-완료--2026-10-28)을 따른다. 추가 실기는 권한 거부/취소·만료 QR·실제 휴대폰의 호스트 재시작 복구·다른 기기/배율이다. 일반 앱/프로젝트 권한 통합·영속 모바일 outbox와 LTE/relay/푸시는 별도 범위다. 아래 10-26의 실기 미완료는 당시 이력이다.

- 2026-10-26 **LAN QR·기기 인증/실제 합성 연결은 구현·검증했다.** [REMOTE-023](decisions.md#remote-023-동일-네트워크-qr기기-키와-합성-원격-연결)·[실제 결과](../../mobile/android/IMPLEMENTATION.md)를 따른다. 다음은 실제 휴대폰 카메라/Wi-Fi와 잠금 해제 후 Mac 창 시각/기기 조작, 일반 앱·프로젝트 권한 통합, 영속 모바일 outbox다. LTE relay/E2EE/운영비·푸시·잠자기와 서비스 등록은 별도 경계다. 기존 Mac 앱/개인 저장소는 전환하지 않았으며 아래 페어링/R2·R3 전부 미구현 문구는 당시 이력이다.

- 최신은 [client·paging/status·전체 호환 archive](../m7-a3-client-validation.md)와 REMOTE-022다. 숨김 단일/병렬 UI mutation·원래 오류 ID/receipt 조회·로컬 등록·작은 scope/status·실제 엔진 Quit drain을 구현/검증했다. **다음은 Mac 잠금 해제 후 native gate, 자동 두 lane 시작의 revision 경합 UX, 큰 기록의 선택 조회/성능**이다. 전체 archive는 합성 검증이며 일반 앱/개인 저장소·모드 전환 UI/legacy writer 활성화는 보류한다. 아래 client/paging/archive 미구현 문구는 당시 이력이다.

- 최신은 [고수준 명령/XPC facade](../m7-a3-wire-validation.md)다. schema 6의 같은 command ID/task/run binding·operation receipt·병렬 durable intent/확인·재시도 시 재적용 0을 구현했다. 다음은 **큰 projection의 paging/summary → 일반 UI/client 연결 → 전체 rollback/native gate**다. 1 MiB를 넘는 projection은 현재 명시 실패한다. 현재 PID의 이전 프로세스 안내는 모델 회귀로 수정했고 native 삭제 dialog/전체 화면은 남는다. 개인 저장소는 legacy를 유지하며 아래 wire 미구현/schema 5 상태는 당시 이력이다.

- 최신은 [출력 첫 gate](../m7-a3-output-validation.md)다. 별도 schema 5·purge/tombstone/read lease·64 MiB/1 GiB/16 MiB 예산/receipt reserve·알려진 사본/cache 삭제·quota 뒤 명시 복구를 구현했다. 다음은 고수준 single/parallel wire payload/XPC facade → 일반 UI/전체 rollback gate다. native 삭제 dialog의 실제 조작과 현재 active PID의 이전 프로세스 안내 회귀도 일반 활성화 전에 확인한다. 전체 CLI/UI/모바일 부하·모든 디스크 고장·초과 크기 기존 저장소의 일반 이전은 완료로 확대하지 않는다. 아래 ‘출력 미구현’은 당시 이력이다.

- 최신은 [A3 병렬 정본·숨김 합성 UI](../m7-a3-parallel-validation.md)다. group/lane/integration 공통 host·schema 4 manifest/revision/event, 전체 multi-store 불변 import/정렬 lock·호환 archive·이전 검토 읽기·apply 뒤 오류의 새 공간 복구를 구현했다. 일반 모드/개인 저장소는 유지한다. 다음은 출력 purge/tombstone/읽기 lease·총 1 GiB/control reserve·부하 지연, 이어 고수준 wire/XPC facade와 일반 UI/rollback gate다. native에서 현재 active PID에도 이전 프로세스 안내가 붙는 UX를 관찰했으며 일반 활성화 전 별도 회귀가 필요하다. 아래 단일 이후 병렬 미이전 문구는 당시 이력이다.

## M7 원격 작업의 다음 검증과 열린 선택

- 최신은 [A3 첫 단위: 단일 작업 합성 UI](../m7-a3-workspace-validation.md)다. RuntimeWorkspaceEngine/별도 schema 3·불변 단일 tasks.json import/hash/lock/호환 export·화면 projection·명시 Quit/drain을 구현했다. 준비 대기 중 원본 변경/이전 터미널 callback/승인 대기 로그 누락을 재현해 보완했다. **다음은 G4b 병렬 manifest·lane/integration 정본·multi-store 전체 import/rollback, 고수준 wire/XPC façade와 출력 purge/총 예산**이다. 현재 숨김 모드의 병렬 화면을 차단하며 일반 모드/개인 저장소는 유지한다. 아래 Claude 이후/A3 전체 미전환은 당시 이력이다.

- 최신 실제 구현은 [Claude engine-owned PTY/terminal projection](../m7-a2-claude-validation.md)다. 정확 session/cursor·auth/review sandbox·입력 단독 lease/sequence/연결 회수·실제 nonblocking syscall·raw/resize event·replay 효과 차단·UNKNOWN/수거·저장/재진입 경합을 검증했다. 일반 앱/개인 DB/JSON은 미전환이다. 다음은 **A3 실행/저장/승인 정본·새 화면 projection 연결·legacy import/hash manifest/단일 writer/rollback·출력 purge/전체 예산**이다. Claude snapshot 응답은 4096 byte 미리보기이므로 A3가 전체 응답으로 취급하지 말고 보존한 정확 원문/cursor로 이어 읽어야 한다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--claude-pty-이후-a3-앱저장-정본-2026-10-25)를 따른다. 아래 Codex 이후/Claude 미이전 문구는 당시 이력이다.

- 최신 실제 구현은 [A2 Codex headless provider](../m7-a2-codex-validation.md)다. actual stdio/queue/승인 최종 검사를 같은 actor로 통합했고 durable session 저장·정확 interrupt·provider item 근거 observed·text live event를 연결했다. 다음은 Claude engine-owned PTY/live bytes·lease/replay/resize → A3 실행/저장/승인 정본·UI projection·legacy import/hash manifest/rollback이다. assistant reset/item metadata·출력 purge/전체 예산도 남아 있다. 앱/개인 DB/JSON은 아직 전환하지 않았다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--codex-provider-이후-claude-ptya3-2026-10-25)를 따른다. 공유 DTO 변경 뒤 root/iOS 회귀를 모두 통과했다. 아래 문구는 각 당시 이력이다.

- 2026-10-25 후속 요청으로 A2/A3 CLI 어댑터·승인·앱 UI 이전 구현을 재개한다. 실제 모델 없이 합성 검증한다. Android·Kotlin 우선을 유지하며, 공통 계약/담당 디렉터리를 정해 독립 가능한 iOS 개발은 subagent 병렬 실행을 허용했다. [REMOTE-014](decisions.md#remote-014-cli승인ui-이전-재개와-선택적-ios-병렬-개발)와 MASTER_PLAN 최신 인계를 따른다. 이번 요청의 새 소스 구현/검증은 아직 없으며 이전 A1 결과를 재사용해 완료를 주장하지 않는다.

- 2026-10-25 사용자는 **인증서 없이 앱을 켜둔 상태에서 모바일 연결**하도록 계획 변경과 구현을 승인했다. 향후 별도 서비스로 이전할 수 있는 공통 엔진 경계는 유지한다. [REMOTE-013](decisions.md#remote-013-인증서-없는-앱-내부-실행과-향후-서비스-분리)·[최신 인계](MASTER_PLAN.md#새-채팅-인계--인증서-없는-앱-내부-실행과-모바일-연결-2026-10-25)를 우선한다. 앱 내부 경로에 기존 서비스 G0.5 gate를 적용해 구현을 다시 막지 않는다. 모바일/중계 스택·운영 선택과 서비스 전용 서명/실기는 후속 경계로 분리한다. A1 공통 명령/저장/합성 실행 수명 엔진을 구현했고 [새 검증](../m7-a1-inprocess-validation.md)을 진행했다. 다음은 A2 어댑터/승인/live 출력 → A3 앱 전환이다. 기존 앱/개인 데이터·모바일 연결은 아직 전환/구현하지 않았다. 모바일은 Android·Kotlin 우선으로 확정했다.
- 2026-10-24 P2 재검토에서 새 checkout의 lock/preflight 진입 실패·체크포인트 전 교체 디렉터리 삭제 2건을 재현하고 기존 P2 범위에서 고정 회귀/최소 수정했다. Python 전체 118개 통과/2개 skip(120개 실행), Swift bootstrap/익명 drain 집중 19개 통과. [최신 결과·모바일 단계](../m7-r1-g05-validation.md). R2 중계/페어링·R3 모바일 UI는 미구현이며 다음 실제 의존 단계의 인증서 준비/등록·G1 보류는 유지한다. 아래 전체 Swift/release는 과거 결과다.
- 2026-10-24 남은 P2 F3~F7은 새 채팅에서 실패 회귀 → 수정 → 전체 검증을 마쳤다. cleanup 단계 오류/취소·현재 helper ACK·손상/atomic evidence·부분 파일 제거 재시도·응답 schema를 보완했다. Python 114개 통과/2개 skip(116개 실행), Swift 250개 통과/2개 skip(252개 집계). [최신 G0.5 결과·한계](../m7-r1-g05-validation.md).
- 다음은 사용자 재개 이후의 실제 named LaunchAgent 등록/재등록·양방향 인증·drain ACK/해제다. 이번 mock/익명 XPC 성공으로 live gate를 닫지 않는다. PID 재사용의 보수적 잔존 차단, 저장 불가/소유권 불확실 시 수동 점검, 동시 외부 파일 변경/전원 장애는 성공으로 보장한 범위가 아니다. 실제 등록·인증서 준비·G1은 계속 보류한다.
- 2026-10-24 사용자가 인증서 준비를 명시적으로 보류했다. G0.5 실제 등록/재등록·drain ACK 검증은 재개 요청 전까지 진행하지 않는다. 현재 수정·검증 결과를 보존하며 G1도 계속 보류한다.
- 추가 요청의 병렬 작업 완료: [최종 전체 회귀](../m7-r1-g05-offline-regression.md)는 Swift 247개 통과/2개 skip·Python 73개 통과/2개 skip·실패 0이다. [무등록 감사](../m7-r1-g05-offline-audit.md)는 모의 관찰 50건과 P1 2건/P2 5건을 기록했다. controller timeout 수거·등록 응답 오류 시 cleanup 누락을 우선 고정 회귀/최소 수정 후보로 두고, 이후 익명 drain 시험 seam을 검토한다. 실제 등록·G1과 구분하며, 당시에는 보완 코드를 수정하지 않았으며 이후 P1/P2 구현 상태는 위 최신 기록을 따른다.

- 2026-10-24 후속: Apple 발급 identity 사전 검사·명시 rg 경로/실패 처리·drain ACK 단언을 수정했다. rg 로컬 탐색은 확인했지만 유효 identity 0개로 실제 등록을 시작하지 않았다. 사용자가 Apple Development identity를 준비하면 동일 label/번들의 전체 실기와 정리 후 재등록을 확인한다. [최신 결과·재개 명령](../m7-r1-g05-validation.md). G0.5 gate와 실제 ACK는 여전히 미통과다.

- 최신 실행: 2026-10-22 [G0.5 전용 합성 시험](../m7-r1-g05-validation.md) 2회와 해제를 마쳤다. 전체 gate는 미통과다. ad-hoc helper 재등록의 OS Launch Constraint Violation, 수정된 drain ACK 미검증, 서비스 PATH의 rg 부재를 해소하기 전 G1 이후를 보류한다. 계정/보안 설정·BTM reset·새 label 우회는 하지 않는다.
- 방향과 선행 순서는 [REMOTE-012](decisions.md#remote-012-모바일-원격-작업-방향과-선행-기술-검증)로 확정했다.
  [설계](../remote-access-design.md)와 [R0 계획](../remote-access-validation-plan.md)을 반영했고 사용자 요청으로 R0 1차 핵심 실기를 마쳤다. [현재 관측](../m7-r0-validation-results.md)을 따르며 원격 제품 구현은 미착수다.
- R0 1차: 기존 Orca transport에서 두 CLI의 잠금 후 새 프로세스/세션·실제 거절/1회 허용·정확한 재개·출력 재접속을 각각 1회 확인했다. 원본 승인 ID 재사용을 관찰해 연결 세대 결합을 설계에 명시했다.
- R0 후속: 무모델 일회용 guard 13개·고정 버전 잠금 전 대조군 각 1턴·Orca 소스/테스트 대조를 마쳤다. 사용자 피드백으로 재잠금 반복은 시작하지 않았다. 실제 제공자/모바일/제품 방어와 crash 후 저장 경계는 미검증이며 Orca Codex 메뉴와 native 승인/재개, 모바일 버전·relay/Tailscale 실제 경로는 남아 있다.
- 추가 잠금은 기존 1차 실기와 코드/합성 분석으로 해소할 수 없는 환경 차이에 한정한다. Orca 소스의 현재 세대 확인·claim·receipt·UNKNOWN·attach 분리를 R1 설계에 참고하되, 1.4.214 소스와 1.4.224 설치 앱 및 Ploc 구현을 동일시하지 않는다.
  기존 세션 유지·화면 보호기·최소화만으로 잠금 중 cold start 성공을 판정하지 않는다.
- R0 후속: Claude headless PTY의 승인/출력/세션 관측, 자연 발생 인증 갱신·Keychain/TCC·MCP/hooks 조건과
  정식 서비스의 서명/부모 프로세스 변경 영향을 분리한다. Orca만 성공하면 원인 비교 후 R1 범위를 다시 정한다.
- R1: 설계·[Claude 1차 검토/반영](../m7-r1-claude-review.md) 뒤 [G0 무모델 기반](../m7-r1-g0-validation.md)을 구현하고 사용자 승인으로 G0.5 시험까지 수행했다. 같은 사용자 peer·기대 UID 불일치 거절은 확인했으나 다른 OS 사용자·requiresApproval·TCC/실제 인증은 미검증이다. [실행 계획](../m7-r1-implementation-plan.md)의 G1 이후 저장/승인·GO 뒤 서비스 crash의 고아 프로세스·legacy writer 감지/rollback·민감 원문 purge/backup·출력 budget·client 없는 terminal 질의·Claude raw 키의 의미적 승인 한계는 미구현 후속이다.
- R2: 암호화 프로토콜/구현·기기 키 보관·회수/유실/재설치·중계 공급자/리전·메타데이터·암호문 보존·APNs/FCM·운영 예산을 결정한다.
- R3: **Android·Kotlin 우선**(2026-10-25 사용자 선택). UI 프레임워크, diff/검토 피드백/PTY fallback과 양방향 인계의 실제 조작 부담을 검증한다.
- R4: LTE↔Wi-Fi·모바일 백그라운드·동시 승인·늦은 응답·디스크/한도/인증/중계 장애, 비용/지연과 배포 인증을 확인한다.
  덮개 닫힘·로그아웃·재부팅 후 첫 로그인 전·원격 GUI 조작은 첫 원격 버전 지원과 분리한다.

## 현재 우선 — 실행 중심 MVP

- M6-A와 U1/U2 후속을 구현했다. 사용자가 화면 검증 보류를 해제해 합성 임시 저장소에서 이전 검토 응답/변경 열람·PID 차단/불일치/종료 후 재확인을 확인했다. 전체 M5 실제 구독·1280×800·사람 사용 검증은 남아 있다. [M6-A 검증/제한](../m6a-implementation.md).
- U2 남은 경계: 새 기록은 커널 프로세스 시작 시각을 비교하고 EPERM/식별 실패는 차단한다. 시작 정보 없는 기존 JSON은 살아 있는 PID의 재사용 여부를 확정할 수 없어 보수적으로 차단한다. 자동 kill·PID 삭제·무근거 강제 해제는 하지 않으며, 실제 재부팅/PID 재사용·다른 사용자 권한 환경의 검증과 레거시 복구 UX는 후속이다.
- M6-B는 현재 UI 사용자 관찰과 다섯 상태의 저충실도 화면 조작 후 범위를 정한다. 공통 프로젝트/작업 탐색, 파일별 diff/피드백, 경험 요약 배치를 검토하되 데이터 통합/자동 공유/알림을 한 번에 구현하지 않는다.
- M0: Orca 원본 CLI/기존 로그인 실행을 공개 소스와 대조했다. Claude 원본 CLI 호스팅은 명시된 조건에 맞춰 설계 가능하며 SDK 자체 채팅은 별도 확인한다. Codex 유료/호스팅 인증과 앱 배포 형태는 미확정이다. [근거와 판정](../m0-runtime-validation.md#2-공식-지원과-배포-경계).
- M1 로컬 CLI 실행·검토는 구현했다. 후속은 다양한 CLI 버전/설치 위치, 인증 만료·한도·네트워크 단절·승인 종류 확대와 배포 서명/공증이다.
  분리 실행 서비스 중단 범위를 실제 사용에서 검증한다. M1 safe-mode 제한은 M2 구현·수정 단계에서 해제했다. [M1 결과](../m1-implementation.md).
- Claude 선택 통합 테스트의 새 폴더 신뢰 키 입력은 반복 실행에서 timeout이 발생한다. 앱의 직접 승인·재개·중단 후 출력 보존은 확인했다.
  원본 CLI의 입력 준비/터미널 모드와 테스트 호스트를 분리해 자동 검증 안정성을 확보한다. 앱에서 신뢰를 자동 승인하지 않는다.
- M2 구현 후속: 관리 설정 충돌·사용자별 MCP/skills·CLI 버전 호환성과 sandbox-exec 지원 범위. Git 무시 파일/서브모듈 내부 변경은 현재 지문의 완전한 범위가 아니며 추가 감지 정책을 검토한다. [M2 결과](../m2-implementation.md).
- M3 구현 후속: 한국어 조사/다른 표현의 검색 누락·유사 판단 중복·현재 코드/조건 대조 품질·Claude 기록 위치/형식 미지원 fallback·64 MiB 저장 한도 운영. [구현/제한](../m3-implementation.md).
- M4 1차 작은 코드 작업과 UI 개선은 [관찰 결과](../m4-validation.md)를 따른다. 후속은 타인 2~3명/1주 사용의 초안 확인·폐기 부담, 자발적 재방문, 실제 요청/판단 변화, 추가 사용량, 기존 CLI로 돌아간 이유다. 자동화 클릭/저장 수를 성장 성과로 해석하지 않는다.
- M4에서 단어가 겹치지만 적용 조건이 다른 JSON→스트리밍 후보가 제안됐다. 조건 표시/제외와 모델 대조로 다루지만 자동 적합성 판정이 아니다. 조건 불일치 후보 노출률과 사람의 제외 부담을 측정한 뒤 검색을 개선한다.
- Claude 네이티브 화면 안 추가 대화의 사용자 제약은 앱의 구조화된 누적 지시와 같지 않다. 실제 사용자 메시지의 실행 범위/출처를 보존해 다음 제공자로 전달하는 계약을 후속 검증한다. 영문 경험 초안과 반복 승인 부담도 사람 사용에서 확인한다.
- 초기 가치 실험: 재설명/복사 감소, 중단 후 중복 실행, 잘못된 경험 반영, 추가 지연/사용량, 기존 도구로 돌아간 이유.
- M5 worktree 병렬/불변 patch 통합/충돌·중단 복구를 구현했다. Mac 잠금 해제 후 실제 구독 두 lane과 탭 전환·입력 대상·통합 검토의 네이티브 검증이 남아 있다. [M5 계약](../m5-implementation.md).
- M5 후속: 작업 공간 간 경험을 안전하게 재사용하는 프로젝트 정체성/명시적 승격, 통합 검토 후 수정 작업 연결, 공간 보관/삭제 UX, 대규모 저장소/일반 Git filter·submodule 지원. 현재는 자동 경험 공유/원본 반영/삭제를 하지 않는다.
- 자동 반복 리뷰·대시보드·능력 점수·전역 규칙 자동 수정은 MVP에 넣지 않는다.

## 보존할 경험 회상 진단과 후속 제안

- 경험 회상 평가셋: 같은 의도의 여러 문장, 여러 프로젝트, 결과 미확인, 서로 다른 사건의 잘못된 병합, 과거 사건의 stale 처리.
- Ploc: 넓은 경험 질의를 ERROR/PROGRESS 단일 유형으로 제한하는 경로, 긴 질의 앞 5토큰, 최신순 keyword rank, cross-project 출처 투영을 검토한다.
- 경험 근거 묶음: 목표·제약·예상 밖 문제·실패한 시도·전환 이유·결과·본인 기여별 원문 연결. 서비스 구현/DB 변경은 별도 범위다.
- Desktop: 검색 → 연속 원문 확인 → 구간 선택/북마크 → 여러 기록을 한 사건 후보로 묶기 → 빠진 근거 표시 → 검토한 항목만 내보내기.
- 단순 문제해결 경험과 끈기/재시도 경험을 분리해 비교하고, 개인 문항의 선택/제외 피드백을 전역 적합성으로 오해하지 않는다.

## 열린 질문

- 실제 실패 당시 호출의 project scope·query·limit·includeStale는 무엇이었나?
- 좋은 정답이 원문에만 있었나, Ploc asset으로 추출됐나, 검색 후 잘렸나?
- 기존 D2 질문 빈도보다 작업 중 맥락/경험 재사용을 우선하기로 2026-10-18 확정했다. 구체 검색 알고리즘과 문항 적합성은 미확정이다.
- M3는 기존 응답의 후보/사용자 확인과 같은 프로젝트 단어 일치 검색을 연결했다. 추가 요약 호출/새 모델/벡터 검색은 실제 누락·품질·지연·비용 근거로 별도 결정한다.

상세 근거·대안·평가 기준: [경험 회상 분석](../experience-recall-analysis.md).

## D1a 이후의 로컬 개선

- D1b 단일 파일의 실험 어댑터·자동 검증 완료. D1c 폴더 가져오기·batch 취소/재시도·대표 크기는 수집 부담에 따라 후속 진행한다.
- Mac 잠금 해제 후 Claude 합성 native UI, 실제 버전별 원본 UI·분리 subagent coverage를 확인한다.
- 현재 추출 텍스트 검색의 명령 출력 포함 여부·고급 필터·대화 제목·Markdown 표시를 사용 가치에 따라 검토한다.
- 합성 2.3MB 성능은 측정했으나 64MiB 한도와 실제 대규모 기록의 메모리/지연 검증은 남아 있다.
- 실제 원본 UI 대조·경험 묶음/북마크·Ploc 계약·회고 분석은 구현 완료로 간주하지 않는다.
