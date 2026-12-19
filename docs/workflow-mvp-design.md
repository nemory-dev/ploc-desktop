# 다중 프로젝트 작업 자동화 MVP 설계

> 작성: 2026-12-06 · 상태: Claude 문서 검토·지적 반영과 P0부터 정적/합성 진행 승인. 제품 구현·제품 CLI smoke·성과 측정은 미착수.
> 정적 대조 기준: HEAD `b042386` 및 현재 checkout. 기존 미커밋 문서 4개를 보존한다.

관련 문서: [구현 계획](workflow-mvp-implementation-plan.md) · [성과 측정 설계](workflow-mvp-evaluation.md) · [기존 아키텍처](architecture.md) · [현재 상태](context/MASTER_PLAN.md).

## 1. 목적과 결정

여러 프로젝트의 개발 작업을 맡기고, 사용자는 한 화면에서 필요한 판단만 처리한다. 앱은 계획·의존 관계·실행·검토·통합·검증·회고·세션 보관을 이어준다. 첫 사용자는 본인의 Mac 사용자이며, 실사용 근거를 얻은 뒤 다른 사용자로 확장한다.

- 기존 Ploc 저장소와 Swift 실행 기반을 재사용하고, 새 workflow 모듈을 기존 SwiftPM target 안에 분리한다. 다른 제품을 처음부터 재작성하거나 기존 기록을 일괄 이전하지 않는다.
- Codex가 계획·구현·수정·회고 초안을 맡는다. Claude는 계획 확정 전과 변경 합치기 전의 필수 읽기 전용 검토자다.
- 실행 순서·동시 실행 한도·상태 전이·승인 전달·복구는 결정적인 프로그램 로직이 책임진다. 상시 PM 모델 호출은 두지 않는다.
- 최신 승인은 이 문서들의 Claude 검토·지적 반영과 P0부터의 정적/합성 구현이다. 승인된 문서 리뷰 외의 실제 모델 smoke·추가 개인 자료 전송·Git commit/push/PR·서비스/계정 변경은 별도 경계다. [검토 기록](workflow-mvp-claude-review.md)을 따른다.
- 기술·수치 기본값은 초기 구현 기준이다. 성능 향상률·이용자 효과·운영 안정성을 이미 검증했다는 의미가 아니다.

## 2. 사용자 용어와 정보 구조

| 용어 | 의미 | 예 |
| --- | --- | --- |
| 프로젝트 | 저장소·지침·검증 설정을 공유하는 공간 | Ploc Desktop |
| 작업 | 사용자가 맡긴 하나의 목표 | 로그인 기능 추가 |
| 단계 | 의존 관계에 따라 실행되는 작업 단위 | API 계약, 서버 구현, 화면 구현 |
| 실행 기록 | 단계의 개별 시도·세션·명령·검증 기록 | 최초 구현, 수정 1회 |
| 회고 | 작업 전체의 결과·문제·개선 제안을 근거와 묶은 문서 | 로그인 기능 추가 회고 |

최상위 메뉴는 **확인할 일 / 프로젝트 / 회고 / 성과**, 하단은 **설정**이다. `PM`, `오케스트레이터`, `DAG`, `lane`은 제품 메뉴에 노출하지 않는다. 제공자는 필요한 곳에서 `Codex · 구현`, `Claude · 검토`처럼 역할과 함께 표시한다.

| 화면 | 핵심 내용 | 주요 행동 |
| --- | --- | --- |
| 확인할 일 | 모든 프로젝트의 질문·권한·계획·합치기·복구 요청 | 응답, 허용/거절, 계획 시작, 변경 확인 |
| 프로젝트 | 진행 중인 작업 요약, 지난 작업, 저장소 설정 | 프로젝트 추가, 새 작업 |
| 새 작업 | 목표, 완료 조건, 제약, 선택한 프로젝트 설정 | 계획 만들기 |
| 작업 계획 | 단계 목록·의존 그래프·완료 조건·Claude 의견·계획 버전 | 단계/선행 관계 수정, 계획 승인하고 시작 |
| 진행 상황 | 단계 상태·선행 결과·담당 역할·요청·검증 결과 | 단계 상세, 새 단계 시작 멈추기, 실행 중단 |
| 변경 사항 | 통합 diff·테스트·Claude 검토·지적 처리 이력 | 로컬 대상 브랜치에 합치기, 수정 요청 |
| 회고 | 작업별 목록, 결과·실패·근거·개선 제안 상세 | 다음 작업부터 적용, 보류, 제외 |
| 성과 | 이번 사용 기록, 비교 측정, 품질·사용량·누락률 | 비교 조건 선택, 측정 시작, 근거 내보내기 |
| 설정 / 프로젝트 설정 | 제공자 연결, 공통/프로젝트 지침, 실행 한도, 테스트 명령 | 설정 확인·변경 |

`성과`는 이번 추가 요구다. 첫 버전은 로컬 집계와 수동 기준선 입력/가져오기, JSON/CSV/Markdown 내보내기까지이며 외부 분석 서비스·공개 대시보드 자동 게시는 포함하지 않는다. 상세 정의는 [측정 설계](workflow-mvp-evaluation.md)를 따른다.

## 3. MVP 경계

| 포함 | 후속 범위 |
| --- | --- |
| 단일 사용자, macOS, 앱 실행·Mac 깨어 있는 상태 | Windows/Linux, 다중 사용자, 서비스 상주·잠자기 중 실행 |
| 여러 로컬 Git 프로젝트, 프로젝트마다 활성 작업 1개 | 한 저장소의 여러 목표 동시 변경, 저장소 간 의존 그래프 |
| Codex 동시 실행 2개, Claude 검토 1개 | 동적 모델 라우팅·Claude 구현 워커·원격 워커 |
| 목표 또는 붙여 넣은 계획에서 초안 생성·Claude 검토 | 범용 workflow 시각 편집기, 임의 플러그인 실행 |
| 단계별 격리 공간과 선행 산출물 전달 | 외부 앱에서 시작한 임의 세션 인수 |
| 등록된 명령으로 사전 테스트·합친 커밋 E2E | 테스트 없는 프로젝트의 E2E 자동 구축 |
| 사용자 승인 후 로컬 대상 브랜치 반영 | GitHub PR/push·배포·DB migration 자동 실행 |
| 작업 회고·세션 자동 보관·개선안 선택 적용 | 원문/worktree 자동 삭제, 전역 규칙 자동 변경 |
| 버전별 지침 전달 기록·기초 성과 측정 | 벡터 검색·고급 RAG, 상용 과금·팀 분석 |

