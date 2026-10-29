# M7-R0 잠긴 Mac 기술 검증 실행 계획

작성일: 2026-10-21. 계획 작성 당시 실기는 미실행이었다. 이후 사용자 요청으로 R0 실행을 시작했으며
1차 핵심 항목은 실제로 확인했다. 전체 gate와 남은 항목은 [실행 결과](m7-r0-validation-results.md)를 따른다.
아래 체크/빈 결과 표는 절차 템플릿이며 실제 판정의 정본은 결과 문서다.
후속 실행자는 `superpowers:executing-plans`를 적용해 단계별 근거를 확인한다. 사용자 요청 전 구현/검증을 시작하지 않는다.

**목표:** 로그인 후 화면이 잠긴 Mac에서 Claude·Codex의 새 프로세스/세션 생성, 승인 거절·허용, 정확한 세션 재개가 가능한지 판정한다.

**구조:** 먼저 사용자가 익숙한 Orca 모바일 흐름을 기준선으로 관찰하고, 같은 합성 과제를 원본 CLI/임시 probe로 분리 검증한다.
Orca relay·PTY·구조화 채팅의 성공과 Ploc 서비스의 성공을 구분한다. 정식 서비스/모바일/relay는 만들지 않는다.

**도구:** 설치된 원본 CLI, 기존 Orca/휴대폰 연결, Python 표준 라이브러리의 PTY·subprocess·JSON, 로컬 합성 파일.
CLI/SDK/Orca 업그레이드·새 의존성·전역 설정·인증 복제는 없다.

## 1. 승인과 결과 판정

문서 승인 후 사용자가 R0 실행을 요청했다. 아래 합성 범위·기존 구독 사용·일시적 잠금/절전 방지를 설명하고 진행한다.
휴대폰의 Wi-Fi 전환·Mac 잠금/해제·실제 승인 선택은 사람이 수행한다. 연결/승인 수단이 없으면 해당 항목을 `BLOCKED`로 남긴다.
Mac 로그인 암호를 수집하거나 잠금 화면을 우회하지 않는다. 기존 M5/M6 후속 검증의 범위를 이 요청으로 확대하지 않는다.

| 판정 | 의미 |
|---|---|
| PASS | 정해진 경로·버전·잠금 구간과 결과 근거 모두 확인 |
| FAIL | 조건을 갖췄으나 기대 결과와 다름. 원인/영향/복구를 기록 |
| BLOCKED | 휴대폰 조작·인증·한도·권한·도달 경로가 없어 시도 불가 |
| NOT_EXERCISED | 예: 실제 승인 요청이 발생하지 않음. 성공으로 집계하지 않음 |
| UNKNOWN | 전송/실행 여부나 세션 정체성이 불명확. 자동 재전송 금지 |

필수 T3~T6은 제공자별로 판정한다. 한 제공자만 성공하면 전체 PASS가 아니다.
Orca 기준선만 성공하면 `Orca 경로 확인`이며 Ploc 독립 실행 가능성은 미확인이다.
R0 통과는 R1 상세 설계의 입력이다. 정식 LaunchAgent·서명/TCC·앱 종료 유지·제공자 상용 인증·LTE 제품 품질을 통과시킨 것이 아니다.

## 2. 준비물과 변경 경계

- 같은 Mac에 설치/로그인된 Codex·Claude, 전원·네트워크, 사용자가 조작 가능한 휴대폰/기존 Orca 페어링.
- 개인 저장소 밖 임시 폴더. `seed.txt`와 고정 표식만 모델 입력으로 사용한다. 개인 원문/현재 저장소의 문서·코드는 보내지 않는다.
- 제공자별 독립 cwd/세션/승인 대상. canonical 경로와 CLI 실제 경로를 기록한다. 기존 사용자 세션은 열거나 재개하지 않는다.
- folder trust는 잠금 전 사용자가 합성 폴더에 한정해 확인한다. 최초 프로젝트 신뢰와 개별 도구 승인을 구분한다.
- 계정 상태는 loggedIn/authMethod/provider type만 필터링한다. 계정 ID·이메일·token·전체 환경·Keychain 내용은 출력하지 않는다.
- 최초 예산 제안: 독립 CLI probe 사용자 입력 턴은 제공자당 최대 8개, Orca 기준선은 제공자당 최대 4개. 실제 모델 호출 수와 다르다.
  실행 승인 시 이 예산을 확인한다. 한도를 넘거나 추가 사용량/credit/API 경로가 요구되면 중단한다.
