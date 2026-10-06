# ploc-desktop

기존 AI 개발 도구의 기록에서 요청·재지시·결과를 확인하고, 원문 근거가 있는 개선안을 만드는 macOS 보조 앱 프로젝트입니다.

현재 **P1 수집 검증 도구와 D1a/D1b 로컬 검색·연속 읽기 앱**을 구현했습니다.
Codex·Claude Code JSONL 가져오기·추출 텍스트 검색·긴 메시지 펼침·검증한 원문 이동·재시작 복원이 가능합니다. 회고 분석은 아직 없습니다.
사람의 실제 Codex UI 대조와 제품 가치 검증은 남아 있습니다. 개인 원문은 저장소에 포함하지 않습니다.

- [제품 설계](docs/product.md) · [아키텍처](docs/architecture.md) · [전체 계획](docs/plan.md)
- [계획 검토](docs/implementation-review.md) · [P1 수집 계약과 결과](docs/source-contract.md)
- [실제 표본 결과와 JSONL 대안](docs/p1-jsonl-validation.md)
- [P2/D1a 구현·검증·남은 항목](docs/p2-macos-experiment.md)
- [Claude Code 실험 수집 계약·D1b 결과](docs/claude-source-contract.md)
- [데스크톱 회고·검색 설계](docs/ux-memory-design.md): 2026-09-27 방향 갱신. Ploc 기능의 PC 앱으로서 로컬 대화 기록과 Ploc 데이터를 함께 회고한다.

D1b의 **Claude Code 단일 JSONL 실험 지원**을 추가했습니다. 다음 단계는 D1c 폴더 가져오기입니다.
D1a의 실제 검증과 검색 범위는 [실행 결과](docs/p2-macos-experiment.md#d1a-추가-검증-2026-10-07)를 참고하세요. [계획의 착수 조건](docs/plan.md)에 따라
Ploc 로그인·저장은 자기 토큰 식별과 단계별 저장·재시도 계약을 검증한 뒤 구현합니다. 아직 구현된 기능은 아닙니다.

## macOS 앱 실행

macOS 14 이상, Swift 6/Xcode 16 이상이 필요합니다. 현재 arm64/macOS 15.6.1,
Xcode 16.1/Swift 6.0.2에서 확인했습니다. 별도 Python·Codex CLI·API 키는 필요하지 않습니다.

```sh
cd /Users/hyun/dev/ploc-desktop
swift test
bash scripts/build-macos.sh
open .build/PlocDesktop.app
```

1. `JSONL 기록 가져오기`에서 `tests/fixtures/paginated.jsonl`을 선택합니다.
2. 원시 7행, 표시 이벤트 3개를 확인하고 검색창에 `공개`를 입력합니다.
3. 결과를 열어 연속 대화에서 메시지를 확인한 뒤 `원문 보기`로 원문 4행을 대조합니다.
4. 검색으로 돌아가면 검색어·선택을 유지합니다. 재가져오기는 중복 저장하지 않고, 재시작 시 읽던 위치를 복원합니다.
5. Claude Code 예시는 `tests/fixtures/claude-session.jsonl`을 선택한 뒤 `잠금`을 검색합니다.
   도구 결과·메타/하위 에이전트 맥락은 사용자 요청으로 검색하지 않으며 원문으로 확인할 수 있습니다.

기본 저장소는 `~/Library/Application Support/PlocDesktop/snapshots.sqlite`입니다.
원문을 로컬에 복사해 보존하며 암호화 DB는 아닙니다. 폴더 감시·외부 전송은 없습니다.
휴지통 버튼은 **이 앱이 수집한 데이터 전체 삭제**이며 실행 전 확인창을 표시합니다.
원본 JSONL은 변경하지 않습니다. 긴 내용은 첫 20,000자를 미리 보고 `전체 보기`로 끝까지 읽을 수 있습니다.
사용자·에이전트의 추출 텍스트를 NFC 정규화 후 부분 일치로 검색합니다. 명령 출력 등 원문 전체가 검색되는 것은 아닙니다.
한 대화의 검증된 append만 자동 활성화하며 과거 입력은 현재 선택을 덮지 않습니다. 분기·모호한 리비전은 직접 선택합니다.
FTS5/trigram이 없거나 짧은 입력이면 같은 의미의 부분 문자열 검색을 사용합니다. 본문은 일반 텍스트로 표시합니다.

개인 저장소와 분리해 실험하려면 앱을 먼저 종료하고 다음처럼 전용 임시 폴더를 지정합니다.

```sh
ploc_test_dir="$(mktemp -d /private/tmp/ploc-ui.XXXXXX)"
open .build/PlocDesktop.app --args --storage-directory "$ploc_test_dir"
```

Codex는 지원하지 않는 버전을 거절하며 기존 데이터는 유지합니다. Claude Code는 알려진 메시지 구조를 검증하는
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