첫 파일럿은 E2E가 준비된 합성/공유 가능한 저장소 두 개로 수행한다. 처음부터 개인 저장소나 기존 작업 DB를 자동 가져오지 않는다. 기존 일반 작업·모바일 연결·비교 검토·원문 검색은 기존 경로를 보존한다.

## 4. 정상 흐름과 사람의 개입

```mermaid
flowchart TD
    A[새 작업: 목표와 완료 조건] --> B[Codex 계획 초안]
    B --> C[Claude 계획 검토]
    C --> D[계획 승인하고 시작]
    D --> E[Codex 단계 실행]
    E --> F[결과 통합과 테스트]
    F --> G[Claude 변경 검토]
    G --> H[검토한 변경 합치기]
    H --> I[합친 커밋 E2E]
    I --> J[회고 저장과 세션 보관]
    C -.보완.-> B
    G -.수정.-> E
    E -.질문과 권한.-> K[확인할 일]
    I -.실패.-> K
```

1. 프로젝트 등록은 저장소·CLI 위치·대상 브랜치·검증 명령·지침을 확인한다. 등록만으로 모델을 실행하지 않는다. `계획 만들기`는 표시된 코드/지침 범위의 모델 전달과 계획/검토 사용량을 알리고 시작한다.
2. 계획에는 단계 목표, 선행 단계, 허용 변경 범위, 산출물, 검증 명령, 완료 조건, 시간/재시도 한도를 포함한다. 빈 목표·순환 그래프·없는 선행 ID·무검증 완료 조건은 실행 전에 거절한다.
3. Claude가 해당 계획 버전과 코드 기준을 검토한다. 범위 안 보완은 Codex에 전달하며 검토 지점별 자동 보완은 최대 2회다. 새로운 비용/권한/요구 범위 또는 해결되지 않은 의견 충돌은 사람에게 올린다.
4. `계획 승인하고 시작`에서 작업 전용 공간 수정·중간 커밋·등록된 테스트·정해진 반복 범위를 보여준다. 이 승인으로 대상 브랜치 반영·외부 게시·사용량 무제한을 허용하지 않는다.
5. 실행 가능한 단계를 선택해 Codex 한도 안에서 실행한다. 동일 저장소의 Git metadata 변경·통합과 같은 공유 작업은 직렬화한다. 프로젝트 간에는 순환 배정하여 한 프로젝트의 독점을 막는다.
6. 검증된 산출물을 후속 단계에 전달한다. 워커의 완료 문장·프로세스 exit 0·세션 종료만으로 단계 완료를 판정하지 않는다.
7. 통합 결과를 테스트하고 Claude가 불변 후보를 검토한다. `로컬 <대상 브랜치>에 합치기`는 그 후보와 대상 HEAD에 묶는다. 코드·계획·대상 HEAD가 바뀌면 기존 검토/승인을 무효화하고 다시 확인한다.
8. 합친 정확한 커밋으로 E2E를 실행한다. 성공하면 작업 결과를 확정하고 회고를 생성한다. 실패하면 `반영됨 · 검증 실패`와 후속 작업 초안을 남긴다. 자동 revert·자동 후속 작업 시작은 하지 않는다.
9. 회고/근거 저장·실행 종료를 확인하고 완료 세션을 활성 목록에서 보관한다. 회고 생성 실패는 개발 결과와 분리해 그 단계만 재시도한다. 중단·미확인 작업은 자동 완료/보관하지 않는다.

## 5. 화면의 세부 동작

### 5.1 확인할 일

- 요청이 오래된 순서가 기본이며 프로젝트·종류·미처리 필터를 제공한다. 완료 이력은 별도로 열 수 있다.
- 행에는 프로젝트/작업, 질문 또는 요청, 발생 시각, 기다린 시간, 막힌 단계 수를 표시한다. 과장된 우선순위 점수는 만들지 않는다.
- 우측 상세에는 배경 요약, 원래 요청, 실제 명령/변경 범위, 선택지/자유 입력, 출처를 둔다. 비밀 답변은 일반 이력/성과 이벤트에 저장하지 않는다.
- 버튼 응답은 LLM을 거치지 않고 원래 요청 ID·run generation·target digest·기한을 검사하는 라우터로 전달한다. `전달 중`, `접수됨`, `결과 미확인`, `만료됨`을 구분한다.
- 승인 대기 슬롯은 실제 실행 수명으로 관리한다. 기다리는 실행을 임의 종료/재개해 슬롯을 늘리지 않는다. 사용자에게 다른 프로젝트가 실행 한도를 기다리는 이유를 표시한다.
- 빈 화면은 `확인할 일 없음 · 2개 프로젝트에서 3단계 진행 중`처럼 실제 집계를 보여준다.

### 5.2 작업 계획과 진행 상황

- 계획은 목록에서 단계 설명·선행 관계를 수정하고 그래프에서 관계를 확인한다. 드래그로 임의 workflow를 만드는 기능은 제외한다.
- 노드 상태: `미착수 / 실행 대기 / 진행 중 / 응답 대기 / 검증 중 / 완료 / 실패 / 선행 단계 대기 / 상태 확인 필요`.
- `3/8단계 완료`와 현재 차단 이유를 표시한다. 모델이 추측한 퍼센트·예상 완료 시각을 사실로 표시하지 않는다.
- 단계 상세에는 산출물 버전, 선행 결과, 시도 횟수, 검증·검토 근거, 전달 지침, 실행 기록을 둔다. 색상 외 상태 텍스트·아이콘을 사용한다.
- `새 단계 시작 멈추기`는 실행 중 단계를 유지하고 스케줄링만 중지한다. `실행 중단`은 소유 프로세스 종료를 확인하며 파일을 되돌리지 않는다.