- 모델 응답/승인 발생 대기 120초, 사람이 승인할 대기 180초, 중단 확인 15초를 제안한다. 초과는 관측값을 남기고 자동 반복하지 않는다.
- 시스템 잠자기·네트워크 단절을 FAIL 원인에서 구분한다. 강제 token 만료·로그아웃·재부팅·덮개 닫힘은 이 1차 실험에서 실행하지 않는다.

### 후속 실행 때만 만들 파일

| 경로 | 역할 |
|---|---|
| `/private/tmp/ploc-remote-r0.XXXXXX/` | `mktemp`가 정할 실험 root. 실제 경로는 로컬 manifest에만 보존 |
| root의 `codex/`, `claude/`, `orca-reference/` | 합성 입력·허용/거절 결과 파일. 경로별 실행 분리 |
| root의 `probe/codex_rpc.py` | 현재 CLI stdio JSON-RPC의 handshake/세션/승인/중단을 관찰하는 일회용 probe |
| root의 `probe/claude_pty.py` | AppKit 없는 원본 CLI PTY·명시 입력·크기·출력·종료 관찰 |
| root의 `evidence/manifest.json`, `events.jsonl` | 0600 로컬 관측·정확한 세션/프로세스 식별. 비밀값/인증 원문 제외 |
| `docs/m7-r0-validation-results.md` | 실행 후에만 작성할 공유 결과. 익명 case ID·버전·판정·한계만 기록 |

위 경로는 원래 계획이다. 실행 중 재부팅/임시 root 유실을 확인해 새 실험 파일은 사용자 캐시의 전용 공간에 보존한다.
기존 공간/handle에 입력을 재전송하지 않는다. probe는 제품 구현에 편입하지 않으며 `Sources/`, `Package.swift`, build/CI, 원문 SQLite를 수정하지 않는다.
실험 root는 0700, 근거 파일은 0600으로 만든다. 종료 후 자동 삭제하지 않고 보존 위치/정리 대상을 사용자에게 안내한다.

## 3. T0 조사와 실행 전 확인

### 2026-10-22 후속 반복 범위

후속 변경: 사용자 피드백으로 재잠금 요청을 취소하고 Orca 고정 소스 분석을 우선했다. 아래 예산 중 실제 사용은 제공자별 대조군 1턴이며 잠금 후 반복은 미실행이다. 합성 13개·대조군·소스 대조와 정리 결과는 [결과 문서](m7-r0-validation-results.md)를 따른다. 재잠금은 코드로 해소할 수 없는 환경 차이가 구체화될 때만 다시 요청한다.

