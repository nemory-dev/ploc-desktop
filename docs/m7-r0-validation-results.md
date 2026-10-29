# M7-R0 모바일 연결과 잠긴 Mac 기술 검증

2026-10-21~22 KST 사용자 요청으로 **1차 핵심 실기를 종료했다.**
로그인 후 화면이 잠긴 Mac에서 두 제공자의 새 세션·실제 승인 거절/1회 허용·정확한 ID 재개를 각각 1회 확인했다.
전체 R0의 반복·늦은 승인·정식 실행 서비스 검증 완료를 뜻하지 않는다.
범위/판정은 [실행 계획](remote-access-validation-plan.md), 제품 방향은 [설계](remote-access-design.md)를 따른다.
이번 R0에서는 제품 코드·계정/전역 설정·서비스 설치·새 의존성·commit/push/배포를 변경하지 않았다.

## 환경과 근거

- macOS 15.6.1 / arm64, Codex 준비/새 probe 세션 메타데이터 0.160.0, 마지막 직접 TUI 0.163.0. Claude 준비 시 2.1.304 / 실제 manual 화면 2.1.306. Orca 1.4.224.
  실행 중 버전 차이를 관찰했다. 이번 작업에서 업그레이드를 실행하지 않았고 변경 원인은 미확인이다. 이후 probe 재개 프로세스별 버전은 수집하지 않아 고정 버전 반복 검증으로 보지 않는다.
- 원본 CLI의 기존 로그인 상태는 Codex ChatGPT, Claude `loggedIn=true`/`authMethod=claude.ai`/`apiProvider=firstParty`로 확인했다.
  인증 파일/Keychain 내용을 추출하거나 로그인/로그아웃하지 않았다. API 과금 fallback은 사용하지 않는다.
- 사용자가 휴대폰 LTE/5G에서 합성 검증 공간과 표식을 확인했다. 모바일 앱 버전과 relay/Tailscale의 실제 경로는 아직 미확인이다.
- 모델 입력은 합성 표식/검증 동작뿐이다. 원본 CLI가 자체 세션 기록을 만들며 기존 구독 사용량을 소비한다. 최종 청구/사용량은 미확인이다.
- 잠금 확인 기록은 10-21 23:51:28 KST, 마지막 사용자 연속성 확인 기록은 10-22 00:16:46 KST다. 사용자가 마지막 Codex 응답까지 잠금 유지·로컬 키보드/마우스 미사용을 확인했다. OS 잠금 이벤트를 독립 수집한 것은 아니다.
  전원/덮개 열림을 안내하고 임시 idle sleep 방지 조건으로 실행했다. 실제 전원 공급의 연속성은 계측하지 않았다.
- 세션·프로세스·정확한 요청·응답의 원시 근거는 사용자 캐시의 전용 0700 실험 공간/0600 파일에 보관한다. 공유 문서에는 전체 세션/기기 ID·계정·원시 로그를 복사하지 않았다. 원본 CLI 자체 기록은 제공자 기본 위치에 그대로 있다.

## 재부팅과 검증 공간 복구

23:10~23:12 KST에 최초 합성 환경과 Codex 대조군을 준비했다. 23:16:39 KST의 Mac 부팅 시각과
Orca 런타임 변경을 확인했고, 23:29 재확인 시 이전 `/private/tmp` 실험 root가 존재하지 않았다.
이전 Orca 프로젝트 항목만 남고 검증 터미널은 0개여서 사용자가 탭을 볼 수 없었다.

이전 터미널 handle/CLI를 재사용하거나 불확실한 입력을 재전송하지 않았다. 재부팅 후에도 남는 사용자 캐시에
새 합성 Git 폴더를 만들고 `M7-R0-검증` 프로젝트로 등록했다. Git init만 했으며 commit은 만들지 않았다.
사용자가 휴대폰에서 새 `01-연결확인` 탭의 `M7-R0_READY_AFTER_REBOOT`를 확인했다.
이 복구는 정식 서비스의 재부팅 복구 검증이 아니다. 첫 부팅 전 원시 근거는 유실됐으며 대화에서 관찰한 값과 구분한다.

## 최종 관측