### 5.3 변경 사항·회고·성과

- 변경 사항은 통합 후보 기준 diff와 테스트 결과를 보여준다. 일부 자료 생략·권한 문제·검토 실패는 항상 표시한다.
- 회고는 목록과 상세로 나누고 작업/기간/상태 필터를 제공한다. 개선 제안 적용 전 지침/절차 변경을 확인하며 새 버전을 다음 작업부터 사용한다.
- P7-F는 회고 근거에 묶인 사람 작성 추가 절차와 diff·적용/보류/제외 이력을 연결한다. 적용된 절차는 해당 프로젝트의 새 작업 생성 시 버전을 고정하고 계획·실행·재개방에서 같은 내용을 대조한다. 기존 필수 지침/권한·원래 scope/manifest·결과는 바꾸지 않는다. 등록 부재는 읽기 전용이며 저장 미확인 뒤 원래 ID를 조회한다. 누적 추가 방식으로 자동 제안/기존 적용문 수정·철회는 후속이다. [validation §48](workflow-mvp-validation.md)의 실제 결과와 결합 실패를 따른다.
- P7-E는 완료 회고 생성/원래 호출 확인 뒤 P7-D와 같은 gate로 자동 보관한다. 보관 오류는 저장된 회고/개발 결과를 실패로 바꾸지 않으며, 초안/보관이 공유 모델을 통해 receipt를 다시 조회한다. 겹친 오래된 조회 뒤에도 새 기록을 읽고 활성/보관 목록을 갱신한다. 읽기 전용 load/open은 재실행하지 않으며 미확인 저장은 재개방 후 receipt 조회·기존 명시 보관으로 복구한다. 개선/미래 지침·P8 및32KiB 초과 대형 회고는 남아 있다. [validation §47](workflow-mvp-validation.md)의 실제 합성 검증과 정적 렌더 한계를 따른다.
- P7-D는 정확한 결과/회고·모든 원래 호출과 자식의 종료 근거를 대조한 명시 보관을 연결한다. 별도 receipt/event를 저장하고 활성/보관 목록에서 원래 결과를 유지한다. 자동 보관 연결·개선/미래 지침과 대형 회고 생성은 남아 있으며 [validation §46](workflow-mvp-validation.md)을 따른다.
- P7-C는 저장된 근거로 읽기 전용 합성 Codex 초안·관찰/가설·ID/hash/원문 인용 검증·동일 작업 usage·회고 실패만 재시도를 실제 화면에 연결한다. 새 호출 이력은 원래 workflow/manifest와 분리하며 unknown은 원래 종료 근거 조회로만 해결한다. 기존32KiB 입력 한도 초과는 예약 전에 거절하고 자르지 않는다. 대형 근거 분할/보관/개선·미래 지침은 후속이며 [validation §45](workflow-mvp-validation.md)를 따른다.
- P7-B는 회고의 근거 수집·저장·목록/상세/작업명·기간·상태 필터를 연결한다. 결과/실패·사람 개입·검증·usage·원래 manifest를 출처 ID/hash와 수집 시점으로 보존하며 관찰과 원인 분석을 구분한다. source CAS·중복 요청·저장 미확인·손상/외래 응답을 처리한다. 합성 작업의 근거 저장은 완료/종료/보관을 의미하지 않는다. Codex 초안/회고 usage·회고만 재시도·보관·개선 diff/미래 지침 적용은 후속이며 [validation §44](workflow-mvp-validation.md)를 따른다.
- 성과는 기본 `사용 기록`, 명시적 실험인 `비교 측정` 두 보기다. 시간·입력 사용량·검증 완료율과 표본 수/coverage를 함께 표시한다. 비교군이 없으면 개선율은 표시하지 않는다.
- P8-A는 배정 전체의 순수 계산과 숫자/enum/가명 ID만 담는 로컬 공개 패키지 라이브러리까지 구현했다. 원래 provider/사람 기록은 관측값으로 변환하며 평가/정산·전체 ledger를 추정하지 않는다. study 사전 등록·수동 A/block 계측·성과/명시 export UI는 후속이다. [validation §49](workflow-mvp-validation.md)를 따른다.
- 작업 종료의 만족도는 선택 입력이다. 미응답은 0점/만족으로 채우지 않으며 정상 작업 종료를 막지 않는다.
- P7-A는 작업 상세 상단에 사람 타이머·선택 설문·보정 이력을 연결한다. 저장소 전체 단일 타이머, 작업/초기 설정 분리, 재개방·시계 변경의 미확인 시간, 원기록 보존·중복/저장 결과 확인을 제공한다. 기록된 구간 합계를 전체 시간 포착으로 확정하지 않으며 회고/보관·미래 지침과 P8 block 공통 시간/성과/export는 후속이다. [validation §43](workflow-mvp-validation.md)를 따른다.

## 6. 책임·상태·저장 경계

| 구성 | 책임 | 권한 밖 |
| --- | --- | --- |
| 계획/검토/회고 에이전트 | 제안·분석·근거 있는 초안 | 상태 정본 직접 수정, 사용자 승인 대행 |
| WorkflowScheduler | 준비 단계 선택, 전역/프로젝트 자원 한도, 멈춤 | 자연어로 완료 추정 |
| WorkflowCoordinator | 명령 접수·저장·호출·복구, UI 이벤트 | 외부 세션의 소유권 추측 |
| 제공자 어댑터 | 실행/이벤트/질문/중단/지원 가능한 재개 | 다른 제공자 기능을 지원한 것처럼 대체 |
| Runtime host/journal | 소유 프로세스·실행·제공자 승인·receipt | workflow 계획의 최종 권위 |
| WorkflowStore | 작업·계획·단계·검토·산출물·회고·측정 상태 | runtime 승인 내용을 복제해 독립 승인 |