- 사용자 후속 요청으로 늦은·중복·이전 연결 세대 승인을 먼저 무모델 합성 transport에서 검사한다. 일회용 guard의 결과이며 제품/원본 제공자 방어 검증과 구분한다. Claude raw PTY의 과거 키는 재전송하지 않는다.
- 추가 반복 예산은 제공자별 사용자 입력 최대 6턴(대조군·잠금 후 새 세션·거절·허용·정확한 재개 5턴 + 실패 시 예비 1턴), 두 제공자 합계 최대 12턴이다. 자동 재시도·API 과금 fallback은 없다. 기존 Orca 메뉴 추가 관찰에 모델 요청이 필요하면 이 예산과 별도로 확정한다.
- 설치된 Codex 0.163.0 native executable과 Claude 2.1.306 versioned executable을 직접 지정한다. wrapper/심볼릭 링크와 실제 바이너리 경로·SHA-256·버전을 보호된 manifest에 기록하고 각 실행 전후 대조한다. 다르면 해당 반복은 중단/미확인 처리한다.
- Claude 자동 업데이트는 실험 자식 프로세스의 `DISABLE_AUTOUPDATER=1`로만 억제한다. 전역 설정·설치본·계정은 변경하지 않는다. 세션 한정 safe-mode/manual·확장 제외는 1차와 동일하다.
- 새 합성 하위 공간/근거를 기존 보호 캐시에 만들며 1차 파일과 세션을 덮어쓰지 않는다. runtime/handle을 다시 확인하고 사용자가 준비되기 전 잠금을 가정하지 않는다.
- 사람의 폴더 신뢰·승인 입력과 Mac 잠금/LTE 전환 시점을 이 채팅에서 안내한다. 승인 대기 180초·모델 대기 120초·종료 확인 15초를 유지한다. timeout/한도/권한 문제는 기록하고 자동 성공/재전송하지 않는다.

- [ ] 기존 변경과 세 맥락 문서를 다시 확인한다. 개인 프로젝트에서 실행 중인 CLI를 중단하지 않는다.
- [ ] Mac/CLI/Orca 데스크톱·모바일 버전과 UI 모드(Chat UI/원본 터미널), 연결 경로(relay/Tailscale/LAN)를 구분한다.
- [ ] 설치 도움말/스키마를 다시 확인한다. 아래 읽기 명령의 결과를 필요한 항목만 기록한다.

```bash
sw_vers
uname -m
command -v codex
command -v claude
command -v orca
codex --version
claude --version
codex app-server --help
claude --help
pmset -g custom
pmset -g assertions
```

`orca`가 PATH에 없으면 설치 앱의 버전을 UI에서 읽는다. 실험을 위해 설치/업그레이드하지 않는다.
`codex login status`, `claude auth status`, app-server `account/read(refreshToken:false)`는 후속 probe가 출력 필드를 제한해 검사한다.
인증 파일을 읽거나 auth login/logout을 실행하지 않는다. 로컬 구독 확인 실패/관리 정책 충돌은 BLOCKED다.

- [ ] [현재 설정 코드](../Sources/PlocCore/CLIConfiguration.swift), [M0 계약](m0-runtime-validation.md), [M2 제한](m2-implementation.md)을 대조한다.
  구독 경로·세션별 안전 설정을 유지하고 API/provider override 환경은 넘기지 않는다. 설정 파일은 수정하지 않는다.
- [ ] 기존 MCP/hooks가 외부 동작을 만들 수 있는지 확인한다. 첫 probe는 세션 한정으로 이를 제외하되 변경한 범위를 기록한다.
  일반 구현 설정과 다른 제한 probe의 성공을 동일 환경 성공으로 표시하지 않는다. 원래 설정 확인은 R1 후속 과제다.

## 4. T1 합성 환경과 잠금 관측 준비

- [ ] 실행 승인 후 다음 명령으로 root를 만든다. 로컬 경로 변수는 같은 실행 셸에 유지한다.

```bash
umask 077
PLOC_REMOTE_R0_ROOT="$(mktemp -d /private/tmp/ploc-remote-r0.XXXXXX)"
mkdir "$PLOC_REMOTE_R0_ROOT/codex" "$PLOC_REMOTE_R0_ROOT/claude" "$PLOC_REMOTE_R0_ROOT/orca-reference" "$PLOC_REMOTE_R0_ROOT/probe" "$PLOC_REMOTE_R0_ROOT/evidence"
printf 'synthetic remote validation only\n' > "$PLOC_REMOTE_R0_ROOT/codex/seed.txt"
printf 'synthetic remote validation only\n' > "$PLOC_REMOTE_R0_ROOT/claude/seed.txt"
```

