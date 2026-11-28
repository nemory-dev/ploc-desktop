# ploc-desktop

Codex·Claude를 한곳에서 실행·검토하고, 앱이 작업 맥락과 경험 재사용을 이어주는 macOS 작업 앱을 목표로 합니다.
2026-10-18 M1로 설치된 CLI의 작업 시작·승인·중단·세션 재개·결과 검토를 연결했습니다.
2026-10-20 M2로 같은 작업의 목표·추가 지시·Git 변경·실행 결과를 자동 전달하는 구현→검토→수정을 연결했습니다.
2026-10-20 M3로 응답의 경험 초안·사용자 확인/수정·같은 프로젝트 다음 작업의 조건부 재사용을 연결했습니다.
M4 1차에서는 작은 코드 작업으로 전체 흐름을 점검하고 결과 가독성·전달 누락·출처 확인 후 복귀를 개선했습니다. 사람의 부담·성장 효과는 후속 검증 대상입니다.
M5로 같은 기준 커밋의 worktree에서 Codex·Claude를 병렬 실행하고, 확인한 두 결과를 별도 공간에서 통합·읽기 전용 검토하는 흐름을 추가했습니다.
M6-A에서는 상태별 다음 행동·실행 제한 이유·Claude 단일 입력/종료 확인·통합 재구성 진입점을 정리했습니다. 후속으로 이전 통합 검토 열람과 PID 식별/재확인을 보완하고 합성 임시 저장소에서 해당 화면을 확인했습니다. 실제 구독의 전체 병렬 흐름과 사람 사용 검증은 남아 있습니다.

M7은 **Mac에서 명시 등록한 새 Codex 연결 작업 공간**과 Android LAN 공유를 연결했습니다. 앱 수명의 엔진 하나를 Mac 화면과 인증된 gateway가 함께 사용합니다. 기기 등록과 조회·응답·중단 권한을 분리하고, Android는 프로세스 종료 후에도 미확인 명령을 재전송하지 않고 접수 기록만 조회합니다. 기존 로컬·병렬·개인 기록은 기존 경로를 유지합니다. [이번 구현·합성 검증과 사용 절차](docs/m7-mobile-workspace-implementation.md)를 따릅니다. 새 native UI·실제 휴대폰/Keystore/LAN·설치 CLI 검증(G6), LTE/relay·앱 완전 종료/잠자기 중 실행·배포는 아직 완료하지 않았습니다.

현재 **P1 수집 검증 도구와 D1a/D1b 로컬 검색·연속 읽기 앱**을 구현했습니다.
Codex·Claude Code JSONL 가져오기·추출 텍스트 검색·긴 메시지 펼침·검증한 원문 이동·재시작 복원이 가능합니다. 회고 분석은 아직 없습니다.
사람의 실제 Codex UI 대조와 제품 가치 검증은 남아 있습니다. 개인 원문은 저장소에 포함하지 않습니다.

