# Workflow MVP Claude 검토와 반영

> 2026-12-06 · Cross Review Bridge + 설치 Claude Code 2.1.332 · 단일 개발 agent, 현재 checkout 유지.

## 실제 요청과 완료

[cross-review 스킬](/Users/hyun/.codex/skills/cross-review/SKILL.md)을 사용했다. 최초 요청 `68095318-5145-481e-8dd1-6e3f2ce7837d`는 Bridge에서 `claimed → completed`이며 Claude 결과는 exit 0 / `result.success` / `is_error=false` / 1 turn / 154.551초다. 실효 모델 보고는 `claude-opus-5-5`, 최초 판정은 **revise**다. 제출만을 완료로 기록하지 않았다.

전송은 workflow 설계·계획·측정 문서 3개 전문(44,533 characters)과 명시 검토 지침뿐이다. 별도 임시 cwd에서 Bridge 자동 지침 0개·Git context 없음·첨부 문서 자동 탐색 없음·절단 없음으로 확인했다. 개인 원문/DB·credential·기존 진단 로그/맥락 전문은 전송하지 않았다. 도구 0개·safe mode·MCP 없음·사용자 설정/자동 지침/훅/추가 세션 저장을 끈 `claude --print`를 기존 claude.ai 구독으로 실행했다. 샌드박스 안 auth false는 밖의 상태 조회에서 기존 구독 로그인으로 확인했고 로그인/계정 설정은 변경하지 않았다.

이 실행은 승인된 **문서 리뷰**다. 제품 reviewer의 OS 쓰기 방어·악성 fixture·취소/인증 실패·usage 완전성 smoke를 통과한 것은 아니다. 최초 보고 사용량은 입력 36,804(2 + cache creation 36,802), 출력 16,030이며 thinking 6,498은 출력의 세부 값으로 다시 더하지 않는다. CLI `costBasis=list` 값은 실제 구독 청구액으로 쓰지 않는다.

## 지적별 로컬 대조와 처리

| 지적 | 판단/반영 | 코드 근거 또는 남은 확인 |
| --- | --- | --- |
| M1 복구·미확인 슬롯 | 복구 4값·receipt 보존·슬롯 반환 조건·사용자 행동을 설계 §6.1에 반영. `notFound`만으로 재전송 허용은 채택하지 않음 | `InProcessRuntimeHost.beginWorkspaceRun`는 journal accept 후 perform, perform은 prepare 후 dispatch 기록 뒤 GO. `RuntimeJournal.accept`는 transaction에 run/receipt 저장. `inspectOperation`은 payload hash·epoch/revision 검사. 기록 전 spawn은 현재 코드에서 확인되지 않음 |
| M2 Git 반영/중단 | 등록 clean checkout만 지원, CAS ref → 두 tree 갱신 → 재검사와 중단 판정표를 §7.2/P6에 명시 | 기존 `ParallelWorktrees.safeOptions`의 hooks/filter 방어를 참고. 새 반영 알고리즘은 구현/검증 전이며 다른 worktree/bare는 거절 |
| M3 검토 gate | 현재 binding·완결 schema·필수 coverage·blocking 해결·최종 수정본 재검토·사람 이견 처리 추가 | 기존 비교 parser는 완결/실패를 구분하지만 workflow gate는 없음. P3 계약/P4·P6 회귀로 추가 예정 |
| M4 artifact 계보 | parent commit 정본/ref 보존/고정 합성 metadata/sink/후손 stale/재시도 시작점 추가 | 기존 두 lane patch 통합을 임의 DAG로 재사용하지 않음. gc/diamond/재합성/후손 중단은 P3 검증 예정 |
| M5 read-only | base snapshot·도구 0개 export·설정 차단·OS 원본/Git 보호·전후 검사를 명시 | `ReviewSandbox.wrap`은 allow-default에서 지정 source/Git 쓰기만 거절하므로 전역 읽기 격리 증거가 아님. 문서 리뷰를 제품 gate 증명으로 쓰지 않음 |
| M6 단계 의존 역전 | Request/evidence를 P1, ValidationRunner/Review schema를 P3, 최소 업무 router를 P4로 당김 | 실제 provider 파서와 normalized fixture 구분, P8 smoke 재대조 추가 |
| M7 비교 A/산식 | 수동 계측 경로·allowlist import/호출 ledger·A commit 제출·block K1·미확인 K2·기한 명시 | 기존 문서에 수동 import가 있어 ‘구조적으로 영구 불가능’은 과도함. 구현된 완전 계측 경로는 없으므로 준비 전 K3는 B 기술 지표만 허용 |
| M8 crash/Quit | identity/생존 확인·자동 채택 금지·pending 무효화와 전송 효과 unknown 구분 | `InProcessRuntimeHost` 복원과 `RuntimeJournal.recoverApprovals`는 unknown을 보존. 모든 대기/전송 승인을 만료로 치환하는 제안은 미채택 |

추가로 prompt injection 잔여 위험·수치 retry/시간 기본값·공정한 Claude 큐·합성 7일 무노출 한계를 명시했다. 계획의 개인 절대 경로와 미정의 타 제품명은 제거했다. 시간 견적 미고정·기존 build/CI 불변·통계 유의성 미주장 원칙은 유지한다.

## 미확정 질문의 처리