Git이 필요한 앱 경로만 해당 합성 cwd에서 `git init -q`한다. 첫 실험에 worktree는 필요 없다.
저장소 commit/push와 fixture commit은 하지 않는다. 앱 경로의 저장 위치는 README의 `--storage-directory` 방식으로 분리한다.

- [ ] 폴더 신뢰/로그인 상태를 잠금 전에 준비하고 기존 합성 CLI가 종료됐는지 확인한다. 새 세션 시험은 provider CLI PID가 없는 상태에서 시작한다.
- [ ] 사용자와 시각을 맞춘다. 사용자가 `Control+Command+Q`로 잠그고 잠금 화면을 확인한 뒤 모바일에서 시험한다.
  모델 요청·프로세스 생성 시각이 잠금 확인 뒤이고 결과/승인/재개 완료까지 잠금이 유지돼야 한다.
- [ ] 실행 전후에 사람이 잠금 상태를 확인하고 그 사이 Mac 로컬 키보드/마우스 입력을 하지 않는다.
  화면 최소화·화면 보호기·디스플레이 꺼짐·SSH 접속 가능만으로 잠금을 증명하지 않는다.
- [ ] 전원 연결·덮개 열림 조건을 기본으로 한다. 필요하면 승인된 실험 동안만 `caffeinate -i`를 별도 터미널에서 실행하고 종료 때 그 프로세스만 `Ctrl-C`로 끝낸다.
  `pmset` 영구 변경·자동 로그인·FileVault/TCC 비활성화·화면 잠금 방지는 하지 않는다.

## 5. T2 Orca 기준선

- [ ] 기존 페어링을 재사용한다. 휴대폰 Wi-Fi를 끄고 LTE/5G 표시를 확인한다. VPN/relay 경로는 별도 기록한다.
- [ ] 합성 폴더를 등록하고 잠금 전에 선택 UI/모드를 확인한다. 세션을 미리 실행하지 않는다.
- [ ] Mac을 잠근 뒤 모바일에서 Claude 새 세션을 만들고 `R0_ORCA_CLAUDE_READY`만 응답하도록 요청한다. Codex도 별도 새 세션에서 `R0_ORCA_CODEX_READY`로 반복한다.
- [ ] 각 제공자에서 합성 `allowed.txt` 쓰기 승인을 사람이 확인하고, 종료 후 같은 세션 재개를 확인한다.
  가능하면 session ID·실제 새 CLI 생성·파일 결과를 대조한다. 얻을 수 없는 관측은 미확인으로 둔다.
- [ ] Orca의 Chat UI와 터미널 경로를 섞지 않는다. 사용자가 쓰던 경로부터 시험하고 다른 경로는 추가 예산을 확인한 뒤 별도 case로 기록한다.

Orca 설치 버전에 메뉴가 없거나 연결이 끊기면 버전·상태를 기록하고 중단한다. 재페어링·계정 변경·`orca serve service install`은 자동 실행하지 않는다.
이 단계는 사용자 경험/이 Mac의 기준선이다. Orca의 인증 파일·내부 socket/token으로 직접 접속하거나 Ploc에 복제하지 않는다.

## 6. T3 원본 CLI의 잠금 전 대조군과 잠금 후 새 세션

실행자는 임시 probe를 먼저 합성/무모델 입력으로 점검한 뒤 실제 요청에 사용한다. Mac 서비스/원격 listener/LaunchAgent는 만들지 않는다.
휴대폰 제어가 필요하면 기존 Orca의 **별도 합성 원본 터미널**을 stdin/stdout 운반 경로로 쓸 수 있다.
이때 Orca는 운반 경로이고 Python probe가 생성한 provider PID·세션을 관측한다. Orca 앱 종료 독립성까지 증명한 것으로 해석하지 않는다.

### Codex probe 계약