- [제품 설계](docs/product.md) · [아키텍처](docs/architecture.md) · [전체 계획](docs/plan.md)
- [계획 검토](docs/implementation-review.md) · [P1 수집 계약과 결과](docs/source-contract.md)
- [실제 표본 결과와 JSONL 대안](docs/p1-jsonl-validation.md)
- [P2/D1a 구현·검증·남은 항목](docs/p2-macos-experiment.md)
- [Claude Code 실험 수집 계약·D1b 결과](docs/claude-source-contract.md)
- [M0 실행 경로·기존 구독 검증](docs/m0-runtime-validation.md): 합성 CLI 실행 결과와 배포 인증의 남은 조건.
- [M1 연결 방식·검증·제한](docs/m1-implementation.md): 설치된 CLI 실행과 복구/검토 계약.
- [M2 자동 맥락·검토·수정](docs/m2-implementation.md): 전달 범위, 읽기 전용, 기존 Claude 설정의 적용 경계.
- [M3 경험 초안·확인·재사용](docs/m3-implementation.md): 별도 기록 없이 후보 확인, 다음 작업 제안·제외, 판단 수정과 검증 한계.
- [M4 작은 작업 파일럿](docs/m4-validation.md): 실제 CLI 작업·조건이 다른 경험 재사용·발견한 불편과 남은 사용자 검증.
- [M5 병렬 worktree·통합·복구](docs/m5-implementation.md): 작업별 세션/경험 분리, 충돌 해결, 고정된 결과로 재시도와 검증 한계.
- [M6-A 상태·다음 행동·복구 UX](docs/m6a-implementation.md): 제공자별 관찰 범위, 저장만 재시도, Claude 종료 확인과 남은 화면 검증.
- [M7 모바일 원격 작업 설계](docs/remote-access-design.md): 앱 내부 공통 엔진 우선, Android·Kotlin, 중계/기기 신뢰와 세션 인계 계약. LAN 연결 구현과 LTE/relay 등 후속 범위를 구분합니다.
- [M7 새 연결 작업 공간 구현](docs/m7-mobile-workspace-implementation.md): Mac 단일 owner·기기별 공유·Android 영속 pending·합성 회귀와 G6 보류.
- [M7 A3 단일 작업 합성 UI](docs/m7-a3-workspace-validation.md): 엔진 정본·세션/경험·원본 보존 import/export·입력 lease와 숨김 옵션. 개인 저장소는 기존 경로이며 병렬 후속은 아래 새 문서를 따릅니다.
- [M7 A1 공통 엔진 검증](docs/m7-a1-inprocess-validation.md): 명령/저장/합성 실행 수명·실패 경계와 남은 앱/모바일 이전.
- [M7-R0 잠긴 Mac 기술 검증 결과](docs/m7-r0-validation-results.md): Orca 기준선·원본 CLI 관측과 남은 독립성 검증.
- [M7 A3 병렬 정본·합성 UI 검증](docs/m7-a3-parallel-validation.md): 공통 journal의 lane 실행·전체 import/호환 archive·통합 복구. 일반 앱/개인 저장소는 기존 경로를 유지합니다.
- [M7 A3 출력 보존·삭제 검증](docs/m7-a3-output-validation.md): schema 5 당시의 reader lease·예산/제어 reserve·삭제 tombstone과 화면 cache 무효화. 이후 wire 범위는 다음 문서를 따릅니다.
- [M7 A3 고수준 명령·XPC 검증](docs/m7-a3-wire-validation.md): 원래 command ID의 task/run 바인딩·schema 6 operation receipt·병렬 intent·재시도 시 재적용 방지. 일반 UI/전체 rollback은 후속입니다.
- [M7-R1 G0 구현·검증](docs/m7-r1-g0-validation.md): 무모델 runtime/XPC/launcher 기반.
- [M7-R1 G0.5 합성 등록 검증](docs/m7-r1-g05-validation.md): 서명/환경 하위 검증·OS 기동 차단과 시험 해제 결과. 전체 gate는 미통과입니다.
- [기존 데스크톱 회고·검색 설계](docs/ux-memory-design.md): D단계의 수집·Ploc 연동 계약과 과거 제품 방향.

