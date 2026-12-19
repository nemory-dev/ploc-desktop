# Workflow MVP 성과 측정과 비교 실험

> 작성: 2026-12-06 · 상태: 측정 설계. 실제 측정 데이터·기준선·개선율은 아직 없다.
> 목적: 제품 개선 판단과 재현 가능한 포트폴리오/홍보 근거. 예상 효율을 실제 성과처럼 만들지 않는다.
> 2026-12-06 Claude 문서 검토를 반영했다. 정적/합성 구현은 승인됐으며 실제 비교 실험·추가 모델 smoke는 별도 경계다.

[제품 설계](workflow-mvp-design.md) · [구현 계획](workflow-mvp-implementation-plan.md)

## 1. 답하려는 질문과 평가 단위

1. 동일한 품질 기준에서 사람이 실제로 투입한 시간이 줄었는가?
2. 계획·검토·수정·회고까지 포함한 모델 입력 사용량이 줄었는가? 무엇을 줄였는가?
3. 결과가 정해진 요구를 만족하고, 사용자가 결과와 작업 방식을 받아들일 만했는가?

성과 단위는 세션 수나 잘게 나눈 단계 수가 아니라 **사용자가 맡긴 작업 목표**다. 하나의 작업에 속한 계획/구현/Claude 검토/재시도/통합/회고의 사용량과 사람 시간을 연결한다. 실패·취소·중단·기한 초과 작업도 비교군의 분모와 투입량에서 제거하지 않는다.

| 단위 | 정의 |
| --- | --- |
| study | 사전에 고정한 비교 목적·조건·산식·평가 기준·종료 기준 |
| trial | 한 조건에서 수행하는 사용자 목표 하나. 시작 전 조건에 배정 |
| block | 난이도·저장소·사용자·모델 조건을 맞춘 묶음. 여러 프로젝트 병렬 실험은 두 작업을 한 묶음으로 취급 |
| attempt | trial 안의 개별 모델 실행/재시도. 독립된 실험 표본으로 세지 않음 |
| accepted | 기한 안에 사전 정의한 요구·고정 검증·사람의 수용 기준을 모두 충족한 결과 |

업무의 `합치기 승인`, Claude의 `지적 없음`, 프로세스 exit 0은 평가의 `accepted`를 대신하지 않는다. 최종 평가의 테스트/평가표는 실행 전에 고정하고 워커가 변경한 테스트와 별도로 보존한다.

## 2. 핵심 지표 3개

조건 c의 모든 배정 trial 집합을 T_c, accepted 수를 A_c로 둔다. 각 trial의 h_i는 사람 투입 분, u_i,p는 제공자 p의 중복 제거된 전체 입력 토큰이다. 모든 합에는 실패/수정/취소의 소모분도 들어간다.

| 지표 | 정의와 산식 | 출처 / 의미 / 한계 |
| --- | --- | --- |
| **K1. 검증 완료 1건당 사람 투입 시간** | H_c = Σ(h_i, i∈T_c) / A_c, 단위 분/건. 모든 trial의 분/건과 합계도 함께 표시 | 양쪽 조건에 동일하게 쓰는 시작/중지 타이머와 사용자 보정. 요구 작성·계획/권한/merge 판단·문제 해결·수동 코딩·검증·회고 수정 포함. 앱을 보고 있던 시간은 대체 지표일 뿐 |
| **K2. 기한 내 검증 완료율** | Q_c = A_c / count(T_c). 분자/분모를 함께 표시 | 고정 요구/테스트·평가표·artifact digest. 미완료·취소·검증 실패는 0, 평가 자료 누락은 판정 미확인으로 남기고 성공에 포함하지 않음 |
| **K3. 검증 완료 1건당 전체 입력 사용량** | C_c,p = Σ(u_i,p, i∈T_c) / A_c, 제공자별 토큰/건 | 계획·검토·구현·실패·수정·회고 포함. provider 원본 usage가 완전한 비교에 한해 개선율. 입력을 덜 줘 품질이 하락한 경우 개선 성공으로 해석하지 않음 |

- K1/K3 감소율 = `100 × (기준 조건 값 − MVP 조건 값) / 기준 조건 값`. 음수는 악화다. 기준 값이 0이거나 accepted 0건이면 비율은 `계산 불가`로 표시하고 원래 합계·건수를 보여준다.
- K2 차이는 `(Q_MVP − Q_기준) × 100` **퍼센트포인트**로 보고한다. 완료율 차이를 시간 개선율과 혼합하지 않는다.
- 집계는 원래 분자/분모에서 재계산한다. 프로젝트별 비율의 단순 평균이나 중앙값의 평균을 전체 수치로 쓰지 않는다.
- 각 trial의 원래 값·조건별 중앙값/사분위 범위·전체 범위를 보조로 제공한다. 성공한 작업만 비교한 값은 별도 탐색 결과로 표시한다.
- 제공자별 tokenizer/usage 의미가 달라 우선 Codex/Claude를 분리한다. 동일 제공자 조합·모델 조건의 합계는 `제공자 보고 입력 토큰 합계`로만 표시하고 단일 context window 점유율로 해석하지 않는다.
- accepted 여부의 기한과 비용 집계 종료를 구분한다. 기한 후에도 발생한 종료 처리·회고·정리의 사람 시간/모델 소모는 같은 trial에 귀속한다. 모든 관련 실행 종료와 usage 정산 전 값은 예비 집계다. 기한 초과 뒤 새 구현을 자동 계속하지 않으며, 뒤늦은 성공을 기한 내 완료로 바꾸지 않는다.
- 동시 프로젝트 비교의 주 K1은 `Σ(block의 중복 없는 사람 시간) / Σ(block의 accepted 수)`다. block 사람 시간은 trial 전용 구간 합과 공통 조정 구간을 각각 한 번만 더한다. trial별 h_i에는 사전 고정한 동일 배분으로 공통 시간을 나눠 넣어 두 산식이 같은 총합이 되게 하며, 배분값은 보조 자료로 표시한다. block의 시간과 배분한 trial 시간을 다시 더하지 않는다.
- K2 분모에는 미확인 평가도 남는다. `accepted / 전체 배정 N`과 `검증 실패·취소·기한 초과 n, 판정 미확인 n`을 병기한다. 미확인을 사실상의 결함으로 확정하지 않으면서 성공에는 포함하지 않는다.

## 3. 만족도·원인 진단·품질 보호 지표

핵심 3개를 하나의 종합 점수로 합치지 않는다. 다음 항목은 원인 설명과 품질 보호를 위한 보조 지표다.

| 항목 | 수집/표시 방식 | 사용 시 주의 |
| --- | --- | --- |
| **결과 만족도** | 작업 평가 때 1~5점: 1 사용 불가, 2 큰 수정 필요, 3 상당한 보완 후 사용 가능, 4 작은 보완 후 사용 가능, 5 원하는 수준으로 바로 사용. 중앙값·분포·응답 n/대상 N | 자기 보고이며 완료율과 별개. 미응답은 0점 아님. 개발자 본인 평가는 일반 사용자 만족도 아님 |
| **관리 부담** | 같은 시점 1~5점: 1 매우 낮음~5 매우 높음. `다음 유사 작업에 다시 사용하겠는가: 예/아니오/판단 보류` | 만족도에 대한 보조 해석. 설문 선택 여부로 실행 종료를 막지 않음 |
| 실제 경과 시간 | 목표 입력 시작→기한 내 평가 가능한 결과, 계획/승인 대기 포함. 기한까지 미완료는 미완료로 표시 | 완료 작업만의 속도와 전체 완료율을 함께 제시. 에이전트 병렬 실행 시간을 합해 벽시계 시간으로 쓰지 않음 |
| 사람의 개입·전환 | 질문 응답, 승인, 수동 수정, 맥락 재설명, 세션 직접 열기. UI 이벤트와 수동 기록을 구분 | click 감소가 사고 시간 감소를 증명하지 않음. OS 전체 창/키보드 감시 없음 |
| 맥락 구성 | 앱이 추가한 입력의 UTF-8 bytes, 근거 수, 지침 버전, 반복 block bytes, 생략/필수 제약 누락 | 전체 모델 입력 토큰과 다른 범위. 반복이 필수 지침이거나 cache 활용일 수 있어 중복 자체가 오류는 아님 |
| 재작업 | 검토 보완 회수·테스트 실패·사용자 수정 분, 단계별 실패 이유 | 작은 단계로 쪼개서 횟수를 부풀릴 수 있으므로 목표당 집계 |
| **결과 품질 보호** | 기한 평가의 중대 결함 수와 동일 7일 관찰창의 추가 회귀·재오픈 수. 관찰이 덜 된 결과는 미성숙 | 중대: 데이터 손상/권한 위반/핵심 요구 실패 등 사전 기준. 0건 관찰은 무결함 보장 아님 |
| **비용·신뢰 보호** | 출력 토큰·provider 보고 비용/추정 비용, 한도 중단, 중복 외부 효과·잘못된 승인 대상·근거 손실 | 구독료·API 환산 추정·실제 청구액 분리. 안정성 오류가 있으면 효율 수치만으로 출시 판단하지 않음 |

