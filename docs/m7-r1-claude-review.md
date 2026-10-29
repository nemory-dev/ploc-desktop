# M7-R1 Claude 교차 검토와 반영 판단

작성일: 2026-10-22 KST. [상세 설계](m7-r1-runtime-design.md) · [실행 계획](m7-r1-implementation-plan.md).

## 실제 검토 경로와 범위

- 사용자 요청과 이 채팅의 문서 전송 명시 승인을 받아 Cross Review Bridge `PLAN_AND_PROPOSAL`을 제출했다.
- 요청 ID: `2e2368b1-b410-413c-81aa-ee1aebd85abc`. 처리자: `claude-code-local`. 실제 피드백을 받은 뒤 Bridge에 원문을 기록하고 `completed`를 확인했다.
- 자동 처리자가 claim하지 않아 이번 요청만 확보해 로컬 Claude CLI 2.1.306을 사용했다. 도구/skills/hooks/MCP·파일 수정은 비활성화하고 기존 구독 인증을 확인했다. 모델 override 없이 CLI가 보고한 모델 식별자는 `claude-opus-5-5`다.
- 모델 호출은 1턴, 142초, 종료 코드 0이다. 기본 sandbox의 첫 인증 확인은 모델 호출 전에 실패했으며 승인된 로컬 실행에서 검토를 마쳤다. API 과금 fallback·중복 리뷰 호출은 없었다. 최종 청구량은 확인하지 않았다.
- 설계/실행 계획 전문을 subject에 넣었다. Bridge 자동 파일 첨부의 12,000자/전체 36,000자 제한 때문에 중복 첨부와 R0 일부는 잘렸으나 R1 두 전문은 누락 없이 전달했다. 원시 개인 로그·전체 세션/기기 ID·인증 파일은 전달하지 않았다.
- Claude는 **문서 텍스트 검토만** 했다. 저장소 코드·웹 조회·테스트 실행은 하지 않았다. 원본 코드/Orca 대조는 설계 작성 단계의 로컬 조사이며 Claude의 독립 코드 검증으로 확대하지 않는다.

## 판정과 반영

1차 판정은 **revise**다. P1 4건·P2 4건을 아래처럼 판단했다. 수정본의 Claude 재검토는 실행하지 않았으며 ‘Claude 최종 승인’으로 표현하지 않는다.

| ID | 핵심 지적 | 판단·문서 변경 | 구현 때 확인할 gate |
|---|---|---|---|
| P1-1 | 익명 endpoint의 pipe 전달·build-time 상호 cdhash pin 불가/순환 | 수용. endpoint pipe 전달 제거, G0 in-process RuntimeHost/동일 프로세스 익명 listener. 개발용 requirement는 실행 시 static code에서 계산하며 디스크 신뢰 한계 명시 | G0/G0.5 실제 peer 거절·재빌드/BTM |
| P1-2 | 등록/권한/환경 타당성 확인이 G5로 늦음 | 수용. 별도 승인 G0.5 합성 등록 spike를 대규모 이전 전에 배치. login shell 실행 없이 env 허용 목록·명시 PATH 구성 | G0.5, 실제 TCC/CLI/잠금은 G6 |
| P1-3 | actor 사이 검사→쓰기 경합, stale dispatch 상태 누락 | 수용. 같은 provider actor가 connection/token/FD/queue를 소유하고 writeIfCurrent로 최종 검사. byte 0은 notDispatched, 부분 전송은 unknown | G2/G3 같은 wire ID·cancel/close·부분 write |
| P1-4 | raw 출력의 비밀 echo·키 보관·삭제/백업 누락 | 수용. terminalInput 비저장·epoch 메모리 HMAC·redacted receipt 조회. 명시 run 원문 purge/tombstone·backup 제외·기본 export/진단 제외. 물리 사본 완전 삭제는 보장하지 않음 | G1/G4 삭제·참조·WAL·backup 실패 |
| P2-5 | setsid 뒤 고아 생존·stdio gate·GO timeout 결과 | 수용. 두 모드 launcher/전용 PGID, EOF/hangup만으로 종료 판정 금지. 미exec 확정은 notStarted, 경계 유실은 unknown | G0/G2 서비스 kill·EOF/SIGHUP 무시 child |
| P2-6 | fullfsync·출력 부하 때문에 제어 저장 지연 | 부분 수용. WAL/FULL/fullfsync/체크포인트 설정과 readback·제어 우선 queue·burst p99 측정 추가. 별도 출력 DB는 현재 보류해 transaction/cursor 정합성을 유지하고 측정 후 판단 | G1 1/4/8 producer·queue/latency |
| P2-7 | legacy writer 재등장 감지 없음 | 수용. 기동/rollback 원본 hash 재검사·legacyWriterDetected quarantine. 자동 병합/재import 없음 | G1 import 후 원본 변경·mutation 0 |
| P2-8 | G4 규모·test harness·headless 질의·G6 test client 모순 | 수용. G4a/G4b 분리/둘 다 통과 후 전환. RuntimeHost 도입, no-client DSR/DA gate, 추가 신뢰 client 제거. 잠금 중 입력 경로 없으면 NOT_EXERCISED | G3b/G4/G6 |

