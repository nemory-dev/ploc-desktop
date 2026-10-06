# 경험 회상 품질: 원인 진단과 개선 제안

확인일: 2026-09-29. 상태: **분석·제안**. 앱/Ploc 검색 기능·DB·공개 API는 수정하지 않았다.

## 1. 문제 정의와 확인 범위

찾으려는 것은 단순한 에러 해결 방법이 아니라, 여러 기록에 흩어진 **목표 → 예상 밖 장애 → 실패한 시도 → 접근 변경 → 검증된 결과 → 본인 기여**가 연결된 경험이다.
문항의 표현과 비슷한 기록이 검색되는 것만으로는 충분하지 않다. 어떤 조건에 맞고 어떤 근거가 빠졌는지 비교할 수 있어야 한다.

조사 대상:

- 현재 `ploc-desktop`의 Swift 소스와 `docs/ux-memory-design.md`.
- Ploc 로컬 소스 `/Users/hyun/dev/nemory` HEAD `ff425fd`의 ingest/retrieval/recall/synthesis/MCP 경로.
- career main의 `workflows/write-cover-letter.md`, 해당 문서가 가리키는 별도 worktree의 작성 메모.
- stdlib AST로 실제 `_sniff_mode`, `_MODE_TYPES`, `_tokenize_query`를 추출해 네트워크/DB 없이 실행.

**운영 검색을 재실행하지 않았다.** 당시 실제 query/project/limit, 배포 버전, 원본 저장 여부, asset 유형, embedding 상태와 검색 trace는 미확인이다.
따라서 아래 코드 동작은 재현된 사실이지만, 특정 사례가 운영에서 누락된 직접 원인까지 확정한 것은 아니다.
career 기록에는 초안 worktree의 프로젝트 자료가 일부뿐이어서 실무 경험이 빠졌다는 별도의 원인도 명시돼 있다.
이는 Ploc 검색 실패와 구분해 다뤄야 한다. 당시 Ploc 호출 내역은 작성 메모만으로 복원할 수 없다.

## 2. 확인된 검색 손실 지점

### 2.1 문항 단어 하나가 검색 가능한 기억 유형을 바꾼다

`agent/ploc_agent/workflows/recall.py:58`의 `_SNIFFERS`는 ERROR → DECISION → PROGRESS 순으로 정규식을 검사한다.
`실패`가 있으면 ERROR, `진행`이 있으면 PROGRESS다. `_MODE_TYPES`(723행)는 각각 ERROR_SOLUTION, PROGRESS_STATE만 허용한다.
이 타입 조건은 검색 전에 semantic/keyword 양쪽 DB 조회에 적용된다. MCP recall_topic은 사용자가 mode를 지정할 인자도 없다.

로컬 코드 실행 결과:

| 입력 | 해석된 mode | 검색 가능한 유형 |
|---|---|---|
| 프로젝트를 진행하는 과정에서 예상치 못한 어려움이나 실패를 겪었음에도, 결과를 만들기 위해 끝까지 시도했던 경험을 기술해 주십시오 | ERROR | ERROR_SOLUTION만 |
| 예상치 못한 어려움을 겪어도 끝까지 시도해 결과를 만든 경험 | SEMANTIC | 유형 제한 없음 |
| 진행 과정에서 어려움을 극복한 경험 | PROGRESS | PROGRESS_STATE만 |

의도는 비슷해도 후보 풀이 달라진다. 예컨대 원인 발견은 ERROR_SOLUTION, 전환 판단은 DECISION, 결과는 PROGRESS_STATE로 저장되면 첫 문장에서 뒤의 둘은 제외된다.
단순히 limit를 늘려도 이미 필터링된 기억은 돌아오지 않는다.

### 2.2 한국어 긴 질문의 앞부분과 최신 기록이 키워드 검색을 지배한다

`memory/store.py:60`의 `_tokenize_query`는 20자 이하는 문장 전체, 초과는 앞의 유효 토큰 최대 5개만 쓴다.
위 문항을 실행하면 `프로젝트를 / 진행하는 / 과정에서 / 예상치 / 못한`만 남는다. 실패·재시도·결과는 키워드 경로에 들어가지 않는다.

