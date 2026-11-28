# Decisions — ploc-desktop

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