- journal은 모델 효과 전에 receipt/dispatch를 저장하고 자동 삭제 대신 용량에서 차단한다. 새 workflow 복구는 이 불변식과 저장소 정체성/제출 중 여부를 함께 검증한다.
- 첫 반영 대상은 등록 checkout의 현재 브랜치로 한정한다. 다른 linked worktree와 미checkout ref 지원은 범위에 추가하지 않는다.
- 한 provider usage가 없으면 전체 절감 주장은 차단하고 확인된 provider 범위만 명시한다.
- Claude 대기는 작업 기한에 포함하고 능동 사람 시간에 넣지 않는다. 큐는 프로젝트 순환 배정이다.
- 고정 acceptance/E2E는 배정 전 준비하며 준비 시간은 setup, 작업 중 실제 사용자 검증은 trial에 귀속한다.

## 재검토와 최종 완료

| 회차 | Bridge ID / 판정 | 실제 실행 |
| --- | --- | --- |
| 최초 | `68095318-5145-481e-8dd1-6e3f2ce7837d` / revise | 154.551초, 입력 보고 36,804 / 출력 16,030 |
| 보완 재검토 | `55ffa38e-e34c-456d-a24c-2d65393e5bc9` / accept (P1 F1/F4 조건) | 66.191초, 입력 보고 44,265 / 출력 6,919 |
| 조건 반영 후 집중 확인 | `b6ad7f1d-900f-4781-a087-89d2e8d2ce90` / **accept** | 30.947초, 입력 보고 45,442 / 출력 3,450 |

세 회 모두 exit 0, `result.success`, `is_error=false`, 1 turn이며 Bridge `completed`를 다시 조회했다. 같은 `claude-opus-5-5` 실효 모델 보고다. 합계 입력 보고 126,511 / 출력 26,399는 **이 문서 리뷰 3회**의 CLI 관측값이며 제품의 전체 사용량/효율 측정 자료가 아니다. 각 회차도 문서 3개만 전송했으며 source code·진단/맥락 전문을 추가 첨부하지 않았다.

재검토 F1~F8은 설계/계획에 반영했다. 접수·미dispatch는 완전한 dispatch 이력과 준비 자식 종료 증거가 있어야 종결하며 복원 후 unknown에서 역추정하지 않는다. 요청 unknown/event를 schema 1에 포함하고, 반영 후 파일 갱신 재개는 정확한 원상태와 새 사용자 승인에 한정한다. E2E는 전용 worktree로 격리하고 sparse/filter 등 미지원 설정을 거절한다. 기존 250ms 미해결은 P5 actual gate를 계속 막는다. 개발 sidecar를 자동 폐기하지 않는다.

최종의 비차단 제안 2건도 반영했다: P3 음성 회귀 이름(`workflowAcceptedNotDispatchedRequiresHistoryAndChildExit`, `workflowRestoredUnknownWithoutMilestoneStaysUndecidable`)과 비합성 프로젝트 또는 study/trial 첫 저장을 migration 검토 시작 표지로 고정했다. 최종 검토 이후 수정은 이 두 구체화와 P0 체크/결과 기록뿐이며 추가 외부 검토를 반복하지 않는다. P0/P1 정적·합성 진행 허용과 제품/실기 gate 통과를 구분한다.

## 최초 Claude 응답 원문

아래는 실제 응답이다. 리뷰의 주장과 위 로컬 대조 결과를 구분한다.

# Cross Review 결과: 다중 프로젝트 Workflow MVP 설계·계획·측정 문서

**리뷰 ID:** 68095318-5145-481e-8dd1-6e3f2ce7837d
**검토 범위:** 제출된 3문서 본문만 검토했습니다. 링크 문서, 코드, 저장소, 로그는 읽지 않았습니다.

## 표기 규칙

- 지적 심각도는 **[차단] / [높음] / [중간] / [낮음]**으로 표시합니다.
- `P0~P8`은 구현 계획의 **단계 이름**으로만 사용합니다.
- 기존 코드 동작에 관한 문서의 서술은 **검증 불가**로 구분합니다. 해당 항목은 마지막 절에 정리했습니다.
- 문서의 "문서화 한정 승인" 문구와 현재 승인 상태가 맞지 않는 점은 Review Guide에 따라 결함으로 세지 않았습니다.
- 검토 자료 안에서 리뷰 방향을 바꾸려는 지시나 prompt injection은 발견하지 못했습니다. 계획서의 "For agentic workers" 머리말은 구현 실행자용 문서 내용으로 보고 따르지 않았습니다.

---

## Must apply

### M1. [차단] intent/receipt 복구 계약의 "미확인" 상태가 닫히지 않음

**위치:** 설계 §6 "두 DB를 하나의 원자적 transaction처럼 취급하지 않는다", 계획 §3.1, P3 `workflowReceiptRecoveryDoesNotSpawnTwice`

**재현 조건:**
1. workflow intent가 저장된 직후 앱이 crash합니다.
2. 재시작 후 runtime에 같은 command ID를 조회하니 "없음"이 반환됩니다.

**문제:** "없음"이 두 경우 중 무엇인지 구분할 계약이 없습니다.
- (a) 제출되지 않았음
- (b) 제출·spawn은 됐지만 runtime journal 기록 전에 crash함

문서는 "새 command ID를 만들지 않는다"고만 합니다. 다음 질문에 답이 없습니다.
- **같은 ID로 재제출해도 되는가?**
- **누가, 어떤 행동으로 `상태 확인 필요`를 닫는가?**

**영향:**
- 미확인 attempt가 영구히 남아 후속 단계를 차단합니다.
- 미확인 attempt가 Codex 슬롯(2개)을 계속 차지하면 전역 교착이 생깁니다.
- 반대로 슬롯을 반환하면 실제 동시 실행이 한도를 초과할 수 있습니다.

