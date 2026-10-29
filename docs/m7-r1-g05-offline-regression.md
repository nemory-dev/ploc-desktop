# M7-R1 G0.5 인증서 없는 전체 회귀 검증

2026-10-24 KST. 현재 checkout의 마지막 FIFO 보완까지 포함해 새로 실행한 결과다.
**오프라인 회귀는 통과했다. G0.5 실제 등록·기동·drain ACK와 G1은 계속 보류한다.**
이 채팅은 이 보고서만 추가했으며 기존 소스·테스트·설정·맥락 문서를 수정하지 않았다.

## 실행 경계와 현재 코드

- Swift의 `CommandExecutionPolicy`는 테스트에서 기본적으로 CLI를 차단한다. `CLIConfiguration`은 허용된 합성 override가 없으면 설치 CLI를 탐색하지 않으며, 직접 RPC/PTY 실행과 `sandbox-exec`의 내부 대상에도 검사를 적용한다. fixture 허용은 TaskLocal 범위다.
- Python의 `tests/process_guard.py`는 정확히 허용한 합성 명령 외 subprocess를 거절한다. G0.5 서명·등록 사전 검사 테스트는 command를 mock하고, prepare 테스트는 파일 생성 전 identity 오류를 주입한다. 실제 spike prepare/run/cleanup 명령을 실행하지 않았다.
- 실행 명령에서 `PLOC_M1_LIVE`, `PLOC_RUN_INTEGRATION`, `PLOC_ALLOW_LIVE_CLI`, `PLOC_UI_EXPORT`를 해제하고 `PLOC_TEST_MODE=1`을 지정했다. 기존 자식 환경 allowlist·합성 fixture를 변경하지 않았고 개인 환경 전체를 출력하지 않았다.
- 실행 전후 `Sources/`, `tests/`, `tools/`, `scripts/`, `Package.swift`, `Package.resolved`의 비무시 입력 파일 **123개 SHA-256이 모두 동일**했다. 병렬 작업 중 바뀐 공유 문서 4개는 이 채팅이 수정하거나 되돌리지 않았다.
- 위 123개의 경로순 `SHA256 + 두 공백 + 상대 경로 + LF` 목록을 다시 SHA-256한 값: `233633198cd37bf269b88a965e914ca27f0c5c34dcf2c1f2caa195ae3e85adcd`.

| 주요 입력 | SHA-256 |
|---|---|
| `Sources/PlocCore/CommandExecutionPolicy.swift` | `1b2d7fa330fc38cd484771294842a0a2685db3e06cc638a26eed412e6e346fbb` |
| `Sources/PlocRuntime/RuntimeLaunchEnvironment.swift` | `edbb07054606e2fd14911951c91ff09d4bed15a0b722cce38d38b07a54cf6aad` |
| `tests/PlocRuntimeTests/RuntimeSigningTests.swift` | `bd9523d987e2e0d15d957c3f88ef599eea87a880414f04010eca52a22adb9778` |

## 실행 명령과 실제 결과

저장소 루트에서 실행했다. 두 테스트 명령의 경과 시간은 `/usr/bin/time -p`로 별도 측정했다.

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 PYTHONDONTWRITEBYTECODE=1 \
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel

env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 PYTHONDONTWRITEBYTECODE=1 \
  python3 -m unittest discover -s tests -v