현재 목표는 개선율 수치를 정하는 것이 아니라 계측 완전성과 비교 가능성을 확보하는 것이다. `30% 절감` 같은 목표를 근거 없이 정하지 않는다. 파일럿에서 분산·실제 부담을 확인한 뒤, 본측정 전에 최소 유의미 개선과 품질 허용 범위를 별도 study 버전으로 고정한다. 관측된 유리한 값에 맞춰 기준을 사후 변경하지 않는다.

## 4. 사람 시간 측정 계약

**구현 P7-A/P8-B9:** 작업 상세에서 시작/중지·작업/초기 설정·선택 설문과, 사전 등록 후 시작한 비교 묶음의 공통 조정을 저장한다. 같은 원장이 동시 실행/겹치는 보정을 거절하고 원구간/보정 사유를 보존한다. 공통 구간은 P7 작업 합계에서 제외하며 block에 한 번 더하고 고정된 전체 배정 수로 동일 배분한다. 재개방 epoch 단절/벽시계 변경은 미확인이며 전체 시간 포착이나 K1 확정값이 아니다. 수동 A 호출/import는 B7~B8, 계산/export 라이브러리는 P8-A 범위다. 성과/명시 export UI·전체 fixture는 남는다. 실제 검증은 [validation §43/§58](workflow-mvp-validation.md)를 따른다.

- 두 조건 모두 같은 로컬 타이머를 사용한다. 요구 작성 시작부터 사용 가능한 결과 확인까지의 능동 작업 구간을 기록하고, 단순 모델 대기·식사·자리 비움은 분리한다.
- 계획 검토, 승인 내용 읽기, 수동 수정, 외부 IDE/터미널에서 한 문제 해결도 사용자 타이머에 포함한다. 초기 프로젝트 등록/앱 학습 시간은 별도 `setup` 구간으로 수집하고 최초 사용 비용과 반복 사용 비용을 나눠 제시한다.
- 한 사람이 두 trial을 동시에 처리한다고 시간 구간을 중복 귀속하지 않는다. 한 번에 하나의 작업에 타이머를 연결하고 공통 조정 구간은 block 수준에 기록한다. 목표별 배분이 필요하면 사전 고정된 동일 배분을 표시하고 block 합계를 주 분석으로 사용한다.
- 앱 포커스·요청 열기→응답 간격은 `앱 내 관측 시간` 보조 자료다. 자동 측정만으로 실제 사람 투입 시간이라 명명하지 않는다.
- 잊고 켜둔 타이머는 원기록을 보존한 보정 이력으로 수정한다. 보정 이유/시각/작성자를 저장하고 공개 자료에는 개인 메모를 제외한다.
- 연구용 블라인드 평가자의 시간은 제품 사용자의 투입과 분리한다. 제품 흐름 안에서 사용자가 수행하는 검토·검증 시간은 양쪽 모두 포함한다.

## 5. 모델 사용량과 context 효율 계약

### 5.1 전체 사용량과 앱 구성 입력을 구분

`ContextManifest`는 앱이 조립한 지침·선행 결과·선택 근거와 정확한 bytes/hash를 기록한다. 제공자 내부 system prompt·도구 결과·대화 누적·compaction의 전체 입력을 관측했다고 주장하지 않는다. bytes/4 같은 환산을 실제 토큰으로 저장하지 않는다.

`UsageObservation`은 제공자가 보고한 입력/출력/cache/추론 토큰과 범위를 보존한다. 모델마다 다른 의미를 확인한 adapter만 정규화한다. cache hit는 입력이 모델 context에서 사라졌다는 뜻이 아니며 입력 감소·과금 감소·지연 감소를 분리한다.

### 5.2 제공자별 수집

**구현 P8-B6:** 새 계획/실행/검토/회고 collector는 원래 binding의 실행 파일·전달 지침·검토 지점·호출 예약 기한을 보존한다. 실제 전달한 모델/effort 요청과 독립 CLI 버전 근거도 따로 대조한다. 로컬 `measurementConfigurationAudits`는 불일치·누락/읽기 실패·실효 effort/전체 한도 미확인을 구분한다. 회고는 프로젝트 지침과 다른 사전 계약으로 비교하며, Claude 합성 final의 모델은 원래 응답과 다시 대조한다. Codex reportedModel을 실효 모델로 쓰지 않는다. 공개 configurationDigest는 계속 nil이고 이 진단은 전체 실효 조건/한도/cache의 동일성이나 실제 CLI scope 증명이 아니다. legacy nil은 소급 채우지 않는다. [검증 §55](workflow-mvp-validation.md)·아래 §5.4/§5.5를 따른다.

- **Codex:** 공식 App Server의 `thread/tokenUsage/updated` 지원 여부와 설치 버전 schema를 확인한다. 누적/턴별 값의 범위를 합성 fixture와 실기로 대조한다. 누적 snapshot을 이벤트마다 합산하지 않는다. `(session, counter epoch, turn/response, field)`별 최신 합법 값을 저장하고 확인된 시작/끝 경계의 차이 또는 중복 없는 턴 합계를 사용한다.
- **Claude:** 공식 Messages usage 의미는 `input_tokens + cache_creation_input_tokens + cache_read_input_tokens`가 전체 입력이다. CLI의 최종 결과가 같은 의미와 집계 범위인지 별도로 확인한다. CLI 최종 집계와 streaming message 사용량을 동시에 더하지 않는다.
- output의 reasoning 세부 값이 total output의 부분집합이면 다시 더하지 않는다. 제공자 reroute/실효 모델이 확인되면 요청 모델과 나란히 저장한다.
- resuming/compaction/재연결로 counter가 reset되거나 시작 값이 없으면 새로운 epoch 또는 `unknown`으로 기록한다. 음수 차이를 0으로 보정하거나 전 세션 소모를 현재 작업에 전부 귀속하지 않는다.
- 지원되지 않는 필드·중단 시 최종 usage 유실·인증 전에 종료한 미확인 호출은 `null + reason`이다. provider를 호출하기 전 거절됐다는 근거가 있을 때만 모델 usage 0을 확정한다.
- 내장 subagent·도구 내부 모델 호출·compaction 요약이 provider 집계에 포함되는지 scope를 확인한다. 포함 여부가 불명확하면 `보고 범위 불명`이며 전체 모델 소모라고 부르지 않는다. 별도 수집할 때 상위 집계와 겹치는 부분을 중복 합산하지 않는다.

### 5.3 coverage와 비용

- coverage는 `최종 사용량 범위를 확인한 모델 실행 수 / provider 호출이 발생했거나 발생 여부가 미확인인 실행 수`로 표시한다. 호출 전 거절은 분모에서 분리 보고한다.
- 모든 event를 받았다는 것과 전체 소모 범위를 포괄한다는 것은 다르다. 실행별 수집 coverage와 provider별 집계 scope 확인 여부를 각각 표시한다.
- K3의 전체 개선율은 비교에 포함된 모든 실행의 usage가 확인되고 의미/모델 조건이 맞을 때만 산출한다. 부분 누락이면 `관측 입력량 · 일부 누락`과 coverage를 표시하고 전체 절감률은 숨긴다.
- 완전 기록만의 부분집합 비교는 전체와 제외 수/이유를 나란히 둔 탐색 결과이며 홍보의 전체 효율로 사용하지 않는다. 추정값은 별도 열에 두고 관측값과 섞지 않는다.
- 구독 인증에서는 작업별 실제 청구액을 모를 수 있다. 모델 사용량은 기록하되 작업별 실제 비용을 0원으로 쓰지 않는다. API 단가를 적용한 값은 단가 출처·기준일·모델·cache 정책과 함께 `API 환산 추정`으로 표시한다.
- 회고·계획·검토 비용도 기본 합계에 포함하고 역할별 내역을 제공한다. 추가 자동화 비용을 숨기려고 구현 워커 usage만 비교하지 않는다.

### 5.4 독립 CLI 버전 근거의 범위 (P8-B5)

합성 등록의 버전은 명시 `WorkflowCLIVersionProbe.run`이 동일 실행 파일에 고정 `--version`만 전달해 관측한다. 별도 소유 잠금·원래 runtime journal·READY/자식 저장/GO·종료를 사용하며 네트워크/쓰기 차단과 빈 stdin을 유지한다. 재조회·재개방은 실행하지 않는다. 소비한 ID는 재사용하지 않고, 이전 조회의 종료가 미확인이면 같은 probe 저장소의 새 ID도 시작하지 않는다. 실패/미확인의 복원 PID에 신호를 보내거나 자동 재시도하지 않는다.

exit0·잘리지 않은 응답·빈 stderr·최대256바이트의 한 줄 banner·원래 command/receipt/전체 이벤트/자식 종료를 함께 대조한다. 버전 문자열은 마지막 LF/CRLF 하나만 제거한 전체 banner이며 숫자 버전을 추정하지 않는다. 등록은 이 근거를 선택적으로 고정하고 계획/실행/회고 usage가 원래 등록과 재대조한다. 구현 디렉터리에 복사한 실행 파일도 같은 byte hash를 요구한다. 근거 파일의 변경/교체·외래 프로젝트/provider/hash는 거절한다. probe는 prompt·모델 호출이 아니며 trial의 모델 사용량에 더하지 않는다.