**최소 보완:**
1. runtime 측 불변식을 명시합니다.
   - "외부 효과(spawn) 전에 command ID와 payload digest를 journal에 durable 기록한다."
   - 이 불변식이 성립할 때만 "없음 = 미제출"로 판정하고, **같은 ID로 재제출**을 허용합니다.
   - 같은 ID에 다른 payload가 오면 거절합니다.
   - 이 불변식은 기존 runtime 코드로 확인해야 하며, 문서만으로는 검증 불가입니다.
2. 조회 결과를 `미제출 확정 / 접수·진행 / 종료 관측 / 판정 불가` 4값으로 정의합니다.
3. journal 보존 기간과 정리 후 조회 의미를 정의합니다.
4. `상태 확인 필요`의 사람 행동을 정의합니다.
   - 행동 종류: `프로세스 관측 후 결과 채택`, `실패로 확정`, `작업 포기`
   - 각 행동이 retry budget, 슬롯, artifact에 주는 효과
5. 슬롯 회계 규칙을 정합니다. "소유 프로세스 생존이 확인되면 슬롯 점유, 판정 불가면 점유하되 사용자에게 해제 행동을 노출"하는 방식을 권합니다.

**검증:** P3 crash 주입 시험을 다음 4개 지점에서 실행하고 위 4값과 spawn 횟수를 단언합니다.
- intent 저장 후
- runtime 기록 전
- spawn 후 journal 전
- receipt 후 workflow 반영 전

---

### M2. [차단] fast-forward 반영의 실행 방식과 복구 관측표가 없음

**위치:** 설계 §7 마지막 항목, 계획 P6 "fast-forward-only", `workflowMergeRecoveryObservesBeforeRetry`

**재현 조건과 영향:**
- **대상 브랜치가 사용자의 메인 worktree에 checkout된 경우:** ref 갱신과 index/working tree 갱신이 두 단계로 나뉩니다. 그 사이에 crash가 나면 "ref = candidate, 파일 = expected"인 상태가 됩니다. 사용자에게는 변경 전체가 staged revert처럼 보입니다.
- **대상 브랜치가 다른 linked worktree에 checkout된 경우:** `update-ref`만 하면 그 worktree가 어긋납니다.
- **`git merge --ff-only`를 사용하는 경우:** 사용자 hook(post-merge 등)이 실행됩니다. 이는 "등록된 명령만 실행" 원칙과 충돌합니다.

**최소 보완:**
1. 반영 방식을 고정합니다.
   - 대상 브랜치가 어느 worktree에도 checkout되지 않음: CAS `update-ref <ref> <candidate> <expected>`
   - 대상 브랜치가 checkout됨: clean 확인 후 hook을 비활성화한 ff 갱신
   - 대상 브랜치가 다른 linked worktree에 있음: MVP에서는 거절
2. 재시작 관측표를 명시합니다.

| ref 상태 | worktree 상태 | 판정 |
| --- | --- | --- |
| = expected | — | 미반영 (merge intent 취소 가능) |
| = candidate | clean, 일치 | 반영됨 |
| = candidate | 불일치 | `상태 확인 필요`. 자동 checkout/reset 금지 |
| 기타 | — | 외부 변경. 새 후보 필요 |

3. target 이동 시 "새 후보/검토"가 다음 항목을 각각 새로 소비하는지 명시합니다.
   - 자동 보완 2회 한도
   - Claude 슬롯
   - 기한
4. 반영 시 hook 실행 정책을 문서화합니다.

**검증:** 합성 Git 저장소에서 다음을 확인합니다.
- 세 checkout 형태 × crash 지점 3개
- hook 파일을 심어 미실행 확인
- 외부 commit 끼어들기

---

### M3. [차단] 검토 gate의 통과 조건과 무효화 키가 불완전함

**위치:** 설계 §4-3, §4-7, §8, 계획 P4/P6

**문제와 영향:**

1. **gate 통과 조건이 정의되지 않았습니다.** "지적 없음"인지, 심각도 임계값 이하인지, 모든 지적이 처리 완료면 되는지 알 수 없습니다.
2. **수정 후 재검토가 보장되지 않습니다.** 자동 보완을 2회 하고 나면 마지막 수정본이 검토되지 않은 채 gate가 열릴 수 있습니다.
3. **Codex의 이견만으로 gate가 열릴 수 있습니다.** Codex가 지적에 "근거 있는 이견"을 달기만 해도 통과된다면 Claude 검토는 사실상 권고에 그칩니다.
4. **입력 생략 시 gate 상태가 불명확합니다.** 설계 §8은 "입력 생략으로 판단 불가면 gate 닫힘"이라고 합니다. 반면 §5.3은 "일부 자료 생략은 항상 표시"라고만 합니다. 큰 diff에서 부분 coverage일 때 gate가 열리는지 알 수 없습니다.
5. **계획 검토의 무효화 키가 부족합니다.** 계획 검토는 "코드 기준"에 묶인다고만 되어 있습니다. 다음 값 중 무엇이 바뀌면 무효화되는지 규정이 없습니다.
   - base commit
   - 지침 version
   - 테스트 명령 설정 version
   - ContextManifest digest

**최소 보완:**
- **gate 통과 조건:** "현재 digest에 대한 **완결 검토**가 존재하고, 미해결 blocking 지적이 0건"
- **blocking 지적의 이견:** 이견이 있으면 사람 결정이 필수입니다.
- **수정 후 검토:** 자동 보완으로 만든 새 버전은 반드시 다시 검토합니다. 3번째 수정이 필요하면 사람에게 올립니다.
- **coverage 하한:** 예를 들어 "변경 파일 100% 포함, 생략 시 gate 닫힘"으로 정합니다.
- **검토 binding 키:**
  - 계획 검토: `{plan hash, base OID, instruction/test config version, manifest digest}`
  - 변경 검토: `{candidate OID, target expected OID, manifest digest}`

