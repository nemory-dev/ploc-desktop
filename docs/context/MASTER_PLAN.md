# Master Plan — ploc-desktop
> Last Updated: 2026-10-07

## Current State

P1 수집 검증 도구와 D1a/D1b SwiftUI·SQLite 로컬 앱이 구현돼 있다. Codex·Claude Code JSONL 가져오기,
추출 텍스트 검색·연속 읽기·긴 메시지 전체 펼침·해시 검증 원문 이동·재시작 복원이 가능하다.
v1 원문을 보존하는 v2 migration과 리비전 선택·색인 실패 복구를 검증했다.
최종 Swift 119개(화면 모델 7개 포함)/Python OS·helper 통합 포함 65개 및 release 빌드 통과.
D1a는 `fd0ab12`에 커밋했고, D1b의 [계약·결과](../claude-source-contract.md)를 추가했다.
D1b의 네이티브 화면 확인은 Mac 잠금으로 보류 중이다.
회고 분석·Ploc 로그인/저장·실제 원본 UI 대조·제품 가치 확인은 미완료다.

## Active Tasks

- [x] D1a: Codex 기록 로컬 검색·연속 읽기·불변 근거 이동. [실행 단위](../plan.md)의 순서와 검증 기준을 따른다.
- [x] D1b: Claude Code 단일 파일 실험 어댑터·공통 검색/원문·소스 구분·회귀 검증.
- [ ] 경험 회상 개선: [진단과 제안](../experience-recall-analysis.md)을 검토하고 최초 범위를 정한다. 제안 단계이며 제품 코드 변경 승인으로 간주하지 않는다.
- [ ] 실제 실패 질의의 범위·검색 trace·정답 asset 존재 여부를 확인해, 코드에서 재현된 문제와 운영 누락 원인을 연결한다.

## Next Actions

1. Mac 잠금 해제 후 D1b 합성 파일의 네이티브 화면 확인.
2. D1c 폴더 가져오기·취소·재시도·대표 크기 검증.

경험 회상 별도 제안의 후속 순서:

1. 검색 개선 착수 시 먼저 문항 원문/동의 표현/부정 사례의 평가 기준을 고정한다.
2. Ploc 서비스는 자동 유형 제한·키워드 추출·프로젝트 provenance를 작은 단위로 수정하는 방안을 우선 검토한다.
3. 데스크톱은 D1a → D1b/D1c의 검색·원문 기반 위에서 경험 근거 묶음을 실험한다.

## Constraints

- 기존 `docs/ux-memory-design.md`의 D0-Ploc 인증/재시도 계약 통과 전 D3/D4 네트워크 구현을 시작하지 않는다.
- Ploc 서버 스키마·공개 API·배포·개인 기록은 변경하지 않는다. 로컬 앱 v2는 D1a 범위로 적용했다.
- ctx-kit 설치는 완료; 자동 Git hook·commit·push 없음. 설치 검증 명령은 [사용법](../ctx-kit.md).

## Source Documents

- [현재 실행 방법](../../README.md)
- [제품 목적](../product.md) · [아키텍처](../architecture.md) · [전체 계획](../plan.md)
- [D0~D6 회고·검색 설계](../ux-memory-design.md)
- [P2 구현과 미검증 항목](../p2-macos-experiment.md)