새 저장소는 선택한 storage directory의 `Workflows/v1/workflow.sqlite`와 private artifact 디렉터리다. 기존 원문 DB·runtime journal schema 6·legacy JSON은 migration하지 않는다. 업무 상태의 정본은 WorkflowStore, 실제 프로세스/승인의 정본은 기존 runtime이다. UI는 이 둘의 식별자 연결을 통해 투영한다.

두 DB를 하나의 원자적 transaction처럼 취급하지 않는다. workflow intent 저장 → 같은 command ID로 runtime 제출 → receipt 조회 → workflow 상태 반영 순서로 복구한다. 재시작 후 접수 미확인은 조회로 해결하며 새 ID로 자동 재실행하지 않는다. 실행 효과가 불확실하면 `상태 확인 필요`에서 후속 단계를 차단한다.

### 6.1 미확인 실행과 슬롯 복구

현재 runtime은 `accept` transaction에 run/command hash/receipt를 저장한 **뒤** 준비 자식을 만들고, 별도 dispatch intent를 저장한 뒤 GO를 보낸다. receipt 없는 spawn을 정상 경로로 가정하지 않는다. 단, 조회 중인 제출·다른 저장소·손상/교체·이전 epoch 때문에 `notFound` 하나만으로 미제출을 확정할 수도 없다.

| 관측 | 업무 판정과 다음 행동 |
| --- | --- |
| workflow의 runtime 제출 미착수, 같은 journal 정체성/완전성 확인, 제출 중 요청 없음, receipt 없음 | 미제출 확정. 사용자 재개 후 현재 scope로 새 실행 승인을 만들 수 있음 |
| receipt 있음, 보존된 완전한 journal 이력에서 runtime dispatch checkpoint 미도달 확인 | 접수·미dispatch(`acceptedNotDispatched`). 준비 자식 종료까지 관측하면 미실행 종결·슬롯 반환, 사용자 재개 때 새 command ID의 시도 허용. 종료/이력 완전성 미확인은 슬롯 유지 |
| 같은 payload hash의 receipt와 진행 실행 존재 | 접수·진행. 재제출 없이 원래 실행 조회 |
| 같은 run/generation의 종료 및 결과 근거 확인 | 종료 관측. 검증/산출물 조건을 별도로 검사 |
| 나머지, 조회 오류, runtime 제출 시작 후 receipt 없음 | 판정 불가. 자동 재제출·새 ID 재실행 금지 |

동일 ID/동일 payload의 재접수는 원래 receipt만 돌려주고 다른 payload는 거절한다. 복원 후 epoch/revision을 바꾸어 같은 ID를 재전송하지 않는다. 현재 runtime receipt는 자동 삭제하지 않으며 용량 한도에서 차단한다. 이후 정리 기능을 추가하더라도 미해결 intent가 참조한 receipt/tombstone은 보존하고 `기록 없음`과 `기록 제거됨`을 구분해야 한다.

접수·미dispatch는 복원 코드가 receipt를 unknown으로 바꾸기 전의 durable milestone/이력으로 판정하며 현재 상태 문자열에서 역추정하지 않는다. 필요한 이력이 없거나 준비 자식 identity/종료를 입증하지 못하면 판정 불가로 남긴다. 기존 runtime을 직접 SQL로 수정하지 않고 P3의 검증된 로컬 복구 경로만 사용한다.

살아 있거나 생존 여부가 불명인 실행은 provider 슬롯을 점유한다. 화면에는 원래 프로세스 identity/마지막 관측과 `종료 확인`, `결과 검토`, `작업 포기`를 제공한다. PID·시작 시각·boot/PGID를 확인할 수 없는 프로세스는 자동 종료/채택하지 않는다. 포기/실패 표시만으로 슬롯을 반환하지 않으며, 종료 관측 또는 외부 효과 미발생 증거가 있어야 반환한다. 결과 채택에는 고정 검증·artifact·현재 검토가 필요하다. 복구 자체는 retry budget을 소비하지 않고 새 실행 시도는 소비한다. 두 슬롯이 모두 불명 상태면 실행을 멈추고 정확한 종료 확인을 요구한다.

| 모델 | 필수 정보 |
| --- | --- |
| Project | canonical repository identity, target ref, instruction/test configuration version |
| Workflow | project ID, goal, accepted plan version, state, limits, pause state |
| PlanVersion / Step | immutable version/hash, role, dependency IDs, allowed scope, completion criteria |
| Attempt | step ID, provider/role, runtime workspace/run/session ID, generation, command ID, outcome |
| Artifact | immutable commit/tree/patch digest, producing attempt, base and dependency artifact IDs |
| Review | plan/candidate/base digest, reviewer/effective model, findings, coverage, raw result reference |
| Request | type, exact target, revision/deadline, original runtime approval reference or workflow action |
| ContextManifest | instruction versions, selected evidence IDs/digests/bytes, omissions, role |
| Retrospective / Improvement | workflow/attempt/evidence refs, fact/hypothesis, proposed rule diff, disposition |
| Measurement | study/trial/event IDs, metric version, provenance/coverage, numeric values; 원문 없음 |

## 7. 산출물과 완료 조건

- 선행 결과를 코드 상태로 전달한다. 각 단계는 승인한 기준 commit과 필요한 선행 artifact를 합성한 입력 commit에서 시작한다. 공통 조상의 변경을 중복 적용하지 않도록 artifact ancestry를 기록한다.
- 단계 입력의 통합 충돌은 실행 전에 `해결 필요` 요청으로 전환한다. 후속 워커에게 서로 다른 기준의 diff를 던지고 해결됐다고 가정하지 않는다.
- 작업 전용 worktree는 파일 작업 공간의 분리다. OS 권한·Git 공통 metadata·계정의 보안 격리를 뜻하지 않는다. 파일/네트워크 권한은 제공자와 runtime 정책으로 별도 검사한다.
- 단계 완료에는 산출물 확정과 사전 정의한 검증 결과가 필요하다. 자동 테스트가 의미 없는 설계 단계는 계약 필드 검사와 승인된 검토 기준을 사용한다.
- 코드 테스트는 앱이 등록한 명령을 소유 프로세스로 실행해 exit·timeout·로그·대상 digest를 보존한다. 모델의 테스트 통과 요약만 수집하지 않는다.
- 최종 대상 반영은 대상 HEAD 기대값 검사와 저장된 merge intent를 사용한다. 실행 중 외부 변경·충돌·재시작 시 관측으로 결과를 확인하며 임의 reset/재머지하지 않는다.