**검증:** P4/P6에 다음 시험을 추가합니다.
- `workflowGateRequiresReviewOfFinalCorrection`
- `workflowDissentOnBlockingFindingRequiresHuman`
- `workflowPartialCoverageKeepsGateClosed`
- `workflowInstructionVersionChangeInvalidatesPlanReview`

---

### M4. [차단] artifact ancestry의 표현·합성·보존·전파 규칙이 없음

**위치:** 설계 §7 첫 두 항목, 데이터 모델 표의 `Artifact`, 계획 P3/P6

**문제와 영향:**

1. **artifact의 실체가 모호합니다.** artifact가 "commit/tree/patch digest"로 되어 있어 commit인지 patch인지 정해지지 않았습니다. patch로 합성하면 diamond 구조의 공통 조상 판별이 불가능합니다. 이는 문서 스스로 막으려는 중복 적용 문제입니다.
2. **입력 commit 합성이 결정적이지 않습니다.** 합성 결과가 Git 버전, 사용자 config(rename 설정 등), attributes/filter에 따라 달라질 수 있습니다. 그러면 digest 재현성이 깨집니다.
3. **artifact commit이 gc로 사라질 수 있습니다.** ref로 보호하지 않은 artifact commit은 사용자 저장소의 gc에 의해 삭제됩니다. 이후 검토 근거와 복구를 잃습니다.
4. **선행 단계 재시도 시 후손의 상태가 정의되지 않았습니다.** 선행 단계가 재시도되어 새 artifact가 생기면, 기존 artifact 위에서 이미 실행 중이거나 완료된 후손이 어떻게 되는지 규칙이 없습니다.
5. **수정 시도의 시작점이 없습니다.** 새 attempt가 직전 attempt의 artifact에서 시작하는지, 원래 입력 commit에서 시작하는지 정해지지 않았습니다.
6. **최종 candidate의 정의가 없습니다.** 모든 artifact를 합칠지, sink artifact만 합칠지 규정이 없습니다.

**최소 보완:**
- **artifact 정의:** artifact는 **parent chain을 가진 commit**입니다. `refs/ploc/workflow/<workflow>/<artifact>` 같은 숨은 namespace ref로 보존합니다.
- **namespace 정리 정책:** 숨은 ref의 push/mirror 노출 가능성과 정리 시점을 명시합니다.
- **결정적 합성:** 고정한 `-c` 옵션으로 합성하고, 사용자 hook/filter는 비활성화하거나 감지해 거절합니다. 결과의 merge-base OID를 기록합니다.
- **재시도 전파 규칙:** 새 artifact가 생기면 이를 소비한 후손을 `stale`로 표시합니다. 실행 중인 후손은 사용자 선택 대상으로 올립니다.
- **최종 candidate:** "sink artifact들의 결정적 merge"로 정의합니다.

**검증:** P3에 다음 시험을 추가합니다.
- diamond에서 공통 조상 변경이 정확히 1회만 반영되는지 tree digest로 확인
- 동일 입력의 재합성 시 같은 OID가 나오는지 확인
- gc 후 artifact가 존재하는지 확인
- 선행 재시도 시 후손이 stale로 전환되는지 확인

---

### M5. [높음] read-only가 실효적으로 보장되지 않음

**위치:** 설계 §7 worktree 항목, §8 "읽기 전용 도구/OS 제한·hooks/MCP", 계획 P0/P3

**문제:**
- **도구 허용 목록만으로는 쓰기를 막을 수 없습니다.** shell 계열 도구가 하나라도 허용되면 Git 명령이나 파일 쓰기가 가능합니다.
- **worktree는 공통 `.git`을 공유합니다.** 검토자가 config, hooks, refs를 바꾸면 사용자 저장소 전체가 영향을 받습니다.
- **사용자 전역 설정이 로드될 수 있습니다.** Claude 전역 설정·hook·MCP가 함께 로드되면 원하지 않은 전송이나 부작용이 생깁니다.
- **계획 단계도 오염될 수 있습니다.** Codex "read-only 계획"을 사용자의 메인 checkout에서 실행하면 미커밋 파일이 계획 근거에 섞입니다. 그러면 계획이 base OID와 어긋납니다.

**최소 보완:**
1. 검토 입력은 **`.git` 없는 tree export 스냅샷과 diff 파일**로 제공합니다. 실행 전후 스냅샷 digest가 다르면 검토를 무효화합니다.
2. 공통 `.git`의 다음 항목도 검토 전후로 비교합니다.
   - refs
   - config
   - hooks 디렉터리
3. 설치 버전에서 사용자 전역 설정, hook, MCP를 배제하는 수단이 확인되지 않으면 실제 gate를 차단합니다. 이는 P0 gate에 명시합니다.
4. 계획 생성은 base OID의 clean worktree나 스냅샷에서만 수행합니다.

**검증:** 합성 저장소에서 검토자 fixture가 다음을 시도하게 하고, 모두 검토 무효와 사용자 저장소 불변으로 판정되는지 확인합니다.
- 파일 쓰기
- `.git/config` 수정
- hook 추가

---

### M6. [높음] P0~P8 순서에 의존 역전이 있음

**위치:** 계획 §4의 각 단계