| 항목 | 관측 | 판정/한계 |
|---|---|---|
| Orca LTE/5G 연결 | 사용자 확인으로 합성 공간/새 탭/연결 표식 확인 | 연결 관찰 완료. 잠금 중 실행과 별개 |
| 최초 Codex 잠금 전 대조군 | `R0_CODEX_CONTROL`/turn completed 관찰 | 대화 관측 보존, 재부팅 전 원시 로그 유실 |
| 최초 Claude 잠금 전 대조군 | 폴더 신뢰 입력 대기 중이었다 | 완료 미확인. 재부팅 뒤 새 case로 분리 |
| 재부팅 후 Codex 무모델 preflight | handshake·ChatGPT 확인·새 thread·정상 종료 | 모델 호출 없는 연결 확인 |
| 재부팅 후 Codex 잠금 전 대조군 | 23:37:57 KST `R0_CODEX_CONTROL`, turn completed·프로세스 종료 | PASS. 잠금 전 대조군 |
| Orca Claude 잠금 전 대조군 | 사용자가 모바일에서 새 에이전트 시작, `R0_ORCA_CLAUDE_CONTROL` 확인. 해당 터미널의 assistant 행과 대조 | 연결/응답 관찰 완료. 승인 시험에는 사용하지 않음 |
| 독립 Claude PTY/manual 잠금 전 대조군 | 별도 합성 cwd의 AppKit 없는 Python PTY/manual에서 사용자 신뢰 후 `R0_CLAUDE_CONTROL` 확인. 정확한 합성 세션 원문의 assistant 응답과 대조 | PASS. `/exit` 후 PID 소멸 확인 |
| 잠금 후 새 Claude/Codex 세션 | 사용자 잠금/LTE 확인 뒤 23:51:29 KST 두 새 프로세스 생성. Codex 새 thread/완료 이벤트와 Claude 새 UUID 원문의 각각 `R0_CODEX_LOCKED_NEW`/`R0_CLAUDE_LOCKED_NEW` 대조 | PASS(각 1회). 사용자가 휴대폰의 두 응답과 잠금 유지를 확인 |
| 잠금 중 Claude 쓰기 거절 | 실제 `Write(denied.txt)` 승인 화면에서 사용자 `3. No`. 정확한 세션의 같은 tool-use ID에 거절 결과, 파일 부재·idle 화면 대조 | PASS(1회). 사용자 최종 잠금 연속성 확인 |
| 잠금 중 Claude 쓰기 허용 | 별도 `Write(allowed.txt)` 승인 화면에서 사용자 `1. Yes`. 같은 tool-use ID의 성공 결과·`end_turn`, 정확한 `R0_ALLOWED`+개행/해시와 거절 파일 부재, manual 유지 대조 | PASS(1회). 사용자 최종 잠금 연속성 확인 |
| 잠금 중 Codex 명령 승인 거절 | 첫 요청은 빈 입력으로 중단(아래 참조). 새 요청에서 사용자 `decline`, command item `declined`·processId/output 없음, 승인 1회·turn completed·프로세스 종료 대조 | PASS(1회). 사용자 최종 잠금 연속성 확인 |
| 잠금 중 Codex 명령 승인 허용 | 실제 요청에 사용자 `accept`, command item completed·출력 정확히 `R0_APPROVAL_ALLOWED`+개행·exit 0·승인 1회·turn completed·프로세스 종료 대조 | PASS(1회). 사용자 최종 잠금 연속성 확인 |
| Claude 정확한 ID 재개 | 원래 프로세스 exit 0·소멸 후 새 PID/같은 UUID. 새 입력에 답을 넣지 않고 원래 표식 회상·원문 `end_turn` 확인 | PASS(1회). 사용자 모바일 응답/잠금 유지 확인 |
| Codex 정확한 ID 재개 | 모든 승인 프로세스 종료 후 새 PID에서 저장된 thread ID 재개. 입력에 답 없이 원래 표식 회상·turn completed·exit 0 | PASS(1회). 사용자 모바일 응답/잠금 유지 확인 |
| Orca 모바일 직접 Claude 새 시작 | 사용자가 ＋/에이전트 시작으로 새 Claude를 만들고 표식 응답 확인. 새 세션 원문과 종료 시 ID 대조 | 새 시작 PASS(1회). bypass라 승인 시험에서 제외 |
| Orca 모바일 직접 Codex 새 시작 | 최초 새 탭은 일반 셸이었다. 사용자 확인 뒤 그 셸에서 원본 CLI 명령으로 새 Codex 시작. 새 ID 원문의 assistant 표식/도구 호출 0과 TUI 대조 | 모바일 셸 명령 경로 PASS(1회). 에이전트 선택 메뉴 경로 미확인 |
| 단절 복구 | 사용자 약 30초 비행기 모드 후 LTE/5G 재접속·두 재개 응답 유지 확인. Claude PID/시작 정체성과 두 probe 로그 지문 불변 | 출력 재접속 PASS(1회). 지연/중복 승인 시험은 미실행 |

