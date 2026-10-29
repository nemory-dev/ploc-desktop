# M0: Codex·Claude 실행 경로 검증

> 실행 방식: 현재 세션에서 조사 → 합성 환경 검증 → 결과 정리를 수행한다. 사용자 요청에 따라 진행하며 commit/push는 하지 않는다.

**Goal:** 기존 구독으로 Codex·Claude를 실행할 수 있는 범위와 인증·승인·중단·재개 경로를 확인한다.

**Architecture:** 앱 코드를 변경하지 않고 공식 문서, 설치 CLI 도움말/스키마, 로컬 상태, 합성 세션의 실제 결과를 대조한다.
기술적으로 실행됐다는 관찰과 제3자 배포 허용을 구분한다. 인증 파일·토큰을 직접 읽거나 복사하지 않는다.

**Tech Stack:** 기존 Codex CLI·Claude Code CLI, Python 표준 라이브러리(일회성 검사), 임시 합성 작업 폴더.

## 실행 계획

- [x] 공식 인증/구독/배포 조건 및 승인·중단·재개 프로토콜 확인.
- [x] 설치 버전·도움말·Codex JSON Schema 확인. 구독 인증은 CLI의 상태 명령으로만 확인하고 계정 식별값은 출력/문서에서 제외.
- [x] API/provider 환경 변수는 이름의 존재 여부만 확인. 구독 실험 자식 프로세스에서는 API key·외부 provider override를 제외하고 임의 API 과금으로 fallback하지 않음.
- [x] 합성 입력만 사용하는 새 세션에서 작은 실행과 세션 ID 기반 재개 확인. 기존 사용자 세션은 재개하지 않음.
- [x] 승인 요청·거절·허용, 중단 요청/종료와 재개를 확인. 승인 대상은 합성 폴더의 고정된 무해한 동작만 사용.
- [x] 네트워크·로그인·구독 한도 또는 지원 경로가 막히면 실패로 기록. API key 추가·로그인/로그아웃·CLI 업그레이드는 수행하지 않음.
- [x] 문서 링크/순서/상태·맥락 규칙 검증과 `git diff --check`. 앱 코드 변경이 없으면 과거 Swift/Python 결과를 이번 검증으로 재표시하지 않음.

## 실험 경계

사용자는 M0 실행을 요청했다. 외부로 보내는 것은 이 검증을 위한 합성 문구·합성 파일뿐이다.
제품 내부 문서·개인 기록·기존 세션·자격증명은 모델 입력에 넣지 않는다.
제공자 자체의 인증 저장소와 새 합성 세션 기록이 생성/갱신될 수 있다. 기존 인증 설정을 변경하거나 토큰을 복제하지 않는다.
영구 프로젝트 설정·MCP·hook·plugin을 설치하지 않고 기본 제공자 안전/승인 정책을 우회하지 않는다.
현재 CLI와 최신 문서가 다르면 설치 스키마/실제 응답에 맞추되 미지원 기능을 성공으로 표시하지 않는다.

## 1. 결론과 판정 범위

2026-10-18: **이 Mac의 기존 구독 로그인으로 두 CLI의 합성 실행·승인 거절/허용·중단·재개를 관찰했다.**
제품 실행 경로의 기술 검증 1차 결과이며, SwiftUI 앱 통합·배포·제3자 구독 로그인 제공의 승인 결과가 아니다.
M1은 개인 로컬 연결 실험과 배포용 인증을 분리해야 한다. 두 제공자의 구독을 모든 사용자/배포 방식에 제공한다고 약속하지 않는다.
후속 Orca 조사에서 원본 CLI 실행을 통한 구독 이용 경로를 확인했다. Claude Code 호스팅의 명시적 허용 조건과
자체 SDK 앱의 제한을 구분하고, Codex 유료 배포 인증은 별도 조건으로 남긴다. 아래 §2의 판정을 따른다.

