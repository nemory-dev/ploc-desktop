# P1 수집 검증 도구 구현계획

실행 절차: `superpowers:executing-plans`로 순차 구현한다. 사용자 요청에 따라
초기 작업에서 commit·push·PR은 하지 않았고, 이후 사용자 요청으로 `5515b9a`에 커밋했다.
push·PR은 요청하지 않았다. 검토 근거는 [구현계획 검토](implementation-review.md).

**목표:** 선택된 로컬 기록의 격리 복사본으로 공식 조회 경로를 검증할 실행 가능한 도구를 만든다.

**구조:** `snapshot.py`는 제한된 파일 복사·무결성, `rpc.py`는 읽기 API allowlist·시간 제한·프로세스 종료,
`probe.py`는 페이지 순회·원문 위치·coverage, `__main__.py`는 실행과 원문 없는 요약, `runner.py`는 격리 정책과 실험 순서,
`review.py`는 명시 요청한 로컬 원문 내보내기를 담당한다.
외부 패키지·서버·DB·UI는 추가하지 않는다.

## 조사 → 수정 → 검증 → 정리

- [x] 설치 CLI의 JSON Schema에서 초기화·필터·페이지 계약 확인.
- [x] `tests/test_snapshot.py`: 정상 복사, 중간 손상·미완료 마지막 줄, symlink·파일 크기 제한,
  중복 세션, 원본 변경 감지를 실패 테스트로 작성한다.
- [x] `tools/codex_probe/snapshot.py`: 명시 파일 최대 10개만 읽고 인증·설정·DB는 복사하지 않는다.
- [x] `tests/test_probe.py`: legacy/paginated, 순서·원문 locator, unknown 종류,
  순환 cursor·부분 응답·조회 실패·같은 입력 재조회 차이를 테스트한다.
- [x] `tools/codex_probe/probe.py`: 목록 기본값/명시값/아카이브와 DB-only를 비교하고,
  선택한 ID만 조회한다. 모든 페이지를 다 읽지 못하면 partial로 보고한다.
- [x] `tests/test_rpc.py`: 실제 가짜 helper 프로세스로 handshake·timeout·비정상 종료·응답 크기 제한·쓰기 API 거부를 검증한다.
- [x] `tools/codex_probe/rpc.py`: JSONL stdio, 제한 시간·응답 크기·요청 allowlist·종료 보장 구현.
- [x] `tools/codex_probe/__main__.py`: macOS sandbox-exec로 network deny·격리 경로 외 쓰기 금지,
  최소 환경·인증 없는 프로필, 임시 복사본 정리, 개수·상태 코드만 출력.
- [x] `python3 -m unittest discover -s tests -v` 실행. 합성 표본으로 실제 CLI 통합 검증.
- [x] 실제 표본 5개 검증. [JSONL 대안과 결과](p1-jsonl-validation.md)를 추가했다. 사람의 원본 UI 대조·제품 가치 검증은 별도로 남긴다.
- [x] README 실행법·장애 대응, source contract·검증 결과, 기존 plan의 현재 상태 갱신.

추가 검증: stdin backpressure·broken pipe 종료·helper symlink, macOS 실제 격리,
활성/아카이브 조회·JSON Pointer 해석을 합성 데이터로 검증한다.

자동 테스트의 성공은 도구 품질 검증이다. 실제 표본 대조 전 P1을 통과로 바꾸지 않는다.
