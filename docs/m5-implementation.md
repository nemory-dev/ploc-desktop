# M5: 격리된 병렬 작업과 통합 검토

2026-10-21 사용자 승인 범위: worktree 격리, Codex·Claude 병렬 실행, 출처를 보존한 통합 검토, 충돌·중단 복구.
기존 M1~M4 미커밋 변경은 유지하며 제품 저장소 commit/push·배포·SQLite migration은 하지 않는다.

## 설계와 경계

실행 모델 전체를 여러 세션용으로 바꾸는 방법과, 기존 실행 모델을 격리 공간마다 소유하는 방법을 비교했다.
두 번째를 선택한다. `ParallelWorkspaceModel`이 Codex·Claude·통합 검토 모델을 각각 소유하고 작업 기록 저장소를 분리한다.
기존 승인·정확한 세션 재개·경험 초안·종료 복구 계약을 재사용하며 하나의 전역 activeRunID로 여러 실행을 대표하지 않는다.

- 기준점: 미커밋 변경이 없는 Git HEAD. 동일 커밋에서 detached Codex/Claude worktree를 만든다. 원본 checkout/index/HEAD는 변경하지 않는다.
- 공간: 앱 전용 저장소 아래 그룹별 경로. 준비 상태를 먼저 기록하고 Git metadata 변경은 직렬화한다. 부분 생성도 기록과 경로를 보존한다.
- 실행: 각 worktree당 하나, 두 worktree는 동시에 실행 가능하다. 각자의 목표·task/run/session ID·출력·승인·경험 저장소를 유지한다.
- 경험: 작업 공간별 확인된 판단만 해당 모델에서 검색한다. 형제 작업의 task 배열/미확인 초안을 합쳐 자동 지침으로 만들지 않는다.
- 통합: 두 작업의 현재 변경을 사람이 확인하면 정확한 출처와 지문을 검증하고 불변 patch 스냅샷을 저장한다. 임시 index를 사용해 실제 lane index는 변경하지 않는다.
- 적용: 새 통합 worktree에 순서대로 3-way 적용한다. 원본/형제 worktree에 결과를 덮거나 자동 commit/merge하지 않는다.
- 충돌: 충돌 파일과 공간을 보존한다. 사용자가 파일을 편집하고 stage한 뒤 계속하거나, 보존된 스냅샷으로 새 통합 공간을 만든다. 이전 공간은 삭제하지 않는다.
- 중단/재시작: CLI 자동 재실행 없음. 실행 결과 미확인·살아 있는 이전 PID·저장 실패를 확인한다. 통합 중단은 별도 Git 작업 Task로 전파하고, 취소되지 않은 호출자에서 journal을 다시 읽는다. Git 적용 여부가 불확실하면 맹목적으로 재적용하지 않고 새 통합 시도를 만든다.
- 통합 검토: 각 lane의 task/run ID·base·patch hash·응답과 통합 diff를 구분해 전달한다. 명시적인 읽기 전용 실행이며, 하나의 가상 구현 세션으로 가장하지 않는다.
- 종료: 일반 작업과 모든 병렬 실행의 종료·저장을 모아 확인한다. 한 실행이라도 종료 미확인이면 앱 종료를 허용하지 않는다.

worktree는 checkout 격리이며 Git 공통 metadata·계정·OS 권한을 분리하는 보안 sandbox가 아니다.
Claude 구현 단계의 기존 CLAUDE.md·skills·MCP 설정은 유지한다. 통합 검토는 기존 읽기 전용/MCP·hooks 제외 정책을 따른다.
새 라이브러리·추가 요약 모델·전역 Git 설정 변경은 없다. 자동 worktree 삭제/원본 반영은 첫 M5 범위에서 제외한다.

## 파일과 실행 계획

### 1. Git 공간·스냅샷·복구