bash -n scripts/validate-runtime-local.sh scripts/build-macos.sh scripts/ctx.sh
git diff --check
```

| 검사 | 이번 결과 |
|---|---|
| Swift 전체 순차 | exit 0. 프레임워크 집계 **249개**, 개별 로그 **247개 통과·2개 skip·실패 0**. 테스트 121.833초, build 포함 명령 129.38초 |
| RuntimeBootstrapTests | 전체 실행 안의 16개 통과, 1.772초. parameterized 조건 포함 |
| RuntimeSigningTests | 전체 실행 안의 6개 통과, 0.021초. 마지막 FIFO 보완 포함 |
| Python 전체 | exit 0. **75개 집계, 73개 통과·2개 skip·실패/오류 0**. 테스트 0.495초, 명령 0.77초 |
| shell 구문 / diff 공백 | 모두 exit 0 |

Swift의 실제 최종 문구는 `Test run with 249 tests passed after 121.833 seconds.`다.
이 숫자에는 skip된 두 테스트도 포함되므로 **249개를 모두 실행해 통과했다고 표현하지 않는다.**
과거 FIFO 보완 전 248개 결과나 집중 22개 결과를 이번 전체 결과로 복사하지 않았다.

최초 sandbox 실행은 Clang ModuleCache 쓰기 권한 거절로 manifest 단계에서 exit 1이었다.
테스트 본문은 시작되지 않았다. 동일한 실행 경계를 유지한 승인된 로컬 권한 실행으로 위 결과를 얻었으며 코드 수정은 없었다.

이번 전체 실행은 실행 권한만 있는 FIFO 거절, 설치 symlink 허용, 대상 실행 권한 제거 시 거절,
잘못된 명시 도구 경로의 fallback 차단, 자식 PATH·credential/SSH socket 제외를 포함한다.
Python은 identity 부재·잘못된 선택·복수 후보, Apple chain/team 불일치, 잘못된 rg와 drain ACK 누락을 mock/단위 경계에서 검사했다.

## 종료 확인과 한계

- Swift 테스트 명령은 exit 0으로 종료했다. GO 전 부모 종료, 수집 timeout, 실행 실패, 반복 spawn의 자식/FD 수거 단언이 통과했다. Python의 합성 RPC helper 종료·stdin close 실패 후 정리 테스트도 통과했다.
- 종료 후 읽기 전용 프로세스 이름 조회에서 `PlocDesktopPackageTests`, `PlocRuntimeService`, `PlocRuntimeParentFixture`, `PlocPTYLauncher`, `PlocRuntimeSpike` 일치 항목은 **0개**였다. 일반 Python/shell 인터프리터를 포함한 모든 짧은 자식 PID의 전수 종료 증명은 아니다.
- 별도 PID 관측은 실행 파일 경로 조건으로 테스트 호스트를 식별하지 못해 180초 제한에서 종료했다. 이 관측의 빈 PID 목록은 정리 성공 근거로 사용하지 않았다. 위 수거 단언과 최종 이름 조회의 범위만 확인했다.
- 정확한 `gui/<현재 UID>/dev.nemory.ploc-desktop.runtime-spike`에 `launchctl print`만 실행했다. exit 113과 `Could not find service`를 확인했다. 서비스 등록·해제·기동·종료는 호출하지 않았으며 이번 unregister 성공으로 해석하지 않는다.
- Swift skip: Codex 구독 시작/정확한 세션 재개, Claude 구독 PTY 시작/중단/정확한 재개. Python skip: OS sandbox 정책 통합, 실제 Codex 합성 기록 통합. 모두 명시적 opt-in 해제에 따른 정상 제외다.
- release 빌드는 이번 소스 변경이 없어서 반복하지 않았다. 이번 테스트의 debug build 성공을 release·Apple identity 서명·LaunchAgent 실행 성공으로 확대하지 않는다.
- 실제 SMAppService 등록/재등록, 수정된 실제 drain ACK, 인증서·키체인·계정·OS 설정 변경, 모델 호출, 개인 DB/원문 접근, 앱 UI 실행, G1 이후 구현은 미실행이다. 기존 [G0.5 검증과 보류 조건](m7-r1-g05-validation.md)을 유지한다.

로컬 비공유 원본 근거: `/private/tmp/ploc-g05-offline-regression-ut69y9lg/`.
`swift-default.log`, `swift-full.log`, `python-full.log`, 전후 파일 해시 manifest,
`input-summary.json`, `process-final.json`, `launchctl-print.log`에 이번 결과를 보존했다.
이 임시 경로는 영구 보관을 보장하지 않는다. commit/push/PR은 하지 않았다.