버전 근거는 **합성 실행 파일의 독립 관측**이다. 실제 설치 CLI·동적 의존성·실효 model/effort·전체 실행 한도·cache를 증명하지 않는다. audit는 `cliVersionUnobserved`와 `cliVersionMismatch`를 구분한다. Codex reportedModel·요청값·선언 hash·버전 일치만으로 `configurationDigest`를 채우지 않는다. 실효 effort/한도와 별도 회고 지침 비교 계약은 후속이다. 원래 nil encoding/hash·업무 상태·ContextManifest·숫자 export allowlist는 유지한다. 버전/근거 경로/hash·원문 응답은 공개 패키지에 넣지 않는다. 실제 검증 범위는 [validation §54](workflow-mvp-validation.md)를 따른다.

### 5.5 실효 조건·단계별 예약 기한·별도 회고 지침 (P8-B6)

- `WorkflowStudyConfiguration.executionBounds`는 계획/계획 검토와 별도 회고의 호출 한도를 선언한다. 구현·후보 검토는 기존 `WorkflowPolicy`를 사용한다. `retrospectiveInstructions`는 회고 전용 version/digest이며 프로젝트 지침과 서로 대체하지 않는다. 두 optional 선언은 대응 조건에서 같아야 하고, 이전 nil 자료는 당시 인코딩/hash를 유지한다. 현재 회고 계약은 `WorkflowStudyInstructionCondition.retrospective()`로 읽으며 원래 prompt/ContextManifest의 내용은 바꾸지 않는다.
- `WorkflowConfigurationEvidence.callBounds`는 원래 `scheduledAt/deadline`이다. 새 계획 binding에 reservation을 함께 고정하고, 구현은 원래 dispatch, 회고는 원래 call과 다시 대조한다. audit는 선언된 단계별 한도와 비교하며 구현 기한은 workflow 잔여 시간과의 최솟값이다. `callBoundsUnobserved`/`callLimitDeclarationMissing`/`callBoundsMismatch`를 구분한다. 이 값은 예약한 기한의 근거이며 실제 시간 한도 준수의 증명이 아니다.
- Claude의 기존 합성 final `model`은 원래 provider 응답과 usage의 source digest를 다시 대조한다. 원래 응답 없음/교체나 usage 모델값 변조는 읽기 실패로 남긴다. 서로 충돌한 응답/외래 scope에서는 audit가 실효 모델을 미확인으로 표시한다. 숫자 usage가 잘못됐다는 이유만으로 별도로 관측한 유효 모델 불일치를 숨기지는 않는다. 실패 응답의 소모·모델 근거와 업무 성공은 별개다.
- 두 adapter 모두 실효 effort를 증명하는 관측 계약은 없으므로 호출마다 `effectiveEffortUnobserved`를 남긴다. Codex thread model은 계속 reported 값이다. 요청한 값·성공 응답·버전 일치·cache 숫자에서 실효 effort/reroute/내장 호출 범위를 추정하지 않는다. 실제 CLI의 필드를 추가하거나 실행한 변경이 아니다.
- 전체 경과 시간에는 준비·계획·구현·검토·회고/정리가 포함된다. 기존 workflow 기한이나 단일 예약의 일치만으로 전체 budget·RPC/승인 시간·동시 수·재시도 한도의 준수를 확정할 수 없다. 따라서 `executionLimitsUnverified`를 남긴다. `hasMismatch == false`는 완전성/비교 가능성 판정이 아니며 configurationDigest를 채우지 않는다.

새 필드와 모델명·지침/원본 digest·예약 시각은 공개 숫자 allowlist에 추가하지 않는다. 해당 로컬 audit는 읽기 전용이고 종료 정산/수용 평가·업무 상태/control·원래 기한/시도 횟수·SQL/schema를 바꾸지 않는다. 실제 CLI/실효 effort·전체 한도에 대한 추가 관측은 미확인으로 유지하면서 수동 A/타이머/UI 후속을 진행한다.

### 5.6 수동 A 명시 호출과 로컬 usage 가져오기 (P8-B7)

- `WorkflowWorkspace.beginManualMeasurement`는 사람이 만든 호출 계획을 활성화한다. `reserveManualMeasurement`에 단계·의존 artifact ID·call ID를 직접 주고, `submitManualMeasurement`에는 등록과 완전한 ContextPacket을 전달한다. 수동 배정은 자동 planner/scheduler 대상에서 제외한다. 이 경로는 context/다음 단계/재시도를 선택하지 않으며 원래 workflow 상태·정책·결과 판정 체계를 유지한다.
- 기존 `WorkflowRuntimeBinding`·Codex/Claude adapter·usage collector·소유 lease/journal/자식 종료·질문/승인 경계를 재사용한다. 수동 예약은 전체 provider 슬롯·기존 단계 retry 상한과 의존 artifact를 검증한다. 기한은 원래 역할별/실행 기한과 block 기한의 최솟값이다. 선택은 optional `dispatch.manualMeasurement`에 study/trial/manifest digest·선택 revision·block 기한으로 묶고, 이전 nil 인코딩/hash는 유지한다. 재개방한 예약은 조회만 가능하며 수동 재개가 이전 call을 새로 제출하지 않는다.
- 수동 회고 지침은 `retrospectiveContract`로 표시한다. 로컬 audit는 수동 계획/계획 검토/회고를 각각의 한도 선언과 비교하고 block/실행 기한을 함께 적용한다. 이는 실효 effort·전체 budget/RPC/동시/재시도 준수를 증명하지 않으며 configurationDigest는 nil이다.
- `manualMeasurementEnvelope`는 이 저장소의 수동 호출 전체를 원래 reader로 대조한다. `WorkflowManualUsageEnvelope.encoded()`가 만드는 **canonical JSON**만 `importManualMeasurementUsage`에 넣는다(최대512KiB·512호출·호출당64표본). 필드는 로컬 study/trial/workflow/project, call/command/provider/role, runtime·epoch/session/turn·scope, 원래 binding/dispatch/record/source digest, 모델 요청/보고/실효값·CLI version, 예약 시각, 숫자 표본과 scope 상태뿐이다. 원문·경로·임의 provider JSON·평가·accepted는 받지 않는다. 이 로컬 교환 envelope는 공개 export가 아니다.
- 누락/중복/외래 호출·조건·원래 숫자와 다른 `synthetic` 값·알 수 없는/중복 JSON 키·새 version을 거절한다. 읽을 수 없는 호출을 제외해 작은 ledger로 가져오지 않는다. 실제 호출의 usage 자체가 partial/unknown인 것은 그대로 표시한다. source=`manual`은 별도 수기 기록으로만 저장하고 원래 collector 숫자를 덮어쓰거나 정산 근거로 쓰지 않는다.
- import receipt는 기존 study metadata/event의 revision·request ID·prefix hash로 보존한다. import는 정산·수용이 아니다. 수동 정산에는 최신 import가 현재 원래 source/collector와 동일하고, 기존 모든 호출의 완전 usage·종료 근거와 외부 호출 확인이 추가로 필요하다. source/usage가 바뀌면 이전 import/정산은 현재 근거가 아니다. 숫자 패키지 import로 사전 배정·평가를 만들지 않는다.

P8-B7 당시 합성 runtime/API 기반이다. 당시 지속 관측/기한 처리는 호출자의 `snapshot/updates` polling을 전제로 하며 별도 관측 수명/취소 경계의 전체 결합 검증은 남아 있다. 실제 CLI·외부 미계측 로그의 provider 근거 인증·native 수동 입력 UI·정상 candidate 제출/고정 평가와 의존 산출물 전체 흐름은 아직 완결하지 않았다. 수동 호출 계획 활성화, 성공 exit, import 또는 취소 비용 정산에서 accepted를 추정하지 않는다. 기존 `WorkflowUsageSummary.isFinal`과 공개 숫자 allowlist는 변경하지 않는다. [검증 §56](workflow-mvp-validation.md)을 따른다.

### 5.7 수동 A 후보·보완·완료 회고 Workspace 결합 (P8-B8)

- 명시 제출을 기록한 Workspace가500ms 간격의 종료/기한 관측 task를 소유한다. 화면 조회와 polling을 공유하며 close가 취소/대기한다. 화면 조회 없이도 원래 호출 종료·기한을 처리하지만 산출물 확정·검증·다음 단계/입력/재시도를 선택하지 않는다. 재개방/수동 resume는 자동 실행하지 않는다.
- 사람이 선택한 보완 단계와 이전 artifact ID를 기존 refinement/의존 근거와 대조해 reservation에 고정한다. 후보·고정 검증·Claude 후보 검토·명시 사람 수용은 기존 artifact/runner/평가 API를 사용한다. 성공 exit나 import는 accepted가 아니다.
- 별도 완료 회고는 사람이 원래 회고 record/request를 명시한다. 기존 P7 invocation/reader와600초 계약을 유지하며 수동 block 시작 전 또는 예약 종료가 block 밖이면 새 호출을 거절한다. 남은 시간이 짧다고 기존 계약을 암묵적으로 줄이지 않는다. 이 보수적 admission은 전체 준비→정리 budget·RPC/승인/동시/재시도 준수를 증명하지 않는다.
- 수동 envelope는 원래 완료 회고 호출까지 포함한다. 별도 회고 invocation을 수동 dispatch로 다시 작성하지 않고 고유 workflow 배정·원래 call/usage·block 기한을 대조한다. 누락/읽기 실패를 작은 ledger로 숨기지 않는다. 보관 후 정산은 보관 gate와 동일한 회고·artifact/runner·merge 전체 종료 proof를 다시 계산한다.
- 기존 nil/hash·SQL/schema·`WorkflowUsageSummary.isFinal`·공개 숫자 allowlist를 유지한다. configurationDigest=nil·actual gate 폐쇄이며 원문/보완 지시·모델/로컬 식별자/기한/digest는 공개 export하지 않는다.