| 구분 | Codex | Claude |
|---|---|---|
| 설치 버전 | `codex-cli 0.160.0` | `Claude Code 2.1.301` |
| 기존 로그인 관찰 | `codex login status`, app-server `account/read(refreshToken:false)`의 `account.type=chatgpt` | `claude auth status`의 `loggedIn=true`, `authMethod=claude.ai`, 구독 종류 존재 |
| 합성 실행 | app-server 새 thread에서 `M0_READY` 응답, turn `completed` | CLI 새 session에서 `M0_READY`, `is_error=false` |
| 프로세스 재시작 후 재개 | 같은 thread ID로 `thread/resume`, 앞선 합성 표식 회상 | 새 CLI 프로세스의 `--resume`에서 같은 session ID와 합성 표식 회상 |
| 승인 거절 | command approval에 `decline`, command item `declined`, 출력 미발생 | `can_use_tool`에 `deny`, 합성 대상 파일 미생성 |
| 승인 허용 | 같은 고정 print 명령에 `accept`, command exit 0와 기대 출력 | 정확한 합성 Write 요청에 `allow`, 고정 본문과 파일 일치 |
| 생성 중 중단 | 첫 응답 delta 이후 `turn/interrupt`, turn `interrupted` | 첫 텍스트 delta 이후 SIGINT, result `error_during_execution`, `is_error=true` |
| 중단 후 재개 | 같은 thread에서 후속 응답 성공 | 같은 session ID 재개와 최초 표식 회상 성공 |

API key/별도 provider override 환경 변수는 검사 대상에서 발견되지 않았고 자식 환경에서도 제외했다.
Claude init의 `apiKeySource=none`도 확인했다. 이는 기존 구독 인증 경로에서 성공했다는 근거다.
실제 청구 명세·최종 비용·전체 계정 한도는 대조하지 않았으며 `total_cost_usd`를 구독의 별도 청구액으로 해석하지 않는다.
공식 로그인 UI의 신규 로그인·철회·만료 강제·계정 전환은 이번에 실행하지 않았다.

## 2. 공식 지원과 배포 경계

### Codex

- app-server는 자체 UI에서 인증·대화·실행 이벤트·승인·중단을 통합하는 공식 연결 경로다.
- 기존 로컬/오픈소스 앱의 app-server 인증과 유료/호스팅 서비스의 인증 조건을 구분한다.
  공식 문서는 상용/호스팅 서비스에 기존 app-server 인증을 허용하지 않으며 Sign in with ChatGPT 경로를 안내한다.
- Sign in with ChatGPT의 오픈소스/로컬 ChatGPT plan usage와 유료/원격 호스팅 배포도 구분된다.
  이 프로젝트를 공개하거나 별도 client를 등록하거나 사용자 계정 권한을 새로 승인받는 작업은 하지 않았다.
- 로컬 CLI의 ChatGPT 로그인 성공이 이 앱의 배포용 client 등록/권한까지 증명하지 않는다.