D1b의 **Claude Code 단일 JSONL 실험 지원**을 추가했습니다. 현재 우선순위와 착수 조건은 [실행 중심·M7 원격 작업 로드맵](docs/plan.md#현재-로드맵--2026-10-18)을 따릅니다.
M1은 개인 로컬 앱 통합입니다. 유료 배포의 구독 인증/제공자 계약은 별도로 확인해야 합니다.
D1a의 실제 검증과 검색 범위는 [실행 결과](docs/p2-macos-experiment.md#d1a-추가-검증-2026-10-07)를 참고하세요. [계획의 착수 조건](docs/plan.md)에 따라
Ploc 로그인·저장은 자기 토큰 식별과 단계별 저장·재시도 계약을 검증한 뒤 구현합니다. 아직 구현된 기능은 아닙니다.

## macOS 앱 실행

macOS 14 이상, Swift 6/Xcode 16 이상이 필요합니다. 현재 arm64/macOS 15.6.1,
Xcode 16.1/Swift 6.0.2에서 확인했습니다. 기록 검색에는 별도 CLI·API 키가 필요하지 않습니다.
작업 실행에는 사용자가 설치하고 본인 구독으로 로그인한 `codex` 또는 `claude`가 필요합니다.
CLI와 계정을 앱에 번들하지 않습니다. SwiftTerm 1.20.0을 터미널 표시용으로 사용하며 SwiftPM이 고정 의존성을 받습니다.
빌드는 G0 진단용 runtime/launcher도 포함하지만 LaunchAgent 등록이나 서비스 기동은 하지 않습니다.

```sh
cd /Users/hyun/dev/ploc-desktop
swift test
bash scripts/build-macos.sh
open .build/PlocDesktop.app
```

첫 화면에서 Git 프로젝트 폴더·CLI·목표를 선택하고 **작업 시작**을 누릅니다.
CLI를 찾지 못하면 **CLI 위치 선택…**에서 기존 실행 파일을 지정합니다. 앱이 설치·로그인·업그레이드를 대신하지 않습니다.

- Codex는 CLI의 app-server를 실행하며 ChatGPT 로그인을 확인합니다. 명령/파일/추가 권한 승인과 질문은 앱에서 처리합니다.
- Claude는 원본 CLI 터미널을 표시합니다. 첫 프로젝트 신뢰 확인과 도구 승인·추가 입력은 터미널 안에서 직접 처리합니다.
  M2의 구현·수정은 safe-mode 없이 기존 CLAUDE.md·skills·MCP·hooks를 사용합니다. 승인은 원본 화면에서 처리합니다.
  구독 고정용 세션 설정으로 API key/provider 환경만 덮으며 원본 설정 파일을 수정하지 않습니다. 인증 충돌은 실행 실패로 처리합니다.
- **중단**은 CLI/소유 프로세스 그룹의 종료를 확인합니다. 파일 변경을 되돌리지 않으며 분리 실행한 외부 서비스까지 중지하는 기능은 아닙니다.
- **변경 검토**에서 시작 전/현재 diff·스테이징 상태·새 파일 미리보기를 비교합니다. 기존 변경·외부 수정의 작성자를 추측하지 않습니다.
- 중단/응답 종료 후 이어갈 요청을 입력하고 **재개**합니다. 같은 제공자의 정확한 세션 ID를 사용하며 이전 요청을 자동 재전송하지 않습니다.
- 앱 재시작 시 작업/실행 기록을 복원하지만 CLI를 자동 실행하지 않습니다. 결과 미확인 상태는 먼저 현재 변경을 검토하세요.

구현 결과를 확인한 뒤 **다른 제공자로 검토**를 누르면 같은 작업의 목표·추가 요청·저장된 출력·현재 Git 변경을 자동 전달합니다.
Claude는 원본 터미널에서 응답을 확인한 뒤 **세션 종료…**를 선택합니다. 진행 중 작업도 중단됨을 확인한 뒤 기록을 보존하고 검토로 넘어갑니다. 목표 완료를 자동 판정하지 않습니다.
Claude 연결 중에는 원본 터미널만 입력 경로로 표시하며, 앱은 승인 대기/응답 완료를 추정하지 않습니다. 종료 후 **같은 세션 재개**로 이어갑니다.
작업 헤더에서 현재 상태와 다음 행동을 확인할 수 있습니다. 과거 기록을 보는 동안에는 **진행 중인 실행 보기**로 돌아간 뒤 해당 실행을 중단하세요.
기록 읽기/저장 실패는 파일을 보존하고 실행을 차단합니다. **기록 다시 읽기** 또는 **저장만 재시도**는 CLI를 재실행하지 않습니다.
종료된 실행은 구분된 응답을 먼저 보여주고, 명령·테스트 출력은 **상세 실행 기록**에서 펼칩니다.
경험 초안이 생겨도 Git 변경 화면을 자동으로 바꾸지 않습니다. **경험 초안 · 준비됨**에서 선택적으로 확인하세요.
새 작업의 판단 후보에서 **출처**를 확인한 뒤 **입력으로 돌아가기**를 누르면 목표·CLI·제외 선택을 유지합니다.

- 검토는 macOS에서 프로젝트와 Git 메타데이터 쓰기를 차단합니다. Codex는 실제 readOnly/never 정책과 MCP 비활성화를 확인합니다.
  Claude는 Read·Glob·Grep만 제공하며 hooks·MCP를 제외합니다. 검토에서는 테스트 실행/쓰기 도구가 제한됩니다.
- 검토 후 **원래 세션에서 수정**으로 돌아갑니다. 원하는 피드백만 입력할 수도 있습니다. Claude 검토는 **검토 응답을 확인했습니다**를 먼저 선택합니다.
- 검토 이후 Git에서 수집한 변경이 달라졌거나 수집 한도를 넘으면 수정을 시작하지 않습니다. 현재 상태로 다시 검토하세요.
- **전달한 맥락**에서 정확한 요청문·출처·생략 여부를 확인합니다. 맥락 구성용 별도 모델/API 호출은 없습니다.
  인증/환경 설정 파일은 Git 발췌에서 제외합니다. CLI 출력은 제한된 기록이며, 완료·테스트 결과를 별도로 추출해 확정하지 않습니다.
  자동 전달은 확보한 assistant 응답을 우선 사용하고, 없으면 표시용 기록으로 대체합니다. 길이 제한·생략 여부는 계속 표시합니다.

API key/provider override 환경은 실행 자식에 전달하지 않고 구독 인증이 확인되지 않으면 차단합니다.
유료 API로 자동 전환하지 않습니다. 구독 한도와 제공자에서 사용자가 켠 추가 사용량 정책은 그대로 적용됩니다.
작업 기록은 `~/Library/Application Support/PlocDesktop/AgentTasks/tasks.json`(0600)에 로컬 저장합니다.
표시용 출력은 제한된 크기로 보존하며 전체 CLI 원본 기록은 제공자 저장소가 소유합니다. 같은 저장소를 쓰는 앱 인스턴스는 하나만 허용합니다.

기존 수집 기능은 상단 **저장된 기록 검색**에서 사용할 수 있습니다.

### 격리된 병렬 작업

1. 상단 **병렬 작업**에서 미커밋 변경이 없는 Git 프로젝트와 Codex·Claude 각각의 목표를 입력합니다. 두 CLI의 기존 구독 로그인이 필요합니다.
2. **격리하고 병렬 시작**을 누르면 같은 HEAD의 detached worktree 두 개를 만듭니다. 각 탭에서 해당 실행의 승인·중단·정확한 세션 재개·경험 초안을 처리합니다.
3. 두 실행을 종료하고 응답과 Git 변경을 검토한 뒤 각 작업의 **현재 결과 확인**을 누릅니다. 확인 후 변경되면 통합을 차단하므로 다시 확인하세요.
4. **확인한 두 작업의 변경 합치기**로 새 통합 worktree에 고정된 patch를 적용합니다. 충돌이 있으면 표시된 통합 경로에서만 편집하고 stage한 뒤 **해결 확인 후 계속**을 누릅니다.
5. **통합 결과 읽기 전용 검토**에서 제공자를 선택합니다. 두 작업의 task/run ID·기준 커밋·patch 해시와 통합 변경을 출처별로 전달합니다. 테스트 실행과 최종 반영은 직접 확인합니다.

```sh
git -C "화면에 표시된 통합 경로" status
# 해당 통합 공간의 충돌을 편집한 뒤, 해결한 파일만 stage
git -C "화면에 표시된 통합 경로" add -- "해결한 파일"
```

**통합 중단**은 적용 중인 Git 작업을 취소합니다. 부분 결과와 이전 경로를 보존하며, 적용 여부가 불확실하면
**새 통합 공간으로 다시 구성**에서 저장된 두 patch로 다시 시도합니다. 앱 재시작은 CLI를 자동 실행하지 않습니다.
통합 후 수동 수정으로 검토 지문이 달라졌다면 **이전 결과 보존하고 다시 구성**을 사용할 수 있습니다.
이 동작은 원래 두 patch로 새 공간을 만들며 현재 수정본 경로는 보존합니다. 수정본 자체를 새 검토 기준으로 확정하는 기능은 아닙니다.
두 patch 저장 전 준비가 실패했다면 원본·목표를 복원해 새 그룹을 만듭니다. 기존 경로는 삭제하지 않습니다.

병렬 기록은 기본 저장소의 `ParallelTasks/parallel-worktrees.json`, 실행/경험은 `ParallelTasks/sessions/<그룹>/<작업>/tasks.json`에 분리합니다.
worktree는 파일 작업 공간의 분리이며 OS 권한·Git 공통 metadata·계정 격리는 아닙니다. 앱 밖의 도구도 원본/형제 공간을 바꿀 수 있습니다.
현재는 작업 공간 사이의 경험 자동 공유, 자동 commit/merge/원본 반영/공간 삭제를 제공하지 않습니다.
submodule·외부 Git filter·사용자 merge driver 등 지원하지 않는 설정은 실행 전에 거절합니다. 상세 한도·복구는 [M5 계약](docs/m5-implementation.md)을 따릅니다.

### 같은 입력으로 비교 검토

상단 **비교 검토**에서 Git 폴더와 커밋을 확인하고 파일·질문·검토 기준을 지정합니다.
파일은 커밋의 일반 UTF-8 파일 1~32개, 파일당 16 KiB·합계 64 KiB 이내입니다.
미커밋 변경은 포함하지 않으며, 선택 밖 호출자·테스트까지 검토했다고 해석하지 않습니다.
참고 규칙도 직접 선택한 커밋 파일만 포함합니다. **전송할 내용 미리보기**에서 정확한 공통 본문과 요청 모델·effort를 확인할 수 있습니다.

**현재 설치 CLI의 실제 비교 실행은 차단되어 있습니다.** 두 제공자의 도구 0개·자동 지침 차단·선택 설정·실행 위치/envelope 사전 증거가 아직 없습니다.
현재 검증 범위는 무모델 합성 실행·저장·화면입니다. 기존 작업 실행의 CLI 설정을 이 비교의 지원 증거로 쓰지 않습니다.
설치 CLI 검증과 실제 자료 전송·비용 사용은 별도 승인 단계입니다.

저장된 결과는 후보별 원래 순서 또는 인용 위치순으로 읽습니다. 후보별 읽던 위치는 앱 실행 중 영역/기록을 오가도 유지합니다.
`⌥1`/`⌥2`로 후보를 전환하거나 넓은 창의 후보 열에 포커스를 옮깁니다. 텍스트 편집 중에는 적용하지 않습니다.
인용은 저장 입력만 열며 이전/다음 이동, 줄 번호, 발췌 차이, 파일 전체 보기와 높이 조절을 제공합니다.
원문에서 `⌘F`로 찾기 막대를 열고 이전/다음 일치 위치로 이동합니다. 원문은 plain text이며 URL이나 명령을 자동 실행하지 않습니다.

인용 일치나 같은 위치는 주장의 진실성·두 후보의 합의를 뜻하지 않습니다.
사람 판단은 이유·정확한 주장 대상·출력 hash·당시 변경 관측과 함께 이력으로 남으며 코드 수정으로 이어지지 않습니다.
결과 1/2개는 일부 채택/기각/보류만, 프로세스 부재가 확인된 UNKNOWN은 보류만 가능합니다.
저장 근거가 손상되면 새 판단을 막습니다. 저장/접수 미확인은 같은 ID 조회와 **저장만 재시도**로 확인하며 모델을 재호출하지 않습니다.
실행 중 앱 종료는 직접 소유한 두 후보의 중단과 저장을 모두 확인하고, 확인되지 않으면 앱을 유지합니다.

비교는 지정 저장소의 `Comparisons/` sidecar에 보존합니다. 기존 SQLite·작업 journal·원본 Git 파일을 가져오거나 변경하지 않습니다.
자동 삭제는 없으며 상한 도달 시 새 비교를 차단합니다. 롤백 시 이 폴더를 보존하고 비교 owner/화면 연결만 제외할 수 있습니다.

개인 데이터 없이 읽기 전용 화면을 확인하려면 앱을 종료한 뒤 다음 명령을 실행합니다.
fixture는 비어 있는 private `/private/tmp/ploc-comparison-ui.*`만 허용하며 기존 경로에 덮어쓰지 않습니다.

```sh
ploc_comparison_test_dir="$(mktemp -d /private/tmp/ploc-comparison-ui.XXXXXX)"
PLOC_UI_EXPORT=1 PLOC_COMPARISON_UI_ROOT="$ploc_comparison_test_dir" \
  swift test --filter nativeReadOnlyFixture
open .build/PlocDesktop.app --args --storage-directory "$ploc_comparison_test_dir" --comparison-read-only
```

fixture에는 정상/결과 1개/UNKNOWN/형식 위반과 긴 원문·판단 이력이 있습니다.
`--comparison-read-only`는 입력 준비·실행·새 판단·현재 원본 관측과 일반 작업 owner 자동 로딩을 건너뜁니다.
합성 큰 글씨 검증은 같은 읽기 전용 실행에 `--comparison-ui-large-text`를 추가합니다(본문 14→28pt, 코드 13→26pt). OS 설정은 바꾸지 않습니다.
실제 결과·미검증 범위는 [비교 검증 기록](docs/happy-comparison-validation.md)을 따릅니다.

### 저장된 기록 검색

1. `JSONL 기록 가져오기`에서 `tests/fixtures/paginated.jsonl`을 선택합니다.
2. 원시 7행, 표시 이벤트 3개를 확인하고 검색창에 `공개`를 입력합니다.
3. 결과를 열어 연속 대화에서 메시지를 확인한 뒤 `원문 보기`로 원문 4행을 대조합니다.
4. 검색으로 돌아가면 검색어·선택을 유지합니다. 재가져오기는 중복 저장하지 않고, 재시작 시 읽던 위치를 복원합니다.
5. Claude Code 예시는 `tests/fixtures/claude-session.jsonl`을 선택한 뒤 `잠금`을 검색합니다.
   도구 결과·메타/하위 에이전트 맥락은 사용자 요청으로 검색하지 않으며 원문으로 확인할 수 있습니다.

기본 저장소는 `~/Library/Application Support/PlocDesktop/snapshots.sqlite`입니다.
원문을 로컬에 복사해 보존하며 암호화 DB는 아닙니다. 폴더 감시·외부 전송은 없습니다.
기록 검색의 휴지통 버튼은 **가져온 원문·검색 데이터 삭제**이며 실행 전 확인창을 표시합니다. M1 작업/CLI 세션 기록은 별도입니다.
원본 JSONL은 변경하지 않습니다. 긴 내용은 첫 20,000자를 미리 보고 `전체 보기`로 끝까지 읽을 수 있습니다.
사용자·에이전트의 추출 텍스트를 NFC 정규화 후 부분 일치로 검색합니다. 명령 출력 등 원문 전체가 검색되는 것은 아닙니다.
한 대화의 검증된 append만 자동 활성화하며 과거 입력은 현재 선택을 덮지 않습니다. 분기·모호한 리비전은 직접 선택합니다.
FTS5/trigram이 없거나 짧은 입력이면 같은 의미의 부분 문자열 검색을 사용합니다. 본문은 일반 텍스트로 표시합니다.

개인 저장소와 분리해 실험하려면 앱을 먼저 종료하고 다음처럼 전용 임시 폴더를 지정합니다.

```sh
ploc_test_dir="$(mktemp -d /private/tmp/ploc-ui.XXXXXX)"
open .build/PlocDesktop.app --args --storage-directory "$ploc_test_dir"
```

실제 구독 CLI의 합성 통합 테스트는 기본 테스트에 포함되지 않습니다. 본인 구독 한도 사용을 허용할 때만 실행합니다.

```sh
PLOC_M1_LIVE=1 swift test --filter LiveCLITests
```

새 합성 Git 프로젝트만 사용하며 계정 정보/토큰/기존 세션 원문은 fixture에 넣지 않습니다.
SwiftPM이 사용자 Git의 `safe.bareRepository=explicit` 때문에 캐시 접근에 실패하면 전역 설정 대신 해당 명령에만
`GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all`을 지정할 수 있습니다.

JSONL 가져오기에서 Codex는 지원하지 않는 버전을 거절하며 기존 데이터는 유지합니다. Claude Code는 알려진 메시지 구조를 검증하는
실험 어댑터로, 항상 선택 파일 범위·완료 미확인을 표시합니다. 별도 subagent 파일이나 Claude Chat 기록을 자동 수집하지 않습니다.
실제 버전별 원본 UI 대조는 아직 하지 않았습니다.
권한 오류는 파일을 다시 선택하고, 저장 오류는 디스크 여유 공간·폴더 쓰기 권한을 확인하세요.
새 형식/손상된 DB를 자동 초기화하지 않습니다. 이 앱은 로컬 개발용 ad-hoc 서명이며,
App Sandbox·외부 배포용 서명/notarization은 아직 검증하지 않았습니다.

## 개발용 JSONL 수집 검증기

실제 paginated 기록은 JSONL 복사본만 넣은 공식 조회 실험에서 메시지가 복원되지 않았습니다.
따라서 파일의 `event_msg/item_completed`를 읽는 검증기를 추가했습니다.
`response_item` 모델 입력은 별도 표현이므로 사용자 요청으로 다시 집계하지 않습니다.

Python 3.11 이상만 있으면 합성 예시를 실행할 수 있습니다. 이 경로는 Codex helper를 실행하지 않습니다.

```sh
python3 -m tools.codex_probe.verify_jsonl --sample tests/fixtures/paginated.jsonl
```

명시한 실제 파일을 확인하려면 같은 명령에 `--sample /absolute/path/to/selected-rollout.jsonl`을 지정합니다.
현재 관찰한 원본 버전 `0.155.0-alpha.9.2`, `0.158.0-alpha.2`의 paginated 형식만 지원합니다.
레코드 한도는 16 MiB, 파일 64 MiB/합계 256 MiB/최대 10개입니다.
원문은 임시 복사본에서 읽고 검증 후 삭제하며, stdout에는 개수·상태만 남깁니다.
미지원 항목·압축·상속·리비전·손상·미완료가 있으면 `partial`로 보고합니다.
원문 근거 일치는 확인했지만, 사람의 원본 UI 대조와 제품 가치 평가는 별도입니다.

아래 공식 API probe는 비교 실험용으로 유지합니다. 앱에 두 수집 경로를 동시에 구현한 것은 아닙니다.

## 준비

macOS, Python 3.11 이상, `codex-cli 0.155.1` 또는 `0.160.0`이 필요합니다. 추가 Python 패키지는 없습니다.
다른 CLI 버전은 호환성을 확인하기 전 실행을 거부합니다. API 키나 로그인은 필요하지 않습니다.

```sh
python3 --version
codex --version
```

## 합성 데이터 실행

저장소 루트에서 실행합니다. 개인 기록 디렉터리를 자동 탐색하지 않습니다.

```sh
python3 -m tools.codex_probe --sample tests/fixtures/completed.jsonl
```

두 턴, 사용자 메시지 2개와 에이전트 메시지 2개가 관찰되어야 합니다.
`status: observed`는 도구가 자료를 관찰했다는 의미이며 제품 작업의 성공 판정이 아닙니다.
`p1_acceptance`는 실제 원본 UI 대조 전 항상 미검증 상태입니다.

## 선택한 실제 기록 검증

완료된 로컬 Codex 기록 중 사용하기로 정한 JSONL 파일만 지정합니다.
활성·아카이브 합계 최대 10개이며, 파일 64 MiB/전체 256 MiB/레코드 4 MiB를 넘으면 중단합니다.
기록은 민감한 텍스트를 포함할 수 있습니다. 인증 파일·설정·원본 DB는 복사하지 않습니다.

```sh
python3 -m tools.codex_probe \
  --sample /absolute/path/to/selected-rollout.jsonl \
  --archived-sample /absolute/path/to/selected-archived-rollout.jsonl
```

기본 동작은 원문·ID·경로를 제외한 JSON 보고서 출력입니다. 임시 복사본과 API 응답은 보관하지 않습니다.
Mac의 임시 폴더에 격리 프로필을 만들고, 자식 프로세스에 네트워크 차단·임시 영역 외 쓰기 금지 정책을 적용합니다.
helper 종료 뒤 원본 해시를 다시 확인하고 임시 프로필을 정리합니다.
원본이 동시에 append되면 `source_files_unchanged: false`로 보고되므로 완료된 기록으로 재시도합니다.

원본 UI와 텍스트·순서를 대조할 때만 `--review-dir`을 추가합니다.
**이 옵션은 원문 API 응답을 디스크에 남깁니다.** 저장소 밖 새 폴더만 허용하며 부모 폴더는 존재해야 합니다.
파일 권한은 소유자 읽기/쓰기(0600), 폴더는 0700입니다. 기존 폴더는 덮어쓰지 않습니다.

```sh
python3 -m tools.codex_probe \
  --sample /absolute/path/to/selected-rollout.jsonl \
  --review-dir /absolute/private/location/new-review-directory
```

생성된 `sample-1.json`의 `responses`에 원문 응답이, `locators`에 항목별 JSON Pointer가 있습니다.
예: `/responses/1/thread/turns/0/items/0`. 이 위치의 텍스트를 원본 Codex UI와 대조합니다.
내보낸 폴더는 자동 삭제하지 않으며 검토 후 사용자가 제거합니다. Git·공유·동기화 폴더에는 두지 마세요.

## 검증

기본 테스트는 합성 데이터와 가짜 helper를 사용하며 Codex 설치가 필요 없습니다.

```sh
python3 -m unittest discover -s tests -v
```

실제 macOS 정책과 설치된 Codex를 검증하려면 다음을 실행합니다. 이것도 **합성 기록만** 사용합니다.

```sh
PLOC_RUN_INTEGRATION=1 python3 -m unittest discover -s tests -v
```

정상·손상·미완료 입력, 동일 자료 재조회, legacy/paginated 이력,
커서 순환·응답 제한·타임아웃·helper 종료·출력 정보 제한·symlink·격리 정책을 확인합니다.
앱 빌드와 Swift 테스트는 위 macOS 실행 절차를 따릅니다. v1→v2 migration은 원문 BLOB을 보존하고
transaction으로 수행합니다. 색인은 완성된 세대만 공개하며 실패 후 기존 검색·재시도를 유지합니다. CI는 아직 없습니다.
중첩 sandbox가 SwiftPM의 홈 캐시 접근을 막는 환경에서는 다음처럼 프로젝트 안 캐시를 사용합니다.

```sh
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/ModuleCache" \
CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache" \
swift test --disable-sandbox --cache-path .build/SwiftPMCache \
  --config-path .build/SwiftPMConfig --security-path .build/SwiftPMSecurity
```

## 문제 해결

| 상태 코드 | 조치 |
|---|---|
| `sandbox_or_version_check_failed` | 중첩 샌드박스가 `sandbox-exec`를 막을 수 있습니다. macOS 터미널에서 실행하세요. 보호를 끄는 우회 옵션은 없습니다. |
| `unsupported_cli_version` | 설치 버전의 스키마와 통합 테스트를 검증한 후 지원 범위를 갱신합니다. 버전 검사만 제거하지 않습니다. |
| `unsafe_sample` | 명시 파일이 읽을 수 있는 정규 파일인지 확인합니다. 파일 심볼릭 링크는 허용하지 않습니다. |
| `invalid_session_metadata` | session_meta의 UUID·timestamp가 있는 Codex rollout인지 확인합니다. 임의 JSON이나 인증 파일은 입력이 아닙니다. |
| `duplicate_thread` | 같은 작업 ID를 가진 복사본을 동시에 넣지 않습니다. 재조회 비교는 도구가 두 번 수행합니다. |
| `rpc_timeout` | 더 작은 완료 기록으로 재시도하거나 `--timeout 30`을 지정합니다(최대 60초/RPC). |
| `response_too_large`, `page_limit` | 현재 한도 밖입니다. 전체 수집 성공으로 처리하지 말고 대용량 입력 지원을 별도로 검증합니다. |
| `partial`, `unknown_items` | 누락·미지원 항목이 있으므로 원문을 대조하고 지원 범위를 확인합니다. |
| `review_directory_*` | 저장소 밖의 새 폴더를 지정합니다. 부모 폴더가 존재하는지 확인합니다. |

종료 코드 0은 관찰 완료, 2는 부분 결과·실패·취소입니다. 중단·실패 보고서도 원문을 출력하지 않습니다.
강제 종료(SIGKILL)·전원 중단에서는 Python 정리가 실행되지 않을 수 있습니다.
이때 OS 임시 영역의 해당 실행 `ploc-probe-*` 폴더만 확인해 제거하세요.