실제 합성 검증 범위와 실패 이력은 [validation §57](workflow-mvp-validation.md)을 따른다. 두 producer 의존 경로와 작은 원래 완료 근거 fixture이며 전체 계획 검토/diamond·대형 회고/native UI·actual 파일럿은 별도다.


### 5.8 block 공통 시간·P7 중복 방지 (P8-B9)

- `WorkflowHumanCommand.commonBlock`은 공통 작업 시작에만 있는 optional 로컬 study/block 귀속이다. 기존 nil encoding·이벤트 key·원장/정산 hash를 유지한다. Store는 immutable manifest의 해당 workflow 배정과 실제 block 시작을 대조한다. setup/중지/보정/설문에서 귀속을 추가하거나 바꾸지 못한다.
- P7과 같은 원장의 단일 활성 타이머·전역 겹침 검사를 사용한다. 보정도 기존 공통 귀속을 유지하며 block 시작 전으로 옮길 수 없다. 재시작/벽시계 불확실성은 자동 시간으로 채우지 않는다. 기한 후 정리 시간은 비용으로 남기고 accepted 기한/업무 상태를 바꾸지 않는다.
- 새 공통 시작 이벤트 key에 원래 entry digest를 연결한다. optional 귀속 삭제가 P7 전용 시간으로 조용히 바뀌지 않게 하며, 외래 scope도 거절한다. 이는 로컬 일관성 검사이고 원장과 이벤트를 함께 재작성하는 공격에 대한 인증은 아니다.
- dataset은 공통 원장과 모든 trial의 source를 함께 재대조한다. 공통 분은 block에 한 번만 저장하고 기존 계산기가 사전 배정된 모든 trial에 균등 배분한다. P7 전용 분/초기 설정 합계에는 넣지 않는다. 기록된 수치의 coverage는 partial, 없음/미확정은 unknown이며 명시 보정 0과 누락을 구분한다. 전체 시간 포착·정산·실효 조건을 자동 확정하지 않는다.
- 작업 상세의 `공통 조정 시작`은 시작한 사전 등록 block에만 보인다. 원래 작업의 중지/보정과 다른 작업으로 이동하는 경로를 재사용한다. 보정 메모·원래 scope/interval ID·시각/hash는 공개 package에 넣지 않는다. SQL/schema·공개 숫자 allowlist·실제 실행 gate는 그대로다.

검증 범위/선행 실패/남은 UI·전체 fixture는 [validation §58](workflow-mvp-validation.md)을 따른다. 기존 global human ledger 변경이 다른 정산까지 무효화하는 범위와 metadata1MiB 한계는 별도 미해결이다.

사용 순서는 study 사전 등록/해당 block 시작 → 배정된 작업 상세의 `공통 조정 시작` → 모델 대기/자리 비움에는 `사람 타이머 중지` → 필요하면 원래 작업의 시간 구간에서 사유와 실제 시각을 보정한다. 다른 타이머가 실행 중이면 표시된 원래 작업으로 이동해 중지한다. 앱 재개방 뒤 미확인 구간을 보정하기 전에는 다음 타이머를 시작할 수 없다. 조회에서는 전용 시간과 공통 시간을 구분하고 partial/unknown을 전체 포착으로 해석하지 않는다.

### 5.9 성과 조회·명시 로컬 내보내기 (P8-B10)

- `성과 > 사용 기록`은 `measurementUsage`의 읽기 전용 collector와 기존 사람 원장을 사용한다. 업무 상태는 수용 판정과 별도이며 실패/취소/미확인·그 외 진행/보관을 구분한다. 작업별 조회 실패도 행에 남긴다. 숫자가 없으면 미확인, 명시0은0이고 사람 시간은 partial/unknown이다. 초기 설정과 전용 작업을 구분하며 공통 시간은 비교에서 한 번 합산/배분한다.
- 프로젝트/기간 필터는 사용 기록에만 적용한다. 기간은 기록된 호출/usage sample/사람 원장/실행 시작의 마지막 시각으로 작업을 선택한 뒤 전체 작업 기록을 보여 준다. 기간 내 발생량만 자르는 집계가 아니다. 시각 미확인은 별도 포함 여부로 표시하며 역전 기간은 빈 결과다. 전체 사용 기록은 순차 조회의 관측치이고 여러 DB의 원자적 snapshot을 주장하지 않는다. 모든 사람 원장은 같은 버전인지와 마지막 현재성을 다시 대조한다.
- 비교는 기존 metric-v1의 전체 사전 배정·실패/미확인 분모와 계산식을 재사용한다. 조건/고정 평가표·paired block/작업 원자료·공통 배분·K1/K2/K3·설문/품질 관찰창·정산/coverage·실효 조건의 누락/불일치를 펼친다. 선택 전환/취소된 응답은 적용하지 않고 조회 실패 시 이전 비교/export 권한을 비운다. 자료 없음은 빈 상태이고 예시 수치를 채우지 않는다.
- `근거 내보내기…`는 사용자 선택 상위 폴더에 새 가명 package를 만든다. 저장 직전 dataset과 study revision이 화면과 같은지 다시 대조한다. 기존 allowlist serializer/검증/새 폴더 전용 writer를 재사용하며 원문·조건 본문·경로·원래 ID·수기/보정 메모는 제외한다. 공유/게시·실제 CLI 실행을 추가하지 않는다. 저장 실패의 일부 파일은 성공으로 표시하지 않는다.
- B10은 기존 합성 Workspace 기록의 읽기/명시 export다. 사전 등록·계측 입력·고정 평가/정산 조작은 아래 B11 §5.10에서 연결했다. 사람 지정 수동 실행 UI·전체 diamond fixture/native UI 실측은 남는다. configurationDigest=nil·actual gate 폐쇄·전체 사람 시간 미완료를 유지한다.

실제 집중/회귀·릴리스·선행 실패·보존 검증은 [validation §59](workflow-mvp-validation.md)를 따른다.



### 5.10 사전 등록·계측 입력·고정 평가/정산 조작 (P8-B11)

- `측정 등록·기록…`의 초안에서 절차·버전·seed·A/B 순서/동일 제한 시간·작업 배정·base·요구사항·검증/고정 파일·optional 조건 선언을 편집한다. seed는 기록이며 자동 배정 명령이 아니다. 등록은 기존 immutable manifest와 pristine gate를 사용하며, 시작은 시각/기한만 고정한다. 기존 저장된 정책·계획/후보 두 검토 지점·P7 원래600초를 유지한다.
- 수동 입력/import는512KiB 이하의 기존 canonical allowlist envelope다. 원래 전체 호출 조회·파일 선택·수기 source 전환은 저장과 분리한다. 수기 값은 collector 증명이나 정산으로 승격하지 않는다. 단계/계획/ID·prompt·의존 입력·보완/회고를 사람이 지정하는 실행 UI는 별도 후속이다.
- Git 반영 전에 후보를 명시 선택하고 각 요구사항/수용 판단을 사람이 입력한다. 초기값은 미선택이며 후보 전환 시 비운다. 평가·검증 근거는 각각 기존 API로 한 번 고정하고 수정/덮어쓰기를 지원하지 않는다. 고정한 평가는 반영 후에도 원래 검증 파일을 재대조해 조회한다. 정산의 외부 호출 선언은 미확인으로 시작하며 원래 종료/usage/전체 호출을 재대조한다.
- 명령 인터페이스는 기존 API를 연결하고 원래 study의 요청 ID·expected revision·action 내용으로 저장을 확인한다. 별도 원장·SQL/schema를 만들지 않는다. 결과 불확실 시 쓰기를 차단하고 재조회만으로 원래 요청의 존재를 확인한다. 오래된 revision·외래 응답·조회 실패·취소/선택 전환의 늦은 응답은 저장 성공으로 해석하지 않는다. 창을 닫아야 할 때는 불확실 상태를 안내하고 재개방 뒤 이력 확인으로 복구한다.
- 등록/시작/평가/정산 기록과 현재 비교 가능성은 별개다. configurationDigest=nil, actual gate 폐쇄, 사람 전체 시간/실효 조건 미확인·global human ledger 정산 무효화·metadata1MiB·평가 수정 UX·전체 fixture/native UI 미검증은 유지한다. 실제 결과는 [validation §60](workflow-mvp-validation.md)를 따른다.


### 5.11 수동 A 사전 등록용 사람 지정 초안 (P8-B12)