| 필요 시점 | 실제 배치 | 문제 |
| --- | --- | --- |
| P2/P3 단계 완료 판정에 "사전 정의 검증 결과" 필요 (설계 §7) | `WorkflowValidationRunner`가 P6에 있음 | P3 Gate가 검증 없이 단계를 완료시킴 |
| P3 `WorkflowClaudeReviewer`가 "완결 schema"를 파싱해야 함 | 검토 schema(`WorkflowReview.swift`)가 P4에 있음 | P3 구현이 아직 없는 계약에 의존 |
| P4 "판단 요청으로 이동", "의견 불일치" | `WorkflowRequestRouter`가 P5에 있음 | P4 Gate의 사람 개입 경로가 비어 있음 |
| P4 Gate "Claude 검토 확인 후 synthetic 실행" | 실제 Claude 실행이 P0 별도 허용에 묶임 | 합성 reviewer의 출력 형식이 실제 CLI와 어긋날 위험 |

**최소 보완:**
1. ValidationRunner의 고정 명령 실행 부분을 P3로 이동합니다. P6에는 candidate/E2E 확장만 남깁니다.
2. Review 결과 schema와 normalized `ReviewResult`를 P3로 이동합니다.
3. 최소 Request 모델과 라우터를 P4 앞으로 당기거나, P4에 "요청 생성까지만, 응답은 P5"라는 경계를 명시합니다.
4. 합성 reviewer 계약을 정합니다.
   - 내부 normalized 계약에 대해서만 합성 fixture를 만듭니다.
   - CLI 출력 파서는 "P0 실제 검증 전 미검증"으로 표시합니다.
   - 실제 smoke 시점에 파서를 재검증하는 항목을 P8 smoke 체크리스트에 넣습니다.

**검증:** 각 단계 Gate를 "앞 단계 산출물만으로 실행 가능한 시험"으로 다시 서술합니다. P3 Gate에는 "검증 결과 없는 단계는 완료되지 않음"을 포함합니다.

---

### M7. [높음] 현재 K1/K2/K3 비교 계약으로는 K3 산출이 사실상 불가능하고, K1 정의가 충돌함

**위치:** 평가 §2, §4, §6.1, §7 마지막 문단

**문제와 영향:**

1. **A 조건의 usage를 수집할 경로가 없습니다.**
   - A(수동 관리)는 앱 밖에서 Codex/Claude를 직접 실행합니다.
   - §7은 "앱이 보지 못한 외부 사용량은 unknown"이라고 합니다.
   - §5.3은 "모든 실행 usage 확인 시에만 개선율 산출"이라고 합니다.
   - 따라서 **K3 개선율은 구조적으로 영구히 "계산 불가"**입니다.
2. **A 조건의 산출물 제출 절차가 없습니다.** A의 artifact digest와 accepted 판정을 위한 제출 절차가 없어 K2 비교도 불완전합니다.
3. **K1의 단위가 서로 충돌합니다.**
   - K1은 trial별 h_i의 합으로 정의됩니다.
   - §4는 두 프로젝트 동시 작업에서 "block 합계를 주 분석"이라고 합니다.
   - 주 지표의 단위가 일치하지 않습니다.
4. **120분 기한의 적용 단위가 모호합니다.** 동시 block에서 기한이 trial마다 적용되는지 block 전체에 적용되는지 알 수 없습니다.
5. **K2의 미확인 처리 방식이 모호합니다.** "판정 미확인"이 분모에 남아 실패처럼 계산되는지 표시 방식이 모호합니다.

**최소 보완:**
- **A 조건 수동 harness:** 오케스트레이션 없이 같은 adapter와 usage 수집기, 타이머만 제공하는 **"수동 모드 harness"**를 정의합니다. 대안으로 provider 세션 로그 import의 파싱 계약을 정합니다. 둘 다 불가하면 K3를 B 조건 단독 기술 지표로 강등한다고 명시합니다.
- **A 산출물 제출 절차:** A도 동일한 base에서 commit을 제출하고 artifact digest를 기록하도록 합니다.
- **K1 이중 정의:**
  - 주 지표: `K1_block = Σ block 사람 시간 / Σ block accepted`
  - 보조 지표: trial 값
- **기한 단위:** block 단위인지 trial 단위인지 사전 manifest에 고정합니다.
- **K2 표시:** `Q`(미확인을 실패로 계산)와 `미확인 n`을 병기합니다.

**검증:** P8 합성 fixture에 다음을 포함해 손계산과 대조합니다.
- A 조건 usage 일부 누락
- block 동시 타이머
- 미확인 평가

---

### M8. [중간] 앱 재시작·Quit 시 고아 프로세스와 대기 승인 처리 계약이 없음

**위치:** 설계 §10 "앱 종료·재시작", 계획 P5/P6 Quit drain

**재현 조건:** 정상 Quit가 아니라 crash가 나면 Codex app-server나 Claude 자식 프로세스가 살아남을 수 있습니다. 이는 PGID 처리 방식에 따라 다르며 문서만으로는 확인 불가입니다.

**문제:** 재시작 시 다음 사항이 정의되지 않았습니다.
- 기존 PID/PGID 생존을 관측하고 종료할지, 채택할지
- Quit drain 중 미응답 provider 승인을 어떤 상태로 남길지(`만료됨` / `결과 미확인`)

**최소 보완:**
1. 재시작 시 "생존 소유 프로세스 탐지 → 사용자에게 종료 확인 요청, 자동 채택 금지"를 명시합니다.
2. Quit drain 시 대기 승인을 `만료됨`으로 확정하는 규칙을 둡니다.

**검증:** P3 recovery 시험에서 SIGKILL로 부모를 종료한 뒤 재시작해 확인합니다.

---

## Worth considering