근거: [App Server — Auth endpoints](https://learn.chatgpt.com/docs/app-server#auth-endpoints),
[Sign in with ChatGPT — plan usage](https://developers.openai.com/siwc/token-sharing-open-source),
[Quickstart](https://developers.openai.com/siwc/quickstart).

### Claude

- 사용자가 직접 사용하는 Claude Code CLI는 구독 로그인과 `-p`/스트리밍/세션 재개 경로를 문서화한다.
- `--bare`는 구독 OAuth/키체인을 읽지 않는 별도 모드다. 구독 실험은 인증을 유지하면서 사용자 확장을 끄는 `--safe-mode`를 사용했다.
- 공식 Legal and compliance 문서는 제품 안에서 Claude Code를 실행하는 조건을 명시한다. Commercial Terms 동의,
  원본 바이너리 유지, 내장 인증 방법 유지, 사용자 본인의 인증과 직접 과금, 사용량 재판매/중개 금지가 조건이다.
  사용자가 원본 Claude Code에 자기 구독으로 로그인하는 것은 호스팅 플랫폼에서도 배제하지 않는다고 명시한다.
- 동시에 Agent SDK 문서는 사전 승인 없는 제3자 제품의 claude.ai 로그인/구독 한도 제공을 제한하고 API key를 안내한다.
  앱이 Claude.ai 자격증명/세션 토큰을 수집·저장·중개해서는 안 된다. 로그인은 Anthropic 자체 흐름에서 완료해야 한다.
- 따라서 원본 CLI를 실행하는 터미널 호스트는 조건에 맞춰 설계할 수 있다. Orca처럼 SDK로 원본 CLI를 구동하는 자체 채팅 UI까지
  같은 예외에 해당하는지는 공개 구현만으로 확정하지 않는다. 직접 stdio를 쓰거나 SDK를 생략하는 것도 허용 조건의 우회 근거가 아니다.

근거: [Authentication](https://code.claude.com/docs/en/authentication),
[Programmatic execution](https://code.claude.com/docs/en/headless),
[Agent SDK overview — Get started](https://code.claude.com/docs/en/agent-sdk/overview#get-started),
[Legal and compliance — 제품 호스팅/인증 조건](https://code.claude.com/docs/en/legal-and-compliance).

### Orca의 실제 연결 방식 — 2026-10-18 후속 조사

공식 Orca 문서와 공개 저장소의 커밋 `fc24ac37155f8729dbc94c8eaaa6becb4f35bcd7`을 대조했다.
이 커밋의 관련 소스 14개와 LICENSE를 임시 폴더에 내려받아 정적으로 읽었다. Orca를 설치/실행하거나
사용자 자격증명을 열어보지 않았다. 웹 문서는 조회 시점 자료이며 이 커밋과 같은 릴리스라고 가정하지 않는다.

| 경로 | 확인한 구현/공식 설명 | 우리 앱에 주는 의미 |
|---|---|---|
| 일반 터미널 | 사용자가 Codex·Claude Code 설치 후 터미널에서 로그인. Orca가 해당 CLI를 worktree cwd로 실행 | Orca가 사용자 대신 모델 API 비용을 부담하는 구조가 아니라 사용자 CLI의 인증을 이용하는 경로 |
| Codex 기본 계정 | 실제 `~/.codex` 사용. 추가 관리 계정은 계정별 home에서 실행, 실행 중 프로세스는 시작 때의 home 유지 | MVP는 기본 계정 하나로 시작하면 계정별 인증 복제/전환 구현이 불필요 |
| Codex 자체 채팅 | 장기 실행 `codex app-server` 자식 프로세스와 stdio JSON-RPC, handshake/request ID/timeout 관리 | M0에서 실험한 연결 형태와 같음. 유료 배포 인증 허용까지 증명하지는 않음 |
| Claude 자체 채팅 | `@anthropic-ai/claude-agent-sdk` 옵션을 구성하고 `pathToClaudeCodeExecutable`에 사용자 CLI 경로 지정. SDK 번들 바이너리를 제외한다는 소스 설명 | 수정되지 않은 CLI를 실행한다는 기술 구조 확인. 제3자 SDK 앱의 구독 허용 여부는 별도 판정 |
| 계정 추가 | Codex는 계정별 `CODEX_HOME`으로 `codex login`, Claude는 계정 폴더에서 `claude auth login --claudeai` 실행 | 제공자 로그인 흐름을 호출함. Orca 전체를 ‘인증 파일을 전혀 읽거나 관리하지 않는 앱’으로 설명하면 부정확 |

Orca 문서: [Claude Code](https://www.onorca.dev/docs/agents/claude-code),
[Codex](https://www.onorca.dev/docs/agents/codex), [자체 채팅](https://www.onorca.dev/docs/agents/native-chat).
고정 소스:
[Claude 로그인 L71](https://github.com/stablyai/orca/blob/fc24ac37155f8729dbc94c8eaaa6becb4f35bcd7/src/main/claude-accounts/claude-login-session.ts#L71),
[Claude SDK/원본 CLI L35–93](https://github.com/stablyai/orca/blob/fc24ac37155f8729dbc94c8eaaa6becb4f35bcd7/src/main/claude/claude-structured-launch-resolution.ts#L35),
[Codex 연결 L32–54](https://github.com/stablyai/orca/blob/fc24ac37155f8729dbc94c8eaaa6becb4f35bcd7/src/main/codex/codex-app-server-connection.ts#L32),
[Codex 로그인 L296–318](https://github.com/stablyai/orca/blob/fc24ac37155f8729dbc94c8eaaa6becb4f35bcd7/src/main/codex-accounts/codex-login-session.ts#L296),
[기본/관리 home](https://github.com/stablyai/orca/blob/fc24ac37155f8729dbc94c8eaaa6becb4f35bcd7/src/main/codex-accounts/runtime-home-service-home-routing.ts#L127).
Orca 소스의 [MIT 라이선스](https://github.com/stablyai/orca/blob/fc24ac37155f8729dbc94c8eaaa6becb4f35bcd7/LICENSE)는
Orca 코드의 이용 조건이다. 제공자의 구독/API/상표 권한이나 Orca의 별도 계약 여부를 증명하지 않는다.

### 별도 API 과금 없는 배포: 현재 판정과 권장 경로

| 대상 | 판정 | 남은 조건 |
|---|---|---|
| 현재 Mac에서 기존 구독 CLI 실행 | 기술 확인 | 앞선 합성 관찰이며 이번 후속 조사에서 모델 실행을 반복하지 않음 |
| Claude 원본 CLI 터미널 호스트 | 명시된 조건에 맞춘 제품 실행 경로 있음 | Commercial Terms, 원본/인증 방법 유지, 본인 인증·직접 과금, 자격증명 중개 금지 준수 |
| Claude SDK 기반 자체 채팅 + 구독 | 배포 허용 미확정 | 원본 CLI 호스팅 예외와 SDK 제한의 적용 범위를 정확한 구성으로 확인. Orca의 존재를 승인 근거로 삼지 않음 |
| Codex 로컬/오픈소스 앱 | 공식 문서에 경로 있음 | 기존 app-server 인증은 계속 사용 가능하다는 설명. 신규 통합은 Sign in with ChatGPT 권장, 대상 자격/사용자 승인 확인 |
| Codex 유료/호스팅 서비스 | 기존 app-server 인증을 그대로 배포 근거로 사용 불가 | Sign in with ChatGPT의 유료/원격 앱 파트너 경로 확인. 단순 터미널 호스트와 인증 통합의 경계도 별도 확인 |

OpenAI의 새 [ChatGPT plan usage](https://developers.openai.com/siwc/token-sharing-open-source)는 자격이 있는 사용자 구독으로
요청을 실행하는 공식 경로다. 유료/원격 앱은 관심 등록 경로를 안내하고, [Quickstart](https://developers.openai.com/siwc/quickstart)는
상용 파트너 제한 시험과 선택된 비공개 client를 구분한다. [app-server 연결 안내](https://developers.openai.com/siwc/token-sharing-open-source/codex-app-server)는
이 공식 흐름에서 발급받은 앱 자신의 토큰을 자식 프로세스에 전달한다. 기존 CLI 토큰을 추출하는 방식과 다르다.
이는 ‘Responses API를 쓰면 반드시 별도 API key 과금’이라는 뜻도 아니다. 승인된 구독 사용 scope와 실제 요청 자격이 기준이다.

M1 권장안은 **사용자 설치 원본 CLI + 기본 계정 하나 + 제공자 자체 로그인 + 로컬 작업/검토/맥락 보존**이다.
Claude는 먼저 터미널 호스트로 검증하고, 자체 채팅은 위 조건을 확인한 후 채택한다. Codex의 app-server 로컬 실험은 이어가되
유료 배포를 약속하지 않는다. 무료 로컬 배포·공개 소스 여부·유료 제품 형태는 사용자가 아직 확정하지 않았다.
추가 계정 수집·토큰 복제·공유 계정·인증 프록시·한도 초과 시 API 자동 전환은 MVP에 넣지 않는다.

‘별도 API 과금 없음’은 사용자 구독 한도 안에서 이용한다는 제품 목표다. 무제한/추가 비용 0원을 보장하지 않는다.
API key/provider 설정이 선택된 경우를 감지해 과금 경로를 명시하고, 한도/추가 사용량/credits/조직 정책을 제공자별로 확인해야 한다.
맥락 전달·경험 초안 생성도 CLI를 호출하면 같은 구독 한도와 지연을 사용하므로 별도 호출 수/사용량을 관측한다.
로그인 만료·한도 소진은 사용자 조치 대기로 전환하고 유료 API로 자동 전환하지 않는다.

## 3. 연결·승인·중단·재개 계약

### Codex: 설치 버전 app-server JSON-RPC

인증 없는 별도 `CODEX_HOME`에서 JSON Schema 314개를 생성해 정적 지원을 확인했다.
실제 구독 실험은 CLI 자신이 기존 인증 저장소를 사용하게 했으며 인증 파일을 복사/파싱하지 않았다.

| 단계 | 메서드/응답 | 앱 구현 요구 |
|---|---|---|
| 연결 | stdio, `initialize` → `initialized` | 연결별 handshake, CLI 버전/스키마 호환 검사 |
| 인증 확인 | `account/read`의 account type, `account/updated` | 계정 식별값은 로컬 보호. API key/ChatGPT를 구분해 과금 경로 표시 |
| 새 로그인 | `account/login/start`의 브라우저/기기 코드, 완료 알림·취소 | 스키마/문서 확인만 함. 기존 토큰을 앱이 복사하거나 임의 OAuth를 구성하지 않음 |
| 실행/재개 | `thread/start`, `thread/resume`, `turn/start` | 앱 task ID와 provider thread/turn ID 분리. 이번에는 새 합성 thread만 재개 |
| 승인 | `item/commandExecution/requestApproval`에 동일 request ID로 `accept`/`decline` | run/thread/turn/item/request별 연결. 고정 print 명령 하나만 허용했으며 session 전체 허용은 미실험 |
| 중단 | `turn/interrupt` → `turn/completed.status=interrupted` | 중단 요청과 실제 완료 구분, 응답 전에 실행이 끝난 경합 처리 |
| 재연결 | 프로세스 재시작 → 같은 thread 재개 | 실행 여부 불확실한 명령을 다시 보내지 않음. 먼저 상태/이력 확인 |

파일 변경 승인·네트워크 승인·권한 확장·사용자 입력은 공식 프로토콜의 별도 요청이다.
이번 실제 승인은 command 한 종류이며, 나머지를 같은 UI/응답 구조라고 가정하지 않는다.
CLI가 보여주는 shell wrapper까지 정확히 파싱해 고정 명령/합성 cwd가 맞을 때만 허용했다. 일반 실행용 보안 판별기를 만든 것이 아니다.

### Claude: 사용자 CLI와 양방향 스트림

실행·재개는 `claude -p`, `--output-format stream-json`, `--resume`로 확인했다.
사용자 확장/지침/MCP 로딩은 safe-mode·strict MCP·slash command 비활성화로 차단했고, 표식 실험의 도구는 제거했다.
승인 실험에서는 Write 하나만 노출해 합성 경로/고정 본문 일치 여부를 검사했다.

| 단계 | 경로 | 확인 범위 |
|---|---|---|
| 인증 | `claude auth status`, CLI 자체 로그인/키체인 | 읽기 전용 상태 확인. `/login`은 일반 `-p` 턴에서 지원되지 않으므로 초기 로그인 동선 별도 필요 |
| 실행/재개 | 새 `--session-id`, 이어서 `--resume` | 새 프로세스에서 같은 ID와 표식 회상 확인. `--continue`의 마지막 세션 추측은 사용하지 않음 |
| 승인 host | 양방향 `stream-json`, `--permission-prompt-tool stdio`, control initialize | SDK 공식 소스의 wire 구현을 참고한 설치 버전 실험. 안정된 공개 API로 확정하거나 앱에 편입하지 않음 |
| 승인 응답 | `control_request(can_use_tool)` → 같은 request ID의 `control_response` | deny 시 파일 없음, allow+updatedInput 시 정확한 합성 파일 생성 |
| 중단 | 생성 delta 후 SIGINT | 오류 result를 관찰하고 같은 session 재개 성공. SIGTERM 강제 종료/실행 중 Bash 자식 정리는 문서 확인만 함 |
| 지원 경로 선택 | 정식 SDK callback 또는 사용자 CLI 터미널 UI | 배포 인증 조건·Swift helper 의존성·안정성 검증 후 선택. raw 내부 wire를 배포 근거로 사용하지 않음 |

일반 `-p` 실행에 승인 host가 없으면 승인 대상을 거절할 수 있다. `--allowedTools`는 허용 목록의 도구를
미리 승인하는 기능이지 모든 실행에 호출되는 승인 callback이 아니다. `dontAsk`와 prompts none도 승인 UI의 대체가 아니다.
headless 승인 도중 stdin을 닫으면 host 응답을 보낼 수 없으므로, 양방향 연결의 수명과 취소/늦은 응답을 설계해야 한다.

근거: [Permission controls](https://code.claude.com/docs/en/agent-sdk/permissions),
[SDK 공식 subprocess transport](https://github.com/anthropics/claude-agent-sdk-python/blob/main/src/claude_agent_sdk/_internal/transport/subprocess_cli.py),
[SDK 공식 control protocol](https://github.com/anthropics/claude-agent-sdk-python/blob/main/src/claude_agent_sdk/_internal/query.py).
`main` 소스는 조사 참고 자료다. M1에서 SDK를 선택하면 고정 버전과 대응 CLI로 다시 계약 검증한다.

## 4. 실제로 발견한 경계

1. **중단 경합:** Codex `turn/start` 응답 직후 즉시 interrupt를 보내자 `no active turn to interrupt`가 반환됐다.
   생성 delta 이후 요청에서는 `interrupted`를 관찰했다. 시작 응답·실제 실행·완료/중단은 별개 상태로 처리해야 한다.
2. **종료 코드와 성공:** Claude SIGINT 뒤 process exit는 0이었지만 result는 `is_error=true`, `error_during_execution`이었다.
   종료 코드 0으로 작업 완료를 표시하면 안 된다.
3. **승인 거절과 최종 응답:** Claude의 Write를 거절해도 result 자체는 success일 수 있었다. 파일은 생성되지 않았다.
   모델 응답 성공과 요청한 동작/사용자 목표 성공을 구분한다.
4. **키체인 접근:** 파일/네트워크 sandbox 안의 Claude 상태는 로그인 없음이었지만, 허용된 native 실행에서는 구독 로그인이 확인됐다.
   이를 계정 로그아웃으로 오판하지 않는다. 서명한 `.app`·App Sandbox·키체인 동선은 별도 미검증이다.
5. **가드의 보수적 거절:** 첫 Codex 승인 가드는 CLI의 shell wrapper를 일치하지 않는 명령으로 보아 거절했다.
   wrapper 내부 명령과 cwd를 정확히 검사한 뒤에만 허용했고 실제 기대 출력을 확인했다. 문자열 포함만으로 승인하지 않았다.

## 5. 재현 및 후속 검증

새 합성 폴더에서 수행하고 기존 세션/사용자 저장소를 대상으로 삼지 않는다. 아래 상태 명령의 원시 출력에는 계정 정보가
있을 수 있으므로 공유 문서·진단 로그에 그대로 저장하지 않는다. 모델 요청은 구독 한도를 사용한다.

```sh
codex --version
codex app-server --help
codex login status
claude --version
claude --help
claude auth status
```

스키마는 별도 인증 없는 profile에서 생성한다.

```sh
ploc_m0_root="$(mktemp -d /private/tmp/ploc-m0.XXXXXX)"
mkdir "$ploc_m0_root/profile" "$ploc_m0_root/schema" "$ploc_m0_root/workspace"
CODEX_HOME="$ploc_m0_root/profile" codex app-server generate-json-schema --out "$ploc_m0_root/schema"
```

실제 관찰은 임시 Python 표준 라이브러리 host로 위 메서드/CLI를 구동했다. 표식은 `M0_CEDAR_731`,
`M0_PINE_852`, 승인 명령은 `python3 -c "print('M0_APPROVAL_OK')"`, Write 본문은 `M0_WRITE_OK`와 개행이었다.
원시 세션 ID·계정 정보·로그·임시 host는 저장소에 포함하지 않는다. 이 문서의 결과표는 기대 출력과 실제 이벤트 대조 요약이다.
임시 host는 제품 코드/회귀 테스트 도구가 아니다. 재현하려면 해당 버전의 protocol에 맞는 host가 필요하며,
M1 구현 시 bounded transport/상태 reducer의 합성 테스트로 정식 재현 경로를 만든다.

M1 착수 전 남은 검증:

- [ ] 앱의 공개/비공개/유료/호스팅 배포 형태에 맞는 구독 인증 경로와 제공자 허용 범위 확정.
- [ ] Claude 원본 CLI 호스팅 조건을 지키는 터미널 경로와 SDK 자체 채팅의 허용 범위를 구분해 확정.
- [ ] Codex 유료 배포 시 Sign in with ChatGPT 대상 자격/파트너 경로 확인. 공개 소스로 전환하거나 client를 등록하는 일은 별도 결정.
- [ ] 실제 `.app`에서 CLI 탐색·키체인/파일 권한·서명·재실행 확인. CLI 설치/버전 불일치·연결 불가 안내 설계.
- [ ] 제공자별 승인 종류·승인 중 취소·중복/만료 응답·연결 종료와 늦은 이벤트 처리의 합성 계약 테스트.
- [ ] 파일 변경·Bash 자식 프로세스 중단/정리·모델 요청 중 네트워크 단절·만료/한도 오류·계정 전환 검증.
- [ ] thread resume의 현재 코드 확인과 작업 전 변경 보존. 과거 JSONL 조회의 완전성 실패를 실행 재개 성공으로 덮지 않음.

실행 통합이 구현되지 않았으므로 Swift build/test는 이번 M0 증거가 아니다. 이번 변경은 제품/맥락 문서이며
문서 정합성 검사 결과는 아래 검증 기록에 별도로 남긴다.

## 6. 이번 변경 검증

- 합성 실행 관측의 13개 확인 항목을 기대 결과와 대조해 모두 충족했다. 구독 인증 경로/프로세스 재개/중단/승인 거절·허용의
  관측 검사이며 앱 회귀 테스트 13개를 추가한 것이 아니다. 초기 실패·보수적 거절도 §4에 남겼다.
- 변경 문서 9개의 코드 펜스와 상대 파일 링크 대상 74개를 검사했고 누락이 없었다.
- `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`가 통과했다. 규칙 정본의 심볼릭 링크도 유지됐다.
- 앱/수집 도구/테스트/패키지/DB를 수정하지 않아 Swift/Python 전체 테스트와 release 빌드는 재실행하지 않았다.
  후속 앱 구현 시 `swift test`, `python3 -m unittest discover -s tests -v`, `bash scripts/build-macos.sh`를 변경 범위에 맞춰 실행한다.
- 개인 원문·계정 식별값·토큰·합성 세션 ID·원시 로그는 변경 파일에 넣지 않았다. commit/push/배포는 하지 않았다.
- Orca 후속 조사: 고정 커밋의 소스 14개와 LICENSE를 정적으로 대조했다. 다운로드한 코드는 실행하지 않았다.
  후속 반영 뒤 변경 문서 9개/상대 링크 76개/코드 펜스, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`,
  `git diff --check`를 확인했다. 이번 후속 조사에서는 모델 호출·인증 변경·추가 구독 사용 실험을 하지 않았다.