## Orca 기본 승인 설정에서 발견한 경계

사용자가 평소의 에이전트 시작으로 연 합성 Claude 세션에는 `--dangerously-skip-permissions`가 붙었고,
원본 화면도 bypass permissions on을 표시했다. 따라서 그 세션의 도구 동작으로 승인 거절/허용을 통과시킬 수 없다.
해당 대조군은 응답 확인 후 `/exit`로 종료했다. 이를 일반 제품 결함이나 사용자의 다른 작업 결과로 확장하지 않는다.

기존 Orca 설정은 변경하지 않는다. 승인 검증은 원본 CLI를 세션 한정 `manual`/safe-mode로 실행하는 별도 PTY에서 진행한다.
Codex도 `on-request`/사용자 승인 경로를 확인하고 실제 request ID/도구 결과가 있어야 승인 PASS를 준다.

## 종료와 보존

- Claude probe는 두 실행 모두 정상 종료했고, 모든 기록된 probe PID와 임시 `caffeinate` PID의 소멸을 확인했다. 수거 오류가 있던 초기 대조군 PID도 소멸했다.
- 모바일에서 직접 시작한 Claude·Codex도 `/exit` 후 원래 셸로 복귀했다. Orca 터미널 status `running`은 남아 있는 셸이며 CLI 생존의 근거로 사용하지 않았다.
- 전역 전원/Orca 설정은 변경하지 않았다. 사용자가 확인 뒤 Mac 잠금 해제·휴대폰 Wi-Fi 원복을 할 수 있도록 안내했다. 실제 Wi-Fi 원복 여부는 미확인이다.
- 전용 사용자 캐시와 합성 Orca 프로젝트/탭·Git init은 보존했다. 임시 probe는 제품에 편입하지 않았고 원본 세션/근거를 자동 삭제하지 않았다.
- 마지막 직접 Codex가 보고한 usage는 total 10,654/input 10,629/output 25 tokens였다. 해당 세션 값이며 전체 실험 비용/사용량은 미확인이다.
- 최종 근거 검사 12항목(잠금 연속성·두 제공자 새 실행/실제 거절/허용·정확한 재개·연결 복구·정리·캐시 권한)을 통과했다. 첫 검사 스크립트는 초기 관측 행에 `kind`가 없는 형식 차이로 중단됐고, 해당 행을 구분해 재검사했다. 제공자/제품 동작 실패와 구분한다.
- 문서 검증: `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check` 통과. 관련 10개 문서의 로컬 링크 153개·코드 fence·공백과 실험 세션 ID 미복사도 확인했다.
- 이번 변경에 앱 build/Swift·Python 제품 회귀 테스트는 수행하지 않았다. 제품 코드를 바꾸지 않았으며 문서·실험 근거 확인만 했다.

## 판정과 다음 실행 단위

**핵심 가능성 확인:** 기존 로그인·로그인 후 화면 잠금·시스템 깨어 있음·기존 Orca transport 조건에서 두 원본 CLI의 새 실행/승인/정확한 재개가 가능했다.
Claude는 AppKit 없는 Python PTY, Codex는 원본 app-server stdio로 관찰했다. 부모/입출력 운반에 Orca가 남아 있으므로 LaunchAgent·앱 종료 독립성의 증거가 아니다.

