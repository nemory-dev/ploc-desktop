# M1: 설치된 CLI로 작업 실행·검토

후속 변경: 2026-10-20 [M2](m2-implementation.md)에서 Claude 구현·수정의 safe-mode를 제거하고
구독 고정 설정과 읽기 전용 검토를 분리했다. 아래 safe-mode 기록은 M1 당시의 결과다.

사용자 승인: 2026-10-18. 기존 설치/로그인을 이용해 시작·승인·중단·재개·결과 검토를 구현한다.
기존 M0와 제품 설계를 실행 단위로 구체화한다. 현재 checkout의 문서 변경을 보존하며 commit/push하지 않는다.

## 구조와 경계

- Codex: 원본 CLI `app-server`의 stdio 연결. ChatGPT 인증 확인 뒤 새 thread/정확한 ID 재개.
  승인 요청은 앱에서 표시하고 request ID별로 응답한다. 미지원 요청은 거절하며 자동 승인하지 않는다.
- Claude: SwiftTerm 1.20.0의 AppKit 터미널에서 원본 CLI 실행. 승인·추가 입력은 원본 화면에서 사용자가 처리한다.
  자체 SDK/wire를 구현하지 않는다. 새 UUID의 세션을 만들고 동일 ID로 재개한다.
- CLI 인증 상태가 구독이 아니면 실행을 차단한다. 자식 환경의 API key/provider override를 전달하지 않는다.
  토큰 파일은 읽거나 복사하지 않는다. CLI 설치·로그인·업그레이드는 사용자가 기존 제공자 흐름에서 한다.
- 작업·실행 ID와 제공자 세션 ID를 분리한다. 한 workspace에는 한 실행만 허용하고 프로세스 간 잠금을 사용한다.
- 실행 전/후 git 상태·diff를 읽기 전용으로 수집한다. 기존 변경도 표시하며 외부 변경의 소유권을 추정하지 않는다.
- 기존 SQLite 원문 DB는 변경하지 않는다. 작업 기록은 별도 로컬 JSON으로 atomic 저장한다. 복구 시 자동 실행하지 않는다.
- 실행 종료와 사용자 목표 완료를 구분한다. 중단은 rollback이 아니며 불명확한 종료는 결과 미확인으로 보존한다.
- SwiftTerm 외 UI/framework 전환은 없다. SwiftPM manifest/lock와 앱 bundle의 라이선스·리소스 포함만 변경한다.

## 실행 순서

- [x] Core 계약: `AgentTask.swift`, `CLIConfiguration.swift`, `AgentTaskStore.swift`.
  구독 이외 인증 거절, 안전한 argv, 상태 전이, 저장 손상/실행 중 복구, workspace 중복 실행을 테스트한다.
- [x] 실행 기반: bounded subprocess/timeout, `WorkspaceReview.swift`, Codex stdio transport.
  합성 프로세스로 분할/초과 프레임·종료·timeout·취소·늦은 승인·ID 불일치를 검증한다.
- [x] 실행 화면: `AgentWorkspaceModel.swift`, `CodexSession.swift`, `ClaudeTerminalSession.swift`, `TaskWorkspaceView.swift`.
  폴더/제공자/목표 입력, 재개, 승인, 중단, 결과·기존 변경 검토를 연결하고 기존 기록 화면을 유지한다.
- [x] 합성 Git 프로젝트에서 lifecycle을 검증한다. 실제 CLI는 합성 요청만 사용하고 기존 사용자 작업을 변경하지 않는다.
- [x] `swift test`, `python3 -m unittest discover -s tests -v`, `bash scripts/build-macos.sh`, `git diff --check`.
  임시 storage로 앱을 열어 화면을 확인하고 실제로 확인하지 못한 항목은 구분해 기록한다.

## 검증의 의미

전송/상태/저장/검토 자동 테스트와 실제 제공자 실행을 구분한다. 모델 응답 성공만으로 파일 변경·테스트·목표 완료를
확정하지 않는다. CLI 터미널은 자체 입력·승인 상태를 소유하므로 Claude의 승인 대기를 앱이 문자열로 추측하지 않는다.
무료/유료 공개 배포 인증·서명/공증·App Store·M2 맥락 자동 전달·M3 경험 추출은 M1 구현 완료와 별개다.

## M1 결과 — 2026-10-18

- Codex CLI 0.160.0: 새 합성 작업 → 실제 구독 응답 → Git 상태/표시용 출력 보존 → 정확한 thread ID 재개를 확인했다.
- Claude Code 2.1.301: 구독 auth status → 원본 CLI PTY → 합성 응답 → 프로세스 그룹 중단 → 같은 session ID 재개를 확인했다.
  새 프로젝트의 신뢰 확인은 원본 CLI 화면을 유지한다. 앱이 자동 승인하지 않는다.
- 임시 storage의 실제 `.app`에서 프로젝트/제공자/목표 입력, Claude 신뢰 확인·응답·Write 승인·중단을 확인했다.
  합성 `verification.txt`의 본문이 `M1_FILE_OK`와 개행으로 정확히 일치했고 중단 후 Git 상태에 표시됐다.
  최종 release 앱을 다시 열어 작업 복원과 새 파일 내용 미리보기도 확인했다.
  최종 앱에서 기존 Claude 세션을 재개해 `M1_FINAL_UI_READY` 응답을 받고, 중단 후 응답·파일 변경이 저장 화면에 남는 것도 확인했다.
