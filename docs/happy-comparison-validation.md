# 비교 검토 — 설계·외부 검토·구현 검증 기록

## 설치 CLI G-P 정적 검증 (2026-11-05)

**Codex CLI 0.163.0과 Claude Code 2.1.306 모두 G-P 미통과다.** 설치 바이너리의 `--version`·`--help`, Codex의 `app-server generate-json-schema --out <임시 경로>`(기본 및 `--experimental`), Claude 바이너리의 내장 프로토콜 정의를 확인했다. 실행 파일 SHA-256 앞 16자리는 각각 `8813367285524ac7`, `b5d795b7760032d7`이다. 서로 다른 빈 임시 디렉터리에서 표준 입력을 `/dev/null`로 연결하고 네트워크·개인 설정·프로젝트 파일 접근을 차단했다. 세션 시작·프로토콜 요청·모델 호출은 0회다.

| 확인 항목 | Codex 0.163.0 | Claude 2.1.306 |
|---|---|---|
| 도구 0개 | `mcpServerStatus/list`는 MCP 범위이며, 실험 필드 `dynamicTools`는 동적 도구 입력이다. 내장 도구까지 합친 유효 목록이 비었는지는 미입증이다. | 도움말은 `--tools ""`로 내장 도구를 끄고 `--strict-mcp-config`로 MCP 설정 출처를 한정한다. 내장 `system/init`에 `tools`·`mcp_servers`가 있지만 첫 본문 전 두 목록이 비었다는 관측은 없다. |
| 자동 지침·관리자 훅 | `ThreadStartResponse.instructionSources`는 로드한 지침 **파일 경로**이고, `hooks/list`에는 `enabled`·`isManaged`가 있다. 지침 출처와 활성 훅이 모두 비었다는 실행값은 미확인이다. | 도움말상 `--safe-mode`·`--restricted`에도 관리자 정책이 적용된다. 내장 `get_settings`·`get_hooks_listing` 정의는 있으나 해당 실행의 유효 지침·관리자 훅 부재는 미확인이다. |
| 명시 모델·effort | `TurnStartParams`에 `model`·`effort`, `ThreadStartResponse`에 필수 `model`·선택적 `reasoningEffort`가 있다. `ModelReroutedNotification`도 있어 시작값만으로 실제 turn의 적용값을 확정할 수 없다. | `--model`·`--effort` 및 `system/init.model`을 확인했다. 명시값이 최종 응답을 생성한 모델·effort와 일치하는지는 미확인이다. |
| 빈 실행 위치·전송 내용 | 확인 명령의 작업 폴더는 비어 있었다. 스키마는 thread의 `cwd`와 turn의 `input`을 별도로 받는다. 실제 전송 내용은 미관측이다. | 확인 명령의 작업 폴더는 비어 있었다. `--exclude-dynamic-system-prompt-sections`는 cwd·환경·메모리 경로·Git 상태를 첫 사용자 메시지로 **옮기는** 옵션이다. 실제 전송 내용은 미관측이다. |