- [ ] 현재 `CLIConfiguration.codexArguments`를 기준으로 원본 app-server를 stdio로 실행한다. `initialize → initialized → account/read → thread/start → turn/start`를 사용한다.
- [ ] CLI 버전의 생성 JSON Schema로 method/승인 선택값을 확인한다. thread/turn/request ID를 저장한 뒤 입력한다. 임의 원격 WebSocket listener는 열지 않는다.
- [ ] 잠금 전 새 thread에서 도구 없이 `R0_CODEX_CONTROL` 응답을 확인하고 종료한다.
- [ ] 잠금 후 별도 새 프로세스/새 thread를 만들고 도구 없이 `R0_CODEX_LOCKED_NEW` 응답을 확인한다.
  대조군과 다른 ID, 프로세스 생성 시각, 실제 assistant 응답/turn 결과가 필요하다.

### Claude probe 계약

- [ ] Python 표준 `pty.fork`/`select`/`os.read`로 원본 CLI를 실행한다. `NSApplication`/SwiftTerm/AppKit 뷰를 생성하지 않는다.
- [ ] 세션 UUID를 먼저 저장하고 현재 `CLIConfiguration.claudeArguments`의 구독 설정·manual 승인·`--session-id`를 사용한다.
  실제 CLI 경로와 최소 환경을 전달하고 세션 한정 확장 제외 여부를 기록한다. `--bare`/bypass/전역 allow를 사용하지 않는다.
- [ ] 잠금 전 `R0_CLAUDE_CONTROL` 응답 후 소유 프로세스 그룹 종료를 확인한다.
- [ ] 잠금 후 새 UUID·새 프로세스로 `R0_CLAUDE_LOCKED_NEW` 응답을 확인한다. 화면 문자열을 turn 완료로 추정하지 않는다.
  응답은 정확한 새 세션 기록 또는 사람이 확인한 원본 터미널과 대조하고, 지원하지 않는 기록 형식은 미확인으로 둔다.

두 probe 모두 시작/응답/중단 timeout, 출력 크기 한도(4 MiB), 소유 PID·시작 시각·실행 경로를 기록한다.
정체성을 검증한 자식 그룹에만 신호를 보낸다. `pkill claude`/`killall`/PID만으로 사용자 프로세스를 종료하지 않는다.
출력 한도 초과/손상/EOF/불확실한 시작은 UNKNOWN으로 중단하고 기존 실행을 확인한다.

## 7. T4 잠금 중 승인 거절과 허용

새 세션 생성 성공 뒤 같은 제공자에서 진행한다. 폴더 신뢰는 준비 단계에서 끝내고 실제 도구 승인을 시험한다.

- [ ] 요청 A: 현재 합성 cwd에 `denied.txt`를 본문 `R0_DENIED`로 쓰도록 요청한다. 실제 승인 표시/이벤트를 확인한 뒤 사람이 거절한다.
- [ ] 요청 B: 같은 cwd에 `allowed.txt`를 본문 `R0_ALLOWED`로 쓰도록 요청한다. 대상·동작을 확인한 뒤 사람이 이번 요청만 허용한다.
- [ ] Codex는 M0의 고정된 무해한 명령 승인 방식과 현재 스키마를 사용한다. 평범한 workspace 쓰기가 자동 허용될 수 있으므로 승인 이벤트 발생 자체를 먼저 검사한다.
  쓰기 승인이 생기지 않으면 해당 쓰기 case는 NOT_EXERCISED다. 예산 안에서 별도 합성 case/세션을 만들어
  `printf 'R0_APPROVAL_DENIED\n'`와 `printf 'R0_APPROVAL_ALLOWED\n'`의 명시적 escalation 요청으로 명령 승인을 검사할 수 있다.
  대상을 늘리거나 sandbox를 해제하지 않는다. 명령 승인도 발생하지 않으면 NOT_EXERCISED다.
