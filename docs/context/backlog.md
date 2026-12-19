# Backlog — ploc-desktop

## Desktop 앱 셸 통일 S1 · 남은 검증 (2026-12-16)

- [실측](../desktop-shell-design.md#s1-실측-2026-12-16)에서 일반 실행 1320pt 기록 펼치기 직후 550ms에 탐색 행이 없었다. 1.1초 재측정은 통과했다. 최종 릴리스에서 수동 조절한 폭 유지와 전환 순간 깜빡임을 확인해 A안 필요성을 판단한다. 임시 측정 앱 안에서 호출한 `NSApp.terminate`가 대기해 시험 프로세스를 별도 종료했다. 일반 앱의 종료 정책은 변경하지 않았다.
- 토글·폭 보정 전 `swift test` 1,274개에서 163개 실패(441 issues, 919.888초). 타임아웃과 Workflow notReady 등을 포함해 원인은 미확정이다. 토글 보정 뒤 `swift test --no-parallel --filter PlocDesktopTests` 266개 중 경험 복귀·재개·기록 검색은 통과했고 병렬 2개가 실패했다. 최종 폭 보정 후에도 `swift test --no-parallel --filter 'parallelWorkspaceFailureInOneLaneDoesNotStopSibling|parallelRestoredChildrenCannotFallbackToInstalledCLIs'`에서 같은 3개 이슈를 재현했다.
- 두 시험은 뷰를 생성하지 않는다. [병렬 시험](../../tests/PlocDesktopTests/ParallelWorkspaceTests.swift#L106)에서 없는 CLI의 실행 상태가 기대한 failed 대신 nil이고, 복원한 두 자식의 오류에 “테스트”가 없다(L510). CLI 사전 검사와 병렬 기대값을 별도로 대조한다. S1에서는 모델이나 기대값을 바꾸지 않았다.
- S2는 Workflow 목록과 포커스 복귀 검증이다. 전체 셸에서의 원문·답변 복귀, 실제 VoiceOver, ⌘1 충돌과 마지막 영역 복원은 남아 있다.

## Desktop UI/UX · P0 수정 이후 (2026-12-14)

- P1 첫 작업 검사 후 Workflow 추가 검증에서 `workflowObservationLoopCancelsAndStopsOwnedTimeoutWithoutNewDispatch`가 준비 3.265초·관측 0.852초·보고 1건으로 실패했다. 다른 종료·슬롯·중복 제출 관련 단언은 실패하지 않았다. 단독 0.430초 통과로 원인을 확정할 수 없다. [기존 4초 기준](../workflow-mvp-validation.md#L794)을 유지하고 자식 준비와 첫 관측 중 어디서 대기하는지 구분한다.
- [중단 후 결과·종료 근거](../desktop-ui-ux-review-plan.md#workflow-stop-p0)와 [새 작업의 프로젝트 선택](../desktop-p1-1-baseline.md#new-task-project-p0)은 아래 12월 13일 조사 항목을 대체한다.
- 과거 앱 종료 보류와의 인과, 종료 근거가 영구적으로 사라진 작업의 안전한 수동 복구, 동명 프로젝트의 긴 경로·VoiceOver 발화·사용자 실측은 남아 있다. 기한이 지났다는 이유로 실행 슬롯을 반환하지 않는다.
- [P1 첫 작업의 폴더·CLI 검사](../desktop-p1-1-baseline.md#new-task-setup-p1)를 적용했다. 다음 후보는 [UX 평가 §3](../desktop-ux-assessment.md#3-개선-우선순위와-검증-기준)의 결과와 다음 행동이다. 같은 세션 재개와 다른 도구로 보낼 검토 내용을 구분하고, 시작 전부터 있던 변경의 표시를 점검한다.

## Desktop UI/UX — 키보드 복귀 이후 (2026-12-13)

[원문·답변 복귀](../desktop-ui-ux-review-plan.md#workflow-keyboard-fix)는 수정했다. [사용자 경험 평가](../desktop-ux-assessment.md)의 후속은 제안이다.

- 합성 중단 뒤 작업 취소·후속 시도 running·자식 종료와 슬롯 반환이 함께 저장/표시됐다. 최종 회차의 단계 확정 `invalidBinding`은 재조회 뒤에도 남았다. 중단과 결과 확정 순서를 바꿔 재현하고 원래 명령과 자식 종료·자원 반환·재개방을 대조한다. 앱 종료 보류와의 인과는 미확정이다.
- 같은 이름의 두 프로젝트에서 방금 본 작업과 새 작업의 기본 폴더가 다를 때, 작성 기본값을 보존하면서 사용자가 실행 대상을 구분하고 바꿀 방법을 검토한다. 목표 입력, 검토·재개, 검색·경험·측정의 개선안도 평가서에 있다.
- VoiceOver 낭독·읽기 커서, 전체 키보드 접근 켠 상태, 한글 조합 중 Space와 키 반복, 관측이 반환하지 않을 때의 복구는 미확인이다. 참가자 실측은 보류한다.

## Desktop UI/UX — 작은 창 재개 수정 이후 (2026-12-12)

[740/860pt 재개](../desktop-p1-1-baseline.md#small-window-resume-fix)는 모의 Codex·기본 글자에서 확인했다. 다음 최소 수정은 [Workflow 원문 닫기·답변 후 검색칸이 입력을 받는 포커스 결함](../desktop-ui-ux-review-plan.md#p1-focus-live)이다. 당시 키보드 탐색 설정과 안정된 요청 버전/관측 상태·모델 anchor·AppKit first responder를 함께 확인하고, 늦은 조회/만료/다른 작업 이동 때 안전한 대상과 실제 복원을 네이티브 회귀에 넣는다. 클릭한 버튼이 first responder가 되지 않아 직전 검색칸을 복원하는지와 시트 종료 시점은 아직 가설이다. 임의 지연으로 우회하지 않는다. 작업 선택/상세 복원은 관찰했으나 직접 복귀 뒤 키보드 포커스는 미측정이다.

VoiceOver는 활성화하지 못했고 시스템 설정 CUA 호출이 만료돼 실제 발화/읽기 커서는 미측정이다. 켜진 상태에서 원문 닫기/답변/복귀/오류 뒤 발화와 키보드 포커스를 별도로 기록한다. 참가자 실측은 보류한다. Claude 터미널의 수정 후 재개·큰 글자/긴 내용·전체 키보드 접근별 이동과 큰 창의 응답/변경 영역 공간 활용도 별도다. 이번 합성 Workflow 종료는 두 번 거절된 뒤 명시 중단/종료 관측을 거쳐 성공했으며 원인 해결로 처리하지 않는다.

## Workflow P8-B21 작성 연결 이후 (2026-12-09)

§70의 세 연결은 구현·집중 검증했다. 기준 조회는 수동 초안의 현재 clean base와 자동 초안의 원래 scope를 구분하고 사람 채택을 유지한다. 별도 빈 전체 시작 자료는 `.build/workflow-mvp-p8b21-20261209/authoring-ui.json`이다. 앱을 이 자료로 열었으나 CUA가 Mac 잠금을 보고해 실제 화면은 미검증이다. 잠금 해제 뒤 README의 B/A 작성·사전등록·수동 지시/의존·두 gate·평가·반영/E2E·선택 P7/보관/정산·export를 이어간다. 실제 결과는 [validation §71](../workflow-mvp-validation.md)에 추가한다. 기존 미확인/외부·비용/Git·원문/한도 경계와 §70 종료/경합 미해결은 유지한다.

## Workflow P8-B20 실제 화면 확인 후속 (2026-12-09)

Mac 해제 뒤 저장소 URL directory hint 차이의 진입 오류를 실제 재현/수정했다. 실제 새 작업/계획 승인/구현·수동 초안·선택1/29 P7/미완료 보관 거절 범위와20 tests는 [validation §70](../workflow-mvp-validation.md)에 기록한다. 앞선 §69의 잠금 대기는 해소됐으나 전체 작성은 미완료다. 최종 앱 재개방에서 선택1/29·미전달28·제출 비활성화/초안 보존과 안내 수정도 확인했다. 종료 첫 시도 보류 후 재시도 성공은 별도 남기며 원인을 확정하지 않는다.

다음 최소 연결은 (1) 선택 작업의 원래 base/등록 명령 digest 읽기 전용 조회, (2) provider 호출 없는 B 작업 생성, (3) 문서/두 gate/고정 평가·반영/E2E를 지원하는 전체 네이티브 시작 fixture다. 값 자동 조작/임의 hash/자동 배정/기존 결과 복제/재전송으로 우회하지 않는다. 이후 수동 prompt·의존 제출·두 gate·반영·회고/export와 실패 복구를 실제로 조작한다. 기존 전송/비용/actual·실효 조건·한도·원문 보존 및 B19 이전 미해결은 유지한다.

## Workflow P8-B20 작성 UX 진행 중 (2026-12-08)

실제 앱 접근은 Mac 잠금으로 차단돼 수동 해제를 요청했다. 화면 모델/API 시험과 네이티브 조작은 구분한다. 계획 검토 승인/후속 의존 전달이 미제공이라는 입력 화면·README 안내는 실제 연결에 맞춰 정정했다. 이번14+1 tests와 한계는 [validation §69](../workflow-mvp-validation.md)다.

코드에서 확인한 다음 연결: 수동 초안은 planning.scope가 없어 측정 등록의 base 표시가 비며 등록 검증 명령 digest 조회 UI가 없다. 실행 파일 해시를 등록 구조의 해시로 대신 넣지 않는다. 선택한 프로젝트/작업의 원래 등록을 읽기 전용으로 대조해 보여 주는 경로와 실제 화면 재현이 필요하다. 그다음 임시 합성 자료로 전체 작성·두 gate·명시 반영·선택 회고/export·실패 복구를 조작한다. 기존 B19 선택/보존/한도·actual gate/미확인 조건과 미해결은 유지한다.

## Workflow P8-B19 이후 — 최신 후속 (2026-12-08)

전체 원기록을 보존한 사람 지정 근거 선택을 추가했다. 선택 원문/정체성·원래 issues·모든 미전달 ID/전체 개수·원기록 해시를 입력에 묶고 미전달 인용/범위 문구 누락을 거절한다. 화면은 빈 선택·사전 크기 검사·저장 불확실성/재개방 선택 보존을 지원한다. 기존 전체 입력/버전1 encoding과32KiB/metadata1MiB/원래600초는 유지한다. 정본은 WORKFLOW-113·측정 계약 §5.18·[validation §68](../workflow-mvp-validation.md)이다.

두 프로젝트 전체 경로는1 test/448.918초/exit0으로 통과했다. 실제 큰 회고의 전체 입력 거절 뒤 명시 선택 P7를 실행하고 성공 작업 보관/정산·실패 작업 보관/정산 거절·미실행 B 분모·공개 패키지/재개방을 확인했다. 이는 **선택 범위 회고의 전체 생명주기**이며 전체 원문을 provider가 읽은 결과로 쓰지 않는다. 실제 두 P7 호출의600초 전체가 기존 block 안에 포함된다. 추가 경계/회귀·릴리스/보존 결과는 §68에 구분한다.

다음 독립 범위는 전체 작성 UX의 실제 네이티브 검증, 두 프로젝트 동시 실행·실행된 A/B 비교다. 실패 수동 작업의 종료/정산 UX와 큰 단일 근거·큰 미전달 목록/수집 오류 때문에 선택해도32KiB에 들어오지 않는 경우는 여전히 남는다. 자동 선택/조용한 누락/대체 원기록/기한 확대를 하지 않는다. 선택 계약 버전2를 기존 버전1 선언과 동일한 조건으로 비교하지 않는다.

configurationDigest=nil·actual gate·실효 조건/전체 사람 시간·전체 준비→정리 한도·global human ledger·평가 수정 UX·probe/unknown 복구·개선 수정/철회와 §67/66/65/57 등 기존 미해결·외부/비용/Git 경계를 유지한다. 같은 checkout/단일 agent·미커밋/파일/캐시 보존과 빌드 전 공간 확인도 그대로다.

## Workflow P8-B18 이후 — 최신 후속 (2026-12-08)

수동 디렉터리 scope의 반영 조회와 만료 수동 작업의 원래 base 재개방을 보완했다. 전체 크기 경로에서 계획 문서/두 gate·diamond·질문/명령 승인·고정 평가·재개방을 연결했고, 첫 반영/E2E 뒤 전체 회고 기록139,827바이트/117근거가32KiB에서 제출 전 거절되는 것을 확인했다. 실제 결과 정본은 [validation §67](../workflow-mvp-validation.md)·WORKFLOW-112·측정 계약 §5.17이다.

최종 전체 크기 실패 경계1개/409.874초와 새 반영/복원2개·기존 회귀16개가 통과했다. 두 프로젝트 E2E 성공/실패·실패 후속 초안·큰 회고 거절·정산 거절·실제 공개 패키지/재개방까지 확인했으며 성공한 전체 P7 실행은 아니다. 릴리스와 보존 결과는 §67에 구분했다.

다음은 **원기록·명시 사람 선택·32KiB/원래600초 경계를 보존하면서 성공한 전체 P7 회고/보관/정산을 연결하는 후속**이다. 현재 전체 크기 시험은 제출 전 거절과 미정산 export를 검증하며 성공한 전체 fixture가 아니다. 작은 완료 회고를 대신 넣지 않는다. 두 프로젝트 동시 실행·실행된 A/B·전체 작성 UX도 별도다. E2E 실패 작업은 성공 보관으로 승격하지 않는다.

만료 수동 복원은 원래 base가 그대로인 범위만 지원한다. 변경 base/수동 새 구현 초안 전체로 확대하지 않는다. configurationDigest=nil·actual/실효 조건/전체 사람 시간·metadata1MiB/global human ledger·평가 수정 UX·probe/unknown 복구·개선 수정/철회·§66/65/57 등 기존 간헐 실패/성능과 미해결은 유지한다. 같은 checkout/단일 agent·미커밋/파일/캐시 보존·빌드 전 공간 확인·외부/비용/Git 경계도 그대로다.

## Workflow P8-B17 이후 — 최신 후속 (2026-12-08)

앞쪽 계획 검토 결과를 원래 입력/응답·scope/base/manifest/source와 대조해 사람이 결정하고, 별도 planReview 근거와 실제 artifact/ref export를 통해 선택한 후속 의존에 전달한다. 후보 검증/반영과 구분하며 자동 후속 호출하지 않는다. 결정 중단의 원래 선택 계속·조회/재생성/재전송 금지·취소/닫기·원래 기한을 유지한다. 실제 검증과 진단은 [validation §66](../workflow-mvp-validation.md)·WORKFLOW-111·측정 계약 §5.16이 정본이다.

다음은 **두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·P7 회고/export 전체 fixture**다. B17 단일 생산·복수 검토 의존과 기존 작은 회고는 전체 fixture가 아니다. 계획 문서 생산/검토/후속 전달의 전체 작성 결합도 확인한다. 고정 평가/검증은 반영 전, P7 원래600초 전체는 block 안이며 자동 planner/scheduler/context 선택으로 수동 A를 대체하지 않는다. 전체 작성 UX/실효 조건 검증은 완료 처리하지 않는다.

P8-B17의 기존 생산16개 묶음과 단독에서 `selectedFinalizationLeavesOtherTerminatedProducerUnchanged` conflict를 재현했고, 임시 표식으로 두 번째 입력 준비(prepare-1)까지 좁혔다. revision 경합 가설은 직접 포착하지 못했다. 진단 제거/원래 시험 hash 복원 뒤16개는 통과했으며 기한·제품·시험 assertion을 바꾸지 않았다. 전체 fixture에서 원래 revision/명시 계속 경계를 확인하되 이 결과를 동시 준비나 §57/§65 성능 문제 해결로 쓰지 않는다.

configurationDigest=nil·actual gate 폐쇄·전체 실효 조건/사람 시간/한도·metadata1MiB/global human ledger·평가 수정 UX·probe/32KiB 회고/unknown 복구·개선 수정/철회·§65 확대 실패/§57/56/48/42/40과 과거 미해결을 유지한다. 빌드 전 공간을 확인하고 기존 파일/캐시를 삭제·복제하지 않는다. 같은 checkout/단일 agent·모든 미커밋 보존·새 개발 worktree/subagent/commit/push/PR/merge 금지·실제 모델/원문 전송/비용·사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계는 그대로다.

## Workflow P8-B16 이후 — 최신 후속 (2026-12-08)

수동 Claude 호출의 사람 지정 `plan`/`candidate`·지시문을 별도 준비 기록에 고정하고 packet/binding을 대조한다. 앞쪽 계획은 후보 없이 준비·제출하며 후보 입력은 기존 전체 producer/검증 선택·디렉터리 scope export를 유지한다. 후보 검증 중 취소/닫기·미완료 명시 계속·재개방 조회/재전송 금지도 유지한다. 실제 검증은 [validation §65](../workflow-mvp-validation.md)·WORKFLOW-110·측정 계약 §5.15가 정본이다.

다음 필수 작업은 **앞쪽 계획 검토 결과의 조회·사람 결정·후속 생산 입력 연결**이다. 현재 `WorkflowReviewRouter`/`WorkflowReviewDecision`·작업 상세는 후보 전용이고 `WorkflowGraph.satisfiedArtifacts` 및 실제 `WorkflowArtifacts` export와도 연결해야 한다. 새 plan-review 준비를 후보 승인으로 해석하거나 결과 존재만으로 성공/의존 해제를 허용하지 않는다. 원래 `manual-prompt`/종류·dispatch·scope·binding·manifest·기한/복구/재전송 금지를 유지한다. B16의 입력 준비/합성 제출을 전체 앞쪽 gate 완료로 쓰지 않는다.

이후 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·P7 회고/export 전체 fixture를 완성한다. 고정 평가/검증은 반영 전, P7 원래600초 전체는 block 안이다. 이번 단일 생산→후보·독립 앞쪽 검토 시험은 전체 fixture가 아니다. configurationDigest=nil·actual gate 폐쇄·전체 실효 조건/시간/한도·metadata1MiB/global human ledger·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 기존 미해결을 유지한다. 실제 전송/비용·사용자 checkout/외부·기기·계정·게시/Git·Mac 잠금 경계를 유지한다.


## Workflow P8-B15 이후 — 최신 후속 (2026-12-08)

Codex 생산 호출의 사람 지시문·선택 의존/필수 문서 계약을 원래 packet/준비 기록에 묶고 미완료/준비·명시 계속·재개방 조회를 연결했다. 종료 후 선택한 호출 하나의 산출물 검증·확정도 명시 조작이다. 원래 scope export·nil encoding/hash·현재성·기한/검증 선택·취소/닫기·재전송 금지를 유지한다. 실제 결과는 [validation §64](../workflow-mvp-validation.md)·WORKFLOW-109·측정 계약 §5.14다.

다음은 **Claude 앞쪽 계획 검토와 전체 후보 검토의 지시문·입력 작성/준비**다. candidate 준비는 모든 non-review producer를 요구하므로 앞쪽 계획 gate와 분리하고 원래 binding/manifest/selection/currentness를 보존한다. 보완·완료 회고는 기존 상세에 연결되어 있으며 계획 내부 회고 문서와 P7 생성 계약은 별도다. 이 연결 후 두 프로젝트 diamond·두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다. 고정 평가/검증은 반영 전, P7 원래600초 전체는 block 안이다. 이번73개와 한 생산 호출+자식 준비·독립 두 생산 호출은 전체 fixture의 대체가 아니다.

configurationDigest=nil·actual gate·실효 조건/전체 사람 시간/전체 한도 미확인·metadata1MiB/global human ledger·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결/성능을 유지한다. 같은 checkout·단일 agent·기존 파일/캐시/미커밋과 실제 전송/비용·사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계를 지킨다. 새 개발 worktree/subagent/commit/push/PR/merge는 만들지 않는다.


## Workflow P8-B14 이후 — 최신 후속 (2026-12-08)

새 수동 draft의 실행 자원/문서 계약 준비·미완료 명시 계속·재개방을 연결했다. 원래 배정/계획/base/합성 등록을 대조하고, 자동 planning 승인이나 기존 명시 launch 설정을 덮어쓰지 않는다. 준비는 예약·입력 전달·성공이 아니다. 최신 revision·재개방 일시정지·작업/block 기한과 B13 재전송 금지를 유지한다. 실제 결과는 [validation §63](../workflow-mvp-validation.md)·WORKFLOW-108·측정 계약 §5.13이다.

다음은 **prompt 편집·명시 의존 전달·호출별 artifact/candidate preparation·계획 검토 입력 작성**이다. 현재 파일 제출과 자원/문서 계약 준비만 연결되어 있어 전체 작성 UX는 미완료다. 기존 packet 재생성 비교·검토 manifest/selection/currentness 검증을 우회하지 않고 사람이 지정한 내용을 보존한다. 문서 단계와 완료 회고의 서로 다른 계약도 유지한다. 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다. 평가/검증은 반영 전에, P7 원래600초는 전체가 block 안에 들어와야 한다.

configurationDigest=nil·actual gate 폐쇄·실효 조건/전체 사람 시간/전체 한도 미확인·metadata1MiB/global human ledger·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결/성능은 유지한다. 같은 checkout·단일 agent·기존 파일/캐시·미커밋과 실제 전송/비용·사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계를 지킨다. 새 worktree/subagent/commit/push/PR/merge를 만들지 않는다.


## Workflow P8-B13 이후 — 최신 후속 (2026-12-08)

수동 A의 계획 선택/시작·단계/호출 ID/의존 산출물 예약과 준비된 실행 입력 파일의 대조·명시 제출을 연결했다. 응답 유실은 원래 기록 조회로 확인하고 같은 호출을 재전송하지 않는다. 질문/승인·복구·보완/회고는 기존 상세 화면으로 이동한다. 실제 결과는 [validation §62](../workflow-mvp-validation.md)·WORKFLOW-107·측정 계약 §5.12다.

다음은 **사람 지정 실행 입력 작성·필수 산출물 준비의 전체 편집 흐름**이다. B13은 `WorkflowManualExecutionInput.encoded()`로 이미 준비한 registration/ContextPacket/원래 preparation을 입력받는다. 파일이 없는 사람이 초안부터 끝까지 사용할 수 있는 UX는 아직 아니다. 사람의 prompt·의존 전달·보완/회고 선택을 보존하며 기존 bridge/adapter 검증과 연결하고 자동 planner/scheduler/context 선택으로 A를 대체하지 않는다. 새 초안에서 execution resource를 준비·재개방하는 경계도 조사한다. 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 수행한다. B13의 기존 정상/보완 두 producer 회귀는 전체 fixture가 아니다.

configurationDigest=nil·actual gate 폐쇄·실효 조건/전체 사람 시간·전체 한도 미확인, P7 원래600초, metadata1MiB·global human ledger 정산 무효화·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40과 과거 미해결/성능을 유지한다. 모든 미커밋·파일/캐시를 보존하고 새 worktree/subagent/commit/push/PR/merge를 만들지 않는다. 실제 모델/원문 전송/비용·사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계도 유지한다.

## Workflow P8-B12 이후 — 최신 후속 (2026-12-08)

사람 지정 수동 초안을 사전 등록 전에 만드는 UI를 연결했다. 일반 자동 planning과 수동 `planning == nil` 경계는 유지한다. ID/역할/의존·경로/검증을 사람이 지정하고 기존 draft 저장·합성 등록 범위/DAG 검사·원래 요청 재조회를 사용한다. 새9개를 포함한 관련55개/21.265초/exit0·실패/skip/warning0다. 상세와 릴리스/보존 결과는 [validation §61](../workflow-mvp-validation.md)·WORKFLOW-106·측정 계약 §5.11을 따른다.

다음은 **기존 사람 초안·사전 배정에서 begin/reserve/submitManualMeasurement를 연결하는 실행 조작 UI**다. prompt·의존 산출물·실행 순서·보완/회고를 사람이 정하고 기존 request/recovery·조건/귀속/현재성 검증을 사용한다. 현재 초안 UI는 provider를 호출하지 않으며 form의 diamond 변환·사전 배정/명시 예약 시험은 전체 실행 fixture가 아니다. 이후 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 진행한다.

configurationDigest=nil·actual gate 폐쇄·P7 원래600초·전체 사람 시간/실효 조건/전체 한도 미확인과 metadata1MiB·global human ledger 정산 무효화·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결/성능을 유지한다. 초안 저장은 현재 등록 경로/검증 범위를 대조하며 base/조건을 고정하지 않는다. 초안 덮어쓰기·화면 밖 pending 복원은 없다.

같은 checkout·단일 agent·모든 미커밋과 파일/캐시를 보존하며 빌드 전 공간을 확인한다. 실제 모델/전송/비용·사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계를 유지한다.


## Workflow P8-B11 이후 — 최신 후속 (2026-12-08)

[validation §60](../workflow-mvp-validation.md)·WORKFLOW-105·측정 계약 §5.10이 정본이다. 사전 등록/초안 조건·A/B 배정·block 시작·수동 계측 입력/import·고정 평가/검증·정산 조작을 연결했다. 후보 전환의 사람 평가 귀속을 수정하고 고정 평가를 반영 후 원래 파일로 조회한다. 최종90개/271.695초·기본 release3제품/앱·helper strict서명이 실패/skip/warning0으로 통과했다. 620→625경로·원래 변경/링크와 Sources/tests416개 hash·문서 링크843/ctx/diff를 보존했다. §60과 MASTER_PLAN 상단이 실제 근거다.

다음은 **수동 A의 실행 조작 UI → 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture**다. 현재 수동 입력은 계측 JSON이며 실행의 단계/계획/ID·prompt·의존 입력·순서·보완/회고는 사람이 지정해야 한다. 자동 planner/scheduler/context 선택으로 바꾸지 않는다. 기존 두 producer/작은 회고 fixture와 UI 모델 회귀는 전체 흐름/native 실측의 대체가 아니다.

configurationDigest=nil·actual gate 폐쇄·P7 원래600초·사람 전체 시간/실효 모델·effort·전체 한도 미확인을 유지한다. metadata1MiB·global human ledger 정산 무효화·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결/성능은 별도다. 원래 요청을 재조회하는 pending은 화면 수명 내 상태이며 앱/창 재개방 뒤에는 저장된 이력을 다시 확인해야 한다.

같은 checkout/단일 agent·기존 미커밋/파일/캐시를 보존한다. 사전 허용된 local/xhigh 새 채팅만 후속을 전담하며 원 채팅은 최종 보존 검사 뒤 편집/시험/빌드를 종료한다. 빌드 전 여유 공간을 확인하며 실제 모델/전송/비용·사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계를 유지한다.

## Workflow P8-B10 이후 — 최신 후속 (2026-12-08)

[validation §59](../workflow-mvp-validation.md)·WORKFLOW-104·측정 계약 §5.9가 정본이다. 성과 사용 기록/비교·조건/배정/평가표 조회·paired 원자료/coverage/빈 상태·명시 export UI를 연결했다. 전역 사람 원장 경합·역전 기간을 재현해 차단했고 집중54개/기존68개·release3제품/앱·helper strict서명이 최종 실패/skip/warning0으로 통과했다. native UI 실측이나 전체 실행 fixture가 아니다.

다음은 사전 등록/조건·A/B 배정 편집·block 시작·수동 입력/import·고정 평가/정산 조작 UI다. 현재는 기존 합성 Workspace 기록의 읽기/export이며 이 조작이 구현됐다고 표현하지 않는다. 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다. 수동 A의 실행 선택은 사람이 정한다.

사람 전체 시간 partial/unknown·실효 effort/Codex 모델·전체 예산/한도 준수는 미확인이다. configurationDigest=nil·actual gate 폐쇄, P7 원래600초/block admission을 유지한다. metadata1MiB·global human ledger 변경의 다른 작업 정산 무효화·평가 수정 UX·probe 복구·대형32KiB 회고/unknown 복구·개선 수정/철회·§57/§56/§48/§42/§40 및 과거 미해결/병렬 성능을 유지한다.

같은 checkout/단일 agent·미커밋/전송/비용/외부/Git 경계를 유지한다. release 뒤 여유 공간 약270MiB이며 기존 파일/캐시를 삭제하지 않는다. 사전 허용된 local/xhigh 새 채팅만 후속을 전담하고 원 채팅은 최종 보존 확인 뒤 편집을 종료한다.

## Workflow P8-B9 이후 — 최신 후속 (2026-12-07)

[validation §58](../workflow-mvp-validation.md)·WORKFLOW-103·측정 계약 §5.8가 정본이다. block 공통 타이머/P7 중복 방지·보정/재개방·작업 상세 연결을 구현했다. 귀속 누락의 조용한 재분류를 차단했고 집중58개·기존 회귀84개와 release3제품/앱·helper 서명이 통과했다. 집중 빌드의 기존 경고는 기록하며 §57 병렬 타이밍 실패/성능은 미해결로 유지한다.

다음은 성과 사용 기록/비교·study 사전 조건/배정·수동 입력/import/평가·원자료/coverage/빈 상태/명시 export UI다. 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고·export 전체 fixture를 완성한다. 사람 전체 시간 포착은 partial/unknown이다. 공통 기록/균등 배분이 완전성·정산·생산성의 증명은 아니다.

기존 global human ledger 변경이 다른 작업 정산까지 무효화하는 범위·metadata1MiB·평가 수정 UX·probe 복구·P7 대형32KiB 회고/unknown 복구·개선 수정/철회·전체 회고/예산/실효 조건·§57 이전 미해결을 유지한다. 회고는 원래600초가 block 안에 들어와야 한다. configurationDigest=nil·actual gate 폐쇄이며 실제 CLI로 미확인을 없애지 않는다.

같은 checkout/단일 agent·모든 미커밋/전송/비용/외부/Git 경계를 유지한다. release 뒤 여유 공간은 약305MiB이므로 빌드 전 확인하고 기존 파일/캐시를 삭제하지 않는다. 사전 허용된 local/xhigh 새 채팅만 후속을 전담하고 원 채팅은 최종 보존 확인 뒤 편집을 종료한다.

## Workflow P8-B8 이후 — 최신 후속 (2026-12-07)

[validation §57](../workflow-mvp-validation.md)·WORKFLOW-102·측정 계약 §5.7가 정본이다. 수동 지속 관측과 명시 보완 입력, 완료 회고의 전체 호출 import/보관 후 정산을 결합했다. 정상/보완 후보와 작은 완료 회고를 포함한 집중26개·기존261개가 통과했다. 추가66개에서는 기존 보완 Workspace30초 종료 대기1개가 실패했고 단독으로는 통과했다. 이 병렬 타이밍 문제와 첫 확대327개/4실패 이력은 미해결로 보존하며 전체 회귀 통과로 표현하지 않는다.

다음은 block 공통 시간/보정·P7 중복 방지 → 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export UI → 두 프로젝트 diamond·두 gate·질문/승인·E2E 실패·재시작·회고·export 전체 fixture다. 이번 수동 후보 fixture는 두 producer의 의존 경로이며 전체 계획 검토/diamond 검증을 대신하지 않는다.

완료 회고는 별도600초 계약을 유지한다. 남은 block이600초보다 짧으면 새 회고 호출을 거절하며 기한 축소 UX는 없다. 기존32KiB 초과 전체 회고·unknown 복구 UX, metadata1MiB·human ledger 변경 정산 무효화·평가 수정, probe 복구·개선 수정/철회와 과거 미해결/성능을 유지한다. 실효 effort·Codex 모델·전체 budget 준수는 미확인/configurationDigest=nil이고 actual gate는 닫혀 있다.

같은 checkout/단일 agent·미커밋 보존과 기존 전송/비용/외부/Git 경계를 유지한다. release3제품/앱·helper 서명은 통과했고 최종 여유 공간은 약280MiB다. 빌드 전 공간을 확인하며 기존 파일은 삭제하지 않는다. 새 local/xhigh 채팅만 다음 구현을 전담하고 이전 채팅은 편집을 종료한다.


## Workflow P8-B7 이후 — 최신 후속 (2026-12-07)

[validation §56](../workflow-mvp-validation.md)·WORKFLOW-101·측정 계약 §5.6가 정본이다. 사람이 선택한 수동 call/입력을 기존 runtime/collector로 보내고 자동 scheduler에서 제외한다. local allowlist import·원래 전체 호출 대조·수기 분리와 재개방/정산 근거 경계를 구현했다. 전체 P8·수동 개발 성공 전체 흐름·actual CLI/파일럿은 완료가 아니다.

다음은 **수동 A의 정상 candidate 제출/고정 평가·의존 산출물 전달/보완·후보 검토·완료 회고까지의 실제 합성 Workspace 결합**이다. 현재4역할 fixture는 의존 없는 명시 호출과 취소 비용 정산이다. 원래 artifact 준비/결과가 있는데 bridge/검증 근거가 없으면 정산을 막는다. 이 차단 시험을 artifact 전체 정산 성공으로 확대하지 않는다. 이후 block 공통 시간/보정·P7 중복 방지 → 성과 사용 기록/비교·명시 export UI → 두 프로젝트 diamond 전체 fixture를 이어간다.

현재 수동 제출은 자동 진행 task를 시작하지 않고 지속 관측/기한 처리를 호출자의 `snapshot/updates` polling에 맡긴다. 다음 Workspace 결합에서 관측 task 수명·취소·중지/기한·재개방 경계를 검증하되, 관측을 자동 단계 선택/실행으로 확대하지 않는다.

실효 effort·Codex 실효 모델·전체 한도 준수는 미확인/configurationDigest=nil이고 actual gate는 닫혀 있다. canonical local envelope는 공개 패키지가 아니며 원래 사용량은 수기 값으로 덮어쓰지 않는다. accepted는 별도 명시 사람 판정/원래 고정 검증이다. 기존 probe 사람 확인 복구 UX·metadata1MiB·human ledger 변경 정산 무효화·평가 수정·P7 대형 회고/unknown 복구·개선 수정/철회와 과거 미해결을 유지한다. 첫 확대 회귀의 병렬8초 대기 실패는 §56에 남기며 제품 성능 해결로 주장하지 않는다.

같은 checkout/단일 agent·모든 미커밋을 보존하고 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않는다. 실제 모델/전송/비용·사용자 checkout/외부 서비스/기기/계정/게시·Mac 잠금 경계는 유지한다. 빌드 전 여유 공간을 확인하고 기존 파일은 삭제하지 않는다.

## Workflow P8-B6 이후 — 최신 후속 (2026-12-07)

[validation §55](../workflow-mvp-validation.md)·WORKFLOW-100·측정 계약 §5.5가 정본이다. 원래 Claude 모델 응답·예약 기한을 재대조하고, 별도 회고 지침/단계별 한도 선언과 미확인 진단을 보강했다. 새9개와 관련 Core9개를 더한223개 회귀가 통과했다. actual CLI/실효 effort·전체 한도 준수·전체 P8은 미완료다.

다음 구현은 **수동 A 동일 provider collector/allowlist import·누락/중복/외래 귀속 → block 공통 시간/보정·P7 중복 방지 → 성과 사용 기록/비교·명시 export UI → 두 프로젝트 diamond 전체 fixture**다. A의 순서·입력·의존 전달은 사람이 정하고 자동 scheduler/context 선택을 사용하지 않는다. 실효 effort/전체 한도·Codex 실효 모델은 관측 계약 부재로 계속 미확인이며, 요청/버전/기한 일치만으로 configurationDigest를 채우지 않는다. 이 미확인을 없애려고 동일 선언을 관측값으로 복사하거나 실제 provider gate를 열지 않는다.

전체 P8·사람 전체 시간 coverage·actual 파일럿은 남는다. probe 사람 확인 복구 UX·metadata1MiB·전체 human ledger 변경의 정산 무효화·평가 수정 UX, P7 대형 회고/unknown 복구·개선 수정/철회, §48/§42/§40 및 이전 실패를 유지한다. 전체 Swift/Python·native UI·부모 SIGKILL/재부팅은 이번 범위가 아니다. 빌드 전 공간을 확인하고 기존 파일을 삭제하지 않는다. 실제 모델/원문 전송/비용·사용자 checkout/외부 서비스/기기/계정/게시/Git 경계와 공개 숫자 allowlist를 유지한다.

## Workflow P8-B5 이후 — 최신 후속 (2026-12-07)

[validation §54](../workflow-mvp-validation.md)·WORKFLOW-099가 정본이다. 명시 합성 `--version`을 기존 소유/journal/자식 종료 흐름으로 실행하고 optional 등록/usage 근거·원래 자료 재대조·누락/불일치 audit를 연결했다. 새9개 포함205개 회귀가 통과했다. actual CLI 관측·실효 조건·전체 P8은 미완료다.

다음은 **실효 모델/effort·전체 한도·별도 회고 지침 비교 계약 → 수동 A 동일 collector/allowlist import → block 공통 시간/보정·P7 중복 방지 → 성과/명시 export UI → 두 프로젝트 전체 fixture**다. 버전 banner/요청값·reportedModel·선언 hash만으로 configurationDigest를 채우지 않는다. 호출 종료와 실제 설정의 증거 범위를 따로 둔다. 새 probe 저장소에서 과거 종료가 미확인이면 새 ID도 거절하며 복원 PID 자동 제어는 없다. 재부팅/불완전 준비 이후 미확인 probe의 별도 사람 확인 복구 UX는 남는다.

수동 A 순서·입력·의존 전달은 사람이 결정한다. 사람 시간 partial/unknown·actual 전송/비용/사용자 checkout·서비스/기기/계정/게시/Git 경계와 공개 숫자 allowlist를 유지한다. metadata1MiB·전체 human ledger 변경의 정산 무효화·평가 수정 UX, P7 대형 회고/unknown 복구·개선 수정/철회, §48/§42/§40 및 이전 실패는 그대로다. 전체 Swift/Python·native UI·부모 SIGKILL·actual 파일럿은 이번 검증 범위가 아니다. 빌드 전 공간을 확인하고 기존 파일은 삭제하지 않는다.

## Workflow P8-B4 이후 — 최신 후속 (2026-12-07)

[validation §53](../workflow-mvp-validation.md)·WORKFLOW-098이 정본이다. 등록의 optional 모델/effort를 실제 adapter 요청에 연결하고 전체 요청 전달 뒤 usage에 관측한다. 원래 binding 재대조·legacy nil 보존·요청 불일치 진단·Workspace 전체5호출 전달을 보강했다. 전체 P8·실효 조건 증명·성과 UI는 미완료다.

다음은 **독립 CLI 버전 근거·실효 모델/effort·전체 한도·회고 지침 비교 계약 → 수동 A 동일 collector/allowlist import → block 공통 시간/보정·P7 중복 방지 → 성과/명시 export UI → 두 프로젝트 전체 fixture**다. 요청값은 실효 조건이 아니며 Codex reportedModel·선언 hash만으로 configurationDigest를 채우지 않는다. 사람 시간 partial/unknown을 유지한다.

수동 A 순서·입력·의존 전달은 사람이 결정한다. actual 모델/전송/비용·사용자 checkout/외부 서비스/기기/계정/게시/Git 경계와 기존 공개 숫자 allowlist를 유지한다. metadata1MiB·전체 human ledger 변경의 정산 무효화·평가 수정 UX, P7 대형 회고/unknown 복구·개선 수정/철회, §48/§42/§40과 이전 미해결 실패는 남아 있다. 전체 Swift/Python·native UI·부모 SIGKILL·실제 파일럿은 이번 검증 범위가 아니다. 빌드 전 공간을 확인하고 기존 파일은 삭제하지 않는다.

## Workflow P8-B3 이후 — 최신 후속 (2026-12-07)

[validation §52](../workflow-mvp-validation.md)·WORKFLOW-097이 정본이다. 새 원래 collector5호출의 실행 파일/전달 지침/검토 지점 근거와 읽기 전용 대조 API를 추가했다. 불일치와 미확인/누락/읽기 실패를 구분하며 legacy hash·공개 allowlist를 보존한다. 전체 P8·실효 조건 증명·성과 UI는 미완료다.

다음은 **adapter 요청 model/effort 연결·독립 CLI 버전 근거·실효 모델/한도·회고 지침 비교 계약 → 수동 A collector/allowlist import → block 공통 시간/보정·P7 중복 방지 → 성과/명시 export UI → 두 프로젝트 전체 fixture**다. 현재 요청 모델/effort/CLI 버전은 미수집이고 Codex reportedModel은 실효 모델이 아니다. 회고는 별도 고정 계약이라 프로젝트 지침 동일성을 증명하지 않는다. `configurationDigest=nil`, 사람 시간 partial/unknown을 유지한다. 단순히 진단에 불일치가 없다는 사실로 동일 조건/생산성을 주장하지 않는다.

수동 A 순서·입력·의존 전달은 사람이 정한다. 실제 모델/원문 전송/비용·사용자 checkout/외부 서비스/기기/계정/게시/Git 경계를 유지한다. metadata1MiB·전체 human ledger 변경 시 정산 무효화·고정 후보/평가 수정 UX, P7 대형 회고/unknown 복구/개선 수정·철회, §48/§42/§40과 이전 미해결 실패는 남아 있다. 전체 Swift/Python·native UI·부모 SIGKILL·actual gate는 이번 통과 범위가 아니다. 빌드 전 공간을 확인하고 기존 파일을 삭제하지 않는다.

## Workflow P8-B2 이후 — 최신 후속 (2026-12-07)

[validation §51](../workflow-mvp-validation.md)·WORKFLOW-096이 정본이다. 구조화 사전 조건 선언과 보관된 workflow의 실제 Workspace 정산/재개방·종료 근거/usage 누락·평가/정산 저장 장애를 보강했다. 전체 P8·성과 UI는 미완료다.

다음은 **원래 adapter/collector의 실효 조건 근거 → 수동 A collector/allowlist import → block 공통 시간/보정·P7 중복 방지 → 성과 사용 기록/비교·명시 export → 두 프로젝트 전체 fixture**다. 현재 requested model/effort/CLI/hash·지침/검토/정책/cache는 사전 선언이며 provider 실제 관측이 아니다. configurationDigest=nil·사람 시간 partial/unknown을 유지하고 별도 증거 없이 전체 절감률을 내지 않는다.

수동 A의 실행 순서·입력·의존 전달은 사람이 정한다. 실제 모델/파일럿·원문 전송/비용·사용자 checkout/외부 서비스/기기/계정/게시/Git 경계를 유지한다. 1MiB metadata 한도·전체 human ledger 변경 시 정산 무효화·고정한 후보/평가 수정 UX, P7 대형 회고/unknown 복구/개선 수정·철회, 이전 §48/§42/§40과 과거 미해결 실패는 남아 있다. native UI·부모 SIGKILL·전체 Swift/Python은 이번 통과 범위가 아니다.

## Workflow P8-B1 이후 — 최신 후속 (2026-12-07)

[validation §50](../workflow-mvp-validation.md)·WORKFLOW-095가 정본이다. 사전 manifest/배정·시작·사람 평가/원래 검증·정산의 metadata gate와 Workspace API/검증 projection을 추가했고 관련115개가 통과했다. 전체 P8/성과 UI 완료가 아니다.

남은 P8-B: 모델/effort/CLI·지침/검토/한도 조건을 구조화하고 원래 adapter 근거와 대조한다. 현재 protocol 본문/version·app version·seed·base/평가표/고정 command/file digest는 고정하지만 `configurationDigest=nil`을 유지한다. 사람 전체 시간·공통 타이머도 미확정이다. 새 숫자 입력이나 공개 package를 import해 complete/accepted로 신뢰하지 않는다.

평가·정산 저장3경계/재개방·취소, 실제 Workspace 전체 종료 근거 정산 성공/미확인·늦은 usage를 보강한다. 현재 정산 성공은 종료 oracle 주입 단위 시험이며 등록/시작 저장 fault를 평가/정산에도 수행했다고 하지 않는다. 1MiB metadata 한도·전체 human ledger 변경 시 보수적 정산 무효화와 한 번 고정한 후보/사람 평가의 수정 UX는 남은 제약이다.

이어서 **수동 A 동일 collector/타이머·allowlist import → block 공통 시간/보정·중복 방지 → 성과 사용 기록/비교·원자료/coverage/빈 상태·명시 export → 두 프로젝트 diamond 전체 fixture**를 진행한다. A 실행 순서·입력·의존 전달은 사람이 결정한다. 현재 study API는 scheduler를 실행하지 않는다.

실제 모델/파일럿·원문 전송/비용·사용자 checkout/외부 서비스/기기/계정/게시·Git 경계와 P7 대형 회고/unknown 복구·이전 §48/§42/§40/과거 미해결 실패를 유지한다. native UI·부모 SIGKILL·전체 Swift/Python suite·writer 저장 도중 fault는 미검증이다. 빌드 전 공간을 확인하고 기존 파일을 삭제하지 않는다.

## Workflow P8-A 이후 — 최신 후속 (2026-12-07)

[validation §49](../workflow-mvp-validation.md)·WORKFLOW-094가 정본이다. 비교 계산·가명 JSON/CSV/Markdown/hash manifest·로컬 새 패키지 저장/재계산을 구현했으며 관련94개 회귀가 통과했다. 성과 화면/전체 P8의 완료는 아니다.

다음 P8-B는 **study 사전 조건/배정·평가/정산 영속 gate → 수동 A/공통 타이머·import → 성과/명시 export UI → 두 프로젝트 통합 fixture**다. 배정 전체와 미확인 평가를 유지한다. 현재 projection의 `ledgerComplete=false`, `isSettled=false`, `configurationDigest=nil`, 사람 시간 partial은 의도된 미확정이다. 원래 호출/고정 protocol·평가표·산출물·종료/usage 근거를 대조한 뒤에만 확정한다.

공통 시간의 사전 동일 배분을 영속 고정하고 P7 작업 타이머와 겹치지 않게 해야 한다. 현재 계산의 bool 검사는 사전 고정 증명이 아니다. 수동 A는 자동 순서/맥락 전달 없이 같은 collector를 쓰며 외부 호출 누락과 수기 provenance를 보존한다. import만으로 K3 complete를 만들지 않는다. 실제 측정 자료가 없으면 빈 상태다.

공개 패키지는 재계산 가능한 숫자/enum/패키지별 가명만 담는다. 원문/경로/답변/수동 이유/오류·회고/초안/보관·개선은 제외한다. 원래 모델 명칭/평가표/protocol은 로컬 근거이며 package hash는 참/독립 평가/익명성 증명이 아니다. writer 저장 도중 장애/부모 SIGKILL과 native UI는 미검증이다.

실제 모델/파일럿·추가 전송/비용/사용자 checkout·서비스/기기/계정/게시와 Git 경계를 유지한다. P7 대형 회고/unknown 복구·적용문 수정/철회와 §48 결합 실패/이전 미해결 실패를 닫지 않는다. 기존 파일/미커밋을 보존하고 빌드 전 공간을 확인한다.

## Workflow P7-F 이후 — 최신 후속 (2026-12-07)

[validation §48](../workflow-mvp-validation.md)·WORKFLOW-093이 정본이다. 사람 작성 추가 절차의 근거/diff·적용/보류/제외와 미래 작업의 고정 버전을 연결했다. 기존 scope/manifest·필수 지침/권한·결과를 유지한다. 최종 집중64개 통과이며 P7 전체/P8 완료는 아니다.

다음은 **P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export**다. 측정 계약의 K1/K2/K3·분모/coverage와 수동 기준선/평가·allowlist export를 실제 화면에 연결한다. 개선 이력/본문/이유·회고/초안/보관 receipt/proof·원문/경로/수동 이유/오류는 공개 export에서 제외한다. 실제 모델 smoke/파일럿은 별도 허용이 필요하다.

P7의 추가 절차는 사람 작성/누적 방식이다. 자동 개선안 생성·적용문 수정/철회·절차 간 의미적 충돌 판정은 후속이다. 기존32KiB 초과 대형 회고 분할 생성/검증·usage 귀속과 binding 부재/unknown의 명시 복구 UX는 남아 있다.

이번 확장151개 중 기존 `workflowFailureFollowUpCreatesOneDraftAndRestoresWithoutExecution`의 후보 검토 요청 부재1실패/단독1통과가 있다. 원인은 미확정이며 해결됐다고 하지 않는다. 이전 §42·§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패도 유지한다. ImageRenderer 버튼/toggle placeholder로 native 외형/클릭/키보드/큰 글씨·신규 개선 저장 부모 SIGKILL·전체 suite/actual gate는 미검증이다. 같은 checkout·단일 agent·미커밋/기존 파일·모델/전송/비용/사용자 checkout/서비스/기기/계정/게시·Git 경계를 유지한다. 빌드 전 공간을 확인하고 기존 파일은 삭제하지 않는다.


## Workflow P7-E 이후 — 최신 후속 (2026-12-07)

[validation §47](../workflow-mvp-validation.md)·WORKFLOW-092가 정본이다. 완료 회고 후 같은 gate의 자동 보관과 보관 실패/회고 성공 분리·공유 보관 모델의 갱신을 연결했다. 관련123개 회귀가 통과했으며 P7 전체/P8 완료는 아니다.

다음은 **개선 diff·적용/보류/제외·새 지침 version**을 실제 회고 화면과 미래 작업에 연결하는 것이다. 기존 manifest와 원래 결과/기한/횟수·권한 규칙을 소급 수정하지 않는다. 이어 P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export를 진행한다. 회고/초안/보관 receipt/proof·원문/경로/수동 이유/오류는 공개 export에서 제외한다.

자동 보관은 완료 회고 생성/명시 원래 호출 확인의 후속이다. 읽기 전용 load/open에서 재실행하지 않으며, 완료 저장과 보관 사이 중단은 receipt 조회 뒤 기존 명시 보관으로 복구한다. 보관 실패 안내는 세션 내 관측값이고 영속 이력이 아니다.32KiB 초과의 대형 근거 분할 생성/검증·usage 귀속 및 예약 뒤 binding 부재/unknown의 명시 복구 UX는 남아 있다. 이번 완료 통합 시험은 작은 결과 근거를 사용하므로 전체 collector의 대형 생성 성공을 주장하지 않는다.

SwiftUI 보관 문구의 정적 갱신은 확인했으나 ImageRenderer가 기본 macOS 버튼을 placeholder로 출력했다. native 외형/클릭/키보드/큰 글씨·부모 SIGKILL·전체 Swift/Python·actual gate는 미검증이다. 이전 §42·§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패는 유지한다. 같은 checkout·단일 agent·모든 미커밋과 실제 모델/전송/비용·사용자 checkout/외부 서비스/기기/계정/게시·Git 경계를 지킨다. 빌드 전 공간을 확인하고 기존 파일은 삭제하지 않는다.


## Workflow P7-D 이후 — 최신 후속 (2026-12-07)

[validation §46](../workflow-mvp-validation.md)·WORKFLOW-091이 정본이다. 결과·회고 저장과 모든 원래 provider/검증/반영/E2E/회고 자식 종료를 대조한 명시 보관·활성/보관 목록·재개방을 연결했다. 원래 aggregate/control·결과/기한/시도·manifest와 원문/worktree를 보존한다.

다음은 설계의 **완료 후 자동 보관**을 동일 gate로 연결하되 보관 오류로 저장된 회고/개발 결과를 실패로 바꾸지 않고 화면 갱신까지 확인하는 것이다. 이어 개선 diff·적용/보류/제외·새 지침 version을 실제 화면과 미래 작업에 연결한다. 보관 조회/명시 버튼만으로 자동 보관이나 개선을 구현했다고 하지 않는다.

기존32KiB 입력 한도는 그대로다. 이번 실제 합성 보관 통합 시험은 원래 workflow/반영/E2E만 담은 작은 시험 전용 근거를 사용했다. 전체 collector의 대형 출력은 생성 전에 실패할 수 있으므로 분할 생성/검증·usage 귀속이 필요하다. 원래 전체 근거를 임의로 자르거나 성공을 일반화하지 않는다. 회고 예약 뒤 binding 부재/unknown의 명시 복구 UX도 후속이다.

P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export를 이어간다. 보관 proof와 회고/초안/원문/경로/수동 이유/오류를 공개 export에 넣지 않는다. native UI/키보드/큰 글씨·부모 SIGKILL·전체 Swift/Python·actual gate는 미검증이고 이전 §42·§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패는 유지한다. 같은 checkout/단일 agent·모든 미커밋·기존 파일과 실제 모델/개인 전송·비용·사용자 checkout/외부 서비스·Git 협업 경계를 유지한다.


## Workflow P7-C 이후 — 최신 후속 (2026-12-07)

[validation §45](../workflow-mvp-validation.md)·WORKFLOW-090이 정본이다. 합성 Codex 회고 초안·관찰/가설 분리·ID/hash/원문 인용 검증·같은 작업 usage·실패한 회고만 재시도와 실제 화면을 연결했다. 최종 관련124 tests가 통과했으며 P7 전체/P8 완료는 아니다.

다음은 결과/회고 저장과 **모든 provider/검증/반영/E2E 및 새 회고 runtime 자식의 종료 근거**를 대조한 보관이다. 회고 저장·usage final만으로 보관하지 않는다. 개선 diff·적용/보류/제외·새 지침 version은 실제 사용자 흐름에 연결하고 미래 작업부터 사용한다. 원래 실패/결과/기한/횟수·ContextManifest·원문/worktree를 유지한다.

회고 입력은 기존32KiB 한도다. 초과하면 전체 근거를 보존한 채 예약 전에 실패하고 자르지 않는다. 큰 workflow 근거의 분할 생성/검증·호출별 usage는 아직 필요성/구현 후속이다.32KiB 이내 생성 시험을 대형 완료 작업 전체의 생성 성공으로 일반화하지 않는다. 예약 뒤 binding 부재/unknown은 재조회로 자동 해결되지 않으며 임의 재제출·강제 해제하지 않는다. 명시적인 복구 UX는 안전한 종료 증명과 함께 별도 검토한다.

P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export를 이어간다. 회고/초안/원문/경로/수동 이유/오류를 공개 export에 넣지 않는다. native 클릭·키보드·큰 글씨/정적 렌더·부모 SIGKILL·전체 Swift/Python·actual gate는 미검증이며 이전 §42·§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 닫지 않는다. 같은 checkout·단일 agent·미커밋/기존 파일을 보존하고 빌드 전 공간을 확인한다. 승인된 합성 후속에는 추가 승인 질문이 필요 없다.


## Workflow P7-B 이후 — 최신 후속 (2026-12-07)

[validation §44](../workflow-mvp-validation.md)·WORKFLOW-089가 정본이다. 회고 근거 수집·immutable 저장·실제 목록/상세/작업·기간·상태 필터를 연결했고 최종 관련88 tests가 통과했다. 현재 기록은 **근거 모음**이다. Codex 회고 초안·보관·개선 diff/적용과 P8은 아직 없다.

다음은 합성 Codex 회고 요청·관찰/원인 가설 분리·근거 인용 검증·같은 작업 usage 귀속·회고 실패만 재시도다. 기존 계획/실행 usage 집계에 회고 호출을 빠뜨리지 않아야 한다. 저장된 과거 근거를 현재 상태로 오인하거나 읽기 오류를 빈 근거로 바꾸지 않는다. 그 뒤 결과/회고 저장과 모든 provider/검증/반영/E2E 자식 종료 근거 뒤 보관, 개선 diff·적용/보류/제외·미래 지침 version을 실제 화면에 연결한다. 원래 결과/기한/횟수·ContextManifest·원문/worktree를 유지한다.

P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export를 이어간다. 회고 JSON은 개인 로컬 근거이며 공개 export가 아니다. 공개 serializer는 원문/경로/수동 이유/오류를 제외한다. 현재 회고 저장은 기존1MiB payload 한도에서 초과 시 거절하고 자르지 않는다. 대형 근거의 분할 저장/대량 목록 최적화는 별도 개선 필요성으로 남긴다.

저장 장애는 예외 주입이며 부모 SIGKILL/native UI·키보드·큰 글씨/새 정적 렌더·전체 Swift/Python/actual gate는 미검증이다. 이전 §42·§40 및 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패는 이번 통과와 별개다. 같은 checkout·단일 agent·모든 미커밋·기존 파일을 보존하고 빌드 전 공간을 확인한다. 합성 후속에는 추가 승인 질문이 필요 없다. 실제 모델/전송·비용·사용자 checkout/외부 서비스·Git 협업과 Mac 잠금 접근은 하지 않는다.


## Workflow P7-A 이후 — 최신 후속 (2026-12-07)

[validation §43](../workflow-mvp-validation.md)·WORKFLOW-088이 정본이다. 사람 타이머/설문·보정은 실제 화면/Workspace/저장에 연결했고 관련81 tests가 통과했다. 전체 P7/P8은 미완료다.

다음은 **P7 회고·보관·지침 개선**이다. 결과/실패/수동 개입/검증/usage의 근거 ID를 모으고 합성 Codex 회고와 같은 작업 usage에 연결한다. 실패는 회고만 재시도한다. 결과/회고 저장·프로세스 종료 확인 뒤 보관하고 원문/worktree를 삭제하거나 원래 실패를 성공으로 바꾸지 않는다. 회고 목록/상세·근거/개선 diff·적용/보류/제외와 미래 지침 version을 실제 사용자 흐름으로 구현한다. 전체 aggregate terminal/보관 전이는 아직 후속이다.

이후 P8 성과/비교 측정·수동 A·block 공통 시간/배분·익명 export를 진행한다. P7-A는 기록된 작업/초기 설정 구간만 합산한다. 빠짐없는 시간 기록이라고 자동 판정하거나 선택 설문/시간 누락을0으로 채우지 않는다. 보정 이유는 개인 메모이므로 공개 serializer에서 제외한다.

이번 저장은 예외 주입이며 부모 SIGKILL/native·키보드·큰 글씨/새 정적 렌더·전체 Swift/Python/actual gate는 미검증이다. §42의 기존31개 중1실패/단독 대조와 §40의22개 중4실패/6 issues·각 단독 통과 및 이전 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 유지한다. 같은 checkout/단일 agent/미커밋·기존 파일을 보존하고 빌드 전 여유 공간을 확인한다. 실제 모델/개인 전송·비용·사용자 checkout/외부 서비스·Git 협업과 Mac 잠금 접근을 하지 않는다.

## Workflow P6-K 이후 — 최신 후속 (2026-12-07)

[validation §42](../workflow-mvp-validation.md)·WORKFLOW-087이 정본이다. 반영 intent 없는 만료 작업에서 출처/원래 전체·검토 기한/실패·예약/시도 이력을 보존한 새 초안을 만들고 현재 scope의 별도 계획/검토/승인으로 연결했다. 중복·저장 결과 미확인·재개방·미확인 자식·오래된 근거/scope와 늦은/외래 화면 응답을 처리하며 원래 실행/일반 gate는 유지한다.

다음은 **P7 회고/보관·지침 개선·사람 측정**, 이후 **P8 성과/export**다. 회고 실패는 요약만 재시도하고 결과/회고 저장·프로세스 종료 근거 뒤 보관한다. 기존 원문·worktree 삭제나 원래 실패 성공 전환은 하지 않는다. 지침은 미래 version에 적용하고 선택 설문/시간 누락을 0으로 바꾸지 않는다. 전체 aggregate terminal/보관 전이·회고 UI·성과/export는 아직 미구현이다.

이번 저장 경계의 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더·전체 Swift/Python·actual gate는 미검증이다. 기존31개 중 최초 반영 Workspace1개가20초 관측 뒤 review nil로 실패한 결과와 단독 대조를 별도 보존한다. 이전 P6-I22개 중4실패/6 issues·각 단독 통과 및 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패와 원인을 합치거나 이번 통과로 닫지 않는다. 기존 unused-try 경고는 해당 시험을 수정하지 않고 기록한다.

같은 checkout·단일 agent·모든 미커밋을 유지하며 빌드 전 공간을 확인한다. 기존 파일 삭제·Git 협업·새 개발 worktree·subagent·실제 모델/개인 전송·사용자 checkout 반영·비용/외부 서비스/기기/계정/게시는 하지 않는다. Mac 잠금 접근을 반복하지 않는다. 합성 후속에는 추가 승인 질문이 필요 없다. 이번 구현·검증 경계의 최종 검사 뒤 local/xhigh 새 채팅으로 핵심 문서만 인계하고 기존 채팅은 편집을 멈춘다.

## Workflow P6-J 이후 — 최신 후속 (2026-12-07)

[validation §41](../workflow-mvp-validation.md)·WORKFLOW-086이 정본이다. 반영 intent 없이 기한이 지난 **검토 승인 후보**의 최초 반영을 Workspace/화면과 별도 승인 파일·실행 ID/기한에 연결했다. 원래 실행·일반 gate·결과/횟수는 유지한다. 등록 Workspace 재개방과 이후 별도 E2E까지 합성 검증했으며 전체 P6·P7/P8은 미완료다.

다음은 **기한 경과·미완료/미승인 작업의 새 구현 초안**을 실제 사용자 흐름으로 연결하는 일이다. 기존 `새 작업` 메뉴나 설명만으로 출처 연결 후속 초안을 구현했다고 하지 않는다. 원래 작업/근거·기한·실패/횟수를 보존하고 새 목표·현재 scope·별도 계획/검토/승인으로 진행한다. 중복·저장 결과 미확인·재개방·미종료 자식·오래된 근거를 고려하며 원래 실행 재개/기한 연장으로 우회하지 않는다. 그 뒤 P7 회고/보관·지침/사람 측정과 P8 성과/export를 이어간다.

최초 승인 파일→journal/intent의 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더·전체 Swift/Python·actual gate는 남아 있다. 등록 시험의 원래 만료는 coordinator 미래 관측이며 새 기한 GO 검사는 준비된 자식에서 실제 만료 시각까지 기다린 합성 checkpoint다. 이전 P6-I22개 중4실패/6 issues·단독 통과와 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 이번 통과로 닫거나 원인을 합치지 않는다.

같은 checkout·단일 agent·모든 미커밋을 보존하고 빌드 전에 공간을 확인한다. 기존 파일 삭제·Git 협업·새 개발 worktree·subagent·실제 모델/사용자 checkout 반영·추가 개인 전송·비용/외부 서비스/기기/계정·게시는 하지 않는다. Mac 잠금 접근을 반복하지 않는다. 승인된 합성 후속에는 추가 확인이 필요 없다. 여러 검증이 누적된 이번 경계에서 핵심 문서를 새 local/xhigh 채팅에 인계하며 기존 채팅은 편집을 멈춘다.

## Workflow P6-I 이후 — 최신 후속 (2026-12-07)

[validation §40](../workflow-mvp-validation.md)·WORKFLOW-085가 정본이다. 원래 반영 intent가 있는 기한 경과 작업의 새 반영/파일 갱신/E2E를 별도 단일 실행 승인으로 Workspace·화면에 연결했다. 원래 기한/control·결과·횟수와 기존 현재성/검토 gate는 유지한다. **P6 전체·P7/P8은 미완료**다.

다음은 반영 intent가 생기기 전의 기한 경과 작업을 위한 후속 사용자 흐름이다. 현재 continuation은 원래 merge intent가 있어야 하므로 처음 반영 승인을 만들기 전에 기한이 지난 경우를 해결했다고 하지 않는다. 새 구현을 재개할지 기존 승인 후보를 새 경계로 반영할지 구분하며 원래 실행 이력을 덮어쓰거나 전역 기한 gate를 완화하지 않는다. 이후 P7 회고/보관·지침/사람 측정, P8 성과/export를 이어간다. 조회 API만으로 사용자 흐름을 대신하지 않는다.

새 continuation 승인 파일·intent/명령의 연결과 기존 종료 확인·취소/새 반영·E2E history를 함께 대조한다. aggregate terminal/보관 전이는 아직 없다. 이번 GO 직전 만료/손상은 소유 자식이 준비된 합성 checkpoint 시험이며 부모 SIGKILL이 아니다. 등록 Workspace의 원래 기한 경과는 coordinator 미래 시각, E2E terminal 유실은 합성 journal 변경이다.

초기1초 기한 시험은 결합에서 intent 저장 전 거절로 실패하고 같은 조건의 단독에서는 통과했다. 검사를 정확한 GO 직전 만료 경계로 바꿨으며 이를 기존 P6-H의30초 review nil·P3-O/P3-L·P5-B diamond·P6-B15초 실패나 성능 해결로 합치지 않는다. 최종 수치와 릴리스·보존은 validation §40을 따른다.

이번 승인 저장/연결 및 기존 P6-H 종료 확인/E2E 교체의 실제 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더·전체/actual gate는 남아 있다. Mac 잠금 접근을 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존하고 빌드 전 공간을 확인한다. 기존 파일 삭제·commit/push/PR/merge·새 개발 worktree·subagent·실제 모델/사용자 checkout 반영/추가 개인 전송·비용/외부 서비스/기기/계정·게시는 하지 않는다. 합성 후속에는 추가 승인 질문이 필요 없다.

## Workflow P6-H 이후 — 최신 후속 (2026-12-07)

[validation §39](../workflow-mvp-validation.md)·WORKFLOW-084가 정본이다. 미확인 반영/E2E 자식의 별도 종료 확인, 반영 상태 재대조와 기존 취소/파일 갱신, 명시 새 E2E/계보를 Workspace·화면에 연결했다. **P6 전체·P7/P8은 미완료**다.

다음은 기한 경과 후 계속 진행하는 사람 승인 복구 UX다. 종료 확인과 새 실행 승인을 분리하고 원래 기한·결과·횟수를 보존해야 한다. 현재 새 반영/파일 갱신/E2E는 기존 기한·현재성·검토 gate를 통과해야 한다. 기한을 전역으로 늘리거나 stopped/failed를 되돌리는 방법으로 우회하지 않는다. 실제 Workspace/화면으로 연결하며 조회 API만 추가하지 않는다.

이어서 P7 회고/보관·지침/사람 측정, P8 성과/export를 진행한다. 새 종료 확인·취소/새 반영 승인·E2E history까지 원래 실행 근거와 함께 대조해야 한다. 전체 진행은 관측값이며 aggregate terminal/보관 전이는 아직 없다.

이번 기존 반영 결합32개 중 취소 시험1개가30초 관측 뒤 review nil로 실패했고 같은 소스/조건의 단독1개는 통과했다. 원인은 미확정이며 별도 미해결로 보존한다.

새 종료 확인 저장/새 E2E intent 교체 구간의 실제 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더는 미검증이다. 기존 E2E crash 회귀와 새 복구 구간의 실제 crash를 구분한다. P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패를 별도로 유지하며 Mac 잠금 접근을 반복하거나 우회하지 않는다.

같은 checkout/단일 agent·모든 미커밋을 보존한다. 합성 후속은 추가 승인 없이 진행하며 빌드 전 공간을 확인한다. 기존 파일 삭제·commit/push/PR/merge·새 개발 worktree·subagent·실제 모델/사용자 checkout/추가 개인 전송·비용/외부 서비스/기기/계정·게시는 하지 않는다.

## Workflow P6-G 이후 — 최신 후속 (2026-12-07)

[validation §38](../workflow-mvp-validation.md)·WORKFLOW-083이 정본이다. 미반영 승인 취소와 근거 보존·명시 재조회·새 승인/intent를 실제 Workspace와 화면에 연결했다. **P6 전체·P7/P8은 미완료**다.

다음은 미확인 반영/E2E 자식과 기한 경과 후 계속 진행하는 사람 확인 복구 UX다. 취소는 미반영과 자식 종료가 확인된 경우만 허용한다. 기한 경과 취소는 가능하지만 새 승인은 기존 gate로 차단된다. 기한 연장·종료 미확인 해제·반영 후 E2E 복구를 구현했다고 하지 않는다. 기존 base/현재성/검토/기한을 전역 완화하거나 조회 API만 추가하지 않는다.

이어서 P7 회고/보관·지침/사람 측정, P8 성과/export를 진행한다. 전체 진행은 관측값이고 aggregate terminal/보관 전이는 아직 없다. 원래 실행·취소/새 승인·반영·E2E 근거와 현재성을 다시 대조해야 한다.

§38의 실제 검증 범위와 기존 P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패를 별도로 유지한다. native UI/키보드/큰 글씨·새 정적 렌더와 이번 취소/재승인 구간 부모 SIGKILL은 미검증이다. Mac 잠금 접근을 반복하거나 우회하지 않는다.

같은 checkout/단일 agent·모든 미커밋과 실제 모델/사용자 checkout/추가 전송·비용/외부 서비스/기기/계정·게시 경계를 유지한다. 합성 후속은 추가 승인 없이 진행하며 빌드 전 공간을 다시 확인한다. 기존 파일 삭제·Git 협업·새 개발 worktree·subagent는 하지 않는다.


## Workflow P6-F 이후 — 최신 후속 (2026-12-07)

[validation §37](../workflow-mvp-validation.md)·WORKFLOW-082가 정본이다. 명시 Workspace 조회와 진행 화면에 반영·E2E 전체 판정 및 후속 작업 재개를 연결했다. 구현 aggregate/control과 결과를 분리하며, 반영 intent가 있는 작업의 기존 구현 제어로 이력이 바뀌지 않도록 차단한다. **P6 전체·P7/P8은 미완료**다.

다음은 미반영 intent 취소/새 승인과 미확인 자식 또는 기한 경과의 사람 확인 복구 UX다. 이후 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다. 기존 base/현재성/기한/검토 gate의 전역 완화나 조회 API만으로 대체하지 않는다.

실제 검증·선행 회귀·release·보존 결과는 §37을 따른다. native UI·키보드·큰 글씨·정적 렌더와 이번 조회/제어 변경의 실제 부모 SIGKILL은 미검증이다. 기존 P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패는 별도 미해결이며 Mac 잠금 접근을 반복하지 않는다.

같은 checkout/단일 agent·모든 미커밋과 actual 모델/사용자 checkout/추가 전송·비용/외부 서비스/기기/계정·게시 경계를 유지한다. 합성 후속에 추가 승인은 필요 없다. 빌드 전 공간을 확인하며 기존 파일 삭제·Git 협업·새 개발 worktree·subagent는 수행하지 않는다.

## Workflow P6-E 이후 — 최신 후속 (2026-12-07)

[validation §36](../workflow-mvp-validation.md)·WORKFLOW-081이 정본이다. 실패/시간 초과 E2E의 원래 candidate/artifact·검토/반영·실패 지문에 묶인 후속 초안을 실제 Workspace/화면에서 생성하고 다시 연다. 저장/이벤트의 원자성, 중복과 일반 생성 우회 차단, 재시작 후 자동 실행 없음, 새 계획의 실패 근거 전달을 확인했다. **P6 전체·P7/P8은 미완료**다.

다음은 반영/E2E 이후 전체 진행 상태·후속 재개와 미반영 intent 취소/새 승인·미확인 자식/기한 경과의 사람 확인 복구 UX다. 이후 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다. 기존 base/현재성/기한/검토 gate 전역 완화나 조회 API 추가로 대체하지 않는다.

이번 실제 검증/실패 수정·release·보존 수치는 §36을 따른다. native UI·키보드·큰 글씨·정적 렌더·초안 저장의 실제 부모 SIGKILL은 미검증이다. 기존 P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패는 별도 미해결이며 Mac 잠금 접근을 반복하지 않는다.

같은 checkout/단일 agent·모든 미커밋과 actual 모델/사용자 checkout/추가 전송·비용/외부 서비스/기기/계정/게시 경계를 유지한다. 합성 후속에 추가 승인은 필요 없다. 빌드 전 공간을 확인하며 기존 파일 삭제·Git 협업·새 개발 worktree·subagent는 수행하지 않는다.

## Workflow P6-D 이후 — 최신 후속 (2026-12-07)

[validation §35](../workflow-mvp-validation.md)·WORKFLOW-080이 정본이다. 현재 후보의 직전 artifact 선택·보완 지시를 저장하고 명시 재개 뒤 새 attempt/immutable artifact/후보 검증/검토로 이어지는 Workspace·화면 흐름을 연결했다. 새 보완 계보와 원래 dependency를 대조하고 오래된 후손/새 조상 혼합을 거절한다. 변경 요청 후 같은 후보의 자동 검토 반복을 차단했다. 재시작은 선택만 복원하며 자동 제출하지 않는다. **P6 전체·P7/P8은 미완료**다.

다음은 실패 fingerprint와 원래 artifact/candidate에 묶인 후속 초안 중복 방지다. 이어 반영/E2E 이후 전체 상태와 후속 재개, 미반영 intent 취소/새 승인, 미확인/기한 경과의 사람 확인 복구 UX를 구현한다. 자동 revert·새 작업 실행이나 기존 gate 전역 완화로 대체하지 않는다. 이후 P7 회고/보관·사람 측정, P8 성과/export를 계속한다.

관련59개·기존 경계36개·Workspace1개의 순차 검증 결과 및 release/보존 수치는 §35를 따른다. 보완 자체의 실제 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더는 미검증이다. P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패는 별도 미해결이다. Mac 잠금 접근을 반복하지 않았다.

같은 checkout/단일 agent·미커밋 보존, 실제 모델/사용자 checkout 반영·추가 원문 전송·비용·외부 서비스/기기/계정·게시 경계를 유지한다. 합성 후속은 추가 승인 불필요다. 빌드 전 공간을 다시 확인하고 기존 파일 삭제·Git 협업 실행·새 개발 worktree·subagent는 하지 않는다.

## Workflow P6-C 이후 — 최신 후속 (2026-12-07)

[validation §34](../workflow-mvp-validation.md)·WORKFLOW-079이 정본이다. 정확한 반영 commit의 전용 E2E worktree·별도 등록 명령·준비/검증 자식의 durable 기록·checkout 보존·실행/복원/취소 화면 모델을 연결했다. 기존 base 검사와 원래 승인/기한을 유지하고 미확인 E2E가 같은 runner의 다른 검증도 막도록 했다. **P6 전체·후보 보완·P7/P8은 미완료**다.

다음은 명시 선택한 직전 artifact 입력의 새 attempt·새 후보·재검증/재검토와 실패 fingerprint/artifact에 묶인 후속 초안 중복 방지다. 일반 retry로 보완 입력 선택을 대체하지 않는다. 미반영 intent의 취소/새 승인, merge/E2E 미확인 또는 기한 경과의 사람 확인 복구, 전체 진행 상태와 후속 재개 UX도 남는다. 이어 P7/P8을 진행한다.

P6-C의 최종 관련41개·Workspace2모드·부모 SIGKILL14경계와 release/보존의 실제 결과는 §34를 따른다. native UI·큰 글씨·새 정적 렌더는 미검증이고 Mac 잠금 접근을 반복하지 않았다. P3-O/P3-L 실패/성능과 P5-B diamond 지연을 해결로 표시하지 않는다. 같은 checkout/단일 agent·미커밋과 actual checkout/모델/전송·비용/외부 서비스/기기·계정/게시 경계를 유지한다. 합성 후속은 새 승인 불필요다.

## Workflow P6-B 이후 — 최신 후속 (2026-12-07)

[validation §33](../workflow-mvp-validation.md)·WORKFLOW-078이 정본이다. 정확한 후보의 명시 합성 반영, 소유 Git 자식/GO/종료 기록, CAS 뒤 관측 복원과 사람 승인 파일 갱신을 화면/Workspace에 연결했다. 기존 base 검사를 유지하고 intent/원래 completion·review에 묶인 별도 관측을 사용한다. **P6 전체·E2E·후보 보완·P7/P8은 미완료**다.

다음은 정확한 반영 commit의 전용 검증 worktree에서 별도 등록 명령과 E2E 결과/실패를 보존하는 실행·화면이다. worktree 준비도 소유 Git 자식과 durable 기록에 묶으며 기존 runner의 base 검사를 전역 완화하지 않는다. 반영 성공과 E2E 실패를 분리하고 자동 reset/reapply/revert하지 않는다. 후보 보완은 직전 artifact 입력의 새 attempt·후보·재검증/검토로 연결한다. 일반 retry와 다르다. 이어 P7/P8을 진행한다.

미반영 intent 취소/새 승인, 미확인 자식 또는 기한 경과 복구, 반영/E2E 단계에 맞는 전체 진행 상태와 후속 재개 UX가 남는다. 현재는 원래 기한/현재성이 없어지면 쓰기를 차단한다. 실제 UI/키보드/큰 글씨·새 정적 렌더는 미검증이며 Mac 잠금 접근을 반복하지 않았다.

확장 결합에서 새 상세 복원/반영 요청 경합과 기존 후속 진행15초 실패를 구분했다. 새 결함 수정과 최종 실행 수치는 §33을 따른다. 기존 P3-O/P3-L·성능·P5-B diamond 지연은 별도 유지한다. 같은 checkout/단일 agent·모든 미커밋과 실제 checkout/모델/전송·비용/외부 서비스/기기·계정/게시 경계를 유지하며 합성 후속에는 새 승인 질문이 필요 없다.

## Workflow P6-A 이후 — 최신 후속 (2026-12-07)

[validation §32](../workflow-mvp-validation.md)·WORKFLOW-077이 정본이다. 후보 diff·변경 전후 파일·검증 로그의 명시 조회 화면과 등록 target snapshot을 연결했다. **P6 전체·보완 실행·반영 승인/CAS·복구·E2E는 미완료**다. snapshot은 durable 승인 기록이 아니다.

다음은 설계 §7.2의 정확한 후보 합성 반영과 반영 후 복원/E2E다. `WorkflowArtifacts.validateRepository`/open·planning scope·runner가 원래 base HEAD에 고정되어 있으므로, 전역 검사 완화 없이 원래 반영 승인/명령과 근거에 묶인 관측 경계를 설계·구현한다. mutation Git 자식 identity/GO/종료 확인과 CAS 직후 중단·index lock·외부 ref/파일 이동을 시험한다. 보완은 원래 artifact를 입력으로 하는 새 시도·새 후보·재검증/검토를 연결한다. 이어 P7 회고/보관·사람 측정, P8 성과/export다.

이번45개 통과는 P3-O82개14실패·P3-L321개/44개와 기존 성능 미평가·P5-B diamond 지연의 해결이 아니다. 결합 실행1초 stack은 기존 후보 검토의 Git 대조 진행을 보여준다. 실제 native UI·큰 글씨·새 정적 렌더는 미검증이며 이전 Mac 잠금에 반복 접근하지 않았다.

같은 checkout/단일 agent·미커밋과 실제 checkout/모델/추가 전송·비용/외부 서비스/기기·계정/게시 경계를 유지한다. 합성 후속은 새 승인 불필요다. 기존 파일 삭제·Git 협업 작업·새 개발 worktree·subagent는 하지 않는다.

## Workflow P5-B 이후 — 최신 후속 (2026-12-07)

[validation §31](../workflow-mvp-validation.md)과 WORKFLOW-076이 정본이다. 요청 접수 시각·legacy 미상·원래 binding/scope/hash를 다시 확인하는 읽기 전용 원문 창을 연결했다. 두 프로젝트 diamond owner·취소/close·준비 중 pause/resume와 후속 검토 부모 SIGKILL의 실제 검증은 §31을 따른다. **P5 전체·P3/P4 전체·actual gate는 미완료**다.

다음은 P6 후보 검토/보완·명시 합성 로컬 반영/E2E, P7 회고/보관·사람 측정, P8 성과/export다. 더 많은 요청 조회 API를 추가하는 것으로 이 사용자 흐름을 대체하지 않는다. 복원 부분 준비물은 원래 선택/등록/marker를 보존하는 별도 복구 UX가 필요하다. CUA Mac 잠금으로 실제 클릭·키보드·1280×800·큰 글씨·두 프로젝트 UI는 미검증이다.

새 diamond는224.502초가 걸렸고 inspect의 Git 근거 반복 조회 stack을 관측했다. 이것은 기존 P3-O82개14실패·P3-L321개/44개 및40ms/manifest1초/공유4초·250ms/H100ms/I3초·관측/usage 성능 미평가와 구분한다. 완료 기준이나 시간 제한을 완화해 닫지 않는다. 디스크 부족 후 실행에만 index/debug 심볼을 끈 검증을 사용했고 기존 파일 삭제는 하지 않았다.

같은 checkout/단일 agent·미커밋 보존과 실제 모델/추가 전송·비용·외부 서비스/기기/계정·사용자 브랜치 반영/게시 경계를 유지한다. 합성 후속에는 추가 승인 질문이 필요 없다.

## Workflow P5-A 이후 — 최신 후속 (2026-12-07)

[validation §30](../workflow-mvp-validation.md)과 WORKFLOW-075가 정본이다. 요청함·원래 scope 답변/접수 조회·event delta/gap 복원·소유 실행 결과 확정/후속 검토·명시 재개를 현재 Workspace와 화면에 연결했다. 검증 수치는 §30의 실제 최종 결과를 따른다. **P5 전체·P3/P4 전체·actual gate는 미완료**다.

남은 P5는 원문 열기·요청 도착 시각순(현재 실행 시작순)·두 프로젝트 diamond의 전체 owner E2E·새 진행 owner의 취소/부모 종료/준비 중 일시정지 경계와 실제 UI/성능이다. 복원 부분 준비물은 일반 재개로 재생성하지 않는다. 이 경로의 후속 복구 UX는 원래 선택/등록/marker를 보존해야 한다. Mac 잠금으로 클릭/키보드/1280×800/큰 글씨는 미검증이며 새 정적 렌더도 없다.

이어 P6 후보 검토/보완·명시 로컬 반영/E2E, P7 회고/보관·사람 측정, P8 성과/export를 계속한다. 합성 후속은 추가 승인 불필요다. 같은 checkout/단일 agent·모든 미커밋을 보존하고 실제 모델·추가 개인 전송·비용/외부 서비스/기기·계정/사용자 브랜치 반영/게시 경계를 유지한다. P3-O82개14실패·P3-L321개/44개 및40ms/manifest1초/공유4초·250ms/H100ms/I3초·관측/usage 성능 미평가는 별도 근거로 조사한다.

## Workflow P4-B 이후 — 최신 후속 (2026-12-07)

[P4-B 결과](../workflow-mvp-validation.md) §29와 WORKFLOW-074를 따른다. 계획 완료/실패/미접수 복구, 종료 근거+사람 확인에 따른 미확인 결과 포기, 승인 접수 전용 조회, 승인 뒤 미제출 최초 시작 재개, 계획·보완·검토 usage 전체 집계를 화면과 연결했다. 관련123개/44.452초/exit0이며 실제 부모 SIGKILL6경계를 포함한다. P4 전체·P3 전체·actual은 미완료다.

다음은 기존 Workspace/AppModel 수명에서 P5 provider 원래 scope 답변·event sequence/gap 복원·자동 finalize/후속 단계·확인할 일/진행 화면이다. 이어 P6 통합·검토·반영/E2E, P7 회고/사람 측정, P8 export/측정을 계속한다. API만 추가한 것을 사용자 흐름 완료로 표시하지 않는다. 합성 후속에는 새 승인 질문이 필요 없다.

계획 원본 부재·살아 있는 프로세스·손상/일부만 생성된 준비물은 계속 차단한다. 이 경우 자동 재생성이나 이전 호출 재전송을 허용하지 않았다. 임의 실제 프로젝트/CLI 등록은 별도 gate다. Mac 잠금이 지속돼 실제 클릭/키보드/큰 글씨를 검증하지 못했고 새 static render도 없다. P3-O82개14실패·P3-L321개/44개 및40ms/manifest1초/공유4초·250ms/H100ms/I3초·관측/usage 성능 미평가는 원래 근거로 별도 조사한다.

## Workflow P4-A 이후 — 최신 후속 (2026-12-07)

[P4-A 결과](../workflow-mvp-validation.md) §28과 WORKFLOW-073을 따른다. 명시 합성 프로젝트 선택/목표 입력→read-only 계획·Claude 형식 검토·최대2회 보완/최종 재검토→현재 계획 승인→합성 구현 시작을 연결했다. 관련79개/37.561초/exit0이다. P4 전체·P3 전체·actual은 미완료다.

다음은 계획 호출의 원래 intent/runtime/child/result를 대조하는 복구와 미접수 확인 UI, 계획·검토 usage를 포함한 전체 귀속/집계다. 현재 실패는 호출ID를 남기고 새 제출을 막지만 재시작/사람 확인 UI까지 제공하지 않는다. 초기 승인이 저장된 뒤 준비/제출 전에 중단돼도 같은 승인 재확인만으로 새 단계를 제출하지 않는다. 이후 P5 live provider 답변·event sequence·자동 finalize/후속 단계·두 프로젝트 UI와 P6~P8을 계속한다.

프로젝트 등록은 숨김 합성 설정에서 미리 등록한 임시 프로젝트 선택만 제공한다. 실제 프로젝트/CLI gate는 별도다. Mac 잠금으로 실제 클릭/키보드/큰 글씨를 검증하지 못했으며 UI 도구를 반복하지 않았다. 기존 P3-O82개14실패·P3-L321개/44개 및40ms/manifest1초/공유4초·250ms/H100ms/I3초·관측 성능 미평가는 그대로 유지한다.

## Workflow P3-Q 이후 — 최신 후속 (2026-12-07)

[P3-Q 결과](../workflow-mvp-validation.md#27-p3-q-복원-조회사람-확인-화면과-앱-관측-수명-2026-12-07)와 WORKFLOW-072를 따른다. 명시 Workflow 영역·앱 관측 수명·원래 code/candidate 해제 조회/재개·후보 결정·usage 표시를 연결했다. 관련69 tests/116.609초/exit0이다. **복원 전용이며 P3 전체·P4/P5 gate·actual은 미완료**다.

다음은 P4 프로젝트/새 작업 입력 → read-only 계획/Claude 검토/보완 → 정확한 현재 계획의 명시 승인 → 합성 단계 시작이다. 기존 화면/소유자를 확장해 실제 흐름을 만들고, API만 추가해 화면 완료라고 하지 않는다. P5 live provider 답변·event sequence 진행/이력·두 프로젝트/키보드/큰 글씨 확인과 이후 P6~P8·human interval/block/export/actual usage scope도 남는다.

CUA/접근성/창 캡처 실패로 실제 UI 조작은 미검증이다. 밝은 NSHostingView1280×800 정적 렌더는 기록했지만 상호작용 검증을 대신하지 않는다. 기존 P3-O82개14실패·P3-L321개/44개·40ms/manifest1초/공유4초·250ms/H100ms/I3초·관측 성능 미평가를 새69개나 render 통과로 닫지 않는다. 실제 모델/전송/비용·외부 변경/기기/계정/게시 경계와 같은 checkout/단일 agent·미커밋을 유지한다. 합성 후속은 새 승인 불필요다.

## Workflow P3-P 이후 — 최신 후속 (2026-12-07)

[P3-P 결과](../workflow-mvp-validation.md#26-p3-p-업무-review-결정-보존단계-완료와-실패-경계-진단-2026-12-07)와 WORKFLOW-071을 따른다. 원래 검토/후보/검증에 묶인 업무 결정·최초 선택 보존·typed 복구·review 단계 완료까지다. 최종 관련75 tests/235.078초/exit0이며 새11개와 실제 부모 SIGKILL4경계를 포함한다. **P3 전체·P4/P5 화면·actual은 미완료**다.

다음은 P3-I 기존 code/finalization 사람 확인·원래 해제 기록의 UI 조회/재개, P4/P5 명시 workflow 진입·계획 승인·검토 결정 화면·관측 수명/report·usage summary, 전체 P3 gate와 승인된 이후 계획이다. API를 화면 완료로 표시하지 않는다. human interval/block/export·actual usage scope도 남았다. 요청의 Git/근거 재대조 비용을 UI 주기 관측 수명에 붙일 때 별도로 검증한다.

P3-O 82개14실패·P3-L 321개/집중44개·40ms/manifest1초·공유4초·250ms/H100ms/I3초·관측 성능은 계속 미해결이다. 이번12 runner 표본/기존 부모7·9경계의 좁힌 진단은 재현 실패이며 원인 규명이 아니다. 새 decision crash fixture 준비/45초 분리로 원래 실패 원인을 설명하지 않는다. 같은 checkout/단일 agent·미커밋과 실제 실행/전송/비용/외부 변경/기기·게시 경계를 유지한다. 합성 후속에 새 승인은 필요 없다.

## Workflow P3-O 이후 — 최신 후속 (2026-12-07)

[P3-O 결과](../workflow-mvp-validation.md#25-p3-o-후보-검증-선택제출중단-복구-orchestration-2026-12-07)와 WORKFLOW-070을 따른다. 후보 자동 선택/제출·원래 runner 등록/검토 입력 고정·typed 사람 확인 복구와 원래 결정 조회까지다. **확장82개는68통과·14실패/27 issues이며 P3 전체/P4/P5 화면/actual은 미완료**다. 최종 집중·release는 validation §25를 따른다.

다음은 이번 결합14실패의 좁힌 조사, 업무 review/router 결정 보존·review 단계 완료, P3-I 기존 code/finalization 사람 확인·원래 해제 조회/재개, P4/P5 명시 workflow 진입·관측 수명/report·usage summary, 전체 P3 gate 및 승인된 이후 계획이다. human interval/block/export·actual usage scope도 남았다. API를 업무 승인/화면 완료로 표시하지 않는다.

새 취소 시험만 snapshot 준비/실행 관측을 분리했다. 기존 runner/provider 관측·부모 종료30/45초·종료/저장소 단언 실패와 P3-L 결합321개/집중44개·40ms/manifest1초·공유4초·250ms/H100ms/I3초·관측 성능 미평가는 계속 미해결이다. 후속 좁힌 통과·무가설 전체 반복·기준/동시 설정 완화로 닫지 않는다. 같은 checkout/단일 agent·미커밋을 보존하고 합성 후속은 새 승인 불필요다. 실제 모델/전송·비용/외부 변경·기기·게시 경계는 유지한다.

## Workflow P3-N 이후 — 최신 후속 (2026-12-07)

[P3-N 결과](../workflow-mvp-validation.md#24-p3-n-통합-후보-검증검토-근거-연결-2026-12-07)와 WORKFLOW-069을 따른다. 통합 후보의 고정 runner/typed 결과·사람 확인 복구·필수 검증 manifest·현재 review 자격 조회까지다. 신규9개 포함 최종 관련69 tests/140.510초가 통과했고 새 candidate 부모 SIGKILL7경계를 포함한다. **P3 전체·P4/P5 화면·actual은 미완료**다.

다음은 자동 candidate validation의 원래 run ID 선택/제출·중단 복구 orchestration, 업무 review/router의 결정 보존·review 단계 완료, P3-I 사람 확인/원래 해제 기록 조회·재개, P4/P5 명시 workflow 진입·관측 수명/report·usage summary, 전체 P3 gate와 승인된 이후 계획이다. 검증 성공/조회 API를 업무 승인이나 화면 완료로 표시하지 않는다. human interval/block/export·actual usage scope도 남았다.

첫69개 결합의 새 취소 시험은 snapshot 준비가 실행 시작5초 대기에 포함되어 제출 전 취소됐다. 새 시험만 준비/실행 관측을 분리했다. 기존 P3-L 결합321개/집중44개 실패·40ms/manifest1초/공유4초·250ms/H100ms/I3초·새 관측 성능 미평가는 그대로이며 이번 통과로 닫지 않는다. 같은 checkout/단일 agent·기존 미커밋을 유지하고 합성 후속에 새 승인은 필요 없다. 실제 모델/추가 전송·비용·외부 서비스/기기/계정·브랜치 반영/게시 경계는 유지한다.

## Workflow P3-M 이후 — 최신 후속 (2026-12-07)

[P3-M 결과](../workflow-mvp-validation.md#23-p3-m-사용량-조회측정-연결-2026-12-07)와 WORKFLOW-068을 따른다. usage 조회·제공자별 집계·기존 trial 연결과 신규11개/관련93 tests까지이며 **P3 전체는 미완료**다. UI 수명/report·summary 표시·P3-I 사람 확인/원래 해제 기록 조회·재개·업무 review/router·통합 candidate validation/전체 P3 gate와 이후 승인 계획을 계속한다. UI는 정본 P4/P5와 연결한다. human interval/block/익명 export·actual scope 검증도 남았다.

P3-L 결합321개/집중44개 실패와 기존40ms/manifest1초·공유4초·250ms/H100ms/I3초·새 관측 성능 미평가는 계속 미해결이다. 원래 좁힌3개와 GO 직후1ms/8표본은 재현 실패이며 임시 시험은 복원했다. 후속 통과로 닫거나 무가설 전체 반복·기준 완화를 하지 않는다.

같은 checkout/단일 agent·기존 미커밋을 유지하고 합성 후속은 새 승인 불필요다. 실제 모델/추가 전송·비용·외부 서비스/기기/계정·반영·게시 경계는 유지한다. 조회 API를 실제 화면·업무 승인·사용량 capability 완료로 표시하지 않는다.

## Workflow P3-L 이후 — 최신 후속 (2026-12-07)

[P3-L 결과](../workflow-mvp-validation.md#22-p3-l-종료-순서-조사provider-응답-부모-종료-2026-12-07)와 WORKFLOW-067을 따른다. 종료 순서 수정/실제 provider 응답 부모 SIGKILL10경계까지이며 **P3 전체는 미완료**다. 최종 집중/release는 validation §22의 실제 결과를 따른다.

확장 결합321개는318통과·3실패/6issues였다. 기존 관측 loop는 준비3.398초+관측0.911초/report1로 공유4초 마감에 도달했다. afterGO 복구는 acceptedNotDispatched, 대량 출력은 unknown/출력0이었다. 기존 기준을 유지한 채 실제 checkpoint/시각·원래 run 오류 진단을 추가했다. 다음은 이 자료의 좁힌 가설 조사이며 후속 집중 통과·무가설 전체 반복으로 닫지 않는다. 과거40ms/manifest1초·250ms/H100ms/I3초와 usage/관측 성능 미평가도 보존한다.

합성 UI 관측 수명/report·usage 측정·P3-I 사람 확인/원래 해제 기록 조회·재개·업무 review/router·통합 candidate validation/전체 P3 gate와 이후 승인 계획을 계속한다. provider router를 계획/merge/복구 승인으로 재해석하지 않는다. 실제 전원 손실/partial write crash와 actual provider·추가 전송/비용/외부 서비스/기기/계정/게시 경계는 별도다. 같은 checkout/단일 agent·미커밋을 유지하며 합성 후속에 새 승인은 필요 없다.

## Workflow P3-K 이후 — 최신 후속 (2026-12-07)

[P3-K 결과](../workflow-mvp-validation.md#21-p3-k-provider-승인질문-귀속과-응답복원-2026-12-07)는 합성 provider 요청 귀속·정확 응답·receipt-only 복원과 관측 연결까지다. WORKFLOW-066을 따른다. **P3 전체는 미완료**이고 최종 관련 회귀/실패·release 결과는 validation §21을 따른다.

새 미해결은 결합의 기존 승인 종료40ms 단언(`storageReadFailureStillRevokesBlockedWriterDuringShutdown`)과 manifest1초 poll/exit137이다. 단독 통과/무가설 전체 반복/기준 완화로 닫지 않는다. 후손 복구 시험의 4초 자연 수명 가정은 명시 release fixture로 수정했지만 실행 지연의 원인/성능 해결을 주장하지 않는다. 이전250ms·H100ms·I3초 timeout·usage/새 요청 관측 영향도 별도다.

다음은 새 미해결의 좁힌 조사와 provider 응답 claim/write 실제 부모 종료 경계, UI 관측 수명/report·usage 측정·P3-I 사람 확인/원래 기록 조회·재개·업무 review/router·통합 candidate validation/전체 P3 gate 뒤 승인 계획이다. 새 router는 provider 전용이며 계획/merge/복구를 승인하지 않는다. written/unknown/usage nil/partial을 성공이나0으로 만들지 않는다. 이번 journal 상태 주입/복원은 새 응답의 실제 부모 SIGKILL/전원 내구성 검증이 아니다.

같은 checkout/단일 agent·모든 미커밋을 보존한다. 합성 후속에 새 승인은 필요 없다. 실제 모델/추가 개인 전송·비용·기기/서비스/계정·사용자 브랜치 반영/게시·배포는 별도다.

## Workflow P3-J 이후 — 최신 후속 (2026-12-07)

[P3-J 결과](../workflow-mvp-validation.md#20-p3-j-사용량-관측보존귀속-2026-12-07)는 합성 usage observer/collector·원래 attempt 귀속과 복원 조회까지다. WORKFLOW-065를 따른다. 신규16개 포함 관련281 tests가 통과했지만 **P3 전체는 미완료**다.

다음은 provider 승인/질문 귀속·정확 응답/복원, UI 관측 수명/report·P3-I 사람 확인/원래 해제 기록 조회·재개·review/router·통합 candidate validation/전체 P3 gate 뒤 승인 계획이다. usage nil/unknown/partial을 0으로 집계하지 않으며 failed/stale 비용도 원래 시도에 유지한다. 현재 `.usage` capability는 광고하지 않고 실제 CLI 최종 범위/실효 모델·subagent/compaction 집계·비용/성능은 미확인이다. 알림 버퍼의 저장 전 부모 종료 유실·64표본 초과가 coverage에 영향을 준다.

기존250ms·H100ms·I의4개/8issues 3초 timeout은 별도 미해결이다. 필요 시 좁힌 가설/계측만 추가하고 무가설 전체 반복·기준 완화로 닫지 않는다. 원래 command/hash/epoch·DB/journal/child identity·unknown 슬롯·예산/후손 invalidation·P3-I 명시적 사람 확인 경계를 유지한다. 같은 checkout/단일 agent·모든 미커밋을 보존하고 합성 후속에 새 승인은 필요 없다. 실제 모델/개인 전송·비용·기기/서비스/계정·사용자 브랜치 반영/게시/배포는 별도다.

## Workflow P3-I 이후 — 최신 후속 (2026-12-07)

[P3-I 결과](../workflow-mvp-validation.md#19-p3-i-runner-부모-종료명시적-제출-해제-2026-12-07)는 runner 부모 SIGKILL7경계와 미해결 runner/finalization 제출의 사람 확인 API까지다. WORKFLOW-064를 따른다. 신규12개 포함 관련265 tests가 통과했지만 **P3 전체는 미완료**다.

집중36 tests의4개/8 issues(3초 timeout·출력 없음)는 원인 미확정이다. 좁힌5/임시 계측38/최종 결합265 통과로 닫지 않는다. 필요 시 실패4개와 GO/collector/launcher 실행 구간의 좁힌 가설·계측으로 이어가며 전체 반복·기준 완화는 하지 않는다. 기존250ms 초과/관측 영향과 H100ms 관측 성능 미평가는 별도 미해결이다.

다음은 usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·사람 확인/review/router·통합 candidate validation 및 전체 P3 gate 뒤 승인 계획이다. UI는 원래 확인 기록의 조회/재개를 연결해야 하며 API를 자동 호출하거나 provider/model tool로 노출하지 않는다. 해제는 검증 성공·자동 retry·provider 슬롯 해제가 아니다. 실제 전원 차단/재부팅은 수행하지 않았고 실제 모델/추가 개인 자료 전송·비용·기기/서비스/계정·사용자 브랜치 반영/게시/배포는 별도다. 같은 checkout/단일 agent·모든 미커밋을 보존하며 합성 후속에 새 승인 질문은 필요 없다.

## Workflow P3-H 이후 — 최신 후속 (2026-12-07)

[P3-H 결과](../workflow-mvp-validation.md#18-p3-h-자동-finalizevalidation-orchestration-2026-12-07)는 기존 producer attempt의 자동 finalize/필수 validation/문서 계약/bridge finish 연결까지다. WORKFLOW-063을 따르며 신규 11개 포함 관련 253 tests가 통과했다. **P3 전체는 미완료**다.

다음은 runner 자체 부모 SIGKILL/전원 손실 검증 범위와 미해결 runner/finalization 제출 해제·사람 확인, usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·review/router와 전체 P3 gate 뒤 승인 계획이다. 합성 후속에 새 승인 질문은 필요 없다. H의 checkpoint 예외/재열기를 실제 부모 SIGKILL·전원 손실로 확대하지 않는다.

`finalizePending`은 provider 시작·review 승인·통합 candidate validation·전체 workflow 완료가 아니다. selection/progress와 원래 runner ID/전체 digest를 유지하고 미해결 제출이 다른 attempt 검증을 막는 경계를 보존한다. 복원 PID signal/unknown 자동 해제를 하지 않는다. 새 현재성 관측의 성능 영향도 미평가이며 **250ms 초과/관측 영향 미해결**을 닫지 않는다. 실제 모델/추가 개인 자료 전송·비용·기기/서비스/계정·사용자 브랜치 반영/게시/배포는 별도 경계다.

## Workflow P3-G 이후 — 최신 후속 (2026-12-07)

[P3-G 결과](../workflow-mvp-validation.md#17-p3-g-문서혼합-dag현재-candidate-검토-연결-2026-12-07)는 typed 문서/전체 응답·단계별 계약, 문서/코드 혼합 DAG, 현재 전체 producer 집합의 candidate와 read-only 검토 binding까지다. WORKFLOW-062를 따르며 신규 12개 포함 관련 242 tests가 통과했다. **P3 전체는 미완료**다.

다음은 자동 finalize/validation orchestration, runner 자체 부모 SIGKILL/전원 손실·미해결 활성 실행 해제/사람 확인, usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·review/router와 전체 P3 gate 뒤 승인된 이후 계획이다. 합성 후속에 새 승인 질문은 필요 없다.

`currentReviewResult` 반환과 구조 계약 통과는 review 단계 성공·내용 승인·통합 candidate validation·전체 workflow 완료를 뜻하지 않는다. 원래 runner/문서 응답/completion·unknown 슬롯·예산·후손 invalidation을 유지한다. 큰 binding은 총 512 KiB hash 조각을 사용하며 기존 파일 한도/명령/스키마를 유지한다. 실제 모델·추가 개인 자료 전송/비용·서비스/계정/기기·사용자 브랜치 반영/게시/배포와 **250ms 초과/관측 영향 미해결**은 별도다.

## Workflow P3-F 이후 — 최신 후속 (2026-12-07)

[P3-F 결과](../workflow-mvp-validation.md#16-p3-f-코드-산출물runtime검증-근거-연결-2026-12-07)는 코드 artifact/export·최초 준비물/지침·ContextManifest/runtime dispatch·현재성/GO 전 재검사·저장된 runner 실행 ID의 완료 연결까지다. WORKFLOW-061을 따르며 신규 10개 포함 관련 230 tests가 통과했다. **P3 전체는 미완료**다.

다음은 문서 typed artifact/문서·코드 혼합 DAG, 현재 유효 artifact 집합의 candidate/검토 binding 연결이다. 자동 finalize/validation orchestration, runner 자체 부모 SIGKILL/전원 손실·미해결 실행 해제/사람 확인, usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·review/router와 전체 P3 gate 뒤 이후 승인 계획도 남았다. 합성 후속에 새 승인 질문은 필요 없다.

P3-F bridge는 implementation-only이며 명시한 export 파일은 각 선행에 실제 존재해야 한다. 완료 기록이 존재해도 workflow CAS·현재성·검토 gate 통과를 대신하지 않는다. 원래 runtime/validation 근거·unknown 슬롯·예산·후손 invalidation을 유지한다. actual CLI/모델·개인 자료 전송/비용·서비스/계정/기기·사용자 브랜치 반영/게시/배포와 **250ms 초과/관측 영향 미해결**은 별도다.

## Workflow P3-E 이후 — 최신 후속 (2026-12-07)

[P3-E 결과](../workflow-mvp-validation.md#15-p3-e-고정-명령-검증-실행기-2026-12-07)는 고정 명령/별도 Git 스냅샷/정확한 artifact digest·소유 실행·로그/exit/timeout/취소·미해결 새 ID 차단과 신규 15개 포함 관련 220 tests까지다. WORKFLOW-060을 따른다. **P3 전체는 미완료**이며 합성 후속에 새 승인을 요구하지 않는다.

다음은 artifact/export와 ContextManifest/runtime dispatch·runner evidence의 연결, 현재 attempt/stale/후손 invalidation·문서 typed artifact/혼합 DAG, usage observer/collector·provider 승인/usage 귀속이다. UI 관측 수명/report·검토 gate/router와 전체 P3 gate 뒤 승인된 이후 계획도 남았다. 역사적 검증 결과만으로 최신 업무 완료를 채택하지 않는다. 기존 binding 개방 시점·원래 command/hash/epoch·journal/child identity·unknown 슬롯·원자 예약/예산·원래 결과를 유지한다.

runner는 `.git` 없는 스냅샷과 로그 각 16 KiB 제한이며 Git metadata 의존 명령/candidate/E2E·큰 로그 정책은 후속이다. runner 자체 부모 SIGKILL/전원 손실·미해결 활성 실행 해제 API/사람 확인 경계도 전체 gate 전에 검증한다. 스냅샷/전후 검사·metadata hash를 OS 격리나 악의적 로컬 재작성 방어로 확대하지 않는다. 실제 CLI/모델·개인 자료 전송/비용·서비스/계정/기기·사용자 브랜치 반영/게시/배포와 **250ms 초과/관측 영향 미해결**을 유지한다.

## Workflow P3-D 이후 — 최신 후속 (2026-12-07)

[P3-D 결과](../workflow-mvp-validation.md#14-p3-d-합성-git-artifact계보allowlist-export-2026-12-07)는 합성 Git artifact/입력 계보·불변 commit/ref·implementation-only code sink 후보·전체 diff/allowlist export와 신규 20개 포함 186 tests까지다. WORKFLOW-059를 따른다. **P3 전체는 미완료**이며 합성 후속에 새 승인을 요구하지 않는다.

다음은 고정 validation runner(소유 프로세스·등록 명령/환경/기한·정확한 artifact digest·로그/exit/timeout·취소·실패 evidence), artifact/export와 ContextManifest/runtime dispatch 연결, usage observer/collector 및 provider 승인/usage 귀속이다. 아직 생성된 Git 후보나 export를 실제 검증 성공/업무 완료로 자동 채택하지 않는다. 문서 typed artifact/혼합 DAG·현재 artifact 선택/stale 차단·UI 관측 수명/report·review/router 연결도 남았다.

artifact API는 임시 synthetic 저장소와 보수적 지원 범위만 받는다. local config allowlist/attributes·특수 파일 제한을 일반 저장소에 임의로 완화하지 않는다. 실제 CLI/모델·개인 자료 전송/비용·서비스/계정/기기·사용자 브랜치 반영/게시는 별도 경계다. 기존 원래 command/hash/epoch·unknown 슬롯·예산·불변 결과/후손 invalidation과 **250ms 초과/관측 영향 미해결**을 유지한다. 전체 P3 gate 뒤 이후 승인 계획을 계속한다.

## Workflow P3-C 이후 — 최신 후속 (2026-12-07)

[P3-C 결과](../workflow-mvp-validation.md#13-p3-c-역할별-adapter입력검토-경계-2026-12-07)는 역할별 합성 Codex/Claude adapter·ContextManifest·normalized review와 새 15개 포함 166 tests까지다. WORKFLOW-058을 따른다. **P3 전체는 미완료**이며 합성 후속에 새 승인을 요구하지 않는다.

다음은 N개 artifact 공간/common Git identity·WorkspaceLease·불변 commit/ref와 allowlist export, 고정 validation runner, usage observer/collector다. base/candidate/target OID·전체 diff·검증 자료가 실제 Git artifact와 일치하는 증거는 아직 없으며 단순 manifest hash로 대신하지 않는다. provider 승인/usage 귀속·UI 관측 수명/report·검토 gate의 업무/router 연결도 남았다. 전체 P3 gate 뒤 승인된 이후 계획을 계속한다.

현재 runtime 등록은 합성 전용이다. 실제 Codex/Claude auth·정책·관리 설정 배제·모델/usage 범위는 미검증이며 OS 합성 sandbox 성공을 실제 제품 gate로 확대하지 않는다. 원래 command/hash/epoch·unknown 슬롯·retry 예산·불변 결과/후손 invalidation과 **250ms 초과/관측 영향 미해결**, 개인 자료/비용·서비스/계정/기기·사용자 브랜치 반영/게시 경계를 유지한다.

## Workflow P3-B 이후 — 최신 후속 (2026-12-06)

[P3-B 검증](../workflow-mvp-validation.md#12-p3-b-부모-종료-복구주기-관측-2026-12-06)은 runtime 부모 SIGKILL 7경계·조회 오류·소유 중단/timeout 재시도·주기 관측 API와 신규 9개 포함 151 tests까지다. WORKFLOW-057을 따른다. P3 전체는 미완료이며 추가 구현 승인을 기다리지 않는다.

다음은 역할별 Codex/read-only Claude adapter·ContextManifest·normalized review → N개 artifact 공간/common Git identity/lease·불변 commit/ref → 고정 검증 runner·usage observer/collector의 좁은 합성 검증이다. `pollRuntime`/`observeContinuously`의 UI 수명/진단 표시 연결, workflow provider 승인·usage 귀속도 남았다. 전체 P3 gate 뒤 이후 승인된 계획을 계속한다.

업무 호출/runtime 제출 경계·원래 command/hash/epoch·expected revision·unknown 슬롯·retry budget·불변 결과/후손 invalidation을 유지한다. generic runtime은 synthetic implementation뿐이며 실제 모델/자료 전송·비용·서비스/기기/계정·사용자 브랜치 반영/게시, **250ms 초과/관측 영향 미해결**은 별도 경계다.

## Workflow P3-A 이후 나머지 P3 — 최신 후속 (2026-12-06)

[P3-A 결과](../workflow-mvp-validation.md#11-p3-a-runtime-복구-연결-2026-12-06)는 runtime 복구/등록 기반과 신규 16개 포함 138 tests·release 3제품/서명까지다. [최신 인계](MASTER_PLAN.md#workflow-p3-a-runtime-완료나머지-p3-인계-2026-12-06), WORKFLOW-056과 정본의 P3를 따른다. P3 전체 완료나 추가 구현 승인을 기다리는 상태가 아니다.

남은 순서: 현재 runtime 코드 자체 점검/실제 부모 SIGKILL·journal 조회 오류 복구 → 역할별 Codex/read-only Claude adapter·ContextManifest·normalized review → N개 artifact worktree/commit/ref/common Git identity·lease·고정 검증 runner → usage observer/collector·좁은 합성 통합. `WorkflowRuntimeLaunch`의 현재 prompt는 manifest가 아니며 실제 provider 경로도 없다. 주기 관측·소유 timeout·승인/usage 귀속의 연결이 필요하다.

binding은 예약 전에 열고 기존 command는 조회만 한다. 프로젝트/command/journal/run/generation/child identity, expectedCommandRevision·unknown 슬롯·원자 예약·예산·후손 invalidation을 보존한다. 실제 모델/개인 자료·비용·기기/서비스/계정·사용자 브랜치 반영/게시와 기존 **250ms 초과/관측 영향은 미해결**이다. P3-A 예외 주입을 부모 SIGKILL이나 실제 provider 검증으로 확대하지 않는다.

## Workflow P2 완료 후 P3 — 최신 후속 (2026-12-06)

[P2 결과](../workflow-mvp-validation.md#10-p2-그래프스케줄러코디네이터-2026-12-06)는 새 28+P1 31+기존 관련 42=101 tests·release 3제품/서명까지 검증됐다. [최신 인계](MASTER_PLAN.md#workflow-p2-완료p3-새-채팅-인계-2026-12-06)·WORKFLOW-055와 검토된 계획의 P3를 따른다. 새 제품 구현 승인을 기다리는 상태가 아니다.

P3는 receipt 복구/중복 spawn 방지·미지원 capability·정확한 ancestor artifact·누적 usage/누락의 실패 회귀부터다. 실제 runtime binding/등록 host/제공자 adapter·artifact 공간/불변 commit/ref·ContextManifest/normalized review·고정 검증 runner/usage collector를 합성으로 연결한다. P2의 expectedCommandRevision, 예약+intent 원자성, prepared/unknown 슬롯, 재시도 예산, 후손 invalidatedAttemptIDs와 보존된 원래 결과를 유지한다. 실제 common Git identity와 주기 timeout/소유 중단 연결도 필요하다.

실제 reviewer/usage 완전성·모델 smoke·개인 자료/비용·기기/서비스/계정·사용자 브랜치 반영/게시와 **기존 250ms 초과/관측 영향은 미해결**이다. 새 합성 통과로 실제 gate를 열거나 전체 부하를 무가설 반복하지 않는다. 아래 P2 미착수는 이전 이력이다.

## Workflow P1 완료 후 P2 — 최신 후속 (2026-12-06)

[P1 모델/sidecar/계측 기반](../workflow-mvp-validation.md#9-p1-모델저장복구측정-기반-2026-12-06)은 새 31+기존 관련 42=73 tests·release 3제품/서명 검증을 마쳤다. 다음은 검토된 P2 그래프·스케줄러·코디네이터의 합성 구현이다. [최신 인계](MASTER_PLAN.md#workflow-p1-완료p2-새-채팅-인계-2026-12-06)와 WORKFLOW-054를 따른다. 새 실행 승인을 기다리는 상태가 아니다.

P2는 artifact/검증이 없는 완료 차단, diamond join 1회, provider/프로젝트 한도·순환 배정·공유 Git 잠금, pause/stop 분리, 영속 retry budget, unknown 슬롯·후손 stale의 회귀를 먼저 작성한다. P1의 현재 aggregate 저장에는 계획/attempt 후속 갱신 API가 없으므로 필요 상태를 기대 revision과 immutable 이력 보존으로 추가한다. 실제 프로세스 관측/소유 중단/adapter는 P3 경계이며 합성 evidence로 실기 완료를 주장하지 않는다.

실제 reviewer·usage 완전성·모델 smoke, block 공통 사람 시간/usage 정산/성과 UI와 기존 250ms 초과·관측 영향은 남았다. 제품 실제 gate·개인 자료/비용·서비스/기기/계정·사용자 브랜치 반영/게시 보류는 유지한다. 아래 P1 미착수 문구는 이전 기록이다.

## Workflow P0 완료 후 P1 — 최신 후속 (2026-12-06)

[검토 최종 accept](../workflow-mvp-claude-review.md)와 [P0 검증](../workflow-mvp-validation.md)을 마쳤다. 다음은 검토된 P1 모델·sidecar·계측 기반의 합성 구현이며 새 승인을 기다리는 상태가 아니다. Request unknown/acceptedNotDispatched와 중복 명령·손상/교체 경로·writer/부분 저장 실패를 포함한다. 최신 [인계](MASTER_PLAN.md#claude-검토p0-완료와-p1-새-채팅-인계-2026-12-06)와 WORKFLOW-053을 따른다.

제품 actual reviewer/usage 범위·추가 모델 smoke는 아직 차단이며 P0 문서 리뷰 성공/합성 40 통과로 대체하지 않는다. 과거 250ms 초과/관측 영향과 기존 실행·게시 보류도 유지한다. 아래 리뷰 미제출/P0 미착수 문구는 이번 실행 전 이력이다.


## Claude 검토와 P0 재개 — 최신 실행 요청 (2026-12-06)

사용자가 설계/구현 계획의 Claude 검토·지적 반영 뒤 P0부터 진행하도록 승인했다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--claude-검토-반영-후-p0-진행-2026-12-06)를 따라 새 local/xhigh 채팅에서 실제 리뷰와 정적/합성 검증을 이어간다. 현재 리뷰 제출·수신·P0 실행 결과는 없으며 아래 문서화 때의 ‘다음 요청 시’는 이 요청으로 갱신됐다. 기존 미커밋과 실행/자료/게시 경계를 보존한다.

## Workflow MVP 구현 전 확인과 후속 (2026-12-06)

- [P0~P8 계획](../workflow-mvp-implementation-plan.md)은 작성됐으며 구현은 미착수다. 첫 확인은 실제 등록 경로의 계획/후속 실행 지원, Claude 비대화형 읽기 전용 review·구독 auth·결과 수집, 제공자 usage의 범위/coverage다. 현존 제한을 제거하는 우회나 API 과금 자동 전환은 하지 않는다.
- 신규 업무 store와 runtime journal 사이 command intent/receipt 복구, N개 worktree의 artifact ancestry·공통 조상 중복 적용 방지, 승인된 candidate/base와 실제 대상 HEAD 대조를 우선 검증한다. 기존 보호와 모바일 계약을 유지한다.
- [성과 측정](../workflow-mvp-evaluation.md)의 파일럿으로 타이머/usage coverage·평가표·분산을 확인한 뒤 본측정 표본/기한/최소 유의미 효과를 고정한다. 현재 baseline·개선율은 없다. 본인 비교의 일반화 한계, cache/학습/모델 변경을 기록하고 복수 사용자 재현은 후속이다.
- 후속 제품 범위: Claude 구현 워커, 한 저장소의 여러 목표, 외부 세션 인수, 서비스/원격 실행, GitHub PR·push·배포, 시각 workflow 편집기, 고급 RAG와 context 전략의 별도 분해 실험. 사용자 승인된 첫 MVP에 자동 추가하지 않는다.
- 다음 구현은 새 요청 시 시작한다. 아래 기존 승인 지연·동시 시험 조사 이력은 유지하며 이번 제품 방향 문서화가 해당 문제의 해결을 뜻하지 않는다.

## 현재 후속 — 스케줄링 연결 후 남은 관측 영향 (2026-11-28)

- [최신 조사](../m7-a3-output-validation.md#2026-11-28-스케줄링-직접-연결과-관측-영향-대조)에서 승인 96/직전 출력·표식 801개와 Running/Runnable/Preempted/Blocked 구간을 직접 연결했다. 스케줄링 전용 전체의 최대는 40.236ms이고 **과거 250ms 초과는 미해결**이다. 전체 9실패/17 issues를 낮은 p99나 표식 완전성으로 닫지 않는다.
- 계측 자식 상속 오류를 수정했지만 추적 조건의 별도 동시 실패가 남았다. 같은 계측/gate의 무커널 전체는 stdin 1실패이며, 계측 제거 뒤 관련 62와 stdin·격리 터미널 2시험은 통과했다. 단독 통과로 동시 stdin 원인을 확정하지 않는다. 제품/시험 변경 0, 자료는 `.build/diagnostics/p99-scheduling-20261128`이다.
- 실제 초과에서 같은 시간축의 관측이 필요하다. 다음 실행 전에는 추적이 spawn/XPC/협동 실행에 미치는 영향을 작은 대조로 분리하거나 더 낮은 영향의 수집 경계를 검증한다. 동일 전체 추적 반복·임의 부하 증대·검사 생략·기준 완화는 하지 않는다. 기존 실제 모델/실기/개인 자료/서비스/비용/게시 보류를 유지한다.

## 새 세션 재개 요청 — 실제 초과와 CPU 구간 연결 (2026-11-28)

사용자가 실제 250ms 초과 순간의 승인·직전 출력과 CPU 실행·대기를 연결하는 남은 조사를 새 채팅에서 요청했다. 원인이 확인되면 최소 수정·검증까지 진행한다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--실제-250ms-초과와-cpu-실행대기-연결-2026-11-28)를 따른다. `b042386` 위 문서 4개 미커밋과 진단 자료를 보존하며, 작은 관측 대조부터 시작한다. 기존 실제 모델/실기/개인 자료/서비스/비용/게시 보류와 원래 250ms·보호 검사를 유지한다. 아래 결과는 직전 조사이며 새 세션의 관측이나 해결로 간주하지 않는다.

## 현재 후속 (2026-11-28)

- 백업 조회 경쟁을 실제 승인 부하와 작은 대조로 연결했다. 기본 전체 계측은 553 통과·2 건너뜀, 최대 p99 103.436ms로 **과거 250ms 초과는 여전히 미해결**이다. 백업 잠금 대기는 같은 호출에서 확인했지만 저장 연산·COMMIT 지연도 남으며 직접 원인으로 확정하지 않았다. [상세 분석](../m7-a3-output-validation.md#2026-11-28-승인-부하와-백업-조회-경쟁-대조)
- 다음 근거는 실제 초과와 같은 승인·직전 출력의 내부 호출, CPU 실행/실행 큐/차단 경계다. RUNNING 표본·경과-CPU 차이 또는 경쟁 계수만으로 이를 구분하지 않는다. 임시 계측 제거·착수 402개 일치·무계측 관련 62 통과, 제품/시험 변경 0이다. `.build/diagnostics/p99-contention-20261128`에 새 자료를 보존했다. 기존 보호/기준·실행/게시 보류를 유지하며 전체 PASS 반복이나 임의 부하 증대로 과거 초과를 설명하지 않는다.

## 재개 요청 (2026-11-28)

사용자가 남은 250ms 초과 조사와 원인 확인 시 최소 수정·검증을 새 세션에서 진행하도록 요청했다. 누적 89개 변경은 `b042386`에 커밋됐고 push는 하지 않았다. [새 채팅 인계](MASTER_PLAN.md#새-채팅-인계--커밋-이후-남은-250ms-초과-조사-2026-11-28)를 따라 같은 checkout에서 현재 소스로 작은 대조를 설계한다. 백업 조회 잠금·RUNNING 경과와 과거 초과를 직접 연결하는 근거가 남아 있으며, URL 조회 제거와 기존 PASS로 초과 문제를 닫지 않는다. 이번 인계에서는 제품 수정이나 새 시험을 실행하지 않았다.

## 현재 후속 (2026-11-27)

- 보호 검사 내부의 백업 제외 설정 잠금·URL 생성의 메타데이터 잠금을 관측했다. URL 두 곳의 불필요한 종류 조회는 최소 수정했고 실제 조회 수 16,384 → 0을 대조했다. 무계측 관련 62 및 전체 553 통과·실제 CLI 2 건너뜀이다. [상세 근거](../m7-a3-output-validation.md#2026-11-27-보호-내부-잠금-대기와-불필요한-url-메타데이터-조회-제거)
- 과거 250.149292/365.448/320.435ms 초과는 미해결이다. 백업 조회 잠금과 RUNNING 표본의 긴 경과가 남으며, 다음 근거는 실제 초과와 같은 승인·직전 출력의 내부 호출/스레드 관측이다. 검사 캐시·xattr 단순 치환·전체 직렬화·기준 완화는 적용하지 않는다. 로컬 근거는 `.build/diagnostics/p99-protection-20261127`에 보존했고 기존 실행/게시 보류를 유지한다.

## 현재 후속 (2026-11-26)

- 같은 승인·직전 출력에 한정한 SQLite 파일 작업/스레드 표본을 연결했고, 관측 함수 비용도 별도로 측정했다. 두 전체 계측은 553 통과·2 건너뜀이나 250ms 초과는 재현되지 않았다. 보호 검사 69.566ms의 대기 표본에서 내부 호출을 구분하는 작은 대조가 다음이다. [상세 근거와 한계](../m7-a3-output-validation.md#2026-11-26-sqlite-파일-작업과-관측-비용-분리)
- 제품·시험 계측 제거 및 착수 402개 hash/Git 상태 일치 뒤 관련 62 통과다. 현재 미커밋을 보존하며 다음 채팅에서 조사·근거 있는 최소 수정·검증을 계속한다. 실제 모델·Android 실기·서비스/OS/계정·비용·Git 보류는 유지한다. 로컬 수집/분석 자료는 Git 제외 `.build/diagnostics/p99-20261126`에 보존했다.

## 현재 후속 (2026-11-15)

- 승인/선행 출력의 스레드 상태와 시스템 호출을 연결했다. 합성 양성 대조에서 I/O 차단과 CPU 배정 대기를 구분했고 두 전체 추적에서는 250ms 초과가 관측되지 않았다. 초과 표본과 동일 경계에서의 커널 관측은 남아 있다. [커널 추적 기록](../m7-a3-output-validation.md#2026-11-15-승인직전-출력의-커널-호출과-스레드-상태)

## 현재 후속 (2026-11-14)

- PTY 준비/전송 대기와 FD 오탐을 합성 대조 후 수정했다. 최종 전체 동시 553 통과·2 건너뜀·실패 0. FD 누수와 PTY 무진전을 숨기지 않는 대조 및 15초 PTY 상한 근접 표본은 상세 기록을 따른다. [상세 검증](../m7-a3-output-validation.md#2026-11-14-pty-동시-시험과-fd파일-보호-후속)
- 대형 snapshot 시험의 시작 응답 시간 초과는 Git 두 번 캡처를 지연시킨 합성 대조에서 재현했다. 잠금 전 루트 조회로 변경한 뒤 동일 대조가 통과했다. 그보다 큰 부하에서 3초 기한을 또 넘기면 같은 ID의 접수 여부와 응답 경계를 확인한다. [XPC 검증](../m7-a3-client-validation.md#2026-11-14-대형-스냅샷-시험의-시작-명령-응답-지연)
- 초기 백업 제외 쓰기와 ctime 검사의 경합을 합성 동시 부하에서 재현해 fixture를 수정했다. 이전 개별 실패의 쓰기 시각은 미관측이다. [ctime 검증](../m7-a3-output-validation.md#2026-11-14-파일-보호-ctime--초기-백업-제외-쓰기와-검사-경합)
- 승인 초과를 365.448/320.435ms로 새로 관측하고 같은 요청의 actor 진입·저장 구간으로 나눴다. 특정 수정 지점과 이전 250.149292ms의 직접 원인은 미확정이다. 재발 시 같은 승인/직전 출력의 스레드 상태와 커널 호출을 연결한다. 실제 CLI·Android 실기·서비스는 기존 보류를 따른다. [관측 기록](../m7-a3-output-validation.md#2026-11-14-승인-지연-재현--같은-요청의-actor-대기와-저장)

## 재개 요청 (2026-11-14)

사용자가 같은 프로젝트의 새 채팅에서 남은 작업을 이어가도록 요청했다. 터미널 동시 실패 두 개를 우선하고 FD·ctime을 독립 조사한다. 현재 임시 wrapper·계측 패키지·과거 로그가 소실돼 새 합성 검증 환경 확인부터 시작한다. [새 인계](MASTER_PLAN.md#새-채팅-인계--남은-동시-시험의-조사수정검증-2026-11-14)의 범위와 보류 조건을 따른다.

## 현재 후속 (2026-11-05)

- 승인 저장은 전체 동시에서도 첫 표식과 96건을 연결할 수 있다. 과거 250.149292ms의 원인은 미확정이다. [전체 부하 대조](../m7-a3-output-validation.md#2026-11-05-승인-지연-추적과-전체-동시-대조)
- 병렬 XPC 시험의 손상 파일 복원 경합을 재현해 서버 거절 기준으로 수정했다. 최종 전체에서 PTY 대량 출력·부분 쓰기, 전역 FD 수, 파일 보호 ctime이 실패했고 네 함수 모두 단독 통과했다. 자식 종료·수거의 이전 실패도 별도 기록으로 유지한다. [병렬 XPC 검증](../m7-a3-client-validation.md#2026-11-05-병렬-xpc-시험의-파일-복원-시점)
- Happy 비교는 설치 CLI의 정적 지원 표면을 확인했다. 첫 본문 전 양쪽 실행의 실제 도구·훅·지침 및 전송 내용 검증은 남아 있다. 모델 호출 0회. [설치 CLI 검증](../happy-comparison-validation.md#설치-cli-g-p-정적-검증-2026-11-05)

## 현재 후속 — 전체 재검토 (2026-11-01)

- **2026-11-04 window 대조 후속:** [정본](../m7-a3-output-validation.md#2026-11-04-남은-p99--window-수집의-작은-성공과-전체-앞부분-유실)·[현재상태](MASTER_PLAN.md#p99-후속--window-작은-대조-성공전체-앞부분-유실-2026-11-04). 작은2PASS·800/800표식·96승인연결 뒤 전체555개1회는앞부분138개유실(662/800)·533PASS/2SKIP·20시험36issues였다. 경고0도완전성보장아님·과거250.149ms미해결. 다음은지원된원시Actor category+자체POI 후보와명시적writer식별/연결검증이며 아직실제수집검증전이다. window의private타입명때문에기존이름매칭오프라인0/96·0/64, 개인정보설정은바꾸지않는다. 동일전체/window반복·제품추측수정0, 계측제거/402개status동일·최종64PASS3.422초·문서4개만갱신. 새기준 `/tmp/ploc-p99-loss-20261104/final-{hashes.json,status.txt}`·단일agent/기존미커밋/계약/보류유지.

- **2026-11-04 준비 경계 검증/유실 후속:** [준비 경계·유실 정본](../m7-a3-output-validation.md#2026-11-04-남은-p99--전체-시험-전-준비-경계-검증과-시작-표식-유실). 실제 helper의 `Trait.prepare` 대기로 전체 시험 시작전 준비를 검증했다. 음성대조30.008초·시작0개, 양성3/3/2시험PASS지만 표식796/797/796 대800·완전승인95/96이라 이번전체555개0회다. 과거250.149ms/초기유실은미해결. 다음은 준비경계를 유지한 수집유실의 작은 근거 있는 대조이며 제품결함특정전수정·load만지연·전체반복0이다. 계측제거/402개status동일·최종64PASS4.302초, 제품/시험영구변경0·문서4개갱신. `/tmp` wrapper/checkout은 동일내용/동일revision복구·OS/계정/Package변경0이다. 새기준 `/tmp/ploc-p99-ready-20261103/final-{hashes.json,status.txt}`, 기존계약/미커밋/보류·단일agent를 유지하고 누적작업경계에서 사전허용된 같은checkout 새채팅으로 이어간다.

- **2026-11-03 실행 승인/새 인계:** 다음 작업 설명 후 사용자가 “좋아 시작해줘”라고 승인했다. [전체 시험 시작 전 trace 준비 절차](MASTER_PLAN.md#새-채팅-인계--전체-시험-시작-전-trace-준비-절차-검증-2026-11-03)를 작은 대조부터 검증한다. 직전402개/status가 직접 일치했고 이번 새 요청의 fresh 시험/계측/제품·시험 변경은 없다. 준비 경계가 검증되기 전 전체555개를 반복하거나 load만 늦추지 않는다. 과거250.149ms 미해결·직전64 PASS/마지막동시3시험6 issues·기존 계약/미커밋/동기removexattr/보류를 유지한다. 누적 작업 경계라 같은 checkout 새 local/xhigh 단일agent 채팅으로 인계하며 원 채팅은 생성 뒤 편집을 멈춘다. 새 기준은 `/tmp/ploc-p99-ready-20261103-handoff-{hashes.json,status.txt}`다.

- **2026-11-02 runtime 경계 관측/남은 준비 문제:** [정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--기본-actor-runtime-표식과-수집-준비-경계). 단독 승인 96건의 79 enqueue/dequeue·17 fast path를 실제 task/thread/스택으로 연결했다. 기본 동시는 수집 시작이 늦어 대상 표식 0개이며 과거 250.149ms/진입 공백은 미해결이다. 다음은 실제 `swiftpm-testing-helper`의 전체 시험 시작 전 수집 준비를 보장하는 경계부터다. load만 지연시키거나 trace 저장/전체 PASS를 관측 성공으로 대체하지 않는다. 제품/시험 영구 변경 0·계측 제거/402개 동일·최종 64 PASS·3.381초, 마지막 동시 555개·550 PASS/2 SKIP·별도 3시험 6 issues·73.470초다. 복합 수집 실패 21시험 29 issues와 단독 수단 검증을 분리했다. 새 보호기준 `/tmp/ploc-p99-enqueue-20261102/final-{hashes.json,status.txt}`·기존 계약/동기 removexattr/미커밋/보류·단일 agent를 유지한다.

- **2026-11-02 재개 승인/새 인계:** “남은 작업 이어서 해줘” 요청에 따라 [actor 실행 큐/누락 표본 후속](MASTER_PLAN.md#새-채팅-인계--actor-실행-큐-경계와-누락-표본-후속-2026-11-02)을 실행한다. 최대 비겹침 공백11.657ms에 sampler 표본이 없어 runtime enqueue/actor 실행의 관측 경계와 표본 확보 방법부터 확인한다. 직전402개/status 일치, 새 요청의 fresh 실행/계측/제품·시험 수정0이다. 같은 checkout 새 local/xhigh 단일agent로 인계하고 `/tmp/ploc-p99-enqueue-20261102-handoff-{hashes.json,status.txt}`를 새 기준으로 삼는다. 기존250.149ms 미해결·미커밋/계약/보호/보류를 유지한다.

- **2026-11-02 최신 p99 관측:** [승인/스레드 연결](../m7-a3-output-validation.md#2026-11-02-남은-p99--승인-구간과-같은-스레드의-상태-연결)에서 승인본문/commit의 실행가능 상태와 낮은CPU증가를 연결했다. 과거250.149292ms와actor진입공백은 미해결이며 최대공백11.657ms에는timer표본이 없다. 제품/시험영구변경0·계측제거/402개동일·최종관련64PASS, 기본동시555개·551PASS/2SKIP·별도부분stdin/FD2실패2issues다. 다음은runtime enqueue/actor실행전환과공백표본확보방법을 먼저 검토하고, 동일timer반복·추측최적화·host격리·기준완화는 하지 않는다. 새보호기준 `/tmp/ploc-p99-state-20261102-final-{hashes.json,status.txt}`·기존미커밋/동기removexattr/계약/보류·단일agent 유지. 아래 승인은 이번 관측 전 이력이다.

- **2026-11-02 승인된 다음 작업:** 사용자의 “좋아 다음 작업 해줘”에 따라 승인 actor 진입 공백/저장본문 지연과 executor/thread 상태를 직접 연결한다. [새 인계](MASTER_PLAN.md#새-채팅-인계--승인-진입저장-지연과-스레드-상태-연결-2026-11-02)·QUALITY-041을 따른다. 직전402개/status 일치 확인, 새 요청의 fresh실행/계측/제품·시험수정0이며 인계 맥락3개만 갱신했다. 과거250.149292ms·별도실패·기존미커밋/동기removexattr/보호·모든보류를 유지하고 같은checkout 새local/xhigh 채팅에서 단일agent로 바로 이어간다. 새 보호기준은 `/tmp/ploc-p99-state-20261102-handoff-{hashes.json,status.txt}`다.

- **2026-11-02 최신 p99 반환 경계:** [Git 정리/호출 재개 분해](../m7-a3-output-validation.md#2026-11-02-남은-p99--git-정리와-호출-재개-구간-분해)에서 긴 후반 구간은 자식 처리 함수 반환 뒤에 집중됐다. 이 구간을 Git 결과 처리/FD 정리의 CPU 부하로 세지 않는다. 두 계측동시의p99는모두250ms미만이며 과거250.149ms는 미해결이다. 각각555개·551PASS/2SKIP·별도2시험실패(2/7issues), 계측제거/재빌드 후관련64PASS·3.483초, 제품/시험영구변경0이다. 다음은 승인 자체의 actor 진입 공백/본문 지연과 같은 순간의 executor/thread 상태 연결이다. 새 보호기준 `/tmp/ploc-p99-return-20261102-final-{hashes.json,status.txt}`·동기removexattr 시험·기존미커밋/계약/보류를 유지하며 전체PASS 반복/추측 최적화로 닫지 않는다. 아래는 이전 이력이다.

- **2026-11-02 최신 p99 후속:** [실제 단계 연결](../m7-a3-output-validation.md#2026-11-02-남은-p99--실제-git저장-단계-연결)은 보정 p99 67.106/55.064/30.892ms로 비초과이며, 250.149ms 원인은 미해결이다. Git/준비 큐/journal 단계를 연결했으나 종료 관측 뒤 결과 처리/FD cleanup/worker 반환/호출 task 재개가 남은 관측 경계다. [새 인계](MASTER_PLAN.md#새-채팅-인계--p99-실제-단계-연결-후-git-종료재개-경계-2026-11-02)에서 가설 하나의 작은 대조를 이어간다. 첫 계측의 Testing 의존성 오류는 제거·무효 분리했다. 보정 기본 동시 555개·552 PASS/2 SKIP·부분 stdin 1 issue, 최종 관련 62 PASS다. 제품/시험 영구 변경은 0이며 최신 동기 removexattr 시험과 기존 미커밋/보류를 보존한다. 아래는 이전 이력이다.

- **2026-11-02 현재 승인된 작업:** 남은 p99 250.149292ms 초과의 실제 실행 단계 조사를 시작한다. [새 인계](MASTER_PLAN.md#새-채팅-인계--남은-p99의-실제-실행-단계-조사-재개-2026-11-02)·QUALITY-041을 따라 Git/출력/저장 구간을 연결하고, 가설 하나의 관측으로 근거가 확인되면 최소 수정·회귀/기본 동시 검증까지 진행한다. 기존402개/status 일치를 확인했으며 이번 요청의 fresh실행/계측/제품·시험 수정은 아직 없다. 직전 백업 제외 시험 수정과 모든 미커밋/보호/보류를 유지하고 같은 checkout 새 local/xhigh 채팅으로 이어간다. 아래는 완료/이전 이력이다.

- **2026-11-02 백업 제외 복구 시험 후속 완료:** 지연된 false 설정이 제품의 복구/commit 뒤 실제 속성을 다시 지우는 경합을 관측했고, 손상 주입만 동기 `removexattr`로 수정했다. [현재 상태](MASTER_PLAN.md#백업-제외-복구-시험--손상-주입-경합-수정회귀-완료-2026-11-02)·[상세 근거/한계](../m7-a3-output-validation.md#2026-11-02-백업-제외-복구-시험--지연된-속성-해제와-동기-손상-주입)·QUALITY-042를 따른다. 제품/기준 변경0, 단독2/독립32사례/최종 관련62 PASS, 복구 생략 음성 대조8 issues다. 동일 journal 반복의 손상 전제 실패는 별도 기록했다. p99 250.149292ms와 ctime·부분stdin/FD/병렬projection·비교대기는 여전히 별도 미해결이며 기존 변경/보호/보류를 유지한다. 아래는 이전 조사 이력이다.

- **현재 p99/별도 재현 실패:** [실제 초과 후보·시각 관측](../m7-a3-output-validation.md#2026-11-01-남은-p99--실제-초과-로그의-후보-집합과-시각-관측) 후에도250.149292ms 원인은 미해결이다. 과거 출력상123후보·새 승인96시각을 수집했고 새p99는89.112/56.262/46.385ms다. 새 최대의교집합112개 중37개가fixture큐 대기였지만 과거 실패에서 배제하지 않는다. 제품/시험 변경0·계측 제거/402개 동일. **별도 파일보호 복구시험은 관련62개에서3 issues, 단독2개에서도4 issues로실패**했으므로 독립 원인 조사가 남는다. 계측 전체의ctime/FD와 이전부분stdin/병렬projection/비교대기도 구분한다. p99의 다음 관측은 후보의실제Git/출력/저장 단계이며 무가설 전체PASS·작은고정부하 반복·근거없는수정0이다. 아래는 이전 이력이다.

- **현재 승인된 다음 작업:** 실제 p99 초과 당시의 동시 시험 집합/구간부터 좁혀 조사하고, 근거가 확인되면 최소 수정과 회귀·기본 동시 검증까지 진행한다. [새 인계](MASTER_PLAN.md#새-채팅-인계--실제-p99-초과의-동시-시험-집합구간-조사-2026-11-01)의250.149292ms 원본 실패 로그부터 읽고 수정 전276.333334ms 사건은 분리한다. 새 요청 뒤 fresh실행/계측/수정은 미착수다. 고정8journal 대조나 최종PASS로 미해결을 닫지 않는다. 기존 미커밋·원본계약·다른 실패/보류를 보존하며 같은 checkout 새 local/xhigh 채팅에서 이어간다. 아래는 이전 조사 이력이다.

- **현재 승인된 잔여 작업:** [생산자 단계 정렬 대조](../m7-a3-output-validation.md#2026-11-01-남은-p99--생산자-단계-정렬-대조)는6단계 모두 실제 출력/승인이 겹쳤지만,250.149292ms 초과 원인은 미해결이다. 고정8journal 부하를 같은/다른 프로세스에 배치한 쪽 사이에 일관된 악화가 없었고, 전체555개 부하/기본 임시 환경을 재현한 것은 아니다. 제품/시험 변경0·임시시험 제거·관련62PASS, 최종 기본 동시555개·550PASS/실제CLI2SKIP·별도3시험6 issues·79.163초·p9978.867/37.303/50.970ms다. [현재 상태](MASTER_PLAN.md#남은-p99--생산자-단계-정렬-대조-후-미해결-2026-11-01)·QUALITY-041을 따른다. 다음은 실제 초과 시점의 동시 시험 집합/구간을 좁힐 관측 설계다. 작은 부하/전체PASS 반복·무근거 최적화/host격리·기준완화로 닫지 않는다. 부분stdin/FD/병렬projection·비교 대기는 별도이며 기존 미커밋/보류를 보존한다. 아래는 이전 조사 이력이다.

- **현재 승인된 잔여 작업:** p99의 일부 구간에서 스케줄링 지연 기여를 직접 관측했지만, 250.149292ms 초과 원인은 미해결이다. 이번 제품/시험 변경0·임시 계측 제거·관련62 PASS, 최종 기본 동시555개·552 PASS/실제CLI2 SKIP·별도 부분 stdin1실패·79.361초·p99 105.768/64.575/92.154ms다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--남은-p99의-스레드-상태-대조-후-미해결-2026-11-01)·[정본](../m7-a3-output-validation.md#2026-11-01-남은-p99--스택동시-프로세스스레드-상태-대조)·QUALITY-041을 따른다. 다음은 생산자 단계가 실제 겹치는 작은 대조 하나다. 전체 PASS 수집·무근거 최적화·host 격리·기준 완화로 닫지 않는다. 비교/FD/부분 stdin/병렬 projection은 별도다. 기존 미커밋/보류를 보존하고 같은 checkout의 새 채팅 생성 뒤 원 채팅은 편집을 멈춘다. 아래는 이전 인계 이력이다.

- **현재 승인된 잔여 작업:** 파일 보호의 불필요한 반복 쓰기를 최소 수정하고 원본RED/관련62 PASS·최종 기본 동시555개(553 PASS/실제CLI2 SKIP·81.495초·exit0)를 확인했다. 최종p9955.282/98.857/55.103ms지만 같은 수정의 앞선 무계측 동시에서250.149292ms 초과가 있었으므로 간헐 지연 원인은 미해결이다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--파일-보호-쓰기-최소-수정-후-남은-p99-지연-2026-11-01)·[정본 상세](../m7-a3-output-validation.md#2026-11-01-승인-저장-p99-재초과--파일-보호-쓰기-후속)·QUALITY-041을 따른다. 다음은 경과/CPU 차이를 syscall·lock·OS scheduling으로 나누는 작은 대조다. 무가설 전체 재실행·최적화 추가/기준 완화로 닫지 않는다. 비교/부분stdin/FD/병렬projection 실패는 별도로 보존하며 최신PASS가 과거 실패의 원인 해결은 아니다. 기존 미커밋/보류를 유지하고 같은 checkout 새 채팅 생성 뒤 원 채팅은 편집을 멈춘다. 아래 승인/인계는 착수 전 이력이다.

- **현재 승인된 다음 작업:** 승인 저장 p99 재초과부터 조사·최소 수정·회귀/기본 동시 검증을 진행한다. 기본 동시 생산자1 276.333334ms/기존250ms 초과, 축소2개PASS가 현재 근거다. 이번 새 요청의 fresh 단독/계측/원인/수정은 아직 없으며 [최신 인계](MASTER_PLAN.md#새-채팅-인계--승인-저장-p99-재초과-조사최소-수정-2026-11-01)·QUALITY-041을 따른다. 비교 상태 대기 실패는 별도로 유지하고 이번 p99와 함께 고치지 않는다. 기존 launcher/단일쓰기/제어우선순위/실제겹침·내구성/receipt/FD 방어·미커밋/보류는 유지한다. 같은 checkout 새 채팅 생성 뒤 원 채팅은 편집을 멈춘다.

- **launcher 준비 실패 후속 완료:** 만료 뒤 READY가 남아 있어도 살아 있는 identity가 없는 경계를 원본1 issue RED로 고정했다. 제품 방어를 유지하고 timeout 시험만 실제 종료/READY/늦은GO EPIPE/exit124/수거/marker0으로 수정했다. 관련48 PASS·기본 동시 대상0.374초PASS다. [최신 완료](MASTER_PLAN.md#launcher-준비-실패--만료된-ready의-시험-관측-순서-수정-2026-11-01)·[상세 검증](../m7-r1-g0-validation.md#2026-11-01-등록-launcher-준비-실패-후속)·QUALITY-040을 따른다. 아래 승인/인계는 수정 전 이력이다.
- **최신 남은 별도 조사 후보:** 기본 동시553개는549 PASS/실제CLI2 SKIP·p99 276.333ms/기존250ms 초과와 합성 비교 provider 상태 대기2시험2 issues·97.689초다. 축소2개는PASS·2.422초(p99 38.609/31.407/29.499ms)지만 원인/해결은 이번 범위에서 확정하지 않았다. 임시 계측 전체의 burst/비교/전역FD6시험8 issues·과거 출력 page/부분 stdin도 비재현만으로 닫지 않는다. 제품/timeout/receipt·소유 자식/FD·기존 미커밋/실제 CLI/개인/서비스/비용/Git 보류는 유지한다.

- **현재 승인된 다음 작업:** 사용자가 남은 launcher 준비 실패부터 조사·최소 수정·회귀/기본 동시 검증을 요청했다. `RegisteredManifestTests.registeredGateTimeoutAndClosedGateHaveNoEffect`의 기본 동시1 issue/0.146초·축소PASS0.089초부터 확인한다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--launcher-준비-실패-조사최소-수정-2026-11-01)·QUALITY-040을 따르며 새 단독·원인·수정은 아직 없다. 같은 checkout 새 local/xhigh 채팅에 인계하고 원 채팅은 생성 뒤 편집을 멈춘다. 아래 승인 출력 완료·기존 변경·검사·실제 CLI/개인/서비스/비용/Git 보류는 유지한다.

- **승인 출력 후속 완료:** 화면 refresh 중첩/출력 읽기 생략·승인 선공개와 snapshot 이후 이벤트 소비를 수정했다. 4페이지 예산·1MiB cache·기존 timeout/기대·provider/receipt를 유지하며 실패/취소 복구·purge 즉시 반영을 확인했다. 신규6개 원본5개 실패/10 issues→수정6 PASS, 기본 동시553개에서 대상 로컬/XPC·신규6개·p99/handoff PASS, release3제품/서명/strict 검증 exit0이다. [최신 완료](MASTER_PLAN.md#승인-출력-projection--최소-수정회귀기본-동시-검증-완료-2026-11-01)·QUALITY-039를 따른다.
- **남은 별도 조사 후보:** 전체 기본 동시553개는548 PASS/실제CLI2 SKIP·launcher 준비/정체성1개와 비교 상태 대기2개 실패·96.042초다. 축소62개에서 앞선3개는 PASS, 전역FD1 issue(단독PASS)가 별도로 발생했다. [상세 시험명·로그](../m7-a3-output-validation.md#2026-11-01-승인-출력-projection-후속)를 따라 각각 작은 재현부터 조사한다. 이번 비재현만으로 과거 burst/출력 page/부분 stdin을 영구 해결로 닫거나, 다른 실패를 승인 출력/p99/handoff와 같은 원인으로 묶지 않는다. 기존 미커밋·보호·보류는 유지하며 아래 후보/인계는 이전 이력이다.

- **출력 p99 후속 완료/다음 조사 후보:** 단일 이벤트 인코딩·INSERT와 실제 제어 우선순위/출력 시작 조건을 반영했다. 원본10 issues RED→새2개·관련51 PASS, 최종 기본 동시547개에서 p99 85.095/137.235/26.207ms·겹침 검사 PASS, release3제품/서명/strict 검증 exit0이다. 전체는539 PASS/실제CLI2 SKIP·6시험10 issues로 미통과다. [최신 결과](MASTER_PLAN.md#출력-승인-p99--단일-이벤트-쓰기실제-제어-우선순위-검증-2026-11-01)·[상세 검증](../m7-a3-output-validation.md#2026-11-01-출력-승인-p99-후속)을 따른다. 다음 작은 조사 후보는 단독 useXPC=false에서1 issue/2.037초로 재현된 승인 출력 `BEFORE_APPROVAL` 관측이다. 비교 상태 대기·Codex burst·출력 page·부분 stdin·전역 FD도 별도로 남는다(FD 단독은 PASS). 이번 범위를 넓혀 수정하거나 동일 원인으로 단정하지 않았다. 기존 미커밋·250ms/생산량·내구성/소유 자식/FD 방어·실제 계정/개인/서비스/비용/Git 보류는 유지하며 아래 인계들은 이전 이력이다.

- **handoff 수신 수정·관련/대상 기본 동시 회귀·release 완료:** 같은 PTY/TerminalView를 유지한 앱 소유 nonblocking read와 격리 회귀10개를 추가했다. 원본1 issue RED 뒤 관련25 PASS, 최신 기본 동시545개에서 handoff30.436초·신규10개는 PASS다. 전체는 별도 p992·비교 상태 대기1·승인 출력 관측1 issue/81.129초·exit1이며 전체 동시 안정성 완료가 아니다. 최종 전체 순차는542 PASS/실제CLI2 SKIP·별도 승인 출력 관측1 issue/350.078초·exit1이고 release3제품·앱/helper 서명/strict 검증은 exit0이다. 다음 후보는 남은 p99/비교/승인 출력 관측이며 원인·최소 재현부터 구분해 조사한다. [최신 결과](MASTER_PLAN.md#handoff-수신--기본-worker-정체-제거와-격리-회귀-2026-11-01)·QUALITY-037을 따르고 아래 제품 수정0 인계는 이력으로 읽는다. 기존 미커밋·XPC 완료/방어·실제 CLI/모델/개인/USB/서비스/비용/Git 보류를 보존한다.

- **현재 다음 작업/작은 RED 확보:** 기본 worker8개 명시 점유→child print 완료/기본 sentinel 정체/화면 출력 없음의1 issue RED를 원본에서2회 확인했고, 동일 gate의 readiness→직접 read 임시 대조는0.206초 PASS였다. 최종 제품/시험/의존성은 모두 복원, 원본 handoff1 PASS3.638초다. 다음은 이 근거로 영구 수신 최소 수정·다른 suite에 간섭하지 않는 회귀·관련/기본 동시 검증이다. reader QoS/IO target 개별 수정은 실패했고 둘 다 높인 PASS도 기본 worker 정체를 제거하지 않아 채택하지 않는다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--handoff-기본-worker-정체의-작은-red직접-읽기-대조-green-2026-11-01)·[QUALITY-037](decisions.md#quality-037-다음-작업으로-handoff-동시-대기-실패-조사수정)를 우선하며 아래 원인 미확정 인계는 이전 이력이다. 영구 제품/시험 수정0이고 XPC/기존 미커밋·보류 조건은 유지한다.

- **현재 다음 작업(진행 중/미완료):** handoff 출력 전달 지연의 정확한 정체 위치/원인→결정적 회귀→최소 수정/검증을 이어간다. 계측 전체535개에서 Codex→Claude 검토, Runtime+대상236개에서 Claude 원 세션 수정의 출력 대기 timeout을 재현했고 별도236개 대조에서 print 완료→SwiftTerm reader callback 약5.347초 지연을 확인했다. 부분18/37/61/63/103개와 유휴 대조는 통과했으나 해결은 아니다. 모든 임시 제품/시험 계측을 복원하고 보호397개 일치·원본 단독1 PASS5.075초를 확인했다. 제품/시험 영구 수정0, 맥락3개만 갱신하고 새 local/xhigh 채팅으로 이어간다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--handoff-출력-전달-지연-경계-확인원인-미확정-2026-11-01)·[QUALITY-037](decisions.md#quality-037-다음-작업으로-handoff-동시-대기-실패-조사수정)를 따른다. 기존6초 대기/방어·XPC 완료/미커밋 변경/보류를 유지하며 p99·비교 상태 대기·과거 FD/PTY 원인은 합치지 않는다.

- **XPC 대상 수정·회귀 검증 완료:** 긴 integrate가3초 IPC deadline을 넘는 경계를 실제 Git FIFO의 connectionLost RED로 고정하고, XPC durable 접수/기존 receipt 완료 조회를 분리했다. 로컬 execute의 실제 완료·오류·Git 취소는 보존한다. 새5개/관련61개 PASS, 기본 동시535개/4 issues에서 projection·QoS/drain/큰 snapshot과 새 회귀는 PASS다. 전체 순차533 PASS/실제CLI2 SKIP·실패0·exit0·380.359초, release3제품·앱/helper 서명/strict 검증도 exit0이다. 보호397개 중 의도13경로(실제12파일+기존 iOS 링크1)만 변경됐다. [최신 결과](MASTER_PLAN.md#xpc-후속--긴-병렬-명령의-접수완료-분리-2026-11-01)·[QUALITY-036](decisions.md#quality-036-xpc-connectionlost-조사수정-승인과-인계)를 따른다. 별도 handoff1/p992/합성 비교 대기1 issue는 미해결이며 XPC와 합치지 않는다. fixture4개 제한·timeout 연장·기대값 완화·무근거 재전송 없이 기존 async fixture/기존 미커밋 변경과 실제 CLI/모델/개인 자료/USB/G6/서비스/비용/Git 보류를 유지한다.

- **완료:** Runtime Claude staleRevision은 cursor/lease 단독 계측에서 지연 UTF-8 출력의 revision5→6과 expected5 거절로 확인했다. 제품의 정상 방어는 유지하고 테스트의 출력 관측 경계를 수정했다. 파일 신호 회귀로 stale 거절/receipt 없음/키 효과0/sequence 미소비를 확인했고 관련32개와 cursor 양 크기/lease/새 회귀10회가 통과했다. 전체 순차527개 집계는525 PASS/2 SKIP·실패0이고 기본 동시에서도 ClaudePTYTests 전체 PASS다. [QUALITY-035](decisions.md#quality-035-runtime-claude-stalerevision-조사수정-승인과-인계)·[최신 결과](MASTER_PLAN.md#runtime-claude-stalerevision--출력-경계-동기화-2026-11-01)를 따른다. 기존 미커밋 burst·Happy·모바일/G6·DB 수정과 실제 CLI/모델/USB·Git 게시 보류를 유지한다.

- **burst 전달 수정·대상 동시 회귀 완료:** pipe bytes와 준비 알림을 분리한 배치·12MiB 유지/파싱 중 비용·32프레임 양보를 구현했다. 느린 소비500조각의 순서 보존과 실제 RPC500토큰/승인/완료/EOF를 분리하고 기존 RPC5초를 유지했다. 임시32조각 유실 변이는3조건 RED, 복원 뒤 대상 GREEN이며 기본 동시 전체2회에서도 burst/PTY는 PASS다. PTY 고유 실패는 미재현이므로 별도 제품 수정 완료로 주장하지 않는다. [당시 결과](MASTER_PLAN.md#burst-전달-지연-수정pty-동시-회귀-검증-2026-11-01)·[QUALITY-034](decisions.md#quality-034-burstpty-동시-출력-실패-조사수정-승인)를 따른다. 당시 전체 순차523 PASS·2 SKIP·별도 Runtime Claude staleRevision1실패, release build/서명은 exit0이었다. 위 출력 경계 동기화가 현재 결과이며 아래11 issues는 착수 전 기록이다.

- **완료:** [QUALITY-033](decisions.md#quality-033-전체-재검토-뒤-저장소-경로-교체-회귀-우선)의 DB 교체 뒤 읽기/접수 차단 누락. root/main DB identity 고정으로 부하 없는 폴더 교체 RED 7 issues→집중 2개/새 시험 6조건 GREEN을 확인했다. 전체 순차522 PASS/2 SKIP·release build/서명 exit0이며 기본 동시의 DB 기존/신규 회귀도 통과했다. 명령과 실제 로그는 [MASTER_PLAN](MASTER_PLAN.md#현재-정본--재검토와-다음-작업-2026-11-01)에 있다.
- **다음 후보:** 이번 최종 기본 동시527개/12 issues는 XPC drain/큰 snapshot·병렬 projection, 출력 p99, 경험/비교 provider 상태 대기,900KB 출력 UNKNOWN/빈 page다. 실패 시험 이름은 모두 직전 동시 로그에도 존재하지만 원인이 같거나15→12가3건 해결이라는 뜻은 아니다. burst/RPC/PTY는 이번에도 통과했다. 제품 timeout 연장이나 전체 suite 직렬화로 해결했다고 처리하지 않는다.
- 이전 DB 직후 동시524개/11 issues와 burst 직후526개/7·15 issues의 snapshot/FD·승인 출력 관측 실패도 이력으로 유지한다. Runtime Claude fixture 경합은 위 최소 수정으로 닫았으며, 나머지 항목과 실제 UI/모델/기기 검증은 구분한다.
- **별도 보류:** 실제 CLI G-P/모델·가치 실험, Android USB/G6는 명시 재개 전까지 실행하지 않는다. 비교 기능의 T0~T8 구현은 완료된 상태이며 과거 인계를 새 미완료로 읽지 않는다.

## 이전 세션 기록 (2026-10-30 이하)

- 2026-10-30 Happy 최종: **T0~T8 구현·무모델 검증 완료**. [최종 기록](../happy-comparison-validation.md)의 전체 Swift521 PASS·실제CLI2 SKIP·실패0(523개 집계, 292.292초)·마지막 UI Workspace18개 통과, release build/서명과 합성 native를 확인했다. 읽기 위치·⌥ 후보 전환·⌘F 실제 검색·인용 focus/높이·200%·긴 이력·손상 차단/read-only Quit를 마쳤다. 설치 CLI G-P/실제 모델·가치 실험은 별도 미입증·미승인으로 차단하며 구현 승인을 다시 요구하지 않는다. 기본 동시 실행17 issues는 후속 안정성 이슈로 남기고 순차 통과와 구분한다. 기존 모바일/G6·USB/개인/OS/비용/Git 보류와 보호10개 hash를 유지한다. 아래 단계별 ‘미완료/인계’는 당시 이력이다.

- 후속(구현 차단 아님): 기본 동시 전체 회귀의 output p95/child·pipe 대기/DB 교체 거절 기대 등17 issues는 순차2회에서 재현되지 않았다. 각 세부 원인은 확정하지 않았고 제품 timeout·기존 테스트 기준/CI를 완화하지 않았다. 병렬 안정성·정밀 대표 크기/VoiceOver/고대비·실제 사용자 U1~U9 측정은 후속이며, root Swift 합성 검증을 모바일 실기/설치 CLI 지원으로 확대하지 않는다.

- 2026-10-30 Happy 최신: [T7 주요 구현·검증](../happy-comparison-validation.md)으로 단일 owner/UI·실제 source drift·판단 미확인 잠금/저장 확인·손상 기록의 안전 열람·Quit 합산·비교 읽기 전용/native fixture를 연결했다. 비교 집중104개·기존 화면39개·실제 fixture 생성1개 통과다. **T7 잔여 keyboard/읽던 위치/인용 UX와 T8 전체 Swift/build/native/README/롤백은 남아 있으며** [최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t7-잔여-uxt8-최종-검증-2026-10-30)에서 이미 승인된 작업을 끝까지 계속한다. 설치 CLI/G-P·개인/모바일/G6/OS/비용/Git 보류는 유지한다.

- 2026-10-30 Happy 최신: [T6 실제 구현·검증](../happy-comparison-validation.md)으로 비교 전용 synthetic provider·G-P 차단·allowlist metadata/claims 저장을 추가했다. 전체 비교 집중83개·기존 provider/등록/정책30개 통과이며 **T7~T8 UI/실제 drift·판단/Quit/read-only native·전체 Swift/build/문서/롤백은 미완료**다. [최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t7t8-순차-구현-2026-10-30)에서 기존 승인대로 끝까지 계속한다. 설치 CLI/빈 cwd G-P 증거·실제 모델/개인/모바일/OS/비용/Git 보류와 기존 경계는 유지한다.

- 2026-10-30 Happy 최신: [T5 실제 구현·검증](../happy-comparison-validation.md)으로 비교 엔진/선행 intent·취소/timeout/UNKNOWN·복구 자동효과0·판단 API를 추가했다. 집중69개·기존 경계15개 통과이며 **T6~T8 provider/UI/실제 drift 관측·전체 검증은 미완료**다. [최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t6t8-순차-구현-2026-10-30)에서 기존 승인대로 끝까지 계속한다. 실제 G-P·모델/개인/모바일/Git 보류·기존 경계를 유지한다.

- 2026-10-30 Happy 최신: [T4 실제 구현/검증](../happy-comparison-validation.md)으로 별도 sidecar·receipt·원문 보존/저장만 재시도와 입력 load/copy를 추가했다. 집중40개·기존 등록/저장/lease13개 통과이며 **T5~T8 engine/provider/UI/전체 검증은 미완료**다. [최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t5t8-순차-구현-2026-10-30)에서 이미 승인된 구현/무모델 검증을 계속한다. 실제 G-P·모델/개인/모바일/Git 보류·기존 경계를 유지한다. 이전 미구현/승인 대기 문구는 당시 이력이다.

- 2026-10-30 Happy 최신: [T2/T3 실제 구현·검증](../happy-comparison-validation.md)으로 입력/private bundle·strict parser·byte 인용/기계 위치 정렬을 추가했다. 집중26개·기존 수집/lease23개 합성 통과이며 **T4~T8 store/engine/adapter/UI/전체 검증은 미완료**다. [최신 최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t4t8-순차-구현-2026-10-30)에서 기존 승인을 이어 순차 구현하며 추가 설계/구현 승인 대기를 만들지 않는다. 실제 G-P/모델·개인 자료·모바일/G6·Git 보류와 기존 경계를 유지한다.

- 2026-10-30 Happy 최신: [Claude v3 PASS](../happy-comparison-ui-ux-claude-v3-review.md)·[T0/T1 실제 구현/집중6개 통과](../happy-comparison-validation.md)를 확인했다. 다음은 [최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t2t8-순차-구현-2026-10-30)의 **T2~T8 순차 구현·합성 검증**이며 제품 전체 완료는 아니다. G-P 미검증/실제 전송 차단·기존 lease/journal/mobile 경계와 별도 G6 변경을 유지한다. 아래 재검토 대기는 당시 이력이다.

- 2026-10-30 Happy 후속: [v2실제재검토](../happy-comparison-ui-ux-claude-v2-review.md)는 한도 갱신 뒤 정상 종료/NEEDS_CHANGES였고 [설계v3](../happy-comparison-ui-ux-design.md)에 필수7건을 반영해 집중 재검토 중이다. [검증기록](../happy-comparison-validation.md)의 최신 단계를 우선하며 아래 v2 미실행은 이력이다. 제품은 아직 미착수·실제 G-P는 미검증이고 이미 승인된 T0~T8 순차 구현/합성 검증을 계속한다.

- 2026-10-30 Happy 최신: [공식5서비스 UI/UX설계v2](../happy-comparison-ui-ux-design.md)·합성 시안·[Claude1차 검토/지적 반영](../happy-comparison-validation.md)을 마쳤다. v2 재검토는 구독 한도로 미실행(02:40 KST reset 보고), 제품 미착수다. [새 인계](MASTER_PLAN.md#새-채팅-인계--happy-설계-재검토-후-구현-2026-10-30)에 따라 같은 checkout 새 채팅에서 재검토→필수 반영→이미 승인된 구현/합성 검증까지 계속한다. 기존 기술 계약/G-P·실제모델/개인자료·모바일/비용/Git 보류를 유지한다. 아래 과거 구현 미승인은 추가 지시 이전 이력이다.

- 2026-10-30 [승인 대기 조사 후속](../m7-mobile-workspace-g6-validation.md#승인-대기-정체-조사--2026-10-30-후속): **사용자가 USB 시험을 보류했고 연결 대기를 중단했다. 명시 재개 전 물리 시험을 실행하지 않는다.** 호출 흐름·같은 authority/키의 승인/권한 분리·대기 취소/거절의 합성 시험을 확인했으나 최초 native 정체는 미재현/원인미확정·제품 수정0이다. JVM62+22/Mac관련9/PairingCore34/TLS loopback/driver5·APK/lint를 확인했다. 실제 ViewModel 물리5조건 시험은 추가했지만 미실행이다. 재개 뒤5조건과 최초 endpoint/전체 지문·수명 타이밍·잔존 시험 자료 정리를 확인한다. [REMOTE-032](decisions.md#remote-032-승인-대기-정체의-새-세션-조사수정)·기존 모바일/Happy·모델/OS/Git 보류를 유지한다.

- 2026-10-30 Happy 상세 계획 작성 후: [계획의 기본 결정/가정/열린 항목](../happy-comparison-implementation-plan.md#12-기본-결정가정열린-항목)을 따른다. 다음은 계획 검토/별도 구현 요청이며 제품 미착수다. 설치 CLI tool0·자동 지침·effective model/effort 검증(G-P), 작은 committed 묶음의 실제 가치/초기 상한·실험 예산은 미확인이다. dirty 입력·도구 탐색·자동 평가/의미 병합·수정/모바일/경험 연결은 후속이고 별도 G6 기록은 보존한다.

- 2026-10-30 별도 Happy 비교 기능 계획: [HARNESS-031](decisions.md#harness-031-happy-제안의-claude-검토와-비교-기능-계획-인계)·[Claude 취합/로컬 대조/인계](../happy-harness-review.md). 새 local/xhigh 채팅에서 후보2+사람 비교의 상세 계획만 작성한다. 첫 gate는 불변 입력/배타 lease/실제 provider 읽기 권한이며, 이후 실행/형식/근거/사람 판단 상태·저장/취소/UNKNOWN·무모델 fixture와 실제 검증 gate를 구체화한다. 자동 평가자/의미 병합·프리셋/DSL·모바일·경험 자동 승격·원 세션 수정 실행은 후속이다. 제품 구현·모델 비교 실험·Git 승인은 없으며 아래 별도 G6 실기 작업을 대체하지 않는다.

- 2026-10-30 G6 후속: [실제 물리 LAN 자동 계측2 통과](../m7-mobile-workspace-g6-validation.md). Keystore/조회·응답·중단 권한/새 프로세스 receipt만 복구/OFF·재시작·회수와 native 카메라→목록·최종 조회·회수 뒤 차단·재시작OFF/정상Quit2회를 확인했다. 첫 승인 대기 정체는 재스캔으로 복구됐지만 원인미확정이다. 마지막 창 숨김/재표시·카메라 초점10+10/권한 거부·취소/TalkBack·실제 CLI/모델·개인 프로젝트가 남는다. USB 분리로 첫 실패의 phone 전용 시험 메타데이터 정리는 추후 확인한다. 아래 전체 G6 미실행은 이전 상태다.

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