### 7.1 artifact 계보와 재시도

코드 artifact의 정본은 **입력 commit을 parent로 가진 불변 commit**이며 tree OID·patch digest는 검증/표시 근거다. plan/회고 문서는 별도 typed artifact로 저장한다. 워커가 만든 임의 commit 이력을 그대로 채택하지 않고 검증된 최종 tree를 기록된 입력 parent에 고정한다. `refs/ploc/workflow/<workflowID>/<artifactID>`로 commit을 보존하며 보관 때 ref를 지우지 않는다. 이 ref는 비밀 경계가 아니며 사용자가 `push --mirror`하면 포함될 수 있다. 앱은 push/mirror·ref 자동 정리를 하지 않고 작업 승인에 로컬 ref 생성을 포함한다.

합성 순서는 승인 plan의 위상 순서와 Step ID 정렬로 고정한다. Git 버전·merge 전략/옵션·merge-base·parent OID 순서·commit message/author/committer/timestamp를 manifest에 고정하고 동일 입력 재조립에는 같은 metadata를 사용한다. hook/fsmonitor/외부 diff는 끄고 실행 filter/custom merge driver·지원하지 않는 submodule은 거절한다. 임의 사용자 config를 적용해 동일 결과라고 가정하지 않는다. P3에서 동일 tree/OID 재현·diamond 공통 조상 1회·gc 후 보존을 검사한다.

실패한 최초 시도의 재시도는 원래 입력 commit에서 시작한다. 검토 보완은 명시적으로 선택한 직전 artifact를 입력으로 하는 **새 attempt**다. 선행 artifact가 교체되면 이를 소비한 후손과 기존 candidate/review는 `stale`로 표시한다. 실행 중 후손은 정확히 중단하고 종료 확인 전 슬롯을 반환하지 않는다. 이미 완료한 후손도 자동 재사용하지 않는다. 사용자 재개 후 새 입력으로 다시 실행하며 기존 근거는 보존한다. 최종 후보는 현 plan의 모든 필수 코드 단계 완료를 확인한 뒤 그 코드 artifact DAG의 sink들을 한 번만 합성한다. 문서 단계는 코드 sink 계산에서 제외하되 완료 조건에서는 제외하지 않는다.

P6-D의 합성 화면은 현재 후보의 코드 artifact 하나와 4KiB 이하 보완 지시를 선택해 확정한다. 입력 선택과 영향받는 단계의 무효화·재시도 허용·일시정지를 한 aggregate 갱신으로 저장하며, 사용자의 별도 재개 전에는 새 명령을 예약하지 않는다. 새 시도는 직전 artifact만 직접 parent로 사용하고 원래 의존 artifact 목록을 별도로 대조한다. 같은 단계의 과거 artifact는 명시 보완 계보에서만 허용하고, 오래된 후손과 새 조상의 혼합은 거절한다. 현재 후보 검토/등록 target을 다시 확인하며 반영 intent·미종료/미확인 제공자·기한 경과·시도 한도 초과는 보완을 차단한다. 현재 후보는 모든 생산자가 끝난 gate이므로 실행 중 후손이 있으면 선택 자체를 거절하고 슬롯을 반환하지 않는다. 기존 retry의 최초 입력 재시도와 구분한다. [검증 §35](workflow-mvp-validation.md)를 따른다.

### 7.2 로컬 반영과 중단 후 판정

첫 MVP는 **등록한 clean 대상 checkout에 현재 checkout된 브랜치**만 반영한다. detached/bare 저장소·다른 linked worktree에 checkout된 대상·다중 checkout·dirty index/worktree는 거절한다. 대상 ref/expected OID/candidate OID와 index tree·checkout identity를 merge intent에 보존한다. candidate는 expected의 자손이어야 한다.

등록/반영 전 sparse-checkout·skip-worktree·assume-unchanged·smudge/clean/LFS filter·custom merge driver·submodule을 검사해 지원하지 않는 설정은 거절한다. 사용자 설정을 해제하거나 Git config를 전역 변경하지 않는다.

실행 절차는 기존 Git 공통 잠금 안에서 재검사 → `git update-ref <ref> <candidate> <expected>`의 비교 후 갱신(CAS) → 별도 checkpoint → `git read-tree -m -u <expected> <candidate>`의 두 tree 갱신 → ref/index/worktree 재검사다. 모든 명령은 고정 argv와 hook/fsmonitor/외부 driver 차단 정책을 사용한다. 두 tree 갱신이 사용자 변경을 덮어쓰지 않고 거절하는지 P6 합성 시험으로 확인하기 전 활성화하지 않는다. HEAD symbolic ref/checkout이 바뀌거나 어느 명령이 실패하면 자동 reset/checkout/재반영하지 않는다. ref와 파일 변경은 하나의 원자 연산이 아니며 외부 Git 도구를 앱 잠금으로 통제한다고 주장하지 않는다.

| 재시작 관측 | 판정 |
| --- | --- |
| ref = expected, index/worktree = 기록한 원상태, 실행 중 명령 없음 | 미반영. intent 취소 또는 새 사용자 승인 |
| ref = candidate, index/worktree = candidate, clean | 반영됨. 정확한 candidate의 E2E로 진행 |
| ref = candidate, 파일 불일치 또는 관측 실패 | 반영됨·상태 확인 필요. 자동 복구 쓰기 금지 |
| ref/checkout이 다른 값 또는 실행 중 명령 생존 불명 | 외부 변경/판정 불가. 사용자 확인, 새 후보/검토 필요 |

target 이동은 기존 승인을 무효화한다. 다시 검토하면 Claude 슬롯·usage와 원래 작업 기한을 소비하고 기한/자동 보완 예산을 초기화하지 않는다. 외부 변경 때문에 반복된 재구성도 변경 검토 보완 예산에 포함한다.