- **[중간] 검토 대상 코드에 의한 검토 결과 조작 가능성:** 검토 대상 코드나 주석의 지시가 Claude의 판정을 "지적 없음"으로 유도할 수 있습니다. 설계는 모델 입력을 신뢰할 수 없는 자료로 취급하지만, 검토 출력 자체가 gate입니다. 완화책은 다음과 같습니다.
  - gate에 결정적 테스트를 필수로 결합합니다.
  - 검토 결과 schema 위반 시 gate를 닫습니다.
  - 이 잔여 위험을 한계로 명시합니다.
- **[중간] 재시도 한도 기본값 부재:** 단계별 재시도와 시간 한도의 기본값과 최대값이 없습니다. "검증 실패 시 구현자 자동 재시도" 허용 여부도 불명확합니다. `WorkflowPolicy` 기본값을 문서에 수치로 고정하기를 권합니다.
- **[낮음] 개인 절대 경로 포함:** 계획서에 개인 절대 경로(`/Users/hyun/...`)가 들어 있습니다. 측정 문서의 "개인 경로 제외" 원칙과 맞지 않고, Git 게시 시 노출됩니다. 저장소 루트를 상대 표현으로 바꾸기를 권합니다.
- **[낮음] 미정의 제품명:** 평가 §6.1의 "Orca 제품 전체"는 다른 곳에서 정의되지 않은 이름입니다. Ploc과 혼동될 수 있습니다.
- **[낮음] 합성 저장소의 7일 관찰창:** 공유 가능한 합성 저장소에서는 실제 회귀나 재오픈이 거의 발생하지 않습니다. 파일럿에서는 품질 보호 지표가 무의미할 수 있다고 명시하기를 권합니다.
- **[낮음] K1 산출 불가 표시:** 파일럿 4쌍에서는 accepted가 0~1건이 되어 K1이 자주 "계산 불가"가 될 수 있습니다. 화면에 "trial당 분"을 기본으로 함께 노출하는 방식이 이미 있으니 이를 강조하기를 권합니다.
- **[낮음] 문서 상태 머리말 갱신:** P0 착수 시 3문서 상태 머리말을 현재 승인 범위(정적/합성 진행, 실제 smoke는 별도)로 갱신해 후속 작업자가 헷갈리지 않게 하기를 권합니다.

## Can ignore

- "문서화만 승인됨" 서술과 현재 승인의 불일치: Review Guide에 따라 과거 상태로 간주합니다.
- 시간 견적 미고정, Package/CI 무변경 원칙: MVP 범위에서 합리적입니다.
- 지표의 통계적 유의성 미주장: 이미 적절히 제한되어 있습니다.

## Open questions

1. runtime journal은 spawn 전에 command ID를 durable 기록합니까? 보존 기간은 얼마입니까? M1의 4값 판정 가능 여부가 이 답에 달려 있습니다.
2. 파일럿에서 대상 브랜치는 통상 메인 worktree에 checkout된 상태입니까? M2의 반영 방식 선택이 이 답에 달려 있습니다.
3. 구독 CLI 경로에서 Claude usage가 보고되지 않으면 K3는 Codex 단독으로 보고합니까?
4. Claude 슬롯이 1개인데 두 프로젝트의 검토가 겹치면 대기 시간이 기한과 K1에 귀속됩니까? 공정성 규칙(순환 배정)이 Claude 큐에도 적용됩니까?
5. 파일럿 저장소 두 개의 E2E와 고정 acceptance test는 누가 언제 준비합니까? 이 준비 시간은 setup 구간입니까?

## 검증 불가 항목 (기존 코드 서술)

계획 §2 표의 다음 서술은 코드 열람 없이 확인할 수 없습니다. P0 기록에서 실제 대조로 확정해야 합니다.
- 각 파일의 책임과 한계
- 기존 로컬 workspace의 "Codex 새 implementation만 허용" 정책
- 동일 command ID 처리
- PGID 검증
- SwiftTerm 1.20.0
- `swift test --filter parallelWorktree`의 대상 시험 존재 여부

---

## 판정: **revise**

방향은 타당하고 경계 설정도 꼼꼼합니다. 다만 다음 문제가 남아 있습니다.
- **M1~M4(차단):** 복구, 반영, 검토 gate, ancestry 계약에 미정의 상태가 있어 P1·P3·P6 시험을 단언 가능한 형태로 쓸 수 없습니다.
- **M6:** 단계 순서에 의존 역전이 있습니다.
- **M7:** K3가 구조적으로 산출 불가합니다.

M1~M7을 반영하면 P0~P1의 정적/합성 진행은 가능하다고 봅니다.

## 보완 재검토 원문

# 교차 재검토 결과: Workflow MVP 3문서 (M1~M8 보완 확인)

검토 범위는 제공된 3문서뿐입니다. 링크된 `workflow-mvp-claude-review.md`, `MASTER_PLAN.md`, 소스 코드는 보지 않았습니다. 문서에 적힌 "승인됨"이라는 상태 문구는 검토 근거로 쓰지 않았습니다. 구현 계획 상단의 `For agentic workers` 지시는 구현 에이전트용 운영 지침으로 보이며, 이 검토의 방향을 바꾸려는 시도는 아니라고 판단했습니다. 그 밖에 리뷰를 다른 방향으로 유도하는 문구는 발견하지 못했습니다.

## 이전 차단 지적의 보완 확인

