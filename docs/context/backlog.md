# Backlog — ploc-desktop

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