- 신규: `Sources/PlocCore/ParallelWorktrees.swift`, `tests/PlocCoreTests/ParallelWorktreeTests.swift`.
- [x] dirty/unborn source 거절과 원본 index/HEAD/파일 불변 테스트를 먼저 작성한다.
- [x] `ParallelWorktreeManager.create`의 두 worktree/같은 base·독립 변경 테스트를 red→green으로 만든다.
- [x] disjoint patch 통합·새 파일/삭제·충돌·명시적 stage 후 계속하기 테스트를 red→green으로 만든다.
- [x] 불변 스냅샷·fresh retry·이전 경로 보존·부분 생성/적용 기록·저장 손상·잠금을 검증한다.
- 실행: `swift test --filter ParallelWorktree` (프로세스 한정 Git 환경 우회는 M4와 동일). 성공·실패 모두 실제 Git fixture로 확인한다.

### 2. 독립 실행 coordinator와 읽기 전용 통합

- 신규: `Sources/PlocDesktop/ParallelWorkspaceModel.swift`, `tests/PlocDesktopTests/ParallelWorkspaceTests.swift`.
- 수정: `AgentWorkspaceModel.startNewTask(purpose:)`의 기본값은 기존 구현, 통합 검토에서만 `.review`를 명시한다.
- [x] 가짜 CLI 두 실행의 동시 활성·개별 중단·서로 다른 목표/세션/저장소 테스트를 먼저 작성한다.
- [x] 한 lane 실패/저장 손상·재시작 자동 실행 없음·이전 PID 차단·확인 후 변경 시 통합 차단을 검증한다.
- [x] 통합 요청에 출처별 ID/hash와 통합 diff만 지정해 전달하고 실제 review 정책이 적용되는지 검사한다.
- [x] 두 실행과 통합 검토의 종료 결과를 모두 확인하는 테스트를 추가한다.
- [x] 명시적 통합 취소 후 결과 보존/재시도와 통합 중 변경 새로고침 경합을 red→green으로 검증한다.

### 3. 화면과 종료 연결

- 신규: `Sources/PlocDesktop/ParallelWorkspaceView.swift`.
- 수정: `PlocDesktopApp.swift`, `TaskWorkspaceView.swift`.
- [x] 병렬 작업 진입 → 프로젝트/두 목표 입력 → 각 lane 상태·승인·중단·재개 → 결과 확인 → 통합/충돌/검토를 코드로 연결한다.
- [x] lane 내부에서 새 프로젝트를 임의로 시작하지 않도록 coordinator 소유 경계를 유지한다.
- [x] Claude terminal pane에 run identity를 지정한다. 전환 후 실제 입력 대상의 네이티브 확인은 아래 미완료 항목이다.
- [x] 앱 종료 재진입이 안전 확인을 우회하지 않게 한다.

### 4. 검증과 정리

- [x] 변경 전 `swift test`: 177개 통과.
- [x] `swift test`: 202개 통과. `python3 -m unittest discover -s tests -v`: 63개 통과/2개 skip. `git diff --check` 통과.
- [x] `bash scripts/build-macos.sh`: 최종 release bundle 생성·ad-hoc 서명/strict 검증 통과.
- [ ] 별도 임시 Git 프로젝트/저장소에서 native UI의 두 lane 실행·개별 종료·통합 검토·재시작을 확인한다. 실제 구독 호출과 가짜 CLI 검증을 구분한다.
- [x] 코드 독립 검토, README·제품·로드맵·context에 실제 결과/미검증을 반영한다.

## 결과

### 자동 검증과 발견한 문제