CAS 뒤 파일 갱신이 중단되면 확인할 일에서 `브랜치만 반영됨 · 파일 갱신 필요 · 이 상태로 커밋하지 마세요`와 차이를 보여준다. ref=candidate이고 index/worktree가 기록한 원상태와 정확히 같으며 실행 중 명령이 없을 때만, 새 사용자 승인을 받아 `파일 갱신 완료`로 같은 두 tree 갱신을 시도한다. 다른 상태에서는 쓰기 없이 수동 확인으로 남긴다. E2E는 반영된 정확한 candidate OID의 전용 검증 worktree에서 실행하고 등록 checkout을 빌드/테스트 cwd로 쓰지 않는다. 전후 등록 checkout 불변도 확인한다.

P6-C의 합성 E2E는 optional `e2eCommand`(별도 ID·executable·arguments·workingDirectory·environment·timeout)를 최초 등록/계획 scope에 고정한다. 미등록은 미설정으로 표시하며 기존 후보 검증을 재사용하지 않는다. 별도 E2E intent는 원래 merge intent와 journal·runner 등록·반영 checkout snapshot에 묶인다. 준비 Git 명령과 검증 명령을 각각 durable 자식/GO/종료 기록으로 실행하며, 생성 디렉터리 identity를 GO 전에 다시 확인한다. 결과 저장 전 원래 승인 현재성과 target checkout 불변을 확인한다. 재시작은 관측 전용이고 중단 기록의 자동 재실행·worktree 삭제를 하지 않는다. [검증 §34](workflow-mvp-validation.md)의 실제 범위와 미완료 gate를 따른다.

P6-E의 합성 후속 초안은 종료·대상 보존이 확인된 실패/시간 초과 E2E에서 명시 생성한다. 원래 작업·candidate/artifact·검토/반영·E2E intent/journal digest와 실패 fingerprint를 `WorkflowRecord.failureOrigin`에 보존한다. 같은 근거는 기존 초안을 열며, source 현재성 검사와 초안/생성 이벤트 저장은 같은 store 잠금/트랜잭션 경계에 있다. 새 초안은 현재 반영 후보 기준의 planning scope를 가지며 사용자가 별도 계획 생성을 시작한다. 원래 반영/실패를 변경하거나 새 모델/구현/E2E를 자동 실행하지 않는다. 근거 원문은 원래 작업에서 조회하고 초안의 제한된 발췌·출처는 필수 goal 입력으로 전달한다. [검증 §36](workflow-mvp-validation.md)을 따른다. 전체 상태·미반영 intent 취소/새 승인·미확인/기한 경과 복구는 후속이다.


P6-F는 명시 상세 조회에서 현재 반영 상태와 원래 E2E/실패 후속 근거를 하나의 진행 요약으로 연결한다. `WorkflowDeliveryProgress`는 저장된 aggregate를 변경하지 않는 관측값이며 새 실행 권한이 아니다. 진행 화면은 확인 시각·정확한 후보와 완료/미설정/미실행/미확인/실패/timeout/취소를 보여주고, 명시 E2E 또는 원래 실패의 후속 작업으로 이어진다. 반영 intent가 있는 작업의 기존 구현 pause/resume/stop은 Workspace와 화면에서 차단한다. 주기 feed에는 Git 조회를 추가하지 않는다. [검증 §37](workflow-mvp-validation.md)을 따른다. 미반영 intent 취소/새 승인과 미확인 자식·기한 경과 복구는 전용 후속 흐름으로 남긴다.

P6-G는 정확한 미반영 상태에서 명시 취소 후 새 승인을 제공한다. 취소 시 원래 intent를 별도 이력 파일에 보존하고 원래 journal digest·이유·시각을 저장한다. 새 intent는 optional `supersedesIntentID`로 직전 취소 승인을 참조하며, 새 journal이 저장된 뒤 현재 intent를 교체한다. 기존 nil 레코드와 SQL/schema는 유지한다. 새 반영은 원래 후보·대상·검토를 다시 대조하고 기존 기한 검사를 통과해야 한다. 취소는 aggregate/control·기한·횟수를 바꾸거나 자식을 종료하지 않는다. [검증 §38](workflow-mvp-validation.md)을 따른다. 미확인 자식 해제와 기한 경과 후 계속 진행하는 복구 UX는 아직 후속이다.

P6-I는 **원래 반영 intent가 있는 작업**의 기한 경과 복구를 별도 단일 실행 승인으로 다룬다. 기존 현재성 검사에서 구조 근거 대조를 공유하되, 기존 실행 경로의 기한/control gate는 그대로 유지한다. 새 승인에는 원래 intent/journal·workflow digest, 원래 전체/검토 기한, 작업 종류, 새 execution ID, 이유와 최대 1시간의 새 기한을 고정한다. 미반영 취소 후 새 반영, 부분 반영 파일 갱신, 미실행/종료 확인 E2E 중 하나만 승인한다. 소유 잠금 안에서 근거를 다시 대조하고 승인을 저장한 뒤 새 journal/명령으로 연결하며 GO 직전·자식 수집 중·E2E 결과 저장 전에 새 기한을 검사한다. 원래 aggregate/control·기한·시도/예약 횟수·결과를 덮어쓰지 않는다. 만료한 승인도 역사 조회에서는 보존하며 재사용은 거절한다. 화면은 원래 기한/후보/검토/대상/diff·명시 이유/확인·새 기한과 저장된 승인/실행 ID를 표시한다. [검증 §40](workflow-mvp-validation.md)의 범위만 적용하며, 반영 intent가 생기기 전의 기한 경과 복구와 전체 P6/native·actual gate·P7/P8은 남아 있다.