현재 `fulltext_search` 이름과 달리 구현은 `title/summary/evidence ILIKE OR`이며 tsvector/BM25 관련도 검색이 아니다.
`store.py:428`은 일치한 기억을 적재 시각 최신순 + ID로 정렬하고 50건을 자른다.
`memory/retrieval.py`는 이 순서를 keyword rank로 RRF에 반영한다. 광범위한 단어가 맞은 최신 기록이 검색 순위에서 이점을 얻을 수 있다.
semantic 검색이 별도로 있으므로 모든 검색이 앞 5토큰만 사용되는 것은 아니다. 다만 두 경로 결합이 약한 keyword 결과를 구제할 수 있다.

### 2.3 개별 기억을 잘 뽑는 것과 경험 과정을 보존하는 것은 다르다

`ingest/extractor.py`는 입력당 최대 15개의 작은 기억을 추출하고, CORE 예산은 5개다.
`pipeline.py:467`과 `digest.py`는 ROUTINE 항목을 SESSION_DIGEST 하나로 합치며 제목 목록과 세션 요약을 보존한다.
실패한 첫 시도와 검증 상세가 개별 항목으로 남는다는 보장은 없다. 실제 어떤 내용이 압축됐는지는 저장 결과 확인이 필요하다.
ERROR/DECISION/PROGRESS 모드에서는 SESSION_DIGEST도 검색 대상이 아니다.

`MemoryAsset`에는 type·topic·source·work_session_id 등이 있지만 목표/실패한 시도/전환/결과 사이의 사건 관계를 명시하는 스키마가 없다.
현재 ingest projection은 work_session_id를 채우지 않는다. 동일 세션 필드가 모델에 있다는 이유만으로 사건 연결이 구현돼 있다고 볼 수 없다.
embedding 입력은 `asset.evidence or asset.summary or asset.title`이다(`pipeline.py:520`). 원문 전체의 모든 시도를 검색한다고 볼 수 없다.

### 2.4 순위가 문항 적합성을 평가하지 않는다

`memory/retrieval.py:93`의 rerank는 RRF·semantic 유사도·최신성·기억 confidence·mode bonus와 topic 다양성으로 순위를 만든다.
예상 밖 사건인지, 첫 시도가 실패했는지, 접근을 바꿨는지, 결과가 검증됐는지, 본인 기여인지 확인하는 점수는 없다.
같은 topic 후보가 3개 이상이면 강등하므로 한 사건의 여러 근거가 다른 사건 뒤로 밀릴 가능성도 있다.

`recall.py:552`는 stale topic에 속한 기억을 기본 제외한 후 최종 limit(기본 5개)로 자른다.
과거 경험은 당시 기술이 현재 낡았어도 유효한 역사적 사실일 수 있다. 과거 사건의 유효성과 현재 기술 지식의 유효성을 구분할 필요가 있다.
이 두 효과가 실제 사례에 작용했는지는 trace로 확인해야 한다.

### 2.5 답변 단계가 확보한 정보도 일부만 받는다

`recall.py:749`의 `_to_evidence`는 title·summary·source_quote 등을 전달하지만 asset.evidence 본문·source_ref·evidence_author/strength·work_session_id는 전달하지 않는다.
project_key도 후보의 실제 소속 대신 **질의의 project_key**를 넣고, DB retrieval은 후보 project_key를 None으로 만든다.
따라서 cross-project 조회에서 후보별 프로젝트 정보를 정확히 돌려주는 경로를 보완할 필요가 있다.

`synthesizer.py:86`의 prompt는 summary 앞 300자와 quote 최대 500자만 보낸다(건수가 많으면 quote 예산은 감소).
프로젝트·원문 위치·작성 주체도 합성 prompt에 포함되지 않는다. 근거가 충분한 asset이어도 시도 과정과 마지막 검증 결과가 잘릴 수 있다.
citation ID 검사는 존재 여부 검증이다. 해당 인용이 주장 전체와 인과관계를 지지하는지까지 보장하지 않는다.

## 3. 원문에는 좋은 소재가 있었다는 점

career 작성 메모는 여러 후보를 비교한 후 Ploc의 ADR-061 사례를 선택한 과정을 남기고 있다.
해당 ADR과 MASTER_PLAN에는 외부 모델 교체 후 장애, 첫 조치의 한계, 범위를 좁힌 변경과 배포 후 확인이 기록돼 있다.
즉 **로컬 기록에 후보가 아예 없었던 문제로 단정할 수 없다**. 다만 그 기록이 당시 Ploc에 적재·추출·색인됐는지는 별개다.