- Swift 전체 202개 통과(변경 전 177개). M5 core 13개는 실제 임시 Git 저장소에서 binary/새 파일/삭제/실행 비트·스테이징 index 보존·동일 파일 충돌·수동 stage 후 계속·새 통합 시도/이전 경로 보존·부분 생성/적용 복구·hash 손상·동시 잠금·Git 연결 위조를 검사한다.
- Desktop 11개는 가짜 Codex JSON-RPC와 Claude PTY 프로세스를 실제 worktree에서 동시에 실행한다. 목표/세션/경험 분리, 한 작업 실패/중단 시 형제 유지, 저장 실패가 있어도 모든 프로세스 종료 시도, 자동 재실행 없는 복원, stale 확인 차단, 독립 읽기 전용 검토/재개를 검사한다.
- 독립 통합 검토에는 원래 구현 세션이 없으므로 M2의 구현 출처 재개 경로를 그대로 쓰면 재개가 실패했다. 별도의 검토 맥락을 저장해 원래 근거·같은 세션·누적 요청을 유지하도록 수정하고 실패→통과를 확인했다.
- untracked symlink 대상 교체가 Git 지문에 반영되지 않던 문제는 링크 문자열만 해시해 해결했다. 외부 대상 본문을 읽지 않는 회귀 테스트를 추가했다.
- 앱을 연 뒤 `.git` 연결이 형제 index로 바뀌면 재개를 차단한다. 실행/수집 직전 재검증과 목표+범위 16 KiB 상한을 실패→통과로 확인했다.
- 통합 중 새로고침과 새로고침 중 통합 시작, 두 순서에서 manifest 잠금 실패를 저장소 손상으로 처리하던 경합을 재현했다. 적용 중 조회를 차단하고 기존 조회가 끝날 때까지 새 통합을 막는다. 일시 대기 오류가 전체 실행의 저장 건강 상태를 바꾸지 않도록 수정했다.
- 통합 취소는 원본/두 작업 결과를 보존하며 다시 통합할 수 있다. 중단 확인 이벤트 없이 RPC 응답만 받은 실행은 기존 M1처럼 결과 미확인으로 남긴다. 합성 confirmed-stop 테스트는 완료 이벤트를 명시적으로 보낸다.
- Python 전체 65개 중 63개 통과/2개 기존 조건 skip. context 스크립트 문법/status와 whitespace 검사 통과. 실제 구독 호출은 이 자동 검증에 포함되지 않는다.

### 저장·실행 제한

- manifest 64 MiB/최대 200그룹, patch 각 16 MiB, snapshot 파일 각 32 MiB/합계 128 MiB/최대 100,000개. 각 목표+앱 범위 지시는 16 KiB 이내이며 초과 시 파일 변경 전에 거절한다.
- source 응답은 최대 1 MiB. 통합 요청 JSON은 64 KiB 이내, 출처 응답 각 8 KiB·diff 24 KiB 발췌와 생략 표시를 사용한다. 검토는 현재 코드를 직접 읽어야 하며 테스트 실행기는 아니다.
- clean committed HEAD만 지원한다. 미커밋 원본 지침/코드, submodule·skip/assume index·외부 filter·사용자 merge driver·지원하지 않는 경로/큰 파일은 자동 복사/변환하지 않는다.
- CLI 로그인/설정은 기존 M1/M2 계약이다. 각 worktree의 프로젝트 신뢰 요청은 원본 CLI에서 처리한다. 자동 승인·토큰 복제·API fallback은 없다.
- SQLite schema, 기존 개인 DB, 원본 checkout/index/HEAD는 변경하지 않는다. 제품 저장소 commit/push·자동 공간 삭제를 하지 않았다.

### 남은 네이티브 검증

Mac이 잠겨 화면 조작 도구가 접근을 거절했다. 잠금 해제 요청은 사용자에게 전달했으며 우회하지 않았다.
따라서 M5의 실제 구독 Codex·Claude 동시 실행/탭 왕복 입력/개별 승인·중단·재개/통합 검토는 아직 확인하지 않았다.
자동 테스트 통과를 실제 구독/화면 검증으로 표시하지 않는다.

후속 절차는 [README의 임시 저장소 실행과 병렬 작업](../README.md#격리된-병렬-작업)을 따른다.
작은 clean Git 프로젝트에서 서로 다른 파일을 맡기고, 두 결과를 확인한 뒤 통합 공간에서 테스트를 직접 실행한다.
같은 파일을 바꾸는 별도 사례로 충돌 편집/stage/계속·통합 취소/재시작 후 새 시도를 확인한다.
M4의 실제 사람 확인 부담·자발적 재사용·성장/Orca 대체 가치는 계속 미완료다.