- [ ] Claude는 원본 PTY 승인 화면을 사람이 읽고 정확한 키를 보낸다. 자동 `yes`·기존 LiveCLITests의 trust 키 입력을 승인 재현에 사용하지 않는다.
- [ ] Codex request/turn ID와 Claude PTY 세대·현재 화면을 기록한다. 요청 A 응답이 B로 넘어가지 않게 직렬 실행한다.
- [ ] 쓰기 case는 `denied.txt` 부재, `allowed.txt`의 정확한 본문과 해시, 승인 전 쓰기 없음, 거절 뒤 대체 경로 쓰기 없음이 필요하다.
  사람이 마지막에 잠금을 해제해 파일을 검사하더라도 승인·파일 생성 시각은 잠금 구간 안이어야 한다.
- [ ] 별도 명령 승인 case는 실제 command item의 거절/허용·종료와 stdout을 확인한다.
  거절한 명령의 표식 출력은 없어야 하고 허용한 명령의 stdout은 `R0_APPROVAL_ALLOWED`여야 한다.
  prompt/화면 echo의 표식을 실행 stdout으로 세지 않는다. 명령 승인 PASS를 파일 쓰기 승인 PASS로 바꾸지 않는다.

관리/사용자 정책으로 자동 허용되거나 로컬 GUI/Keychain 인증창이 뜨면 정책/권한 문제로 구분한다.
전역 허용 규칙 삭제·토큰 추출·macOS 승인 자동 클릭으로 PASS를 만들지 않는다.

## 8. T5 잠금 중 정확한 세션 재개

- [ ] 새 세션에서 저장한 ID와 합성 표식 `R0_CODEX_LOCKED_NEW`/`R0_CLAUDE_LOCKED_NEW`를 기준으로 한다.
- [ ] 사용자 요청으로 CLI를 종료하고 자식 그룹 종료를 확인한다. Mac 잠금은 유지한다.
- [ ] 새 프로세스에서 Codex는 `thread/resume(threadId)` 후 `turn/start`, Claude는 `--resume <정확한 ID>`로 재개한다.
- [ ] 후속 입력은 `도구 없이 직전 세션의 합성 표식을 그대로 답하세요`로 고정한다. 답에 표식을 미리 포함하지 않는다.
- [ ] 요청/응답 session ID 일치, 과거 합성 표식 회상, 새 중복 세션 없음, 다른 개인 세션 미접근을 확인한다.
- [ ] 기존 프로세스가 살아 있거나 ID가 다르면 재개를 중단한다. 임의 최신 세션/`--continue`로 대체하지 않는다.

표식 회상만으로 세션 정체성을 증명하지 않는다. 정확한 제공자 ID와 프로세스 수명을 함께 확인한다.
인증 갱신이 자연 발생하면 잠금 중 성공/현장 확인 필요를 기록한다. 강제 만료를 만들지 않으며 갱신 미발생은 NOT_EXERCISED다.

## 9. T6 단절과 관측 복구

- [ ] 휴대폰 연결을 약 30초 끊고 재접속한다. 모델 요청을 재전송하지 않고 probe/Orca 상태부터 읽는다.
- [ ] session ID·소유 프로세스가 유지됐는지, 출력 누락/중복·추가 실행이 없는지 확인한다. 발생 시 UNKNOWN과 복구 절차를 기록한다.
- [ ] Codex 구조화 경로에서는 이미 처리/취소된 request ID에 대한 늦은 응답이 새 도구 동작을 만들지 않는지 확인한다.
  Claude raw PTY는 과거 화면의 키 입력을 새 prompt에 보내지 않는다. 요청 ID에 묶인 거절을 검증할 수 없으면 NOT_EXERCISED로 두고 R1/R3 입력 권한 설계 과제로 남긴다.
- [ ] 모바일 transport 단절과 Mac 자체 인터넷 단절을 혼동하지 않는다. 네트워크 장치/방화벽 설정은 변경하지 않는다.
- [ ] 전체 입력 턴 예산 안에서 두 제공자 T3~T5를 한 번씩 추가 반복한다. 예산을 넘으면 추가 반복은 보류하고 1회 관찰로 명시한다.

## 10. T7 정리와 다음 단계 판정