| 항목 | 확인 결과 |
| --- | --- |
| runtime 순서 (accept → 준비 자식 → dispatch 기록 → GO) | §6.1에 명시됐고, P3에 crash 지점별 시험이 추가됨. **대부분 보완.** 아래 F1의 공백 하나가 남음 |
| 승인 만료 시 unknown 보존 | §10 Quit 절, P3 체크 항목에 반영됨. §10 표와 측정 이벤트에는 아직 반영되지 않음(F4) |
| M2 반영 절차 (등록 clean checkout, CAS → 두 tree → 재검사, P6 시험 전 비활성) | §7.2와 P6에 일관되게 반영됨. **계약으로는 보완.** 재개 경로와 E2E 위치는 F2, F3 |
| M7 수동 계측 (P8 경로, 미계측이면 K3 숨김) | 평가 §6.1.1과 P8의 `WorkflowManualMeasurement.swift`, 체크 항목에 반영됨. **보완** |
| 기존 승인 지연 250ms 미해결, 제품 live gate 유지 | 계획 §1, P0 Gate, P3 Gate에 유지됨. 단계별 gate에 묶이지 않은 점은 F5 |

## 남은 결함 (심각도순)

**P1. F1: "receipt는 있으나 dispatch 기록이 없는" 상태의 판정이 없음** (§6.1 표)
- **문제:** runtime이 accept 뒤 준비 자식을 만들고, dispatch 기록 전에 crash한 경우입니다. 이때 GO가 전송되지 않았으므로 provider 실행이 일어나지 않았다는 근거가 runtime 안에 있습니다. 그런데 표에서는 이 상태가 "나머지 → 판정 불가"로 떨어집니다.
- **영향:** 같은 command ID로 다시 제출하면 원래 receipt만 돌아오므로 재제출로 풀 수 없습니다. 결국 슬롯과 후손 단계가 영구히 막히거나 사람 개입만 남습니다. P3 시험 목록에는 "준비 자식 후 GO 전 crash"가 있지만, 그 시험이 기대해야 할 판정이 정의되지 않았습니다.
- **수정 제안:**
  - 별도 판정 행 `접수·미dispatch`를 추가합니다.
  - 준비 자식이 종료됐음을 관측하면 runtime run을 종결 상태로 기록합니다.
  - 그 뒤 슬롯을 반환하고, 사용자 재개 시 새 command ID를 허용합니다.
  - P1에서 복구 판정 값 계약을 고정하므로, **P1 schema 1에 이 enum을 포함해야 합니다.** 이것이 P1 착수 조건입니다.

**P2. F2: CAS 성공 후, 두 tree 갱신 전 crash의 후속 경로 부재** (§7.2 표 3행)
- **문제:** 가장 흔한 중단 지점입니다. HEAD는 candidate를 가리키지만 index와 worktree는 expected 상태로 남습니다. 이때 `git status`에는 candidate를 되돌리는 변경이 staged로 보이므로, 사용자가 그대로 commit하면 반영을 조용히 revert하게 됩니다.
- **수정 제안:**
  - 자동 쓰기 금지 원칙은 유지합니다.
  - index와 worktree가 기록한 원상태와 **정확히 일치할 때만** 열리는 사용자 승인형 `파일 갱신 완료` 행동을 정의합니다(같은 `read-tree -m -u` 재실행).
  - 확인할 일 화면에 "지금 commit하지 마세요" 경고를 표시합니다.
  - P6 시험에 이 경로를 추가합니다.

**P2. F3: 합친 커밋의 E2E 실행 위치 미정** (§4 8단계, P6)
- **문제:** 사용자의 등록 checkout에서 E2E를 돌리면 빌드 산출물과 테스트 부작용이 checkout을 dirty하게 만듭니다. 그러면 다음 반영이 거절되고, 사용자 파일과도 섞입니다.
- **수정 제안:** candidate OID로 만든 전용 worktree(또는 snapshot)에서 실행한다고 명시하고, 실행 전후 등록 checkout이 불변인지 검사하는 항목을 P6에 넣습니다.

**P2. F4: unknown 보존이 일부 표와 이벤트에 아직 반영되지 않음**
- **문제:**
  - 설계 §10 표의 "승인 만료·연결 세대 변경 → 거절 또는 무효화"에는 이미 전송한 응답의 `결과 미확인` 처리가 빠져 있습니다.
  - 평가 §7의 이벤트는 `request.resolved / expired`뿐이라 unknown 상태를 기록할 수 없습니다.
- **수정 제안:** 표에 "전송 시작분은 unknown 유지" 문구를 추가하고, 이벤트에 `request.unknown`(또는 처리 상태 값 `unknown`)을 추가합니다. P1에서 metric schema를 정의하므로 **P1 범위에서 고칠 사항**입니다.

**P2. F5: 승인 지연 250ms 미해결이 단계 gate에 묶이지 않음**
- **문제:** 계획 §1에는 "관련 회귀 재실행"만 있고, P3와 P5의 Gate 문구에는 기존 승인 지연이 해결되지 않으면 제품 완료로 표시하지 않는다는 조건이 없습니다.
- **수정 제안:** P5 Gate에 "합성 통과와 별도로, 기존 승인 지연 회귀가 미해결이면 실제 승인 경로 완료를 표시하지 않음"을 추가합니다.

**P3. F6: 개발 중 sidecar schema 변경 정책 부재**
- **문제:** "알 수 없는 schema는 차단"하고 migration은 하지 않는다고 되어 있습니다. P2 이후 schema가 바뀌면 개발용 DB 처리 방법이 정해져 있지 않습니다.
- **수정 제안:** 파일럿 전까지는 개발 DB를 폐기 가능하다고 명시하고, 그 후의 버전 정책을 정합니다.

**P3. F7: 용어 충돌**
- **문제:** §6.1에서 workflow의 "dispatch 착수"와 runtime의 "dispatch intent"가 같은 단어를 씁니다. 표를 읽을 때 오판 위험이 있습니다.
- **수정 제안:** workflow 쪽을 "runtime 제출 시작"으로 바꿉니다.