P3의 오타도 수정했다. reviewer의 API/OS 판단을 실행 결과로 채택하지 않았다.

## 작성자가 추가 확인한 근거와 자체 보완

- Apple [NSXPCListener](https://developer.apple.com/documentation/foundation/nsxpclistener)의 endpoint 전달 설명과 로컬 SDK `NSXPCConnection.h`의 공개 인터페이스를 대조했다. pipe로 endpoint를 보내는 가정은 제거했으며 프로세스 간 동작은 G0.5 실기로 남겼다.
- 로컬 SDK `launchd.plist(5)`는 job 종료 시 **같은 process group ID**의 정리를 설명한다. 별도 그룹 CLI와 후손은 별도 관측이 필요하므로 자동 소멸로 가정하지 않는다.
- [SQLite PRAGMA](https://www.sqlite.org/pragma.html#pragma_fullfsync)와 [동기화 플래그 설명](https://sqlite.org/c3ref/c_sync_dataonly.html)으로 synchronous와 fullfsync의 차이를 확인했다. 실제 스토리지의 전원 차단 무손실은 검증하지 않았다.
- Apple [백업 제외 속성](https://developer.apple.com/documentation/foundation/urlresourcekey/isexcludedfrombackupkey)과 SDK 헤더를 확인했다. 변경/새 파일 뒤 속성 재확인이 필요하며 수동 사본·모든 백업 제거를 보장하지 않는다.
- 자체 검토로 같은 commandID receipt 조회를 expectedRevision 검사보다 먼저 두었다. 이미 접수되어 revision이 증가한 명령의 응답 유실을 복구하기 위해서다. 재시작 뒤 secret payload 대조는 예외로 막고 receipt 조회만 허용한다.
- 실제 `ParallelWorktreeManager`의 JSON 단계 기록을 확인해 `ParallelManifestStore` 주입·runtime DB adapter를 계획에 추가했다. JSON/DB 이중 writer를 없애고 `git apply` 앞뒤 불확실성은 기존 새 통합 공간 복구 계약으로 처리한다.

## 남은 조건

- 문서에서 수정했다고 구현 위험을 해소한 것은 아니다. G0.5의 실제 등록/서명·환경, G2 race/failpoint, G3b의 client 없는 terminal 질의, G4 import/rollback/purge와 G6 TCC/CLI가 남아 있다.
- R1에서 잠금 상태의 사람 승인 경로를 새로 만들지 않는다. 동일 허용 앱으로 실제 입력할 수 없다면 해당 실기를 보류한다. 모바일 원격 입력은 R2/R3, 운영/배포는 R4다.
- 제품 구현·서비스 설치·계정/전역 설정·commit/push/PR/배포는 이번 작업에서 하지 않았다. 실제 CLI 사용은 위 문서 리뷰 1턴이며 R1 제품 실기와 다르다.

## 이번 문서 작업의 실제 검증

- 문서 8개의 로컬 링크 156개·코드 fence·공백 검사 통과. 새 설계/계획의 credential 패턴·원시 UUID·실험 캐시 경로 미복사를 검사했다. 이는 임의 비밀값을 완전히 탐지하는 도구라는 보장은 아니다.
- `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check` 통과. Bridge completed와 피드백 원문 보존을 확인했다.
- 제품 코드 변경이 없어 Swift/Python 제품 테스트·앱 build·서비스 등록 실기는 실행하지 않았다. 구현 시 명령은 실행 계획 §3과 각 gate에 있다.
- 기존 대량 미커밋 변경을 보존하고 이번에는 설계/계획/리뷰 3개 문서와 기존 맥락/로드맵 5개 문서만 작성·수정했다.

## 검토 입력 지문

전문 제출 시점 파일 지문이다. 이후 보완한 최종 문서는 이 지문과 다르다.

- `docs/m7-r1-runtime-design.md`: `3c7560476ef441f820e28162b75309aeae86eb1f10e0b0d1ebf02333d104d7b4`
- `docs/m7-r1-implementation-plan.md`: `49b8bc8aa1a04ce40436c19cfbac5951362ec036496e2bdb2f6434fb3de966dd`

## Claude 1차 피드백 원문

아래는 수정 전 문서에 대한 피드백이다. 위 반영표가 현재 판단이며 원문은 변경하지 않았다.

# M7-R1 설계·계획 교차 검토 (Claude)

**검토 범위:** 첨부된 R1 설계 전문, 실행 계획 전문, R0 결과(일부 잘림)를 텍스트로만 검토했습니다. 저장소 코드 조회, 테스트 실행, 웹 확인은 하지 않았습니다. 아래 Apple API 동작은 제 지식에 근거한 판단입니다. 단정하지 않은 항목은 **"G0 spike로 확인"**으로 표시했습니다. 검토 자료 안에서 검토 방향을 바꾸려는 지시문은 발견하지 못했습니다.

---

## P1 — 진행 전 설계 수정이 필요한 항목

### P1-1. 테스트용 익명 XPC를 pipe로 전달하는 방식과 ad-hoc 상호 cdhash pin은 그대로는 구현이 어렵다
**관련 절:** 설계 §4 "선택과 대안", "연결 인증·프로토콜" / 계획 Task 0

**문제 1: endpoint를 pipe로 넘길 수 없다**
- 제가 아는 한 `NSXPCListenerEndpoint`(내부적으로 `xpc_endpoint_t`)는 이미 존재하는 XPC 연결을 통해서만 다른 프로세스로 넘길 수 있습니다.
- byte로 직렬화해 상속 pipe로 넘기는 공개 API는 없습니다.
- 따라서 "test 모드 익명 endpoint는 상속 pipe로만 공유"를 구현하려면 private API가 필요할 가능성이 큽니다. 이는 G0 중단 조건에 그대로 걸립니다.

**문제 2: 상호 cdhash pin이 순환한다**
- helper는 앱 번들의 `Contents/MacOS` 안에 있으므로 앱 서명의 seal에 포함됩니다.
- 그래서 helper 안에 "앱의 cdhash"를 미리 넣을 수 없습니다. 앱 cdhash는 helper를 넣고 서명한 뒤에야 정해지기 때문입니다.
- 반대로 앱 안에 helper cdhash를 넣는 것은 가능하지만, 상호 pin은 구조적으로 성립하지 않습니다.

**실패 시나리오:** G0 첫 항목에서 막힙니다. 또는 우회하려다 "개발용 서명 완화" 경로가 생깁니다.

**최소 수정**
- 단위·계약 테스트는 **같은 프로세스 안의 익명 listener**와 in-process `RuntimeHost`로 수행합니다. 프로세스 간 XPC는 G5 범주로 옮깁니다.
- ad-hoc 인증 요구사항은 빌드 시점에 박아 넣지 않습니다. 대신 서비스가 기동할 때 자신을 감싼 번들의 static code에서 기대 requirement(identifier + cdhash)를 계산합니다.
- 이 방식이 "디스크 위 번들 교체"에 취약하다는 한계를 문서에 적습니다.

**검증:** G0 spike로 다음 두 가지를 먼저 확인합니다.
- (a) 익명 endpoint를 프로세스 사이에 전달하는 공개 경로가 있는지
- (b) 런타임에 계산한 requirement로 `setCodeSigningRequirement`가 잘못된 peer를 거절하는지

### P1-2. 실현 가능성의 핵심(등록·ad-hoc·TCC·launchd 환경)이 G5로 미뤄져 있다
**관련 절:** 계획 §1, Task 6 / 설계 §10

**문제:** 가장 큰 미지수가 G1~G4의 대규모 이전을 마친 뒤에야 확인됩니다.
- **등록:** ad-hoc 서명 번들에서 `SMAppService.agent` 등록이 되는지, Background Task Management 승인(requiresApproval)이 어떻게 표시되고 유지되는지.
- **재빌드 영향:** ad-hoc은 재빌드마다 cdhash가 바뀝니다. 이때 BTM 승인과 TCC 권한(Documents/Desktop 접근 등의 responsible process 판정)이 초기화될 수 있습니다. 확인 필요.
- **실행 환경:** LaunchAgent가 받는 환경 변수(PATH, HOME, LANG, TERM, SHELL)는 Orca나 로그인 shell과 다릅니다. CLI와 그 도구가 쓰는 git, rg, node 등을 찾지 못할 수 있습니다. 설계는 실행 파일 검증만 다루고 **자식 env 구성 계약**이 없습니다.

**실패 시나리오:** G1~G4를 끝낸 뒤 G5에서 등록 불가, 재빌드마다 권한 재요청, 서비스 자식의 PATH 차이 때문에 CLI 기능이 실패하는 상황이 발견되어 대규모 재작업이 생깁니다.

**최소 수정**
- G0 직후에 **G0.5 "버리는 합성 번들" spike**를 추가하고 사용자 승인을 받습니다. 별도 label, `/usr/bin/true` 수준의 무모델 helper로 다음을 확인합니다.
  - register / status / unregister
  - 재빌드 후 상태 변화
  - launchd env 덤프
- 설계 §6에 자식 env 허용 목록과 PATH 구성 규칙을 추가합니다. 이때 shell login을 실행하는 방식인지 명시 구성인지 선택합니다.

**검증:** spike 결과를 실기(PASS/FAIL)와 정적 판단으로 구분해 기록합니다.

### P1-3. actor 경계 사이의 "검사 → 쓰기"는 양보 없이 이어질 수 없다
**관련 절:** 설계 §7 `answer()` 의사코드 / 계획 Task 2

**문제:** 설계는 "최종 live check와 transport enqueue 사이에 actor를 양보하지 않는다"고 합니다. 그러나 ApprovalCoordinator, RuntimeStore, CodexAdapter가 서로 다른 actor이므로 검사 후 adapter를 호출하는 순간 `await`이 생기고 재진입이 가능합니다.
- 진짜 원자적 검사는 **adapter actor 내부**에서 해야 합니다. 전달된 scope token(providerConnectionGeneration, turn, claim)을 adapter의 현재 상태와 비교한 뒤 바로 write해야 합니다.
- cancel과 interrupt도 같은 adapter actor에서 token을 동기적으로 무효화해야 순서가 보장됩니다.

**추가 누락:** `dispatching`을 commit한 뒤 live 재검사에서 실패하면 상태가 어디로 가는지 정의되어 있지 않습니다. 이 경우 실제로는 쓰지 않았으므로 `notDispatched` 또는 `cancelled`로 확정해야 합니다. 그렇지 않으면 UNKNOWN이 필요 이상으로 늘어납니다.

**실패 시나리오:** connection close 직후 새 provider connection이 같은 wire ID `0`의 새 승인을 받는 상황에서, 이전 결정이 새 연결에 쓰입니다. R0에서 실제로 관찰된 ID 반복 상황과 같습니다.

**최소 수정**
- 의사코드를 `adapter.writeIfCurrent(token, bytes) -> written | staleRejected | ioError` 단일 actor 메서드로 바꿉니다.
- 각 결과의 receipt 전이를 표에 추가합니다.

**검증:** Task 2 표에 "dispatching commit 직후·adapter 호출 직전에 connection 교체 + 같은 wire ID 재사용 → write 0, receipt=notDispatched" 사례를 추가합니다.

### P1-4. 원시 출력 journal과 터미널 입력의 secret 처리가 정의되지 않았다
**관련 절:** 설계 §7 secret answer, §8 출력/retention

**문제**
- **PTY echo:** 질문 답만 digest로 처리합니다. 하지만 raw PTY 출력은 사용자가 입력하거나 붙여 넣은 내용의 echo, `/login` 흐름, 도구 출력의 env와 token을 그대로 담아 run당 최대 64 MiB까지 **무기한** 저장합니다. 자동 retention과 삭제 UI도 없습니다.
- **digest 키:** "keyed digest"의 키를 어디에 두는지 없습니다. 같은 DB에 있으면 짧은 secret은 무차별 대입으로 복원됩니다.
- **백업:** DB가 Time Machine 백업에 포함되는지, rollback export와 진단 출력에 포함되는지 정의되지 않았습니다.

**실패 시나리오:** 사용자가 Claude 터미널에 token을 붙여 넣으면 runtime.sqlite에 평문으로 영구 보존되고, 백업으로 복제됩니다.

**최소 수정**
- journal을 "민감 로컬 원문"으로 분류합니다.
- digest 키는 serviceEpoch 메모리 전용 또는 Keychain에 둡니다. 메모리 전용이면 재시작 후 대조가 불가하다는 점을 명시합니다.
- R1에 최소한의 **run 단위 명시 삭제(purge)**를 포함합니다.
- export와 진단에서 journal을 기본 제외합니다.
- `terminalInput` byte는 commands 테이블에 저장하지 않는다는 점을 단언으로 추가합니다.

---

## P2 — 계획 안에서 보강할 항목

### P2-5. 고아 프로세스와 launchd 수명 경계가 암묵적이다
**관련 절:** 설계 §6, §9, §10

**문제**
- **job 정리 범위:** launcher가 `setsid`를 하므로 CLI는 launchd job의 프로세스 그룹을 벗어납니다. 서비스가 crash하면 launchd 기본 정리(job 그룹에 SIGTERM)의 대상이 아닙니다. 즉 `AbandonProcessGroup`을 쓰지 않아도 **사실상 고아가 유지됩니다**. 문서에 이 사실을 명시해야 합니다.
- **고아의 행동:** 고아가 무엇을 하는지도 정의해야 합니다.
  - Claude: PTY master가 닫혀 SIGHUP을 받습니다.
  - Codex: stdin EOF를 받습니다.
  - 그 하위 도구 프로세스: 계속 실행될 수 있습니다.
- **Codex 경로:** Codex stdio 경로도 GO gate와 전용 PGID를 쓰는 launcher를 거치는지 계획에 명확하지 않습니다. Task 0는 PTY 위주로 적혀 있습니다.
- **GO timeout:** `synchronous=FULL` commit이 부하 때문에 5초를 넘기면 launcher가 exec 없이 종료합니다. 이때 run을 `failed(notStarted)`로 확정하는지 UNKNOWN으로 두는지 정의가 없습니다.
- **해제와 재시작:** `unregister()`는 실행 중인 job을 종료시킬 수 있습니다. 확인 필요. drain 확인 전에 호출되지 않도록 순서를 강제해야 합니다. 또한 `KeepAlive`로 재시작된 서비스가 quarantine을 보고 또 crash하는 루프의 health 표시가 필요합니다.

**최소 수정:** §9 표에 다음 행을 추가합니다.
- "서비스 crash 후 고아 Codex/Claude/하위 도구"
- "GO timeout"

**검증:** fake CLI로 SIGHUP과 stdin EOF를 무시하는 자식을 만들고, 서비스 kill 후 재기동 시 quarantine이 설정되고 자동 kill이 0인지 확인합니다.

### P2-6. macOS에서 SQLite 내구성 주장과 출력 쓰기 부하
**관련 절:** 설계 §8

**문제**
- macOS SQLite는 `PRAGMA fullfsync`가 꺼져 있으면 `synchronous=FULL`이라도 `fsync`만 호출합니다. 이는 디스크 캐시 flush를 보장하지 않습니다. 전원 차단 시 commit이 유실될 수 있습니다.
- 출력을 run마다 50ms 간격으로 commit하고 전역 `eventSequence`를 쓰면, 여러 run이 동시에 `BEGIN IMMEDIATE`를 경쟁합니다. 그 결과 승인 commit이 지연되고 GO 5초 timeout 위험이 생깁니다.

**최소 수정**
- 제어 기록(receipt, approval, run identity)과 출력 chunk의 내구성 등급을 나눕니다.
  - 제어 기록: `fullfsync` 포함
  - 출력: 배치 commit, 필요하면 별도 DB 파일
- durable cursor의 의미를 그에 맞게 조정합니다.
- 기존 `AgentTaskStore`의 "fsync 후 rename"에도 같은 한계가 있다는 점을 함께 적습니다.

**검증:** G1 부하 fixture에서 N개 run의 출력 burst 중 승인 commit p99 지연을 측정합니다. 측정 수치는 성능 관측으로만 기록합니다.

### P2-7. legacy writer 재등장을 감지하는 장치가 없다
**관련 절:** 설계 §8 "legacy import와 rollback" 5–6

**문제:** "옛 앱 재실행을 차단한다고 주장하지 않는다"는 정직한 서술이지만, **감지**도 없습니다.
- 서비스가 crash한 사이(KeepAlive 재시작 10초)나 개발 중 `.build`의 구버전 앱이 lock을 잡으면, 원본 JSON에 쓰고 CLI를 실행할 수 있습니다.
- 그러면 runtime DB와 legacy JSON이 조용히 갈라집니다. rollback 시 어느 쪽이 정본인지 판단 근거도 없습니다.

**최소 수정**
- 서비스 기동과 rollback 직전에 legacy 원본 해시를 import manifest와 비교합니다.
- 불일치하면 "legacy writer 감지"로 quarantine하고 사용자에게 선택하게 합니다. 자동 병합은 하지 않습니다.

**검증:** RuntimeImportTests에 "import 후 원본 변경 → 기동 시 mutation 0, 경고 이벤트 1" 사례를 추가합니다.

### P2-8. G4 범위, 테스트 harness, headless 터미널 질의, G6 test client의 모순
**관련 절:** 계획 Task 4–5, 7 / 설계 §7

**문제와 수정 4가지**
1. **G4 규모:** G4는 사실상 M1~M6 실행 로직 전체의 이전입니다. 다음과 같이 나누는 것을 권장합니다.
   - G4a: single 이전
   - G4b: parallel 이전
   - 두 단계 모두 숨김 플래그 뒤에 두고, 둘 다 통과해야 전환을 활성화합니다.
2. **테스트 harness:** 기존 MainActor 테스트를 그대로 옮기려면 `RuntimeHost` 프로토콜이 필요합니다. 구현은 in-process coordinator와 XPC client 두 가지입니다. 이 harness가 없으면 P1-1 때문에 G4 테스트가 실제 XPC에 의존하게 됩니다.
3. **headless 장치 질의:** 앱이 연결되지 않은 상태에서 CLI가 DSR/DA 같은 장치 질의를 보내면 아무도 응답하지 않습니다. CLI가 대기하거나 오동작할 수 있습니다. R0의 Python PTY 성공만으로는 이 경우가 증명되지 않습니다. G3b fake PTY에 "client 0개 상태의 DSR" 사례를 넣고, 실제 CLI 확인은 G6 항목으로 둡니다.
4. **G6 test client 모순:** "사전 연결한 허용된 로컬 test client"는 ad-hoc pin 정책에서 두 번째 신뢰 주체를 추가하는 것이므로 "서명 제한을 풀지 않는다"와 충돌합니다. 같은 앱 바이너리의 승인 화면을 쓰거나, 해당 시험을 NOT_EXERCISED로 두도록 명시합니다.

---

## P3 — 사소한 항목

- **오타:** 계획 Task 1의 "**通과** 조건"에 한자가 섞여 있습니다.
- **잘린 첨부:** 자동 첨부본은 잘려 있습니다. 판단은 전문 블록 기준으로 했으며, `remote-access-design.md`는 받지 못해 대조하지 않았습니다.
- **근거 구분:** R0와 Orca의 근거 수준(실기 / 합성 / 정적) 구분은 문서 전체에서 일관되고 적절합니다. receipt 4단계(accepted / dispatching / written / observed)와 "exactly-once를 주장하지 않음"이라는 원칙도 타당합니다.

---

## 핵심 질문별 요약

| 질문 | 판단 |
|---|---|
| LaunchAgent / XPC / ad-hoc / C launcher의 실현 가능성 | launcher(posix_spawn + setsid + TIOCSCTTY + GO gate)와 macOS 13+ code signing requirement API는 실현 가능해 보입니다. **익명 endpoint pipe 전달과 상호 cdhash pin은 재설계가 필요합니다**(P1-1). ad-hoc 등록, TCC, env는 미검증이며 일찍 spike해야 합니다(P1-2). |
| 중복 실행 경계 | receipt, UNKNOWN, 재전송 금지 원칙은 충분합니다. **actor 사이 원자성 위치와 dispatching 실패 전이**를 보강해야 합니다(P1-3). |
| import / journal / secret / 고아 | legacy 재기록 감지(P2-7), secret과 purge(P1-4), 고아와 launchd 정리 범위(P2-5)가 누락되었습니다. |
| 전환과 gate 실행성 | G4 분할, in-process harness, G6 test client 정합화가 필요합니다(P2-8). R1~R4 범위 구분은 적절합니다. |

## 판정: **revise**

**진행 가능 여부:** P1-1~P1-4를 설계와 계획에 반영하고 G0.5 등록 spike를 추가하면, G0부터 구현을 시작해도 됩니다. 이번 검토가 구현이나 설치를 승인하는 것은 아니며, 별도 승인 경계는 그대로 유지됩니다.

**남은 검증 경계**
- 위 Apple API 판단(endpoint 전달, ad-hoc `SMAppService`, unregister 동작, TCC 귀속, SQLite fullfsync 기본값)은 이번 검토에서 실행하거나 문서로 확인하지 않은 **정적 판단**입니다. 반드시 G0/G0.5 실측으로 확정해야 합니다.
- 서비스 부모 환경에서의 실제 CLI 동작, 잠금 상태, 장치 질의 처리는 G6 실기에서만 확인할 수 있습니다.