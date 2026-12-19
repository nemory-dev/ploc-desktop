# Decisions — ploc-desktop

## UX-016 · 일반 새 작업은 폴더와 실행 파일을 확인한 뒤 시작한다

Git 루트와 CLI 실행 파일이 확인되기 전에는 시작 버튼과 ⌘Return을 차단한다. 경로를 수정하면 해당 입력의 오류만 갱신하며 같은 위치에서 복구한 뒤 재확인해도 자동 실행하지 않는다. 실행 파일을 발견한 시점에 구독 로그인 성공을 표시하지 않는다. [검증 기록](../desktop-p1-1-baseline.md#new-task-setup-p1)

## UX-015 · 일반 새 작업은 작성 폴더와 방금 본 프로젝트가 다를 때만 선택을 요구한다

목록에서 같은 이름의 서로 다른 폴더는 구분되는 상위 경로를 포함한다. 다른 작업을 열거나 재개해도 작성 경로와 제공자를 바꾸지 않는다. 새 작업에서 두 대상이 다르면 유지·변경 또는 직접 지정 후 시작한다. 선택 자체로는 실행하지 않으며 목표를 유지한다. [검증과 한계](../desktop-p1-1-baseline.md#new-task-project-p0)

## UX-014 · Workflow의 중단·자식 종료·결과 확정을 따로 기록한다

중단을 시작하면 신규 결과 확정을 차단한다. 기존 확정 결과는 유지하고, 모든 슬롯이 해소된 뒤 결과가 없는 실행 중 시도는 미확정으로 저장한다. 종료 근거가 없는 경우 슬롯을 보존한다. 중단한 요청은 계속 읽을 수 있고 답변은 차단한다. [원인과 검증](../desktop-ui-ux-review-plan.md#workflow-stop-p0)

## UX-013: Workflow 입력 복귀는 실제 키를 받는 이동 대상과 관측 상태를 함께 확인한다

2026-12-13 [재현과 검증](../desktop-ui-ux-review-plan.md#workflow-keyboard-fix)을 따른다. 원문 닫기 뒤 동일한 유효 요청은 원문 버튼으로, 무효·만료·미확인 요청은 편집되지 않는 목록 제목으로 이동한다. 답변 이후 원래 접수 조회·복귀 링크·남은 요청을 구분한다. 복귀는 진행 중인 조회를 기다리고 재진입과 오래된 이동을 차단한다. Space는 초점을 받은 이동 버튼에만 연결한다. 모델·AppKit 응답자·접근성 요소·실제 키 동작을 대조한다. 발화와 참가자 사용성은 별도 근거가 필요하다.

## UX-012: 작은 창 재개는 전체 상세 스크롤과 기존 차단 조건의 창 명령을 쓴다

2026-12-12 [실제 합성 앱 검증](../desktop-p1-1-baseline.md#small-window-resume-fix)을 따른다. 선택 상세는 제목·응답/변경·교차 검토·재개 전체를 스크롤한다. 앱 상단 영역을 제외한 내부 화면에 창 전체 높이 740pt를 중복 요구하지 않는다. 재개 ⌘Return은 새 작업 시작과 배타적인 선택 상세의 창 명령이며, 기존 실행 가능/세션/빈 입력/프로세스 차단과 재진입 가드를 유지한다. 작업·실행 선택 변경의 입력 초기화를 재사용한다. UI 가시성·키보드 제출·원래 작업/세션의 실행 증분은 각각 검증하며 VoiceOver/참가자 사용성으로 승격하지 않는다.


## WORKFLOW-114: 사전 등록 기준 조회와 사람의 채택·실행을 분리한다

2026-12-09 [검증 §71](../workflow-mvp-validation.md)을 따른다.

- 선택한 미실행 draft의 정체성/revision·원래 등록 프로젝트·현재 clean base를 조회한다. 자동 초안은 기존 scope와 대조하고 불일치를 거절한다. 수동 초안에는 저장된 base가 없으므로 현재 관측값으로 명시하며 과거의 고정값으로 소급하지 않는다.
- 명령 해시는 runner의 `RegisteredCommand`와 같은 canonical encoding 해시다. 조회는 runner/자원/호출/측정을 생성하지 않는다. base/지침과 개별 검증 채택은 사람의 별도 동작이며, 조회 중 선택 변경·다른 작업 응답·실패가 이전 값을 유효하게 만들지 않는다.
- B 미실행 초안 저장과 계획 작성·검토는 별도 진입이다. A/B 배정/계획/구현을 자동으로 시작하지 않는다. 새 전체 네이티브 fixture는 설정만 준비하며 기존 완료 데이터/기한을 복제하거나 연장하지 않는다.

## WORKFLOW-113: 회고 입력은 원기록을 보존한 명시 선택이며 미전달 본문을 검토 근거로 쓰지 않는다

2026-12-08 [측정 계약 §5.18](../workflow-mvp-evaluation.md)·[P8 실행 계획](../workflow-mvp-implementation-plan.md)을 따른다. 실제 실행 결과는 [검증 §68](../workflow-mvp-validation.md)에 별도 기록한다.

- 요청의 선택적 `selectedEvidenceIDs`는 사람 지정·정렬·중복 없는 비어 있지 않은 부분집합이다. nil은 기존 전체 입력이며 과거 요청 encoding/해시와 버전1 지침을 보존한다. 같은 요청 ID의 선택을 바꿔 재제출하지 않는다. 재시도는 종료 확인된 실패의 새 명시 요청만 허용한다.
- 선택 입력은 별도 투영이다. 원기록/recordDigest·sourceDigest·선택 근거의 ID/sourceIDs/원문/digest·원래 issues를 그대로 보존하고, 모든 미전달 ID와 전체 개수를 함께 전달한다. 크기 기준 자동 선택·요약·자르기·작은 대체 회고를 만들지 않는다. 선택 원문 하나나 미전달 목록/오류/지시문까지 포함한 패킷이32KiB를 넘으면 여전히 예약 전에 거절한다. metadata1MiB·원래600초는 유지한다.
- 선택 계약은 입력 지침 버전2다. 초안의 모든 인용은 선택 근거에 속하고 원래 digest/정확한 quote가 일치해야 한다. 선택/전체/미전달 개수를 밝히는 고정 문구를 limitations에 요구한다. UI도 저장된 원래 호출의 입력 범위와 미전달 목록을 표시한다. 합성 호출의 통과를 전체 본문 검토나 해석의 사실성으로 승격하지 않는다.
- 화면은 자동 선택 없이 원문과 선택 범위를 보여 주고 패킷을 사전 검사한다. 저장 여부가 불확실할 때는 선택 편집/새 제출을 막고 원래 요청을 조회한다. 새 계약을 기존 버전1 측정 선언과 같다고 처리하지 않는다. configurationDigest=nil·실효 조건 미확인·actual gate와 기존 보관/정산 조건은 유지한다.
- 전체 fixture는 원래 수집 기록에 대한 선택 범위 회고의 전체 생명주기를 검증한다. E2E 실패 작업의 회고 초안 생성이 성공 보관·정산 권한을 주지 않는다. 미실행 B 분모, 순차 사람 호출, 전체 작성 UX/실제 CLI·모델/동시 실행·실행된 A/B와 기존 미해결은 구분한다.

## WORKFLOW-112: 수동 반영·만료 복원은 원래 자원 범위를 사용하고 큰 회고 거절을 완료로 바꾸지 않는다

2026-12-08 [검증 §67](../workflow-mvp-validation.md)·[측정 계약 §5.17](../workflow-mvp-evaluation.md)을 따른다.

- 자동 planning이 없는 수동 후보도 원래 저장한 execution resources의 디렉터리 scope로 변경을 내보낸다. 일반 반영 조회와 기한 후 별도 최초 반영 조회에 동일하게 적용하며 bridge 범위 불일치를 거절한다. legacy 정확 파일 목록의 의미를 디렉터리로 일괄 변경하지 않는다.
- 만료 수동 작업의 재개방은 자동 planning scope를 요구하는 restart-history 경로로 보내지 않는다. 원래 등록 base를 대조하는 synthetic 복원을 사용하며 바뀐 base를 허용하지 않는다. 만료 실행/호출/기한을 새로 만들지 않는다. 자동 작업의 역사 복원은 기존 경로를 유지한다.
- 두 프로젝트 전체 크기 경로에서 수집한 회고 원기록은 그대로 저장한다. 기존32KiB를 넘으면 예약/제출 전에 거절하며 작은 수작업 회고, 조용한 자르기, 새 성공/보관/정산으로 대체하지 않는다. 실패 경계 통과를 성공한 P7 전체 fixture로 표현하지 않는다.
- 실제 호출과 미제출 시도를 구분하고 미실행 B 배정·미정산/실효 조건 미확인을 공개 패키지에도 남긴다. 사람 지정 순차 경로를 자동 수동 A, 동시 실행 또는 실행된 A/B 비교로 확대하지 않는다. 원래600초·actual/외부/비용/Git 경계는 유지한다.

## WORKFLOW-111: 앞쪽 계획 검토는 사람 결정 근거로 의존을 해제하며 후보 검증과 분리한다

2026-12-08 [측정 계약 §5.16](../workflow-mvp-evaluation.md)·[검증 §66](../workflow-mvp-validation.md)를 따른다.

- 기존 검토 결정 저장/재개 프로토콜에 명시 `purpose=plan`을 추가한다. 기존 후보 기록의 nil encoding과 candidate preparation/전체 producer/검증 선택 검사를 보존한다. 앞쪽 계획에는 candidate가 없고 Integration의 후보 검증·반영 권한을 주지 않는다.
- 응답과 원래 plan preparation·manual-prompt·scope/base·runtime/source·manifest를 대조하고 사람이 승인/변경 요청을 선택한다. 내용 누락/미해결 지적은 기존 contentBlockers 규칙을 따른다. 승인에는 별도 `WorkflowStepResult.planReview`를 저장하며 코드 검증 결과를 만들어 넣지 않는다. 계획 구조 검토는 등록 코드 검증의 실행/통과가 아니다. 실패 결정은 후속 의존을 해제하지 않는다.
- 승인 근거는 원래 결정 ID/이유/지적 처리·응답/binding을 hash로 묶은 불변 plan-review artifact다. 원래 계획 문서의 코드 ancestry를 유지하고 Graph의 최신 성공/무효화 조건과 실제 export를 함께 확인한다. 사람이 선택한 후속 입력에만 근거를 포함하며 같은 base의 여러 검토 입력도 호출별 고유 ID를 쓴다. 자동 단계 선택/예약/제출은 하지 않는다.
- intent/decision/단계 반영 사이 중단은 원래 선택으로만 명시 계속한다. 조회는 완료하지 않으며 완료 뒤 누락된 export를 같은 결정 재전송으로 복원하지 않는다. 결정 직전 원본/현재성/base·기한을 다시 확인한다. Workspace는 앞쪽 결정 task의 취소/닫기를 소유한다. 상세의 원래 입력/응답·역사 결정과 후보 반영 UI를 구분한다.
- 이번 단일 생산과 두 검토 연결은 두 프로젝트 diamond·질문/승인·실패·재시작·P7 회고/export 전체 fixture가 아니다. configurationDigest=nil·actual gate 폐쇄·실효 조건/전체 사람 시간·원래600초/P7·과거 미해결/외부/비용/Git 경계는 유지한다.

## WORKFLOW-110: 수동 검토 종류를 고정하고 앞쪽 계획 입력과 전체 후보 권한을 분리한다

2026-12-08 [측정 계약 §5.15](../workflow-mvp-evaluation.md)·[검증 §65](../workflow-mvp-validation.md)를 따른다.

- 사람이 예약한 Claude 검토 호출의 종류를 `plan`/`candidate`로 명시한다. 지시문·종류·dispatch의 미완료/준비 기록을 함께 고정하며, 고정 지침을 바꾸지 않고 `manual-prompt`를 필수 입력으로 전달한다. 기존 생산 입력의 nil encoding/hash는 유지한다.
- 앞쪽 계획 입력은 원래 계획과 사람이 선택한 계획 문서 의존만 사용한다. 별도 plan-review preparation·base/manifest binding으로 재구성/현재성을 대조하고 candidate를 만들거나 미래 생산 완료를 요구하지 않는다. 후보 검토는 모든 non-review producer·완료 근거·원래 candidate selection/manifest/currentness·등록 검증을 그대로 요구한다. 등록된 수동 디렉터리 scope를 대조해 후보 export에 사용한다.
- 후보 입력 준비는 검증 명령을 실행하는 명시 조작이다. 원래 검증 선택에 사람 지시문도 포함하고, 미완료/응답 유실 뒤 같은 원문·종류로 계속한다. 취소/Workspace 닫기는 소유한 후보 준비 task를 취소하고 기다린다. 조회는 준비 파일이나 검증 선택을 재생성하지 않는다.
- 두 검토 모두 생산 산출물 확정 버튼으로 완료시키지 않는다. 기존 후보 승인/보완은 원래 router를 사용한다. **앞쪽 계획 검토 결과의 사람 결정·후속 생산 의존 전달은 아직 미연결**이며 후보 승인으로 대신하지 않는다. 이 연결과 두 프로젝트 전체 fixture 전까지 전체 작성 UX/두 gate 완료를 주장하지 않는다. configurationDigest=nil·actual/P7/기존 미해결 경계는 그대로다.


## WORKFLOW-109: 수동 지시문은 호출별 준비 원문으로 묶고 생산 산출물 확정도 사람이 선택한다

2026-12-08 [측정 계약 §5.14](../workflow-mvp-evaluation.md)·[검증 §64](../workflow-mvp-validation.md)을 따른다.

- 고정 등록 지침과 사람 지시문을 분리한다. `manual-prompt`는 원문/필수 입력으로 packet에 포함하며, 원래 준비 기록으로 재구성해 정확 비교한다. 자동/기존 명시 준비의 nil encoding·hash를 유지한다. 새 수동 자원에서 디렉터리 범위 export는 원래 등록 scope와 대조한다.
- 사람 지정 dispatch·prompt를 먼저 보존하고 산출물 준비/실행 입력의 미완료·준비 상태를 구분한다. 재개방/응답 유실은 원래 기록을 조회하며 같은 원문의 명시 계속만 허용한다. 입력 조회가 준비 파일 재생성·호출 재제출·권한 복구가 아니다.
- 수동 관측은 종료 기록만 남긴다. 종료 근거가 있는 생산 호출 하나를 사람이 명시 검증·확정하고 다음 단계/다른 호출은 진행하지 않는다. 기존 검증 선택·중복 실행 금지·취소/닫기·복구 계약과 작업/block 기한을 유지한다. 결과 기록 존재는 성공의 증명이 아니다.
- 문서 생산은 원래 문서 계약/읽기 전용 역할이며 P7 완료 회고와 다르다. Claude 앞쪽 계획 gate와 모든 producer를 요구하는 후보 검토 입력 작성은 후속으로 분리한다. 전체 fixture·actual/실효 조건·전체 사람 시간은 미완료이며 기존 경계를 유지한다.


## WORKFLOW-108: 새 수동 초안의 실행 자원은 사람 지정 계약으로 준비하고 재개방은 재생성하지 않는다

2026-12-08 [측정 계약 §5.13](../workflow-mvp-evaluation.md)·[검증 §63](../workflow-mvp-validation.md)을 따른다.

- 수동 계획의 활성화와 자원 준비를 분리한다. 사람이 문서 역할/검증 ID별 필수 섹션을 지정하고, 사전 배정·계획/base·기존 합성 등록 지침/경로/검증에 묶인 준비 기록을 저장한다. 자동 planning 승인이나 기존 명시 launch 등록의 대체가 아니며 호출/맥락/단계 선택을 만들지 않는다.
- 미완료 준비와 준비 상태를 구분한다. 재개방은 준비된 등록/파일만 검증해 bridge로 열고, 미완료는 명시 계속한다. 바뀐 조건/등록·외래 기록·누락 파일은 조용히 재생성하지 않는다. 원래 재개방의 일시정지/revision 변경을 유지하고 최신 revision·작업/block 기한을 확인한다. 자원 준비가 제출/작업 재개/성공을 뜻하지 않는다.
- UI 응답 유실/취소는 원래 기록 조회 전 쓰기를 막는다. pending은 화면 수명 내이며 B13의 제출 시도·화면 밖 예약 재전송 금지를 유지한다. 자원 등록의 scope digest를 비교 측정의 실효 configurationDigest로 승격하지 않는다.
- prompt 편집·호출별 산출물 준비·계획 검토/보완/완료 회고 전체 작성 흐름과 두 프로젝트 전체 fixture는 후속이다. P7 원래600초·actual gate·기존 미해결/실효 조건·외부/전송/비용/Git 경계를 유지한다.


## WORKFLOW-107: 수동 실행 입력은 원래 예약과 대조하고 제출 불확실성은 재전송으로 복구하지 않는다

2026-12-08 [측정 계약 §5.12](../workflow-mvp-evaluation.md)·[검증 §62](../workflow-mvp-validation.md)을 따른다.

- 사람이 계획/단계·호출 UUID·의존 산출물을 선택해 begin/reserve하고, 별도로 준비한 `WorkflowManualExecutionInput`의 canonical JSON을 대조·제출한다. 실행 입력과 usage 교환을 분리한다. 원래 등록/ContextPacket·검토 binding·preparation/manager를 기존 adapter/runtime에 연결하며 새 자동 선택이나 제출 권한을 만들지 않는다.
- 활성화/예약 응답 유실은 원래 계획·command payload 재조회로 확인한다. 외래 응답·ID 재사용·중복 클릭·조회 실패는 쓰기를 차단한다. 제출 시도 후에는 같은 호출을 재전송하지 않는다. 시작 기록을 전달/성공으로 승격하지 않고 화면 밖 예약은 조회만 한다. 기존 작업 상세에서 질문/승인·종료/복구·보완/회고를 확인한다.
- 준비된 입력의 제출 UI는 입력 작성/필수 산출물 준비 전체 UX의 대체가 아니다. 해당 편집/준비 흐름과 두 프로젝트 전체 fixture를 후속으로 유지한다. 원래 P7 600초·configurationDigest=nil·actual gate·기존 미해결·외부/비용/Git 경계를 바꾸지 않는다.


## WORKFLOW-106: 수동 A 초안은 자동 planning 상태 없이 사람이 정한 계획을 저장한다

2026-12-08 [측정 계약 §5.11](../workflow-mvp-evaluation.md)·[검증 §61](../workflow-mvp-validation.md)을 따른다.

- 일반 새 작업의 자동 planning과 수동 begin의 `planning == nil` 경계를 유지한다. 사람이 지정한 작업/계획/단계 ID·목표·역할·의존·경로/검증을 기존 draft record로 한 번 저장한다. 등록된 합성 프로젝트·경로/검증·기존 DAG 검사만 재사용하며 planner의 단계/맥락/순서 자동 선택은 하지 않는다.
- 정확한 초기 record로 idempotence·조회 응답을 대조한다. 다른 내용의 ID 재사용·외래 응답·중복 클릭을 차단하고 저장 후 취소/응답 유실은 재조회한다. 조회는 재전송하지 않으며 pending은 화면 수명 내 상태다. 재개방 뒤 기존 ID·계획을 사람이 확인한다.
- 현재 등록 범위 대조는 base/실효 조건의 고정이나 실행 권한이 아니다. 별도 study 사전 등록·block 시작·기존 begin/reserve/submit의 검증을 유지한다. 초안의 생성/수정으로 기존 호출을 대체하지 않으며 초안 덮어쓰기는 제공하지 않는다.
- begin/reserve/submit·prompt·의존 산출물·보완/회고 조작 UI와 전체 두 프로젝트 실행 fixture는 후속이다. 기존 schema/원장·actual gate·configurationDigest=nil·P7 원래600초·외부/비용/전송/Git 경계와 미해결을 유지한다.

## WORKFLOW-105: study 조작은 불변 사전 등록과 원래 요청 내용으로 저장을 확인한다

2026-12-08 [측정 계약 §5.10](../workflow-mvp-evaluation.md)·[검증 §60](../workflow-mvp-validation.md)를 따른다.

- 조건·A/B 순서·배정·평가표는 초안에서 편집하고 등록 후 불변이다. seed는 배정 기록이며 자동 배정 명령이 아니다. block 시작은 시간만 고정한다. 기존 정책·두 검토 지점·회고600초를 사용하고 조건 미선언/미관측을 일치로 승격하지 않는다.
- 입력/import는 기존 canonical allowlist 계측 envelope다. 수기 source와 collector를 구분하고 숫자 입력으로 수용·정산을 만들지 않는다. 실행 단계/계획/ID·prompt·의존 입력·순서·보완/회고의 사람 지정 UI는 별도 후속이며 자동 선택으로 대체하지 않는다.
- 사람 평가의 초기값은 미선택이고 후보 전환 시 비운다. 평가·검증은 반영 전에 한 번 고정하며 수정/덮어쓰기를 추가하지 않는다. 저장된 평가는 반영 후에도 원래 검증 파일로 조회한다. 정산은 원래 전체 호출·종료·usage를 다시 대조하고 비교 가능성/전체 시간 포착과 구분한다.
- 별도 저장 원장을 만들지 않고 기존 study의 요청 ID·expected revision·action 내용을 대조한다. 실패/취소·응답 유실은 새 쓰기를 막고 재조회로만 확인한다. 닫기/재개방 뒤에는 원래 등록·시작·평가 이력을 확인한다. 외래·충돌·누락을 성공으로 처리하지 않는다.
- SQL/schema·public export·actual gate와 기존 미해결/성능 경계를 유지한다. source/test와 현재 checkout의 미커밋을 보존한다.

## WORKFLOW-104: 성과 조회는 관측 범위를 표시하고 내보내기는 본 자료를 다시 대조한다

2026-12-08 [측정 계약 §5.9](../workflow-mvp-evaluation.md)·[검증 §59](../workflow-mvp-validation.md)를 따른다.

- 사용 기록의 프로젝트/기간은 작업 선택용이다. 마지막 계측 활동으로 고른 작업의 전체 기록을 보여 주며 기간 내 발생량으로 오해시키지 않는다. 시각 미확인/조회 실패·명시0/누락·업무 상태/수용 평가를 구분한다.
- 비교에는 필터를 적용하지 않고 기존 metric-v1의 사전 전체 배정·실패/미확인 분모를 유지한다. 누락·부분 계측과 실효 조건 미확인에서는 개선율을 만들어 내지 않는다. 모든 사람 원장의 버전과 마지막 현재성을 대조하며 전체 usage의 원자적 DB snapshot을 주장하지 않는다.
- 명시 로컬 export 직전 dataset과 study revision을 화면과 재대조한다. 변경/선택 취소·조회 실패를 성공으로 처리하지 않고 기존 가명7파일 allowlist와 새 폴더 writer를 재사용한다. 원문/조건/경로/원래 ID는 공개하지 않으며 외부 게시/실제 CLI는 추가하지 않는다.
- 현재는 읽기/원자료/빈 상태/명시 export UI다. 등록/배정·block 시작·수동 입력/import/평가 조작과 전체 fixture·native UI 실측은 남아 있다. configurationDigest=nil·actual gate·P7 회고600초·기존 미해결을 유지한다.

## WORKFLOW-103: block 공통 시간은 P7과 같은 원장에 기록하고 한 번만 합산한다

2026-12-07 [측정 계약 §5.8](../workflow-mvp-evaluation.md)·[검증 §58](../workflow-mvp-validation.md)을 따른다.

- 공통 시작에만 optional study/block 귀속을 저장하고 실제 사전 배정/시작과 대조한다. 단일 활성 타이머와 겹침/보정 검사를 P7과 공유하며 별도 원장이나 타이머를 복제하지 않는다. 중지·보정은 원래 귀속을 유지한다.
- 공통 구간은 P7 전용/초기 설정 합계에서 제외하고 block에 한 번 더한다. 기존 metric-v1의 사전 전체 배정 수로 동일 배분하며 실패/미확인 trial도 제외하지 않는다. 기한 후 정리 비용은 보존하고 수용 기한/업무 상태는 바꾸지 않는다.
- 원래 UTC/epoch와 보정 이력을 보존한다. 재시작/시계 불확실성·누락은 unknown, 기록된 값은 partial이며 전체 포착/정산/비교 가능성으로 승격하지 않는다. dataset은 한 원장과 모든 원래 source를 await 뒤 재대조한다.
- 새 공통 시작의 이벤트 key만 entry digest를 포함하여 귀속 필드 누락이 P7 시간으로 바뀌는 것을 차단한다. legacy nil/key/hash·SQL/schema·공개 숫자 allowlist를 유지한다. 이벤트와 자료를 함께 바꾸는 공격을 인증한다고 주장하지 않는다.
- 작업 상세에서 공통 시작/기록 분/보정을 제공하며 전체 성과·명시 export UI는 후속이다. metadata1MiB·global human ledger 변경의 정산 무효화 범위·전체 시간 coverage·actual/실효 조건은 미해결로 유지한다.

## WORKFLOW-102: 수동 관측·보완 선택·완료 회고를 원래 실행 근거에 연결한다

2026-12-07 [측정 계약 §5.7](../workflow-mvp-evaluation.md)·[검증 §57](../workflow-mvp-validation.md)을 따른다. 전체 P8 또는 actual 비교 완료를 뜻하지 않는다.

- 수동 제출을 기록한 Workspace가 종료/기한 관측 task를 소유한다. 화면 조회와 단일 runtime polling을 공유하고 닫을 때 취소/대기한다. 호출자 취소는 이미 소유한 자식의 관측 책임을 없애지 않는다. 재개방/수동 resume는 관측/제출 권한을 다시 만들지 않는다.
- 보완할 단계·기존 산출물 ID·입력은 사람이 지정한다. 원래 refinement 선택과 현재 의존 산출물을 대조해 reservation에 보존한다. 원래 입력을 사용한 무단 대체/자동 재시도/다음 단계 실행은 허용하지 않는다.
- 사람이 명시 호출한 완료 회고는 P7의 별도 원래 invocation/usage reader/600초 계약을 유지한다. 수동 사전 block 안에 전체 예약이 들어오지 않으면 제출 전에 거절한다. 새 deadline 형식·SQL/schema·legacy hash를 만들지 않는다.
- 수동 import에는 완료 회고도 빠짐없이 포함하고, 정산은 보관 gate와 같은 원래 전체 종료 proof를 대조한다. 누락 usage/변경 source는 미정산이며 accepted는 기존 고정 검증과 명시 사람 판정이다. 선언/요청/관측 수·hasMismatch=false를 전체 한도·실효 조건 증거로 승격하지 않는다.
- 보완 후 회고 source의 Set 직렬화 순서 변화로 생긴 해시 오류를 수정한다. 읽은 세 실행 ID 배열의 원래 순서/hash를 보존하고 변경된 집합만 정렬한다. JSON key/SQL/schema와 의미상 equality는 유지한다.
- 공개 패키지는 기존 숫자 allowlist뿐이다. 새 회고 원문·보완 지시·ID/모델/시각/hash를 공개하지 않는다. actual gate·사용자 checkout/비용/전송/외부/Git 경계를 유지한다.


## WORKFLOW-101: 수동 A의 선택·계측·숫자 가져오기와 정산을 분리한다

2026-12-07 [측정 계약 §5.6](../workflow-mvp-evaluation.md)·[검증 §56](../workflow-mvp-validation.md)을 따른다. 수동 호출/로컬 import 기반이며 전체 P8 또는 실제 비교 완료가 아니다.

- A의 호출 계획·순서·입력·의존 전달은 사람이 지정한다. 수동 배정을 자동 planner/scheduler에서 제외하고, 기존 runtime/collector·슬롯·소유·질문/승인·종료 경계를 재사용한다. optional dispatch 귀속은 원래 study/trial·manifest·선택 revision·block 기한을 고정한다. legacy nil/hash와 원래 기한/결과/정책은 보존한다.
- 재개방한 call ID는 일반 수동 제출로 실행하거나 제출 미확인 상태로 바꾸지 않는다. 예약·관측·재개·import는 후속 호출을 자동 실행하지 않는다. 상태/종료 확인과 업무 성공은 별개다.
- 로컬 canonical allowlist envelope만 수동 import로 받는다. 원래 전체 호출과 정확히 대조하고 누락/중복/외래·변조/임의 필드를 거절한다. source=manual 값은 수기로 보존하며 provider 수집 근거나 원래 사용량으로 승격하지 않는다. original source/usage가 바뀌면 재대조가 필요하다.
- import는 사전 배정·accepted·전체 시간/모델 동등성·종료 정산의 권한이 아니다. 수동 정산은 최신 원래 collector 대응과 기존 종료/검증 근거를 모두 요구한다. 공개 export는 P8-A 숫자 allowlist를 유지하고 새 로컬 식별자/모델/시각/digest·원문·수기 값은 추가하지 않는다.
- 수동 회고의 별도 지침과 계획/계획 검토/회고의 한도 선언을 따로 비교한다. 실효 effort·Codex 실효 모델·전체 한도 준수는 미확인이고 configurationDigest=nil이다. actual gate, 사용자 checkout/비용/전송/외부 서비스/Git 경계는 유지한다.

## WORKFLOW-100: 실효 모델·예약 기한·회고 지침의 근거 범위를 분리한다

2026-12-07 [P8-B6 검증](../workflow-mvp-validation.md) §55·[측정 계약](../workflow-mvp-evaluation.md) §5.5를 따른다. 조건 비교 계약 보강이며 actual 실효 설정/전체 한도 또는 전체 P8 완료가 아니다.

- optional `executionBounds`는 계획/계획 검토와 별도 회고의 선언된 호출 한도이고, `retrospectiveInstructions`는 회고 전용 version/digest다. 대응 조건에서 동일해야 하며 프로젝트 지침과 서로 대체하지 않는다. 현재 회고 지침을 읽는 API는 기존 prompt/ContextManifest 내용을 바꾸지 않는다.
- optional `configurationEvidence.callBounds`는 원래 예약 시각/기한이다. 새 계획 binding의 reservation, 기존 실행 dispatch, 별도 회고 call과 재대조한다. 원래 정책·실행 동작/기한/횟수를 변경하지 않는다. 예약 일치와 실제 전체 한도 준수는 별개다. 이전 nil과 구형 planning binding의 encoding/hash는 보존하고 소급 채우지 않는다.
- Claude 합성 final의 기존 effectiveModel을 원래 response/usage source digest와 대조한다. 없는 응답·값/응답 교체는 읽기 실패로 남긴다. 외래/충돌 응답의 모델은 audit에서 미확인이고, 숫자 usage의 오류만으로 유효한 모델 불일치를 숨기지 않는다. 실패 응답의 비용/모델과 업무 성공은 분리한다.
- `effectiveEffortUnobserved`와 `executionLimitsUnverified`를 명시한다. 요청값·Codex reportedModel·버전·단일 호출 예약/정책 일치만으로 실효 effort, 전체 준비→정리 budget·RPC/승인·동시 수·재시도 준수를 증명하지 않는다. `hasMismatch=false`로 완전성/비교 가능성을 허용하지 않으며 configurationDigest는 nil이다.
- 원래 업무 상태/control·종료 정산/평가·ContextManifest·SQL/schema·Package/CI·provider 요청 형식·공개 숫자 allowlist는 유지한다. 새 선언/근거·모델·예약 시각/원문/hash는 공개 export에 넣지 않는다. actual gate는 닫혀 있고 합성 수동 A/타이머/UI/전체 fixture를 다음으로 진행한다.

## WORKFLOW-099: CLI 버전은 별도 소유 호출의 완료 근거로 고정한다

2026-12-07 [P8-B5 검증](../workflow-mvp-validation.md) §54를 따른다. 독립 합성 버전 관측이며 실효 설정·전체 P8 완료가 아니다.

- `WorkflowCLIVersionProbe`는 명시 `--version`·빈 stdin만 실행한다. 별도 lease·원래 InProcessRuntimeHost journal·WorkflowTrackedExecution의 자식 저장/GO/종료를 재사용하며 읽기 전용 sandbox를 유지한다. consumed ID 재실행과 미확인 이전 probe를 새 ID로 우회하는 실행을 차단한다. 조회/재개방은 복원 PID 제어·자동 재시도를 하지 않는다.
- 버전 성공은 exit0·bounded 단일 banner·빈 stderr와 원래 binding/command/receipt/전체 이벤트·정상 응답·자식 종료를 모두 요구한다. `terminationConfirmed`와 유효 버전 근거는 별개다. 타임아웃 뒤 자식 종료가 확인돼도 버전 성공으로 바꾸지 않는다. 원래 binding 없는 디렉터리는 성공/미접수로 추정하지 않는다.
- optional `WorkflowRegistration.cliVersionEvidence`와 `WorkflowConfigurationEvidence.cliVersionEvidence`가 원래 probe를 참조한다. 등록/조회는 원래 실행 파일 hash·프로젝트/provider·journal/응답/자식 근거를 재대조한다. 복사된 구현 실행 파일도 같은 hash를 요구한다. 사전 study 선언을 관측으로 복사하지 않으며 legacy nil encoding/hash를 유지한다.
- audit는 버전 미관측과 불일치를 구분한다. 이는 실행 파일 byte 기준 합성 banner 관측이며 설치 CLI/동적 의존성·모델/effort의 실효성이나 정책 전체 준수의 증명이 아니다. `configurationDigest=nil`·Codex reportedModel의 비실효 경계를 유지한다.
- 버전/근거 경로/hash·응답은 공개 숫자 allowlist에 추가하지 않는다. 원래 업무 상태/control·기한/시도·ContextManifest·SQL/schema·Package/CI·provider 요청 형식은 유지한다. 실제 provider 활성화·비용·원문 전송은 계속 별도 경계다.

## WORKFLOW-098: 모델·effort의 선택·전달·실효 관측을 분리한다

2026-12-07 [P8-B4 검증](../workflow-mvp-validation.md) §53을 따른다. 요청 연결을 검증하며 실효 조건 증명이나 전체 P8 완료가 아니다.

- optional `WorkflowModelRequest`는 study 선언과 별도로 원래 등록에 고정한 adapter 입력이다. Codex thread model/config effort·turn model/effort와 Claude model/effort 인자로 전달하며, 알 수 없는 구문을 기본값으로 바꾸지 않는다. legacy nil의 요청/encoding/hash를 유지한다. 실제 CLI/모델 지원 조합은 합성 계약에서 확정하지 않는다.
- usage에는 전체 turn frame 또는 prompt 쓰기를 마친 뒤에만 요청을 관측한다. 전송 전 실패는 nil, 전달 뒤 제공자 거절은 요청 근거를 남긴다. 전달은 수락/실효 모델/effort의 증명이 아니다. 승인 writer에는 동기 observer만 추가하며 추가 I/O/await는 없다.
- 모든 원래 runtime reader가 요청 관측과 원래 registration/runtime을 대조한다. 새 선택으로 재개방해도 과거 호출을 바꾸거나 자동 재실행하지 않는다. Workspace의 구현용 디렉터리 등록에도 원래 설정을 전달한다. 원래 업무 상태/control·결과·기한/시도·ContextManifest·SQL/schema는 유지한다.
- 로컬 audit는 요청 모델/effort의 누락·불일치를 구분한다. Codex reportedModel은 effectiveModel이 아니며 CLI 버전/실효 effort·전체 한도·cache/회고 지침 동일성도 미확정이다. `hasMismatch=false`로 비교를 허용하거나 configurationDigest를 채우지 않는다.
- 모델 요청·조건 근거·모델명/원래 hash는 공개 숫자 allowlist에 추가하지 않는다. actual gate는 닫혀 있으며 독립 CLI 버전과 나머지 P8·수동 A/공통 시간/UI/전체 fixture는 후속이다.

## WORKFLOW-097: 원래 호출 조건을 보존하고 불일치와 미확인을 분리한다

2026-12-07 [P8-B3 검증](../workflow-mvp-validation.md) §52를 따른다. 완전한 실효 조건 대조나 P8 완료가 아니다.

- `WorkflowUsageRecord.configurationEvidence`는 새 호출의 원래 등록 실행 파일 hash와 전달 ContextManifest/지침 hash·version·검토 지점을 저장한다. 선언의 model/effort/CLI를 복사하지 않는다. 기존 nil은 encoding에서 생략되어 과거 usage/settlement hash를 보존하며, 기존 자료를 읽을 때 근거를 소급 생성하지 않는다.
- 계획/실행/회고 reader는 저장 근거를 원래 binding/context와 재대조한다. envelope hash를 다시 계산해도 외래 조건은 허용하지 않는다. 업무 상태/control·결과·기한/시도·원래 ContextManifest·SQL/schema와 실제 provider 요청 형식은 그대로다.
- `measurementConfigurationAudits`는 모든 원래 호출과 누락/읽기 실패·역할/두 검토 지점 부재를 남기는 로컬 진단이다. 저장 정책·관측 실행 파일/지침·Claude 합성 최종 모델의 불일치를 표시한다. binding 조건이 없는 legacy 호출도 이미 보고된 모델 불일치를 잃지 않는다. 조회 중 다른 trial의 workflow 또는 study가 바뀌면 충돌, 취소면 취소로 끝낸다.
- Codex reportedModel은 effectiveModel이 아니다. 요청 model/effort·CLI 버전은 현재 adapter에서 고정/수집하지 않으며 실행 한도 준수 전체와 cache도 이 진단의 증명 범위가 아니다. 회고는 프로젝트 지침 대신 별도 고정 계약을 전달하므로 프로젝트 지침과의 비교를 미확인으로 둔다. `hasMismatch == false`로 동일성을 확정하거나 공개 configurationDigest를 만들지 않는다.
- 조건 근거·모델명·지침/실행 hash는 로컬 자료다. 공개 JSON/CSV/Markdown의 기존 allowlist는 바꾸지 않으며 study 선언/원문/경로/응답/수동 이유/회고/보관/개선/평가·검증 본문도 계속 제외한다. 수동 A·공통 시간·성과 UI·전체 fixture·actual 파일럿은 후속이다.

## WORKFLOW-096: 사전 조건 선언과 실효 증거를 구분하고 별도 보관 종료를 정산에 반영한다

2026-12-07 [P8-B2 검증](../workflow-mvp-validation.md) §51을 따른다. P8 완료나 실제 성과 증명이 아니다.

- `WorkflowStudyConfiguration`은 역할별 provider/requested model/effort/CLI version·실행 파일 hash, 지침 version/hash, 계획/후보 검토, 기존 WorkflowPolicy, cache 상태 선언을 사전 assignment에 고정한다. 전체 study의 모델·정책·검토 조건은 같아야 하며 지침은 프로젝트별이다. 기존 nil은 과거 미확정으로 보존한다. 구조화 선언과 현재 원래 policy/이미 고정된 planning 지침의 대조만 수행한다.
- adapter/collector의 실효 model/effort/CLI·호출별 지침/검토/한도 대조는 미구현이다. Codex reportedModel은 실효 모델 증거가 아니며 선언 digest로 공개 `configurationDigest`를 채우지 않는다. cache 선언도 제공자 cache를 통제했다는 증명이 아니다. 공개 allowlist는 이 로컬 조건을 내보내지 않는다.
- P6/P7의 delivery 완료·보관은 원래 execution 상태를 바꾸지 않는다. 정산은 기존 terminal 상태 또는 검증된 원래 보관 record를 받는다. 보관 경로는 같은 workflow·완료 merge/E2E와 보관 당시/현재 전체 종료 digest의 일치, 전체 원래 호출/usage·외부 호출 선언을 모두 요구한다. 보관 자체로 usage를 완전하다고 하지 않으며 accepted는 별도 사람 평가/검증 gate다.
- 정산 source에 optional 보관 record를 포함한다. 변경된 source/usage/종료 근거는 미정산 또는 조회 오류로 남긴다. 기존 nil source/manifest encoding을 유지하며 SQL/schema·업무 상태/control·결과/기한/시도/ContextManifest는 변경하지 않는다.
- 실제 Workspace의 합성 프로세스/원래 collector5호출·전체 종료6종·재개방·늦은 usage와 저장 장애를 시험한다. 작은 회고 근거를 쓴 fixture이며 전체 collector 대형 회고/실제 모델/생산성·native UI·부모 SIGKILL로 확대하지 않는다. 1MiB metadata·전체 human ledger 변경 무효화·평가 수정 UX 제약은 남아 있다.

## WORKFLOW-095: 영속 study의 사전 조건·평가·정산은 별도 gate다

2026-12-07 [P8-B1 검증](../workflow-mvp-validation.md) §50을 따른다. 전체 P8 완료나 실제 성과 증명이 아니다.

- protocol 본문/version·app version·seed·대응 block/동일 시간 예산·균등 배분·base·요구/평가표·고정 evaluator command/file digest를 immutable manifest로 저장한다. draft·호출/사람 기록 부재를 대조하고 등록 뒤 manifest 교체·중복 workflow 배정을 거절한다. 시작은 block 전체에 같은 시각을 기록하며 scheduler를 호출하지 않는다. SQL/schema는 그대로다.
- metadata payload와 각 prefix hash 이벤트를 같은 트랜잭션에 저장한다. 요청 ID/revision으로 중복·경합을 처리하고 저장 미확인 뒤에는 원래 기록을 재조회한다. history 손상을 빈 자료로 바꾸지 않는다. 원래 workflow/control·결과·기한·시도·manifest를 수정하지 않는다.
- 사람의 요구별 판정/수용과 한 후보를 한 번 고정한다. 원래 후보의 base/commit/tree와 등록 검증의 command digest·고정 파일·원래 runner 기록/종료/시각을 대조한다. 사람 수용과 모든 검증이 기한 내 충족해야 accepted다. 평가 기록의 늦은 저장과 검증의 늦은 종료를 구분한다. 이는 개발자 본인 평가이며 독립/블라인드 평가라고 하지 않는다.
- 정산은 원래 계획/실행/회고 호출 전체와 provider 숫자 usage·슬롯/모든 관련 자식 종료·외부 호출 부재의 사람 선언을 대조한다. untracked/unknown·빈 원래 호출 ledger를 완전0으로 만들지 않는다. 늦은 비용/사람 기록/종료 근거 변경은 정산을 무효화하며 조회 전체의 source를 마지막에 재대조한다.
- 공개 projection은 저장된 study와 현재 원래 관측값에서만 만든다. `WorkflowMeasurementStudy.dataset`은 내부 함수이며 decoded 임의 record를 store에 넣는 public API는 없다. 공개 숫자 package는 여전히 내부 일관성 검증만 제공한다. protocol·평가표·후보/검증 원문·사용자 선언은 공개 export에 없다.
- 모델/effort/CLI·지침/검토/제한의 구조화/실효 근거 대조는 후속이다. config digest nil과 사람 시간 partial/unknown을 유지한다. full human coverage나 합성 수치의 생산성 향상을 주장하지 않는다. 전체 사람 ledger의 변경은 보수적으로 저장 정산을 무효화한다.
- 정산 성공 검증은 합성 종료 oracle 단위 시험이다. 실제 Workspace 전체 종료 정산과 평가·정산 저장 fault/부모 SIGKILL, 수동 A/import·공통 타이머·성과 UI·두 프로젝트 전체 통합은 남아 있다. metadata 1MiB 제한을 넘기면 저장 전에 거절하며 대형 기록 분할은 후속이다.

## WORKFLOW-094: 비교 계산·공개 패키지는 숫자 projection이며 평가·사전 등록 권한이 아니다

2026-12-07 [P8-A 검증](../workflow-mvp-validation.md) §49를 따른다. 계산/export 기반이며 전체 P8·실제 성과 검증 완료가 아니다.

- metric v1 dataset은 배정/block·관측·expected provider를 구분한다. 관측 없는 배정도 unknown으로 K2 분모에 남긴다. K1은 전용 시간과 block 공통 시간을 한 번만 더하고 trial에는 균등 배분한다. 원래 합계/건수에서 계산하며 누락·미정산/0 accepted를 개선율로 만들지 않는다.
- known call coverage·호출 전 거절·불완전 trial ledger를 분리한다. 수기 usage는 관측 합계에만 포함하며 기존 `WorkflowMeasurement.aggregate`도 manual+complete를 provider 완전 사용량으로 인정하지 않는다. 모델/CLI/usage 의미의 configuration이 같고 양쪽 완전 usage일 때만 K3 감소율을 낸다. 전체 누락 provider도 남긴다.
- `WorkflowMeasurementProjection`은 검증된 합성 usage/사람 ledger를 읽고 계획/실행/실패/회고의 중복·귀속·보고값을 대조한다. 누적 sample을 다시 합하지 않는다. accepted·전체 ledger/시간·정산·모델 조건은 후속 등록/평가 gate가 확인해야 한다. 기존 workflow/control·결과·기한·ContextManifest·SQL/schema를 바꾸지 않는다.
- exporter는 모든 공개 필드를 명시 allowlist로 재구성한다. study/trial/block/pair/configuration은 패키지별 새 가명이다. 원래 ID/hash·원문·경로·계정·답변·수동 이유·오류·회고/초안·보관 proof/receipt·개선 이력/본문을 제외하고 CSV formula 시작/whitespace/BOM을 방어한다.
- `study.json`과 동일 metric version에서 CSV/coverage/Markdown을 재계산한다. verify는 고정 파일 집합·바이트 한도·hash·canonical allowlist·재계산을 대조해 hash를 다시 만든 변조 요약/비공개 추가 필드도 거절한다. 실제 관측·독립 평가·완전 익명성을 보증하지 않는다.
- 로컬 저장은 새 private 디렉터리/파일만 생성하고 manifest를 마지막에 기록한다. 기존 경로/심볼릭 링크 덮어쓰기를 거절한다. 저장 실패 시 불완전한 새 디렉터리가 남을 수 있으며 성공으로 처리하지 않는다. 자동 게시/원본 삭제는 없다.
- 사전 study/배정·고정 평가표·수동 A collector/import·block 공통 타이머·성과/명시 export UI는 후속이다. 숫자 입력의 사전 배분 bool 검사나 synthetic fixture를 실제 사전 등록/생산성 증거로 부르지 않는다.

## WORKFLOW-093: 개선 적용은 프로젝트 추가 절차 버전을 새 작업에 고정한다

2026-12-07 [P7-F 검증](../workflow-mvp-validation.md) §48을 따른다. 사람 작성 추가 절차의 diff·판단/미래 적용 범위이며 P7 전체/P8 완료가 아니다.

- 개선안은 원래 프로젝트/작업·회고 ID/digest·선택 근거 ID/digest와 본문/이유를 보존한다. 별도 immutable 명령/판단 시각·요청 ID를 기존 metadata와 이벤트 트랜잭션에 저장한다. 프로젝트 revision CAS·중복 방지·손상 검사를 적용하며 SQL/schema와 원래 workflow/control·기한/결과·manifest를 바꾸지 않는다.
- 적용은 추가 절차의 새 버전이며 보류/제외는 지침을 바꾸지 않는다. 적용/제외된 제안은 같은 이력에서 다시 바꾸지 않는다. 기본 지침을 교체하지 않는 누적 방식이며 자동 제안과 적용문 수정/철회는 후속이다. 문구가 모델 권한/경로/검증 gate를 바꾸지 않는다.
- 새 일반 작업·실패 후속·만료 초안 생성 시 `WorkflowPlanningScope.improvementVersion`을 고정한다. nil은 기존 등록 지침이며 새 버전이 생겨도 소급 적용하지 않는다. 계획/실행 bridge/재개방은 저장된 버전의 같은 추가 절차 prefix와 원래 등록 config·경로·검증·필수 지침을 대조한다.
- UI는 diff 확인 후 명시 적용하며 등록 부재는 이력 조회만 한다. 외래/취소·역행 조회/저장 미확인은 성공으로 표시하지 않는다. 원래 요청 조회 후 저장 확인 시 폼을 비워 중복 입력을 방지한다. 조회/재개방은 모델·적용 쓰기를 재실행하지 않는다.
- 제안/이유 각4KiB와 기존 전체32KiB context 제한을 유지한다. 의미적 타당성/추가 절차 간 모순은 자동 검증하지 않는다. 개선 이력/본문/이유/근거·회고/초안/보관 proof/receipt는 공개 export에서 제외한다.
- 최종64개 집중 회귀 통과와 별개로151개 결합에서 기존 후속 검토 대기1실패/단독1통과를 남긴다. 원인 확정·해결/전체 suite·native·신규 저장 SIGKILL·actual gate로 확대하지 않는다.


## WORKFLOW-092: 자동 보관은 저장된 회고의 후속이며 회고 성공·보관 오류를 분리한다

2026-12-07 [P7-E 검증](../workflow-mvp-validation.md) §47을 따른다. P7-D의 종료/현재성/저장 gate를 그대로 재사용하며 개선/미래 지침·P8 완료는 아니다.

- Workspace의 회고 생성과 원래 호출 확인에서 완료 회고를 얻은 뒤 자동 보관을 시도한다. planningBusy 경계를 유지하고 완료 결과·원래 종료 proof를 다시 대조한 같은 저장 경로를 사용한다. 자동 요청 ID는 원래 회고 call ID이며 중복은 기존 receipt로 수렴한다.
- 보관 예외는 원래 회고 반환/저장 결과를 실패로 바꾸지 않는다. 별도 Workspace issue로 안내하며 제공자 재호출이나 원래 workflow/control/결과/기한/횟수·ContextManifest 수정은 없다. 저장 격리 오류는 재개방 후 receipt를 확인한다. 자동 보관 실패 안내는 세션 내 관측값이며 영속 실패 이력으로 주장하지 않는다.
- 읽기 전용 목록/회고 load와 재개방은 자동 보관/모델 재실행을 하지 않는다. 회고 완료 후 앱이 중단됐거나 보관이 미확인일 때는 원래 call/receipt를 조회하고 기존 명시 보관으로 재확인한다. 원래 완료 호출의 명시 refresh는 같은 gate로 재시도할 수 있다.
- 초안 모델이 보관 모델을 소유하고 실제 SwiftUI 뷰가 이를 관측한다. 생성/조회/종료 확인 후 receipt를 다시 읽으며, 이전 조회와 겹친 갱신 요청은 버리지 않고 한 번 더 읽는다. 보관 조회 오류와 회고 생성 오류는 서로 다른 모델에 남긴다.
- SQL/schema·공개 메서드의 반환형·원문/worktree 삭제 정책은 바꾸지 않는다. 등록 Workspace의 내부 open 경로에 기존 저장 fault 주입을 전달해 실제 합성 보관의3개 저장 경계만 시험한다. 기본 동작은 no-op이다.
- 기존32KiB 입력 한도와 전체 collector의 큰 완료 근거 제약은 유지한다. 문구 정적 렌더는 확인했으나 기본 macOS 버튼이 placeholder이므로 native 외형·클릭/키보드 검증은 아니다. 보관 proof/receipt·회고/초안은 공개 export에서 제외한다.


## WORKFLOW-091: 보관은 종료 근거를 대조한 별도 이력이며 원래 구현 결과를 덮어쓰지 않는다

2026-12-07 [P7-D 검증](../workflow-mvp-validation.md) §46을 따른다. 명시 보관 범위이며 자동 보관/개선·P8 완료가 아니다.

- `WorkflowArchivePreview`는 workflow/revision·근거/회고 호출 ID와 digest·수집 source digest·반영 intent/journal·E2E·종료 proof를 고정한다. 같은 결과/반영/E2E를 담은 근거의 완료 회고가 필요하다. 오래된 근거/부분 반영/실패 E2E·미확인 자식은 거절한다. usage final이나 회고 citation 성공을 종료 증명으로 쓰지 않는다.
- 계획 provider·모든 원래 command·선택/과거 validation·반영 intent 이력·현재/교체된 E2E·모든 회고 호출을 대조한다. 미접수는 원래 binding/journal 근거가 있을 때만 인정하고 파일 부재로 해제하지 않는다. 기존의 정확한 사람 종료 확인은 원래 기록에 묶인 경우에만 사용한다.
- `WorkflowArchiveRecord`와 전용 이벤트를 기존 metadata 트랜잭션으로 저장한다. SQL/schema·workflow/state/control/시도/기한/결과·ContextManifest는 수정하지 않는다. 저장 직전 source CAS·다시 읽은 proof를 검사하고 같은 작업 보관은 한 기록으로 수렴한다. 오류 후에는 재개방/원래 저장 조회로 확인한다.
- 보관된 작업은 활성 목록·새 예약/회고 호출·기한 관측·재개방 일시정지 복원에서 제외한다. 원래 상세/회고/usage 조회와 사람 측정 이력은 유지한다. 원문·worktree를 삭제하지 않는다. UI는 외래 작업/요청·중복·취소 응답으로 저장 성공을 표시하지 않는다.
- 이번에는 조건 확인/명시 보관 버튼을 연결했다. 설계의 자동 보관은 저장된 회고 성공과 보관 오류를 분리하고 UI 갱신까지 붙이는 후속이다. 전체 회고 collector가32KiB를 넘는 경우 생성/보관 경로는 여전히 제한된다. 작은 시험 전용 결과 근거의 통과를 전체 대형 작업 성공으로 확대하지 않는다.
- 보관 receipt/proof에는 로컬 경로·결과·수동 이유가 포함될 수 있다. 공개 export 대상이 아니며 후속 allowlist serializer에서 제외한다.


## WORKFLOW-090: 회고 초안은 별도 호출 이력·인용 대조이며 원래 작업의 재실행·완료 권한이 아니다

2026-12-07 [P7-C 검증](../workflow-mvp-validation.md) §45를 따른다. P7 보관/개선·P8의 완료가 아니다.

- `WorkflowRetrospectiveDraftRequest`는 불변 근거 record ID/digest와 요청 ID·실패한 이전 호출을 고정한다. `WorkflowRetrospectiveCall`은 원래 aggregate 밖의600초 호출이며, 시작/해결 이벤트와 기존 metadata 트랜잭션에 저장한다. SQL/schema와 원래 workflow/control·기한·시도·결과를 변경하지 않는다.
- 별도 합성 Codex 등록만 허용한다. 기존 읽기 전용 어댑터/OS sandbox/usage collector를 사용하고 계획/구현·검토 실행 등록을 회고에 재사용하지 않는다. 원래 ContextManifest를 다시 쓰지 않으며 별도 회고 입력 manifest에 저장된 근거 전체를 고정한다.32KiB 입력 한도 초과는 예약 전에 실패하고 자르지 않는다. 대형 근거 분할은 후속이다.
- 관찰은 근거 ID/hash와 body의 정확한 인용 구절을 대조한다. 가설은 관찰 ID에 연결하고 UI에서 미확정으로 표시한다. 출처/구절 일치는 해석의 의미적 정확성이나 인과의 검증이 아니다. provider 초안으로 완료·보관·개선 적용을 승인하지 않는다.
- 예약된 ID는 오류·재개방 뒤에도 자동 재제출하지 않는다. 원래 runtime journal/receipt/자식 identity/종료·응답을 대조해 완료/실패/미접수를 확정하며, 응답 저장 직전 예외도 원래 응답에서 복구한다. 부재·살아 있음·unknown은 새 호출을 차단한다. 부모 SIGKILL와 수동 미확인 해제는 이번 구현/시험이 아니다.
- 실패/재시도를 포함한 모든 회고 호출의 원래 usage를 동일 workflow에 귀속한다. workflow/호출/record digest·runtime identity를 대조하며 누락을0으로 채우지 않는다. `isFinal`은 사용량 집계 조건이고 전체 자식 종료나 보관 허가가 아니다. 미해결 회고와 새 계획/실행 제출의 겹침은 차단한다.
- 실제 회고 화면에서 생성·실패 재시도·호출 재조회·원래 종료/응답 확인·관찰/가설·인용 근거 열기를 제공한다. 불확실한 쓰기는 다시 조회로 원래 요청만 확인한다. 외래 응답/변경된 이전 기록은 수용하지 않는다. 초안/본문/오류/경로는 로컬 개인 자료이며 공개 export 대상이 아니다.


## WORKFLOW-089: 회고 근거는 불변 역사 표본이며 완료·보관·원인 분석과 분리

2026-12-07 [P7-B 검증](../workflow-mvp-validation.md) §44를 따른다. 근거 수집·목록/상세 범위이며 P7 생성/보관/개선·P8의 완료가 아니다.

- `WorkflowRetrospectiveRecord`는 수집 요청 ID·원래 workflow revision·project·state·시각·source digest와 근거별 ID/출처/hash/body·조회 오류를 보존한다. 관찰만 담으며 원인 가설이나 provider 초안으로 간주하지 않는다. 원래 ContextManifest는 읽고 사본을 보존하며 다시 작성하지 않는다.
- 기존 metadata의 회고 기록과 전용 이벤트를 같은 잠금/트랜잭션에 저장한다. SQL/schema는 변경하지 않는다. 저장 직전 workflow/commands/requests/events/human revision을 CAS로 대조하고 같은 요청은 같은 기록으로 수렴한다. 저장 결과가 미확인이면 새 쓰기를 막고 읽기만으로 원래 요청·작업·프로젝트·목표·상태를 대조한다.
- 수집은 합성 작업만 허용한다. 진행 중/실패/취소/미확인 자료를 역사적으로 남길 수 있으나 전체 종료·결과 성공·보관 가능성을 자동 판정하지 않는다. `usage.isFinal` 또는 저장 성공만으로 보관하지 않는다. 보관은 후속의 독립된 종료 근거 gate다.
- 계획/검토·현재/과거 실행 시도의 usage 원기록/coverage를 보존하고 누락을0으로 만들지 않는다. 회고 자체의 Codex 호출과 usage는 아직 없으며 후속에서 동일 작업에 귀속해야 한다. 다른 작업의 사람 기록 본문은 복사하지 않는다.
- 본문/수동 이유/경로/오류는 로컬 근거이며 공개 export가 아니다. 회고 저장은 기존1MiB payload 및 근거512KiB 제한을 유지하며 한도를 넘으면 실패하고 자르지 않는다. 대형 근거 분할 저장은 후속 필요성 검토 대상이다.
- 실제 목록·상세·필터·근거 열기와 원래 작업 복귀를 제공한다. 생성·개선·보관은 미제공 상태를 명시한다. 원문/worktree나 실패 결과를 삭제/성공 전환하지 않는다. native/부모 SIGKILL·actual gate·실제 생산성 검증은 별도다.


## WORKFLOW-088: 사람 측정은 별도 명령 이력·단일 타이머·미확인 시간으로 보존

2026-12-07 [P7-A 결과](../workflow-mvp-validation.md) §43을 따른다. P7 회고/보관·지침 개선과 P8 전체의 완료가 아니다.

- `WorkflowHumanLedger`의 원기록/명령 ID/측정 revision·epoch/단조 시각·설문 nil과 보정 이력을 보존한다. 기존 metadata와 이벤트를 같은 store 잠금/트랜잭션으로 저장하며 SQL/schema·원래 workflow와 실행 명령은 변경하지 않는다.
- 저장소 전체에서 하나의 타이머만 허용한다. 작업과 초기 설정/학습을 나누고 다른 작업·종류와 겹치는 보정/미래 범위·빈 이유를 거절한다. 재개방 epoch 단절·벽시계와 단조 시간의 불일치는 미확인으로 남겨 명시 중지/보정 뒤 새 타이머를 시작한다. 앱 포커스나 종료 시각으로 사람 시간을 자동 확정하지 않는다.
- 선택 만족도/부담은 1~5 또는 nil, 재사용은 예/아니오/판단 보류 또는 nil이다. 미응답이 정상 실행 종료를 막지 않는다. 응답 변경도 이력이며 명시 0분 보정과 시간 누락을 구분한다.
- 화면은 시작/중지·원구간/보정·선택 설문·미확인 저장의 읽기 전용 확인을 제공한다. 기록된 구간 합계는 전체 시간 포착의 완전성이나 검증 완료 판정이 아니다. 실제 실행 결과나 K1/K3로 자동 전환하지 않는다. P8 block 수준 공통 시간·배분/수동 A는 별도 후속이다.
- 저장 장애는 기존 writer 격리 정책을 따른다. 재개방 후 같은 요청 ID로 중복 없이 관측하며 기록·이벤트 불일치/손상을 빈 측정으로 바꾸지 않는다. 부모 SIGKILL/native/전체 suite와 실제 생산성은 이번 합성 테스트의 증명이 아니다.

## WORKFLOW-087: 만료 작업의 새 구현은 출처 연결 초안·현재 scope·별도 계획 승인으로 분리

2026-12-07 [P6-K 결과](../workflow-mvp-validation.md) §42를 따른다. 반영 intent 없는 만료 작업의 새 구현 흐름이며 P7/P8·전체 P6 완료를 뜻하지 않는다.

- `WorkflowRestartOrigin`은 원래 작업/계획·revision·전체/현재 검토 기한·시도/산출물/검토 결과 ID·예약 수·정규화한 source digest·실행 근거 digest·새 scope digest를 보존한다. optional 확장이며 SQL/schema·Package/CI는 변경하지 않는다. source digest는 집합만 정렬하고 ordered history는 그대로 둔다.
- 명시 조회 및 저장 직전에 제공자/검증 종료와 원래 선택·완료/결정·Git 근거/현재 scope를 재대조한다. 원래 작업당 한 초안과 생성 이벤트를 기존 store 잠금/트랜잭션으로 저장하며 저장 결과 미확인·재개방/중복은 같은 ID로 수렴한다.
- 새 목표와 출처는 기존 계획 입력으로 전달하며 별도 계획·검토·명시 승인이 필요하다. 원래 aggregate/control/기한/결과·횟수를 되돌리지 않고 이전 산출물을 새 구현 입력으로 자동 사용하지 않는다. 일반 실행의 기한·현재성/검토 gate를 유지한다.
- 현재 HEAD가 달라진 만료 작업은 역사 조회용으로만 복원한다. 기존 실행/반영 메서드는 원래 base를 계속 검사하고 새 초안만 현재 scope를 갖는다. 코드 산출물과 검토 결정 참조는 각각의 원래 저장 형식으로 확인한다.
- UI는 원래 근거/전체·검토 기한·예약/시도/새 scope와 새 목표/확인, 저장/갱신 오류·기존 초안 열기·원래 작업 복귀를 제공한다. 초안 저장은 모델·구현·반영/E2E를 자동 실행하지 않는다.
- P7 회고/보관·지침/사람 측정과 P8 성과/export를 이어간다. 부모 SIGKILL·native·전체/actual gate와 §42의 기존 결합 실패 및 이전 실패를 통과로 확대 해석하지 않는다.

## WORKFLOW-086: 기한 경과·승인 후보의 최초 반영을 별도 단일 실행으로 연결

2026-12-07 [P6-J 결과](../workflow-mvp-validation.md) §41을 따른다. 원래 merge intent 없이 만료된 작업 중 **현재 후보 검토가 이미 승인된 경우**만 포함한다.

- `WorkflowInitialDeliveryApproval`에 원래 dispatch/candidate/target/decision·workflow digest·전체/검토 기한과 새 실행 ID·이유·최대1시간 기한을 고정한다. 소유 Git 잠금 안에서 별도 승인 파일→journal→최초 intent를 저장하며 `initialApproval`은 optional이다. 기존 continuation/history 계약과 SQL/schema는 유지한다.
- 명시 근거 조회·체크박스/이유/기한·확인 대화상자 뒤 실제 합성 반영을 실행한다. GO 직전/자식 수집 중 새 승인·기한·근거를 대조하고, 재개방 후 E2E에는 별도 continuation 승인이 필요하다. 미승인/변경 요청·손상·오래된 후보·외부 변경·중복은 거절한다.
- 원래 aggregate/control·기한·결과·예약/시도 횟수와 일반 API의 현재성/기한/검토 gate를 유지한다. 새 최초 반영은 추가 구현·보완·E2E 일괄 승인이 아니며 원래 실패를 성공으로 바꾸지 않는다.
- 미완료/미승인 작업의 새 구현 초안·출처/중복 방지·새 계획 흐름은 다음 단위다. 이어 P7 회고/보관·지침/사람 측정, P8 성과/export를 진행한다. 전체 P6·새 승인 저장/연결의 부모 SIGKILL·native·actual gate 완료로 확대하지 않는다.

## WORKFLOW-085: 원래 기한을 보존하고 반영 후속 작업 하나에 별도 실행 승인

2026-12-07 [P6-I 결과](../workflow-mvp-validation.md) §40을 따른다. 원래 반영 intent가 있는 작업만 다루며 P6 전체·P7/P8 완료를 뜻하지 않는다.

- 원래 workflow·intent/journal digest, 원래 전체/검토 기한, 작업 종류, 새 execution ID, 승인 이유와 최대1시간 기한을 별도 불변 continuation 파일로 보존한다. 미반영 취소 후 새 반영, 부분 반영 파일 갱신, 미실행/종료 확인 E2E 중 하나만 승인한다. 다음 작업으로 권한을 넘기지 않는다.
- Workspace/화면에서 후보 diff·검토·대상·기한을 재조회한 뒤 체크박스·이유·확인 대화상자로 승인한다. 소유 잠금/lease에서 현재성을 재대조하고 GO 직전/자식 수집 중·E2E 결과 저장 전에 새 기한을 검사한다. 외래 ID·오래된 근거·기록 손상·미확인 자식·중복은 거절한다.
- 기존 경로의 기한/control gate는 유지한다. 구조적 현재성 대조만 내부 helper로 공유하며 별도 실행 승인 없이 사용할 수 없다. 원래 aggregate/control·기한·결과·예약/시도 횟수와 SQL/schema는 그대로다. 새 실행의 성공은 원래 실패 이력을 성공으로 바꾸지 않는다.
- 기존 intent/history·journal을 보존하고 새 intent 또는 파일 갱신 명령에 optional continuation을 연결한다. 만료한 승인도 역사 조회에서는 보존한다. 실제 사용자 흐름과 등록 Workspace 재개방을 합성 검증하며 부모 SIGKILL/native UI·전체/actual gate는 별도로 남긴다.
- 반영 intent 전 기한 경과 복구와 P7 회고/보관·지침/사람 측정, P8 성과/export는 후속이다. 그 후속도 현재 근거를 대조하고 원래 기한/control을 되돌리지 않는다.

## WORKFLOW-084: 미확인 자식 종료의 사람 확인과 새로운 E2E 승인을 분리

2026-12-07 [P6-H 결과](../workflow-mvp-validation.md) §39를 따른다. 기한 경과 계속 진행·P6 전체·P7/P8 완료를 뜻하지 않는다.

- 원래 반영 명령/E2E intent·journal을 수정하지 않고 별도 종료 확인에 exact digest·프로세스 identity·사람 확인/시각을 저장한다. 살아 있는 자식/그룹, 기록 누락/손상·바뀐 digest·외래 ID는 차단한다. 확인은 성공 판정이나 새 실행 승인이 아니다.
- Workspace/화면에서 확인 후 실제 반영 상태를 재조회한다. 정확한 미반영은 취소/새 승인으로, 브랜치만 반영은 원래 파일 대조 후 별도 갱신 승인으로 연결한다. 외부 변경을 덮어쓰지 않고 원래 명령/확인 이력을 보존한다.
- 원래 E2E는 `incomplete`를 유지한다. 별도 재실행 승인은 표시한 snapshot/release와 기존 현재성·검토·기한·checkout을 재대조하며 새 intent/새 worktree를 사용한다. 이전 intent를 history로 보존하고 새 journal 저장 뒤 현재 intent를 교체한다. optional `supersedesIntentID`로 이전 실행을 참조한다. 일반 실행 API는 미확인을 자동 재시도하지 않는다.
- SQL/schema·원래 aggregate/control·기한·시도/예약 횟수·결과는 유지한다. 기한 경과 후 계속 진행하는 전용 승인 UX는 후속이며 기존 gate를 전역 완화하지 않는다.
- 실제 등록 Workspace 재개방과 합성 회귀를 검증했다. 새 확인/교체 경계의 부모 SIGKILL·native UI는 별도 미검증이며 기존 실패·성능/actual gate를 닫지 않는다.

## WORKFLOW-083: 미반영 승인을 취소하고 원래 근거를 보존한 새 intent로 승인

2026-12-07 [P6-G 결과](../workflow-mvp-validation.md) §38을 따른다. P6 전체·P7/P8 완료를 뜻하지 않는다.

- `WorkflowWorkspace.cancelMerge`는 표시한 intent·journal digest·현재 checkout/index/파일·자식 종료를 소유 Git 잠금 안에서 다시 대조한다. 정확한 미반영 상태만 명시 이유로 취소하며 부분 반영·외부 변경·손상/미확인 journal은 해제하지 않는다.
- 원래 intent는 `merge-intent-history-<id>.json`, 취소는 intent·journal digest·이유·시각을 가진 별도 기록으로 보존한다. 새 intent의 optional `supersedesIntentID`는 직전 취소 승인을 참조한다. 새 journal을 먼저 저장한 뒤 현재 intent를 교체하며 원래 journal·aggregate/control·기한·횟수/결과를 바꾸지 않는다. 기존 nil 레코드와 SQL/schema를 유지한다.
- 화면은 취소 확인 → 후보 diff·검증 근거 다시 조회 → 새 반영 승인으로 이어진다. 새 승인은 같은 후보·대상·검토의 현재성과 기존 기한 gate를 다시 통과해야 한다. 취소 자체가 실행 권한은 아니다. `반영 승인 취소됨`은 E2E 취소/작업 종료와 별도 상태다.
- 기한 경과 후에도 정확한 미반영 승인은 취소 가능하지만 기존 기한을 늘리거나 현재성 검사를 우회해 재승인하지 않는다. 반영 intent가 남아 있으므로 기존 구현 pause/resume/stop은 계속 차단한다.
- 명시 재조회·새 승인과 등록 Workspace 재개방·E2E를 합성 테스트로 검증한다. 실제 native UI·취소/재승인 구간 부모 SIGKILL은 별도 미검증이며, 관련 통과를 기존 성능/actual gate 해결로 확대하지 않는다.
- 다음은 미확인 반영/E2E 자식과 기한 경과 후 계속 진행하는 사람 확인 복구 UX다. 이후 P7 회고/보관·지침/사람 측정, P8 성과/export를 계속한다.


## WORKFLOW-082: 구현 기록과 반영·E2E 전체 판정을 분리하고 명시 다음 동작으로 연결

2026-12-07 [P6-F 결과](../workflow-mvp-validation.md) §37을 따른다. P6 전체·P7/P8 완료를 뜻하지 않는다.

- `WorkflowWorkspace.inspect`에서 원래 반영 intent·현재 checkout·E2E 등록/기록·실패 후속 출처를 대조한 `WorkflowDeliveryProgress`를 반환한다. 명시 조회에만 Git 대조를 추가하며 주기 feed는 유지한다. 조회 실패를 미반영·미실행으로 바꾸지 않는다.
- 전체 결과는 구현 aggregate/control과 별도 관측이다. 정확한 반영과 등록 명령·전용 worktree·두 명령의 GO/종료/exit·checkout 보존이 확인된 E2E만 완료로 표시한다. 미설정·미실행·실행 중/미확인·실패·timeout·취소·브랜치만 반영·외부 변경을 구분한다. 기존 JSON/SQL/schema·기한·시도 횟수·원래 결과를 갱신하지 않는다.
- 진행 화면 상단의 전체 진행 확인→명시 E2E/원래 실패 후속 열기→기존 계획 작성·검토로 이어진다. 마지막 대조 시각과 구현 제어 이력을 별도로 표시한다. 외부 변경은 명시 조회로 다시 확인하며, 조회 결과는 실행 권한이 아니다.
- 반영 intent가 있으면 Workspace와 화면에서 원래 구현의 pause/resume/stop을 차단한다. 이력이 잘못 바뀌는 회귀를 재현한 뒤 수정했다. 미반영 intent도 이 경계에 포함하며 전용 취소/새 승인 흐름은 후속이다.
- 다른 작업 근거·늦은 선택 응답·조회 오류를 완료로 채택하지 않는다. 중복/실행 중 동작은 차단하고 선택별 View 상태를 분리한다. 실제 native UI와 합성 시험을 구분한다.
- 다음은 미반영 intent 취소/새 승인과 미확인 자식·기한 경과의 사람 확인 복구다. P7 회고/보관·지침/사람 측정과 P8 성과/export 및 기존 미해결 성능/actual gate를 유지한다.

## WORKFLOW-081: 실패 근거에 묶인 후속 초안을 한 번 저장하고 명시 계획으로 재개

2026-12-07 [P6-E 결과](../workflow-mvp-validation.md) §36을 따른다. P6 전체·P7/P8 완료를 뜻하지 않는다.

- 실패/시간 초과 E2E의 종료 및 등록 checkout 보존이 확인됐을 때만 초안 생성을 제공한다. 원래 merge/후보/검토/artifact와 E2E intent·journal을 다시 대조하고 실패 fingerprint를 계산한다. 미실행/미설정/성공/취소/미확인 결과를 실패 초안으로 승격하지 않는다.
- `WorkflowRecord.failureOrigin`은 optional immutable 출처이며 기존 nil 인코딩을 유지한다. 같은 원래 작업·candidate·artifact 목록·fingerprint는 한 초안이고, 같은 E2E ID의 다른 근거도 거절한다. 기존 store 잠금 안에서 중복 검사와 초안/생성 이벤트 트랜잭션을 수행한다. SQL/schema migration은 추가하지 않는다.
- 신규 생성은 현재 clean 대상의 반영 상태와 candidate 기준 새 planning scope를 요구한다. 이미 저장된 초안 열기는 historical 근거 재조회이며 새 실행 권한을 만들지 않는다. 원래 기한/횟수/반영/E2E 결과를 초기화하거나 수정하지 않는다.
- 사용자가 새 계획을 명시 생성하면 실패 발췌와 immutable 출처가 기존 필수 goal/ContextPacket 입력으로 전달된다. 실패 원인은 가설로 남기며 원래 전체 로그로 돌아갈 수 있다. 초안 생성 자체는 모델·구현·E2E·Git 쓰기를 실행하지 않는다.
- 중복/프로젝트 선택 후 늦은 UI 응답을 차단한다. 저장 후 목록 갱신 실패는 원래 실패 화면과 오류를 유지하며 재시도로 같은 초안을 확인한다. 화면 제목에서 긴 실패 로그를 접어 계획 동작이 먼저 보이게 한다.
- 전체 작업 상태·후속 재개, 미반영 intent 취소/새 승인·미확인/기한 경과 복구와 P7/P8은 후속이다. 실제 UI·SIGKILL/actual gate는 별도로 유지한다.

## WORKFLOW-080: 후보 보완 입력을 새 시도에 고정하고 명시 재개로 실행

2026-12-07 [P6-D 결과](../workflow-mvp-validation.md) §35를 따른다. P6 전체·P7/P8의 완료를 뜻하지 않는다.

- 현재 후보/검토/대상 근거를 다시 대조한 뒤 직전 성공 코드 artifact 하나와 보완 지시를 고정한다. 같은 Git/artifact lease와 store CAS 안에서 append-only 선택·후손 무효화·재시도 허용·일시정지를 함께 저장한다. 반영 intent가 있거나 제공자 종료가 미확인, 기한/시도 한도 초과이면 거절한다.
- `WorkflowExecutionState.refinements`와 `WorkflowReservation.refinement`는 optional이며 기존 기록/command payload의 nil 인코딩을 유지한다. SQL/schema version은 바꾸지 않는다. 새 시도의 직접 입력은 선택한 artifact이고 원래 dependency artifact 목록도 보존·대조한다. 보완 지시는 새 ContextPacket의 필수 근거다.
- 같은 단계의 복수 artifact는 명시된 직전→새 계보에서만 허용한다. 분기된 같은 단계나 오래된 후손과 새 조상의 혼합은 거절한다. 후손은 새 입력으로 다시 실행하며 이전 artifact/검증/검토를 삭제하거나 최신 성공으로 재사용하지 않는다.
- 변경 사항에서 선택 확정→일시정지→진행 상황의 명시 재개→새 artifact/후보 검증/검토로 연결한다. 재시작은 선택을 보존하고 자동 제출하지 않는다. 실패한 review를 같은 후보로 자동 반복하지 않으며, 명시 보완/재시도만 허용한다. durable attempt 횟수 제한은 그대로다.
- Workspace는 보완과 진행/반영/E2E를 직렬화하고 close는 보완 task 종료를 기다린다. 화면은 중복 요청과 선택 변경 후 늦은 응답을 차단한다. 실제 native UI·SIGKILL 보완 경계·actual gate는 이번 합성 검증과 별도다.
- 실패 fingerprint/artifact에 묶인 후속 초안 중복 방지, 반영/E2E 이후 전체 상태·미반영 intent 취소/새 승인·미확인/기한 경과 복구는 후속이다. 원래 base/현재성/기한 gate는 유지한다.

## WORKFLOW-079: 반영 후 E2E를 별도 등록·전용 worktree·불변 intent로 실행

2026-12-07 [P6-C 결과](../workflow-mvp-validation.md) §34를 따른다. 후보 보완/P6 전체·P7/P8의 완료를 의미하지 않는다.

- optional `e2eCommand`는 기존 code/candidate 검증과 별도 ID이며 최초 runner 등록과 planning configuration scope에 executable identity/hash·argv·cwd·환경·timeout을 묶는다. 미설정을 기존 후보 통과로 채우지 않는다.
- E2E intent는 정확한 merge intent·merge journal digest·runner 등록·반영 checkout snapshot에 고정한다. common Git lease 안에서 새 private 디렉터리 identity를 기록하고 실제 고정 Git binary로 detached worktree를 만든다. 준비 Git/검증 각각의 자식 identity·GO 요청·종료/출력/취소를 보존한다. 기존 runner의 base HEAD 검사는 완화하지 않는다.
- 검증은 정확한 candidate 전용 worktree에서 실행한다. 실행 전후 target의 ref/HEAD·raw index·tracked bytes/mode와 검증 worktree를 대조한다. 현재성/기한은 실행 중과 결과 저장 전에 확인한다. 결과가 없거나 종료 미확인이면 성공으로 표시하지 않는다.
- immutable E2E intent가 있고 journal이 없거나 미완료면 같은 runner의 code/candidate/E2E 새 실행을 막는다. 외부 도구가 HEAD를 원래 값으로 돌려도 이 자리를 자동 해제하지 않는다. 재시작 관측은 기록/명령을 재생하지 않는다.
- 반영 상태와 E2E 미설정/미실행/미확인/통과/실패/timeout/취소를 별도로 보여준다. 실패/중단에 대한 reset/reapply/revert나 worktree 삭제를 하지 않는다. 종료는 취소/종료 근거가 저장된 뒤 store를 닫으며 늦은 UI 응답/중복 실행을 차단한다.
- 새 artifact 입력을 선택하는 보완, 미확인/기한 경과의 사람 확인 복구와 전체 작업 진행/실패 후속 초안 중복 방지는 후속 구현이다. 합성 검증·native UI·actual gate를 구분한다.

## WORKFLOW-078: 합성 반영 승인·소유 Git 명령·관측 복원을 분리

2026-12-07 [P6-B 결과](../workflow-mvp-validation.md) §33을 따른다. P6 전체·반영 후 E2E·후보 보완의 완료를 의미하지 않는다.

- preview를 다시 대조한 별도 사람 승인에서 candidate/ref/expected/index digest·review 결정·launcher/실제 Git identity와 hash를 불변 intent로 보존한다. 공통 Git lease 안에서 CAS와 두 tree 갱신을 별도 명령으로 기록한다. 명령 intent→자식 identity→GO 요청→종료/exit/출력을 보존하고 자동 reset/reapply/revert하지 않는다.
- macOS `/usr/bin/git` shim의 hard link를 허용하도록 launcher 검사를 완화하지 않는다. 격리된 Git `--exec-path`에서 실제 실행 파일을 찾아 identity/hash를 승인에 묶고 GO 직전에 다시 검사한다. 고정 argv·격리 환경·hook 차단을 사용한다.
- 기존 artifact/open/prepare/finalize/validation의 base HEAD 검사는 그대로다. 반영 intent에 묶인 별도 open/관측과 원래 planning configuration scope 복원만 허용한다. 관측은 기한 이후에도 역사 근거를 읽을 수 있으나 새 쓰기는 원래 현재성·기한·검토 근거를 다시 확인한다.
- ref=candidate/index·파일=원상태/모든 자식 종료 확인일 때만 새 사람 승인으로 파일 갱신을 실행한다. 파일은 stat cache만 믿지 않고 commit의 byte·mode와 대조한다. 외부 이동·관측 실패·미확인 자식은 차단한다. 알려진 CAS 성공 후 외부 ref가 원래 값으로 돌아가도 단순 미반영으로 표시하지 않는다.
- 반영 성공은 E2E 통과나 작업 전체 완료가 아니다. runner의 기존 실행 후 base 대조를 전역 완화하지 않는다. 정확한 반영 commit의 전용 검증 worktree·별도 명령/결과·미실행/미설정/실패 표시와 보완 입력의 새 artifact 계보는 다음 구현이다.

## WORKFLOW-077: 후보 근거 조회와 실제 반영 권한을 분리

2026-12-07 [P6-A 결과](../workflow-mvp-validation.md) §32를 따른다. P6 전체·보완/반영/E2E 완료를 의미하지 않는다.

- 현재 dispatch·preparation·후보·검증·원래 사람 결정을 대조한 read-only preview를 명시 조회한다. Git 근거 조회를 주기 관측에 추가하지 않는다. 전체 diff와 로그를 축약한 모델 요약으로 대체하지 않는다.
- 대상은 등록 checkout의 현재 branch·expected OID·index tree·identity·설정/index digest로 묶는다. 다른 동일 branch checkout과 dirty/HEAD 이동/지원하지 않는 Git 설정을 거절하며 index refresh/write-tree를 실행하지 않는다. 이 snapshot은 durable merge intent나 반영 승인이 아니다.
- 화면은 기존 검토 결정 옆에 diff/파일/검증 근거를 제공하고 `로컬 반영 전`과 E2E 미실행을 표시한다. 실패한 검증도 원래 exit/outcome/log로 표시하며 조회가 검증을 다시 실행하지 않는다. 선택이 바뀐 뒤 늦게 온 응답은 버린다.
- 실제 반영은 다음 구현에서 §7.2의 별도 명시 승인·CAS·두 tree 갱신·자식 종료 근거·관측 복구로 연결한다. 기존 artifact/open/planning/runner가 원래 base HEAD를 요구하는 검사를 전역 완화하지 않는다. 보완은 기존 일반 retry와 구분해 원래 artifact 입력과 새 후보/검토로 구성한다.

## WORKFLOW-076: 요청 접수 시각과 원문 조회를 응답 권한에서 분리

2026-12-07 [P5-B 결과](../workflow-mvp-validation.md) §31을 따른다. 합성 검증은 실제 UI/성능·P5 전체 gate의 완료가 아니다.

- Runtime 승인 내부 payload의 optional receivedAt은 최초 접수 트랜잭션에 저장한다. legacy nil은 시각 미상으로 마지막에 표시하고 실행 예약/기한/첫 조회 시각으로 채우지 않는다. SQL·RuntimeApproval·wire schema는 그대로다.
- 원문 창은 원래 binding·scope·현재 저장 요청과 target hash를 다시 확인한 정규화 JSON 매개변수만 연다. 답변 제출·파일 실행·외부 열기·새 권한 부여와 연결하지 않는다. 비밀 답변은 model/event/source에 저장하지 않는다.
- 새 실제 owner 시험은 두 프로젝트 diamond·질문·검증·합성 reviewer·명시 결정과 취소/close·준비 중 pause/resume·후속 검토 부모 SIGKILL을 다룬다. Runtime internal execution decoration의 기본값은 항등이며, 시험 wrapper만 이미 허용된 원본과 digest/identity가 같은 정확한 임시 provider 복사본을 해당 prepare에 허용한다. 실제 CLI/폴더 전체 권한은 열지 않는다.
- 디스크 부족 이후 실행에만 index/debug 심볼 생성을 끈 검증을 사용했다. 일반 build 설정·제품 timeout·전역 동시 설정은 바꾸지 않았다. 느린 Git 근거 상세 조회·실제 UI/과거 P3-O/P3-L·성능은 별도로 유지한다. 실제 사용자 checkout 반영·모델/추가 전송·비용/외부 서비스·게시와 Git 협업 경계는 유지한다.

## WORKFLOW-075: 요청 응답·이벤트 복원과 소유 실행의 후속 진행을 연결

2026-12-07 [P5-A 결과](../workflow-mvp-validation.md) §30을 따른다. 실제 모델/실사용 UI/P5 전체 gate는 미완료다.

- 요청함은 기존 RuntimeApprovalScope·binding·run generation·revision으로 답변한다. 모호한 응답에는 원래 요청·command ID만 남겨 접수만 조회한다. 답변/비밀 원문을 model 이력·workflow event·오류 문구에 저장하지 않는다. 조회 실패는 빈 요청함이나 성공이 아니다.
- 업무 전역 event sequence와 projection을 같은 store lock에서 읽고 연속 delta만 적용한다. UI gap은 snapshot 재조회이며 DB event 손상은 오류다. provider 출력 전체나 LLM 요약을 주기 관측에 사용하지 않는다.
- 명시 승인/재개한 workflow만 현재 owner가 결과 확정·고정 검증·후속 후보 검증·합성 reviewer 실행으로 진행한다. scheduler의 전체 슬롯·프로젝트 공정성과 원래 ID/기한을 유지한다. 복원은 paused/관측 전용이고 기존 provider 제출을 replay하지 않는다. 사람의 검토 결정·전체 완료·target 반영은 별도다.
- optional `reviewEnabled` 없는 기존 프로젝트/scope는 그대로 구현 전용이다. true는 새 계획에서 모든 구현을 포함한 최종 review 1개만 허용한다. scope 디렉터리를 exact-file export에 전달하지 않고 승인 범위 안 변경 파일만 선택한다. 기존 명시 파일 export/SQL/runtime/wire schema·Package/CI는 유지한다.
- actual CLI·개인 전송·사용자 브랜치 반영/게시·commit/push/PR/merge는 실행하지 않는다. 기존 P3-O/P3-L 실패/성능 미평가를 새 좁힌 통과로 닫지 않는다.

## WORKFLOW-074: 계획 복구·승인 접수 조회와 미제출 시작을 분리

2026-12-07 [P4-B 결과](../workflow-mvp-validation.md) §29를 따른다. 관련123개/44.452초/exit0과 부모 SIGKILL6경계를 검증했으며 실제 UI/P4 전체/P5/actual gate 완료는 아니다.

- 원래 계획 호출의 binding·journal·receipt·child·응답·결과를 대조한다. 완료 후 result/aggregate 저장이 끊겼어도 원래 결과만 반영한다. 실패·미접수 확인과 미확인 결과 포기는 성공이 아니다. 미확인 결과의 포기는 정확한 프로세스 종료 근거와 사람 확인이 함께 필요하다. 원본 누락이나 실행 중은 해제하지 않는다.
- 복구 선택은 원래 호출ID·근거 digest·종류·이유에 묶고 schema1 payload의 optional `planning.resolutions`에 append-only로 보존한다. 변경된 근거·다른 선택·중복 호출을 거절한다. SQL/runtime/wire schema·Package/CI는 그대로다.
- 승인 결과 재확인은 원래 승인 접수만 조회한다. 미접수이면 현재 계획을 다시 명시 승인해야 한다. 이미 승인된 초기 실행의 재개는 별도 명령이며 제출 시작 marker와 Runtime 자원이 모두 없는 예약만 대상으로 한다. 원래 승인·검토·scope·준비물·기한을 재검증하며 전체 provider 슬롯을 유지한다. 복원된 다른 명령은 계속 관측 전용이다.
- 계획·보완·검토 usage를 실행 시도와 같은 provider 집계/coverage에 포함한다. 실패·미확인·미접수 호출도 누락 여부를 보존하며 미수집을0으로 바꾸지 않는다. 실제 CLI/과금 범위를 입증한 것은 아니다.
- Mac 잠금으로 실제 UI는 미검증이다. 기존 P3-O/P3-L 결합 실패·성능 미해결은 이번 통과와 별개로 유지한다. 다음은 P5 live provider 답변·event sequence·후속 finalize/단계 진행이며 현재 owner와 화면을 확장한다.

## WORKFLOW-073: 계획 검토·명시 승인과 구현 제출의 경계를 분리

2026-12-07 [P4-A 결과](../workflow-mvp-validation.md) §28을 따른다. 합성 프로젝트의 새 목표 입력부터 읽기 전용 계획/검토·최종 보완 재검토·명시 승인·구현 시작까지 연결했고 관련79개/37.561초/exit0이다. P4 전체·P3 전체·actual gate의 완료는 아니다.

- schema1 payload의 optional `planning`에 scope·원래 호출·계획 버전별 검토·보완 횟수·명시 승인을 보존한다. 기존 runtime/wire schema·Package/CI는 변경하지 않는다. 계획 검토의 구조 검사와 실제 코드 테스트 근거는 분리한다.
- 계획/검토는 기존 Codex/Claude adapter·read-only sandbox·InProcessRuntimeHost·child/usage 보존을 사용한다. 임시 합성 등록만 허용하며 원래 호출ID의 directory가 있으면 재제출하지 않는다. 미확인 호출은 다른 프로젝트의 새 계획/승인 제출도 차단한다. 실패나 원문 손상을 통과로 바꾸지 않는다.
- 자동 보완은 승인된 경로/검증ID/역할 안에서 최대2회다. 마지막 보완도 새 review가 필요하며 scope·base·지침·검증 실행파일·manifest·plan 변경은 같은 승인으로 실행하지 않는다. blocking/high 이견은 현재 review digest에 묶인 사람 판단과 이유를 요구한다.
- 계획 승인은 current revision·plan·scope·review·사람 판단에 묶어 execution 활성화와 함께 저장한다. 기존 저수준 activate 경로도 `planning`이 있는 작업의 검토 우회를 막는다. 원래 승인 재확인은 접수 조회이며 새 예약/제출이 아니다. 최초 승인 뒤 준비 실패는 자동 replay하지 않는다.
- 새 작업의 임시 artifact/runner는 명시 승인 뒤 등록한다. 복원 시에는 원래 등록을 대조하고 누락/손상을 새 runner로 바꾸지 않는다. 원본 대상 checkout에는 merge하지 않는다.
- 계획/검토 usage 원본은 보존하지만 기존 단계 summary와 합산은 후속이다. UI에 집계 범위를 명시한다. Mac 잠금으로 native 실제 조작은 미검증이며 새79개 통과로 과거 P3-O/P3-L/성능 gate를 닫지 않는다.

## WORKFLOW-072: 복원 화면의 관측·상세·원래 사람 결정을 분리

2026-12-07 [P3-Q 결과](../workflow-mvp-validation.md#27-p3-q-복원-조회사람-확인-화면과-앱-관측-수명-2026-12-07)를 따른다. 명시 Workflow 화면과 앱 관측 수명을 연결했고 관련69개가 통과했지만 P3 전체/P4/P5 gate 완료는 아니다.

- 앱의 단일 관측 task가 기존 runtime/store를 소유한다. 가벼운 프로세스/상태 관측과 명시적인 Git·검토·runner·usage 상세 대조를 분리한다. 조회 실패·늦은 다른 프로젝트 응답·stale 상세를 숨기거나 현재 승인으로 승격하지 않는다.
- code/candidate 원래 포기 결정과 개별 해제 기록을 조회한다. 결과 확정과 사람 확인에 의한 제출 해제는 별개이며 원래 unknown/실패·ID·선택·이유를 보존한다. partial intent와 중복 클릭은 같은 선택으로만 재개한다.
- 후보 결정은 P3-P router를 호출한다. provider 요청은 이력만 표시하며 새 답변·계획/merge 승인·실행 시작을 제공하지 않는다. default 복원은 없는 저장소를 만들지 않고, 합성 UI 설정은 명시 임시 공간과 기존 등록만 검증한다. actual provider gate·schema/wire/Package·복원 PID 무신호는 유지한다.
- 실제 네이티브 클릭/키보드 검증은 도구 실패로 미완료다. NSHostingView의1280×800 정적 렌더와 실제 조작/접근성 검증을 구분한다. 도구 대기로 기한이 지난 fixture의 검토 차단을 지우거나 timeout을 늘리지 않는다.
- 다음은 P4 계획 승인부터 실행으로 이어지는 사용자 흐름이다. 복원 조회 API를 계속 늘리는 것으로 P4/P5를 대체하지 않는다. 기존 P3-O/P3-L·40ms/manifest1초/공유4초·250ms/H100ms/I3초·관측 성능 미해결은 그대로다.

## WORKFLOW-071: 후보 업무 review의 원래 선택과 완료 반영을 분리

2026-12-07 [P3-P 결과](../workflow-mvp-validation.md#26-p3-p-업무-review-결정-보존단계-완료와-실패-경계-진단-2026-12-07)를 따른다. 최종 관련75개와 실제 decision 부모 SIGKILL4경계는 통과했지만 전체 P3/화면/actual gate 완료가 아니다.

- 후보 검증/원래 Claude 검토·runtime binding/response·preparation·directory identity를 요청 snapshot에 고정한다. 모델 응답의 문구로 사람 결정이나 provider 승인을 만들지 않는다.
- 최초 ID/선택/지적 처리/이유/시각/정확한 결과를 intent에 저장한 뒤 decision 기록과 업무 결과 반영을 나눈다. 같은 선택으로만 재개한다. historical `applied`는 원래 결과 보존 상태이며 stale gate를 다시 열지 않는다.
- 필수 검증 실패·불완전 입력·잘못된 binding/읽기 전용 근거를 사람이 면제하지 않는다. blocking/high 기각은 원래 검토 digest와 이유가 있는 사람 결정이어야 한다. requestChanges는 review 실패이며 자동 보완/retry 승인이 아니다.
- 완료 직전 동기 source/runner/선택 검사와 현재성 검사를 store 잠금 안에서 수행한다. 저장된 request/intent/decision/runtime 원본 누락은 다른 선택이나 빈 inbox로 바꾸지 않는다. intent만 남은 부분 저장은 원래 내용으로 복구한다. 복원 PID에는 신호를 보내지 않는다.
- 새 crash fixture의 Git/provider 준비만 호출 부모로 옮겼고 child45초·제품 timeout·기존 시험·전역 동시 설정은 유지했다. P3-O/P3-L 실패와 관측/성능 미해결을 이번75개 통과로 닫지 않는다.
- 계획/merge 승인·전체 workflow 완료·provider 제출/응답·P4/P5 UI는 후속이다. schema/wire/Package와 기존 code JSON은 유지한다. 실제 전원 손실·부분 write crash 내구성은 이번 부모 SIGKILL과 구분한다.

## WORKFLOW-070: 후보 검증의 최초 선택·제출과 사람 확인을 검토 입력까지 보존

2026-12-07 [P3-O 결과](../workflow-mvp-validation.md#25-p3-o-후보-검증-선택제출중단-복구-orchestration-2026-12-07)를 따른다. 후보 자동 orchestration API와 중단 복구를 연결했지만 확장82개 결합14실패가 남아 전체 P3/화면/actual gate 완료가 아니다.

- 원래 review dispatch·전체 후보와 producer 근거·입력·runner 등록을 최초 불변 selection에 묶는다. 제출 시작을 저장한 뒤 고정 runner를 호출하고 제출된 ID는 조회만 한다. 문서 전용 후보도 runner digest를 직접 고정한다. 기록 누락/손상/변경을 새 ID로 대체하지 않는다.
- 코드 finalization/후보 준비·복구의 busy/lease와 미해결 제출 차단을 공유한다. 사람 확인은 포기 결정을 먼저 저장하고 미해결 runner만 해제한다. 원래 성공/실패/unknown과 provider slot은 바꾸지 않는다. 원래 부분 결정은 조회해 같은 확인으로 재개한다.
- 후보 검토 입력에 selection/progress digest·진행 디렉터리 identity를 고정한다. 하위 primitive로 다른 ID/무검증 입력을 선택할 수 없고 GO에서 원래 기록을 대조한다. 준비와 포기는 같은 artifacts lease에서 배제한다. orchestration 전 기존 primitive preparation은 유지한다.
- provider 제출/업무 review 승인·단계 완료·UI는 후속이다. 기존 code JSON/digest·schema/wire/Package와 복원 PID/PGID 무신호는 유지한다. 실제 orchestration 부모 SIGKILL9경계와 전원 손실/부분 write crash 보장은 구분한다.
- 새 취소 fixture의 snapshot 준비를 실행 시작5초에서 분리했다. 기존 시험/제품 timeout/동시 설정은 그대로다. 확장82개/과거 P3-L 및 성능 실패를 후속 집중 통과로 닫지 않는다. 최종 실제 결과는 validation §25가 정본이다.

## WORKFLOW-069: 통합 후보 검증은 별도 대상이지만 기존 실행·복구 슬롯을 공유

2026-12-07 [P3-N 결과](../workflow-mvp-validation.md#24-p3-n-통합-후보-검증검토-근거-연결-2026-12-07)를 따른다. 전체 P3/화면/actual gate 완료가 아니다.

- 후보의 전체 Git 계보와 review step/attempt를 묶고 사전 등록한 검증 ID/명령만 실행한다. producer code와 candidate는 typed 결과를 구분하면서 같은 runner slot·미해결 기록·사람 확인 해제·원래 ID 재실행 금지를 공유한다. 복원 PID/PGID는 관측만 한다.
- 기존 code result/recovery/release API와 JSON 인코딩·digest를 보존한다. 후보는 nested candidate target이며 다른 종류의 조회로 채택하지 않는다. SQL/runtime schema·remote wire·Package/CI는 변경하지 않는다.
- 후보 검증 전체 결과와 runner record snapshot을 필수 review manifest/preparation에 고정하고 GO 직전/결과 재조회 때 대조한다. 검증 실패·누락은 모델 accept나 지적 기각으로 면제하지 않는다. legacy 무검증 preparation은 읽되 자격은 닫힌다.
- 새 assessment는 자격 조회다. 업무 승인/disposition 저장·review 단계 완료·자동 후보 선택/재시도·UI를 구현한 것으로 표시하지 않는다. 실제 후보 runner 부모 SIGKILL7경계와 상태 주입/재열기 시험은 실제 전원 손실/재부팅 내구성과 구분한다.
- 첫69개 결합의 새 취소 시험은 후보 snapshot 준비를 실행 시작5초 대기에 포함했다. 새 시험만 준비와 실행 관측을 분리하고 실패 cleanup을 추가했다. 제품 timeout·기존 기준·동시 설정을 유지한다. 기존 P3-L 실패/250ms 등 성능 미해결은 후속 통과로 닫지 않는다.

## WORKFLOW-068: 사용량 조회는 전체 시도와 예비·정산 범위를 보존

2026-12-07 [P3-M 결과](../workflow-mvp-validation.md#23-p3-m-사용량-조회측정-연결-2026-12-07)를 따른다. 신규11개 포함 관련93 tests가 통과했지만 전체 P3 gate/기존 결합 실패 해결은 아니다.

- `WorkflowUsageMeasurement`는 원래 모든 attempt/command를 읽고 실패·취소·retry·무효화된 후손의 소모를 제외하지 않는다. 제공자별로 집계하며 raw record에서 재계산한 값/원래 dispatch와 다른 보고는 오류다. 누락과 조회 오류를 구분하고 원래 usage provenance/모델 미확인을 유지한다.
- store의 단일 lock snapshot을 await 뒤 재대조한다. command만 변경돼도 conflict이며 새 시도를 놓친 합계를 확정하지 않는다. 취소는 전파하고 overflow를 거절한다. 조회가 제출/승인/완료/slot 해제를 하지 않는다. 두 DB 원자 snapshot은 아니다.
- 종료된 workflow·모든 provider 슬롯 반환·전체 usage complete 전까지 trial은 partial/unknown이다. trialID와 별도 평가 outcome/사람 시간을 받아 값만 만들며 자동 평가/저장하지 않는다. 실제0과 nil을 구분하고 synthetic 정산을 actual CLI/과금/생산성 증거로 승격하지 않는다.
- 내부 snapshot 조회 외 기존 실행/관측 경로와 schema/wire/Package/capability는 유지한다. UI·human interval·block·export와 actual은 후속이다. 기존3실패의 좁힌3개·GO1ms8표본은 재현 실패이며 기존40ms/1초/4초/3초/250ms 및 관측 성능 문제는 미해결이다.

## WORKFLOW-067: 종료 전 입력 무효화와 응답 crash 근거를 분리

2026-12-07 [P3-L 결과](../workflow-mvp-validation.md#22-p3-l-종료-순서-조사provider-응답-부모-종료-2026-12-07)를 따른다. P3 전체/actual gate는 미완료이며 결합 실패/성능 미해결을 집중 통과로 닫지 않는다.

- closing/draining을 먼저 고정하고 메모리 승인 writer를 무효화한 뒤 자식 취소/stop을 수행한다. 동기 reaping이 queued answer 무효화를 지연시키지 않도록 한다. journal 오류를 입력 취소 실패로 전파하지 않는다. drain 중 준비가 재개돼도 GO를 허용하지 않는다.
- 응답 claim 전후/write 전후/settlement 뒤의 내부 동기 checkpoint는 기본 no-op이며 외부 API나 권한 확장이 아니다. 실제 부모 SIGKILL10경계에서 원래 요청/명령/epoch와 receipt를 보존한다. notDispatched/unknown/written을 성공으로 바꾸지 않고 복원 응답은 자동 재전송하지 않는다. 비밀 답변은 이전 epoch에 다시 보내지 않는다.
- 순서 결함의 결정적 재현과 과거40ms 실패의 원인 규명은 다른 주장이다. manifest 성공10표본도 과거1초 실패 해결이 아니다. 기존 관측 loop의 공유4초 예산 소비는 실측했지만 준비 지연 원인은 미확정이다. GO/출력 결합 실패에도 원래 단계/오류를 더 수집한다. 기존 기준은 유지한다.
- 실제 전원 손실·부분 write syscall 도중 crash·actual CLI/과금과 UI/측정/사람 확인·업무 review/router·통합 candidate validation은 후속이다. schema6/업무 schema1·wire/Package와 원래 결과·예산·unknown 슬롯·후손 invalidation을 유지한다.

## WORKFLOW-066: P3-K provider 요청 정본과 업무 참조·정확 응답을 분리

2026-12-07 [P3-K 결과](../workflow-mvp-validation.md#21-p3-k-provider-승인질문-귀속과-응답복원-2026-12-07)를 따른다. P3 전체/actual gate는 미완료이며 결합 회귀의 기존 승인40ms 단언 실패는 해결됐다고 표시하지 않는다.

- Runtime의 원래 승인/receipt가 정본이다. Workflow에는 원래 ID/runtime 참조·대상 digest·종류/기한/상태·runtime revision watermark만 저장한다. 본문/질문 답변을 중복 저장하지 않고 기존 epoch-keyed 응답 digest를 재사용한다. optional 필드 없는 기존 요청을 읽으며 SQL schema1/runtime schema6·wire DTO·Package를 바꾸지 않는다.
- Binding/start command/hash/원래 epoch·업무/attempt/run/session과 전체 approval scope를 대조한다. claim 직전 현재 계획/최신 attempt/선행/stale/retry/기한/중단을 store lock으로 검사한다. 다른 프로젝트의 같은 wire/session/turn 이름이나 오래된 UI snapshot으로 응답하지 않는다. 두 DB 원자성·exactly-once를 주장하지 않는다.
- 호출자는 원래 commandID와 snapshot revision을 유지한다. 같은 요청의 정확한 재시도는 원래 receipt 조회이고, 변경 payload·동시 두 번째 결정은 거절한다. 복원은 pending invalidation/dispatching unknown을 따르고 새 ID/epoch/revision으로 자동 재전송하지 않는다. 이전 epoch 비밀 답변은 재전송하지 않고 원래 receipt만 읽는다.
- written/unknown은 결과 미확인, observed는 transport 관측이다. 업무 성공이나 전체 workflow 완료가 아니다. 늦은 관측의 상태 역전과 알려진 승인/binding 누락을 차단하며 refresh의 오류를 빈 요청함으로 표시하지 않는다. 승인 대기 슬롯·예산·후손 invalidation을 바꾸지 않는다.
- provider router와 계획/merge/복구 사람 승인은 다른 권한 경계다. UI/측정 연결과 새 응답 경계 실제 부모 종료 검증은 후속이다. 후손 수명 시험의 명시 release fixture만으로 기존1초/40ms/3초/250ms·새 관측 성능을 해결했다고 하지 않는다.

## WORKFLOW-065: P3-J 사용량은 원래 시도·숫자·불완전 범위를 보존

2026-12-07 [P3-J 합성 검증](../workflow-mvp-validation.md#20-p3-j-사용량-관측보존귀속-2026-12-07)의 최종 관련281 tests가 통과했다. P3 전체/actual gate는 미완료다.

- usage는 원래 dispatch/binding digest와 storage/원래 service epoch/run/generation에 묶고 provider session/turn 이름만으로 다른 작업에 붙이지 않는다. 복원은 조회만 하며 원래 command/hash/epoch·unknown 슬롯·retry/후손 invalidation은 유지한다.
- Codex total snapshot은 합산하지 않고 last도 total에 다시 더하지 않는다. Claude 최종 입력은 input/cache 생성/cache 읽기의 확인된 합만 사용하고 streaming/modelUsage를 더하지 않는다. reasoning은 출력의 부분집합이다. 정수/overflow·필수 숫자·counter reset·초기/최종 경계·foreign/빈 세션을 검사한다. 부분 숫자는 보존하고 미확인 사용량을 0으로 만들지 않는다.
- Codex thread 설정 모델은 reportedModel이며 effectiveModel은 unknown이다. Claude 최종 envelope의 명시 model만 별도로 보존하고 modelUsage key로 추정하지 않는다. 현재 정규화/complete는 고정 합성 oracle 의미이며 실제 CLI/서브에이전트/compaction 범위·과금 근거가 아니다. usage capability/actual 활성화는 별도다.
- provider 알림 경로는 64표본 제한 메모리 관측만 하며 I/O/actor 대기를 하지 않는다. 준비/관측/collect 반환·실패에서 원래 scope와 체크섬을 저장하고 live writer가 누락·교체 기록을 덮어쓰지 않는다. 복원 조회는 누락이면 nil, 손상/다른 binding이면 오류다. 저장 전 부모 종료는 미저장 표본을 잃을 수 있어 전체 수집 내구성을 주장하지 않는다.
- 실패/취소/오래된 attempt의 소모를 완료 단계와 분리 보존한다. UI/측정 집계·provider 승인/질문 귀속과 전체 P3 gate는 후속이며 runtime/업무 schema·wire DTO·Package는 변경하지 않았다. 기존250ms·H100ms·I3초 timeout 미해결과 새 관측 성능 미평가를 유지한다.

## WORKFLOW-064: P3-I 종료 관측과 사람의 제출 해제를 분리

2026-12-07 [P3-I 합성 검증](../workflow-mvp-validation.md#19-p3-i-runner-부모-종료명시적-제출-해제-2026-12-07)의 최종 관련265 tests가 통과했다. P3 전체/actual gate는 미완료다.

- runner의 원래 record/결과/종료 flag는 변경하지 않는다. 명시적인 사람 확인을 snapshot의 등록·artifact·검증 ID·record digest/부재와 묶은 별도 release로 저장한다. 같은 ID는 재실행하지 않고 다음 새 ID의 슬롯만 해제한다. unknown을 자동 성공/실패/종료로 바꾸지 않는다.
- 살아 있는 리더·같은 boot의 잔여/조회 불가 프로세스 그룹은 확인으로 우회하지 않는다. 복원 코드는 존재/권한만 관측하며 PID/PGID에 종료 신호를 보내지 않는다. boot 불일치·identity 부재는 명시 확인과 구분된 unknown이다. 잘못된 확인·오래된 기록·다른 프로젝트/등록·손상·active 누락은 차단한다.
- finalization의 포기 기록을 먼저 저장하고 원래 selection의 미해결 runner ID만 각각 해제한다. cross-store 중간 실패는 원래 확인으로 재개하며 일부 해제만으로 나머지 미해결을 건너뛰지 않는다. 원래 진행/선택/통과 evidence는 보존하고 포기한 attempt의 finish를 차단한다. 이미 완료된 attempt는 포기 처리하지 않는다. provider 종료·retry·후손 무효화는 기존 coordinator의 별도 근거와 정책을 따른다.
- API는 실제 로컬 사람 확인을 받는 host용이며 provider/model tool에 노출하지 않는다. 확인 UI/report/router 연결은 후속이다. 실제 runner 부모 SIGKILL7경계를 확인했지만 전원 손실/재부팅은 수행하지 않았고 fsync/rename의 하드웨어 내구성을 주장하지 않는다.
- 집중36 tests의4개/8 issues(3초 timeout·출력 없음)는 좁힌5/임시 계측38/최종 결합265 통과와 별도로 원인 미확정이다. 계측은 제거했으며 기준을 완화하지 않는다. 기존250ms 미해결·H100ms 관측 영향도 유지한다. runtime/업무 schema·wire DTO·Package와 외부 모델/전송/비용 경계를 변경하지 않는다.

## WORKFLOW-063: P3-H 최초 검증 선택·미해결 제출을 보존하는 자동 완료

2026-12-07 [P3-H 합성 검증](../workflow-mvp-validation.md#18-p3-h-자동-finalizevalidation-orchestration-2026-12-07)에서 신규 11개 포함 관련 253 tests가 통과했다. P3 전체/actual gate는 미완료다.

- `WorkflowArtifactOrchestrator.finalizePending`은 현재 producer attempt의 종료 관측 → 코드 artifact 고정/필수 검증 실행 또는 문서 전체 응답 계약 검사 → 기존 bridge 완료를 연결한다. provider 제출·review 단계 승인·전체 workflow 완료를 하지 않는다. 완료 보고는 성공/실패 결과 기록과 pending/오류를 구별한다.
- 최초 runner ID 목록을 별도의 불변 selection으로 먼저 쓰고 진행 파일에 제출 시작을 저장한 뒤 runner를 호출한다. 제출된 ID는 결과 조회만 한다. 누락/손상/기한·stale/미확인 종료를 성공·새 ID로 바꾸지 않는다. 같은 workflow의 과거 미해결 제출은 다른 attempt/재시도의 신규 검증도 막는다. 사람 확인/해제 API는 후속이다.
- runner의 선택형 `validateCurrent` 콜백은 GO 직전과 소유 수집 중 100ms 간격의 단계 현재성/기한/중단 검사에 사용한다. 무효/조회 실패 시 소유가 확인된 그룹만 중단하고 원래 결과를 보존한다. 기존 호출은 콜백 없음이 기본이며 복원 PID를 signal하지 않는다. 100ms는 관측 주기이며 지연 보장·기존 성능 gate 해결의 근거가 아니다.
- 취소와 검증 오류가 겹쳐도 호출자 취소를 일반 오류 보고서로 바꾸지 않는다. 원래 runner 결과는 남는다. 합성 준비 대기와 검증 실행 대기를 분리하고, 기존 시험의 다른 프로젝트 실행을 기다리기 전에 취소를 관측했다. 제품 timeout·종료 미확인 guard·기준을 완화하지 않았다.
- runtime/업무 schema와 wire DTO를 변경하지 않는다. snapshot/hash 기록을 OS 격리나 악의적 전체 기록 재작성 방어로 확대하지 않는다. 같은 checkout/단일 agent로 runner 복구·usage/승인/UI를 계속하고 실제 모델/전송/비용/게시와 250ms 미해결 경계를 유지한다.

## WORKFLOW-062: P3-G typed 문서·현재 산출물 집합의 검토 binding

2026-12-07 [P3-G 합성 연결](../workflow-mvp-validation.md#17-p3-g-문서혼합-dag현재-candidate-검토-연결-2026-12-07)에서 신규 12개 포함 최종 관련 242 tests가 통과했다. P3 전체/actual gate는 미완료다.

- 문서는 역할/버전/title/sections의 제한된 typed JSON으로 보존한다. 출력 schema와 **승인 단계별 validation ID의 계약**을 dispatch 전에 고정한다. 원래 runtime의 전체 journal 응답만 완료에 사용하고 형식/필드/실행 실패는 단계 실패로 기록한다. 구조 검사와 내용 승인·의미적 검토를 구분한다.
- 문서는 상속한 code input OID/ref를 보존하되 code commit을 만들지 않는다. 코드/문서 공통 계보를 통해 chain·diamond·document sink를 합성하고 저장된 문서 재finalize도 재귀 선행 ref를 확인한다.
- candidate 검토는 현재 만족하는 모든 producer와 원래 completion/runner ID·digest/문서 계약을 묶는다. 문서·전체 diff·필수 검증 입력을 생략하지 않는다. 최초 준비물 고정, GO 직전 현재성, 결과 조회 전후 대조를 유지한다. 과거 review는 남기되 현재 승인으로 다시 채택하지 않는다. review 단계 완료/지적 처리·통합 candidate validation·사람 승인·전체 workflow 완료는 후속이다.
- 약 110 KiB로 중복 직렬화되는 binding을 기존 파일 한도 내의 hash 조각과 manifest로 저장한다(조각 16 KiB/총 512 KiB). 기존 inline을 지원하고 원래 명령/identity를 유지한다. 누락/손상/미완성은 오류이며 자동 재실행/unknown 해제를 하지 않는다. runtime DB/업무 schema·wire DTO는 변경하지 않는다.
- 같은 checkout/단일 agent로 자동 orchestration·runner 부모 종료/미해결 해제·usage/승인/UI 후속을 계속한다. 실제 모델/전송/비용/게시와 250ms 미해결, snapshot/hash와 OS 보안 격리의 구분을 유지한다.

## WORKFLOW-061: P3-F 현재 산출물·원래 실행 근거의 연결

2026-12-07 [P3-F 합성 연결](../workflow-mvp-validation.md#16-p3-f-코드-산출물runtime검증-근거-연결-2026-12-07)에서 신규 10개 포함 최종 관련 230 tests가 통과했다. P3 전체/actual gate는 미완료다.

- 코드 단계 준비는 저장 계획·현재 선행 결과와 실제 Git export를 연결한다. 최초 지침·선택 파일·manifest·공간/OID를 sidecar에 고정하며 runtime dispatch의 cwd/등록과 대조한다. 자체 hash만 일치하는 임의 diff/바뀐 지침을 신뢰하지 않는다.
- GO 직전과 최종 코디네이터 반영 직전 모두 최신 attempt·선행·invalidated/retry/timeout/기한을 확인한다. freshness를 원래 runtime 관측/중단용 source identity 검증과 혼합하지 않아 stale 이후에도 복구와 정리가 가능해야 한다.
- 완료 채택은 저장된 검증 실행 ID·전체 결과 digest·필수 ID 전체·정확한 artifact/재귀 선행 ref·runtime 종료/성공·현재 설정에 묶는다. 최초 completion 기록 뒤 원래 선택을 교체하지 않는다. 기록과 workflow CAS는 별도 경계이며 기록만으로 반영 성공이라 하지 않는다. 과거 runner 결과는 삭제하지 않는다.
- 코드 전용 bridge·저수준 호출 순서가 이번 범위다. 문서/혼합 DAG·candidate/검토 binding, 자동 실행 orchestration·runner 부모 종료/미해결 해제, usage/승인/UI와 전체 P3는 후속이다. 필수 export 파일 부재/크기 제한을 완화하지 않는다. metadata/digest를 OS sandbox나 악의적 전체 기록 재작성 방어로 표현하지 않는다.
- 같은 checkout/단일 agent로 승인된 합성을 계속하며 기존 schema·명령/복구·슬롯·예산·후손 invalidation과 원래 결과를 보존한다. 실제 모델/전송/비용/게시와 250ms 초과/관측 영향 미해결 경계를 유지한다.

## WORKFLOW-060: P3-E 고정 검증 evidence와 미해결 실행의 보존

2026-12-07 [P3-E 합성 검증](../workflow-mvp-validation.md#15-p3-e-고정-명령-검증-실행기-2026-12-07)에서 신규 15개 포함 최종 관련 220 tests가 통과했다. P3 전체/actual provider gate는 미완료다.

- 검증 명령은 앱 등록 argv/cwd/허용 환경/timeout·pinned executable/launcher로 고정한다. Git 객체 bytes로 만든 독립 스냅샷을 검증하고 artifact digest·raw stdout/stderr/exit·그룹 종료 확인·timeout/취소·실패를 함께 보존한다. 단순 exit 0, 모델의 요약, 불완전한 로그를 통과로 채택하지 않는다.
- 활성 실행 포인터/intent·prepared identity·dispatch intent를 GO 전에 저장한다. 원래 결과를 덮어쓰거나 중단 실행을 자동 재시도하지 않는다. 종료 미확인/미완료 실행은 **새 ID 실행도 차단**하며, 복원 PID를 signal하지 않는다. 현재 미해결 실행 자동 해제 API는 없고 전체 P3 연결에서 정확한 종료 근거와 사람 확인 경계를 별도 검증한다.
- 결과 조회는 digest와 등록 실행 설정을 대조하되 역사적 근거다. 최신 attempt/stale·필수 검증 전체·runtime 종료·현재 검토와의 대조는 workflow 연결 책임이다. `.git` 없는 스냅샷·로그 각 16 KiB·regular file/전체 16 MiB 제한, runner 자체 부모 SIGKILL/전원 손실 미검증을 유지한다. OS 보안 격리나 악의적 로컬 기록 재작성 방어를 입증한 단계로 확대하지 않는다.
- 기존 동시 시작 시험에서 준비/실행 revision 경합을 확인했다. 제품 guard/오류 기대값은 유지하고 `running` 상태를 확인한 뒤 busy 검사한다. 그 외 기존 시험/원래 결과와 미커밋을 보존한다.
- 다음은 artifact/export·ContextManifest/runtime dispatch/검증 evidence 연결과 usage/승인 귀속이다. 같은 checkout/단일 agent로 계속하고 합성 후속에 새 승인을 요구하지 않는다. 실제 실행/전송/비용/게시와 250ms 미해결 경계를 유지한다.

## WORKFLOW-059: P3-D 불변 Git 계보·전체 diff export와 완료 판정의 분리

2026-12-07 [P3-D 합성 검증](../workflow-mvp-validation.md#14-p3-d-합성-git-artifact계보allowlist-export-2026-12-07)에서 신규 20개 포함 186 tests가 통과했다. P3 전체/actual provider gate는 미완료다.

- 같은 common Git directory identity와 기존 lockDirectory namespace로 잠근다. private synthetic 저장소·clean source/base/branch·경로/config/버전을 검증한다. UUID별 작업 공간과 생성 intent를 기록하고 interrupted 준비/누락 ref는 자동 재실행하지 않는다.
- worker의 최종 tree를 기록된 입력 parent의 불변 commit으로 고정한다. 고정 metadata/옵션·위상 순서/Step ID·merge-base/parent OID/전략을 남기고 CAS ref로 보존한다. 다른 재시도의 공통 조상은 같은 tree라도 섞지 않는다. 저장 metadata·intent·space·Git 근거를 대조하고 기존 결과를 보존한다.
- 전체 diff와 선택한 before/after bytes는 Git 객체에서 읽고 모든 변경 경로 allowlist를 요구한다. binary/비UTF-8/과대 자료를 자르거나 참고 자료로 내려 통과시키지 않는다. 실제 validation evidence·provider 전송/업무 완료와 별개다.
- candidate API는 현재 implementation-only 계획의 전체 artifact 집합/code sink 합성이다. 문서 typed artifact·혼합 DAG·현재 attempt/stale 여부는 후속 workflow 연결에서 처리한다. 일반 저장소/외부 Git 동시 변경의 완전한 안전성을 주장하지 않는다. 실제 gate와 250ms 미해결 경계를 유지한다.
- 다음은 고정 검증 runner → artifact/export/runtime 연결 → usage/승인 귀속이다. 합성 후속은 추가 승인 없이 같은 checkout/단일 agent로 계속하며, 단위 경계에서는 사전 승인된 새 채팅 인계를 사용한다.

## WORKFLOW-058: P3-C 전송 bytes·역할 정책·검토 결과의 정확한 binding

2026-12-07 [P3-C 합성 검증](../workflow-mvp-validation.md#13-p3-c-역할별-adapter입력검토-경계-2026-12-07)에서 신규 15개 포함 166 tests가 통과했다. P3 전체/실제 provider gate는 미완료다.

- manifest와 선택 입력을 전송 전에 저장한다. 프로젝트/작업/attempt/role/plan·목표·선행 artifact·저장 계획 본문을 대조하고 필수 입력 누락/잘림·다른 프로젝트·중복·전체 32 KiB 초과를 거절한다. required plan/diff/validation을 참고 입력으로 낮추지 않는다. 실제 Git export/OID 검증은 다음 artifact 계층의 책임이다.
- Codex 역할 매핑은 계획/회고 read-only/never, 구현 workspace-write/on-request이며 기존 provider handshake를 사용한다. Claude는 도구 0개·고정 JSON schema·attempt session·stdin EOF·별도 OS 제한을 갖는 합성 전용 경로다. synthetic 등록/실행 allowlist를 유지하고 실제 CLI·관리 설정·인증·사용량 경계를 추정하지 않는다.
- 검토 gate는 구조화 schema·현재 binding·완전 coverage·필수 검증·지적 처리를 함께 요구한다. high/blocking은 새 검토 또는 정확한 결과 digest에 묶인 사람 기각이 필요하며 agent 기각/applied 표시로 통과시키지 않는다. 다른 결과의 같은 finding ID에 과거 결정을 재사용하지 않는다.
- 원시 응답은 별도 저장한다. 조회는 성공한 정확한 runtime/session와 journal의 전체 normalized 결과까지 대조한다. 중단/unknown 종료·plain accept·구조화 누락·다른 binding/session은 검토 성공이 아니다. 종료 관측/슬롯 반환은 성공과 별개이며 원래 복구 계약은 유지한다.
- 다음은 artifact/common Git identity/lease·불변 commit/ref·고정 runner·usage collector다. 같은 checkout/단일 agent와 기존 실제 실행·개인 자료/비용·게시·250ms 미해결 경계를 유지한다.

## WORKFLOW-057: P3-B 제출 경계 분리·부모 사망 복구·소유 관측

2026-12-06 [P3-B 실제 검증](../workflow-mvp-validation.md#12-p3-b-부모-종료-복구주기-관측-2026-12-06)에서 신규 9개를 포함한 151 tests가 통과했다. P3 전체/actual adapter는 미완료다.

- workflow 드라이버 호출과 runtime 명령 제출은 다른 경계다. optional `runtimeSubmissionNeverStarted`를 더하고 기존 `submissionNeverStarted`/store guard/schema 1 의미를 보존한다. 진행 중인 start는 표지 부재만으로 슬롯을 반환하지 않는다.
- 재시작 unknown은 완전한 durable 이력으로 해석한다. accepted/preparing+recovery와 dispatch intent 부재·준비 자식 종료가 확인될 때만 미dispatch 슬롯을 반환한다. 부모 SIGKILL 7경계를 실행했으며 전원 손실 시험으로 확대하지 않는다.
- 정확한 메모리 소유 binding은 루트/저장 검증 실패에도 중단하고 오류는 반환한다. 복원 PID는 자동 signal하지 않는다. timeout/stopping 중단 실패는 다음 점검에서 같은 held 실행에 재시도한다.
- 주기 관측은 호출자가 소유/취소하며 신규 실행을 하지 않는다. command revision·프로젝트별 오류를 보존하고 deadline을 종료 관측보다 먼저 처리한다. 기본 간격은 1초이며 UI 시작/report 영속화·성능 gate는 후속이다.
- 남은 P3 provider/ContextManifest/review/artifact/validation/usage를 같은 checkout/단일 agent로 진행한다. 실제 모델·개인 전송/비용/서비스/게시와 기존 250ms 미해결 경계를 유지한다.

## WORKFLOW-056: P3-A의 원래 명령·journal/자식 identity와 관측 전용 복원

2026-12-06 [P3-A runtime 합성 연결](../workflow-mvp-validation.md#11-p3-a-runtime-복구-연결-2026-12-06)을 검증했다. 신규 16개를 포함한 138 tests 통과·release 3제품/서명 exit 0이다. P3 전체와 actual provider gate는 미완료다.

- binding은 새 예약 전에 연다. 열 때 존재한 command, 이미 시도한 command, 기존 binding은 원래 epoch/payload 그대로 관측만 한다. binding 없음/receipt notFound 하나를 재실행 허가로 쓰지 않는다. 명시 retry와 영속 예산은 P2를 따른다.
- attempt마다 기존 runtime host를 소유하고 별도 runtime 디렉터리에 원래 command/등록·제출 표지·준비 자식 identity를 보존한다. journal UUID뿐 아니라 DB 파일 identity를 검증한다. 준비 자식 identity는 host GO 전에 저장한다. 종료 관측과 artifact/검증 성공은 별개다.
- 경로/내용 변경은 등록과 관측을 차단하지만 이미 소유한 중단은 막지 않는다. 복원된 PID는 자동 중단하지 않는다. 동시 shutdown은 같은 정리를 기다린다. journal 관측은 한 actor turn/최대 64 events 한 페이지이며, 초과는 부분 이력으로 남긴다.
- generic 실행은 synthetic implementation fixture만 허용한다. capability 목록은 actual/read-only 증명이 아니다. ContextManifest/provider adapters·artifact/runner·usage·주기 timeout·workflow 부모 SIGKILL 시험은 남았다. 기존 runtime schema 6/DTO/guard/Package, 250ms 미해결 및 개인 자료/비용/서비스/게시 gate를 유지하고 승인된 나머지 P3를 같은 checkout/단일 agent로 이어간다.

## WORKFLOW-055: P2 원자 예약·관측 revision·후손 이력 보존

2026-12-06 [P2 합성 구현/검증](../workflow-mvp-validation.md#10-p2-그래프스케줄러코디네이터-2026-12-06)을 완료했다. 새 28 + P1 31 + 기존 42 = 101 tests 통과, release 3제품/서명 exit 0이다. 기존 DB/runtime schema 6/모바일 DTO/guard/Package는 그대로이며 P1 schema 1 payload에 optional execution을 추가했다.

- 슬롯 선택·예약·attempt·intent·event를 같은 store lock/transaction에 묶는다. 재시도 예산과 프로젝트/provider 큐 순번은 durable 이력에서 계산한다. 새 workflow나 재시작으로 초기화하지 않는다. 매핑되지 않은 unknown command가 남으면 활성화하지 않는다.
- 복원 시 신규 실행을 pause하고 명시 resume를 요구한다. unknown/미dispatch는 종료/완전 이력 증거 전 슬롯을 반환하지 않는다. observe는 expectedCommandRevision과 payload binding을 요구하고, await 중 최신 관측이 저장되면 늦은 callback을 덮어쓰지 않는다. 종료 근거 없는 aggregate 성공과 reached→과거 notReached 전이를 거절한다.
- 선행 변경 후 후손의 원래 outcome/result는 보존하고 invalidatedAttemptIDs로 stale을 기록한다. running 후손은 정확히 중단 요청하며 종료 전 슬롯을 유지한다. 늦은 성공도 stale을 지우지 않는다. 명시 재개·남은 예산·새 입력을 모두 요구한다.
- `activateSynthetic`과 typed driver/reference는 합성 경계다. 실제 runtime ownership/journal 관측·Git artifact·주기 스케줄링/timeout·actual 모델/사용량은 P3 이후 연결한다. all-steps 만족을 workflow 전체 completed로 승격하지 않는다. 기존 actual/개인 자료/비용/서비스/게시와 250ms 미해결 경계를 유지하며, 승인된 합성 P3를 같은 checkout/단일 agent로 계속한다.

## WORKFLOW-054: P1 sidecar·unknown 보존과 P2 진행

2026-12-06 [P1 구현/검증](../workflow-mvp-validation.md#9-p1-모델저장복구측정-기반-2026-12-06)을 완료했다. 새 31+기존 관련 42=73 tests 통과·release 3제품/서명 exit 0이다. 기존 DB/runtime schema 6·모바일 DTO·실행 guard·Package는 유지했다. 새 `Workflows/v1` schema 1의 workflow payload에 plan/step/attempt aggregate를 저장하고, intent/request/event/study/trial은 별도 행과 binding으로 보존한다.

- runtime 제출 전 unknown을 저장하고 같은 ID/다른 payload를 거절한다. 복구 관측은 payload hash/기대 revision을 확인한다. prepared intent도 journal의 완전한 미제출 증거 전에는 슬롯을 유지하며, 접수·미dispatch는 완전한 이력과 준비 자식 종료/미생성 증거 전에는 슬롯을 반환하지 않는다. 전송 중 요청은 복원 때 unknown/event로 남긴다.
- 미측정 nil/unknown/coverage 0·수동 source·실패 trial 소모를 보존한다. 첫 비합성 프로젝트 또는 study/trial의 migration 경계 표지를 영속화하고 합성 등록은 명시한다. owner/inode·schema·손상/교체·writer·저장 실패를 차단하며 자동 폐기/migration은 없다.
- 값 계약은 실제 runtime 증거/usage collector/전체 K1·K3 계측을 대신하지 않는다. P2 graph/scheduler와 P3 실제 binding은 남았다. WORKFLOW-052/053의 승인·보류를 이어받아 합성 후속은 계속한다. 단일 agent·같은 checkout·단계 경계의 local/xhigh 새 채팅 인계와 모든 미커밋 보존을 유지한다.

## WORKFLOW-053: Claude 검토 반영·P0 완료와 P1 계약

2026-12-06 [Claude 검토](../workflow-mvp-claude-review.md) 3회 완료 후 최종 accept를 받았다. 전송은 workflow 문서 3개에 한정했고 코드/개인 원문/맥락·진단 전문은 전송하지 않았다. [P0](../workflow-mvp-validation.md)는 관련 Swift 40 통과·현재 CLI/schema 대조·합성 입력 11사례 정적 검사까지 완료했다. 제품 소스 변경과 실제 adapter smoke는 아직 없다.

- 정본에 복구 5값(`acceptedNotDispatched` 포함)·미확인 슬롯/이력 보존, parent commit artifact/ref·후손 stale, 필수 coverage/최종 수정본 재검토, 등록 checkout의 CAS·두 tree 갱신/승인형 복구와 격리 E2E, 수동 A 계측·block K1·unknown K2를 고정했다.
- P1 schema 1에 접수·미dispatch 및 요청/측정 unknown을 둔다. 자동 sidecar 폐기/migration은 없고 첫 비합성 프로젝트 또는 study/trial 저장을 migration 검토 표지로 남긴다. P3의 부재 이력/종료 미관측 음성 회귀를 계획에 추가했다.
- 실행 권한은 WORKFLOW-052를 이어받는다. P1부터 영향 없는 정적/합성은 계속하며 제품 실제 모델/자료/비용·기기/서비스/계정·Git 게시 경계와 기존 250ms 미해결은 유지한다. 단일 agent·같은 checkout·기존 미커밋 보존, 단계 경계의 local/xhigh 새 채팅 전환은 기존 규칙을 따른다.


## WORKFLOW-052: Claude 문서 리뷰 반영과 P0부터 진행 승인

2026-12-06 사용자가 MVP 설계/구현 계획을 Claude에게 검토받고 지적을 반영한 뒤 P0부터 진행하도록 요청했다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--claude-검토-반영-후-p0-진행-2026-12-06)를 따라 같은 checkout의 새 local/xhigh 채팅에서 단일 agent가 이어간다. 이전 문서화 한정 상태보다 이번 실행 요청을 우선한다.

전송 대상은 이번 workflow 설계·계획과 필요한 측정 계약이며 개인 원문/DB·credential·과거 진단/맥락 전문을 자동 첨부하지 않는다. Claude 실제 응답을 확인하고 로컬 코드와 대조해 반영/보류 근거를 남긴다. 이후 P0의 정적·합성 검증을 실행하며 기존 실제 개인 자료·서비스/계정/비용·Git 게시 경계를 자동 확대하지 않는다. 이 결정 시점에는 외부 검토 제출과 P0 시험이 아직 실행되지 않았다.

## WORKFLOW-051: Codex 병렬 작업과 Claude 검토의 MVP 방향

2026-12-06 사용자가 본인 Mac 우선·Codex 다중 워커·계획/합치기 전 Claude 검토·향후 Claude 구현 확장 방향을 승인하고 설계 문서/단계별 계획/성과 측정을 요청했다. [설계](../workflow-mvp-design.md)와 [구현 계획](../workflow-mvp-implementation-plan.md)을 정본으로 둔다. 이는 제품 구현·실제 모델 실행·외부 전송·Git 게시 승인과 구분한다.

- 현재 Ploc의 프로세스 소유·승인·receipt를 재사용하고 업무 그래프·scheduler·저장·새 화면을 독립 모듈로 만든다. 역할과 provider는 분리하며 기존 두 lane 구조를 임의 N개 작업으로 확대 해석하지 않는다.
- 사용자 용어는 프로젝트→작업→단계, 메뉴는 확인할 일/프로젝트/회고/성과다. 첫 범위는 앱 실행 중 로컬 작업·사용자 승인 후 로컬 반영·E2E·회고와 보관이다. 기존 DB·원문·mobile/legacy 경로의 일괄 이전, 원격 게시/배포, 자동 원문 삭제는 포함하지 않는다.
- [측정 설계](../workflow-mvp-evaluation.md)는 사람 시간·검증 완료율·전체 입력 사용량과 만족도/품질/coverage를 정의한다. 수동 조건과 모델·검토·동시 수를 맞추고 실패·재시도 비용도 포함한다. 실제 측정 없이 개선율을 만들거나 표본 범위 밖으로 홍보하지 않는다. 표본 수/기한은 초기 제안이며 본측정 전에 고정한다.
- 기존 p99/동시 시험 미해결과 실행/개인 자료/비용/게시 보류를 유지한다. 이 문서화에서 제품 코드와 시험은 변경하지 않았다.

## QUALITY-050: 스케줄링 연결 성공과 전체 부하의 대표성을 구분

2026-11-28 현재 소스의 승인/직전 출력과 실제 스레드 상태를 연결하고 스케줄링 전용 수집을 검증했다. 계측 환경의 자식 상속 오류는 조사 도구에서만 수정했다. 최종 추적도 전체 9실패/17 issues이며 250ms 초과는 없어 제품 수정 근거로 사용하지 않는다. 상태 합·표식 완전성·낮은 p99는 정상 전체 실행의 증거를 대신하지 않는다. 계측 제거/402개 일치·무계측 관련 62 및 별도 2 통과 뒤 제품/시험 변경 0을 유지했다. 동일 전체 추적 반복보다 관측 영향의 작은 대조가 먼저이며 기존 보호·기준·실행/게시 보류를 따른다. [근거와 한계](../m7-a3-output-validation.md#2026-11-28-스케줄링-직접-연결과-관측-영향-대조)

## QUALITY-049: 실제 초과와 CPU 실행·대기 연결을 새 채팅에서 조사

2026-11-28 사용자가 남은 조사를 같은 프로젝트의 새 세션에서 이어가도록 요청했다. 실제 250ms 초과의 승인·직전 출력과 CPU 실행/실행 큐/차단을 연결하고, 확인된 원인에만 최소 수정과 검증을 적용한다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--실제-250ms-초과와-cpu-실행대기-연결-2026-11-28)에 따라 같은 checkout·단일 agent·local/xhigh, 미커밋 문서 4개/보존 자료/기존 보호·기준·실행/게시 보류를 유지한다. 원 채팅은 인계 검증 뒤 편집을 멈춘다. 직접 원인은 아직 미확정이며 이번 인계는 새 구현이나 시험 결과가 아니다.

## QUALITY-048: 백업 조회 경쟁 관측을 250ms 초과 해결로 확대하지 않음

2026-11-28 현재 소스의 작은 대조와 기본 전체에서 백업 조회 경쟁·같은 호출의 잠금 대기를 확인했다. 전체 계측 553 통과·2 건너뜀이나 250ms 초과는 없었고, 최대 승인·직전 출력의 지연은 보호 외 저장 연산과 COMMIT에도 분산됐다. RUNNING은 CPU 실행만의 증거가 아니며 경쟁 계수는 잠금 소유자 증거가 아니다. 제품/시험 수정 없이 계측을 제거하고 관련 62 통과를 확인했다. 원래 보호·250ms 조건과 기존 보류를 유지하며, 실제 초과와 동일 구간의 스케줄링/차단 관측을 남긴다. [근거·자료·검증](../m7-a3-output-validation.md#2026-11-28-승인-부하와-백업-조회-경쟁-대조)

## QUALITY-047: 커밋 이후 남은 250ms 초과를 새 채팅에서 조사

2026-11-28 사용자 요청으로 남은 250ms 초과를 같은 checkout의 새 local/xhigh 단일 agent 채팅에서 조사하고, 원인을 확인하면 최소 수정과 검증까지 수행한다. 누적 89개 변경의 커밋 `b042386`은 완료됐으며 push는 하지 않았다. 새 조사 변경의 추가 Git 게시 권한으로 확대하지 않는다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--커밋-이후-남은-250ms-초과-조사-2026-11-28)의 현재 소스/자료 보존·원래 검사·실행 보류를 따른다. 과거 초과 해결은 아직 미확정이다.

## QUALITY-046: 보호 파일 URL의 종류 추론만 생략

파일 URL 생성 내부의 속성 조회·잠금 대기를 합성 스택과 기존 전체 승인/출력에서 확인했다. 고정 파일명 두 곳에 `isDirectory: false`를 지정하고 실제 `lstat`의 종류·소유자·inode·권한 검사 및 매 transaction의 백업 제외 확인을 유지한다. 실제 URL 메타데이터 호출 16,384 → 0의 실패/성공 대조와 무계측 관련 62·전체 553 통과/실제 CLI 2 건너뜀을 확인했다. 250ms 초과 해결이나 백업 조회 잠금 제거로 확대하지 않는다. [근거와 검증](../m7-a3-output-validation.md#2026-11-27-보호-내부-잠금-대기와-불필요한-url-메타데이터-조회-제거)

## QUALITY-045: ctime 회귀의 초기 백업 제외를 동기 설정

이미 제외된 상태의 ctime 시험에서 초기 Foundation 쓰기의 지연과 검사 구간의 경합을 재현했다. 해당 합성 fixture만 동기 xattr로 준비하며 공개 API로 제외 상태를 확인한다. ctime·mtime·inode 및 출력/승인 계약과 별도의 보호 복구 시험을 유지한다. [관측과 검증](../m7-a3-output-validation.md#2026-11-14-파일-보호-ctime--초기-백업-제외-쓰기와-검사-경합)

## QUALITY-044: 작업 공간 잠금 전 Git 루트만 조회

대형 스냅샷 뒤 시작 명령의 합성 3초 XPC 시간 초과를 재현했다. 잠금 전 루트 확인과 잠금 뒤 전체 Git 캡처를 사용한다. 원래 ID의 접수/조회·재전송 정책과 3초 기한, 1 MiB 응답 제한을 유지한다. [재현과 검증](../m7-a3-client-validation.md#2026-11-14-대형-스냅샷-시험의-시작-명령-응답-지연)

## QUALITY-043: 남은 동시 실패를 새 채팅에서 재개

- **2026-11-14 결과.** PTY 시험의 준비 스트림에서 표식을 찾고, 반복 관측상 진행 중이던 입출력에 6초 무진전 제한과 기존 15초 자식 전체 상한을 사용한다. 공유 프로세스 FD 수 검사는 전용 자식으로 옮겼다. ctime 단계 대조와 동일 권한 재기록의 실패를 확인했으며 원래 ctime 실패의 원인은 미확정이다. 최종 기본 동시 553 통과·2 건너뜀, 제품 변경 0이다. [관측·검증](../m7-a3-output-validation.md#2026-11-14-pty-동시-시험과-fd파일-보호-후속)

2026-11-14 사용자 요청에 따라 [현재 인계](MASTER_PLAN.md#새-채팅-인계--남은-동시-시험의-조사수정검증-2026-11-14)의 네 시험을 조사·최소 수정·검증한다. 현재 checkout과 미커밋을 보존하며 새 채팅을 local·xhigh로 생성한다. Android 실기 제외와 실제 모델·개인 데이터·서비스·비용·Git 게시의 보류는 유지한다. 직전 결과는 11월 5일 기록이며, 새 테스트는 새 채팅에서 실행한다.

## QUALITY-042: 백업 제외 속성 복구 실패의 독립 조사·근거 있는 최소 수정 승인

- **2026-11-02 완료/범위:** 제품 복구/commit 뒤 시험의 속성 해제가 뒤늦게 재반영되는 경합을 실제 xattr 시각으로 확인했다. 시험의 false setter만 동기 `removexattr`로 교체하고 false 전제·네 경로 true·권한·저장 검사와 제품 코드를 보존했다. [정본](../m7-a3-output-validation.md#2026-11-02-백업-제외-복구-시험--지연된-속성-해제와-동기-손상-주입): 원래 주입 반복15 issues/시각계측1 issue, 최소 수정 단독2 PASS·독립32사례 PASS·복구 생략8 issues·최종 관련62 PASS. 같은 journal 반복은 손상 전제 실패라 PASS에서 제외한다. API 전체의 비동기 동작·별도 ctime/p99 원인 해결로 확대하지 않는다. 최종 제품 변경0, 시험1개/문서4개만 변경했다. 아래 승인/인계는 착수 전 이력이다.

- **2026-11-02 사용자 요청:** 단독 재현된 백업 제외 속성 복구 실패부터 별도로 원인 조사하고, 근거가 확인되면 최소 수정·회귀 검증까지 진행한다. p99는 미해결로 유지하고 기존 변경을 보존한다. [새 채팅 인계](MASTER_PLAN.md#새-채팅-인계--백업-제외-속성-복구-실패의-독립-조사-2026-11-02)를 따른다.
- 기존 402개 해시/status 직접 일치를 확인했다. 새 fresh 시험·계측·수정은 아직 없으며 맥락3개만 갱신한 뒤 같은 checkout 새 local/xhigh 채팅에 넘긴다. 첫 근거는 `/tmp/ploc-p99-concurrency-protection-check.log`의 단독2개/복구1실패4 issues다. 실패 경로와 속성 조회·실제 복구 상태부터 확인하고 cache/API/제품 원인을 미리 단정하지 않는다.
- 기존 backup 제외·권한·identity·내구성/receipt·소유 자식/FD 방어와 p99 원본 계약을 유지한다. 다른 실패를 함께 고치지 않는다. 새 worktree/병렬agent/전체이력fork0, 실제CLI/모델·개인자료/DB·USB/G6·OS/계정·서비스/비용·배포·Git 게시·비밀값 보류를 유지한다.


## QUALITY-041: 승인 저장 p99 재초과의 조사·최소 수정 승인과 인계

- **2026-11-04 window 대조/전체 유실:** [window 수집 정본](../m7-a3-output-validation.md#2026-11-04-남은-p99--window-수집의-작은-성공과-전체-앞부분-유실). 기존준비경계+`--window 30s`의작은2PASS는800/800·96승인/79enqueue쌍/17fast path였으나, 전체555개1회는662/800·생산자1초기138개/gate유실·533PASS/2SKIP·20시험36issues였다. 경고0과요청window길이를완전성으로쓰지않는다. 과거250.149ms/전체수집은미해결, 다음은원시Actor category 후보와명시적writer 식별/연결의작은검증이다(window의private타입명으로기존이름매칭실패). 같은전체/window반복·개인정보설정변경·제품추측수정0. 계측제거/402개status동일·최종64PASS3.422초·제품/시험/Package영구변경0·문서4개, 새기준 `/tmp/ploc-p99-loss-20261104/final-{hashes.json,status.txt}`다. 기존승인·단일agent·미커밋/계약/보류를유지한다.

- **2026-11-04 준비 경계 검증/유실 후속:** [준비 경계·유실 정본](../m7-a3-output-validation.md#2026-11-04-남은-p99--전체-시험-전-준비-경계-검증과-시작-표식-유실). 실제 helper의 `Trait.prepare` 대기로 전체 시험 시작전 준비를 검증했다. 음성대조30.008초·시작0개, 양성3/3/2시험PASS지만 표식796/797/796 대800·완전승인95/96이라 이번전체555개0회다. 과거250.149ms/초기유실은미해결. 다음은 준비경계를 유지한 수집유실의 작은 근거 있는 대조이며 제품결함특정전수정·load만지연·전체반복0이다. 계측제거/402개status동일·최종64PASS4.302초, 제품/시험영구변경0·문서4개갱신. `/tmp` wrapper/checkout은 동일내용/동일revision복구·OS/계정/Package변경0이다. 새기준 `/tmp/ploc-p99-ready-20261103/final-{hashes.json,status.txt}`, 기존계약/미커밋/보류·단일agent를 유지하고 누적작업경계에서 사전허용된 같은checkout 새채팅으로 이어간다.

- **2026-11-03 실행 승인/새 인계:** 다음 작업 설명 후 사용자가 “좋아 시작해줘”라고 승인했다. [전체 시험 시작 전 trace 준비 절차](MASTER_PLAN.md#새-채팅-인계--전체-시험-시작-전-trace-준비-절차-검증-2026-11-03)를 작은 대조부터 검증한다. 직전402개/status가 직접 일치했고 이번 새 요청의 fresh 시험/계측/제품·시험 변경은 없다. 준비 경계가 검증되기 전 전체555개를 반복하거나 load만 늦추지 않는다. 과거250.149ms 미해결·직전64 PASS/마지막동시3시험6 issues·기존 계약/미커밋/동기removexattr/보류를 유지한다. 누적 작업 경계라 같은 checkout 새 local/xhigh 단일agent 채팅으로 인계하며 원 채팅은 생성 뒤 편집을 멈춘다. 새 기준은 `/tmp/ploc-p99-ready-20261103-handoff-{hashes.json,status.txt}`다.

- **2026-11-02 runtime 경계 관측/남은 준비 문제:** [정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--기본-actor-runtime-표식과-수집-준비-경계). 단독 승인 96건의 79 enqueue/dequeue·17 fast path를 실제 task/thread/스택으로 연결했다. 기본 동시는 수집 시작이 늦어 대상 표식 0개이며 과거 250.149ms/진입 공백은 미해결이다. 다음은 실제 `swiftpm-testing-helper`의 전체 시험 시작 전 수집 준비를 보장하는 경계부터다. load만 지연시키거나 trace 저장/전체 PASS를 관측 성공으로 대체하지 않는다. 제품/시험 영구 변경 0·계측 제거/402개 동일·최종 64 PASS·3.381초, 마지막 동시 555개·550 PASS/2 SKIP·별도 3시험 6 issues·73.470초다. 복합 수집 실패 21시험 29 issues와 단독 수단 검증을 분리했다. 새 보호기준 `/tmp/ploc-p99-enqueue-20261102/final-{hashes.json,status.txt}`·기존 계약/동기 removexattr/미커밋/보류·단일 agent를 유지한다.

- **2026-11-02 남은 작업 재개 승인:** 사용자가 “남은 작업 이어서 해줘”라고 요청했다. [새 인계](MASTER_PLAN.md#새-채팅-인계--actor-실행-큐-경계와-누락-표본-후속-2026-11-02)에 따라 runtime enqueue/actor 실행 경계와 누락된 공백 표본 확보 방법부터 조사한다. 직전402개/status가 직접 일치했고 새 요청 뒤 fresh 시험/계측/제품·시험 수정은 없다. 이전 단계가 누적돼 같은 checkout 새 local/xhigh 채팅으로 인계하며 새 기준은 `/tmp/ploc-p99-enqueue-20261102-handoff-{hashes.json,status.txt}`다. 과거250.149ms/공백 원인은 미해결이고 기존 계약·미커밋/동기removexattr/보류·단일agent를 유지한다.

- **2026-11-02 승인/스레드 직접 연결:** [정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--승인-구간과-같은-스레드의-상태-연결). 승인본문76.651ms/CPU4.578ms·state1 6개와commit27.019ms/CPU0.262ms·state1 3개를 연결했다. CPU 배정 지연의 기여 근거이나 과거250.149ms/전체비율·actor진입공백 원인은 미확정이다. 최대비겹침공백11.657ms에는 표본이 없고 timer최대간격79.053ms·표식지연최대3.331ms다. 제품/시험영구변경0, 기본동시555개·551PASS/2SKIP·부분stdin/FD2실패2issues·p9976.662/71.064/35.402ms, 최종무계측관련64PASS·3.384초다. 임시계측제거/402개/status동일 뒤문서4개만갱신했으며 새보호기준은 `/tmp/ploc-p99-state-20261102-final-{hashes.json,status.txt}`다. 다음은enqueue/actor실행전환과빈표본확보방법의검토이며 기존승인·계약/보호/미커밋/보류·단일agent를 유지한다. 아래는 착수 전 승인/이전 관측이다.

- **2026-11-02 다음 단계 실행 승인:** 사용자가 “좋아 다음 작업 해줘”라고 요청했다. [새 인계](MASTER_PLAN.md#새-채팅-인계--승인-진입저장-지연과-스레드-상태-연결-2026-11-02)를 따라 승인 actor 진입 공백/본문 지연과 같은 순간의 executor/thread 상태를 연결하는 관측→근거 있는 최소 수정→회귀/기본동시 검증을 진행한다. 직전402개/status를 직접 재확인했고 이번 요청의 fresh시험/계측/제품·시험수정0이다. 여러 조사 단계가 누적돼 같은checkout 새local/xhigh 채팅으로 넘기며 기존계약/미커밋/보류·단일agent를 유지한다. 새 보호기준은 `/tmp/ploc-p99-state-20261102-handoff-{hashes.json,status.txt}`다.

- **2026-11-02 Git 반환 경계 대조:** [정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--git-정리와-호출-재개-구간-분해). 결과 처리/FD 정리/자식 처리 함수 반환/`.value` 재개를 나눴다. 긴 후반 구간은 함수 반환 뒤에 집중됐으나 최종 task 완료 처리와 재개 대기의 비율은 확정하지 않는다. 두 기본동시의p9937.733/75.924/45.691ms와104.423/60.012/48.746ms는 모두 비초과라 과거250.149ms는 미해결이다. 각555개·551PASS/2SKIP·별도2시험실패(2/7issues), 최종무계측64PASS·3.483초다. 제품/시험영구변경0·계측제거 뒤402개/status동일·문서4개갱신. 새 보호기준은 `/tmp/ploc-p99-return-20261102-final-{hashes.json,status.txt}`다. 다음은 승인 진입 공백/본문 지연과 executor/thread 상태의 직접 연결이며, Git 완료후 구간을 CPU 부하로 세거나 새 근거 없이 최적화/전체PASS 반복으로 닫지 않는다. 기존 승인·단일agent·미커밋/보류/계약을 유지한다.

- **2026-11-02 실제 단계 연결 후 인계:** [정본](../m7-a3-output-validation.md#2026-11-02-남은-p99--실제-git저장-단계-연결). 과거 250.149ms는 미해결이며 제품/시험 영구 변경은 0이다. 보정 관측 p99 67.106/55.064/30.892ms·승인 96건과 Git/준비 큐/journal 단계를 연결했다. 첫 Testing import 계측의 helper 의존성 실패는 무효 분리하고 제거했다. 보정 기본 동시 555개·552 PASS/2 SKIP·부분 stdin 1 issue, 최종 무계측 관련 62 PASS·3.553초다. 다음은 Git 종료 관측 → 결과/cleanup/worker 반환/호출 재개의 경계이며, 새 가설 없이 전체 PASS 반복/최적화를 하지 않는다. [새 인계](MASTER_PLAN.md#새-채팅-인계--p99-실제-단계-연결-후-git-종료재개-경계-2026-11-02)의 보호 402개/status와 기존 계약·미커밋·보류를 유지하며 단일 agent/같은 checkout의 새 local/xhigh 채팅으로 이어간다. 아래는 이전 승인/관측 이력이다.

- **2026-11-02 재개 승인:** 사용자는 남은 p99 조사 착수와 컨텍스트 누적 시 새 채팅 전환을 요청했다. [새 인계](MASTER_PLAN.md#새-채팅-인계--남은-p99의-실제-실행-단계-조사-재개-2026-11-02)를 따라 실제 Git/출력/저장 단계 연결→가설 하나의 관측→근거 있는 최소 수정→회귀/기본 동시 검증을 진행한다. 직전 백업 보호 최종402개/status 직접 일치 확인, 새 요청의 fresh실행/계측/제품·시험 수정0이다. QUALITY-042 시험 수정과 기존 미커밋을 보존하며 과거250.149292ms를 최신 관련PASS로 닫지 않는다. 원래 계약·내구성·보호·단일agent·실제CLI/개인/서비스/비용/Git 보류를 유지하고, 누적 작업 경계라 같은 checkout 새 local/xhigh 채팅으로 넘긴다.

- **2026-11-01 실제 후보/시각 관측 결과:** [정본](../m7-a3-output-validation.md#2026-11-01-남은-p99--실제-초과-로그의-후보-집합과-시각-관측). 기존 출력상123후보와 새 승인96건의 시각을 연결했지만250ms 초과가 재현되지 않아 추가 제품/시험 수정0이다. 새 생산자8 최대에서 교집합112개 중37개가 준비 큐 대기였다는 관측을 과거 실패의 배제 근거로 쓰지 않는다. 계측 제거/402개 동일 확인 뒤 관련62개는파일보호복구1실패3 issues, 별도2개도동일1실패4 issues다. 이 재현 실패와 계측 전체의ctime/FD실패는p99와 분리하며 과거 보호PASS로 현재 실패를 닫지 않는다. 기본 동시PASS 수집/추측 최적화 대신 실제 실행 단계 관측이 남는다. 기존 승인/보류·단일agent·미커밋 보존을 유지한다.

- **2026-11-01 실제 초과 동시 집합 조사 재개:** 사용자가 실제 p99 초과 당시의 동시 시험 집합/구간부터 좁혀 조사→근거가 있으면 최소 수정→회귀/기본 동시 검증을 요청했다. [새 인계](MASTER_PLAN.md#새-채팅-인계--실제-p99-초과의-동시-시험-집합구간-조사-2026-11-01)를 따른다. 보호402개/status 직접 일치 확인 뒤 맥락3개만 갱신했으며 새 fresh실행/계측/수정은 아직 없다.250.149292ms 사건과 수정 전276.333334ms 사건의 코드 상태를 구분하고, 로그 순서를 정확한 승인 지연 구간으로 오인하지 않는다. 기존 실제겹침/작업량/250ms/내구성·미커밋·보류를 보존하고 다른 실패는 분리한다. 누적 작업 경계라 같은 checkout 새 local/xhigh 채팅 생성 뒤 원 채팅은 편집을 멈춘다.

- **2026-11-01 단계 정렬 후속:** [고정 부하 대조](../m7-a3-output-validation.md#2026-11-01-남은-p99--생산자-단계-정렬-대조)의6단계에서 두 runner의 실제 출력/승인 구간이 겹쳤다. 추가 journal8개 부하의 프로세스 배치를 교환했으나 같은 프로세스인 쪽의 일관된 악화는 없었고 p99는10.884~34.887ms였다. 전체 동시 부하/기본 임시 환경의 재현은 아니며250.149292ms 원인은 미해결이다. 제품/시험 변경0·임시시험 제거·보호402개 byte동일 뒤 관련62PASS, 최종기본동시555개·550PASS/실제CLI2SKIP·별도3시험6 issues·79.163초·p9978.867/37.303/50.970ms다. 부분stdin/FD/병렬projection·비교 대기를 별도로 유지한다. [현재 상태](MASTER_PLAN.md#남은-p99--생산자-단계-정렬-대조-후-미해결-2026-11-01)와 원본계약/미커밋/보류를 보존하며, 새 근거 없이 host격리·최적화·기준완화는 하지 않는다.

- **2026-11-01 스레드 상태 후속:** 추가 제품/시험 변경0이다. 일부 긴 인코딩/파일속성 구간에서CPU사용이 적은 동안RUNNING(run queue 포함) 표본을 얻었고, SQL구간에는UNINTERRUPTIBLE 표본도 있었다. 별도 프로세스에도 동시지연이 나타났지만 생산자 단계가 달라 격리 효과를 확정하지 않았다. [새 정본](../m7-a3-output-validation.md#2026-11-01-남은-p99--스택동시-프로세스스레드-상태-대조)·[최신 인계](MASTER_PLAN.md#새-채팅-인계--남은-p99의-스레드-상태-대조-후-미해결-2026-11-01)를 따른다. 과거250.149292ms의 원인과 해법은 여전히 미해결이며 새 근거 없이 최적화/host격리를 추가하지 않는다. 계측 제거 후 관련62PASS, 최종기본동시555개·552PASS/실제CLI2SKIP·별도부분stdin1실패·79.361초·p99105.768/64.575/92.154ms다. 비교/FD/부분stdin/병렬projection 실패를 이번p99와 합치거나PASS로 닫지 않는다. 다음은 단계가 실제 겹치는 작은 대조이며 기존 계약/미커밋/보류를 유지한다.

- **2026-11-01 후속/미해결 경계:** `protectFiles`의 정상 상태 반복 metadata 쓰기만 제거했다. 소유자/권한/identity와 매번 실제 백업 제외 조회·필요 시 복구는 유지한다. 신규 회귀는 원본1 issue RED→관련62 PASS, 최종 무계측 기본 동시555개·553 PASS/실제CLI2 SKIP·81.495초·exit0·p9955.282/98.857/55.103ms다. 그러나 같은 수정의 앞선 무계측 동시에서250.149292ms 초과가 있었으므로 간헐 p99 원인은 미해결이다. [상세 근거](../m7-a3-output-validation.md#2026-11-01-승인-저장-p99-재초과--파일-보호-쓰기-후속)·[최신 인계](MASTER_PLAN.md#새-채팅-인계--파일-보호-쓰기-최소-수정-후-남은-p99-지연-2026-11-01)를 따른다.
- 경과/CPU 차이만으로 filesystem/lock/OS scheduling을 단정하지 않는다. 다음 작은 대조 없이 최적화를 쌓거나 전체 PASS를 수집하지 않는다. 원본 load 기준·내구성·receipt·DB identity·미커밋·실제CLI/개인/서비스/비용/Git 보류를 유지하며, 비교/기타 실패는 별도다. 긴 조사 경계에서 같은 checkout 새 local/xhigh 채팅으로 인계하며 원 채팅은 생성 뒤 편집을 멈춘다. 아래는 착수 전 이력이다.

- 2026-11-01 사용자는 남은 승인 저장 p99 초과부터 조사·최소 수정·회귀/기본 동시 검증을 요청했다. 최신 기본 동시의 생산자1 p99 276.333334ms/기존250ms 초과와 축소2개PASS(38.608542/31.406583/29.498584ms)를 구분한다. 이번 새 요청 뒤 fresh 단독/새 계측/원인/수정은 아직 없다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--승인-저장-p99-재초과-조사최소-수정-2026-11-01)를 따른다.
- 비교 상태 대기 실패는 이번 p99와 분리하고 함께 수정하지 않는다. 이전 QUALITY-038의 단일쓰기·제어우선순위·실제겹침/생산량·250ms·내구성/receipt·DB identity 및 launcher/승인출력/handoff·기존 미커밋/소유자식/FD 방어를 유지한다. timeout/기준 연장·검사 축소·전체 직렬화·무근거 throttle/재전송은 하지 않는다.
- 누적된 조사/수정/전체 검증 경계라 같은 checkout 새 local/xhigh 채팅으로 인계한다. 정확한 사용 비율은 조회하지 못했다. 보호401개 일치·git status 직접 확인 뒤 맥락3개만 변경하며 새 채팅 생성 뒤 원 채팅은 편집을 멈춘다. 새 worktree/전체 fork/병렬 agent·실제 CLI/개인/USB/계정/OS/외부 서비스/비용/Git 게시·비밀값 재조회/재출력 보류를 유지한다.

## QUALITY-040: launcher 준비 실패의 조사·최소 수정 승인과 인계

- **2026-11-01 후속 완료:** 종료 선관측으로 READY는 남고 PGID/identity는ESRCH·exit124/marker0인 경계를 확인했다. 원본 시험1 issue RED·0.064초이며 살아 있는 정체성을 요구하는 제품 방어는 유지한다. timeout 시험을 실제 manifest/FD5/C spawn의 종료→READY→늦은 GO EPIPE·정확124/1회 수거 관측으로 바꾸고 기본 `prepareRegistered`→abandon125/FD0 검사는 유지했다. 시험1·검증문서1·맥락3개만 변경, 제품/timeout/receipt/FD 방어 변경0이다. [상세 근거·검증](../m7-r1-g0-validation.md#2026-11-01-등록-launcher-준비-실패-후속).
- 관련48 PASS·3.544초, 잘못된 exit/READY 임시 변이 각각2 issues RED→원복. 최종 기본 동시553개는549 PASS·실제CLI2 SKIP·별도 p99/비교2실패·97.689초며 대상0.374초PASS다. 별도2개 축소PASS를 전체 동시 통과로 해석하지 않는다. fresh 자연 실패는 비재현으로 구분하고 이전 실패 순간의 syscall을 소급 확정하지 않는다. 기존 미커밋·실제 CLI/개인/서비스/비용/Git 보류를 유지하며 아래 미조사/인계는 이전 이력이다.

- 2026-11-01 사용자는 남은 launcher 준비 실패부터 조사·최소 수정·회귀/기본 동시 검증을 요청했다. 대상은 `registeredGateTimeoutAndClosedGateHaveNoEffect`이며 직전 기본 동시553개에서 readiness/정체성1 issue·0.146초, 축소62개에서는0.089초 PASS다. 새 단독/계측/원인/수정은 아직 없다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--launcher-준비-실패-조사최소-수정-2026-11-01)에 따라 READY·identity·50ms gate 종료·실제 wait status를 구분한다.
- 기존50ms/3초/2초·exit124/125·marker0 기대와 manifest/FD5·UID/inode·소유 child/group/reap/FD·receipt·중복 효과 방어를 유지한다. timeout 연장·검사 축소·전체 직렬화·무근거 sleep/재전송으로 통과시키지 않는다. 기존 승인 출력/p99/handoff/XPC와 별도 비교/FD 실패를 같은 원인으로 합치지 않는다.
- 긴 구현·검증 경계라 같은 checkout 새 local/xhigh 채팅으로 인계한다. 사용 비율은 조회하지 못했고 전체 이력 fork/새 worktree/병렬 agent는 사용하지 않는다. 보호401개 일치 확인 뒤 맥락3개만 변경하며 원 채팅은 생성 뒤 편집을 멈춘다. 기존 미커밋·실제 CLI/개인/USB/계정/OS/서비스/비용/Git 보류·비밀값 재조회/재출력 금지를 유지한다.

## QUALITY-039: 단독 재현된 승인 출력 문제의 조사·최소 수정 승인

- **2026-11-01 후속 완료:** 제공자의 출력 저장→승인 등록은 유지하고 화면 모델의 refresh 중첩/출력 생략·승인 선공개를 수정했다. 각 호출은 새 snapshot을 읽고 해당 sequence까지만 출력 cursor를 전진시키며, 기존4페이지/1MiB 한도에서 승인 선행 출력이 준비된 뒤 공개한다. 취소/실패 복구와 확인된 purge 즉시 반영도 회귀로 고정했다. 제품1·신규시험1·검증 문서1·맥락3개 외 변경0이다. [상세 검증](../m7-a3-output-validation.md#2026-11-01-승인-출력-projection-후속).
- 최종 신규6개 원본 대조는5개 실패/10 issues·purge1 PASS→수정6 PASS다. 기본 동시553개에서 대상 로컬/XPC·신규6개·p99/handoff PASS, 전체548 PASS/실제CLI2 SKIP·별도 launcher1/비교2 실패·96.042초·exit1이다. 축소62개는 앞선3개 PASS/전역FD1 issue, FD 단독 PASS다. release3제품/서명/strict 검증 exit0이며 전체 suite 통과로 표현하지 않는다. 기존 검사·timeout·receipt·소유 자식/FD·미커밋·실제 CLI/개인/서비스/비용/Git 보류를 유지한다. 아래 원인 미확정/인계는 구현 전 이력이다.

- 2026-11-01 사용자는 `approvalProjectionReconnectDoesNotCreateAnotherProviderOrReplayDecision`의 단독 승인 출력 문제부터 조사·최소 수정·회귀와 기본 동시 검증을 요청했다. 최신 단독은 useXPC=false의 `BEFORE_APPROVAL` 관측1 issue/2.037초이고 true는 통과했다. 원인·새 수정은 아직 없다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--단독-재현된-승인-출력-문제-조사수정-2026-11-01)에 따라 frame/저장/승인/projection/관측 경계를 확인한다.
- 이전 p99·handoff·XPC 완료와 모든 미커밋·승인 저장 선행/receipt·중복 효과·소유 자식/FD 방어를 보존한다. 출력 기대·재접속/정확 세션·중복 효과1회 검사를 축소하거나 sleep/timeout·RPC/IPC deadline을 늘리지 않는다. 전체 suite 직렬화·무근거 재전송·별도 실패 원인 합치기를 하지 않는다.
- 긴 조사·구현·검증이 누적된 경계라 사용자의 명시 요청과 프로젝트 규칙에 따라 같은 checkout 새 local/xhigh 채팅으로 인계한다. 정확한 사용량 비율은 조회하지 못했다. 맥락3개만 갱신하고 원 채팅은 새 채팅 생성 뒤 편집을 멈춘다. 실제 CLI/auth/모델·개인 자료/USB/계정/OS/서비스/비용/Git 게시 보류·비밀값 재조회/재출력 금지를 유지한다.

## QUALITY-038: 로컬 설정 확인 뒤 출력 p99 조사·수정으로 진행

- **2026-11-01 후속 완료:** 이벤트 최종 cursor를 기존 쓰기 transaction에서 정해 단일 인코딩/INSERT로 줄였다. 시험 승인은 실제 XPC 제어 우선순위로 맞추되 첫 출력 commit 뒤 다음 chunk부터 측정하고 출력 겹침을 검사한다. 250ms·생산량·승인 수·byte/queue 검사·내구성/receipt/identity·deadline은 유지한다. 원본 단일 쓰기 회귀10 issues RED→신규2개/관련51 PASS, 실제 XPC 승인 경로의 우선순위 변이도1 issue RED→복원 PASS다. [상세 근거](../m7-a3-output-validation.md#2026-11-01-출력-승인-p99-후속).
- 최종 기본 동시547개에서 대상 p99 85.095/137.235/26.207ms·새2개는 PASS이며 전체는539 PASS/실제CLI2 SKIP·6시험10 issues/96.949초·exit1이다. release3제품/앱/helper 서명·strict 검증 exit0. host 격리만의 대조는 실패해 채택하지 않았고, 우선순위만으로 출력 전에 승인32개가 끝나는 거짓 통과도 겹침 검사로 차단했다. 남은 비교/출력 관측·burst·FD·부분 stdin 실패를 별도 유지한다. 특히 승인 출력은 단독 useXPC=false에서1 issue/2.037초로 재현됐으며 다음 조사 후보다. 제품1/시험3/검증 문서1/맥락3개 외 기존 미커밋과 보류 범위를 보존한다.

- 2026-11-01 사용자는 다음 작업 진행을 원했고, 출력에 포함된 로컬 설정값과 현재 운영용 값은 다르다고 확인했다. 이 확인을 따라 보안 재발급 작업을 확대하지 않고 다음 우선순위인 출력 승인 저장 p99를 조사·최소 수정·검증한다. 실제 키 유효성/운영 설정을 외부 호출로 검증한 것은 아니며 비밀값 재출력·키/계정/서버 설정 변경0이다.
- 대상은 `RuntimeOutputLoadTests.approvalCommitsStayResponsiveDuringOneFourEightProducerBursts`다. 최종 기본 동시에서508.201/803.526ms/기존250ms 기준 실패2 issues이고 단독/작은 동시 RED·원인·제품 수정은 아직 없다. [최신 인계](MASTER_PLAN.md#새-채팅-인계--출력-승인-저장-p99-조사수정-2026-11-01)에 따라 경계 관측→작은 회귀→최소 수정→관련/기본 동시/필요한 순차·build를 진행한다. 기존 기준/생산자/검사 축소·timeout 연장·전체 직렬화·무근거 throttle/재전송으로 통과시키지 않는다.
- handoff/이전 XPC 완료 및 모든 미커밋 변경·저장 선행/receipt·중복 효과·자식/FD 방어·실제 CLI/모델/개인 자료/USB/계정/OS/서비스/비용/Git 보류를 유지한다. 긴 세션의 구현·검토가 누적된 경계에서 같은 checkout 새 local/xhigh 채팅으로 인계하며 원 채팅은 생성 뒤 편집을 멈춘다. 정확한 컨텍스트 비율은 조회하지 못했다.

## QUALITY-037: 다음 작업으로 handoff 동시 대기 실패 조사·수정

- **2026-11-01 handoff 수신 수정·관련/대상 기본 동시 검증·release 완료:** 같은 공개 fork/PTY와 TerminalView를 유지하고 앱 내부 `ClaudeTerminalProcess`가 main readiness→nonblocking read를 소유한다. SwiftTerm 캐시/내부 setter·Mirror·의존성/build/DB 변경은 없다. 실제 원본의 격리 worker 회귀1 issue RED→수정 GREEN, 관련25 PASS를 확인했다. 최종 기본 동시545개에서 handoff30.436초/신규10개는 PASS이며 전체는 별도 p992·비교 대기1·승인 출력 관측1 issue/81.129초·exit1이다. 최종 전체 순차542 PASS/실제CLI2 SKIP·별도 승인 출력 관측1 issue/350.078초·exit1, release3제품·앱/helper 서명/strict 검증 exit0이다. 입력 부분 쓰기/resize·EOF/빠른 exit·마지막 drain까지 PID 예약/1회 exit·source 취소 후 FD close·시작 실패/취소/소유 그룹 수거를회귀로 확인했다. 새4MiB 시험은 준비와 지속 수신을 관측하며 전체 byte·양보·종료를 검사하고 총6초 처리량 SLA로 해석하지 않는다. 기존 handoff6초/worker1.5초·읽기 전용/MCP 차단/정확 세션 복귀·기존 미커밋/보류는 유지한다. [최신 구현·검증](MASTER_PLAN.md#handoff-수신--기본-worker-정체-제거와-격리-회귀-2026-11-01)을 따르며 아래 미완료는 구현 전 이력이다.

- **2026-11-01 작은 재현 확보/제품 수정은 미완료:** 명시 gate로 기본 worker8개를 점유하면 Python 출력 완료 뒤에도 기존 SwiftTerm DispatchIO 경로의 화면 전달이 막히는1 issue RED를1.646초/원본 복원 후1.652초로 재확인했다. 같은 gate에서 초기 수신만 readiness→직접 nonblocking read로 바꾼 캐시 prototype은0.206초 PASS다. 별도 기본/높은 우선순위 sentinel의7.831초/약1.5ms 차이도 관측했다. reader QoS만 또는 IO target만 높인 대조는 실패했고 둘 다 높인 PASS도 기본 worker 재개에 의존해 해결로 채택하지 않는다. 제품/시험/의존성 임시 변경은 모두 복원했으며 이번 영구 변경은 맥락3개뿐이다. [최신 근거·다음 경계](MASTER_PLAN.md#새-채팅-인계--handoff-기본-worker-정체의-작은-red직접-읽기-대조-green-2026-11-01)에서 수신 최소 수정·격리된 회귀·관련/기본 동시 검증을 이어간다. 캐시 패치/Mirror/timeout 연장·전체 직렬화·기대 축소·무근거 재전송·원인 없는 transport 전면 교체를 제품 해결로 남기지 않는다.

- 2026-11-01 사용자가 XPC 완료 뒤 다음 작업 수행을 요청했다. 현재 후속 순서의 handoff 대기 실패부터 조사·최소 수정·회귀 검증한다. 사용자 요청이 특정 실패를 직접 지명한 것은 아니며, 남은 handoff/p99/비교 대기 중 문서 순서에 따른 기본 선택이다.
- 최신 기본 동시535개/4 issues에서 handoff는17.575초 뒤 timeout1 issue, 전체 순차에서는4.650초 PASS다. 어느 provider/구현·검토·수정 단계의 대기인지 아직 미확정이다. [현재 인계](MASTER_PLAN.md#새-채팅-인계--handoff-동시-대기-실패-조사수정-2026-11-01)에 따라 단독/최소 동시 재현과 실제 호출 흐름을 확인한 뒤 수정한다. 기존6초 대기·RPC/IPC deadline 연장/전체 직렬화/검사 축소/실패 은폐로 해결하지 않는다.
- 누적 구현·검증의 작업 경계에서 사전 허용된 같은 checkout 새 local/xhigh 채팅에 인계한다. 기존 미커밋 변경·XPC 완료/방어와 실제 CLI/모델/개인 자료/USB/G6/OS/서비스/비용/Git 게시 보류를 유지한다. p99/비교 상태 대기는 별도 원인으로 남긴다. 새 재현·제품 수정은 아직 없다.

- **2026-11-01 조사 후속/미완료:** 임시 계측 전체535개에서 Codex→Claude 읽기 전용 검토 출력 대기의 timeout, Runtime+대상236개에서 Claude 원 세션 수정 출력 대기의 timeout을 재현했다. 별도236개 대조는 합성 자식 print 완료→SwiftTerm 읽기 콜백 약5.347초 지연을 확인했다. queue/DispatchIO의 정확한 정체 위치와 원인은 미확정이다. 부분18/37/61/63/103개와 유휴 대조는 통과했으며 이것을 해결로 보지 않는다. 모든 임시 제품/시험 계측은 원본 복원, 보호397개 일치와 원본 단독1 PASS5.075초를 확인했다. 이번 영구 변경은 맥락3개뿐이고 새 local/xhigh 채팅으로 이어간다. [현재 조사와 로그](MASTER_PLAN.md#새-채팅-인계--handoff-출력-전달-지연-경계-확인원인-미확정-2026-11-01)를 따르고, timeout 연장·검사 축소·무근거 재전송·전체 직렬화·원인 없는 transport 교체로 통과시키지 않는다.

## QUALITY-036: XPC connectionLost 조사·수정 승인과 인계

- 2026-11-01 사용자는 남은 동시 실패 중 XPC connectionLost부터 조사·수정하고 필요하면 새 세션에 인계해 이어가도록 요청했다. drain/snapshot의 정확한 실패 호출·단독/최소 동시 RED·원인·최소 수정·회귀를 진행한다. projection의 권한/빈 model 증상과 동일 원인인지는 미확정이며 부하/고정 deadline만으로 원인을 단정하지 않는다.
- [최신 인계](MASTER_PLAN.md#새-채팅-인계--xpc-connectionlost-조사수정-2026-11-01)를 따른다. timeout 연장·검사 축소·전체 suite 직렬화·무근거 재전송·거짓 drain ACK로 통과시키지 않는다. continuation 정확히1회 완료·late reply/cancel/disconnect·명령ID/epoch/lease/receipt·소유 자식/FD 수거를 유지한다.
- 같은 checkout/미커밋 Happy·모바일·DB·burst·Claude 수정을 보존한다. 누적 조사 경계에서 새 local/xhigh 채팅을 만들고 원 채팅은 편집을 멈춘다. 전체 fork·새 worktree·병렬 agent·Git 게시0, 실제 CLI/auth/모델·개인 자료·USB/G6·계정/OS/서비스/비용·배포 보류를 유지한다. 이 승인 뒤 새 XPC 재현/제품 수정은 아직 없다.

- **2026-11-01 조사 후속은 미완료:** 초기 대상만 순차/동시 PASS, Runtime/비교 부하에서 XPC deadline을 재현했다. 동기 비교 Git fixture가 caller actor를 막는 결정적 실제 XPC RED를 확인하고 테스트5개에 비동기 준비 후보/회귀를 남겼다. 현재 집중64개는 PASS지만 기본 동시 전체의 XPC는 남아 전체 해결로 승인·완료하지 않는다. fixture4개 생명주기 제한 대조도 해소하지 못해 제거했다. 임시 제품 계측은 원본 복원했으며 snapshot 조회/인코딩 약5ms 뒤 콜백8초 지연은 관찰로만 남긴다. [현재 인계](MASTER_PLAN.md#새-채팅-인계--xpc-후속-fixture-후보는-집중-통과전체-미해결-2026-11-01)에 실제 로그·실패 접근·남은 검증을 기록하고 같은 checkout 새 local/xhigh 채팅으로 계속한다.

- **2026-11-01 추가 후속도 미완료:** 기본 QoS21에서 server send 뒤 client reply/deadline이 약21초 지연된 것을 확인하고 RuntimeXPCClient/SpikeClient의 송신·기존 deadline을 userInitiated queue로 옮겼다. gate 자체3초가 false/error drain을 만드는 별도 시험 경합은 명시 release 신호로 고쳤다. 원본 새2회귀/4 issues RED→수정 뒤2 PASS, 관련39 PASS다. 계측 없는 기본 동시530개/8 issues에서 bootstrap/drain/큰 snapshot은 PASS지만 projection integrate가 남는다. 전체 순차는528 PASS/실제CLI2 SKIP·실패0·exit0이고 release3제품·앱/helper 서명/strict 검증도 exit0이다. 같은 execute의 서버 처리 약3.147초가3초 deadline을 넘는 계측을 확보했으며 단순 콜백 지연으로 합치지 않는다. [현재 결과와 남은 경계](MASTER_PLAN.md#xpc-후속--qosdrain-gate-회귀-통과-긴-execute-미해결-2026-11-01)를 따른다. timeout/방어/기대값은 유지하고 긴 작업의 durable receipt/완료·shutdown 경계를 다음 최소 단위로 검증한다.

- **2026-11-01 긴 execute 대상 수정·회귀 검증 완료:** 실제 Git config FIFO의 원본 connectionLost RED 뒤, 기존 XPC execute가 호환 `RuntimeHost.accept`를 통해 병렬 durable 접수만 응답하도록 좁혔다. 로컬 execute의 완료/원래 오류/실제 Git 취소는 보존한다. owner Task와 engine reservation이 결과 저장까지 자원을 유지하고 pending archive/종료를 거절한다. 기존 queryReceipt로 완료를 확인하며 optional receipt.failure로 후발 오류를 보존한다. 새 wire operation/DB migration·timeout 연장/재전송은 없다. 새5개/관련61개는 PASS이고 기본 동시535개/4 issues에서 대상 XPC는 PASS다. 별도 handoff/p99/비교 대기는 미해결이다. [최신 구현·검증](MASTER_PLAN.md#xpc-후속--긴-병렬-명령의-접수완료-분리-2026-11-01)에 원본 RED/취소 변이 RED→최종 GREEN·전체 순차533 PASS/실제CLI2 SKIP·실패0·380.359초·release3제품/앱/helper 서명/strict 검증 exit0과 보호 기준을 기록했다. 보호397개 중 실제 의도 파일12개+기존 iOS DTO 링크1만 변경됐으며, 기존 미커밋 변경/보류 조건과 전체 동시의 별도4 issues는 유지한다.

## QUALITY-035: Runtime Claude staleRevision 조사·수정 승인과 인계

- 2026-11-01 사용자는 남은 Runtime Claude staleRevision부터 원인 조사·수정하고, 필요하면 새 세션에 인계해 계속하도록 요청했다. `ClaudePTYTests.exactResponseCursorExcludesOldAndSidechainMessages`의 단독 RED·정확한 거절 지점/원인·최소 수정·회귀 검증을 진행한다. snapshot→명령 생성→execute 사이 revision 변경은 가설이며 제품의 정상적인 stale 거절과 테스트 경합을 구분한다. revision/lease/sequence/receipt·중복 효과 방어를 약화하거나 무근거 재전송하지 않는다.
- [최신 인계](MASTER_PLAN.md#새-채팅-인계--runtime-claude-stalerevision-조사수정-2026-11-01)를 따른다. 같은 checkout/미커밋 변경을 보존하고 새 local/xhigh 채팅 생성 뒤 원 채팅은 편집을 멈춘다. fork·새 worktree·병렬 agent·Git 게시0, 실제 CLI/모델·개인 자료·USB/G6·계정/OS/서비스/비용 보류를 유지한다. 사용자 모델 비교 질문은 원 채팅이 공식 문서 기반으로 답하며 비교 요청만으로 모델을 바꾸지 않는다.
- **원인/수정 확인:** cursor와 lease 첫 입력의 expected5/current6을 계측했다. 준비 상태 뒤 지연 UTF-8 출력이 revision을 증가시키므로 제품의 stale 거절은 정상이다. 제품 방어는 그대로 두고 같은 fixture를 쓰는 정상 입력/resize/저장 실패 시험만 출력 완료 관측 뒤 snapshot을 얻는다. 새 파일 신호 회귀로 snapshot 뒤 출력을 강제해 stale 거절/receipt 없음/키 효과0/sequence 미소비와 새 정상 명령의 정확히1회 효과를 확인했다. 관련32개와 원래 재현 대상/새 회귀10회 모두 통과, 전체 순차525 PASS/2 SKIP·실패0이며 기본 동시에서도 ClaudePTYTests 전체 통과다. 전체 동시의 별도12 issues는 미해결로 남긴다. [최신 결과](MASTER_PLAN.md#runtime-claude-stalerevision--출력-경계-동기화-2026-11-01)에 명령·로그·한계를 기록한다.

## QUALITY-034: burst/PTY 동시 출력 실패 조사·수정 승인

- 2026-11-01 사용자는 남은 동시 실패 중 burst/PTY부터 원인 조사·수정하고 필요하면 새 세션에 인계해 계속하도록 요청했다. 이전 검토만의 범위를 넘어 재현·최소 수정·회귀 검증을 진행한다. DB identity 완료분과 기존 미커밋 Happy/모바일 변경은 보존한다.
- [최소 인계](MASTER_PLAN.md#새-채팅-인계--burstpty-동시-출력-실패-조사수정-2026-11-01)로 착수했다. 당시 원인은 미확정이었다. token의 느린 증가·MainActor의 fixture sleep·PTY 화면 미관측을 각각 관찰로 남기고, 단독/동시 재현과 출력/완료 경계를 확인한 뒤 수정한다. timeout 연장·검사 축소·전체 직렬화만으로 해결하지 않는다.
- 같은 checkout에서 pipe bytes/준비 알림을 분리해 기존12MiB 예산 안에 배치하고32프레임마다 양보했다. 인위적인 MainActor sleep의 검증은500개 전량 대기 뒤 비동기 느린 소비로 옮기고, 실제 RPC500개 순서/승인/완료/EOF는 기존5초 조건으로 별도 보존했다. 32개 이후 유실 변이는3조건 RED, 복원 뒤 대상 GREEN이며 기본 동시 전체2회에서도 burst/PTY는 PASS다. PTY 고유 실패는 새로 재현하지 못해 terminal 제품 코드는 유지하고 화면 보존 회귀만 강화했다. 전체 동시는7/15 issues로 계속 실패하며 이를 해결 완료로 확대하지 않는다. 전체 순차523 PASS·2 SKIP·별도 Runtime Claude staleRevision1실패이며 해당 경로 단독에서도 재현됐다. release3제품/앱/helper 서명·strict 검증은 exit0이다. 명령/로그는 MASTER_PLAN 최신 기록을 따른다.
- 새 local/xhigh 채팅 생성 후 원 채팅은 편집을 멈춘다. 실제 CLI/모델·개인 자료·USB/G6·계정/OS/서비스/비용·Git 게시 보류는 유지한다.

## QUALITY-033: 전체 재검토 뒤 저장소 경로 교체 회귀 우선

- 2026-11-01 사용자 요청으로 현재 코드·미커밋 변경·과거 검증을 대조하고 기본 동시 Swift를 다시 실행했다. 523개 집계·17 issues·exit1이며 기존 DB 교체 거절 실패가 재현됐다. 전체 실패를 부하만의 문제로 확정하지 않는다.
- journal의 열린 저장소와 현재 경로 identity 불일치를 재현하고 최소 수정하는 단위를 우선했다. 같은 경로·권한이어도 다른 파일은 기존 DB가 아니다. public API/schema·배타 lease·provider/launcher·mobile·build/CI·제품 timeout은 바꾸지 않는다.
- 부하 없이 상위 폴더 교체의 읽기/접수 차단 누락을 7 issues로 재현한 뒤 root/main DB의 device/inode를 고정하고 SQL 실행/준비·파일 보호 직전에 재검사하도록 수정했다. SQLite가 재생성하는 WAL/SHM identity는 고정하지 않는다. 집중 2개/새 시험 6조건·전체 순차 522 PASS/2 SKIP·release build/서명 exit0과 기본 동시의 DB 회귀 통과를 확인했다. 남은 동시11 issues는 미해결이다. 경로 관측을 모든 filesystem 동시 변경의 원자적 차단 증명으로 확대하지 않는다.
- 이전 Happy 구현 승인을 다시 요청하지 않는다. 실제 CLI G-P/모델·가치 실험과 USB 시험의 명시 보류, 개인 자료·계정/서비스/OS/비용·Git 게시 경계는 유지한다. 상세 현재 상태와 검증은 [MASTER_PLAN](MASTER_PLAN.md#현재-정본--재검토와-다음-작업-2026-11-01)을 따른다.

## REMOTE-032: 승인 대기 정체의 새 세션 조사·수정

- 2026-10-30 최신 사용자 응답 “지금은 USB 시험을 보류할게”에 따라 물리 시험은 명시 재개 전까지 보류한다. 연결 대기는 즉시 중단했으며 새 물리 계측/호스트는 실행하지 않았다. 기존 합성 검증·준비한 시험과 원인 미확정 상태는 보존한다.
- 후속 조사: [새 합성 결과와 실기 제한](../m7-mobile-workspace-g6-validation.md#승인-대기-정체-조사--2026-10-30-후속)을 기록했다. 같은 authority/전체 키에서는 등록 승인 직후 권한0도 approved이며 권한 추가/제거가 이를 pending으로 바꾸지 않았다. 최초 native 정체는 재현하지 못해 제품 코드를 바꾸지 않는다. 새 물리 ViewModel5조건은 APK 컴파일만 확인했고 USB 재분리로 미실행이다. 시험/runner·현재 동작 확인과 원인 수정 완료를 구분하며 안정적 연결 뒤 이어서 확인한다.
- 2026-10-30 사용자 요청 “좋아 1번부터 새 세션에서 작업해줘”는 직전 제안1번인 **Mac은 등록 완료인데 phone은 승인 대기인 현상**의 원인 조사와, 재현한 원인에 필요한 최소 수정/회귀 검증의 승인이다. 다른 G6 확대/실제 모델·개인 프로젝트·OS 설정·Git 게시 승인은 아니다.
- [G6 관찰 정본](../m7-mobile-workspace-g6-validation.md)의 정체→새 QR 재스캔 복구는 원인 확정/수정 완료가 아니다. 수명·취소·승인 조회·조회 권한 저장 타이밍을 근거로 검증하고, 근거 없는 자동 승인/재전송·deadline 연장·권한 완화로 우회하지 않는다.
- 같은 checkout/local·현재 모델·xhigh 새 채팅으로 문서 경로와 요청만 전달한다. 원 채팅은 인계 뒤 편집을 멈춘다. 기존 미커밋 모바일 시험/문서와 별도 Happy 계획을 보존한다. 새 worktree/fork/병렬 agent는 요청하지 않았다.

## HARNESS-031: Happy 제안의 Claude 검토와 비교 기능 계획 인계

- 2026-10-30 Happy 최종: **T0~T8 구현·무모델 검증 완료**. [최종 기록](../happy-comparison-validation.md)의 전체 Swift521 PASS·실제CLI2 SKIP·실패0(523개 집계, 292.292초)·마지막 UI Workspace18개 통과, release build/서명과 합성 native를 확인했다. 읽기 위치·⌥ 후보 전환·⌘F 실제 검색·인용 focus/높이·200%·긴 이력·손상 차단/read-only Quit를 마쳤다. 설치 CLI G-P/실제 모델·가치 실험은 별도 미입증·미승인으로 차단하며 구현 승인을 다시 요구하지 않는다. 기본 동시 실행17 issues는 후속 안정성 이슈로 남기고 순차 통과와 구분한다. 기존 모바일/G6·USB/개인/OS/비용/Git 보류와 보호10개 hash를 유지한다. 아래 단계별 ‘미완료/인계’는 당시 이력이다.

- 2026-10-30 Happy 최신: [T7 주요 구현·검증](../happy-comparison-validation.md)으로 단일 owner/UI·실제 source drift·판단 미확인 잠금/저장 확인·손상 기록의 안전 열람·Quit 합산·비교 읽기 전용/native fixture를 연결했다. 비교 집중104개·기존 화면39개·실제 fixture 생성1개 통과다. **T7 잔여 keyboard/읽던 위치/인용 UX와 T8 전체 Swift/build/native/README/롤백은 남아 있으며** [최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t7-잔여-uxt8-최종-검증-2026-10-30)에서 이미 승인된 작업을 끝까지 계속한다. 설치 CLI/G-P·개인/모바일/G6/OS/비용/Git 보류는 유지한다.

- 2026-10-30 최신: [T6 실제 구현·검증](../happy-comparison-validation.md)으로 synthetic-v1 비교 provider·installed G-P 차단·allowlist protocol/usage/시간·hash 기반 claims 저장을 추가했다. 전체 비교 집중83개·기존 provider/등록/정책30개 통과다. 설치 CLI 지원/빈 cwd 증거는 미검증·기본 drift는 unavailable이며 [최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t7t8-순차-구현-2026-10-30)로 **이미 승인된 T7~T8 UI/실제 drift/Quit/read-only·전체 검증**을 이어간다. 기존 경계·실제 모델/개인/모바일/OS/비용/Git 보류를 유지한다.

- 2026-10-30 최신: [T5 비교 엔진·취소·재시작/판단 API](../happy-comparison-validation.md)를 구현했다. 선행 process intent·양쪽 사전 gate·동일 ID 효과0·취소/timeout/UNKNOWN·양쪽 drain·disk-only 재시도와 실제 allowlist 자식 수거를 검증했다. engine29+Core/sidecar40=69개와 기존 경계15개 통과다. [최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t6t8-순차-구현-2026-10-30)로 **승인된 T6~T8 전체 구현**을 이어간다. 실제 provider/UI/전체 Swift/build/native는 미완료이며 기본 source drift는 unavailable, 실제 G-P/모델·개인/모바일/Git 보류는 유지한다.

- 2026-10-30 최신: [T4 sidecar/receipt/원문 보존의 실제 구현·검증](../happy-comparison-validation.md)을 완료했다. 기존 private bundle load/copy 재사용·단일 writer·원자 control·이전 control hash/저장만 재시도·sticky storageBlocked·descriptor 기준 저장을 추가했다. Core27+store13=40개와 기존 등록/저장/lease13개 통과다. [최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t5t8-순차-구현-2026-10-30)로 **이미 승인된 T5~T8 전체 구현을 계속**하며 추가 구현 승인/외부 재검토를 반복하지 않는다. T4만 완료됐으며 실제 G-P/모델·개인/모바일/Git 보류는 유지한다.

- 2026-10-30 최신: 승인된 T2 committed allowlist 입력/private bundle와 T3 strict 응답·byte 인용·위치 정렬을 구현했다. [실제 검증](../happy-comparison-validation.md)의 집중26개·기존 수집/lease23개(sandbox 밖 합성)가 통과했고 보호10개/T1 2개 hash 변경0이다. [최신 최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t4t8-순차-구현-2026-10-30)로 T4~T8 전체 구현을 계속한다. 전체 제품 완료/실제 G-P 통과가 아니다. 같은 checkout/local·현재 모델·xhigh/순차·개인/실모델/모바일/Git 보류를 유지한다.

- 2026-10-30 최신: [v3 실제 원문](../happy-comparison-ui-ux-claude-v3-review.md) PASS·필수7건 해소·착수 차단 없음을 확인했다. [검증](../happy-comparison-validation.md)의 T0/T1(신규 모델/digest/상태·집중6개 RED→GREEN)만 완료했고 T2~T8은 미구현이다. [최신 최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-t2t8-순차-구현-2026-10-30)에 따라 승인된 구현/합성 검증을 같은 checkout 새 local/xhigh 채팅에서 계속한다. 실제 G-P/모델·모바일·개인 자료·Git 보류는 유지한다.

- 2026-10-30 후속: v2는02:40 KST 이후 동일 패킷으로 정상 종료/NEEDS_CHANGES·Bridge completed. [원문](../happy-comparison-ui-ux-claude-v2-review.md)의 필수7건을 기술 계약과 대조해 [설계v3](../happy-comparison-ui-ux-design.md)에 명확히 했고 집중 재검토 중이다. [실제검증](../happy-comparison-validation.md)·기존 Swift baseline416개 집계 통과/실제CLI2 skip과 제품 미착수를 구분한다. 기존 UNKNOWN/quote mismatch/Quit·G-P 차단 계약은 유지한다.

- 2026-10-30 [UI/UX설계v2](../happy-comparison-ui-ux-design.md)·[Claude1차 원문](../happy-comparison-ui-ux-claude-review.md)·[반영/실제 검증](../happy-comparison-validation.md)을 작성했다.1차 NEEDS_CHANGES를 원 기술 계약에 대조해 필수 모호함을 닫았다. v2 재검토는 구독 한도로 미실행·02:40 KST reset 보고이며 [새 최소 인계](MASTER_PLAN.md#새-채팅-인계--happy-설계-재검토-후-구현-2026-10-30)에서 재검토 뒤 이미 승인된 제품 구현·합성 검증까지 계속한다. 제품은 아직 미착수다. 한도 우회를 위한 모델/API/계정 변경0, 실제 CLI·G-P 미검증 실행 차단은 유지한다.

- 2026-10-30 최신 추가 지시 **“그리고 설계결과를 claude에게 검토받은 뒤 구현하는걸로 하자”**로 승인 범위를 갱신한다. [UI/UX 설계](../happy-comparison-ui-ux-design.md) → Claude 검토 → 필수 반영/필요 시 재검토 → 제품 구현·무모델 합성 검증까지 진행한다. [단계별 실제 기록](../happy-comparison-validation.md)을 남긴다. 새 공유 가능 설계/합성 시안/공개 링크/최소 계약만 외부 검토하며 내부 문서 전체·개인 원문/DB/로그/계정·모바일 자료는 자동 첨부하지 않는다. G-P 미검증 실제 전송 차단, 기존 lease/journal/mobile 경계와 모델/개인 프로젝트/비용/Git 보류는 유지한다. 아래 구현 미승인은 추가 지시 이전 상태다.

- 2026-10-30 사용자 후속은 관련 서비스 UI/UX 조사와 Ploc 비교 기능의 상세 화면 설계다. [MASTER_PLAN의 새 UI/UX 인계](MASTER_PLAN.md#새-채팅-인계--happy-uiux-조사상세-설계-2026-10-30)를 따른다. `docs/happy-comparison-ui-ux-design.md`로 조사 근거/실제 동선/상태/판단·접근성을 구체화하며 제품 구현/모델 실행 승인은 아니다. 기존 기술 계획·G-P·별도 모바일 변경을 보존한다.

- 2026-10-30 후속 [상세 계획](../happy-comparison-implementation-plan.md) 작성: 계획 기본값은 committed allowlist 불변 묶음·후보 tool0·별도 sidecar/엔진·사람 판단으로 종료다. 기존 배타 lease/public protocol/journal·모바일 gate는 유지한다. 설치 CLI의 tool0/지침/유효 설정 증거(G-P)는 미통과이며 구현/실제 비교 승인은 여전히 없다. 실패/취소/UNKNOWN·인용 대조·T0~T8·합성/실제 gate·롤백을 계획으로 구체화한 것이다.

- 2026-10-30 사용자는 Happy 벤치마킹 제안을 Claude에게 검토받아 의견을 취합한 뒤 새 세션에서 상세 구현 계획을 작성하도록 요청했다. 구현 승인은 아니다. [취합·로컬 근거·인계](../happy-harness-review.md)·[원문](../happy-harness-claude-review.md)이 정본이다.
- Bridge `b2c7c993-8af6-40b1-9bb3-694d5d8dfdc4`·실제 Claude 기본 모델 `claude-opus-5-5`/xhigh·1turn/도구0/exit0/completed를 확인했다. 내부 문서 첨부는 자동 승인 검토에서 거부되어 전송하지 않았고 승인된 직전 제안/공개 링크만 도구 없이 검토했다. 코드 적합성은 Codex 로컬 정적 대조와 구분한다.
- Claude NEEDS_SCOPE_CHANGE를 반영한 계획 기본안은 **동일 질문·후보2+사람 비교**다. 자동 평가자/의미 병합·추가 요약·수정 실행·모바일·경험 자동 승격·범용 workflow는 후속이다. 후보의 원문/출처/기계 인용 일치와 주장 진실성·사용자 선택을 분리한다.
- 기존 review도 배타 WorkspaceLease를 잡고 Git fingerprint는 불변 snapshot이 아니다. 새 계획의 첫 gate에서 입력 구체화/권한/dirty·제외·크기·외부 변경·provider capability를 결정한다. lease 완화·자동 kill/재전송·기존 journal/개인 기록 자동 이전을 전제하지 않는다.
- 같은 checkout/local·현재 모델 유지·thinking xhigh의 새 채팅으로 문서 경로와 요청만 인계한다. 전체 대화 fork/새 worktree/병렬 agent는 요청하지 않는다. `docs/happy-comparison-implementation-plan.md`를 작성하며 제품 구현·실제 모델 비교/개인 데이터·G6·Git commit/push/PR·배포를 실행하지 않는다. 별도 모바일 실기 작업과 기존 미커밋 변경은 보존한다.

- 2026-10-29 Phase0 구현 고정: [API·quota·오류·manifest 계약과 실제 시험](../m7-mobile-workspace-phase0-contract.md). 224/32 threshold를 채택하며 무제한 응답은 보장하지 않는다. body 이전 admission 거절과 transaction 실패를 구분한다. root/standalone compile·Swift8/JVM3 통과 뒤 병렬 worker3개에 독점 소유권을 넘겼다. 이후 구현/결과는 REMOTE-029를 따른다.

## REMOTE-030: checkpoint commit과 연결된 물리 Android G6 재개

- 후속 실제 결과: checkpoint `6007894`를 확인하고 [물리 G6 기록](../m7-mobile-workspace-g6-validation.md)의 합성 LAN 계측2·권한·새 프로세스 receipt 조회 복구·공유OFF/재시작/회수를 통과했다. 기존 emulator-only 방어를 유지하고 별도 opt-in 물리 runner를 추가했다. native 카메라 스캔·재스캔 뒤 목록 이동·Mac 최종 조회·회수 뒤 phone 차단·native 재시작OFF/정상Quit를 확인했다. 첫 승인 대기 정체의 원인은 미확정이며 실제 CLI/모델·개인 프로젝트와 G6 전체 완료로 확대하지 않는다. 이후 코드/문서는 추가 commit하지 않는다.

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