| 남은 항목 | 현재 판정 | 다음 실행 |
|---|---|---|
| 늦은/중복 승인, 연결 세대 혼동 | 합성 guard 13개 PASS / Orca 고정 소스 대조 완료 | 실제 모바일·제공자·제품 방어의 E2E 검증으로 확대하지 않음. 아래 후속 결과 참조 |
| 두 제공자 T3~T5 추가 반복 | 고정 버전 잠금 전 대조군 PASS / 잠금 후 반복 미실행 | 사용자 피드백으로 재잠금 요청을 취소하고 소스 분석 우선으로 전환. 각 제공자 1턴만 사용 |
| Orca Codex 에이전트 선택 메뉴, native 기본 승인/재개 | 미확인/NOT_EXERCISED | 모바일 셸 명령 성공과 분리. 전역 bypass를 바꾸지 않고 경로별 추가 관찰 |
| 자연 발생 인증 갱신, Keychain/TCC, 사용자 MCP/hooks | NOT_EXERCISED | 강제 만료/전역 변경 없이 별도 관찰. 안전 모드 성공으로 일반 확장 환경을 보장하지 않음 |
| 서비스 서명/부모 프로세스, 앱 종료 독립성/서비스 crash 복구 | 미구현/미검증 | R1 상세 설계 후 별도 구현 요청. 새 서비스 설치는 이번 범위 밖 |
| sleep/덮개 닫힘/로그아웃/첫 로그인 전 | 미검증 | 화면 잠금 성공으로 확대하지 않음 |
| Claude↔Codex 리뷰/구현 인계·제품 모바일/E2EE relay | 미구현/미검증 | 기존 R1→R2→R3→R4 순서 유지 |

R0 전체 실기 통과 체크는 열어 둔다. 1차 실기·합성 테스트·고정 소스 대조를 R1의 소유권/프로세스·승인 세대/기록 계약 상세 설계의 입력으로 쓸 수 있다. 추가 잠금은 코드로 해소할 수 없는 환경 차이가 구체화될 때만 요청한다. 제품 구현은 시작하지 않는다.

### 실험 도구 종료 수거 보완

잠금 전 Claude wrapper는 자식 종료 직후 `<defunct>` 식별을 불일치로 처리하는 오류가 있었다. 무모델 자식으로 재현하고 `waitpid` 수거를 먼저 하도록 캐시의 probe만 보완했다. 이후 새 실행·재개는 exit 0 기록을 확인했다. Claude 응답 성공과 wrapper 오류를 구분한다.

### Codex 빈 입력 처리

첫 명령 승인에서 사용자가 텍스트 없이 Enter를 눌렀다고 확인했다. probe는 `invalid_answer`로 종료하며 승인 응답을 보내지 않았다. 정확한 thread를 무모델 조회한 결과 해당 turn은 `interrupted`, command item은 없었다. 이를 거절 PASS로 세지 않았고, 예산 안에서 새 요청을 만들어 실제 `decline`을 검증했다. 이전 탭에는 입력하지 않도록 안내했다.

### 승인 정체성에서 확인한 설계 입력

Codex의 서로 다른 app-server 프로세스에서 실제 승인 request ID `0`이 반복됐다. 숫자 ID가 같다는 이유로 같은 요청으로 취급할 수 없다. R1/R3에서는 실행·연결 세대·thread/turn·요청·대상 해시·기기 grant를 함께 묶어야 한다. 이번 probe는 현재 연결의 요청을 직렬 처리했으며, 늦은 응답/중복 승인 공격 시험은 수행하지 않았다. 이를 실제 취약점 발견이나 방어 검증 완료로 표현하지 않는다.

## 2026-10-22 후속 — 합성 승인 검증과 고정 버전 반복

사용자가 남은 R0 검증을 요청했다. 제품 구현·전역 설정·서비스 설치 없이 기존 보호 캐시의 별도 하위 공간에서 진행한다.
후속 예산은 제공자별 최대 6입력 턴(예정 5 + 예비 1), 총 12턴이다. 1차 실기 예산/세션과 분리한다.

### 무모델 합성 transport

Python 표준 라이브러리의 별도 자식 프로세스를 JSON 승인 수신기로 사용했다. 실제 Codex/Claude와 모델은 호출하지 않았다.
수신 메시지 수와 합성 파일의 부수효과를 독립 확인한 13개 테스트가 통과했다.