P6-J는 **반영 intent 없이 기한이 지난, 검토 승인된 현재 후보**에 최초 반영 전용 경계를 추가한다. 기존 `WorkflowDeliveryContinuation`을 일반화하지 않고 `WorkflowInitialDeliveryApproval`에 dispatch/candidate/target/decision·workflow digest·원래 전체/검토 기한·새 실행 ID·이유·최대1시간 기한을 고정한다. 소유 Git 잠금 안에서 승인 파일을 저장한 뒤 journal/최초 intent를 게시하고, 각 GO 직전·자식 수집 중 대조한다. `initialApproval`은 optional이며 SQL/schema와 기존 레코드를 유지한다. 일반 실행 API의 기한/control gate와 원래 aggregate/결과·횟수는 바꾸지 않는다. 새 후보 구현·검토를 승인하거나 E2E까지 일괄 승인하지 않는다. 실제 Workspace/화면은 명시 근거 조회·확인·승인·재개방·이후 별도 E2E로 이어진다. [검증 §41](workflow-mvp-validation.md)을 따른다. 미완료/미승인 작업의 새 구현 초안은 별도 후속이며 전체 P6·P7/P8 완료가 아니다.

P6-K는 반영 intent가 없는 만료 작업에서 새 구현 초안을 분리한다. optional `WorkflowRestartOrigin`은 원래 작업/계획·revision·전체/현재 검토 기한·시도/산출물/검토 결과 ID·예약 수·정규화한 workflow digest·실행 근거 digest·새 scope digest를 고정한다. 집합만 정렬하고 계획·시도 이력의 순서는 유지한다. Workspace는 제공자/검증 종료, 선택/완료/검토 결정·Git 산출물/후보, 현재 scope를 명시 조회 및 저장 직전에 대조한다. 저장소 잠금 안에서 원래 작업당 하나의 초안/생성 이벤트를 기존 트랜잭션으로 저장한다. 저장 결과 미확인/재개방 후 동일 초안을 열고 새 목표는 기존 계획 작성→검토→명시 승인으로 전달한다. 원래 aggregate/control/기한/결과·횟수와 SQL/schema는 변경하지 않는다. 만료 작업은 현재 HEAD가 달라졌을 때 역사 조회용으로 복원할 수 있지만 기존 실행/반영 메서드는 원래 base·기한/검토 gate를 유지한다. 새 초안은 산출물 입력·반영/E2E·모델 호출을 자동 승인하지 않는다. [검증 §42](workflow-mvp-validation.md)를 따른다. P7 회고/보관·지침/사람 측정과 P8 성과/export, 전체 P6/native·actual gate는 남아 있다.

P6-H는 미확인 반영 명령/E2E intent·journal의 exact digest와 자식 identity에 묶인 별도 사람 종료 확인을 보존한다. 살아 있는 자식/그룹과 기록 누락/손상·변경은 차단한다. 확인 후 실제 반영 상태를 재대조하고 기존 취소/파일 갱신 승인으로 연결한다. 원래 E2E는 미확인을 유지하며, 별도 새 실행 승인이 현재 후보·대상·검토·기한을 다시 통과해야 한다. 이전 intent/history·journal을 보존하고 새 journal 뒤 현재 intent를 교체하며 optional `supersedesIntentID`로 계보를 남긴다. 새 전용 worktree를 쓰며 기존 파일을 정리하지 않는다. 원래 aggregate/control·기한·횟수/결과와 SQL/schema는 유지한다. [검증 §39](workflow-mvp-validation.md)를 따르며 기한 경과 계속 진행·회고/보관은 후속이다.


## 8. Claude 검토와 제공자 확장

역할(`planner`, `implementer`, `reviewer`, `retrospective`)과 제공자(`codex`, `claude`)를 별도로 저장한다. 첫 매핑은 Codex 계획/구현/회고, Claude 검토다. UI와 scheduler는 제공자별 고정 lane을 사용하지 않는다.

- 계획 검토: 요구 누락, 단계 분리, 의존/공유 자원 충돌, 완료 조건, 테스트·복구 범위.
- 변경 검토: 정확한 통합 후보에서 요구 충족, 버그·회귀·보안, 검증 누락, 연결부 문제.
- 지적은 심각도·대상 위치·근거·영향·수정 제안을 가진다. 각 지적에 반영/근거 있는 이견/사용자 결정 상태를 남긴다. 검토 모델의 문장을 무조건 수정 지시로 승격하지 않는다.
- 타임아웃·인증 실패·불완전 응답·입력 생략으로 판단 불가인 경우 검토 gate는 열리지 않는다. 오류를 무지적 결과로 변환하지 않는다.
- 새 후보/계획에는 새 검토가 필요하다. 두 검토 지점은 독립된 세션/입력으로 시작하고 이전 의견은 출처가 있는 참고 자료로만 전달한다.
- 현재 Claude PTY와 합성 비교 adapter가 자동 리뷰의 실효 권한·구독 인증을 증명하지 않는다. 설치 버전의 비대화형 실행·읽기 전용 도구/OS 제한·hooks/MCP·완료/usage 수집을 따로 확인한다. API 과금으로 자동 전환하지 않는다.
- 향후 Claude 구현은 쓰기·승인/질문·취소·세션 재개·usage capability를 통과한 별도 adapter로 추가한다. 검토 성공만으로 구현 capability를 활성화하지 않는다.

### 8.1 검토 gate의 정확한 조건

계획 binding은 `{plan hash, base OID, instruction version, test configuration version, ContextManifest digest}`다. 변경 binding은 이에 `{candidate OID, target expected OID}`를 더한다. 어느 값이든 바뀌면 기존 검토/승인이 무효다. 입력은 base OID에서 만든 clean snapshot/명시적인 자료 묶음이며 사용자의 미커밋 파일을 조용히 섞지 않는다.

gate는 현재 binding의 **완결된 구조화 검토**, 모든 필수 검증 결과, 미해결 blocking 지적 0건을 함께 요구한다. 심각도 blocking/high는 차단하며 이견은 Codex가 단독으로 해소할 수 없다. 사람이 근거/영향을 확인해 기각한 이력은 남길 수 있지만 읽기 전용 실패·불완전 입력·잘못된 binding·필수 검증 실패를 면제할 수는 없다. 그 외 지적도 반영/보류/기각 이유가 있어야 한다.

