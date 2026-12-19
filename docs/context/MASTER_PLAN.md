# Master Plan — ploc-desktop

> Last Updated: 2026-12-16

## Current State

### Desktop P1 · 새 작업의 폴더와 CLI 확인 (2026-12-14)

[첫 작업 입력 검사](../desktop-p1-1-baseline.md#new-task-setup-p1)를 적용했다. 잘못된 경로를 고쳐도 이전 오류가 남고 CLI가 없으면 실행 전에 실패 작업 1건을 저장하던 문제를 재현했다. 릴리스 `2a8f00b4bd82`에서 잘못된 입력·권한 거부·폴더 및 CLI 이동 때 작업 0건, 복구 후 직접 제출 때 원래 목표로 정확히 1건을 확인했다. 관련 시험 58개, 릴리스 빌드·서명 검증이 통과했다.

Workflow 99개 추가 결합 시험은 98개 통과, [관측 반복 시험](../../tests/PlocRuntimeTests/WorkflowObservationTests.swift#L76) 1개 실패다. 동일 기준 단독 실행은 0.430초에 통과했다. [이전 공유 4초 문제](../workflow-mvp-validation.md#L794)와 같은 양상이지만 원인은 미확정이다. 시험 시간 제한과 Workflow 코드는 이번 P1에서 바꾸지 않았다.

### Desktop 앱 셸 통일 S1 · 구현, 회귀 미통과 (2026-12-16)

[공통 셸과 실측](../desktop-shell-design.md#s1-실측-2026-12-16)에 작업·기록 목록을 옮겼다. 1100/1320×860pt 네이티브 측정 10건에서 첫 행·툴바 좌표 차이 0pt, 폭 260pt, 접기·펴기와 기록 하단 배치를 확인했다. 최종 작업 3개·Workflow 4개 네이티브 회귀, 릴리스 3제품 빌드·서명과 diff 검사를 통과했다. 전체 Swift 1,274개에서 441 issues, Desktop 직렬 266개에서 병렬 모델 2개 실패가 남았다. [제약과 재현](backlog.md)을 확인한 뒤 S2에서 Workflow 목록·포커스를 다룬다. S2–S5는 미구현이다.

### Desktop P0 두 건 · 구현 및 검증 완료 (2026-12-14)

1. [Workflow 중단](../desktop-ui-ux-review-plan.md#workflow-stop-p0) 시 마지막 슬롯 해소와 함께 결과가 없는 실행 중 시도를 미확정으로 저장한다. 중단 뒤 늦은 결과 저장과 답변을 막고 이력 조회를 유지한다. 격리 릴리스 앱에서 중단·재개방 후 성공 1건, 미확정 2건, 종료 확인과 슬롯 반환 각 3건, 중복 제출 0건을 대조했다. 관련 시험 99개 통과.
2. [일반 새 작업](../desktop-p1-1-baseline.md#new-task-project-p0)에서 동명 폴더를 구별하고 작성 폴더와 방금 본 프로젝트가 다르면 실행 전 사용자가 대상을 정한다. 릴리스 앱과 모의 CLI로 같은 세션 재개, 유지·변경·직접 입력, 이동된 폴더 차단을 확인했다. 관련 시험 42개 통과.

각 건에 대해 별도로 Claude의 합성 요약 검토를 받아 중단 대기 중 재시작과 기한 경계, Git 루트 변경과 단축키 실행을 검증했다. 최종 앱·서비스·런처 빌드와 서명 검증이 통과했다. 과거 종료 보류의 원인, 참가자 실측·VoiceOver 등은 [후속 항목](backlog.md)에 남겼다.

### Desktop P0 두 건 · 새 세션 구현 요청 원문 및 인계 당시 조건 (2026-12-14)

사용자가 [평가 §3 P0](../desktop-ux-assessment.md#3-개선-우선순위와-검증-기준) 두 건을 순서대로 수정하도록 요청했다. “새 세션에서 P0 두 가지부터 순서대로 수정해줘. Workflow 중단 후 상태 불일치 원인을 먼저 파악해서 해결하고, 새 작업의 프로젝트 오선택 방지도 반영해줘. 각 작업마다 실제 앱과 회귀 테스트로 검증하고 Claude 피드백까지 받아줘.” 결과는 위에 기록했다.

- 1번째 재현은 [합성 앱 준비](../desktop-ui-ux-review-plan.md#p1-return-results)와 [직전 관찰](../desktop-ui-ux-review-plan.md#workflow-keyboard-fix)을 참고한다. 가을 작업 첫 합성 질문에 `fixture-answer`를 한 번 보내고 후속 실행을 중단한 뒤 저장된 작업·시도·명령 근거와 재개방을 대조한다. 당시에 사용한 합성 manifest는 로컬 `.build/desktop-1213-{return,final}.json`이며 남아 있다면 과거 증거로만 조회한다. 기존 포커스 수정을 보존한다.
- 2번째 재현은 [봄·가을 동명 폴더와 모의 CLI](../desktop-p1-1-baseline.md)를 사용한다. 가을이 선택된 재실행 화면에서 봄을 열고 재개한 뒤 새 작업 기본 폴더가 가을이었던 조건이다. 기존 작성 폴더·제공자 유지 의도와 사용자의 명시적 선택, 실제 실행 경로, ⌘Return, 같은 작업 재개를 함께 검증한다.
- 기존 미커밋 작업과 개인 자료를 보존한다. Claude에는 도구·MCP·프로젝트 지침 첨부 없이 공유 가능한 합성 요약만 전달한다. 참가자 실측은 보류하며 Git 커밋·푸시·PR·배포는 요청되지 않았다.

### Desktop 키보드 복귀와 사용자 경험 평가 (2026-12-13)

- [Workflow 원문·답변·복귀](../desktop-ui-ux-review-plan.md#workflow-keyboard-fix)를 수정했다. 릴리스 `44e404cf0924`의 새 합성 요청에서 Escape·닫기 뒤 원문, 답변 뒤 복귀 링크, Space 한 번 뒤 봄 상세 버튼과 재진입을 확인했다. 검색어 유지·같은 요청 영수증 1건을 대조했다. 관련 42개와 별도 검색·경험 8개 시험, 앱·서비스·런처 빌드와 strict 서명 검증이 통과했다. Claude는 합성 요약 두 건을 검토했다.
- [신규·재방문 UX 평가](../desktop-ux-assessment.md)는 제안이다. 후속 우선순위는 합성 중단 후 단계 결과와 실행 관측의 불일치 조사, 다른 작업 열람 후 새 작업의 기본 폴더 식별이다. 실제 오실행이나 중단 오류 원인은 확정하지 않았다. 참가자 실측은 보류하며 VoiceOver·전체 키보드 접근별 검증은 남았다.

### Desktop UI/UX 새 세션 요청 (2026-12-13)

아래 포커스 결함부터 수정하고 실제 키보드 동작·네이티브 회귀·Claude 피드백으로 검증한다. 이어 현재 앱을 처음 쓰는 사람과 다시 쓰는 사람의 관점에서 평가한다. 실제 화면과 흐름에 근거해 강점·개선 우선순위·서비스 정체성·차별화 가설을 정리한다. 참가자 실측은 보류하며 평가에서 나온 추가 UI 변경은 제안으로 남긴다.

### Desktop UI/UX 다음 세션 (2026-12-12)

- 일반 작업 상세의 740pt 고정 최소 높이와 하단 잘림을 재현하고, 상세 전체 스크롤·최소 높이 440pt·재개 ⌘Return을 적용했다. 릴리스 앱 `916fa73d5a81`의 1100×740/860pt에서 휠 가시성·키보드 재개와 각각 새 작업0/실행1·원래 작업/세션 연결을 확인했다. 휠 없는 추가 재개와 600pt 새 작업 폼도 대조했다. 관련15 tests와 최종 네이티브2 tests(일부 중복), 릴리스3제품/strict서명이 통과했다. [검증·Claude 반영·한계](../desktop-p1-1-baseline.md#small-window-resume-fix)
- 다음 구현은 **Workflow 원문 닫기·답변 뒤 실제 포커스 결함 수정**이다. 새 합성 요청에서도 의도와 다른 검색칸이 입력을 받았다. 직접 복귀 버튼을 누른 뒤 원래 작업 선택·상세는 복원됐으나 복귀 후 키보드 포커스는 미측정이다. 요청 버전 미고정이며 Workflow16 tests와 기존 원문 네이티브1 test 통과를 실제 포커스 성공으로 해석하지 않는다. VoiceOver는 ⌘F5 뒤 미실행·시스템 설정 CUA 장애로 실제 발화 측정0건이다. [새 실기·Claude 반영·종료 제한·후속](../desktop-ui-ux-review-plan.md#p1-focus-live)
- 참가자 실측은 계속 보류한다. 작업 단위별 Claude 피드백은 합성 요약으로만 받고, 기본 글자/모의 Codex의 이번 결과를 Claude 터미널·긴 내용·전체 키보드 접근/VoiceOver까지 확대하지 않는다. 기존 미커밋·개인 자료와 [좌측 탐색 항목의 직전 변경](../desktop-ui-ux-review-plan.md#workspace-sidebar)을 보존한다.

### Desktop UI/UX P0, P1-1 실측과 P1-2 복귀 (2026-12-10)

- Workflow 최초 열기의 미등록·조회 중·정상·부분/전체 실패를 구분했다. 두 프로젝트의 빈 합성 저장소에서 첫 작업 버튼 한 번으로 목표 입력에 도달했다. 일반 작업의 교차 검토는 최종 전송 전에 수신자와 실제 요청문을 표시하며, 근거가 달라지면 다시 확인한다.
- 관련 합성 회귀 96개를 통과했다. 별도 네이티브 SwiftUI 테스트 창에서 미등록 복귀 버튼·첫 작업 작성·검토 요청문 펼치기·Git 변경 후 재확인·취소를 확인했다. P1은 신규·재방문 참가자의 기준선, P2는 전체 작성 경로 관찰이 남았다. 검증 범위와 재현 절차는 [UI/UX 계획 §5·§7](../desktop-ui-ux-review-plan.md#p0-results)을 따른다.
- P1-1은 [신규 첫 작업·재방문 재개 과제와 관찰 기록표](../desktop-p1-1-baseline.md)를 준비했다. 일반 앱 창에서 로컬 모의 Codex·Claude로 각각 시작과 재개를 직접 수행했다. 재개는 두 경우 모두 원래 작업·세션에 실행 1개만 추가됐다. 참가자의 시간·도움 요청·대상 이해도는 실측 대기다.
- 일반 앱에서 창 크기 6가지를 확인했다. 종료된 Codex 작업의 재개 입력칸과 버튼은 높이 740pt에서 잘렸고 860pt에서 보였다. VoiceOver 실기 중 Mac 잠금이 확인돼 실제 낭독과 작은 창의 키보드·스크롤 도달 여부는 확인을 기다린다. [창 크기별 관찰](../desktop-p1-1-baseline.md#창-크기와-voiceover-점검-2026-12-10)
- P1-2에서는 받은 요청, 요청 소유 작업, 원래 보던 작업 사이의 복귀를 연결했다. 두 작업의 합성 저장소에서 로컬 모의 제공자의 질문에 응답하고 원래 작업·상세를 복원했다. 관련 회귀 65개와 네이티브 원문 회귀 1개, 릴리스 빌드·서명을 확인했다. [구현·시험별 근거와 실기 재현](../desktop-ui-ux-review-plan.md#p1-return-results)
- 12월 11일 잠금 해제 후 릴리스 앱 실기에서 1100×740pt는 휠로 재개 버튼이 보이지 않았고, 일반 Tab은 740·860pt 두 높이 모두 목록과 입력칸 사이를 순환했다. Workflow 원문을 닫거나 답변을 보낸 뒤 실제 키 입력은 검색칸이 받았고, 복귀 버튼을 직접 누르면 원래 작업이 열렸다. VoiceOver는 시스템 설정 스위치의 화면 조작 오류로 실제 발화가 미측정이다. [창 높이 대조](../desktop-p1-1-baseline.md#small-window-keyboard) · [원문·답변 포커스](../desktop-ui-ux-review-plan.md#p1-focus-live)

- 12월 11일 좌측 상단 영역 전환과 검색·프로젝트 등 탐색 항목을 정리했다. 릴리스 앱에서 1320·1100pt 전환, 검색 입력 포커스, 합성 프로젝트 선택, Workflow 사이드바의 선택 상태를 확인했다. [탐색 항목별 검증](../desktop-ui-ux-review-plan.md#workspace-sidebar)

### Workflow P8-B21 작성 연결 구현·네이티브 잠금 대기 (2026-12-09)

- 선택 draft의 등록 프로젝트/base/canonical 명령 해시 조회, 명시 기준 채택, 계획 호출 없는 B 초안 저장을 연결했다. 수동 초안의 base는 아직 고정되지 않은 현재 관측값임을 구분한다. 조회는 실행 자원/호출/측정을 만들지 않으며, 기존 scope 불일치·다른 작업/늦은 응답을 거절한다.
- 두 프로젝트의 문서/두 gate·분기/합류·성공/실패 E2E·P7 설정을 가진 별도 빈 시작 fixture를 추가했다. 기존 완료 자료는 복사하지 않았고 두 번 재개방에서 작업/호출/측정/회고0을 확인했다. README에 직접 입력·의존·평가/반영·선택 P7/export 절차를 적었다.
- 관련46 tests와 최종13 tests, release3제품/앱·helper strict서명이 통과했다. 최종 증분 시험/빌드는 warning0이며 앞선 전체 재컴파일의 기존 시험 경고는 별도다. [validation §71](../workflow-mvp-validation.md)과 `.build/workflow-mvp-p8b21-20261209/`가 정본이다.
- 새 임시 storage/config를 명시해 앱을 열었으나 CUA에서 Mac 잠금이 확인돼 실제 화면 조작은 시작하지 못했다. 사용자 해제 응답을 기다린다. 전체 native 작성·실행된 A/B·기존 미확인 조건의 완료가 아니다. 남은 공간 약849MiB이며 기존 파일/캐시는 삭제하지 않았다.

### Workflow P8-B20 네이티브 진입 수정·부분 작성 검증 (2026-12-09)

- Mac 해제 뒤 실제 앱의 동일 경로 URL directory hint 차이로 인한 invalidBinding을 재현/수정했다. canonical 로컬 경로·원래 등록 검사는 유지하고 잘못된 경로/URL은 거절한다. 새 실패1개/2조건→통과와 관련20 tests/35.266초, 수정 앱의 실제 진입을 확인했다.
- 실제 화면에서 새 작업 목표/계획 검토·명시 승인·구현 성공, 수동 draft 저장, 전체 회고 입력 거절→명시1/29 선택·6615바이트 P7 초안, 미완료 보관 거절을 확인했다. 실행 중 조회 잠금 오류는 종료 후 재조회로 회복했다. §69와 별도로 [validation §70](../workflow-mvp-validation.md) 및 `.build/workflow-mvp-p8b20-20261209/`가 정본이다.
- 사전 등록의 base/명령 digest 조회, B 미실행 작업 생성, 전체 네이티브용 fixture가 여전히 연결되지 않았다. 전체 작성 UX 완료가 아니다. 다음은 이 세 연결을 최소 보완한 뒤 수동 지시문/의존·두 gate·평가/반영·P7/export를 실제 화면으로 이어가는 것이다. 기존 승인·한도·scope/원문·외부/비용/Git 경계는 유지한다.

### Workflow P8-B20 작성 UX 착수 — Mac 잠금 해제 대기 (2026-12-08)

- 실제 앱 접근을 시도했으나 Mac 잠금으로 화면 확인이 막혔다. 사용자에게 수동 해제를 요청했고 네이티브 검증은 진행하지 못했다. 전체 작성 UX 완료가 아니다.
- 코드로 확인한 계획 검토 “승인 미제공” 안내를 실제 상세 조회·사람 결정·후속 의존 선택 경로로 정정했다. README의 같은 모순과 B19 검증 범위도 갱신했다. 관련 화면 모델/합성 API14 tests와 새 작업 시작 fixture1 test가 통과했다. 릴리스3제품과 앱/helper strict서명도 통과했다. 정본은 [validation §69](../workflow-mvp-validation.md)와 `.build/workflow-mvp-p8b20-20261208/`다.
- 수동 A 사전 등록의 base/등록 명령 SHA-256 조회가 화면에 연결되지 않은 점을 코드에서 확인했다. 조회 연결·실제 화면 재현은 남았다. Mac 해제 뒤 임시 fixture로 계획·지시문·의존·검토/승인·반영·회고/export와 실패 복구를 계속 확인한다. 기존 미커밋·HEAD/branch·외부/비용/Git 및 B19 경계를 유지한다.

### Workflow P8-B19 원기록 보존·명시 회고 선택과 전체 생명주기 (2026-12-08)

- 큰 회고를 원기록 교체 없이 처리한다. 사람 지정 근거 ID를 요청에 저장하고 선택 원문·원래 issues·모든 미전달 ID/전체 개수·원기록 해시를 버전2 입력에 묶는다. nil은 기존 전체 입력/버전1/직렬화를 보존한다. 자동 선택/조용한 자르기/분할 호출·32KiB/metadata1MiB/600초 확대는 없다.
- 선택하지 않은 본문 인용과 범위 문구 없는 초안을 거절한다. 화면은 빈 선택에서 시작하고 원문·패킷 크기·선택/미전달 범위를 보여 준다. 불확실한 저장 중 선택 변경/재전송을 막고 원래 저장 요청을 복원한다. 버전1 선언과 버전2 호출의 측정 불일치를 유지한다.
- 두 프로젝트 전체 경로 **1 test/448.918초/exit0·실패/skip/warning0**에서 실제 수집한 큰 회고의 전체 입력 거절→명시 선택 P7 호출→성공 작업 보관/정산→로컬 공개 패키지/재개방을 확인했다. E2E 실패 작업은 회고 초안이 저장돼도 성공 보관/정산을 거절했다. 실제 두 P7 호출의 원래600초 전체가 기존 block 안에 들어가며 두 미실행 B 배정을 분모에 남긴다.
- 이 결과는 **선택 범위 회고의 전체 생명주기**다. 전체 원기록을 모델이 읽은 회고, 두 프로젝트 동시 실행, 실행된 A/B 비교 또는 전체 작성 UX를 뜻하지 않는다. actual gate·configurationDigest=nil·실효 조건/전체 사람 시간·global human ledger·기존 간헐 실패/성능·외부/비용/Git 경계는 유지한다.
- 최종 관련51 tests(중복 제거)와 릴리스3제품/앱·helper strict서명이 통과했다. 첫 재빌드의 기존 시험4개 파일 경고와 최종 증분 검증 warning0을 구분한다. 경로652→654·Sources/tests445개 hash·로컬 링크859·ctx/diff와 기존 파일/링크 보존을 확인했다. 실제 정본은 [validation §68](../workflow-mvp-validation.md), 입력 계약은 WORKFLOW-113·측정 계약 §5.18이다. 같은 checkout/단일 agent·기존 미커밋·파일/캐시·HEAD/branch를 보존했다.

### Workflow P8-B18 수동 반영 범위·만료 복원과 전체 회고 한도 (2026-12-08)

- 전체 합성 경로에서 드러난 수동 `src` 범위의 반영 조회 실패를 수정했다. 일반 반영과 기한 후 별도 최초 반영이 원래 수동 자원의 디렉터리 범위를 사용하며 bridge 범위 불일치는 거절한다. 기존 정확 파일 목록 경로와 후보 승인/검증·명시 반영 경계는 유지한다.
- 만료된 수동 작업은 자동 계획 scope가 필요한 역사 복원으로 보내지 않는다. 원래 등록 base로만 재개방하며 새 계획/자원/호출을 만들지 않는다. 바뀐 base를 허용하거나 수동 새 구현 초안 전체를 지원했다고 해석하지 않는다.
- 두 프로젝트의 계획 문서→앞쪽 Claude 검토→두 생산 분기→합류→전체 후보 검토·질문/명령 승인·반영 전 평가·재개방을 합성 호출로 연결했다. 첫 수정본은 실제 반영/E2E 후 전체 회고 기록 **139,827바이트·117근거**가 기존32KiB 입력 한도로 거절됐다. 작은 수작업 회고로 대체하지 않는다.
- 최종 전체 크기 시험 **1개/409.874초/exit0**에서 두 프로젝트 E2E 성공/실패·후속 초안·회고 제출 전 거절·원기록 보존·미정산 공개 패키지/재개방을 확인했다. 새 반영/만료 집중 시험2개도 통과했다. **성공한 전체 P7 호출/보관/정산, 실행된 A/B 비교, 두 프로젝트 동시 실행, 전체 작성 UX는 아직 완료가 아니다.** 미실행 B 두 배정도 분모에 남긴다. 실제 시험/빌드·보존 결과는 [validation §67](../workflow-mvp-validation.md)이 정본이다.
- P7 원래600초·32KiB/1MiB·configurationDigest=nil·actual gate 폐쇄·실효 조건/전체 사람 시간과 한도·기존 간헐 실패/성능·외부/비용/Git 경계를 유지한다. 같은 checkout/단일 agent·기존 미커밋/파일/캐시·HEAD/branch를 보존한다.
- 최종 새3개 포함 관련19 tests와 릴리스3제품/앱·helper strict서명은 exit0·warning0다. 경로649→652·기존634파일/15링크 보존·삭제/허용 밖 변경0·Sources/tests443개 hash·문서 링크851/ctx/diff를 최종 대조한다. 공간은 약2.0GiB다. 최종 검사 후 이 채팅의 편집/시험/빌드를 종료하고 사전 허용된 같은 local/xhigh 새 채팅으로 큰 P7 입력 후속을 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 실제 결과와 미완료 범위는 §67이다.

### Workflow P8-B17 앞쪽 계획 검토 결정·의존 전달 (2026-12-08)

- `purpose=plan`인 검토 응답의 조회·명시 사람 결정·후속 의존 전달을 연결했다. 별도 `WorkflowStepResult.planReview`와 불변 plan-review artifact를 사용하며 코드 검증 결과나 후보 반영 권한으로 승격하지 않는다. 원래 입력/응답·scope/base·manifest/source·현재성·기한과 저장 중단의 원래 선택 계속을 대조한다.
- 승인 근거를 사람이 선택한 다음 호출에만 전달한다. 자동 예약/제출은 하지 않으며 같은 base의 복수 검토도 고유 입력 ID를 사용한다. 완료된 export/참조가 누락되면 조회나 결정 재전송으로 재생성하지 않는다. 상세에서 원래 입력/응답·역사 결정을 보존 조회하고 후보 반영 동작과 구분한다. Workspace가 앞쪽 결정 task의 취소/닫기를 소유한다.
- 최종 새10개 포함 집중 **51 tests/164.341초/exit0·실패/skip/warning0**다. 저장/재개방4경계·원본/base6변경·위조/취소·누락 export/ref·동일 base 복수 입력·단일 생산과 두 gate·기존 UI/그래프/직렬화를 포함한다. 기존 후보/산출물28개·수동 검토/UI21개·생산16개도 최종 통과했다. 생산16개 묶음/단독의 앞선 conflict는 prepare-1까지 진단했고 원인은 미확정이다. 진단을 제거한 원본 시험을 보존했으며 과거 경합 해결을 주장하지 않는다. 릴리스/보존 결과는 §66에 따로 기록한다.
- 실제 검증/실패 진단 정본은 [validation §66](../workflow-mvp-validation.md), 계약은 WORKFLOW-111·측정 계약 §5.16/§8이다. 단일 생산과 두 검토 연결은 확인했으나 **두 프로젝트 전체 diamond·질문/승인·E2E 실패·재시작·P7 회고/export fixture와 전체 작성 UX 검증은 미완료**다. 계획 문서 생산까지 포함한 전체 작성 결합도 작은 시험으로 완료 처리하지 않는다.
- 다음은 전체 fixture다. 고정 평가/검증은 반영 전, P7 원래600초 전체는 block 안이다. configurationDigest=nil·actual gate 폐쇄·실효 조건/전체 사람 시간/한도·§65 확대 실패/기존 미해결·외부/비용/Git 경계를 유지한다. 같은 checkout/단일 agent·기존 미커밋/파일/캐시·HEAD b042386/branch feat/codex-collection-probe를 보존한다.

- 기본 release3제품/앱·helper strict서명은 exit0·warning0(앱140.28/service1.60/launcher0.07초)다. 경로646→649·기존631파일/15링크 보존·삭제/허용 밖 변경0·Sources/tests440개 hash·최종634파일/15링크·문서 링크889/ctx/diff를 확인했다. 공간은 약2.0~2.1GiB다. 최종 검사 뒤 편집/시험/빌드를 종료하고 사전 허용된 같은 local/xhigh 새 채팅으로 전체 fixture를 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 실제 결과/남은 범위/인계 정본은 §66이다.


### Workflow P8-B16 수동 A Claude 계획·후보 검토 입력 준비 (2026-12-08)

- 사람이 Claude 검토 종류·지시문을 고정하고 필수 packet 입력으로 전달한다. 앞쪽 계획은 별도 preparation/base·manifest binding이며 후보가 없다. 후보 검토는 원래 전체 producer·검증 선택/currentness·수동 디렉터리 scope export를 유지한다. 준비 응답 유실·취소/닫기·명시 계속·재개방/재전송 금지와 생산 확정 금지를 연결했다.
- 새 계획 입력의 준비 후 실제 base 변경 재사용/제출 누락을 선행 실패로 재현하고 원래 Git 등록의 저장소 검사로 차단했다. 최종 새9개 포함 집중 **21 tests/95.423초/exit0**다. 기존 생산16개·런타임/문서33개도 통과했다. 확대92개는2실패·5issues, 후보23개는22통과/1실패이며 실패한 기존 mixed-artifact1개는 단독61.520초/exit0다. 동시 실행 경합/성능과 §57 해결을 주장하지 않는다. [validation §65](../workflow-mvp-validation.md)·WORKFLOW-110·측정 계약 §5.15가 실제 범위다.
- **전체 작성 UX·앞쪽 gate는 미완료다.** 다음은 앞쪽 계획 검토 결과의 조회·사람 결정·후속 생산 의존 전달 → 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·P7 회고/export 전체 fixture다. 현재 상세/ReviewRouter/ReviewDecision은 후보 전용이며 후보 승인으로 대신하지 않는다. 고정 평가/검증은 반영 전, P7 원래600초 전체는 block 안이다.
- configurationDigest=nil·actual gate 폐쇄·실효 조건/전체 사람 시간/한도·기존 미해결과 외부/비용/Git 경계를 유지한다. 기본 release3제품/앱·helper strict서명은 exit0·warning0(앱117.04/service1.63/launcher0.07초)다. 최종 시험에는 기존 unused-try 경고 표식8회가 있다.
- 경로644→646·기존629파일/15링크 보존·삭제/허용 밖 변경0·Sources/tests437개 hash·최종631파일/15링크·문서 링크881/ctx/diff를 확인했다. 빌드 전후 여유 공간은 약2.1GiB다. 모든 미커밋과 HEAD b042386/branch feat/codex-collection-probe를 유지한다. 최종 확인 뒤 이 채팅은 편집/시험/빌드를 종료하고 사전 허용된 같은 local/xhigh 새 채팅에 후속을 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 실제 결과·남은 범위·인계 정본은 §65다.


### Workflow P8-B15 수동 A 지시문·생산 호출 준비/명시 확정 (2026-12-08)

- 사람 지정 Codex 호출의 지시문을 필수 packet 입력으로 보존하고, 원래 계획/문서 계약·선택한 의존 산출물과 묶어 준비한다. 호출별 미완료/준비 기록·같은 원문의 명시 계속·재개방 조회/재전송 금지를 연결했다. 등록 디렉터리 범위의 의존 export를 대조하고 기존 nil encoding·hash를 유지한다.
- 수동 관측은 종료만 기록한다. 선택한 생산 호출 하나의 산출물 검증·확정을 별도 버튼으로 연결하고 원래 검증 선택·중복 실행 금지·취소/닫기·복구/기한을 유지한다. 다른 호출/다음 단계는 자동 진행하지 않으며 결과 존재를 성공으로 해석하지 않는다.
- 새11개 포함 관련 **73 tests/100.541초/exit0·실패/skip/warning0**다. 기존 문서/산출물/후보·검증 복구·자동 계획 회귀를 포함한다. 선행 실패·수동 관측/확정 경계·디렉터리 scope 진단은 [validation §64](../workflow-mvp-validation.md)에 구분했다. WORKFLOW-109·측정 계약 §5.14가 현재 계약이다.
- **전체 작성 UI는 미완료다.** 다음은 Claude 앞쪽 계획 검토와 전체 후보 검토 입력 작성/원래 binding·selection 연결 → 두 프로젝트 전체 diamond fixture다. 고정 평가/검증은 반영 전, P7 원래600초 전체는 block 안이다. configurationDigest=nil·actual gate·실효 조건/전체 사람 시간과 기존 미해결·외부/비용/Git 경계를 유지한다.

- 기본 release3제품/앱·helper strict서명도 exit0·warning0(앱112.05/service1.53/launcher0.08초)다. 경로641→644·기존 일반626/링크15 보존·삭제/허용 밖 변경0·Sources/tests435개 hash·전체629파일/15링크·문서 링크873/ctx/diff를 확인했다. 빌드 전후 여유 공간은 약2.1GiB다. 최종 보존 검사 뒤 이 채팅은 편집/시험/빌드를 종료하고 사전 허용된 같은 local/xhigh 새 채팅에 후속을 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다.


### Workflow P8-B14 수동 A 실행 자원 준비·재개방 (2026-12-08)

- 수동 A 실행 화면에서 사람 지정 계획의 문서 역할/검증 ID별 필수 섹션을 정하고 실행 자원을 명시 준비한다. 사전 배정/원래 base·계획·합성 등록 지침/경로/검증/문서 계약을 보존하고 자동 planning 승인·기존 명시 launch 등록과 분리했다. 재개방은 준비된 파일/등록만 대조해 bridge로 연다.
- 미완료 준비는 원래 조건으로 명시 계속한다. 응답 유실·외래 응답·누락/손상 자원·조건 변경은 조용히 재생성/재제출하지 않는다. 재개방의 일시정지/revision 변경·작업/block 기한과 B13 화면 수명/재전송 금지를 유지한다. 자원 준비는 호출 예약·입력 전달·실행 성공이 아니다.
- 새10개 포함 관련 **59 tests/37.697초/exit0·실패/skip/warning0**다. 최초 선행 실패·재개방 진단·metadata 검사 오류·시험 컴파일 실패는 [validation §63](../workflow-mvp-validation.md)에 구분했다. 해당 §63·WORKFLOW-108·측정 계약 §5.13이 정본이다.
- **전체 작성 UI는 미완료다.** 다음은 prompt 편집·호출별 artifact/candidate preparation·계획 검토 입력/보완/회고 연결 뒤 두 프로젝트 전체 diamond fixture다. 고정 평가/검증은 반영 전이며 P7 원래600초 전체가 block 안에 들어와야 한다. 실효 조건/전체 사람 시간·configurationDigest=nil·actual gate·기존 미해결·외부/비용/Git 경계를 유지한다.
- 기본 release3제품/앱·helper strict서명도 exit0·warning0이다(앱112.31초/service1.57초/launcher0.08초). 경로636→641·기존 일반621/링크15 보존·삭제/허용 밖 변경0·Sources/tests432개 hash·전체626파일/15링크·문서 링크866/ctx/diff를 확인했다. 여유 공간은 빌드 전후 약2.1GiB다. 최종 보존 확인 뒤 이 채팅은 편집/시험/빌드를 종료하며 사전 허용된 같은 local/xhigh 새 채팅에 후속을 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다.


### Workflow P8-B13 수동 A 예약·명시 입력 제출 UI (2026-12-08)

- `성과 > 비교 측정 > 측정 등록·기록… > 수동 A 실행 조작…`에서 사람 선택 계획/단계·호출 UUID·의존 산출물을 기존 begin/reserve에 연결했다. 별도로 준비한 `WorkflowManualExecutionInput` 파일/붙여넣기를 대조·명시 제출하고 기존 질문/승인·복구·보완/회고 상세로 이동한다. 외래 응답·중복 클릭·응답 유실/취소·재개방은 원래 기록 재조회/재전송 금지를 유지한다.
- **준비된 입력의 제출 UI까지이며, 초안→prompt 작성→필수 산출물/실행 resource 준비의 전체 편집 흐름은 미완료다.** 이를 다음으로 연결한 뒤 두 프로젝트 전체 diamond fixture를 진행한다. planner/scheduler/context 자동 선택으로 수동 A를 대체하지 않는다.
- 새9개 포함 최종 집중 **54 tests/20.988초/exit0**와 새 입력 경로의 기존 정상/보완 Workspace **1 parameterized test(2조건)/259.793초/exit0**가 통과했다. 최종 두 로그의 실패/skip/warning0이다. 전체 fixture/native UI·actual/실효 조건·전체 사람 시간이나 §57 성능 문제의 해결을 주장하지 않는다. 선행 실패/컴파일 실패·릴리스/보존은 [validation §62](../workflow-mvp-validation.md)·WORKFLOW-107·측정 계약 §5.12를 따른다.
- configurationDigest=nil·actual gate 폐쇄·P7 원래600초·기존 미해결·실제 전송/비용/외부/Git 경계를 유지한다. 모든 미커밋과 파일/캐시를 보존하며 같은 checkout/단일 agent로 작업했다. 검증한 단위 경계에서 사전 허용된 같은 local/xhigh 새 채팅에 남은 작성/준비 UI부터 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았으며 최종 보존 확인 뒤 이 채팅은 편집/시험/빌드를 종료한다.
- 기본 release3제품/앱·helper strict서명도 exit0·warning0이다(앱112.82초/service1.72초/launcher0.07초). 경로631→636·기존 제품3/시험1/문서7 수정+제품3/시험2 추가, 삭제/허용 밖 변경0·원래 링크15개·Git 대상 Sources/tests427개(전체439개) hash·문서 링크858/ctx/diff를 확인했다. 빌드 전후 여유 공간은 약2.2GiB이며 기존 파일/캐시를 삭제하거나 복제하지 않았다.

### Workflow P8-B12 수동 A 사전 등록용 사람 지정 초안 UI (2026-12-08)

- `성과 > 비교 측정 > 측정 등록·기록… > 수동 A 작업 초안 만들기…`에서 사람이 ID/목표·계획/단계·역할·의존·경로/검증을 정해 미실행 record로 저장한다. 일반 새 작업의 자동 planning 상태와 수동 begin의 `planning == nil` 경계를 유지한다. 합성 등록 범위·기존 DAG/저장 검증을 사용하며 provider를 호출하지 않는다.
- 정확한 초기 record로 저장/재조회 응답을 대조한다. 다른 내용의 ID 재사용·외래 응답·중복 클릭을 막고 응답 유실·저장 후 취소/재조회 실패는 확인 전 쓰기를 차단한다. 화면 밖에서는 기존 계획/ID를 사람이 확인한다. [validation §61](../workflow-mvp-validation.md)·WORKFLOW-106·측정 계약 §5.11이 정본이다.
- 새9개 포함 관련 **55 tests/21.265초/exit0·실패/skip/warning0**다. 초안→사전 배정→기존 begin/reserve→미제출 재개방을 포함한다. form의 diamond 변환과 이 예약 시험은 전체 실행 fixture/native UI 실측이 아니다. 선행 실패/컴파일 실패와 릴리스·보존은 §61에 구분한다.
- 다음은 **begin/reserve/submit·prompt·의존 산출물·보완/회고 실행 조작 UI → 두 프로젝트 전체 fixture**다. 전체 P8·actual·실효 조건/전체 사람 시간은 미완료다. configurationDigest=nil·P7 원래600초·기존 미해결·실제 전송/비용/외부/Git 경계를 유지한다.
- 기본 release3제품/앱·helper strict서명도 exit0·warning0이다(앱104.41초/service1.71초/launcher0.08초). 경로625→631·기존 제품2/문서7 수정+제품4/시험2 추가, 삭제/허용 밖 변경0·기존 링크15개·Sources/tests422개 hash·문서 링크850/ctx/diff를 보존했다. release 뒤 여유 공간은 약236MiB다. 검증한 단위 경계에서 사전 허용된 같은 local/xhigh 새 채팅에 후속을 전담 인계하며 최종 보존 확인 뒤 이 채팅은 편집/시험/빌드를 종료한다. 정확한 컨텍스트 비율은 조회하지 않았다.


### Workflow P8-B11 사전 등록·계측 입력·고정 평가/정산 UI (2026-12-08)

- `성과 > 비교 측정 > 측정 등록·기록…`에 초안 조건/A/B 순서·배정·고정 평가표 편집, immutable 사전 등록, block 시간 시작, 수동 계측 JSON/파일·원래 전체 호출·수기 구분, 고정 평가·검증/정산 조작을 연결했다. 요청 ID/revision/내용으로 저장 응답을 확인하고 불확실하면 재조회 전 새 쓰기를 막는다.
- 후보 전환 시 이전 사람 평가가 남는 문제를 선행 실패로 재현해 비운다. 고정한 평가/검증은 반영 후에도 원래 파일을 재대조해 조회한다. 새 평가/검증은 기존 반영 전 경계이며 실행/반영 권한을 넓히지 않는다. [validation §60](../workflow-mvp-validation.md)·WORKFLOW-105·측정 계약 §5.10이 정본이다.
- 최종 관련 **90 tests/271.695초/exit0·실패/skip/warning0**다. 초기34개/63개와 선행 실패·컴파일 실패는 §60에 따로 기록했다. 기본 release3제품/앱·helper strict서명도 exit0·warning0(앱104.66초/service1.74초/launcher0.07초)다. 전체 Swift/Python/native UI·actual 또는 §57 성능 문제 해결을 주장하지 않는다.
- 다음은 **수동 A 실행 조작 UI → 두 프로젝트 전체 diamond fixture**다. 이번 수동 입력은 계측 기록이며 사람이 단계/계획/ID·prompt·의존 입력·보완/회고를 지정해 제출하는 UI는 아니다. 기존 정상/보완 두 producer·작은 회고 시험은 전체 fixture의 대체가 아니다.
- 경로620→625·기존 제품2/시험1/문서7 수정+제품4/시험1 추가, 삭제/허용 밖 변경0·기존 링크15개 보존·Sources/tests416개 hash 고정·문서 링크843/ctx/diff/whitespace 통과다. 같은 checkout/단일 agent·미커밋·HEAD/branch를 유지하며 release 뒤 여유 공간은 약241MiB다. 최종 보존 확인 뒤 같은 local/xhigh 새 채팅에 후속을 전담 인계하고 이 채팅은 편집/시험/빌드를 종료한다. 정확한 컨텍스트 비율은 조회하지 않았다. configurationDigest=nil·actual gate·P7 원래600초·기존 미해결과 외부/실제 전송/비용/Git·Mac 잠금 경계는 유지한다.

### Workflow P8-B10 성과 조회·명시 export UI (2026-12-08)

- `성과 > 사용 기록 / 비교 측정`을 기존 collector·사람 원장·study dataset/metric-v1·가명 package에 연결했다. 사용 기록의 프로젝트/기간은 마지막 계측 활동으로 고른 작업의 전체 기록이고 비교에는 필터를 적용하지 않는다. 사전 전체 배정/실패·미확인 분모·조건/평가표·paired 원자료/coverage·실효 조건 누락/불일치·빈 상태를 표시한다.
- 내보내기 직전 화면의 dataset/study revision을 재대조하고 새 폴더에 기존7파일 allowlist를 저장한다. 원문/조건/경로/원래 ID는 제외한다. 여러 행의 사람 원장 경합과 역전 기간을 선행 실패로 재현해 차단했다. [validation §59](../workflow-mvp-validation.md)·WORKFLOW-104·측정 계약 §5.9가 정본이다.
- 집중 **54 tests/11.485초/exit0**, 기존 회귀 **68 tests/93.643초/exit0**이며 최종 실패/skip0·warning0다. 기본 release3제품/앱·helper strict서명도 exit0·warning0(앱100.21초/service1.78초/launcher0.07초)다. 최초 sandbox 캐시/컴파일 실패·선행 실패·초기 기존 경고는 §59에 구분한다.
- **전체 P8·전체 사람 시간·actual/실효 조건은 미완료**다. 다음은 study 사전 등록/조건·A/B 배정 편집·block 시작·수동 입력/import·고정 평가/정산 조작 UI → 두 프로젝트 전체 diamond fixture다. 이번은 읽기/명시 export이며 native UI 실측이 아니다. configurationDigest=nil·actual gate 폐쇄·P7 회고600초와 기존 미해결을 유지한다.
- 경로617→620·기존 제품3/문서7 수정+제품2/시험1 추가, 삭제/허용 밖 변경0이며 최종source/test423개를 고정했다. release 뒤 여유 공간 약270MiB다. 같은 checkout/미커밋·HEAD/branch를 유지하고 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않았다. 구현·디버깅·집중/회귀/릴리스 검증을 마친 경계에서 사전 허용된 같은 local/xhigh 새 채팅에 후속을 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았으며 이 채팅은 최종 보존 확인 뒤 파일 편집을 종료한다.

### Workflow P8-B9 block 공통 시간·P7 중복 방지 (2026-12-07)

- 사전 등록/시작한 block의 공통 타이머를 P7 원장·보정/재개방·작업 상세 UI에 연결했다. 공통 구간은 전용 작업/설정 합계에서 제외하고 block에 한 번 합산/전체 배정으로 동일 배분한다. 재시작·누락은 미확인이고 기한 후 정리 비용은 보존하며 accepted를 바꾸지 않는다.
- 새 공통 시작의 optional 귀속 누락이 P7 시간으로 바뀌는 경로를 재현하고 entry digest/event 대조로 차단했다. legacy nil/key/hash·SQL/schema·공개 allowlist를 유지한다. [validation §58](../workflow-mvp-validation.md)·WORKFLOW-103·측정 계약 §5.8가 정본이다.
- 집중 **58 tests/10.968초/exit0**와 기존 회귀 **84 tests/94.152초/exit0**다. 실패/skip0이며 집중 빌드의 기존 unused-try 경고 반복은 §58에 남긴다. 기존 회귀 warning0이고 기본 release3제품/앱·helper strict서명도 exit0·warning0다. §57의 병렬 타이밍 실패는 미해결이다.
- **전체 P8·전체 사람 시간 coverage·실효 조건/actual 파일럿은 미완료**다. configurationDigest=nil·actual gate 폐쇄를 유지한다. 다음은 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export UI → 두 프로젝트 diamond·두 gate/질문/승인/E2E 실패/재시작/회고/export 전체 fixture다. metadata1MiB/global human ledger 정산 무효화 범위 등 기존 미해결은 유지한다.
- 경로615→617·기존 제품5/시험1/문서6 수정+시험2 추가이며 고정 source/test408개를 확인했다. 여유 공간은 release 뒤 약305MiB다. 기존 미커밋·HEAD/branch를 유지하고 새 worktree/subagent/commit/push/PR/merge를 만들지 않았다. 여러 구현/검증을 마친 경계에서 사전 허용된 같은 local/xhigh 새 채팅으로 후속을 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았으며 이 채팅은 최종 보존 확인 뒤 파일 편집을 종료한다.

### Workflow P8-B8 수동 A 후보·보완·완료 회고 Workspace 결합 (2026-12-07)

- 화면 polling 없는 수동 호출 관측·기한/취소/닫기와 사람이 선택한 보완 입력을 연결했다. 관측은 다음 단계/맥락/재시도를 선택하지 않는다. 완료 회고는 원래 P7 reader·600초 계약을 유지하고, 수동 block 안에 들어오지 않으면 예약 전에 거절한다.
- 수동 전체 호출 import와 보관 후 정산에 원래 회고 usage/종료 근거를 포함한다. 정상/보완 후보의 고정 평가·명시 수용·합성 반영/E2E·완료 회고·정산·재개방을 합성 Workspace에서 확인했다. 보완 후 회고의 Set 직렬화/hash 오류는 기존 저장 순서를 보존하도록 수정했다. [validation §57](../workflow-mvp-validation.md)·WORKFLOW-102·측정 계약 §5.7가 정본이다.
- 집중 **26 tests/263.290초/exit0**, 기존 회귀 **261 tests/139.055초/exit0**다. 추가66개는65통과/기존 보완 Workspace1실패·2issues/87.091초/exit1이며 해당 시험은 단독1개/84.281초/exit0다. 첫 확대327개/4실패·8issues와 재검증4개 통과도 §57에 보존한다. 기한/시험 대기를 늘리지 않았고 병렬 성능/타이밍은 미해결이다. 최종 위 로그는 warning0이다.
- 전체 P8·실효 조건·전체 시간/예산·actual 파일럿은 미완료이며 configurationDigest=nil·actual gate 폐쇄를 유지한다. 다음은 block 공통 시간/보정·P7 중복 방지 → 성과 UI/명시 export → 두 프로젝트 전체 fixture다. 기존 미해결·개인 원문/외부/Git 경계는 유지한다.
- 기본 release3제품/앱·helper strict서명 exit0·warning0이다. 경로612→615·기존 제품4/시험2/문서6 수정+시험3 추가, 삭제/허용 밖 변경0·기존 일반 파일585개/링크15개·고정 source/test406개를 보존했다. 문서782개 로컬 링크·ctx/diff/whitespace를 확인했고 여유 공간은 약280MiB다. 구현·원인 분석·검증이 누적된 경계에서 같은 local/xhigh 새 채팅으로 후속을 전담 인계한다. 정확한 컨텍스트 비율은 조회하지 않았으며 이 채팅은 최종 보존 확인 뒤 편집을 종료한다.

### Workflow P8-B7 수동 A 명시 호출·local usage import 기반 (2026-12-07)

- 사람의 단계/의존 입력 선택을 기존 runtime·collector에 연결하고 수동 배정은 자동 planner/scheduler에서 제외한다. 기존 슬롯/소유·질문/승인·종료와 legacy nil/hash를 유지한다. 새 optional dispatch 귀속과 block 기한을 고정하며 재개방 호출을 다시 제출하지 않는다.
- canonical local allowlist import는 원래 전체 호출과 대조하고 누락/중복/외래/변조를 거절한다. 수기는 별도 기록이며 원래 provider 숫자를 덮어쓰지 않는다. import·정산·accepted는 별도다. 산출물/검증 근거도 원래 gate를 요구한다. [validation §56](../workflow-mvp-validation.md)·WORKFLOW-101·측정 계약 §5.6가 정본이다.
- 최종 관련 **260 tests/135.882초/exit0·실패/skip0·warning0**다(새16개+기존223개+스케줄러/계획 서비스/Workspace21개). 선행 실패·fixture 수정·첫 확대259개 중7개 대기 실패와 실제 수정은 §56에서 구분한다. 제품 기한/8초 시험 대기를 늘리지 않았고 새 수동 suite만 순차화했다. 릴리스/보존 결과도 §56을 따른다.
- **전체 P8·수동 정상 개발/수용 전체 흐름·actual CLI/실효 조건·파일럿은 미완료**다. 다음은 수동 candidate/고정 평가·의존 산출물/보완·후보 검토·완료 회고 Workspace 결합, 이어 공통 타이머/P7 중복 방지 → 성과 UI/명시 export → 두 프로젝트 전체 fixture다. configurationDigest=nil·actual gate 폐쇄를 유지한다.
- 기본 release3제품/앱·helper strict서명 exit0·warning0이다. 경로610→612·기존 source8/문서6 수정+source1/test1 추가, 삭제/허용 밖 변경0·기존 일반 파일581개/링크15개·고정 source/test415개를 보존했다. 문서775개 로컬 링크·ctx/diff/whitespace를 통과했고 릴리스 뒤 여유 공간은 약341MiB다. 수동 runtime의 지속 관측/기한 처리는 현재 호출자의 `snapshot/updates` polling을 전제로 하며 별도 수명/취소 검증도 다음 결합 범위다. 구현·검증을 마친 경계에서 같은 local/xhigh 새 채팅으로 인계하고 이 채팅은 편집을 종료한다. 정확한 컨텍스트 비율은 조회하지 않았다.

### Workflow P8-B6 실효 조건·예약 기한·회고 계약 (2026-12-07)

- 별도 계획/회고 한도와 회고 지침을 optional 사전 조건으로 고정한다. 원래 호출 예약 기한을 binding/dispatch/call과 대조하고, Claude 합성 실효 모델을 원래 응답/usage source digest와 다시 비교한다. legacy encoding/hash·실행/기한/횟수·ContextManifest·SQL/schema·공개 숫자 allowlist를 유지한다.
- 실효 effort·전체 한도 준수는 별도 미확인으로 표시한다. 요청값/Codex reportedModel·버전/예약 일치로 configurationDigest를 채우지 않는다. 손상 usage 숫자와 모델 근거를 구분하며 충돌/외래 응답은 모델 미확인이다. [validation §55](../workflow-mvp-validation.md)·WORKFLOW-100·측정 계약 §5.5가 정본이다.
- 최종 **223 tests/124.095초/exit0·실패/skip0·warning0**다. 새9개+관련 Core9개+기존205개이며 Workspace5호출·legacy/명시 조건·정산/재개방/export 제외·원래 근거 변조·구형 binding 보존과 기존 승인/질문 경로를 포함한다. 릴리스·보존의 최종 결과는 §55를 따른다.
- **전체 P8·actual CLI/실효 effort·전체 한도 준수·파일럿은 미완료**다. 다음은 수동 A collector/import → 공통 타이머/P7 중복 방지 → 성과 UI/명시 export → 두 프로젝트 전체 fixture다. 미확인 실효 조건은 그대로 남기고 합성 후속을 진행한다.

- 기본 release3제품/앱·helper strict서명 exit0·warning0이다. 경로609→610·기존 source8/test3/문서6 수정+test1 추가, 삭제/허용 밖 변경0·기존 일반 파일577개/링크15개와 고정 source/test12개를 보존했다. 문서768개 로컬 링크·ctx/diff/whitespace도 통과했다. 릴리스 뒤 여유 공간 약362MiB다. 구현/원인 분석/검증을 마친 경계에서 같은 local/xhigh 새 채팅에 수동 A 후속을 인계하며 이 채팅은 최종 확인 뒤 파일 편집을 종료한다. 정확한 컨텍스트 비율은 조회하지 않았다.

### Workflow P8-B5 독립 CLI 버전 근거 (2026-12-07)

- 명시 합성 `--version`을 별도 lease·기존 runtime journal/자식 추적 경계로 실행한다. 원래 응답/receipt/전체 이벤트·자식 종료가 맞을 때만 optional 등록/usage 근거를 남긴다. 재개방 자동 실행·소비한 ID 재사용·미확인 종료의 새 ID 우회를 차단했다. legacy nil/hash·원래 업무 상태·ContextManifest·SQL/schema·공개 숫자 allowlist를 유지한다.
- 로컬 audit가 CLI 버전 누락/불일치를 구분한다. 새9개 포함 **205 tests/122.684초/exit0·실패/skip0·warning0**이며 전체 Workspace5호출·legacy/명시 조건·재개방/export 제외·취소/시간초과·저장 장애/변조와 기존 요청/승인 경로를 포함한다. [validation §54](../workflow-mvp-validation.md)·WORKFLOW-099가 정본이다.
- **P8 전체·실효 조건·actual CLI/파일럿은 미완료**다. 다음은 실효 model/effort·전체 한도·별도 회고 지침 계약 → 수동 A collector/import → 공통 타이머/P7 중복 방지 → 성과 UI/명시 export → 두 프로젝트 전체 fixture다. 버전 banner·요청값·reportedModel·선언 hash로 configurationDigest를 채우지 않는다.
- 기본 release3제품/앱·helper strict서명 exit0·warning0이다. 경로607→609·기존 source4/test3/문서6 수정+source1/test1 추가, 삭제/허용 밖 변경0·기존 일반 파일579개/링크15개·고정 source/test9개를 보존했다. 문서762개 로컬 링크·ctx/diff/whitespace를 확인했다. 릴리스 후 여유 공간 약390MiB다. 구현·원인 분석·회귀/릴리스/보존을 마친 경계에서 같은 local/xhigh 새 채팅에 후속을 인계하고 이 채팅은 편집을 종료한다. 정확한 컨텍스트 비율은 조회하지 않았다.

### Workflow P8-B4 명시 모델·effort 요청과 전달 관측 (2026-12-07)

- optional 등록 요청을 Codex thread/turn RPC와 Claude 인자에 연결하고, 전체 요청 전달 뒤에만 usage에 남긴다. 전송 전 실패와 전달 뒤 거절을 구분한다. 원래 binding/runtime 재대조·재개방·legacy nil encoding/hash·Workspace 구현 등록 전달을 보강했다. 사전 선언을 관측으로 복사하지 않는다.
- 로컬 audit가 요청 model/effort 누락·불일치를 구분한다. Codex reportedModel은 실효 모델이 아니며 독립 CLI 버전·실효 설정/한도·회고 지침 비교 계약은 남는다. **configurationDigest는 계속 nil, P8 전체 미완료**다. [validation §53](../workflow-mvp-validation.md)·WORKFLOW-098이 정본이다.
- 새7개를 포함한 최종 **196 tests/116.585초/exit0·실패/skip0·warning0**다. Workspace 전체5호출·legacy/명시 조건·재개방/export 제외와 요청 거절 전후·변조·기존 Codex 승인/질문 경로를 확인했다. 기본 release3제품/앱·helper strict서명도 exit0·warning0이며 실제 결과는 §53을 따른다.
- 다음은 독립 CLI 버전/실효 조건 → 수동 A collector/import → 공통 타이머/P7 중복 방지 → 성과 UI/명시 export → 두 프로젝트 전체 fixture다. 실제 전송/모델/비용·원래 업무 상태·원문/공개 export·Git 경계를 유지한다.
- 경로605→607·삭제/허용 밖 변경0·기존 일반 파일570개/링크15개·고정 source/test16개와 문서757개 로컬 링크/ctx/diff를 확인했다. 릴리스 뒤 약421MiB다. 구현/검토/회귀·릴리스/보존 누적 경계에서 같은 local/xhigh 새 채팅으로 후속을 인계하며 이 채팅의 편집을 종료한다. 정확한 컨텍스트 비율은 조회하지 않았다.

### Workflow P8-B3 원래 호출 조건 근거·읽기 전용 대조 (2026-12-07)

- 새 계획/실행/Claude 검토/회고 usage에 원래 등록 실행 파일 hash·전달 ContextManifest/지침 hash·version·검토 지점을 optional 근거로 저장한다. 조회 때 원래 binding과 다시 대조하며, legacy nil encoding/hash는 유지한다. 사전 선언을 실행 관측으로 복사하지 않는다.
- `measurementConfigurationAudits`는 호출 전체를 남기고 알려진 실행 파일/지침/정책/Claude 모델 불일치와 누락/읽기 실패를 구분한다. Codex reportedModel은 실효 모델로 승격하지 않는다. 요청 모델·effort·CLI 버전은 아직 미수집이고 회고는 별도 고정 계약이므로 프로젝트 지침과의 동일성을 확정하지 않는다. **configurationDigest는 계속 nil, P8 전체 미완료**다.
- 새7개를 포함한 관련 **144 tests/106.186초/exit0·실패/skip0·warning0**다. 원래 Workspace5호출·두 검토 지점·재개방·export 제외와 변조6종·legacy·취소/교차 trial 조회 경합을 확인했다. legacy 호출의 근거 누락이 이미 관측한 Claude 모델 불일치를 가리는 오류도 선행 실패 뒤 수정했다. [validation §52](../workflow-mvp-validation.md)·WORKFLOW-097이 정본이다.
- 다음은 요청 모델/effort의 실제 adapter 연결·독립 CLI 버전 근거·실효 모델/한도·회고 지침 비교 계약, 이어 수동 A collector/import·공통 타이머·성과 UI·두 프로젝트 전체 fixture다. 원래 상태/control·결과·기한/횟수·ContextManifest·SQL/schema·실제 전송/비용/Git 경계를 유지한다. 릴리스·보존 최종 결과는 §52를 따른다.
- 기본 release3제품/앱·helper strict서명 exit0·warning0, 경로601→605·삭제/허용 밖 변경0·기존 일반 파일571개/링크15개·고정 source/test13개 보존, 문서752개 로컬 링크/ctx/diff 검사를 마쳤다. 여유 공간 약424MiB다. 구현/검토/검증 누적 경계에서 같은 local/xhigh 새 채팅으로 후속을 인계하며 이 채팅의 편집을 종료한다. 정확한 컨텍스트 비율은 조회하지 않았다.

### Workflow P8-B2 구조화 조건·보관된 작업 정산·장애 검증 (2026-12-07)

- 역할별 requested model/effort/CLI 버전·실행 파일 hash, 지침 version/hash, 두 검토 지점·정책 한도·cache 관측 선언을 사전 배정에 고정한다. 대응 조건의 다른 모델/한도·누락/중복 role·원래 policy/고정 지침 불일치를 거절하고 legacy nil의 encode/prefix hash를 유지한다. **이는 선언이며 실제 adapter/collector의 실효 조건 증명이 아니다. configurationDigest는 여전히 nil**이다.
- 실제 Workspace 정산에서 발견한 `invalidTransition`을 수정했다. P6/P7은 완료 반영·E2E/보관을 별도 근거로 저장하고 원래 execution 상태를 paused로 보존한다. 정산은 원래 terminal 상태 외에 검증된 보관 receipt를 허용하되, 같은 workflow·완료 delivery와 현재 전체 종료 digest·모든 호출의 완전 usage를 대조한다. 원래 상태/결과/기한/시도·ContextManifest·SQL/schema를 바꾸지 않는다.
- 평가/정산 저장3경계·재개방·취소와 실제 합성 Workspace의 계획·구현·Claude 두 검토·회고 전체5호출 정산/재개방, 종료 근거6종 누락과 늦은 usage를 검증했다. 최종 **132 tests/102.158초/exit0·실패/skip0·warning0**, 기본 release3제품/앱·helper strict서명 **exit0·warning0**다. [validation §51](../workflow-mvp-validation.md)이 정본이며 합성 숫자는 생산성·actual CLI 근거가 아니다.
- **P8 전체 미완료.** 원래 adapter/collector의 모델·effort·CLI 실효 근거 대조, 수동 A 동일 collector/import·공통 타이머, 성과/명시 export UI·두 프로젝트 전체 fixture를 이어간다. 사람 시간 partial/unknown과 기존 미해결 실패·실제 전송/비용/외부/Git 경계를 유지한다.
- 경로597→601, 기존 source3/test2/문서6 수정·source1/test3 추가, 삭제/허용 밖 변경0·기존 일반 파일571개/링크15개와 고정 source/test9개를 보존했다. 로컬 문서 링크747개·ctx/diff/whitespace 검사를 통과했다. 릴리스 후 약443MiB다. 구현·회귀·원인 분석이 누적된 경계에서 같은 local/xhigh 새 채팅으로 후속을 인계하고 이 채팅의 편집을 종료한다. 정확한 컨텍스트 비율은 조회하지 않았다.

### Workflow P8-B1 사전 등록·평가·정산 gate 기반 (2026-12-07)

- study protocol 본문/version·app version·배정 seed, 대응 block/동일 시간 예산·동일 배분, base·요구/평가표·고정 검증 command/file digest를 시작 전에 metadata와 이벤트로 저장한다. 등록 후 교체·작업 중 등록·workflow 중복 배정·오래된 revision을 차단하며 원래 workflow/control/결과/기한/시도/ContextManifest·SQL/schema는 바꾸지 않는다. [validation §50](../workflow-mvp-validation.md)·WORKFLOW-095가 정본이다.
- 명시 사람 수용/요구별 판정과 동일 Git 후보의 원래 고정 검증 결과를 대조해 accepted를 계산한다. 평가 저장이 늦어도 원래 사람 판정/검증 종료가 기한 안이어야 한다. source 없는 숫자 dataset/공개 패키지 import는 등록·평가 권한이 아니다.
- 정산은 원래 계획/실행/회고 호출 목록·usage·전체 종료 근거·외부 호출 확인 선언을 별도로 대조한다. 조회 중/뒤 원래 자료 변경 시 충돌 또는 미정산으로 남기고 실패 비용·배정 전체 분모를 유지한다. **모델/effort/CLI 동일성은 아직 미확정(config digest nil), 사람 시간도 partial/unknown**이며 비교 절감률을 주장하지 않는다.
- 새13개를 포함한 관련 **115 tests/12.772초/exit0·실패/skip0·warning0**다. 합성 Git 후보/실제 합성 검증 프로세스·Workspace 재개방/export·등록/시작 저장3경계·손상/중복/동시·지연/기한·정산 비용/기록 변경·조회 경합을 포함한다. 정산 성공은 주입 종료 oracle 단위 시험이며 실제 Workspace 전체 종료 정산 성공/평가·정산 저장 fault/native UI/부모 SIGKILL은 미검증이다.
- **P8 전체와 P8-B 후속은 미완료.** 다음은 구조화한 모델/effort/CLI/지침·검토/제한 조건과 원래 adapter 근거 대조, 평가·정산 저장/재개방·Workspace 종료 통합 보강, 수동 A collector/import·block 공통 타이머, 성과/명시 export UI·두 프로젝트 전체 fixture다. 실제 모델/전송/비용·사용자 checkout/외부 서비스·Git 경계를 유지한다.

- 기본 release3제품/앱·helper strict서명 **exit0·warning0**다. 기존 경로594→597, 삭제/허용 밖 변경0·일반 파일568개/링크15개 및 고정 source/test8개 hash 보존, 문서742개 로컬 링크·ctx/diff 검사를 마쳤다. 릴리스 뒤 여유 공간 약453MiB다. 구현/검증 누적 경계에서 같은 local/xhigh 새 채팅으로 P8-B 후속부터 인계하고 이 채팅의 편집을 종료한다. 정확한 컨텍스트 비율은 조회하지 않았다.

### Workflow P8-A 비교 계산·가명 공개 패키지 (2026-12-07)

- 배정 전체 분모의 K1/K2/K3·실패/취소/기한 초과/미확인·공통 시간 한 번 합산/균등 배분·설문/7일 품질 관찰을 순수 함수로 추가했다. 전체 누락 provider를 남기고 수기 usage·부분 범위·미정산·다른 모델 조건의 절감률을 차단한다. [validation §49](../workflow-mvp-validation.md)·WORKFLOW-094가 정본이다.
- 숫자 dataset을 패키지별 가명으로 다시 구성한 JSON/CSV/Markdown·hash manifest를 생성·검증·새 로컬 디렉터리에 저장한다. 원래 ID/config hash·자유 입력·회고/보관/개선은 제외한다. hash를 다시 만든 변조도 재계산과 대조한다. 기존 usage → 비교 관측값 변환은 읽기 전용이며 평가/ledger/전체 시간·정산 완료를 추정하지 않는다.
- 관련 **94 tests/4.997초/exit0·실패/skip0·warning0**다. 새17개와 기존77개이며 손계산·빈/0·실패 비용·누락/수기/출처/버전·범위/중복/overflow·가명/변조/CSV·새 디렉터리 저장/덮어쓰기 차단과 기존 usage/사람 시간/회고/저장소를 포함한다.
- **P8 전체 미완료.** 이번은 계산/패키지 라이브러리다. study 사전 등록·배정/평가/결과 근거의 영속 gate, 수동 A 실행/import·block 공통 타이머, 성과/명시 export UI, 두 프로젝트 diamond 통합 fixture는 다음 P8-B 이후다. bool 입력 검사는 사전 등록 증명이 아니며 package verify는 내부 일관성만 검사한다.
- 실제 모델 smoke/파일럿·원문 전송/비용/사용자 checkout/외부 서비스·기기·계정·게시 경계와 기존 P7/이전 실패를 유지한다. 기본 release3제품/서명·보존/인계 최종 결과는 §49를 따른다.
- 기본 release3제품/앱·helper strict서명 exit0·warning0, 경로589→594/삭제·허용 밖 변경0·기존 일반 파일564개/링크15개·고정 source/test8개 보존, 문서762개 로컬 링크/ctx/diff 검사를 마쳤다. 여유 공간 약476MiB다. 구현·검증이 누적된 경계에서 같은 local/xhigh 새 채팅에 남은 P8을 인계하고 기존 채팅의 편집을 종료한다. 정확한 컨텍스트 비율은 조회하지 않았다.

### Workflow P7-F 회고 개선 diff·판단·미래 지침 버전 (2026-12-07)

- 회고 상세에서 사람이 근거/추가 절차/이유를 저장하고 diff 확인 뒤 적용/보류/제외한다. 프로젝트별 immutable 이력·revision/중복 방지·저장 미확인 복구와 등록 부재의 읽기 전용 표시를 연결했다. [validation §48](../workflow-mvp-validation.md)·WORKFLOW-093을 따른다.
- 적용한 추가 절차 버전은 이후 새 작업/실패 후속/만료 초안의 계획·실행·재개방에 고정한다. 기존 scope/ContextManifest·결과/기한/횟수·필수 지침/권한·SQL/schema를 유지한다. 자동 제안·적용문 수정/철회는 구현하지 않은 누적 방식이다.
- 최종 집중 **64 tests/7.379초/exit0·실패/skip0·warning0**다. 실제 합성 Workspace v1/v2·이전 manifest 보존/재개방, 저장 전후3경계·동시/중복·근거 변조/손상·외래/취소/등록 부재/미확인 복구를 확인했다. 정적 diff/적용 문구는 확인했으나 기본 버튼/toggle placeholder로 native UI 통과가 아니다.
- 확장 **151 tests/150통과·1실패/120.155초/exit1**에서 기존 후속 작업의 후보 검토 요청이 없었다. 같은 시험 단독 **1 test/57.115초/exit0**이며 원인 미확정/미해결로 남긴다. 기존 §42·§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패도 유지한다.
- **P7 전체/P8 미완료.** 다음은 P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export다. 개선 이력/본문/이유·회고/초안/보관 proof/receipt·원문/경로/오류는 공개 export에서 제외한다.32KiB 초과 대형 회고·unknown 복구 UX와 actual 모델 smoke/파일럿 허용 경계를 유지한다.

- 기본 release3제품·앱/helper strict서명 exit0·warning0, 경로582→589/삭제·허용 밖 변경0·고정 source/test14개 보존과 문서/ctx 검사를 마쳤다. 여유 공간 약537MiB이다. 구현·검증 누적 뒤 작업 경계에서 프로젝트 규칙에 따라 같은 local/xhigh 새 채팅으로 P8을 인계하고 이 채팅은 편집을 종료한다. 정확한 컨텍스트 비율은 조회하지 않았다.

### Workflow P7-E 완료 회고 후 자동 보관·화면 갱신 (2026-12-07)

- 회고 생성/원래 호출 확인에서 완료 회고를 저장한 뒤 P7-D와 같은 종료·현재성 gate로 자동 보관한다. 보관 오류는 별도 안내로 표시하며 저장된 회고/개발 결과를 실패로 바꾸거나 제공자를 재호출하지 않는다. 자동/명시 보관은 같은 저장 경로·기존 receipt로 수렴한다. [validation §47](../workflow-mvp-validation.md)·WORKFLOW-092를 따른다.
- 회고 초안과 보관 뷰가 같은 보관 모델을 사용한다. 생성/조회/종료 확인 뒤 receipt를 새로 읽고, 오래된 조회와 겹친 요청도 끝난 뒤 다시 읽는다. 활성/보관 목록 갱신과 원래 상세를 유지한다. 저장 장애의 재개방은 원래 call/receipt를 조회하며 읽기만으로 모델/보관 쓰기를 재실행하지 않는다.
- 관련 **123 tests/84.480초/exit0·실패/skip0·warning0**다. 실제 합성 Workspace 자동/명시 보관·종료 근거6종 누락·보관 저장 전후3경계 예외·중복/재개방과 화면 모델/SwiftUI 문구 갱신을 포함한다. 정적 ImageRenderer는 기본 macOS 버튼을 placeholder로 출력하여 버튼 외형/클릭·native UI 검증이 아니다. 기본 release3제품/앱·helper strict서명 exit0·warning0이며 최종 보존은 §47을 따른다.
- **P7 전체/P8은 미완료.** 다음은 개선 diff·적용/보류/제외·새 지침 version과 미래 작업 적용, 이어 P8 성과/비교·수동 A/block 시간/사전 배분·익명 export다. 기존32KiB 한도/작은 시험 전용 완료 근거·대형 회고/미확인 호출 복구 UX 제약을 유지한다. 이전 §42·§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패도 미해결이다.


- P7-E 자동 보관·동시성 재현/수정·장애 회귀·release 검증을 마친 작업 경계에서 같은 프로젝트 local/xhigh 새 채팅에 개선/미래 지침·P8을 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 기존 채팅은 파일 편집을 종료하고 모든 미커밋을 보존한다. 릴리스 직후 약571MiB이므로 다음 빌드 전 공간을 확인한다.

### Workflow P7-D 명시 보관·종료 근거 대조·활성/보관 목록 (2026-12-07)

- 회고 상세의 `보관 조건 확인 → 세션 보관`을 Workspace/저장소에 연결했다. 정확한 반영·E2E 완료, 동일 결과의 저장된 근거/완료 회고, 모든 계획·실행·검증·반영·E2E·회고 호출의 종료 근거를 대조한다. 보관 이력과 이벤트만 같은 metadata 트랜잭션에 저장하고 원래 workflow/control·결과/기한/시도·ContextManifest를 바꾸지 않는다. [validation §46](../workflow-mvp-validation.md)·WORKFLOW-091을 따른다.
- 보관 뒤 활성 목록에서 제외하고 `보관됨` 목록/회고/상세·usage에서 원래 기록을 다시 연다. 재개방의 일시정지 복원·기한 관측과 새 예약/회고 호출에서 보관 작업을 제외한다. 같은 작업의 중복 보관은 기존 기록으로 수렴한다. 파일 삭제는 없다.
- 최종 관련 **119 tests/67.155초/exit0·실패/skip0·warning0**, 기본 release3제품/앱·helper strict서명 **exit0·warning0**다. 저장 전후 오류·손상·다른 작업 응답·취소·미확인 재조회와 실제 합성 Workspace 정상/6종 종료 근거 누락·재개방을 포함한다. 선행 실패·보존/릴리스 세부는 §46을 따른다. native UI/부모 SIGKILL/실제 모델·전체 suite 완료로 확대하지 않는다.
- **P7 전체/P8은 미완료.** 이번 흐름은 명시 보관이며 설계의 완료 후 자동 보관 연결은 남아 있다. 기존32KiB 회고 입력 한도도 그대로다. 정상 보관 통합 시험은 원래 결과/반영/E2E를 담은 작은 시험 전용 근거를 사용했다. 전체 collector 출력의 대형 완료 workflow 생성 성공을 주장하지 않는다.
- 다음은 자동 보관의 결과/저장 오류 분리와 회고 화면 갱신, 개선 diff·적용/보류/제외·미래 지침 version, 이어 P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export다. 이전 §42·§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패는 해결하지 않았다. 같은 checkout/단일 agent·미커밋과 실제 모델/전송·비용·사용자 checkout/외부 서비스·Git 경계를 유지한다.


- P7-D 명시 보관·최종 회귀/릴리스·보존을 마친 경계에서 같은 프로젝트 local/xhigh 새 채팅으로 자동 보관·개선/P8을 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 기존 채팅은 편집을 멈추고 모든 미커밋을 보존한다. 릴리스 후 약574MiB이므로 다음 빌드 전 공간을 확인한다.

### Workflow P7-C 합성 Codex 회고 초안·인용 검증·회고만 재시도 (2026-12-07)

- 저장된 P7-B 근거 → 등록된 읽기 전용 합성 Codex → 관찰/원인 가설 분리 → 근거 ID/hash/원문 구절 검증 → 별도 호출·초안 저장을 Workspace와 실제 `회고` 화면에 연결했다. 실패한 회고만 새 요청으로 재시도하고 원래 작업/실행/기한/결과·ContextManifest는 수정하지 않는다. [validation §45](../workflow-mvp-validation.md)·WORKFLOW-090이 정본이다.
- 호출 예약·결과와 전용 이벤트를 기존 metadata 트랜잭션에 저장한다. 같은 요청은 재제출하지 않으며 미확인 호출은 원래 journal/receipt/child/응답 조회로만 해결한다. 종료 근거 없는 호출은 계속 차단한다. 실패·재시도 회고 usage를 같은 작업 집계/화면과 다음 근거 수집에 포함하며 누락은0이 아니다.
- 최종 관련 **124 tests/10.720초/exit0·실패/skip0·warning0**다. 새16개와 기존108개로 실제 합성 Codex 프로세스·읽기 전용·잘못된 인용·실패 비용/재시도·Workspace 재개방·화면 모델·예약/결과 저장 전후3경계 예외·손상·실행과의 동시 제출 차단을 포함한다. native 클릭/부모 SIGKILL/actual gate가 아니다. 릴리스·보존은 §45를 따른다.
- **P7 전체/P8은 미완료.** 입력은 기존 `WorkflowContextPacket`의32KiB 한도를 유지하며 초과하면 근거를 자르지 않고 예약 전에 거절한다. 대형 기록 분할 생성은 아직 없다. 인용 일치 검사는 해석의 정확성이나 원인의 사실성을 보증하지 않는다. 다음은 결과/회고 저장과 모든 provider/검증/반영/E2E 자식 종료 근거 뒤 보관, 개선 diff·적용/보류/제외·미래 지침 version, 이어 P8 성과/비교·수동 A/block 시간/사전 배분·익명 export다.
- 기존 §42·§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 이번 통과로 닫지 않는다. 같은 checkout·단일 agent·모든 미커밋과 실제 모델/개인 원문 전송·비용·사용자 checkout/외부 서비스·Git 협업 경계를 유지한다.


- P7-C의 생성/재개방·관련124개 회귀·최종 release/서명·문서/보존 검사를 마친 작업 경계에서 같은 프로젝트 local/xhigh 새 채팅으로 남은 보관·개선/P8을 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 기존 채팅은 편집을 멈추며 미커밋을 보존한다. 릴리스 후 약606MiB이므로 다음 빌드 전 공간을 확인한다.

### Workflow P7-B 회고 근거 수집·저장·목록/상세 (2026-12-07)

- 실제 `회고` 화면에서 합성 작업 선택 → 현재 근거 수집 → 작업명/기간/상태·오류 필터 → 근거 상세/원래 작업 열기를 연결했다. 결과·실패·실행/검증·사람 개입·이벤트·원래 manifest·계획/실행 usage를 출처 ID와 해시로 보존한다. [validation §44](../workflow-mvp-validation.md)·WORKFLOW-089가 정본이다.
- 별도 immutable 회고 기록과 이벤트를 기존 metadata 트랜잭션에 저장한다. 원래 workflow/control/기한/결과/시도/명령·ContextManifest와 SQL/schema는 바꾸지 않는다. source CAS·요청 ID 중복 방지·손상 차단·저장 미확인 후 읽기 전용 대조를 제공한다. 진행/실패/미확인 작업도 역사 기록으로 저장할 수 있으나 완료/종료 확인/보관 권한을 부여하지 않는다.
- 최종 관련 **88 tests/2.258초/exit0·실패/skip0·warning0**다. 새15개와 기존73개이며 실제 Workspace/화면 모델 재개방·원래 합성 runtime manifest/usage·binding 불변·저장 전후3경계 예외·외래 응답과 실패/취소/누락 usage를 포함한다. native 클릭·부모 SIGKILL·전체 suite/actual gate는 아니다. 릴리스/보존 결과는 §44를 따른다.
- **P7 전체/P8은 미완료.** 다음은 저장된 근거를 입력으로 하는 합성 Codex 회고 초안·관찰/가설/근거 검증·동일 작업 usage 귀속·회고만 재시도다. 이어 결과/회고 저장과 모든 자식 종료 근거 뒤 보관, 개선 diff·적용/보류/제외·미래 지침 version, P8 성과/비교·수동 A/block 공통 시간/익명 export를 진행한다. 현재 목록/상세는 근거 기록 단계이며 생성/개선/보관 기능은 없다.
- 기존 §42·§40·P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 이번 통과로 닫지 않는다. 현재 checkout·미커밋·기존 파일·단일 agent와 실제 모델/개인 전송·비용·사용자 checkout/외부 서비스·Git 협업 경계를 유지한다.


- P7-B 저장/화면·회귀·릴리스/보존을 마친 작업 경계에서 같은 프로젝트 local/xhigh 새 채팅에 합성 회고 생성 이후를 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 기존 채팅은 편집을 멈추며 미커밋과 원래 근거를 보존한다. 릴리스 뒤 공간 약629MiB이므로 다음 빌드 전에 다시 확인한다.

### Workflow P7-A 사람 타이머·선택 설문·보정 이력 (2026-12-07)

- P7 중 사람 측정을 먼저 실제 작업 화면 → Workspace → 저장소에 연결했다. 작업/초기 설정 시간을 구분하고 저장소 전체에서 한 타이머만 허용한다. 선택 설문 미응답/시간 누락은 nil이며, 원기록을 유지한 보정 이유·시각·로컬 작성자 이력을 추가한다. [validation §43](../workflow-mvp-validation.md)·WORKFLOW-088이 정본이다.
- 기존 metadata에 명령별 기록을 추가하고 기존 이벤트와 같은 트랜잭션으로 저장한다. 별도 측정 revision/요청 ID로 동시·중복·응답 미확인을 처리하며 원래 workflow/control/기한/결과·시도·명령과 SQL/schema는 바꾸지 않는다. 재개방 epoch 단절·벽시계 변경은 미확인 시간이며 중지/명시 보정 뒤에만 새 타이머를 허용한다.
- 최종 관련 **81 tests/1.865초/exit0·실패/skip0·warning0**다. 실제 Workspace 재개방/화면 모델, 두 프로젝트 동시 시작, 저장 전후 예외 주입, 손상 기록, 늦은/외래 UI 응답과 중복을 검증했다. native UI·부모 SIGKILL 시험은 아니다. 릴리스/보존 결과는 §43을 따른다.
- **P7 전체/P8은 미완료.** 다음은 회고 근거 수집·Codex 합성 회고/해당 usage 귀속·요약만 재시도·결과/회고 저장과 모든 프로세스 종료 확인 뒤 보관·개선 diff/미래 지침 version이다. 시간은 기록된 구간 합계이며 전체 포착의 완전성을 주장하지 않는다. P8 block 공통 시간/사전 배분·수동 A·성과/export는 아직 후속이다.
- 기존 P6-K31개 중1실패/단독 통과·P6-I22개 중4실패/6 issues·각 단독 통과 및 이전 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 그대로 유지한다. 이번 검사로 해결하지 않았다. 같은 checkout·미커밋·단일 agent·기존 파일과 실제 모델/전송·비용·사용자 checkout/외부 서비스·Git 협업 경계를 유지한다.

- 저장·재개방·UI/회귀·릴리스의 작업 경계에서 최종 보존 확인 뒤 같은 프로젝트 local/xhigh 새 채팅으로 남은 P7/P8을 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 기존 채팅은 편집을 멈추며 전체 대화 복제 없이 핵심 문서만 전달한다.

### Workflow P6-K 기한 경과 작업의 새 구현 초안 (2026-12-07)

- 반영 intent 없는 기한 경과·미완료/미승인 작업에서 **명시 근거 조회 → 새 목표/확인 → 출처를 보존한 새 초안 → 별도 계획/검토/승인**을 Workspace/진행·계획 화면에 연결했다. optional `WorkflowRestartOrigin`에 원래 작업/계획·revision·전체/현재 검토 기한·예약/시도·산출물/검토 결과 ID·workflow/실행 근거/새 scope digest를 고정한다. [validation §42](../workflow-mvp-validation.md)·WORKFLOW-087이 정본이다.
- 원래 작업당 초안 하나와 생성 이벤트를 기존 store 잠금/트랜잭션으로 저장한다. 동시 요청·저장 전후 오류·응답 미확인·재개방·오래된 근거/scope·미확인 자식·늦은/외래 UI 응답을 처리한다. 이전 산출물은 새 구현 입력으로 자동 적용하지 않는다. 원래 aggregate/control·기한·결과/횟수·일반 실행/검토 gate와 SQL/schema는 유지한다.
- 현재 HEAD가 이동한 경우 만료 작업을 **역사 조회용**으로 복원한다. 새 초안만 현재 scope를 얻고 기존 실행/반영 메서드의 원래 base gate는 유지한다. source digest는 집합만 정렬한다. 검토 결과 참조를 코드 artifact 파일로 읽던 새 재개방 오류를 재현하고 별도 결정 기록으로 검증하도록 수정했다.
- 최종 새 초안/기존 화면·저장/모델 **75 tests/39.379초/exit0·실패/skip0**다. 재컴파일에서 기존 `WorkflowOrchestrationTests.swift:311` unused-try 경고12 diagnostics가 발생했으며 해당 시험은 수정하지 않았다. 검토 기한 단독 판정은 주입 시각의 순수 경계 시험이고 등록 Workspace 만료는 coordinator 미래 관측이다. 실제 부모 SIGKILL/native·전체 suite/actual gate 증명이 아니다.
- 별도 기존 최초 반영/E2E 실패 후속·계획/산출물 회귀 **31 tests 중30통과·1실패/79.194초/exit1·1 issue·warning0**를 보존한다. 기존 최초 반영 Workspace 시험의20초 관측 후 검토 행 nil이며 이번 역사 재개방 전 위치다. 단독 대조와 릴리스·최종 보존 결과는 §42에 기록한다. 이전 P6-I22개 중4실패/6 issues와 각 단독 통과, P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패와 합치거나 해결로 닫지 않는다.
- 최종 소스의 기존 최초 반영 단독 대조 **1 test/51.267초/exit0·warning0**, 기본 release3제품/앱·helper strict서명 **exit0·warning0**다. 결합 실패를 해결로 닫지 않는다. 보존 검사와 세부 로그는 §42를 따른다. release 후 여유 공간 약693MiB이므로 다음 빌드 전에 다시 확인한다.
- 다음은 **P7 회고/보관·지침/사람 측정**, 이어 **P8 성과/export**다. 전체 P6·P7/P8은 미완료다. 새 초안 저장의 부모 SIGKILL·실제 native UI/키보드/큰 글씨·새 정적 렌더·전체 Swift/Python suite·actual gate는 남아 있다.
- 여러 구현·선행 실패/원인 수정·재개방/별도 승인·회귀가 누적된 작업 경계다. 정확한 컨텍스트 비율은 조회하지 않았다. 최종 릴리스/문서/보존 검사를 마친 뒤 같은 프로젝트 local/xhigh 새 채팅으로 인계하고 기존 채팅은 편집을 멈춘다. 모든 미커밋·같은 checkout·단일 agent를 유지하며 새 개발 worktree/subagent·Git 협업·실제 모델/사용자 checkout/전송·비용/외부 서비스/기기/계정/게시 경계를 유지한다. Mac 잠금 접근을 반복하지 않는다.


### Workflow P6-J 기한 경과·검토 승인 후보의 최초 반영 (2026-12-07)

- **원래 반영 intent가 없는 기한 경과·검토 승인 후보**를 Workspace/변경 사항·기존 진행 화면에서 명시 조회→이유/확인/새 기한→별도 최초 반영으로 연결했다. `WorkflowInitialDeliveryApproval`과 optional `initialApproval`에 정확한 후보/대상/검토·workflow digest·원래 전체/검토 기한·새 execution ID·최대1시간 기한을 보존한다. [validation §41](../workflow-mvp-validation.md)·WORKFLOW-086이 정본이다.
- 소유 Git 잠금에서 승인 파일→journal→최초 intent를 보존하고 GO 직전/자식 수집 중 재대조한다. 원래 aggregate/control·기한·결과·예약/시도 횟수·SQL/schema와 일반 실행 gate는 유지한다. 미승인/변경 요청·손상·외부 변경·중복은 거절하며 E2E도 별도로 승인한다.
- 후보/검토·화면 **43 tests/81.069초**, 등록 Workspace 재개방/별도 E2E **1 test/51.402초**, 기존 반영/continuation **6 tests/77.311초**, 최종 화면 **34 tests/0.025초**가 각각 exit0·실패/skip0·warning0이다. 중복을 포함한 순차 별도 집합이다. 기본 release3제품/앱·helper strict서명도exit0·warning0이며 보존/문서 검사와 세부 로그는 §41을 따른다. release 뒤 여유 공간 약713MiB이므로 다음 빌드 전 다시 확인한다.
- **다음은 미완료·미승인 작업의 새 구현 초안·출처/중복 방지·새 계획 승인 흐름**이다. 기존 `새 작업` 메뉴/설명만으로 구현됐다고 하지 않는다. 원래 실행을 되살리거나 전역 base/기한·현재성/검토 gate를 완화하지 않는다. 이어 P7 회고/보관·지침/사람 측정, P8 성과/export를 진행한다. 전체 P6·P7/P8은 미완료다.
- 최초 승인 파일/intent 연결의 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더·전체 Swift/Python·actual gate는 미검증이다. 등록 시험의 원래 기한 경과는 coordinator 미래 관측이며 새 GO 기한 시험은 준비된 자식에서 실제 만료까지 대기한 checkpoint다. P6-I22개 중4실패/6 issues와 단독 통과·초기1초 실패 및 이전 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 각각 유지한다.
- 구현·선행 실패·GO/재개방/회귀/릴리스 검증이 누적된 경계다. 정확한 컨텍스트 비율은 조회하지 않았다. 최종 문서/보존 뒤 같은 프로젝트 local/xhigh 새 채팅에 핵심 문서만 인계하고 기존 채팅은 편집을 멈춘다. 같은 checkout/단일 agent·모든 미커밋과 Git 협업·새 개발 worktree/subagent·실제 모델/사용자 checkout/전송·비용/외부 서비스/기기/계정/게시 경계를 유지한다. Mac 잠금 접근을 반복하지 않는다.


### Workflow P6-I 반영 intent 이후 기한 경과의 별도 실행 승인 (2026-12-07)

- **원래 반영 intent가 있는 작업**의 미반영 취소 후 새 반영·부분 반영 파일 갱신·미실행/종료 확인 E2E를 별도 단일 실행 승인으로 Workspace/화면에 연결했다. 후보 diff·검토·대상·원래 기한을 재대조하고 이유·체크박스·확인 대화상자·새 기한을 지정한다. [validation §40](../workflow-mvp-validation.md), WORKFLOW-085, backlog 최신 절이 정본이다.
- continuation은 원래 intent/journal·workflow digest·전체/검토 기한, 작업 종류·새 execution ID·이유와 최대1시간 기한에 묶인다. 새 intent/파일 갱신 명령에서 참조하며 GO 직전/자식 수집 중·E2E 결과 저장 전에 검사한다. 원래 aggregate/control·기한·시도/예약 횟수·결과와 SQL/schema, 기존 실행의 기한·현재성·검토 gate는 유지한다.
- 복구/화면/등록 Workspace 재개방 **35 tests/88.913초/exit0**, 기존 기한·검토/최종 화면 **38 tests/77.329초/exit0**다. 두 집합 모두 실패/skip0·warning0이며 중복을 포함한 별도 실행이다. 초기1초 기한 시험의 결합 실패/단독 통과와 GO 직전 만료 시각까지 기다리는 시험 변경은 §40을 따른다.
- 기존 반영/취소/종료 확인/E2E 결합 **22 tests 중18통과·4실패/214.070초/exit1·6 issues·warning0**다. 기존20/30초 관측 뒤 review nil3시험(4 parameter)과 incomplete1시험(2 parameter)이다. 같은 코드·기한의 순차 단독 대조는 각각1 test/50.648·77.203·59.270·72.839초로 모두 통과했다. 원인 미확정이고 앞선 실패들과 합치거나 단독 통과로 닫지 않는다.
- 기본 release3제품/앱·helper strict서명 **exit0·warning0**다. 최종545개 중 허용 밖 변경/삭제0개, 기존 일반 파일508개·링크15개와 소스/시험15개 고정 hash를 확인했다. 로컬 문서 링크746개/ctx·diff·whitespace 검사도 통과했다. release 후 여유 공간은 약665MiB이므로 다음 빌드 전 다시 확인한다. 상세는 §40을 따른다.
- **P6 전체·P7/P8은 미완료.** 반영 intent 전의 기한 경과 작업은 이 API의 범위가 아니다. 이 후속 사용자 흐름을 원래 실행을 되돌리지 않는 경계로 연결한 뒤 P7 회고/보관·지침/사람 측정과 P8 성과/export를 계속한다. 조회 API만으로 사용자 흐름을 대신하지 않는다.
- 새 승인 저장/명령·intent 연결 및 이전 P6-H 종료 확인/E2E 교체의 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더·전체/actual gate는 미검증이다. 등록 시험의 원래 기한 경과는 coordinator 미래 시각, E2E terminal 유실은 합성 journal 변경이다. 기존 P3-O/P3-L·성능·P5-B diamond·P6-B15초·P6-H30초 실패를 별도로 보존한다.
- 같은 checkout/단일 agent·모든 미커밋을 유지한다. 여러 구현·실패 대조·재개방/회귀의 작업 경계이며 최종 문서·보존을 마친 뒤 핵심 문서만 같은 프로젝트 local/xhigh 새 채팅에 인계한다. 정확한 컨텍스트 비율은 조회하지 않았고 기존 채팅은 인계 전에 편집을 멈춘다. 새 개발 worktree·subagent·Git 협업·실제 모델/사용자 checkout/전송·비용/외부 서비스·기기·계정·게시는 하지 않는다.


### Workflow P6-H 미확인 반영·E2E 자식 종료 확인·별도 새 실행 (2026-12-07)

- Workspace/변경 사항 화면에서 원래 실행 ID·자식 관측을 열고 종료 확인 체크박스·이유·명시 확인을 저장한다. 반영 명령/E2E intent·journal digest에 묶인 별도 사람 확인이며 원래 exit/결과를 성공으로 바꾸지 않는다. [validation §39](../workflow-mvp-validation.md), WORKFLOW-084, backlog 최신 절이 정본이다.
- 반영은 실제 ref/index/파일 대조 뒤 기존 미반영 취소/새 승인 또는 원래 파일 갱신 승인으로 이어진다. E2E는 원래 미확인을 보존하고 별도 새 실행 승인으로 새 intent/worktree를 만든다. 이전 intent/history·journal과 optional supersedesIntentID를 보존한다. 살아 있는 자식/그룹·손상/누락/변경 근거·외래 ID는 차단한다.
- 복구·등록 Workspace 재개방/화면 **32 tests/86.517초/exit0**. 기존 반영 결합 **32 tests 중31통과·1실패/121.452초/exit1**이며 기존 취소 시험의30초 관측 뒤 검토 행 nil이 원인 위치다. 같은 소스/조건의 단독 대조는 **1 test/70.179초/exit0**이나 결합 실패를 해결로 표시하지 않는다. 실제 로그·경고·나머지 검증은 §39를 따른다.
- 기존 E2E 결과/미확인 슬롯·부모 SIGKILL14경계 **3 tests/164.310초/exit0**, 기본 release3제품/앱·helper strict서명 **exit0·warning0**. 최종542개 중 허용 밖 변경/삭제0개와 소스/시험10개 hash를 확인했다. release 후 여유 공간은 약734MiB다. 이 결과는 전체 결합/성능/native UI·actual gate 완료가 아니다.
- **P6 전체·P7/P8은 미완료.** 다음은 기한 경과 후 계속 진행하는 사람 승인 복구 UX다. 원래 aggregate/control·기한·예약/시도 횟수·결과와 현재성/검토 gate를 전역 완화하지 않는다. 이어 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다.
- 새 종료 확인/새 E2E intent 교체 구간 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더는 미검증이다. 기존 P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패와 이번 결합 실패를 분리 유지한다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
- 구현·실패 대조·재개방·결합 실패 진단이 누적된 작업 경계다. 최종 문서/보존 검사 뒤 핵심 문서만 같은 프로젝트 local/xhigh 새 채팅에 인계하며 기존 채팅은 편집을 멈춘다. 정확한 컨텍스트 비율은 조회하지 않았다. 빌드 전에 여유 공간을 다시 확인하고 기존 파일은 삭제하지 않는다.

### Workflow P6-G 미반영 승인 취소·근거 보존·새 승인 (2026-12-07)

- 실제 Workspace/변경 사항 화면에서 미반영 승인 취소 → 후보 근거 재조회 → 새 반영 승인을 연결했다. 원래 intent/history·journal과 취소 이유/시각을 보존하며 새 intent는 직전 취소 ID를 참조한다. [validation §38](../workflow-mvp-validation.md), WORKFLOW-083, backlog 최신 절이 정본이다.
- 부분 반영·외부 변경·미확인/손상 실행 기록은 취소로 해제하지 않는다. 기한 경과 취소는 가능하지만 새 승인은 기존 기한·현재성·검토 gate로 차단한다. aggregate/control·기한·횟수·원래 결과와 SQL/schema는 유지하며 기존 구현 pause/resume/stop도 계속 차단한다.
- 취소/화면 **28 tests/78.547초**, 기존 반영·새 승인 후 E2E **9 tests/108.088초**가 각각 exit0·실패/skip0·warning0이다. 중복을 포함한 순차 별도 집합이다. 기본 release3제품/앱·helper strict 서명도exit0·warning0이며 최종540개 중 허용 밖 변경/삭제0개를 확인했다. 상세와 선행 실패는 §38을 따른다. 전체 결합·성능/native UI/actual gate 완료를 뜻하지 않는다.
- **P6 전체·P7/P8은 미완료.** 다음은 미확인 반영/E2E 자식과 기한 경과 후 계속 진행하는 사람 확인 복구 UX다. 이어 P7 회고/보관·지침/사람 측정, P8 성과/export를 진행한다.
- native UI/키보드/큰 글씨·새 정적 렌더·이번 취소/재승인 부모 SIGKILL은 미검증이며 기존 P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패를 유지한다. 같은 checkout·모든 미커밋을 보존하고 단일 agent로 진행한다.
- 구현·재승인 선행 실패·기한 계약 대조·재시작/화면 검증이 누적된 경계다. 최종 문서/보존 검사 후 핵심 문서만 같은 프로젝트 local/xhigh 새 채팅에 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 기존 채팅은 인계 후 편집을 멈춘다. release 후 여유 공간은 약757MiB이므로 다음 빌드 전에 다시 확인한다.


### Workflow P6-F 전체 진행 판정·E2E/실패 후속 재개 (2026-12-07)

- 명시 Workspace 상세 조회와 진행 화면 상단에 반영·E2E 결과 및 원래 실패의 후속 작업을 연결했다. 구현 aggregate/control과 전체 판정을 구분하며 기존 저장 형식·기한·시도/결과는 유지한다. [validation §37](../workflow-mvp-validation.md), WORKFLOW-082, backlog 최신 절이 정본이다.
- 정확한 반영 및 종료·GO/exit·명령/worktree·checkout 보존 근거가 있는 E2E만 완료로 표시한다. 미설정/미실행/미확인/실패/timeout/취소·부분 반영·외부 변경을 구분하고 마지막 대조 시각을 표시한다. 주기 feed에는 Git 대조를 추가하지 않았다.
- 반영 intent가 있는 작업의 기존 구현 제어로 원래 이력이 바뀌는 회귀를 재현해 Workspace와 화면에서 차단했다. 명시 E2E 및 실패 후속 초안 열기/새 계획으로 이어지며 외래·늦은 응답/조회 오류와 중복 동작을 차단한다.
- 관련 **24 tests/62.536초**, 기존 Workspace/화면 **27 tests/53.692초**, 최종 실행 제어/화면 **24 tests/99.523초**가 각각 exit0·실패/skip0·warning0이다. 중복을 포함한 순차 별도 집합이며 기본 release3제품/앱·helper strict 서명도exit0·warning0이다. 최종539개 중 허용 밖 변경/삭제0개와 일반 파일510개·링크15개 및 소스/시험8개 고정 hash를 확인했다. 상세는 §37을 따른다. 전체 결합/성능/native UI gate를 뜻하지 않는다.
- **P6 전체·P7/P8은 미완료.** 다음은 미반영 intent 취소/새 승인과 미확인 자식·기한 경과의 사람 확인 복구다. 이후 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다.
- native UI·키보드·큰 글씨·정적 렌더·이번 변경의 부모 SIGKILL은 미검증이다. 기존 P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패와 actual gate를 유지한다. 같은 checkout/단일 agent·미커밋을 보존하고 Mac 잠금 접근·Git 협업·새 개발 worktree·subagent는 수행하지 않는다.
- 여러 구현·선행 실패·복원/기존 제어 검증이 누적된 경계다. 최종 문서/보존 검사 뒤 같은 프로젝트 local/xhigh 새 채팅에 핵심 문서만 인계하고 기존 채팅은 편집을 멈춘다. 정확한 컨텍스트 비율은 조회하지 않았다. release 뒤 여유 공간은 약774MiB이므로 다음 빌드 전 다시 확인한다.

### Workflow P6-E E2E 실패 후속 초안·출처·중복 방지 (2026-12-07)

- 변경 사항의 실패/시간 초과 E2E에서 명시적으로 후속 초안을 만들고 기존 작업/계획 화면으로 연다. 원래 작업·계획/검토 attempt·merge·candidate·artifact 목록·E2E intent/journal digest와 실패 fingerprint를 immutable 출처로 보존한다. [validation §36](../workflow-mvp-validation.md), WORKFLOW-081, backlog 최신 절이 정본이다.
- Workspace가 표시한 E2E 근거를 다시 읽고, 종료/checkout 보존과 현재 반영 상태·새 scope를 확인한다. 같은 실패의 초안은 저장소 잠금과 기존 초안/이벤트 트랜잭션으로 하나만 생성한다. 일반 생성 경로와 재개방 검사도 중복을 거절하며 기존 nil 기록·SQL/schema·Package/CI는 유지한다.
- 재시작·저장 결과 미확인 뒤에도 같은 초안을 연다. 초안 작성은 모델 호출/새 구현/E2E/반영을 실행하지 않는다. 사용자의 명시 계획 생성에서 새 base와 원래 실패 출처를 필수 목표 입력으로 전달한다. 중복/늦은 UI 응답과 저장 후 목록 갱신 실패를 처리하며 원래 근거로 돌아갈 수 있다.
- 최종 관련 **48 tests/54.561초**, 실제 Workspace 재시작/명시 계획 및 잘못된 출처 거절 **2 tests/55.384초**가 각각 exit0·실패/skip0·warning0이다. 기존 회귀 **13 tests/75.650초**도 exit0·실패/skip0·warning0이며, 기본 release3제품/앱·helper strict 서명도 exit0·warning0이다. 최종537개 중 허용 밖 변경/삭제0개와 일반 파일500개·링크15개 및 소스/시험16개 고정 hash를 확인했다. 상세는 §36을 따른다. 전체 결합/성능/native UI gate를 뜻하지 않는다.
- **P6 전체·P7/P8은 미완료.** 다음은 반영/E2E 이후 전체 진행 상태와 후속 재개, 미반영 intent 취소/새 승인과 미확인 자식/기한 경과의 사람 확인 복구 UX다. 이후 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다. 조회 API만으로 사용자 흐름을 대신하지 않는다.
- 실제 native UI·큰 글씨·새 정적 렌더·이번 초안 저장의 부모 SIGKILL은 미검증이다. 기존 P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패와 actual gate를 유지한다. 같은 checkout/단일 agent·미커밋을 보존하고 Mac 잠금 접근·Git 협업·새 개발 worktree·subagent는 수행하지 않는다.

- 구현·선행 실패·저장/재시작·릴리스 검증이 누적된 경계다. 최종 보존/문서 검사 후 local/xhigh 새 채팅에 핵심 문서만 인계하고 기존 채팅은 편집을 멈춘다. 정확한 컨텍스트 비율은 조회하지 않았다. 릴리스 후 여유 공간은 약818MiB이므로 다음 빌드 전에 다시 확인한다.

### Workflow P6-D 명시 artifact 보완·재시작·새 후보 검토 (2026-12-07)

- 변경 사항 화면에서 현재 후보의 직전 코드 artifact와 보완 지시를 선택하고, append-only 입력 선택·후손/검토 무효화·재시도 허용·일시정지를 한 CAS로 저장한다. 사용자 재개 후 새 attempt/worktree→새 immutable artifact→새 후보 검증/검토로 이어진다. [validation §35](../workflow-mvp-validation.md), WORKFLOW-080, backlog 최신 절이 정본이다.
- 새 시도의 직접 parent는 선택한 artifact이고 원래 dependency artifact 목록도 대조한다. 같은 단계의 명시 계보만 허용하며 오래된 후손/새 조상 혼합을 거절한다. 반영 intent·미확인 제공자·기한/시도 한도 경계를 유지한다. 기존 nil 기록과 최초 입력 retry를 보존하며 SQL/schema·Package/CI/전역 동시 설정은 바꾸지 않았다.
- 변경 요청 직후 같은 후보를 자동 재검토하던 경로를 회귀로 재현해 차단했다. 화면은 선택/지시·보완 이력·이전 결과·명시 재개와 중복/늦은 응답 차단을 제공한다. 재시작은 선택을 유지하며 자동 제출하지 않는다. Workspace close는 보완 task를 취소·대기한다.
- 최종 소스 관련 **59 tests/49.703초**, 기존 artifact bridge/검토·반영·복구 **36 tests/73.069초**, 실제 Workspace 변경 요청→보완→재시작→새 검토 승인 **1 test/83.125초**가 각각 exit0·실패/skip0·warning0이다. 합성 HEAD/raw index/파일 보존을 확인했다. 전체 결합·성능·native UI gate를 뜻하지 않는다. 기본 release3제품/앱·helper strict 서명도 exit0·warning0이다. 최종533개 중 허용 밖 변경/삭제0개, 기존 일반 파일496개·링크15개와 소스/시험16개 고정 hash를 확인했다. 상세는 §35를 따른다.
- **P6 전체·P7/P8은 미완료.** 다음은 실패 fingerprint/artifact에 묶인 후속 초안 중복 방지, 반영/E2E 이후 전체 상태·재개, 미반영 intent 취소/새 승인·미확인/기한 경과 복구 UX다. 이후 P7 회고/보관·사람 측정, P8 성과/export를 계속한다.
- 보완 자체의 부모 SIGKILL·native UI/키보드/큰 글씨·새 정적 렌더는 미검증이다. 기존 P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합15초 실패를 해결로 표시하지 않는다. 모든 미커밋·실제 모델/checkout/전송·비용/외부 서비스/기기/계정/게시 경계를 유지한다.
- 여러 구현·실패 분석·검증이 누적된 작업 경계다. 최종 문서/보존 검사 후 local/xhigh 새 채팅에 핵심 문서만 인계하고 기존 채팅은 편집을 멈춘다. 정확한 컨텍스트 비율은 조회하지 않았으며 전체 대화 fork·새 개발 worktree·subagent는 만들지 않는다.

### Workflow P6-C 반영 commit 전용 E2E·중단 기록·화면 연결 (2026-12-07)

- 별도 optional E2E 명령을 최초 runner 등록/planning scope에 고정했다. 정확한 merge intent·journal·등록·checkout snapshot에 묶인 전용 detached worktree에서 검증하며, 준비 Git와 검증 자식의 identity/GO/종료·출력·취소를 보존한다. [validation §34](../workflow-mvp-validation.md), WORKFLOW-079, backlog 최신 절이 정본이다.
- 기존 artifact/runner의 base HEAD 검사는 유지한다. 준비 디렉터리 교체를 차단하고, 실행 중/결과 저장 전 승인 현재성을 확인한다. 미완료 E2E는 같은 runner의 code/candidate/E2E 새 실행을 막는다. 반영과 E2E 상태를 분리하며 자동 reset/reapply/revert·중단 명령 재전송·worktree 삭제를 하지 않는다. Workspace/화면의 실행·재시작 조회·종료 중 취소·중복/늦은 응답 차단을 연결했다.
- 제품 최종 소스 관련 **41 tests/143.113초/exit0·실패/skip0**다. 기존 `WorkflowOrchestrationTests.swift:311`의 unused-try 1곳이 진단3회(문맥 포함6줄) 출력됐다. 별도 Workspace 정상/close 취소 **1 test(2모드)/58.606초/exit0·warning0**, 실제 부모 SIGKILL14경계 **1 test/149.034초/exit0·warning0**를 확인했다. 소스·시험11개 고정 hash를 유지했고 기본 release3제품/strict 서명도 exit0·warning0이다. 최종530개 중 허용 밖 변경/삭제0개이며 상세 보존/검증 수치는 §34를 따른다.
- **P6 전체·후보 보완·P7/P8은 미완료.** 다음은 직전 artifact 입력을 명시 선택한 새 attempt·후보·재검증/검토와 실패 근거에 묶인 후속 초안 중복 방지다. 일반 retry는 보완 입력 선택과 다르다. 미반영 intent 취소/새 승인·미확인/기한 경과 복구·반영/E2E 이후 전체 진행 상태/재개 UX도 남는다.
- 실제 UI/키보드/큰 글씨·새 정적 렌더는 미검증이며 Mac 잠금 접근을 반복하지 않았다. P3-O/P3-L·성능과 P5-B diamond 지연을 해결로 표시하지 않는다. 같은 checkout/단일 agent·모든 미커밋과 actual 모델/checkout/전송·비용/외부 서비스/기기·계정/게시 경계를 유지한다.
- 여러 구현·실패 회귀·결합 검증이 누적된 작업 경계다. 최종 문서/보존 뒤 local/xhigh 새 채팅에 핵심 문서만 인계하고 원 채팅은 편집을 멈춘다. 정확한 컨텍스트 비율은 조회하지 않았으며 전체 대화 fork·새 개발 worktree·subagent를 만들지 않는다.

### Workflow P6-B 명시 합성 반영·소유 Git 명령·중단 복구 (2026-12-07)

- 정확한 후보/검토/대상을 다시 대조한 별도 반영 승인과 durable intent, 소유 Git 자식의 CAS→두 tree 파일 갱신을 Workspace/화면에 연결했다. 중단 후 관측은 쓰지 않고, `브랜치만 반영됨`에서 원래 index/파일과 자식 종료가 확인될 때 새 사람 승인으로 파일 갱신만 실행한다. [validation §33](../workflow-mvp-validation.md), WORKFLOW-078, backlog 최신 절이 정본이다.
- 기존 artifact/open/prepare/finalize/runner의 base HEAD 검사는 유지한다. intent에 묶인 별도 관측 복원·원래 planning configuration scope·completion/검토 역사 조회만 허용한다. 반영은 진행 중 후속 처리가 끝난 뒤 시작하며 intent가 있는 작업을 기존 후속 루프에서 제외한다. macOS Git shim의 hard link 때문에 실제 Git binary identity/hash를 고정했고 launcher의 단일 링크 검사는 그대로다.
- 제품 최종 소스 관련 **23 tests/295.029초/exit0·실패/skip0·warning0**, 이후 시험만 확장한 실제 부모 종료13경계의 **1 test/509.565초/exit0·warning0**다. 기본 release3제품/strict 서명도exit0·warning0이며 최종 보존527개·허용 밖 변경/삭제0개다. 상세는 §33을 따른다. 확장 결합의 기존 후속 진행15초 실패는 동일 제한 단독1개/97.049초에 통과했으나 결합 성능 해결로 보지 않는다.
- **P6 전체·E2E·후보 보완·P7/P8은 미완료.** 다음은 정확한 반영 commit의 전용 검증 worktree에서 별도 등록 명령·자식/중단/결과를 보존하는 E2E와 실제 화면 연결이다. 기존 candidate 검증을 E2E로 승격하거나 runner의 전역 base 검사를 완화하지 않는다. 미반영 intent 취소/새 승인과 미확인·기한 경과 복구 UX도 남는다.
- Mac 잠금 접근은 반복하지 않았다. 실제 UI/키보드/큰 글씨·새 정적 렌더는 미검증이다. 기존 P3-O/P3-L·성능과 P5-B diamond 지연을 유지한다. 합성 후속에는 추가 승인 불필요이며 실제 사용자 checkout/모델/전송·비용/외부 서비스/기기·계정/게시 경계를 유지한다.
- 같은 checkout/단일 agent·미커밋을 보존한다. 여러 조사·구현·실패 회귀를 거친 작업 경계에서 최종 검증/보존을 마친 뒤 local/xhigh 새 채팅으로 핵심 문서만 인계한다. 정확한 컨텍스트 비율은 조회하지 않았으며 원 채팅은 인계 후 편집하지 않는다.

### Workflow P6-A 후보 diff·검증 근거와 대상 checkout 조회 (2026-12-07)

- 후보 검토에 `후보 diff·검증 근거 열기`를 연결했다. 원래 review dispatch·preparation·사람 결정·검증 결과와 현재 후보를 대조한 뒤 전체 diff/변경 전후 파일/검증 명령·exit·timeout·출력 생략·로그를 표시한다. 조회는 명시 동작이며 주기 관측에 Git 대조를 추가하지 않았다. [validation §32](../workflow-mvp-validation.md), WORKFLOW-077, backlog 최신 절이 정본이다.
- 대상 snapshot은 등록 checkout/ref/expected OID/index tree와 identity·설정/index digest에 묶인다. 다른 target checkout·dirty·HEAD 이동·retry/stale·sparse/filter·index 숨김 플래그를 거절한다. 조회 중 프로젝트 전환의 늦은 결과/오류와 중복 조회를 차단한다. **반영 승인·durable merge intent·CAS·파일 갱신·보완 실행·E2E는 구현하지 않았다. P6 전체 및 P7/P8은 미완료다.**
- 최종 관련 **45 tests/136.563초/exit0·실패/skip0·warning0**이며 실행에만 `--disable-index-store -Xswiftc -gnone`을 사용했다. 실제 Workspace의 후보 조회와 HEAD/index bytes/worktree 보존, 실패 검증 표시 및 기존 후보/검토·UI 모델 회귀를 포함한다. release/최종 보존 수치는 §32를 따른다. Mac 잠금은 이전 인계의 제한으로 유지하며 이번 세션에서 접근을 반복하지 않았다. 실제 클릭/키보드/큰 글씨와 새 정적 렌더는 미검증이다.
- 후속은 기존 설계 §7.2의 **정확한 후보 명시 합성 반영→복구→E2E**와 후보 보완 실행이다. 현재 `WorkflowArtifacts.validateRepository`/open과 planning scope 재개는 원래 base HEAD를 요구하고 runner도 실행 후 그 경계를 다시 확인한다. 이를 전역 완화하지 말고 원래 승인·명령/자식 identity·반영 근거에 묶인 별도 관측/복원 경계를 먼저 구현한다. 기존 retry는 보완 입력 선택과 같지 않다. 이어 P7 회고/보관·사람 측정, P8 성과/export를 진행한다.
- 기존 P3-O/P3-L 실패·성능과 P5-B diamond 지연은 미해결로 유지한다. 이번 결합 실행의1초 stack은 기존 `makeReview/validateReview`의 Git 대조가 진행 중임을 보여주며 새 성능 gate가 아니다. 같은 checkout/단일 agent·미커밋과 실제 checkout/모델/추가 전송·비용/외부 서비스/기기·계정/게시 경계를 유지한다. 여러 조사·구현·검증을 마친 작업 경계에서 핵심 문서만 local/xhigh 새 채팅에 인계하며 원 채팅은 최종 보존 후 편집을 멈춘다. 정확한 컨텍스트 비율은 조회하지 않았다.

### Workflow P5-B 요청 원문·도착순과 두 프로젝트 owner 경계 (2026-12-07)

- 요청함에 Runtime 최초 접수 시각·legacy 시각 미상·원래 binding/scope/hash를 다시 확인하는 읽기 전용 원문 창을 연결했다. 답변/비밀 입력을 원문에 저장하거나 다시 제출하지 않는다. SQL·외부 RuntimeApproval/wire schema·Package/CI는 그대로다. [validation §31](../workflow-mvp-validation.md), WORKFLOW-076, backlog 최신 절이 정본이다.
- 실제 Workspace의 두 프로젝트 diamond·질문8개·고정 검증/합성 reviewer·명시 결정과 취소/close·준비 중 pause/resume·후속 검토 부모 SIGKILL5경계를 시험했다. 최종 관련 **142 tests/393.657초/exit0·실패/skip0·warning0**이며 `--disable-index-store -Xswiftc -gnone`으로 실행했다. 기본 release3제품/strict 서명도exit0·warning0이며, source/test 고정 뒤의 최종 근거와 보존 수치는 §31을 따른다. source7·기존 test3·신규 test1과 관련 문서만 변경했다.
- 디스크 부족으로 일반 debug compile이 실패한 뒤 파일 삭제 없이 이번 실행에만 index/debug 심볼 생성을 껐다. 새 diamond의 진행 계측은 준비 단계도 세도록 보완했으며20초/제품 timeout/전역 동시 설정은 유지했다. 단독 diamond224.502초와 느린 inspect의 Git 반복 조회 stack을 기록했고 실제 UI/성능 gate로 승격하지 않는다.
- **P5 전체·P3/P4 전체·actual gate는 미완료다.** CUA Mac 잠금으로 실제 클릭/키보드/1280×800/큰 글씨/두 프로젝트 UI 및 새 정적 렌더는 미검증이다. 기존 P3-O/P3-L·성능 미해결은 그대로 유지한다. 복원 부분 준비물의 별도 복구 UX도 남는다.
- 다음은 P6 후보 검토/보완·명시 합성 반영/E2E, P7 회고/보관·사람 측정, P8 성과/export다. 같은 checkout/단일 agent·모든 미커밋과 실제 모델/추가 전송·비용/외부 서비스/기기·계정/사용자 브랜치 반영/게시 경계를 유지한다. 합성 후속은 추가 승인 불필요다.
- 여러 구현·진단·결합 검증을 마친 작업 경계에서 핵심 문서만 local/xhigh 새 채팅에 인계한다. 정확한 컨텍스트 비율은 조회하지 않았으며 원 채팅은 최종 보존 후 편집을 멈춘다. commit/push/PR/merge·새 개발 worktree·subagent는 만들지 않는다.

### Workflow P5-A 요청함·이벤트 갱신·소유 실행 후속 검토 (2026-12-07)

- 현재 Workspace/AppModel에 `확인할 일`의 원래 scope 답변·접수 전용 재조회·비밀 입력 비보존·프로젝트 필터/이력을 연결했다. 전역 event sequence의 bounded delta·gap snapshot 복원과 진행 이력을 제공한다. [validation §30](../workflow-mvp-validation.md), WORKFLOW-075, backlog 최신 절이 정본이다.
- 현재 owner의 명시 승인 실행만 결과/고정 검증을 확정하고 후속 후보 검증·합성 Claude 검토로 진행한다. 일시정지는 실행 중 결과를 보존하고, 재시작 기본값은 paused다. 명시 재개는 원래 승인/검토·scope·기한·준비물을 대조하며 기존 provider 명령을 재제출하지 않는다. optional `reviewEnabled` 없는 기존 등록은 구현 전용 의미를 유지한다.
- 최종 관련 **126 tests/145.185초/exit0·실패/skip0**. 정상/일시정지/재시작 뒤 명시 재개, 슬롯 대기 승인, 오래된 화면의 중복 답변 차단을 포함한다. debug PCM 경고47건은 남는다. 초기 실패·시험 fixture 보완·release·보존의 실제 결과는 §30을 따른다. 전체 workflow/과거 결합·성능 gate 완료로 승격하지 않는다.
- **P5 전체·P3/P4 전체·actual gate는 미완료다.** Mac 잠금으로 실제 클릭/키보드/큰 글씨/두 프로젝트 UI는 미검증이다. 원문 열기·요청 도착순·두 프로젝트 diamond owner E2E·새 owner의 취소/부모 종료/준비 중 일시정지 경계를 보완하고 P6~P8을 계속한다. 기존 P3-O/P3-L·성능 미해결은 별도 유지한다.
- 같은 checkout/단일 agent·미커밋을 보존한다. 여러 구현·실패 회귀·결합 검증을 마친 작업 경계에서 local/xhigh 새 채팅에 핵심 문서만 인계하며 원 채팅은 최종 보존 뒤 편집을 멈춘다. commit/push/PR/merge·새 개발 worktree·실제 모델/추가 전송·비용·외부 서비스/기기·계정/게시 경계는 유지한다.

### Workflow P4-B 계획 호출·최초 제출 복구와 전체 usage (2026-12-07)

- P4-A의 미확인 호출에 원래 완료 결과 반영, 실패·명시 미접수 확인, 종료 근거+사람 확인에 의한 미확인 결과 포기 화면을 연결했다. 호출ID를 재사용하지 않으며 성공·실패·기록 누락·실행 중을 구분한다. [validation §29](../workflow-mvp-validation.md), WORKFLOW-074, backlog 최신 절이 정본이다.
- 승인 응답 미확인 재조회는 접수 조회만 한다. 승인 저장→예약→준비 뒤 중단은 원래 승인/기한/명령/준비물을 대조하여 미제출 건만 명시 재개한다. 재시작 명령은 기본 관측 전용이고, 제출 시작 marker나 Runtime 자원이 있는 건은 이 예외로 실행하지 않는다.
- 계획·보완·검토의 원래 usage를 실행 시도와 합산했다. 실패·미확인·사용량 누락도 분모에 남고 누락은0이 아니다. 최종 제품 소스 관련 **123 tests/44.452초/exit0·실패/skip0**, 실제 부모 SIGKILL6경계와 aggregate commit 전후 저장 실패를 포함한다. 세부 최종 검증·fixture·보존 결과는 §29를 따른다.
- **P4 전체/P3 전체/P5 gate는 아직 미완료.** 실제 UI는 Mac 잠금으로 접근 불가다. native 클릭·키보드·큰 글씨를 검증하지 않았고 새 정적 렌더도 없다. 현재 화면/Workspace owner에서 P5 provider 답변·event sequence·자동 finalize/후속 단계 진행을 이어가며 P6~P8도 남는다. P3-O/P3-L·성능 미해결은 유지한다.
- 같은 checkout/단일 agent·미커밋을 보존한다. 이 작업 경계 이후 사전 허용된 local/xhigh 새 채팅에 핵심 상태만 인계한다. 기존 채팅은 인계 전에 편집을 끝내고 commit/push/PR/merge·새 개발 worktree·실제 모델/외부 전송·기기/계정/게시 경계를 유지한다.

### Workflow P4-A 새 작업·계획 검토·명시 승인·합성 시작 (2026-12-07)

- P3-Q의 복원 전용 화면에서 실제 새 작업 흐름으로 확장했다. 명시 합성 설정에 등록된 프로젝트 선택/목표 입력 → read-only Codex 계획·Claude 형식 검토 → 범위 내 최대2회 보완·최종 재검토 → 현재 plan/scope/review/revision 승인 → 합성 구현1회 시작이다. [validation §28](../workflow-mvp-validation.md), WORKFLOW-073, backlog 최신 절을 먼저 읽는다.
- 검토 실패·누락·오래된 계획·scope 변경을 승인으로 바꾸지 않는다. 새 `planning`은 schema1 payload의 optional 확장이다. 계획 호출의 intent/runtime/child/원문/usage를 별도 보존하고 미확인 호출이 있으면 다른 프로젝트의 새 계획/승인 제출도 막는다. 기존 승인 재확인은 원래 접수만 읽으며 새 단계를 제출하지 않는다. 재시작은 기존 runner/artifact 등록만 연다.
- 최종 관련 **79 tests/37.561초/exit0·실패/skip0**. 새 합성 end-to-end에서 승인 전 명령0개, 명시 승인 뒤 구현1회, 중복 제출 거절, 원본 HEAD/index/worktree 보존과 원래 승인 확인을 검증했다. Mac 잠금으로 CUA native 접근이 차단되어 실제 클릭/키보드/큰 글씨는 미검증이다. release·fixture·보존 결과는 validation §28을 따른다.
- **P4 전체/P3 전체/P5 gate는 미완료.** 프로젝트 선택은 명시 합성 등록만 제공한다. 계획 호출 복구/미접수 확인 UI, 계획·검토 usage 전체 집계, 자동 후속 단계 finalize/진행, P5 live provider 답변·event sequence·실사용 UI, P6~P8이 남는다. 임시 API만 늘리지 말고 현재 화면/소유자에서 이 흐름을 이어간다. 기존 P3-O/P3-L·성능 미해결은 그대로 유지한다.
- 같은 checkout/단일 agent·기존 미커밋을 보존한다. 여러 구현·실패 회귀·통합 시험을 마친 작업 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 보존 검사 뒤 편집을 멈추며 commit/push/PR/merge·새 개발 worktree·실제 모델/외부 전송·기기/계정/게시 경계를 유지한다.

### Workflow P3-Q 복원 조회·사람 확인 화면 인계 (2026-12-07)

- 명시 `Workflow` 영역에 단계/의존·실행 상태·관측 오류·사용량·후보 검토 결정·기존 code/candidate 제출 해제 조회/재개를 연결했다. 앱 수명의 단일 관측과 무거운 원본 상세 조회를 분리했다. **복원 전용이며 P3 전체/P4/P5 gate는 미완료**다. [P3-Q 결과](../workflow-mvp-validation.md#27-p3-q-복원-조회사람-확인-화면과-앱-관측-수명-2026-12-07), WORKFLOW-072, backlog 최신 절을 먼저 읽는다.
- code finalization의 원래 포기 결정 조회를 추가했다. 결과 확정과 제출 해제를 분리하며 부분 결정/중복 클릭은 원래 snapshot·ID·이유로만 재개한다. stale 상세·원본 누락·조회 오류를 빈 inbox나 승인으로 바꾸지 않는다. 일반 진입은 없는 저장소를 만들지 않고 숨김 합성 설정은 기존 등록만 연다. 새 provider 제출·답변/계획 승인/merge/전체 완료는 하지 않는다.
- 최종 관련 **69 tests/116.609초/exit0·실패/skip0**. 기존 PCM 경고24건은 남는다. CUA/접근성/창 캡처 도구 실패로 실제 버튼/키보드 조작은 미검증이다. NSHostingView1280×800의 밝은 렌더1개/3.016초로 복구 버튼·미확인 사용량·기한 경과 검토 차단의 배치를 확인했다. release와 보존 최종 결과는 validation §27을 따른다.
- 다음은 P4 프로젝트/새 작업 입력 → read-only 계획/Claude 검토/보완 → 정확한 현재 계획 승인 → 합성 단계 시작의 실제 사용자 흐름이다. P5 live 제공자 답변·event sequence 진행/이력·실사용 UI와 이후 P6~P8도 남는다. **더 많은 조회 API만 추가하지 말고 다음 사용자 흐름을 구현한다.** 기존 P3-O/P3-L/성능 미해결은 유지하며 합성 후속은 새 승인 불필요다.
- 같은 checkout/단일 agent·HEAD `b042386`/branch `feat/codex-collection-probe`·미커밋과 실제 모델/추가 전송·비용/외부 변경/기기·계정/게시 경계를 유지한다. 여러 구현·실패 회귀·UI 도구 장애와 렌더 점검을 마친 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어가며 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 보존 검사 뒤 편집을 멈춘다.

### Workflow P3-P 업무 review 결정·복구·단계 완료 인계 (2026-12-07)

- 원래 후보/검토/검증/runtime snapshot에 묶인 `WorkflowReviewRouter`를 연결했다. 최초 선택 → 불변 결정 기록 → review 단계 반영을 분리하고 typed recovery로 원래 선택/기록/반영을 조회·재개한다. **P3 전체와 P4/P5 화면은 미완료**다. [P3-P 결과](../workflow-mvp-validation.md#26-p3-p-업무-review-결정-보존단계-완료와-실패-경계-진단-2026-12-07), WORKFLOW-071, backlog 최신 절을 먼저 읽는다.
- 필수 검증/불완전 입력은 사람이 승인해도 면제하지 않는다. blocking/high 기각은 원래 review digest·이유가 있는 사람 선택을 요구한다. 완료 직전 source 파일·directory identity·runner/후보·현재 attempt를 store 잠금 안에서 재검사한다. 과거 결정 조회는 현재 gate 승인이나 자동 retry가 아니다. schema/wire/Package·기존 code JSON·복원 PID 무신호를 유지한다.
- 첫 관련75개는 신규 crash fixture 준비가 child45초에 포함되어74통과·1실패였다. 준비만 호출 부모로 이동하고 기존45초/제품 timeout/전역 동시 설정은 유지했다. 최종 동일 **75 tests/235.078초/exit0·실패/skip0**, 새11개와 실제 decision 부모 SIGKILL4경계를 포함한다. release/최종 보존은 validation §26을 따른다.
- P3-O 실패의 좁힌 진단4개/12 runner표본·기존 부모7/9경계는118.501초에 통과했지만 원래14실패는 재현하지 못했다. **P3-O 82개14실패, P3-L 321개/44개 및40ms/manifest1초·공유4초·250ms/H100ms/I3초·관측 성능 미평가는 미해결**이다. 후속 통과·무가설 전체 반복·기준 완화로 닫지 않는다.
- 다음은 P3-I 기존 code/finalization 사람 확인·원래 해제 기록의 UI 조회/재개, P4/P5 명시 workflow 진입·계획 승인·검토 결정 화면·관측 수명/report·usage summary, 전체 P3 gate와 승인된 이후 계획이다. API만 구현하고 화면 완료로 표시하지 않는다. 합성 후속은 새 승인 불필요다.
- 같은 checkout/단일 agent·HEAD `b042386`/branch `feat/codex-collection-probe`·기존 미커밋과 실제 모델/추가 전송·비용/외부 서비스·기기·계정/사용자 브랜치 반영·게시 경계를 유지한다. 여러 구현·실패 재현·검증의 작업 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어가며 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 보존 검사 뒤 편집을 멈춘다.

### Workflow P3-O 후보 검증 orchestration·복구와 결합 실패 인계 (2026-12-07)

- 원래 review attempt의 후보 검증 ID를 자동 선택하고 selection → 제출 기록 → 고정 runner → 검토 입력 보존을 연결했다. 같은 orchestration lease로 코드/후보의 미해결 제출을 막고 typed 복구·원래 사람 확인/일부 해제 조회·재개를 추가했다. **P3 전체와 P4/P5 화면은 미완료**다. [P3-O 결과](../workflow-mvp-validation.md#25-p3-o-후보-검증-선택제출중단-복구-orchestration-2026-12-07), WORKFLOW-070, backlog 최신 절을 먼저 읽는다.
- 최초 runner 등록 digest와 검토 preparation의 selection/progress digest·디렉터리 identity를 고정했다. 문서 전용 후보의 runner 교체와 하위 prepareReview의 다른 ID/무검증 선택 우회를 회귀로 막았다. provider 제출/업무 승인·review 단계 완료는 수행하지 않는다. 원래 결과·JSON·schema/wire/Package·복원 PID 무신호는 유지한다.
- 확장 결합은 **82 tests 중68통과·14실패/27 issues·181.058초/exit1**이다. 새 취소 시험의 snapshot 준비/실행 관측을 분리했으나 기존 timeout/종료·저장소 단언과 부모 종료30/45초 실패는 미해결이다. 최종 집중은 새2개/부모 SIGKILL9경계113.810초와 기존 대표4개76.749초가 통과했고 release3제품/서명은exit0·warning0이다. 허용 source4·문서5 외457개 hash와 심볼릭 링크15개를 보존했다. 상세는 validation §25를 따르며 좁힌 통과로 결합 실패/성능 문제를 닫지 않는다.
- 다음은 이번14실패의 좁힌 진단과 업무 review/router 결정 보존·review 단계 완료, P3-I 기존 code/finalization 사람 확인·원래 해제 기록 조회/재개, P4/P5 명시 workflow 진입·관측 수명/report·usage summary, 전체 P3 gate와 승인된 이후 계획이다. API를 화면 완료로 표시하지 않는다. 합성 후속은 새 승인 불필요다.
- P3-L 결합321개/집중44개 실패와40ms/manifest1초·공유4초·250ms/H100ms/I3초·관측 성능 미평가도 계속 남는다. 무가설 전체 반복·기준/동시 설정 완화·후속 좁힌 통과로 닫지 않는다.
- 같은 checkout/단일 agent·HEAD `b042386`/branch `feat/codex-collection-probe`·기존 미커밋과 실제 모델/전송·비용·외부 서비스/기기/계정/사용자 브랜치 반영·게시 경계를 유지한다. 여러 구현·실패 회귀·검증을 마친 작업 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어가며 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 보존 확인 후 편집을 멈춘다.

### Workflow P3-N 통합 후보 검증·검토 근거 연결과 나머지 인계 (2026-12-07)

- 전체 Git candidate/원래 review attempt의 고정 검증과 typed 결과·사람 확인 복구를 기존 runner slot에 연결했다. 후보 미해결은 새 code/candidate 모두 차단하며 원래 ID/결과는 보존한다. 기존 code JSON/API·schema/wire/Package는 유지했다. **P3 전체와 UI는 미완료**다. [P3-N 결과](../workflow-mvp-validation.md#24-p3-n-통합-후보-검증검토-근거-연결-2026-12-07), WORKFLOW-069, backlog 최신 절을 먼저 읽는다.
- 후보 검증 전체 결과를 필수 review manifest에 묶고 GO 직전/재조회에 record digest·directory identity를 대조한다. 새 assessment는 현재 runtime review의 자격 조회이며 모델 accept로 검증 실패/누락을 면제하지 않는다. 업무 승인·disposition 저장·review 단계 완료·자동 후보 orchestration은 아직 아니다.
- 신규9개 포함 최종 관련 **69 tests/140.510초/exit0·실패/skip0**이다. 새 candidate와 기존 code runner의 실제 부모 SIGKILL 각각7경계를 포함한다. 첫69개 결합의 새 취소 시험1개/2issues는 snapshot 준비가 실행 시작5초 대기에 포함된 문제였고 새 시험만 준비/실행 관측과 실패 cleanup을 분리했다. 제품 timeout·기존 기준·동시 설정은 유지했다. release/보존 최종 결과는 validation §24를 따른다.
- 다음은 자동 candidate validation의 최초 선택/제출 기록·복구 orchestration, 업무 review/router의 결정 보존·단계 완료, P3-I 사람 확인/원래 해제 기록 조회·재개, P4/P5 명시 workflow 진입·관측 수명/report·usage summary, 전체 P3 gate와 승인된 이후 계획이다. API만 구현하고 화면 완료로 표시하지 않는다. 합성 후속은 새 승인 불필요다.
- P3-L 결합321개/집중44개 실패와 40ms/manifest1초·공유4초·250ms/H100ms/I3초·새 관측 성능 미평가는 유지한다. 이번 관련 통과를 해결 근거로 쓰거나 무가설 전체 반복/기준 완화로 닫지 않는다.
- 같은 checkout/단일 agent·HEAD `b042386`/branch `feat/codex-collection-probe`·기존 미커밋을 유지한다. 실제 모델/추가 전송·비용·외부 서비스/기기/계정·사용자 브랜치 반영/게시 경계도 유지한다. 여러 구현·회귀를 마친 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어가며 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 보존 검사 후 편집을 멈춘다.

### Workflow P3-M 사용량 조회·측정 연결과 나머지 P3 인계 (2026-12-07)

- `WorkflowUsageMeasurement`가 원래 전체 시도의 usage를 조회해 Codex/Claude별로 집계하고 기존 trial 측정값에 연결한다. 실패·취소·retry·무효화된 후손의 소모를 보존하며 누락/조회 오류/overflow/다른 binding·변경된 snapshot을 구분한다. 종료·전체 슬롯 반환·usage 정산 전의 trial은 예비 coverage다. **P3 전체는 미완료**이며 UI/actual 계측은 구현하지 않았다. [P3-M 결과](../workflow-mvp-validation.md#23-p3-m-사용량-조회측정-연결-2026-12-07), WORKFLOW-068, backlog 최신 절을 먼저 읽는다.
- 신규11개 포함 최종 관련 **93 tests/11.815초/exit0·실패/skip0**이다. release/최종 보존 결과는 validation §23을 따른다. 기존 source1의 내부 snapshot 조회·신규 source/test 각1·문서6만 변경했다. schema/wire/Package·일반 실행/주기 관측은 그대로다.
- P3-L의 기존3실패는 원래 좁힌3개 통과와 GO 직후1ms 경합8표본에서 재현되지 않았다. 임시 시험은 정확히 복원했고 원인은 미확정이다. 기존321개/44개 실패·공유4초 예산·40ms/manifest1초·250ms/H100ms/I3초·usage/관측 성능 미평가를 후속 통과로 닫지 않는다. 무가설 전체 반복/기준 완화는 없다.
- 다음은 UI 관측 수명/report·새 summary 표시·사람 확인/원래 해제 기록 조회·재개·업무 review/router·통합 candidate validation/전체 P3 gate와 승인된 이후 계획이다. UI는 정본 P4/P5와 연결하며 API 구현만으로 화면 완료라고 하지 않는다. 합성 후속은 새 승인 불필요다.
- 같은 checkout/단일 agent·HEAD `b042386`/branch `feat/codex-collection-probe`·모든 기존 미커밋을 유지한다. 실제 모델/추가 전송·비용·외부 서비스/기기/계정·사용자 브랜치 반영/게시 경계도 유지한다. 여러 조사·구현·회귀를 마친 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어가며 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 보존 검사 뒤 편집을 멈춘다.

### Workflow P3-L 승인 종료 순서·응답 부모 종료와 나머지 P3 인계 (2026-12-07)

- 종료 지연이 승인 writer 무효화를 막는 순서 결함을 수정하고, provider 응답의 실제 부모 SIGKILL10경계를 검증했다. **P3 전체는 미완료**다. [P3-L 결과](../workflow-mvp-validation.md#22-p3-l-종료-순서-조사provider-응답-부모-종료-2026-12-07), WORKFLOW-067, backlog 최신 절을 먼저 읽고 과거 검토/P0~P3-K 전문을 반복하지 않는다.
- 앱 종료/workspace drain은 closing/draining 설정 → 메모리 writer 무효화 → job 취소/소유 자식 stop 순서다. DB가 손상돼도 queued answer를 취소하고 tail 재전송을 막는다. 준비 재개 시 draining이면 GO를 금지한다. 원래40ms/manifest1초·제품 timeout·복원 PID 무신호·schema/wire 경계는 유지했다.
- 승인/비밀 질문의 claim 전후·write 전후·settlement 뒤 실제 부모 SIGKILL을 각각 확인했다. pending invalidation/notDispatched/unknown/written을 구분하고 원래 command/revision/epoch/binding을 유지한다. 응답0/1회·비밀 원문 비저장·이전 epoch 비밀 재전송 금지·새 commandID 차단을 검사했다. 실제 전원 차단·write syscall 도중 partial crash·actual provider는 검증하지 않았다.
- 마지막 확장 결합은 **321개 중318통과·3실패/6issues/130.788초**다. 신규 순서와10 crash 경계는 통과했으나 기존 관측 loop(report1), GO 경계 복구(acceptedNotDispatched), 대량 출력(unknown/출력0) 실패를 별도 보존한다. 최종44개 집중도43통과·1실패/2issues이며 afterGO 실제 도달 뒤 child unknown/슬롯 보존이었다. 그룹 진단 추가 뒤 좁힌2개는 통과했으나 원인 미확정이다. release3제품/서명은exit0·warning0이다. 자세한 결과는 validation §22를 따른다. **전체 통과/성능 해결로 표시하지 않는다.** 과거40ms/manifest1초와250ms/H100ms/I3초도 미해결이다.
- 계측상 관측 loop는 준비/설정3.398초와 관측0.911초가 같은4초 예산을 소비했다. 원래4초를 유지하고 실패 진단만 남겼다. GO의 실제 도달 checkpoint/시각과 출력의 원래 오류 진단도 추가했다. 다음 조사는 이 자료를 이용하며 무가설 전체 반복·후속 집중 통과로 닫지 않는다. 수정한 신규 시험만 readiness와 승인 대기의3초 마감을 분리하고 실패 cleanup을 추가했다.
- 다음은 좁힌 실패 조사와 UI 관측 수명/report·usage 측정·P3-I 사람 확인/원래 기록 조회·재개·업무 review/router·통합 candidate validation/전체 P3 gate 뒤 승인 계획이다. 합성 후속에 새 승인 질문은 필요 없다. 같은 checkout/단일 agent·HEAD `b042386`/branch `feat/codex-collection-probe`·기존 미커밋과 실제 모델/전송/비용/외부 서비스·기기·계정/반영·게시 경계를 유지한다. 여러 구현·회귀 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어가며 정확한 컨텍스트 비율은 조회하지 않았다. 이 채팅은 최종 보존 검사 뒤 편집을 멈춘다.

### Workflow P3-K provider 요청 귀속·응답·복원과 나머지 P3 인계 (2026-12-07)

- provider 승인/질문의 원래 업무 귀속·정확 응답·receipt-only 복원 조회 단위를 연결했다. **P3 전체는 미완료**다. [P3-K 결과](../workflow-mvp-validation.md#21-p3-k-provider-승인질문-귀속과-응답복원-2026-12-07), WORKFLOW-066, backlog 최신 절을 먼저 읽고 이전 Claude 검토/P0~P3-J 전문을 반복하지 않는다.
- 새 `WorkflowRequestRouter`는 provider 전용이다. Runtime의 원래 승인/receipt를 한 revision에서 읽고 binding/원래 command·epoch·project/workflow/attempt/run/session/정확 scope를 대조한다. Workflow에는 참조/digest/상태와 optional runtimeRevision만 저장하며 본문/답변 정본을 복제하지 않는다. 같은 ID의 다른 프로젝트·변경 응답·동시 결정·stale/기한/중단을 거절하고 답변 원문을 저장하지 않는다.
- 원래 commandID/snapshot을 유지한 재요청은 기존 receipt를 읽는다. `written`/`unknown`은 결과 미확인, `observed`는 transport 관측이며 업무 성공이 아니다. 복원 pending invalidation/dispatching unknown과 비밀 답변 이전 epoch 재전송 금지를 유지한다. 이미 알려진 승인/binding 누락은 오류이고 늦은 관측으로 요청을 다시 열지 않는다. 새 승인 응답의 실제 부모 SIGKILL/전원 내구성은 이번 journal 상태 주입·재열기 시험과 구분한다.
- 경고 정리 전 마지막 관련 결합294 tests는293통과·1실패·skip0(127.193초)이며 신규13개는 모두 통과했다. 미사용 변수 정리 뒤 최종 소스의 요청/복원 집중31 tests는8.444초/exit0이다. 실패는 기존 승인 종료40ms 단언이며 단독1개/0.108초는 통과했지만 원인은 미확정이다. release3제품/ad-hoc·strict 서명은exit0·warning0이고 허용 소스4·시험1·문서5 외455개 hash와 이전 문서 본문을 보존했다. 상세는 validation §21과 `.build/workflow-mvp-p3k-20261207/`의 최종 로그를 따른다. **결합에서 기존 승인 종료40ms 단언 실패가 관측되어 전체 통과로 표시하지 않는다.** 원인/성능은 미확정이며 단독 통과로 닫지 않는다. 기존 manifest1초 poll 실패도 별도로 남는다. 이전250ms·H100ms·I3초 timeout·usage/새 관측 영향은 유지한다.
- 기존 후손 복구 시험의 4초 자연 수명 가정은 두 결합에서 올바른 exited 관측을 실패시켰다. 그 fixture만 명시 release 파일까지 살아 있도록 고쳤다. 기존 해제 거절/결과 보존 단언·종료 뒤6초 대기와 제품 runner/timeout은 그대로다. 신규 두 프로젝트 fixture는 각0700 디렉터리 안 실행 파일, 관측 시험은 실제 runtime 요청 등록 후 단일 observe를 사용한다.
- 다음은 새 미해결의 좁힌 조사, provider 응답 경계 실제 부모 종료 검증, UI 관측 수명/report·usage 측정·P3-I 사람 확인/원래 기록 조회·재개·업무 review/router와 통합 candidate validation/전체 P3 gate 뒤 승인 계획이다. 합성 후속에 새 승인 질문은 필요 없다. provider router를 계획/merge/복구 승인으로 재해석하지 않는다.
- 같은 checkout/단일 agent·HEAD `b042386`/branch `feat/codex-collection-probe`·모든 기존 미커밋을 유지한다. 새 개발 worktree·subagent·Git 게시·배포/실제 모델·추가 개인 전송·비용·서비스/기기/계정 경계는 유지한다. 여러 구현·회귀를 마친 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어가며 정확한 컨텍스트 비율은 조회하지 않았다. 이 채팅은 최종 보존 검사 뒤 편집을 멈춘다.

### Workflow P3-J 사용량 관측·보존·귀속·나머지 P3 인계 (2026-12-07)

- 합성 provider의 사용량 관측/collector와 원래 attempt 귀속 단위를 구현했다. **P3 전체는 미완료**다. [P3-J 결과](../workflow-mvp-validation.md#20-p3-j-사용량-관측보존귀속-2026-12-07), WORKFLOW-065, backlog 최신 절을 먼저 읽고 이전 Claude 검토/P0~P3-I 전문을 반복하지 않는다.
- 신규 `WorkflowUsageCollector`는 Codex 누적 total/last를 합산하지 않고, Claude 최종 input/cache 생성/cache 읽기만 전체 입력으로 합친다. reasoning은 output에 다시 더하지 않는다. 원래 숫자/필드 이름·scope·counter epoch·시각·source digest와 등록/원래 command를 포함한 binding digest·dispatch·runtime storage/epoch/run/generation을 보존한다. 같은 provider 세션/turn 이름도 다른 프로젝트에 귀속하지 않는다.
- 알림 수집은 64표본 메모리 버퍼에 한정하고 승인 writer에서 I/O/actor 대기를 하지 않는다. `usage.json`은 준비 전·주기 관측·collect 반환/실패 때 저장하며 live writer의 누락/교체를 덮어쓰지 않는다. 복원 `usage(dispatch)`는 원래 기록을 읽고 source/journal/generation/session을 대조한다. legacy/누락은 nil이며 사용량 0이 아니다. crash 직전 미저장 알림과 전체 provider 집계 범위는 보증하지 않는다.
- 누락/부분/잘못된 숫자·overflow·counter reset·초기/최종 경계 미확인은 unknown/partial로 남긴다. 실패한 Claude 실행의 보고 소모도 보존한다. Codex thread 설정은 `reportedModel`이며 실효 모델로 확정하지 않는다. Claude `modelUsage` key도 실효 모델 근거가 아니다. source/완전성은 synthetic oracle이며 actual CLI/과금/전체 모델 소모로 승격하지 않는다.
- 최종 관련 **281 tests 통과**, 실패/skip0, **123.818초**다. `.build/workflow-mvp-p3j-20261207/final-combined.log`가 근거다. release 3제품/ad-hoc·strict 서명 exit0, warning0이다(`final-release.log`). 신규16시험은 누적·부분/잘못된 숫자·빈 세션·범위·모델·두 프로젝트·복원/손상·실패 비용을 다룬다. 기존463개 중 허용 소스4·문서5 외454개 hash와 이전 문서 본문을 보존하고 신규 소스1·시험1을 추가했다.
- 다음은 provider 승인/질문의 정확한 업무 귀속·응답/복원, UI 관측 수명/report·P3-I 사람 확인/원래 기록 조회·재개·review/router·통합 candidate validation과 전체 P3 gate 뒤 승인 계획이다. 사용량 보고를 UI/측정 집계로 연결하고 nil/불완전 coverage를 0으로 취급하지 않는다. `.usage` capability는 아직 광고하지 않는다. 합성 후속에 새 승인 질문은 필요 없다.
- 기존250ms 초과/관측 영향·H100ms 관측 성능·I의4개/8issues 3초 timeout은 별도 미해결이다. 이번 통과와 새 collector의 구조로 원인/성능 해결을 주장하지 않는다. 같은 checkout/단일 agent·HEAD `b042386`/branch `feat/codex-collection-probe`·미커밋을 유지했다. 새 개발 worktree·subagent·Git 게시·배포/실제 모델·추가 개인 전송·비용·서비스/기기/계정 경계는 유지한다. 여러 구현/회귀를 마친 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어가며 정확한 컨텍스트 비율은 조회하지 않았다. 이 채팅은 최종 보존 검사 뒤 편집을 멈춘다.

### Workflow P3-I runner 복구·명시적 제출 해제·나머지 P3 인계 (2026-12-07)

- runner 자체 부모 SIGKILL 7경계와 미해결 runner/finalization 제출의 명시적 사람 확인 API를 구현·검증했다. **P3 전체는 미완료**다. [P3-I 결과](../workflow-mvp-validation.md#19-p3-i-runner-부모-종료명시적-제출-해제-2026-12-07), WORKFLOW-064, backlog 최신 절을 먼저 읽고 이전 Claude 검토/P0~P3-H 전문을 반복하지 않는다.
- `WorkflowValidationRecovery`의 typed snapshot/확인/해제와 runner `recovery`·`confirmTermination`·`terminationRelease`, orchestrator `recovery`·`confirmAbandonment`를 추가했다. 원래 record/선택/결과는 보존하고 별도 해제 기록으로 다음 **새 ID**만 진행시킨다. 확인은 실제 로컬 사람의 종료 확인용 API이며 자동 호출·검증 성공·retry·provider 슬롯 반환이 아니다. UI 연결은 후속이다.
- 복원 PID/PGID에는 종료 신호를 보내지 않는다. 살아 있는 리더뿐 아니라 리더 종료 뒤 같은 boot의 남은/조회 불가 그룹도 해제를 거절한다. boot/identity 불명은 unknown을 유지하고 명시적 사람 확인 없이 해제하지 않는다. 오래된 snapshot·다른 binding·손상·active 누락은 거절한다.
- finalization 포기를 먼저 불변 저장한 뒤 미해결 runner ID를 해제한다. 중간 실패 후 원래 snapshot/확인으로 이어가며, 미해결이 남으면 다른 attempt도 막힌다. 이미 통과한 검증 evidence는 유지하고, 완료 sidecar/업무 결과가 있는 attempt는 포기 처리하지 않는다. 선택이 있는 진행 파일 누락은 확인할 수 있지만 최초 선택 누락/손상은 우회하지 않는다.
- 최종 코드의 관련 **265 tests 통과**, 실패/skip 0, **123.000초**다. 실제 runner 부모 SIGKILL 7경계가 포함된다. 실제 전원 손실/재부팅은 수행하지 않았고 기존 fsync/rename 계약을 전원 차단 내구성 보증으로 확대하지 않는다. `.build/workflow-mvp-p3i-20261207/final-combined.log`와 validation §19가 근거다. release 3제품/ad-hoc·strict 서명 exit0, warning0이다(`final-release.log`). 기존459개 중 허용 소스3·시험1·문서5 외450개 hash와 이전 문서 본문을 보존했고 신규 소스1·시험3개를 추가했다.
- **새 미해결:** `focused.log`의 집중36 tests에서 4개/8 issues가 3초 timeout·출력 없음으로 실패했다. 좁힌5 tests와 임시 계측38 tests, 최종 결합265 tests는 통과했지만 원인은 미확정이다. 계측48표본 GO→수집 최대117.692ms는 실패를 재현한 자료가 아니다. 제품 timeout/종료 guard·동시 기준을 완화하지 않았고 계측 소스는 제거했다. 기존250ms 초과/관측 영향·H100ms 관측 성능 미평가와 별도로 보존한다.
- 다음은 이 timeout의 필요 시 좁힌 계측/가설 검증과 usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·사람 확인/review/router·통합 candidate validation 및 전체 P3 gate다. 승인된 이후 계획도 계속하며 합성 후속에 새 승인 질문은 필요 없다.
- 같은 checkout/단일 agent, HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 보존한다. 새 개발 worktree·subagent·commit/push/PR/merge·배포는 없다. 실제 모델/추가 개인 전송·비용·기기/서비스/계정·사용자 브랜치 반영/게시 경계는 유지한다. 긴 구현·실패 회귀 단위 경계에서 사전 허용된 local/xhigh 새 채팅으로 이어가며 정확한 컨텍스트 비율은 조회하지 않았다. 최종 보존 검사 후 이 채팅은 편집을 멈춘다.

### Workflow P3-H 자동 finalize·validation 완료·나머지 P3 인계 (2026-12-07)

- 최신 요청을 계속해 **기존 producer attempt의 자동 finalize/고정 validation orchestration 단위**를 구현했다. **P3 전체는 미완료**다. [P3-H 결과](../workflow-mvp-validation.md#18-p3-h-자동-finalizevalidation-orchestration-2026-12-07), WORKFLOW-063, backlog 최신 절과 계획 P3를 읽고 이전 Claude 리뷰/P0~P3-G 전문을 반복하지 않는다.
- 신규 `WorkflowArtifactOrchestrator.finalizePending`이 종료된 현재 코드/문서 attempt를 처리한다. 코드는 불변 artifact와 필수 검증 전체의 최초 runner ID/전체 결과 digest를, 문서는 원래 전체 journal 응답/단계별 계약을 기존 bridge finish에 연결한다. 완료 목록에는 실패로 기록한 단계도 포함한다. provider 제출·review 승인·전체 workflow 완료·UI 관측 loop를 대신하지 않는다.
- 최초 검증 ID 선택을 artifacts에 먼저 고정하고 finalization 진행 파일에 제출 시작/결과 digest를 보존한다. 기록 누락·다른 준비물·미해결 제출은 재실행하지 않는다. 미해결은 같은 workflow의 **다른 attempt/재시도 검증도 차단**한다. 현재성/중단/기한은 GO 직전과 실행 중 100ms 간격으로 확인하며 소유 검증 자식만 중단한다. 복원 PID를 signal하지 않는다.
- 신규 시험 11개 포함 최종 관련 **253 tests 통과**, 실패/skip 0, **107.986초**다. release 3제품/ad-hoc·strict 서명 exit 0, release warning 0. `.build/workflow-mvp-p3h-20261207/final-combined.log`·`final-release.log`와 validation §18을 따른다. 최초 결합의 준비 대기/취소 순서 및 두 번째 결합의 취소 우선 전달 결함은 별도 실패 로그와 결정적 회귀로 남겼다.
- 기존 소스 2개(`OwnedProcess`, `WorkflowValidationRunner`)와 기존 시험 1개의 취소 대기 순서만 변경했다. 신규 소스/시험 각 1개다. runtime schema 6/업무 schema 1·모바일 DTO·Package와 이전 binding/원래 근거/예산·후손 invalidation을 유지한다. 기존 457개 중 허용한 소스·시험 3개/문서 5개 외 **449개 hash**와 이전 문서 본문을 보존했다.
- **다음은 runner 자체 부모 SIGKILL/전원 손실 범위·미해결 runner 및 finalization 제출 해제/사람 확인 → usage observer/collector·provider 승인/usage 귀속 → UI 관측 수명/report·review/router와 전체 P3 gate**다. 이후 승인 계획도 계속하며 합성 후속에 새 승인은 필요 없다. H의 checkpoint 예외/재열기는 실제 runner 부모 SIGKILL 검증이 아니다.
- 같은 checkout/단일 agent, HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 미커밋을 유지한다. 새 개발 worktree·subagent·commit/push/PR/merge·배포는 없다. 실제 모델/개인 전송·비용·기기/서비스/계정·사용자 브랜치 반영/게시와 **250ms 초과/관측 영향 미해결**은 유지한다. 여러 구현·회귀를 마친 단위 경계에서 AGENTS.md의 사전 허용에 따라 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았고 이 채팅은 최종 보존 검사 후 편집을 멈춘다.

### Workflow P3-G 문서·혼합 DAG·현재 candidate 검토 연결 완료·나머지 P3 인계 (2026-12-07)

- 최신 요청 “작성한 MVP 설계와 구현 계획을 Claude에게 검토받고, 지적사항을 반영한 뒤 P0부터 진행해줘”를 계속해 **P3-G 문서 typed artifact·혼합 DAG·현재 candidate/read-only 검토 binding 연결 단위**를 구현했다. **P3 전체는 미완료**다. [P3-G 결과](../workflow-mvp-validation.md#17-p3-g-문서혼합-dag현재-candidate-검토-연결-2026-12-07), WORKFLOW-062, backlog 최신 절과 계획 P3를 읽고 이전 리뷰/P0~P3-F를 반복하지 않는다.
- 신규 소스 5개는 Core `WorkflowDocument`, Runtime `WorkflowDocumentArtifact`·`WorkflowDocumentBridge`·`WorkflowCandidateBridge`·`WorkflowRuntimeRecordStorage`다. 기존 artifact/bridge/Codex/Claude/runtime binding 5개만 연결했고 새 시험은 3개 파일이다. 문서 계약·출력 schema는 승인 단계별 ID로 고정하며 전체 journal 응답을 검사한다. 구조 검사는 내용 승인과 다르다.
- 문서는 코드 commit 없이 상속 input OID/ref를 보존한다. 문서/코드 chain·diamond·document sink와 현재 전체 producer 결과의 candidate/필수 검토 입력을 연결했다. 원래 completion·runner 실행 ID/digest·문서 계약과 최신 attempt를 확인하고 GO 직전에도 재검사한다. `currentReviewResult`는 현재 normalized 응답 조회이며 review 단계 완료/지적 처리·통합 candidate validation·승인·workflow 완료는 하지 않는다.
- 전송 한도 내 packet이 binding에 중복 직렬화되어 약 110 KiB가 되는 결함을 고쳤다. 기존 64 KiB 파일 한도는 유지하고 큰 binding만 16 KiB 조각/전체 digest, 최대 512 KiB로 보존한다. 기존 inline 기록을 읽고 원래 command/hash/epoch·unknown 슬롯·journal/child identity를 유지한다. runtime schema 6/업무 schema 1·모바일 DTO·Package는 그대로다.
- 최종 관련 **242 tests 통과**, 실패/skip 0, **95.860초**이며 신규는 12 tests다. `.build/workflow-mvp-p3g-20261207/final-combined.log`와 validation §17이 근거다. release 3제품/ad-hoc·strict 서명 exit 0, release warning 0이다. 허용 소스 5개·문서 5개 외 착수 439개 hash와 이전 문서 본문을 보존했고 새 소스 5개·시험 3개만 추가했다. 최종 보존 근거는 같은 절을 따른다.
- **다음은 나머지 P3**: 자동 finalize/validation orchestration → runner 자체 부모 종료/미해결 활성 실행 해제·사람 확인 → usage observer/collector·provider 승인/usage 귀속 → UI 관측 수명/report·review/router와 전체 P3 gate다. 이후 승인 계획도 계속하며 합성 후속에 새 승인은 필요 없다.
- 같은 checkout/단일 agent, HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 유지한다. 새 개발 worktree·subagent·commit/push/PR/merge·배포는 없다. 실제 모델/개인 자료·비용·서비스/기기/계정·사용자 브랜치 반영/게시와 **250ms 초과/관측 영향 미해결**은 유지한다. 이 단위 경계에서 사전 승인된 local/xhigh 새 채팅으로 인계하며 정확한 컨텍스트 비율은 조회하지 않았다. 기존 채팅은 최종 검사 뒤 편집을 멈춘다.

### Workflow P3-F 코드 산출물 연결 완료·나머지 P3 인계 (2026-12-07)

- 최신 요청 “작성한 MVP 설계와 구현 계획을 Claude에게 검토받고, 지적사항을 반영한 뒤 P0부터 진행해줘”를 계속해 **P3-F 코드 artifact/export·ContextManifest/runtime dispatch·고정 runner evidence 연결 단위**를 구현했다. **P3 전체는 미완료**다. [P3-F 결과](../workflow-mvp-validation.md#16-p3-f-코드-산출물runtime검증-근거-연결-2026-12-07), WORKFLOW-061, backlog 최신 절과 계획 P3를 읽고 이전 Claude 리뷰/P0~P3-E를 반복하지 않는다.
- 새 소스/시험은 `WorkflowArtifactBridge`·`WorkflowArtifactBridgeTests`다. 기존 `WorkflowArtifacts`·`WorkflowRuntimeBinding`·`WorkflowCodexAdapter`·`WorkflowCoordinator`에 선택형 연결을 추가했다. runtime schema 6/업무 schema 1·모바일 DTO·Package·기존 시험과 기존 호출 기본값을 유지한다.
- 최초 준비물/지침·선택 경로를 sidecar에 고정하고 실제 Git export·깨끗한 작업 공간·등록 executable을 대조한 뒤 runtime에 묶는다. GO 직전과 코디네이터 최종 CAS 직전에 현재 attempt/선행·stale/retry/timeout/기한을 다시 확인한다. binding은 새 예약 전에 열며 원래 command/hash/epoch·journal/child identity·unknown 슬롯/예산·후손 invalidation을 유지한다.
- `bridge.finish`는 이미 저장된 validation 실행 ID와 전체 결과 digest·필수 ID 전체·정확한 artifact/재귀 선행 ref·runtime 종료/성공·현재 설정을 대조한다. 최초 채택 선택은 별도 completion 기록으로 고정하며 동일 값의 다른 실행 ID로도 교체하지 않는다. 검증 실패/runtime 실패는 단계 실패로 남긴다. 자동 검증 실행·전체 workflow 완료·review 승인·candidate 반영은 하지 않는다.
- 신규 **10 tests**, 최종 관련 **230 tests 통과**, 실패/skip 0, **39.289초**다. `.build/workflow-mvp-p3f-20261207/final-combined.log`와 validation §16에 red→green 근거를 남겼다. release 3제품/ad-hoc·strict 서명 exit 0, release warning 0이다. 허용한 기존 소스 4개·문서 5개 외 착수 438개 hash와 이전 맥락 본문을 보존했고 새 소스/시험 각 1개만 추가했다. 필수 export로 아직 없는 파일을 요청한 fixture 오류는 제품 guard를 유지해 바로잡았다.
- **다음은 나머지 P3**: 문서 typed artifact/문서·코드 혼합 DAG와 현재 artifact 집합의 candidate/검토 binding 연결 → runner 자체 부모 종료/미해결 실행 해제 → usage observer/collector·provider 승인/usage 귀속 → UI 관측 수명/report·review/router와 전체 P3 gate다. 자동 finalize/validation 스케줄링도 현재 저수준 호출 순서에서 후속 연결한다. 이후 승인 계획은 계속하며 합성 후속에 새 승인 질문은 필요 없다.
- 같은 checkout/단일 agent, HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 보존한다. 새 개발 worktree·subagent·commit/push/PR/merge·배포는 없다. 실제 모델/개인 자료·비용·서비스/기기/계정·사용자 브랜치 반영/게시와 **250ms 초과/관측 영향 미해결**은 유지한다. 여러 실패 회귀·연결 검증 뒤 단위 경계에서 사전 승인된 local/xhigh 새 채팅으로 인계한다. 정확한 컨텍스트 비율은 조회하지 않았고 원 채팅은 최종 보존 검사 뒤 편집을 멈춘다.

### Workflow P3-E 고정 검증 실행기 완료·나머지 P3 인계 (2026-12-07)

- 최신 요청 “작성한 MVP 설계와 구현 계획을 Claude에게 검토받고, 지적사항을 반영한 뒤 P0부터 진행해줘”를 계속해 **P3-E 합성 고정 명령 validation runner 단위**를 구현/검증했다. **P3 전체는 미완료**다. [P3-E 결과](../workflow-mvp-validation.md#15-p3-e-고정-명령-검증-실행기-2026-12-07), WORKFLOW-060, backlog 최신 절과 계획 P3를 먼저 읽는다. Claude 3회 accept/P0~P3-D를 다시 검토하지 않는다.
- 새 소스/시험은 `WorkflowValidationRunner`·`WorkflowValidationTests`다. 기존 `WorkflowArtifacts`에 Git 전체 tree bytes 읽기, `WorkflowRegistration`에 pinned digest 내부 재사용, `OwnedProcess`에 부분 로그/exit를 잃지 않는 수집을 추가했다. 기존 `InProcessRuntimeTests` 동시 시작 시험에는 `running` 상태 대기만 더했다. 제품의 revision/busy 판정·runtime schema 6/업무 schema 1·Package/wire DTO는 유지했다.
- 등록 argv/cwd/허용 locale/timeout·executable/launcher identity/digest를 고정한다. Git commit에서 별도 `.git` 없는 스냅샷을 만들고 입력 bytes/mode·cwd·artifact를 전후 대조한다. READY/GO와 process identity, stdout/stderr 각 16 KiB 원문·raw exit·그룹 종료 확인·timeout/취소·실패 사유를 보존한다. 결과 digest/실효 환경도 대조하며 exit 0만으로 성공하지 않는다.
- 활성 실행 포인터/intent는 소유 실행 전에 저장한다. 중복 ID는 원래 결과를 반환하고, 미완료/종료 미확인 실행이 남으면 **다른 새 ID도 차단**한다. 복원 PID를 signal하거나 unknown을 자동 해제하지 않는다. runner 자체 부모 SIGKILL/전원 손실·미해결 실행 해제 API는 후속이며 기존 P3-B의 runtime 검증과 구분한다. 역사적 결과와 최신 artifact/stale·완료 판정의 연결도 남았다.
- 최종 **220 tests 통과**, 실패/skip 0, **33.206초**다(기존 186+신규 15+bootstrap 16+manifest 3). 로그/환경/cwd 변조·잔여 자식 exit 누락·원본 저장 경로 오등록·미해결 새 ID 진입을 음성 회귀로 수정했다. 기존 동시 시작 시험의 준비→실행 revision 경합은 실제 `running` 조건 대기로 바로잡았다. `.build/workflow-mvp-p3e-20261207/final-combined.log`와 validation §15를 따른다. 최종 release 3제품/ad-hoc·strict 서명 exit 0, release warning 0이다. Debug PCM cache 경고는 별도로 남는다.
- **다음은 나머지 P3**: artifact/export와 ContextManifest/runtime dispatch·고정 runner evidence 연결(현재 attempt/stale/후손 invalidation·문서 typed artifact/혼합 DAG 포함) → usage observer/collector·provider 승인/usage 귀속 → UI 관측 수명/report·review/router와 전체 P3 gate다. 이후 승인 계획도 계속한다. 합성 후속에 새 승인을 요구하지 않는다.
- 같은 checkout/단일 agent, HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 기존 미커밋을 보존한다. 새 개발 worktree·subagent·commit/push/PR/merge·배포는 없다. 실제 모델/개인 자료 전송·비용·기기/서비스/계정·사용자 브랜치 반영/게시와 **250ms 초과/관측 영향 미해결**은 유지한다. 여러 구현·회귀 뒤 단위 경계에서 사전 승인된 local/xhigh 새 채팅으로 인계한다. 정확한 컨텍스트 비율은 조회하지 않았고 원 채팅은 최종 점검 뒤 편집을 멈춘다.

### Workflow P3-D Git artifact 완료·나머지 P3 인계 (2026-12-07)

- 최신 요청 “작성한 MVP 설계와 구현 계획을 Claude에게 검토받고, 지적사항을 반영한 뒤 P0부터 진행해줘”를 계속해 **P3-D 합성 Git artifact·계보·allowlist export 단위**를 구현/검증했다. **P3 전체는 미완료**다. [P3-D 결과](../workflow-mvp-validation.md#14-p3-d-합성-git-artifact계보allowlist-export-2026-12-07), WORKFLOW-059, backlog 최신 절과 계획 P3를 먼저 읽는다. Claude 3회 최종 accept/P0~P3-C를 다시 검토하지 않는다.
- 새 제품 소스는 Runtime `WorkflowArtifacts`·`WorkflowGit`, 새 시험은 `WorkflowArtifactTests`다. 기존 제품 소스/시험·Package·runtime schema 6/업무 schema 1을 수정하지 않았다. 기존 미커밋과 binding/복구/슬롯/예산 계약은 보존했다.
- private 임시 synthetic 저장소만 등록한다. repository/common Git/admin/objects/refs identity·source clean/branch/base·config·Git 버전/옵션을 확인하고 기존 `WorkspaceLease`의 같은 lockDirectory로 root/common Git을 잠근다. UUID별 detached 공간, 기록된 입력 parent의 불변 commit/ref, 위상 순서/Step ID 정렬·merge-base/전략/parent OID를 저장한다. worker commit은 최종 tree로 정상화하며 다른 재시도의 공통 조상 혼합은 차단한다.
- 전체 diff와 before/after UTF-8 bytes를 **Git 객체**에서 export한다. 모든 변경 경로 allowlist·base/candidate/target OID·binary/24 KiB 제한을 검사하고 필수 `.diff` ContextManifest 입력을 만든다. 아직 고정 runner의 실제 validation evidence 생성이나 runtime dispatch/업무 완료로 자동 연결한 것은 아니다.
- 현재 candidate는 **implementation-only 계획**의 전체 artifact 집합과 code sink를 합성한다. 문서 typed artifact/혼합 DAG·최신 attempt/stale 판정은 후속 workflow 연결 책임이다. `.gitattributes`/추가 local config/특수 파일 등 보수적 미지원 범위와 외부 Git 동시 변경 한계는 validation §14에 명시했다. actual gate를 열지 않는다.
- 최종 **186 tests 통과**(기존 166+새 20), 실패/skip 0, **25.395초**다. release 3제품/ad-hoc·strict 서명 exit 0, release warning 0. `.build/workflow-mvp-p3d-20261207/final-combined.log`·`final-release.log`·최종 보존 기록을 따른다. Debug PCM cache 경고는 별도로 남는다.
- **다음은 나머지 P3**: 고정 validation runner의 소유 실행/정확한 artifact digest·timeout/취소/로그/실패 evidence → artifact/export와 ContextManifest/runtime dispatch 연결 → usage observer/collector·provider 승인/usage 귀속이다. UI 관측 수명/report·검토 gate/router도 남았고 전체 P3 gate 뒤 이후 승인 계획을 계속한다. 합성 후속에 새 승인을 요구하지 않는다.
- 같은 checkout/단일 agent, HEAD `b042386`/branch `feat/codex-collection-probe`와 모든 미커밋을 유지한다. 새 개발 worktree·subagent·commit/push/PR/merge·배포는 없다. 실제 모델/개인 전송·비용·기기/서비스/계정·사용자 브랜치 반영/게시와 **250ms 초과/관측 영향 미해결**을 유지한다. artifact 단위의 여러 구현·회귀 뒤 사전 승인된 local/xhigh 새 채팅으로 인계하며 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 점검 후 편집을 멈춘다.

### Workflow P3-C 역할·입력·검토 완료·나머지 P3 인계 (2026-12-07)

- 최신 요청 “작성한 MVP 설계와 구현 계획을 Claude에게 검토받고, 지적사항을 반영한 뒤 P0부터 진행해줘”를 계속해 **P3-C 역할별 합성 adapter·ContextManifest·normalized review 단위**를 구현/검증했다. **P3 전체는 미완료**다. Claude 문서 3회 최종 accept/P0~P3-B를 다시 요청하지 않는다. [P3-C 결과](../workflow-mvp-validation.md#13-p3-c-역할별-adapter입력검토-경계-2026-12-07), WORKFLOW-058, backlog 최신 절과 계획 P3를 먼저 읽는다.
- 새 제품 소스 5개는 Core `WorkflowContext`·`WorkflowReview`, Runtime `WorkflowCodexAdapter`·`WorkflowClaudeReviewer`·`WorkflowReadOnlySandbox`다. 기존 `WorkflowRuntimeBinding`에 optional adapter/context/review binding과 결과 조회를 연결하고 `OwnedProcess`에 stdin EOF 메서드만 추가했다. 기존 runtime schema 6/업무 schema 1/모바일 DTO/Package/legacy guard를 유지했다.
- manifest는 목표·필수 지침/버전·선택 입력의 ID/hash/UTF-8 bytes·생략·선행 artifact 참조를 보존한다. 전체 32 KiB 제한을 넘으면 자르지 않고 거절한다. dispatch의 프로젝트/작업/attempt/role/plan·목표·원래 artifact와 실제 저장 계획의 canonical JSON을 대조한 뒤 전송한다. **Git에서 파일을 export하거나 base/candidate OID를 실증한 단계는 아니다.**
- Codex 계획/회고는 read-only/never, 구현은 workspace-write/on-request다. 기존 provider의 구독·정책·MCP handshake와 새 세션을 재사용한다. Claude는 고정 JSON schema·도구 0개·설정 배제 flags·attempt별 session ID·stdin/EOF를 사용한다. 합성 OS sandbox는 파일 쓰기/네트워크/프로젝트 자료 추가 읽기를 차단하고 pinned fixture·시스템 runtime 읽기만 허용한다. 실제 CLI·관리 설정·구독 검증과 actual gate는 그대로 차단이다.
- 검토는 binding/coverage/필수 검증·지적 처리를 따로 평가하며 `accept`/exit 0만으로 완료되지 않는다. 사람 기각도 **정확한 검토 결과 digest**에 묶는다. 원시 응답을 별도 저장하고 `reviewResult`는 성공한 정확한 runtime/session·journal에 저장한 전체 normalized 응답과 일치할 때만 반환한다. 결과/검증을 workflow 완료로 자동 반영하는 UI/router는 아직 없다.
- 최종 **166 tests 통과**, 실패/skip 0, **14.723초**다. 기존 P3-B 결합 151 + 새 15다. `.build/workflow-mvp-p3c-20261206/final-combined.log`와 validation §13을 따른다. release 3제품·ad-hoc/strict 서명 exit 0, release warning 0이며 보존 점검도 통과했다. Debug PCM cache 경고는 별도로 남는다.
- **다음은 나머지 P3**: N개 artifact 공간/common Git identity·WorkspaceLease/불변 commit/ref와 실제 allowlist export → 고정 검증 runner → usage observer/collector·provider 승인/usage 귀속과 좁은 합성 gate다. Core review gate는 제공된 validation evidence를 검사할 뿐 테스트를 실행하지 않는다. `pollRuntime`의 UI 수명/report 연결도 남았다.
- 같은 checkout/단일 agent, HEAD `b042386`, branch `feat/codex-collection-probe`와 모든 미커밋을 보존한다. 새 개발 worktree·subagent·commit/push/PR/merge·배포는 없다. 실제 모델/개인 전송·비용·서비스/기기/계정·사용자 브랜치 반영/게시와 **250ms 초과/관측 영향 미해결**을 유지한다. 여러 구현·회귀 뒤 단위 경계에서 local/xhigh 새 채팅으로 인계하며 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 인계 후 편집을 멈춘다.

### Workflow P3-B 복구·관측 완료·나머지 P3 인계 (2026-12-06)

- 최신 요청 “작성한 MVP 설계와 구현 계획을 Claude에게 검토받고, 지적사항을 반영한 뒤 P0부터 진행해줘”를 계속해 **P3-B runtime 복구·주기 관측 단위를 검증**했다. **P3 전체는 미완료**다. Claude 3회 최종 accept/P0/P1/P2/P3-A를 다시 검토 요청하지 않는다. [P3-B 결과](../workflow-mvp-validation.md#12-p3-b-부모-종료-복구주기-관측-2026-12-06), WORKFLOW-057, backlog 최신 절과 계획 P3를 먼저 읽는다.
- 제품 수정은 `WorkflowModels`·`WorkflowRuntimeRecovery`·`WorkflowRuntimeBinding`·`WorkflowCoordinator` 4개다. workflow 드라이버 호출/runtime 제출 경계를 optional `runtimeSubmissionNeverStarted`로 분리했고, 재시작 unknown의 완전 미dispatch 이력·루트 교체 후 소유 중단·실패한 timeout 중단 재시도를 보강했다. schema 1/기존 runtime schema 6/모바일 DTO/Package/legacy guard는 유지했다.
- `WorkflowObservationDriver`·`pollRuntime(now:)`·`observeContinuously`를 추가했다. 기존 held 명령만 관측하고 신규 제출은 하지 않는다. 관측 시작 revision, 프로젝트별 오류, deadline 우선 처리, 중복 poll/loop 차단과 호출자 Task 취소를 유지한다. 기본 1초 간격이며 UI 시작/report 영속화는 후속이다. 실제 성능·250ms gate를 통과했다는 의미는 아니다.
- 최종 **151 tests 통과**, 실패/skip 0, **13.906초**다. P3-A 결합 138 + 신규 9 + 기존 승인 journal/부모 종료 추가 4다. release 3제품·ad-hoc/strict 서명 exit 0, release warning 0. `.build/workflow-mvp-p3b-20261206/final-combined.log`·`final-release.log`와 보존 검사가 근거다. Debug PCM cache 경고는 별도로 남는다.
- 별도 Swift 시험 프로세스에서 **부모 SIGKILL 7경계**와 재열기를 실행했다. 미제출/unknown/준비 자식 종료/GO 직전·직후/종료 후 업무 반영 전을 확인했고, 복원된 생존 PID에 interrupt를 요청해도 signal하지 않았다. receipt 접수 직후는 prepare 경합을 단일 결과로 강제하지 않았다. 전원 손실 시험, provider 승인/usage/actual adapter 검증으로 확대하지 않는다. journal 손상 조회 오류는 명령/슬롯을 보존한 뒤 합성 DB 복원 후 재조회했다.
- **다음은 나머지 P3**: 역할별 Codex/read-only Claude adapter·ContextManifest 전송 경계·normalized review → N개 artifact 공간/common Git identity·WorkspaceLease/불변 commit/ref → 고정 검증 runner·usage observer/collector. 그 뒤 전체 P3 gate와 이후 승인된 계획을 계속한다. 현재 generic 실행은 synthetic implementation뿐이다. 제품/합성 후속에 새 승인을 요구하지 않는다.
- 같은 checkout/단일 agent, branch `feat/codex-collection-probe`, HEAD `b042386`와 모든 미커밋을 보존한다. 새 개발 worktree·subagent·commit/push/PR/merge·배포는 없다. 실제 모델/개인 자료·비용·기기/서비스/계정·사용자 브랜치 반영/게시와 기존 **250ms 초과/관측 영향 미해결**을 유지한다.
- 여러 runtime 결함과 부모 종료/관측 검증을 마친 단위 경계에서 사전 허용된 같은 프로젝트 local/xhigh 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 전체 이력 fork 없이 이 절·WORKFLOW-057·validation §12 경로/새 요청만 전달하며 원 채팅은 최종 보존 점검 뒤 편집을 멈춘다.

### Workflow P3-A runtime 완료·나머지 P3 인계 (2026-12-06)

- 최신 요청 “작성한 MVP 설계와 구현 계획을 Claude에게 검토받고, 지적사항을 반영한 뒤 P0부터 진행해줘”의 **P3 첫 단위(runtime 복구 연결)를 구현/검증**했다. **P3 전체는 미완료**다. Claude 3회 최종 accept/P0/P1/P2를 다시 요청하지 않는다. [P3-A 결과·연결 계약](../workflow-mvp-validation.md#11-p3-a-runtime-복구-연결-2026-12-06), 계획 P3, WORKFLOW-056과 backlog 최신 절을 먼저 읽는다.
- 새 Runtime 소스 5개는 `WorkflowProviderAdapter`, `WorkflowRegistration`, `WorkflowRuntimeBinding`, `WorkflowRuntimeRecovery`, `WorkflowTrackedExecution`이다. 기존 `InProcessRuntimeHost`에는 receipt/snapshot/이력을 원자적으로 읽는 내부 메서드만 추가했다. 새 시험은 Adapter/RuntimeRecovery 2개다. 기존 runtime schema 6/모바일 DTO/Package/legacy guard와 P1/P2 소스는 유지했다.
- 최종 **신규 16 + P1/P2 59 + 이전 관련 42 + host/등록 21 = 138 tests 통과**, 실패/skip 0(12.119초). release 3제품/ad-hoc·strict 서명 exit 0, release warning 0이다. Debug PCM cache 경고는 별도로 남는다. `.build/workflow-mvp-p3a-20261206/`의 `final-combined-shutdown.log`, `final-release-shutdown.log`와 보존 결과가 근거다.
- binding은 **새 attempt 예약 전에 생성**한다. 열 때 존재한 command와 기존 binding은 관측만 하며, binding 없는 복원 intent도 자동 실행하지 않는다. 원래 command/hash/epoch를 유지하고 journal UUID+DB 파일 identity, run/generation, 준비 자식의 identity/종료를 대조한다. P2 expectedCommandRevision/unknown 슬롯/원자 예약/예산/후손 invalidation 계약을 유지한다. 관측 호출의 이력은 최대 64 events/한 페이지이며 긴 이력은 partial이다.
- 등록은 명시 synthetic 프로젝트·private 임시 공간·실행 파일/launcher identity+digest다. **실행기는 현재 synthetic implementation fixture만 지원**한다. 실제 Codex/Claude/read-only adapter나 ContextManifest 전송 경계는 아니다. 경로가 바뀌어도 이미 소유한 자식 중단은 수행하되 관측 실패를 숨기지 않고, 동시 shutdown도 정리를 기다린다.
- 두 프로젝트의 출력/runtime ID 분리·동시 12개 중복 제출·재열기·여섯 checkpoint 예외·unknown/부분 이력·파일 교체·종료 경합을 확인했다. exit 0만으로 artifact/검증 성공이 되지 않는다. **workflow 부모 SIGKILL/전원 손실 시험은 아직 아니다.** 승인/usage/실제 Git artifact/UI 연결도 남았다.
- **다음은 나머지 P3**: runtime 코드 자체 점검 → workflow 부모 사망/조회 오류 복구 보강 → Codex/read-only Claude adapter·ContextManifest/review → N개 artifact 공간/common Git identity/lease·고정 검증 runner·usage collector의 좁은 합성 회귀다. 주기 관측/소유 timeout도 연결한다. 실제 모델·개인 자료/비용·기기/서비스/계정·사용자 브랜치 반영/게시와 250ms 미해결 gate는 유지하며 합성 개발은 새 승인 없이 계속한다.
- 같은 checkout/단일 agent, HEAD `b042386`, branch `feat/codex-collection-probe`와 모든 미커밋을 보존한다. commit/push/PR/merge·새 개발 worktree·subagent는 없다. 여러 구현/회귀가 누적된 runtime 단위 경계에서 사전 허용된 local/xhigh 새 채팅으로 인계하며 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 점검 뒤 편집을 멈추고, 전체 이력 fork 없이 이 문서 경로/새 요청만 전달한다.

### Workflow P2 완료·P3 새 채팅 인계 (2026-12-06)

- 최신 요청 “작성한 MVP 설계와 구현 계획을 Claude에게 검토받고, 지적사항을 반영한 뒤 P0부터 진행해줘”의 **P2 그래프·스케줄러·코디네이터 합성 구현/검증을 완료**했다. Claude 3회 최종 accept/P0/P1을 다시 요청하지 않았다. [P2 결과·연결 계약](../workflow-mvp-validation.md#10-p2-그래프스케줄러코디네이터-2026-12-06), [계획 P3](../workflow-mvp-implementation-plan.md), WORKFLOW-055를 읽는다.
- 새 소스는 `WorkflowGraph.swift`, `WorkflowScheduler.swift`, `WorkflowCoordinator.swift`, 새 시험은 Graph/Scheduler/Recovery 3개다. P1 `WorkflowModels`에 optional execution, `WorkflowStore`에 기대 revision/이력 보존 aggregate 갱신·원자 예약을 추가했다. schema 1과 기존 runtime schema 6/모바일 DTO/Package/guard를 유지한다.
- 최종 **P2 새 28 + P1 31 + 기존 관련 42 = 101 tests 통과**, 실패/skip 0(11.842초). release 3제품/ad-hoc·strict 서명 exit 0, release warning 0이다. 순환·늦은 관측·timeout·종료/계보 근거·공정 큐·unbound unknown 8개 실제 assertion 실패를 수정했다. 두 프로젝트 diamond의 실패 1회·sidecar 재열기·역순/중복 완료·join 각 1회(총 실행 9회)를 확인했다.
- 제출 전 unknown/슬롯 보존, `acceptedNotDispatched`의 완전 이력·준비 자식 종료/미생성 증거, 명시 retry와 영속 예산을 유지한다. 복원은 신규 실행을 pause하고 사용자 resume를 기다린다. `observe`는 expectedCommandRevision을 요구하며 await 중 최신 관측이 저장되면 늦은 callback을 채택하지 않는다.
- 후손 stale은 원래 결과를 지우지 않고 `execution.invalidatedAttemptIDs`에 기록한다. UI/adapter는 attempt outcome만으로 성공을 판단하지 않는다. Git 자원은 기존 `WorkspaceLease`를 재사용하는 primitive만 연결했고, 정확한 common directory identity/실제 Git 작업은 P3/P6에서 연결한다. scheduler는 호출 시각 기준으로 기한을 검사하며 실제 주기 호출/소유 프로세스 timeout도 후속이다.
- **다음은 P3** runtime binding/등록 정책·capability·N개 artifact 공간/고정 검증 runner·ContextManifest/review schema·usage collector의 실패 회귀부터다. `activateSynthetic`만 제공한 P2를 actual gate 우회 경로로 바꾸지 않는다. 실제 모델/자료 전송 없는 합성은 새 승인 없이 진행한다. 실제 CLI reviewer/usage/모델 smoke·개인 자료/비용·서비스/기기/계정·사용자 브랜치 반영/게시는 별도 경계다.
- 같은 checkout/단일 agent, HEAD `b042386`, branch `feat/codex-collection-probe`와 모든 미커밋을 보존한다. `.build/workflow-mvp-p2-20261206/`의 착수 hash·red/green·최종 test/release log·보존 결과가 로컬 근거다. 기존 **250ms 초과/관측 영향은 미해결**이며 전체 부하 반복·기준 완화·commit/push/PR/merge·배포는 없다.
- 여러 구현·회귀·자체 점검이 누적된 P2 단계 경계에서 사전 승인된 같은 프로젝트 local/xhigh 새 채팅으로 P3를 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 최종 보존 점검/인계 후 편집을 멈추고, 새 채팅은 이 상단/WORKFLOW-055/validation §10과 정본만 읽어 미커밋을 직접 확인한다. 아래 P1/P2 미착수는 과거 기록이다.

### Workflow P1 완료·P2 새 채팅 인계 (2026-12-06)

- 사용자 요청 “작성한 MVP 설계와 구현 계획을 Claude에게 검토받고, 지적사항을 반영한 뒤 P0부터 진행해줘”를 계속 실행했다. 기존 Claude 3회 최종 accept/P0를 다시 요청하지 않고 **P1 모델·별도 sidecar·복구·측정 기반을 구현/검증**했다. [P1 실제 결과](../workflow-mvp-validation.md#9-p1-모델저장복구측정-기반-2026-12-06), [계획 P1/P2](../workflow-mvp-implementation-plan.md), WORKFLOW-054를 읽는다.
- 새 제품 파일은 `Sources/PlocCore/Workflow/{WorkflowModels,WorkflowPolicy,WorkflowMeasurement}.swift`, `Sources/PlocRuntime/Workflow/WorkflowStore.swift`다. 새 시험은 Core의 `WorkflowModelTests`/`WorkflowMeasurementTests`, Runtime의 `WorkflowStoreTests`다. 별도 `Workflows/v1/workflow.sqlite` schema 1이며 plans/steps/attempts는 workflow aggregate에 보존한다. 기존 제품 소스/시험·Package/runtime schema 6/모바일 DTO/guard는 변경하지 않았다.
- 최종 **새 31 + 기존 관련 42 = 73 tests 통과**, 실패/skip 0(시험 8.920초). 마지막 슬롯 수정 뒤 release 3제품과 ad-hoc/strict 서명도 exit 0이다. 새 구현의 계약 누락 8건은 assertion 실패 → 수정 → 통과로 확인했다. 세부 목록/실행 한계는 validation에 있다. `.build/workflow-mvp-p1-20261206/`에 red/green·최종 log·보존 manifest/results를 남겼다.
- `acceptedNotDispatched`·전송 결과 unknown·요청 재시작 unknown·metric nil/coverage 0을 보존한다. 준비 자식 종료/완전한 journal 증거가 없으면 슬롯을 유지하며, prepared intent의 제출 미착수 표지만으로도 슬롯을 반환하지 않는다. 복구 관측은 command payload hash·기대 revision으로 저장한다. 실제 journal/프로세스 증거를 수집하는 adapter는 P3 미구현이다.
- **다음은 P2**: `executing-plans`로 DAG/ready 집합·필수 artifact/검증·Codex 2/Claude 1/프로젝트 1작업·공유 Git 자원·공정 큐·pause/stop·영속 retry budget·unknown 슬롯/후손 stale의 실패 회귀부터 구현한다. 현재 P1은 값 계약·저장 기반이며 scheduler/실제 실행/UI가 연결된 상태가 아니다. 실제 CLI gate와 관계없는 합성 작업은 추가 확인 없이 계속한다.
- 같은 checkout/단일 agent, HEAD `b042386`, branch `feat/codex-collection-probe`를 유지했다. 착수 미커밋 맥락 3개·지연 조사 문서와 workflow 문서/fixture를 보존했다. 이번 기존 파일 수정은 맥락 3개·구현 계획·validation뿐이며 새 Swift 7개는 untracked다. commit/push/PR/merge·새 개발 worktree·외부 코드 전송은 없다.
- 최종 보존/문서 점검은 validation의 인계 점검과 로컬 `final-check.json`을 따른다. Debug cache PCM 경고는 기록했으며 release 통과와 구분한다. Python/전체 부하/native UI는 이번 변경 범위가 아니므로 실행하지 않았다. 과거 **250ms 초과/관측 영향과 제품 실제 reviewer/usage/모델 smoke gate는 미해결**이며 개인 자료/비용·서비스/기기/계정·게시 경계를 유지한다.
- 여러 차례 구현·회귀·검토가 누적된 P1 단계 경계에서 사전 승인된 같은 프로젝트 local/xhigh 새 채팅으로 P2를 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 새 채팅에는 이 문서 경로와 요청만 전달하며 전체 이력 fork는 하지 않는다. 이 채팅은 최종 점검/인계 후 파일 편집을 멈춘다. 아래 P0/P1 미착수 인계는 과거 기록이다.

### Claude 검토·P0 완료와 P1 새 채팅 인계 (2026-12-06)

- 최신 요청 “작성한 MVP 설계와 구현 계획을 Claude에게 검토받고, 지적사항을 반영한 뒤 P0부터 진행해줘”를 실행했다. [Claude 실제 검토 3회](../workflow-mvp-claude-review.md)는 `revise → 조건부 accept → 최종 accept`이며 모두 Bridge completed/CLI exit 0이다. 문서 3개만 전송했고 개인 원문·DB·credential·기존 진단/맥락 전문은 첨부하지 않았다.
- [P0 실제 결과](../workflow-mvp-validation.md): 기존 합성 Swift 27 + 13 = **40 tests 통과**, 실패/skip 0. macOS 15.6.1/arm64/Swift 6.0.2, Codex 0.163.0/Claude 2.1.332 help와 로컬 Codex schema를 확인했다. 합성 프로토콜 11사례의 JSON/hash/필드/손계산을 검증했고 제품 parser 실행과 구분했다. `tests/fixtures/workflow`를 추가했다.
- [설계](../workflow-mvp-design.md)·[계획](../workflow-mvp-implementation-plan.md)·[측정](../workflow-mvp-evaluation.md)에 복구 5값/슬롯·artifact 계보/후손 stale·검토 binding/coverage/최종 보완 재검토·CAS 뒤 파일 갱신 복구·수동 A 계측을 반영했다. 단계 의존을 정리해 검증 runner/review schema는 P3, 최소 업무 request router는 P4다. 계획 P0는 정적/합성만 체크했고 live 항목은 보류다.
- **다음은 P1 업무 모델·별도 sidecar 저장·계측의 합성 구현**이다. `acceptedNotDispatched`, 요청/측정 unknown을 schema 1에 포함하고, 이력 없는 restored-unknown/준비 자식 종료 미관측을 완료나 슬롯 반환으로 바꾸지 않는다. 제품 Workflow 소스/시험은 아직 추가하지 않았다. P1 이후 실행은 이미 승인됐으며 정적/합성 작업을 다시 확인받지 않는다.
- 제품 reviewer/선택 코드 전송·추가 모델 smoke·기기/서비스/계정·비용·Git 게시/사용자 브랜치 반영은 별도 경계다. 문서 리뷰 성공으로 제품 actual gate를 열지 않는다. **기존 250ms 초과와 관측 영향은 미해결**이며 P5 actual 승인/성능 gate도 유지한다. 무가설 전체 부하 반복·기준 완화는 하지 않는다.
- HEAD `b042386`, branch `feat/codex-collection-probe`, 같은 checkout/단일 agent. 제품 소스·기존 시험·Package·기존 지연 조사 문서는 이번에 변경하지 않았다. 기존 tracked 미커밋 맥락 3개와 `docs/m7-a3-output-validation.md`를 보존했고 workflow 문서 5개/fixture 폴더는 untracked다. commit/push/PR/merge·개발 worktree 생성은 없다.
- 로컬 근거는 Git 제외 `.build/workflow-mvp-p0-20261206/`의 baseline log/results·schema·fixture-check·review-completions·최종 보존 검사다. 리뷰 원문/판정은 공유 문서에 남겼으므로 임시 Bridge store 소실 시 재리뷰할 필요가 없다. 실제 제품 smoke/전체 release/전체 부하/native UI는 이번 P0 결과가 아니다.
- 최종 점검: 맥락 3개 외 착수 tracked 399개 hash 일치(제품 소스/기존 시험 204개 포함), 기존 맥락 본문 보존, 로컬 링크 529개/fixture 정적 검사 통과. shell 문법·ctx status·diff 공백 검사 exit 0이다.
- 세 차례 설계 검토·반영과 P0 검증이 누적된 단계 경계에서 사전 허용된 같은 프로젝트 local/xhigh 새 채팅으로 P1을 이어간다. 정확한 컨텍스트 비율은 조회하지 않았다. 전체 대화를 fork하지 않고 이 인계와 정본만 전달하며, 원 채팅은 최종 점검/생성 후 편집을 멈춘다. 새 채팅은 미커밋과 소스를 직접 확인한다. 아래 인계/문서화 상태는 이 작업 전 이력이다.


### 새 채팅 인계 — Claude 검토 반영 후 P0 진행 (2026-12-06)

- 최신 사용자 요청: **“작성한 MVP 설계와 구현 계획을 Claude에게 검토받고, 지적사항을 반영한 뒤 P0부터 진행해줘.”** 아래 최초 문서화의 ‘구현 미승인’은 이 요청 이전 상태다. Claude 문서 검토와 반영, P0부터의 작업 진행을 승인했다. 현재 실제 Claude 제출·검토 수신·P0 시험은 아직 실행하지 않았다.
- 긴 설계/문서 작업 뒤 구현 경계이므로 사전 허용된 같은 프로젝트 local/xhigh 새 채팅으로 인계한다. 정확한 컨텍스트 사용률은 조회하지 않았으며 전체 대화 fork를 하지 않는다. 원 채팅은 이 인계 검증 후 편집을 멈추고 새 채팅이 현재 checkout의 미커밋을 직접 확인한다.
- 읽을 정본: [MVP 설계](../workflow-mvp-design.md), [구현 계획](../workflow-mvp-implementation-plan.md), [측정 설계](../workflow-mvp-evaluation.md). `cross-review`로 Claude의 실제 리뷰를 받고 `receiving-code-review` 방식으로 지적을 코드와 대조한 뒤 문서에 반영한다. 제출·실제 응답·반영/보류 이유를 별도 검토 문서에 남긴다. 계획과 모순되는 범위 확대를 자동 채택하지 않는다.
- Claude 전송은 이번에 작성한 설계/계획과 필요한 측정 계약으로 한정한다. 개인 원문·DB·credential·과거 진단 로그·맥락 문서 전체를 자동 첨부하지 않는다. cwd 기반 자동 context 수집이 있다면 선택한 문서만 담은 임시 검토 폴더/명시 review guide로 제한한다. 실제 검토 성공을 얻기 전 제출 완료만으로 리뷰 완료라고 하지 않는다.
- 현재 branch `feat/codex-collection-probe`, HEAD `b042386`. 기존 tracked 미커밋은 맥락 3개와 `docs/m7-a3-output-validation.md`, untracked는 workflow 문서 3개다. 모두 보존한다. 제품 코드는 변경하지 않았다. 새 worktree·commit/push/PR·merge·배포는 요청받지 않았다.
- 직전 문서 검증은 로컬 링크 498개·P0~P8 9단계/9 gate·기존 맥락/진단 문서 보존 확인, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check` exit 0이다. 이 결과는 제품 build/test나 P0의 검증 결과가 아니다.
- 리뷰 반영 뒤 P0 현재 환경/합성 baseline·등록 정책·CLI help/schema·read-only review/usage capability를 확인하고 `docs/workflow-mvp-validation.md`에 실제 결과를 남긴다. 기존 250ms 초과·계측 영향은 미해결이며 원인 없이 기준을 완화하지 않는다. 이번에 명시 승인된 Claude 문서 리뷰와 개인 코드 전송/추가 실제 모델 smoke를 구분하고, 기존 개인 자료·서비스/계정/비용/기기/게시 경계는 유지한다. 명확히 허용된 합성·정적 작업은 재확인 없이 진행한다.

### 다중 프로젝트 Workflow MVP 설계·계획·측정 문서화 (2026-12-06)

- 사용자 승인 방향: 본인 Mac에서 Codex 워커 여러 개로 먼저 검증하고, 계획 확정 전·변경 합치기 전 Claude 읽기 전용 검토를 필수로 둔다. 기존 Ploc 실행 기반을 재사용하되 역할/provider를 분리한다. 이번 요청은 **문서화와 단계별 계획**이며 제품 구현·실제 모델 호출은 시작하지 않았다.
- 정본: [MVP 설계](../workflow-mvp-design.md), [재사용 대조와 P0~P8 구현 계획](../workflow-mvp-implementation-plan.md), [성과 측정·비교 실험](../workflow-mvp-evaluation.md). 메뉴는 확인할 일/프로젝트/회고/성과, 프로젝트→작업→단계 용어다. 신규 저장소와 UI는 기존 개인 데이터·모바일·비교 기능을 자동 전환하지 않는다.
- 정적 확인: 현재 병렬 구조는 Codex/Claude 두 lane 고정이며 로컬 등록 실행은 새 Codex implementation으로 제한된다. 소유 프로세스·승인 scope·receipt는 재사용하고, 임의 DAG/다중 Codex·Claude 자동 review·업무 store·usage 계측은 신규/보완 대상이다. 기존 합성 비교 기능을 자동 review나 생산성 비교로 간주하지 않는다.
- 측정은 사람 투입 시간·기한 내 검증 완료율·제공자별 전체 입력 사용량을 핵심으로 하고 만족도·품질/비용·coverage를 함께 본다. 동일 모델/검토/동시 수의 수동 관리와 비교하고 실패·재시도·회고 소모를 포함한다. 실제 데이터와 개선율은 없으며 홍보 효과를 확정하지 않았다.
- 다음 구현 요청은 P0 현재 환경/관련 합성 baseline → P1 업무 모델/별도 저장/측정 event 순서다. 이후 실제 CLI smoke와 파일럿은 선정 자료 전송·모델 사용이 허용된 범위에서만 수행한다. 기존 250ms 초과/관측 영향은 미해결로 유지하고 이번 문서화로 해결 처리하지 않는다. commit/push/PR·기기/서비스·계정·개인 원문/DB 변경은 수행하지 않는다.
- 문서 검증: `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check` exit 0. 문서 6개의 로컬 링크를 검사했고 새 문서의 공백/코드 fence/미완성 표식 검사와 착수 전 맥락 본문·상세 지연 조사 파일 보존을 확인했다. 제품 코드·시험 변경은 없으며 build/Swift/Python 시험·실제 Claude 리뷰는 실행하지 않았다. 맥락 3개에는 이번 상태/결정/후속을 추가하고 기존 조사 내용은 유지했다.

### 스케줄링 직접 연결과 관측 영향 대조 (2026-11-28)

- [최신 조사](../m7-a3-output-validation.md#2026-11-28-스케줄링-직접-연결과-관측-영향-대조): 승인 96·출력 208·표식 801개를 실제 스케줄러 상태 구간과 연결했다. syscall/VM/사용자 스택 없이 스케줄링만 수집하는 로컬 구성을 작은 대조와 7개 음성 대조로 검증했다. **실제 250ms 초과는 미재현이며 과거 초과의 원인·해결은 미확정**이다.
- 계측 환경의 격리 자식 상속 오류를 조사 도구에서 수정했다. 이후 스케줄링 전용 전체는 승인 부하/겹침 통과·p99 40.236/5.474/10.948ms이나 전체 544 통과·2 건너뜀·9 실패/17 issues다. 같은 계측/gate의 무커널 대조는 552 통과·2 건너뜀·stdin 1 실패다. 낮은 추적 p99나 표식 완전성을 정상 전체 검증으로 쓰지 않는다.
- 임시 계측 제거·착수 402개 hash/Git 상태 일치 뒤 무계측 재빌드/관련 62 통과, stdin·격리 터미널 2 통과다. 제품/시험 영구 변경 0이며 기존 미커밋 문서 4개를 보존했다. 자료는 `.build/diagnostics/p99-scheduling-20261128`에 보존했다. 같은 전체 추적을 반복하기 전에 관측이 spawn/XPC/협동 실행에 미치는 영향을 작은 대조로 분리해야 한다. 기존 보호·250ms·실행/게시 보류를 유지한다. 아래 인계는 이번 조사 전 상태다.

### 새 채팅 인계 — 실제 250ms 초과와 CPU 실행·대기 연결 (2026-11-28)

- 사용자가 남은 조사를 새 세션에서 이어서 실제 250ms 초과 순간의 승인·직전 출력과 CPU 실행·대기 구간을 연결하고, 원인이 확인되면 최소 수정과 검증까지 진행하도록 요청했다. 같은 프로젝트·현재 checkout의 새 local/xhigh 채팅에서 단일 agent로 진행한다. 원 채팅은 이 인계의 문서/자료 검증 뒤 편집을 멈춘다.
- 현재 HEAD는 `b042386`이며 미커밋은 `MASTER_PLAN.md`, `decisions.md`, `backlog.md`, `docs/m7-a3-output-validation.md` 4개다. 모두 보존한다. 제품/시험에는 임시 계측이 남아 있지 않다. 직전 실제 결과는 [11월 28일 경쟁 대조](../m7-a3-output-validation.md#2026-11-28-승인-부하와-백업-조회-경쟁-대조)의 계측 전체 553 통과·2 건너뜀, 무계측 재빌드/관련 62 통과다. 이번 인계에서 시험을 새로 실행하지 않았다. **과거 250.149292/365.448/320.435ms의 직접 원인과 해결은 미확정**이다.
- `.build/diagnostics/p99-contention-20261128` 59개 및 `p99-protection-20261127` 101개 manifest 일치를 다시 확인했다. 새 채팅은 `full.v2-summary.json`, `full.json`, `counter-control.json`, `negative-controls.json`, `restoration.json`, `final-related.log`, `README.txt`를 먼저 확인한다. 이전 [11월 15일 커널 추적](../m7-a3-output-validation.md#2026-11-15-승인직전-출력의-커널-호출과-스레드-상태)의 관측 비용·별도 실패·비재현 한계도 읽는다. 해당 과거 `/tmp` 자료의 현재 존재 여부는 별도 확인해야 한다.
- 현재 소스·Git·실행 환경을 직접 확인하고 새 보호 사본과 필요한 최소 계측을 만든다. 같은 승인 ID/생산자/직전 출력/스레드/시간축을 연결하고, on-CPU·Runnable·Blocked 관측 수단을 작은 양성/음성 대조로 검증한 뒤 근거 있는 재현에 적용한다. RUNNING 표본·경과-CPU 차이·경쟁 계수로 정확한 구간이나 잠금 소유자를 확정하지 않는다. 무가설 전체 반복·임의 부하 초과를 과거 원인으로 단정·기준 완화·보호 생략·xattr 치환으로 해결 처리하지 않는다.
- 과거 임시 Swift 사본을 현재 코드에 덮어쓰지 않는다. 원인이 확인되면 최소 수정과 관련 회귀/필요한 전체 검증을 수행한다. 실제 모델·Android 실기·개인 자료/DB·서비스/OS/계정 변경·비용·배포·추가 commit/push/PR 보류를 유지한다.

### 승인 부하와 백업 조회 경쟁 대조 (2026-11-28)

- 현재 `b042386` 소스로 백업 조회 peer 8개/`lstat` peer 8개/무경쟁을 대조했다. 개별 백업 조회의 지연 증가와 잠금 대기는 확인했지만 **250ms 초과는 재현되지 않았으며 직접 원인·해결은 미확정**이다. [같은 승인·직전 출력 분석](../m7-a3-output-validation.md#2026-11-28-승인-부하와-백업-조회-경쟁-대조)
- 기본 전체 계측은 553 통과·실제 CLI 2 건너뜀·실패 0(70.758초), p99 103.436/92.819/73.994ms다. 최대 승인 지연은 저장 연산·보호·COMMIT에 분산됐다. 다른 저널의 백업 조회 수를 같은 호출에 연결했고, RUNNING 표본만으로 CPU 실행과 실행 큐 대기를 구분할 수 없음을 확인했다.
- 임시 계측 제거 뒤 착수 402개 hash/Git 상태 일치, 무계측 재빌드·관련 62 통과(3.283초)다. 제품·시험 영구 변경 0이며 기존 인계 3문서를 보존하고 조사 기록만 추가했다. 새 자료는 Git 제외 `.build/diagnostics/p99-contention-20261128`, 이전 자료는 그대로다. 다음은 실제 초과와 같은 호출의 on-CPU/실행 큐/차단 경계를 직접 연결하는 관측이며, 무가설 전체 반복·검사 생략·기준 완화와 기존 실행/게시 보류를 유지한다.

### 새 채팅 인계 — 커밋 이후 남은 250ms 초과 조사 (2026-11-28)

- 사용자가 “남아 있는 250ms 초과 문제를 새 세션에서 이어서 조사해줘. 원인이 확인되면 최소 수정과 검증까지 진행해줘”라고 요청했다. 같은 checkout의 새 local/xhigh 채팅에서 단일 agent로 조사 → 근거 있는 최소 수정 → 관련 회귀/필요한 전체 검증을 진행한다. 원 채팅은 인계 문서 검증 후 편집을 멈춘다.
- 누적 89개 변경은 사용자 요청으로 **`b042386`** (`feat: add comparison workspace and harden runtime workflows`)에 커밋했다. 커밋 전 새 파일의 공백 오류 3곳만 정리했으며 행동 변경은 없다. 커밋 뒤 작업 트리는 깨끗했고 push는 하지 않았다. 이번 인계로 생기는 미커밋은 맥락 문서 3개뿐이며 새 채팅은 이를 보존한다. 추가 commit/push/PR은 별도 요청 없이 실행하지 않는다.
- 현재 구현·실제 검증은 [11월 27일 보호 내부 조사](../m7-a3-output-validation.md#2026-11-27-보호-내부-잠금-대기와-불필요한-url-메타데이터-조회-제거)를 따른다. URL 종류 조회는 제거했지만 **250.149292/365.448/320.435ms 초과의 직접 원인과 해결은 미확정**이다. 관련 62 통과·전체 553 통과/실제 CLI 2 건너뜀·release 3제품/서명 검증은 11월 27일 결과이며 이번 인계에서 테스트를 새로 실행한 것은 아니다.
- `.build/diagnostics/p99-protection-20261127`의 핵심 로그·JSON·wrapper 존재와 보존 manifest 전부 일치를 직접 확인했다. `full.summary.json`, `full.waits.json`, `held-sample-stacks.txt`, `url-audit-{red,green}.log`부터 읽는다. 대기 표본은 백업 조회의 잠금과 같은 호출에 연결됐지만 RUNNING 상태의 긴 경과와 과거 초과 전체를 설명하지 못한다. 새 가설과 작은 대조를 정하고, 실제 초과와 같은 승인·직전 출력의 actor 대기/본문/내부 호출/스레드 상태를 연결한다. 무가설 전체 반복·기준 완화·보호 생략·xattr 단순 치환으로 닫지 않는다.
- 새 채팅은 현재 커밋·Git 상태·실행 환경을 직접 확인하고 **현재 소스로 새 보호 사본과 최소 계측**을 만든다. 과거 `.original`/`.instrumented` 사본을 현재 코드에 덮어쓰지 않는다. 실제 모델·Android 실기·개인 자료/DB·서비스/OS/계정 변경·비용 발생·배포 보류를 유지한다.

### 보호 내부 잠금 확인과 파일 URL 조회 제거 (2026-11-27)

- 보호 내부를 나눠 백업 제외 조회의 설정 잠금과 파일 URL 생성의 파일 종류 조회/잠금 대기를 확인했다. `RuntimeJournal`의 URL 두 곳에 파일 힌트만 명시했다. 합성 보호 4,096회의 URL 메타데이터 호출은 16,384 → 0으로 실패/성공 대조했고, 실제 `lstat` 24,576·백업 조회 16,384회는 유지했다. [관측·최소 수정·한계](../m7-a3-output-validation.md#2026-11-27-보호-내부-잠금-대기와-불필요한-url-메타데이터-조회-제거)
- 임시 계측 제거 뒤 관련 62 통과, 기본 전체 553 통과·실제 CLI 2 건너뜀·실패 0이다. 최종 p99는 97.691/33.827/73.583ms다. release 3제품과 ad-hoc/strict 서명 검증도 exit 0이다. **과거 250ms 초과는 미해결**이며 백업 조회 잠금과 RUNNING 상태의 긴 경과를 이번 조회 제거로 모두 설명하지 않는다. 자료는 Git 제외 `.build/diagnostics/p99-protection-20261127`에 보존했다.
- 다음은 실제 초과가 관측될 때 같은 승인·직전 출력의 내부 호출/스레드 상태를 연결하는 것이다. 무가설 전체 반복·보호 생략·기준 완화는 하지 않는다. 기존 미커밋과 실제 모델·Android 실기·개인 자료·서비스/OS/계정·비용·Git 게시 보류를 유지한다. 아래 11월 26일 인계는 착수 전 상태다.

### SQLite 파일 작업 관측과 다음 보호 검사 조사 (2026-11-26)

- 합성 저널에만 시험용 VFS를 사용해 같은 승인·직전 출력의 파일 작업과 스레드 상태를 연결했다. 두 계측 전체는 각각 553 통과·실제 CLI 2 건너뜀·실패 0이며 최대 p99는 81.965/146.038ms다. 250ms 초과의 원인은 미확정이다. 보호 검사 69.566ms(CPU 0.747ms)의 WAITING/RUNNING 표본을 확인했으나 내부 호출은 분리하지 않았다. [관측·검증·한계](../m7-a3-output-validation.md#2026-11-26-sqlite-파일-작업과-관측-비용-분리)
- 임시 계측 제거 뒤 착수 파일 402개 hash/Git 상태 일치, 원본 관련 62 통과(3.717초)다. 이번 영구 제품·시험 변경 0이며 문서만 갱신했다. 수집 자료 40개는 소실된 이전 `/tmp` 자료와 별개로 `.build/diagnostics/p99-20261126`에 Git 제외 보존했다.
- 사용자의 “남은 작업을 시작해줘”에 따라 다음은 보호 검사 내부 호출과 실제 대기 원인을 작은 대조로 좁히는 조사다. 근거가 확인되면 최소 수정·회귀 검증까지 진행한다. 현재 checkout의 기존 미커밋을 유지하고, 실제 모델·Android 실기·개인 자료·서비스/OS/계정·비용·Git 게시 보류는 유지한다.
- 조사·계측·복원 단계가 누적돼 사전 허용된 새 local/xhigh 채팅으로 인계한다. 정확한 컨텍스트 비율은 조회하지 않았다. 원 채팅은 문서 검증 뒤 편집을 멈추며 새 채팅은 이 절과 상세 검증 문서, 현재 코드·Git 상태를 직접 확인한다. 과거 임시 Swift 사본을 현재 코드에 덮어쓰지 않는다.

### 승인과 직전 출력의 커널 추적 (2026-11-15)

- 동일 스레드의 커널 호출과 `Blocked`·`Runnable`·`Preempted` 분해를 합성 파이프 읽기·파일 동기화·CPU 경쟁으로 검증했다. 전체 추적에서 같은 승인과 직전 출력을 연결했으나 두 구성 모두 250ms 초과는 관측되지 않았다. 이전 초과의 원인과 수정 지점은 미확정이다. 계측 제거 후 관련 62 통과, 기본 전체 553 통과·2 건너뜀·실패 0이었다. [커널 추적 기록](../m7-a3-output-validation.md#2026-11-15-승인직전-출력의-커널-호출과-스레드-상태)

### 승인 p99 초과 새 재현과 분해 (2026-11-14)

- 기본 동시 계측 중 생산자 8의 승인 2건이 365.448/320.435ms였다. 같은 승인에서 actor 진입 전 126.184/124.024ms와 승인 본문 239.247/196.373ms를 연결했다. 진입 대기는 직전 출력 1건과 거의 전부 겹쳤고 본문은 보호 검사·용량 확인·`COMMIT` 여러 구간에 분산됐다. 추가 스레드 표본/CPU 경쟁 대조에서는 250ms 초과가 재현되지 않았다. 과거 250.149292ms 및 특정 수정 지점의 원인은 미확정이다. 임시 계측 제거 후 관련 Swift 62 통과, 전체 동시 553 통과·2 건너뜀·실패 0이었다. [관측 기록](../m7-a3-output-validation.md#2026-11-14-승인-지연-재현--같은-요청의-actor-대기와-저장)

### 파일 보호 ctime 검사 후속 (2026-11-14)

- 독립 합성 저널 576개 동시 대조에서 ctime 실패를 재현했다. 실패 시 초기 Foundation의 백업 제외 설정 뒤 디렉터리 ctime만 바뀌었고 출력·승인 구간의 제품 보호 쓰기는 없었다. 이미 제외된 상태의 시험은 저널을 열기 전에 제외 속성을 동기적으로 준비한다. 같은 부하에서 검사를 통과했고 불필요한 권한 재기록은 두 경로에서 검출했다. 최종 관련 Swift 62 통과, 전체 동시 553 통과·실제 CLI 2 건너뜀·실패 0이다. [관측과 검증](../m7-a3-output-validation.md#2026-11-14-파일-보호-ctime--초기-백업-제외-쓰기와-검사-경합)

### 대형 스냅샷 시험의 XPC 응답 지연 (2026-11-14)

- 대형 스냅샷과 페이지 조회 뒤 시작 명령이 두 번의 Git 캡처를 기다리는 동안 클라이언트 3초 기한이 먼저 끝나는 경로를 합성 지연으로 재현했다. 이후 같은 ID의 영수증과 실행 효과 1개를 확인했다. 잠금 전에는 루트만 조회하고 잠금 뒤 전체 근거를 캡처하도록 변경해 시작 경로의 Git 호출을 16회에서 9회로 줄였다. 관련 Swift 55 통과, 전체 동시 553 통과·실제 CLI 2 건너뜀·실패 0이다. [대조와 검증](../m7-a3-client-validation.md#2026-11-14-대형-스냅샷-시험의-시작-명령-응답-지연)

### PTY 동시 시험과 FD·파일 보호 후속 결과 (2026-11-14)

- PTY 준비 표식은 시작 진단과 같은 스트림에서 찾고, 4 MiB 출력과 2 MiB 입력은 실제 진전이 끊겼을 때 6초 제한을 적용한다. 자식 실행 상한 15초와 전체 바이트·순서·resize·종료 검사를 유지했다. FD 검사는 전용 자식으로 옮겨 다른 시험의 FD 개방 영향과 실제 자식 FD 누수를 각각 대조했다. ctime은 초기 백업 제외와 경로별 실패를 구분하고 합성 32개 및 동일 권한 재기록 대조를 확인했다.
- GO 보류 대조에서 PTY 두 시험의 0바이트 무진전을 검출했다. 복원 후 관련 Swift 34 통과, 전체 동시 555개 중 553 통과·실제 CLI 2 건너뜀·실패 0. Python 120개 중 118 통과·2 건너뜀. 동시 p99는 60.190/36.156/44.797ms다. 제품 코드 변경 없이 시험 3개를 보완했다. [상세 관측과 검증](../m7-a3-output-validation.md#2026-11-14-pty-동시-시험과-fd파일-보호-후속)
- 이전 ctime·250.149292ms 초과와 임시 계측 전체에서 별도로 관측한 큰 snapshot XPC `connectionLost`의 원인은 미확정이다. PTY 전체 상한에 가까운 표본은 상세 기록에 남겼다. 아래 인계는 이 채팅의 착수 전 이력이다.

### 새 채팅 인계 — 남은 동시 시험의 조사·수정·검증 (2026-11-14)

- 사용자가 “이어서 해야 할 남은 작업이 있으면 새 세션에서 작업해줘”라고 요청했다. 같은 프로젝트·현재 checkout에서 터미널 대량 출력·부분 쓰기 두 시험부터 실제 실패 경계를 조사하고, FD 개수와 파일 보호 ctime 검사를 각각 근거 있는 작은 대조로 이어간다. 원인을 확인한 경우 최소 수정·관련 회귀·필요한 전체 동시 검증까지 수행한다. 원 채팅은 인계 문서 갱신 뒤 편집을 멈춘다.
- 직전 실제 결과는 11월 5일 최종 Swift 555개 중 549 통과·2 건너뜀·4 실패이며 네 함수 각각의 단독 실행은 통과했다. Python은 120개 중 118 통과·2 건너뜀이다. 이번 11월 14일에는 맥락·현재 코드·Git 상태를 확인했고 테스트를 재실행하지 않았다. [전체 검증 기록](../m7-a3-output-validation.md#2026-11-05-승인-지연-추적과-전체-동시-대조)을 따른다.
- 대상은 `terminalFloodYieldsAndDrainsBeforeExit`, `terminalInputResumesPartialWritesInOrderAndResizesPTY` (`tests/PlocDesktopTests/TerminalProcessTests.swift`, 격리 helper는 `TerminalOutputSchedulingTests.swift`), `repeatedSpawnAndSpawnFailureDoNotLeakOSDescriptors` (`tests/PlocRuntimeTests/RuntimeBootstrapTests.swift`), `outputAndApprovalCommitsPreserveUnchangedFileProtection` (`tests/PlocRuntimeTests/RuntimeFileProtectionTests.swift`)다. 터미널은 입력 준비·쓰기·배출·종료 중 최초 미완료 단계를 확인하고, FD 검사는 다른 suite와 공유하는 프로세스 전체 FD 수를 사용한다는 점을 검토한다. ctime과 백업 제외 속성은 실제 변경 시점으로 판단한다.
- 이전 XPC 시험의 `rejectedExecutable`·서버 거절 대기·receipt 부재 확인은 현재 코드에 남아 있다. 이를 포함해 많은 미커밋 변경을 보존한다. [XPC 수정](../m7-a3-client-validation.md#2026-11-05-병렬-xpc-시험의-파일-복원-시점)과 p99 전체 표식 800/800·승인 96/96 연결은 이전 완료 근거다. 과거 250.149292ms 원인은 미확정이다.
- **실행 환경 확인이 먼저다.** 11월 14일 현재 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`와 `/private/tmp/ploc-p99-actor-instrument-20261105/P99ActorPOI.instrdst`가 없다. `/private/tmp/ploc-p99-writer-20261105/` 디렉터리는 있지만 `rg --files -uu`로 남은 파일을 찾지 못했다. 11월 8일 전달된 존재 확인은 과거 상태다. 현재 `Package.resolved`·캐시·README·기존 스크립트로 무모델 환경을 확인하고 필요한 도구를 재구성한다. 소실된 로그의 재판정을 주장하지 않는다. 인계 전 현재 비무시 파일의 새 해시와 상태는 `/private/tmp/ploc-followup-handoff-20261114-cdgpdzok` 아래에 저장했다.
- Android 실기는 계속 제외한다. 합성 로컬 테스트와 원인이 확인된 수정은 진행하며, 실제 모델/자료 전송·개인 DB·서비스 등록·인증서/계정/OS 설정·비용 발생·배포·Git 게시는 기존 보류를 따른다. 설치 CLI는 [정적 검증](../happy-comparison-validation.md#설치-cli-g-p-정적-검증-2026-11-05) 이후 실효 권한 미입증 상태다. 무가설 전체 반복과 timeout·기준 완화로 실패를 닫지 않는다.

### 승인 지연 추적, 병렬 XPC 시험, 설치 CLI 확인 (2026-11-05)

- [승인 지연 검증](../m7-a3-output-validation.md#2026-11-05-승인-지연-추적과-전체-동시-대조). 시험용 writer 식별과 Actor·앱 표식으로 전체에서도 시작 표식 1개, 대상 표식 800/800개, 승인 96/96건을 연결했다. 생산자 1/4/8의 계측 p99는 35.38/6.80/13.04ms였다. 기존 250.149292ms 초과의 원인은 미확정이다.
- 병렬 작업 화면 시험에서 XPC 시간 초과를 파일 거절로 취급해 진행 중인 첫 명령이 복원된 파일을 읽는 경합을 재현했다. [병렬 XPC 검증](../m7-a3-client-validation.md#2026-11-05-병렬-xpc-시험의-파일-복원-시점)에 재현과 수정을 기록했다. 최종 전체는 555개 중 549 통과·2 건너뜀·4 실패다. 대상 XPC는 통과했고 남은 PTY 2개·FD 개수·파일 보호 ctime은 각각 단독 통과했다.
- [Happy 설치 CLI 검증](../happy-comparison-validation.md#설치-cli-g-p-정적-검증-2026-11-05). Codex 0.163.0·Claude Code 2.1.306의 도움말·스키마로 확인 가능한 범위까지 검사했다. 비교 본문 전 도구·훅·전송 범위의 실효값은 미입증으로 양쪽 전송 차단을 유지한다. Android USB 실기는 제외했고, Apple 서비스 등록·실제 모델 호출·사용자 실험은 보류 상태다.

### p99 후속 — window 작은 대조 성공·전체 앞부분 유실 (2026-11-04)

- **현재 결과:** [window 수집 정본](../m7-a3-output-validation.md#2026-11-04-남은-p99--window-수집의-작은-성공과-전체-앞부분-유실). 준비 경계를 유지하고 `--window 30s`만 바꾼 작은2시험은PASS·800/800표식·96/96승인 연결·79enqueue쌍/17fast path·유실경고0이다. 이후 기본 동시555개1회는533PASS/2SKIP·20시험36issues·100.957초였고,800개 중662개만 남았다. 요청30초/trace6.469초인데 첫raw표식은4.003초이며 생산자1의초기138개·gate가 빠졌다. **전체 수집 완전성과 과거250.149292ms는 미해결**이다.
- **다음 범위:** 같은window/전체반복을 멈춘다. SDK가 지원하는 원시 Actor category+자체POI 수집이 후보지만 아직 수집 검증 전이다. window에서는 actor 타입명이 `<private>`라 기존 이름 매칭의 오프라인 연결0/96·0/64다. 먼저 시험 전용 명시적writer 식별 표식과 thread/task/actor 연결을 작은 대조로 검증해야 한다. 제품 결함 특정 전 최적화·executor/host변경·기준완화·개인정보 설정변경은 하지 않는다.
- **보호/검증:** 임시계측 제거 후402개/status 동일, 최종관련64PASS·3.422초·exit0·p999.857/15.950/10.500ms다. 제품/시험/Package영구변경0·문서4개만갱신, 기록된runner PID/그룹·pinned합성실행파일 잔존0이다. 전체 별도실패는최종관련PASS로닫지 않는다.
- **첫 자료:** `/tmp/ploc-p99-loss-20261104/research.json`, `observe.py`, 각 `window-{small,full}/boundary-summary.json`·`coverage-audit.json`·`capture-runtime-summary.json`과 정본 첫 절. `actor-only-audit.json`은실패한오프라인후보이며 실제Actor-only수집이아니다. 새기준은 `final-{hashes.json,status.txt}`이며 다음에도 현재파일로 새보호사본을 만든다. 아래 준비경계 인계는이번착수전이력이다.
- **유지:** 같은checkout/단일agent·pinned/live OFF·승인된sandbox밖합성검증, 기본actor/원본250ms·32승인/userInitiated·1/4/8생산량·단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·backup/권한·동기removexattr·소유자식/FD·timeout·기존미커밋과 모든실제CLI/개인/서비스/비용/Git보류를 보존했다.

### 새 채팅 인계 — 준비 경계 검증 후 시작 표식 유실 (2026-11-04)

- **현재 결과:** [준비 경계·유실 정본](../m7-a3-output-validation.md#2026-11-04-남은-p99--전체-시험-전-준비-경계-검증과-시작-표식-유실). 공개 `Trait.prepare`로 실제 helper의 전체 시험 실행 전 trace 준비를 기다리는 경계를 검증했다. 신호 없는30.008초 대조는 시작0개·exit1, 알림 뒤 작은3/3/2시험은 모두PASS·시작전준비 확인이다. 하지만 trace 표식796/797/796개 대 메모리800개로 각각 첫 승인 포함 유실이 있어 **이번 전체555개 실행0회**다. 과거250.149292ms는 미해결이다.
- **다음 승인 범위:** 기존 “좋아 시작해줘”의 준비절차→대상관측→근거 있는 최소수정 승인 안에서, 준비 경계를 유지하고 시작 표식 유실을 줄이거나 정확히 식별할 수 있는 수집 방식을 작은 대조로 확인한다. 준비 없는 전체반복·같은수집 반복·load만 지연·미확인 필터/버퍼 조작을 해법으로 주장하지 않는다. 제품 결함이 아직 특정되지 않았다.
- **첫 자료:** `/tmp/ploc-p99-ready-20261103/observe.py`, `P99TraceReadyTrait.swift`, `boundary.py`, `small{,-lean}/boundary-summary.json`, `boundary-small/{boundary-summary.json,capture-runtime-summary.json}`와 정본 첫 절. 공식 Trait/Runner/SwiftPM 소스도 같은 경로에 있다. custom entrypoint는 Darwin에서 적용되지 않았고 `prepare.py`는 실패한 초기시도이므로 그대로 사용하지 않는다. 현재파일에서 새 보호 사본·최소계측을 만든다.
- **보호/검증:** 계측제거 후402개/status 동일·제품/시험영구변경0, 최종관련64 PASS·4.302초·exit0, p9910.306/11.166/9.631ms다. 이번 차이는 문서4개뿐이고 최종기준은 `/tmp/ploc-p99-ready-20261103/final-{hashes.json,status.txt}`다. 직전 전체555개·550PASS/2SKIP·별도3시험6issues는 이전 이력이며 이번에 재실행하지 않았다.
- **환경/전환:** `/tmp` wrapper/checkout 일부 소실로 동일내용wrapper·동일 pinned revision을 복구했다(원인미확정). 계정/OS 설정변경0, Package 변경0. 기본 actor/250ms/원본부하·단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·backup/권한·동기removexattr·소유자식/FD·기존미커밋/보류를 유지한다. 조사/대조/복원 누적으로 사전허용된 같은checkout 새local/xhigh 단일agent 채팅에 인계한다. 정확한 컨텍스트 비율은 조회하지 못했으며 원 채팅은 생성 뒤 편집을 멈춘다.

### 새 채팅 인계 — 전체 시험 시작 전 trace 준비 절차 검증 (2026-11-03)

- **새 요청/승인:** 사용자가 다음 작업 설명을 확인한 뒤 “좋아 시작해줘”로 실행을 승인했다. 지금 착수할 범위는 실제 `swiftpm-testing-helper`의 전체 시험 시작 전에 수집 준비가 완료되도록 하는 절차의 작은 검증이다. 준비가 입증되면 원본 기본 동시 부하의 승인 구간 관측으로 이어가고, 제품 결함이 특정될 때만 최소 수정·회귀를 수행한다. 추가 승인 대기·새 worktree·병렬 agent 없이 같은 checkout에서 진행한다.
- **직접 확인:** `/tmp/ploc-p99-enqueue-20261102/final-{hashes.json,status.txt}`402개와 현재 Git 상태가 모두 일치했다. 이번 새 요청 뒤 fresh 시험/계측/제품·시험 수정은 아직 없으며 인계 맥락3개만 갱신한다. 새 보호기준은 `/tmp/ploc-p99-ready-20261103-handoff-{hashes.json,status.txt}`다.
- **첫 자료/완료 기준:** [runtime 관측 정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--기본-actor-runtime-표식과-수집-준비-경계), `/tmp/ploc-p99-enqueue-20261102/capability-observe.py`, `observe-default.py`, `scoped-{toc.xml,signposts.xml,runtime-summary.json}`, `default-{toc.xml,record.log,testing.jsonl}`를 먼저 확인한다. 단독의 notify 준비 대기는 수단 검증이며 원래 기본 동시 재현이 아니다. 전체 시험 시작 전 준비 완료와 대상 표식 보존을 작은 대조로 입증하기 전 전체555개 실행을 반복하지 않는다. 실제 기본 actor/작업량·우선순위·동시 실행을 유지하고 load 하나만 늦추지 않는다. SDK/SwiftPM 공식 실행 경계부터 확인하되 아직 지원된 launcher 방법이 검증됐다고 하지 않는다.
- **유지할 결과/한계:** 단독 승인96건의79 enqueue/dequeue·17 fast path는 실제 task/thread/스택으로 연결됐다. enqueue 표식은 원자적 삽입 전이다. 기본 동시는 trace 시작이 load 종료보다 늦어 대상 표식0이며90개 유실 경고 집계도 있다. 복합 Thread State Trace는 저장 실패·21시험29 issues로 근거에서 제외했다. 과거250.149292ms·비겹침 공백·state4/빈 표본은 미해결이다. 직전 제품/시험 영구변경0·임시계측 제거·최종관련64 PASS·3.381초, 마지막동시555개·550 PASS/2 SKIP·별도snapshot/FD/projection3시험6 issues·73.470초다.
- **보호/전환:** 현재 파일로 새 보호 사본을 만들고 과거 임시판을 덮어쓰지 않는다. 제품 Testing import 없이 시험 전용 callback 경계를 유지한다. pinned `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`·live OFF·승인된 sandbox 밖 합성 검증, 원본250ms·32승인/userInitiated·1/4/8×32KiB×16·queued/progressing/전체byte·단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·backup/권한·동기removexattr·소유자식/FD 방어·기존 미커밋/timeout을 보존한다. 실제CLI/auth/모델·개인자료/DB·USB/G6·OS/계정·외부서비스/비용·배포·Git게시·비밀값 보류를 유지한다. 정확한 컨텍스트 비율은 조회하지 못했으나 여러 조사/계측/복원 단계가 누적돼 사전 승인된 새 local/xhigh 채팅으로 인계한다. 원 채팅은 생성 뒤 편집을 멈춘다.

### p99 후속 — runtime 큐 경계 확인과 수집 준비 미해결 (2026-11-02)

- **확인:** [새 관측 정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--기본-actor-runtime-표식과-수집-준비-경계). 기본 actor를 유지한 단독 관측에서 승인 96건을 task ID로 연결했다. 79건은 runtime enqueue/dequeue, 17건은 같은 thread의 tryLock/state2/switch 스택으로 fast path를 확인했다. enqueue 표식은 원자적 큐 삽입 전이며, 두 표식 차이를 순수 큐 체류/CPU 대기 전체로 해석하지 않는다.
- **한계:** 기본 동시에서는 수집 준비가 load 종료보다 늦어 대상 표식이 0개다. trace 저장 성공과 다른 runtime 행 16,340개를 승인 관측 성공으로 세지 않는다. 복합 Thread State Trace는 저장 실패·21시험 29 issues라 근거에서 제외했다. 과거 250.149292ms·진입 공백과 state4/빈 표본은 미해결이다. 다음은 실제 SwiftPM helper의 전체 시험 시작 전 수집 준비 경계부터이며, load만 늦추거나 준비 없는 전체 반복을 재현으로 부르지 않는다.
- **검증/보호:** 최종 제품·시험 영구 변경 0, 임시 계측 제거·402개/status 동일, 관련 64 PASS·3.381초다. 마지막 기본 동시는 555개·550 PASS/실제CLI 2 SKIP·snapshot/FD/projection 3시험 6 issues·73.470초·p99 56.860/51.220/73.066ms다. 단독 1 PASS·3.607초는 수단 검증이다. 이번 차이는 문서 4개이며 새 기준은 `/tmp/ploc-p99-enqueue-20261102/final-{hashes.json,status.txt}`다. pinned wrapper/live OFF·단일 agent/같은 checkout·동기 removexattr/원본 계약·미커밋/보류를 유지한다. 아래 인계는 이번 착수 전 기록이다.

### 새 채팅 인계 — actor 실행 큐 경계와 누락 표본 후속 (2026-11-02)

- **새 요청/승인:** 사용자가 “남은 작업 이어서 해줘”라고 요청했다. runtime enqueue부터 actor 실행까지 식별 가능한 관측 경계와 누락된 진입 공백 표본 확보 방법을 조사하고, 근거 있는 작은 관측 하나→필요한 최소 수정→회귀/기본 동시 검증을 이어간다. 추가 승인 대기·새 worktree·병렬 agent 없이 같은 checkout에서 진행한다.
- **직접 확인:** 직전 `/tmp/ploc-p99-state-20261102-final-{hashes.json,status.txt}`402개와 Git 상태가 현재에 모두 일치했다. 이번 새 요청 뒤 fresh 시험/계측/제품·시험 수정은 아직 없다. 인계 맥락3개만 갱신하며 새 보호기준은 `/tmp/ploc-p99-enqueue-20261102-handoff-{hashes.json,status.txt}`다.
- **첫 자료:** [승인/스레드 관측 정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--승인-구간과-같은-스레드의-상태-연결), `/tmp/ploc-p99-state-20261102-full-{events,summary,linked}.json`, `P99StateProbe.swift`, `analyze.py`. 승인 본문76.651ms/CPU4.578ms·state1 6개, commit27.019ms/CPU0.262ms·state1 3개는 이번 관측의 CPU 배정 지연 기여 근거다. 두 표본 사이 전체를 scheduler 대기로 환산하지 않는다. state4/빈 표본도 있다.
- **핵심 미확정:** 출력 본문 비겹침 최대 공백11.657ms에는 sampler 자체 표본이 없다. Dispatch timer 목표2ms 대비 실제 간격 최대79.053ms, 표식 기록 지연 최대3.331ms다. `before-await`는 runtime enqueue 표식이 아니며, 나중에 진입한 thread가 공백 동안 승인 task를 배정받았다는 근거도 없다. 실제 기본 actor 경로를 유지할 수 있는 관측 수단을 Swift runtime/SDK·공식 소스에서 먼저 확인한다. 사용자 정의 executor·전용 host를 도입해 관측 대상 자체를 바꾸거나 같은 timer/전체PASS를 반복하지 않는다. 수집기 자체 scheduling·clock/lock/커널 조회 영향과 표본 한계를 기록한다.
- **보존/검증 이력:** 과거250.149292ms는 미해결이다. 직전 제품/시험 영구변경0·임시계측제거·402개동일·최종관련64PASS·3.384초다. 기본동시555개·551PASS/2SKIP·별도부분stdin/FD2시험2issues·68.277초, p9976.662/71.064/35.402ms다. 다른 실패와 합치거나 과거 원인 해결로 닫지 않는다. 현재 파일로 새 보호 사본을 만든 뒤 최소 계측을 준비하며 과거 임시판으로 덮어쓰지 않는다. 제품 Testing import 없이 시험 전용 callback 경계를 유지한다.
- **실행/전환:** pinned `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`, live OFF, 이미 승인된 sandbox 밖 합성 검증이다. 원본250ms·32승인/userInitiated·1/4/8×32KiB×16·queued/progressing/전체byte·단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·backup/권한·동기removexattr 시험·소유자식/FD 방어·기존미커밋을 보존한다. 실제CLI/auth/모델·개인자료/DB·USB/G6·OS/계정·서비스/비용·배포·Git게시·비밀값 보류다. 정확한 컨텍스트 비율은 조회하지 못했으나 이전 계측/분석/검증이 누적돼 새 local/xhigh 채팅으로 전환한다. 원 채팅은 생성 뒤 편집을 멈추며 전체이력 fork는 하지 않는다.

### p99 후속 — 승인 구간과 스레드 상태 관측 완료 (2026-11-02)

- **현재:** [새 관측 정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--승인-구간과-같은-스레드의-상태-연결). 승인 본문76.651ms/CPU4.578ms의 같은 스레드에서state1 6개, 그중commit27.019ms/CPU0.262ms에서state1 3개를 연결했다. 실행 가능 스레드의 CPU 배정 지연 기여 근거이며 wall−CPU 전체/과거250.149292ms 원인 확정은 아니다. actor 진입의 출력 비겹침 최대11.657ms에는 수집 표본이 없어 미확정이다.
- **검증:** 계측 점검3 PASS·1.492초, 기본동시555개·551PASS/2SKIP·별도부분stdin/FD2시험2issues·68.277초·exit1, p9976.662/71.064/35.402ms다. 임시계측 제거/재빌드 후 관련64 PASS·3.384초·exit0이며 기존 실패를 해결로 닫지 않는다. 첫 Swift6 C 전역 import 빌드 오류는 시험 전 실패로 분리했고 보정 계측/최종 helper의 Testing 의존성은 없다.
- **변경/보호:** 제품/시험 영구변경0·문서4개갱신. 착수/복원/최종검증 뒤402개/status 동일 확인, 새 기준 `/tmp/ploc-p99-state-20261102-final-{hashes.json,status.txt}`다. 동기removexattr·원본250ms/작업량·내구성/보호/FD·기존미커밋/보류를 유지한다.
- **남은 경계:** `before-await`는runtime enqueue가 아니고 진입 전 worker에 task 배정 여부를 모른다. timer 실제 간격최대79.053ms/표식기록지연최대3.331ms와 관측 교란을 정본에 기록했다. 다음은 enqueue/actor 실행 전환과 공백 표본 확보 방법의 검토부터이며, 같은 계측 반복·추측 최적화·host격리·기준/timeout 완화는 하지 않는다. pinned wrapper/live OFF·같은checkout/단일agent 및 실제CLI/개인/USB/OS/서비스/비용/Git 보류 유지. 아래 인계는 이번 착수 전 이력이다.

### 새 채팅 인계 — 승인 진입·저장 지연과 스레드 상태 연결 (2026-11-02)

- **새 요청:** 사용자가 “좋아 다음 작업 해줘”로 후속 실행을 승인했다. 승인 자체의 actor 진입 공백/본문 지연과 같은 순간의 executor/thread 상태를 연결하는 가설 하나의 작은 관측부터 진행한다. 근거가 있으면 최소 수정→회귀/기본 동시 검증까지 이어가며 추가 승인 대기로 멈추지 않는다.
- **직접 확인:** `/tmp/ploc-p99-return-20261102-final-{hashes.json,status.txt}`402개/status가 현재와 전부 일치했다. 이 새 요청의 fresh시험/계측/제품·시험 수정은 아직 없다. 이번 인계는 맥락3개만 갱신하며 새 기준은 `/tmp/ploc-p99-state-20261102-handoff-{hashes.json,status.txt}`다.
- **첫 자료:** [직전 관측 정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--git-정리와-호출-재개-구간-분해), `/tmp/ploc-p99-return-20261102-scoped-{events,summary}.json`. 생산자1 최대104.4225ms에서 actor대기48.581833ms 중 출력본문 겹침26.768208ms/승인본문55.849917ms를 관측했다. 차이21.813625ms 전체를 scheduler로 단정하지 않는다. Git 긴 후반 구간은 자식 처리 함수 반환 뒤에 집중됐지만 최종 task 완료 처리/호출 재개 대기의 비율은 미확정이다.
- **보존할 상태:** 과거250.149292ms는 미해결이다. 직전 영구제품/시험변경0·계측제거/402개동일·최종관련64PASS·3.483초다. 기본동시 두 관측은 각555개·551PASS/2SKIP·별도2시험실패(2/7issues)였고 자세한 근거는 정본에 있다. 새 비초과PASS/이미 반환한 Git 수/testStarted/준비 큐 대기로 과거 원인을 확정·배제하지 않는다. 전체PASS 반복·추측 최적화·기준/timeout 완화는 하지 않는다.
- **실행/전환:** pinned `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`, live OFF, 승인된 sandbox 밖 합성 관측이다. 원본250ms·32승인/userInitiated·1/4/8×32KiB×16·실제queued/progressing/전체byte·단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·backup/권한·동기removexattr 시험·소유자식/FD 방어·모든 미커밋을 유지한다. 실제CLI/auth/모델·개인자료/DB·USB/G6·OS/계정·서비스/비용·배포·Git게시·비밀값 보류다. 정확한 컨텍스트 비율은 조회하지 못했으나 여러 계측/대조/검증 단계가 누적돼 같은 checkout 새 local/xhigh 채팅으로 전환한다. 원 채팅은 생성 뒤 편집을 멈추고 전체이력fork/새worktree/병렬agent는 사용하지 않는다.

### p99 후속 — Git 정리와 호출 재개 구간 분해 (2026-11-02)

- **현재:** 과거250.149292ms 원인은 미해결이다. [새 관측 정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--git-정리와-호출-재개-구간-분해)에서 긴 Git 후반 구간이 자식 처리 함수 반환 뒤에 집중됨을 확인했다. 결과 처리/FD close의 실행 부하로 세지 않는다. 최종 task 완료 처리와 호출 재개 대기는 아직 합쳐져 있어 전부 순수 scheduler 대기라고 단정하지 않는다.
- **실제 관측:** 함수 경계 대조의 완료 Git407/278건에서 함수 반환→호출 재개 중앙값43.373/11.187ms, 자식 처리 본문 마지막 defer→함수 반환 최대0.006/0.043ms다. 승인 p99104.423/60.012/48.746ms·생산자1 actor대기48.582ms 중 출력본문 겹침26.768ms/승인본문55.850ms다. 새 비초과 관측을 과거 실패 원인 해결/후보 배제로 쓰지 않는다.
- **검증:** 계측 점검3PASS를 각 대조 앞에 수행했다. 첫 기본동시555개·551PASS/2SKIP·terminal2시험2issues·68.384초, 함수경계 기본동시555개·551PASS/2SKIP·부분stdin/병렬projection2시험7issues·68.081초다. 두 실행은 새 경계 검증이며 전체 안정성PASS가 아니다. 계측 제거 뒤 재빌드한 관련64개(기존62+Git대표2)는PASS·3.483초·exit0다.
- **변경/보호:** 제품/시험 영구변경0, 문서4개만 갱신했다. 착수/계측제거 뒤402개 해시/status가 동일했다. 최신 기준 `/tmp/ploc-p99-return-20261102-final-{hashes.json,status.txt}`를 다음 착수 때 직접 대조한다. 임시 사본으로 현재 파일을 무조건 덮어쓰지 않는다. 동기removexattr 시험·모든 기존 미커밋·원본250ms/작업량·내구성/보호/FD 경계는 유지했다.
- **다음 질문:** 승인 자체의 actor 진입 공백/본문 지연과 같은 순간의 executor/thread 상태를 연결할 관측이다. 이미 반환한 Git 호출 수·testStarted·준비 큐 대기를 CPU 부하로 세거나 전체PASS 반복/추측 최적화로 닫지 않는다. pinned wrapper·live OFF·단일agent/같은checkout, 실제CLI/개인/USB/OS/외부서비스/비용/배포/Git게시/비밀값 보류를 유지한다. 아래는 이전 인계/관측 이력이다.

### 새 채팅 인계 — p99 실제 단계 연결 후 Git 종료·재개 경계 (2026-11-02)

- **현재/승인 유지:** 남은 250.149292ms 초과는 미해결이다. 실제 단계 연결 → 가설 검증 → 근거가 있을 때만 최소 수정 → 회귀/기본 동시 검증을 계속한다. 추가 승인 대기 없이 단일 agent/같은 checkout으로 이어간다. 이번 제품/시험 영구 변경은 0이며, 계측 제거 뒤 착수 402개 해시/status 전부 일치를 확인했다.
- **새 근거:** [상세 정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--실제-git저장-단계-연결). 승인 96건을 연결했으나 p99 67.106/55.064/30.892ms로 초과는 비재현이다. 생산자 1 최대는 actor 대기 0.015ms/본문 67.101ms, 생산자 8 최대는 대기 22.791ms 중 출력 본문과 20.785ms가 겹쳤다. Git spawn/자식 종료 관측/호출 반환, fixture 큐, journal 저장을 나눴다. 새 관측에서 큐를 기다린 39/39/37개를 과거 실패 후보에서 배제하지 않는다.
- **다음 작은 질문:** Git 자식 종료 관측 뒤 결과 처리/FD cleanup/worker 반환/호출 task 재개가 한 구간이다. `/tmp/ploc-p99-stages2-20261102-linked-stages.json`, `summary.json`, `events.json`과 호출 코드를 먼저 읽고 실제 부하와 재개 대기를 나눌 가설 하나의 작은 대조를 설계한다. testStarted/자식 대기 전체를 CPU 부하로 세거나 전체 PASS·고정 8 journal 반복/추측 최적화로 닫지 않는다. 기록된 구간은 계측/스케줄링도 포함하며 과거 250ms 순간의 근거가 아니다.
- **검증:** 첫 계측은 제품 모듈의 Testing import로 helper exit -6을 유발해 무효 분리했다. test-only ID callback으로 보정하고 service/parent/app의 Testing 의존성 없음과 대상 3 PASS를 확인했다. 보정 기본 동시 555개·552 PASS/실제 CLI 2 SKIP·기존 부분 stdin 1 issue·70.787초·exit1이다. 계측 제거 후 재빌드한 최종 관련 62개는 PASS·3.553초·exit0이며 파일 보호 2개를 포함한다. 전체 동시 안정성/p99 해결 완료는 아니다.
- **새 착수 보호:** `/tmp/ploc-p99-stages2-20261102-final-hashes.json` 402개와 같은 접두사의 `final-status.txt`를 직접 대조한다. 검증 문서 1개/맥락 3개만 변경했다. `instrument.py`는 첫 잘못된 Testing import 버전이므로 그대로 재실행하지 않고, 과거 사본으로 현재 파일을 덮어쓰지 않는다. 최신 동기 removexattr 시험/모든 기존 미커밋을 보존한다.
- **실행/경계:** pinned `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`, live opt-in OFF, 승인된 sandbox 밖 합성 검증이다. 원본 250ms·32승인·생산자1/4/8×32KiB×16·queued/progressing/전체byte·단일 INSERT·WAL/FULL/fullfsync·receipt·DB identity·backup/권한·소유 자식/FD 방어를 보존한다. ctime·부분stdin/FD/병렬projection·비교 대기는 별도다. 실제 CLI/auth/모델·개인자료/DB·USB/G6·계정/OS·서비스/비용·배포·commit/push/PR·비밀값 보류를 유지한다.
- **전환:** 정확한 컨텍스트 비율은 조회하지 못했지만 여러 단계가 누적돼 새 local/xhigh 채팅에 인계하며, 생성 뒤 원 채팅은 편집을 멈춘다. 아래는 이전 이력이다.

### 새 채팅 인계 — 남은 p99의 실제 실행 단계 조사 재개 (2026-11-02)

- **새 요청/승인:** 사용자가 다음 작업인 승인 저장 p99 초과 조사 착수를 승인했고, 컨텍스트가 차면 새 채팅에서 이어가라고 요청했다. 실패 구간의 실제 Git·출력·저장 작업 연결 → 가설 하나의 작은 관측 → 근거가 확인되면 최소 수정 → 회귀/기본 동시 검증 순서다. 단순 전체 PASS 수집·추측 최적화·기준/timeout 완화로 닫지 않는다.
- **착수/전환:** `/tmp/ploc-backup-protection-20261102-final-hashes.json`402개와 `final-status.txt`가 현재 checkout에 전부 일치함을 새 요청 뒤 확인했다. 이번 요청의 fresh 시험/계측/제품·시험 수정은 아직 없다. 이 채팅에 여러 진단 단계가 누적돼 같은 checkout 새 local/xhigh 채팅으로 넘기며, 생성 뒤 원 채팅은 편집을 멈춘다. 정확한 컨텍스트 비율은 조회하지 못했다. 전체 이력 fork·새 worktree·병렬agent 없이 진행한다.
- **첫 자료:** [p99 직전 정본](../m7-a3-output-validation.md#2026-11-01-남은-p99--실제-초과-로그의-후보-집합과-시각-관측)과 `/tmp/ploc-p99-recurrence-parallel.log`의250.149292ms 사건. 출력상 후보123개는 `/tmp/ploc-p99-concurrency-old-candidates.json`, 이후 비초과 관측의 후보/연결은 `followup-candidates.json`·`summary.json`(동일 접두사)이다. 과거 최대 승인번호/정확한 시각은 없어 로그만으로 복원할 수 없다. 새 관측에서 준비 큐 대기였던37개를 과거 실패에서 배제하거나 남은75개를 실행 부하로 확정하지 않는다. 다음은 후보의 실제 실행 단계를 연결하는 관측 설계다.
- **직전 완료/보존:** 백업 제외 복구 시험의 false setter를 동기 `removexattr` 손상 주입으로만 바꿨다. 제품 변경0, 최종 관련62 PASS·3.539초, 단독2/독립32사례 PASS·복구 생략 음성 대조8 issues다. 같은 journal 반복의 손상 전제 실패와 ctime는 별도다. [상세 근거](../m7-a3-output-validation.md#2026-11-02-백업-제외-복구-시험--지연된-속성-해제와-동기-손상-주입)·QUALITY-042를 보존하며 p99 원인으로 합치지 않는다.
- **검증/경계:** pinned `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`, live opt-in OFF, 이미 승인된 sandbox 밖 합성 실행을 따른다. 원본250ms·32건·생산자1/4/8×32KiB×16·실제 queued/progressing/전체byte·단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·backup/권한·소유 자식/FD 방어와 모든 미커밋을 보존한다. 부분stdin/FD/병렬projection·비교 상태 대기는 별도다. 실제CLI/auth/모델·개인자료/DB·USB/G6·OS/계정·외부서비스/비용·배포·commit/push/PR·비밀값 재조회/재출력 보류를 유지한다.
- **새 보호기준:** 이번에는 맥락3개만 갱신한다. 다음 채팅은 `/tmp/ploc-p99-stages-20261102-handoff-hashes.json`402개와 같은 접두사의 `handoff-status.txt`를 직접 대조한 뒤 이어간다. 이전 임시 계측 생성기를 그대로 재실행하거나 이전 착수 사본으로 현재 파일을 덮어쓰지 않는다. 아래는 완료/과거 이력이다.

### 백업 제외 복구 시험 — 손상 주입 경합 수정·회귀 완료 (2026-11-02)

- **원인/수정:** 합성 시각 계측에서 제품의 true 복구와 commit 직후 xattr 존재를 확인한 뒤0.298958ms 후 속성이 사라졌다. API 단독/getxattr 관측에서도 setter 반환 뒤 실제 재변경을 확인했다. 시험의 false setter를 동기 `removexattr` 손상 주입으로만 바꾸고 원래 false/true·권한·저장 검사를 보존했다. 제품 `RuntimeJournal`·별도 ctime 시험은 착수와 동일하다. [상세 근거/한계](../m7-a3-output-validation.md#2026-11-02-백업-제외-복구-시험--지연된-속성-해제와-동기-손상-주입)·QUALITY-042를 따른다.
- **검증:** 원래 주입의128회 진단15 issues→시각 계측 첫 반복1 issue. 최소 수정 단독2 PASS·독립32사례 PASS, 복구 호출 생략 음성 대조는 제외4/권한3/저장1 모두 실패했다. 최종 관련62 PASS·3.539초·exit0. 같은 journal 재사용 진단은 이전 true 재반영으로 손상 전제에서 실패해 PASS로 세지 않는다. 전체 동시/release/모바일 등은 이번 시험 전용 변경에서 재실행하지 않았다.
- **남은 경계:** p99 250.149292ms와 ctime·부분stdin/FD/병렬projection·비교대기는 별도 미해결이다. 기존402개 기준에서 시험1개+상세 문서1개+맥락3개만 변경하며 기존 미커밋/보호/보류를 유지한다. 아래 인계는 착수 전 이력이다.

### 새 채팅 인계 — 백업 제외 속성 복구 실패의 독립 조사 (2026-11-02)

- **새 요청/승인:** 사용자는 단독 재현된 백업 제외 속성 복구 실패부터 별도로 원인 조사하고, 근거가 확인되면 최소 수정과 회귀 검증까지 진행하라고 요청했다. p99는 미해결로 유지하고 기존 변경을 보존한다. 새 승인 대기를 만들지 않는다. 조사 → 근거 있는 최소 수정 → 회귀 검증 → 정리 순서다.
- **착수 상태:** 이전 `/tmp/ploc-p99-concurrency-20261101-final-hashes.json` 402개와 `final-status.txt`가 현재 checkout과 전부 일치함을 새 요청 뒤 직접 확인했다. 아직 새 fresh 시험·계측·제품/시험 수정은 없다. 앞선 조사가 누적된 작업 경계이므로 같은 checkout 새 local/xhigh 채팅으로 전환하고 생성 뒤 원 채팅은 편집을 멈춘다. 정확한 컨텍스트 비율은 조회하지 못했다.
- **첫 근거:** [직전 관측 정본](../m7-a3-output-validation.md#2026-11-01-남은-p99--실제-초과-로그의-후보-집합과-시각-관측)의 ‘복원·검증과 분리한 새 실패’. `/tmp/ploc-p99-concurrency-final-related.log`: 62개 중 파일 보호 복구1실패/3 issues·3.225초. `/tmp/ploc-p99-concurrency-protection-check.log`: 단독2개 중 동일복구1실패/4 issues·0.055초. 실패는 `RuntimeFileProtectionTests.changedFileProtectionIsRecheckedAndRestoredBeforeCommit` 60행의 `isExcludedFromBackup == true` 기대이며, 출력에 각 경로가 없어 디렉터리/DB/WAL/SHM 중 실패 경로는 아직 미확정이다.
- **조사 출발점:** `tests/PlocRuntimeTests/RuntimeFileProtectionTests.swift`와 `Sources/PlocRuntime/RuntimeJournal.swift`의 `transaction`/`protectFiles`를 직접 확인한다. 시험은 네 경로의 제외 속성을 false로 바꾸고 파일 권한을0400으로 만든 뒤 다음 출력 commit의 true/0600 복구를 검사한다. 제품은 매 transaction 전/후에 identity·실제 권한·URL resource cache 제거 후 제외 속성을 검사/복구한다. 특정 cache·속성 API 또는 실제 디스크 상태 문제라고 아직 확정하지 말고, 합성 경로별 관측과 필요시 공식 문서로 원인을 구분한다. 별도 ctime 실패도 같은 원인으로 합치지 않는다.
- **검증/보존:** pinned `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`, live opt-in OFF, 이미 승인된 sandbox 밖 합성 검증을 사용한다. 이전 단독 명령은 `test --skip-build --filter RuntimeFileProtectionTests`이며 변경 후에는 빌드를 생략하지 않는다. 기존 단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·소유 자식/FD·백업제외/권한 방어를 유지한다. p99 계약과 과거250.149292ms 미해결, 부분stdin/FD/병렬projection·비교대기는 별도다. 근거 없는 timeout/기준 완화·sleep·보호 검사 제거·host격리·전체직렬화 금지다.
- **전환 보호기준/경계:** 이번에는 맥락3개만 갱신한다. 다음 착수 기준은 `/tmp/ploc-backup-protection-20261102-handoff-hashes.json` 402개와 같은 접두사의 `handoff-status.txt`다. 단일 agent·같은 checkout·새 worktree/전체이력fork/병렬agent0. 실제CLI/auth/모델·개인자료/DB·USB/G6·계정/OS·외부서비스/비용·배포·commit/push/PR·비밀값 재조회/재출력 보류를 유지한다. 아래는 이전 p99 조사 이력이다.


### 남은 p99 — 기존 실패 후보·시각 관측, 별도 보호 회귀 실패 (2026-11-01)

- **현재:** [실제 초과 후보·시각 관측](../m7-a3-output-validation.md#2026-11-01-남은-p99--실제-초과-로그의-후보-집합과-시각-관측)을 마쳤지만250.149292ms 원인/해법은 미해결이다. 추가 제품/시험 변경0이며 임시2파일 계측을 제거하고 착수402개 byte 동일을 확인했다. 기존 변경과 모든 보류를 보존했다. 아래 인계/다음 작업은 이전 이력이다.
- **근거/한계:** 과거890→918행의 출력상 후보123개(대상 포함)를 집계했다. 정확한 승인번호/시각이 없고 stream 버퍼링·시험 내 대기가 있어 배타 후보로 볼 수 없다. 같은 기본 임시 경로의 새 관측에서 승인96개를 연결했으나 p9989.112/56.262/46.385ms로초과는 미재현이다. 생산자8 최대에 과거 후보112개 수명이 겹쳤고37개는 fixture 준비 큐 대기였다. 남은75개도 실행 부하 확정이 아니며 과거 실패에서37개를 배제하지 않는다.
- **실제 검증:** 계측 기본 동시555개·551PASS/실제CLI2SKIP·파일보호ctime/전역FD2 issues·79.291초·exit1. 복원·재빌드 뒤 관련62개·61PASS/파일보호복구1실패3 issues·3.225초·exit1. 별도 보호2개도1PASS/동일복구1실패4 issues·0.055초·exit1이다. 현재 회귀PASS가 아니다. 추가 무계측 전체/release/Python/모바일/UI는 실행하지 않았다.
- **다음:** p99는 후보의 실제 Git/출력/저장 구간을 더 연결해야 하며 무가설 전체PASS/고정부하 반복·추측 수정은 하지 않는다. 새 `changedFileProtectionIsRecheckedAndRestoredBeforeCommit`의 백업 제외 속성 실패는 독립 재현 사건으로 유지하고 이번에는 수정하지 않았다. ctime·부분stdin/FD/병렬projection·비교대기도 분리한다. 자료는 `/tmp/ploc-p99-concurrency-{old-candidates,followup-candidates,summary}.json`과 정본의 로그 목록이다.


### 새 채팅 인계 — 실제 p99 초과의 동시 시험 집합·구간 조사 (2026-11-01)

- **새 요청:** 사용자는 실제 p99 초과 당시의 동시 시험 집합/구간부터 좁혀 조사하고, 근거가 확인되면 최소 수정과 회귀·기본 동시 검증까지 진행하라고 요청했다. 다른 실패는 분리하고 기존 변경을 보존하며 컨텍스트가 길면 새 채팅으로 인계한다. 앞선 조사·대조·검증이 누적된 작업 경계라 같은 checkout의 새 local/xhigh 채팅으로 넘긴다. 정확한 컨텍스트 비율은 조회하지 못했다. 생성 뒤 이 채팅은 편집을 멈춘다.
- **첫 근거/조사:** `/tmp/ploc-p99-recurrence-parallel.log:941`의 생산자8 p99250.149292ms·942행 기대실패·1398행555개/85.632초/10 issues부터 당시 load시험 시작/생산자 단계/동시 시험 start·finish를 대조한다. 앞선 파일보호 수정 전 사건은 `/tmp/ploc-launcher-ready-parallel.log:825`의 생산자1 p99276.333334ms·826행 실패·1364행553개/97.689초/2 issues이며 서로 다른 코드 상태를 같은 사건으로 합치지 않는다. 출력 순서·시험 총 소요시간만으로 승인1건의 정확한 시간 구간이나 경쟁 원인을 확정하지 않는다. 기존 로그에서 확인 가능한 후보 범위와 누락 정보를 먼저 구분하고, 필요한 최소 관측을 설계한다. **새 요청 뒤 fresh실행/새 계측/원인/수정은 아직 없다.**
- **직전 실제 상태:** [생산자 단계 정렬 대조 정본](../m7-a3-output-validation.md#2026-11-01-남은-p99--생산자-단계-정렬-대조)은6단계가 실제 겹쳤지만 고정8journal 부하에서 같은 프로세스 쪽의 일관된 악화가 없었다. 전체555개 부하/원본 임시 경로·환경의 재현이 아니며250ms 원인은 미해결이다. 추가 제품/시험 변경0·임시시험 제거. 관련62PASS·3.421초; 최종 무계측555개·550PASS/실제CLI2SKIP·별도3시험6 issues·79.163초·p9978.867458/37.303125/50.970459ms다. PASS를 추가 수집하거나 고정 부하만 키우지 않는다.
- **보호/검증:** `/tmp/ploc-p99-aligned-20261101-final-hashes.json`402개와 `final-status.txt` 전부 일치를 새 요청 뒤 직접 확인했다. 이번 인계는 맥락3개만 변경하며 제품/시험은 보존한다. 다음 착수 기준은 `/tmp/ploc-p99-concurrency-20261101-handoff-hashes.json`402개와 같은 접두사의 `handoff-status.txt`다. 검증은 pinned `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`·live opt-in OFF·승인된 sandbox 밖 합성 실행을 따른다.
- **변경 경계:** 원본 승인32/userInitiated·생산자1/4/8×32KiB×16·첫commit 뒤 실제 queued/progressing 겹침·250ms/8MiB/전체byte·단일INSERT/내구성/receipt/DB identity·소유자식/FD를 보존한다. 근거 없는 host격리·기준/timeout 완화·sleep/throttle·전체직렬화·추가최적화는 하지 않는다. 부분stdin/FD/병렬projection·비교 상태 대기 등은 별도 미해결이다. 새 worktree/전체이력fork/병렬agent0, 실제CLI/auth/모델·개인자료/DB·USB/G6·계정/OS·외부서비스/비용·배포·commit/push/PR·비밀값 재조회/재출력 보류를 유지한다.

### 남은 p99 — 생산자 단계 정렬 대조 후 미해결 (2026-11-01)

- **현재:** 인계 보호402개와 status 전부 일치를 확인하고, 앞선 생산자 단계 불일치를 고정 부하의 동시 runner 대조로 보완했다. 제품/시험 영구 변경0이며 기존 파일 보호 최소 수정·모든 미커밋을 보존했다. [상세 정본](../m7-a3-output-validation.md#2026-11-01-남은-p99--생산자-단계-정렬-대조)을 따른다. 과거 무계측250.149292ms 초과의 원인·해법은 미해결이다.
- **근거/한계:** 양쪽 모두 원본 승인32/userInitiated·생산자1/4/8 조건을 유지하고, 한쪽의 독립 journal8개 고정 추가 부하를 두 회차에서 서로 바꿨다. 6단계의 실제 승인/출력이 겹쳤으며 시작 시차≤0.032ms다. p9910.884~34.887ms, 부하와 같은 프로세스인 쪽이 일관되게 느리지는 않았다. 전체555개 부하·기본 임시 경로/환경을 그대로 재현한 것은 아니므로 프로세스 내부 경쟁을 배제하거나 host격리를 해법으로 채택할 근거는 아니다.
- **최신 실제 검증:** 임시 진단시험 제거 뒤 보호402개 전부 byte 동일을 재확인했다. 관련62 PASS·3.421초·exit0. 최종 무계측 기본 동시555개·550 PASS/실제CLI2 SKIP·별도3시험6 issues·79.163초·exit1이며 p9978.867458/37.303125/50.970459ms는PASS다. 부분stdin대기1·전역FD1·병렬projection4 issues를 별도 유지하고 비교 상태 대기도 닫지 않는다. 로그는 `/tmp/ploc-p99-aligned-final-{related,parallel}.log`다.
- **다음:** 같은 작은 부하/전체 PASS를 반복하거나 최적화를 추가하지 않는다. 실제 초과가 있던 기본 동시 실행의 동시 시험 집합/구간을 좁힐 관측 설계부터 필요하다. 원본 경로/환경까지 맞춘 후보 부하를 단계 정렬 대조에 넣어야 현재 근거와 실제 실패를 연결할 수 있다. 새 원인 근거 전에는 제품 수정하지 않으며 원본250ms/8MiB/전체byte·실제겹침·내구성/receipt/DB identity·소유자식/FD를 보존한다.
- **보존/경계:** 같은 checkout·단일 agent, 새 worktree/전체이력fork/병렬agent0이다. 실제CLI/auth/모델·개인자료/DB·USB/G6·계정/OS·외부서비스/비용·배포·commit/push/PR·비밀값 재조회/재출력 보류를 유지한다. 제품변경0이므로 release/Python/모바일/수동UI 재실행0이다. 아래 인계는 앞선 조사 이력이다.
- **최종 보호:** 착수402개 중 문서4개만 변경·398개 동일·삭제0, git status 경로/상태 목록도 동일하다. ctx 문법/status·diff 공백·문서 로컬 링크 경로384개 검사가 통과했다. coordinator의 두 소유 runner는 수거/잔존0을 확인했다. 보호 기준은 `/tmp/ploc-p99-aligned-20261101-final-hashes.json`402개와 같은 접두사의 `final-status.txt`다.

### 새 채팅 인계 — 남은 p99의 스레드 상태 대조 후 미해결 (2026-11-01)

- **현재 상태:** 사용자 요청의 p99 조사·최소 수정·회귀/기본 동시 검증을 이어 진행했다. 착수 기준 `/tmp/ploc-p99-protection-20261101-handoff-hashes.json`402개 전부 일치를 확인했다. 이번에는 추가 제품 수정 근거를 얻지 못해 **영구 제품/시험 변경0**, 이전 파일 보호 수정·모든 미커밋을 보존했다. 과거 무계측250.149292ms 초과는 미해결이다. [이번 상세 정본](../m7-a3-output-validation.md#2026-11-01-남은-p99--스택동시-프로세스스레드-상태-대조)을 먼저 읽고 아래 과거 인계는 이력으로 구분한다.
- **새 근거/한계:** 소유 runner의 스택 표본은 출력 인코딩/속성 조회/SQLite 동기화를 보였지만 승인 본문 심볼을 잡지 못해 잠금 배제 근거가 아니다. 같은 머신의 별도 runner도 단독 약11ms→동시120.932ms 지연이 있었다. 전체 쪽 최대161.224ms와 측정0.942초가 겹치지만 생산자 단계가 달라 격리 효과의 정량 비교는 아니다. 임시 thread 상태 조회에서는 encode50.753ms/CPU1.991ms의4표본·속성조회34.215ms/CPU0.235ms의3표본이 모두RUNNING(run queue 포함)이었다. SQL24.085ms 구간에는UNINTERRUPTIBLE1표본도 있었다. **일부 구간의 스케줄링 지연 기여는 관측했지만,250ms 초과의 원인·비율·해법은 확정하지 않았다.** 빈 표본/간격/계측 영향도 정본에 기록했다.
- **최신 실제 검증:** 계측을 전부 제거하고 제품/원본 load시험을 착수와 byte 동일하게 복원했다. 관련62 PASS·3.355초·exit0. 최종 무계측 기본 동시555개·552 PASS/실제CLI2 SKIP·부분stdin대기1실패·79.361초·exit1이며 p99는105.767917/64.574584/92.154083ms로PASS다. 전체PASS나 간헐p99해결로 표현하지 않는다. 비교 상태 대기·FD·병렬projection·부분stdin 등은 별도 미해결이다. 제품변경0이므로 이번 release/Python/모바일/수동UI 재실행0이다.
- **다음:** 무가설 전체 반복·새 최적화 추가·host격리 재도입 대신 정본의 대조 한계를 보완할 **생산자 단계가 실제 겹치는 작은 대조 하나**부터 설계한다. 동일 프로세스 경쟁과 공통 시스템 부하를 구분하되 원본 측정 구간/작업량/250ms/8MiB·실제겹침을 완화하지 않는다. 새 원인 근거 전에는 제품 수정하지 않는다. 단일INSERT·제어우선순위·WAL/FULL/fullfsync/receipt·DB identity·소유자식/FD 방어를 모두 보존한다.
- **재현 자료:** `/tmp/ploc-p99-scheduler-final-{related,parallel}.log`가 무계측 최종이다. 스택/동시프로세스/thread상태 로그와 임시 사본은 정본에 열거했다. 사용한 pinned wrapper는 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`다. 별도 runner 직접 실행은 Xcode `Testing.framework` 경로가 필요했고, 준비실패 실행을 성립한 대조로 집계하지 않았다.
- **전환/경계:** 여러 단계 조사·대조·검증이 누적돼 같은 checkout의 새 local/xhigh 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 못했다. 원 채팅은 생성 뒤 편집을 멈춘다. 새 worktree/전체이력fork/병렬agent0, 실제CLI/auth/모델·개인자료/DB·USB/G6·계정/OS설정·외부서비스/비용·배포·commit/push/PR·비밀값 재조회/재출력 보류를 유지한다. 최종 보호 기준은 `/tmp/ploc-p99-scheduler-20261101-handoff-hashes.json`402개다.
- **최종 보호:** 착수402개 중 문서4개만 변경·398개 동일·삭제0, git status의 경로/상태 목록은 착수와 동일하다. 제품/시험은 byte 동일·임시 계측0이다. ctx 문법/status·diff 공백·문서 로컬 링크 경로380개를 확인했고 pinned runner/launcher 잔존0이다. 같은 접두사의 `handoff-status.txt`를 다음 착수 기준으로 보관한다.

### 새 채팅 인계 — 파일 보호 쓰기 최소 수정 후 남은 p99 지연 (2026-11-01)

- **현재 상태:** 사용자의 승인 저장 p99 조사·최소 수정·회귀/기본 동시 요청을 이어 진행 중이다. `RuntimeJournal.protectFiles`의 반복 chmod/백업 제외 쓰기를 현재 값이 다를 때만 수행하도록 최소 수정했다. 매번 실제 속성 조회·DB identity 검사는 유지한다. 신규 회귀는 원본1 issue RED→관련62 PASS다. 그러나 같은 수정의 계측 없는 기본 동시에서 생산자8 **250.149292ms > 250ms**가 재현됐으므로 **간헐 초과의 원인은 미해결**이다. 이후 PASS로 이 실패를 닫지 않는다.
- **최신 실제 검증:** 계측 제거 최종 기본 동시 **555개·553 PASS/실제CLI2 SKIP·실패0·81.495초·exit0**, p99 **55.282250/98.856625/55.103084ms**·출력 겹침/신규2개 PASS다. 앞선 계측 없는 수정 뒤 실행은555개·5시험10 issues·85.632초·exit1, p9981.922/68.095/250.149ms였다. [정본 상세](../m7-a3-output-validation.md#2026-11-01-승인-저장-p99-재초과--파일-보호-쓰기-후속)에 원본 fresh/계측·수정 뒤 계측/최종을 분리해 기록했다. 최종 보호 검사와 release 결과는 아래에 기록한다.
- **관측 한계/다음:** 원본230.652ms에서 actor 대기219.449ms 동안 출력 encode/write가 실행 중이었다. CPU 계측은 승인 파일보호86.70ms/CPU0.49ms, 수정 뒤 조회54.82ms/CPU0.17ms·lstat 포함 구간53.09ms/CPU0.03ms 등 분산 지연을 보였다. **wall−CPU는 syscall/lock/OS deschedule의 구분 근거가 아니다.** 실제250.149ms 한 건은 무계측이라 내부 단계를 추정하지 않는다. 다음은 한 가설에 따른 작은 대조로 OS/프로세스내 스케줄·filesystem 경계를 나누는 것이다. 무가설 전체 재실행으로 PASS를 수집하거나 추가 최적화를 쌓지 않는다. 과거 host 격리 prototype은 우선순위/출력 시작 보정 전 실패였으며 지금 해법이라는 근거는 없다.
- **변경/보존:** 이번 영구 변경은 제품1(`RuntimeJournal`)·신규시험1(`RuntimeFileProtectionTests`)·검증문서1·맥락3개다. 원본 load 시험은 착수와 byte 동일이며 임시 계측은 전부 제거했다. 단일INSERT/cursor 상한·WAL/FULL/fullfsync/receipt·DB identity·승인32/userInitiated·생산자1/4/8×32KiB×16·실제겹침/250ms/8MiB/전체byte·소유자식/FD를 유지한다. 비교·부분stdin/FD/병렬projection 등 별도 관측 실패는 함께 수정하지 않았다.
- **로그/재현:** `/tmp/ploc-p99-recurrence-` 접두사의 `parallel.log`가 수정 뒤250.149ms RED, `final-parallel.log`가 최신 무계측 전체PASS다. 다른 로그·원본/수정/계측 참고 사본은 위 상세 문서에 있다. 실행은 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter …` 및 기본`test`, pinned cache/live opt-in OFF·승인된 합성 실행이다. 새 세션은 현재 status/보호 hash를 먼저 직접 확인한다.
- **전환/보류:** 여러 단계 조사·수정·전체 검증이 누적되어 사용자 요청대로 같은 checkout `/Users/hyun/dev/ploc-desktop`의 새 local/xhigh 채팅에 인계한다. 정확한 컨텍스트 비율은 조회하지 못했다. 원 채팅은 생성 뒤 편집을 멈추며 새 worktree/전체이력fork/병렬agent0이다. 실제CLI/auth/모델·개인자료/DB·USB/G6·계정/OS/외부서비스/비용·배포·commit/push/PR·비밀값 재조회/재출력 보류는 유지한다. 아래 인계는 이번 수정 전 이력이다.

- **release:** 기존 pinned bin/scratch의3제품·앱/helper ad-hoc 서명/strict 검증exit0이다(`/tmp/ploc-p99-recurrence-build.log`). 전체 순차/Python/모바일/수동UI는 범위상 새로 실행하지 않았다. 의존성/build/CI/public API/DB schema 변경0이다.
- **최종 보호:** 착수401개 중 의도한제품1+문서4만 변경·396개 동일·삭제0, 신규시험1개다. load 시험은 착수와 byte 동일, 임시 계측0, ctx 문법/status·diff 공백·문서 로컬 링크374개PASS, pinned runner/launcher 이름의 잔존 프로세스0이다. 새 인계 기준은 `/tmp/ploc-p99-protection-20261101-handoff-hashes.json`402개와 `/tmp/ploc-p99-protection-20261101-handoff-status.txt`다.

### 새 채팅 인계 — 승인 저장 p99 재초과 조사·최소 수정 (2026-11-01)

- **새 요청/승인:** 사용자는 남은 승인 저장 p99 초과부터 조사→최소 수정→회귀·기본 동시 검증을 요청했다. 비교 상태 대기 실패는 분리하고 기존 변경을 보존하며 컨텍스트가 길면 새 채팅으로 인계한다. 이번 채팅에 조사/수정/변이/전체 검증이 누적된 작업 경계라 같은 checkout 새 local/xhigh 채팅으로 넘긴다. 정확한 컨텍스트 비율은 조회하지 못했으며 새 채팅 생성 뒤 원 채팅은 편집을 멈춘다.
- **대상/현재 실제 근거:** `tests/PlocRuntimeTests/RuntimeOutputLoadTests.swift:7`의 `approvalCommitsStayResponsiveDuringOneFourEightProducerBursts`다. `/tmp/ploc-launcher-ready-parallel.log` 최종 기본 동시553개에서 생산자1의 p99 **276.333334ms > 250ms·59행1 issue**, 생산자4/8은188.296625/45.166042ms였다. 전체549 PASS·실제CLI2 SKIP·별도 비교1실패·97.689초·exit1이다. `/tmp/ploc-launcher-ready-separate-failures.log`의 축소2개는 **2 PASS·2.422초**, p99 **38.608542/31.406583/29.498584ms**다. 이번 새 요청 뒤 fresh 단독·새 계측·원인·최소 RED·제품 수정은 아직 없다.
- **첫 실행/조사:** `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter approvalCommitsStayResponsiveDuringOneFourEightProducerBursts`로 fresh 단독부터 확인한다. 기존 [p99 수정 근거·폐기한 대조](../m7-a3-output-validation.md#2026-11-01-출력-승인-p99-후속)와 QUALITY-038을 먼저 읽는다. `OutputLoadWriter` actor 대기/실행, `approve`의 approval 구성→`insertApproval`→`claimApproval`, `RuntimeJournal`의 transaction/identity/quota/event/commit과 출력 생산 경계를 나눠 계측한다. 이전 기본 우선순위/이중 쓰기 원인이 다시 발생했다고 단정하지 않는다.
- **보존할 p99 계약:** userInitiated 승인32회·생산자1/4/8×32KiB×16·첫 출력commit 뒤 다음chunk queued부터 측정·실제 queued/progressing 겹침·p99 250ms·queue8MiB·전체byte 검사를 유지한다. 기존 단일 INSERT·cursor high-water/Int64 상한·rollback·WAL/FULL/fullfsync·승인 저장 선행/receipt·DB identity·소유 자식/FD 방어를 보존한다. timeout/기준 연장·기대 축소·출력 전 승인완료·전체 suite 직렬화·무근거 sleep/throttle·재전송으로 통과시키지 않는다. 필요한 작은 재현→최소 수정→관련/기본 동시/필요 build를 끝까지 수행한다.
- **비교 실패 분리:** `syntheticProcessesReceiveIdenticalPromptButSeparateFixtureCwdsAndNoAmbientSecrets`의 기본 동시 상태 대기1 issue·축소2.415초PASS는 별도 미해결이다. 이번 p99 원인으로 합치거나 함께 고치지 않는다. 과거 burst/FD/출력page/부분stdin·비교의 다른 실패도 비재현만으로 해결로 닫지 않는다.
- **직전 완료/보호:** 바로 아래 launcher 완료 절·[상세 회귀](../m7-r1-g0-validation.md#2026-11-01-등록-launcher-준비-실패-후속)를 보존한다. 시험1개만 최소 수정, 제품변경0·원본순서RED/변이2종RED·관련48PASS·기본 동시 대상0.374초PASS다. 승인 출력·p99·handoff·Happy/모바일/G6·DB identity·burst·Claude·XPC 등 모든 미커밋을 유지한다. `/tmp/ploc-launcher-ready-final-hashes.json`401개 전부 일치와 git status를 직접 확인했다. 이번 전환에는 맥락3개만 변경하며 제품/시험/의존성 신규 수정0이다. 후속 보호 기준은 `/tmp/ploc-p99-recurrence-20261101-handoff-hashes.json`401개다.
- **환경/보류:** 같은 checkout `/Users/hyun/dev/ploc-desktop`, `feat/codex-collection-probe`/HEAD6007894·단일 agent·새 worktree/전체 이력 fork/병렬 agent0이다. pinned wrapper/cache·live opt-in OFF·승인된 sandbox 밖 합성 실행만 유지한다. 실제CLI/auth/모델·개인 자료/DB·USB/G6·계정/OS/외부 서비스/비용·배포·commit/push/PR·비밀값 재조회/재출력은 보류한다.

### launcher 준비 실패 — 만료된 READY의 시험 관측 순서 수정 (2026-11-01)

- **대상 수정·관련/기본 동시 검증 완료, 전체 suite는 미통과다.** 50ms timeout 자식이 먼저 종료하면 pipe에는 READY가 남지만 PGID/커널 identity는 `ESRCH`다. 종료 선관측을 넣은 원본 시험은 readiness1 issue RED·0.064초였고, waitid/waitpid는124·marker0이었다. fresh 단독/임시 계측 기본 동시에서는 자연 실패를 새로 보지 못했으므로 직전 실패 순간의 syscall까지 소급 확정하지 않는다. [근거·명령·로그](../m7-r1-g0-validation.md#2026-11-01-등록-launcher-준비-실패-후속).
- **최소 수정:** `RegisteredManifestTests.swift`만 변경했다. timeout은 실제 등록 manifest/FD5와 C spawn 경계에서 종료를 먼저 관측하고 READY·소멸한 identity·늦은 GO EPIPE·exit124·1회 수거/ECHILD·marker0을 검사한다. 기본 gate는 기존 `OwnedProcess.prepareRegistered`→abandon→collect exit125/FD0를 유지한다. 제품의 살아 있는 정체성 검사·50ms/3초/2초·receipt/소유 자식/FD 방어는 바꾸지 않았다. 임시 trace/종료 선관측·C 변이는 모두 제거했다.
- **검증:** 등록 관련6 PASS·0.171초, 잘못된 exit/READY 각각2 issues RED, 원복 뒤 관련48 PASS·3.544초. 최종 기본 동시 **553개/549 PASS·실제CLI2 SKIP·별도2시험2 issues·97.689초·exit1**, 대상 launcher **0.374초 PASS**다. 제품/의존성/build 변경0이므로 release·전체 순차·Python·모바일·수동 UI는 새로 실행하지 않았다.
- **남은 별도 실패:** 승인 저장 p99 **276.333ms > 250ms**(4/8생산자188.297/45.166ms)와 `syntheticProcessesReceiveIdenticalPromptButSeparateFixtureCwdsAndNoAmbientSecrets`의 비교 상태 대기다. 축소2개는2 PASS·2.422초, p99 **38.609/31.407/29.499ms**다. 이번 대상과 합치거나 해결로 닫지 않는다. 임시 계측 전체에서는 burst/비교/FD의6시험8 issues가 있었고 최종 비재현만으로 영구 해결이라 하지 않는다.
- **보존/환경:** 착수401개 hash 전부 일치·기존 status를 확인했다. 제품/시험 외 임의 변경 없이 대상시험1·검증문서1·맥락3개만 갱신한다. 같은 checkout/`feat/codex-collection-probe`/HEAD6007894·단일 agent·새 worktree/병렬 agent0이다. 기존 승인 출력/p99/handoff/Happy·모바일/G6·DB identity·burst·Claude·XPC 미커밋과 실제 CLI/auth/모델·개인 자료·USB/G6·계정/OS/외부 서비스/비용·Git 게시 보류를 유지한다. 아래 인계는 수정 전 이력이다.

- **최종 보호 검사:** 착수401개 중 의도한5개만 변경·396개 동일·삭제0이다. ctx 문법/status·diff 공백·로컬 파일 링크365개 검사PASS, pinned 합성 시험/launcher 이름의 잔존 프로세스0이다. 보호 기준은 `/tmp/ploc-launcher-ready-final-hashes.json`401개, status는 `/tmp/ploc-launcher-ready-final-status.txt`다.

### 새 채팅 인계 — launcher 준비 실패 조사·최소 수정 (2026-11-01)

- **새 요청/승인:** 사용자는 남은 launcher 준비 실패부터 조사→최소 수정→회귀·기본 동시 검증을 진행하고 기존 변경을 보존하며 컨텍스트가 길면 새 채팅으로 인계하라고 요청했다. 구현·회귀·기본 동시·원본 대조가 누적된 경계라 같은 checkout 새 local/xhigh 채팅으로 넘긴다. 정확한 컨텍스트 사용 비율은 조회하지 못했다. 원 채팅은 새 채팅 생성 뒤 편집을 멈춘다.
- **대상/실제 결과:** `tests/PlocRuntimeTests/RegisteredManifestTests.swift:60`의 `registeredGateTimeoutAndClosedGateHaveNoEffect`다. `/tmp/ploc-approval-output-parallel.log`의 기본 동시553개에서 **launcher readiness/프로세스 정체성을 확인하지 못했습니다·1 issue·0.146초**로 실패했다. `/tmp/ploc-approval-output-focused-final.log`의 축소62개에서는 **0.089초 PASS**다. 새 단독 실행·계측·최소 RED·제품 수정은 아직 없다. 이 실패를 승인 출력/p99/handoff/비교/FD와 같은 원인으로 단정하지 않는다.
- **첫 실행/호출 경계:** `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter registeredGateTimeoutAndClosedGateHaveNoEffect`로 fresh 단독을 실행한다(기존 승인된 sandbox 밖 합성 검증). 시험은 `OwnedProcess.prepareRegistered(... gateTimeoutMilliseconds: 50)`→collect exit124, 별도 기본 gate→abandon→exit125, marker 없음까지 기대한다. `Sources/PlocRuntime/OwnedProcess.swift`의 `finishPreparation`은 READY poll/read→getpgid→`ProcessIdentity.capture`를 검사하고 실패 시 소유 child/group을 kill/reap·FD close한다. `Sources/PlocPTYLauncher/main.c`는 manifest 검증→setsid/chdir→READY 쓰기→gate timeout→GO 검증→exec 순서다. 50ms 안의 child 종료와 부모 정체성 관측 사이 관계는 **조사 후보일 뿐 미확정**이다. READY 부재/EOF·poll EINTR·identity 실패·실제 child exit/wait status를 구분해 원인을 좁힌다.
- **유지할 경계:** 50ms/기존 준비 poll 3초·collect2초와 exit124/125·marker0·manifest/UID/path/inode/FD5·실제 CLI 차단·소유 PID/group/reap/FD 방어를 유지한다. timeout 연장·검사 축소·전체 suite 직렬화·무근거 sleep/throttle·재전송으로 통과시키지 않는다. 원인에 필요한 최소 수정과 결정적 회귀를 만들고 관련/기본 동시·필요 build를 검증한다. 별도 실패는 분리해 보고한다.
- **기존 완료/보호:** 바로 아래 승인 출력 projection 완료 절과 [검증 문서](../m7-a3-output-validation.md#2026-11-01-승인-출력-projection-후속)를 보존한다. 대상/신규6개 PASS, 기본 동시553개/548 PASS·실제CLI2 SKIP·별도3실패, p99 88.364/81.771/95.235ms·handoff34.961초 PASS, release3제품/서명/strict exit0이다. `/tmp/ploc-approval-output-final-hashes.json`401개 전부 일치·git status 직접 확인 완료. 이번 인계는 맥락3개만 수정하며 제품/시험/의존성 신규 변경0이다. 후속 보호 기준은 `/tmp/ploc-launcher-ready-20261101-handoff-hashes.json`401개다.
- **환경/보류:** 같은 checkout `/Users/hyun/dev/ploc-desktop`, `feat/codex-collection-probe`/HEAD6007894·단일 agent·새 worktree/전체 이력 fork/병렬 agent0. pinned wrapper/cache·live opt-in OFF·승인된 합성 실행만 유지한다. 실제CLI/auth/모델·개인 원문/DB·USB/G6·계정/OS/외부 서비스/비용·배포·commit/push/PR와 비밀값 재조회/재출력은 보류한다. 기존 Happy·모바일/G6·DB identity·burst·Claude·XPC·handoff·p99·승인 출력 등 모든 미커밋을 보존한다.

### 승인 출력 projection — 최소 수정·회귀·기본 동시 검증 완료 (2026-11-01)

- **대상 완료, 전체 suite는 미통과다.** `AgentWorkspaceModel`의 같은 모델 refresh 중첩/출력 읽기 생략과 승인 선공개를 제거했다. snapshot sequence까지만 이벤트를 소비하며, 기존 4페이지 예산 안에 승인 선행 출력까지 도달하지 못하면 다음 refresh까지 새 승인을 공개하지 않는다. 실패/취소 후 다시 읽을 수 있고 확인된 purge는 이벤트 읽기 실패에도 즉시 화면에서 지운다. [원인·회귀·명령·로그](../m7-a3-output-validation.md#2026-11-01-승인-출력-projection-후속)를 따른다. 아래 인계는 구현 전 이력이다.
- **원인 근거:** 제공자는 출력 저장 완료→승인 등록 순서를 이미 지켰다. 임시 trace에서 화면 refresh 중첩/출력 읽기 생략을 확인했고, gate 회귀가 승인 선공개·새 실행 출력 cursor 유실·페이지 경계를 고정했다. 이번 최초 단독/계측6회는 PASS로 자연 RED를 새로 주장하지 않는다. 최종 신규6개 원본 대조는 **5개 실패/10 issues·기존 purge 보호1 PASS·0.016초·exit1**, 수정은 **6 PASS·0.009초**다. 기존 provider/XPC 시험의 출력·동일PID·재접속·승인 효과1회·정확 최종 응답 검사는 수정하지 않았다.
- **최종 기본 동시:** **553개/548 PASS·실제CLI2 SKIP·3시험3 issues·96.042초·exit1**. 대상 로컬/XPC **2.361초 PASS**, 신규6개 suite **4.660초 PASS**, p99 **88.364/81.771/95.235ms**·handoff **34.961초 PASS**다. release3제품·앱/helper ad-hoc 서명/strict 검증 **exit0**이다. 전체 순차/Python/모바일/수동 UI는 새로 실행하지 않았다.
- **남은 별도 실패:** `registeredGateTimeoutAndClosedGateHaveNoEffect`의 launcher 준비/정체성, `previewAndExplicitNewComparisonKeepParentAndObserveSourceAtBoundaries`와 `syntheticProcessesReceiveIdenticalPromptButSeparateFixtureCwdsAndNoAmbientSecrets`의 비교 상태 대기다. 이3개+관련 회귀 축소62개는 앞선3개 PASS·**61 PASS/전역 FD1 issue·16.775초**다. FD 단독은 **1 PASS·0.075초**다. 과거 burst/출력 page/부분 stdin도 이번 비재현만으로 영구 해결로 닫지 않으며 실패 원인을 합치지 않는다.
- **범위/보존:** 제품1(`AgentWorkspaceModel`)·신규시험1(`RuntimeProjectionOutputTests`)·검증 문서1·맥락3개만 변경했다. 착수400개 hash 일치·기존 미커밋 보존을 확인했다. 같은 checkout/`feat/codex-collection-probe`/HEAD6007894·단일 agent·새 worktree/fork/병렬 agent0이다. 의존성/build/CI·public API/DB·provider/receipt 변경0, 기존 timeout/250ms/생산량/4페이지/1MiB·소유 자식/FD 방어 유지, 임시 trace 제거다. 실제CLI/auth/모델·개인 자료/USB/계정/OS/서비스/비용·배포·commit/push/PR·비밀값 재조회/재출력은 계속 보류한다.
- **최종 보호 검사:** 착수400개 중 의도한5개 변경·395개 동일·삭제0, 신규시험1개다. ctx 문법/status·diff 공백·로컬 파일 링크358개 검사PASS, pinned test/build 이름의 잔존 프로세스0이다. 후속 파일 보호 기준은 `/tmp/ploc-approval-output-final-hashes.json`401개, 상태는 `/tmp/ploc-approval-output-final-status.txt`다.

### 새 채팅 인계 — 단독 재현된 승인 출력 문제 조사·수정 (2026-11-01)

- **새 요청/승인:** 사용자는 단독으로 재현된 승인 출력 문제부터 조사→최소 수정→회귀/기본 동시 검증까지 진행하고, 기존 변경을 보존하며 컨텍스트가 길면 새 채팅으로 인계하라고 요청했다. 조사·대조·구현·검증이 누적된 작업 경계라 같은 checkout 새 local/xhigh 채팅으로 넘긴다. 정확한 컨텍스트 비율은 조회하지 못했다. 새 채팅 생성 뒤 원 채팅은 편집을 멈춘다.
- **대상/실제 RED:** `tests/PlocDesktopTests/RuntimeWorkspaceProjectionTests.swift:147`의 `approvalProjectionReconnectDoesNotCreateAnotherProviderOrReplayDecision(useXPC:)`다. 최신 단독은 **useXPC=false·174행 BEFORE_APPROVAL 관측1 issue/2.037초/exit1**이고 true는 같은 실행에서 통과했다(`/tmp/ploc-output-p99-approval-output-alone.log`). 최신 기본 동시547개에서도 false 같은1 issue다. fixture는 BEFORE_APPROVAL delta→승인 요청을 보내고, 시험은 `runtimeApprovals`가 비지 않을 때 `selectedRun.output`을 즉시 검사한다. 이것은 확인한 코드 흐름이며 누락·전달 순서·projection 수렴 중 원인은 아직 미확정이다. 새 수정/새 계측은 시작하지 않았다.
- **첫 실행/조사 경계:** pinned wrapper `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter approvalProjectionReconnectDoesNotCreateAnotherProviderOrReplayDecision`로 fresh 단독을 확인한다(승인된 sandbox 밖 합성 검증). provider frame→output 저장/승인 등록→snapshot/event→workspace projection→시험 관측을 구분하고 false/true를 대조한 뒤 가장 좁은 수정과 회귀를 만든다. 기존 출력 기대·중복 승인 효과1회·동일PID/세션·재접속·정확한 최종 응답 검사를 유지한다. 근거 없는 sleep·timeout/RPC/IPC 연장·검사 축소·전체 suite 직렬화·재전송으로 통과시키지 않는다. 이전 p99/handoff/XPC와 근거 없이 동일 원인으로 합치지 않는다.
- **기존 완료/보존:** 바로 아래 p99 완료 절과 `docs/m7-a3-output-validation.md` 후속을 따른다. RuntimeJournal 단일 INSERT·실제 제어 우선순위/출력 겹침·cursor 상한/rollback·XPC 승인 우선순위 회귀는 보존한다. 관련51 PASS, 기본 동시547개에서 p99 85.095/137.235/26.207ms·새2개 PASS, 전체539 PASS/실제CLI2 SKIP·별도6시험10 issues/96.949초다. release3제품·앱/helper 서명·strict 검증 exit0이다. handoff39.074초·격리 worker 회귀 PASS이며 기존 Happy·모바일/G6·DB identity·burst·Claude·XPC·비동기 비교 fixture 등 모든 미커밋을 보존한다.
- **보호/환경:** `/tmp/ploc-output-p99-final-hashes.json`400개 모두 일치했고 git status를 직접 확인했다. 이번 인계는 맥락3개만 수정하며 제품/시험/의존성 신규 수정0이다. 후속 보호 기준은 `/tmp/ploc-approval-output-20261101-handoff-hashes.json`400개다. 같은 checkout `/Users/hyun/dev/ploc-desktop`, `feat/codex-collection-probe`/HEAD6007894·단일 agent·새 worktree/전체 이력 fork/병렬 agent0. pinned cache/live opt-in OFF·승인된 합성 실행만 유지한다. 실제CLI/auth/모델·개인 원문/DB·USB/G6·계정/OS/외부 서비스/비용·배포·commit/push/PR는 보류한다. 비밀값을 다시 읽거나 출력하거나 계정 재설정으로 확대하지 않는다.

### 출력 승인 p99 — 단일 이벤트 쓰기·실제 제어 우선순위 검증 (2026-11-01)

- **대상 수정과 기본 동시 검증 완료, 전체 suite는 미통과다.** `RuntimeJournal.append`의 임시 payload INSERT→재인코딩 UPDATE를 최종 cursor의 단일 INSERT로 줄였다. 기존 `BEGIN IMMEDIATE`/AUTOINCREMENT high-water mark와 Int64 상한으로 tail 재사용·overflow를 막는다. 스키마·의존성·FULL/fullfsync·승인 저장 선행·receipt·quota·DB identity는 유지했다. [상세 근거·검증](../m7-a3-output-validation.md#2026-11-01-출력-승인-p99-후속)을 따른다.
- **시험 보정도 함께 필요했다:** 원본의 같은 우선순위 승인 Task는 기본 동시에서 actor가 작업하지 않는 933ms 구간까지 기다렸다. 실제 XPC의 `userInitiated`에 맞추고 첫 출력 commit 뒤 다음 chunk 대기 시점부터 측정한다. 생산자/승인 수·32KiB×16·250ms·8MiB·최종 byte 검사를 유지하고 실제 출력 겹침 검사를 추가했다. 우선순위만의 PASS는 출력 전 승인 완료를 새 검사로 잡았고, 겹침 보정 후에도 제품 원본은 287.186/255.644ms로 실패했다. host 격리만의 대조는 실패해 제거했다.
- **회귀/결과:** 원본 단일 쓰기 회귀 1 test/10 issues RED·0.086초→수정 PASS, 새 Int64 상한/승인 rollback 회귀 PASS다. 승인 execute·receipt 조회만 우선순위를 낮춘 임시 XPC 변이도 단독1 issue RED·0.007초→원본 복원 PASS로 확인했다. 관련51 PASS·3.473초. 최종 기본 동시 **547개/539 PASS·실제CLI2 SKIP·6시험/10 issues·96.949초·exit1**에서 대상 p99 **85.095/137.235/26.207ms**·겹침/신규2개 PASS다. handoff39.074초·격리 worker 회귀 PASS. release3제품·앱/helper 서명/strict 검증 **exit0**이다.
- **남은 별도 실패/다음 조사:** 전체 동시는 Codex burst2·출력 page/truncation4·전역 FD1·부분 stdin1·비교 상태 대기1·승인 출력1 issue다. 6개 축소 동시에서는 FD1만 남고 p99/나머지는 PASS, FD 단독은0.073초 PASS다. 승인 출력 `approvalProjectionReconnectDoesNotCreateAnotherProviderOrReplayDecision`은 **단독 useXPC=false에서1 issue·2.037초**로 재현돼 다음 작은 조사 후보다. 이 실패들을 p99/이전 handoff/XPC와 동일 원인으로 합치거나 해결로 처리하지 않는다.
- **로그/범위:** `/tmp/ploc-output-p99-`의 `single-write-red.log`, `approval-priority-mutation.log`, `single-write-related.log`, `single-write-parallel.log`, `separate-failures-check.log`, `fd-alone.log`, `approval-output-alone.log`, `build.log`가 최종 근거다. 중간 계측·미채택 대조와 잠금으로 비동시 실행된 대조는 상세 문서에서 구분했다. 임시 제품 계측/XPC 변이/host 격리 코드는 제거했다. 전체 순차·Python·모바일·수동 UI는 새로 실행하지 않았다.
- **보존/환경:** 착수400개 hash 일치를 확인했다. 영구 변경은 제품1(`RuntimeJournal`), 시험3(`RuntimeOutputLoadTests`/`RuntimeOutputTests`/`RuntimeBootstrapTests`), 검증 문서1·맥락3개다. 같은 checkout/`feat/codex-collection-probe`/HEAD6007894·단일 agent, pinned wrapper/cache/live opt-in OFF·승인된 합성 실행을 유지했다. 실제CLI/auth/모델·개인 자료/DB·USB/G6·계정/OS/서비스/비용·배포·commit/push/PR는 보류하며 비밀값 재조회/재출력0이다. 아래 인계는 구현 전 이력이다.

- **최종 보호 검사:** 착수400개 중 의도한8개만 변경·392개 동일·삭제0이다. ctx 문법/status·diff 공백·로컬 파일 링크351개 검사PASS, pinned 합성 test/build/fixture 프로세스 잔존0이다. 후속 보호 기준은 `/tmp/ploc-output-p99-final-hashes.json`400개다.

### 새 채팅 인계 — 출력 승인 저장 p99 조사·수정 (2026-11-01)

- **새 요청/다음 범위:** 사용자는 다음 작업 진행을 원했고, 노출된 로컬 설정값과 운영용 값은 다르며 운영용은 최근 별도로 발급해 설정했다고 확인했다. 비밀값 재출력·재발급·계정/서버 설정 변경은 하지 않는다. 다음 우선순위인 `approvalCommitsStayResponsiveDuringOneFourEightProducerBursts`의 p99 지연부터 조사→최소 수정→회귀/기본 동시 검증을 진행한다. 정확한 컨텍스트 비율은 조회하지 못했으나 긴 구현·검토가 누적된 작업 경계라 사전 허용된 같은 checkout 새 local/xhigh 채팅에 인계한다. 새 채팅 생성 뒤 이 채팅은 파일 편집을 멈춘다.
- **착수 근거/아직 미확정:** 아래 handoff 완료 뒤 최종 기본 동시545개/4 issues 중 p99는508.201/803.526ms로 기존250ms 기준을 넘었다(`/tmp/ploc-handoff-receive-parallel-complete.log`, `tests/PlocRuntimeTests/RuntimeOutputLoadTests.swift:40`). 기본 동시의 비교 상태 대기1·승인 출력 관측1, 전체 순차의 승인 출력 관측1 issue와 원인을 합치지 않는다. p99 단독/작은 동시 RED·정체 위치·제품 수정은 아직 없다. 첫 명령은 기존 pinned wrapper의 `test --filter approvalCommitsStayResponsiveDuringOneFourEightProducerBursts`다. 저장/큐 대기/승인 commit/출력 생산·소비 경계를 읽고 작은 재현을 만든 뒤 가장 좁은 변경을 선택한다.
- **기존 완료/보존:** handoff는 원본 격리 worker 회귀1 issue RED→앱 소유 nonblocking PTY 수신으로 수정했다. 관련25 PASS5.311초, 최종 기본 동시에서 handoff30.436초·신규10개 PASS, 최종 전체 순차542 PASS/실제CLI2 SKIP·별도 승인 출력 관측1 issue·350.078초, release3제품/앱/helper 서명·strict 검증 exit0이다. 세부 I/O·FD/PID·회귀와 모든 로그는 바로 아래 완료 절을 따른다. 이 제품/시험4개와 기존 Happy·모바일/G6·DB identity·burst·Claude·XPC·비동기 비교 fixture 등 모든 미커밋 변경을 보존한다.
- **검증/보호:** 착수 `/tmp/ploc-handoff-receive-final-hashes.json`400개가 전부 일치했고 git status를 직접 확인했다. 이번 전환에는 맥락3개만 변경하며 제품/시험/의존성 신규 수정0이다. 후속 보호 기준은 `/tmp/ploc-output-p99-20261101-handoff-hashes.json`400개다. ctx 문법/status·diff 공백·로컬 파일 링크347개 검사PASS다. 제품 timeout/RPC·IPC deadline 연장, 기존250ms/생산자 수/검사·기대 축소, 전체 suite 직렬화/무근거 throttle·재전송으로 통과시키지 않는다. 승인 저장 선행/receipt·중복 효과·소유 자식/FD 방어는 유지한다.
- **환경/보류:** `feat/codex-collection-probe`/HEAD6007894·같은 checkout `/Users/hyun/dev/ploc-desktop`·단일 agent다. 새 worktree/전체 이력 fork/병렬 agent·commit/push/PR0이다. wrapper `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`·pinned cache/live opt-in OFF·승인된 sandbox 밖 합성 검증만 사용한다. 실제 CLI/auth/모델·개인 원문/DB·USB/G6·계정/OS/외부 서비스/비용·배포는 보류한다. 비밀값이나 환경 전체를 출력하지 않는다.

### handoff 수신 — 기본 worker 정체 제거와 격리 회귀 (2026-11-01)

- **handoff 수신의 영구 수정·격리/관련 회귀·대상 기본 동시 검증·release 완료다.** 전체 순차에는 별도 승인 출력 관측1 issue, 기본 동시에는 별도4 issues가 남는다. `ClaudeTerminalSession`이 SwiftTerm 내부 `LocalProcess` 대신 앱 내부 `ClaudeTerminalProcess`를 사용한다. 기존 공개 `PseudoTerminalHelpers.fork`/동일 PTY와 `TerminalView`를 유지하며, 의존성·Package/build 설정·public API·DB 변경은 없다. 아래 미완료 인계는 구현 전 이력이다.
- **원인/최소 경계:** 기본 worker 점유 중 child print는 완료됐으나 기존 DispatchIO 수신만 멈추는 이전 RED를 영구 격리 회귀로 고정했다. 실제 원본 Session을 잠시 대조한 최종 회귀는 **1 test/1 issue RED·1.753초**(child1.685초)이며 화면 출력 기대만 실패했다(`final-red.log`). 앱이 main `DispatchSourceRead`→nonblocking `read`→동기 `feed`를 소유해 그 전달 단계를 없앴다. 정확한 libdispatch 내부 queue/OS pool까지 확정한 것은 아니다. 캐시 수정/Mirror/unsafe 접근·reader QoS만의 우회는 제품에 남기지 않았다.
- **I/O·수명:** 읽기는 회차당 실제128KiB/약4ms 안에서 양보하고 사용자 공간 출력 큐를 쌓지 않는다. 입력은 부분 write/EAGAIN을 순서대로 재개하며 미전송4MiB 초과/실제 I/O 실패는 성공으로 표시하지 않고 소유 그룹을 종료한다. nonblocking/CLOEXEC·reader 준비 뒤 exit monitor를 활성화한다. EOF와 실제 종료를 분리한다. PID는 마지막 출력 drain까지 미수거 상태로 예약하고 그 뒤 waitpid/raw wait status를 정확히1회 알린다. 빠른 종료 회귀는 출력 callback 중 WNOWAIT로 소유 PID 예약도 관측한다. FD는 등록한 read/write source의 모든 취소 handler가 끝난 뒤 닫는다. 시작 실패/취소의 그룹 수거·소유자 해제의 kill/reap·stop 전 화면 보존을 유지한다.
- **격리 회귀10개:** [worker 회귀](../../tests/PlocDesktopTests/TerminalOutputSchedulingTests.swift)는 현재 SwiftPM runner/bundle의 별도 child에서만 기본 worker를 점유한다. 기존 관측1.5초/watchdog3초·기본 sentinel/child print/미해제 gate/화면 출력 기대를 보존했다. [수명 회귀](../../tests/PlocDesktopTests/TerminalProcessTests.swift)는 2MiB 입력 SHA/123×37 resize, EOF 선행, 빠른 종료21회/마지막 출력/FD 재사용, 4MiB 전체 수신과 main 양보, 시작 취소 후 재시작, 입력 초과 실패, 소유자 해제/자식 그룹·리더 reap, 리더 종료와 자식 출력을 확인한다. 전체 suite 동시성은 제한하지 않았다.
- **추가 회귀의 관측 보정:** 초기4MiB 시험은 동시 부하에서6초 안에2.27MiB를 실제 수신한 상태로 실패했고 자식도 쓰기 완료 전이었다. 데이터 유실/종료 알림 누락으로 확정하지 않는다. Python 준비를 GO 신호로 분리하고, 4MiB를 줄이지 않은 채2MiB 구간별 지속 수신·최종 전체 byte/끝표식/종료1회/중간 양보를 검사한다. 총 처리량6초 SLA는 확정한 요구가 아니며, 제품 handoff6초/RPC·IPC deadline과 기존 worker 회귀 기대는 그대로다. 비동기 reaper 시험의 관측은 `waitid(... WNOWAIT)`로 완료를 기다려 원래 reaper의 status를 빼앗지 않도록 했다. 임시 byte/time/QoS 진단은 모두 제거했다.
- **현재 검증:** 원본 handoff1 PASS4.290초; 수정 중 Runtime+대상/새 회귀248개는 handoff16.217초 PASS·별도p991 issue/68.314초였다. Desktop113개 집계는111 PASS/실제CLI2 SKIP·실패0·21.866초, 최종 관련25개는25 PASS5.311초이며 별도 승인 출력 관측의 재확인도 PASS다. 최종 계측 없는 기본 동시 전체는 **545개/540 PASS·실제CLI2 SKIP·3시험/4 issues·exit1·81.129초**이며 handoff **30.436초 PASS**, 신규10개 모두 PASS다(`parallel-complete.log`). 최종 전체 순차는 **545개/542 PASS·실제CLI2 SKIP·1시험/1 issue·exit1·350.078초**, handoff **4.344초**/worker 회귀 **0.246초**/신규10개 모두 PASS다(`serial-final.log`). release3제품·앱/helper ad-hoc 서명/strict 검증은 **exit0**다(`build.log`). 전체 회귀를 모두 통과했다고 표현하지 않는다.
- **남은 별도 실패:** 기본 동시는 `approvalCommitsStayResponsiveDuringOneFourEightProducerBursts`의 p992 issues(508.201/803.526ms, 기존250ms 기준 유지), `syntheticProcessesReceiveIdenticalPromptButSeparateFixtureCwdsAndNoAmbientSecrets`의 비교 상태 대기1 issue, `approvalProjectionReconnectDoesNotCreateAnotherProviderOrReplayDecision`의 `BEFORE_APPROVAL` 관측1 issue다. 마지막 승인 관측은 기본 동시의 useXPC=false/순차의 true에서 실패했고 관련25개에서는 두 경로 모두 PASS다. 원인은 미확정이며 이번 handoff/이전 XPC 원인과 합치거나 수정 완료로 처리하지 않는다. 중간 순차도 같은 승인 관측1 issue/348.395초였다(`serial-before-reap.log`).
- **명령/범위:** pinned wrapper의 `test`, `test --no-parallel`을 사용했다. 관련 filter는 `terminal|Terminal|workspaceHandsOffBothDirectionsAndReturnsToExactImplementationSession|directSessionTransportAndPTYRejectUnapprovedExecutablesBeforeLaunch|approvalProjectionReconnectDoesNotCreateAnotherProviderOrReplayDecision`다. build는 기존 pinned bin을 PATH 앞에 두고 `PLOC_SWIFT_SCRATCH_PATH=/private/tmp/ploc-comparison-check.i5wbssl8/build bash scripts/build-macos.sh`를 실행했다. Python/모바일·USB/실제 CLI·모델·수동 native UI는 새로 검증하지 않았다. 제품 timeout/전체 동시성/기존 기대/검사를 완화하거나 재전송하지 않았다.
- **로그/환경/보존:** 로그 접두사는 `/tmp/ploc-handoff-receive-`다. `final-red.log`, `related-verified.log`, `desktop-final.log`, `runtime.log`, `parallel-complete.log`, `serial-final.log`, `serial-before-reap.log`, `build.log`를 구분한다. wrapper `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`·pinned cache/live opt-in OFF·기존 승인된 합성 실행을 유지한다. 착수 보호397개 모두 일치했고 제품2/시험2/맥락3 경로만 의도 변경했다. 보호397개 중 Session/맥락3개만 변경, 나머지393개 동일·삭제0이고 새 파일은 process/시험2개다. SwiftTerm 원본 hash `99a9681a09a20fef8c72d1554d16519f4b05c977cad85e78751e3e7f45b42721`/권한444·dependency diff0이다. ctx 문법/status·diff 공백·맥락 로컬 파일 링크 검사PASS, pinned 합성 host/신규 PTY fixture 잔존0이다. 최종 보호 기준은 `/tmp/ploc-handoff-receive-final-hashes.json`400개다. 기존 Happy·모바일/G6·DB identity·burst·Claude·XPC·비동기 비교 fixture와 6초/읽기 전용·MCP 차단/정확한 원 세션 복귀/중복 효과 방어를 보존한다. 실제 CLI/auth/모델·개인 자료·USB/G6·계정/OS/서비스/비용·Git 게시0/보류다. 같은 checkout/HEAD6007894·단일 agent이며 새 worktree/추가 채팅/fork/병렬 agent0이다.

### 새 채팅 인계 — handoff 기본 worker 정체의 작은 RED·직접 읽기 대조 GREEN (2026-11-01)

- **요청은 진행 중/제품 수정 미완료다.** 이번에는 기본 실행 worker 정체가 기존 SwiftTerm DispatchIO 출력 수신을 막는 작은 재현을 얻었다. 동일 PTY의 readiness→직접 read 임시 대조는 통과했다. 이것은 영구 구현/전체 동시 해결이 아니다. 여러 대조가 누적된 조사→구현 경계이므로 사전 허용된 같은 checkout 새 local/xhigh 채팅에서 이어간다. 정확한 컨텍스트 비율은 조회하지 못했다. 새 채팅 생성 뒤 원 채팅은 편집을 멈춘다.
- **착수 보호/원본 대조:** `/tmp/ploc-handoff-output-20261101-handoff-hashes.json`397개가 모두 일치했다. pinned wrapper의 원본 `test --filter 'PlocRuntimeTests|workspaceHandsOffBothDirectionsAndReturnsToExactImplementationSession'`은 **236 PASS/67.522초**였다(`qos-trace.log`). 단독/부분 PASS를 간헐 실패 해소로 보지 않는다. 이 절의 로그 접두사는 모두 `/tmp/ploc-handoff-`다.
- **우선순위 경계 실측:** `qos-enforced-sendable.log`의 Claude 구현 출력 대기에서 child print **1793513701.8703291**, 높은 우선순위 sentinel은 queued3701.907465→run3701.909007(**약1.5ms**), 기본 sentinel은 queued3701.9072762→run3709.738584(**약7.831초**)였다. 출력 대기는 기존6초에서 실패했고 화면은 비어 있었다. sentinel은 `DispatchWorkItem(... flags: .enforceQoS) { @Sendable in ... }`로 상속을 차단했다. 앞선 `qos-diagnostic.log`의 일반 async sentinel은 QoS25를 상속했으므로 default 대조가 아니다. `qos-enforced.log`의 signal5는 진단 WorkItem에 MainActor 격리가 상속된 오류로, @Sendable 보정 후 재실행했으며 대상 원인 근거에서 제외한다.
- **작은 결정적 RED→대조 GREEN→원본 RED:** 임시 `terminalOutputProgressesWhileDefaultWorkersAreOccupied`는 PTY를 먼저 열고 합성 Python을 파일 신호에 대기시킨 뒤, `Task.detached(priority: .medium)`8개를 명시 semaphore gate에 붙잡았다. 높은 우선순위 MainActor에서 GO를 쓰고 출력을 관측한다. 독립 기본 sentinel이 미실행이고 gate가 미해제인 동안 Python `.printed`는 생성됐으나 원본 화면 출력은 없어 **1 test/1 issue RED·1.646초**였다(`worker-gate-red.log`). 같은 gate/child/기대에서 SwiftTerm 캐시의 초기 수신만 main-queue `DispatchSourceRead`→실제 nonblocking `read`로 바꾼 임시 대조는 **1 PASS·0.206초**다(`worker-gate-reader-prototype.log`). 라이브러리 원본 복원 뒤 **동일1 issue RED·1.652초**를 재확인했다(`worker-gate-red-confirmed.log`). 양쪽 모두 `workers=8 released=false sentinel=false printed=true`; 화면 output만 false/true/false였다. UI/child 출력 생성 실패나 provider 방향 문제가 아니라 기존 출력 수신의 기본 worker 의존성임을 지지한다. 정확한 libdispatch 내부 queue 객체/OS pool 구현까지 관측한 것은 아니다.
- **채택하지 않은 QoS 수정:** reader queue만 userInitiated로 높인236개는 대상 timeout/전체4 issues·66.865초(`qos-reader-high.log`), DispatchIO channel target만 높인236개도 대상 timeout/전체3 issues·67.170초(`qos-io-high.log`)였다. 둘 다 높인236개는 대상15.266초 PASS이나 전체3 issues·67.061초이며, fix 출력이 기본 sentinel 재개와 같은 시점에 도착했다(`qos-both-high.log`1793514009.519대). 따라서 1줄 QoS 변경이나 두 설정만으로 해결됐다고 판단하지 않는다. 별도 FD count/p99/stale 실패는 수정/동일 원인으로 합치지 않는다. `BoundedCommand`의 고정 userInitiated 정책도 변경하지 않았다.
- **다음 최소 단위:** 기존 6초 handoff/CLI 정책·원 세션 복귀/읽기 전용 검토·MCP 차단/소유 자식 방어를 보존하며, 위 작은 RED를 기준으로 영구 수신 수정과 회귀를 구현한다. SwiftTerm1.20.0의 `LocalProcess.io/readQueue`는 내부이고 view.process setter도 internal이라 앱에서 공식적으로 해당 큐를 바꾸는 API가 없다. **캐시 수정·Mirror/unsafe 메모리 접근을 제품 해결로 남기지 않는다.** 같은 기존 `PseudoTerminalHelpers.fork`/PTY·TerminalView를 유지하고 앱이 readiness/읽기를 소유하는 좁은 경계가 후보이나, 아직 구현/승인된 최종 설계는 아니다. 원인 없는 transport 전면 교체·의존성/build 변경으로 확대하지 않는다. 새로운 소유 경계가 필요하면 input/resize/EOF·빠른 exit/부분 write·FD 취소 순서·출력 drain/정확히1회 exit·실패 시 그룹 수거까지 현재 방어를 먼저 대조한다.
- **회귀 통합 시 주의:** 작은 gate 시험은 프로세스의 기본 worker를 의도적으로 점유하므로 그대로 전체 기본 동시 suite에 추가하면 다른 시험에 간섭할 수 있다. 영구 회귀는 별도 합성 test child 등으로 격리하되 전체 suite를 직렬화하거나 기대/timeout을 완화하지 않는다. `workers` 준비1초/출력 관측1.5초/독립 userInitiated watchdog3초는 이번 진단 장치다. gate는 성공/throw 때 해제하고 terminal.stop과 worker join을 수행했다. 성능 SLA나 제품 timeout을 새로 정한 것이 아니다.
- **복원/검증:** 임시 `HandoffOutputSchedulingTests.swift`를 저장소에서 제거하고 원본 handoff/제품·의존성 소스를 복원했다. 회귀 사본은 `/tmp/ploc-handoff-worker-gate-regression.swift`, 직접 읽기 prototype은 `/tmp/ploc-handoff-source-prototype-LocalProcess.swift`, 원본 의존성은 `/tmp/ploc-handoff-qos-original-LocalProcess.swift`다. prototype은 작은 gate 가설 검증용이며 backpressure/전체 생명주기 검증이 없어 그대로 제품에 복사하지 않는다. SwiftTerm 원본 SHA256은 `99a9681a09a20fef8c72d1554d16519f4b05c977cad85e78751e3e7f45b42721`, 권한444, dependency git diff0이다. 보호397개 모두 원본 일치 뒤 맥락3개만 의도 갱신했다. 최종 원본 handoff는 **1 PASS·3.638초·exit0**(`qos-restored-final.log`)이며 실제 원본 debug를 재컴파일했다. 제품/시험 영구 수정0이므로 release/Python/모바일을 다시 검증하지 않았다.
- **환경/인계:** `feat/codex-collection-probe`/HEAD6007894·같은 checkout·단일 agent, wrapper `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`·pinned cache/live opt-in OFF·승인된 sandbox 밖 합성 실행을 유지한다. ctx 문법/status·diff 공백·맥락 로컬 파일 링크 검사PASS, pinned 합성 시험 host 잔존0이다. 새 worktree/fork/병렬 agent·Git 게시0이다. 기존 Happy·모바일/G6·DB identity·burst·Claude·XPC 변경과 실제 CLI/auth/모델·개인 자료·USB/G6·OS/서비스/비용/배포 보류를 보존한다. 후속 보호 기준은 `/tmp/ploc-handoff-worker-20261101-handoff-hashes.json`이다. 아래 이전 인계/완료 기록은 이력으로 읽는다.

### 새 채팅 인계 — handoff 출력 전달 지연 경계 확인·원인 미확정 (2026-11-01)

- **요청은 진행 중/미완료다.** handoff 동시 대기 실패의 단계와 출력 전달 경계를 재현했지만 원인·결정적 회귀·제품 수정은 아직 없다. 여러 전체/부분 대조가 누적된 조사 경계라 사용자 사전 승인에 따라 같은 checkout의 새 local/xhigh 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회하지 못했다. 원 채팅은 생성 뒤 편집을 멈춘다. 아래 최초 인계와 XPC 완료는 이력이며 이번 조사를 XPC 원인과 합치지 않는다.
- **확인한 실패 단계:** 임시 계측 기본 동시535개에서는 **Codex 구현→Claude 읽기 전용 검토의 출력 대기**, timeout17.567초/대상1 issue였다(`/tmp/ploc-handoff-parallel-trace.log` 1037~1040행). 당시 run=running/active=true, preparing=false/finishing=false, error=nil, terminal은 빈 줄뿐이었다. Runtime+대상236개에서는 **Claude 구현→Codex 검토→원 Claude 수정의 출력 대기**가 timeout19.832초/대상1 issue로 재현됐다(`runtime-trace.log` 487~528행). 따라서 완료 뒤 Git 수집 대기로 확정하지 않으며 특정 provider 방향 한 곳만의 문제라고도 단정하지 않는다. 접두사 생략 로그는 모두 `/tmp/ploc-handoff-` 아래다.
- **출력 경계 근거:** Runtime 재현의 수정 자식은 wait 시작1793512543.931788 뒤 `.printed`에 **1793512543.962433**을 기록했다. 이 신호는 Python `print(..., flush=True)` 뒤 쓰므로 출력 생성 이후다. 약6초 뒤 PTY `FIONREAD`는0, 화면은 비어 있었다. 별도 동일236개/임시 SwiftTerm host logging 대조에서는 child print **1793512632.1512508**→SwiftTerm `childProcessRead`의 log-0 **1793512637.498**→화면 관측2637.533으로 약5.347초 지연했고 대상은19.160초 PASS였다(`runtime-io-trace.log` 503~558행). kernel 대기 bytes0만으로 main queue·sender queue·DispatchIO 내부 중 정확한 정체 위치를 확정할 수 없다. 빈 화면을 출력 생성 실패로 처리하거나 재전송하지 않는다.
- **대조 결과/아직 아닌 것:** 승인된 sandbox 밖 단독1 PASS4.997초; Desktop103 PASS22.342초; 비교4 suite+대상61 PASS34.630초; Bootstrap+대상18 PASS4.832초; output/adapter+대상37 PASS9.141초; operations/parallel/local/in-process+대상63 PASS63.663초였다. Runtime+대상236개는2 issues/76.172초(대상 timeout+별도 staleRevision), host logging 대조236개는1 issue/72.833초(대상 PASS)다. 기본 동시 계측535개/8 issues88.914초와 더 많은 PTY 계측+sample 대조535개/21 issues91.901초(대상 PASS40.063초)는 **조사용 결과이며 완료 검증이 아니다**. 마지막 대조는 sample 자체의 부하도 있어 성능 비교 근거로 쓰지 않는다. 다른 실패를 이번에 고쳤다고 주장하지 않는다.
- **미확정 가설/제외 범위:** MainActor의 실측 thread QoS는33, Swift Task priority는21이었다. reader queue/DispatchIO의 default QoS 정체 및 `BoundedCommand`의 고정 userInitiated 부하와의 관계는 아직 가설이며 수정하지 않았다. 큰 부하 없이 NSApplication 초기화 뒤12초 비동기 유휴를 넣은 단독은17.739초 PASS이고 진단용 TASK_SUPPRESSION_POLICY는 관측 지점에서 모두0이었다(`idle-trace.log`); App Nap을 원인으로 확인한 것이 아니다. GCD 내부 pool 구현·과거 FD/PTY 결함과도 근거 없이 합치지 않는다. 다음은 기존 전체를 무작정 반복하기보다 **default/userInitiated GCD sentinel·실제 reader callback 경계 등 작은 대조로 정체 위치/우선순위를 검증**한 뒤 가장 작은 결정적 회귀→최소 수정이다. 라이브러리 내부까지 확인하기 전 transport 교체/의존성 변경/BoundedCommand 전체 우선순위 변경으로 확대하지 않는다.
- **복원/현재 검증:** 임시 helper 단계/시간·print marker·FIONREAD·QoS/비공개 policy 진단·12초 유휴·AgentTerminalView dataReceived/host logging을 모두 제거하고 원본으로 복원했다. 제품/시험 최종 변경0이다. 복원 직후 보호397개가 모두 일치했고, 최종 원본 단독은 **1 PASS5.075초·exit0**(`restored-final.log`)다. 단계 메시지 개선/실패 시 자식 수거도 아직 영구 반영하지 않았다. 원본은 `/tmp/ploc-handoff-original-HandoffWorkspaceTests.swift`, `original-ClaudeTerminalSession.swift`; 임시 시험 버전은 `diagnostic-no-activity.swift`/`diagnostic-policy.swift`다. 기존6초 timeout/RPC·IPC deadline/검사/읽기 전용·MCP 차단/원 세션 복귀·소유 자식 수거 방어를 유지한다.
- **정리 검사:** ctx 문법/status·diff 공백·맥락 로컬 파일 링크·임시 진단 제거를 확인했다. pinned 합성 시험 host 잔존0이며 보호397개 중 의도한 맥락3개만 변경, 나머지394개 동일·삭제/예상 밖 변경0이다. 제품/시험 변경을 남기지 않아 release/Python/모바일 검증은 다시 실행하지 않았다. 최종 단독은 원본 소스의 debug 제품/시험을 실제 재컴파일했다.
- **인계/보호:** `feat/codex-collection-probe`/HEAD6007894, `/Users/hyun/dev/ploc-desktop`, 단일 agent·같은 checkout·새 worktree/fork/병렬 agent/commit/push/PR0이다. 착수 `/tmp/ploc-handoff-20261101-handoff-hashes.json`397개에서 이번에는 맥락3개만 의도 갱신한다. 후속 보호 기준은 `/tmp/ploc-handoff-output-20261101-handoff-hashes.json`이다. wrapper `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`/pinned cache/live opt-in OFF와 승인된 sandbox 밖 합성 시험만 유지한다. 일반 sandbox의 첫 단독은 중첩 sandbox-exec 종료 때문에 실패했으므로 대상 원인 근거에서 제외했다. 실제 CLI/auth/모델·개인 원문/DB·USB/G6·계정/OS 설정/서비스/비용/배포·Git 게시 보류와 기존 Happy·모바일·DB·burst·Claude·XPC 변경을 보존한다. p99·합성 비교 상태 대기/900KB UNKNOWN·경험 대기는 별도다.

### 새 채팅 인계 — handoff 동시 대기 실패 조사·수정 (2026-11-01)

- **새 요청/다음 범위:** 사용자가 XPC 완료 뒤 “좋아 이제 다음 작업을 수행하자”라고 요청했다. 현재 후속 순서에서 handoff 대기 실패를 먼저 조사·최소 수정·회귀 검증한다. p99/합성 비교 대기는 별도 원인으로 유지한다. 구현·전체 검증이 누적된 경계라 사용자 사전 승인에 따라 같은 checkout의 새 local/xhigh 채팅으로 전환한다. 정확한 컨텍스트 비율은 조회하지 못했다. 새 채팅 생성 뒤 원 채팅은 파일 편집을 멈춘다.
- **착수 근거:** `tests/PlocDesktopTests/HandoffWorkspaceTests.swift`의 `workspaceHandsOffBothDirectionsAndReturnsToExactImplementationSession`은 최신 기본 동시535개/4 issues에서 **handoff test timeout·17.575초·1 issue**였다(`/tmp/ploc-xpc-execute-final-parallel.log` 990~991행). 같은 최종 소스의 전체 순차에서는 **4.650초 PASS**다(`final-serial.log` 591~592행). 공용 `handoffWait`는 기존6초이며 provider별 구현→검토→수정의 여러 출력/종료 대기에 사용된다. 현재 오류 위치만으로 어느 provider/단계인지 확정할 수 없다. 단독/최소 동시 RED·원인·새 수정/회귀는 아직 없다.
- **진행:** AGENTS/이 절/바로 아래 XPC 완료 기록·QUALITY-037/036·backlog를 읽고 보호 해시/미커밋 상태를 직접 확인한다. pinned wrapper로 대상 단독→필요한 최소 동시 재현을 만들고 provider/구현·검토·수정/출력·완료·저장·자식 수명 경계를 확인한다. 원인을 확인한 뒤 가장 작은 결정적 회귀→최소 수정→관련 회귀·기본 동시 전체의 대상 해소→변경에 맞는 순차/build·ctx/diff/보호 검사로 닫는다. 기존6초 대기/RPC·IPC deadline 연장·전체 직렬화·검사/기대값 축소·실패 UI 은폐·무근거 재전송으로 통과시키지 않는다. 원 세션 복귀/읽기 전용 검토·MCP 차단/중복 효과·소유 프로세스 수거 방어를 보존한다.
- **이전 완료/보존:** [XPC 완료](#xpc-후속--긴-병렬-명령의-접수완료-분리-2026-11-01)는 새5·관련61 PASS, 기본 동시에서 대상 실패0, 전체 순차533 PASS/실제CLI2 SKIP·실패0·380.359초, release3제품/앱/helper 서명·strict 검증 exit0이다. 최신 기본 동시의 별도 실패는 handoff1/p992/합성 비교 대기1 issue다. 초기 보호 `/tmp/ploc-xpc-execute-final-hashes.json`의397개는 이번 새 요청 착수 시 모두 일치했다. 이번 전환의 제품/시험 수정0·맥락3개만 갱신하며 후속 기준은 `/tmp/ploc-handoff-20261101-handoff-hashes.json`이다. 기존 Happy·모바일/G6·DB identity·burst·Claude·XPC·비동기 비교 fixture 변경을 모두 보존한다.
- **환경/보류:** `feat/codex-collection-probe`/HEAD `6007894`, 같은 checkout `/Users/hyun/dev/ploc-desktop`·local·단일 agent다. 새 worktree/fork/병렬 agent·commit/push/PR0. wrapper `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`의 pinned cache/live opt-in OFF·기존 승인된 sandbox 밖 합성 시험만 사용한다. 첫 명령은 `test --filter workspaceHandsOffBothDirectionsAndReturnsToExactImplementationSession`이다. 실제 CLI/auth/모델·개인 원문/DB·USB/G6·계정/OS/서비스/비용·배포 보류를 유지한다. fixture4개 제한을 반복하거나 다른 p99/900KB UNKNOWN/경험·비교 상태 대기를 원인 없이 합치지 않는다.

### XPC 후속 — 긴 병렬 명령의 접수·완료 분리 (2026-11-01)

- **현재: 대상 XPC connectionLost 수정·회귀 검증 완료.** 기본 동시 전체에서 대상 XPC가 통과했고 전체 순차는 **535개 집계/533 PASS·실제CLI2 SKIP·실패0·exit0·380.359초**다. release3제품·앱/helper ad-hoc 서명/strict 검증도 **exit0**이다. 기본 동시의 별도4 issues는 아래 후속으로 남으며 전체 동시 안정성을 완료한 것은 아니다. 아래 QoS/drain 미해결 인계는 이번 수정 전 이력이다. 같은 checkout/local·단일 agent로 진행했고 기존 Happy·모바일/G6·DB identity·burst·Claude·비동기 비교 fixture5개와 QoS/drain 수정을 보존했다. commit/push/PR·worktree/fork/병렬 agent0·실제 CLI/auth/모델/개인 자료/USB/G6/계정/OS/서비스/비용/배포 보류다.
- **원인/RED:** 이전 동일 request의 서버 receive→send 약3.147초가 기존3초 IPC deadline을 넘은 근거를 실제 Git config include FIFO 회귀로 고정했다. Git 읽기를 명시 release 전까지 붙잡으면 원본의 XPC execute는 접수 receipt도 반환하지 못하고 **connectionLost RED·1개/1 issue·5.590초**였다. 콜백 QoS 정체·drain gate의 자가 deadline과 다른 경계다. 제품 timeout이나 전체 suite 동시성을 바꾸지 않았다.
- **수정 경계:** `RuntimeHost.accept`는 기본적으로 기존 execute에 위임하는 호환 메서드다. `RuntimeWireSession`의 기존 execute 요청은 이를 사용하고, `RuntimeOperationsHost`는 병렬 명령만 durable `dispatching` receipt 저장 뒤 owner Task로 실행한다. 새 wire operation/protocolMajor/DB schema·migration은 없다. **로컬 execute는 기존처럼 실제 완료/원래 오류까지 기다리고, 그 호출의 취소를 소유 Git Task에 전달한다.** 접수 후 XPC 연결 해제/조회 대기 취소는 작업을 재전송하거나 임의 취소하지 않는다. 기존 terminal/output lease 해제와 exactly-once reply는 유지했다.
- **완료·실패:** `RuntimeWorkspaceClient.performParallel`은 같은 명령ID/접수 tuple의 기존 queryReceipt만100ms 간격으로 조회하며 실제 완료까지 기다린다. 매 IPC의3초 deadline은 유지한다. UI projection의 기존 integrate→needsReview·이전 검토 보존 기대는 수정하지 않았다. receipt의 선택적 `failure: RuntimeFailure?`는 기존 JSON/초기화 호출과 호환되며 완료 뒤 오류 코드를 보존한다. `unknown`/저장 실패/취소는 원 명령ID를 가진 오류로 반환한다. unknown 저장까지 실패하면 genuine dispatching intent를 남기고 storageBlocked health로 대기를 실패시킨다. 재시작은 미확정 intent를 unknown으로만 복구하며 자동 실행0이다.
- **수거·경합:** engine reservation은 접수 대기→큐 진입→Git→결과 저장 구간 전체를 보호한다. `parallelBusy`는 owner cleanup까지 유지하고, archive/종료는 pending이 있으면 거절한다. 최종 receipt 조회는 owner cleanup 완료도 관측한다. group 조회 뒤 busy 재검사로 actor 재진입 경합을 막고, 기존 scope/epoch/revision/hash/중복 receipt·size/정확히1회 효과 방어를 유지했다.
- **새 회귀5개(인자6조건):** 실제 Git FIFO의3초 초과 integrate/접수·진행·완료/중복·변조·경합·archive/종료 거절·두 실제 통합 파일; XPC 대기 취소/연결 해제→재연결 조회/효과1회; 로컬 execute 취소의 실제 Git 중단/효과0; 결과 저장 오류의 local/XPC 원 코드·명령ID/재시작; observed·unknown 양쪽 저장 실패의 대기 실패/재시작 unknown/재전송0을 검사한다. FIFO는 자가 timer 없이 release하며 합성 config/FD를 정리한다. 로컬 취소 전달을 제거한 변이는 **1개/3 issues RED·0.719초**, 바이트 복원 뒤 최종 새5개는 **PASS·11.283초·exit0**다. 관련61개 동시 집중은 **PASS·63.807초·exit0**다.
- **기본 동시 전체:** **535개 집계/4 issues·exit1·81.098초**다. 대상 connectionLost 실패0이며 기존 projection(local/XPC)·새5개·QoS·drain·큰 snapshot 대상이 모두 PASS다. 남은 것은 handoff 대기1 issue, 출력 p992 issues(547.4335/1079.681583ms, 기존250ms 기준), 합성 비교 상태 대기1 issue다. 기존에 별도 후속으로 남긴 이 실패들을 XPC 원인으로 합치거나 검사/기대값을 완화하지 않는다. 실제 CLI2개는 기존 opt-in OFF로 SKIP다.
- **검증 기록:** wrapper `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`, pinned bin/PLOC_SWIFT_SCRATCH_PATH·live opt-in OFF를 유지한다. `/tmp/ploc-xpc-execute-` 접두사의 `red.log`, `green.log`(초기 후보), `cancel-red.log`, `regressions-final.log`, `focused-final.log`, `final-parallel.log`, `final-serial.log`, `build.log`, `final-checks.log`를 구분한다. 최종 새 회귀 filter는 `acceptedParallelIntegrationOutlivesTheIPCDeadlineWithoutLosingItsReceipt|cancelledParallelWaiterKeepsAcceptedWorkQueryableAfterReconnect|localParallelExecutionCancellationStillStopsGitInsteadOfOnlyItsWaiter|parallelCompletionFailureRetainsItsOriginalCodeAndCommandID|unwritableParallelSettlementFailsTheWaiterAndRecoversAsUnknownWithoutReplay`다. 집중은 `RuntimeParallelTests|RuntimeOperationsTests|RuntimeBootstrapTests|RuntimeSpikeDrainTests|RuntimeConnectionLeaseTests|parallelRuntimeProjectionUsesEngineLanesAndRetainsPriorReview|fixturePreparationCannotBlockAnXPCReplyOnItsCallerExecutor`, 전체는 `test`/`test --no-parallel`이다.
- **보존 기준/범위:** 착수397개는 `/tmp/ploc-xpc-execute-start-hashes.json`으로 모두 일치했다. 의도 수정은 제품8개(`RuntimeOperationsHost`, `RuntimeParallelEngine`, `RuntimeWorkspaceClient`, `InProcessRuntimeHost`, `RuntimeJournal`, protocol의 `RuntimeExecutionContracts`/`RuntimeHost`/`RuntimeXPC`)·`RuntimeParallelTests.swift`·맥락3개다. `mobile/ios/Sources/PlocRuntimeWire/RuntimeExecutionContracts.swift`는 기존 심볼릭 링크로 같은 DTO를 참조하므로 해시도 함께 바뀐다. iOS 경로를 별도 편집한 것이 아니다. 최종 보호 기준은 `/tmp/ploc-xpc-execute-final-hashes.json`이다. 기준397개 중 의도 변경13경로(실제 파일12개+기존 iOS 링크1)·나머지384개 동일·삭제/예상 밖 변경0이며, ctx 문법/status·diff 공백·맥락 로컬 링크/신규 anchor·임시 trace/변이 복원·합성 Runtime/helper 잔존을 확인했다. Python·모바일/iOS 빌드·USB/G6·native UI·실제 CLI 검증을 이번 Swift 합성 결과로 확대하지 않는다.

### XPC 후속 — QoS·drain gate 회귀 통과, 긴 execute 미해결 (2026-11-01)

- **요청은 계속 진행 중이며 완료가 아니다.** 여러 전체 계측/대조·RED→GREEN·전체 검증이 누적된 작업 경계라 사용자 사전 승인에 따라 같은 checkout의 새 local/xhigh 채팅으로 인계한다. 정확한 컨텍스트 비율은 조회하지 못했으며 새 채팅 생성 뒤 원 채팅은 편집을 멈춘다. 기존 async 비교 fixture5개는 보존했다. 이번에는 XPC 송신 QoS/시험용 drain gate를 수정했고, 전체 동시의 남은 projection 실패를 **서버의 긴 integrate 실행**으로 좁혔다. 이전의 첫 handshake/콜백 정체와 구분한다. 새 worktree/fork/병렬 agent/commit/push/PR0·실제 CLI/auth/모델·개인 자료·USB/G6·계정/OS/서비스/비용·배포 보류를 유지한다.
- **착수/보존:** 이전 인계 보호397개 모두 일치했다. 기준은 `/tmp/ploc-xpc-next-start-hashes.json`(직전 `/tmp/ploc-xpc-20261101-followup-handoff-hashes.json`과 같음)이다. 이번 의도 변경은 `RuntimeXPC.swift`, `SpikeMain.swift`, `RuntimeBootstrapTests.swift`, `RuntimeSpikeDrainTests.swift`와 맥락3개다. 각 코드 원본은 `/tmp/ploc-xpc-next-original-<basename>.swift`에 있다. 임시 `RuntimeXPCListener` 계측은 원본 복원했고 모든 임시 NEXT trace를 제거했다.
- **확인한 원인1/최소 수정:** 원본 전체 계측에서 caller/server Task 모두 priority21·NSXPC receive/reply QoS21이었다. server가 응답을 보낸 uptime740435.003 뒤 client A86A79 reply는740456.105로 약21초 늦었고 deadline도 함께 지연됐다(`priority-trace.log`). XPC 송신을 `.userInitiated` GCD queue로 옮긴 대조에서는 receive/Task/reply25가 전파됐고 bootstrap/큰 snapshot/fixture 회귀의 초기 deadline 실패가 해소됐다. 현재 RuntimeXPCClient·SpikeClient는 그 queue에서 송신/기존 deadline을 실행한다. 이미 timeout/cancel된 대기 요청은 queue에서 보내기 전에 거른다. deadline 수치·wire/public API/schema·인증/size/receipt 방어·정확히1회 continuation은 유지했다. 특정 GCD 내부 pool 구현이 원인이라고 단정하지 않는다.
- **확인한 원인2/최소 수정:** QoS 대조에서 남은 abandoned drain의 WAIT 실패는 `DrainGate.wait` 자체3초 deadline이었다. `drain-trace.log`에서 gate deadline→server `ok=false detail=connectionLost`→시험의 drain 기록 대기 timeout을 확인했다. 테스트가 명시적으로 붙잡은 gate를 AsyncStream finish 신호로만 해제한다. 제품/클라이언트 timeout과 close/evidence 고장 주입은 유지하며 성공 ACK를 만들지 않는다. 새 `clientDeadlineDoesNotFailTheHeldHelperDrain`은 client0.1초 timeout 뒤 gate를3100ms 더 붙잡고 자식/FD가 유지되며 reply 없음→명시 release 뒤 실제 drain/late reply 각각1회와 자식/FD 수거를 검사한다.
- **결정적 RED→GREEN:** 새 `anonymousXPCControlRequestsKeepInteractivePriority`는 낮은 caller priority에서도 실제 익명 XPC handshake/health/거절 응답의 host priority를 확인한다. 원본에서 priority 조건1 issue, drain 회귀에서 조기 reply/FD0/최종 대기3 issues로 **2개/4 issues RED·6.365초**였다. 최소 수정 뒤 **2 PASS·3.368초·exit0**다. 관련 bootstrap/drain/connection lease/operations/projection/기존 fixture 회귀 **39 PASS·14.124초·exit0**다. 실제 명령은 기존 pinned wrapper의 `test --no-parallel --filter 'anonymousXPCControlRequestsKeepInteractivePriority|clientDeadlineDoesNotFailTheHeldHelperDrain'`, 집중은 `test --filter 'RuntimeBootstrapTests|RuntimeSpikeDrainTests|RuntimeConnectionLeaseTests|RuntimeOperationsTests|parallelRuntimeProjectionUsesEngineLanesAndRetainsPriorReview|fixturePreparationCannotBlockAnXPCReplyOnItsCallerExecutor'`다.
- **남은 XPC 실패의 정확한 경계:** `allops-trace.log`의 request hash `-7339505247708974830`은 execute start740812.564→server receive740812.570/Task740812.571→client DEADLINE740815.574→server send740815.718이다. **서버 실행 약3.147초가 기존3초 IPC deadline을 넘었으며 콜백 정체가 아니다.** `RuntimeWorkspaceProjectionTests.swift`의 parallel XPC 함수380행 `model.integrate()` 뒤 connectionLost/`.integrating` 관찰과 대응한다. 요약은 `/tmp/ploc-xpc-next-long-execute-evidence.txt`다. RuntimeWireSession.execute→RuntimeOperationsHost.executeParallel→RuntimeParallelEngine.integrate/여러 Git 호출→settleOperation을 끝까지 기다리는 경계다. durable `beginParallelOperation`의 `.dispatching` receipt는 이미 존재한다. 이후 UI 상태/검토 실패를 별도 원인으로 세거나 timeout을 늘려 닫지 않는다.
- **최종 기본 동시(계측 없음):** **530개/8 issues·exit1·71.325초**. bootstrap/drain/큰 snapshot/새 회귀는 통과했고 projection integrate에서5 issues가 남았다. 별도 handoff 대기1·출력 p992 issues는 합치지 않는다. 전체 순차는 **530개 집계/528 PASS·실제CLI2 SKIP·실패0·exit0·350.708초**다(`final-serial.log`). release3제품·앱/helper ad-hoc 서명/strict 검증은 **exit0**다(`build.log`). 같은 pinned bin wrapper/PLOC_SWIFT_SCRATCH_PATH로 `bash scripts/build-macos.sh`를 실행했다. 이번 Swift/시험 변경에서 Python·모바일/USB·native UI·실제 CLI 검증은 새로 실행하지 않았다.
- **최종 보호/검사:** 최종 기준은 `/tmp/ploc-xpc-next-handoff-hashes.json`이다. 착수397개에서 의도한 코드4개+맥락3개만 바뀌고 삭제/예상 밖 변경0이다. `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`와 맥락 문서의 로컬 링크 누락0, 이번 합성 Runtime/helper 바이너리 잔존0을 확인했다.
- **다음:** 먼저 긴 execute를 작은 결정적 회귀로 재현하고, 기존 receipt/진행/완료·shutdown/취소 경계를 확인해 최소 수정한다. 일반 XPC 콜백 지연 해결과 긴 작업의 완료 모델을 구분하고, public 동작/아키텍처 영향이 있으면 먼저 설명한다. timeout 연장·전체 suite 직렬화·검사 축소·무근거 재전송·drain 실패 성공 ACK·실패 UI 은폐를 금지한다. 단순히 기존 projection 기대를 완화해 통과시키지 않는다. Core/Desktop의 다른 동기 Git fixture는 아직 수정하지 않았다.

로그 접두사는 `/tmp/ploc-xpc-next-`이며 wrapper는 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`다. `priority-trace.log`는 원본+임시 계측 전체528개/16 issues, `interactive-trace.log`는 송신 QoS만 대조528개/8 issues, `drain-trace.log`는 gate 원인 계측, `allops-trace.log`는 긴 execute 계측528개/12 issues다. `regression-red.log`/`regression-green.log`, `focused.log`, `final-parallel.log`/`final-serial.log`를 구분한다. 앞선 대조에는 최종의 높은 QoS deadline queue/queued pending guard/새2회귀/gate 수정을 모두 포함하지 않는다.

### 새 채팅 인계 — XPC 후속: fixture 후보는 집중 통과·전체 미해결 (2026-11-01)

- **요청은 진행 중이며 완료가 아니다.** 남은 동시 XPC connectionLost의 단독/최소 동시 재현·원인 확인·최소 수정·회귀를 계속한다. 여러 전체 계측/대조 실행이 누적돼 같은 checkout/local/xhigh 새 채팅으로 인계한다. 정확한 컨텍스트 비율은 조회하지 못했다. 새 채팅 생성 뒤 이 채팅은 편집을 멈춘다. fork/worktree/병렬 agent/commit/push/PR0·기존 보류를 유지한다.
- 먼저 AGENTS·이 절·아래 최초 XPC 인계/Claude 결과·QUALITY-036/035·backlog·git status를 읽는다. 기존 Happy·모바일/G6·DB identity·burst·Claude 수정은 보존했다. 착수 보호397개는 모두 일치했으며 이번 의도 변경은 **Runtime 비교 테스트5개+맥락3개**다. 최종 보호 기준 `/tmp/ploc-xpc-20261101-followup-handoff-hashes.json`, 착수 기준 `/tmp/ploc-xpc-20261101-handoff-hashes.json`. 원본 테스트5개와 임시 계측 전 원본은 `/tmp/ploc-xpc-original-<basename>.swift`에 있다. 제품 XPC/Spike/drain 테스트의 임시 계측은 모두 원본으로 복원했다.
- **재현/확정 관찰:** 대상만 순차5개(20.678초)·기본 동시5개(9.796초)는 PASS다. 계측 전체527개/12 issues(73.612초)는 drain/큰 snapshot/projection의 **첫 handshake deadline**을 포착했다. 연결 수락은 빨라도 요청 전달·응답 콜백이 수초 늦었고 실제 NSCocoa4099는 시험 실패 뒤 defer invalidation에서도 발생했다. 따라서 손상/실제 연결 종료라고 단정하지 않는다. Runtime만227개/5 issues(59.414초)도 XPC 실패였고, Core202개(12.162초)/Desktop107개(20.734초) 부하는 대상 PASS다.
- 비교4개 suite+drain+큰 snapshot의 최소 부하 후보63개는 **2 issues/29.056초**였다(큰 snapshot의 execute connectionLost, abandoned drain cancel의 대기 connectionLost). **이것이 전체 모든 XPC 실패의 단일 원인이라는 증거는 없다.** 초기 full 샘플에는 동기 Git fixture의 Process.waitUntilExit/read와 많은 파일/SQLite 작업이 보인다. `/tmp/ploc-xpc-20261101-early-{0..3}.sample.txt`, `running.sample.txt`는 합성 시험 프로세스 샘플이다. Core InputRepository.git도 동기이나 수정하지 않았다.
- **현재 남긴 후보:** `tests/PlocRuntimeTests/ComparisonStoreTests.swift`의 ComparisonStoreFixture 생성만 async+전용 serial DispatchQueue로 옮겼다. 성공 뒤/실패 때 취소 검사·합성 root 정리를 한다. 같은 파일의 `fixturePreparationCannotBlockAnXPCReplyOnItsCallerExecutor`는 beforeGit 신호로 준비를 붙잡고 같은 caller actor의 실제 익명 XPC handshake가 먼저 완료되는지 검사한다. 원래 동기 init에서는 **connectionLost RED/3.342초**, 비동기 후보에서는 **PASS/0.109초**였다. 초기 gate의4초 자가 해제는 전체에서 잘못 만료되어 제거했고, 현재는 AsyncStream 준비 신호와 명시 release/반환 전 handshake 단언이다. `ComparisonFixture.swift` init 및 Engine/Lifecycle/Provider/StoreTests의 생성 호출50곳은 await로만 연결했다. 제품 deadline/public API/schema/방어는 바꾸지 않았다.
- **후보 검증의 한계:** 집중64개는31.070초/exit0(현재 retained-focused.log)이고 앞선64개도27.806초/exit0이다. 그러나 전체528개는8 issues/71.899초였고 큰 snapshot의 payloadTooLarge 대신 connectionLost가 남았다. 이 전체는 이전 gate4초 판정도 포함했다. gate 보완+임시 snapshot 계측 전체528개/6 issues/73.350초에서는 큰 snapshot은 PASS했지만 bootstrap/projection/새 회귀의 connectionLost와 p99가 남았다. 즉 후보는 전체 해결로 검증되지 않았다.
- **추가 확정 관찰:** snapshot 계측에서 조회 약2.7ms+JSON 인코딩 약2.3ms, encoded1,203,487bytes 뒤 작은 payloadTooLarge 응답의 클라이언트 콜백이 약8.39초 늦게 도착했다(`snapshot-trace.log`의 uptime739870.367~739878.762). 같은 실행에서는 timer가 reply보다 늦게 실행되어 snapshot은 통과했다. 큰 JSON 처리 지연만을 원인으로 삼거나 preflight를 덧붙이는 근거가 아니다. GCD/Swift 실행 지연·우선순위·다른 동기 fixture/프로세스 자원 영향은 아직 구분되지 않았다.
- **제거한 실패 접근:** 독립 비교 fixture 생명주기 최대4개 async admission을 추가했으나 전체528개/5 issues/69.743초에서 bootstrap/drain/큰 snapshot connectionLost가 남았다(`bounded-parallel.log`). 완전 해소 근거가 없어 admission/4개 제한은 **제거했다**. 현재는 Git 준비만 serial queue이며 시험 본문/엔진/생산자 수/전체 suite는 동시다. 무작정 같은 제한을 다시 추가하지 않는다. 비동기 준비 후보+제한 대조가 누적됐으므로 다음 접근은 다시 호출 경계의 근거를 확보한 뒤 결정한다.
- **다음 작업:** 현재 후보의 집중 통과와 전체 미해결을 구분하고, 가장 작은 결정적 재현을 더 좁힌다. 기존 로그와 원본을 먼저 읽고 원인 미확정인 다른 p99/900KB UNKNOWN/경험·비교 상태 대기를 합치지 않는다. timeout 연장/전체 직렬화/검사 축소/방어 완화/무근거 재전송/거짓 drain ACK는 금지다. 전체 순차·release build는 이번 후보로 **아직 미실행**이고, 후속 수정이 확정된 뒤 관련 회귀→기본 동시 전체 대상→전체 순차/변경에 맞는 build→ctx/diff/보호 hash를 수행한다. 합성 wrapper/live opt-in OFF·sandbox 밖 허용 경계는 최초 인계와 같다.

로그 접두사는 `/tmp/ploc-xpc-20261101-`이며 실제 명령은 기존 wrapper `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`의 `test`다.

| 로그 접미사 | 실제 조건/결과 |
|---|---|
| baseline.log / focused-parallel-baseline.log | 최초 대상만 순차/기본 동시 각각5개 PASS |
| full-trace.log / early.log | 초기 전체 계측527개12 issues / 샘플링 전체(추가 부하 있음) |
| core-load-trace.log / desktop-load-trace.log / runtime-load-trace.log | Core202 PASS / Desktop107 PASS / Runtime227·5 issues |
| comparison-load-trace.log | 비교4suite+XPC63개·2 issues·exit1 |
| fixture-red.log / fixture-green.log | caller actor blocked 동기 init RED / 비동기 init GREEN |
| focused-final.log / retained-focused.log | 후보64개 PASS(27.806초 / 최종31.070초·exit0) |
| full-parallel-final.log / snapshot-trace.log | 후보 전체528개8 issues / gate 보완+계측528개6 issues |
| bounded-parallel.log | fixture4개 제한 대조528개5 issues; 제한 제거 |

### 새 채팅 인계 — XPC connectionLost 조사·수정 (2026-11-01)

- 최신 사용자 요청: **“남은 동시 실행 실패 중 XPC connectionLost 문제부터 원인을 조사하고 수정해줘. 새 세션이 필요하면 컨텍스트를 인계하고 이어서 진행해줘.”** 단독/최소 동시 재현·원인 확인·최소 수정·회귀 검증까지 진행한다. 앞선 Claude 조사/전체 검증이 누적된 작업 경계라 같은 checkout의 새 local/xhigh 채팅으로 전환한다. 정확한 컨텍스트 비율은 조회하지 못했다. 새 채팅 생성 뒤 원 채팅은 파일 편집을 멈춘다. 전체 fork·새 worktree·병렬 agent·commit/push/PR 없이 계속한다.
- 먼저 AGENTS.md·이 인계·바로 아래 Claude 최신 결과·QUALITY-036/035·backlog 현재 후속·git status를 직접 읽는다. `feat/codex-collection-probe`/HEAD `6007894`의 미커밋 Happy·모바일/G6·DB identity·burst·Claude 테스트 변경을 보존한다. 최신 보호 기준은 `/tmp/ploc-xpc-20261101-handoff-hashes.json`이다. 이전397개 보호 경로는 새 요청 직전 전부 일치했으며 이 요청으로 맥락3문서만 갱신했다. XPC 제품/테스트 수정과 새 재현은 아직 없다.
- **관찰:** `/tmp/ploc-claude-stale-20261101-full-parallel.log`의 기본 동시527개/12 issues·exit1·85.571초에서 `RuntimeSpikeDrainTests.admissionStopsBeforeExistingConnectionReceivesDrainACK`와 `drainFailureNeverReturnsSuccessAndStillReapsChild(failure: "close")`, `RuntimeOperationsTests.largeRuntimeSnapshotCannotBlockPagedUIOrNewCommandScope`가 `connectionLost`였다. `RuntimeWorkspaceProjectionTests.parallelRuntimeProjectionUsesEngineLanesAndRetainsPriorReview(useXPC: true)`는 storageAvailable=false/model=nil이었다. 같은 원인/실패 단계인지는 미확정이다. 모든 실패 시험 이름은 직전 burst 동시 로그에도 존재한다. 최신 전체 순차는525 PASS/2 SKIP·실패0·365.307초이며 Claude suite는 기본 동시도 PASS다.
- **조사 대상:** `Sources/PlocRuntimeProtocol/RuntimeXPC.swift`의 RuntimeXPCClient/단일 continuation·3초 deadline·error/reply/cancel 경계, `Sources/PlocRuntime/RuntimeXPCListener.swift`, `tests/fixtures/runtime/spike/SpikeMain.swift`의 SpikeServer/SpikeClient/drain·late reply, 위3개 테스트 파일과 관련 RuntimeWorkspaceClient 흐름을 읽는다. 준비/handshake·hold·실제 drain·큰 snapshot·projection 중 정확히 어느 호출에서 거절되는지 계측한다. 고정 timeout/동시 부하/실제 연결 종료는 후보 가설일 뿐이며 제품/시험 경합을 구분한다.
- 첫 재현은 기존 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --no-parallel --filter 'RuntimeSpikeDrainTests|largeRuntimeSnapshotCannotBlockPagedUIOrNewCommandScope|parallelRuntimeProjectionUsesEngineLanesAndRetainsPriorReview'`를 새 로그에 실행한다. 단독/대상 기본 동시/필요한 최소 부하를 비교하고 가장 작은 RED를 만든 뒤 수정한다. wrapper는 pinned cache/live opt-in OFF다. 합성 자식·boot identity·중첩 sandbox 검증은 기존에 허용된 sandbox 밖에서 수행하며 실제 CLI/auth/모델은 실행하지 않는다.
- deadline 연장·suite 전체 직렬화·검사 축소·무근거 재전송·drain 실패를 성공 ACK로 바꾸는 우회는 하지 않는다. 명령ID/epoch/lease/receipt·중복 효과·cancel/disconnect/late reply의 정확히1회 완료와 소유 자식/FD 수거를 보존한다. 수정 후 관련 회귀→기본 동시 전체의 대상 해소→전체 순차/변경에 맞는 build→ctx/diff/보호 해시를 실제 출력으로 확인한다. 다른 출력 p99·900KB UNKNOWN·경험/비교 상태 대기는 원인 확인 없이 같은 사건으로 합치지 않는다.
- 실제 CLI G-P/auth/모델·개인 원문/DB·Android USB/G6·계정/OS/서비스/비용·배포·Git 게시 보류를 유지한다. 아래 Claude 결과는 완료된 별도 단위이며 되돌리거나 재구현하지 않는다. 최종 release3제품/앱/helper strict 서명·ctx/diff·로컬 링크328개 누락0·합성 Runtime 잔존 프로세스0을 확인했다. 이 새 요청 뒤에는 맥락 갱신/검증만 했으며 새 XPC 테스트/원인 확정은 아직 없다.

### Runtime Claude staleRevision — 출력 경계 동기화 (2026-11-01)

- **원인 확인:** cursor 단독 순차에서 `large=false` staleRevision을 새로 재현했다. 임시 계측에서 준비 출력/UTF-8 첫 바이트 저장은 revision5, 지연된 나머지2바이트 저장은6, `terminalInput`의 expected5/current6으로 `InProcessRuntimeHost.deliverTerminal`이 거절했다. 관련 lease 테스트의 첫 `PRIVATE-KEYS` 입력도 같은5→6을 재현했다. `terminalClientRequired`는 전체 fixture 출력 완료 신호가 아니며, 제품의 정상적인 stale 거절을 테스트 경합으로 일으킨 것이다.
- **최소 수정:** `tests/PlocRuntimeTests/ClaudePTYTests.swift`만 변경했다. cursor/lease/resize/입력 저장 실패 시험은 기존 `waitForOutput`으로 UTF-8 꼬리까지 관측한 뒤 입력 revision을 얻고, lease 교체 전에는 직전 키의 ECHO도 관측한다. fixed sleep·재전송·timeout 연장·size/기대값 축소·suite 직렬화 추가는 없다. Runtime 제품 소스는 계측 전과 바이트 단위로 같다.
- **회귀:** 새 `outputAfterInputSnapshotRejectsKeysWithoutConsumingSequence`는 파일 신호로 snapshot 뒤 UTF-8 꼬리 출력을 강제한다. revision 증가→stale 입력 거절→receipt 없음/키 효과0→같은 lease/sequence1의 새 명령 허용→동일 명령 재조회/최종 효과 `END`1회를 검사한다. cursor의4096-byte preview·100000-byte 원문·OLD/foreign/sidechain 제외와 lease/sequence/receipt 방어는 유지한다.
- **실제 검증:** 관련 Claude/Codex/approval/connection32개 PASS·exit0·14.175초. cursor 양 크기/lease/새 회귀를 묶은10회 반복 모두 PASS다. 전체 순차는 **527개 집계/525 PASS·실제CLI2 SKIP·실패0·exit0·365.307초**, 기본 동시에서는 **ClaudePTYTests 전체 PASS**, 전체527개/12 issues·exit1·85.571초다. release3제품·앱/helper ad-hoc 서명/strict 검증도 exit0이다.
- **별도 미해결:** 기본 동시의 XPC drain/큰 snapshot·병렬 projection·900KB 출력 UNKNOWN/빈 page·출력 p99·경험/비교 상태 대기다. 실패 시험 이름은 모두 직전 `ploc-burst-20261101-final-parallel-eof.log`에도 존재한다. 이전15→현재12 issues를3건 해결로 해석하지 않으며 근본 원인도 이번 수정으로 확정하지 않는다. 이번 동시에서도 burst/RPC/PTY 대상은 통과했다. 순차 출력 부하의 승인 저장 p99는 생산자1/4/8에서15.450/38.191/56.477ms로 기존250ms 기준을 통과했지만 동시의 같은 기준 실패는 남는다.
- 로그는 `/tmp/ploc-claude-stale-20261101-` 접두사다. [QUALITY-035](decisions.md#quality-035-runtime-claude-stalerevision-조사수정-승인과-인계)를 따른다. 기존 Happy·모바일/G6·DB identity·burst 변경, 실제 CLI/auth/모델·개인 원문/DB·USB/G6·계정/OS/서비스/비용·Git 게시 보류를 유지한다.

| 실제 실행 | 결과 | 로그 접미사 |
|---|---|---|
| 수정 전 cursor 단독 순차/임시 revision 계측 | `large=false` staleRevision RED·expected5/current6 | `baseline.log`, `trace.log` |
| 관련 lease 단독 계측 | 첫 `PRIVATE-KEYS`도 expected5/current6 RED | `lease-trace-1.log` |
| 관련 `--no-parallel --filter 'ClaudePTYTests\|CodexAdapterTests\|RuntimeConnectionLeaseTests\|RuntimeApprovalTests'` | **32 PASS·exit0** | `focused-final.log` |
| cursor 양 크기/lease/새 회귀 `--skip-build --no-parallel`10회 | **10/10 PASS·exit0** | `repeat-summary.log`, `repeat-1.log`~`repeat-10.log` |
| 전체 `test --no-parallel` | **525 PASS·2 SKIP·실패0·exit0** | `full-serial.log` |
| 전체 `test` 기본 동시 | ClaudePTYTests 전체 PASS; 전체12 issues·exit1 | `full-parallel.log` |
| `bash scripts/build-macos.sh` (기존 pinned wrapper/PLOC_SWIFT_SCRATCH_PATH) | release3제품·앱/helper 서명/strict 검증 exit0 | `build.log` |

검증 wrapper는 기존 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`이며 live opt-in OFF·pinned cache·허용된 sandbox 밖 합성 자식만 사용했다. 인계 보호397개 경로의 의도 변경은 테스트1·맥락3문서뿐이며 삭제0/기존 Happy·모바일·DB·burst 변경을 보존했다. 최종 보호 기준은 `/tmp/ploc-claude-stale-20261101-final-hashes.json`이다. 앱 UI·Python·모바일 시험은 테스트 파일만 바뀐 이번 작업에서 새로 실행하지 않았다.

### 새 채팅 인계 — Runtime Claude staleRevision 조사·수정 (2026-11-01)

> 아래는 착수 전 인계다. 현재 원인·수정·검증은 위 출력 경계 동기화 기록을 우선한다.

- 최신 사용자 요청: **“남은 Runtime Claude staleRevision 오류부터 원인을 조사하고 수정해줘. 새 세션이 필요하면 컨텍스트를 인계하고 이어서 진행해줘.”** 재현·원인 확인·최소 수정·회귀 검증까지 승인됐다. 앞선 burst 조사/전체 검증이 길어져 프로젝트 규칙에 따라 같은 checkout의 새 local/xhigh 채팅으로 인계한다. 정확한 컨텍스트 비율은 조회하지 못했으며 추정값을 사실로 쓰지 않는다. 새 채팅 생성 후 원 채팅은 파일 편집/구현을 멈춘다. 전체 fork·새 worktree·병렬 agent·commit/push/PR 없이 진행한다.
- 먼저 AGENTS.md·이 인계·아래 burst 최신 결과/검증 표·QUALITY-035/034·backlog 현재 후속·git status를 직접 읽는다. branch `feat/codex-collection-probe`/HEAD `6007894`의 미커밋 Happy·모바일/G6·DB identity·burst 수정은 보존한다. 최신 보호 기준은 `/tmp/ploc-claude-stale-20261101-handoff-hashes.json`이며 맥락3문서는 이 인계로 추가 변경됐다. Runtime staleRevision 제품/테스트 수정은 아직 없으며 새 요청 뒤 새 재현도 아직 실행하지 않았다.
- 대상은 `tests/PlocRuntimeTests/ClaudePTYTests.swift`의 `exactResponseCursorExcludesOldAndSidechainMessages`(192행 부근, large=false/true)와 helper `inputCommand`(362행 부근)다. 본문은 OLD 원문 offset을 보존하고 새 응답/sidechain을 기록한 합성 CLI를 시작한 뒤 terminal lease를 얻어 END를 전송한다. 최종 cursor·4096-byte 미리보기/100000-byte 정확 원문·OLD/foreign/sidechain 제외가 검사 목적이다. timeout/기대값/large 조건을 줄이지 않는다.
- **실제 관찰:** `/tmp/ploc-burst-20261101-final-serial.log`에서526개 중523 PASS·2 SKIP·large=true staleRevision1실패(exit1·342.625초). `/tmp/ploc-burst-20261101-final-recheck.log`의 Desktop 대상+cursor 집중15개에서도 large=true1실패다. 다른 테스트 없는 `claude-isolated.log`의 단독 순차는 large=false1실패·large=true PASS(exit1·1.076초)다. 원인/발생 지점을 아직 확정하지 않았으며 어느 size에도 나타날 수 있다. 과거 동시 baseline에도 같은 staleRevision 이력이 있다.
- **조사 순서:** `investigate`/`systematic-debugging`으로 단독 RED를 새 로그에 확보하고 정확히 어느 명령/검사에서 staleRevision이 발생하는지 추적한다. `Sources/PlocRuntime/InProcessRuntimeHost.swift`의 revision 검사/terminalInput(특히609행 부근), ClaudeRuntimeExecution/ClaudePTYAdapter, attachTerminal·snapshot·출력/상태 revision 갱신·input 수락/receipt 경계를 읽는다. helper가 snapshot.revision을 읽어 명령을 만든 뒤 execute 전 다른 이벤트가 revision을 바꾸는 가능성은 **가설**이다. 올바른 stale 거절인지 제품/테스트 경합인지 결정적 재현으로 구분한다. revision 검사 무력화·임의 재전송·lease/sequence/명령ID/중복 효과 방어 완화로 통과시키지 않는다.
- 검증 wrapper는 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`(pinned cache·live opt-in OFF)다. 첫 command는 `test --no-parallel --filter exactResponseCursorExcludesOldAndSidechainMessages`이며 필요하면 같은 조건 반복/기본 동시를 비교한다. 합성 자식·boot identity·중첩 sandbox 검증은 기존에 승인된 sandbox 밖에서 수행했고 실제 CLI/auth/model은 실행하지 않는다. 가장 작은 RED→최소 수정→양 size/관련 lease·replay·receipt/다른 제공자 회귀→전체 순차/동시·변경에 맞는 build 및 ctx/diff 검증을 수행한다. 나머지 XPC/p99/비교 상태 실패는 별도 후속으로 구분한다.
- 기존 burst는 소스1·테스트2 수정 뒤 집중13 PASS·실제CLI1 SKIP, 기본 동시2회 대상 PASS, release3제품/앱/helper 서명 exit0이다. 전체 동시526개/15 issues·전체 순차의 위 staleRevision1실패는 여전히 남았다. 과거 성공으로 새 수정의 검증 완료를 주장하지 않는다. 설치 CLI G-P/실제 모델·개인 원문/DB·Android USB/G6·계정/OS/서비스/비용·배포·Git 게시 보류를 유지한다.
- 사용자 모델 비교 질문(Sol6.1 xhigh vs Astra6 high/xhigh)은 원 채팅이 공식 문서 근거와 작업별 추천으로 답한다. 모델을 비교 질문만으로 임의 변경하지 않는다. 새 채팅에는 thinking=xhigh를 명시하고 모델 override는 추가하지 않는다.

### burst 전달 지연 수정·PTY 동시 회귀 검증 (2026-11-01)

- 같은 checkout에서 기존 Happy·모바일/G6·DB identity 미커밋 변경을 보존하고 RPC 소스1개·Desktop 테스트2개만 수정했다. 설치 CLI/auth/모델·개인 자료·USB/G6·계정/OS/서비스/비용·Git 게시·새 worktree/agent 실행은 없다.
- **관찰/원인:** 두 대상만 실행하면 통과하지만 기본 동시 전체에서 burst 3조건이 재현됐다. 계측에서 자식의500개 생산 완료·pipe 50KB 이상 수신 후에도 MainActor 소비가162~165개였다. token별 `Thread.sleep(0.002)`를 제거한 대조군도 timeout됐고, 대기 데이터의 각 작은 pipe 조각마다 비동기 순회를 다시 거치는 비용과 공유 MainActor의 인위적 blocking을 함께 다뤘다. 출력 유실이나 PTY 고유 결함을 원인으로 확정하지 않는다.
- **수정:** `CodexRPCConnection`은 bytes를 lock으로 보호한 기존12MiB 예산 안에 보존하고 준비 알림만1개로 병합한다. 대기/파싱 중 bytes·객체 비용을 계속 계산하고 가져온 배치의 비용은 오류/취소 때도 해제하며32프레임마다 양보한다. 순서·명시 초과 실패·요청/제품 timeout·public API/schema·build/CI는 유지한다.
- **회귀 목적 보존:** 느린 소비는500개 조각을 먼저 모두 대기시킨 뒤 MainActor 밖에서2ms씩 suspend하며 전체 순서를 검사한다. 실제 RPC는 별도3조건으로500개 고유 토큰·승인 이전 전체 출력·거절/완료·직후 EOF를 검사하고 기존5초 조건을 유지한다. PTY는 기존 실행/그룹 수거/종료 직전 화면 보존에 `CLI_EXIT` 미포함 단언을 추가했다. token 축소·timeout 연장·suite 직렬화는 하지 않았다.
- **현재 결과:** 최종 대상 집중14개 집계13 PASS·실제CLI1 SKIP(exit0·1.470초); 32개 이후 bytes를 버리는 임시 변이는 느린 소비3조건 모두 RED이며 최종 소스 복원 뒤 GREEN이다. 기본 동시 전체2회에서 burst/RPC/PTY는 모두 PASS다. 첫526개/7 issues/69.322초, EOF까지 포함한 최종526개/15 issues/68.491초이며 **전체 동시는 여전히 실패**다. 단순 issues 개수의 증감을 개선/회귀 수로 해석하지 않는다.
- **한계:** 이번에는 PTY 고유 실패를 재현하지 못했고 `ClaudeTerminalSession`/SwiftTerm은 변경하지 않았다. 기존5초 내 화면 미관측의 독립 원인을 수정 완료로 주장하지 않는다. 전체 순차526개는523 PASS·실제CLI2 SKIP·`ClaudePTYTests.exactResponseCursorExcludesOldAndSidechainMessages`의 `staleRevision` 1실패(exit1·342.625초)다. 이 별도 Runtime 경로는 단독 순차에서도 `large=false`로 재현됐으며 이번 Desktop 변경 경로를 호출하지 않는다. 원인/수정 완료로 추정하지 않고 후속으로 남긴다. release3제품·앱/helper ad-hoc 서명/strict 검증은 exit0이다.
- 로그는 `/tmp/ploc-burst-20261101-` 접두사다. 다음은 단독에서도 재현된 Runtime Claude `staleRevision`, XPC drain/snapshot·projection의 connectionLost/권한 상태·출력 p99·비교 상태 대기·전역 FD 계측과900KB 출력 UNKNOWN/빈 page의 별도 조사다. [QUALITY-034](decisions.md#quality-034-burstpty-동시-출력-실패-조사수정-승인)·[현재 후속](backlog.md#현재-후속--전체-재검토-2026-11-01)을 따른다.


검증 wrapper는 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`이며 live opt-in OFF·pinned cache·승인된 sandbox 밖 합성 자식만 사용했다. 로그 경로는 `/tmp/ploc-burst-20261101-<접미사>`다.

| 실제 실행 | 결과 | 로그 접미사 |
|---|---|---|
| 수정 전 두 대상 집중 / 기본 동시 전체 | 집중2 PASS; 전체524개/12 issues·burst3조건 timeout·exit1 | `baseline.log`, `full-baseline.log` |
| 생산/pipe/소비 계측 및 MainActor sleep 제거 대조군 | 둘 다 burst timeout 유지; 임시 계측은 최종 소스에서 제거 | `trace.log`, `nonblocking-control.log` |
| 32개 이후 bytes 유실 임시 변이 | 느린 소비3조건 모두 RED·exit1; finally에서 소스 복원 | `drop-mutation-red.log` |
| 최종 `test --filter 'codex|terminalHostsRealPTY'` | **13 PASS·실제CLI1 SKIP·실패0·exit0·1.470초** | `target-final.log` |
| 기본 동시 `test` 2회 | 대상 전부 PASS; 전체526개/7 issues 및 EOF 포함526개/15 issues·둘 다exit1 | `final-parallel.log`, `final-parallel-eof.log` |
| 전체 `test --no-parallel` | **523 PASS·2 SKIP·Runtime Claude staleRevision1실패·exit1·342.625초** | `final-serial.log` |
| Runtime Claude cursor만 `test --no-parallel --filter exactResponseCursorExcludesOldAndSidechainMessages` | `large=false` staleRevision1건 재현·exit1·1.076초; 수정하지 않음 | `claude-isolated.log` |
| `bash scripts/build-macos.sh` (기존 pinned wrapper/PLOC_SWIFT_SCRATCH_PATH) | release3제품·앱/helper ad-hoc 서명/strict 검증 exit0 | `build.log` |

순차 출력 부하의 승인 저장 p99는 생산자1/4/8에서13.340/26.466/43.529ms로 기존250ms 기준을 통과했다. 동시 부하에서는 같은 기준 실패를 유지한다. 최종 hash 대조의 의도 변경은 RPC1·테스트2·맥락3문서뿐이며 이전 Happy·모바일/G6·DB 수정은 보존했다. `git diff --check`·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status`를 함께 확인했다.

### 새 채팅 인계 — burst/PTY 동시 출력 실패 조사·수정 (2026-11-01)

> 아래는 착수 전 인계다. 현재 구현·검증 상태는 위 burst 전달 지연 후속을 우선한다.

- 최신 사용자 요청: **“남은 동시 실행 실패 중 burst/PTY 출력 문제부터 원인을 조사하고 수정해줘. 새 세션이 필요하면 컨텍스트를 인계하고 이어서 진행해줘.”** 조사·재현·최소 수정·회귀 검증까지 승인됐다. 앞선 긴 재검토/전체 검증 경계에서 같은 프로젝트의 새 local/xhigh 채팅으로 인계하며 원 채팅은 생성 후 편집을 멈춘다. 전체 대화 fork·새 worktree·병렬 agent·commit/push/PR은 하지 않는다.
- 먼저 AGENT_RULES·이 인계·아래 현재 정본/검증 표·QUALITY-033/034·backlog 현재 후속·현재 git status를 직접 읽는다. 같은 `feat/codex-collection-probe`/HEAD `6007894`의 미커밋 Happy·모바일·DB 수정은 보존한다. DB root/main identity 수정은 완료된 별도 단위이며 되돌리거나 재구현하지 않는다. 이전 원문/코드의 기준 해시는 `/tmp/ploc-review-20261101-after.json`이다(이 인계로 맥락3문서만 추가 변경).
- 대상은 `tests/PlocDesktopTests/CodexSessionTests.swift`의 `codexKeepsBurstOutputWhenConsumerIsSlowerThanPipe`(인자0/1/2)와 `AgentWorkspaceTests.swift`의 `terminalHostsRealPTYAndStopsOwnedProcessGroup`다. `Sources/PlocDesktop/CodexSession.swift`·그 RPC 연결/pipe 전달·`ClaudeTerminalSession.swift`와 기존 테스트/SwiftTerm 패턴을 먼저 읽는다. 새 제품 수정은 아직 없고 이 사용자 요청 뒤 새 시험도 아직 실행하지 않았다.
- 관찰 근거: `/tmp/ploc-review-20261101-swift-parallel.log`에서 burst는 5초 대기 뒤 token132/136/139개, 추가 진단 대기 뒤246/247/264개·approval=false·failure=none이다. fixture는500개 delta를 보내고 MainActor `onOutput`에서 매번 `Thread.sleep(0.002)`를 호출한다. 이 사실만으로 데이터 유실·MainActor 기아·고정 지연 중 하나를 원인으로 확정하지 않는다. PTY는5초 안 `PTY_OK:True`가 보이지 않았고 stop 뒤 보존 transcript에도 없었다. `beforeStopTranscript`는 stop 직전 화면을 고정하는 기존 계약이다.
- 다음: `investigate`/`systematic-debugging`으로 단독·두 대상 동시·재현에 필요한 최소 부하를 비교하고 생산→pipe 수신→MainActor 소비→완료/PTY 화면 반영 경계를 추적한다. 가장 작은 재현 RED를 먼저 확보한 뒤 TDD로 수정한다. 제품/test timeout 연장·토큰 수 축소·전체 suite 직렬화만으로 통과시키지 않는다. 테스트 자체가 잘못된 경우에도 기존 검사 목적과 완료 조건을 근거로 설명하고 보존한다. 조사용 로그/임시 코드는 최종 소스에 남기지 않는다.
- 검증 wrapper는 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`이며 live opt-in OFF다. 먼저 `test --filter 'codexKeepsBurstOutputWhenConsumerIsSlowerThanPipe|terminalHostsRealPTYAndStopsOwnedProcessGroup'`를 새 로그에 실행한다. boot identity/중첩 sandbox/합성 자식 검증은 앞서 허용된 sandbox 밖에서 수행했으며 실제 CLI/auth/model을 실행하지 않는다. 이후 관련 회귀·기본 동시 전체에서 두 실패의 해소를 확인하고, 나머지 동시 실패와 구분한다. source 변경에 맞는 순차 회귀/build·문서/ctx 검사도 수행한다.
- 설치 CLI G-P/실제 모델·개인 원문/DB·Android USB/G6·계정/OS/서비스/비용·배포·Git 게시 보류를 유지한다. XPC drain/출력 p99/비교 상태 대기는 별도 후속이며 검증 중 관찰은 보존한다. 실제 모델/기기 시험을 이번 승인에 포함하지 않는다.

### 현재 정본 — 재검토와 다음 작업 (2026-11-01)

- 사용자 요청: 지금까지 작업을 재검토하고 컨텍스트를 최신화한 뒤 다음 작업을 이어간다. 아래 이전 세션 인계의 ‘미구현/다음 작업’은 당시 이력이며 현재 실행 지시가 아니다.
- 현재 checkout은 `feat/codex-collection-probe`, HEAD `6007894`다. 기존 미커밋 변경에는 Happy 비교 전체와 모바일/G6 후속 시험·문서가 함께 있으므로 보존한다. 비교 owner/UI/별도 sidecar·installed `not-proven` 차단·read-only/Quit 연결을 코드에서 재확인했다. SwiftTerm 1.20.0은 현재 `Package.swift`의 기존 의존성이다.
- Happy T0~T8 구현·무모델 UI/build의 과거 완료 근거는 [최종 검증](../happy-comparison-validation.md#t8-최종-합성-통합문서롤백-점검--완료-2026-10-30)이다. 이번에는 전체 Swift와 release build/서명을 새로 확인했으며 native UI·모바일 실기·실제 CLI는 실행하지 않았다.
- 다음 단위였던 **DB 경로 교체 뒤 접수/읽기 차단 누락은 수정·검증 완료**다. journal은 권한/파일 종류만 검사하고 열린 DB와 경로의 device/inode 일치를 고정하지 않았다. 부하 없는 상위 폴더 교체에서도 차단 누락 7 issues를 재현한 뒤 root/main DB identity를 고정하고 SQL 실행/준비·파일 보호 직전에 재검사한다. SQLite가 재생성하는 WAL/SHM은 고정하지 않는다. 변경은 `RuntimeJournal.swift`·`InProcessRuntimeTests.swift`와 맥락3문서뿐이며 기존 모바일/비교 소스의 시작 해시를 유지했다.
- 전체 순차는 **522 PASS·실제 CLI2 SKIP·실패0**이다. 기본 동시 실행에서는 DB 교체 회귀가 통과했으나 **11 issues가 남았다**. 실패 구성은 실행마다 달라 수정 전17→수정 후11을 6건 해결로 해석하지 않는다. 남은 항목과 다음 조사는 [backlog](backlog.md#현재-후속--전체-재검토-2026-11-01)를 따른다.
- 실제 설치 CLI G-P/모델·가치 실험은 미입증·별도 승인 대상이다. Android USB 시험은 [REMOTE-032](decisions.md#remote-032-승인-대기-정체의-새-세션-조사수정)의 명시 보류를 유지한다. 개인 자료·계정/OS/서비스/비용·Git 게시를 실행하지 않는다.

검증은 기존 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`의 pinned cache·live opt-in OFF와 허용된 sandbox 밖 합성 실행을 사용했다. 제품 timeout·테스트 기대·public API/schema·build/CI는 변경하지 않았다. 로그는 `/tmp/ploc-review-20261101-` 접두사다.

| 실제 실행 | 결과 | 로그 접미사 |
|---|---|---|
| 수정 전 `swift-check test` | 523개 집계·17 issues·exit1·83.362초 | `swift-baseline.log` |
| DB 집중 회귀 RED→GREEN | RED 7 issues → 2 PASS·exit0; 새 시험은 3가지 경로 변경 × 읽기 선행 여부 6조건 | `db-red.log`, `db-green.log` |
| 최종 `swift-check test --no-parallel` | **522 PASS·2 SKIP·실패0·exit0·375.110초** | `swift-serial.log` |
| 최종 `swift-check test` 기본 동시 | 524개 집계·11 issues·exit1·71.185초; DB 기존/신규 회귀 통과 | `swift-parallel.log` |
| `bash scripts/build-macos.sh` | release 3제품·앱/helper ad-hoc 서명·strict 검증 exit0 | `build.log` |

순차 출력 부하 시험의 승인 저장 p99는 생산자1/4/8에서 각각8.196/23.531/40.289ms로 기존250ms 기준을 통과했다. 전체 동시 실행의 같은 기준 실패는 별도 미해결이며 이 수치를 실제 모델/폰 지연으로 확대하지 않는다. `--skip-update` 경고는 기존 임시 wrapper의 deprecated 옵션이며 제품 스크립트 수정 없이 빌드를 마쳤다.

### 이전 세션 상세 이력 (2026-10-30 이하)

2026-10-30 Happy 최종: **승인된 T0~T8 구현·무모델 검증 완료**. 전체 순차 Swift **521 PASS·실제 CLI2 SKIP·실패0(523개 집계, 292.292초)**와 마지막 파일 찾기 UI 뒤 Workspace18개 통과, release 앱/helper build·서명 exit0이다. 합성 native의 좁은/넓은 화면·원문 실제 검색·읽기 위치/인용 focus·200%·긴 이력·손상 차단·read-only Quit를 확인했다. **설치 CLI G-P/실제 모델·가치 실험은 미입증·별도 승인 대상으로 계속 차단**한다. 기본 동시 실행17 issues는 보존하며 순차 통과와 구분한다. [최종 근거](../happy-comparison-validation.md)를 우선하고 아래 단계별 인계는 당시 이력으로 읽는다.

### Happy T0~T8 무모델 완료·남은 gate (2026-10-30)

- 이번 마무리는 App/ComparisonWorkspaceModel/View/WorkspaceTests4개와 README·맥락/계획/검증 문서만 변경했다. 단일 owner 안에서 비교별 읽기 상태를 유지하고, native 찾기/인용 이전·다음·focus·높이/큰 글씨를 연결했다. native에서 재현한 행 hit 영역·중첩 scroll 복원·버튼 focus 문제를 수정해 재확인했다.
- 실제 검증과 기본 동시 실행 실패·대표 창 정밀 크기/VoiceOver/사용자 사용성 측정 등 한계는 [T8/T7 최종 기록](../happy-comparison-validation.md)을 따른다. 전체 Swift command는 pinned/cache·live OFF wrapper의 `test --no-parallel`이며 521 PASS·2 SKIP·exit0이다. 기존 build 스크립트·제품 timeout/테스트 기준을 바꾸지 않았다.
- 정상 fixture `/private/tmp/ploc-comparison-ui.qkNXBS`, 경로 identity 거절 복사본, 새 원문 손상 fixture는 각각56개 파일 hash가 UI 조작 전후 같다. metadata 목록/이력은 보존하고 손상 원문·새 판단을 막는다. read-only Quit는 모두 exit0이며 개인 DB/설치 CLI/auth/모델·기기/USB/OS 설정·계정/서비스/비용/Git 게시0이다.
- 단계별 baseline25개 중21개 hash 유지·의도한 Desktop4개만 변경, 보호 모바일/G6 10개 변경0이다. 기존 source lease·launcher/C·journal/wire/mobile/build/CI 경계는 유지한다. no worktree/fork/병렬 agent·commit/push/PR이다. 같은 checkout의 미커밋 변경을 그대로 남긴다.
- 승인된 구현을 더 기다리는 상태가 아니다. 다음은 사용자가 별도로 요청한 경우의 설치 CLI별 G-P 사전 증거 검증 → 자료/범위/비용을 정한 실제 비교다. 권한/지침/envelope/빈 cwd 증거가 없으면 양쪽 prompt0을 유지한다. 기존 모바일/G6·USB 보류는 별도다.

### 새 채팅 인계 — Happy T7 잔여 UX·T8 최종 검증 (2026-10-30)

- 승인된 전체 목표를 유지한다: 사용자 ‘설계결과를 claude에게 검토받은 뒤 구현’→v3 PASS→T0~T6 및 이번 T7 주요 구현/합성 검증. 추가 구현 승인/중요 계약 변경 없는 외부 검토를 반복하지 않는다. 긴 구현 경계에서 같은 checkout 새 local/xhigh 채팅으로 최소 인계하며 생성 후 원 채팅은 편집을 멈춘다. 현재 모델/미커밋 변경 보존·새 worktree/fork·병렬 agent·Git commit/push/PR0이다.
- 먼저 AGENT_RULES·이 인계/Next Actions·HARNESS-031·backlog Happy 최신·`docs/happy-comparison-validation.md` T7·UI/UX v3·기술 계획 T7/T8와 실행/저장 계약·현재 status/branch를 읽는다. branch는 `feat/codex-collection-probe`다. 과거 MASTER_PLAN 전체를 복제하지 않는다.
- 신규 Desktop `ComparisonWorkspaceModel`/`ComparisonWorkspaceView`, 새 `ComparisonSourceTests`/`ComparisonLifecycleTests`/`ComparisonWorkspaceTests`를 재사용한다. 수정은 기존 비교 `ComparisonInput`(catalog/실제 drift observer·private helper 재사용), `ComparisonEngine`(preview/start/terminal/decide 관측·판단 대기 Quit·parent), `ComparisonStore`(검증 control metadata 열람 진입점), `PlocDesktopApp`(owner1/영역/종료 합산/읽기 전용)다. 기존 provider/launcher/C·lease/journal/wire/mobile/build/CI는 바꾸지 않았다.
- model은 engine protocol만 호출하며 store/provider를 view에서 열지 않는다. 복원 가드·선택 세대·초안/전송 확인 무효화·접수 미확인 payload 잠금/같은 ID 조회·확정 거절 뒤 새 ID·명시 대상 재확인·source/원문 검증·모든 Quit owner 시도를 연결했다. 새 비교 준비 전 sidecar/engine0, read-only start/판단/현재 source 관측0이다. source 관측은 HEAD와 선택 bytes/mode를 별도로 UI에 주며 stored input을 바꾸지 않는다. 안전한 경로/읽기 중 변경을 확인하지 못하면 unavailable다.
- engine 기본 실제 drift를 preview/start/종료/판단에 연결했다. async start의 await 뒤 receipt/closing/busy/preview/input을 재검사한다. 판단 observer 대기도 pending으로 Quit에 합산한다. 접수 receipt가 보여도 storageBlocked면 초안 잠금을 풀지 않는다. 손상 artifact가 있으면 control metadata만으로 기록 목록을 유지하고 모든 새 판단을 막으며 손상 bytes를 정상 원문으로 표시하지 않는다. read-only owner는 쓰기/실행이 없어 손상 열람 후에도 Quit 가능하다. metadata 진입점은 usable 근거가 아니다.
- **T7 잔여 UX를 먼저 마친 뒤 T8을 완료한다.** 현재 넓은 후보별 독립 scroll/위치 모드 단일 scroll·좁은 후보 Picker·원문 sheet/넓은 인용 drawer·판단/이력은 있다. 설계의 후보 전환 ⌥1/⌥2·원문 ⌘F focus/실제 검색 이동, 보기/후보별 읽던 위치의 영역 재진입 보존, 인용 focus 복귀/이전·다음/높이 조절·compact header/주장 최소높이, 큰 글씨200%·긴 원문/이력 fixture는 아직 마무리/검증하지 않았다. native에서 실제 잘림·표시/keyboard 문제를 확인하고 최소 수정한다. 완료로 축소하거나 새 승인 대기를 만들지 않는다.
- 최종 비교 집중 command는 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter 'Comparison(Input|Models|Response|Citation|Source|Store|Engine|Provider|Lifecycle|Workspace)Tests'`: **104개 exit0·28.807초**, `/tmp/ploc-comparison-t7-final2.log`다. installed CLI/live opt-in OFF·exact allowlist synthetic child만 sandbox 밖 실행했다. 신규21개(Source3/Lifecycle3/Workspace15, exporter가 flags 없으면 효과0인 method 포함)+기존83개다. 기존 계획의 화면 회귀 filter로 **39개 exit0·12.944초**(`/tmp/ploc-comparison-t7-regressions.log`), 실제 함수명 filter 추가 실행37개 exit0·12.231초(`/tmp/ploc-comparison-t7-regressions-final.log`). 후자는 이전 검토 열람/설치 CLI fallback 차단2개를 제외한 부분집합이다. 전체 Swift/build/native 완료가 아니다.
- 두 export env를 실제 지정한 `nativeReadOnlyFixture` **1개 exit0·0.616초**(`/tmp/ploc-comparison-t7-native-fixture.log`). 보존 root는 `/private/tmp/ploc-comparison-ui.3rOUpO` (`/tmp/ploc-comparison-t7-ui-root.txt`)이며 Comparable/degraded/resolved UNKNOWN3개가 있다. **앱 launch/화면 조작은 아직0**이다. fixture는 빈 private `/private/tmp/ploc-comparison-ui.*`만 허용하며 nonempty/다른 root/symlink를 거절한다. 현재 작고 같은 질문/claim1개·판단 이력0이라 T8 long/이력 확인에는 exporter를 보완하고 새 빈 root를 쓴다. 기존 root에 재생성하지 않는다.
- 검증 wrapper/cache는 이전 scratch `/private/tmp/ploc-comparison-check.i5wbssl8`다. 일반 환경의 module cache/네트워크·boot identity/중첩 sandbox 차이가 있으므로 제품/build/CI를 완화하지 않는다. build는 `scripts/build-macos.sh`의 scratch env와 pinned Swift/cache wrapper를 private tmp에서 준비해 수행할 수 있다. 설치 CLI/auth/모델·계정/서비스/OS/비용·배포·개인 DB/원문·모바일/G6/USB를 실행하지 않는다. 전체 root Swift의 합성 회귀와 실제 모바일/기기 시험을 구분한다.
- T7 소스/테스트9개 hash는 `/tmp/ploc-comparison-t7-hashes.json`이다. 단계별 최신 baseline29개 중26개 변경0, 의도한 비교 Input/Engine/Store3개만 변경했다. 보호 모바일/G6 10개 변경0이다. `PlocDesktopApp`은 이번 의도 수정이다. 검증된 native/설치 CLI 지원을 추정하지 않는다. G-P 미입증 양쪽 prompt 차단·독립2+사람·평가/병합0·형제 출력 전달0·인용일치≠진실/동일위치≠합의를 유지한다.

2026-10-30 Happy 최신: **T0~T6 구현·집중 무모델 검증 완료, T7~T8 미구현**이다. 비교 전용 synthetic-v1 Codex/Claude protocol·installed G-P 차단·allowlist protocol/usage/시간/claims 저장을 추가했다. [실제 검증](../happy-comparison-validation.md)의 전체 비교 집중83개(exit0·27.081초)와 기존 provider/등록/정책30개(exit0·9.587초)가 통과했다. 설치 CLI 지원·UI·실제 drift·전체 Swift/build/native 완료는 아니며 아래 인계로 계속한다. 아래 T6 미구현은 당시 이력이다.

### 새 채팅 인계 — Happy T7~T8 순차 구현 (2026-10-30)

- 승인된 전체 목표를 유지한다: 사용자 ‘설계결과를 claude에게 검토받은 뒤 구현’→v3 PASS→T0~T6 구현/무모델 검증. 추가 구현 승인/중요 계약 변경 없는 외부 검토를 반복하지 않는다. 긴 구현 경계에서 같은 checkout의 새 local/xhigh 채팅으로 최소 인계하며 원 채팅은 생성 후 편집을 멈춘다. 현재 모델/미커밋 변경 보존·새 worktree/fork·병렬 agent·Git commit/push/PR0이다.
- 먼저 AGENT_RULES·이 인계/Next Actions·HARNESS-031·backlog Happy 최신·`docs/happy-comparison-validation.md` T6·UI/UX v3·기술 계획 T7/T8와 실행/저장 계약·현재 status/branch를 읽는다. branch는 `feat/codex-collection-probe`. 전체 MASTER_PLAN 이력을 복제하지 않는다.
- T6 신규 Runtime4개(`ComparisonLaunchPolicy`/`ComparisonCodexExecution`/`ComparisonClaudeExecution`/`ComparisonProtocolCandidate`)와 `ComparisonProviderTests`를 읽는다. 수정은 T5 `ComparisonEngine`/`ComparisonExecution`/`ComparisonStore`뿐이며 Core/T1~T3·기존 provider/registration/launcher/C·wire/journal/mobile/build/CI를 바꾸지 않았다. 공개 engine init은 새 installed factory지만 **not-proven으로 탐색/prepare/prompt0**이다. synthetic-v1은 XCTest/정확 TaskLocal allowlist 전용이며 UI/저장 기록에서 실행 파일·argv·증거를 받지 않는다.
- known synthetic Codex thread/turn/final reset·Claude session/assistant/result, exact UTF8 ID·duplicate decoded key·unknown field/event/tool/followup 차단을 구현했다. 사전 선택 근거와 실제 보고는 분리하며 명시값 보고 없음/불일치면 usable0이다. **설치 CLI 사전 attestation API/버전 지원을 가정하지 않았다.** 기존 prepareSynthetic 제한상 자식 cwd에는 fixture 실행 파일이 있어 빈 cwd G-P 증거는 미검증이다. 이 제한을 해결하려고 기존 launcher/C 경계를 넓히지 않는다.
- store `finalizeEvidence(comparisonID:slot:attemptID:generation:evidence:deriveClaims:)`가 기존 private helper/원자 control로 `protocol.jsonl`·`claims.json`을 저장한다. `ComparisonStoredOutput`에 optional `evidence`(session/turn·enum event·usage·durationMilliseconds)와 `claims: Data?`가 있다. claims는 strict 응답/input/hash와 로컬 citation check에 묶인다. T4/T5 구형 optional reference는 유지한다. raw auth/stderr·임의 transport JSON은 저장하지 않는다. UI는 engine.output/input/state 정본을 재사용하고 파생 정보를 모델 결론/인용 진실성으로 확대하지 않는다.
- **T7 미구현:** comparison owner/UI/projection·실제 source HEAD/선택 경로 drift observer·전송 미리보기·사람 판단 이력/원문·앱 Quit 합산·`--comparison-read-only`·native fixture. 기본 drift는 아직 unavailable이다. engine API는 preview/start/cancel/decide/queryReceipt/comparisonIDs/input/output/state/recover/retryStorageOnly/prepareToQuit다. 기존 source capture/store helper를 우회 복제하지 말고 필요한 작은 진입점만 테스트부터 추가한다. 창 전환/복원/읽기 전용은 process0, 없던 sidecar는 새 비교 준비 전 생성0이다.
- 최신 실제 검증은 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter 'Comparison(Input|Models|Response|Citation|Store|Engine|Provider)Tests'`: **83개 exit0·27.081초**, `/tmp/ploc-comparison-t6-final.log`; 기존 `CodexAdapterTests|ClaudePTYTests|RegisteredProcessTests|RegisteredManifestTests|CommandExecutionPolicyTests`: **30개 exit0·9.587초**, `/tmp/ploc-comparison-t6-regressions.log`. wrapper는 pinned dependency/cache·live opt-in OFF다. 합성 child boot/READY 관측만 허용된 sandbox 밖에서 했으며 전체 Swift/build/native는 T8에서 새로 실행한다.
- 새 provider14개 method에 process 실패10조건·artifact 저장5 fault가 포함된다. 최초 동시 집중 실행의 새 테스트 대기5초 초과7건은 개별 통과/부하 차이와 기존 serialized 패턴을 대조하고 새 provider suite만 serialized로 바꿔 해소했다. 제품 timeout은 유지했다. 의미 없는 재시도로 숨기지 말고 전체 Swift 때 동시 suite 부하를 관찰한다. 보호 모바일/G6 10개와 기존 Core·T5 테스트/fixture hash 변경0이며 T6 소스8개 hash는 `/tmp/ploc-comparison-t6-hashes.json`이다.
- 다음은 executing-plans/TDD로 **T7 UI/projection·실제 drift·사람 판단/Quit/read-only native → T8 전체 Swift/build·README/검증 기록/롤백**을 순차 완료한다. 개인 DB/원문·설치 CLI/auth/실제 모델·계정/서비스/OS/비용·배포·모바일/G6·USB·Git 게시를 실행하지 않는다. G-P 미입증 양쪽 prompt 차단·기존 lease/journal/wire/mobile 경계·독립2+사람·평가/병합0·인용일치≠진실/동일위치≠합의를 유지한다.

### 새 채팅 인계 — Happy T6~T8 순차 구현 (2026-10-30)

- 승인된 전체 목표를 유지한다: 사용자 ‘설계결과를 claude에게 검토받은 뒤 구현’→v3 PASS→T0~T5/무모델 검증. 추가 구현 승인이나 중요 계약 변경 없는 외부 검토를 반복하지 않는다. AGENT_RULES의 긴 구현 경계에서 같은 프로젝트 새 local/xhigh 채팅으로 최소 인계한다. 같은 checkout·현재 모델·미커밋 변경 보존, 새 worktree/fork·병렬 agent·commit/push/PR0. 원 채팅은 생성 후 편집을 멈춘다.
- 먼저 AGENT_RULES·이 Current State/인계·HARNESS-031·backlog Happy 최신·`docs/happy-comparison-validation.md` T5·`docs/happy-comparison-ui-ux-design.md` v3·`docs/happy-comparison-implementation-plan.md` T6~T8/실행·저장 계약·현재 status/branch를 직접 읽는다. branch는 `feat/codex-collection-probe`. 이전 MASTER_PLAN 전체를 복제하지 않는다.
- 신규 `ComparisonEngine.swift`/`ComparisonExecution.swift`와 대응 `ComparisonEngineTests.swift`/`ComparisonFixture.swift`를 재사용한다. actor public API는 preview/start/cancel/decide/queryReceipt/comparisonIDs/input/output/state/recover/retryStorageOnly/prepareToQuit다. factory/handle·attestation/completion은 Runtime 내부 타입이며 형제 출력/source 경로를 prepare에 전달하지 않는다. 기본 공개 init은 unavailable factory로 설치 CLI 탐색/실행0이다. T6에서 알려진 protocol fixture와 G-P 차단을 연결하되 사전 attestation API를 가정하지 않는다.
- store에는 optional codexProcess/claudeProcess와 `commitLaunchIntent(record:expectedRevision:slot:process:)`만 추가했다. 기존 helper·control/revision/artifact 원자 저장을 유지한다. **protocol.jsonl/claims.json·usage/시간 metadata 저장 API는 아직 없다.** T6에서 필요한 진입점만 테스트부터 확장하고 private 파일 helper를 우회 복제하지 않는다. T1/Core/기존 provider/launcher/C·기존 schema/wire/mobile는 그대로다.
- 엔진 source drift observer는 주입 가능하지만 기본은 **unavailable**이며 HEAD/선택 경로 실제 관측은 T7 연결 대상이다. 판단 API는 저장 직전 재관측/await 뒤 revision/hash/closing을 검사하고 확인 없는 채택은 receipt append0이다. 같은 ID/payload receipt 조회·저장만 재시도는 prompt0이다. raw 손상은 모든 새 판단0, resolved UNKNOWN은 보류만, prepare/prompt/collector 대기 또는 이번 owner child/저장 미확인은 Quit=false다. read-only store/engine은 검사했지만 **`--comparison-read-only` 옵션/native 화면은 T7 미구현**이다.
- 최신 실제 검증: 신규 API 부재/여러 경계 assertion RED→GREEN. `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter 'Comparison(Input|Models|Response|Citation|Store|Engine)Tests'`: **69개 exit0·9.432초**, `/tmp/ploc-comparison-t5-final.log`. 기존 RegisteredManifest/RuntimeLocalWorkspace/RuntimeConnectionLease/CommandExecutionPolicy는 **15개 exit0·1.472초**, `/tmp/ploc-comparison-t5-regressions.log`. READY/GO 실제 합성2개는 sandbox 안 boot identity 거절을 진단한 뒤 허용된 sandbox 밖에서 통과했다. wrapper는 pinned dependency/cache·live opt-in OFF를 고정한다. 전체 Swift/build/native는 T8에서 새로 실행한다.
- 보호 모바일/G6 10개 `/tmp/ploc-comparison-protected-hashes.json`·T1 2개 hash 변경0. T4 4개 중 store1개만 의도 변경, input/load-copy와 StoreTests는 그대로다. 이번 새/수정5개 hash는 `/tmp/ploc-comparison-t5-hashes.json`. 기존 모바일/G6 파일·기기/USB 보류를 보존하며 해당 작업은 시험/수정하지 않는다.
- 다음은 executing-plans/TDD **T6 비교 Codex/Claude adapter·사전 G-P 양쪽 prompt 차단/합성 protocol→T7 UI/projection·실제 source drift·사람 판단/Quit/read-only native→T8 전체 검증/README/문서/롤백**까지 순차 완료다. 설치 CLI의 tool0/자동 지침/envelope/selection 증거는 미입증이다. 개인 DB/원문·실제 CLI/auth/모델·계정/서비스/OS/비용·배포·모바일/G6·Git 게시는 실행하지 않는다. HTML file URL 차단을 우회하지 않는다. committed allowlist·독립2+사람·평가/병합0·인용일치≠진실/동일위치≠합의를 유지한다.

2026-10-30 Happy 최신: **T0~T4 구현·집중 검증 완료, T5~T8 미구현**이다. [실제 검증](../happy-comparison-validation.md)의 Core27+store13=40개와 기존 등록/저장/lease13개가 통과했다. 새 sidecar 원문·receipt·원자 control·저장만 재시도와 기존 bundle의 load/copy를 추가했다. engine/provider/UI·전체 Swift/build/native는 아직 없으며 아래 최소 인계로 계속한다. 이전 T0~T3/T1 현황은 이력이다.

### 새 채팅 인계 — Happy T5~T8 순차 구현 (2026-10-30)

- 승인된 전체 목표는 그대로다: 사용자 ‘설계결과를 claude에게 검토받은 뒤 구현’→Claude v3 PASS→T0~T4 구현/무모델 검증. 추가 구현 승인이나 중요 계약 변경 없는 외부 설계 검토를 반복하지 않는다. AGENT_RULES의 긴 구현 경계에서 같은 프로젝트 새 local/xhigh 채팅으로 최소 인계한다. 새 worktree/fork·병렬 agent·commit/push/PR은 하지 않으며 원 채팅은 생성 후 편집을 멈춘다.
- 먼저 AGENT_RULES·이 Current State/인계·HARNESS-031·backlog Happy 최신·`docs/happy-comparison-validation.md` T4·`docs/happy-comparison-ui-ux-design.md` v3·`docs/happy-comparison-implementation-plan.md` T5~T8/저장·실행 계약·현재 status/branch를 읽는다. branch는 `feat/codex-collection-probe`. 과거 MASTER_PLAN 전체를 복제하지 않는다.
- T4 신규 `Sources/PlocRuntime/ComparisonStore.swift`와 `tests/PlocRuntimeTests/ComparisonStoreTests.swift`를 재사용한다. store는 동기 mutex/단일 lifetime writer이며 create/load/commit/appendOutput/finalizeArtifact/output/preparedInput/queryReceipt/retryStorageOnly/close를 제공한다. append/finalize도 revision을 증가시킨다. pending control·이전 control hash·descriptor 기준 원자 교체와 sticky storageBlocked를 유지한다. `ComparisonStoredControl`에 record/두 artifact 참조가 있고 **프로세스 identity·protocol/파생 claims 저장 API는 아직 없다**. T5/T6에서 필요한 진입점만 테스트부터 확장하고 기존 manifest/파일 helper를 우회 복제하지 않는다.
- Core `PreparedComparisonInput.load(from:)`/`copy(to:)`를 기존 private manifest/helper로 추가했고 원본 삭제 뒤 재검증을 확인했다. 이 때문에 T2 input 소스/테스트2개만 의도적으로 변경했다. T1 모델/응답/parser/인용은 그대로다. 보호 모바일/G6 10개(`/tmp/ploc-comparison-protected-hashes.json`)·T1 2개 hash 변경0, 이번4개 hash `/tmp/ploc-comparison-t4-hashes.json`. 기존 모바일/G6 변경/USB 보류를 보존하며 해당 파일·기기는 시험/수정하지 않는다.
- 실제 최신 검증: T4 API 부재 compile RED→기본8 GREEN, 경계 assertion RED3개/7 issues→11 GREEN, 새 비교 commandID 중복 RED1개/2 issues→최종 Core27+store13 **40개 exit0·2.841초**(`/tmp/ploc-comparison-t4-final.log`). 기존 RegisteredManifest/RuntimeLocalWorkspace/RuntimeConnectionLease는 허용된 sandbox 밖 무모델 **13개 exit0·1.527초**(`/tmp/ploc-comparison-t4-regressions.log`). scratch `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`가 pinned dependency/cache/live opt-in OFF를 고정한다. boot/서명/중첩 sandbox 합성 suite는 필요한 승인 도구로 sandbox 밖 실행하며 제품/build/CI는 바꾸지 않는다. 전체 Swift/build/native는 T8에서 새로 실행한다.
- 다음은 executing-plans/TDD **T5 engine/취소/timeout/UNKNOWN/복구 자동효과0·실제 allowlist 합성 child→T6 adapter/G-P 차단→T7 UI/판단/Quit/read-only native→T8 전체 검증/문서**다. 저장된 프로세스 정보는 재시작 kill 권한이 아니다. 설치 CLI의 사전 tool0/지침/envelope/명시 selection 증거는 미입증이므로 양쪽 실제 prompt를 차단한다. 개인 DB/원문·실제 CLI/auth/모델·계정/서비스/OS/비용·배포·모바일/G6·Git 게시는 실행하지 않는다.
- 계약 유지: committed allowlist·독립2+사람·평가/병합0·별도 sidecar·인용일치≠진실/동일위치≠합의. raw hash 손상 모든 새 판단0, active/미해소UNKNOWN 판단0·부재확인UNKNOWN 보류만, quote mismatch 위치 정렬, 판단 미확인payload잠금/같은ID조회·확정거절뒤새ID·저장직전drift 재관측/확인·이번 owner child/append Quit 실패 차단. 기존 source 배타 lease/journal/wire/mobile/등록 launcher/C를 유지한다. `--comparison-read-only`는 T7 미구현이다. HTML file URL 차단을 우회하지 않는다.

2026-10-30 Happy 최신: **T0~T3 구현·집중 검증 완료, T4~T8 미구현**이다. committed allowlist 입력/private bundle·strict parser·byte 인용/위치 정렬을 추가했다. [실제 검증](../happy-comparison-validation.md)의 집중26개와 기존 수집/lease 회귀23개(sandbox 밖 합성)가 통과했다. store/engine/provider/UI는 아직 없으며 아래 최신 인계로 승인된 전체 구현을 계속한다. 실제 G-P/모델·개인 자료·모바일/G6·OS/비용·Git 보류를 유지한다. 아래 T2~T8 미구현은 이전 인계 이력이다.

### 새 채팅 인계 — Happy T4~T8 순차 구현 (2026-10-30)

- 최신 최소 인계다. 사용자 승인 ‘설계결과를 claude에게 검토받은 뒤 구현’과 v3 Claude PASS를 유지한다. 추가 구현 승인/외부 설계 검토를 반복하지 않는다. 같은 checkout/local·현재 모델·xhigh·미커밋 변경 보존. 새 worktree/fork·병렬 agent·commit/push/PR은 하지 않는다. 원 채팅은 새 채팅 생성 후 편집을 멈춘다.
- 먼저 AGENT_RULES, 이 Current State/인계, HARNESS-031, backlog Happy 최신, `docs/happy-comparison-validation.md`, `docs/happy-comparison-ui-ux-design.md` v3와 `docs/happy-comparison-implementation-plan.md` T4~T8/저장·실행 계약, 현재 status/branch를 읽는다. branch 관측은 `feat/codex-collection-probe`. 과거 MASTER_PLAN 전체를 복제하지 않는다.
- 재사용할 실제 Core: T1 `ComparisonModels.swift`(고정2/3 digest/49상태)는 그대로다. T2 `ComparisonInput.swift`(builder/path/limits/line index/PreparedComparisonInput/ComparisonPrompt), T3 `ComparisonResponse.swift`·`ComparisonCitation.swift`(strict parser/check/alignment)와 대응 테스트3개가 새로 있다. `PreparedComparisonInput.readVerifiedInput()`으로 bundle을 재검증한다. 저장 bundle의 public load/copy API는 아직 없으므로 T4에서 필요한 진입점만 테스트부터 추가한다. 내부 manifest/파일 helper를 sidecar에 우회 복제하지 않는다.
- T2 API 부재 RED→기본9 GREEN, 권한 assertion RED→10 GREEN, 민감 경로/partial clone assertion RED(7 issues)→최종10 GREEN. T3 API 부재 RED→10 GREEN. 최종 T1~T3 집중26개 exit0·1.351초. 기존 Handoff/Scope/ParallelWorktree23개는 sandbox 안 중첩 sandbox1건 실패 뒤 허용된 sandbox 밖 동일 합성 실행에서23개 exit0·4.144초다. 현재 전체 Swift/build/native 완료로 표현하지 않는다. T1 전 baseline416은 과거 결과다.
- 동일 scratch `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`와 pinned checkout/cache·live opt-in OFF를 사용한다. 로그 `/tmp/ploc-comparison-t2-{red,boundary-red,policy-red,green,final}.log`, `/tmp/ploc-comparison-t3-{red,green}.log`, `/tmp/ploc-comparison-t2-t3-{final,regressions,regressions-unsandboxed}.log`. boot/서명/중첩 sandbox suite는 제품 설정을 바꾸지 말고 필요한 승인 도구로 sandbox 밖 합성 실행한다.
- 다음은 executing-plans/TDD **T4 store→T5 engine/실제 allowlist 합성 child→T6 adapter/G-P 차단→T7 UI/판단/Quit/read-only native→T8 전체 Swift/build/문서**까지 완료하는 일이다. 이번 채팅에서 `RuntimeStoragePolicy.swift`를 읽었지만 store/engine/provider/UI는 아직 파일도 없다. 선행 intent/원자 control·sticky storageBlocked·receipt 동일ID/충돌·취소/timeout/UNKNOWN/재시작 자동효과0을 따른다.
- 설치 CLI의 사전 tool0/자동 지침/envelope/명시 model·effort 근거는 미입증이다. 실제 양쪽 prompt를 차단하고 무모델 fixture/allowlist 합성 process만 구현·시험한다. raw hash손상 모든새판단0·미해소UNKNOWN/활성판단0·부재확인UNKNOWN보류만·quote mismatch 위치정렬·판단미확인payload잠금/같은ID조회·확정거절뒤새ID·drift 재확인·이번 ownerchild/append Quit실패차단을 유지한다. 인용일치≠진실/같은위치≠합의·독립2+사람/평가·병합0이다.
- 보호10개 `/tmp/ploc-comparison-protected-hashes.json`와 T1 2개 `/tmp/ploc-comparison-t1-hashes.json`은 변경0이다. 이번 신규6개 hash는 인계 직전 `/tmp/ploc-comparison-t2-t3-hashes.json`에 저장한다. 개인 DB/원문·실제 CLI/auth/모델·계정/서비스/OS/비용·배포·모바일/G6/USB는 실행/수정하지 않는다. 기존 lease/journal/wire/provider/등록launcher/C/build/CI/schema는 그대로다. `--comparison-read-only`는 T7에서 구현할 예정이며 아직 없다.

2026-10-30 Happy 최신: [Claude v3 재검토](../happy-comparison-ui-ux-claude-v3-review.md) **PASS·필수7건 해소·착수 차단 없음**을 확인하고 [설계v3](../happy-comparison-ui-ux-design.md)에 비차단 문구를 정리했다. 사용자의 “설계결과를 claude에게 검토받은 뒤 구현” 승인으로 **T0 준비 조사와 T1 모델/digest/순수 상태 구현·집중6개 회귀를 완료했다. T2~T8은 미구현**이며 제품 전체 완료가 아니다. [실제 검증](../happy-comparison-validation.md)·아래 최신 인계로 계속한다. 실제 CLI/모델·개인 자료·모바일/G6·계정/서비스/OS/비용·Git 게시와 G-P 미검증 전송 차단은 유지한다. 아래 v2 대기/제품 미착수는 당시 이력이다.

### 새 채팅 인계 — Happy T2~T8 순차 구현 (2026-10-30)

- 이 절이 최신 최소 인계다. 사용자 승인: 설계→Claude 검토/필수 반영→제품 구현/무모델 합성 검증. 별도 구현 승인을 다시 묻지 않는다. 같은 checkout/local·현재 모델 유지·xhigh. 새 worktree/fork·병렬 agent·commit/push/PR은 하지 않는다. 원 채팅은 새 채팅 생성 후 파일 편집을 멈춘다.
- 먼저 AGENT_RULES, 이 Current State/인계, decisions HARNESS-031, backlog의 Happy 최신 항목, `docs/happy-comparison-validation.md`, `docs/happy-comparison-ui-ux-design.md`(v3), `docs/happy-comparison-implementation-plan.md` T2~T8과 현재 `git status --short`/branch를 직접 확인한다. MASTER_PLAN 전체 과거 이력을 복제할 필요는 없다. branch 관측은 `feat/codex-collection-probe`다.
- Claude v2는 한도 갱신 후 정상 종료/NEEDS_CHANGES, 필수7건을 고친 v3는 **PASS·구현 착수 차단 없음**이다. `docs/happy-comparison-ui-ux-claude-v2-review.md`/`...-v3-review.md`에 원문과 실제 범위를 보존했다. v3 Bridge `67f6592e-c9f7-4414-b0e0-4499d4becd6c` completed·기본모델 `claude-opus-5-5`/xhigh1turn·도구0/MCP0·exit0/is_error=false·223.564초. 설계 검토가 제품 G-P 통과는 아니다. 중요 계약 변경이 없으면 추가 외부 검토를 반복하지 않고 구현한다.
- T1 신규 `Sources/PlocCore/ComparisonModels.swift`, `tests/PlocCoreTests/ComparisonModelsTests.swift`를 직접 읽고 재사용한다. 고정2개 record/spec/attempt/decision/receipt, 3종 framing digest, 정확 UTF-8 선택 대조, 49조합/판단 권한·손상/UNKNOWN 우선 집계를 구현했다. 신규 API 부재 compile RED→5개 GREEN, 빈 명시 모델 assertion RED→최종6개 GREEN을 실제 확인했다. 아직 input builder/parser/store/engine/provider/UI 파일은 없다. T2부터 executing-plans/TDD로 순차 진행하며 테스트를 추가할 때 기존 T1을 불필요하게 다시 만들지 않는다.
- 기존 전체 Swift baseline416개 집계 통과/실제CLI2 skip은 **T1 전** 결과다. sandbox 안 baseline180 issues는 boot identity/중첩 sandbox 제한을 관측했고, 허용된 sandbox 밖 동일 합성 실행은 exit0·205.098초였다. T1 집중6개는 sandbox 안에서도 통과했다. 최종 전체 Swift/build/native는 T8에서 새로 실행한다.
- 검증 scratch `/private/tmp/ploc-comparison-check.i5wbssl8`의 `swift-check` wrapper가 기존 dependency checkout/workspace-state·모듈/SwiftPM cache·명시 scratch/live opt-in OFF를 고정한다. 예: `<scratch>/swift-check test --filter ComparisonInputTests`. 수명/서명/boot identity가 필요한 합성 suite는 허용된 sandbox 밖 실행이 필요했다. 임시 로그 `/tmp/ploc-comparison-baseline-unsandboxed.log`, `/tmp/ploc-comparison-t1-{red,boundary-red,green}.log`. 제품/build/CI 설정은 바꾸지 않았다.
- 기존 모바일/G6 변경·USB 보류를 보존하며 관련 파일은 수정/기기 시험하지 않는다. 보호한10개 파일 hash는 `/tmp/ploc-comparison-protected-hashes.json`이며 변경0을 확인했다. 개인 DB/원문·실제 설치 CLI/auth/모델 비교·계정/서비스/OS/비용·배포/Git 게시는 실행하지 않는다. 합성 Git fixture 안의 commit과 실제 checkout commit을 구분한다.
- 원 계약: committed allowlist·후보 tool0·독립2+사람·평가/병합0·별도 sidecar·인용일치≠진실/같은위치≠합의·요청 model/effort 보존. 기존 source 배타 lease/journal/wire/mobile/등록 launcher를 완화하지 않는다. G-P 사전 tool/자동 지침/envelope/유효 선택 증거가 없으므로 **실제 양쪽 prompt 전송 차단**. provider 구현은 무모델 fixture/허용된 합성 process만 검증하고 설치 CLI 지원을 주장하지 않는다.
- v3 구현 세부: 후보별 독립scroll/위치모드 그룹행 단일scroll, active/미해소 UNKNOWN 판단0·부재 후 UNKNOWN 보류만, quote mismatch도 위치 유효하면 정렬/주의 표시, raw hash 손상은 해당 비교 모든 새 판단0, 판단 미확인payload잠금/같은ID조회·확정거절뒤새ID, 저장직전drift확인, 이번 owner child/append의 Quit 실패 차단. `--comparison-read-only` 합성 native는 T7에서 구현해야 하며 현재 존재하는 옵션이 아니다. HTML file URL 차단은 우회하지 않고 정적 시안/native를 구분한다.

### 새 채팅 인계 — Happy 설계 재검토 후 구현 (2026-10-30)

- 사용자 승인: 조사·설계→Claude 검토→지적 자체 확인/필수 반영→차단/중요 계약 변경 시 재검토→제품 구현/합성 검증. 구현 허가를 다시 묻지 않는다. 현재 모델 유지·xhigh·같은 checkout/local이며 전체 대화 fork·새 worktree·병렬 agent·commit/push/PR은 하지 않는다. 원 채팅은 새 채팅 생성 후 파일 편집을 멈춘다.
- 먼저 AGENT_RULES·현재 context3파일·`docs/happy-comparison-ui-ux-design.md`·`docs/happy-comparison-validation.md`·새 Claude 원문·`docs/happy-comparison-implementation-plan.md`를 읽고 `git status --short`/현재 branch를 직접 확인한다. branch 관측은 `feat/codex-collection-probe`다. 기존 모바일/G6 변경과 물리 USB 시험 보류는 그대로 보존하며 관련 파일을 수정/기기 시험하지 않는다.
- 설계 권고: 비교 전용 영역·독립 후보2열/좁은 창 후보 전환·공유 근거 drawer·사람 판단 sheet·상태49조합. 기존 min1100×740 유지, 대표1320×860/미리보기/좁은 UNKNOWN 합성 SVG/PNG와 HTML은 `docs/design/happy-comparison-*`. HTML file URL은 보안 정책으로 차단돼 렌더링 미검증이며 서버/다른 브라우저로 우회하지 않는다. 정적 PNG는 실제 시각 확인했다. 현재 제품은 구현하지 않았다.
- 1차 Bridge `42971597-331f-4118-8747-c6a2011f886d` completed·NEEDS_CHANGES·기본 Claude `claude-opus-5-5`/xhigh1turn/도구0/exit0. v2에서 지적별 반영과 비채택 이유를 검증 기록에 남겼다. **UNKNOWN 부재 뒤에도 보류만, quote mismatch 위치 정렬 허용, Quit 실패 시 차단**은 원 기술 계약이라 Claude 권고로 바꾸지 않았다. 후보 tool0/평가·병합0/committed allowlist/별도 sidecar/model-effort 보존/G-P실행 차단 유지.
- v2 재검토 Bridge `09b33d0a-624d-4aae-855e-d59f0d211b54`, store `/tmp/ploc-happy-ui-review-store`, claimed. 새 v2전체3부분+반영/최소계약31871자·절단0/instructions0/개인·소스 첨부0. 첫 시도는 **session limit · resets 2:40am Asia/Seoul**, exit1/is_error true·모델사용0였다. success subtype만 보고 통과로 세지 않는다. 2026-10-30 02:40 KST 이후 같은 payload로 재시도하고 다른 모델/API/계정/초과과금으로 대체하지 않는다. 대기 중에는 계획/코드 조사만 진행하고 제품 구현은 재검토 정리 뒤 시작한다.
- 임시 승인 패킷 `/tmp/ploc-happy-ui-review-v2/`, prompt `/tmp/ploc-happy-ui-review-v2-prompt.txt`, 실행 wrapper `/tmp/ploc-happy-ui-claude-v2-review.py`를 직접 확인한다. wrapper는 기존 구독·기본 모델/xhigh1turn·safe/restricted·도구/MCP/hooks/세션저장OFF다. 외부 검토는 `cross-review` 스킬을 따르고 새 공유 가능한 설계/시안/최소계약만 보낸다. 성공 뒤 원문 별도 보존·Bridge complete·자체 대조/필수 반영·필요 재검토를 한다. tool0 검토 실행은 제품 G-P 통과가 아니다.
- 그 다음 기술 계획 T0~T8을 `executing-plans`로 **순차 구현**한다(새 설계 창/상태 명세 반영). 개인 DB·원문·원 checkout 쓰기/lease 완화/기존 journal·wire·mobile·build/CI/schema를 바꾸지 않는다. 실제 CLI의 G-P를 입증하지 못하면 provider 활성화는 차단하고 무모델 fake/합성 process 경로를 구현·검증한다. 실제 CLI/auth/모델 비교·개인 프로젝트는 이번 구현 승인에 포함되지 않는다.
- 구현은 모델/digest·입력 Git객체·strict parser/인용·sidecar/receipt·engine 취소/복구·G-P 차단·SwiftUI/판단/Quit 순으로 회귀 RED→GREEN 후 전체Swift/build·합성 native를 확인한다. 기존 source 모델을 단순2회 호출하거나 fake 결과를 실제 모델로 표시하지 않는다. 문서/설계 검증과 제품/사용성 검증을 분리한다.
- 최종 인계 검사는 검증 기록의 최신 항목을 따른다. 이 세션의 작업은 새 설계/시각 자료/새 Claude원문/검증 기록/Happy context만이며 기존 Happy 원문3개·기술 계획 hash는 유지했다. 다른 세션의 모바일/관련 맥락 변경도 되돌리지 않았다.

### 새 채팅 인계 — Happy UI/UX 조사·상세 설계 (2026-10-30)

- 최신 사용자 요청: “좋아. 이런 관련 기능을 제공하는 서비스들의 ui/ux들을 조사하고, 실제로 화면 구성을 어떻게 할건지, 우리 서비스에서는 어떻게 구성하는것이 가장 편리할지를 상세하게 정리 및 설계해줘.” 승인된 일은 조사·설계이며 제품 소스 구현/실제 모델 비교/모바일 작업/Git 게시 승인은 아니다.
- 먼저 AGENT_RULES, 이 절, HARNESS-031, backlog, `docs/happy-comparison-implementation-plan.md`와 Happy 검토3문서, 현재 `git status --short`를 읽는다. 기존 미커밋 변경과 REMOTE-032의 별도 승인 대기 정체 조사를 보존한다. 전체 이력 fork·새 worktree·병렬 agent·외부 AI 메시지를 시작하지 않는다.
- 현재 Ploc의 `PlocDesktopApp.swift`, `TaskWorkspaceView.swift`, `ParallelWorkspaceView.swift`, `RunOutputView.swift`, `ReviewView.swift` 등에서 탐색/상태/원문/판단의 실제 패턴을 확인한다. 개인 DB/원문을 열거나 앱의 실제 모델을 실행해 UI를 확인하지 않는다.
- 공식/공개 화면을 근거로 Happy, 독립 다중 agent 작업, 모델 나란히 비교, 코드 근거 review 등 가까운 서비스의 핵심 동선을 조사한다. 실제 본 화면·공식 설명·추론·로그인/권한으로 미확인을 구분하고 링크/확인 날짜를 남긴다. 계정 생성/로그인/요금/외부 전송은 하지 않는다. 브랜드 나열보다 입력 범위 확인→진행 관찰→의견/원문/근거 비교→사람 판단·복구 패턴을 비교한다.
- `docs/happy-comparison-ui-ux-design.md`에 근거 표/대안2~3/권고 이유, 정보구조·진입 위치·화면별 wireframe/크기와 구역·버튼/문구·상태/오류/취소/UNKNOWN·입력 미리보기/원문/인용/사람 판단·키보드/접근성·좁은 창·기존 화면 관계·수용 기준을 상세히 작성한다. 가능한 경우 합성 데이터의 검토용 시각 자료도 제공하되 제품 구현/실행 가능한 provider 연동으로 표현하지 않는다.
- 기본 경계는 commit allowlist·독립 후보2+사람·추가 평가/의미 병합0·별도 sidecar·인용 일치≠주장 진실·같은 위치≠합의다. 모델/effort 선택 보존, G-P 미검증/실제 실행 차단을 UI에서 숨기지 않는다. 자동 수정/원 세션 연결·모바일·경험 자동 승격·범용 DSL은 추가하지 않는다. 사용자에게 실제 구현 승인까지 받았다고 쓰지 않는다.
- 합리적 기본값으로 설계를 완성하고 선호/열린 질문을 구분한다. 연구 결과가 기술 계획과 충돌하면 조용히 계약을 바꾸지 말고 영향/대안을 설명한다. 제품·모바일/G6·기존 개인 기록·build/CI/schema는 수정하지 않는다. 새 설계/검토용 시각 자료와 필요한 Happy 맥락만 최소 수정한다.
- 이 인계 준비에서는 현재 status와 기존 계획을 다시 읽었을 뿐 경쟁 서비스 조사/새 화면 설계/제품 테스트를 수행하지 않았다. 이전 계획의 링크/ctx 통과 결과를 새 조사나 새 UI의 검증으로 재사용하지 않는다.
- 인계 준비의 실제 검사: 문서7개·로컬 링크303개·Markdown anchor55개 누락/불일치0·줄끝 공백0, `git diff --check`·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status` exit0. 기존 Happy 원문3개 hash는 그대로다. 별도 모바일 세션의 계측/driver 후속 갱신을 관찰했으며 수정/되돌림 없이 보존했다.

2026-10-30 승인 대기 조사 후속: **사용자가 USB 시험을 보류했다. 연결 대기는 종료했으며 명시 재개 전 물리 시험을 실행하지 않는다. 최초 native 정체는 미재현·원인 미확정이며 제품 동작은 수정하지 않았다.** [조사·검증·남은 실기](../m7-mobile-workspace-g6-validation.md#승인-대기-정체-조사--2026-10-30-후속)·[REMOTE-032](decisions.md#remote-032-승인-대기-정체의-새-세션-조사수정)를 따른다. Android 대기/취소/스캔·전경 수명과 Mac 등록/권한/router를 추적했다. 같은 authority/서명 키에서 pending→등록 승인 직후 권한0에서도 approved→권한 추가/제거 뒤 approved→회수 뒤 거절의 통합 시험을 통과했다. 새 JVM 취소/거절 시험과 실제 ViewModel 물리5조건 계측/runner를 추가했다. JVM62+22·Mac 관련Swift9/PairingCore34·TLS loopback/driver5·APK/lint를 확인했다. USB는 사용자 재연결 후1대/동일LAN을 확인했으나 곧 다시0대였고90초 확인도0대여서 **새 물리 계측은 미실행**이다. 최초 endpoint/전체 지문·수명/취소/버튼 타이밍과 이전 실패의 phone 시험 파일 정리가 남는다. 기존 모바일/별도 Happy 변경과 모델/개인 프로젝트/OS/Git 보류를 유지한다.

2026-10-30 Happy 후속: [상세 구현 계획](../happy-comparison-implementation-plan.md)을 작성했다. 커밋 객체 기반 allowlist 묶음·후보 tool0·별도 비교 sidecar·사람 판단으로 끝내는 T0~T8 순차 계획이다. 기존 lease/journal/연결 workspace는 유지한다. **설치 CLI의 tool0·자동 지침·effective 설정 증거(G-P)는 미통과이며 제품 구현/실제 비교 승인은 없다.** 아래 인계와 별도 G6 기록은 이전/독립 작업의 맥락으로 보존한다.

2026-10-30 별도 요청: **Happy 벤치마킹 제안의 Claude 검토·의견 취합을 마쳤고, 새 local/xhigh 채팅에서 상세 구현 계획만 작성한다.** [취합·로컬 근거·인계 정본](../happy-harness-review.md)·[원 제안](../happy-harness-proposal.md)·[Claude 원문](../happy-harness-claude-review.md)·[HARNESS-031](decisions.md#harness-031-happy-제안의-claude-검토와-비교-기능-계획-인계)을 따른다. Claude 실제1turn/도구0/exit0/completed·판정 NEEDS_SCOPE_CHANGE(경미, 계획 진행 가능)다. 기본 권고를 **후보2+사람 비교, 자동 평가자는 후속**으로 축소했다. 같은 checkout의 review도 배타 lease를 잡고 기존 fingerprint가 불변 snapshot이 아님을 Codex가 정적으로 확인했다. 새 계획은 snapshot/권한 gate→state·저장/복구→작은 task·합성 검증을 구체화한다. 제품 구현·실제 모델 비교 실험·기기 시험·Git 게시 승인은 아니다. 아래 모바일 G6는 별도 진행 중 작업이며 이 요청으로 완료/취소하거나 수정하지 않는다.

### 새 채팅 인계 — Happy 비교 검토 상세 계획 (2026-10-30)

- 먼저 AGENT_RULES와 현재 MASTER_PLAN/decisions/backlog, `docs/happy-harness-review.md`를 읽고 현재 `git status --short`를 직접 확인한다. 전체 대화 fork·새 worktree·병렬 agent 없이 같은 checkout/local·현재 모델 유지·thinking xhigh로 시작한다.
- 산출물은 `docs/happy-comparison-implementation-plan.md`의 실행 가능한 **상세 계획만**이다. 원 제안·Claude 원문·기존 M5/런타임/읽기 전용 provider 코드를 대조한다. 파일/함수·의존 순서·state/API·실패/취소/UNKNOWN·fixture/명령·수용 기준·롤백을 쓴다.
- 계획 기본 범위는 데스크톱의 동일 질문·후보2(Codex/Claude 각1) 독립 읽기 전용 검토·원문/주장/인용 위치 비교·사람 선택 기록이다. 자동 평가/의미 병합/수정 실행 연결·모바일/경험 자동 승격·범용 프리셋/DSL은 후속이다. 모델/effort는 사용자 선택을 보존하며 임의 변경하지 않는다.
- 첫 결정 gate: 불변 입력 구체화(A clean committed 격리 공간 vs B allowlist 파일 묶음), dirty 입력·민감 파일·크기·외부 변경·지침 처리, 후보의 실제 읽기/검색/명령 권한. 기존 배타 lease 완화·live checkout+hash만으로 일관성 보장·무근거 provider 동등성을 기정사실로 하지 않는다.
- Claude는 승인된 직전 제안/공개 링크만 검토했다. 내부 문서 첨부는 자동 승인 검토에서 거부되어 전송하지 않았다. 내부 코드 감사 의견으로 표현하지 않는다. 인용 일치와 주장 사실, 모델 추천과 사람 채택, CLI 종료와 목표 완료를 분리한다.
- 다른 세션이 수정 중인 `mobile/` 실기/harness/driver·관련 문서·기존 변경을 보존하고 해당 파일은 읽기 외 수정하지 않는다. 원 세션은 새 채팅 생성 뒤 문서/제품 수정을 멈춘다. 실제 실행 검증은 별도 승인 대상으로 계획에만 표시한다.
- 실제 검증: Claude 검토 결과·로컬 코드 정적 대조, 문서6개/로컬 링크268개 누락0·줄끝 공백0, `git diff --check`·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status` 통과를 확인했다. Swift/앱/제품 Python 테스트는 이번 문서 작업에서 실행하지 않았다.

### 별도 모바일 작업의 기존 기록

2026-10-30 **checkpoint `6007894` 이후 물리 Android G6의 합성 LAN 계측 2개와 native 카메라 연결·조회·회수·재시작 OFF·Quit를 확인했다.** [실제 결과/실패/남은 확인](../m7-mobile-workspace-g6-validation.md). SM-S908N/API36·같은 실제 LAN에서 Keystore 신원·기기 등록/공유 분리·조회/응답/중단 권한·새 Android 프로세스의 receipt 조회만 복구·호스트 재시작 listener/공유OFF·회수·효과1/모델0을 확인했다. 기존 저장 연결/pending hash를 보존했으며 emulator-only 방어는 유지했다. 실제 카메라 첫 시도의 승인 대기 정체는 새 QR 재스캔으로 복구됐지만 원인은 미확정이다. native 정상 종료2회·기기/ACL0·시험 프로세스/키 정리를 확인했다. **G6 전체·실제 CLI/모델·개인 프로젝트 완료가 아니다.** 이번 검증 코드/문서는 추가 commit하지 않았다. 아래 ‘커밋 예정/폰 G6 미실행’은 이전 시점의 이력이다.

2026-10-30 후속 요청: **현재까지 작업을 로컬 커밋하고, 연결한 휴대폰에서 필요한 G6 검증을 지금 수행**한다. ADB에서 연결된 Android 물리 기기1대가 `device` 상태임을 확인했다(모델 SM_S908N, serial은 공유 문서에 남기지 않음). 기존 폰 검증 보류는 이번 요청 범위에서 해제됐다. Ploc 앱의 QR·기기 지문/승인·Keystore 서명·기기별 read/respond/interrupt·동일 LAN·단절/재생성 후 receipt 조회·호스트 재시작/OFF·회수를 합성 작업으로 검증한다. 실제 설치 CLI/모델·개인 프로젝트·외부 서비스/OS 보안/계정·배포/push/PR은 여전히 실행하지 않는다. 폰의 Ploc 앱 밖 개인 화면/카메라 원영상은 수집하지 않고 관련 없는 앱 데이터·설정을 바꾸지 않는다.

현재 checkout의 누적 소스/문서/합성 fixture를 checkpoint commit한다. 기존 G0~G5 결과는 [정본](../m7-mobile-workspace-implementation.md), 새 실기 결과는 별도 G6 검증 기록에 실제 수행 범위만 작성한다. 구현·검토 맥락이 길게 누적된 경계여서 커밋 뒤 같은 프로젝트/local/xhigh 새 채팅에 인계하고 원 채팅은 구현을 멈춘다. 정확한 컨텍스트 비율은 조회하지 못해 주장하지 않는다.

2026-10-30 **새 Mac 연결 작업 공간·Android LAN 공유의 G0~G5 코드·합성 검증을 완료했다.** [구현/실제 검증 정본](../m7-mobile-workspace-implementation.md)·[REMOTE-029](decisions.md#remote-029-새-연결-작업-공간과-android-영속-접수-조회)를 따른다. Phase0 뒤 runtime/pairing/Android worker3개를 같은 checkout에서 독립 병렬 수행하고 owner가 Mac 단일 엔진·등록/공유/기기별 권한 UI를 통합했다. 기존 저장소를 이전하지 않으며 새 Codex 단일 작업만 지원한다. 영속 pending은 본문/secret 없이 조회만 복구한다. **G6/native UI·폰/Keystore/LAN·설치 CLI/모델·개인 프로젝트·서비스/배포/Git는 미실행**이다. 루트 Swift415 집계(실제CLI2 skip)·최종 owner12·pairing34·Android62+20·Python120(2 skip)+driver2·iOS25, TLS loopback 효과1/모델0, release/로컬 strict 서명·minos14.0·문서/ctx/공백/기존 변경 보존을 확인했다. 최초 동시 Swift의 지연/전역FD/출력 timeout 실패도 기록했고 명시 --no-parallel 전체를 통과했다.

아래 10-29의 계획·구현 미착수 문구는 당시 이력이며 현재 상태를 덮지 않는다.


2026-10-29 사용자 후속: **상세 계획의 Claude 검토를 마치고 새 xhigh 세션 병렬 구현으로 인계한다.** [REMOTE-028](decisions.md#remote-028-claude-계획-검토-후-새-세션-병렬-구현)·[계획 §14](../m7-mobile-workspace-implementation-plan.md#14-claude-검토-보완과-병렬-구현-계약)·[검토 원문](../m7-mobile-workspace-claude-review.md)을 따른다. 실제 Claude CLI의 최초 READY_WITH_FIXES(P1 4건/P2)를 보완하고 **재검토 READY·구현 시작 차단 없음**을 확인했다. 추가5개(중단 권한 거절 효과0/누적quota와 응답 여유/전체 오류·접수 판정/typed admission/availability 편집 인계)는 §14.5의 Phase0 계약이다. 제품 구현·새 build/test/실기는 아직 없고50개 구현 체크박스는 미실행이다. 같은 checkout의 기존 미커밋 변경을 보존해 공통 계약 고정→독립 worker3개→owner 순차 통합을 진행한다. 원 채팅은 새 세션 생성 뒤 수정을 멈춘다.

2026-10-29 사용자 후속: **지금 Android 연결 시험이 불가능하므로 다음 개발 단위의 상세 계획만 작성한다.** [REMOTE-027](decisions.md#remote-027-android-실기-보류-중-다음-개발-단위-계획)·[구현 계획](../m7-mobile-workspace-implementation-plan.md)을 따른다. 새 연결 작업 공간의 공통 엔진/Codex 등록 실행·Mac 단일 owner·기기별 공유 권한/최종 접수 경계·기존 LAN 계약 확장·Android pending 복구를10개 순차 task로 구체화했다. 합성 G0~G5와 실기 G6는 모두 예정이며 제품 구현/새 build/test/실기는 하지 않았다. 기존 legacy/병렬·개인 기록과 모든 미커밋 변경을 보존한다. LAN 첫 출시안은 권고이며 기존 정식 원격 목표 전체를 바꾼 결정이 아니다.

2026-10-29 사용자 후속: **직전 남은 확인(실제 폰 QR 속도·초점 비교)은 일단 보류하며 Android 앱의 마켓 출시를 목표로 한다.** [REMOTE-026](decisions.md#remote-026-qr-추가-실기-보류와-android-마켓-출시-목표)를 따른다. 현재 질문은 지금 더 필요한 작업의 검토·우선순위 제안이며 제품 코드/출시 설정 변경·모델/개인 프로젝트 활성화·계정/서명 키 준비·스토어 게시를 실행하라는 승인은 아니다. 누적된 구현·검증 뒤 새 요청이 들어온 경계에서 같은 checkout의 새 채팅으로 출시 준비 검토를 인계한다. 기존 미커밋 변경과 실제 검증 이력을 보존하며, 이전 채팅은 이 인계 뒤 파일 수정을 멈춘다. Google Play를 우선 가정하되 개발자 계정 유형/개설일·출시 국가·과금·최종 제품 범위는 미확정이다.

2026-10-29 **Android 모바일 UX의 상세 설계·구현·합성 검증을 완료했다.** [상세 설계/실행 계획](../../mobile/android/UI_UX_IMPLEMENTATION.md)·[이번 실제 결과/실기 한계](../../mobile/android/IMPLEMENTATION.md#모바일-ux-상세-설계구현합성-검증--2026-10-29)·[REMOTE-025](decisions.md#remote-025-작업-목록상세와-전경-조회qr-단계-ux)를 따른다. 작업 목록+이어서 보기/상단 연결 관리·작업별 요청·원문 출력·상태별 주 행동, 단일 전경 polling/직렬화·120초 승인 deadline·secret 수명·QR 스캔 단계/시간 진단을 구현했다. pending 중 인증/단절·receipt ID/hash/run·이모지 경계 실패 회귀를 보완했다. 현재 JVM37+12 pass·87 Android task 실제 실행30초/APK/lint 오류0 경고3, UI3개×390/320dp·1.3/2.0 dark9회 pass, 실제 Mac–에뮬레이터 E2E2/자식 효과1회, Swift11 pass다. 물리 폰 카메라 속도/초점 A/B·TalkBack 음성 순서는 미검증이며 이전 PNG/loopback 기준을 개선 효과로 쓰지 않는다. 폰 화면 읽기 거부·모델/개인 프로젝트/서비스/비용/Git 보류와 기존 checkout을 보존했다. 아래 인계·미구현 표현은 당시 이력이다.

2026-10-29 사용자 요청에 따라 **추가 UI/UX·참고 서비스 검토를 마치고 새 세션의 상세 설계·구현으로 인계**한다. [최신 2차 검토·작업 순서](../../mobile/android/UI_UX_REVIEW.md)와 [REMOTE-024](decisions.md#remote-024-모바일-ux-재검토-뒤-새-세션에서-상세-설계구현)를 따른다. HAPI 공개 목록/상세와 Happy 공식 모바일/스토어 화면·Claude 복구 문서·Android 지침을 확인해 **작업 목록 기반+이어서 보기, 상단 연결 관리, 상태별 주 행동**을 추천했다. 상세 state/오류/취소·계측·검증 설계와 제품 코드 변경/속도 개선은 아직이며 새 채팅에서 구체화하고 구현한다. 현재 채팅은 인계 뒤 작업을 멈춘다. 이전 [조사·시안·기준값](../../mobile/android/UI_UX_DESIGN.md)의 Swift11·Android31+2 통과, PNG 해독 p50 2.171ms·loopback state p50 6.842ms는 보존하되 이번 재검토의 새 테스트/폰 성능으로 표시하지 않는다. 기존 미커밋 checkout과 휴대폰 화면 읽기 거부·인증/receipt·모델/개인 프로젝트·서비스/비용/Git 보류를 유지한다.

2026-10-28 **실제 휴대폰 카메라/LAN·Mac QR/기기 창의 첫 실기를 마쳤다.** SM-S908N(Android16/API36)에서 QR 표시 축소에 따른 해독 실패를 재현해 정수 픽셀 격자로 수정했고, 같은 휴대폰의 스캔·합성 요청/승인·조회 복구·회수 후 입력 차단을 사용자 조작으로 확인했다. Mac은 직접 버튼 조작과 저장소의 run1/exited·receipt2·효과1·최종 grant0을 확인했다. Swift11 통과·번들 빌드·실제 Mac 스크린샷 일반 ZXing 해독 성공, 호스트/임시 키·QR 정리를 마쳤다. [실제 근거/남은 실기](../../mobile/android/IMPLEMENTATION.md#실제-휴대폰mac-창-검증-완료--2026-10-28). 휴대폰 화면은 사용자 선택대로 읽지 않았다. 일반 앱/개인 프로젝트·영속 outbox·LTE/relay/푸시·모델/서비스/비용/Git 보류는 유지한다. 아래 10-26의 실기 미완료는 당시 이력이다.

2026-10-26 **실기 확인 준비만 재검증했으며 휴대폰·Mac 화면 검증은 미완료다.** 새 세션에서 Mac 잠금과 ADB 연결 기기 0개를 확인하고 사용자에게 기기 지정/직접 잠금 해제를 요청했다. Swift9·Android JVM31+ViewModel2 실제 재실행, APK/lint·Mac bundle·UI 진입 TLS/정상 종료를 통과했다. 제품 소스 수정 없이 [실제 결과와 재개 조건](../../mobile/android/IMPLEMENTATION.md#새-세션에서-실제-확인한-준비-상태--2026-10-26)·[실기 절차](../../mobile/android/README.md#실제-휴대폰mac-창-검증-절차)를 기록했다. 화면 도구/기기 설치·모델/서비스·commit/push/PR은 실행하지 않았다.

2026-10-26 **같은 네트워크의 회원가입 없는 Mac–Android QR·기기 인증과 실제 합성 연결을 구현했다.** 별도 `mobile/mac-pairing` 호스트가 공통 엔진을 읽고, Android는 TLS 인증서 pin·Keystore 기기 키·Mac 명시 승인·회수·receipt 조회 복구를 사용한다. [실행/실제 범위/검증](../../mobile/android/IMPLEMENTATION.md), [Mac 실행](../../mobile/mac-pairing/README.md)을 따른다. 현재 schema 6으로 Swift9·Kotlin31·ViewModel2·실제 Android 계측2 통과, 합성 자식 효과1회·재시작/회수/유실 조회 복구를 확인했다. Mac 앱 번들·native UI 진입점 TLS/정상 drain도 통과했다.

Mac 시각 검증은 잠금으로 미완료이고 실제 휴대폰 카메라·Wi-Fi/LTE·일반 앱/개인 프로젝트·relay/푸시·영속 모바일 outbox는 남는다. 실제 모델/OS 보안 설정/서비스 등록/외부 비용/commit·push·PR 없음. 병렬 Mac 채팅 종료를 확인한 뒤 이 참조만 추가했으며 기존 엔진·루트 Package·공유 fixture는 수정하지 않았다. 아래 모바일/페어링 미구현 기록은 당시 이력이다.

2026-10-25 **workspace client·정확한 paging/status·두 저장소 호환 archive를 구현했다.** 숨김 합성 모드의 기존 단일/병렬 화면은 RuntimeWorkspaceClient→RuntimeHost facade로 명령을 전달한다. 로컬 repository 등록·256 KiB byte page·scope/revision/cursor·호출별 원래 오류 ID·root/lane 단일 handshake와 실제 소유 엔진의 Quit drain을 연결했다. [실제 범위·실패·검증](../m7-a3-client-validation.md).

최종 Swift **372 집계/370 pass·실제 CLI 2 skip(211.580초), 실패 0**, Python120/118 pass·2skip(0.767초), iOS25 pass(0.005초)·SDK exit0이다. 큰 전체 snapshot 대신 원문 없는 scope/status를 사용하며 정본의 전체 목표/응답/patch를 보존한다. 합성 runtime fixture 잔존 프로세스 0이다. release 앱33.52초/helper1.03초/launcher0.06초·기존 strict 및 추가 deep/strict 서명·helper 직접 UI 의존성 0도 확인했다.

**일반 앱/개인 저장소는 legacy이고 G4 전체 gate는 열려 있다.** Mac 잠금으로 native UI 도구가 접근하지 못해 사용자에게 해제를 요청했다. 새 삭제 dialog·일반 화면·닫기/재열기·명시 Quit의 이번 native 확인은 미완료다. 자동 두 lane 시작 중 형제 출력의 revision 변경은 명시 거절·사람 재실행이며 대형 저장소 목록/선택 문서만 읽는 UI·성능도 후속이다. 아래 wire만 구현/직접 engine UI/1 MiB만 지원한다는 문구는 당시 이력이다.

2026-10-25 **고수준 단일/병렬 명령과 XPC facade의 첫 구현을 추가했다.** RuntimeOperationsHost는 로컬 repository UUID와 저장된 lane/이전 통합 index를 받으며, 호출자의 command ID/hash/scope/revision을 task/run 접수까지 전달한다. 별도 journal schema 6의 실행 없는 operation receipt·병렬 durable intent/확인과 UNKNOWN 재시도 시 재적용 0을 구현했다. [실제 범위/실패/최종 검증](../m7-a3-wire-validation.md).

최종 Swift **360 집계/358 pass·실제 CLI 2 skip(189.937초), 실패 0**, Python120/118 pass·2skip(0.784초), iOS25 pass(0.010초)·SDK exit0이다. 이전 run 경험/feedback receipt가 최신 run을 가리키는 회귀를 RED→수정해 양쪽 facade로 확인했다. quota·PTY 출력·Python RPC 준비 시점을 분리한 fixture와 초기 실패 이력은 새 검증 문서에 기록한다. 최종 release 앱15.57초/helper0.58초/launcher0.06초·기존 strict 서명도 통과했다.

추가 deep/strict 서명·helper 직접 UI 링크 0·합성 runtime root의 잔존 프로세스 0을 확인했다. 여러 실제 구현·회귀·검증을 마친 작업 경계에서 아래 ‘고수준 wire 이후 일반 UI·rollback’을 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회할 수 없어 주장하지 않는다.

일반 UI와 개인 저장소는 계속 legacy다. 현재 숨김 UI도 trusted engine API를 사용하므로 **다음은 큰 projection의 paging/summary·일반 UI/client 연결·전체 rollback/native gate**다. wire projection은 base64/envelope 포함 1 MiB 초과 시 명시 실패한다. 현재 active PID의 이전 프로세스 안내는 회귀로 수정했고 native 실제 삭제 dialog·전체 전환 gate는 아직이다. 아래 이전 wire/schema 5 문구는 당시 이력이다.

2026-10-25 **A3 출력 첫 gate를 구현·합성 검증했다.** 별도 journal schema 5의 purge/tombstone·reader lease·64 MiB/run·1 GiB/16 MiB 제어 reserve·명령/삭제 receipt 여유와 알려진 사본/cache 삭제를 연결했다. 원문/출처 hash/patch 보존·stale 저장/후속 차단·quota 후 명시 복구를 확인한다. [정확한 범위/실패/한계](../m7-a3-output-validation.md).

최종 Swift **349 집계/347 pass·실제 CLI 2 skip(186.534초)**, Python120/118 pass·2 skip(0.788초), iOS25 pass(0.006초)·SDK exit0이다. release 앱42.30초/helper1.03초/launcher0.06초·기존 strict 및 deep/strict 서명·helper 직접 UI 링크0·합성 잔존 프로세스0이다. 1/4/8 producer의 journal 승인 commit p99는 **7.193/28.053/55.193ms**, 대기 chunk peak는 32/128/256 KiB다. 전체 CLI/UI/모바일 지연이나 물리적 완전 삭제의 증명은 아니다.

**남은 작업은 고수준 single/parallel wire payload/XPC facade → 일반 UI/전체 rollback gate다.** 새 삭제 dialog의 native 조작·현재 active PID의 이전 프로세스 안내 회귀도 일반 활성화 전 확인한다. 일반 앱/개인 저장소는 계속 legacy다. 아래 schema4/출력 미구현 문구는 당시 이력이며 최신 실제 범위는 위 문서를 따른다.

2026-10-25 **A3 병렬 group/lane/integration 정본과 숨김 합성 UI를 구현·검증했다.** `RuntimeParallelEngine`과 주입한 `ParallelManifestStore`가 공통 host/journal의 stage·revision·event, 독립 lane 실행/확인·통합/이전 검토·전체 multi-store import/hash/정렬 lock·새 경로 호환 archive를 소유한다. 별도 journal만 schema 4이며 일반 앱/개인 저장소는 기존 경로다. [실제 범위/실패/최종 결과](../m7-a3-parallel-validation.md).

큰 binary patch의 wire 한도 혼용·다른 lane 이벤트 제거로 생긴 terminal sequence gap·동시 lane 검증·worktree 권한 문제를 재현해 보완했다. 최종 Swift **333 집계/331 pass·실제 CLI 2 skip(207.086초)**, Python120/118 pass·2 skip(0.767초), iOS24 pass(0.006초)·SDK exit0, release 앱40.02초/helper1.05초/launcher0.06초·strict 서명·helper UI 직접 링크0이다. 기존 PTY partial 시험의 무관한 지연 출력을 제거한 뒤 같은 UNKNOWN/재전송0 회귀 5회와 전체를 통과했다. native 두 lane 승인/실제 PTY `END`·통합/검토/이전 기록·같은 PID/run3 재열기·Quit 후 앱/자식0을 확인했다.

**A3 전체/일반 전환 gate는 아직이다.** 고수준 wire/XPC facade·출력 purge/tombstone/읽기 lease·총 1 GiB/control reserve/부하 지연과 전체 rollback/일반 UI gate가 남는다. archive는 원래 worktree 절대 경로를 보존하며 자동 downgrade가 아니다. native에서 현재 run PID에도 ‘이전 CLI 프로세스’ 안내가 붙는 기존 UX를 관찰했으며 일반 활성화 전 회귀가 필요하다. 아래 단일만 구현/병렬 차단 문구는 당시 이력이다. 여러 구현·실패 경계·네이티브 검증을 마친 작업 경계에서 새 채팅으로 남은 요청을 이어간다. 정확한 컨텍스트 비율은 조회할 수 없어 주장하지 않는다.


2026-10-25 **A3 첫 단위인 단일 작업의 숨김 합성 UI를 엔진 정본에 연결했다.** RuntimeWorkspaceEngine이 실행·저장·정확한 재개/검토/수정·Git/경험·workspace lease·종료를 소유한다. 별도 journal만 schema 3으로 이전했고 단일 tasks.json 불변 import/hash/lock·DB/marker 재조정·새 경로 호환 export를 구현했다. 새 로그/승인/TerminalView projection과 입력 lease 경합을 검증한다. [실제 범위/실패/검증](../m7-a3-workspace-validation.md).

준비 대기 중 원본 변경·이전 터미널 callback의 새 lease 입력·승인 대기 로그 누락·승인 taskID 불일치를 assertion RED→최소 수정→같은 회귀 통과로 고정했다. Claude snapshot은 4096 byte 미리보기이며 task 정본에는 정확 cursor에서 읽은 전체 응답(합성 100000 byte)을 저장한다. 최신 전체 Swift는 **323개 집계/321 pass·2 live skip(138.171초)**이고 Python 120개/118 pass·2 skip(0.781초), iOS 23 pass(0.005초)·SDK exit 0이다. 최종 release 앱/helper/launcher·기존 ad-hoc strict 서명, helper 직접 UI 링크 0, 합성 native 승인/닫기 요청·재열기/자동 PTY/실제 END 입력·명시 Quit 수거도 확인했다. 최초 native 준비 중 attach 오류는 지연 auth 회귀로 재현해 수정했고 재빌드 뒤 같은 화면에서 검증했다. 세부는 새 검증 문서를 따른다.

**A3 전체/G4a·G4b gate와 개인 저장소 전환은 미완료다.** 일반 앱은 legacy 경로를 유지하고 숨김 옵션에서는 병렬 화면을 차단한다. 다음은 고수준 wire/XPC façade·병렬 group/lane/integration 정본과 multi-store import/rollback·출력 purge/총 예산이다. 창 닫기 유지/명시 Quit drain은 숨김 in-process 경로이며 앱 완전 종료 뒤 유지나 잠금/잠자기를 보장하지 않는다. 아래 A2 이후 기록은 당시 이력이다.

2026-10-25 **A2 Claude engine-owned PTY와 TerminalView projection을 합성 경로에 구현했다.** 정확한 session UUID/응답 cursor를 GO 전 저장하고 auth/settings/ReviewSandbox·현재 cursor 뒤 응답 읽기를 보존한다. actor가 실제 PTY/단독 입력 lease/sequence·최종 syscall을 소유하며 raw 키를 구조화 승인으로 노출하지 않는다. 연결별 회수·부분 입력 UNKNOWN·replay DSR/DA/resize/clipboard/link 효과 0·SIGINT 무시/자식 잔존·저장 실패·재진입 경합을 회귀로 확인했다. [실제 범위/실패/검증](../m7-a2-claude-validation.md).

이번 최종 Swift 전체는 **311개 집계/309 pass·2 live skip(115.648초)**, 새 PTY/화면/연결 회귀는 14개 함수다. Python 118 pass·2 skip(120개,0.758초), iOS 23 pass(0.005초)·iOS SDK exit 0과 합성 프로세스 잔존 0을 확인했다. release 앱/helper/launcher build·기존 로컬 ad-hoc/strict 서명·문서/맥락/공백 검사도 통과했다. 세부는 새 검증 문서를 따른다.

일반 앱의 AgentWorkspaceModel/ParallelWorkspaceModel과 개인 저장소는 **아직 이전하지 않았다.** 다음은 A3 실행/저장/승인 정본·새 projection 연결·Codex assistant reset/item metadata·legacy import/hash manifest/단일 writer/rollback·출력 purge/전체 예산이다. Claude snapshot 응답은 4096 byte 미리보기이며 전체 응답 원문과 정확한 cursor를 보존한다. A3에서 미리보기를 전체 응답으로 사용하지 않는다.

PTY 구현과 여러 실패/경합·검증을 마친 작업 경계에서 새 채팅으로 남은 A3 요청을 인계한다. 정확한 컨텍스트 비율은 조회할 수 없어 주장하지 않는다. 같은 checkout의 미커밋/untracked 전부와 기존 서비스·실제 모델·개인 데이터·외부 비용·계정/보안·Git 보류를 유지한다. 아래 ‘Claude PTY 이후 A3’가 최신 인계다.

2026-10-25 **A2 Codex headless provider를 별도 합성 경로에 구현·검증**했다. 한 provider actor가 RPC·scope/승인 registry·실제 stdio/송신 큐/최종 syscall을 소유한다. 정확한 session ID 저장 후 turn/start, 구독/read-only/MCP·running turn 방어, 만료/명시 interrupt, provider item 근거 observed, 실행 중 output event 저장을 연결했다. turn 응답 전 승인 노출과 승인 대기 중 출력 누락을 assertion RED→수정→같은 회귀 통과로 고정했다. 실제 stdin 부분 쓰기 뒤 UNKNOWN·재시작 replay 0도 확인했다. [구현/실패/실제 결과](../m7-a2-codex-validation.md).

이번 실제 검증: **Swift 297개 집계/295 pass·2 live skip(110.154초), Python 120개/118 pass·2 skip(0.794초), iOS 23 pass(0.005초)·iOS 17 Simulator SDK exit 0, release 앱/helper/launcher·로컬 strict 서명 통과**다. 새 Codex suite는 11개 함수이며 전체 안에서 7.937초다. 합성 fixture/test 프로세스 잔존 0. 기존 앱 CodexSession/RPC/Claude PTY와 개인 저장소는 전환하지 않았다. 다음은 **Claude engine-owned PTY → A3 단일/병렬 UI·저장 정본·legacy import/rollback**이다. 출력은 현재 text delta event이며 assistant reset/item metadata UI projection·purge/전체 예산도 남아 있다.

여러 단계의 실제 Codex 구현·경쟁 조건 재현·전체 검증을 마친 작업 경계에서 새 채팅에 남은 요청을 인계한다. 정확한 컨텍스트 비율은 조회할 수 없어 주장하지 않는다. 아래 ‘Codex provider 이후’ 최신 인계가 우선이며 과거 ‘Codex 미이전’은 당시 상태다. 같은 checkout의 모든 기존 변경과 실제 모델/개인 데이터/서비스/계정·보안/외부 비용/commit·push·PR 보류를 유지한다.

2026-10-25 **A2의 승인 첫 단위와 독립 iOS 합성 클라이언트를 구현**했다. full scope/typed wire ID·durable pending/claim/receipt·원본 target hash·최종 writer 재검사·부분 전달 UNKNOWN·secret 비저장·재시작 무효화·저장 오류 중 drain을 추가했다. 실제 allowlist 합성 자식 stdin/결과 파일의 1회 효과를 확인했다. 새 승인 집중 17개 통과(최종 0.626초), 최종 Swift 전체 286개 집계/284개 통과·실제 CLI 2개 skip(123.695초), Python 120개 실행/118개 통과·2개 skip(1.196초), iOS 코디네이터 재검증 23개 통과(0.006초)·iOS 17 Simulator SDK 계약/client/SwiftUI/예제 컴파일 exit 0이다. release 앱/helper/launcher·기존 로컬 ad-hoc/strict 서명·runtime 직접 UI 의존성 0도 확인했다. [실제 범위/실패 재현/검증](../m7-a2-approval-validation.md)을 따른다.

**CodexSession/RPC 전체 headless 이전·Claude PTY·A3 단일/병렬 UI·개인 저장소 이전은 아직 아니다.** 현재 앱은 기존 실행/저장 경로를 유지한다. iOS는 같은 DTO/fixture를 참조한 UI 라이브러리·예제 App 소스·메모리 합성 transport이며 relay/E2EE/grant/실제 Mac 연결은 없다. [iOS 실행/검증](../../mobile/ios/README.md). Android·Kotlin 우선을 유지하고 iOS 전용 subagent 1개가 독립 디렉터리만 구현했다. 원문 DB/JSON·기존 미커밋 변경과 서비스 전용 보류를 보존했다.

여러 승인/저장/종료 실패 보완과 iOS 통합 검토가 누적돼 검증된 작업 경계에서 작은 문서 인계로 다음 채팅에 A2 나머지→A3를 넘긴다. 정확한 컨텍스트 비율은 조회할 수 없어 주장하지 않는다. 아래 ‘A2 승인 이후’ 인계가 우선이며 이전 ‘새 소스 없음’ 문구는 인계 당시 이력이다.

2026-10-25 후속 직접 요청: “좋아, 다음 단계인 CLI 어댑터·승인·앱 UI 이전을 이어서 구현해줘. 실제 모델 호출 없이 합성 테스트로 검증하고, 새 세션이 필요하면 인계해서 진행해줘. 만약 ios도 병렬 작업 가능하면 병렬로 개발해줘도 좋아.” **A2/A3 실제 구현·합성 검증 재개가 명시 승인됐다.** Android·Kotlin 우선은 유지하며, 독립 작업으로 분리 가능한 iOS 클라이언트 개발의 병렬 agent 실행은 이번 요청에서 조건부 허용됐다. 이전 인계의 일괄 병렬 금지를 iOS 독립 작업에도 다시 적용하지 않는다. 외부 AI 리뷰·실제 모델·개인 데이터 전환·서비스 설치·외부 배포/요금·보안/계정 설정·commit/push/PR의 보류는 유지한다.

이전 A1 구현·실패 보완·전체 검증으로 대화가 길어져 작업 경계에서 같은 checkout의 새 채팅으로 인계한다. 정확한 컨텍스트 사용률은 조회할 수 없어 비율을 주장하지 않는다. 원 채팅은 이번 요청을 맥락 문서에 기록한 뒤 소스 구현을 멈춘다. 수신 채팅은 아래 ‘CLI·승인·UI 이전’ 인계를 읽고 계획만 작성하거나 같은 방향 승인을 다시 요구하지 말고 실제 구현을 이어간다. 이번 후속 요청에서는 A2/A3/iOS 소스 수정·새 회귀 실행이 아직 없다.

2026-10-25 요청에 따라 **인증서 없는 앱 내부 공통 엔진 우선으로 계획을 변경하고 A1 첫 단위를 구현**했다. 사용자는 자체 모바일을 **Android·Kotlin 우선**으로 선택했다. `InProcessRuntimeHost`가 별도 합성 SQLite journal·명령/receipt/revision/event·GO 전 저장·중단/drain·재시작 UNKNOWN을 소유한다. [실제 범위/검증/다음 단위](../m7-a1-inprocess-validation.md), [변경한 계획 A1~S](../m7-r1-implementation-plan.md)를 따른다. 최종 Swift 전체 269개 집계 중 267개 통과/2개 skip(127.859초), 집중 36개 통과·Python 118개 통과/2개 skip(120개 실행), release 앱/helper build·ad-hoc/strict 서명·UI 직접 의존성 0·문서/맥락/공백 검사를 확인했다. 서비스 등록·실제 CLI/모바일 성공을 뜻하지 않는다.

기존 앱 UI/Codex/Claude 실행·개인 DB/JSON은 아직 새 엔진으로 전환하지 않았다. 자체 모바일/페어링·암호화 중계도 미구현이다. 다음은 A2 제공자 어댑터·구조화 승인/출력/복구 → A3 단일/병렬 UI·저장/앱 수명 전환이다. 앱 내부 구현에 기존 G0.5 인증서/live gate를 다시 적용하지 않는다. 후속 서비스 S의 서명/등록 gate·보류와 기존 결과는 보존하며 실제 CLI/모델·개인 데이터 전환·외부 서비스/비용·보안/계정 설정·commit/push/PR은 실행하지 않았다. 같은 checkout의 기존 미커밋 변경을 보존하고 병렬 agent/외부 AI 리뷰 없이 수행했다.

아래의 G1 보류/인증서 선행 문구는 당시 서비스 경로의 이력이다. 현재 앱 내부 방향과 실제 구현 범위는 위 최신 상태를 우선한다.

2026-10-24 최신 요청의 **P2 재검토와 허용된 다음 보완을 완료**했다. 새 checkout의 `.build` 부재로 lock/preflight 진입 실패, 최초 소유권 확인 뒤 교체된 디렉터리를 삭제 대상으로 수용하는 P2 2건을 합성 재현했다. 결과를 먼저 알린 뒤 기존 P2 범위에서 고정 회귀·최소 수정했다. 이번 Python 전체 120개 실행 중 118개 통과/2개 skip·Swift bootstrap/익명 drain 집중 19개 통과다. [최신 결과·모바일 상태](../m7-r1-g05-validation.md)를 따른다. 같은 checkout에서 순차 수행했고 기존 변경은 보존했다. 자체 모바일/중계/페어링(R2/R3)은 미구현이며 R1 G0/G0.5 기반만 있다. 인증서·실제 등록·G1 보류는 유지한다. 아래 전체 Swift/release 결과는 이전 작업의 검증이다.

2026-10-24 새 채팅에서 남은 **P2 F3~F7 수정·무등록 검증을 완료**했다. cleanup의 관측/기록/취소 오류와 해제를 분리하고, 현재 helper lifetime/실제 ACK 대응·atomic evidence/손상 원문 보존·부분 파일 제거 체크포인트·엄격한 응답 schema를 보완했다. 최신 전체 Python 116개 중 114개 통과/2개 skip, Swift 252개 집계 중 250개 통과/2개 skip·실패 0을 확인했다. release/문서/종료 확인과 실패 재현 세부는 [최신 G0.5 기록](../m7-r1-g05-validation.md)을 따른다. 같은 checkout의 기존 변경을 보존했다. 실제 서비스 등록/해제·인증서 준비·G1 보류는 유지하며 다음 live 단계는 사용자 재개 요청 이후다. 아래 P1 및 인계 기록은 당시 이력이다.

2026-10-24 최신 구현 요청으로 controller 소유 프로세스의 timeout/중단 수거와 등록 응답 오류 뒤 cleanup 책임을 수정하고, 같은 fixture를 사용하는 실제 익명 XPC drain 시험을 추가했다. 실패 재현→수정 후 집중 검증과 최종 전체 Swift 250개 통과/2개 skip(집계 252)·Python 83개 통과/2개 skip(85개 실행), release fixture/앱/helper 빌드를 확인했다. [최신 G0.5 기록](../m7-r1-g05-validation.md)에 범위를 구분했다. 소유 child 수거 단언·전용 label/시험 프로세스·spike 파일 부재를 확인했다. 실제 서비스 등록·인증서 준비·G1 보류는 유지하고, 아래 ‘보완 미구현’은 이전 검토 시점이다.

2026-10-24 추가 요청으로 인증서 없이 가능한 G0.5 검증 범위를 [정본](../m7-r1-g05-validation.md)에 정리하고, 새 채팅 두 개에서 독립 작업을 병렬 완료했다. [최종 회귀](../m7-r1-g05-offline-regression.md)는 Swift 247개 통과/2개 skip·Python 73개 통과/2개 skip·실패 0이다. [harness 검토](../m7-r1-g05-offline-audit.md)는 모의 관찰 50건에서 P1 2건/P2 5건의 보완점을 기록했다. 우선 후보는 controller timeout 수거와 등록 응답 오류 시 cleanup 보장, 이후 익명 XPC drain 시험 seam이다. 수정 구현은 하지 않았으며 공유 소스/테스트를 보존하고 보고서만 추가했다. 실제 서비스 등록과 G1 보류는 유지한다.

2026-10-24 사용자 선택: **인증서 준비를 지금 보류한다.** 이에 의존하는 G0.5 실제 등록/재등록·drain ACK 검증도 사용자의 재개 요청 전까지 보류한다. 현재 수정사항·검증 결과를 보존하고 G1로 넘어가지 않는다.

2026-10-24 G0.5 후속 수정: 기존 Apple 발급 identity의 서명 사전 검사, 명시 rg 경로/자식 PATH·누락 실패, client drain ACK 단언을 추가했다.
실제 bundled rg 경로의 로컬 탐색 성공과 누락/상대 경로 실패를 확인했다. **유효 코드 서명 identity 0개로 실제 LaunchAgent 재등록·수정 drain ACK는 미실행이며 G0.5 gate는 미통과다.**
실제 prepare는 등록 전에 실패했고 새 시험 root/번들 생성 0·정확한 label/시험 프로세스 부재를 확인했다. 사용자의 Apple Development identity 준비가 다음 필수 단계다. [최신 근거·재개 명령](../m7-r1-g05-validation.md)을 따른다.
이번 전체 Swift 248개 통과 뒤 FIFO 보완의 최신 집중 22개 통과, Python 75개 실행/2개 skip, 최신 release 빌드·서명 검사를 확인했다. 최종 전체 249개 또는 실제 drain ACK 통과로 확대하지 않는다.
전용 등록/합성 검증/해제는 최신 요청에 계속 포함한다. 신규 인증서 발급·계정/신뢰 설정 변경은 자동 수행하지 않았다. G1 이후·모델 호출·개인 데이터 전환·보안 우회·commit/push/PR은 하지 않는다.

2026-10-22 G0.5 전용 합성 등록·서명·환경 시험을 2회 수행하고 모두 해제·정리했다. **G0.5 gate는 미통과이며 G1 이후를 보류한다.**
1차에서 프로세스 간 양방향 서명·UID 비교·다른 client/앱 재빌드 거절·true 실행을 확인했으나 drain ACK가 유실됐다.
응답 순서를 수정한 2차는 register/status `enabled` 이후 OS `Launch Constraint Violation`으로 helper 기동 자체가 차단됐다. 이 환경의 ad-hoc 재등록 안정성은 미확정이다.
git/node 탐색 성공·rg 부재, Swift 전체 245개 통과·Python 68개 실행/2개 skip을 확인했다. 마지막 서명·검증과 세부 미실행은 [G0.5 실제 결과](../m7-r1-g05-validation.md)를 따른다.
두 실행 모두 unregister `notRegistered`·label/프로세스 잔존 0·전용 root/번들 제거를 확인했다. BTM의 과거 항목/OS 진단 기록을 초기화하지 않았다.
기존 앱/개인 저장소·DB·M1~M6/G0 변경을 보존했고 모델 호출·설정 변경·commit/push/PR 없이 이번 G0.5 범위에서 멈춘다. 아래 인계 전 상태는 과거 이력이다.

2026-10-22 사용자 후속 요청 “좋아 다음 작업 이어서 해줘. 새 세션 필요하면 열도”에 따라 **G0.5 합성 등록·서명·환경 spike**를 다음 작업으로 진행한다.
직전 결과에서 안내하고 [G0 기록](../m7-r1-g0-validation.md#미실행과-다음-단계)에 준비한 전용 시험 등록/해제 범위의 진행 승인이다. OS의 별도 사용자 허용은 직접 선택해야 한다.
긴 G0 구현 세션의 작업 경계에서 같은 checkout의 새 채팅으로 인계한다. 이 시점에는 G0.5 코드/등록 실행은 아직 없으며 원 채팅은 인계 문서 저장 후 구현을 멈춘다.
아래 G0.5 승인 전 표기는 당시 이력이며, 최신 인계의 허용 범위와 제한을 우선한다.

2026-10-22 후속 요청의 **M7-R1 G0 무모델 실행 기반**을 같은 checkout에 구현했다.
RuntimeHost/최소 coordinator·동일 프로세스 익명 XPC·단일 writer·C launcher readiness/GO·합성 stdio/PTY를 추가했다.
기준선 Swift 227개, 새 집중 테스트 15개, 최종 순차 전체 242개 통과(실제 구독 2개 skip). [G0 실제 결과·범위](../m7-r1-g0-validation.md)를 따른다.
서비스 단독/release 앱 build·helper/앱 서명·직접 UI 의존성 제외와 shell/ctx/공백 검사를 통과했다.
앱 실행·개인 저장소/DB는 전환하지 않았다. G0.5 등록/서명/환경 spike는 별도 승인 전이며 G1 이후 이전·모델 호출도 미착수다.
아래 구현 미승인/보류·새 세션 인계 표기는 당시 이력이다.

2026-10-22 사용자 요청으로 [M7-R1 상세 설계](../m7-r1-runtime-design.md)와 [실행 계획](../m7-r1-implementation-plan.md)을 작성했다.
R0 실기·합성 13개·고정 버전 대조군·Orca 정적 분석을 구분하며 LaunchAgent/XPC·단일 소유권·세대/승인·journal/UNKNOWN·기존 앱 전환·등록/rollback·G0~G6 gate를 구체화했다.
사용자의 문서 전송 승인 뒤 로컬 Claude 1턴 검토를 완료하고 Bridge completed/원문을 확인했다. 판정은 revise, P1 4건·P2 4건을 판단해 설계/계획을 보완했다. [검토·반영 기록](../m7-r1-claude-review.md)을 따르며 수정본 재검토/구현 승인을 뜻하지 않는다.
G0.5 조기 등록 spike·writer actor 내부 최종 검사·민감 출력 purge/백업 제외·고아/legacy 감지·G4a/b 분리를 추가했다. 제품 구현·서비스 설치·R1 CLI 실기·commit/push/PR은 하지 않았다.

2026-10-22 M7-R0 후속으로 무모델 합성 transport 13개와 Codex 0.163.0·Claude 2.1.306 대조군 각 1턴을 확인했다.
정확한 응답·정상 종료·실행 전후/최종 지문 일치와 소유 CLI/probe/caffeinate 종료를 확인했다. 제품 코드는 수정하지 않았다.
사용자가 Orca 코드 분석을 제안해 재잠금 요청을 취소했고 잠금 후 반복은 미실행으로 남겼다. 지금 Mac/휴대폰 조작은 필요 없다.
Orca 고정 소스/테스트 18개에서 중복 claim·현재 세대·journal receipt·UNKNOWN·재접속/attach 처리를 대조했다. 소스는 1.4.214, 설치 앱은 1.4.224이며 외부 테스트는 실행하지 않았다.
합성 guard·정적 분석을 제품 E2E 방어 성공으로 확대하지 않는다. 기존 1차 실기와 함께 R1 상세 설계의 입력으로 사용하며 구현은 계속 보류한다. [후속 근거](../m7-r0-validation-results.md#2026-10-22-후속--합성-승인-검증과-고정-버전-반복).

2026-10-21~22 사용자 요청의 M7-R0 1차 핵심 실기를 종료했다. 제품 구현은 하지 않았다.
잠금 확인 뒤 두 원본 CLI의 새 프로세스/세션·실제 승인 거절/1회 허용·정확한 ID 재개와 모바일 30초 단절 후 출력 복구를 각각 1회 확인했다.
사용자는 마지막 응답까지 Mac 잠금 유지·로컬 입력 미사용을 확인했다. 기존 Orca가 부모/transport로 남아 있어 서비스 독립성은 미검증이다.
Orca 모바일 직접 Claude 시작과 Codex 모바일 셸 명령 시작도 확인했다. Codex 에이전트 선택 메뉴는 미확인, 기본 Claude bypass는 승인 근거에서 제외했다.
실행 도중 재부팅/임시 root 유실·CLI 버전 차이·빈 승인 입력을 성공으로 합치지 않았다. 소유 CLI/probe와 임시 caffeinate 종료를 확인했다.
[R0 결과·한계·후속](../m7-r0-validation-results.md)을 따른다. 늦은/중복 승인·고정 버전 추가 반복이 남아 전체 R0 체크는 열어 둔다.
아래 문서 승인 시점 상태는 과거 이력이다. R1~R4 구현은 아직 승인/착수하지 않았다.

2026-10-21 모바일 원격 작업 설계와 M7-R0~R4 로드맵을 사용자 승인으로 문서 반영했다.
한 번 연결한 휴대폰의 LTE/5G 새 세션·양방향 리뷰/수정·다른 제공자 구현 인계·로그인 후 잠긴 Mac 실행이 목표다.
Mac 사용자 실행 서비스/암호화 중계/기기 grant를 분리한다. [설계/조사](../remote-access-design.md), [R0 실행 계획](../remote-access-validation-plan.md)을 따른다.
당시 승인은 문서/계획만이었고, 당시 작업에서는 구현·probe/실제 구독 호출·잠금/휴대폰 조작·서비스 설치를 하지 않았다.
다음 신규 실행 후보는 Orca 기준선과 독립 CLI/PTY를 구분하는 R0다. 기존 M5/M6 후속·M4 사람 가치·M0 배포 인증은 별도로 유지한다.
이번 문서 검증은 shell 구문·ctx 상태·diff 공백과 9개 문서의 내부 링크 143개/코드 fence 검사를 통과했다.
Swift/Python 테스트·앱 빌드·실제 CLI/모바일 검증은 이번 원격 문서 작업에서 실행하지 않았다.

2026-10-18 사용자 승인으로 M1 로컬 CLI 실행·검토를 구현했다. Codex app-server의 앱 승인과 Claude 원본 CLI 터미널을 연결했다.
작업/실행/정확한 세션 ID·실행 전/현재 Git 변경을 보존하며 중단·명시적 재개·결과 미확인 복구를 제공한다.
두 제공자의 실제 구독 합성 시작/재개와 Claude `.app` 승인/중단을 확인했다. [M1 구현·검증·제한](../m1-implementation.md)을 따른다.
기존 구독 확인 없이 실행하지 않으며 API 과금 경로로 자동 전환하지 않는다.
2026-10-20 M2의 양방향 구현→검토→원래 세션 수정과 자동 맥락 구성을 구현했다.
Claude 구현·수정은 기존 CLAUDE.md·skills·MCP·hooks를 사용하고, 검토는 읽기 전용/도구 제한을 적용한다.
[M2 계약·검증·제한](../m2-implementation.md)을 따른다.
M3의 응답 기반 경험 초안·사용자 확인/수정·같은 프로젝트 다음 작업의 조건부 재사용을 구현했다.
별도 요약 호출 없이 출처를 연결하고 제안/제외·도움 여부·판단 수정을 작업 안에서 제공한다.
Swift 168개·Python 63개 통과/2개 skip·release 앱과 합성 Claude→Codex 초안/재사용 흐름을 확인했다.
[M3 계약·검증·제한](../m3-implementation.md)을 따르며 실제 성장/대체 가치(M4)와 유료 배포 인증은 별도다.
2026-10-20~21 M4 1차로 작은 실제 코드 프로젝트의 구현→검토→수정과 다음 작업 경험 전달을 앱에서 점검했다.
검토 응답 전달 누락·결과 가독성·출처 왕복 입력 유실·재시작 뒤 프로젝트 재입력을 개선했다.
최종 Swift 177개·Python 63개 통과/2개 skip·release 앱/서명과 작은 프로젝트 16개 테스트 독립 통과를 확인했다.
[M4 관찰·검증·남은 사용자 검증](../m4-validation.md)을 따른다. 에이전트 조작 파일럿이며 실제 사람의 부담/성장·대체 가치는 미완료다.
배포 판단은 [M0 조건](../m0-runtime-validation.md)을 따른다.
2026-10-21 사용자 승인으로 M5 worktree 격리·Codex/Claude 병렬 실행·별도 통합 검토를 구현했다.
작업별 세션/승인/경험 저장소, 확인한 결과의 불변 patch, 충돌 수동 해결, 통합 취소/새 공간 복구를 연결했다.
최종 Swift 202개·Python 63개 통과/2개 skip·release 앱 빌드/서명 검증 통과.
원본 자동 반영·commit·공간 삭제는 하지 않는다. [M5 계약·검증·제한](../m5-implementation.md)을 따른다.
네이티브 화면/실제 구독 병렬 검증은 Mac 잠금으로 미완료다. M4 사람 사용 검증을 대체하지 않는다.
2026-10-21 UI 비교·Claude 제안 교차 검토 후 M6-A 상태/다음 행동·비활성 이유·Claude 단일 입력/종료 확인·통합 재구성 진입점을 구현했다.
Swift 1차 207개·로컬 후속 검토 보완 208개 통과. Python 1차 63개 통과/2개 skip·release 앱 빌드/서명 검증 통과.
[M6-A 계약·검증·남은 화면 확인](../m6a-implementation.md)을 따른다. 당시 보류했던 화면 검증은 후속 사용자 요청으로 해제해 U1/U2 합성 화면을 확인했다. 전체 실제 구독/사람 사용 검증은 남아 있다.
로컬 후속 검토에서 이전 PID에 의한 통합 검토 무반응을 수정했다.
2026-10-21 로컬 Claude가 Cross Review Bridge 요청 `20efafdb-02aa-43de-a281-2667062bf87f`를 완료했다. 별도 소스 첨부 CLI 호출은 실행하지 않았다.
Claude는 Swift 208개 통과를 보고했으며 F1(Medium)·F2~F5(Low 범주)와 미검증 U1/U2를 제시했다. 이는 리뷰 보고이며 재현·수정 완료가 아니다.

### Claude M6-A 로컬 피드백 반영 — 2026-10-21

- 새 세션에서 위 Bridge 요청의 `completed` 상태와 `claude-code-local` 원문을 직접 확인했다. 새 모델 호출·소스 외부 전송 없이 로컬 코드만 수정했다.
- F1: 선택 작업의 모든 실행 PID로 재개·검토를 차단하고 단일/병렬 화면에 이유를 연결했다. F2: 명시적 변경 갱신은 실행이 없는 최신 기록에만 허용하고 수집 중 새 실행·통합을 막는다. 과거 `after` 근거는 보존한다.
- F3: 세션 ID·실행 제한을 반영해 재개 안내를 분기한다. F4: 복구한 저장 오류의 원인/표시 문구만 해제하며 이후 일반 실행 오류는 유지한다. F5: 병렬 기록 재읽기 버튼은 저장 기록 문제에만 표시한다.
- F1~F4의 실패→통과 회귀 재현과 병렬 PID 안내를 포함한 새 테스트 8개를 추가했다. 최종 `swift test` 216개 통과. 실제 구독 테스트는 기본 비활성이다. Python은 수정 범위 밖이어서 재실행하지 않았다.
- release 최종 빌드/서명과 맥락 검증 결과는 [M6-A 결과](../m6a-implementation.md)를 따른다. U1(이전 통합 검토 접근)·U2(PID 재사용/권한)는 backlog에 남겼으며 네이티브 재현은 하지 않았다.
- 기존 M1~M6 미커밋 변경은 보존했다. commit/push/PR/배포·DB migration·계정/전역 설정 변경은 없다. 이 단계 당시 화면 검증은 사용자 요청으로 보류했다.
- Swift/Git fixture는 `env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all swift test`, release는 같은 env의 `bash scripts/build-macos.sh`를 사용한다. 샌드박스 안 첫 Swift 시도는 기본 컴파일 캐시 쓰기 권한으로 중단되어 승인된 로컬 실행으로 검증했다.

### U1/U2 코드·화면 후속 — 2026-10-21

- U1은 재구성 뒤 이전 검토 접근 경로가 없음을 확인해 보존 경로에서 읽기 전용 기록 창을 연결했다. 응답·로그·저장된 Git 변경을 열며 손상/빈 기록과 출처 불일치를 처리한다.
- U2는 선택 JSON 시작 시각으로 PID 재사용을 구분하고 EPERM/식별 실패를 차단한다. 기존 JSON은 호환하며 시작 정보 없는 생존 PID는 보수적으로 막는다. PID와 ‘이전 PID 다시 확인’을 표시하며 자동 종료·기록 삭제·강제 해제는 하지 않는다.
- 새 회귀 6개와 기존 CLI 시작 시 식별 정보 보존을 검증했다. 최종 Swift 순차 222개·release 빌드/서명 통과. 병렬 전체의 기존 burst 테스트 1회 timeout과 단독 통과를 구분하며 [M6-A U1/U2 결과·한계](../m6a-implementation.md)를 따른다.
- 사용자가 화면 검증 보류를 해제했다. 개인 DB와 분리한 합성 임시 저장소에서 이전 검토 응답/당시 diff 열람, 생존 PID 차단, 시작 시각 불일치 시 오차단 해제, 합성 프로세스 종료 후 재확인을 실제 UI로 확인했다. 실제 구독의 전체 병렬 흐름·1280×800·사람 사용 검증은 미완료다.
- 첫 전체 실행에서 기존 fixture가 PID만 교체하고 시작 정보는 유지해 새 경계가 PID 재사용으로 판정했다. 이 실패 경로에서 실제 Codex의 합성 통합 검토 turn이 1회 시작되고 중단된 것을 로컬 메타데이터로 확인했다. fixture의 PID/시작 정보를 맞추고 관련 부정 테스트 CLI를 가짜 경로로 고정했다. 이를 의도한 실제 구독 검증으로 계산하지 않는다.
- commit/push/PR/배포·DB migration·새 의존성·계정/전역 설정 변경은 없다. 기존 미커밋 변경을 보존했다.

P1 수집 검증 도구와 D1a/D1b SwiftUI·SQLite 로컬 앱이 구현돼 있다. Codex·Claude Code JSONL 가져오기,
추출 텍스트 검색·연속 읽기·긴 메시지 전체 펼침·해시 검증 원문 이동·재시작 복원이 가능하다.
v1 원문을 보존하는 v2 migration과 리비전 선택·색인 실패 복구를 검증했다.
2026-10-07 당시 Swift 119개(화면 모델 7개 포함)/Python OS·helper 통합 포함 65개 및 release 빌드 통과.
D1a는 `fd0ab12`에 커밋했고, D1b의 [계약·결과](../claude-source-contract.md)를 추가했다.
D1b의 네이티브 화면 확인은 Mac 잠금으로 보류 중이다.
회고 분석·Ploc 로그인/저장·실제 원본 UI 대조·제품 가치 확인은 미완료다.

## Active Tasks

현재 작업은 위 2026-11-01 정본과 아래 현재 우선순위를 따른다. 이 절은 이전 구현 당시의 상세 이력이다.

### M7 앱 내부 엔진 — 2026-10-25

A1/A2와 [A3 단일 작업 합성 UI](../m7-a3-workspace-validation.md)를 구현/검증했다. 개인 저장소/일반 앱 모드는 유지한다. 다음은 병렬 group/lane/integration 정본·multi-store import/rollback·고수준 wire/XPC·출력 purge/총 예산이며 아래 최신 인계를 따른다.

### 새 채팅 인계 — G0.5 남은 P2 (2026-10-24)

이 인계는 수신 채팅에서 F3~F7 구현과 검증을 마쳤다. 최신 결과는 Current State와 [검증 정본](../m7-r1-g05-validation.md)을 따른다. 아래는 인계 당시 요청/제약이다.

- 최신 사용자 요청: “남은 P2도 새 채팅에서 이어서 수정하고 검증해줘. cleanup의 관측·기록 오류와 이전 helper ACK 재사용 문제부터 진행해줘.” F3/F4를 우선하고 F5/F6/F7은 이미 보완된 부분을 현재 코드로 확인하며 순차 처리한다.
- 정본: [무등록 감사 F3~F7](../m7-r1-g05-offline-audit.md), [P1/익명 XPC 최신 구현·검증](../m7-r1-g05-validation.md). 주 대상은 `tools/runtime_spike.py`, `tests/test_runtime_spike.py`; helper 세대 식별에 필요할 때만 `tests/fixtures/runtime/spike/SpikeMain.swift`와 해당 시험을 최소 수정한다. 감사 행 번호는 이전 버전이므로 현재 코드로 재확인한다.
- F3: 소유권을 검증한 전용 시험에서 관측/로그/취소 오류가 확인 가능한 해제 시도를 건너뛰지 않도록 단계별 결과를 모은다. F4: ACK를 현재 helper lifetime에 대응시키고 다른 root·같은 root 이전 helper·실패/재시도/중복 ACK를 구분한다. 실제 OS 호출은 mock이며 기존의 사용자 승인 대기는 보존한다.
- 이어서 F5 손상 evidence/나머지 오류 보존, F6 안전한 부분 제거 재시도, F7 응답 schema 나머지를 작은 회귀 단위로 처리한다. 이미 수정한 primary/cleanup 오류 group·ready Bool 검사를 되돌리지 않는다. 경로/소유권 검증을 약화하거나 오래된 ACK를 성공 근거로 사용하지 않는다.
- 실기는 금지: 인증서/키체인/계정/신뢰 변경, 실제 register/unregister·spike prepare/run/cleanup·수동 bootstrap/보안 우회·G1·실제 CLI/모델·개인 DB/원문 전환·commit/push/PR. named requirement/UID·launcher/true allowlist·무등록 익명 XPC 경계 유지. 새 worktree/fork/병렬 agent를 만들지 않는다.
- 직전 실제 결과: Swift 집계 252개 중 250개 통과/2개 skip·Python 85개 중 83개 통과/2개 skip, release fixture/앱/helper·문서/공백 검사 통과. 전용 label/프로세스/spike 파일 부재 확인. 새 P2 변경 뒤 필요한 검증을 실제로 재실행하고 생성한 소유 child/FD/임시 파일만 정리한다.

### 새 세션 인계 — G0.5 서명·rg·drain 후속 (2026-10-24)

- 인계 수신 후 위 후속 수정을 완료했다. 아래는 인계 당시 조사 범위이며, 현재 차단 조건은 Apple 발급 identity 부재다. 새 인증서를 사용자가 준비한 뒤 전용 전체 실기 및 정리 후 재등록을 검증한다. 과거 내부 drain 기록·로컬 환경 진단을 실제 ACK 성공으로 계산하지 않는다.
- 최신 요청: “남은 G0.5 문제 이어서 해결해줘. 보안 설정 우회 없이 서명 문제와 rg 탐색을 해결하고 drain 응답까지 다시 검증해줘. 새 세션 필요하면 열어도 돼.” 조사만이 아니라 최소 수정·실제 재검증·시험 해제까지 요청한 것이다.
- 정본: [G0.5 실제 결과](../m7-r1-g05-validation.md), [실행 계획 Task 0.5](../m7-r1-implementation-plan.md#task-05--합성-등록서명환경-spike-g05-별도-설치-승인), [runtime 설계](../m7-r1-runtime-design.md), decisions/backlog. 코드·git status를 다시 읽고 같은 checkout의 M1~M6/G0/G0.5 미커밋 변경을 모두 보존한다. fork·worktree·병렬 agent·commit/push/PR은 만들지 않는다.
- 코드 위치: `Sources/PlocRuntime/RuntimeDevelopmentIdentity.swift`, `RuntimeLaunchEnvironment.swift`, `OwnedProcess.swift`; `tests/fixtures/runtime/spike/SpikeMain.swift`; `scripts/validate-runtime-local.sh`; `tools/runtime_spike.py`; `tests/PlocRuntimeTests/RuntimeSigningTests.swift`. 기존 앱/PlocRuntimeService의 실행 경로는 전환하지 않았다.
- 과거 관측: 첫 등록에서 별도 프로세스 양방향 requirement·UID 비교·서명/재빌드 거절·true 실행 성공, drain 내부 기록은 있으나 ACK 유실. 응답 전 listener.invalidate를 제거한 수정본은 2차 등록 `enabled` 뒤 helper가 OS Launch Constraint Violation으로 기동 거절되어 ACK 수정 검증은 미완료다. amfid ad-hoc/unknown certificate chain 진단과 launchd 17ms 종료를 확인했고 BTM cache의 정확한 원인은 미확정이다.
- 과거 rg: 명시 PATH에서 git/node=true, rg=false. agent가 쓰던 rg는 ChatGPT 앱 bundled 경로였다. shell rc/부모 PATH를 암묵적으로 상속하거나 개인 환경 전체를 dump하지 말고, 현재 설치 경로·실제 실행 파일을 다시 조사해 명시적 탐색/설정과 누락 실패를 검증한다. 새 설치·계정/신뢰 설정 변경이 필요하면 먼저 구체안을 준비한다.
- 서명: 공식 문서·SDK·현재 로컬 코드와 진단을 근거로 원인을 좁힌다. 기존 사용 가능한 서명 방식의 적용을 검토하되 인증서/개인키를 출력·복제·외부 전송하지 않는다. BTM reset, SIP/Gatekeeper 해제, label 교체나 수동 bootstrap으로 차단을 우회하지 않는다. 새 인증서 발급·계정/전역 신뢰 설정 변경이 불가피하면 필요한 사용자 조치만 구체적으로 요청한다.
- 재검증: `.build/PlocRuntimeSpike.app`, 기존 `dev.nemory.ploc-desktop.runtime-spike` label, 새 0700 UUID 임시 root, 합성 launcher와 `/usr/bin/true` 경계를 유지한다. 수정 코드·해제 수단을 먼저 준비한 뒤 register/status/실제 handshake/거절/재빌드/drain ACK/unregister를 확인한다. requiresApproval은 사용자가 직접 선택한다. 내부 drain 기록만으로 ACK 수신을 주장하지 않는다.
- 마무리: 소유 child 수거·unregister·label/PID 소멸·해당 시험 파일 정리와 실패/미실행을 구분한다. 서비스 및 OS의 과거 BTM/진단 기록을 삭제한 것으로 과장하지 않는다. G0.5 결과 뒤 멈추고 G1을 자동 시작하지 않는다.
- 과거 검증(2026-10-22): 전체 Swift 245개, 최신 집중 18개 통과; Python 68개 실행/2개 skip; release 앱/helper 서명·shell/ctx/공백·문서 8개/링크 164개 검사 통과. 당시 label/관측 PID/runtime 프로세스 0·전용 root 3개/번들/비교 빌드 제거. 현재 상태/테스트로 재사용하지 말고 필요 범위에서 새로 확인한다.
- 로컬 근거가 남아 있으면 `.build/runtime-spike-evidence.json`, `/private/tmp/ploc-g05-run.log`, `ploc-g05-run-2.log`, `ploc-g05-startup-failure.log`를 읽는다. 임시 로그 유실은 재현 근거 부재로 기록하며 다른 앱/서비스를 변경하지 않는다.

### M7-R1 G0.5 결과 — 2026-10-22

- 전용 시험 코드·빌드/관리 harness·서명/환경 회귀를 추가했다. [검증 기록](../m7-r1-g05-validation.md)에 성공한 하위 검사, drain ACK 실패, OS 서명 기동 차단과 정리를 분리했다.
- 다음 선행 작업: ad-hoc 재빌드/재등록의 OS 제약과 안정적인 서명 방식 검토, 의존 도구 rg 탐색 정책 결정. 현재 gate를 PASS로 바꾸거나 G1로 넘어가지 않는다.
- 수정된 drain ACK·requiresApproval·다른 OS 사용자·실제 CLI/TCC/잠금은 미검증이다. 기존 체크박스/계획을 실제 결과로 대체하지 않는다.

### 새 세션 인계 — M7-R1 G0.5 합성 등록·서명·환경 (2026-10-22)

- 최신 요청: 다음 작업을 이어서 수행하고 필요하면 새 세션을 열 것. 앞서 안내한 G0.5를 진행하며 같은 checkout을 사용한다. 문서 승인만으로 되돌려 다시 묻지 않는다. 실제 OS requiresApproval이 나오면 사용자의 직접 설정 선택을 요청하고 우회하지 않는다.
- 정본: 이 문서, decisions/backlog, [G0 구현·실제 검증](../m7-r1-g0-validation.md), [실행 계획 Task 0.5](../m7-r1-implementation-plan.md#task-05--합성-등록서명환경-spike-g05-별도-설치-승인), [R1 설계](../m7-r1-runtime-design.md), [Claude 1차 검토/반영](../m7-r1-claude-review.md). 수정본 Claude 재검토는 하지 않았다.
- `superpowers:executing-plans`로 조사 → 구현 → 검증 → 해제/정리한다. 기존 M1~M6/G0와 문서 미커밋 변경을 보존하고 git status/코드를 직접 확인한다. 새 worktree/fork/병렬 agent·commit/push/PR은 하지 않는다.
- G0의 실제 결과: baseline 227개, 집중 15개, 최종 순차 전체 Swift 242개 통과/실제 구독 2개 skip. 서비스 단독/release 앱 빌드·helper/앱 서명·UI 직접 의존성 제외·C 엄격 구문·shell/ctx/공백·문서 9개/링크 195개 검사를 통과했다. 마지막 launcher/parent fixture/service 잔존 0. 이는 새 G0.5 결과가 아니다.
- G0 소스: `Sources/PlocRuntimeProtocol`, `PlocRuntime`, `PlocRuntimeService`, `PlocProcessSupport`, `PlocPTYLauncher`, `tests/PlocRuntimeTests`, `tests/fixtures/runtime-parent`. G0 listener는 동일 PID 익명 전용이며 주입 서명 정책은 실제 서명 검증이 아니다. production 우회로 재사용하지 않는다.
- 허용 시험: `.build/PlocRuntimeSpike.app`, `dev.nemory.ploc-desktop.runtime-spike` label, 매회 새 `/private/tmp/ploc-runtime-spike-<UUID>`, `/usr/bin/true`만 실행하는 합성 helper. `SMAppService.agent(plistName:)` register/status/handshake/unregister와 별도 client/helper의 양방향 실제 requirement·UID·다른 cdhash/identifier·재빌드 거절을 확인한다. 번들 자체의 변조 보호나 출시 인증 성공으로 과장하지 않는다.
- child 환경은 기존 허용 목록과 명시 PATH로 구성한다. shell rc/모델/API key/provider override 전달 0, git/rg/node 탐색 성공·실패를 확인하고 환경 값/개인 경로 전체를 공유 문서에 dump하지 않는다. 기존 CommandExecutionPolicy/명시 합성 allowlist와 실제 CLI fallback 차단을 유지한다.
- 종료: 신규 접수 중단 → 소유 child 수거 → 해당 SMAppService unregister → 등록 상태/label/소유 PID 소멸 확인 → 해당 시험 root/번들만 정리. unregister 실패·권한/플랫폼 한계는 실제 결과로 보고하고 잔존 등록을 성공으로 감추지 않는다. 다른 label/앱/계정 설정을 건드리지 않는다.
- 승인 밖: G1 이후 대규모 이전·개인 DB/저장소 전환·실제 Codex/Claude 모델 호출·전역 계정 설정·Mac 잠금/휴대폰 조작·새 외부 의존성·배포. G0.5 결과를 정리한 뒤 멈춘다.

### M7-R1 G0 구현·검증 — 2026-10-22

- [구현/검증 기록](../m7-r1-g0-validation.md): v1/1 MiB/handshake 경계·주입 UID/서명 거절·XPC 왕복·동일/다른 프로세스 writer 충돌을 확인했다.
- stdio/PTY 모두 GO 전 효과 0, 실제 부모 SIGKILL 전 GO 미전달 때 효과 0·launcher 소멸을 확인했다. 전용 PGID·PID 시작 시각·boot ID, timeout/exec 실패·FD 상속/반복 수거도 검사했다.
- 서비스는 `bootstrapOnly` health/handshake 진단만 제공한다. 후속 기능은 notReady/unsupported이며 성공 receipt를 반환하지 않는다. 익명 listener의 실제 프로세스 간 서명 검증이나 LaunchAgent 실행 성공을 주장하지 않는다.
- 기존 미커밋 M1~M6 작업을 보존했다. 실제 CLI·원문/DB·계정 설정·서비스 등록·commit/push/PR은 실행하지 않았다.
- 다음은 G0.5 별도 설치 승인이다. 전용 spike label/번들·임시 root·drain/unregister/잔존 확인 제안은 G0 기록에 준비했다. 승인 전 G1~G4 확장도 보류한다.

### 새 세션 인계 — M7-R1 G0 구현·검증 (2026-10-22)

- 최신 사용자 요청: “좋아 다음 단계 해줘”. 직전 안내의 다음 단계인 [실행 계획 Task 0](../m7-r1-implementation-plan.md#4-task-0--로컬-실행-기반-최소-검증-g0)을 구현하고 검증한다. 승인된 작업을 다시 묻지 않는다.
- 읽을 정본: 이 문서·decisions·backlog, [R1 상세 설계](../m7-r1-runtime-design.md), [실행 계획](../m7-r1-implementation-plan.md), [Claude 검토·반영 기록](../m7-r1-claude-review.md). Claude 판정은 revise였고 지적을 반영한 수정본의 재검토는 하지 않았다.
- 같은 `/Users/hyun/dev/ploc-desktop` checkout의 기존 M1~M6 및 문서 미커밋 변경을 모두 보존한다. 원 채팅은 인계 뒤 파일 수정/실험을 멈춘다. 새 worktree/fork·기존 변경 되돌리기·commit/push/PR은 하지 않는다.
- `superpowers:executing-plans`로 G0만 순서대로 수행한다. 먼저 Package/build·CLI 실행 정책·lock·테스트 패턴을 읽고 baseline 순차 Swift 테스트를 실행한다. SwiftTerm 1.20.0은 이미 있는 의존성이며 새 외부 의존성을 추가하지 않는다.
- 구현 범위: runtime 계약/RuntimeHost·최소 coordinator·service handshake/health·동일 프로세스 익명 XPC·단일 writer 경계·작은 C launcher와 OwnedProcess의 readiness/GO gate·합성 stdio/PTY tests. 미구현 후속 동작은 unsupported/notReady로 명시하고 성공 receipt를 꾸미지 않는다. 현재 앱 실행 흐름·개인 저장소/DB는 전환하지 않는다.
- 실패 검증: 주입된 UID/서명 정책·protocol major·payload 한도 거절, 이중 writer 차단, GO 전 효과 0, 부모 종료/timeout 때 exec 0, 전용 PGID/PID 시작 정보·FD/자식 수거. 다른 프로세스의 실제 코드 서명/LaunchAgent 등록 성공은 G0.5이며 G0 합성 결과로 대신하지 않는다.
- 테스트는 `CommandExecutionPolicy`와 합성 실행 파일 allowlist를 유지한다. 실제 Codex/Claude로 fallback하지 않는다. 익명 XPC endpoint는 같은 프로세스 객체로만 전달하며 pipe 직렬화·Swift fork child의 Foundation 호출·private API를 사용하지 않는다.
- 검증: 기존 Git fixture 환경으로 `swift test --no-parallel`, 새 `RuntimeBootstrapTests`, `swift build --product PlocRuntimeService`, 서비스 `otool -L`의 AppKit/SwiftUI/SwiftTerm 직접 의존 제외. 변경에 맞는 앱 build/맥락 검사도 실행하고 실제 수·실패·미실행을 기록한다. 과거 Swift 222개 통과를 현재 결과로 복사하지 않는다.
- G0 완료 뒤 결과를 정리하고 멈춘다. G0.5의 합성 서비스 등록은 정확한 label/번들·해제 절차를 준비한 뒤 별도 설치 승인이 필요하다. G1~G4 확장·실제 모델 호출·계정/전역 설정 변경·Mac 잠금/휴대폰 조작·배포는 진행하지 않는다.
- 직전 문서 작업 검증: 8개 문서/로컬 링크 156개·fence/공백·민감 패턴, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check` 통과. 제품 테스트/앱 build는 문서 작업에서 재실행하지 않았다. 이번 인계에서도 G0 구현 완료를 주장하지 않는다.

### M7-R1 설계·실행 계획과 Claude 검토 — 2026-10-22

- 당시 사용자 요청은 상세 설계/실행 계획과 Claude 검토였다. 당시 제품 구현·서비스 설치·계정/전역 설정·commit/push/PR/배포는 승인되지 않았다. 후속 G0 요청은 위 최신 인계를 따른다.
- 같은 checkout의 기존 미커밋 변경을 보존하고 두 R1 문서를 작성했다. 현재 SwiftTerm 1.20.0·MainActor stdio·뷰 소유 PTY·JSON/lease 코드를 직접 대조했다.
- Bridge 요청 `2e2368b1-b410-413c-81aa-ee1aebd85abc`, target Claude, PLAN_AND_PROPOSAL. 자동 승인 검토가 인계 승인을 인정하지 않아 현재 사용자의 명시적 문서 전송 승인을 받은 뒤 제출했다.
- 승인된 첨부는 R1 두 문서와 공유용 R0 결과다. Bridge 파일 첨부의 12000자 제한을 확인해 subject에 두 문서 전문을 넣었다. 원시 개인 로그·세션/기기 ID·인증 파일은 전달하지 않는다.
- Claude CLI 2.1.306/도구 비활성/기존 구독 1턴으로 검토를 마쳤다. 실제 원문과 completed를 확인했고 중요 지적 8건의 판단/반영은 [검토 기록](../m7-r1-claude-review.md)에 보존했다. 다른 리뷰는 조작하지 않았다. 수정본의 Claude 재검토는 하지 않았다.
- 문서 8개/로컬 링크 156개·fence/공백·민감 패턴 검사와 shell/ctx/diff 검증 통과. 제품 변경이 없어 Swift/Python 제품 테스트·앱 build는 재실행하지 않았다.
- 후속 사용자 요청으로 G0 구현·검증을 진행한다. 이후는 조기 설치 승인 G0.5, G1~G6 순서다. 지금 Mac/휴대폰 조작이나 서비스 설치는 필요 없다.

### 새 세션 인계 — M7-R0 늦은·중복 승인과 고정 버전 반복 (2026-10-22)

- 최신 사용자 요청: “남은 M7-R0 검증도 마저 진행해줘. 늦은·중복 승인과 고정 버전 반복부터 확인하고, 제품 구현은 아직 하지 마. 다시 Mac을 잠그거나 휴대폰을 조작해야 할 때 알려줘.”
- 인계 수신 후 무모델 합성 13개·고정 버전 대조군 각 1턴과 Orca 소스 대조를 마쳤다. 사용자 피드백으로 재잠금 반복은 시작 전 보류했다. 아래 ‘아직 하지 않았다’는 인계 시점 이력이며 현재 결과는 문서 상단과 R0 결과를 따른다.
- 이전 실기·문서 작업이 길게 누적돼 AGENTS의 새 세션 선호에 따라 같은 checkout에서 이 요청을 인계한다. 이 원 세션은 인계 뒤 파일 수정/실험을 멈춘다. 이번 요청에서는 문서/작업 트리만 확인했고 새 probe·모델 호출·Mac 잠금·휴대폰 조작은 아직 하지 않았다.
- 읽을 정본: `docs/m7-r0-validation-results.md`, `docs/remote-access-validation-plan.md`, `docs/remote-access-design.md`, 이 문서/decisions/backlog. 1차 핵심 성공과 남은 전체 gate를 구분한다. 다른 테스트 CLI 경계 작업의 과거 인계와 이 실행 요청을 혼동하지 않는다.
- 제품 코드·서비스/중계 설치·계정/전역 설정·새 의존성·commit/push/PR/배포는 범위 밖이다. 기존 미커밋 변경을 모두 보존한다. probe/합성 근거는 저장소 밖 보호된 사용자 캐시에, 공유 결과/현황만 기존 문서에 남긴다.
- 기존 근거는 `~/Library/Caches/PlocRemoteR0/` 하위 전용 root의 manifest/evidence/probe에 있다. 인증 파일/Keychain/token은 읽거나 복제하지 않는다. 이전 실험은 소유 CLI/probe/caffeinate 종료까지 확인했고 사용자에게 평소 PC 사용을 허용했다. 지금 잠겼다고 가정하지 않는다.
- 1차 관측: 두 CLI 잠금 후 새 세션·실제 거절/1회 허용·정확한 ID 재개·출력 재접속 각 1회. Orca 직접 Claude 메뉴 시작, Codex 모바일 셸 명령 시작은 확인했지만 Codex 메뉴 경로는 미확인이다. Claude 기본 Orca launcher가 bypass였으므로 manual PTY 승인 시험과 구분한다.
- Codex request ID `0`이 서로 다른 프로세스에서 반복됐다. 늦은/중복/다른 연결 세대 입력의 차단·도구 부수효과를 먼저 합성 transport에서 검사하고, 실험 guard의 성공을 미구현 제품의 보안 검증으로 승격하지 않는다. Claude raw PTY의 과거 키를 새 승인에 재전송하지 않는다.
- 고정 버전은 현재 설치 경로/실제 실행 파일/버전/해시를 먼저 관찰해 선택하고 매 실행 전후 동일성을 확인한다. 전역 업그레이드/다운그레이드·자동 업데이트 설정 변경 없이 할 수 있는 방법을 택한다. 1차는 Codex 새 probe 메타 0.160.0→마지막 TUI 0.163.0, Claude 준비 2.1.304→manual 화면 2.1.306 차이가 있어 반복 근거로 부족했다.
- Orca 운용은 `orca-cli` 스킬의 버전 지침을 다시 확인하고 `/usr/local/bin/orca` 하나를 사용한다. 로컬 runtime 접근 EPERM은 sandbox 경계일 수 있으므로 앱 재시작 대신 승인된 로컬 CLI 실행으로 확인한다. handle/runtime은 재목록으로 검증하며 이전 handle에 입력을 재전송하지 않는다.
- 실행 흐름: 현재 상태/버전/계획 확인 → 무모델 합성 늦은·중복 승인 검증 → 고정 버전 합성 대조군/반복 준비 → 필요 시 사용자에게 Mac 잠금·LTE/5G·실제 승인 선택 안내 → 결과/세션/부수효과·정리 확인 → 기존 결과/로드맵 갱신. 실제 승인/폴더 신뢰는 사람이 수행하며 자동 yes는 보내지 않는다.

### 새 세션 인계 — 전체 테스트 CLI 경계와 burst timeout

- 사용자 요청: “테스트에서 실제 Codex·Claude가 다시 호출되지 않도록 전체 테스트의 CLI 경계를 점검하고, 병렬 실행에서 난 burst 테스트 timeout 원인도 확인해서 필요한 최소 수정과 검증까지 진행해줘.”
- 이전 구현·화면 검증이 누적돼 AGENTS의 새 세션 선호 규칙에 따라 이 작업 경계에서 인계한다. 원 세션은 인계 뒤 파일을 수정하지 않는다. 현재 요청에서는 문서/코드 검색만 했으며 제품·테스트 수정이나 테스트 실행은 하지 않았다.
- 현재 checkout의 대량 M1~M6/U1/U2 미커밋 변경을 모두 보존한다. 이전 이후 새로 발견된 `docs/remote-access-design.md`, `docs/remote-access-validation-plan.md`는 별도 기존 변경이므로 건드리지 않는다. commit/push/PR/배포·DB migration·계정/전역 설정 변경은 하지 않는다.
- 실제 CLI/모델 호출 금지: 일반·부정 테스트의 예상 밖 경로도 실제 실행 파일로 fallback하지 않도록 전체 Core/Desktop/Python/스크립트 경계를 먼저 감사한다. `LiveCLITests`는 `PLOC_M1_LIVE=1` opt-in suite지만 이것만으로 일반 테스트의 fallback을 막지 못한다. 이번에는 live opt-in을 실행하지 않는다.
- 시작점: `CLIConfiguration.executable`은 override가 없으면 PATH/사용자 설치 위치를 탐색한다. `AgentWorkspaceModel.init`은 UserDefaults의 CLI 경로도 읽는다. `ParallelWorkspaceModel.install`이 child를 만들고 경로를 전달한다. 직접 `CodexSession`/`CodexRPCConnection`/`ClaudeTerminalSession`/인증용 `BoundedCommand` 실행과 tests/tools/scripts도 함께 확인한다. 파일별 fake 경로 지정만 믿지 말고 실패/복원/재개 경로의 실행 차단을 회귀 검증한다.
- `codexKeepsBurstOutputWhenConsumerIsSlowerThanPipe`는 `tests/PlocDesktopTests/CodexSessionTests.swift:59` 부근. 가짜 Python CLI가 delta 500개를 0.0003초 간격으로 출력하고 MainActor의 `onOutput`에서 `Thread.sleep(0.002)`를 호출한다. `codexWait`는 5초 deadline이다. 병렬 MainActor 부하/대기 경쟁은 가설이며 아직 확정하지 않았다. `Sources/PlocDesktop/CodexRPCConnection.swift`의 AsyncThrowingStream/출력 budget/reader/종료 경로도 확인한다. 단순 timeout 증가·전체 직렬화로 원인 해결을 대신하지 않는다.
- 직전 실제 결과: 전체 순차 `swift test --no-parallel` 222개 통과(124초), 기본 병렬 전체의 기존 burst 1회 timeout, 단독 burst 통과, release 빌드/ad-hoc 서명/strict 검증 통과. 이번 요청의 새 검증 결과가 아니다. `/private/tmp/ploc-u1-u2-swift-serial.log`, `/private/tmp/ploc-u-burst-recheck.log`, `/private/tmp/ploc-u1-u2-release.log`에 이전 로그가 있다.
- 이전 실패 fixture가 PID만 교체하고 옛 시작 시각을 유지해 의도치 않은 실제 Codex 합성 통합 검토 turn이 1회 시작/중단됐다. 이후 fixture를 맞추고 관련 부정 테스트 3곳만 가짜 CLI로 고정했다. 전체 테스트 경계가 보장됐다는 뜻은 아니며 이를 이번 요청에서 해결한다. 자세한 경위는 `docs/m6a-implementation.md` U1/U2 후속을 따른다. 개인 원문·인증 파일·로그를 공유 문서에 복사하지 않는다.
- 실행 환경의 Git fixture 검증은 `env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all swift test`를 사용했다. sandbox 기본 Swift 시도는 compiler cache 권한으로 실패해 승인된 로컬 exec에서 검증했다. 새 검증은 CLI 차단 경계를 확보한 뒤 수행한다. 현재 화면 검증 보류는 해제돼 있으나 이번 범위의 우선순위는 CLI 안전 경계와 병렬 회귀다.

- [x] D1a: Codex 기록 로컬 검색·연속 읽기·불변 근거 이동. [실행 단위](../plan.md)의 순서와 검증 기준을 따른다.
- [x] D1b: Claude Code 단일 파일 실험 어댑터·공통 검색/원문·소스 구분·회귀 검증.
- [x] 제품 방향·순차 실행 MVP·M0~M5 로드맵 문서 반영.
- [x] M0 1차: 공식 조건·로컬 CLI·합성 구독 실행/승인/중단/재개 검증과 결과 기록.
- [x] M0 후속: Orca 공개 구현 대조, Claude 원본 CLI 호스팅 조건·Codex 배포 인증 경계 구분.
- [x] M1: 설치된 CLI/기존 구독, 순차 실행·승인·중단·정확한 세션 재개·Git 결과 검토·로컬 복구 구현.
- [ ] M1 후속 배포: 유료 배포 인증·외부 서명/공증·CLI 버전별 호환성·실제 사용 확대 검증.
- [x] M2: 자동 맥락 전달·양방향 읽기 전용 검토·원래 구현 세션 수정·전달 내역 보존.
- [x] M3: 경험 초안·확인/수정·조건부 재사용·포함 이유/제외·적용 피드백/당시 스냅샷 보존.
- [x] M4 1차: 작은 실제 코드 작업의 실행/검토/수정·초안 확인·조건부 전달과 사용 중 마찰 수정.
- [ ] M4 후속: 타인 사용의 가치·사람의 확인 부담·자발적 재사용/판단 변화 검증.
- [x] M5 구현: 작업별 worktree/세션/경험 분리·병렬 실행·확인된 patch 통합·충돌/중단 복구·독립 읽기 전용 검토.
- [ ] M5 후속: 실제 구독의 두 lane·탭 전환·개별 중단/재개·통합/검토 네이티브 검증. 구독 사용량을 쓰는 의도적 실행은 별도 확인한다.
- [x] M6-A 구현: 제공자별 상태 안내·다음 행동·비활성 이유·Claude 단일 입력/종료 확인·저장/통합 복구 진입점.
- [x] M6-A U1/U2: 이전 검토 기록 열람·프로세스 식별·PID 재확인 코드와 합성 네이티브 화면 확인.
- [ ] M6 후속: 전체 상태의 실제 화면/1280×800 조작·현재 UI와 저충실도 사용자 과제 비교. 공통 탐색 M6-B는 이 관찰로 범위를 결정한다.

- [x] M7 방향·상세 설계·Orca 조사 근거·R0~R4 로드맵과 잠긴 Mac 기술 검증 계획 문서 반영. 구현/실기 완료를 뜻하지 않는다.
- [x] M7-R0 1차 핵심 실기: 두 원본 CLI 잠금 후 새 세션·실제 거절/1회 허용·정확한 ID 재개·출력 재접속. [결과/한계](../m7-r0-validation-results.md).
- [x] M7-R0 후속 분석: 무모델 guard 13개·고정 버전 잠금 전 대조군 각 1턴·Orca 고정 소스/테스트 대조. 실제 제품 방어/외부 테스트 PASS를 뜻하지 않음.
- [ ] M7-R0 전체 실기 gate: 고정 버전 잠금 후 반복은 사용자 피드백으로 보류, Orca Codex 메뉴와 미확인 경계 유지. 코드로 해소할 수 없는 구체적인 환경 차이 때만 추가 실기를 요청.
- [ ] M7-R1~R4: R0 결과와 단계별 별도 승인 후 실행 서비스 분리·중계/페어링·모바일 전체 흐름·운영/배포 검증.
- [x] M7-R1 G0.5 시험 수행·해제: 전용 합성 시험 2회, 서명/환경 관측과 실제 실패 기록, unregister/label/PID/시험 파일 정리.
- [ ] M7-R1 G0.5 통과: ad-hoc 재등록의 Launch Constraint Violation, 수정된 drain ACK, rg 탐색 정책을 해소한 뒤 재판정.

## Next Actions

### Desktop UI/UX · P1 첫 작업 입력 검사 이후 (2026-12-14)

아래 12월 12일 포커스 결함과 P0 두 건, 첫 작업 입력 검사는 수정했다. [후속 후보](backlog.md)는 결과 화면의 같은 세션 재개와 다른 도구로 보내는 검토 구별, 시작 전부터 있던 변경 표시다. 관측 반복의 공유 시간 문제는 별도로 추적한다. 참가자 실측은 보류한다.

### Desktop UI/UX — 실제 포커스 결함 (2026-12-12)

작은 창 재개 수정·검증은 [P1-1 결과](../desktop-p1-1-baseline.md#small-window-resume-fix)에 기록했다. 다음은 [원문 닫기/답변 뒤 검색칸이 입력을 받는 결함](../desktop-ui-ux-review-plan.md#p1-focus-live)이다. 키보드 탐색 설정과 시트 전후 AppKit first responder·모델 anchor·고정 요청 버전/관측 상태를 대조하고 최소 수정한다. 복귀 뒤 작업 선택/상세와 키보드/VoiceOver 포커스를 각각 판정한다. 실제 VoiceOver 발화 측정은 0건이며 참가자 실측은 보류다. 기존 미커밋과 개인 자료를 보존한다.

### Workflow P8-B21 — 실제 화면 재개 (2026-12-09)

세 최소 연결과 관련46 tests·최종13 tests·release3제품/strict서명은 통과했다. CUA가 Mac 잠금을 보고해 사용자에게 해제를 요청했다. 응답 뒤 먼저 앱 목록을 확인하고 새 `.build/workflow-mvp-p8b21-20261209/authoring-ui.json`의 storage/config에서 README 전체 수동 작성 절차를 이어간다. 앱은 해당 인자를 명시해 열어 두었고 DB에서 작업/호출/측정/회고0을 별도 확인한다. 기본 인자 getApp로 새로 열지 않는다. 새 자료의 block/작업 기한은 시작하지 않았으며 기존 §70 자료/기한은 건드리지 않는다. 화면 검증을 미룬다면 현재 앱을 정상 종료하고 listApps 부재로 확인한다.

이번 기준은 [validation §71](../workflow-mvp-validation.md)이다. 공간 약849MiB이므로 추가 빌드 전 확인하고 기존 파일/캐시는 삭제하지 않는다. 같은 checkout/단일 agent·HEAD/branch·미커밋 보존과 실제 모델/외부·비용/Git 경계는 유지한다. 전체 native·실행된 A/B·동시 실행 및 기존 미해결을 완료로 표시하지 않는다.

### Workflow P8-B20 이후 — 네이티브 후속 (2026-12-09)

Mac 잠금은 해제됐다. §70의 실제 화면 결과와 남은3개 연결을 읽고 단일 agent/같은 checkout으로 이어간다. 최종 앱·helper strict서명과20 tests가 통과했으며 합성 앱은 종료 재시도로 정상 종료됐다. 일시적 종료 거절의 원인은 미확정이다. §69는 전날의 잠금 대기 기록이다. 기존 fixture는 원위치에 보존했으며 시작용1단계라는 한계를 지킨다. 새 native 준비에 사용할 데이터·기한은 별도 명시 생성하고 과거 입력/요청을 재전송하지 않는다.

**새 채팅 인계:** 여러 구현/원인 분석/실제 화면 조작을 마친 검증 단위 경계에서 사전 허용된 같은 local/xhigh 새 채팅으로 후속을 전담한다. 정확한 컨텍스트 비율은 조회하지 않았다. 현재 채팅은 최종 파일/hash·ctx/diff 확인 뒤 편집/시험/빌드/UI 작업을 종료하며 새 채팅과 동시 편집하지 않는다. HEAD b0423860d9a00d59ebccbe3ffebdc87d6cdfc3fd, branch feat/codex-collection-probe와 모든 미커밋을 유지한다. `.build/workflow-mvp-p8b20-20261209/`의 baseline/preservation/source-freeze·native-observations·시험/빌드 로그가 정본이다. 공간 약2.0GiB이므로 빌드 전 재확인하고 기존 파일/캐시를 삭제·복제하지 않는다. 소스/시험445개 중 이번 변경은3개(진입 비교1/수동 안내1/회귀시험1)다. 전날 §69 수정도 그대로 보존한다. 다음은 §70 마지막3개 연결을 최소 구현하고 실제 화면을 이어가는 작업이며 새 승인 질문 없이 합성 범위에서 진행한다. 실제 모델/개인 원문·외부 비용/서비스·개발 worktree/subagent/commit/push/PR/merge 경계는 유지한다.


### Workflow P8-B20 진행 중 — 다음 행동 (2026-12-08)

Mac 잠금 해제를 기다린다. `.build/workflow-mvp-p8b20-20261208/planning-ui.json`의 임시 storage/config로 실제 앱을 열어 화면 검증을 재개한다. 시작 fixture는 미실행 상태이며 전체 수동 경로 fixture가 아니다. §69의 코드상 사전 등록 근거 조회 누락도 재현/연결한다. 이번 안내 수정과14+1 tests를 전체 네이티브 UX 통과로 확대하지 않는다. 이전 인계와 승인 범위는 아래를 보존한다.

### Workflow P8-B19 이후 — 최신 다음 작업 (2026-12-08)

**사용자 요청에 따른 새 채팅 인계:** 현재 상태·남은 작업을 설명한 뒤 사용자가 “좋아. 그럼 새 세션에서 작업을 시작해줘”라고 요청했다. 다음 작업은 합성 프로젝트와 README의 임시 `--storage-directory`로 실제 앱의 전체 작성 흐름(계획·지시문·의존 입력·검토·반영·회고·내보내기)을 따라가며 막히는 조작과 실패 복구 동선을 최소 수정·검증하는 것이다. 기존 채팅은 구현/시험/빌드를 종료했고 이 인계 문단만 추가했다. 새 local/xhigh 채팅이 같은 checkout을 단일 agent로 전담하며 기존 미커밋을 직접 확인·보존한다. P8-B19의 실제51 tests·전체 경로448.918초·릴리스/보존 정본은 §68과 `.build/workflow-mvp-p8b19-20261208/`에 있다. 최종 hash 이후 이 MASTER_PLAN 인계 문단 변경은 의도한 후속 문서 변경이다. 승인된 합성 후속은 새 승인 질문 없이 진행하되 실제 모델/개인 원문 전송·외부 비용/Git 경계는 유지한다. 인계 시점 여유 공간은 약5.5GiB이며 빌드 전 다시 확인한다.

1. 상단 P8-B19·WORKFLOW-113·backlog 최신·validation §68·측정 계약 §5.18/§8·P8 최신과 필요한 현재 코드/시험만 읽는다. 이전 리뷰/계획/시험 전문을 반복하지 않는다.
2. 전체 수집 원기록에 대한 **명시 선택 P7→성공 보관/정산→공개 패키지/재개방**은 합성 전체 경로에서 통과했다. 모든 원문이 provider에 전달된 결과로 확대하지 않는다. 전체 입력은32KiB 초과 시 계속 거절하며 선택 원문·미전달 목록·issues도 한도를 넘으면 거절한다. 자동 선택·작은 대체 원기록·기한/한도 확장은 금지한다.
3. 전체 작성 UX의 실제 네이티브 화면 검증, 두 프로젝트 동시 실행, 실행된 A/B 비교는 별도 남은 범위다. E2E 실패 작업은 선택 회고가 성공해도 성공 보관/정산으로 승격하지 않는다. 실패 수동 작업의 종료·정산 UX는 원래 결과/기한/후속 초안을 보존하는 조건으로 따로 조사한다.
4. 기존 수동 scope/등록 base·두 gate/명시 결정·전체 producer/검증·명시 반영·재개방 재전송 금지와 P7 원래600초/metadata1MiB를 유지한다. 선택 지침 버전2를 버전1 측정 선언과 동일하게 처리하지 않는다.
5. actual gate·configurationDigest=nil·실효 조건/전체 사람 시간/전체 준비→정리 한도·global human ledger·평가 수정 UX·probe/unknown 복구·개선 수정/철회·§67/66/65/57/56/48/42/40 등 기존 미해결을 유지한다. 같은 checkout/단일 agent·미커밋/파일/캐시 보존·빌드 전 공간 확인·새 worktree/subagent/commit/push/PR/merge/실제 모델·개인 원문/외부·비용·기기·계정·게시·Mac 잠금 경계를 넘지 않는다.

### Workflow P8-B18 이후 — 최신 다음 작업 (2026-12-08)

1. 상단 P8-B18·WORKFLOW-112·backlog 최신·validation §67·측정 계약 §5.17/§8·P8 최신과 필요한 현재 코드/시험만 읽는다. 과거 전문·Claude/P0~P8-B18을 반복하지 않는다.
2. 전체 크기 fixture에서 실제 확인한 P7 회고 입력 한도를 다룬다. 첫 실제 기록은139,827바이트/117근거이며32KiB에서 제출 전 거절됐다. 원기록을 작은 수작업 기록으로 교체하거나 자동 맥락 선택·조용한 누락·한도/원래600초 변경으로 통과시키지 않는다. 성공한 전체 회고/보관/정산 fixture는 아직 남았다.
3. 현재 두 프로젝트 시험은 사람 선택 순차 실행과 미실행 B 배정을 포함한다. 두 프로젝트 동시 실행·실행된 A/B 비교·전체 작성 UX의 완료로 확대하지 않는다. 고정 평가/검증은 반영 전, 실제 P7 원래600초 전체는 block 안에 들어와야 한다.
4. 수동 디렉터리 scope/등록 base·후보 전체 producer/원래 검증·명시 결정/반영·재개방 재전송 금지를 유지한다. 만료 수동 재개방 수정은 같은 원래 base에 한정되며 변경 base나 수동 restart draft 전체 지원으로 쓰지 않는다.
5. configurationDigest=nil·actual/실효 조건/전체 사람 시간·metadata1MiB/global human ledger·평가 수정 UX·probe/unknown 복구·개선 수정/철회·§66 간헐 실패/§65 확대 실패/§57/56/48/42/40과 과거 미해결을 유지한다. 기존 파일/캐시 삭제·복제, 새 개발 worktree/subagent/commit/push/PR/merge, 실제 모델/개인 원문/비용·외부/기기/계정/게시/Git·Mac 잠금 경계를 넘지 않는다.

### Workflow P8-B17 이후 — 최신 다음 작업 (2026-12-08)

1. 상단 P8-B17·WORKFLOW-111·backlog 최신·validation §66·측정 계약 §5.16/§8·구현 계획 P8 최신과 필요한 현재 코드/시험만 읽는다. MASTER_PLAN 전체·과거 Claude 리뷰·P0~P8-B17은 반복하지 않는다. 최종 시험/릴리스·보존 결과와 미실행은 §66이 정본이다.
2. **두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·P7 회고/export 전체 합성 fixture**를 완성한다. B17은 직접 앞쪽 검토→단일 생산→후보와 복수 계획 검토 의존이다. 계획 문서 생산 포함 전체 작성·diamond는 별도이며 기존 작은 회고로 대신하지 않는다. 고정 평가/검증은 반영 전에 저장하며 P7 원래600초 전체가 block 안에 들어와야 한다.
3. 앞쪽 승인 결과는 별도 planReview 구조 근거이며 후보 검증/반영에 쓸 수 없다. 원래 문서 역할/응답 계약·manual-prompt/종류·dispatch·scope/base·binding/manifest·Graph 최신 의존·실제 export/ref를 유지한다. 계획 문서 ancestry/필수 입력의 전체 결합을 확인한다. 부족한 coverage/미해결 지적을 사람이 결정했다고 면제하지 않는다. 자동 planner/scheduler/context 선택으로 수동 A를 대체하지 않는다.
4. B13 화면 수명/재전송·B14 원래 자원/scope·B15 선택한 생산 하나의 검증/확정·B16 검토 입력/후보 전체 producer·B17 저장된 원래 결정/조회와 미확인·취소/닫기를 유지한다. 전체 fixture에서 드러나는 누락은 작은 회귀 실패를 먼저 기록하고 고친다. §66 생산 prepare-1 conflict의 원인은 미확정이며 원본 시험 복원 후 통과했다. 이를 §65 확대 실패/§57 등 기존 동시성·성능 해결과 합치지 않는다.
5. configurationDigest=nil·actual gate·실효 effort/Codex 모델·전체 준비→정리 budget/RPC/승인/동시/재시도·전체 사람 시간·metadata1MiB/global human ledger·평가 수정 UX·probe/32KiB 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결을 유지한다. 빌드 전 공간 확인·기존 파일/캐시 삭제/복제 금지·같은 checkout/단일 agent·새 개발 worktree/subagent/commit/push/PR/merge 금지·실제 모델/원문 전송/비용·사용자 checkout/외부·기기·계정/게시/Git·Mac 잠금 경계를 지킨다.


### Workflow P8-B16 이후 — 최신 다음 작업 (2026-12-08)

1. 상단 P8-B16·WORKFLOW-110·backlog 최신·validation §65·측정 계약 §5.15/§8·구현 계획 P8 최신과 ManualPlanReview/ManualInputPreparation/ExecutionModel/InputView·WorkflowWorkspace/ReviewRouter/ReviewDecision/Graph/Artifacts의 필요한 코드·시험만 읽는다. MASTER_PLAN 전체·과거 Claude 리뷰·P0~P8-B16 구현을 반복하지 않는다.
2. **앞쪽 계획 검토 결과 조회·사람 결정·후속 생산 의존 전달**을 연결한다. B16은 선택한 계획/계획 문서 입력 준비·명시 합성 제출까지다. 현재 상세/후보 router를 그대로 사용하면 모든 producer를 요구하므로 앞쪽 gate와 분리한다. Graph의 만족한 의존과 실제 Artifact export도 함께 확인하고 결과 존재만으로 성공/의존 해제를 만들지 않는다. 원래 지시문/종류·scope/base·binding/manifest/currentness·기한·취소/복구·재전송 금지를 유지한다.
3. 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·P7 회고/export 전체 fixture를 완성한다. 이번 앞쪽 독립 호출·단일 생산→후보·기존 작은 회고는 전체 fixture가 아니다. 고정 평가/검증은 반영 전, P7 원래600초 전체는 block 안이다. 자동 planner/scheduler/context 선택으로 수동 A를 대체하지 않는다.
4. configurationDigest=nil·actual gate·실효 effort/Codex 모델·전체 준비→정리 한도/RPC/승인/동시/재시도·전체 사람 시간·metadata1MiB/global human ledger·평가 수정 UX·probe/32KiB 회고/unknown 복구·개선 수정/철회·§65 확대 실패/§57/56/48/42/40 및 과거 미해결을 유지한다. 조건 선언/요청/버전/예약/import 일치와 로컬 scope.configurationDigest를 비교 실효 완전성으로 승격하지 않는다.
5. 같은 checkout/단일 agent로 모든 미커밋·기존 파일/캐시·HEAD/branch를 보존한다. 빌드 전 여유 공간을 확인하고 삭제/캐시 복제·새 개발 worktree/subagent/commit/push/PR/merge를 하지 않는다. 실제 모델/원문 전송/비용·사용자 checkout/외부·기기·계정·게시/Git·Mac 잠금 경계를 유지한다.


### Workflow P8-B15 이후 — 최신 다음 작업 (2026-12-08)

1. 상단 P8-B15·WORKFLOW-109·backlog 최신·validation §64·측정 계약 §5.14/§8·구현 계획 P8와 ManualInputPreparation/ExecutionModel/InputView·ArtifactBridge/Orchestrator/Workspace의 필요한 코드·시험만 읽는다. MASTER_PLAN 전체·과거 Claude 리뷰/P0~P8-B14를 반복하지 않는다.
2. **Claude 앞쪽 계획 검토와 전체 후보 검토의 사람 지시문·입력 작성**을 연결한다. B15는 Codex 생산 호출(구현/계획 문서/회고 문서)의 준비·명시 확정까지다. 원래 검토 binding·selection·manifest/currentness 검증을 보존하고 candidate의 모든 non-review producer 요구를 앞쪽 계획 gate에 사용하지 않는다. 계획 내부 문서와 P7 완료 회고는 별도다. 보완/회고의 기존 상세 조작과 재전송 금지를 유지한다.
3. 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다. 이번73개·한 생산 호출+자식 준비·독립 두 생산 호출·기존 작은 회고는 전체 fixture가 아니다. 고정 평가/검증은 반영 전이며 P7 원래600초 전체가 block 안에 들어와야 한다.
4. configurationDigest=nil·actual gate 폐쇄·실효 effort/Codex 모델·전체 준비→정리 budget/RPC/승인/동시/재시도·전체 사람 시간 미확인과 metadata1MiB/global human ledger·평가 수정 UX·probe/32KiB 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결/성능을 유지한다.
5. 모든 미커밋/파일/캐시·HEAD b042386/branch feat/codex-collection-probe를 보존한다. 빌드 전 공간을 확인하고 삭제/캐시 복제·새 개발 worktree/subagent/commit/push/PR/merge를 하지 않는다. 실제 모델/원문 전송/비용·사용자 checkout/외부·기기·계정·게시/Git·Mac 잠금 경계를 유지한다.


### Workflow P8-B14 이후 — 최신 다음 작업 (2026-12-08)

1. 상단 P8-B14·WORKFLOW-108·backlog 최신·validation §63·측정 계약 §5.13/§8·구현 계획 P8와 ManualResources/ExecutionModel/View·ArtifactBridge/CandidateBridge/Orchestrator의 필요한 코드·시험만 읽는다. 전체 MASTER_PLAN·과거 Claude 리뷰/P0~P8-B13은 반복하지 않는다.
2. **사람 지정 prompt·호출별 산출물 준비의 전체 작성 UI**를 계속한다. 새 draft의 실행 자원/문서 계약 준비·재개방은 B14에서 연결했다. B13 canonical 실행 입력 파일을 사람이 만들 수 있는 prompt/의존 전달·artifact/candidate preparation·계획 검토 입력 작성은 남아 있다. 원래 packet/manifest/selection/currentness 검사를 유지하고 자동 planner/scheduler/context 선택으로 수동 A를 대체하지 않는다. 기존 명시 config로 만든 작업을 새 자원 경로로 덮어쓰지 않는다.
3. 이후 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 수행한다. 이번59개와 이전 정상/보완 두 producer는 전체 fixture가 아니다. 고정 평가/검증은 반영 전, P7 원래600초 전체는 block 안에 들어와야 한다.
4. configurationDigest=nil·actual gate·실효 effort/Codex 모델·전체 budget/RPC/승인/동시/재시도·전체 사람 시간 미확인과 metadata1MiB/global human ledger·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결을 유지한다.
5. 모든 미커밋/파일/캐시·HEAD b042386/branch feat/codex-collection-probe를 보존한다. 빌드 전 공간을 확인하고 삭제/캐시 복제·새 개발 worktree/subagent/commit/push/PR/merge를 하지 않는다. 실제 모델/원문 전송/비용·사용자 checkout/외부·기기·계정·게시/Git·Mac 잠금 경계를 유지한다.

### Workflow P8-B13 이후 — 최신 다음 작업 (2026-12-08)

1. 상단 P8-B13·WORKFLOW-107·backlog 최신·validation §62·측정 계약 §5.12/§8·구현 계획 P8와 ManualExecutionInput/Model/View·Workspace/기존 bridge의 관련 코드·시험만 읽는다. 전체 MASTER_PLAN·이전 검토 전문·Claude/P0~P8-B12를 반복하지 않는다.
2. **사람 지정 실행 입력 작성/산출물 준비 흐름**을 완성한다. 현재 B13은 원래 registration·ContextPacket·review binding·artifact/candidate preparation을 담은 canonical 파일의 제출 UI다. 파일이 없는 사람이 새 초안부터 끝까지 사용할 수 있는 편집/준비 흐름은 아니다. 새 수동 draft의 실행 resource/bridge 생성·재개방, prompt·의존 전달·필수 근거·보완/회고를 사람 선택으로 연결한다. 기존 귀속/현재성/고정 조건 검증을 재사용하며 자동 planner/scheduler/context 선택으로 수동 A를 대체하지 않는다.
3. 이후 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다. B13의 기존 정상/보완 두 producer와 작은 회고는 전체 fixture의 대체가 아니다. 고정 평가/검증은 반영 전에 저장하고 P7 원래600초 전체가 block 안에 들어와야 한다.
4. configurationDigest=nil·actual gate·실효 effort/Codex 모델·전체 budget/RPC/승인/동시/재시도·전체 사람 시간 미확인과 metadata1MiB/global human ledger 정산 무효화·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결/성능을 유지한다.
5. 기존 미커밋/파일/캐시·HEAD b042386/branch feat/codex-collection-probe를 보존하고 빌드 전 공간을 확인한다. 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않는다. 실제 모델/원문 전송/비용·사용자 checkout/외부 서비스/기기/계정/게시/Git·Mac 잠금 경계를 유지한다.

### Workflow P8-B12 이후 — 최신 다음 작업 (2026-12-08)

1. 상단 P8-B12·WORKFLOW-106·backlog 최신·validation §61·측정 계약 §5.11/§8·P8 계획과 ManualDraft/Workspace/수동 실행 관련 코드·시험만 읽는다. 과거 Claude 검토/P0~B11·완료한 등록/계측/초안 UI를 반복하지 않는다.
2. 현재 초안 UI는 사람이 정한 계획을 `planning == nil`인 미실행 record로 생성한다. 기존 사전 등록/시작 이후 begin/reserve/submitManualMeasurement·request/recovery를 연결한다. prompt·의존 산출물·실행 순서·보완/회고를 사람이 지정하고 자동 planner/scheduler/context 선택으로 A를 대체하지 않는다. 현재 등록 범위 검사와 base/실효 조건 고정은 별개다.
3. 이후 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다. B12 form/명시 예약·B11 정상/보완 두 producer/작은 회고·B10 미실행 두 프로젝트 조회는 전체 실행 fixture의 대체가 아니다. 고정 평가/검증은 반영 전에, P7 회고는 원래600초 전체가 block 안에 들어와야 한다.
4. configurationDigest=nil·actual gate 폐쇄·실효 effort/Codex 모델·전체 budget/RPC/승인/동시/재시도·사람 시간 미확인을 유지한다. metadata1MiB·global human ledger 정산 무효화·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57/56/48/42/40 및 과거 미해결은 별도다.
5. 같은 checkout·단일 agent·모든 미커밋/파일/캐시를 보존한다. 빌드 전 여유 공간을 확인하고 삭제/새 캐시 복제·새 개발 worktree/subagent/commit/push/PR/merge를 하지 않는다. 실제 모델/전송/비용·사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계를 유지한다.


### Workflow P8-B11 이후 — 최신 다음 작업 (2026-12-08)

1. 상단 P8-B11·WORKFLOW-105·backlog 최신·validation §60·측정 계약 §5.10/§8·P8 계획과 필요한 Study/Manual/Workspace·UI/시험만 읽는다. Claude/P0~P8-B10과 완료한 조회/export/등록·계측 입력을 반복하지 않는다.
2. §60의 최종90개/릴리스/보존 근거를 확인한다. 이전 채팅은 편집·시험·빌드·최종 보존 검사를 종료했고 이 새 채팅만 단일 agent로 후속을 전담한다. 같은 checkout의 모든 미커밋과 원래 branch/HEAD를 보존하며 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않는다.
3. 수동 A의 사람 지정 실행 조작 UI를 완성한다. 현재 Study 화면의 입력은 계측 envelope다. 계획/단계·ID·prompt·의존 산출물·실행 순서·보완/회고 제출을 사람이 정하고 기존 begin/reserve/submitManualMeasurement·request/recovery API와 원래 조건·귀속 검증을 사용한다. 자동 planner/scheduler/context 선택으로 A를 대체하지 않는다.
4. 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다. 현재 두 producer/작은 회고·반영 후 고정 평가 조회는 전체 실행 fixture가 아니다. 평가/검증은 Git 반영 전에 고정하고 P7 회고의 원래600초 전체가 block 안에 들어와야 한다.
5. configurationDigest=nil·actual gate 폐쇄와 실효 effort/Codex 모델·전체 budget/RPC/승인/동시/재시도·사람 시간 미확인을 유지한다. metadata1MiB·global human ledger 정산 무효화·평가 수정 UX·probe/대형 회고/unknown 복구·개선 수정/철회·§57 이전 미해결/성능은 별도다. 빌드 전 디스크를 확인하고 기존 파일/캐시를 삭제하지 않는다. 실제 전송/비용·사용자 checkout/외부/기기/계정/게시/Git·Mac 잠금 경계도 유지한다.

### Workflow P8-B10 이후 — 최신 다음 작업 (2026-12-08)

1. 상단 P8-B10·WORKFLOW-104·backlog 최신 절·validation §59·측정 계약 §5.9/§8·구현 계획 P8와 필요한 Metrics/Study/Workspace·화면 패턴/시험만 읽는다. 이전 Claude/P0~P8-B10·MASTER_PLAN 전체·완료한 조회/export를 반복하지 않는다.
2. study 사전 등록/조건·A/B 배정 편집·block 시작·수동 입력/import·고정 평가/정산 조작 UI를 붙인다. 기존 API와 귀속/현재성/보정·미확인 저장 복구 경계를 재사용한다. 수동 A의 단계/ID/입력/실행 순서/보완/회고 요청은 사람이 정하고 자동 planner/scheduler/context 선택으로 바꾸지 않는다. 실제 자료 없음은 빈 상태다.
3. 이어 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고/export 전체 fixture를 완성한다. B10 두 프로젝트 시험은 미실행 배정/조회/export이며 B8 두 producer/작은 회고와 함께 전체 실행 fixture의 대체가 아니다. P7 원래600초/block admission을 유지한다.
4. configurationDigest=nil·actual gate 폐쇄를 유지한다. 요청/버전/예약/import/선언 일치·hasMismatch=false로 실효 effort/Codex 모델·전체 준비→정리 budget/RPC/승인/동시/재시도·전체 사람 시간 포착을 확정하지 않는다. §57 병렬 타이밍 실패/기존 미해결은 이번122개 통과와 별개다.
5. 같은 checkout/단일 agent·모든 미커밋을 보존한다. 빌드 전 공간을 확인하고 기존 파일/캐시를 삭제하지 않는다. 새 개발 worktree/subagent/commit/push/PR/merge 없이 합성 후속을 진행한다. 실제 모델/전송/비용·사용자 checkout/외부/기기/계정/게시·Mac 잠금 경계를 유지한다.

### Workflow P8-B9 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P8-B9·WORKFLOW-103·backlog 최신 절·validation §58·측정 계약 §5.8·구현 계획 P8와 필요한 코드/시험만 읽는다. 이전 Claude 검토/P0~P8-B9·MASTER_PLAN 전체를 반복하지 않는다.
2. 성과 사용 기록/비교·study 사전 조건/배정·수동 입력/import/평가·원자료/coverage/빈 상태·명시 export UI를 구현한다. 현재 공통 타이머는 작업 상세에 연결했고 계산/export 라이브러리는 기존 API다. 사람 전체 시간은 partial/unknown이며 실제 자료 없는 화면을 예시 숫자로 채우지 않는다.
3. 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고·export 전체 fixture를 이어간다. B8은 두 producer 후보 검토/작은 완료 회고 fixture이고 전체 계획/diamond·대형 회고를 대신하지 않는다. P7 원래600초 계약과 block admission을 유지한다.
4. configurationDigest=nil·actual gate 폐쇄를 유지한다. 실효 effort/Codex 모델·전체 준비→정리 budget/RPC/승인/동시/재시도 준수를 요청/버전/예약/선언 일치로 확정하지 않는다. 이번142개(집중58+기존84) 통과는 §57 병렬 타이밍 실패나 전체 Swift/native UI/actual 검증의 대체가 아니다.
5. 같은 checkout/단일 agent·기존 미커밋을 보존한다. 빌드 전 공간을 확인하고 기존 파일/캐시를 삭제하지 않는다. 새 개발 worktree/subagent/commit/push/PR/merge 없이 합성 후속을 진행한다. 실제 모델/전송/비용·사용자 checkout/외부/기기/계정/게시·Mac 잠금 경계를 유지한다.

### Workflow P8-B8 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P8-B8·WORKFLOW-102·backlog 최신 절·validation §57·측정 계약 §5.7·구현 계획 P8와 관련 코드/시험만 읽는다. 집중/분리 검증과 미해결 병렬 실패·릴리스/보존 결과를 구분하고 이전 Claude/P0~P8-B8을 반복하지 않는다.
2. 다음은 block 공통 시간·사전 배분/보정·P7 사람 시간 중복 방지, 이어 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export UI다. 정상/보완 수동 결합은 두 producer와 작은 완료 근거 범위이며 전체 계획/diamond 또는 전체 회고 coverage로 확대하지 않는다.
3. 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고·export 전체 fixture를 완성한다. 이번 합성 fixture는 두 producer의 의존 경로/후보 검토이며 계획 검토와 전체 diamond 시험을 대신하지 않는다.
4. 회고는 사람이 원래 근거/요청을 명시한다. 기존600초 계약이 block 안에 들어와야 새 호출할 수 있으며 기한을 늘리거나 줄이지 않는다. 큰 원본 전체 회고의32KiB 제한과 전체 예산 준수는 별도 미해결이다. configurationDigest=nil·actual gate 폐쇄를 유지한다.
5. 같은 checkout/단일 agent·기존 미커밋을 보존한다. 새 개발 worktree/subagent/commit/push/PR/merge 없이 빌드 전 공간을 확인하고 기존 파일을 삭제하지 않는다. 실제 모델/전송/비용·사용자 checkout/외부/기기/계정/게시·Mac 잠금 경계를 유지한다.


### Workflow P8-B7 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P8-B7·WORKFLOW-101·backlog 최신 절·validation §56·구현 계획 P8/측정 계약 §5.6와 해당 코드/시험만 읽는다. Claude/P0~P8-B6나 과거 검토 전문을 반복하지 않는다.
2. 수동 A의 정상 candidate 제출/고정 평가·의존 artifact 전달/보완·Claude 후보 검토·완료 회고까지 실제 합성 Workspace 결합을 먼저 완성한다. 수동 지속 관측/종료·기한 처리는 현재 `snapshot/updates` polling을 전제로 하므로 관측 수명/취소 경계도 결합 검증한다. 현재 API/4역할 fixture는 의존 없는 명시 호출과 취소 비용 정산이다. artifact/validation 근거 누락 차단을 정상 전체 정산 성공으로 확대하지 않는다. 실행 순서·입력·의존 전달은 사람이 정하며 자동 planner/scheduler/context 선택은 사용하지 않는다.
3. 이어 block 공통 시간/보정·P7 중복 방지, 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export, 두 프로젝트 diamond·두 gate·질문/승인·E2E 실패·재시작·회고·export 전체 fixture를 진행한다.
4. 실효 effort·Codex 실효 모델·전체 한도/actual CLI는 미확인/configurationDigest=nil이다. 수기/import/요청/버전/기한/선언 일치로 승격하지 않는다. 공개 export는 기존 숫자 allowlist뿐이고 새 로컬 ID/모델/예약/hash·원문·수기 값은 제외한다. accepted는 기존 별도 사람 평가/원래 검증이다.
5. 같은 checkout/단일 agent·기존 미커밋을 보존한다. 새 개발 worktree/subagent/commit/push/PR/merge 없이 빌드 전 공간을 확인한다. 첫 확대 병렬 대기 실패와 과거 미해결/성능을 보존한다. 실제 모델/원문 전송/비용·사용자 checkout/외부/기기/계정/게시·Mac 잠금 경계를 유지한다.


### Workflow P8-B6 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P8-B6·WORKFLOW-100·backlog 최신 절·validation §55·구현 계획 P8/측정 계약 §5.5와 해당 코드/시험만 읽는다. Claude/P0~P8-B5나 과거 검토 전문을 반복하지 않는다.
2. 다음은 수동 A 동일 provider collector/allowlist import·누락/중복/외래 귀속이다. 실행 순서·입력·의존 전달은 사람이 결정한다. scheduler 자동 실행/context 선택 없이 동일 수집·소유/종료 경계를 유지한다.
3. 이어 block 공통 시간/보정·P7 중복 방지, 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export, 두 프로젝트 diamond·두 검토 gate·질문/승인·E2E 실패·재시작·회고·export 전체 fixture를 진행한다.
4. 실효 effort·Codex 실효 모델·전체 시간/동시/재시도/RPC 한도 준수·actual CLI는 미확인이다. 요청·버전·예약·회고 선언 일치나 hasMismatch=false로 configurationDigest를 채우지 않는다. 공개 export는 기존 숫자 allowlist만 사용하고 새 선언/모델/기한·원문/경로/hash는 제외한다.
5. 같은 checkout/단일 agent·모든 미커밋을 보존한다. 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않는다. 빌드 전 공간을 확인하고 기존 파일은 삭제하지 않는다. accepted는 별도 사람 평가/원래 검증이고 정산/보관/exit0에서 추정하지 않는다. 기존 미해결 실패·실제 모델/전송/비용/외부/기기/계정/게시·Mac 잠금 경계를 유지한다.

### Workflow P8-B5 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P8-B5·WORKFLOW-099·backlog 최신 절·validation §54·구현 계획 P8/측정 계약 §5.4와 해당 코드/시험만 읽는다. Claude/P0~P8-B4와 과거 검토 전문을 반복하지 않는다.
2. 실효 모델/effort·전체 실행 한도·별도 회고 지침 비교 계약을 보강한다. 독립 CLI 버전은 합성 실행 파일의 원래 journal/응답/자식 종료 관측이다. actual 설치 CLI/동적 의존성·실효 설정을 증명하지 않는다. Codex reportedModel·요청값·선언 hash·버전 일치로 configurationDigest를 채우지 않는다.
3. 이어 수동 A 동일 collector/allowlist import·누락/중복/외래 귀속, block 공통 시간/보정·P7 중복 방지, 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export, 두 프로젝트 diamond 전체 fixture를 진행한다. A의 순서·입력·의존 전달은 사람이 정한다.
4. 공개 export는 기존 숫자 allowlist만 사용한다. 버전/요청/조건 근거·원문/경로/답변/수동 이유·회고/보관/개선/평가·검증 본문은 제외한다. 사람 전체 시간 partial/unknown·legacy nil·별도 정산과 accepted의 독립 평가를 유지한다.
5. 같은 checkout/단일 agent·모든 미커밋을 보존하고 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않는다. 빌드 전 공간을 확인한다. 이전 미해결 실패·actual 비용/전송/외부 서비스·Mac 잠금 경계를 유지하며 우회하지 않는다.

### Workflow P8-B4 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P8-B4·WORKFLOW-098·backlog 최신 절·validation §53·구현 계획 P8/측정 계약과 ModelRequest/adapter/collector·관련 시험만 읽는다. Claude/P0~P8-B3와 과거 검토 전문을 반복하지 않는다.
2. 독립 CLI 버전 근거·실효 모델/effort·전체 한도·회고 지침 비교 계약을 보강한다. modelRequest는 실제 요청 전달 관측이며 수락/실효 조건은 아니다. Codex reportedModel·선언 hash·요청값으로 configurationDigest를 채우지 않는다. actual gate는 닫혀 있다.
3. 이어 수동 A 동일 collector/allowlist import·누락/중복/외래 귀속, block 공통 시간/보정·P7 중복 방지, 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export, 두 프로젝트 diamond 전체 fixture를 진행한다. 수동 순서·입력·의존 전달은 사람이 정한다.
4. 공개 export는 기존 숫자 allowlist만 사용한다. 요청 모델/effort·조건 근거·원문/경로/답변/수동 이유·회고/보관/개선/평가·검증 본문은 제외한다. 사람 전체 시간 partial/unknown·legacy nil·별도 정산과 accepted의 독립 평가를 유지한다.
5. 같은 checkout/단일 agent·모든 미커밋을 보존한다. 새 개발 worktree/subagent/commit/push/PR/merge를 만들지 않는다. 빌드 전 공간을 확인하고 기존 파일을 삭제하지 않는다. §48/§42/§40과 이전 미해결 실패·P7 대형 회고/unknown 복구/개선 수정·철회·metadata1MiB/전체 human ledger 무효화/평가 수정 UX는 남는다.

### Workflow P8-B3 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P8-B3·WORKFLOW-097·backlog 최신 절·validation §52·구현 계획 P8/측정 계약과 ConfigurationEvidence/StudyConfigurationAudit·관련 변경 코드/시험만 읽는다. Claude/P0~P8-B2와 과거 검토 전문을 반복하지 않는다.
2. 요청 모델/effort를 adapter의 실제 요청과 연결하고 CLI 버전의 독립 근거·실효 모델/한도·회고 지침 비교 계약을 보강한다. 현재 collector는 실행 파일/전달 지침/검토 지점만 원래 binding과 대조한다. Codex reportedModel을 effectiveModel로 바꾸거나 선언 hash로 configurationDigest를 채우지 않는다. actual gate는 닫혀 있다.
3. 수동 A 동일 collector/타이머·allowlist import·누락/중복/외래 귀속, block 공통 시간/보정·P7 중복 방지, 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export, 두 프로젝트 diamond 전체 fixture를 이어간다. 수동 순서·입력·의존 전달은 사람이 정한다.
4. 새 API는 로컬 읽기 전용 진단이고 `hasMismatch == false`는 완전성/동일성 증명이 아니다. 공개 export는 기존 숫자 allowlist만 사용한다. 사람 전체 시간 partial/unknown·legacy nil·별도 보관 정산 gate와 accepted의 독립 평가를 유지한다.
5. 같은 checkout/단일 agent·모든 미커밋을 보존한다. §48/§42/§40 및 이전 미해결 실패·P7 대형 회고/unknown 복구/개선 수정·철회·metadata1MiB/전체 human ledger 무효화/평가 수정 UX는 별도 남는다. 빌드 전 공간을 확인하고 기존 파일을 삭제하지 않는다. 최종 릴리스/보존은 §52를 따른다.

### Workflow P8-B2 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P8-B2·WORKFLOW-096·backlog 최신 절·validation §51·구현 계획 P8/측정 계약과 StudyConfiguration/Study/StudyMeasurement/Store 및 새 시험만 읽는다. Claude/P0~P8-B1과 과거 검토를 반복하지 않는다.
2. 구조화 사전 선언을 원래 adapter/collector의 requested/effective model·effort·CLI 버전/실행 hash·지침/검토/한도 근거와 대조한다. 현재 선언만 저장/검사하며 실효 근거는 없다. Codex reportedModel을 effectiveModel로 승격하거나 선언 hash를 configurationDigest로 복사하지 않는다. 실제 모델 gate는 닫혀 있다.
3. 수동 A의 동일 collector/타이머·allowlist import·누락/중복/외래 귀속, block 공통 시간/보정·P7 타이머 중복 방지, 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export, 두 프로젝트 diamond 전체 fixture를 계속한다. 수동 A 실행 순서·입력·의존 전달은 사람이 정한다.
4. 정산은 terminal 실행 또는 원래 검증된 보관 receipt+현재 전체 종료 digest와 완전 usage가 필요하다. 업무 상태/merge/exit0/보관에서 accepted를 추정하지 않는다. 새 Workspace 시험은 작은 회고 근거 fixture이며 대형 회고/부모 SIGKILL/native UI/actual 파일럿 성공이 아니다.
5. 같은 checkout/단일 agent·모든 미커밋을 보존한다. 실제 원문/모델/비용/서비스·기기·계정·게시/사용자 checkout·Git 경계, 이전 §48/§42/§40 및 과거 실패와 P7 대형 회고/unknown 복구/개선 수정·철회를 유지한다. 빌드 전 공간을 확인하고 기존 파일을 삭제하지 않는다.

### Workflow P8-B1 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P8-B1·WORKFLOW-095·backlog 최신 절·validation §50·구현 계획 P8/측정 계약과 새 Study/StudyMeasurement·Store/Workspace·시험만 읽는다. P0~P8-A나 과거 검토 전문을 반복하지 않는다.
2. P8-B 남은 gate를 보강한다. manifest는 현재 protocol 본문/version·app version·seed·배정·base·평가표·고정 command/file digest를 고정한다. 모델/effort/CLI·지침/검토/한도 조건을 구조화하고 실제 원래 adapter/collector 근거와 대조하기 전에는 configurationDigest를 채우지 않는다. 사람 시간 전체 포착·공통 시간은 아직 미확정이다.
3. 평가·정산 저장의 before/after fault·재개방, 실제 Workspace의 전체 종료 근거 정산 성공/실패·정산 후 늦은 usage·취소를 보강한다. 현 등록/시작 fault와 정산 oracle 단위 시험을 이 통합 검증으로 확대하지 않는다. 현재 schema-1 metadata payload 1MiB 한도를 유지하며 대형 기록 분할은 별도다.
4. 이어 수동 A 동일 collector/타이머·allowlist import·누락/중복/귀속, block 공통 시간/보정·P7 타이머 중복 방지, 실제 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export와 두 프로젝트 diamond 전체 fixture를 구현한다. 수동 A의 실행 순서·입력·의존 전달은 사람이 정하며 scheduler로 자동 실행하지 않는다.
5. 같은 checkout·단일 agent·미커밋/기존 파일을 보존한다. actual 모델/파일럿·원문 전송/비용/사용자 checkout/서비스/기기/계정/게시와 Git 경계를 유지한다. 기존 P7 대형 회고/unknown 복구·§48/§42/§40 및 과거 실패는 미해결이다. 빌드 전 공간을 확인하고 기존 파일을 삭제하지 않는다.

### Workflow P8-A 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P8-A·WORKFLOW-094·backlog 최신 절·validation §49와 구현 계획 P8/측정 계약·새 비교/변환/export 코드 및 필요한 저장/UI 코드만 읽는다. P0~P7-F와 완료한 숫자 계산/serializer를 반복하지 않는다.
2. P8-B는 사전 study manifest·배정/고정 평가표·base/candidate 근거·지연 평가/정산 기록의 영속 gate와 `WorkflowMeasurementDataset` projection이다. 배정/공통 시간 배분은 실행 전에 고정한다. accepted는 업무 완료/merge/exit0에서 추정하지 않는다.
3. 수동 A에는 같은 collector/타이머를 연결하되 실행 순서·입력·의존 전달은 사람이 정한다. allowlist import·외래/중복/누락 ledger 검사와 block 공통 시간의 중복 없는 기록/보정이 필요하다. 현재 projection의 ledgerComplete/isSettled/configurationDigest는 미확정이며 원래 호출/고정 protocol·평가 근거 대조 뒤에만 확정한다.
4. 실제 `성과 > 사용 기록/비교 측정`·원자료/coverage/빈 상태·명시 export UI와 두 프로젝트 diamond·Claude 두 gate·질문/승인·E2E 실패·재시작·회고·export 통합 fixture를 검증한다. 실제 모델 smoke/파일럿은 별도 허용 전까지 실행하지 않는다.
5. 같은 checkout·단일 agent·미커밋·원래 workflow/manifest를 보존한다. SQL/schema·빌드 설정/새 개발 worktree/subagent·Git 협업을 임의로 바꾸지 않는다. 이전 §48·§42·§40 및 과거 미해결 실패·P7 대형 회고/unknown 복구는 별도 남긴다. 빌드 전 공간을 확인하고 기존 파일을 삭제하지 않는다.

### Workflow P7-F 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P7-F·WORKFLOW-093·backlog 최신 절·validation §48과 구현 계획 P8/측정 계약·관련 코드/시험만 읽는다. 기존 Claude/P0~P7-E 전문과 완료한 추가 절차/미래 지침 연결을 반복하지 않는다.
2. P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export를 계속 구현·검증한다. K1/K2/K3·실패/미확인 분모·coverage를 재계산할 수 있게 하고 실제 자료가 없으면 빈 상태를 표시한다.
3. 개선 이력/본문/이유·회고/초안/보관 receipt/proof·원문/경로/수동 이유/오류는 공개 export에서 제외한다. 실제 모델 smoke/파일럿은 별도 허용 경계를 유지하며 합성 후속에는 추가 승인 질문이 필요 없다.
4. 추가 절차는 사람 작성/누적 방식이며 적용문 수정/철회·자동 제안·대형 회고 생성/unknown 복구 UX는 남아 있다. 기존 작업의 고정 scope/manifest·필수 지침/권한·원래 결과를 소급 수정하지 않는다.
5. 최종64개 통과와 별도로 확장151개 중 기존 후속 검토 대기1실패/단독1통과 및 이전 미해결 실패를 유지한다. 같은 checkout·단일 agent·미커밋 보존, 새 개발 worktree/subagent·commit/push/PR/merge 없음, 실제 모델/전송/비용/사용자 checkout/서비스/기기/계정/게시·Mac 잠금 접근 경계를 유지한다. 빌드 전 공간을 확인하고 기존 파일을 삭제하지 않는다.


### Workflow P7-E 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P7-E·WORKFLOW-092·backlog 최신 절·validation §47과 P7 남은 요구/관련 코드·시험만 읽는다. 기존 Claude/P0~P7-D 전문과 완료한 자동 보관을 반복하지 않는다.
2. 개선 diff·적용/보류/제외·새 지침 version을 실제 회고 화면에 연결하고 미래 작업부터 사용한다. 기존 ContextManifest·원래 결과·권한 규칙을 소급 변경하지 않는다.
3. 이어 P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export를 진행한다. 회고/초안/보관 receipt/proof·원문/경로/수동 이유/오류는 공개 export에서 제외한다. 실제 모델 smoke/파일럿은 별도 허용 경계를 유지한다.
4. 자동 보관은 회고 생성/원래 호출 확인에서만 실행하며 읽기 전용 load/open은 재실행하지 않는다. 보관 실패/재개방에는 receipt 조회 후 기존 명시 보관을 사용한다.32KiB 초과 전체 근거의 분할 생성과 unknown 호출 복구 UX는 별도 남은 범위다.
5. 관련123개 회귀·정적 렌더의 버튼 placeholder 한계·release/보존은 §47을 따른다. 빌드 전 공간을 확인하고 기존 파일을 삭제하지 않는다. 같은 checkout·단일 agent·미커밋·실제 모델/추가 전송/비용/사용자 checkout/외부 서비스·Git 경계를 유지한다. 승인된 합성 후속은 추가 승인 질문 없이 계속한다.


### Workflow P7-D 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P7-D·WORKFLOW-091·backlog 최신 절·validation §46과 P7 남은 요구/관련 코드·시험만 읽는다. 이전 Claude/P0~P7-C 전문을 반복하지 않는다.
2. 명시 보관의 gate·원래 결과 보존·활성/보관 목록은 연결했다. 자동 보관은 아직 없다. 완료 회고 뒤 자동 연결 시 보관 실패가 저장된 회고/개발 결과를 실패로 바꾸지 않게 하고 화면도 새 보관 기록을 조회하도록 연결한다.32KiB 회고 한도/큰 완료 작업의 분할 생성은 별도 남은 제약이다.
3. 개선 diff·적용/보류/제외·새 지침 version을 실제 화면에 연결하고 미래 작업부터 사용한다. 이어 P8 성과/비교·수동 A/block 시간/사전 배분·익명 export를 진행한다. 회고/초안/보관 proof/원문/경로/수동 이유/오류는 공개 export에서 제외한다.
4. 최종 관련 회귀·릴리스·보존과 선행 실패는 §46을 따른다. native/부모 SIGKILL/전체 suite/actual gate 및 이전 결합 실패는 별도다. 빌드 전 디스크 공간을 다시 확인하고 기존 파일을 삭제하지 않는다.
5. 같은 checkout·단일 agent·모든 미커밋을 보존한다. 승인된 합성 후속은 추가 승인 질문 없이 계속한다. commit/push/PR/merge·새 개발 worktree/subagent·실제 모델/추가 개인 전송·비용·사용자 checkout 반영·외부 서비스/기기/계정/게시·Mac 잠금 접근은 하지 않는다.


### Workflow P7-C 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P7-C·WORKFLOW-090·backlog 최신 절·validation §45와 P7 남은 요구/관련 코드·시험만 읽는다. 기존 Claude/P0~P6·P7-A/B 전문을 반복하지 않는다.
2. 합성 회고 생성·인용 검증·같은 작업 usage·실패한 회고만 재시도는 연결했다. 미확인 호출은 원래 실행 조회만 허용하며 파일 부재/usage final로 종료를 확정하지 않는다.32KiB를 넘는 입력은 예약 전에 실패하며 대형 기록 분할 처리는 아직 없다.
3. 다음은 **결과/회고 저장·모든 provider/검증/반영/E2E 자식 종료 근거를 대조한 보관**이다. 원래 결과/기한/시도/ContextManifest와 원문/worktree를 유지한다. 새로운 회고 runtime 자식과 pending 호출도 보관 gate에 반드시 포함한다. 조회 API나 표시만으로 보관 구현을 주장하지 않는다.
4. 개선 diff·적용/보류/제외·새 지침 version을 실제 사용자 흐름에 연결하고 미래 작업부터 사용한다. 이어 P8 성과/비교·수동 A/block 공통 시간/사전 배분·익명 export를 진행한다. 회고 본문/원문/경로/수동 이유/오류는 공개 serializer에서 제외한다.
5. 최종124개 회귀와 릴리스/보존·선행 컴파일 실패는 §45를 따른다. native/부모 SIGKILL/전체 Swift/Python/actual gate와 이전 결합 실패는 별도다. 빌드 전에 공간을 다시 확인하고 기존 파일을 삭제하지 않는다.
6. 같은 checkout·단일 agent·모든 미커밋을 유지한다. 승인된 합성 후속에는 추가 승인 질문이 필요 없다. commit/push/PR/merge·새 개발 worktree/subagent·실제 모델/추가 개인 원문 전송·비용·사용자 checkout 반영·외부 서비스/기기/계정/게시·Mac 잠금 접근을 하지 않는다.


### Workflow P7-B 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P7-B·WORKFLOW-089·backlog 최신 절·validation §44와 P7 남은 요구/관련 코드·시험만 읽는다. P7-A·기존 Claude/P0~P6 전문을 반복하지 않는다.
2. 다음은 **합성 Codex 회고 생성**이다. P7-B의 `WorkflowRetrospectiveRecord`는 불변 근거 모음이다. 실제 회고 초안·관찰/원인 가설·유효한 근거 인용 검증·같은 작업의 회고 usage·실패한 회고만 재시도하는 흐름을 연결한다. 현재 usage 집계는 계획/실행 호출만 포함하며 회고 호출은 아직 없다.
3. 이어 결과/회고 저장·모든 제공자/검증/반영/E2E 자식 종료 근거 뒤 보관하고 원문/worktree는 삭제하지 않는다. 원래 실패/기한/횟수는 유지한다. 개선 diff·적용/보류/제외를 실제 화면에 연결하고 새 지침 version은 미래 작업부터 사용한다.
4. 이어 P8 성과/비교 측정·수동 A/block 공통 시간/사전 배분·익명 export를 진행한다. 사람 시간의 포착 완전성을 자동 확정하거나 설문·usage 누락을0으로 채우지 않는다. 회고 근거 본문/오류/이유/경로는 로컬 자료이며 공개 export에 넣지 않는다.
5. 최종88개 통과·새 UI fixture 실패 및 외래 응답 회귀는 §44를 따른다. 기존 결합 실패와 native/부모 SIGKILL/전체 suite/actual gate 미검증을 분리 유지한다. 빌드 전 디스크 여유를 확인하고 기존 파일은 삭제하지 않는다.
6. 같은 checkout·단일 agent·모든 미커밋을 보존한다. 합성 후속에 추가 승인 질문은 필요 없다. commit/push/PR/merge·새 개발 worktree/subagent·실제 모델/추가 원문 전송·비용·사용자 checkout 반영·외부 서비스/기기/계정/게시 및 Mac 잠금 접근을 하지 않는다.


### Workflow P7-A 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P7-A·WORKFLOW-088·backlog 최신 절·validation §43와 P7 회고/보관/지침 관련 코드·시험만 읽는다. MASTER_PLAN 전체와 이전 Claude/P0~P6 검토를 반복하지 않는다.
2. 사람 측정은 구현되어 있다. 다음은 P7의 결과/실패/수동 개입/검증/usage 근거 수집 → 합성 Codex 회고 요청/usage 귀속 → 회고 실패만 재시도 → 결과/회고 저장·모든 자식 종료 확인 후 보관 → 개선 diff와 미래 지침 version 적용이다. 실제 목록·상세·적용/보류/제외 사용자 흐름을 연결한다. 원문/worktree를 삭제하거나 원래 실패를 성공으로 바꾸지 않는다.
3. 이어 P8 성과/비교 측정·수동 A·block 공통 시간/동일 배분·익명 export를 진행한다. P7-A의 기록된 구간 합계를 완전한 K1로 자동 채택하지 않는다. 선택 설문/시간 누락은 0으로 채우지 않는다.
4. §43 최종81개 통과와 이전 결합 실패를 분리한다. native/키보드/큰 글씨·부모 SIGKILL·전체 Swift/Python·actual gate는 미검증이다. 빌드 전 디스크 여유를 확인하며 기존 파일을 삭제하지 않는다.
5. 같은 checkout·단일 agent·모든 미커밋을 보존한다. 합성 후속은 추가 승인 없이 진행하되 commit/push/PR/merge·새 개발 worktree/subagent·실제 모델/개인 전송·비용·사용자 checkout 반영·외부 서비스/기기/계정/게시와 Mac 잠금 접근을 하지 않는다.

### Workflow P6-K 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P6-K·WORKFLOW-087·backlog 최신 절·validation §42와 P7 관련 설계/코드/시험만 읽는다. 이전 Claude 검토·P0~P6 전문을 반복하지 않는다. 같은 checkout·단일 agent·모든 미커밋을 보존한다.
2. P7 회고/보관·지침/사람 측정부터 계속한다. 결과/실패/수동 개입/검증/usage의 근거를 모으고 회고 저장 실패만 재시도한다. 종료 확인·근거 저장 뒤 보관하며 원문/worktree를 삭제하거나 원래 실패를 성공으로 바꾸지 않는다. 개선은 미래 지침 version, 선택 설문 미응답은 누락으로 보존한다. 이후 P8 성과/export를 진행한다.
3. 새 초안은 별도 목표·현재 scope·계획/검토/승인이다. 원래 실행의 control/deadline/결과·예약/시도 횟수와 기존 base·검토 gate를 전역 완화하지 않는다. 기존 메뉴/조회 API만으로 사용자 흐름을 대신하지 않는다.
4. §42의 최종75개 통과와 기존31개 중1실패/단독 대조를 구분한다. §40의 기존22개 중4실패/6 issues 및 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패를 별도로 유지한다. 빌드 전에 디스크 여유를 다시 확인하고 기존 파일을 삭제하지 않는다.
5. 승인된 합성 후속에는 추가 승인 질문이 필요 없다. commit/push/PR/merge·새 개발 worktree·subagent·실제 모델/개인 원문 전송·사용자 checkout 반영·비용/외부 서비스/기기/계정/게시를 실행하지 않는다. Mac 잠금 접근을 반복하거나 우회하지 않는다.


### Workflow P6-J 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P6-J·WORKFLOW-086·backlog 최신 절·validation §41과 새 구현 후속에 필요한 코드/시험만 읽는다. MASTER_PLAN 전체·과거 Claude/P0~P6 전문을 반복하지 않는다. 같은 checkout·단일 agent·모든 미커밋을 보존한다.
2. 기한 경과·미완료/미승인 작업에서 원래 실행/근거·기한·실패·예약/시도 횟수를 보존하는 새 구현 초안/출처·중복 방지·새 계획 승인 사용자 흐름을 연결한다. 기존 `새 작업` 메뉴/안내나 조회 API만으로 대체하지 않는다. 새 최초 반영 승인은 이미 검토 승인된 후보만 처리하며 이 분기를 구현한 것이 아니다.
3. 이어 P7 회고/보관·지침/사람 측정과 P8 성과/export를 진행한다. 모든 새 동작은 별도 실행/승인 경계이며 원래 control/deadline/결과를 되돌리지 않는다. 전체 aggregate terminal/보관 전이는 아직 없다.
4. §41의 실제 통과 집합과 §40의 기존 결합22개 중4실패/6 issues·각 단독 통과·초기1초 시험을 구분한다. 앞선 P6-H/P6-B/P5-B/P3-O/P3-L·성능 실패와 원인을 합치거나 해결로 닫지 않는다. 빌드 전에 공간을 재확인하고 기존 파일을 삭제하지 않는다.
5. 합성 후속은 추가 승인 없이 진행한다. Git 협업·새 개발 worktree·subagent·실제 사용자 checkout 반영/모델·추가 개인 전송·비용/외부 서비스/기기/계정/게시를 실행하지 않는다. Mac 잠금 접근을 반복하거나 우회하지 않는다.


### Workflow P6-I 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P6-I·WORKFLOW-085·backlog 최신 절·validation §40과 관련 코드/시험만 읽는다. MASTER_PLAN 전체·이전 Claude/P0~P6-H 전문을 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. 반영 intent가 생기기 전 기한 경과 작업의 사용자 흐름을 이어간다. 현재 continuation은 기존 merge intent를 전제로 하므로 처음 반영 승인 전 기한이 지난 작업을 해결했다고 하지 않는다. 새 구현 경계와 기존 승인 후보의 새 반영 경계를 구분하고 원래 기한/control/결과/횟수·기존 전역 gate를 바꾸지 않는다.
3. 이어 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다. 새 continuation 파일·intent/명령 연결과 원래 실행/종료 확인/취소·새 반영/E2E history를 함께 대조한다. aggregate terminal/보관 전이는 아직 없다. 조회 API만 추가하지 않는다.
4. §40의 새 시험35/기존 기한·검토38 통과와 기존 결합22개 중4실패(6 issues)·각 단독 대조를 구분한다. 초기1초 시험도 별도 기록이다. 기존 P3-O/P3-L·성능·P5-B/P6-B/P6-H 실패와 원인을 합치지 않는다. 빌드 전에 공간을 확인하며 기존 파일은 삭제하지 않는다.
5. commit/push/PR/merge·새 개발 worktree·subagent·실제 사용자 checkout 반영·실제 모델/추가 개인 전송·비용·외부 서비스/기기/계정·게시는 하지 않는다. Mac 잠금 접근을 반복하거나 우회하지 않는다. 합성 후속에는 추가 승인 질문이 필요 없다.


### Workflow P6-H 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P6-H·WORKFLOW-084·backlog 최신 절·validation §39와 관련 코드/시험만 읽는다. MASTER_PLAN 전체·Claude/P0~P6-G 전문은 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. 기한 경과 후 계속 진행하는 사람 승인 복구 UX를 실제 Workspace/화면으로 이어간다. 현재 종료 확인은 실행 권한이 아니며 새 반영/파일 갱신/E2E는 기존 기한·현재성·검토 gate로 차단된다. 원래 기한/control/결과/횟수를 수정하거나 전역 gate를 완화해 우회하지 않는다. 승인 근거·범위·현재성·새 실행 경계를 명확히 한다.
3. 이어 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다. 새 종료 확인/취소·새 반영 승인·E2E history를 원래 실행 근거와 함께 대조한다. aggregate terminal/보관 전이는 아직 없으며 조회 API만으로 사용자 흐름을 대신하지 않는다.
4. 이번 결합32개 중 기존 취소 시험1개 실패(30초 뒤 review nil)와 단독1개 통과를 구분한다. 원인 미확정이며 선행 P3-O/P3-L·성능·P5-B·P6-B 실패와 합치거나 후속 통과로 닫지 않는다. 빌드 전 공간을 확인한다.
5. 기존 파일 삭제·commit/push/PR/merge·새 개발 worktree·subagent·실제 사용자 checkout 반영·실제 모델/추가 개인 전송·비용·외부 서비스/기기/계정·게시는 하지 않는다. Mac 잠금 접근을 반복하거나 우회하지 않는다. 합성 후속에는 추가 승인 질문이 필요 없다.

### Workflow P6-G 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P6-G·WORKFLOW-083·backlog 최신 절·validation §38과 관련 코드/시험만 읽는다. MASTER_PLAN 전체·Claude/P0~P6-F 전문을 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. 미확인 반영/E2E 자식과 기한 경과 후 계속 진행하는 사람 확인 복구 UX를 실제 Workspace/화면으로 이어간다. 현재 취소 경로는 정확한 미반영 상태와 자식 종료가 확인된 경우만 허용하며, 기한 경과 새 승인은 차단한다. 기존 base·현재성·기한·검토 gate를 전역 완화하지 않고 원래 결과를 성공으로 바꾸지 않는다.
3. 이어 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다. 원래 취소/새 승인·반영·E2E와 실행 근거를 다시 대조해야 하며 aggregate terminal/보관은 아직 없다.
4. §38의 실제 검증과 기존 미해결 gate를 유지한다. 빌드 전 공간을 확인한다. 기존 파일 삭제·실제 사용자 checkout 반영·실제 모델/추가 원문 전송·비용·외부 서비스/기기/계정·게시·commit/push/PR/merge·새 개발 worktree·subagent는 하지 않는다. 합성 후속에는 추가 승인 질문이 필요 없다.


### Workflow P6-F 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P6-F·WORKFLOW-082·backlog 최신 절·validation §37과 관련 코드/시험만 읽는다. MASTER_PLAN 전체·Claude/P0~P6-E 전문을 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. 미반영 intent 취소/새 승인과 미확인 자식 또는 기한 경과의 사람 확인 복구 UX를 실제 Workspace/화면으로 이어간다. 기존 base·현재성·기한·검토 gate를 전역 완화하거나 기존 결과를 성공으로 바꾸지 않는다. 반영 intent 존재 시 기존 구현 제어는 계속 차단하며 전용 복구 동작으로 처리한다.
3. 이어 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다. 전체 진행 요약은 관측값이며 aggregate terminal/보관 전이는 아직 구현하지 않았다. 새 회고/보관은 원래 실행·반영·E2E 근거를 다시 대조해야 한다.
4. §37의 실제 검증 범위와 기존 미해결 gate를 유지한다. 빌드 전 공간을 확인하고 기존 파일 삭제·실제 사용자 checkout 반영·실제 모델/추가 원문 전송·비용·외부 서비스/기기/계정·게시·commit/push/PR/merge·새 개발 worktree·subagent는 하지 않는다. 합성 후속에는 추가 승인 질문이 필요 없다.

### Workflow P6-E 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P6-E·WORKFLOW-081·backlog 최신 절·validation §36과 관련 코드/시험만 읽는다. MASTER_PLAN 전체·Claude/P0~P6-D 전문을 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. 반영/E2E 이후 전체 진행 상태와 후속 재개를 실제 Workspace/화면에 연결한다. 현재 원래 작업의 aggregate/실행 control은 반영/E2E 결과와 별개이므로 완료·실패·미설정/미실행·미확인을 정확히 구분한다. 기존 후보 성공을 E2E나 작업 전체 성공으로 승격하지 않는다.
3. 미반영 intent 취소/새 승인과 미확인 자식 또는 기한 경과의 사람 확인 복구 UX를 이어간다. 기존 base·현재성·기한·검토 gate를 전역 완화하지 않는다. 이어 P7 회고/보관·지침·사람 측정, P8 성과/export를 계속한다.
4. §36의 실제 검증 범위와 기존 미해결 gate를 유지한다. 빌드 전 디스크를 확인하고 기존 파일 삭제·실제 사용자 checkout 반영·실제 모델/추가 원문 전송·비용·외부 서비스/기기/계정·게시·commit/push/PR/merge·새 개발 worktree·subagent는 하지 않는다. 합성 후속 구현에는 추가 승인 질문이 필요 없다.

### Workflow P6-D 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P6-D·WORKFLOW-080·backlog 최신 절·validation §35와 새 보완 코드/시험만 읽는다. MASTER_PLAN 전체나 Claude/P0~P6-C 검토를 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. 계획 P6의 실패 fingerprint와 원래 artifact/candidate에 묶인 후속 초안 중복 방지를 실제 Workspace/화면에 연결한다. E2E 실패가 기존 반영을 되돌리거나 새 작업을 자동 실행하지 않도록 한다. 단순 조회 API로 대체하지 않는다.
3. 반영/E2E 이후 전체 진행 상태와 후속 재개, 미반영 intent 취소/새 승인, 미확인 자식 또는 기한 경과의 사람 확인 복구 UX를 이어간다. 원래 base·현재성·기한·검토 gate를 전역 완화하지 않는다. 이어 P7 회고/보관·사람 측정, P8 성과/export를 구현한다.
4. §35의 실제 검증 범위와 미완료 gate를 따른다. P3-O/P3-L·성능·P5-B diamond 지연·P6-B 결합 실패는 유지하며 Mac 잠금에 반복/우회 접근하지 않는다. 빌드 전 디스크를 다시 확인하고 기존 파일을 삭제하지 않는다. commit/push/PR/merge·새 개발 worktree·subagent는 만들지 않는다. 합성 후속에는 추가 승인 질문이 필요 없으며 actual 모델/checkout/전송·비용/외부 서비스/기기·계정/게시 경계는 유지한다.

### Workflow P6-C 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P6-C·WORKFLOW-079·backlog 최신 절·validation §34와 관련 새 코드/시험만 읽는다. MASTER_PLAN 전체·과거 Claude/P0~P6-B 검토 전문을 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. 계획 P6·설계 §7.1의 후보 보완을 실제 Workspace/화면 흐름으로 구현한다. 명시 선택한 직전 artifact를 입력으로 새 attempt/새 immutable artifact·새 후보·재검증/재검토로 연결한다. 기존 retry는 최초 입력 재시도이므로 보완 입력으로 오인하지 않는다. 실패 fingerprint/artifact에 묶인 후속 초안 중복 방지도 남는다.
3. 반영/E2E 이후 전체 상태·재개와 미반영 intent 취소/새 승인·미확인 자식/기한 경과의 사람 확인 복구 UX를 이어간다. 원래 base/현재성/기한/검토 gate를 전역 완화하거나 기존 결과를 성공으로 바꾸지 않는다. 이후 P7 회고/보관·사람 측정, P8 성과/export를 계속한다.
4. 실제 검증 범위와 남은 gate는 §34를 따른다. P3-O/P3-L·성능 및 P5-B diamond 지연은 유지하고 Mac 잠금 접근을 반복/우회하지 않는다. 빌드 전 디스크를 확인하며 기존 파일 삭제·commit/push/PR/merge·새 개발 worktree·subagent는 만들지 않는다. 합성 후속에 새 승인 질문은 필요 없고 actual 모델/사용자 checkout/추가 전송·비용/외부 서비스/기기·계정/게시 경계는 유지한다.

### Workflow P6-B 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P6-B·WORKFLOW-078·backlog 최신 절·validation §33와 관련 새 코드/시험만 읽는다. 과거 MASTER_PLAN 전체/Claude/P0~P6-A 전문을 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. 계획 P6·설계 §7.2의 반영 후 E2E를 실제 Workspace/화면 흐름으로 구현한다. 정확한 반영 candidate의 전용 Git 검증 worktree를 고정 등록 명령으로 검사하고, 준비 Git와 검증 자식의 identity/GO/종료·중단/결과를 별도 보존한다. target checkout을 cwd로 쓰거나 원래 runner/base 검사를 전역 완화하지 않는다. 반영 성공과 E2E 실패/timeout/미설정/미실행을 구분하며 자동 revert·재실행하지 않는다.
3. 보완은 직전 artifact를 입력으로 하는 새 attempt/후보·재검증·재검토로 연결한다. 일반 retry는 이 입력 선택을 대신하지 않는다. 미반영 intent의 명시 취소/새 승인, 종료 미확인·기한 경과 복구 UX도 남는다. 이어 P7 회고/보관·사람 측정, P8 성과/export를 계속한다.
4. 최종 검증/별도 실패와 남은 gate는 §33을 따른다. 기존 P3-O/P3-L·성능과 P5-B diamond 지연은 유지한다. Mac 잠금 접근을 반복/우회하지 않는다. 빌드 전 디스크를 확인하며 기존 파일 삭제·commit/push/PR/merge·새 개발 worktree·subagent를 만들지 않는다. 실제 사용자 checkout/모델/추가 개인 전송·비용/외부 서비스/기기·계정/게시 경계를 유지한다.

### Workflow P6-A 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P6-A·WORKFLOW-077·backlog 최신 절·validation §32와 관련 새 코드/시험만 읽는다. MASTER_PLAN 전체나 과거 Claude/P0~P5 전문을 반복하지 않는다. 같은 checkout/단일 agent·미커밋을 보존한다.
2. 구현 계획 P6·설계 §7.2를 기준으로 정확한 후보의 명시 합성 반영/CAS·두 tree 갱신·중단 관측/사람 승인 복구·별도 E2E를 구현한다. 조회 snapshot을 durable 승인으로 쓰지 않는다. 기존 artifact/open/planning scope/runner의 base HEAD 가정 때문에 반영 후 복원이 막히는 경계를 먼저 해결하되 전역 검사를 완화하지 않는다. 후보 보완은 새 artifact/후보·재검증·재검토로 연결한다. 지금 화면에는 조회와 기존 review 결정만 있다.
3. P7 회고/보관·사람 측정, P8 성과/export를 계속한다. P6/P5 전체와 실제 모델·actual gate는 아직 미완료다. 기존 실패·성능을 후속 통과로 닫지 않는다. Mac 잠금 접근을 반복/우회하지 않는다.
4. 빌드 전 여유 공간을 확인한다. 기존 파일 삭제·commit/push/PR/merge·새 개발 worktree·subagent는 하지 않는다. 실제 사용자 checkout·모델/추가 개인 전송·비용/외부 서비스/기기·계정/게시 경계를 유지한다. 합성 후속에는 새 승인 질문이 필요 없다.

### Workflow P5-B 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P5-B·WORKFLOW-076·backlog 최신 절·validation §31과 관련 코드/시험만 먼저 읽는다. 같은 checkout/단일 agent·미커밋을 보존하고 MASTER_PLAN 전체나 과거 Claude/P0~P5-A 전문은 반복하지 않는다.
2. 요청 도착순/원문 창·두 프로젝트 diamond 실제 owner·취소/close·준비 중 pause/resume·후속 부모 종료의 합성 범위는 §31의 최종 결과를 따른다. 실제 UI/성능·복원 부분 준비물 복구 UX는 미완료다. 디스크를 확인하고, 공간이 부족하면 §31의 index/debug 심볼을 끈 실행을 구분해 기록한다. 기존 파일 삭제는 허용된 것으로 간주하지 않는다.
3. `docs/workflow-mvp-implementation-plan.md` P6와 설계 §7.2를 읽고 기존 candidate/runner/review 경계를 재사용해 후보 검토/보완→정확한 후보의 명시 합성 반영→E2E 흐름을 구현한다. API만 추가하고 화면 완료라고 하지 않는다. 실제 사용자 checkout에는 반영하지 않는다.
4. 이어 P7 회고/보관·사람 측정, P8 성과/export를 계속한다. Mac 잠금이 지속되면 UI 접근을 반복/우회하지 않는다. P3-O/P3-L 원래 실패·성능은 별도로 유지하고, 실제 모델/전송·비용/외부 서비스/기기·계정/게시 경계를 지킨다. 합성 후속은 추가 승인 불필요다.

### Workflow P5-A 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P5-A·WORKFLOW-075·backlog 최신 절·validation §30와 관련 코드/시험만 먼저 읽는다. 같은 checkout/단일 agent·모든 미커밋을 보존하고 MASTER_PLAN 전체나 이전 Claude/P0~P4-B 전문은 반복하지 않는다.
2. P5 요청함·원래 scope 답변·접수 전용 조회·전역 event delta/gap 복원·owner 결과 확정/후속 검토가 현재 화면에 연결됐다. 남은 원문 열기·요청 도착순·두 프로젝트 diamond 실제 owner E2E·취소/부모 종료/준비 중 일시정지 경계를 보완한다. 최신 검증/fixture는 §30을 따른다.
3. 이어 P6 통합 후보·Claude 보완·명시 반영/E2E, P7 회고/사람 측정, P8 성과/export를 계속한다. 합성 후속은 추가 승인 불필요다. Mac 잠금이 유지되면 UI 접근을 반복하거나 우회하지 않는다. P3-O/P3-L 원래 결합 실패와 성능 문제는 분리해서 조사하며 실제 모델/전송·비용/외부 서비스/기기·계정/사용자 브랜치 반영/게시 경계를 유지한다.

### Workflow P4-B 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P4-B·WORKFLOW-074·backlog 최신 절·validation §29와 관련 코드/시험만 읽는다. 같은 checkout/단일 agent·모든 미커밋을 보존하고 이전 Claude 검토/P0~P4-A 전문을 반복하지 않는다.
2. 계획 호출/승인 접수/미제출 최초 시작 복구와 planning usage 집계는 현재 화면에 연결됐다. 다음은 P5의 live owner provider 답변·event sequence·자동 finalize/후속 단계 진행·확인할 일 화면이다. 기존 router/bridge/orchestrator를 재사용하며 조회 API만 늘려 완료로 표시하지 않는다. 합성 후속에 추가 승인 질문은 필요 없다.
3. 실제 UI 가용성은 Mac 잠금으로 차단됐다. 잠금이 지속되면 반복 접근/우회를 하지 않고 미검증으로 남긴다. P3-O/P3-L 원래 결합 실패·성능 gate는 별도 근거로 조사하며 P6~P8도 계속한다. 실제 모델/추가 전송·비용·외부 서비스/기기/계정/사용자 브랜치 반영·게시 경계는 유지한다.

### Workflow P4-A 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P4-A·WORKFLOW-073·backlog 최신 절·validation §28과 실제 코드/시험을 먼저 읽는다. 이전 Claude 검토/P0~P3-Q 전문을 반복하지 않는다. 같은 checkout/단일 agent·미커밋을 보존한다.
2. P4 새 작업→계획 검토→명시 승인→합성 단계 시작은 연결됐다. 계획 호출의 미확인/실패/완료 후 aggregate 저장 실패를 원래 intent/runtime 근거로 복구하는 UI, 명시 미접수 확인, 계획·검토 usage 귀속/집계를 먼저 보완한다. 이어 현재 Workspace owner에서 P5 live provider 답변·event sequence·후속 finalize/단계 진행과 native UI를 연결한다. Mac 잠금이 지속되면 UI 도구를 반복하지 않고 미검증으로 남긴다.
3. P3-O/P3-L 원래 결합 실패·성능 gate는 별도로 조사하고 P6~P8 계획도 계속한다. 이번79개로 과거 실패나 실제 제품 gate를 닫지 않는다. 실제 모델/추가 개인 원문 전송·비용·외부 서비스/기기/계정/사용자 브랜치 반영·게시 경계를 유지한다. 합성 후속에는 새 승인 질문이 필요 없다.

### Workflow P3-Q 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-Q·WORKFLOW-072·backlog 최신 절·validation §27과 실제 코드/시험을 확인한다. 이전 Claude 검토/P0~P3-P 전문은 반복하지 않는다. 같은 checkout/단일 agent·미커밋을 보존한다.
2. 복원 전용 Workflow UI와 사람 확인 재개는 연결됐다. 다음은 P4 계획 작성/검토/보완·명시 승인에서 합성 단계 실행까지의 실제 사용자 흐름이다. P5 live provider 답변·event sequence 진행/이력·키보드/큰 글씨/두 프로젝트 UI와 P6~P8을 이어간다. 기존 250ms gate를 포함한 미해결 성능을 UI 연결로 닫지 않는다.
3. P3-O/P3-L 원래 결합 실패는 좁힌 근거/가설로 조사하고 전체 P3 gate를 별도로 판정한다. 이번69개·static render는 해결 근거가 아니다. 실제 모델/전송/비용·외부 서비스/기기/게시 경계를 유지하며 합성 후속에 재승인 질문은 필요 없다.

### Workflow P3-P 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-P·WORKFLOW-071·backlog 최신 절·validation §26과 관련 코드/시험을 확인한다. 이전 Claude 검토/P0~P3-O 전문은 반복하지 않는다. 같은 checkout/단일 agent·미커밋을 보존한다.
2. 후보 업무 review 결정/복구·단계 완료 API는 연결됐다. P3-I 기존 code/finalization 사람 확인·원래 기록 조회/재개와 P4/P5 명시 workflow 진입·계획 승인·검토 결정 화면·관측 수명/report·usage summary를 정본 화면/수명에 함께 연결한다. API만으로 UI 완료를 주장하지 않는다.
3. P3-O/P3-L 원래 결합 실패·성능 미해결을 새75개 통과로 닫지 않는다. 필요한 실패 근거의 좁힌 가설 조사와 전체 P3 gate 뒤 승인된 이후 계획을 계속한다. 합성 후속에 새 승인은 불필요하며 실제 모델/전송/비용·외부 변경/기기·게시 경계를 유지한다.

### Workflow P3-O 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-O·WORKFLOW-070·backlog 최신 절·validation §25와 관련 코드/시험만 확인한다. 이전 Claude 검토/P0~P3-N 전문은 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. 후보 자동 선택/제출·복구/검토 입력 고정은 연결됐다. 이번82개 결합14실패를 집중 통과로 닫지 말고 원래 로그/좁힌 진단으로 조사한다. 기존 P3-L 및 성능 미해결도 유지한다. 무가설 전체 반복·기준/동시 설정 완화는 하지 않는다.
3. 업무 review/router 결정 보존·review 단계 완료, P3-I 기존 사람 확인/원래 기록 조회·재개, P4/P5 UI·관측 수명/report·usage summary, 전체 P3 gate와 승인된 이후 계획을 계속한다. 합성 후속에는 새 승인 불필요이며 실제 모델/전송/비용·외부 변경/기기·게시 경계를 유지한다.

### Workflow P3-N 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-N·WORKFLOW-069·backlog 최신 절·validation §24와 관련 코드/시험만 확인한다. 이전 Claude 검토/P0~P3-M 전문은 반복하지 않는다. 같은 checkout/단일 agent·기존 미커밋을 보존한다.
2. 후보 runner/근거/자격 조회는 연결됐다. 원래 run ID의 자동 selection·제출/복구 orchestration, 업무 review/router·단계 완료, P3-I 사람 확인/원래 해제 기록 조회·재개, P4/P5 UI/관측 수명/report·usage summary와 전체 P3 gate 및 승인된 이후 계획을 계속한다. API를 화면 완료로 표시하지 않으며 합성 후속에는 새 승인이 필요 없다.
3. 과거 P3-L 실패와 기존 성능 미해결을 유지한다. 필요 시 §22의 원래 진단을 이용해 좁힌 가설만 조사하고, 후속 통과·무가설 전체 반복·기준 완화로 닫지 않는다. 실제 모델/전송/비용/외부 서비스/기기/계정/반영·게시 경계도 유지한다.

### Workflow P3-M 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-M·WORKFLOW-068·backlog 최신 절·validation §23과 관련 소스/시험만 확인한다. 실패 원본이 필요할 때 §22를 읽고 이전 P0~P3-L 전문을 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. usage 집계는 연결됐다. UI 관측 수명/report와 새 summary 표시·사람 확인/원래 해제 기록 조회·재개·업무 review/router·통합 candidate validation/전체 P3 gate와 이후 승인 계획을 계속한다. UI 정본은 P4/P5이며 synthetic 후속에는 새 승인 질문이 필요 없다.
3. P3-L 결합321개/집중44개 실패와 과거 성능 미해결을 유지한다. 이번 좁힌3개·경합8표본은 재현 실패다. 기존 진단을 이용한 가설 조사만 진행하고 전체 부하 무가설 반복·기준 완화·정상 표본으로 종결하지 않는다. 실제 모델/전송/비용/외부 서비스/기기/계정/반영/게시 경계도 유지한다.

### Workflow P3-L 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-L·WORKFLOW-067·backlog 최신 절·validation §22와 실제 Git/관련 코드·시험을 읽고 같은 checkout/단일 agent·미커밋을 보존한다.
2. 결합321개의 기존3실패는 좁힌 가설/진단으로 조사한다. 관측 loop의 공유4초 예산, afterGO 시험의 실제 checkpoint 도달 여부, 출력 unknown의 responseNotice를 확인한다. 과거40ms/manifest1초도 해결 처리하지 않는다. 최종 집중 통과·임시 계측의 정상 표본은 실패 원인 증거가 아니다. 무가설 전체 반복·timeout/기준 완화를 하지 않는다.
3. provider 응답10 SIGKILL 경계를 반복 구현하지 말고 UI 관측 수명/report·usage 측정·사람 확인/원래 기록 조회·재개·업무 review/router → 통합 candidate validation/전체 P3 gate 및 승인된 이후 계획을 진행한다. actual gate/추가 전송·비용·서비스·반영·게시 경계를 유지한다. 합성 후속에 새 승인 질문은 필요 없다.

### Workflow P3-K 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-K·WORKFLOW-066·backlog 최신 절·validation §21과 실제 Git/관련 코드·시험을 읽는다. 이전 검토/P0~P3-J 전문을 반복하지 않고 같은 checkout/단일 agent·미커밋을 보존한다.
2. 결합에서 나타난 기존 승인 종료40ms 단언/manifest1초 poll 실패는 좁힌 가설·계측으로 조사한다. 전체 반복·기준 완화·후속 단독 통과로 닫지 않는다. 후손 수명 fixture 변경은 이 문제들/기존250ms·H100ms·I3초를 해결한 근거가 아니다.
3. provider 응답 claim/write의 실제 부모 종료 경계 → UI 관측 수명/report·usage 측정·P3-I 사람 확인/원래 기록 조회·재개·업무 review/router → 통합 candidate validation/전체 P3 gate와 승인된 이후 계획을 계속한다. 현재 router는 provider 전용이며 업무 승인/실제 CLI gate는 열지 않는다. 합성 후속에 새 승인은 필요 없다.

### Workflow P3-J 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-J 인계·WORKFLOW-065·backlog 최신 절·validation §20과 실제 Git/관련 코드·시험을 읽는다. 이전 Claude 검토/P0~P3-I 전문을 반복하지 않고 같은 checkout/단일 agent·미커밋을 보존한다.
2. provider 승인/질문의 업무 귀속·정확 응답/복원 → UI 관측 수명/report·P3-I 사람 확인/원래 해제 기록 조회·재개·review/router → 통합 candidate validation/전체 P3 gate 뒤 승인된 이후 계획을 계속한다. 사용량 nil/unknown/partial·synthetic source와 reported/effective 모델을 구분하고 실제 API/CLI scope gate는 열지 않는다. 합성 후속에 새 승인은 필요 없다.
3. I의 간헐적3초 timeout4개/8issues는 여전히 원인 미확정이다. 필요 시 좁힌 가설/계측으로 조사하며 전체 반복·timeout/기준 완화로 닫지 않는다. 기존250ms·H100ms·새 usage 관측 영향도 별도 미평가다. 종료 해제 API는 실제 사람 확인용이며 모델 도구에 노출/자동 확인하지 않는다.

### Workflow P3-I 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-I 인계·WORKFLOW-064·backlog 최신 절·validation §19와 실제 Git/관련 코드·시험을 확인한다. 이전 Claude 검토/P0~P3-H 전문을 반복하지 않는다. 같은 checkout/단일 agent·미커밋을 보존한다.
2. 집중36 tests의 간헐적3초 timeout은 원인 미확정이다. 좁힌5/임시 계측38/최종 결합265 통과로 해결 처리하지 않는다. 필요 시 실패4개와 GO/수집/launcher 실행 구간에 좁힌 가설·계측을 추가하며 무가설 전체 반복·timeout/기준 완화를 하지 않는다. 기존250ms 미해결과 구분한다.
3. usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·사람 확인/review/router·통합 candidate validation과 전체 P3 gate 뒤 승인된 이후 계획을 계속한다. 원래 snapshot/확인 재개·해제 감사 조회를 UI 흐름에 연결하고, 해제를 검증 성공/자동 retry로 다루지 않는다. actual gate·원래 binding/unknown 슬롯·예산·후손 invalidation을 유지하며 합성 후속에 새 승인을 요구하지 않는다.

### Workflow P3-H 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-H 인계·WORKFLOW-063·backlog 최신 절·validation §18과 실제 Git/관련 코드·시험만 확인한다. 이전 Claude 리뷰/P0~P3-G 전문을 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. runner 자체 부모 SIGKILL/전원 손실의 검증 가능 범위와 미해결 runner/finalization 제출 해제·사람 확인을 실패 회귀부터 진행한다. 최초 selection/progress·runner active 기록/ID·전체 digest를 유지하고 복원 PID signal/unknown 자동 해제를 하지 않는다. 결과 없는 제출은 다른 attempt의 새 검증도 막는다.
3. usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·review/router와 전체 P3 gate 뒤 승인된 이후 계획을 계속한다. `finalizePending`은 provider 시작·검토 승인·통합 candidate validation·전체 완료가 아니다. actual gate·250ms 미해결/새 100ms 관측의 미평가 영향을 유지하며 합성 후속에 새 승인을 요구하지 않는다.

### Workflow P3-G 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-G 인계·WORKFLOW-062·backlog 최신 절·validation §17과 실제 Git/코드/시험만 확인한다. 이전 Claude 리뷰/P0~P3-F 전문을 반복하지 않는다. 같은 checkout/단일 agent·모든 미커밋을 보존한다.
2. 자동 finalize/validation orchestration을 실패 회귀부터 연결한다. 코드 finish는 저장된 runner 실행 ID만, 문서 finish는 원래 전체 runtime 응답/단계별 계약만 채택한다. `prepareReview`·`currentReviewResult`는 현재 전체 producer 집합/원래 completion에 묶인 검토 조회이며 단계 완료/승인·통합 candidate validation을 대신하지 않는다.
3. runner 자체 부모 SIGKILL/전원 손실·미해결 활성 실행 해제와 사람 확인, usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·review/router와 전체 P3 gate 뒤 승인된 이후 계획을 계속한다. 복원 PID를 signal하거나 unknown을 자동 해제하지 않는다. actual gate·250ms 미해결을 유지하며 합성 후속에 새 승인을 요구하지 않는다.

### Workflow P3-F 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-F 인계·WORKFLOW-061·backlog 최신 절·validation §16과 현재 Git/관련 코드/시험만 확인한다. 긴 이전 맥락/Claude 리뷰를 반복하지 않는다. 같은 checkout/단일 agent와 모든 미커밋을 보존한다.
2. 문서 typed artifact·문서/코드 혼합 DAG·현재 유효 artifact 집합의 candidate/검토 binding을 실패 회귀부터 연결한다. P3-F는 implementation-only bridge이며 필수 export 선택은 존재하는 정확한 파일 목록이다. 자동 finalize/validation orchestration·runner 자체 부모 SIGKILL/미해결 실행 해제도 전체 P3 gate 전에 확인한다.
3. usage observer/collector·provider 승인/usage 귀속과 UI 관측 수명/report·review/router, 전체 P3 gate 뒤 승인된 이후 계획을 계속한다. 원래 binding/복구/unknown 슬롯·예산·후손 invalidation/과거 결과를 유지하며 합성 후속에 추가 승인을 요구하지 않는다. actual gate와 250ms 미해결은 우회하지 않는다.

### Workflow P3-E 이후 — 최신 다음 작업 (2026-12-07)

1. 상단 P3-E 인계·WORKFLOW-060·backlog 최신 절·validation §15와 Git/관련 코드/시험만 확인한다. 긴 과거 맥락/Claude 문서 리뷰는 반복하지 않는다. 같은 checkout/단일 agent와 모든 미커밋을 보존한다.
2. artifact/export·ContextManifest/runtime dispatch·고정 runner evidence를 연결하고 현재 attempt/stale·후손 invalidation·문서/코드 혼합 DAG 경계를 실패 회귀부터 확인한다. 역사적 runner 결과만으로 업무 완료를 채택하지 않는다. runner 자체 부모 종료/미해결 활성 실행 해제 검증도 전체 P3 gate 전에 확인한다.
3. usage observer/collector·provider 승인/usage 귀속, UI 관측 수명/report·review/router를 이어가고 전체 P3 gate 뒤 승인된 이후 계획을 계속한다. 기존 binding을 새 예약 전에 열며 원래 command/hash/epoch·journal/child identity·unknown 슬롯·원자 예약/예산과 원래 결과를 유지한다. actual gate와 250ms 미해결 경계를 우회하지 않는다.

### Workflow P3-D 이후 — 최신 다음 작업 (2026-12-07)

1. 맨 위 P3-D 인계·WORKFLOW-059·backlog 최신 절·validation §14와 Git/관련 코드/시험을 직접 확인한다. 긴 과거 맥락/Claude 문서 리뷰는 반복하지 않는다. 같은 checkout/단일 agent와 모든 미커밋을 보존한다.
2. 고정 validation runner의 소유 실행/등록 명령·artifact digest·stdout/stderr/exit/timeout·취소·실패 evidence → artifact/export·ContextManifest/runtime dispatch 연결 → usage collector/observer·provider 승인/usage 귀속을 실패 회귀부터 구현한다. P3-D candidate는 Git 결과이며 테스트 통과나 완료를 뜻하지 않는다.
3. 기존 binding을 새 예약 전에 열고 원래 command/hash/epoch·journal/child identity·unknown 슬롯·예산·후손 invalidation/원래 결과를 유지한다. implementation-only candidate·문서/코드 혼합 DAG와 미지원 저장소 범위를 검토하고 실제 provider gate를 우회하지 않는다. 전체 P3 gate 뒤 승인된 이후 계획을 계속한다.

### Workflow P3-C 이후 — 최신 다음 작업 (2026-12-07)

1. 맨 위 P3-C 인계·WORKFLOW-058·backlog 최신 절·validation §13과 Git/관련 소스/시험만 직접 확인한다. 긴 이전 맥락/리뷰를 반복하지 않는다. 합성 후속은 이미 승인됐으며 추가 승인을 요구하지 않는다.
2. N개 artifact 공간/common Git identity·WorkspaceLease·불변 commit/ref·allowlist export → 고정 검증 runner → usage observer/collector와 provider 승인/usage 귀속의 실패 회귀부터 이어간다. 기존 선행 참조·후손 invalidation·원래 결과·예산·unknown 슬롯/복구를 유지한다.
3. ContextManifest는 실제 저장 계획과 전달 bytes를 묶지만 Git base/candidate/전체 diff의 올바름은 artifact/export 계층이 증명해야 한다. normalized review·기각은 정확한 binding/result digest에 묶이며 UI/router 자동 완료는 아직 없다. 실제 provider 활성화·개인 전송/비용·서비스/게시·250ms gate는 별도로 유지한다.

### Workflow P3-B 이후 — 최신 다음 작업 (2026-12-06)

1. 맨 위 P3-B 인계·WORKFLOW-057·backlog 최신 절·validation §12와 Git/관련 소스/시험만 직접 확인한다. 긴 이전 맥락을 다시 읽지 않는다. 원래 최신 요청은 계속 유효하며 Claude 문서 재검토/P0~P2 반복은 필요 없다.
2. optional runtime 미제출 근거와 기존 workflow 제출 필드를 혼동하지 않는다. 복원은 조회만 하고 binding은 새 예약 전에 생성한다. command/hash/epoch/expected revision·unknown 슬롯·원자 예약·예산·후손 invalidation/불변 결과를 유지한다.
3. 역할별 Codex/read-only Claude·ContextManifest/review → N개 artifact/common Git identity/lease·불변 commit/ref → 고정 검증 runner·usage 관측/수집의 실패 회귀부터 단일 agent로 진행한다. 주기 관측 API는 구현됐으나 UI 수명·report 표시 연결은 남았다. 합성 후속에 추가 승인을 요구하지 않고 실제 모델/자료/비용/서비스/게시 gate는 유지한다.

### Workflow P3-A 이후 — 최신 다음 작업 (2026-12-06)

1. 맨 위 P3-A 인계·WORKFLOW-056·validation §11·backlog 최신 절과 실제 소스/시험/Git 상태를 읽는다. P3-A는 runtime 기반의 합성 완료이며 P3 전체 gate와 구분한다. 긴 이전 맥락 전문은 다시 읽지 않는다.
2. binding을 예약 전에 생성하고 복원 command는 조회만 한다. 현재 generic 실행기는 synthetic implementation뿐이다. `WorkflowRuntimeLaunch`에 실제 provider/context 연결을 추가할 때 actual gate를 우회하지 않는다. 원래 command/receipt·journal/자식 identity, expectedCommandRevision, immutable 결과/후손 stale, retry budget을 유지한다.
3. 남은 P3 adapter/ContextManifest/review/artifact/validation/usage·workflow 부모 SIGKILL/주기 관측을 실패 회귀부터 진행한다. 정본의 실제 gate와 기존 250ms 미해결을 유지하고, 이미 승인된 합성 구현은 재확인 없이 계속한다. 같은 checkout/단일 agent로 모든 미커밋을 보존한다.

### Workflow P3 실행 — 최신 다음 작업 (2026-12-06)

1. 맨 위 P2 완료 인계·WORKFLOW-055·validation §10과 현재 소스/시험/Git 상태를 확인한다. Claude 문서 검토/P0/P1/P2를 다시 실행 전 상태로 되돌리지 않고 모든 미커밋을 보존한다.
2. 검토된 P3의 실패 회귀 → runtime binding/등록/capability → artifact/ContextManifest/review/validation/usage 연결 → 좁은 합성 검증 순서로 단일 agent가 진행한다. P2의 unknown 슬롯·expectedCommandRevision·원자 예약·후손 invalidation·예산 보존을 유지한다.
3. 실제 adapter/모델/개인 전송/비용·기기/서비스/계정·사용자 브랜치 반영/게시와 기존 250ms gate를 유지한다. actual gate와 무관한 합성은 새 승인 없이 진행한다. 아래 P2 실행은 이전 인계다.

### Workflow P2 실행 — 최신 다음 작업 (2026-12-06)

1. 맨 위 P1 완료 인계·WORKFLOW-054·validation §9, 현재 소스/시험과 Git 상태를 확인한다. Claude 검토/P0/P1을 완료 전 상태로 되돌리지 않고 모든 미커밋을 보존한다.
2. 검토된 P2의 실패 회귀 → 그래프/스케줄러/코디네이터 → 두 프로젝트 합성 diamond·중복 완료·순서 역전·취소·복원 검증을 단일 agent로 진행한다. graph의 완료는 typed synthetic artifact/validation evidence에 묶고 실제 실행 성공으로 표시하지 않는다.
3. P2 이후 단계별 계획을 이어가되 실제 adapter/모델/개인 전송/비용·기기/서비스/계정·사용자 브랜치 반영/게시와 기존 250ms gate를 유지한다. 새 승인/같은 설계 확인을 반복 요청하지 않는다.

아래 다음 작업은 P1 완료 이전 기록이다.

### Workflow P1 실행 — 최신 다음 작업 (2026-12-06)

1. 위 최신 인계·WORKFLOW-053·workflow 정본/검토/validation과 현재 Git·코드를 확인한다. P0 실제 문서 리뷰/40개 합성 통과를 반복 요청 없이 이어받는다.
2. `executing-plans`에 따라 P1의 실패 회귀 → 모델/policy/측정 값 → 별도 sidecar store/intent/event → 복구/중복/저장 실패 검증을 좁게 진행한다. 기존 source/runtime DB·guard·모바일 DTO는 변경하지 않는다.
3. P1 완료 후 단계별 gate로 후속 합성을 진행하되 실제 adapter/모델 smoke와 기존 250ms gate는 분리한다. 새 결과를 validation/맥락에 기록하고 요청 없는 commit/push/PR·배포는 하지 않는다.

아래 다음 작업은 P0 완료 이전의 기록이다.


### Claude 검토 반영 후 P0 착수 — 최신 요청 (2026-12-06)

1. 위 새 채팅 인계와 workflow 문서 3개, 현재 소스·Git 상태를 확인한다. 단일 agent로 같은 checkout을 사용하고 기존 변경을 보존한다.
2. 사용자 요청대로 Claude에 설계/계획을 실제 검토받고, 지적의 근거를 확인하여 문서에 반영한다. 승인된 문서 밖의 개인 자료를 자동 전송하지 않는다.
3. P0의 합성 기준선·정적 CLI/schema·실행 등록/리뷰/usage 계약을 검증하고 결과와 남은 실제 실행 gate를 기록한다. 아래 문서화 당시 ‘다음 구현 요청 시’는 이번 요청으로 갱신됐다.

### Workflow MVP — 다음 구현 요청 시 (2026-12-06)

1. [설계](../workflow-mvp-design.md), [구현 계획](../workflow-mvp-implementation-plan.md), [측정 계약](../workflow-mvp-evaluation.md)을 읽는다. 현재 요청인 문서화는 완료했으며 구현은 미착수다.
2. 구현 요청 후 P0의 현재 코드·관련 합성 baseline과 제공자 capability를 확인하고 P1 업무 모델/별도 저장/계측부터 시작한다. 실제 Claude review·모델/선정 코드 전송·개인 저장소 사용은 허용된 범위에서만 검증한다.
3. 효율/품질을 주장하기 전 동일 조건의 수동 기준선·파일럿·사전 고정한 비교를 수행한다. usage 미확인/누락과 만족도 미응답을 0으로 채우지 않는다.
4. 아래 기존 스케줄링/승인 지연 문제는 별도 미해결이다. 새 MVP 문서/합성 검증으로 해당 원인을 확정하거나 해결 처리하지 않는다.

### 현재 우선순위 — 스케줄링 조사 후 (2026-11-28)

1. [스케줄링 직접 연결](../m7-a3-output-validation.md#2026-11-28-스케줄링-직접-연결과-관측-영향-대조)은 검증했지만 실제 250ms 초과는 미해결이다. 동일 전체 추적을 반복하기 전에 spawn/XPC/협동 실행에 대한 관측 영향을 작은 대조로 분리하거나 더 낮은 영향의 수집 경계를 검증한다.
2. 최종 스케줄링 추적 전체의 9실패/17 issues, 무커널 전체의 stdin 1실패, 무계측 복원 뒤 관련 62 및 별도 2 통과를 구분한다. 제품/시험 변경 0이며 자료는 `.build/diagnostics/p99-scheduling-20261128`에 보존했다. 원래 250ms·실제 출력 겹침·보호 검사를 유지한다.
3. 실제 모델·Android 실기·개인 자료·서비스/OS/계정·비용·배포·추가 Git 게시 보류를 유지한다.

아래는 이번 스케줄링 조사 전 우선순위 기록이다.

### 현재 우선순위 (2026-11-28)

1. [백업 조회 경쟁 대조](../m7-a3-output-validation.md#2026-11-28-승인-부하와-백업-조회-경쟁-대조) 이후 남은 것은 실제 250ms 초과와 같은 승인·직전 출력의 내부 호출, CPU 실행/실행 큐/차단 구간을 연결하는 관측이다. RUNNING·경쟁 계수만으로 원인을 확정하거나 무가설 전체 실행을 반복하지 않는다.
2. 제품/시험 변경 0, 계측 전체 553 통과·2 건너뜀과 무계측 관련 62 통과를 구분한다. 원래 기준·보호 검사를 유지하며 새 자료는 Git 제외 `.build/diagnostics/p99-contention-20261128`에 보존했다.
3. 실제 모델·Android 실기·개인 자료·서비스/OS/계정·비용·배포·추가 Git 게시 보류를 유지한다.

### 이전 우선순위 (2026-11-26)

1. [파일 작업 관측](../m7-a3-output-validation.md#2026-11-26-sqlite-파일-작업과-관측-비용-분리)의 보호 검사 69.566ms 내부를 정체성 검사·메타데이터·백업 제외 확인으로 나누고 대기 표본과 연결한다. 작은 대조가 먼저이며, 특정 호출의 원인이 확인되기 전 제품 최적화·기준 완화는 하지 않는다.
2. 기존 승인 p99 250ms 초과는 미해결로 유지한다. 이번 553 통과/2 건너뜀 두 계측 실행과 복원 후 관련 62 통과는 원인 해결 증거가 아니다. 자료는 Git 제외 `.build/diagnostics/p99-20261126`에 보존했다.
3. 실제 CLI 권한·모델 실행, 서비스·사용자 검증은 기존 조건을 따른다. Android 실기는 계속 제외한다.

### 이전 우선순위 (2026-11-14)

1. 간헐 실패가 다시 발생하면 PTY 입력·출력의 마지막 진전과 자식 실행 상한을 구분한다. ctime이 재발하면 먼저 초기 백업 제외 상태와 실제 쓰기 시점을 확인한다. 시작 명령의 XPC 기한 초과가 재발하면 원래 ID의 접수와 응답 경계를 기록한다.
2. 승인 p99 재초과의 요청·actor·저장 경계는 확인했다. 새 초과에서 같은 승인과 직전 출력의 off-CPU 원인을 직접 연결하는 관측이 남았다. 제품 설정과 기준은 현행을 사용한다.
3. 설치 CLI 실효 권한, 서비스 실기, 사람의 사용성 검증은 기존 조건을 따른다. Android 실기는 제외한다.

### 이전 우선순위 (2026-11-05)

1. 전체 동시 실패는 각 시험의 최초 실패 경계로 좁힌다. XPC 명령은 원래 ID의 접수 여부, PTY는 실제 쓰기·종료 통보, FD는 시험이 소유한 자식/descriptor와 같은 프로세스에서 수행 중인 다른 시험의 FD를 구별한다. 결과는 위 최신 검증 기록을 따른다.
2. 승인 지연의 시작 표식 유실은 이번 전체 대조에서 해소했다. 250ms를 다시 넘는 표본이 생기면 검증한 수집기로 같은 승인의 runtime 대기·저장 본문을 확인한다. 기준과 저장 내구성은 유지한다.
3. 설치 CLI 실효 권한 증명, 서명 인증서가 필요한 서비스 실기, 사람의 사용성 검증은 각각 독립 조건을 갖는다. 사용자가 제외한 Android 실기는 재개하지 않는다.

### 이전 우선순위 (2026-11-02)

1. 맨 위 p99 후속·QUALITY-041을 따른다. 단독 관측에서 runtime enqueue/dequeue와 fast path를 구분했지만 기본 동시 수집은 load 종료 뒤 시작됐다. 다음은 실제 `swiftpm-testing-helper`의 전체 시험 시작 전에 trace 준비를 확인하는 경계부터 검증한다. load 하나만 지연시켜 원래 동시 부하 재현으로 부르지 않는다. 과거 250.149292ms·진입 공백은 미해결이며 제품·시험 영구 변경은 없다. 최신 무계측 관련 64 PASS·3.381초, 동기 removexattr 시험·기존 미커밋을 보존하고 준비 없는 전체 시험/동일 timer 반복으로 닫지 않는다.
2. p99 250.149292ms 초과는 미해결로 유지한다. 동기 removexattr로 수정한 백업 제외 시험과 별도 ctime·부분stdin/FD/병렬projection·비교 provider 상태 대기의 원인을 합치지 않는다. p99 후보 시각 조사는 직전 정본을 보존하며 무가설 전체PASS/고정8journal 반복·기준/timeout 완화·추측 최적화는 하지 않는다.
3. 기존 handoff·XPC 긴 execute·async 비교 fixture·Happy/모바일·DB identity·Claude·burst 수정과 저장 선행/receipt·소유 자식/FD 방어를 보존한다. 새로운 관측을 이전 handoff/XPC와 근거 없이 동일 원인으로 합치지 않는다. 이전 전체 순차 통과도 최신 기본 동시 실패를 대신하지 않는다.
4. 실제 CLI와 USB 검증은 기존 보류를 명시 해제한 뒤 진행한다. 개인 자료·계정/OS/서비스/비용·Git 게시 경계를 유지한다.

아래 항목은 이전 제안/인계 이력이다. 현재 우선순위와 승인·보류 조건을 먼저 따른다.

### Happy 비교 — 무모델 완료, 설치 CLI gate 별도 보류 (2026-10-30)

- [최종 검증](../happy-comparison-validation.md)의 T0~T8 구현·전체 순차 Swift·build·합성 native·문서/롤백 검사를 마쳤다. 기본 동시 실행의 지연/수명/저장 기대 실패는 후속 병렬 안정성 이슈이며 현재 통과로 쓰지 않는다. 구현 승인을 다시 요구하거나 외부 검토를 반복하지 않는다.
- 사용자가 별도 요청할 때만 설치 CLI의 tool0·자동 지침/managed hooks·명시 선택·빈 실행 위치/envelope 근거를 확인한다. 실제 자료 전송/비용은 그 뒤 범위를 정해 승인받는다. 개인/모바일/G6·USB·계정/OS/서비스/Git 보류는 유지한다.

### 승인 대기 정체 — 새 세션의 다음 실제 작업 (2026-10-30)

- 호출 흐름 조사와 합성 시험 결과는 [G6 후속](../m7-mobile-workspace-g6-validation.md#승인-대기-정체-조사--2026-10-30-후속)에 기록했다. 원인 미확정·제품 수정0이며, 새 JVM2개와 coordinator1개는 현재 동작의 확인 시험이다. 과거 정체를 재현한 RED→수정→GREEN으로 표현하지 않는다.
- 사용자가 USB 시험 보류를 명시 해제한 뒤 지정 폰을 안정적으로 연결하고 `verify-physical-workspace.py --approval-scenario`의 foreground/scan-result-before-start/background/permissions-after/cancel을 실제 실행한다. 실제 ViewModel/TLS/Keystore를 쓰되 Activity/카메라 수명 콜백은 시험이 호출한다. native 최초 조건은 별도로 확인한다. 이번 APK/lint 통과를 물리5개 통과로 세지 않는다. 보류 요청 때 연결 대기를 중단했고 새 물리 시험/호스트는 시작하지 않았다.
- 이전 실패의 알려진 phone 전용 UUID 디렉터리1개는 내부 확인/정리 전에 USB가 분리됐다. 지정 시험 경로만 확인하며 production pending/저장 연결/Keystore를 지우지 않는다. 추가 재연결 응답 뒤에도 ADB0대/macOS Samsung USB 장치0개이며 로컬 ADB listener는 정상이다. 데이터 케이블/Mac 직결 확인을 요청했으며 설정/서버/앱 초기화는 하지 않았다.
- 원래 사실은 ‘phone 승인 대기 ↔ Mac 등록/권한 표시, 지문 앞부분 일치, 취소+새 QR 뒤 복구’다. 동일 endpoint/전체 지문/조작 주체/수명 타이밍은 미확정이다. 비밀값 없는 단계/outcome/취소·승인·권한 순서를 확보하고 재현된 원인에만 최소 수정한다. 자동 승인/재전송/deadline 연장/권한 완화·실제 모델/개인 프로젝트/다른 G6/OS/Git는 진행하지 않는다. 별도 Happy 문서/코드를 보존한다.

### Happy 비교 기능 — 별도 새 채팅의 상세 계획 (2026-10-30)

- [상세 계획](../happy-comparison-implementation-plan.md)의 기본 결정/가정/열린 gate를 검토한 뒤 별도 구현 요청이 있을 때만 T0부터 진행한다. committed allowlist·tool0·별도 sidecar가 기본이며 현재 G-P는 미검증이다. 제품/모바일/기기·실제 비교·Git는 이번 요청에서 실행하지 않는다.
- 이번 계획 문서의 실제 문서/ctx 검증과 미실행 제품 검증은 상세 계획 §13에 기록한다. 기존 Claude 검토 결과는 [취합 기록](../happy-harness-review.md)의 과거 결과다. 아래 G6 진행 기록과 기존 변경을 보존한다.

### 물리 Android G6 자동 계측 이후 — 2026-10-30

- [실기 기록](../m7-mobile-workspace-g6-validation.md)을 따른다. 자동 계측2·PairingCore34·기존 TLS loopback·Python driver4·host 방어3조건이 통과했다. 새 runner는 `verify-physical-workspace.py`, 계측은 `PhysicalDeviceWorkspaceTest`이며 개인 연결/pending·Keystore를 초기화하지 않는다.
- native 시험 앱은 `/private/tmp/ploc-connected.AMx8JQ/native/storage`의 새 빈 공간을 사용했고 실제 CLI0이다. 사용자 카메라 스캔·새 QR 재시도 뒤 목록 이동·Mac 최종 조회·native 회수 뒤 phone 입력 차단·재시작OFF·정상 Quit2회를 확인했다. 최종 기기/ACL0·프로세스/시험키 정리를 마쳤다. 첫 승인 대기 정체는 원인미확정, 마지막 창 숨김/재표시는 UI 도구로 확정하지 못했다.
- 자동 시험 뒤 USB 연결이 없어 첫 실패 실행의 phone 전용 `ploc-g6-<UUID>` 메타데이터 잔존 여부/정리는 확인하지 못했다. 성공 실행의 시험 파일은 정리했다. 추후 연결 시 지정 시험 prefix만 확인하며 production pending/저장 연결·Keystore는 지우지 않는다.
- 실제 모델/개인 프로젝트·카메라 초점10+10/권한 거부·TalkBack·macOS14/서비스/배포는 미수행이다. 자동/수동/관찰되지 않은 항목을 합쳐 G6 전체 성공으로 바꾸지 않는다. 다른 작업이 생성한 `docs/happy-harness-proposal.md`는 수정하지 않는다. 추가 commit/push/PR은 요청받지 않았다.

### 연결된 물리 Android G6 인계 — 2026-10-30

- 사용자 요청: “좋아. 일단 휴대폰 연결했어. 지금까지 작업은 커밋해두고, 핸드폰 연결이 필요한 검증들은 지금 수행해줘”. 같은 checkout의 HEAD와 git status를 직접 확인한다. 새 worktree/fork/중복 동시 수정은 하지 않는다. 원 채팅은 checkpoint commit 후 새 local/xhigh 채팅만 생성하고 구현을 멈춘다.
- [현재 구현/실기 한계](../m7-mobile-workspace-implementation.md), [계획 G6](../m7-mobile-workspace-implementation-plan.md), [Android 절차](../../mobile/android/README.md)와 실제 코드를 읽고 연결한 물리 기기를 명시 선택한다. `/Users/hyun/Library/Android/sdk/platform-tools/adb devices -l`은 sandbox에서5037 listener 차단으로 실패했고, 승인된 범위의 `require_escalated`에서는 기기1대/device를 확인했다. serial은 매번 직접 확인하고 repo에 기록하지 않는다.
- 기존 `mobile/android/scripts/verify-ui.py`와 `mobile/mac-pairing/scripts/verify-android.py`는 전용 emulator-only 방어가 있다. 물리 기기에 그대로 실행하거나 그 방어를 삭제하지 않는다. 물리 기기용 합성 검증을 안전하게 분리하고 기존 app data/Keystore/네트워크 설정을 보존한다. Ploc UI만 확인하고 휴대폰 다른 앱/카메라 원영상·광범위 logcat 수집은 하지 않는다. 실제 모델 호출은 금지한다.
- `--connected-synthetic` host/전용0700 temp와 같은 엔진의 합성 실행을 사용한다. adb reverse/loopback은 Keystore/USB 시험으로만 보고 실LAN 성공으로 세지 않는다. 실제 LAN이 막히거나 QR 물리 스캔/잠금 해제/OS 권한 수락처럼 사람이 해야 하는 부분만 구체적으로 요청하고, 가능한 독립 검증을 계속한다. Ploc APK update install은 이번 검증에 필요한 범위에서 허용되며 uninstall/pm clear/휴대폰 전역 설정 변경은 하지 않는다.
- 기존 검증 scratch `/private/tmp/ploc-connected.n6hDDd/{owner,pairing,ios,logs}`와 release bundle `owner/PlocDesktop.app`, PairingHost `pairing/arm64-apple-macosx/debug/PairingHost`가 있다. 새 검증 scratch도 분리한다. Swift 명령은 명시 --scratch-path, 전체는 --no-parallel. Android JBR/SDK와 기존 pinned dependency 유지. 이번 물리 검증의 결과/실패·원인/남은 G6를 기록하고, 추가 구현은 최소 수정·검증한다. 현재 로컬 커밋만 승인됐으며 push/PR/배포를 하지 않는다.

### 새 연결 공간 구현 이후 — 2026-10-30

- [구현 기록](../m7-mobile-workspace-implementation.md)의 실제 전체 회귀/release/loopback/문서 검증을 마쳤다. 기존50개 계획 항목은 G0~G5의 해당 구현·합성 근거로 갱신했다. 과거 계획 인계는 [계획 §14](../m7-mobile-workspace-implementation-plan.md#14-claude-검토-보완과-병렬-구현-계약)에 남긴다.
- 다음 제품 확인은 사용자 재개 후 **G6: 새 native Mac 등록·공유·창/Quit/QR 배치·Android 폰/Keystore/동일 LAN·허용한 CLI**다. 현재는 자동 진행하지 않는다. Android AAB/계정/배포·LTE/relay·잠자기·앱 종료 후 실행·여러 공간은 열린 후속 범위다.

### Android 마켓 출시 준비 검토 — 2026-10-29

- 코드·기존 APK·공식 정책의 [출시 준비 검토](../../mobile/android/IMPLEMENTATION.md#마켓-출시-준비-검토--2026-10-29)를 기록했다. **권고 순서는 일반 Mac 실제 작업/공유 권한 통합 → 단일 작업 조회·지원 응답 → 프로세스 종료 뒤 receipt 조회 복구 → Android AAB/서명·Mac 배포·개인정보/심사 경로 → 출시 전 검증**이다. 같은 LAN·Mac 실행/깨어 있음 범위의 첫 출시안이며 아직 확정/구현 승인이 아니다. LTE/푸시/계정/결제/서비스 등록은 선행 필수로 두지 않는다.
- 이번 읽기 검사에서 기존 debug APK target36·AndroidX native ELF PT_LOAD 16KiB·`zipalign -c -P 16 4` exit0을 확인했다. 최종 release/AAB·16KB 기기 실행·build/test/실기는 재실행하지 않았다. 현재 합성 host/일반 앱 legacy 경계·메모리 pending·앱 개인정보 링크 부재·심사자의 LAN/120초 QR 접근이 출시 전 공백이다. 계정별12명/14일 조건과 공식16KB 업데이트 차단일2027-02-01 등은 상세 검토의 공식 링크를 따른다.
- [REMOTE-026](decisions.md#remote-026-qr-추가-실기-보류와-android-마켓-출시-목표)의 이번 범위는 위 분석과 제안까지다. 기능 구현·빌드/CI 변경·외부 계정/서명 키·요금/게시를 실행하지 않았으며 보류 경계를 유지한다.
- 직전 남은 실제 폰 QR 속도·초점 A/B는 사용자 재개 전까지 보류다. 이를 출시 전 검증 면제로 바꾸지 않는다. 계정별 테스트 조건·현재 target API·네이티브 라이브러리 조건 등 변동 가능한 사실은 공식 Google/Android 문서와 실제 artifact를 근거로 구분한다.

### 모바일 UX 구현 이후 — 2026-10-29

- [상세 설계](../../mobile/android/UI_UX_IMPLEMENTATION.md)·[최신 실제 결과](../../mobile/android/IMPLEMENTATION.md#모바일-ux-상세-설계구현합성-검증--2026-10-29)를 기준으로 사용자 직접 조작의 실제 폰 카메라/동일 Wi-Fi 구간 시간, AUTO/CONTINUOUS10회씩 비교, 권한/취소·만료/회전·TalkBack 음성 순서를 확인한다. Compose·전경 갱신·스캔 계측 구현과 합성 검증은 마쳤다.
- 원본 PNG·loopback 기준은 실제 휴대폰 성능/개선 효과와 구분한다. 시험용 호스트·키/QR·전용 AVD는 정리됐다. 새 실기에는 새0700 합성 저장소/QR이 필요하다. 인증/승인·receipt, 기존 checkout·폰 화면 읽기 거부와 모델/개인 프로젝트·서비스/비용/Git 보류를 유지한다.

### Android 실기 이후 — 2026-10-28

- [최신 구현/검증](../../mobile/android/IMPLEMENTATION.md)과 [Mac 실행](../../mobile/mac-pairing/README.md)을 읽는다. 실제 LAN TLS·기기 키·합성 작업/승인·재시작·유실 조회·회수는 구현/검증된 상태다.
- SM-S908N 실제 카메라/LAN과 Mac QR·기기 버튼의 직접 조작을 마쳤다. 추가 실기는 카메라 권한 거부/취소·만료 QR·실제 휴대폰의 호스트 재시작 복구·다른 모델/화면 배율이다. 마지막 회수 시험과 Mac 임시 키/QR 정리로 이번 연결은 종료했으므로 새 시험에는 새 합성 저장소·QR을 사용한다.
- 별도 합성 호스트에서 일반 앱/개인 프로젝트로의 통합·권한, 모바일 영속 명령 원장, relay/LTE/푸시는 후속 범위다. 실제 모델·OS 보안/계정 설정·서비스 등록·외부 비용·Git 보류를 유지한다.

### 다음 확인 — client 이후 native·병렬 UX gate (2026-10-25)

- 먼저 [client 검증](../m7-a3-client-validation.md), REMOTE-022, 실제 소스/테스트와 git status를 읽고 같은 checkout의 미커밋/untracked를 전부 보존한다. client/page/status/호환 archive를 새로 구현해야 한다는 아래 인계는 이전 상태다.
- Mac 잠금 해제 뒤 새 release의 숨김 합성 옵션과 별도 임시 저장소로 삭제 확인창·단일/병렬 일반 화면·실행 중 창 닫기/재열기 같은 PID·명시 Quit 수거를 확인한다. 이번에는 CUA가 Mac 잠금을 보고해 앱을 실행/조작하지 않았다. 실제 모델·개인 저장소·보안/계정·서비스/요금·Git 보류는 유지한다.
- 자동 두 lane 시작의 전역 revision 경합은 명시 거절 상태다. 원래 ID/hash·준비 뒤 최종 revision 검사를 완화하거나 새 ID로 자동 재전송하지 않는다. 사용자가 실패한 lane을 명시 실행하는 현재 경계와 후속 UX를 구분한다.
- 큰 정확 문서는 page로 지원하나 client 전체 조립 128 MiB/문서 64 MiB/4096문서 한도와 host의 반복 encode/hash 비용은 남는다. 목록 summary/선택 문서만 조회하는 UI·지속 갱신 성능은 후속 gate다. 원문/patch를 조용히 자르지 않는다.
- 전체 호환 archive는 두 facade 접수 중 명령/실행/통합/UNKNOWN/미해소 PID 0·새 경로 decode/readback·원본/두 revision 최종 검사·실패 시 runtime 유지까지 구현했다. raw output은 기존 export 계약대로 제외하며 원래 journal/receipt는 보존한다. 모드 전환 UI·legacy writer 활성화·개인 저장소 rollback을 완료했다고 표현하지 않는다.
- 새 검증 로그는 `/private/tmp/ploc-client-full-final.log`, `ploc-client-python-final.log`, `ploc-client-ios-final.log`, `ploc-client-ios-sdk-final.log`, `ploc-client-build.log`다. 최종 수정 전 Swift369 통과 로그는 `ploc-client-full.log`이며 최종 결과로 재사용하지 않는다. native는 pending이며 새 코디네이터 채팅을 아직 만들지 않았다.

### 새 채팅 인계 — 고수준 wire 이후 일반 UI·rollback (2026-10-25)

- 직접 요청은 REMOTE-014다. CLI 어댑터·승인·앱 UI 이전을 실제 모델 없이 계속 구현하고 필요하면 새 세션으로 인계한다. 이 코디네이터는 고수준 wire 구현·실패 보완·검증/기록 후 인계하며 이후 소스/문서를 수정하지 않는다. 같은 checkout의 미커밋/untracked 전부를 보존하고 fork/worktree/core 병렬 agent·별도 iOS 채팅을 만들지 않는다.
- 시작은 git status, Current State, REMOTE-021~020, [새 wire 검증](../m7-a3-wire-validation.md), [계획 A3·Task1~5](../m7-r1-implementation-plan.md)와 실제 소스/테스트다. **문서 길이만으로 다시 인계하거나 계획만 쓰지 말고 RuntimeWorkspaceClient/큰 projection 처리와 UI의 facade mutation 연결부터 작은 실제 구현**을 한다. G0.5 서비스 인증서/live gate는 앱 내부 구현의 선행 조건이 아니다.
- `RuntimeOperationsHost`와 RuntimeHost/XPC 계약은 단일 start/resume/review/fix/diff/경험·feedback, 병렬 create/confirm/integrate/rebuild/continue, lane 실행/엔진 소유 통합 검토와 이전 통합 index 읽기를 지원한다. 실제 UI model은 아직 기존 trusted engine API다. wire에 executable/argv/env·임의 파일 read/write를 넣지 않는다.
- 현재 `workspaceState`는 task/group JSON Data projection이며 envelope/base64 포함 1 MiB 초과를 `payloadTooLarge`로 거절한다. 큰 원문/patch를 조용히 자르거나 무한 reply로 만들지 말고 bounded summary/paging·snapshot revision/cursor 대응을 먼저 고정 회귀로 설계한다. raw journal·assistant 전체 응답·출처 hash/patch는 정본에 보존한다. repository UUID 등록은 현재 facade 초기화의 로컬 map이므로 UI 폴더 선택의 trusted local 등록 경계를 함께 정한다.
- 원래 command ID·전체 sorted hash·storage/epoch/workspace/revision과 준비 뒤 최종 검사를 유지한다. 새 UUID wrapper/메모리 receipt cache·timeout 뒤 자동 재실행은 금지다. 실행 없는 task 수정은 receipt/revision/event와 원자 저장한다. 병렬 operation의 `receipt.runID`는 group anchor이고 `taskID/groupID`가 binding이다. 생성 group ID는 command ID다. 미완료 intent는 재시작 UNKNOWN이며 같은 ID는 조회만 한다. 병렬 확인은 원문 없는 task/run/provider/hash/지문이다.
- UI/client의 같은 단일/병렬 회귀를 in-process/XPC에 적용하고, source import/hash/정렬 lock·marker·생존/UNKNOWN·quota/저장 실패·재개/검토/수정/M5 통합·경험/feedback·출처 왕복을 유지한다. 두 UI/전체 rollback gate 전 개인 저장소를 자동 활성화하지 않는다. rollback은 실행/통합 0 → 새 경로 호환 archive/readback → 원본 불변·실패 시 mode 유지이며 자동 downgrade/원본 덮어쓰기가 아니다.
- 현재 PID 경고는 AgentWorkspaceModel의 활성 소유 run만 제외하도록 수정했고 이전/UNKNOWN 차단은 유지한다. 새 삭제 dialog의 실제 native 클릭·일반 single/parallel 화면·닫기/재열기 같은 PID·명시 Quit 수거는 후속이다. 창 닫기 유지/명시 Quit drain은 in-process이며 앱 완전 종료 후 유지·잠금/잠자기·실제 모바일 연결을 보장하지 않는다.
- 합성 XPC handler는 caller의 TaskLocal을 상속하지 않는다. 테스트 주입 adapter 안에서 정확 fixture/launcher만 로컬 허용하며 CommandExecutionPolicy/process_guard/live opt-in 방어를 완화하지 않는다. 작은 quota 회귀는 migration WAL을 사전 초기화로 분리하고 finalizer 실패/lease 해제를 기다린다. PTY 원문 비저장 회귀는 UTF-8 꼬리/ACK commit 뒤 새 snapshot으로 다음 키를 보내며 재전송하지 않는다. RPC 경계 시험은 Python 입력 루프 준비 marker 뒤 원래 0.5초 timeout으로 시작한다. production timeout은 변경하지 않았다.
- 초기 전체의 burst timeout 한 번과 세 번째 전체의 Python cold-start 이전 timeout을 구분한다. 첫 burst를 product 버그 수정으로 단정하지 않는다. 오류 진단은 fixture 최종 state/승인 개수/실패 이유를 포함하며 로그 `/private/tmp/ploc-wire-verification-initial.log`, `...-second.log`, `...-third.log`와 최종 `ploc-wire-verification-final.log`를 보존한다. 최종 실제 결과는 위 새 검증 문서다. 새 변경 뒤 과거 통과를 재사용하지 않는다.
- iOS는 공유 Foundation DTO 5개·schema 1~6 읽기/미래 7 차단·purged cache 제거 25개와 SDK 컴파일을 유지한다. Android/Kotlin 우선이며 새 iOS agent는 필요 없다. 실제 Codex/Claude/모델/API fallback·개인 원문/DB/credential·인증서/키체인/계정/보안 설정·서비스 register/unregister·외부 relay/요금/공개 listener·commit/push/PR은 계속 보류한다.

### 새 채팅 인계 — 출력 gate 이후 고수준 wire·일반 UI (2026-10-25)

- 최신 직접 요청은 REMOTE-014다. ‘CLI 어댑터·승인·앱 UI 이전을 실제 모델 없이 계속 구현하고 필요하면 새 세션으로 인계’한다. 이번 코디네이터는 출력 실제 구현·실패 보완·전체 합성 검증을 마치고 인계 뒤 소스/문서 수정을 멈춘다. 같은 checkout의 모든 기존 미커밋/untracked를 보존한다. fork/worktree/core 병렬 agent·별도 iOS 채팅은 만들지 않는다.
- 먼저 git status, [출력 검증](../m7-a3-output-validation.md), REMOTE-020~018, [계획 A3·Task1~5](../m7-r1-implementation-plan.md), runtime 설계와 실제 API/테스트를 대조한다. 문서 길이만으로 재인계하거나 계획만 쓰지 말고 **trusted local single/parallel의 고수준 wire payload/XPC facade부터 작은 실제 구현**을 한다. 기존 G0.5 인증서/live gate는 앱 내부 구현의 선행 조건이 아니다.
- 고수준 facade는 command ID·payload hash·scope/revision·같은 receipt·run/task binding·dispatch intent의 durable 원자성을 유지해야 한다. 단순 wire→engine.start 호출 뒤 메모리 receipt cache를 붙여 새 UUID로 재실행하게 만들지 않는다. CLI 경로/argv/env·임의 파일 읽기 API를 wire에 넣지 않는다. 먼저 같은 ID 재시도/다른 payload·stale revision·GO 전 저장 오류·기존 UI 재개/검토/수정과 병렬 통합을 합성 RED로 고정한다.
- 현재 host의 wire는 기존 low-level synthetic start/승인/terminal·새 purge와 output reader lease를 처리한다. workspace의 resume/review/fix/experience/feedback/diff·parallel operation의 고수준 payload/facade는 아직 unsupported다. WorkspaceEngine/ParallelEngine은 trusted in-process 정본이다. 일반 앱/개인 저장소는 legacy이며 두 UI/전체 rollback gate 전에 자동 활성화하지 않는다.
- 출력은 별도 schema 5의 `output_status`·64 MiB/run/1 GiB/16 MiB reserve·일반 receipt256/stop-purge512를 쓴다. raw whole-chunk rollback/partial·새 입력 차단/producer 중단, 확인된 quota 종료와 UNKNOWN 구분, source hash/patch/receipt 보존·같은 sequence tombstone, 알려진 prompt/experience/parallel 응답 사본과 cache 삭제를 구현했다. finalizer reader는 접수 때 확보하며 quota 확정 실패 뒤 종료가 확인되면 명시 purge가 가능하다. SQLite reader의 WAL 정리 차단은 blocked이며 같은 command의 재시도로 확인한다.
- purge는 선택 run과 알려진 사본 범위다. provider 로그/원래 legacy 파일/Git·worktree·patch/기존 백업/APFS/다른 모델의 재서술을 자동 삭제하지 않는다. legacy import task에는 runtime run row가 없어 이번 UI의 삭제 대상이 아니다. 전체 CLI/UI/모바일 부하·모든 디스크 고장·초과 크기 기존 저장소의 일반 전환은 후속이다.
- 최종 실제 Swift349/347 pass·실제CLI2skip(186.534초), Python120/118 pass·2skip(0.788초), iOS25pass(0.006초)·SDK exit0. 1/4/8 producer journal 승인 p99=7.193/28.053/55.193ms·대기 chunk peak32/128/256KiB다. release/서명 결과와 전체 상세는 출력 검증 문서를 따른다. 새로운 변경 뒤 과거 결과를 재사용하지 않는다.
- 로그 `/private/tmp/ploc-output-*.log`, 최종 전체 `ploc-output-verification-final.log`, release `ploc-output-build.log`, iOS `ploc-output-ios-final.log`·SDK `ploc-output-ios-sdk.log`. 이번 삭제 dialog는 모델/TerminalView로 검증했고 native 실제 클릭은 미검증이다. 이전 관찰인 현재 active PID의 ‘이전 CLI 프로세스’ 안내를 일반 UI gate에서 RED→최소수정한다. 창 닫기 유지/명시 Quit drain은 in-process이며 완전 종료 후 유지/잠금/잠자기/실제 모바일 연결은 보장하지 않는다.
- iOS는 독립 package가 이미 끝났고 schema1~5 읽기/미래6 차단·purged event/snapshot cache 제거25개를 유지한다. Android/Kotlin 우선·공유 DTO/fixture/iOS 소스를 보존하고 새 iOS agent를 만들지 않는다.
- 실제 Codex/Claude/모델/API 과금 fallback·개인 원문/DB/credential·인증서/키체인/계정/보안 설정·서비스 register/unregister/spike·외부 relay/요금/공개 listener·commit/push/PR은 보류한다. 모든 live opt-in을 해제하고 기존 CommandExecutionPolicy/process_guard/정확 allowlist를 유지한다. 이미 승인된 방향을 다시 확인하지 않는다.

### 새 채팅 인계 — 병렬 정본 이후 출력·고수준 계약 gate (2026-10-25)

- 최신 직접 요청은 REMOTE-014다. CLI 어댑터·승인·앱 UI 이전을 실제 모델 없이 계속 구현하고 필요하면 새 세션으로 인계한다. 이번에는 **G4b의 실제 저장·실행 정본/숨김 UI·전체 import/호환 archive를 구현**하고 합성 실패/전체 회귀/네이티브 확인을 마쳤다. 원 코디네이터는 인계 뒤 소스/문서 수정을 멈춘다. 같은 checkout의 미커밋/untracked를 전부 보존한다. fork/worktree/core 병렬 agent·별도 iOS 채팅은 만들지 않는다.
- 먼저 git status, [새 병렬 검증](../m7-a3-parallel-validation.md), REMOTE-019~016, [계획 A3·Task1~5](../m7-r1-implementation-plan.md), runtime 설계와 실제 소스를 대조한다. 문서 길이만으로 또 인계하거나 계획만 남기지 말고 **남은 출력 purge/tombstone·읽기 lease·총 예산/control reserve·부하 지연 gate부터 작은 실제 구현**을 진행한다. 이어 고수준 single/parallel wire payload/XPC facade와 일반 UI/rollback gate를 연결한다. 서비스 G0.5 인증서 보류를 앱 내부 구현의 선행 조건으로 적용하지 않는다.
- `RuntimeParallelEngine`/`RuntimeParallelSource`/`ParallelManifestStore`·host/journal schema4를 추가했다. group manifest/revision/event를 atomic 저장하며 모든 lane/review는 하나의 host/journal에 있다. 기존 `RuntimeWorkspaceEngine`을 workspace별 scoped projection/lease/finalizer로 재사용한다. UI lane model은 주입받은 engine만 사용한다. 다른 lane event는 내용 없는 cursor로 남겨 전역 sequence를 보존하며 TerminalView gap을 만들지 않는다. 단일 host는 별도 workspace journal 패턴을 유지한다.
- importer는 group manifest+모든 legacy lane·현재/이전 review tasks를 정렬 lock/해시 아래 한 transaction으로 가져온다. source 전체64MiB·알 수 없는 store/symlink/읽기 오류·중복 ID/불변 patch/미해소 PID를 차단한다. DB-marker 재조정·GO 직전 원본 전체 재검사를 보존한다. 호환 archive는 quiescent 때 새 root+incomplete marker/readback/raw output 제외이며 **원래 worktree 절대 경로를 보존하므로 즉시 다른 위치의 실행 가능한 downgrade로 확대하지 않는다.**
- manager는 JSON default와 주입 store를 분리했다. 새 소유 worktree만0700으로 보호한다. 설정한 합성 fixture가 clean repo에 추적돼 lane의 동일 상대 경로/동일 hash여야 한다. 복사/installed CLI fallback/launcher 또는 CommandExecutionPolicy allowlist 완화는 없다. apply 뒤 cursor 저장 오류 재현에서 old 공간에는 patch0만 유지되고 재시작 자동 patch1 적용0·새 공간 복구를 확인했다.
- 고수준 API는 trusted in-process이며 wire/XPC·모바일 전체 mutation은 아직 unsupported다. iOS는 schema1~4를 허용하고 미래5는 차단하는 회귀24개를 보존한다. Android/Kotlin 우선·기존 iOS package/공유 DTO/fixture를 유지하고 새 iOS agent를 만들지 않는다. 기존 live opt-in을 모두 해제한다.
- 이번 최종 실제: Swift333/331 pass·CLI2skip(207.086초), 새 RuntimeParallelTests9개/26.027초·UI1개/13.918초, Python120/118 pass·2skip(0.767초), iOS24pass(0.006초)·SDK exit0. release 앱40.02초/helper1.05초/launcher0.06초·strict 서명·helper 직접UI링크0. native 승인·자동PTY/END·두 확인/통합/검토/재구성/이전 기록·같은PID/run3 재열기·Quit후앱/자식0이다. 새로운 변경 뒤 과거 통과를 재사용하지 않는다.
- 이전 최종 전체333개는 기존 PTY partial 시험에서 staleRevision1건이었다. 해당 fixture의 client 필요 표시 뒤 무관한 UTF-8 tail 지연을 제거하고 UNKNOWN/재전송0 단언은 유지해 5회+최종전체 통과했다. 제품 revision 검사/자동 raw 재전송 금지를 약화하지 않았다. native에서 현재 active run에도 ‘이전 CLI 프로세스’ 안내가 나오는 UX를 관찰했다. 다음 일반 UI gate에서 별도 RED→최소수정으로 고친다.
- 로그 `/private/tmp/ploc-g4b-*.log`, 최신 전체 `ploc-g4b-verification-final.log`, release `ploc-g4b-build.log`, native 수거 `ploc-g4b-native-result.json`. 창 닫기 유지/명시 Quit drain은 in-process 범위이며 완전 종료 후 유지·잠금/잠자기/모바일 실연결은 보장하지 않는다.
- 실제 Codex/Claude/모델·API 과금 fallback·개인 원문/DB/credential·인증서/키체인/계정·보안 설정·서비스 register/unregister/spike·외부 relay/요금/공개 listener·commit/push/PR은 계속 보류한다. 일반 모드/개인 저장소는 legacy다. 두 UI/전체 rollback 검증 전 자동 전환하지 않는다.


### 새 채팅 인계 — A3 단일 작업 이후 병렬·저장 gate (2026-10-25)

- 최신 직접 요청은 REMOTE-014다. CLI 어댑터·승인·앱 UI 이전을 실제 모델 없이 계속 구현하고 새 세션이 필요하면 인계한다. 이 채팅은 **단일 작업의 실행/저장 정본·숨김 UI를 실제 구현**하고 실패 경합/전체 검증/네이티브 UI 확인까지 마쳤다. 원 코디네이터는 인계 뒤 소스/문서 수정을 멈춘다. 같은 checkout의 모든 미커밋/untracked를 보존하며 fork/worktree/core 병렬 agent·별도 iOS 채팅을 만들지 않는다.
- 먼저 git status, [A3 실제 범위](../m7-a3-workspace-validation.md), REMOTE-018/017/016, [계획 A3·Task 1~5](../m7-r1-implementation-plan.md), runtime 설계와 실제 소스/테스트를 대조한다. 문서 길이만으로 다시 인계하거나 계획만 작성하지 말고 **G4b 병렬 group/lane/integration의 저장·실행 정본 이전**을 실제 구현한다. 앱 내부 구현에 서비스 G0.5 인증서 gate를 적용하지 않는다.
- 새 RuntimeWorkspaceEngine/RuntimeSyntheticWorkspace/RuntimeLegacySource·host/journal schema 3이 단일 task 실행/정확 resume/review/fix·경험/diff·lease·종료를 소유한다. UI 선택/초안은 AgentWorkspaceModel에 남겼다. 시작 task/run binding·receipt/revision/event는 같은 transaction이다. Codex reset/item metadata·실제 taskID approval scope를 보존한다. Claude는 snapshot 4096 byte와 별개로 정확 cursor의 전체 응답을 작업 정본에 저장한다.
- importer는 **단일 tasks.json만** 다룬다. 원본 hash/같은 legacy lock/DB-marker reconciliation·GO 직전 재검사·새 export root/readback을 구현했다. 병렬 multi-store 전체 원자 import/정렬 lock·rollback은 아직 아니다. ParallelWorktreeManager의 readManifest/save를 주입할 ParallelManifestStore와 engine-owned group manifest transaction·이전 통합 읽기·불변 patch/충돌/새 공간 복구를 연결해야 한다.
- 일반 모드/개인 저장소는 legacy 경로다. hidden synthetic launch 옵션에서만 단일 UI가 엔진에 연결되고 **병렬 화면은 명시 차단**된다. G4b 구현/검증 뒤 이 차단을 조건부로 옮긴다. 현재 adapter는 CLI fixture가 해당 temporary 작업 공간 안에 있어야 하므로 worktree lane의 fixture 경계/allowlist를 약화하지 말고 적절히 설계한다.
- 고수준 workspace 동작은 trusted in-process API다. `resumeRun`/experience/parallel wire payload·XPC facade는 아직 unsupported이며 완료로 표현하지 않는다. 출력 purge/tombstone/read lease·총 1 GiB 예산/control reserve·부하 latency gate도 남았다. 두 UI gate/원본 보존/rollback 전 개인 저장소를 자동 활성화하지 않는다.
- 창 닫기는 숨김 모드 앱/실행 유지, 명시 Quit는 in-process drain/수거/저장이다. 새 TerminalView는 process를 만들지 않는다. callbacks를 원래 lease에 고정했고 늦은 attach/이전 입력/UNKNOWN 자동 재전송을 차단한다. 실행 preparing 단계는 attach를 미루고 running 변화에서 자동 연결한다. 앱 완전 종료 뒤 유지·잠금/잠자기·relay/E2EE/grant/모바일 실연결은 보장하지 않는다.
- 이번 실제 최종: Swift **323 집계/321 pass·실제 CLI 2 skip(138.171초)**, UI 집중4 pass(4.487초), scope/Codex 집중16 pass(12.798초), Python120/118 pass·2 skip(0.781초), iOS23 pass(0.005초)·SDK exit0. release 앱16.88초/helper0.19초/launcher0.06초·기존 strict 서명·helper 직접UI링크0. native 승인 x1·같은PID/run1 재열기·수정한 자동 PTY/END 1회·Quit/자식 잔존0을 확인했다. 새로운 변경 뒤 과거 결과를 재사용해 통과를 주장하지 않는다.
- 로그 `/private/tmp/ploc-a3-*.log`, 최종 전체 `ploc-a3-verification-final.log`, release `ploc-a3-build-final.log`. 기존 PTY fixture가 EOF 0 byte에도 빈 효과 파일을 만드는 문제는 입력 차단 단언을 유지한 채 EOF 즉시 종료로 보완/5회 통과했다. 제품 raw 키 전달 실패로 확대하지 않는다.
- Android·Kotlin 우선과 기존 iOS 독립 package/DTO/fixture/예제는 보존한다. iOS agent는 이미 종료됐고 다시 생성하지 않는다. 실제 Codex/Claude/모델·API 과금 fallback·개인 DB/원문/credential·인증서/키체인/계정·보안 설정·실제 등록/spike·외부 relay/요금/공개 listener·commit/push/PR은 계속 보류한다. CommandExecutionPolicy/process_guard·정확한 합성 launcher/CLI allowlist와 모든 live opt-in 해제를 유지한다.

### 새 채팅 인계 — Claude PTY 이후 A3 앱·저장 정본 (2026-10-25)

- 최신 사용자 직접 요청/승인은 REMOTE-014다. **CLI 어댑터·승인·앱 UI 이전을 실제 모델 없이 계속 구현하고 필요하면 새 세션으로 인계**한다. 같은 `/Users/hyun/dev/ploc-desktop` checkout의 모든 기존 미커밋/untracked를 보존한다. 원 코디네이터는 인계 직전에 소스/문서 수정을 멈추며 새 fork/worktree/core 병렬 agent·별도 iOS 채팅은 만들지 않는다. iOS 독립 개발은 이전 완료돼 재생성하지 않는다.
- 먼저 git status, [Claude 실제 범위/검증](../m7-a2-claude-validation.md), [Codex 실제 범위/검증](../m7-a2-codex-validation.md), [현재 계획 A3·Task 1~5](../m7-r1-implementation-plan.md), runtime 설계와 실제 AgentWorkspaceModel/ParallelWorkspaceModel/저장·테스트를 대조한다. 문서 길이만 보고 다시 인계하지 말고 **A3의 실제 실행/저장 정본 이전부터 구현**한다. 인증서/서비스 G0.5 gate는 앱 내부 구현의 선행 조건이 아니다.
- 새 Claude 경로는 `ClaudeRuntimeExecution`/`ClaudePTYAdapter`/`RuntimeTerminalProjection`, host의 terminal attach/input/release·publish callback·durable session/cursor·preview, journal terminal intent/receipt/event, OwnedProcess ioctl/identity signal/waitpid다. 한 adapter actor의 최종 lease/sequence 검사 뒤 syscall 전 await는 없다. wire `terminalLeases` capability·연결별 소유·disconnect/rehandshake/attach 저장 오류 경합을 검증했다. raw input은 HMAC/receipt만 저장하고 PTY echo는 출력의 별도 원문 경계다. 실제 앱 legacy ClaudeTerminalSession은 아직 대체하지 않았다.
- A3에서 `AgentWorkspaceModel`/`ParallelWorkspaceModel`의 실행/저장/승인 정본을 엔진으로 옮기고 UI 선택/초안을 projection으로 분리한다. hidden synthetic opt-in부터 연결한다. Codex 현재 journal은 text delta뿐이므로 assistant reset/item metadata·최종 응답 projection을 보존한다. Claude `assistantResponse`는 최대 4096 byte/`assistantResponseTruncated` 미리보기이며 전체 응답은 보존된 `claudeResponseCursor`의 정확한 원문으로 이어 읽는다. 이를 경험 추출용 전체 응답으로 잘못 쓰지 않는다.
- Task 1의 legacy import/hash manifest/단일 writer/rollback·출력 purge/전체 예산과 단일/병렬 M2/M3/M5/M6 회귀를 연결한다. 별도 sidecar schema 2/원문 DB/legacy JSON을 유지한다. 두 UI gate와 원문 보존/rollback 검증 전 개인 저장소에 자동 활성화하지 않는다. 창 닫기/UI detach는 실행 유지, 명시 Quit/drain은 in-process 소유 종료다. 서비스가 없는 상태에서 앱 완전 종료 후 유지나 잠금/잠자기 지원을 보장하지 않는다.
- 실제 결과와 명령/실패 이력은 새 Claude 검증 문서와 `/private/tmp/ploc-claude-*.log`를 따른다. 새 변경 뒤 적절히 다시 검증한다. 공유 DTO 변경 시 root/iOS tests·SDK를 모두 확인한다. Android/Kotlin 우선과 기존 iOS 합성 23개/실제 relay·E2EE·grant·Mac 연결 미구현을 유지한다.
- 실제 Codex/Claude/모델·API fallback·개인 원문/DB/credential·인증서/키체인/보안/계정 설정·register/unregister/spike 실기·외부 relay/요금/공개 listener·commit/push/PR은 계속 보류한다. process_guard·CommandExecutionPolicy·정확한 합성 launcher/CLI allowlist와 모든 live opt-in 해제를 유지한다.


### 새 채팅 인계 — Codex provider 이후 Claude PTY·A3 (2026-10-25)

- 최신 직접 요청은 REMOTE-014다. **실제 모델 없이 CLI 어댑터·승인·앱 UI 이전을 계속 구현하고 필요하면 새 세션으로 인계**한다. 이번 채팅은 승인 전용 writer 이후 실제 Codex provider/stdio/host 통합·실패 보완·검증을 완료했고, 인계 뒤 소스/문서 수정을 멈춘다. 같은 checkout의 미커밋/untracked를 모두 보존한다. 새 fork/worktree·core 병렬 agent 없이 이어간다. iOS agent는 이전에 종료됐고 23개 회귀를 보존한다.
- 시작: `git status --short`, [Codex 실제 범위/검증](../m7-a2-codex-validation.md), [이전 A2 승인](../m7-a2-approval-validation.md), [계획 A2/A3·Task 1~5](../m7-r1-implementation-plan.md), [runtime 설계](../m7-r1-runtime-design.md)와 실제 소스를 대조한다. 문서 길이만 보고 다시 인계하지 말고 **ClaudeTerminalSession → engine-owned PTY/live output/단일 입력 lease/replay·resize/복구**부터 실제 구현한다. auth/정확 session UUID/ReviewSandbox/ClaudeResponseReader cursor와 기존 fixture를 유지한다. raw 키는 의미적 승인으로 노출하지 않는다.
- 현재 새 코드는 `CodexProvider`/`CodexRuntimeExecution`/`CodexApprovalRegistry`, host의 RuntimeExecutionContext callback·session 저장·정확 interrupt/observed/live output, `OwnedProcess` incremental read/nonblocking write다. 실제 FD/queue와 최종 승인검사는 같은 actor에 있으며 기존 승인 actor는 합성 시험/공통 registry용이다. 앱 legacy CodexSession/RPC는 A3 전까지 유지한다. provider는 allowlist 임시 root 전용이며 실제 CLI/개인 저장소를 활성화하지 않는다. DTO는 `providerSessionID` 선택 필드만 추가했고 sidecar schema 2/원문 DB는 유지한다.
- 이어 A3 실행/저장/승인 정본·UI projection(assistant reset/item metadata 포함)·legacy hash manifest/단일 writer/rollback, 단일/병렬 M2/M3/M5/M6 회귀를 연결한다. Task 1의 purge/총 예산·import와 모든 service gate 완료로 확대하지 않는다. 창 닫기·명시 Quit/drain·UI detach·잠금·잠자기는 별도다. 두 UI gate/rollback 검증 전 개인 저장소에 자동 활성화하지 않는다.
- 최신 로그는 `/private/tmp/ploc-codex-*.log`: Swift 297 집계/295 pass·2 live skip(110.154초), Codex11개(전체 안 7.937초), Python118 pass·2 skip(120개,0.794초), iOS23 pass(0.005초)/iOS SDK exit0, release 앱3.09초/helper8.04초/launcher0.06초·기존 ad-hoc strict 서명. 새 변경 뒤 다시 검증한다. 실제 모델/API fallback·개인 원문/DB/credential·인증서/키체인/보안·계정 설정·실제 register/unregister/spike·relay/요금/공개 listener·commit/push/PR은 보류한다. CommandExecutionPolicy/process_guard·합성 정확 allowlist·live opt-in 해제를 유지한다. 앱 내부 경로에 G0.5 인증서 gate를 다시 적용하지 않는다.

### 새 채팅 인계 — A2 승인 이후 Codex·Claude·A3 이전 (2026-10-25)

- 사용자 최신 요청/승인은 REMOTE-014와 위 Current State다. 이 채팅은 실제 승인 단위·iOS 개발과 합성 검증을 완료한 뒤 인계한다. 수신 채팅은 문서 길이만으로 다시 인계하지 말고 **CodexSession/RPC headless 실제 이전**부터 구현한다. 같은 checkout의 기존 M1~M6/G0/G0.5/A1/A2/iOS 미커밋 변경을 보존하고 새 fork/worktree를 만들지 않는다. 원 코디네이터와 iOS agent는 소스 수정을 멈춘다.
- `git status --short` → [A2 검증/제한](../m7-a2-approval-validation.md) → [계획 A2/A3·Task 1~5](../m7-r1-implementation-plan.md) → [설계 §5~9](../m7-r1-runtime-design.md) → 관련 실제 소스/테스트 순으로 읽는다. A1부터 재구현하지 않는다.
- 현재 `RuntimeApprovalContracts`/command·receipt·snapshot/event는 Foundation-only다. `RuntimeJournal`은 별도 sidecar schema 2로 pending/claim/choice metadata/epoch HMAC digest/receipt/event/revision을 저장한다. `InProcessRuntimeHost`에 trusted `registerApproval`과 scoped `answerApproval`, 최종 writer 호출/settle·종료 drain을 연결했다. `CodexApprovalWriter`는 원본 method+params/질문·secret projection/동일 connection-turn/typedID·매 flush의 monotonic deadline을 확인하는 **승인 전용 actor**다. `OwnedProcessApprovalSink`는 allowlist 합성 자식만 연결한다. 이 actor를 전체 CodexAdapter라고 해석하지 않는다.
- 다음 핵심: 기존 `Sources/PlocDesktop/CodexSession.swift`/`CodexRPCConnection.swift`의 구독·read-only/MCP·정확한 thread/turn·bounded frame/queue/timeout을 UI 없는 provider actor로 옮긴다. **검사 뒤 다른 actor hop을 만들지 않도록 새 approval writer 로직과 실제 FD/queue를 같은 provider actor에 통합**한다. 단순 두 actor 직렬 연결로 최종 검사 완료를 주장하지 않는다. 현재는 RuntimeExecution이 prompt/session을 소유하지 않는다. durable session 저장 후 turn/start·running turn 중복 금지·지원 불가/late/close/취소·부분 write/burst/timeout을 기존 fixture로 고정한다. 원본 approval 등록 실패 때 provider turn/승인도 안전하게 해제하는 수명 계약을 추가한다. 만료 후 정확한 turn interrupt/observed provider 근거 연결도 남았다.
- 이어 Claude PTY/live output/단일 입력 lease/replay·resize·DSR/장치 질의/정확 재개·복구 → A3 실행/저장/승인 정본과 UI projection 분리·legacy import/hash manifest/단일 writer/rollback → 단일·병렬 M2/M3/M5 회귀 순서다. 원문 DB migration과 개인 저장소 자동 전환은 하지 않는다. 창 닫기·명시 Quit/drain·UI detach·화면 잠금·잠자기를 구분한다.
- iOS는 `mobile/ios` 독립 package의 client/UI 라이브러리·예제 App 소스까지 개발했다. 공유 DTO 3개/JSON fixture를 symlink로 사용하고 작은 로컬 build plugin이 fixture를 DerivedSources에 포함한다. coordinator 검토의 4096 byte 한도·.running만 승인·UTF-8 split 손상도 고쳤다. [README](../../mobile/ios/README.md)와 23개 테스트를 보존한다. 같은 화면 macOS native hosting PNG를 확인했으나 iOS 실기/Simulator 실행은 아니다. relay/grant/E2EE/실제 host 연결/서명 설치는 없다. iOS agent는 종료됐고 새 core 병렬 agent는 필요 없다. 공유 계약 변경 시 root/iOS 테스트를 둘 다 실행한다.
- 이번 실제 로그는 `/private/tmp/ploc-a2-*.log`다. Swift 286개 집계/284 pass·2 live skip(123.695초), 새 승인 집중17개(0.603초), Python118 pass·2 skip(120개,1.196초), coordinator iOS23개(0.006초)/iOS SDK exit0을 과거 A1 결과와 구분한다. 최종 build/문서 결과는 A2 검증 문서에 기록한다. 합성 root/child/FD는 시험에서 수거하고 live opt-in은 모두 해제했다.
- 보류: 실제 Codex/Claude/모델·API fallback·개인 DB/원문/credential·인증서/키체인/계정/보안 설정·실제 서비스 register/unregister·spike 실기·외부 relay/요금/공개 listener·commit/push/PR. 앱 내부 개발을 기존 G0.5 인증서/live gate로 다시 막지 않는다. 서비스 경로의 기존 gate/보류는 유지한다. 방향 재승인이나 계획만 작성하고 종료하지 않는다.

### 새 채팅 인계 — CLI·승인·UI 이전과 선택적 iOS 병렬 개발 (2026-10-25)

- 최신 요청은 Current State/REMOTE-014다. 같은 checkout `/Users/hyun/dev/ploc-desktop`에서 기존 M1~M6/G0/G0.5/A1의 미커밋 변경을 보존한다. 새 fork/worktree·별도 사용자 소유 iOS 채팅을 자동 만들지 않는다. 새 코디네이터 채팅은 전체 대화 복제 없이 이 문서·decisions/backlog·A1 검증/현재 계획을 읽는다. 인계한 원 채팅은 소스/계획 구현을 중단한다.
- 먼저 `git status --short`, `docs/m7-a1-inprocess-validation.md`, `docs/m7-r1-implementation-plan.md`의 A2/A3 및 기존 Task 1~5, `docs/m7-r1-runtime-design.md`, 관련 소스/회귀를 대조한다. 기존 서비스 G0.5 인증서/live gate로 앱 내부 구현을 다시 막지 않는다. 구조/저장/공개 API/build 영향은 먼저 짧게 설명하고 조사→계획 보완→작은 실제 구현→정상/경계/실패 합성 검증→문서 정리까지 수행한다.
- 현 구현: `InProcessRuntimeHost`/`RuntimeJournal`/`SyntheticRuntimeExecution`은 명시 임시 root의 합성 실행·명령/receipt/revision/event·GO gate·수거/drain·재시작 UNKNOWN까지다. 1 workspace, run 64개/receipt 256개, 수거 timeout 5초, 출력은 수거 후 각 1 MiB/32 KiB chunk/256 KiB page다. 실제 CLI/prompt·승인·live PTY·UI·개인 writer 전환에 그대로 활성화할 준비가 된 전체 엔진이 아니다. `RuntimeCoordinator`는 계속 G0 bootstrap이다.
- A2: 기존 `Sources/PlocDesktop/CodexSession.swift`/`CodexRPCConnection.swift`의 구독 확인·정확한 세션/turn·read-only/MCP 경계·bounded I/O를 보존해 UI 없는 provider writer로 옮긴다. 기존 fixture/CLIExecutionBoundaryTests를 먼저 고정한다. approval full scope/typed wire ID/대상 해시/만료·durable claim/receipt·저장 후 및 최종 writer 검사·취소/세대/부분 write 경합·secret 비저장·재전송 금지를 실제 합성 adapter 경계에서 검증한다. 이어 ClaudeTerminalSession의 AppKit 뷰 소유 PTY를 engine 소유로 옮기고 replay/입력 lease/resize/live 출력·장치 질의·정확한 재개·예산/복구를 구현한다. raw PTY 키를 모바일의 의미적 승인으로 가장하지 않는다.
- A3: `AgentWorkspaceModel`/`ParallelWorkspaceModel`의 실행·저장·승인과 UI 선택/초안을 분리하고 단일/병렬·검토/수정·경험/인계 기존 기능을 보존한다. import manifest/단일 writer·원문 보존/rollback을 합성 저장소에서 검증하며 개인 DB/원문은 전환하지 않는다. 원문 SQLite migration은 하지 않는다. 마지막 창 닫기·명시 앱 종료/drain·UI detach·잠금·잠자기를 구분한다. 개인 저장소에 자동 활성화하지 않는 합성/명시 경로에서 UI 이전을 검증한다.
- iOS 병렬 조건: Android·Kotlin 우선을 유지한다. 현재 repo에 모바일 소스가 없고 `PlocRuntimeProtocol` 안에는 macOS XPC도 있으므로 iOS에서 전체 target을 바로 import 가능하다고 가정하지 않는다. 새 코디네이터가 공통 DTO/JSON fixture·범위를 먼저 정한 뒤, iOS SDK/시뮬레이터 빌드 가능성과 핵심 엔진 변경과의 독립성을 확인하면 **iOS 전용 디렉터리와 테스트만 맡는 subagent** 1개로 병렬 개발한다. core/Package/공유 contract/맥락 문서는 코디네이터만 수정한다. 계약 변경은 agent 간 조율 후 순차 통합한다. 단순 조사만 위임하고 개발 완료로 표시하지 않는다. 독립적인 클라이언트 상태/화면/합성 transport 테스트까지 구현할 수 있으면 진행하며, 막히는 의존성을 구체적으로 보고한다. 아직 relay/기기 grant/E2EE가 없으므로 mock을 실제 페어링/모바일 연결 성공으로 표현하지 않는다.
- 금지/보류: 실제 Codex/Claude·모델 호출·API 과금 fallback·개인 DB/원문/credential 사용·인증서 준비/키체인·보안/계정 설정·실제 서비스 register/unregister·spike prepare/run/cleanup·외부 relay 배포/요금·공개 listener·commit/push/PR. `process_guard`·CommandExecutionPolicy·정확한 합성 launcher/fixture allowlist를 유지하고 모든 live opt-in을 해제한다. iOS simulator/합성 검증은 실제 기기 설치·서명 계정 변경과 구분한다.
- 직전 A1 실제 검증(이번 후속 변경 검증 아님): 최종 Swift 269개 집계/267개 통과/실제 CLI 2개 skip(127.859초), 집중 36개 통과(새 A1 17+기존 G0/익명 drain 19, 4.667초), Python 120개 실행/118개 통과/2개 skip(0.812초), release 앱 3.12초/helper 3.10초/launcher 0.06초·로컬 ad-hoc/strict 서명, runtime 직접 UI 의존성 0, 문서 11개/로컬 링크 283개·shell/ctx/diff 검사. 새 변경 후 적절한 검증을 다시 실행하고 결과를 분리한다. 원시 로그는 `/private/tmp/ploc-a1-*.log`며 개인 로그를 공유 맥락에 복사하지 않는다.

### 다음 구현 — A2 제공자 어댑터·승인·출력

- 먼저 A1 검증/현재 코드·git status를 읽고 기존 미커밋 변경을 보존한다. Android·Kotlin 우선 선택과 앱 내부 우선 승인은 유지하며 인증서 준비를 다시 선행 조건으로 삼지 않는다.
- [현재 계획](../m7-r1-implementation-plan.md)의 A2와 기존 Task 2/3부터 진행한다. CodexSession/RPC의 구독·읽기 전용 검토·bounded I/O를 UI 없는 provider writer로 옮기고, 승인 scope/세대/typed wire ID/최종 검사·저장/취소/부분 전달 경합을 합성 테스트로 검증한다. 이어 Claude PTY와 live 출력/복구/예산을 연결한다.
- A3의 단일/병렬·경험/인계·legacy import/rollback 검증 전 앱과 개인 저장소를 새 엔진에 전환하지 않는다. 원문 DB schema는 유지한다. 실제 모델 호출·개인 데이터 전환·외부 배포/요금·보류된 서비스 실기는 별도 확인한다.
- 모바일 연결/잠금 중 동작 완료로 표현하지 않는다. 다음 실제 모바일 구현은 Android·Kotlin이며 UI 프레임워크·검증된 암호화 구현/키 보관·기기 grant/회수·중계 운영은 R2/R3 설계에서 정한다.


### 새 채팅 인계 — 인증서 없는 앱 내부 실행과 모바일 연결 (2026-10-25)

이 인계는 수신 채팅에서 계획 변경과 A1 공통 엔진 구현까지 수행했다. 현재 결과/남은 A2~S는 문서 상단과 [A1 검증](../m7-a1-inprocess-validation.md)을 따른다. 아래는 인계 당시 상태/경계다.

- 최신 사용자 요청과 승인 범위는 Current State 및 [REMOTE-013](decisions.md#remote-013-인증서-없는-앱-내부-실행과-향후-서비스-분리)를 따른다. 같은 checkout에서 기존 M1~M6/G0/G0.5/P2 미커밋 변경을 보존한다. 새 worktree/fork/병렬 agent/외부 AI 리뷰는 만들지 않는다. 인계 후 원 채팅의 파일 수정은 중단한다.
- 먼저 `git status --short`, 이 문서, decisions/backlog, [모바일 설계](../remote-access-design.md), [R1 설계](../m7-r1-runtime-design.md)·[실행 계획](../m7-r1-implementation-plan.md), Package/README와 관련 코드·테스트를 읽는다. 조사 → 계획 수정 → 작고 검증 가능한 구현 → 검증 → 문서 갱신까지 진행한다. 사용자 승인된 방향을 다시 물으며 문서만 작성하고 끝내지 않는다.
- 현재 `PlocRuntimeProtocol/RuntimeHost.swift`는 공통 execute/query/snapshot/events/terminal 계약을 제공하지만 `PlocRuntime/RuntimeCoordinator.swift`는 handshake/health 외 notReady/unsupported인 G0 bootstrap이다. 실제 CodexSession/ClaudeTerminalSession·저장·승인·M2/M3/M5 조정은 아직 PlocDesktop 쪽이다. 모바일·relay·페어링은 미구현이다. 기존 인터페이스 이름만으로 공통 엔진/모바일이 완성됐다고 표현하지 않는다.
- 목표 구조: UI에 직접 모바일 명령을 연결하지 않고 공통 실행 엔진/명령·이벤트 계약을 유지한다. 먼저 앱 내부에서 같은 엔진을 소유하고, 향후 별도 프로세스/XPC로 옮길 수 있게 host 수명·transport·UI projection을 분리한다. 기존 세션/원문/저장 단일 writer·실행 세대/늦은 승인·취소·출력 budget·결과 미확인/중복 실행 방지·기기 권한 경계를 보존한다. 기존 DB/schema/public API/build 영향은 먼저 짧게 설명하고 최소 범위로 처리한다.
- 기존 R1→R2→R3 순서와 ‘G0.5 live gate 전 G1 금지’를 앱 내부 경로에 맞춰 계획/로드맵에서 명시적으로 재정리한다. 서비스 전용 서명·등록 gate는 후속으로 보존하며 성공 처리/삭제/우회하지 않는다. 앱 종료 시 원격 접수 종료/실행 정리와 복귀 시 상태 조회를 정의한다. 창 닫기·앱 완전 종료·화면 잠금·잠자기/로그아웃은 구분하며 잠금 중 동작을 실기 전 보장하지 않는다.
- 사용자는 향후 Ploc 모바일 앱도 만들 계획이라고 했다. 특정 OS/프레임워크·중계 공급자/리전/비용·암호화 프로토콜은 아직 확정하지 않았다. 이를 임의로 확정하거나 Orca/Codex 모바일 앱에 Ploc를 직접 연결하는 것으로 해석하지 않는다. 필요한 선택이 있으면 초기에 핵심 질문만 하되 독립적인 공통 엔진/합성 검증 작업은 계속한다. 외부 중계 배포·계정/요금/공개 listener·개인 원문 자동 공유를 요청 없이 실행하지 않는다.
- 범위/다음 구현 단위를 코드로 결정한다. 최종 모바일의 명령·출력·승인/재접속 전체 목표를 유지하면서 합성 시험 가능한 단위로 나누어 실제 구현한다. 단순 등록 gate 비활성화나 mock 성공을 실기 완료로 주장하지 않는다. 실제 CLI/모델/개인 DB·원문 전환·서비스 설치·보안 설정·commit/push/PR은 기존 보류를 유지한다. `process_guard`·CommandExecutionPolicy·합성 launcher/true allowlist도 유지한다.
- 직전 실제 결과(이 요청의 새 검증 아님): P2 재검토에서 2개 회귀 재현→고정 회귀/수정, Python 전체 120개 실행/118개 통과/2개 skip(0.813초), Swift bootstrap/익명 drain 집중 19개 통과(2.055초), shell 3개·AST 2개·문서 5개/151 링크·공백 검사. [검증 정본](../m7-r1-g05-validation.md). 과거 전체 Swift 250개 통과/2개 skip·release/서명 결과는 별도 이전 작업이다. 이번 새 구현 후 관련 실제 검증을 다시 실행한다.
- 앞선 설명의 공식 근거: [Orca 모바일](https://www.onorca.dev/docs/mobile)은 기본 데스크톱 수명에 의존하며 [별도 서버/서비스 모드](https://www.onorca.dev/docs/remote-servers)가 있다. [Codex 원격 안내](https://learn.chatgpt.com/docs/remote-connections)는 로컬 호스트 앱 종료/잠자기 시 원격 중단을 명시한다. 이를 Ploc 구현 성공이나 현재 설치 앱 내부와 동일하다는 근거로 확대하지 않는다. 최신 외부 API/라이브러리를 실제 도입한다면 공식 문서를 다시 확인한다.

### 새 채팅 인계 — P2 재검토와 다음 작업 (2026-10-24)

이 인계는 수신 채팅에서 완료했다. 추가 P2 2건의 재현·고정 회귀·수정을 마쳤으며 최신 검증과 모바일 상태는 Current State/[검증 정본](../m7-r1-g05-validation.md)을 따른다. 다음 실제 의존 단계는 보류 재개/identity 준비 뒤의 G0.5 live 검증이며 G1 이후로 자동 진행하지 않는다. 아래는 인계 당시 요청/경계다.

- 인계 당시 요청은 P2 수정 재검토·다음 작업 시작·모바일 구현 상태 확인이었다. 먼저 `git status --short`, [P2 검증 정본](../m7-r1-g05-validation.md), [원 감사 F3~F7](../m7-r1-g05-offline-audit.md), decisions/backlog를 읽고 현재 호출 흐름·테스트로 검토한다. 기존 M1~M6/G0/G0.5 미커밋 변경과 다른 보고서는 모두 보존한다. 이 인계만 새 채팅으로 전환하며 fork/worktree/병렬 agent를 만들지 않는다.
- 검토 대상: `tools/runtime_spike.py`, `tests/test_runtime_spike.py`, `tests/fixtures/runtime/spike/SpikeMain.swift`, `tests/PlocRuntimeTests/RuntimeSpikeDrainTests.swift`, `scripts/validate-runtime-local.sh`. untracked 파일도 많아 base branch diff만으로 이번 P2 전체를 판단하지 않는다. F3 단계별 오류/취소와 ownership, F4 lifetime/ACK 재시도, F5 atomic/손상 원문/lock/오류 트리, F6 체크포인트·삭제 재개·교체된 경로, F7 schema·exit·승인 대기 코드 3을 집중 확인한다.
- 이번 요청에서는 아직 새 회귀 실행/결함 재현/코드 수정이 없다. 직전 실제 결과만 존재한다: Python 116개 실행 중 114개 통과/2개 skip(0.723초), Swift 252개 집계 중 250개 통과/2개 skip(141.518초), 익명 XPC 3개 함수 통과, release fixture 5.73초·앱/helper build/서명 통과, shell/AST/문서 4개·125링크/공백 검사, 전용 label/시험 프로세스/임시 artifact 0. 이를 새 검토의 무결점 증거로 재사용하지 않는다. 상세 실패→통과 기록과 한계는 검증 정본, 비공유 로그는 `/private/tmp/ploc-g05-p2-*.log`다.
- review는 버그·회귀·검증 누락을 먼저 근거/재현과 함께 보고한다. 사용자 지시상 검토는 임의 수정과 구분한다. “다음 작업 시작”에 따라 현 gate 안에서 가능한 구체적 다음 작업을 도출하고 착수하되, 보류 해제가 필요한 경우 먼저 구체적인 영향/준비 결과를 제시해 확인한다. 검토만 하고 일반적인 제안으로 끝내지 말고 가능한 다음 작업까지 연결한다.
- 모바일 답변: Ploc 자체 모바일 연결/페어링·중계(R2)와 모바일 UI/명령·출력/승인·재접속(R3)은 아직 구현되지 않았다. 이전 R0 실기는 Orca transport 비교 검증이다. R1은 Mac 실행 기반 G0와 G0.5 합성 harness까지이며 live gate 미통과, G1 이후 durable 상태/승인/CLI adapter/앱 이전도 남아 있다. [R1 계획](../m7-r1-implementation-plan.md), [모바일 설계](../remote-access-design.md)와 실제 Sources를 대조한다.
- 기존 보류: 인증서 발급/준비·키체인/계정/신뢰/OS 보안 변경·실제 SMAppService register/unregister·spike CLI prepare/run/cleanup·launchctl bootstrap/bootout·BTM reset·보안 우회·G1 이후·실제 모델/개인 DB·commit/push/PR. 현재 요청만으로 이를 전부 해제했다고 해석하지 않는다. 읽기 전용 상태 확인, 무등록 mock/익명 XPC·합성 fixture 검증은 가능하다. 필요할 때 사용자에게 핵심 보류 조건의 재개 여부만 확인한다.
- 다음 채팅에서 질문/명확화가 필요하면 조사·검토 등 독립 작업을 계속한다. 기존 보안/서비스 실행 경계를 유지하고 실제 개인 데이터/키를 출력·외부 전송하지 않는다. 외부 AI 리뷰나 병렬 작업도 자동 호출하지 않는다. 실제 검증과 다음 상태를 같은 context 문서에 갱신한다.

G0.5는 사용자가 인증서 준비를 명시적으로 보류한 상태다. [최신 결과](../m7-r1-g05-validation.md)와 기존 미커밋 변경을 보존한다. 시험 등록/프로세스/전용 임시 파일은 없다.
인증서 없이 가능한 P1과 [무등록 감사](../m7-r1-g05-offline-audit.md)의 P2 F3~F7 및 재검토 2건은 고정 회귀와 익명 XPC 범위에서 수정·검증했다. 최신 Python 118개 통과/2개 skip, Swift 집중 19개 통과다. 이전 전체 Swift는 250개 통과/2개 skip이며 이번 전체 실행 결과로 합치지 않는다. 실제 LaunchAgent ACK·재등록·해제는 미검증이며 자동으로 재개하지 않는다.
사용자가 재개를 요청하고 Apple Development identity가 준비된 뒤 같은 label/번들에서 prepare → run → ACK/해제 확인 → 새 root 재등록 반복을 진행한다. rg는 명시 경로를 전달한다. G0.5 gate가 해결되기 전 G1 이후·실제 모델 호출·재잠금은 시작하지 않는다.

1. U1/U2 합성 네이티브 확인을 바탕으로 전체 상태/1280×800·승인/터미널/충돌 복구 검증을 확대한다. 실제 구독의 두 lane 검증은 사용량 발생을 별도 확인하며 가짜 CLI·합성 화면 확인과 구분한다.
2. M4 후속: 개발자 2~3명의 자기 프로젝트에서 1주 사용하며 확인/폐기 부담·자발적 재방문·실제 요청/검증 변화·기존 CLI로 돌아간 이유를 관찰한다. 개인 기록을 공유 fixture에 넣지 않는다.
3. 전달 누락·검토 품질·중단/승인 마찰·CLI 기록 위치/버전별 호환성과 추가 사용량을 검증한다.
4. 유료 배포 인증·외부 서명/공증을 별도로 확정한다.

D1b 네이티브/실제 원본 대조는 계속 미완료다. D1c 수집 확대·D2 빈도 분석은 실행 통합의 선행 조건에서 제외했다.
Ploc 서비스의 과거 검색 실패 trace/평가셋 조사도 후속 범위로 보존한다.

## Constraints

- 기존 `docs/ux-memory-design.md`의 D0-Ploc 인증/재시도 계약 통과 전 D3/D4 네트워크 구현을 시작하지 않는다.
- Ploc 서버 스키마·공개 API·배포·개인 기록은 변경하지 않는다. 로컬 앱 v2는 D1a 범위로 적용했다.
- M0의 기존 구독 실험과 배포 허용을 분리한다. API 과금 fallback·토큰 복제·임의 OAuth 제공은 하지 않는다.
- M1~M5 실행·맥락·경험과 병렬 그룹 기록은 기존 SQLite와 분리한 로컬 JSON이다. DB migration은 없다. 사용자 범위 밖 원문은 전송하지 않는다.
- ctx-kit 설치는 완료; 자동 Git hook·commit·push 없음. 설치 검증 명령은 [사용법](../ctx-kit.md).
- M7은 R1 G0/G0.5 기반만 구현했고 R2/R3 원격 연결은 설계 단계다. 로그인 후 화면 잠금과 잠자기/로그아웃/재부팅 후 첫 로그인 전을 구분한다.
  CLI 인증 복제·원격 잠금 해제·기존 원문 자동 공유·공개 listener·영구 전원/계정 설정 변경은 하지 않는다.

## Source Documents

- [현재 실행 방법](../../README.md) · [M0 실행 검증](../m0-runtime-validation.md)
- [M7 원격 작업 설계](../remote-access-design.md) · [M7-R0 기술 검증 실행 계획](../remote-access-validation-plan.md)
- [M7-R1 상세 설계](../m7-r1-runtime-design.md) · [실행 계획](../m7-r1-implementation-plan.md) · [Claude 검토](../m7-r1-claude-review.md)
- [제품 목적](../product.md) · [아키텍처](../architecture.md) · [전체 계획](../plan.md)
- [D0~D6 회고·검색 설계](../ux-memory-design.md)
- [P2 구현과 미검증 항목](../p2-macos-experiment.md)