| 범주 | 확인한 결과 |
|---|---|
| 허용 후 중복/상반된 결정 | 최초 결정 1회만 전달, 합성 부수효과 1회 |
| 거절 후 늦은 허용 | 거절 1회만 전달, 부수효과 0회 |
| 취소·완료·연결 종료·프로세스 종료·만료 | 늦은 승인 전달/부수효과 0회 |
| 실행·연결 세대·thread·turn·요청·대상 해시·grant 불일치 | 잘못 묶인 입력은 전달 0회. 같은 숫자 요청 ID의 이전 연결 입력도 차단 |
| 빈/잘못된 결정·누락 scope·잘못된 ID 타입·회수된 grant | 전달/부수효과 0회 |
| 동시 중복 12개 | 전달/부수효과 각 1회 |
| 전송 후 응답 확인 유실 | UNKNOWN 유지, 재전송 0회, 최초 부수효과 1회 |
| guard 없는 대조군 | raw 숫자 ID만 받은 합성 수신기는 부수효과를 발생시킴. 대조군이 동작하므로 차단 결과와 구분 가능 |
| raw PTY 키 입력 | 구조화 승인으로 취급하지 않고 거절. 실제 Claude에 과거 키를 재전송하지 않음 |

이는 **새 일회용 guard가 합성 입력에서 보인 동작**이다. 실제 제공자·Orca·미구현 Ploc 서비스의 공격 방어, 영구 저장/프로세스 crash 뒤 exactly-once, 실제 모바일 암호화/grant 검증의 증거가 아니다. Claude raw PTY의 실제 지연 키 경계는 NOT_EXERCISED로 유지한다.

### 고정 버전 대조군 결과와 재잠금 보류