- 일반 새 작업은 자동 계획의 `planning` 상태를 만들고 수동 begin은 `planning == nil`을 요구한다. `수동 A 작업 초안 만들기…`는 사람이 작업/계획/단계 ID·목표·역할·의존 관계·경로/검증을 정해 기존 미실행 record로 저장한다. 역할/단계를 자동 선택하지 않고 등록 프로젝트의 합성 경계·허용 경로/검증과 기존 DAG 검사를 사용한다. 저장 시 현재 등록 범위를 검사하며 초안이 base/실효 조건을 고정했다는 뜻은 아니다. base·평가표·조건은 기존 study 사전 등록에서 별도로 고정한다.
- 새 요청의 정확한 초기 record를 저장·조회하여 ID 재사용의 다른 내용과 외래 응답을 거절한다. 저장 중 중복 클릭·취소·응답 유실·재조회 실패에서는 새로운 쓰기를 막는다. 재조회는 재제출하지 않으며 창 수명 밖에서는 기존 계획/ID를 사람이 확인한다. 초안 덮어쓰기·자동 실행·별도 원장·SQL/schema 변경을 추가하지 않는다.
- 이 초안을 study에 사전 배정하고 원래 begin/reserve로 예약·재개방하는 합성 시험을 확인했다. B12 당시 실행 조작 화면은 없었으며, 준비된 입력의 제출 UI는 아래 §5.12에서 후속 연결했다. prompt·실제 의존 산출물·호출 순서·보완/회고 전체 편집 흐름은 남는다. 입력 form의 diamond·저장/복구 검증은 전체 실행 fixture나 native UI 실측이 아니다. [validation §61](workflow-mvp-validation.md)을 따르며 configurationDigest=nil·actual gate·P7 원래600초·기존 미해결을 유지한다.

### 5.12 수동 A 예약·명시 입력 제출 (P8-B13)

- 기존 사람 초안·시작한 A block에서 계획/단계·호출 UUID·의존 산출물을 사람이 선택해 begin/reserve한다. 실행은 별도의 사람 지정 `WorkflowManualExecutionInput` 파일 또는 붙여넣기(512KiB canonical JSON)를 대조하고 명시 제출해야 한다. registration·ContextPacket·review binding·원래 artifact/candidate preparation을 기존 adapter/runtime으로 전달하며 planner/scheduler/context 선택을 추가하지 않는다. 실제 프로젝트 gate·원래 기한/귀속·현재성 검사를 유지한다.
- 예약/활성화의 응답 유실은 원래 command와 계획을 재조회한다. 외래 응답/ID 재사용·중복 클릭·조회 오류는 쓰기를 막고 제출 시도 후에는 같은 호출을 재전송하지 않는다. `submissionStarted`는 시작 기록이며 입력 전달·실행 성공을 뜻하지 않는다. 화면 수명 밖의 예약에는 새 제출 권한을 주지 않는다. 질문/승인·복구·보완·완료 회고는 작업 상세/기존 화면으로 이동한다.
- **B13은 준비된 입력의 예약·제출 UI까지다.** 초안→prompt 작성→필요 산출물 준비→검증/검토→보완/회고 전체를 사람이 조작하는 편집 흐름은 미완료다. 입력 파일이 없는 사람에게 JSON 생성을 완료된 UX로 주장하지 않는다. 다음은 이 작성/준비 연결 뒤 두 프로젝트 전체 fixture다. 기존 정상/보완 두 producer 시험을 새 입력 경로로 통과한 것은 전체 diamond의 대체가 아니다. [validation §62](workflow-mvp-validation.md)가 실제 결과다.
- configurationDigest=nil·전체 실효 조건/사람 시간 미확인·P7 원래600초·actual gate 폐쇄와 기존 미해결을 유지한다. SQL/schema·별도 실행 원장·자동 retry·원래 기한 변경은 없다.

### 5.13 수동 A 실행 자원 준비·재개방 (P8-B14)

- 새 수동 초안의 계획을 활성화한 뒤 사람이 문서 역할/검증 ID별 필수 섹션을 지정하고 실행 자원을 명시적으로 준비한다. 사전 배정·원래 base/계획·등록 지침/경로/검증·문서 계약을 고정하며 provider 실행, 호출 예약, 계획/의존/맥락 자동 선택은 하지 않는다.
- 별도 로컬 준비 기록의 미완료/준비 상태를 구분한다. 재개방은 준비된 자원만 검증해 bridge로 열고, 미완료 준비는 원래 조건을 조회한 뒤 명시적으로 계속한다. 누락/손상 파일·외래 기록·변경된 등록·기한 후 준비를 거절하며 자동 계획 승인이나 기존 명시 실행 등록을 덮어쓰지 않는다.
- 재개방의 원래 일시정지/revision 변경은 유지한다. 자원 준비는 최신 revision의 일시정지 상태에서도 가능하지만 작업 재개·제출 권한을 부여하지 않는다. UI 응답 유실은 재조회 전 쓰기를 막고, 제출 시도/화면 밖 예약의 재전송 금지는 B13 그대로다.
- 이 단위는 **실행 자원과 문서 계약 준비까지**다. prompt 편집·호출별 artifact/candidate preparation·계획 검토 입력 작성은 후속이며 전체 작성 UX/두 프로젝트 fixture 완료로 표현하지 않는다. 기존 `scope.configurationDigest`는 로컬 등록의 고정 근거일 뿐 비교 지표의 실효 `configurationDigest`를 채우지 않는다. actual gate·P7 원래600초·전체 실효 조건/사람 시간 미확인을 유지한다. [validation §63](workflow-mvp-validation.md)가 실제 결과다.

### 5.14 수동 A 호출 지시문·산출물 준비와 명시 확정 (P8-B15)

- 사람이 예약한 Codex 생산 호출의 지시문을 편집하고, 원래 계획·선택한 의존 산출물·필수 문서 계약과 함께 입력을 준비한다. 고정 지침을 바꾸지 않고 `manual-prompt`를 필수 근거 입력으로 보존한다. 전체 packet 32KiB·canonical 실행 입력 512KiB 한도를 유지한다. 계획/회고 문서 단계는 원래 읽기 전용 역할·문서 형식을 사용하며 P7 완료 회고 생성과 구분한다.
- 호출별 `manual-inputs/<callID>.json`의 원문/미완료/준비 상태를 구분한다. 저장한 지시문은 바꾸지 않으며 미완료는 같은 원문으로 명시 계속한다. 응답 유실·외래 응답·취소는 원래 저장 기록 재조회 전 다른 쓰기를 막고, 재개방은 입력 조회만으로 제출 권한을 얻지 않는다. 누락·손상 preparation/실행 파일을 조회로 재생성하지 않는다.
- 원래 준비 record에서 packet을 재구성해 비교한다. 새 수동 등록의 디렉터리 범위는 원래 자원 scope와 대조한 뒤 기존 범위 export를 사용한다. 준비만으로 provider·검증 명령을 실행하거나 다음 호출을 예약하지 않는다. 기존 자동/명시 준비의 nil encoding·원래 hash를 유지한다.
- 종료 근거가 있는 호출 하나의 `산출물 검증·확정`을 사람이 명시 실행한다. 기존 orchestrator의 원래 검증 선택·중복 제출 금지·실패/취소/복구 계약을 사용한다. 다른 생산 호출·다음 단계는 진행하지 않으며 결과 기록 존재를 성공으로 해석하지 않는다. 화면의 확정 시도 후 응답이 유실되면 재조회하고 재실행하지 않는다. Workspace 닫기는 소유한 확정 task를 취소하고 기다린다.
- Claude의 앞쪽 계획 검토와 전체 후보 검토 입력 작성·전체 diamond fixture는 남았다. candidate의 모든 non-review producer 요구를 앞쪽 gate로 오용하지 않는다. 실제 결과와 한계는 [validation §64](workflow-mvp-validation.md)를 따른다. configurationDigest=nil·actual gate·P7 원래600초·실효 조건/전체 사람 시간 미확인을 유지한다.

### 5.15 수동 A Claude 계획·후보 검토 입력 준비 (P8-B16)

- 사람이 예약한 Claude 검토 호출에서 앞쪽 계획/계획 문서 또는 완성된 전체 후보를 명시 선택한다. 원문 지시문은 필수 `manual-prompt`이며 고정 등록 지침과 분리한다. 종류와 지시문을 호출별 미완료/준비 기록에 고정하고 다른 종류·원문으로 바꾸지 않는다. 기존 생산 입력의 nil encoding/hash·32KiB 전체 호출 입력·512KiB canonical 실행 입력 한도를 유지한다.
- 계획 검토는 원래 계획과 선택한 계획 문서 의존만 전달한다. 별도 preparation·base/manifest binding을 저장하고 packet 재구성·원래 파일/현재성을 대조한다. 후보가 없으며 미래 구현 완료를 요구하지 않는다. 원래 읽기 전용 Claude 등록/응답 형식을 사용한다.
- 후보 검토는 모든 non-review producer의 완료·원래 검증 선택/완료 hash·candidate binding/manifest/currentness를 보존한다. 원래 자원 scope와 대조한 디렉터리 범위로 export한다. 입력 준비 버튼이 **등록된 후보 검증을 실행함**을 표시하며 provider 제출·승인/반영은 별도다. 검증 선택의 baseline에도 지시문을 포함하고 준비 중 취소/닫기는 소유 task를 취소·대기한다.
- 응답 유실·외래 응답은 원래 지시문/종류/입력 재조회 전 조작을 차단한다. 재개방은 입력/선택 파일을 검증하며 누락 파일을 재생성하거나 제출 권한을 복구하지 않는다. 검토에는 생산 산출물 확정을 허용하지 않으며 기존 후보 결정은 원래 router에서 처리한다.
- **앞쪽 계획 검토의 결과 조회·사람 결정·후속 생산 의존 전달은 남았다.** 이번 입력 준비/합성 제출과 기존 후보 승인을 전체 작성 UX·두 gate·전체 fixture 완료로 해석하지 않는다. usage 없는 합성 응답은 검토 응답 성공과 별개로 missingUsage/finalBoundary=false를 유지한다. [validation §65](workflow-mvp-validation.md)의 실제 결과만 주장하고 actual·실효 조건/전체 사람 시간·P7 원래600초 경계를 유지한다.