검토 범위의 계획 전체·변경 파일/diff 전체·필수 지침/검증 근거를 manifest에서 열거한다. 필수 입력 누락·잘림·binary 등 미지원 자료로 판단 불가면 gate는 닫힌다. 참고 자료 생략은 표시할 수 있으나 필수 입력을 참고로 재분류해 우회하지 않는다. 수정은 최대 2회이며 **마지막 수정본도 반드시 다시 검토**한다(최초 검토+최대 2회의 재검토). 세 번째 수정 필요/검토 실패는 사람에게 올리고 성공으로 표시하지 않는다.

Claude 첫 reviewer는 앱이 선택한 문서·코드·diff를 stdin으로 전달하는 **도구 0개** 경로를 우선한다. 사용자/프로젝트 자동 지침·hooks/plugins/MCP·추가 경로 접근을 차단하고, 필요한 파일 탐색은 앱의 allowlist export가 담당한다. OS 보호는 원 저장소와 공통 Git metadata 쓰기를 차단하며 export digest/refs/config/hooks 전후 불변도 검사한다. digest 비교는 사후 탐지이지 쓰기 방지를 대체하지 않는다. 관리 설정을 포함한 배제/권한을 확인할 수 없으면 실제 gate를 열지 않는다. 문서 리뷰 1회 성공은 이 제품 경계의 증명이 아니다.

모델이 악성 주석의 지시에 영향을 받을 잔여 위험은 남는다. 검토 JSON의 스키마/식별자 검증과 고정 acceptance tests를 함께 요구하며 모델의 `accept` 문장만으로 완료하지 않는다.

## 9. 지침·기억·안전한 자동화

지침은 공통 필수 → 프로젝트 → 역할별 절차 → 작업 추가 제약으로 구성하고 충돌/출처를 표시한다. 권한 규칙은 사용 빈도나 모델의 판단으로 완화하지 않는다. 프로젝트 간 원문/경험을 자동 공유하지 않는다.

항상 필요한 짧은 지침은 매번 제공하고, 긴 역할 절차·과거 경험은 필요한 실행에만 선택한다. 전달한 실제 버전·근거·생략·크기를 기록한다. 사용자 목표/필수 제약이 한도를 넘으면 조용히 자르지 않고 작업 분할을 요청한다. 빈번한 반복 전송과 cache hit는 다른 지표다.

회고의 개선 제안은 승인 전까지 지침이 아니다. 채택 시 버전과 적용 범위를 남기고 다음 작업부터 사용한다. 첫 MVP는 기존 검색 패턴과 명시 선택을 활용하며 embedding·외부 기억 동기화를 추가하지 않는다.

## 10. 실패·복구·관측

| 조건 | 동작 |
| --- | --- |
| 선행 실패/결과 미확인 | 영향받는 후속 단계만 차단, 다른 독립 프로젝트는 계속 |
| 중복 완료 이벤트·버튼 클릭 | event/command ID로 중복 제거, 같은 외부 효과 재실행 금지 |
| 승인 만료·연결 세대 변경 | 미전송은 거절/무효화, 전송 시작분은 효과 unknown 유지. 다른 실행에 답변 전달 금지 |
| 저장 실패·디스크 부족 | 새 외부 실행 전 차단, 원본/직전 근거 유지, 저장 재시도와 실행 재시도 분리 |
| 한도·인증·네트워크 실패 | 원인을 구분, bounded backoff 또는 사람 확인; 자동 제공자/과금 전환 없음 |
| 자동 수정 2회 소진 | 근거와 차이를 확인할 일에 올리고 해당 경로 대기 |
| 앱 종료·재시작 | 소유 실행 drain/종료·저장 확인; 복원 시 상태 확인 후 사용자 재개, CLI 자동 실행 없음 |
| E2E 실패 | 반영됨·검증 실패, 중복 없는 후속 작업 후보, 자동 revert 없음 |
| 측정 누락 | coverage와 unknown 표시, 0이나 추정 성공으로 대체하지 않음 |

기본 실행 한도는 계획/검토/회고 attempt 10분, 구현 30분, 등록 테스트 10분, 작업 경과 120분이다. 프로젝트 설정은 시작 전에 고정하며 최대 작업 240분·attempt 60분 이내로만 확장한다. 단계 최초 실행 뒤 자동 재시도는 최대 2회, 두 검토 gate의 보완도 각각 최대 2회다. 호출 실패·검증 실패·외부 변경에 따른 재실행도 예산에 포함하고 재시작으로 초기화하지 않는다. 실제 기본값의 적합성은 파일럿에서 검증한다. Claude 큐도 프로젝트 순환 배정하며 대기 경과는 작업 기한에 포함하고 사람 능동 시간에는 넣지 않는다.

정상 Quit는 신규 접수를 멈추고 미응답 승인을 무효화한 뒤 소유 프로세스를 drain한다. 전송을 시작한 승인/입력의 효과가 미확인이면 `unknown`을 유지하며 모두 `만료됨`으로 바꾸지 않는다. crash 복원은 PID/시작 시각/boot/PGID 관측과 사용자 종료 확인을 거치고 외부 세션 자동 채택·불명 프로세스 kill을 하지 않는다.

관측은 workspace/workflow/step/attempt/command/review/artifact ID로 연결한다. 모델 입력·도구 출력은 신뢰할 수 없는 자료이며 승인/제어 명령으로 실행하지 않는다. 성과 telemetry에는 원문·명령 전문·비밀값·개인 경로를 담지 않는다.

## 11. 완료 판정

구현 완료와 개인 실사용 검증, 효율 개선 입증을 구분한다. 합성 검증 → 실제 CLI의 좁은 smoke → 두 프로젝트 파일럿 → 비교 실험 순서로 근거를 쌓는다. 제품 구현은 [단계별 gate](workflow-mvp-implementation-plan.md), 지표/홍보 근거는 [측정 계약](workflow-mvp-evaluation.md)을 따른다.

문서 작성 당시의 기존 승인 지연·동시 시험 문제는 [현재 맥락](context/MASTER_PLAN.md)에 남아 있다. 새 workflow의 정상 종료/승인/부하 검증을 과거 테스트 통과로 대체하지 않는다.