- Codex native executable 0.163.0, Claude versioned executable 2.1.306을 직접 실행한다. launcher/실행 파일의 실제 경로·크기·SHA-256·버전을 로컬 manifest에 보존하고 매 실행 전후 비교한다.
- Claude는 자식 환경에만 `DISABLE_AUTOUPDATER=1`을 넣는다. [공식 자동 업데이트 설명](https://code.claude.com/docs/en/setup#disable-auto-updates)에 근거하며 설치/전역 설정은 변경하지 않는다. Codex는 설치본이 생성한 JSON Schema로 승인 입력/응답 필드를 확인했다. [공식 승인 프로토콜](https://learn.chatgpt.com/docs/app-server#approvals)의 thread/turn 범위도 대조했다.
- Codex 실제 승인 입력은 현재 요청의 결합 토큰과 함께 받아 이전 화면의 단순 `accept`/`decline`을 수용하지 않는다. 실제 결정은 사람이 선택한다. 이 probe 보완은 제품 변경이 아니다.
- 무모델 Codex handshake/구독 확인/종료와 Claude 구독 유형 필터 확인을 마쳤다. Codex 잠금 전 대조군은 합성 표식·turn completed·exit 0 및 실행 전후 지문 일치를 확인했다.
- Claude도 사용자의 합성 폴더 신뢰/표식 확인 뒤 정확한 세션 원문에서 `R0_REPEAT_CLAUDE_CONTROL`·`end_turn`을 대조했다. `/exit` 정상 종료와 실행 전후 지문 일치를 확인했다.
- 사용자가 재잠금 대신 Orca 오픈소스 분석 가능성을 제안해 잠금 요청을 취소하고 코드 분석으로 전환했다. 후속 잠금 확인·잠금 후 새 실행·승인·재개·휴대폰 단절은 시작하지 않았다. 사용자는 Mac을 평소처럼 사용해도 된다.
- 실제 사용자 입력 턴은 Codex 1개·Claude 1개다. Codex 무모델 preflight는 별도로 수행했다. 소유 CLI/probe와 임시 `caffeinate`의 PID 소멸, 최종 바이너리 지문 동일성을 확인했다. 전체 청구/사용량은 미확인이다.

### Orca 고정 소스 대조

기존 조사 커밋 `fd8b2dc3a7c557be940e635327f461229cef1644`의 관련 소스/테스트 18개를 읽고 해시와 함께 로컬에 보존했다.
해당 `package.json`은 1.4.214이며 설치 앱 1.4.224와 동일 빌드라고 가정하지 않는다. 아래는 **정적 분석**이며 Orca 테스트 실행 결과가 아니다. 새 의존성 설치나 외부 소스 실행은 하지 않았다.

| 검토 항목 | 코드에서 확인한 처리 | 근거 |
|---|---|---|
| 중복 결정 | pending prompt를 claim하고, 제공자 응답을 보내기 전에 registry에서 제거한다. 두 번째 답은 같은 callback을 다시 사용할 수 없다 | [registry L171](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/codex/codex-prompt-registry.ts#L171), [reply L139](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/codex/codex-structured-prompt-replies.ts#L139) |
| 오래된 화면·종료된 실행 | expectedRevision/pending 상태와 현재 item 소유자를 확인한다. Codex 답변 저장 전후에는 session 객체·fence·acquisitionGeneration·claim을 다시 확인한다 | [revision L51](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/native-chat/agent-session-wire/structured-agent-session-prompt-state.ts#L51), [세대 L149](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/codex/codex-structured-prompt-ownership.ts#L149) |
| 응답 유실 후 재요청 | 승인 결과와 operation receipt를 제공자 전달 전에 journal에 기록한다. 같은 선택의 재클릭은 저장된 결과로 답하며 다른 선택/오래된 상태는 거절한다 | [처리 L92](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/native-chat/agent-session-wire/structured-agent-session-turns-prompt.ts#L92) |
| 실패/불확실성 | 기록 뒤 전달 단계 예외에는 `answerUnconfirmed` 상태를 추가한다. 모바일도 UNKNOWN 응답이면 채팅 확인 안내를 표시한다. 저장된 결정과 도구 실행 완료를 구분해야 한다 | [기록/전달 L133](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/native-chat/agent-session-wire/structured-agent-session-turns-prompt.ts#L133), [모바일 L55](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/mobile/src/session/use-mobile-structured-prompt-responses.ts#L55) |
| 연결 복구·새 실행 구분 | daemon socket 단절은 먼저 재접속한다. attachOnly 요청에는 command/env를 넣지 않으며, 오래된 incarnation의 exit가 새 실행 상태를 지우지 않도록 검사한다 | [재접속 L75](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/daemon/daemon-pty-daemon-recovery.ts#L75), [attach L107](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/daemon/daemon-pty-spawn-request.ts#L107), [세대 L153](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/daemon/daemon-pty-adapter.ts#L153) |

상응하는 테스트 소스에는 동시/순차 중복 1회 전달, 같은 operation ID의 다른 선택 거절, receipt 저장 실패 rollback, 읽을 수 없는 receipt의 UNKNOWN, 취소와 답변의 경합이 포함돼 있다.
[receipt 테스트 L195](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/native-chat/agent-session-wire/structured-agent-session-prompt-answer-receipts.test.ts#L195),
[claim 경합 테스트 L152](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/codex/codex-structured-prompt-ownership.test.ts#L152).
이를 이번 환경의 테스트 PASS로 세지 않는다. 위 구조화 채팅 경로를 Claude raw PTY의 키 입력 안전성으로 일반화하지 않는다.

**다음 판단:** 재잠금 없이 소유권·요청 정체성·receipt·UNKNOWN 처리의 설계 근거를 확보했다. 1차 잠금 실기를 다시 요구하기보다 이 근거를 R1 상세 설계에 먼저 반영할 수 있다. 서비스 부모/서명/Keychain/TCC가 달라지는 실제 구현을 검증할 때에만 필요한 실기를 별도로 정한다. R1 구현 승인은 여전히 별도다.

후속 최종 검증: 합성 13개 재실행 통과, `bash -n scripts/ctx.sh`·`bash scripts/ctx.sh status`·`git diff --check` 통과. 수정 문서 6개의 로컬 링크 94개·코드 fence·공백·후속 원시 ID 미복사를 확인했다. 제품 코드 변경이 없어 Swift/Python 제품 회귀·앱 build는 재실행하지 않았다. Orca 테스트는 소스 대조만 했으며 실행 통과를 주장하지 않는다.
