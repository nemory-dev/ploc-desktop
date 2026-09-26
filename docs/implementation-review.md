# 구현계획 검토와 첫 개발 범위

검토일: 2026-09-26. 기준 커밋: `3b53251`.

## 판단

단일 소스 → 수집 계약 → 저장 → 근거 조회 → 규칙 분석이라는 순서는 타당하다.
로컬 실행, 판단 불가 기본값, 원문 근거, 사용자 수정 보존도 유지한다.
현재 앱 코드가 없으므로 여러 단계의 UI·DB를 동시에 만드는 대신 P1을 먼저 구현한다.

## 확인한 환경과 계획 보완

| 항목 | 근거와 영향 |
|---|---|
| 개발 환경 변경 | 현재 Mac arm64, macOS 15.6.1, Xcode 16.1, Swift 6.0.2. Windows·Mac 사용 불가 기록은 과거 관찰로 유지한다. Swift 스택 실험을 시작할 환경은 있으나 앱 권한·배포 검증은 별도다. |
| Codex 버전 변경 | 설치 CLI는 0.155.1. `generate-json-schema`로 로컬 계약을 확인했다. 0.155.0-alpha.16 관찰을 현재 지원 범위로 사용하지 않는다. |
| 전체 대화 조회 | 설치 스키마의 `ThreadReadParams.includeTurns`는 paginated thread의 full-history hydration을 deprecated로 표시한다. `historyMode`를 확인하고 `thread/turns/list`, `thread/items/list`의 페이지 종료까지 확인해야 한다. |
| 요약과 원문 구분 | `Turn.itemsView`는 notLoaded/summary/full이다. 빈 items나 summary 응답을 원문 전체로 처리하지 않는다. 원문 API도 소스 기록에 남지 않은 출력을 복원하지는 못한다. |
| 메타데이터 복구 | `thread/list`의 `useStateDbOnly=true`는 해당 요청의 JSONL 복구 스캔을 생략한다. 실제 합성 실험에서는 DB를 복사하지 않았어도 첫 DB-only 조회에 기록이 나타났다. helper 시작 과정의 상태 초기화도 있으므로 전체 무변경 실행 보장으로 해석하지 않는다. 격리 프로필만 사용하고 전후 파일 상태를 비교한다. |
| P1 완료 기준 | 합성 fixture 통과와 실제 데스크톱 기록 원문 대조를 분리한다. P1 도구 실행만으로 P1 합격·MVP 완료를 선언하지 않는다. |
| 중복·분기 | sessionId는 분기 트리 사이에 공유될 수 있다. threadId도 함께 보존하며 문장 유사성만으로 독립 사례를 세지 않는다. 재조회 동일성은 저장소의 중복 없는 재처리 보장과 다르다. |
| 스냅샷 원자성 | P3에서 파일 staging과 DB commit 사이의 크래시 복구 규칙이 추가로 필요하다. SQLite transaction만으로 파일까지 원자적으로 바뀌지는 않는다. 이번 단계에 DB를 먼저 만들지 않는다. |

공식 문서: [Codex App Server](https://learn.chatgpt.com/docs/app-server).
설치 버전 스키마 재현 명령:

```sh
codex app-server generate-json-schema --out /tmp/ploc-app-server-schema
```

## 선택한 첫 구현

1. **추천·채택: P1 개발용 검증 도구.** 선택한 파일만 임시 프로필에 복사하고,
   네트워크를 차단한 helper로 조회한다. 앱 구현 전 가장 큰 불확실성을 줄인다.
2. SwiftUI·SQLite부터 구현: 화면 확인은 빠르지만 수집 경로가 부적합하면 재작업한다.
3. JSONL 파서를 바로 채택: 프로세스 실행은 간단하지만 내부 형식 의존을 먼저 확정한다.
   공식 조회가 최소 계약을 만족하지 못할 때만 별도로 검토한다.

P1 도구는 Python 3.11 이상 표준 라이브러리만 사용한다. 앱의 서버나 백엔드가 아니며
Swift 앱에 Python 런타임을 포함한다는 결정도 아니다. 코드 실행·변경 API는 사용하지 않는다.
실제 파일은 사용자가 선택한 범위에서만 읽는다. 원문·ID·경로·helper stderr는 콘솔 보고서에서 제외한다.

현재 환경·스키마와 합성 자료의 실제 helper 조회를 확인했다. 실제 데스크톱 표본 대조, 앱 빌드·UI, SQLite,
독립 작업 분석, 유용한 개선안은 아직 검증하지 않았다.