양쪽 사용자 본문의 바이트 일치와 각 provider가 덧붙이는 정보에서 원본 경로·브랜치·dirty 상태가 제외되는지는 여전히 미입증이다. 현재 `ComparisonLaunchPolicy.installed`는 두 후보 모두 `not-proven`이며 준비 전에 `unsupportedCapability`로 차단한다. [G-P 수용 기준](happy-comparison-implementation-plan.md#23-권한-후보-tool-0개-앱의-입력-준비-git-읽기만-허용)

## 승인과 현재 단계

- 2026-10-30 최종: **승인된 T0~T8 구현·무모델 검증을 마쳤다.** 전체 순차 Swift는 **521개 통과·실제 CLI2개 skip·실패0(523개 집계, 292.292초)**이고 마지막 파일 찾기 UI 연결 뒤 Workspace18개도 통과했으며 release 앱/helper build·서명 검증과 합성 native 열람/검색/인용/큰 글씨/Quit를 확인했다. 설치 CLI의 G-P·실제 모델/가치 실험은 별도 미입증·미승인으로 계속 차단한다. 아래 단계별 미완료/인계 문구는 당시 이력이며 [최종 T8 결과](#t8-최종-합성-통합문서롤백-점검--완료-2026-10-30)를 우선한다.

- 2026-10-30 최신: **T0~T6 구현·집중 무모델 검증 완료, T7~T8 미구현**이다. 비교 전용 synthetic Codex/Claude protocol·기본 installed G-P 차단·allowlist metadata/claims 저장을 추가했다. 전체 비교 집중 **83개 exit0·27.081초**, 기존 provider/등록/정책 **30개 exit0·9.587초**다. 실제 설치 CLI 지원/빈 cwd 격리·모델 실행을 입증한 결과가 아니며 UI/실제 drift·전체 Swift/build/native는 남아 있다. [최소 인계](context/MASTER_PLAN.md#새-채팅-인계--happy-t7t8-순차-구현-2026-10-30)로 기존 승인대로 계속한다. 아래 T6 미구현은 당시 이력이다.

- 2026-10-30 최신: **T0~T5 구현·집중 검증 완료, T6~T8 미구현**이다. 새 비교 엔진·선행 intent/프로세스 근거·취소/timeout/UNKNOWN·disk-only 복구·판단 API를 추가했다. Core/sidecar40+engine29=**69개**, 기존 등록/저장/lease/실행 정책 **15개**가 실제 통과했다. provider adapter·SwiftUI·전체 Swift/build/native는 아직 없으며 [최소 인계](context/MASTER_PLAN.md#새-채팅-인계--happy-t6t8-순차-구현-2026-10-30)로 계속한다. 이전 T5~T8 미구현은 이력이다.

- 2026-10-30 최신: **T0~T4 구현·집중 검증 완료, T5~T8 미구현**이다. 별도 sidecar/receipt/원문 보존과 bundle load/copy를 추가했다. 집중40개·기존 등록/저장/lease13개가 통과했다. engine/provider/UI와 최종 전체 Swift/build/native는 남아 있다. 아래 이전 T0~T3/T1 현황은 당시 이력이다.

- 2026-10-30 최신: **T0~T3만 구현·집중 검증 완료, T4~T8 미구현**이다. 입력10개·parser/인용10개·기존 모델6개, 집중26개 통과다. 기존 수집/lease23개도 허용된 sandbox 밖 동일 무모델 합성 실행에서 통과했다. 실제 CLI G-P·모델·UI/전체 Swift/build/native 완료로 읽지 않는다. 다음은 MASTER_PLAN의 ‘Happy T4~T8 순차 구현’이다.

- 2026-10-30 최초 요청은 [관련 서비스 UI/UX 조사·상세 설계](happy-comparison-ui-ux-design.md)였다.
- 추가 사용자 지시: **“그리고 설계결과를 claude에게 검토받은 뒤 구현하는걸로 하자”**. 설계 완료 → Claude 검토 → 지적의 자체 확인/필수 반영 → 차단 또는 중요한 계약 변경 시 재검토 → 제품 구현/합성 검증 순서가 승인됐다. 구현 승인을 다시 요구하지 않는다.
- 승인된 외부 검토 payload는 이번에 새로 작성한 공유 가능한 설계·합성 화면·공개 링크·최소 구현 계약 발췌뿐이다. 개인 원문/DB/로그·credential·관련 없는 모바일/G6 문서·기존 내부 문서 전체는 첨부하지 않는다.
- 실제 CLI/모델 비교·개인 프로젝트/원문 전송·기기/G6·계정/서비스/OS 변경·비용·배포·commit/push/PR은 이 승인에 포함되지 않는다. 설치 CLI의 G-P는 미검증이며 실제 전송은 차단한다.
- 현재: 공식5서비스 조사·상세 설계·합성 시각 자료·Claude v3 집중 재검토 **PASS**. **T0 준비 조사와 T1 모델/digest/순수 상태 구현·집중 회귀6개를 완료했고 T2~T8은 미구현**이다. [기술 계획](happy-comparison-implementation-plan.md)을 임의 축소하거나 기존 배타 lease/public protocol/journal/mobile gate를 변경하지 않는다.

## 설계 자료 검사

- 공개 근거: Happy·Conductor·Arena·CodeRabbit·Codex의 공식 페이지/문서와 공개 UI 예시를 2026-10-30 확인. 직접 조작/홍보 이미지/공식 설명/추론/접근 제한을 설계 §2에서 구분했다. 모델 입력을 보내지 않았다.
- 합성 SVG/PNG3화면(넓은 결과/전송 미리보기/좁은 UNKNOWN)을 로컬 생성하고 PNG를 실제 열어 시각 확인했다. 배경/본문/인용·불일치·차단/판단 바를 확인했다. 정적 자료가 제품 동작을 입증하지 않는다.
- HTML 시안은 브라우저 URL 정책이 `file://`를 거절해 렌더링을 확인하지 못했다. 서버·다른 브라우저·간접 실행으로 우회하지 않았다. HTML 구조/JS 문법은 별도 검사 대상이다. 실제 클릭/접근성/반응형 브라우저·사람 사용성은 미검증이다.
- 제품 소스·개인 DB/원문은 이 설계 단계에서 수정/실행/열람하지 않았다. `swift test`·앱 빌드·Python 제품 테스트는 설계만으로 완료했다고 주장하지 않는다.

## Claude 1차 검토와 자체 판정

- [Claude 원문](happy-comparison-ui-ux-claude-review.md): `NEEDS_CHANGES`, P0없음·P1 5건·P2 10건·P3 5건. Bridge `42971597-331f-4118-8747-c6a2011f886d` completed. 기본 모델 `claude-opus-5-5` 실제 보고·요청 xhigh·1turn·도구0/MCP0·exit0/success·475.825초다.
- 전송 본문은 새 설계 전체3부분(합치면 원문 동일)·새 대표 SVG1개와 공개 링크뿐이다. 프로젝트 instructions0·개인/기존 내부 첨부0, 절단0을 확인했다. 도구 자체 경로/글자 상한 때문에 초기3요청은 모델 실행 전 취소했다. 자동 승인 거부는 없었고 실제 외부 검토는1회였다.
- Claude는 내부 코드/기술 계획 전체/공식 링크를 직접 읽지 않았고 SVG도 렌더링하지 않았다. 따라서 이 결과는 문서 논리/좌표·문구 검토이며 코드/실기/G-P/정답률 검증이 아니다.
- `receiving-code-review` 절차로 원 기술 계약과 대조했다. **일부 권고는 기존 계약과 충돌하므로 그대로 적용하지 않는다.** 아래 v2는 기능/권한 확대 없이 모호함을 줄인 수정이다. 중요한 분기를 명확히 했으므로 구현 전에 재검토한다.

| 지적 | 자체 판단·v2 반영 |
|---|---|
| P1-1 선택 보고 없음 | 채택하되 원 계약 보존. 명시 요청의 실제 보고 누락/불일치→usable 제외, 명시 providerDefault+유효 G-P→effective unknown 허용을 분리. 사전 증거가 명시 실제값 확인을 대체하지 않음 |
| P1-2 상태 조합 | 7×7 대칭 집계 표+판단 권한 factor 추가. **UNKNOWN은 프로세스 부재 후에도 유지·보류만**. 부재 뒤 degraded/부분 채택으로 전환하라는 권고는 기술 계획 §5/6과 달라 기각. 미해소 프로세스/active는 판단 차단 |
| P1-3 mismatch 위치 | ‘첫 유효 위치’ 정의·주의색 chip·추가 인용 링크 채택. **quote mismatch도 path/range가 유효하면 같은 위치에 표시**하는 기술 계획 §6.3 유지. 위치 정렬에서 제외하라는 권고는 기존 계약 변경이므로 기각. 같은 위치≠합의·발췌≠주장 진실성 문구 유지 |
| P1-4 창 최소 | 문제 채택, 해결안 수정. 기존1100×740 최소 유지하고1100~1239에서 후보 전환.840 지원과 기존 화면 가로 스크롤 확대는 보류.1320×860 시안을 새로 생성 |
| P1-5 envelope | private 빈 slot cwd와 source 경로/브랜치/dirty 정보의 envelope 제외 증거를 미리보기/G-P에서 명시. 원 기술 계획의 분리 cwd·source 미전달을 UI로 노출. 아직 입증됐다고 하지 않음 |
| P2-1 확인·키보드 | G-P 중 확인 체크 비활성, input/plan+증거 identity로 확인 무효화, S1 Return/⌘↩ 실행0 |
| P2-2 입력 | ref/폴더 변경 후 선택 재확인, 파일/질문/기준/완성 prompt 상한 구분, 역할 명시 선택, 전체 OID 미리보기 |
| P2-3 중단/Quit | 개별 중단 후 단독 재실행 불가 고지·초안 보호 명시. **실패 시 ‘그래도 종료’ 버튼**은 기존 Quit 차단 계약과 달라 기각 |
| P2-4 색 | 후보 상태/주장 중립, matched 녹색은 인용 chip 안만, mismatch 주의색. v2 PNG를 실제 열어 확인 |
| P2-5 보이지 않는 차이 | byte/코드포인트 진단·문자 표시 보완. 원문 정규화/수정0 |
| P2-6 drift | 판단 직전 재관측·선택 파일/HEAD 구분·선택 밖 미판정·관측 시각 명시. HEAD만 바뀌면 ‘전체 동일’이라는 의미로 단순화하지 않음 |
| P2-7/8 초안·저장 | 비교ID별 미저장 선택·이동 보호·실제 저장값 재표시·같은 command/decisionID와 receipt 조회·미확인 sheet 보존 |
| P2-9 기본 높이 | 대표1320×860, drawer240, 주장 목록 min200(헤더 제외), compact 후보 헤더/요약 disclosure |
| P2-10 접근성 |200%는 합성 SwiftUI font14→28/코드13→26 주입으로 명시(새 OS/사용자 설정 추가0). ⌘N 충돌 확인·다중 창 revision 충돌·초안 보존 |
| P3 | 범위/문구·이전/다음 인용·snapshot/범위·카운터 정리. quota는 보존 위치/상한을 안내하며 삭제 UI 확대0. 손상 input은 동일 입력 재사용만 막고 새 입력 폼은 허용.1100/1320 키보드·후보 focus·후보별 시간/출력 상한 명시 |

v2 [설계](happy-comparison-ui-ux-design.md)와 대표/좁은 PNG의 수정 후 시각 확인을 완료했다. 제품 구현은 재검토 뒤 진행한다.

## v2 재검토 — 최초 구독 한도 대기 이력

- Bridge `09b33d0a-624d-4aae-855e-d59f0d211b54`, 임시 store `/tmp/ploc-happy-ui-review-store`, 상태 claimed(완료로 저장하지 않음). v2 전체3부분28829자+지적 반영/최소 계약 발췌3042자=31871자, 절단0·프로젝트 instructions0·개인/소스/모바일 첨부0을 확인했다. 첫 검토자에게 새 권한/기능을 요청하지 않는다.
- 재검토 시도: exit1·`is_error=true`, 모델 입출력/사용량0, 도구0. CLI는 `You've hit your session limit · resets 2:40am (Asia/Seoul)`이라고 보고했다. `subtype=success`라는 문자열만으로 검토 성공으로 세지 않았다. 이 시도는 설계 판정/실제 모델 비교 결과가 아니다.
- 2026-10-30 02:40 KST 이후 같은 payload를 다시 확인해 재시도한다. 다른 모델·API/계정·유료 초과 사용으로 대체하지 않는다. 한도가 계속되면 실제 미완료를 유지하고 허위 PASS/검토 완료로 처리하지 않는다.
- 인계용 임시 파일: `/tmp/ploc-happy-ui-review-v2/`(승인된 설계3부분+반영 요약만), `/tmp/ploc-happy-ui-review-v2-prompt.txt`, `/tmp/ploc-happy-ui-claude-v2-review.py`(도구/MCP/hooks OFF·safe/restricted·기본 모델·xhigh·1turn·기존 구독). 새 세션은 파일과 payload를 다시 확인한 뒤 사용한다. 임시 wrapper/result는 제품 코드나 공유 fixture에 넣지 않는다.
- 준비/리셋 대기 중 제품을 구현한 것으로 쓰지 않는다. 재검토 필수 지적을 자체 대조·반영/필요 재검토한 뒤 T0~T8 구현·합성 검증을 진행한다. 사용자는 이미 이 순서를 승인했으므로 구현 승인을 다시 요구하지 않는다.

## v2 재시도 성공·v3 필수 반영/집중 재검토 (2026-10-30)

- 02:40 KST 이후 같은 패킷으로 재시도했다. exit0·is_error=false·1turn·기본 `claude-opus-5-5`/xhigh·도구0/MCP0/skills0·317.803초다. Bridge `09b33d0a-624d-4aae-855e-d59f0d211b54` completed와 [실제 원문](happy-comparison-ui-ux-claude-v2-review.md)을 보존했다. 최초 complete의 reviewer 이름 불일치는 Bridge 저장만 거절됐고, 원래 claimedBy `claude-code`로 다시 저장했다. 추가 모델 호출은 없다.
- 판정 NEEDS_CHANGES: P1 1건/P2 6건 필수, 재설계/고정 계약 변경은 불필요하다는 의견이다. `receiving-code-review`에 따라 기술 계획 §5/6·T4/T6의 실패/손상/receipt 계약에 직접 대조해 아래처럼 반영했다.

| v2 지적 | 자체 판정·설계v3 반영·회귀 대상 |
|---|---|
| P1-1 범주 누락 | 채택. A=queued/preparing/running/stopping. U/Z는 정상 종료+완전 응답/hash+형식+selection+G-P+금지 tool 시도/실행0. 나머지 확정 종료는 F, 종료 미확인은 X/R. enum exhaustive 분류 회귀 |
| P2-1 scroll 충돌 | 채택. 후보별 모드만 독립scroll, 위치 모드는 그룹행 단일scroll/max셀높이. 좁은창 반대후보 수·정확한path bytes/range·같은후보 원래순서 명시 |
| P2-2 저장직전 drift | 채택. 재관측 changed/unavailable+채택 미확인→append/제출0·초안/미제출ID 유지·확인뒤 재관측. same→changed/unavailable 회귀 |
| P2-3 ID 수명 | 채택. 제출/미확인payload잠금·같은ID조회. 확정거절receipt뒤 새command/decisionID, 이전거절보존. 미접수불명은거절아님·같은ID다른payload conflict |
| P2-4 usable claim | 채택. U후보의형식상claim이며인용상태와선택독립. 모든claim0조합에서부분채택OFF. 인용0/mismatch/wrongpath도타당성미판정표시 |
| P2-5 원문 손상 | 채택. 기존T4의참조artifact/hash손상→storageBlocked·새판단차단을UI우선순위에명시. 어느후보원문이든손상시해당비교새판단0·이력이전상태보존. 손상후보제외우회없음 |
| P2-6 보고 불가 축 | 채택. 축별가능/불가/미확인을G-Pidentity에결합. 불가+명시값미리보기차단·값보존·정확UTF8비교/별칭변환0. 실제G-P해제아님 |

- 비차단 권고 중 문구 중복·UNKNOWN 우선 카운터·drawer 초기 인용 위치·content 크기/세로 접는 순서·좁은 목록 overlay·기존1100폭 회귀·판단 append/Quit 집계만 명확히 했다. 모델/권한/제품 범위를 넓히지 않았다. 기존 정적 SVG/PNG/HTML은v2 시각 자료이며 v3 동작을 입증하지 않는다.
- v3 첫 패킷 `6d3323ba-fdb2-44b8-8f46-7abca2591b32`는 전송 전3번째부분의12000자절단을 발견해 **모델실행0으로 취소**했다. 같은 원문을10451/10451/10450자로 균등 재분할해 재결합 일치·절단0·instructions0을 확인했다. 새 설계31352자+반영/최소계약1850자만 전송한다.
- 실제 v3 Bridge `67f6592e-c9f7-4414-b0e0-4499d4becd6c` claimed, 동일store `/tmp/ploc-happy-ui-review-store`. `/tmp/ploc-happy-ui-review-v3/`·prompt와wrapper는v2와같은구독/기본모델/xhigh1turn/도구0설정이며입출력경로만v3다. 결과 대기 중이고 제품 소스는 아직 수정하지 않았다.

### v3 실제 완료와 비차단 정리

- [v3 원문](happy-comparison-ui-ux-claude-v3-review.md): **PASS·필수7건 닫힘·구현 착수 차단 없음**, exit0/is_error=false·1turn·기본 `claude-opus-5-5`/xhigh·tool0/MCP0/skills0·223.564초. Bridge `67f6592e-c9f7-4414-b0e0-4499d4becd6c` completed다. 위 claimed/대기는 완료 전 이력이다.
- P3는 착수 차단이 아니며 원 계약과 대조해 한 줄씩 정리했다. 전체 detail fallback은 후보 전환 단일 열, G-P는 해당 attempt 당시 identity, 같은 commandID 조회/재제출은 잠긴 drift payload 유지(자동 재제출0), providerDefault 보고 가능성 미확인과 명시값을 분리했다. 이번 owner의 child/append만 Quit drain 소유 대상으로 하고 복원 UNKNOWN은 새 실행 차단/자동 kill0을 유지한다.
- F의 형식상 유효한 claim은 읽기 전용·usable 아님/체크 비활성, 초안 key는 (창, 비교ID), v2 정적 시각 자료보다 최신 본문 우선도 명시했다. 제품/G-P/사용성 통과 판정은 아니다. 이 문구 정리를 이유로 추가 모델 호출을 만들지 않았다.

## 설계 검증의 실제 결과

- 문서9개·로컬 링크329개·Markdown anchor60개 누락/불일치0·줄끝 공백0을1차 검토 전 확인했다. 원 Happy3문서+기술 계획의 시작 hash 유지도 확인했다. 이후 추가 원문/수정의 최종 링크/ctx 검사는 인계 직전 갱신한다.
- HTML66 IDs 중복0·label/ARIA 참조 누락0·JS literal ID 참조 누락0·외부 resource0. `node --check` exit0. 렌더링/클릭 시험 결과로 표현하지 않는다.
- v2 SVG3개 XML 정상·화면 밖 텍스트0, 대표1320×860/좁은1100×740/스크롤형 미리보기1320×960. PNG를 실제 열어 시각 확인했다. 상태 표49개 대칭 일치 검사는 문서 검사이며 제품 회귀 테스트가 아니다.
- `git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`를 실제 실행했다. 최종 결과는 아래 인계 기록에서 갱신한다. `swift test`/앱 build/제품 Python/native·사용성은 아직 미실행이다.

## 제품 구현·합성 검증

최신 완료 범위는 아래 T8/T7 결과다. 이후 T0~T6와 과거 인계 문구는 단계별 이력이며, 어느 합성 결과도 설치 CLI 지원/실제 모델 비교의 검증을 뜻하지 않는다.

### T8 최종 합성 통합·문서·롤백 점검 — 완료 (2026-10-30)

| 실제 실행 | 결과 | 로그 |
|---|---|---|
| 전체 `swift-check test` 기본 동시 실행 | 523개 집계·17 issues·exit1·76.215초 | `/tmp/ploc-comparison-t8-swift-full.log` |
| `swift-check test --no-parallel` 부하 분리 | 521 PASS·실제CLI2 SKIP·실패0·exit0·278.925초 | `/tmp/ploc-comparison-t8-swift-serial.log` |
| 전체 순차 회귀 `swift-check test --no-parallel`(마지막 파일 찾기 진입 UI 전) | **521 PASS·실제CLI2 SKIP·실패0·exit0·292.292초** | `/tmp/ploc-comparison-t8-swift-final.log` |
| 마지막 파일 찾기 진입 UI 뒤 `swift-check test --filter ComparisonWorkspaceTests` | 18 PASS·실패0·exit0·10.269초 | `/tmp/ploc-comparison-t8-workspace-final.log` |
| `bash scripts/build-macos.sh` | release 3제품·앱/helper ad-hoc 서명·strict 검증 exit0 | `/tmp/ploc-comparison-t8-build-final2.log` |
| 새 빈 root `nativeReadOnlyFixture` 실제 export | 1 PASS·exit0·0.838초 | `/tmp/ploc-comparison-t8-corrupt-fixture.log` |

- 전체523개는 기존416개+비교107개 집계다. 최종 비교107개에는 Input/Models/Response/Citation/Source/Store/Engine/Provider/Lifecycle/Workspace가 모두 포함된다. parameterized scenario는 해당 test의 인자로 실행되며 별도 test 수로 더하지 않았다. skip2는 기존 `LiveCLITests`의 실제 구독 CLI opt-in OFF다. Python/Android·USB·별도 G6 실기는 이번 변경 대상이 아니므로 실행하지 않았다. root Swift의 연결/PairingCore 합성 회귀를 실제 모바일 검증으로 세지 않는다.
- 기본 동시 실행에서는 기존 output p95(250ms) 기준 초과, child/drain·pipe 대기 초과, DB 교체 거절 기대, 새 비교 합성 상태 대기가 함께 실패했다. 같은 코드/기준의 순차 전체2회에서 재현되지 않았다. [Swift Testing 공식 문서](https://developer.apple.com/documentation/testing/parallelization)의 `--no-parallel`로 실행 부하를 분리했으며 제품 timeout·테스트 기대치·build/CI를 완화하지 않았다. **기본 동시 실행은 통과로 보고하지 않는다.** 각 실패의 세부 원인과 병렬 안정성은 후속이며 단순 재시도로 없던 실패로 만들지 않는다.
- 검증 wrapper `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`는 기존 pinned dependency/cache·scratch와 live opt-in OFF를 고정했다. sandbox 내부의 GUI 시작 exit134/boot identity·중첩 sandbox 차이는 허용된 sandbox 밖의 합성 실행으로 분리했다. 제품/공유 스크립트/권한 정책을 바꾸지 않았다. 최종 build는 private `bin/swift` wrapper와 `PLOC_SWIFT_SCRATCH_PATH`만 지정해 기존 스크립트 그대로 실행했다.
- §9 matrix의 입력/형식/byte 인용·위치/실행 실패/경합/저장 cut/UNKNOWN 복구/판단·Quit는 위 전체 회귀에 포함된다. 현재 설치 provider는 not-proven이며 사전 validate 실패 시 탐색·prepare·양쪽 prompt0이다. synthetic-v1 child의 검증을 설치 CLI의 tool0/빈 cwd/managed 지침/모델 적용 증거로 해석하지 않는다.
- native의 실제 범위와 미검증은 아래 T7에 기록했다. 원문 검색·긴 인용/이력·큰 글씨·읽기 전용 Quit를 확인했으며 정상 fixture56개 파일의 해시는 화면 조작 전후 같았다. owner identity를 보존하지 않는 단순 폴더 복사는 열기 단계에서 거절됐고 자동 초기화/metadata 우회0·Quit exit0이었다. 원문 hash 손상은 별도 새 exporter root `/private/tmp/ploc-comparison-ui.hQTj1B`에서 확인했다. metadata 목록4개·이력12건은 남고 손상 원문/입력 열기와 새 판단은 차단됐다. 읽기 전용 Quit exit0이며 의도한 손상 뒤56개 파일의 해시도 UI 조작 전후 같다. 단순 복사 거절 root 역시56개 파일 변경0이다. 정확한 대표 창 크기/VoiceOver·고대비/사용자 U1~U9 비율, native 실행·취소/판단 저장의 모든 조작을 완료했다고 확대하지 않는다.
- README에 실제 진입·상한·미리보기/실제 실행 차단·원문/판단·복구·읽기 전용 fixture/큰 글씨 명령을 추가했다. §10 수용 기준은 **무모델 계약** 범위에서 충족한다. 실제 모델 호출2개나 가치 실험을 했다는 뜻이 아니다.
- 롤백은 **코드 경계 검사+read-only 무변경 확인**이다. 비교 owner/영역 연결을 제외하면 기존 SQLite/task journal/wire에 비교 import 경로가 없고 새 `Comparisons/`만 보존된다. 직접 소유 child·미확인 append는 Quit drain/저장 확인을 거쳐야 하며, 삭제/강제 kill/실제 이전 바이너리 배포 롤백은 수행하지 않았다. 기존 launcher/C·lease·journal·wire·mobile/build/CI 파일을 수정하지 않았다.
- 단계별 hash baseline25개 중21개 유지·이번 의도한 Desktop App/Model/View/WorkspaceTests4개만 변경했다. 보호 모바일/G6 10개 변경0이다. 실제 Git commit/push/PR·계정/서비스/OS/비용·모델·개인 원문/DB 접근은0이다.

- 마무리 검사: README/계획/UI설계/검증/맥락7문서의 로컬 링크400개·Markdown anchor78개 누락/불일치0. `git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status` exit0이다. 최신 Desktop4개 hash는 `/tmp/ploc-comparison-t8-hashes.json`에 보존했다. 마지막 파일 찾기 연결 이후 제품 소스 변경0이며, 현재 브랜치 `feat/codex-collection-probe`와 미커밋 상태를 유지했다.

### T7 잔여 읽기·키보드·인용 UX — 완료 (2026-10-30)

- `ComparisonWorkspaceModel`이 비교별 보기/활성 후보/후보별·위치순 읽기 anchor/근거 높이를 보관한다. 영역에서 View가 없어져도 app owner의 상태는 유지한다. 이전 View의 늦은 위치 저장은 캡처한 원래 comparisonID에만 적용한다. 새 store/provider를 열거나 판단 command를 만들지 않는다.
- `⌥1/⌥2`는 보이는 비교 창의 local event monitor만 사용하며 편집 가능한 텍스트와 sheet에서는 후보를 바꾸지 않는다. View 해제 시 monitor도 제거한다. 원문과 인용의 저장 파일 찾기는 같은 읽기 전용 `NSTextView` plain text/기본 찾기 막대를 재사용한다. 인용의 `⌘F`는 검증된 저장 파일 전체 viewer를 열며 source 경로를 다시 읽지 않는다. `⌘F`가 검색 필드에 focus를 주며 실제 일치 위치·이전/다음으로 이동한다. 줄바꿈/공백 표시와 원래 텍스트 복사는 별도다. 잘못된 UTF-8은 대체 문자 표시를 알리고 원문 bytes 보존·텍스트 복사 차단을 명시한다.
- 인용은 이전/다음·현재 위치/전체 수·줄바꿈·원래 줄 번호·전후5줄/전체 파일을 제공한다. 열 때 제목, 닫을 때 해당 인용 버튼으로 focus를 옮긴다. 넓은 drawer는 drag/키보드 접근 가능한 높이 버튼으로 조절하며 주장 영역 min200pt를 둔다. 결과 header와 후보 요약/근거 상세는 접을 수 있다. 위치순은 그룹행 단일 scroll이며 같은 위치를 추가 인용으로 참조한 다른 claim도 열 수 있다.
- TDD: reading state와 편집 중 단축키 제외 API 부재를 먼저 확인했다(`/tmp/ploc-comparison-t7-{ux,keyboard}-red.log`). 초기2개 GREEN 뒤 전체 Workspace **18개 exit0·11.344초**(`/tmp/ploc-comparison-t7-ux-suite2.log`). native에서 발견한 plain 행의 빈 클릭 영역·중첩 scroll target의 복원 실패·버튼 focus 부재를 대조해, 전체 행 hit 영역/명시 ScrollView 목록·기존 Conversation reader와 같은 단일 target layout+명시 복원·명시 focusable 버튼으로 수정했다. 제품 timeout/저장/실행 계약은 변경하지 않았다. 마지막 파일 찾기 진입 연결은 같은 viewer 재사용으로 한정했고, 이후 Workspace18개 exit0·10.269초와 release build/서명·native 검색을 재확인했다.
- richer exporter는 새 빈 private root에 정상/결과1개/resolved UNKNOWN/형식 위반 **4개 기록**, 저장 코드160줄(15,649 bytes), 후보별 claim16개, 원문 약14 KiB, 각 판단 이력12건을 생성한다. rich fixture 검사+명시 export **2개 exit0·2.059초**(`/tmp/ploc-comparison-t8-rich-fixture.log`). 기본 테스트에서 export env 두 개가 없으면 보존 효과0이며 기존 경로/권한/symlink 거절을 유지한다.
- native는 signed release와 private root `/private/tmp/ploc-comparison-ui.qkNXBS`의 `--comparison-read-only`로 실행했다. 좁은/넓은 layout, 행 전체 클릭, ⌥ 후보 전환, 독립 후보 scroll, 기록 재선택 뒤 읽던 주장으로 복원(스크롤 비율 약0.370→0.373, 행 anchor 기준), 위치순 단일 scroll/좌우 시작 정렬, drawer 높이 버튼, 인용 전후 줄·이전/다음, Esc 뒤 해당 인용 focus, 전체 원문 ⌘F→`c16` 검색·실제 하단 일치/다음 이동, 마지막 파일 찾기 UI 연결 뒤 인용 ⌘F→저장 파일 전체의 검색 필드 입력→`160` 1건/실제 마지막 줄 이동·Esc로 인용 복귀, 긴 판단 이력12건 끝까지 scroll, 형식 위반·결과1개·UNKNOWN 구분과 정상 Quit를 AX/화면으로 확인했다. 정밀한1320×860/1100×740 resize 수치는 확정하지 않았다.
- 읽기 전용의 `--comparison-ui-large-text`로 본문14→28pt·코드13→26pt를 주입했다. 큰 글씨 기록 선택·긴 주장·인용 sheet의 줄바꿈/제어·저장 줄·닫은 뒤 focus·정상 Quit를 확인했다. OS 설정/새 사용자 설정은 추가하지 않았다. 이 시험이 VoiceOver/고대비/모든 OS·기기/사용자4~5명 U1~U9 측정 통과를 뜻하지 않는다.
- active 취소/timeout·저장 실패/판단 접수 미확인·Quit 실패는 합성 engine/provider/lifecycle와 injected Workspace 회귀의 검증이다. read-only native 화면에서 실제 프로세스를 실행하거나 판단 append를 했다고 기록하지 않는다. 설치 CLI/auth/모델·개인 DB·기기/USB·Git 게시는0이다.

### T7 주요 UI·owner·실제 drift — 구현/집중 검증, 잔여 UX·native 확인 대기 (2026-10-30)

- 신규 `ComparisonWorkspaceModel.swift`/`ComparisonWorkspaceView.swift`와 Source/Lifecycle/Workspace 테스트3개. 기존 비교 `ComparisonInput`의 private Git/파일 helper를 재사용해 metadata catalog와 HEAD/선택 bytes·mode 관측을 추가했다. source 관측 실패·symlink·읽기 중 변경은 unavailable이며 stored bundle을 대체하지 않는다. 기본 engine의 preview/start/terminal/decide에서 실제 관측을 연결했다. 새 start의 suspension 뒤 receipt/closing/busy/input을 다시 검사하고 parentComparisonID를 보존한다.
- `PlocDesktopApp`에서 app 수명 owner1개·비교 영역·1240pt 미만 영역 menu·4 owner의 Quit 모두 시도 합산을 연결했다. `--comparison-read-only`는 저장된 비교만 복원하며 start/판단/source 관측과 일반 owner 자동 load를 하지 않는다. 없던 sidecar는 새 비교 준비 전 생성하지 않으며, 반복 복원/영역 전환의 중복 engine·새 provider 생성은 없다. view는 engine projection만 사용한다.
- 입력/명시 선택/시간→불변 미리보기→차단된 설치 provider→저장 원문/claim·기계적 위치 정렬→사람 판단/이력을 연결했다. source 폴더/ref 편집 뒤 catalog/선택 재확인, 입력/설정 편집 뒤 preview/전송 확인 무효화, 판단 기본 무선택·이유/claim target/hash·판단 변경 이력을 유지한다. 실제 모델/effort 보고 미확인·누락 usage를 unknown으로 표시한다. 현재 checkout/모델 path/link를 viewer가 자동 열지 않는다.
- TDD: Source 신규 API 부재 compile RED→3 GREEN. UI 신규 API 부재 compile RED→기본 UI/Lifecycle 통과 후, receipt 존재만으로 초안 잠금을 푸는 assertion RED(`/tmp/ploc-comparison-t7-receipt-red.log`)→storage 상태 재확인, 손상 read-only Quit RED(`/tmp/ploc-comparison-t7-readonly-red.log`)→무효과 owner 종료 허용, artifact 손상으로 목록 전체0 RED(`/tmp/ploc-comparison-t7-corrupt-red.log`)→검증 control metadata 열람, 선택 로딩 중 이전 상세 잔존 RED(`/tmp/ploc-comparison-t7-selection-red.log`)→상세 비우기/세대 검사, 미저장 입력 이동 RED(`/tmp/ploc-comparison-t7-draft-red.log`)→입력 baseline/명시 discard로 보완했다. 미확인 접수는 payload/ID를 잠그고 같은 ID 조회만 하며 저장만 재시도는 prompt0이다.
- 초기 UI fixture의 `corrupt`는 Foundation이 생성 전 temp URL을 `/var` alias로 바꾸는 원인으로 재현했다. 기존 `RuntimePath.canonical` 패턴으로 fixture를 수정했고 store의 inode/경로 검사는 완화하지 않았다. 새 API/테스트 외 진단 print를 제거했다. export root URL equality는 directory URL flag 차이로 실패해 실제 path를 비교하도록 테스트만 고쳤다.
- `ComparisonStore.metadata`는 기존 `readControl(verifyArtifacts:false)`를 쓰는 작은 진입점이다. 손상 artifact를 usable 근거로 승격하지 않는다. UI는 목록/오류만 보존하며 정상 검증되지 않은 bytes/새 판단을 차단한다. source 관측 중인 판단 append도 engine Quit에 포함하며 closing 뒤 새 판단 append0이다. read-only의 기존 손상은 이번 owner의 미확인 쓰기가 아니므로 안전하게 종료할 수 있다.
- 최종 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter 'Comparison(Input|Models|Response|Citation|Source|Store|Engine|Provider|Lifecycle|Workspace)Tests'`: **104개·실패0·exit0·28.807초**, `/tmp/ploc-comparison-t7-final2.log`. 새 Source3/Lifecycle3/Workspace15와 기존83개다. exporter method는 두 env 없으면 효과0인 테스트로 포함돼 있으며 native UI 통과 수가 아니다. 첫 합동101개도 exit0·28.515초였고 추가 경계 회귀 뒤104개를 확인했다. allowlist 실제 합성 child/boot identity는 허용된 sandbox 밖, pinned cache/live opt-in OFF다.
- 기존 계획의 `WorkspaceNavigationTests|WorkspaceGuidanceTests|ConnectedWorkspaceTests|ParallelWorkspaceTests|CLIExecutionBoundaryTests` filter: **39개 exit0·12.944초**, `/tmp/ploc-comparison-t7-regressions.log`. 함수명 filter 추가 실행 **37개 exit0·12.231초**, `/tmp/ploc-comparison-t7-regressions-final.log`는 앞39개의 부분집합이다. 보호 모바일/G6 파일의 새 시험·기기/USB 실행은 하지 않았다. 기존 `ParallelWorkspaceTests`의 불필요한 try warning은 그대로다.
- 실제 두 env를 지정한 `nativeReadOnlyFixture` **1개 exit0·0.616초**, `/tmp/ploc-comparison-t7-native-fixture.log`. 빈 private `/private/tmp/ploc-comparison-ui.3rOUpO`에 comparable/degraded/resolved UNKNOWN3개를 보존했다. nonempty·임의 root·symlink export 거절을 검사했다. **앱 launch/화면 조작은 아직0**이며 fixture의 작은 원문/claim1개/판단이력0은 T8의 long·이력 fixture를 대신하지 않는다. 새 richer fixture가 필요하면 exporter를 보완하고 새 빈 root를 사용한다.
- 단계별 최신 baseline29개 중26개 hash 유지·의도한 Input/Engine/Store3개만 변경, 보호 모바일/G6 10개 변경0이다. 이번 소스/테스트9개 hash는 `/tmp/ploc-comparison-t7-hashes.json`이다. 기존 provider/launcher/C·배타 lease/journal/wire/mobile/build/CI는 그대로다. `git diff --check`·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status` exit0을 확인했다.
- 인계 직전 맥락/검증4문서의 로컬 링크319개·Markdown anchor73개 누락/불일치0, 이번9개 소스/테스트와 보호10개 hash 변경0이다. `git diff --check`·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status` exit0을 재확인했다. 이후 소스 변경0이며 새 채팅 생성 뒤 원 채팅은 파일 편집을 멈춘다.
- **미완료:** 설계의 ⌥1/⌥2·원문 ⌘F focus/검색 이동, 영역 재진입의 보기/후보별 읽던 위치, 인용 focus 복귀/이전·다음·높이/compact header·주장 최소높이와 큰 글씨200%/긴 원문/이력 fixture·실제 native 조작. 다음 채팅에서 이 T7 잔여를 먼저 마치고 T8 전체 Swift/build·README/최종 수용·롤백을 완료한다. 설치 CLI G-P/빈 cwd 증거·실제 모델/개인 자료·모바일/OS/비용/Git 보류는 유지한다.

### T6 비교 전용 provider·G-P 차단 — 완료 (2026-10-30)

- 신규 `ComparisonLaunchPolicy.swift`·`ComparisonCodexExecution.swift`·`ComparisonClaudeExecution.swift`·`ComparisonProtocolCandidate.swift`·`ComparisonProviderTests.swift`. 수정은 T5의 `ComparisonEngine.swift`·`ComparisonExecution.swift`·`ComparisonStore.swift`뿐이다. Core/T1~T3·기존 provider/registration/launcher/C·wire/journal/mobile/build/CI는 그대로다.
- **지원 dialect는 `comparison-synthetic-v1`뿐**이다. installed 정책은 `not-proven`으로 검사 즉시 거절하며 탐색/prepare/prompt0이다. 기본 engine이 새 closed factory를 사용한다. synthetic 정책도 XCTest/정확 TaskLocal executable+launcher allowlist를 요구하고 version·실행 파일 inode/hash·private cwd identity·safe config/tool 집합/MCP/hooks/자동 지침·사전 증거를 재검사한다. 설치 CLI의 사전 attestation API를 만들거나 있다고 가정하지 않았다. 실제 인자/config 강제력은 여전히 G-P 미검증이다.
- 합성 argv/env/cwd/prompt를 실제 자식이 기록했다. 양쪽 prompt bytes 동일·source root/형제 출력의 envelope 전달0·각1turn·중복 commandID 추가실행0을 검사했다. 기존 `prepareSynthetic`은 실행 파일이 cwd 내부에 있어야 하므로 **fixture cwd에는 `provider.py`만 둔다**. 이를 설치 CLI의 빈 cwd/권한 증거로 해석하지 않는다. `/usr/bin/python3` shim이 추가하는 제한된 toolchain 환경 외 account/agent 변수는 없다. 이 제약 때문에 기존 launcher/등록/C 경계를 넓히지 않았다.
- Codex는 정확 thread/turn과 최종 assistant reset·완료를 검사하고 Claude는 새 session·assistant/result의 정확 message/text·success/is_error 경계를 검사한다. 알려지지 않은 event/field·중복 decoded/escaped JSON key·금지 tool/입력/followup·다른 session/turn·부분 line·출력 상한은 중단/실패 또는 UNKNOWN이다. 응답 누락/exit0은 완성 응답이 아니다. 명시 선택의 실제 보고 누락/불일치는 usable에서 제외하고 사전 선택 증거로 대체하지 않는다. tool 이벤트 관찰을 실행0의 사전 증명으로 쓰지 않는다.
- `finalizeEvidence(...)`는 기존 private 파일 helper/원자 control 경로를 재사용한다. allowlist enum event·session/turn·선택적 token usage·monotonic duration만 `protocol.jsonl`에 저장한다. auth/stderr/임의 provider metadata는 저장하지 않는다. strict parser와 불변 입력으로 생성한 `claims.json`에는 response hash와 로컬 인용 검사가 묶인다. optional artifact hash로 T4/T5 기록을 읽을 수 있고 새 artifact도 quota/hash/readback/orphan/sticky 오류 계약을 따른다. 누락 usage/시간은 unknown이며 새 모델 호출로 보정하지 않는다.
- TDD: API 부재 compile RED(`/tmp/ploc-comparison-t6-red.log`)→기본7개 GREEN. 실제 합성 child의 metadata 미연결 assertion RED(`/tmp/ploc-comparison-t6-process-red2.log`)→engine 저장 연결 GREEN. 예상 밖 tool 필드 RED(`/tmp/ploc-comparison-t6-fields-red.log`)·중복 key RED(`/tmp/ploc-comparison-t6-duplicate-red.log`)·Unicode 정규화로 다른 세션을 같은 것으로 보던 RED(`/tmp/ploc-comparison-t6-ids-red.log`)→strict allowlist/중복 검사/Data 비교 GREEN이다. 초기 fixture의 prompt key 오타·cwd 범위 오류와 sandbox/환경 차이는 제품 결함 재현과 구분해 바로잡았다.
- provider14개 test method 안에 실제 합성 process 실패10조건(tool/최종 누락/선택 불일치·누락/부분/다른 thread/unknown/auth/limit/nonzero)과 artifact 저장 fault5지점(afterArtifactSync/beforeControlRename/afterControlRename/beforeDirectorySync/readback)을 포함한다. 정상 형제 후보 보존·재시도 prompt0·원문/metadata 변조 거절을 확인했다. 최초 집중82개 동시 실행에서는 새 process matrix의 5초 테스트 대기7건이 실패했다. `systematic-debugging`으로 개별 통과/동시 지연·기존 serialized suite 패턴을 대조하고 **새 provider suite만 serialized**로 바꾼 뒤 전체 집중83개를 통과했다. 제품 timeout은 바꾸지 않았다.
- 최종 command: `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter 'Comparison(Input|Models|Response|Citation|Store|Engine|Provider)Tests'`: **83개·실패0·exit0·27.081초**, `/tmp/ploc-comparison-t6-final.log`. 기존 `CodexAdapterTests|ClaudePTYTests|RegisteredProcessTests|RegisteredManifestTests|CommandExecutionPolicyTests`: **30개·실패0·exit0·9.587초**, `/tmp/ploc-comparison-t6-regressions.log`. actual synthetic boot/READY 관측은 허용된 sandbox 밖에서 했으며 wrapper는 pinned dependency/cache·live opt-in OFF다. 실제 CLI/auth/model/mobile suite가 아니다.
- 최신 단계별 hash를 기준으로 보호 모바일/G6 10개·Core8개·기존 Store/Engine 테스트/fixture3개, **보존21개 변경0**이다. T6 소스8개 hash는 `/tmp/ploc-comparison-t6-hashes.json`에 보관했다. Happy/context6문서의 로컬 링크357개·Markdown anchor74개 누락/불일치0, `git diff --check`·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status` exit0이다. **T7의 UI/projection·실제 source HEAD/선택 경로 drift·사람 판단/Quit/read-only native, T8의 전체 Swift/build/README/롤백은 아직 없다.** 기본 drift observer는 여전히 unavailable이다. 실제 G-P/모델·개인 자료·기기/USB·계정/서비스/OS/비용·배포·Git 보류는 유지한다.

### T5 비교 엔진·취소·재시작 — 완료 (2026-10-30)

- 신규 `ComparisonEngine.swift` actor와 `ComparisonExecution.swift` 비교 전용 factory/handle 계약, `ComparisonEngineTests.swift`·`ComparisonFixture.swift`를 추가했다. 기존 task/wire/provider/launcher/C는 수정하지 않았다. `ComparisonStore.swift`에는 optional 프로세스 근거와 `commitLaunchIntent`만 추가해 기존 descriptor·원자 control·hash/권한 helper를 재사용했다. 저장된 PID는 재시작 kill 권한이 아니다.
- preview/start/cancel/decide/queryReceipt/state/recover/retryStorageOnly/prepareToQuit를 구현했다. 양쪽 static gate→각 READY→identity/launchIntent 저장→최종 검사→동기 GO→양쪽 사전 attestation→promptIntent→각 prompt1회 순서다. 같은 commandID/같은 payload는 receipt만 조회하고, 다른 payload는 conflict다. prompt write 불확실성은 해당 후보 UNKNOWN으로 보존하며 형제 후보는 계속한다. 양쪽 사전 gate 실패는 prompt0이다. 기본 factory는 실행 불가이며 설치 CLI를 탐색하지 않는다.
- 원문 append/최종 응답·strict parse는 기존 store/Core를 재사용한다. slot/attempt/generation이 다른 callback과 종료 후 늦은 출력은 반영하지 않는다. 결과는 group 부재/transport 수거 뒤에만 usable이다. 취소가 먼저 접수되면 뒤늦은 final 원문은 보존해도 취소 상태를 유지한다. timeout/최초 실패 사유를 수거 오류가 덮지 않고, 취소 뒤 transport 오류로 provider 실패를 새로 만들지 않는다.
- monotonic wall deadline과 준비/handshake15초, 전체/개별 취소, 양쪽 drain 시도를 구현했다. 한 handle 수거 대기 중에도 다른 handle의 수거를 시도한다. 아직 반환되지 않은 prepare/prompt/collector가 있거나 이번 owner의 자식 수거/저장이 미확인이면 Quit=false다. 재시작 UNKNOWN은 자동 signal/prepare/GO/prompt0이며 이전 owner process는 관측만 한다. identity 없는 preparing은 부재가 아니고, queued/notDispatched만 미준비 근거로 해석한다. 이전 비교의 deadline은 다음 비교 기록을 바꾸지 않는다.
- 판단은 상태/revision/input/raw hash/정확 attempt·output hash·claimID와 이유/이력/supersedes를 검사한다. 저장 직전 drift observer를 다시 호출하고 await 뒤 revision/hash/closing을 재검사한다. changed/unavailable의 채택 확인이 없으면 receipt/판단 append0이다. 현재 기본 source observer는 **unavailable**이며 실제 HEAD/선택 파일 관측은 T7 연결 대상으로 남겼다. 사전 selection 증거와 실제 응답 보고를 분리했고, 명시 모델의 실제 보고 누락은 usable이 아니다. 판단 저장 실패의 disk-only retry는 같은 ID/판단만 commit하며 prompt를 재전송하지 않는다.
- TDD: API 부재 compile RED(`/tmp/ploc-comparison-t5-red.log`)→기본6개 중 timeout 사유 덮어쓰기 assertion RED→6 GREEN. 수거 전 usable·read-only 재조회·사전 명시값 미확인·순차 Quit drain·형제 중단/전송 불확실·준비 중 조기 취소 완료·준비 identity 부재·이전 deadline·실제 보고 누락·취소 뒤 오류의 assertion RED를 각각 확인하고 수정했다. `/tmp/ploc-comparison-t5-{boundary,gate,drain,delivery,prepare,deadline,effective,late-error}-red.log`에 근거가 있다. 판단 API 부재 RED와 exact target/hash·저장만 재시도도 검사했다.
- 실제 allowlist 자식2개는 sandbox 안에서 `kern.bootsessionuuid` 조회 거절로 실패했다(`/tmp/ploc-comparison-t5-owned-diagnostic.log`). 제품 경계를 완화하지 않고 허용된 sandbox 밖 동일 무모델 fixture로 READY 취소/GO 후 중단·PID/PGID 부재·FD0을 확인했다. `CommandExecutionPolicy`의 exact fixture/launcher 경로 TaskLocal만 사용했다. 설치 CLI/auth/모델·기기 호출이 아니다.
- 최종 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter 'Comparison(Input|Models|Response|Citation|Store|Engine)Tests'`: **69개·실패0·exit0·9.432초**(`/tmp/ploc-comparison-t5-final.log`). engine29+Core/sidecar40이다. 첫 합동69 실행에서2개 테스트가 terminal 상태와 owner drain 완료를 동일시해 실패했고, 실제 drain 완료를 기다리도록 테스트를 고친 뒤 최종 통과했다. 제품의 미수거 Quit 차단은 유지했다.
- 기존 `RegisteredManifestTests|RuntimeLocalWorkspaceTests|RuntimeConnectionLeaseTests|CommandExecutionPolicyTests`: 같은 wrapper/live opt-in OFF·허용된 sandbox 밖에서 **15개·실패0·exit0·1.472초**(`/tmp/ploc-comparison-t5-regressions.log`). 전체 Swift/build/native는 T8에서 새로 수행한다. 보호 모바일/G6 10개와 T1 2개 hash 변경0이며 T4 4개 중 의도한 store1개만 변경했다. 새5개 파일 hash는 `/tmp/ploc-comparison-t5-hashes.json`에 보존한다.
- 다음 T6는 비교 전용 Codex/Claude protocol fixture·G-P fail-closed·allowlist protocol/claims/usage 근거 저장이다. 현재 `protocol.jsonl`/`claims.json` 저장 API는 아직 없고 source drift 실제 관측과 `--comparison-read-only` native 시작 옵션/화면은 T7 미구현이다. 이번 read-only store/engine 테스트를 native UI 확인으로 표시하지 않는다. 긴 구현 경계에서 새 local/xhigh 채팅으로 최소 인계하며 원 채팅은 생성 후 편집을 멈춘다.
- T5 인계 직전: 맥락/Happy 문서13개·링크403개 중 로컬378개·Markdown anchor71개 누락/불일치0, 보존 원문 이외 줄끝 공백0이다. 보호10개/T1 2개 hash 변경0·T4의 의도한 store1개 이외 변경0을 재확인했고, `git diff --check`·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status` exit0이다. 새/수정5개 hash를 기록했으며 현재 branch/미커밋 파일을 보존했다.

### T4 별도 sidecar·receipt·원문 보존 — 완료 (2026-10-30)

- 신규 `ComparisonStore.swift`/`ComparisonStoreTests.swift`: 동기 mutex로 직렬화한 별도 writer·lifetime lease·owner/path/device/inode·0700/0600·NOFOLLOW/일반 파일/link count1 검사, bounded frame `(sequence, byteLength, SHA256, bytes)` append와 fsync, 최종 응답 hash/길이, 원자 control 교체/부모 fsync/readback, revision·receipt·판단 이력 보존을 구현했다. 기존 RuntimeStoragePolicy의64 KiB 상한·기존 DB/journal/schema·launcher/C·모바일 파일은 변경하지 않았다. 새 저장소의 부모 폴더는 호출자가 준비하며 기존 owner/version을 자동 덮어쓰지 않는다.
- `PreparedComparisonInput.load(from:)`/`copy(to:)`는 기존 private manifest·blob·줄/hash 검증을 재사용한다. 원본 프로젝트를 지운 뒤에도 저장 입력을 검증하고, 기존 대상/손상 prompt를 거절한다. 이 진입점과 신규 회귀 때문에 T2 input 소스/테스트2개만 변경했으며 parser/인용/T1은 그대로다.
- 제어256 KiB·96일반+32취소 receipt·판단32/이유4 KiB·128비교/256 MiB·제어8 MiB/새 비교8 MiB 여유를 검사한다. 원문1 MiB/chunk32 KiB 외에 frame 파일2 MiB/최대16384 frame을 적용해 framing overhead도 새 비교 보존 예산 안에 둔다. 초과 시 자르지 않고 거절하며 자동 삭제/입력 대체0이다.
- 저장 실패는 sticky storageBlocked다. 디스크만 재시도할 때 원래 pending control·receipt와 이전 control hash를 대조한다. rename 뒤 불확실성은 같은 기록 readback/부모 sync로 조사하고, 이미 fsync한 원문을 다시 append하지 않는다. tail/final orphan은 표시만 하며 자동 채택/삭제하지 않는다. 새 비교에서도 전역 commandID 중복을 거절한다. 손상 raw/입력은 새 쓰기를 차단하며 receipt metadata 조회와 별개다.
- TDD 실제: bundle 신규 API 부재 compile RED(`/tmp/ploc-comparison-t4-bundle-red.log`)→입력11개 GREEN. store API 부재 compile RED(`/tmp/ploc-comparison-t4-red.log`)→초기8개 GREEN. 첫 실행의8개 `corrupt`는 Foundation 표준화가 `/private/var`를 `/var` symlink로 바꾸는 원인을 진단하고 실제 경로 component 검사로 해결했다. 진단 print는 제거했다.
- 경계 assertion RED3개/7 issues(`/tmp/ploc-comparison-t4-boundary-red.log`): 부모 폴더 교체 시 다른 폴더에 control을 쓰는 문제, 같은 revision 외부 변경 덮어쓰기, control quota 실패/재시도의 차단 누락을 재현했다. descriptor 기반 openat/renameat·inode 재확인, 이전 control hash, quota 재검사/sticky health로11개 GREEN(`/tmp/ploc-comparison-t4-boundary-green.log`)을 확인했다. 새 비교 commandID 중복의 assertion RED1개/2 issues(`/tmp/ploc-comparison-t4-receipt-red.log`)→초기 저장 전 중복 검사로 해결했다.
- 최종 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter 'Comparison(Input|Models|Response|Citation|Store)Tests'`: **40개 통과·실패0·exit0·2.841초**(`/tmp/ploc-comparison-t4-final.log`). 신규 store13개·입력11개·기존 모델/응답/인용16개다. 개인/legacy DB는 합성 sentinel만 사용했고 ENOSPC는 fault 주입이며 실제 디스크를 채우지 않았다.
- 기존 `RegisteredManifestTests|RuntimeLocalWorkspaceTests|RuntimeConnectionLeaseTests`: 부팅 identity/등록 launcher 검증이 있어 허용된 sandbox 밖 동일 wrapper/live opt-in OFF로 **13개 통과·실패0·exit0·1.527초**(`/tmp/ploc-comparison-t4-regressions.log`). 설치 CLI·모델·기기 호출이 아니다.
- 보호 모바일/G6 10개·T1 2개 hash 변경0, T2/T3 6개 중 의도한 input/load-copy 소스·테스트2개만 변경했다. 신규/수정4개 hash는 `/tmp/ploc-comparison-t4-hashes.json`에 저장했다. T5 engine/취소/UNKNOWN·실제 allowlist 합성 child, T6 adapter/G-P 차단, T7 UI/판단/Quit/read-only native, T8 전체 검증은 아직 없다. 과거 baseline416/T1~T3 결과를 최종 검증으로 재사용하지 않는다.
- T4 인계 직전: Happy/context 문서12개·로컬 링크371개·Markdown anchor68개 누락/불일치0, 보존한 v2 원문 이외 줄끝 공백0이다. 보호10개/T1 2개/T4 4개 hash 변경0·기존 Happy 제안/원 검토3문서 hash 유지, `git diff --check`·`bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status` exit0. 긴 구현 경계에서 같은 프로젝트 새 local/xhigh 채팅에 최소 문서 인계로 T5~T8을 전달하며 원 채팅은 생성 후 편집을 멈춘다.

### T2 입력·T3 응답/인용 — 완료 (2026-10-30)

- T2 신규 `ComparisonInput.swift`/`ComparisonInputTests.swift`: 최초 커밋 OID 한 번 해소→tree/blob Data 읽기→동일 공통 JSON 본문→SHA256 manifest/blob·LF byte index 재검증→private bundle publish를 구현했다. 원본 배타 lease는 capture 중만 유지한다. 원본/index/HEAD/config bytes 불변, dirty/staged/untracked/ignored 제외, 다른 commit digest, capture 중 HEAD 변경을 임시 Git fixture로 확인했다. Git 연결 identity 변경·기존 lease 충돌·잘못된 ref/경로·symlink/gitlink/submodule/filter/custom merge/partial clone/promisor/LFS/NUL/손상 UTF-8/상한/민감 경로·NFC/대소문자 충돌을 거절한다. bundle은0700/0600·NOFOLLOW·일반 파일/link count1·hash·줄 index를 재검증한다.
- T2 TDD: API 부재 compile RED(`/tmp/ploc-comparison-t2-red.log`)→기본9개 GREEN. 첫 config 검사에서 자체 `submodule.recurse=false`를 잘못 금지한 정상 fixture3개 실패는 named submodule 패턴으로 좁혀 해결했다. 디렉터리 권한 완화 assertion RED(`/tmp/ploc-comparison-t2-boundary-red.log`)→재검증 추가로10개 GREEN. 대소문자 민감 경로/인증서·partial clone 정책 assertion RED(2개 테스트/7 issues, `/tmp/ploc-comparison-t2-policy-red.log`)→최종 GREEN이다.
- T3 신규 `ComparisonResponse.swift`/`ComparisonCitation.swift`와 대응 테스트: UTF-8/1 MiB·단일 object·정확한 field/타입·중복 decoded/escaped key·inputID·고유 c1~c999·outcome 관계·claim32/citation64·문자열4 KiB/unknown32·파생128 KiB를 검사한다. 모델 원문을 보정/재호출하지 않는다. LF/CRLF·한글/Unicode byte·공백·빈/끝 줄·범위/경로/snapshot 오류·손상 입력을 구분하며 현재 checkout/모델 URL을 열지 않는다. 첫 유효 위치로만 정렬하고 quote mismatch의 위치·같은 위치의 반대 주장2개·근거 없는 주장과 원래 주장 순서를 보존한다.
- T3 API 부재 compile RED(`/tmp/ploc-comparison-t3-red.log`)→신규10개 GREEN(`/tmp/ploc-comparison-t3-green.log`, exit0·0.033초). 최종 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter 'Comparison(Input|Models|Response|Citation)Tests'`: **26개 통과·실패0·exit0·1.351초**(`/tmp/ploc-comparison-t2-t3-final.log`). 기존 `ParallelWorkspaceTests.swift`의 불필요한 `try` warning은 수정하지 않았다.
- 기존 경계 `swift-check test --filter 'HandoffScopeTests|ParallelWorktreeTests|HandoffTests'`: sandbox 안23개 중 중첩 `reviewSandboxDeniesProjectAndGitWritesButAllowsRuntimeStorage` 1개 실패(`/tmp/ploc-comparison-t2-t3-regressions.log`). 허용된 sandbox 밖 동일 wrapper/live opt-in OFF로 **23개 통과·실패0·exit0·4.144초**(`/tmp/ploc-comparison-t2-t3-regressions-unsandboxed.log`). 실제 CLI/모델 실행이 아니다.
- 보호 모바일/G6 10개와 T1 2개 파일 hash 변경0이다. 기존 lease/journal/wire/mobile/provider/launcher/C/build/CI/schema는 그대로다. T4 store/receipt/append·T5 engine/취소/UNKNOWN·T6 adapter/G-P·T7 UI/Quit/native·T8 전체 검증은 아직 없다. T1 전 baseline416개를 최종 검증으로 재사용하지 않는다.
- T2/T3 인계 직전: Happy/context 문서12개·로컬 링크364개·Markdown anchor65개 누락/불일치0, 보호10개/T1 2개/신규6개 hash 변경0. `git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status` exit0. 신규6개 hash는 `/tmp/ploc-comparison-t2-t3-hashes.json`에 보관했다. 같은 checkout 새 local/xhigh 채팅으로 T4~T8의 승인된 구현을 전달하고 원 채팅은 파일 수정을 멈춘다.

### T1 모델·digest·상태 규칙 — 완료 (2026-10-30)

- 신규 [ComparisonModels.swift](../Sources/PlocCore/ComparisonModels.swift)와 [ComparisonModelsTests.swift](../tests/PlocCoreTests/ComparisonModelsTests.swift). 기존 task/runtime/wire enum·lease·journal·mobile·build 설정은 수정하지 않았다.
- 고정 Codex/Claude 두 field, 입력/계획 digest의 UInt64 big-endian 길이 framing·path UTF-8 정렬·로컬 root/시각 제외, 요청/effective 선택 분리·정확 UTF-8 비교, 실행/형식/coverage/인용과 독립적인 사람 선택·UNKNOWN/processResolved/drift를 구현했다.
- 7×7 독립 oracle과 판단 권한, input/후보 원문 손상·저장 차단, tool 시도/실행과 모든 실패 사유, active/stopping, 유효 abstain/no_findings, 빈 명시 모델 ID, 형식/부분 원문·해시·attestation 부재, 고정 두 후보 Codable 보존을 검사했다. 인용의 진실성·우승/합의 판정은 없다.
- RED1: 새 테스트 추가 후 `ComparisonInputFile` 등 타입 부재로 compile exit1(계획의 신규 API 부재 RED). 최소 구현 후5개 통과. RED2: 빈 명시 모델/빈 실제 보고가 usable이 되는 assertion 실패1개를 관측했고, 빈 명시 선택을 거절하도록 수정했다.
- 최종 command: `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter ComparisonModelsTests`. **6개 통과·실패0·exit0·0.036초**. 로그 `/tmp/ploc-comparison-t1-{red,boundary-red,green}.log`. 0개 XCTest 메시지가 아니라 Swift Testing의 실제6개 실행을 확인했다.
- 기존 전체 Swift baseline416개 집계/실제CLI2 skip은 T1 이전 결과다. T1 이후 전체 Swift/build/native는 T8에서 새로 수행해야 한다. 실제 CLI/모델/G-P와 개인 DB/원문은 실행/열람하지 않았다.

### T0 준비 조사 — 재검토 한도 갱신 전 (2026-10-30)

- 같은 checkout/`feat/codex-collection-probe`를 직접 확인했다. 새 worktree·병렬 agent·Git 게시 없이 진행한다. 기존 모바일/G6 변경10개 파일의 SHA256을 임시 위치에 보관했으며 해당 파일은 수정하지 않는다.
- v2 승인 패킷3부분을 현재 설계와 대조했다. 차이는 첫 상태 안내의 ‘재검토 전’→‘구독 한도 대기’뿐이며 설계 본문/계약은 같다. 기존 Bridge claimed 요청과 같은 payload를 재시도한다.
- 기존 `WorkspaceLease`, `BoundedCommand`, `ParallelWorktrees`, `CLIConfiguration`, `CodexProvider`, `OwnedProcess`, `RuntimeStoragePolicy`, 앱 owner/Quit 흐름을 읽었다. 기존 source lease·journal·wire·mobile/public protocol을 변경할 필요는 확인되지 않았다. 새 Core DTO와 비교 전용 sidecar/engine/UI만 추가하는 계획을 유지한다.

| G-P 항목 | 공식 문서/로컬 정적 근거 | 현재 판정 |
|---|---|---|
| Codex 명령·agent·web 차단 | [공식 설정](https://learn.chatgpt.com/docs/config-file/config-reference)의 `features.shell_tool`, `agents.enabled`, `web_search`; [app-server](https://learn.chatgpt.com/docs/app-server)의 유효 설정 조회. 기존 review는 read-only/MCP 검사만 수행 | 설치 버전의 전체 tool 집합·자동 지침·envelope·명시 선택 적용 미검증. 실제 전송 차단 |
| Claude tool0·customization | [공식 CLI](https://code.claude.com/docs/en/cli-reference)의 빈 `--tools`, MCP 별도 차단, safe/restricted. safe-mode에도 managed 정책은 적용될 수 있음. 기존 review는 Read/Glob/Grep 허용 | 사용자 본문 전 전체 유효 tool/managed 지침 증거 미확보. 실제 전송 차단 |
| 모델/effort·입력 동일성 | 요청·사전 설정·실제 보고를 분리하고 같은 inline 본문만 허용하는 계획 | 합성 fixture로만 구현/검증 예정. 설치 CLI/auth 호출0·제품 모델 호출0 |

공식 페이지는 이번 세션에서 직접 열어 확인했다. 설정의 존재를 설치 CLI의 강제력으로 해석하지 않는다. 승인된 Claude 설계 검토 wrapper와 제품 G-P는 별도다.

- 첫 기본 Swift 검증은 홈 module cache 쓰기 거절로 manifest 단계에서 실패했다. 별도 private scratch에 기존 dependency checkout/workspace-state를 복사해 네트워크 재다운로드 없이 컴파일했다. 중간 재해결 시도는 네트워크 제한으로 실패했으며 의존성/manifest는 바꾸지 않았다.
- sandbox 안 전체 baseline은416개 집계/180 issues/exit1이다. 부팅 identity 조회 `Operation not permitted`·중첩 sandbox/서명 확인 오류를 관측했다. 실제 CLI opt-in을 끈 동일 합성 baseline을 허용된 sandbox 밖 경로에서 재실행해 **416개 집계 통과·실패0·실제CLI2 skip·exit0·205.098초**를 확인했다. 제품 수정 전 기준이며 새 비교 기능 통과 수가 아니다.
- 검증 scratch: `/private/tmp/ploc-comparison-check.i5wbssl8`; 로컬 `swift-check` wrapper가 cache/scratch와 live opt-in OFF를 고정한다. 임시 로그/환경 wrapper를 제품/공유 fixture에 추가하지 않는다.

## 새 채팅 인계 직전 최종 검사 (2026-10-30)

아래 첫 인계 수치는 당시 설계 단계 이력이다. **T1 완료 후 두 번째 인계의 실제 검사**: 문서12개·로컬 링크359개·Markdown anchor63개 누락/불일치0, 원문 이외 줄끝 공백0, 보호한 모바일/G6 파일10개 변경0. 새 Claude v2/v3 원문은 임시 원본과 정확히 같고, v2 원문에 있던 공백 전용2줄은 원문 보존을 위해 그대로 뒀다. `git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status` exit0. T1 집중6개 통과 이후 제품 소스 추가 변경0이다. 최신 재개점은 MASTER_PLAN의 ‘Happy T2~T8 순차 구현’이다. 새 채팅 생성 후 이 채팅은 파일 수정을 멈춘다.

- 문서10개·링크359개 중 로컬337개·Markdown anchor61개: 파일 누락/앵커 불일치0, 줄끝 공백0.
- HTML66 IDs의 중복/label·ARIA·JS literal 참조 누락0, 외부 resource0. SVG3개 XML 정상, 기존 Happy 원문3개+기술 계획 hash 유지.
- `node --check`, `git diff --check`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status` 모두 exit0. 상태 표49조합 대칭 일치. 정적 이미지 시각 확인 완료, HTML/native/사용성/제품 테스트는 미실행.
- 새 채팅은 MASTER_PLAN의 ‘Happy 설계 재검토 후 구현’ 인계를 따른다. 원 채팅은 생성 후 편집을 멈춘다. 재검토 성공/구현 완료로 상태를 앞당기지 않는다.