- 합성 Codex 서버로 승인 거절·늦은 응답 거부·다른 thread 이벤트 제외·중단·닫힌 연결 실패를 확인했다.
  신호를 무시하는 도구 자식은 READY 이후에 종료를 검증한다. 같은 저장소의 다중 작성자와 workspace 중복 실행을 차단한다.
- 실제 검증에서 발견한 완료 상태 경합, 닫힌 연결 continuation 유실, 부모 종료 뒤 남는 도구 자식,
  다중 저장 덮어쓰기, macOS 경로 별칭/미생성 디렉터리 잠금 정체성을 수정하고 회귀 테스트를 추가했다.
  Claude가 종료 시 화면을 지우는 경우에도 앱 중단 직전 표시용 출력을 보존하도록 합성 PTY 회귀를 추가했다.
- 기존 SQLite 스키마와 수집 데이터는 변경하지 않는다. 기록 검색의 삭제 범위도 가져온 원문/검색 데이터로 명확히 했다.
- 최종 기본 Swift 테스트는 142개 기준 통과했고 실제 CLI 2개는 기본 실행에서 제외한 뒤 별도 통과했다.
  Python은 65개 중 63개 통과/선택 통합 2개 제외다. 문서 상대 링크·코드 블록, shell 문법·ctx 상태·diff 공백 검사도 통과했다.
  release 빌드·ad-hoc 서명 검증을 통과했다. 읽기 전용 라이선스 파일의 반복 복사 오류를 수정하고 연속 빌드도 확인했다.
- 최종 검사 중 기존 `concurrentStoreRebuildsPublishOnlyOneCompleteGeneration`이 간헐 `storageFailure`로 실패했다.
  exclusive writer 합성 재현으로 DB 첫 schema 읽기 전에 busy timeout이 없음을 확인했다. 대기 설정을 첫 조회 앞으로
  이동하고 잠금 중 열기 회귀를 추가했다. 스키마와 데이터의 변경은 없다.

실제 CLI 테스트는 `PLOC_M1_LIVE=1 swift test --filter LiveCLITests`의 명시적 선택이다.
기본 `swift test`에서는 이 suite를 제외하며 외부 모델을 호출하지 않는다. 실패 진단/계정/세션 원시 로그는 Git에 넣지 않는다.
CLI 도움말·protocol·native 입력 동선이 바뀌면 해당 설치 버전에서 재검증해야 한다.
Claude CLI가 보내는 미지원 OSC 7501/DEC 2031에 대해 SwiftTerm이 진단 메시지를 출력하지만 관찰한 입력·승인·중단·재개는 동작했다.
Claude 선택 통합 테스트는 앞선 시작·재개 검증을 통과했으나, 마지막 반복에서는 새 폴더의 신뢰 선택을 자동 키 입력으로
진행하지 못해 30초 timeout으로 실패했다. 최종 앱의 직접 승인/재개/중단 후 출력 보존 확인과 구분한다.
이 선택 테스트의 자동 입력 안정성은 후속 항목이며, 현재 모든 선택 테스트가 반복 통과한다고 간주하지 않는다.

## 제한과 복구

- Claude는 M1에서 safe-mode로 실행해 사용자/프로젝트 커스터마이징을 끈다. 구독 인증과 원본 승인/도구는 유지한다.
  M2의 프로젝트 지침/에이전트 간 맥락 전달은 별도로 설계/검증한다.
- CLI가 연결된 상태와 개별 모델 turn 실행은 다르다. Claude의 승인/대기/완료를 터미널 문자열로 추측하지 않는다.
  Codex 응답 종료와 Claude 종료 코드도 사용자 목표 완료로 표시하지 않는다.
- CLI 종료는 소유 프로세스 그룹까지 확인한다. 별도 session/daemon으로 분리해 실행한 외부 서비스의 종료를 보장하지 않는다.
  이미 발생한 변경을 되돌리지 않으며, CLI 종료를 확인하지 못하면 workspace 잠금을 유지하고 새 실행을 차단한다.
- 앱 재시작은 active 상태를 결과 미확인으로 바꾼다. 이전 PID가 존재하면 재개를 차단하며 사용자에게 기존 실행 확인을 안내한다.
  PID는 실행 결과의 증명이 아니며 재개 과정에서 현재 Git 상태와 제공자 세션을 다시 확인한다.
- 출력은 최대 1 MiB 수준의 표시용 텍스트로 제한한다. 새 파일은 20개/각 64 KiB, symlink/프로젝트 밖/비정규 파일은 내용 미리보기에서 제외한다.
  큰 tracked diff도 한도를 표시한다. 현재 변경은 기존/외부 변경을 포함할 수 있으며 작성자를 자동 분류하지 않는다.
- 작업 파일 저장 실패/손상은 기존 파일을 보존하고 새 실행을 차단한다. 디스크/권한을 복구한 뒤 저장·읽기를 재시도한다.
- 기존 구독 한도와 사용자가 제공자에서 선택한 추가 사용량 정책이 적용된다. 앱에 API key 입력이나 유료 API fallback은 없다.