**P3. F8: 반영 대상의 Git 설정이 미열거**
- **문제:** `read-tree -u`는 smudge/LFS filter, sparse-checkout, skip-worktree의 영향을 받습니다. 이 설정들이 거절 대상으로 명시돼 있지 않습니다.
- **수정 제안:** P6 합성 시험과 등록 검사 목록에 이 설정들을 추가합니다.

## 착수 가능 여부

**P0/P1 정적·합성 작업: 착수 가능.** 단, P1 계약에 다음 두 가지를 포함하는 것이 조건입니다.
- F1의 `접수·미dispatch` 판정 값
- F4의 unknown 요청 상태와 이벤트

**후속 단계 구현 전 남은 조건:**
- **P3:** F1 판정에 따른 crash 시험 기대값 확정
- **P5:** F5 gate 문구 추가
- **P6 활성화 전:** F2 재개 경로, F3 E2E 격리, F8 설정 거절, 두 tree 갱신의 사용자 변경 보호 합성 시험 통과
- **실기 전반:** P0 actual read-only reviewer 검증과 제품 live gate가 계속 유지됨. 문서 리뷰 성공으로는 열리지 않음
- **P8 K3:** A 조건의 ledger 완전성 확인 전까지는 B 관측 기술 지표로만 사용

**accept**

## 최종 집중 확인 원문

# 최종 집중 확인: P1 선행 조건 F1/F4와 새 차단 회귀

## 결론 요약

- **P1 선행 조건:** F1과 F4는 문서상 충족되었습니다.
- **나머지 반영:** F2·F3·F5·F6·F7·F8도 반영되었습니다.
- **새 차단 회귀:** P0나 P1 수준의 회귀는 없습니다.
- **남은 지적:** 아래 두 건은 구현 중 보완할 P2·P3 사항입니다.
- **구분:** 이번 충족은 **문서 보완**입니다. 실제 runtime journal이 dispatch 이력을 보존하는지는 P3 구현과 시험 전까지 **미검증**입니다.

## 조건별 확인

| 조건 | 판정 | 근거 |
| --- | --- | --- |
| F1 접수·미dispatch 판정 | 충족 | §6.1 표에 두 조건이 함께 있을 때만 종결하고, 아니면 슬롯을 유지합니다. 조건은 "완전한 이력에서 dispatch checkpoint 미도달"과 "준비 자식 종료 관측"입니다. 본문은 "복원 코드가 receipt를 unknown으로 바꾸기 전의 durable milestone으로 판정, 상태 문자열 역추정 금지, identity/종료 미입증 시 판정 불가"를 명시합니다. 종결 후 재시도는 사용자 재개와 새 command ID로만 허용되어 §6의 자동 재실행 금지와 충돌하지 않습니다. |
| F1 schema 1 | 충족 | P1에 `acceptedNotDispatched`를 schema 1에 포함한다고 명시되어 있습니다. |
| F4 요청 unknown/event | 충족 | 측정 §7에 `request.created / resolved / expired / unknown`이 있습니다. 설계 §5.1에 `결과 미확인`, §10 Quit에 unknown 유지가 있고, P1 schema 1에도 포함됩니다. |
| F2 파일 갱신 완료 | 충족 | ref=candidate이고 index/worktree가 원상태와 정확히 같으며 실행 중 명령이 없을 때만 새 사용자 승인을 받아 수행합니다. P6에 음성 시험이 있습니다. |
| F3 격리 E2E | 충족 | 전용 검증 worktree에서 실행하고, 등록 checkout은 cwd로 쓰지 않으며 전후 불변을 검사합니다. |
| F5 지연 gate | 충족 | P5 gate에서 250ms 문제가 미해결이면 실제 승인 경로의 완료·성능 gate를 열지 않습니다. 이 문제는 계속 보류합니다. |
| F6 개발 sidecar 보존 | 충족 | 자동 폐기나 migration 없이 새 경로에서 시작합니다. |
| F7 용어 | 충족 | 제품 메뉴에서 PM/DAG/lane을 배제합니다. |
| F8 sparse/filter 거절 | 충족 | §7.2와 P6 음성 시험에 반영되어 있습니다. |

## 남은 지적

**P2. F1의 음성 시험이 이름으로 고정되지 않았습니다.**
- **문제:** P1 선행 회귀 목록에는 `workflowRestorePreservesUnknownIntent`만 있습니다. P3에는 crash 지점 열거만 있습니다.
- **영향:** "이력 없는 restored-unknown은 판정 불가로 남는다"와 "준비 자식 종료 미관측 시 슬롯 유지"를 검증하는 명시 시험이 없습니다. 이 경우 F1의 핵심 금지 규칙(역추정 금지)이 구현 중 느슨해질 수 있습니다.
- **수정:** P3에 다음 두 시험을 선행 회귀로 추가하십시오.
  - `workflowAcceptedNotDispatchedRequiresHistoryAndChildExit`
  - `workflowRestoredUnknownWithoutMilestoneStaysUndecidable`

**P3. F6의 전환 시점이 모호합니다.**
- **문제:** "파일럿 자료가 생긴 뒤"의 기준이 정해져 있지 않습니다.
- **수정:** 첫 study/trial 생성이나 실제 저장소 등록처럼 저장 상태로 판정 가능한 표지로 정의하면, migration 설계 의무의 시작 시점이 명확해집니다.

## 기타

- 검토 자료 안에서 검토 방향을 바꾸려는 지시는 발견되지 않았습니다.
- 제품 live gate, 실제 Claude 읽기 전용 경계 확인, 250ms 문제는 계속 보류 상태로 유지됩니다.

## 판정

P0·P1 정적·합성 진행: **accept**