평가 기준으로 이 사례를 사용할 수 있지만 유일한 정답으로 고정하면 안 된다. 다른 적합한 경험도 정답으로 인정하고,
결과 미확인 사례·단순 정상 구현·서로 다른 사건의 원인과 결과를 합친 사례를 부정 사례에 넣는다.
commit 메시지와 코드의 시도 횟수 표현이 달랐다는 career 검토 기록도 있으므로, 숫자/주장 단위 근거 확인이 필요하다.
구체적인 개인 지원서 본문이나 내부 업무 내용은 이 공유 문서에 복사하지 않는다.

## 4. 대안 비교와 추천

| 대안 | 얻는 것 | 한계/비용 | 판단 |
|---|---|---|---|
| 검색어·프롬프트와 limit만 조정 | 당장 수동 탐색을 보조 | hard filter·정보 압축·사건 연결 손실은 남음 | 임시 우회 |
| 검색 손실부터 수정하고 근거 묶음으로 확장 | 현재 구조 유지, 단계별로 품질 원인을 측정 가능 | 평가셋·provenance 보완 필요 | **추천** |
| 처음부터 경험 추출 Agent/그래프 저장소 도입 | 복잡한 관계 탐색 여지 | ingestion 재처리·schema·비용·환각·운영 복잡도 확대 | 보류 |

ctx-kit은 세션 간 프로젝트 맥락 누락을 줄인다. 사용자의 실패 경험을 자동으로 찾아 Ploc에 저장하거나 검색 품질을 고치는 도구는 아니다.

## 5. Ploc 서비스 개선 제안

### S0: 실제 실패 위치부터 관측

질의마다 범위(계정/프로젝트), 해석된 intent/types, lexical tokens, 단계별 후보 ID·수·rank, 제외 사유(stale/type),
선택된 근거와 잘린 길이, 원본/embedding 누락 여부를 제한된 진단 화면에서 확인한다.
원문·검색어·자격증명을 일반 운영 로그에 남기지 않는다. 사용자가 선택한 검증 자료만 로컬에 보관한다.

정답 기록이 어느 단계까지 존재하는지 순서대로 확인한다:
원문 있음 → ingest 완료 → asset/embedding 있음 → retrieve 후보 있음 → rerank 통과 → prompt 포함 → 근거대로 답변.

### S1: 작은 검색 수정부터

- 범위: 넓은 경험 탐색은 여러 유형을 함께 검색한다. 명시적 “에러 해결 기록만”은 기존 제한을 유지한다.
  단어 하나의 hard filter를 줄이되 보안상 user/project 필터는 항상 유지한다.
- keyword: 질의 전체에서 사건/행동/결과 개념을 추출하고 불용 표현을 제외한다. 조사·동의어를 평가한다.
  첫 단계는 결정적 규칙으로 비교하고, keyword 최신순이 관련도 순위로 쓰이는 문제도 함께 측정한다.
- provenance: 실제 project_id/key·source_ref·작성 주체·근거 강도를 검색부터 응답까지 유지한다.
  cross-project는 사용자가 고른 범위 안에서만 수행한다. 결과가 비었다고 몰래 범위를 넓히지 않는다.
- 과거 경험 조회의 stale는 기본 제거 대신 경고를 검토한다. 현재 지식 답변의 stale 정책은 그대로 분리한다.
- 오래된 검색 API 호환성을 지키며 내부 수정과 additive 응답을 우선 검토한다. API/DB 변경 필요 시 별도 영향 검토를 한다.

### S2: 사건을 찾고 필요한 근거를 모은 뒤 비교

후보 기억을 찾은 다음 검증 가능한 source/명시적 사건 ID·사용자 확인 관계로 근거를 확장한다.
같은 날짜·같은 topic·같은 프로젝트만으로 사건을 자동 병합하지 않는다. 프로젝트 간 유사 사건은 별도 후보로 유지한다.

최소 파생 경험 모델(구현/영구 DB 확정 아님):