### 5.16 수동 A 앞쪽 계획 검토 결정·의존 전달 (P8-B17)

- 앞쪽 검토의 결과 존재는 gate 성공이 아니다. 원래 준비/입력·scope/base·manifest·runtime/source를 재대조하고 기존 누락/지적 처리 규칙을 통과한 명시 사람 결정만 단계에 반영한다. 별도 planReview 근거를 저장하며 실행하지 않은 코드 검증은 빈 배열로 유지한다. 후보 승인에는 이 근거를 사용할 수 없다.
- 승인한 계획 검토를 사람이 후속 의존으로 선택하면 원래 지시문/검토 응답·결정/이유/처리와 검토한 입력을 필수 packet 근거로 전달한다. 원래 계획 문서의 코드 ancestry와 scope export를 보존한다. 같은 base의 복수 검토에도 고유 입력 ID를 사용하며 32KiB 전체 입력 한도를 우회하지 않는다. 자동 planner/scheduler/context 선택·후속 제출은 추가하지 않는다.
- 저장 중단은 원래 ID/선택의 명시 계속으로 복구한다. 조회/재개방은 새로운 실행/결정 적용을 만들지 않는다. 이미 적용한 결정의 export가 누락되면 재생성하지 않고 후속 입력을 막는다. 원본/현재성·기한·취소/닫기를 대조하며 원래 사람 결정과 응답을 상세에서 보존 조회한다.
- 단일 생산→전체 후보와 앞쪽 검토의 연결을 두 프로젝트 전체 fixture나 실제 생산성/실효 조건 증명으로 쓰지 않는다. 고정 평가/검증은 반영 전, P7 원래600초 전체는 block 안이다. configurationDigest=nil·actual gate 폐쇄·usage/사람 시간의 기존 missing/partial/unknown과 기존 미해결을 유지한다. 실제 결과는 [validation §66](workflow-mvp-validation.md)에 구분한다.

### 5.17 수동 반영 scope·만료 복원과 전체 회고 실패 경계 (P8-B18)

- 수동 후보의 변경 조회는 원래 execution resources의 디렉터리 범위를 사용한다. 일반/기한 후 별도 반영에서도 범위·현재 후보·원래 검증/결정을 대조하며 조회는 실행 승인이 아니다.
- 만료 수동 자원을 원래 base로 재개방해도 호출·기한을 새로 만들지 않는다. 자동 planning scope를 합성하지 않으며 변경 base의 역사 복원/새 구현 초안 전체를 지원한 것으로 해석하지 않는다.
- 전체 회고 원기록이32KiB를 넘으면 P7 예약/제출 전에 거절한다. 원기록 보존과 제출 전 거절을 시험으로 확인하며 작은 대체 회고나 성공·보관·정산을 만들지 않는다. 미제출 요청의600초 계산 확인은 실제 전체 P7 실행/종료 검증이 아니다.
- 두 프로젝트 순차 수동 호출과 미실행 B 배정·미정산 export의 시험을 동시 실행, 실행된 A/B 비교, 전체 작성 UX 또는 생산성 개선으로 확대하지 않는다. configurationDigest=nil·실효 조건/전체 사람 시간 미확인과 기존 제한은 유지한다. 실제 범위는 [validation §67](workflow-mvp-validation.md)에 기록한다.

### 5.18 전체 원기록을 보존한 명시 회고 입력 선택 (P8-B19)

- 전체 입력(nil)은 기존 버전1·32KiB 제한을 유지한다. 사람 지정 `selectedEvidenceIDs`가 있는 요청만 버전2 투영으로 보낸다. 전체 원기록/해시·선택 원문·근거 정체성·원래 issues를 보존하며 미전달 ID 전부/전체 개수를 명시한다. 같은 요청 ID의 선택 변경은 재전송으로 처리하지 않는다.
- 선택하지 않은 본문은 provider 입력에 없고 인용할 수 없다. 고정된 범위 문구를 초안 limitations에 요구하며 UI에도 선택/전체/미전달 범위를 표시한다. 일부 입력의 정상 종료를 전체 근거를 읽은 회고 또는 해석 정확성으로 표시하지 않는다.
- 실제 패킷에는 지시문·요청·선택 근거·미전달 목록이 모두 포함된다. 하나의 큰 근거, 많은 미전달 ID 또는 issues 때문에32KiB를 넘으면 예약 전에 거절한다. 자동 선택/조용한 누락/한도 확대는 없다. 원래600초 전체가 기존 block 안에 들어가야 하며 metadata1MiB도 유지한다.
- usage는 원래 호출의 버전2 manifest/지시문 digest·600초 경계를 보존한다. 버전1 선언과의 불일치를 숨기지 않으며, 범위가 다른 회고를 동일 context 조건으로 비교하지 않는다. configurationDigest=nil·실효 조건/전체 사람 시간 미확인·actual gate 폐쇄를 유지한다.
- 두 프로젝트 전체 경로의 실제 결과와 한계는 [validation §68](workflow-mvp-validation.md)에 기록한다. 성공 작업의 선택 회고/보관/정산과 E2E 실패 작업의 보관/정산 거절을 구분하며 미실행 B 두 배정은 분모에 남긴다.

## 6. 비교 실험 프로토콜

### 6.1 A/B 조건

| 조건 | 작업 방식 | 통제 |
| --- | --- | --- |
| A: 수동 관리 | 사용자가 Codex 두 워커의 시작·맥락 전달·의존 순서·Claude 검토·통합·회고/정리를 직접 관리 | 기존에 잘 쓰는 도구/요약/병렬 작업 허용. 일부러 불편하게 만들지 않음 |
| B: MVP | 같은 목표를 앱의 계획·의존 실행·확인할 일·검토·회고 흐름으로 관리 | 같은 모델/effort·최대 동시 수·검토 지점·자동 보완 상한·테스트·기한 |

계획 입력부터 종료/정리까지 같은 시작과 끝을 사용한다. A에도 Claude 계획/변경 검토와 동일 결과물 요구를 둬 자동화와 검토 유무의 효과가 섞이지 않게 한다. 둘 모두 같은 최대 동시 실행 수를 허용한다. 수동 조건이 실제 평소 방식과 다르면 `동일 절차의 수동 관리 비교`라고 명시하고 다른 개발 도구 전체의 우열로 표현하지 않는다.

### 6.1.1 수동 A의 계측과 결과 제출

P8에 같은 provider adapter의 usage 관측과 타이머만 사용하는 수동 실행 경로를 둔다. 워커 시작/순서/입력·맥락 전달/검토 보완/종료는 사람이 결정하며 scheduler의 자동 의존 실행·context 선택을 사용하지 않는다. 최대 동시 수·읽기 전용 검토·출력/usage collector는 B와 동일하게 유지한다. 이 수동 경로의 차이를 study manifest에 명시한다.

A도 사전 base commit에서 작업하고 최종 candidate commit/tree, 검증 명령/평가표 version, 실행 시각/종료/결과, provider별 모든 호출의 ledger와 숫자 usage 근거를 제출한다. 각 호출은 trial/attempt·provider session/turn의 로컬 식별·counter epoch·model/CLI·source digest·집계 scope를 가진다. 기록 가져오기는 이 allowlist envelope만 받아 누락/중복/다른 trial 귀속을 거절한다. 임의 숫자 수기 입력은 `manual`이며 provider가 보고한 완전 usage로 승격하지 않는다.

외부 도구를 쓴 미계측 호출이 있거나 ledger 완전성을 확인하지 못하면 해당 trial을 숨기지 않고 K3 전체 개선율을 차단한다. A 계측이 준비되지 않은 파일럿에서는 K3를 **B의 관측 사용량 기술 지표**로만 보고한다. 한 provider만 완전하면 그 provider의 비교만 명시할 수 있고 전체 모델 소모 절감으로 확대하지 않는다. 따라서 수동 import 존재만으로 K3가 완전해지는 것도, 앱 밖 실행이 있다는 이유로 영구 산출 불가능한 것도 아니다.

### 6.2 표본·배정·실행