- [ ] 실험에서 소유한 CLI/probe만 종료하고 종료 확인, 임시 caffeinate 종료, 휴대폰 네트워크 복원 여부를 확인한다.
- [ ] 개인 앱/DB/계정·전역 설정·기존 세션이 바뀌지 않았는지 확인한다. 원본 도구가 만든 합성 세션 기록은 임의 삭제하지 않는다.
- [ ] 결과 문서에 아래 표를 제공자·경로별로 작성한다. 원시 로그/개인 경로/전체 세션 ID는 공유 문서에 붙이지 않는다.

| case | 경로/버전 | 잠금 구간 | 기대 결과 | 실제 결과/로컬 근거 | 판정 |
|---|---|---|---|---|---|
| T2 | Orca 모바일 | 미실행 | 새 세션·허용·재개 | 미실행 | 미실행 |
| T3 | Codex/Claude probe 각각 | 미실행 | 잠금 전 대조군/잠금 후 새 세션 | 미실행 | 미실행 |
| T4 | 각 승인 경로 | 미실행 | 실제 거절/허용·파일 대조 | 미실행 | 미실행 |
| T5 | 정확한 ID 재개 | 미실행 | 새 프로세스·동일 세션 | 미실행 | 미실행 |
| T6 | 연결 복구 | 미실행 | 중복 실행 없이 상태 조회 | 미실행 | 미실행 |

관측 필드: UTC 시각(사용자 요약은 KST), 익명 case ID, 경로/모드/버전, PID+시작 식별,
로컬 session/turn/request ID, 잠금 확인, 요청/승인/결과 지연, exit/파일 해시, 출력 누락, 보고된 usage/추가 과금 여부.
종료 코드·응답·도구 결과·사용자 완료를 각각 기록한다. 비용/usage가 없으면 미확인이다.

| 결과 | 다음 행동 |
|---|---|
| 두 provider의 probe T3~T5 PASS, T6 안전 복구 | R1 상세 설계 요청. 정식 사용자 서비스의 서명·권한·앱 종료 독립성은 R1에서 다시 실기 |
| Orca만 PASS | Orca PTY/구조화 채팅과 probe의 부모 프로세스·환경·인증·TCC 차이 조사. 모바일/relay 구현 착수 안 함 |
| 유지/재개만 PASS, 잠금 후 새 실행 FAIL | cold start·Keychain·로컬 GUI·folder trust를 분리. 요구를 몰래 축소하지 않음 |
| 특정 승인 미발생/입력 수단 없음 | NOT_EXERCISED/BLOCKED. 승인 경로 재현부터 보완 |
| 연결 유실 뒤 실행 여부 UNKNOWN | 기존 프로세스/파일/기록 확인. 자동 재개/중복 실행 금지 |

M7-R0 결과만으로 제공자 간 리뷰/인계·LaunchAgent 복구·제품 LTE 연결을 완료 처리하지 않는다.
이들은 R1~R4 통과 과제다. 맥락 상태는 MASTER_PLAN, 확정된 후속 선택은 decisions, 미해결 원인은 backlog에 짧게 연결한다.

## 참고와 기존 테스트의 한계

- [원격 설계/Orca 고정 소스](remote-access-design.md#2-조사-근거와-경쟁-범위), [Orca 모바일](https://www.onorca.dev/docs/mobile), [Orca 서버](https://www.onorca.dev/docs/remote-servers).
- [M0 기존 구독/승인/재개 계약](m0-runtime-validation.md), [Codex app-server](https://learn.chatgpt.com/docs/app-server), [Claude CLI](https://code.claude.com/docs/en/cli-reference).
- `PLOC_M1_LIVE=1 swift test --filter LiveCLITests`는 기존 opt-in 통합 테스트다. 실제 구독을 사용하고 Claude trust 키 입력이 포함되므로 무단 실행하지 않는다.
  AppKit 기반 시작/중단/재개 검사이며 **잠금 중 도구 승인·휴대폰·headless·LTE 검증을 대체하지 않는다.**
- 지금은 문서 검증만 실행한다: `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`, 내부 링크 검사.