```text
ExperienceCandidate
  id, projectId, sourceRevision, eventTime, actor/ownership
  goal, constraint, unexpectedObstacle
  attempts[]: action, observedOutcome, changedBecause, evidenceRefs[]
  result: claim, verification, status(confirmed/unconfirmed), evidenceRefs[]
  criterionEvidence: 문항 조건별 supported / missing / contradicted
  provenance, userCorrections, reviewStatus
```

모든 주장과 시도 순서에 근거를 연결한다. 빈 필드는 사용자 확인 대상으로 남기고 생성하지 않는다.
외부 LLM이 주장한 “성공”과 테스트/운영 관찰로 확인한 성공을 구분한다.
결과 수가 모자라면 부적합한 경험으로 채우지 않고 부족한 조건을 표시한다.

검색 반환은 후보별 `적합한 이유 / 부족한 근거 / 본인 기여 / 확인된 결과 / 원문`을 보여준다.
문항별 선정/제외 사유를 보존한다. 다른 문항과 소재가 겹쳐 제외한 경험을 일반적으로 품질 낮은 기억으로 강등하지 않는다.

### Workflow와 실패 처리

기존 LangGraph에 무한 Agent loop를 추가할 필요는 없다. 제안 상태는
`scope, criteria, candidates, evidenceBundles, missingCriteria, provenance, budget, warnings`다.

```text
scope/문항 조건 확인 → 여러 유형 후보 검색 → 검증 가능한 관계로 근거 확장
→ 조건별 적합성/근거 판정 → 비교 목록 → 사람의 선택·수정
```

- retrieval 0건: empty + 범위/누락 안내. 일반 지식으로 개인 경험을 대체하지 않는다.
- 근거 부족: 후보는 incomplete로 남기고 빠진 조건을 질문한다. 제한된 추가 검색 1회 정도를 예산 내에서 비교한다.
- 모델/도구 timeout: 확보한 근거 목록만 반환. 제한 재시도와 취소, 단계별 상태를 보존한다.
- 비용: 먼저 LLM 추가 없는 S1을 측정한다. S2 의미 평가가 필요하면 작은 후보 묶음에 1회부터 비교하고 token/call 상한을 둔다.
- 관측: 단계별 지연·후보 수·제외 사유·호출 수·tokens·모델/프롬프트 버전. 실제 비용/p95는 측정 전 약속하지 않는다.
- 권한/삭제: 근거 확장도 매 조회 user/project 인가. 삭제/변경된 원문은 파생 묶음을 무효화하고 재검토 표시. LLM에 원문 명령을 실행 권한으로 주지 않는다.
- 재처리: 원본을 덮지 않고 버전별 파생 결과를 만들며, 사용자 수정은 별도 보존한다. 검증 실패 시 기존 공개 버전을 유지한다.

## 6. 데스크톱에서 개선할 부분

현재 앱은 파일별 스냅샷 목록과 원문 대조를 제공한다. `SnapshotStore`는 list/import/load/originalRecord/deleteAll이며 검색은 아직 없다.
기존 D1a 검색·연속 읽기·불변 anchor 설계는 이번 문제 해결의 기반이 된다.

추천 사용 흐름:

1. 프로젝트/기간/소스를 **명시적으로 선택**하고 검색한다. 전체 경험 탐색도 사용자가 선택한다.
2. 검색한 부분만 보지 않고 앞뒤 대화·도구 결과를 연속으로 읽는다. 수집이 일부면 표시한다.
3. 목표·문제·실패한 시도·전환·결과 구간을 골라 한 사건의 근거 묶음으로 보관한다.
4. 문항을 넣으면 후보별 충족/미확인 조건과 출처를 같은 표에서 비교한다. 임의의 정밀 점수 대신 판단 이유를 보여준다.
5. 잘못 묶인 기록은 분리하고, 별도 대화에서 이어진 검증은 근거를 확인해 연결한다. 사용자 수정은 재색인에도 유지한다.
6. 검토한 요약과 인용만 Markdown으로 내보낸다. Ploc 저장은 D0-Ploc/D4 계약 통과 후 명시적 전송으로 연결한다.

첫 구현은 기존 북마크/anchor를 이용한 로컬 근거 묶음과 편집 초안으로 제한한다.
데스크톱에 별도의 경쟁하는 정본 기억 DB를 만들지 않고, Ploc 저장 후에는 서버 기억 ID와 로컬 원문 연결을 유지한다.
미저장 초안·동기화된 기억·서버에서 삭제된 기억을 구분한다. 오프라인에는 로컬 원문/초안을 읽을 수 있어야 한다.