1. 공유 가능한 저장소와 작업 사양을 준비한다. 기능 추가·버그 수정·작은 리팩터링을 포함하고, 저장소/난이도/사전 지식으로 짝을 만든다. 동일 문제를 같은 사람이 두 번 풀어 정답을 외우는 효과를 피하도록 동등 난이도의 변형을 사용한다.
2. 사전 manifest에 시작 commit, 요구와 평가표, 비공개 또는 고정 acceptance tests, 모델/effort/CLI/app 버전, 지침 버전, 동시 수, 제한, cache 상태 관측 여부, 배정 seed를 기록한다. 타당성 확보를 위해 baseline도 동일한 평가 접근 권한을 갖는다.
3. AB/BA 순서를 균형 있게 무작위 배정한다. 서로의 산출물·회고·학습 규칙을 다음 조건에 제공하지 않는다. 사용자의 학습과 제공자 cache를 완전히 제거할 수 없음을 남긴다.
4. 첫 파일럿은 **작업 4쌍**으로 계측·평가표를 보정한다. 변경된 프로토콜의 파일럿을 본측정에 섞지 않는다. 본측정 제안은 **작업 12쌍**이며 통계 검정력으로 산정한 표본이 아니다. 시작 전에 실제 예산과 분산을 보고 고정한다.
5. 여러 프로젝트 관리는 두 프로젝트 작업을 한 block으로 동시에 배치한다. 12쌍이라면 두 작업씩 묶은 6개 대응 block이 될 수 있다. 같은 block의 작업·수십 개 agent call을 독립 표본 12개/수백 개로 부풀려 추론하지 않는다.
6. 작은 작업의 초기 기한 제안은 trial당 120분 경과 시간이다. 난이도별 기한이 필요하면 배정 전에 고정하고 대응 조건에 동일하게 적용한다. 기한 초과·취소·장애 trial을 기록하며 조용히 다른 문제로 교체하지 않는다.
7. 제공자 장애/한도·사용자 중단은 분리 표기하되 원래 배정 결과에 포함한다. 사전에 정한 외부 장애 민감도 분석을 추가할 수 있지만 유리한 분석만 발표하지 않는다.
8. 최종 산출물의 조건 표시를 가린 뒤 고정 테스트와 평가표로 평가한다. 개발자 본인만 평가하면 블라인드/독립 검증이라고 쓰지 않는다. 이후 다른 개발자 평가와 복수 사용자 재현으로 근거 수준을 높인다.
9. 동일 7일 관찰창에 추가 회귀/재오픈을 기록한다. 관찰 완료 전 결과는 예비 결과이며 mature 집단과 혼합하지 않는다.

동시 block은 두 trial의 요구 입력을 시작하는 공통 T0에서 같은 120분 기한을 사용하며, queue/Claude 검토 대기도 포함한다. 난이도별 다른 기한이나 순차 trial을 쓰면 배정 전에 manifest에 고정한다. Claude를 기다리는 시간은 경과 시간이고 사람이 실제 읽거나 응답한 구간만 K1이다. E2E/고정 acceptance tests는 배정 전 실험 준비자가 확정하며 준비·도구 학습은 별도 setup으로 기록한다. 작업 구현 중 고친 acceptance tests로 원래 평가를 대체하지 않는다.

합성 저장소의 7일 동안 실제 재사용/운영이 없으면 `노출 없음`으로 기록한다. 그때 회귀 0건은 실사용 품질 증거가 아니며, 활성 사용 여부와 관찰 coverage를 함께 제시한다.

### 6.3 분석과 귀속

모든 trial의 원래 값과 block별 A/B 차이를 먼저 제시한다. 조건별 K1/K2/K3와 paired 절대 차이를 함께 보여준다. 작은 자기 실험에서는 효과 크기·분포·표본을 보고하고 통계적 유의성이나 전체 사용자에 대한 인과 효과를 주장하지 않는다.

표본이 커져 구간 추정을 할 때는 사용자/작업 block의 상관을 반영하는 재표집 단위·seed·방법을 사전에 정한다. 세션/턴을 독립 표본으로 bootstrap하지 않는다. 여러 지표 중 유리한 것만 선택하지 않는다.

context 효율의 별도 원인을 확인하려면 후속 실험 C를 둔다. 동일한 MVP에서 지침/근거 구성 전략만 바꾸고 나머지 조건을 고정한다. A/B의 전체 사용량 감소만으로 특정 context 구성 기능의 효과라고 단정하지 않는다. 첫 MVP에는 이 분해 실험 실행을 필수로 넣지 않는다.

## 7. 이벤트와 저장 계약

원문 없는 측정 사건을 업무 상태 전이와 연결한다. 고빈도 출력 byte마다 DB commit하거나 측정 때문에 승인 경로를 장시간 기다리게 하지 않는다. 필수 상태 전이는 업무 transaction과 같은 순번으로 기록하고, usage/진단 event의 누락은 coverage로 드러낸다. 기존 승인 지연 문제를 기준 완화로 덮지 않는다.

공통 envelope: `event_id`, `schema_version`, `metric_version`, `study_id?`, `trial_id?`, `workflow_id`, `step_id?`, `attempt_id?`, `command_id?`, `sequence`, UTC timestamp, process/clock epoch, 가능할 때 monotonic duration, `source`, `coverage_status`. UI 날짜는 Asia/Seoul을 사용하며 UTC 원본을 보존한다.

| 사건 | 허용 내용 |
| --- | --- |
| workflow.created / plan.accepted / workflow.finished | ID·버전·시작/종료 상태·종료 이유 |
| attempt.started / finished | role/provider/requested/effective model·실행 scope·성공/실패·duration |
| request.created / resolved / expired / unknown | 요청 종류·원래 ID·target digest·처리 상태·대기 시간. 질문/답변 본문 없음 |
| context.prepared | manifest ID·역할·block 종류별 bytes·digests·필수 내용 생략 여부 |
| usage.observed | provider 원본 numeric fields·scope/counter epoch·cumulative/delta 의미·확인/누락 이유 |
| artifact.frozen / validation.finished / review.finished | artifact/plan digest·고정 테스트 ID·exit/timeout·검토 coverage·지적 집계 |
| merge.observed / retrospective.saved / session.archived | 실제 대상 commit·연결 ID·저장/보관 상태 |
| human.interval / human.correction | 시작/끝·작업/공통 조정 구분·보정 연결. 키 입력/화면 캡처 없음 |
| evaluation.recorded / survey.recorded | 평가표 버전·각 조건 결과·점수 또는 미응답·평가자 역할 |

이벤트는 `(source, source_event_id)` 또는 명시된 stable key로 중복 제거한다. 누적 usage의 최신값 교체와 business event append는 별도 처리한다. 누락/순서 역전/늦은 도착은 수치 확정 전에 대조한다. 앱 crash를 가로지르는 시간은 UTC 벽시계와 불확실성을 사용하고 서로 다른 monotonic epoch를 빼지 않는다.

측정용 로컬 저장은 workflow sidecar에 두되 기존 개인 원문 DB를 조사하지 않는다. 기준선은 별도 수동 trial 기록과 명시 import로 수집한다. 앱이 보지 못한 외부 사용량은 수동 근거가 없으면 unknown이다.

## 8. 성과 화면과 공개용 산출물

### 8.1 화면

- **사용 기록:** 기간·프로젝트 필터, 완료/실패/미확인 건수, 사람 시간, provider별 입력/출력, 만족도 분포. 모든 숫자에 범위·단위·coverage를 표시한다.
- **비교 측정:** study 조건, A/B의 분자/분모, paired 작업별 원자료, 절대 차이와 가능한 개선율, 품질/비용, 제외·누락·관찰창 상태. 표본이 없으면 빈 상태를 표시하고 예시 수치를 실제 데이터처럼 채우지 않는다.
- **측정 등록·기록:** 비교 측정에서 불변 사전 등록·block 시작·수동 계측 입력·반영 전 고정 평가/검증·전체 호출 정산을 조작한다. 저장 응답 불확실 시 재조회하고 등록 후 조건/배정과 고정 평가는 수정하지 않는다.
- **수동 A 작업 초안:** 사전 등록 전에 사람이 계획·단계·ID·역할·의존/경로/검증을 지정해 저장한다. 기존 계획을 확인하고 불확실한 저장을 재조회한다. provider 호출을 시작하지 않는다.
- **수동 A 실행 조작:** 사람이 선택한 계획/단계·호출 ID·의존 산출물을 예약하고, 준비한 실행 입력 파일을 대조·명시 제출한다. 원래 요청/복구·보완/회고 화면으로 이동한다. 새 초안의 실행 자원/문서 계약과 Codex 생산 호출의 지시문·의존 입력을 명시 준비하고, 종료 후 선택한 호출의 산출물을 검증·확정한다. Claude 계획/후보 종류와 지시문도 명시 준비한다. 후보 준비는 등록 검증 실행을 포함한다. 앞쪽 계획 검토는 상세에서 원래 입력/응답을 조회하고 사람이 결정한다. 승인 근거를 후속 의존으로 선택해 준비·제출하며 자동 호출하지 않는다. 두 프로젝트 순차 합성 경로의 명시 선택 P7 연결은 §68에서 검증했으며, 전체 작성 UX는 별도다.
- **작업 결과:** 해당 작업의 지침/산출물/usage/사람 시간/설문·평가 근거를 조회한다. 종합 AI 능력 점수·자기 채점의 통과 배지는 만들지 않는다.
- **회고 입력:** 전체 원기록을 보존하고 사람이 전달할 근거를 직접 선택할 수 있다. 선택은 빈 상태에서 시작하며 원문·패킷 크기·선택/전체/미전달 수를 확인한 뒤 제출한다. 저장된 호출에서도 선택 범위와 모든 미전달 ID를 조회하며 불확실한 저장은 재전송하지 않는다. 선택하지 않은 본문을 읽은 것으로 표시하지 않는다.

### 8.2 내보내기