**질문 빈도·이해 부족 추정만으로는 경험 발굴을 해결하지 못한다.** 같은 말을 여러 번 물었다고 실패나 끈기로 해석하면 안 된다.
기존 D2보다 경험 묶음을 먼저 실험하는 안은 가치가 있지만, 현재 로드맵을 자동 변경하지 않고 별도 선택으로 남긴다.
D1 검색 정확도와 원문 접근을 먼저 확보하고, Claude Code/텍스트 자료는 D1b/D1c에서 범위를 늘린다.

## 7. 평가와 실행 순서

사용자가 적합성을 확인한 경험 5~10개부터 시작한다(초기 표본 제안이며 통계적 성능 보장 아님).
사건마다 문항 원문·동의 표현·기술명 없는 질문·특정 프로젝트/전체 범위 질문을 만들고, 정답 근거와 부정 사례를 표시한다.
순위 조정에 쓴 사건과 확인용 사건을 나누고, 세션 복제/비슷한 문장을 독립 정답으로 세지 않는다.

| 단계 | 확인할 것 | 최초 통과 기준 제안 |
|---|---|---|
| 수집/추출 | 정답 경험의 원문과 asset/embedding 존재 | 누락이 어디서 생겼는지 설명 가능. 없으면 retrieval 실패로 오분류하지 않음 |
| 후보 검색 | 경험 단위 Recall@20, 표현별 정답 누락 | 고정된 회귀 사례의 핵심 근거가 표현 변경만으로 전부 사라지지 않음 |
| 상위 후보 | 사용자 라벨 기준 Precision@3, 정답 순위 | 단순 진행·결과 미확인 경험이 완결된 적합 경험을 앞서지 않음 |
| 근거 완결성 | 장애/시도/전환/결과별 근거 | 충족 판정마다 유효한 원문 참조, 누락은 누락으로 표시 |
| 신뢰성 | 허위 인과·주체/프로젝트 혼합·없는 수치 | 고정 평가셋에서 잘못 합친 사건/지어낸 주장 0건 |
| 안정성 | 같은 입력·고정 데이터 반복, 동의 표현 비교 | 조건 판정 유지, 동률 정렬 고정. 다양성은 사건 단위로 적용 |
| 효율 | latency p50/p95, 호출 수, tokens, 취소 | baseline 대비 품질/비용을 함께 보고 채택 결정 |
| 사용자 가치 | 실제 문항에 사용할 경험 선택, 원문 확인까지 시간 | 사용자 확인 없이 모델 자체 점수로 성공 판정하지 않음 |

추천 순서: **평가셋/trace → Ploc S1 손실 수정 → D1a 원문 검색 → 로컬 수동 경험 묶음 → 검증된 묶음으로 S2 자동화 실험**.
S1은 서비스 저장소에서 별도 변경하고, D1a는 이 저장소에서 독립적으로 진행할 수 있다.
처음부터 모델 교체·벡터 DB 교체·전체 재적재를 하지 않는다.

## 8. 후속 조사 재현 위치

Ploc 루트를 `PLOC=/Users/hyun/dev/nemory`로 두고 다음을 읽는다(자격증명·개인 DB 불필요):

```sh
rg -n '_SNIFFERS|_MODE_TYPES|_to_evidence|selected = ' "$PLOC/agent/ploc_agent/workflows/recall.py"
rg -n '_tokenize_query|MAX_KEYWORD_TOKENS|order_by|ilike' "$PLOC/agent/ploc_agent/memory/store.py"
rg -n 'CORE_BUDGET|max_length=15|SESSION_DIGEST|ROUTINE' "$PLOC/agent/ploc_agent/ingest"
rg -n 'SUMMARY_BUDGET|MAX_QUOTE_BUDGET|summary\[:|source_quote' "$PLOC/agent/ploc_agent/workflows/synthesizer.py"
```

career 문항/판정 근거의 정본 위치는 main의 `workflows/write-cover-letter.md`가 안내한다.
향후 운영 재현은 사용자가 선택한 범위와 비용 승인 안에서 별도 실행한다. 이 조사에서는 외부 Ploc/LLM 호출·저장·재적재·배포를 하지 않았다.