명시적 `근거 내보내기`로 로컬 패키지를 만든다. 기본은 `study.json`, `trials.csv`, `metrics.csv`, `coverage.json`, `method.md`, `summary.md` 및 파일 hash manifest다. 원래 source code·대화·명령 본문·비밀값·절대 개인 경로·계정 ID는 제외한다. study 내부에서만 일관된 가명 ID를 사용한다. CSV의 수동 입력 문자열은 spreadsheet formula injection을 방지한다.

요약은 같은 metric version과 export dataset에서 계산한 값만 사용한다. Markdown 공개 문안은 초안이며 앱이 외부 사이트에 게시하지 않는다. 비공개 원문으로만 확인 가능한 근거는 `로컬 근거, 공개 패키지 미포함`으로 표시한다. 출처 hash만으로 진실성/개인정보 보호를 보장한다고 쓰지 않는다.

### 8.3 사용할 수 있는 주장 수준

| 근거 수준 | 허용되는 표현 | 확대하면 안 되는 표현 |
| --- | --- | --- |
| 설계/합성 테스트 | 의존 실행·중복 승인 차단을 합성 사례로 검증 | 생산성 향상 입증 |
| 본인 파일럿 | 개발자 본인의 지정 작업에서 관찰한 시간·사용량·만족도 | 일반 사용자 평균 개선 |
| 사전 고정한 대응 비교 | 명시한 모델·작업·표본·기간에서 A 대비 B의 관측 차이 | 모든 개발 작업/도구보다 우수 |
| 복수 사용자 재현 | 참여자·작업 범위와 불확실성을 함께 보고 | 누락된 집단까지 보편적 인과 효과 |

홍보/포트폴리오 문안에는 비교 방식, 사용자/작업/block 수, 기간, 버전, 원래 값과 차이, 완료율·품질, usage coverage, 한계를 같은 자료에 싣는다. 개선되지 않은 지표도 함께 표시한다. `2배 생산성`, `context 80% 절감` 같은 숫자는 실제 산식과 원자료 없이 작성하지 않는다.

## 9. 계측 검증과 사용 절차

합성 검증에는 중복 이벤트, 누적 usage reset, 누락 필드, 0분/0완료, 실패 비용 포함, overlapping human interval, 부분 관찰창, 다른 모델/metric version, 늦은 event, 비밀 필드·개인 경로 제거, CSV formula 문자열을 포함한다. A의 일부 usage 누락·수기 값의 provenance·block 공통 시간·미확인 평가 분모도 수기로 계산 가능한 fixture와 대조한다.

사용 절차는 study 생성 → baseline/trial manifest 고정 → 타이머/usage coverage 확인 → A/B 실행 → 고정 기준 평가 → 7일 관찰 → 전체 원자료 확인 → 익명 export 검증이다. 누락 시 해당 trial을 숨기는 대신 coverage와 영향받은 지표를 설명한다.

2026-12-07 현재 합성 usage 수집/원래 시도 보존(P3-J)과 제공자별 조회·trial 변환(P3-M)을 구현했다. [P3-M 검증](workflow-mvp-validation.md#23-p3-m-사용량-조회측정-연결-2026-12-07)의 `WorkflowUsageMeasurement`는 실패·취소·재시도·무효화된 후손을 포함한다. 누락/조회 오류는 0이 아니며, workflow 종료·모든 시도의 슬롯 반환·완전한 usage 전까지 trial coverage는 partial/unknown이다. outcome·사람 시간은 별도 평가값을 받아 사용하고 조회가 자동 평가/저장을 하지 않는다. synthetic oracle의 complete를 실제 CLI/과금/생산성 근거로 확대하지 않는다.

P7-A는 작업/초기 설정의 사람 타이머·선택 설문·보정을 연결했다. P8-A는 배정/block 기반 K1/K2/K3·설문/품질 순수 계산과 가명 JSON/CSV/Markdown 패키지 생성·검증·새 로컬 디렉터리 저장을 추가했다. [검증 §49](workflow-mvp-validation.md)가 실제 결과다. 공통 시간은 한 번 합산하고 trial에는 균등 배분한다. known call coverage와 불완전 ledger trial을 구분하며 전체 누락 provider도 남긴다. 수기 사용량을 provider 완전 usage로 인정하지 않는다.

`WorkflowMeasurementProjection`은 기존 usage의 숫자/coverage를 읽지만 accepted·전체 시간 포착·ledger 완전성·정산·configuration 동일성을 자동 확인하지 않는다. 사전 study/배정·고정 평가/결과 근거의 영속 gate 기반은 P8-B1, 수동 A collector/import/후보·완료 회고는 B7~B8, block 공통 타이머/P7 중복 방지는 B9에서 연결했다. 성과/명시 export UI는 B10, 두 프로젝트 순차 합성 경로의 선택 회고/보관/정산은 B19에서 확인했다. 전체 작성 UX·실행된 A/B는 남아 있다. package hash/재계산은 내부 일관성을 확인하며 실제 관측·사전 배정·독립 평가의 증명이 아니다. 모델/고정 protocol은 로컬 근거다.

P8-B1은 immutable protocol 본문/version·app version·seed·동일 시간 예산/균등 배분·base·평가표/고정 command/file digest와 실행 전 등록을 저장한다. 사람 수용/요구별 판단·같은 후보의 원래 검증 결과가 기한 안에 있어야 accepted이며, 늦게 저장한 평가와 늦게 끝난 검증을 구분한다. 정산은 원래 전체 호출/usage·종료 근거·외부 호출 확인 선언을 별도로 대조한다. 조회 중 원래 자료가 바뀌면 충돌, 저장 뒤 비용/사람 기록이 달라지면 미정산이다. [검증 §50](workflow-mvp-validation.md)의115개 통과 범위만 주장한다.

P8-B2는 역할별 requested model/effort/CLI/version·실행 hash, 지침 version/hash, 두 검토 지점·기존 정책 한도·cache 상태 **선언**을 구조화하고 사전 assignment에 고정한다. 원래 policy/이미 고정된 planning 지침과 대조하며, 실효 adapter/collector의 model/effort/CLI 근거는 아직 없으므로 config digest는 nil이다. Codex reportedModel이나 선언 hash를 실효 configuration으로 바꾸지 않는다. 사람 시간 전체 coverage·공통 시간도 확정하지 않는다.

실제 합성 Workspace의 계획·실행·두 Claude 검토·회고 원래5호출과 전체 종료 근거로 정산/재개방·저장 장애·늦은 usage를 검증했다([validation §51](workflow-mvp-validation.md)). 기존 delivery/보관은 execution 상태를 바꾸지 않으므로 검증된 보관 record와 현재 종료 digest가 같은 경우도 정산한다. accepted는 별도 사람 평가/원래 검증으로만 결정한다. 작은 회고 근거 fixture이며 대형 회고·native UI·실제 모델 검증은 아니다. API는 합성 전용이고 자동 실행/재호출·반영 승인이 아니다. 공개 package를 영속 study로 import하는 경로는 없다.

P8-B4는 별도로 고정한 optional 모델/effort를 실제 adapter 요청에 연결한다. usage의 `modelRequest`는 전체 요청 전달 경계에서 기록하고 원래 binding과 대조하며, 사전 선언과 다른 요청은 불일치다. 전송 전 실패/legacy는 nil로 남는다. 요청값은 실효 모델/effort나 CLI 버전의 증명이 아니며 configurationDigest는 계속 nil이다. 실제 전송/모델 gate와 공개 숫자 allowlist를 유지한다([validation §53](workflow-mvp-validation.md)).

실행 명령과 파일별 구현 순서는 [계획 P1/P3/P7/P8](workflow-mvp-implementation-plan.md)에 정의한다. 실제 측정 시작은 모델 사용과 선정 저장소 전송 범위가 별도로 허용된 뒤 진행한다.

## 10. 참고 근거와 적용 한계

2026-12-06 확인. 아래 문서는 측정 원칙/필드 의미의 근거이며 이 제품의 개선 효과를 입증하는 데이터가 아니다.

- [OpenAI Evaluation best practices](https://developers.openai.com/api/docs/guides/evaluation-best-practices): 목표별 평가, 사람 평가와 자동 검증의 결합, 모델 평가 편향을 고려하는 근거. 본 설계의 표본 수·개선 목표를 제공하는 문서는 아니다.
- [NIST Randomized block designs](https://www.itl.nist.gov/div898/handbook/pri/section3/pri332.htm): nuisance factor를 block으로 통제하고 배정 순서를 무작위화하는 근거. 동일 사람이 한 과제를 반복하는 학습 효과가 사라진다는 보장은 아니다.
- [Codex App Server](https://learn.chatgpt.com/docs/app-server): token usage event·승인 식별자 계약의 공식 참조. 설치 CLI의 실제 필드·누적 의미는 고정 버전으로 따로 검증한다.
- [Claude Prompt caching](https://platform.claude.com/docs/en/build-with-claude/prompt-caching): Messages API의 cache/input 토큰 의미. CLI 집계가 동일하다는 증거로 바로 대체하지 않는다.
- [Claude 비대화형 실행](https://code.claude.com/docs/en/headless): 구조화 출력·비대화형 실행 후보. 현재 Ploc의 자동 검토/usage 수집이 구현됐다는 근거가 아니다.
