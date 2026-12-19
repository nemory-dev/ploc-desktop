# M7 A3 후속 — 출력 삭제·읽기 lease·저장 예산

작성일: 2026-10-25 KST. 실제 모델 호출 없이 별도 합성 runtime 저장소만 변경했다. 일반 앱/개인 저장소는 legacy 경로다.

## 2026-11-28 스케줄링 직접 연결과 관측 영향 대조

- **결론:** 같은 승인·직전 출력의 실제 스레드에서 `Running`·`Runnable`·`Preempted`·`Blocked` 구간을 연결했다. 그러나 이번에도 **250ms 초과가 재현되지 않아 과거 250.149292/365.448/320.435ms의 원인·해결은 미확정**이다. 스케줄링 전용 수집도 전체 동시 시험의 오류를 없애지 못했다. 제품·시험의 영구 변경은 0이며, 낮은 추적 p99를 개선이나 정상 전체 검증으로 판정하지 않는다.
- **착수·보호:** HEAD `b042386`, 미커밋 문서 4개, macOS 15.6.1/arm64·Swift 6.0.2·xctrace 16.0과 고정 의존성 revision을 직접 확인했다. 이전 두 진단 폴더 manifest 59/101개 모두 일치했다. 현재 비무시 파일 402개와 현재 소스 사본을 Git 제외 `.build/diagnostics/p99-scheduling-20261128/original`에 새로 보존했다. 11월 15일 `/private/tmp` 경로에는 디렉터리만 남았고 파일은 없었다. 과거 Swift 사본을 덮어쓰지 않았다.
- **계측 경계:** 현재 소스에 승인 요청/본문/반환, 출력 본문, transaction 6단계와 백업 조회만 임시 계측했다. 별도 sampler·VFS 교체·경쟁 peer는 실제 승인 부하에 추가하지 않았다. `(합성 helper PID, 생산자 수, 승인/출력 일련번호)`로 같은 호출을 식별하고 스레드 ID·단조 시각을 기록했다. 이는 실제 승인 UUID를 저장한 자료가 아니며, 요청→본문 시간도 runtime의 원자적 enqueue 시각이 아니다. actor 진입 전 시간 전체를 특정 스레드의 Runnable 시간으로 계산하지 않는다.
- **수집 준비의 실패와 보완:** 첫 합성 시도는 도구 출력 문구 불일치, 다음은 Darwin 알림의 초기 상태 오인, 이후는 잘못된 signpost category로 실패했다. 실제 시작 알림만 기다리고 `PointsOfInterest` category를 사용한 대조부터 유효 자료로 삼았다. 초기 전체 실행에서는 주입한 환경이 격리 자식 `swiftpm-testing-helper`에 상속되어 자식도 gate에서 기다리고 준비 PID 파일을 덮어썼다. 이 실행은 **533 통과·2 건너뜀·20 실패/27 issues**이며 부하 비교에서 제외했다. 계측 constructor가 gate/주입 환경을 제거하고 준비 파일을 독점 생성하도록 고친 뒤 실제 터미널·FD 격리 시험과 승인 부하 3개가 통과했고 부모 PID 유지도 검증했다. 이 수정은 조사 도구에만 적용했다. 소실된 과거 커널 추적의 오류 원인까지 확정하지 않는다.
- **스케줄링 전용 수집:** 기본 `Thread State Trace` + `Points of Interest` 구성의 테이블에는 syscall·VM·사용자 스택 수집도 포함됐다. 설치 SDK의 `SystemTrace` 패키지 모델을 참조하여 `thread-state`와 원시 `os-signpost`만 요청하는 `SchedulerOnly.instrpkg`를 로컬 빌드했다. 실제 작은/전체 trace의 12개 테이블에 syscall·VM·사용자 callstack 요청이 없음을 검사했다. 시스템 패키지 설치나 OS 설정 변경은 없었다. 상태 의미는 [Apple의 System Trace 설명](https://developer.apple.com/videos/play/wwdc2016/411/)을 따르며, `Interrupted`를 별도로 남긴다.
- **양성·음성 검증:** 스케줄링 전용 합성 sleep 125.031ms 중 Blocked 125.000ms, CPU 작업 80.039ms 중 Running 79.806ms, CPU 경쟁 대조 160.020ms 중 Running 79.528ms·Preempted 80.405ms를 관측했다. 세 구간의 상태 합 누락은 0이다. CPU 경쟁은 관측 수단 검증에만 사용했다. 작은 승인/자식 3시험에서 표식 801개·메모리 이벤트 6,097개·승인 96/출력 208본문과 각 단계의 상태를 연결했다. 표식 누락·스레드 오연결·상태 누락·단계 누락·시작/종료 시각 변조·상한 초과의 7개 분석 대조를 모두 거절했다. 처음 종료 시각 변조를 놓친 분석기는 후속 호출 경계 검사로 보완했다.

| 같은 소스의 전체 대조 | 생산자 1 / 4 / 8 p99 (ms) | 실제 결과·해석 |
|---|---|---|
| 자식 상속 수정 후 기본 스레드 추적 | 16.189 / 7.616 / 13.195 | 541 통과·2 건너뜀·12 실패/14 issues, 104.343초. 생산자 1의 queued overlap 0으로 부하 계약도 실패 |
| 같은 계측/gate, 커널 추적 없음 | 48.594 / 67.504 / 55.301 | 552 통과·2 건너뜀·stdin 1 실패/1 issue, 66.832초. 세 생산자 overlap 유지 |
| 스케줄링 전용 추적 | 40.236 / 5.474 / 10.948 | 544 통과·2 건너뜀·9 실패/17 issues, 75.295초. 승인 부하·세 생산자 overlap 통과, 전체는 실패 |

각 조건은 가설에 따른 1회 대조이며 통계적 성능 개선률이나 모든 별도 오류의 단일 원인을 확정하지 않는다. 실제 CLI 2개는 계속 건너뛰었다. 스케줄링 전용 구성에서도 drain·취소·adapter·XPC 등 별도 오류가 남았고, 기본 추적보다 수집 테이블이 적다는 사실을 관측 영향 제거로 해석하지 않는다.

- **최종 추적의 같은 승인·직전 출력:** 생산자 1 승인 0번의 왕복은 40.236ms, 진입 전 16.354ms, 본문 23.774ms다. 본문은 Running 3.449ms·Blocked 5.310ms·Runnable 2.795ms·Preempted 12.189ms·Interrupted 0.031ms다. 진입 전 구간과 직전 출력 1번은 16.029ms 겹쳤다. 해당 출력 본문 16.127ms도 Running 2.974ms·Blocked 6.506ms·Runnable 2.297ms·Preempted 4.321ms·Interrupted 0.028ms로 연결했다. 승인 내부의 보호 5.497ms에는 Preempted 5.152ms, `COMMIT` 3.823ms에는 Blocked 0.987ms와 Runnable 2.740ms가 있었다. 경과-CPU 차이로 환산한 값이 아니라 같은 스레드의 trace 구간 교차다. 차단의 내부 자원·잠금 소유자나 과거 초과 원인까지는 알 수 없다.
- **완전성·비용 한계:** 최종 표식 801/801·승인 96/96·출력 208/208, 메모리 이벤트 6,097개·상한 초과 0, 모든 본문/단계의 상태 합 누락 0을 검사했다. 시작 표식 전후 시각과 trace 시각으로 얻은 공통 시계 오프셋 범위는 7.541µs다. 시작 표식 emit 구간 최대는 0.483ms, 합은 9.441ms이며 수집·스케줄링 변화까지 포함한 전체 관측 비용의 상한은 아니다. 표식 완전성과 전체 시험의 대표성은 별개다.
- **복원·최종 검증:** 이번 착수 사본으로 계측을 제거하고 402개 hash·시작 Git 상태 일치를 확인했다. 무계측 재빌드와 기존 관련 **62 통과(3.545초)**, p99 151.888/17.438/78.226ms다. 별도 실패한 `actualPartialStdinWriteIsUnknownAndNeverReplayedAfterDrain`와 계측 상속에 영향받은 격리 터미널을 포함한 **2시험도 통과(1.385초)**했다. 단독 통과로 전체 stdin 실패 원인을 해결했다고 보지 않는다. 제품 변경이 없어 추가 무계측 전체·release·Python·모바일은 실행하지 않았다.
- **자료·남은 일:** 새 진단 폴더의 `README.txt`, `run-summary.json`, `full-scheduler/analysis.json`, `full-scheduler/result.json`, `collection-check.json`, `small-scheduler/negative-controls.json`, `restoration.json`, 최종 두 로그와 manifest를 보존했다. 동일 기본/스케줄링 전용 전체를 무가설 반복하지 않는다. 시간축 연결 수단은 확보했지만 실제 초과에서의 관측과 추적이 동시 실행에 미치는 영향의 분리가 남았다. 다음 관측은 먼저 spawn/XPC/협동 실행에 대한 추적 영향을 작은 대조로 검증하거나 더 낮은 영향의 수집 경계를 확인해야 한다. 제품 보호·250ms 기준·원래 부하, 실제 모델·Android 실기·개인 자료/DB·서비스/OS/계정 변경·비용·배포·추가 Git 게시 보류를 유지했다.

## 2026-11-28 승인 부하와 백업 조회 경쟁 대조

- **결론:** 현재 소스로 승인 부하와 별도 백업 조회 경쟁을 연결했다. 작은 대조의 조회 지연 증가와 전체 실행의 잠금 대기는 확인했지만 **250ms 초과는 재현되지 않았고, 과거 250.149292/365.448/320.435ms의 직접 원인은 미확정**이다. 제품·시험의 영구 변경은 0이다. 백업 제외 확인을 생략·캐시·xattr로 치환하지 않았다.
- **착수·보존:** `b042386`과 미커밋 맥락 문서 3개를 직접 확인했다. macOS 15.6.1/arm64·Swift 6.0.2, Package.resolved의 두 revision과 로컬 checkout 일치를 확인했다. 현재 비무시 파일 402개 해시와 새 사본을 `.build/diagnostics/p99-contention-20261128/original`에 보존했고 이전 진단 manifest 101개도 모두 일치했다. 과거 Swift 사본을 현재 코드에 복사하지 않았다. 제한된 첫 실행은 백업 제외 XPC 차단으로 `storageBlocked`였으며 성능 결과에서 제외했다. 허용된 합성 저장소 범위에서 재빌드한 원본 부하는 1 통과(1.028초), p99 7.359/12.880/12.947ms다.
- **가설·작은 대조:** 다른 저널들의 백업 제외 조회 경쟁이 승인 지연을 유발하는지 검사했다. 원래 1/4/8 생산자·16×32KiB 출력·승인 32×3·우선순위·실제 출력 겹침·250ms 조건을 유지했다. 별도 합성 저널 8개를 준비하고 각 peer의 첫 조회 완료 뒤 대상 부하를 시작했다. peer는 대상 출력·승인 종료까지 네 파일의 백업 상태만 조회하거나 `lstat`만 수행했다. 대상의 모든 보호·내구성 검사는 그대로다. peer 수행 횟수를 남겼으며 조건별 총작업량/CPU 비용이 같지 않으므로 차이를 순수 잠금 비용이나 개선률로 해석하지 않는다.

| 현재 소스의 계측 대조 | 생산자 1 / 4 / 8 승인 p99 (ms) | 대상 백업 조회 p99 / 최대 (ms) |
|---|---|---|
| 추가 peer 없음 | 9.374 / 10.588 / 16.389 | 0.054 / 0.256 |
| 백업 조회 peer 8개 | 10.447 / 13.563 / 14.301 | 0.317 / 1.811 |
| `lstat` peer 8개 | 7.990 / 11.746 / 12.641 | 0.139 / 0.449 |
| 추가 peer 없는 기본 전체 동시 | 103.436 / 92.819 / 73.994 | 아래 같은 호출 분석 참조 |

- **측정 경계 검증:** 각 실행에서 초기화 3·승인 96·출력 208 scope, 이벤트 54,602개, 대상 백업 조회 3,200개를 검증했다. 이어 다른 저널의 진행 중 백업 조회 수/누적 진입 수와 승인 반환값을 추가했다. 작은 양성 대조에서 peer 28,139회×4 조회와 초기화 조회를 포함한 113,900회가 기록됐고 대상 조회 3,200개 모두에서 경쟁을 관측했다. 승인 96개의 반환값과 로그의 p99도 일치했다. 백업 조회 누락·반환 누락·음수 경쟁 계수·표본 상한 초과를 넣은 네 분석 대조를 모두 거절했다. 외부 `sample`·SQLite VFS 교체·커널 추적은 사용하지 않았다.
- **기본 전체의 같은 호출:** 전체는 **553 통과·실제 CLI 2 건너뜀·실패 0, 70.758초**다. 대상 부하가 끝날 때까지 다른 저널의 백업 조회 10,859회를 셌고, 대상 조회 3,200개 중 857개에서 경쟁을 관측했다. 표본 1,183개 중 같은 호출 내부의 유효 표본은 1,172개, 상한 초과는 0이다. 생산자 4의 승인 12번(0부터)의 백업 조회 8.068ms에서 앞뒤 WAITING·레지스터 조회 성공·`__ulock_wait2` → `_os_unfair_lock_lock_slow`와 다른 조회 1개를 연결했다. 이것만으로 잠금 소유자나 전체 지연 시간을 확정하지 않는다. 계수는 계측된 `RuntimeJournal` 조회 범위이며 프로세스 안의 모든 설정 API나 다른 프로세스를 포괄하지 않는다.
- **최대 승인과 직전 출력:** 생산자 1의 승인 22번은 103.436ms 중 actor 진입 전 0.013ms·본문 103.413ms(CPU 3.468ms)다. 본문의 저장 연산 53.980ms·첫 보호 29.705ms·두 `COMMIT` 3.787/11.216ms로 지연이 분산됐다. 생산자 4의 승인 5번은 92.819ms 중 본문 92.795ms이며 `COMMIT` 하나가 45.771ms였다. 생산자 8의 승인 23번은 73.994ms 중 진입 전 12.536ms·본문 61.452ms이고, 진입 전 구간은 직전 출력 24번과 12.514ms 겹쳤다. 해당 출력의 백업 조회 최대는 0.098ms, 저장 연산과 `COMMIT`은 6.344/9.106ms였다. 이 표본에서 모든 지연을 백업 조회 하나로 설명할 수 없다.
- **RUNNING 해석:** 가장 긴 백업 조회 28.505ms(CPU 0.094ms)는 RUNNING 9표본이었고 직접 잠금 대기는 포착하지 못했다. 공개 XNU의 [스레드 정보 변환](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/thread.c)은 `TH_RUN`을 `TH_STATE_RUNNING`으로 보고하며, [내부 상태 정의](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/thread.h)는 실행 중과 실행 큐 대기를 모두 포함한다. 따라서 이 표본이나 경과-CPU 차이만으로 정확한 CPU 실행/스케줄러 대기/커널 대기 시간을 나눌 수 없다. 과거 초과의 원인으로 환산하지 않는다.
- **복원·최종 검증:** 이번 착수 사본으로 계측을 제거하고 402개 해시·Git 상태가 모두 시작 상태와 일치함을 확인했다. 무계측 소스를 다시 빌드한 뒤 보호·승인·출력·bootstrap·in-process 관련 **62 통과·실패 0, 3.283초**, p99 7.891/14.391/7.842ms다. 제품 변경이 없어 무계측 전체·release 번들·Python은 추가 실행하지 않았다. 전체 계측 결과를 무계측 전체 결과로 표현하지 않는다.
- **자료·다음 경계:** 새 진단 폴더의 `full.v2-summary.json`, `full.json`, `counter-control.json`, `negative-controls.json`, `restoration.json`, `final-related.log`와 `manifest.json`을 보존했다. 실행은 새 `swift-check test [--filter …]` wrapper로 고정 의존성과 live opt-in 해제를 유지했다. 다음은 실제 초과와 같은 승인/선행 출력의 내부 호출 및 on-CPU/실행 큐/차단 구간을 직접 연결하는 관측이다. 무가설 전체 반복, 임의 부하 증대로 만든 초과를 과거 사건의 원인으로 해석하기, 보호 생략·기준 완화는 하지 않는다. 기존 실제 모델·Android 실기·개인 자료/DB·서비스/OS/계정 변경·비용·배포·추가 commit/push/PR 보류를 유지했다.

## 2026-11-27 보호 내부 잠금 대기와 불필요한 URL 메타데이터 조회 제거

- **결론:** 보호 검사 내부의 실제 잠금 대기를 작은 대조와 기존 전체 부하에서 확인했다. `protectFiles`·`validateStorageIdentity`의 파일 URL 생성 두 곳에 `isDirectory: false`를 지정해 불필요한 파일 종류 조회를 제거했다. 파일 정체성·권한·백업 제외 재검사는 유지한다. **과거 250.149292/365.448/320.435ms 초과의 원인과 해결은 여전히 미확정**이다. 이번에 해당 초과를 재현하지 못했으며, 아래 조회 제거를 p99 해결로 확대하지 않는다.
- **준비:** 현재 소스의 새 사본·비무시 파일 402개 SHA-256·Git 상태를 먼저 보존했다. 고정 의존성 revision은 11월 26일 기록과 일치한다. 제한된 실행에서 백업 제외 확인 XPC가 차단돼 `storageBlocked`로 종료한 첫 실행은 부하 결과로 쓰지 않았다. 기존 허용 범위의 별도 합성 저장소로 실행한 원본 부하는 1 통과, p99 9.985/24.476/19.357ms다. 과거 임시 Swift 사본을 현재 소스에 덮어쓰지 않았다.
- **계측 검증:** 현재 소스의 정체성 검사·URL 생성·경로 변환·`lstat`·캐시 무효화·백업 제외 조회/쓰기를 각각 나눴다. SQLite VFS는 변경하지 않았다. 작은 승인 부하의 초기화 3·승인 96·출력 208 구간과 이벤트 54,602개를 연결했다. 백업 조회 누락·승인 누락·기록 상한 초과를 주입한 분석 대조 3개 모두 실패했다. 함수 경계 시간은 Swift 변환 등을 포함하며 단일 syscall 시간으로 해석하지 않는다.
- **작은 대조:** 같은 제품 보호 함수를 대상 4,096회 실행하고, 추가 합성 저널 8개가 보호 검사 또는 `lstat`만 수행하는 조건과 비교했다. 추가 작업은 준비 gate 뒤 시작해 대상 종료까지 진행했고 실제 횟수를 기록했다. 대상 백업 조회 16,384건의 p99는 단독 0.038ms, 보호 경쟁 0.481ms, 메타데이터 경쟁 0.042ms였다. 첫 보호 경쟁의 WAITING 7표본은 모두 백업 조회 안이었으며 다른 두 조건은 0이었다. 경쟁 종류에 따라 수행량/CPU 사용도 다르므로 이 차이를 순수 잠금 비용으로 환산하지 않는다.
- **실제 대기 지점:** 표본 앞뒤가 같은 호출 안에 있고 `thread_info` 두 번 모두 WAITING, `thread_get_state` 성공인 경우만 PC/LR의 대기 근거로 사용했다. 80ms pthread 잠금·sleep·CPU 대조에서 각각 `__psynch_mutexwait` 66표본·`__semwait_signal` 61표본·RUNNING 64표본을 얻었다. 보호 경쟁에서는 백업 조회 0.842ms(CPU 0.125ms) 안의 `__ulock_wait2` → `_os_unfair_lock_lock_slow`를 연결했다. [Apple의 thread API](https://developer.apple.com/documentation/kernel/1418576-thread_get_state)와 [잠금 구현](https://github.com/apple-oss-distributions/libplatform/blob/main/src/os/lock.c)을 참고했으며 표본 수를 정확한 대기 시간으로 환산하지 않는다.
- **스택 근거:** 첫 외부 `sample` 결과는 호출 그래프가 비어 있어 제외했다. 측정 뒤에도 소유 시험 프로세스를 유지하는 구성에서 대상 스레드의 스택을 확보했다. 백업 조회는 `CSBackupIsItemExcluded` → `_CSBackupSettingsIsPathExcluded` → `CFPrefsSource copyValueForKey:` 등의 설정 조회 잠금에서 기다렸다. URL 생성은 `URLByAppendingPathComponent:` → 파일 속성 조회 → `FSMountPrepare` → `_SCSessionUniverseByUIDAcquireAndLock`/`__psynch_mutexwait` 경로를 포함했다. 이 집계 스택의 각 표본을 이전 69.566ms 보호 검사나 과거 초과 승인에 직접 대응시키지는 않는다.
- **기존 전체 부하 연결:** 임시 대조 시험을 제외한 원래 555개 실행에서 승인 96·출력 208·이벤트 54,602개, 유효 표본 1,341/1,357개, 기록 상한 초과 0을 확인했다. 같은 호출의 앞뒤 WAITING/레지스터 조건을 충족한 표본은 17개다. 생산자 4의 승인 26번(0부터)의 백업 조회 8.794ms(CPU 0.063ms)에서 unfair lock, 생산자 8의 출력 123번 URL 생성 12.088ms(CPU 0.036ms)에서 pthread mutex 대기를 관측했다. 가장 긴 URL 생성 32.252ms와 백업 조회 21.414ms에는 RUNNING 표본이 있었으므로 모든 긴 시간을 이 잠금으로 설명하지 않는다. 전체 결과는 553 통과·실제 CLI 2 건너뜀, p99 96.588/48.847/55.326ms다.

**최소 수정의 실패/성공 대조**

[Apple 문서](https://developer.apple.com/documentation/foundation/nsurl/appendingpathcomponent%28_%3A%29)는 종류를 생략한 파일 URL 생성이 동기 메타데이터 조회를 할 수 있다고 명시한다. 해당 경로들은 고정된 일반 파일 이름이며 실제 종류는 바로 뒤의 `lstat`로 검사한다. 따라서 URL을 구성할 때만 파일 힌트를 지정했다. 백업 상태를 캐시하거나 xattr 단순 조회로 대체하지 않았다.

합성 프로세스에만 시험용 `getattrlist`/`__getattrlist` 전달 계측을 넣어 URL 생성 안의 실제 호출을 셌다. 기존 구현은 **16,384회로 기대 0 검사가 실패**, 두 힌트를 적용하면 **0회로 통과**했다. 전체 hook 계수는 각각 16,521/32로, 계측 미작동에 따른 거짓 0이 아님을 확인했다. 두 실행 모두 실제 `lstat` 24,576회와 백업 조회 16,384회를 유지했다. 이 대조는 불필요한 종류 조회 제거의 근거이며 250ms 기준의 재현/수정 대조는 아니다. 영구 시험 코드나 계측 hook은 남기지 않았다.

| 최종 무계측 검증 | 실제 결과 | 생산자 1 / 4 / 8 p99 (ms) |
|---|---|---|
| 관련 보호·승인·출력·bootstrap·in-process 회귀 | 62 통과, 3.139초 | 7.658 / 17.774 / 7.825 |
| 기본 전체 동시 | 553 통과·실제 CLI 2 건너뜀·실패 0, 77.155초 | 97.691 / 33.827 / 73.583 |

- **배포용 빌드:** 위 고정 wrapper로 `bash scripts/build-macos.sh`를 실행해 앱·RuntimeService·PTYLauncher 3제품과 기존 ad-hoc 서명/strict 검증을 통과했다(exit 0). 앱 실행·서비스 등록·배포는 하지 않았다. Python·Android·수동 native UI는 Swift 내부 URL 두 곳만 변경해 재실행하지 않았다.
- **복원·범위:** 임시 계측/대조 파일을 제거하고 현재 세션의 시작 사본으로 복원한 뒤 위 두 힌트와 이유 주석만 남겼다. 문서 갱신 전 402개 중 `RuntimeJournal.swift` 외 401개 hash 및 전체 Git 상태가 시작 상태와 일치했다. 원래 250ms·승인 수·생산량·겹침·내구성·receipt·권한/backup·자식/FD 조건을 보존했다. 파일 누락·교체·symlink 거절, 권한/백업 복구와 기존 출력/승인 회귀는 관련 suite로 확인했다.
- **남은 조사:** 백업 제외 조회의 설정 잠금과 RUNNING 상태의 긴 경과는 남는다. 실제 250ms 초과가 다시 관측되면 같은 승인·직전 출력에서 이 내부 호출과 스레드 상태를 연결해야 한다. 이번 수치 차이로 개선률을 주장하거나 무가설 전체 반복·검사 생략·기준 완화로 닫지 않는다.
- 자료는 Git 제외 `.build/diagnostics/p99-protection-20261127`에 보존했다. `full.summary.json`, `full.waits.json`, `held-sample-stacks.txt`, `url-audit-{red,green}.log`, `negative-controls.json`, `restoration.json`, `final-related.log`, `final-full.log`가 핵심이다. `manifest.json`은 보존 파일 해시다. 과거/이번 임시 Swift 사본은 관측 근거이며 이후 소스에 덮어쓰지 않는다. 실제 모델·Android 실기·개인 자료·서비스/OS/계정 변경·비용·Git 게시를 실행하지 않았다.

```sh
.build/diagnostics/p99-protection-20261127/swift-check test --filter \
  'RuntimeFileProtectionTests|RuntimeOutputTests|RuntimeOutputLoadTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeBootstrapTests|InProcessRuntimeTests'
.build/diagnostics/p99-protection-20261127/swift-check test
PATH="$PWD/.build/diagnostics/p99-protection-20261127/bin:$PATH" bash scripts/build-macos.sh
```

위 wrapper는 고정 의존성과 live opt-in OFF를 사용한다. 최종 코드에는 계측이 없어 `PLOC_P99_RESULT`만 설정해도 관측 자료가 생성되지 않는다.

## 2026-11-26 SQLite 파일 작업과 관측 비용 분리

- **결론:** 동일 승인·직전 출력의 SQLite 파일 작업과 스레드 상태를 전체 부하에서도 연결했다. 두 계측 전체 실행은 각각 553 통과·실제 CLI 2 건너뜀·실패 0이다. 250ms 초과는 재현되지 않았고, 과거 250.149292/365.448/320.435ms의 원인은 여전히 미확정이다. 영구 제품·시험 수정은 하지 않았다.
- 이전 `/private/tmp` 추적 디렉터리들은 남았지만 `rg --files -uu`로 파일을 찾지 못했다. 현재 `Package.resolved`와 로컬 checkout의 SwiftTerm `5d14406844143538cd8f8851d2d8a67c1fe443e5`·swift-argument-parser `6a52f3251125d74daf04fcbd5e6f08a75d074382` 일치를 확인하고, live opt-in OFF·고정 의존성의 새 wrapper를 만들었다. 원본 부하 1개는 통과했고 p99는 6.543/13.667/14.697ms였다.
- **수집 방식 검증:** 설치된 시스템 SQLite 3.43.2의 `unix` VFS는 `xSetSystemCall`을 제공했으나, WAL/FULL/fullfsync 대조에서 이 경유로 `F_FULLFSYNC`/`F_BARRIERFSYNC`를 관측하지 못했다. 이를 완전한 syscall 수집기로 쓰지 않았다. [SQLite VFS 계약](https://sqlite.org/c3ref/vfs.html)에 따라 별도 이름의 시험용 VFS를 등록하고, 대상 합성 저널에만 명시 선택했다. 기본 VFS·시스템 SQLite·동기화/잠금 정책은 그대로이며 [파일 메서드](https://sqlite.org/c3ref/io_methods.html)를 원래 구현에 전달한다. `xSync` 시간은 그 메서드의 경과 시간으로, 단일 커널 호출 시간으로 해석하지 않는다.
- 대상 actor의 동기 append/approve 구간만 메모리에 기록했다. 별도 pthread는 실행 중인 해당 구간의 Mach thread 상태를 1ms 요청 간격으로 표본화한다. 실제 간격은 보장하지 않으며, 구간 시작·끝 안에 포함된 성공 표본만 분석했다. 80ms sleep 대조는 WAITING, 80ms CPU 대조는 RUNNING, 실제 파일 동기화는 UNINTERRUPTIBLE 표본을 얻었다. [XNU 상태 정의](https://raw.githubusercontent.com/apple-oss-distributions/xnu/main/osfmk/mach/thread_info.h)를 따르며 표본 수를 정확한 대기 시간 비율로 환산하지 않는다.
- 작은 대조에서 초기화 3·승인 96·출력 208 구간과 각 transaction의 commit을 연결했다. 승인 누락·commit 누락·기록 상한 초과를 주입한 분석 대조 3개는 모두 실패했다. 첫 전체에서는 17,228개 이벤트, 유효 스레드 표본 1,620/1,630개, 기록 상한 초과 0이다. 출력 처리 시작 뒤 transaction 이전의 최대 61.227ms가 분류되지 않아 이를 제품 원인으로 단정하지 않았다.
- **경계 보완 후 두 번째 전체:** 출력 상태 조회, 전체 처리 구간, 관측 함수 진입/종료 시간을 추가하고 기록 버퍼 페이지를 부하 전에 접근했다. 307개 구간·17,927개 이벤트·유효 표본 1,676/1,681개·기록 상한 초과 0이다. 출력 상태 조회 최대는 12.091ms(스레드 CPU 0.220ms, RUNNING 6표본)였다. 이전 실행의 61ms와 같은 사건이 아니므로 그 원인을 해결한 것으로 보지 않는다.
- 생산자 4의 승인 1번은 113.775ms 중 actor 진입 전 19.265ms, 본문 94.510ms였다. 본문의 보호 검사 69.566ms에서 CPU 0.747ms와 WAITING 7/RUNNING 10표본을 얻었다. 보호 내부의 어떤 호출이 대기를 유발했는지는 아직 분리하지 않았다. 생산자 8의 최대 승인 31번은 146.031ms 중 진입 전 38.389ms가 직전 출력과 38.303ms 겹쳤고, 본문 107.642ms의 CPU는 3.973ms였다. 지연은 operation·보호·쓰기·sync 여러 구간에 분산됐다.
- 두 번째 전체의 생산자별 최대 승인에서 관측 함수 자체의 측정 구간 합은 0.044/0.032/0.047ms였다. 전체 처리 중 이 합의 최대는 4.028ms다. 이는 함수 내부에 표시한 구간만 합한 값이며 sampler·VFS 간접 호출·스케줄링 변화까지 포함한 전체 계측 영향의 상한이 아니다. 각 실행의 p99 차이를 개선 효과로 주장하지 않는다.

| 실행 | 생산자 1 / 4 / 8 p99 (ms) | 실제 결과 |
|---|---|---|
| 원본 부하 | 6.543 / 13.667 / 14.697 | 1 통과, 1.006초 |
| 첫 관측 작은 대조 | 6.229 / 14.389 / 14.952 | 1 통과, 1.061초 |
| 첫 관측 전체 동시 | 63.747 / 60.914 / 81.965 | 553 통과·2 건너뜀, 82.273초 |
| 경계 보완 작은 대조 | 6.637 / 12.710 / 14.973 | 1 통과, 1.291초 |
| 경계 보완 전체 동시 | 108.788 / 113.781 / 146.038 | 553 통과·2 건너뜀, 79.152초 |
| 임시 계측 제거·관련 회귀 | 9.181 / 21.735 / 14.800 | 62 통과, 3.717초 |

- **복원:** 이번 착수 사본과 비교해 제품/시험을 복원하고 임시 helper를 제거했다. 문서 갱신 전 비무시 파일 402개 hash와 `git status --short`가 모두 일치했다. 원본 250ms·승인32×3·생산자1/4/8×16×32KiB·실제 출력 겹침·내구성/권한/backup·receipt·자식/FD 방어를 유지했다. 임시 코드 제거 뒤 관련 62개를 재빌드·실행했다. 원본 전체·release·Python·모바일은 추가 실행하지 않았다.
- **다음 조사:** 재현된 보호 검사 내부의 파일 정체성 검사·메타데이터 읽기·백업 제외 확인을 나누고 WAITING 표본과 연결할 수 있는 작은 대조부터 확인한다. 구간 이름만으로 파일 시스템·Foundation·스케줄러 중 하나를 원인으로 단정하거나 보호 검사를 생략하지 않는다. 250ms 초과의 해결 판정은 실제 초과 근거와 같은 경계의 관측이 필요하다. 무가설 전체 반복·기준 완화는 하지 않는다.
- 자료는 `/private/tmp/ploc-p99-syscall-20261126.vcn7cpz7`이며, 소실 방지를 위해 소스 사본·분석기·JSON·로그 40개를 Git 제외된 `.build/diagnostics/p99-20261126`에 복사하고 SHA-256 manifest를 남겼다. `bounded-full.summary.json`, `bounded-full.json`, `probe.c`, `analyze.py`, `restoration.json`, `final-related.log`부터 읽는다. 임시 Swift 사본은 당시 관측 근거이며 이후 checkout에 덮어쓰지 않는다. 재실행은 현재 소스로 새 계측을 만들고 wrapper/helper의 scratch 경로를 갱신한다.

```sh
/private/tmp/ploc-p99-syscall-20261126.vcn7cpz7/swift-check test --filter \
  'RuntimeFileProtectionTests|RuntimeOutputTests|RuntimeOutputLoadTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeBootstrapTests|InProcessRuntimeTests'
```

위 명령은 복원한 원본 회귀용이다. 계측 전체 당시에는 `PLOC_P99_RESULT=<새 JSON 경로>`와 `test --skip-build`를 사용했으며, 현재 원본 소스에는 수집기가 없다. 실제 모델/개인 자료·Android 실기·서비스/OS 설정·비용·Git 게시는 실행하지 않았다.

## 2026-11-15 승인·직전 출력의 커널 호출과 스레드 상태

- 소유한 합성 프로세스에 Xcode 16.1의 System Trace를 붙여 같은 PID·스레드에서 시스템 호출 구간과 스케줄러 상태 구간을 교차했다. 파이프 `read` 124.320ms 중 `Blocked` 124.308ms, 임시 파일 `fcntl(F_FULLFSYNC)` 24.340ms 중 `Blocked` 24.203ms였다. 같은 스레드의 CPU 경쟁 대조 94.760ms는 `Running` 39.906ms, `Preempted` 54.759ms, `Interrupted` 0.095ms였다. 시스템 호출 구간 자체는 실행·차단·재스케줄 대기를 모두 포함하므로 스레드 상태로 나눴다. [Apple의 System Trace 설명](https://developer.apple.com/videos/play/wwdc2026/268/?time=759)
- 시험의 준비 단계에서 실제 `swiftpm-testing-helper` PID에 추적을 붙인 뒤 전체 시작을 해제했다. 승인 요청·진입·종료·반환과 출력 진입·종료를 생산자 수/일련번호/PID/스레드/시각으로 연결했다. 원본 96승인·208출력·250ms 조건과 SQLite 설정을 유지했다. 합성 대조에서 수집한 파이프 및 파일 동작 외에 실제 앱이나 개인 저널을 실행하지 않았다.
- System Trace 전체 구성의 승인 p99는 생산자 1/4/8에서 12.479/10.064/8.599ms였다. 시작 1개와 승인/출력 표식 800개를 모두 검증했다. 생산자 1의 최대 승인에서 actor 진입 전 7.949ms 중 직전 출력과 7.931ms가 겹쳤다. 해당 출력의 `fcntl(F_BARRIERFSYNC)` 5.821ms 중 `Blocked` 5.712ms, `Runnable` 0.021ms였다. 승인 본문 4.510ms에서는 `Running` 2.612ms, `Blocked` 1.855ms, `Runnable` 0.041ms였다. 상태 합계에서 빠진 시간은 두 본문 모두 0이었다.
- 전체 구성의 시험 결과는 555개·27 issues·110.386초였다. System Call Trace / Thread State Trace / Points of Interest만 쓰는 구성도 축소에서 801개 표식을 연결했고, 전체는 555개·21 issues·108.117초였고 승인 p99는 10.615/7.802/6.918ms였다. 간소화한 전체에서도 801개 표식을 연결했다. 최대 승인에서 `guarded_pwrite_np` 3.105ms 중 `Blocked` 3.056ms, `Runnable` 0.019ms였다. 두 전체 추적에서 250ms 초과가 발생하지 않았다. 추적 중 다수의 별도 시험 오류를 관측하여, 추적 조건과 기본 실행의 환경 차이를 기록했다. 계측 수치와 과거 250.149292/365.448/320.435ms 표본을 직접 연결할 근거는 없다.
- 임시 계측 제거 뒤 관련 Swift 62 통과(3.713초), 기본 전체 동시 553 통과·실제 CLI 2 건너뜀·실패 0(82.656초). 생산자 1/4/8 p99는 65.714/59.171/96.155ms였다. 영구 제품 수정의 근거는 얻지 못했다.
- 자료는 `/private/tmp/ploc-p99-kernel-20261115.4QKA5P`의 `control-analysis.log`, `small/`, `full/`, `lean-second/`, `lean-full/`, `link.py`에 있다. trace와 XML 내보내기는 합성 시스템 호출을 포함한다. 제품·시험 코드와 기존 미커밋을 보존했다.

## 2026-11-14 승인 지연 재현 — 같은 요청의 actor 대기와 저장

원본 기본 동시 부하에서 생산자 8개의 승인 2건이 250ms를 넘었다. 새 초과의 지연 구간은 확인했고, 과거 250.149292ms 표본과 동일한 원인인지와 제품에서 수정할 단일 원인은 미확정이다. 계측은 합성 저널에만 연결했고 승인 32건×3, 1/4/8 생산자×16회×32KiB, 기존 우선순위·실제 겹침·250ms 조건, 저장 정책을 사용했다.

| 생산자 8 승인 번호(0부터) | 왕복 | actor 진입 전 | 직전 출력 본문과 겹친 시간 | 승인 본문(스레드 CPU) | 등록 / claim `COMMIT` | 본문 종료 뒤 반환 |
|---|---:|---:|---:|---:|---:|---:|
| 30 | 365.448ms | 126.184ms | 126.100ms | 239.247ms (5.281ms) | 11.278 / 74.828ms | 0.013ms |
| 31 | 320.435ms | 124.024ms | 123.864ms | 196.373ms (6.735ms) | 24.851 / 5.302ms | 0.030ms |

- 같은 writer의 요청 직전·진입·본문 끝·호출자 반환과 출력 본문을 단일 monotonic 시계로 연결했다. 진입 전 구간은 runtime의 원자적 큐 삽입 시각을 계측한 값이 아니다. 기존 왕복 시계와 표식 경계 바깥 차이는 위 두 건에서 각각 0.004ms와 0.008ms다. 두 건 모두 진입 대기의 99% 이상이 직전 출력 한 건과 겹쳤다.
- 승인 30의 claim에서 `COMMIT` 직전 보호 검사 87.251ms, 용량 확인 44.114ms, `COMMIT` 74.828ms가 길었다. 승인 31은 등록의 용량 확인 138.853ms가 가장 길었으며 그 구간의 스레드 CPU는 0.274ms였다. 경과와 CPU 차이로 커널 I/O·lock·CPU 배정 대기를 각각 분리할 수 없다. 긴 보호/용량 단계는 관측 이름이며 특정 syscall로 확정하지 않는다.
- 체크포인트 대조에서 기본 1,000페이지를 확인하고 `COMMIT` 직전·직후에 본 DB의 mtime과 크기를 비교했다. 1페이지 양성 대조에서는 출력 208건과 승인 트랜잭션 192건, 총 400건에서 본 DB 변경을 관측했다. 초과가 있던 기본 전체에서는 본 DB 변경 3건이 모두 출력이었다. 두 초과 승인의 `COMMIT` 4회에는 변경이 없었다. 승인 30과 겹친 출력 30에도 변경이 없었고, 승인 31과 겹친 출력 31에는 있었다. 따라서 출력 체크포인트는 승인 31의 대기 후보이며 두 초과의 공통 설명으로 볼 근거가 없다. [SQLite의 자동 체크포인트 문서](https://www.sqlite.org/c3ref/wal_autocheckpoint.html)
- 스레드 표본을 추가한 기본 전체에서는 초과가 재현되지 않았다. 생산자 4 승인 12의 13.131ms 보호 구간에서 실행 가능 상태 표본 2개 사이 1.918ms 동안 CPU 증가는 0이었다. 그 승인과 겹친 출력의 DB operation 20.340ms 중 실행 가능 표본 3개가 걸친 6.878ms 동안 CPU 증가는 0.126ms였다. 이는 해당 구간의 CPU 배정 대기 기여를 뒷받침한다. 365/320ms 두 건에서는 스레드 상태 표본을 얻지 않았다. [Apple XNU 스레드 상태](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/thread.c)
- 별도 합성 프로세스의 CPU 경쟁 16개를 켠 축소 실행의 최대는 34.347ms(전·후 무부하 최대 15.019/14.611ms)였다. 동시 전체에 CPU 경쟁을 추가한 실행의 최대는 185.295ms였으나, 18초 준비 제한으로 관측 파일 3개 모두가 보조 부하와 겹쳤다는 조건을 확인하지 못했다. 이 실행은 제어된 전체 비교에서 제외한다. 축소 대조에서는 지연 증가와 250ms 미만을 관측했다. 경과-CPU 차이를 전부 스케줄러 대기로 환산하지 않는다.

| 실행 | 생산자 1 / 4 / 8 p99 (ms) | 전체 동시 판정 |
|---|---|---|
| 요청·저장 구간 계측 | 72.968 / 48.410 / 85.454 | 553 통과, 실제 CLI 2 건너뜀, 82.605초 |
| 본 DB 변경 관측 추가 | 47.663 / 202.254 / **365.448** | 552 통과, 실제 CLI 2 건너뜀, 승인 부하 시험 1개 실패, 83.836초 |
| 스레드 상태 추가 | 72.237 / 59.725 / 59.785 | 553 통과, 실제 CLI 2 건너뜀, 80.055초 |
| 임시 계측 제거 후 원본 | 123.101 / 52.909 / 145.669 | 553 통과, 실제 CLI 2 건너뜀, 75.881초 |

원본 로그와 복원 스크립트는 `/private/tmp/ploc-p99-followup-20261114.x27aDb`에 있다. 초과 실행의 JSON 한 줄에 Swift Testing 진행 출력 한 줄이 끼어들어, 원본을 보존하고 확인한 그 한 줄만 제거했다. 세 생산자에서 승인 96건, 출력 208건과 두 `COMMIT` 전후 순서 및 출력된 최대값이 복원 후 모두 일치했다. 후속 스레드 관측은 세 JSON을 개별 파일로 저장했다. 계측이 경과와 스레드 배치에 영향을 줄 수 있으므로 서로 다른 실행 간 수치 차이를 개선 효과로 해석하지 않는다. 제품·시험 파일은 착수본과 byte 동일하며 정보가 부족한 상태에서 최적화를 적용하지 않았다. 무계측 관련 Swift 62개도 3.494초에 통과했다.

## 2026-11-14 파일 보호 ctime — 초기 백업 제외 쓰기와 검사 경합

- 초기화에서 Foundation으로 백업 제외를 설정한 뒤, 값이 이미 `true`이면 시험이 ctime 기준값을 잡았다. macOS 15.6.1의 SQLite 없는 합성 대조에서 `setResourceValues`가 반환된 뒤 실제 ctime 전이를 디렉터리 749건, 파일 753건 관측했다(16 작업×96 경로, 20ms 관측창). 전이를 표본으로 출력한 경우 inode, mtime, 권한, 백업 제외 xattr 바이트는 같았다. 공개 `isExcludedFromBackupKey`는 제외 상태를 제공한다. 반환 뒤 ctime 전이는 합성 관측에서 확인했다. [Apple Foundation](https://developer.apple.com/documentation/foundation/urlresourcekey/isexcludedfrombackupkey)
- 합성 저널 192개 단계 대조는 통과했다. 같은 출력·승인 동작을 서로 독립인 저널 576개에서 12개 작업으로 동시 실행하자 원본 ctime 검사에서 2건이 실패했다. 보호 쓰기까지 계측한 별도 576개 대조에서 3건이 실패했다. 모두 디렉터리의 ctime만 바뀌었고 DB는 그대로였다. 실패한 세 사례에서 제품의 보호 쓰기는 초기화의 디렉터리 제외 설정 한 번이었다. 기준값 이후 출력·승인 구간의 chmod 및 제외 설정 호출은 0회였다. 과거 실패 로그에는 경로와 쓰기 시각이 없어 당시 사례를 개별 판정할 수 없다.
- **수정은 시험 fixture에 한정했다.** 이미 제외된 상태에서의 불필요한 쓰기를 검사하므로, 저널을 열기 전 동기 `setxattr`로 제외 표식을 준비한다. macOS 15.6.1에서 Foundation이 기록한 61바이트 binary plist와 동일함을 확인했다. 기준값을 잡기 전에 공개 API로 디렉터리와 DB의 제외를 검사한다. 기존 ctime/mtime/inode, 출력과 승인 영수증 검사와 별도 권한·백업 제외 복구 시험을 유지했다.
- 같은 보호 쓰기 계측/576개 동시 대조에서 변경 후 ctime 실패 0, 초기화와 검사 중 제품 보호 쓰기 호출 0이었다. 같은 권한을 다시 쓰는 대조에서는 디렉터리와 DB 모두 ctime 변경이 검출됐다. 최종 제품 파일은 착수 사본과 byte 동일하며 임시 계측·주입은 제거했다.
- 임시 변경 제거 뒤 관련 Swift 62 통과(3.090초), 전체 기본 동시 553 통과·실제 CLI 2 건너뜀·실패 0(70.261초). 두 파일 보호 시험 모두 통과했다. 승인 p99는 85.926/66.993/83.756ms였다. 제품 diff가 없어 release 및 Python은 재실행하지 않았다.
- 로그는 `/private/tmp/ploc-ctime-20261114.bPqMe7`의 `true-only-unsandboxed.log`, `concurrent-576.log`, `audited-red.log`, `audited-green.log`, `negative-redundant-chmod.log`, `final-related.log`, `final-full.log`에 있다.

## 2026-11-14 PTY 동시 시험과 FD·파일 보호 후속

- `Package.resolved`의 SwiftTerm 1.20.0·swift-argument-parser 1.8.2 revision을 로컬 캐시와 확인했다. Xcode 16.1/Swift 6.0.2에서 임시 scratch와 고정 버전 wrapper를 구성했다. 샌드박스 밖 실행은 로컬 합성 fixture로 한정했고 live opt-in을 해제했다. 착수 시 408개(기존 파일과 디렉터리 링크 6개)를 보호 목록으로 기록했다.
- **PTY 대량 출력의 준비 판정.** 샌드박스 안의 원본 시험은 Python 시작 경고가 `FLOOD_READY` 앞에 들어와 GO를 쓰기 전에 실패했다. 샌드박스 밖에서도 stderr에 합성 시작 문구 한 줄을 추가해 같은 실패를 재현했다. 준비 판정을 공유 PTY 스트림 안의 완전한 표식 검색으로 바꾸고 진단 문구를 fixture에 남겼다.
- **동시 부하의 전송 대기.** 준비 수정 뒤 전체 동시에서 출력 1,833,984바이트, 입력 자식 최소 1,049,594바이트에서 각각 기존 6초 단계 대기가 끝났다. 64 KiB 진행 표식을 넣은 대조에서도 출력 1,912,832바이트, 입력 18표식(최소 1,179,648바이트)까지 갔다. 이어지는 표식 사이 최대는 출력 0.385초, 입력 0.468초였고 입력은 제한 약 0.08초 전에도 진행했다. 전송 진행에만 6초 무진전 대기를 적용했다. 자식 실행 제한 15초, 출력 4 MiB+종료 표식/메인 큐 양보/단일 exit, 입력 2 MiB SHA-256/123×37/단일 exit를 유지했다. 동일 바이트열의 반복 패턴 생성과 출력 마지막 16바이트 보관에서 불필요한 fixture 복사를 줄였다.
- **FD 수.** 같은 프로세스의 별도 작업이 합성 파일 FD 8개를 열자 원본 전역 검사는 3→11로 실패했다. 전용 SwiftPM 자식에서 검사하자 부모에 FD 8개를 열어도 통과했고, 그 자식에 FD 1개를 남긴 대조에서는 3→4를 검출했다. 최종 시험은 stdio/PTY의 실패한 spawn과 정상 수거 직후 각각 기준 FD 수를 확인하고 수거한 자식의 소유 FD 0개를 함께 검사한다. 이전 실행의 실제 추가 FD 소유자는 확인할 수 없었다.
- **파일 보호.** 동시 출력 부하와 함께 별도 합성 DB 32개를 생성해 초기·출력·승인 등록·claim 단계마다 디렉터리와 DB의 ctime, xattr 크기, 백업 제외 상태를 검사했다. 원래 실패는 재현되지 않았다. DB에 동일 `0600`을 다시 쓰는 대조에서는 `runtime.sqlite`의 ctime 나노초 변경을 검출했다. 최종 시험에는 초기 백업 제외 확인과 경로별 ctime 진단을 남겼다.

| 실행 | 결과 |
|---|---|
| 준비 판정 수정과 진단을 넣은 첫 전체 동시 | 553 통과, 실제 CLI 2 건너뜀, 실패 0, 80.963초 |
| 기존 전송 단계 대기를 둔 전체 동시 | 551 통과, 실제 CLI 2 건너뜀, PTY 2 실패, 78.631초 |
| 전송 시각 계측 전체 동시 | 550 통과, 실제 CLI 2 건너뜀, PTY 2 실패 및 큰 snapshot XPC `connectionLost` 1 실패, 71.230초 |
| 무진전 대기 적용 후 관련 Swift | 33 통과, 실패 0, 2.583초 |
| GO 보류 후 임시 주입 제거 | 두 PTY 시험에서 0바이트 무진전 검출, 6.278초. 복원 뒤 큰 snapshot XPC 포함 34 통과, 2.898초 |
| 무진전 대기 적용 후 전체 동시 | **553 통과, 실제 CLI 2 건너뜀, 실패 0, 70.689초**, p99 60.1895 / 36.155708 / 44.796708ms |
| Python 전체 | 118 통과, 실제 연동 2 건너뜀, 실패 0, 2.292초 |

- 최종 전체에서 부분 입력은 14.242초, 대량 출력은 14.666초에 통과했다. 15초 상한에 가까운 표본이므로 같은 환경에서도 더 심한 부하에 대한 보장은 없다. 큰 snapshot XPC 오류와 이전 ctime 실패, 승인 p99 250.149292ms 초과의 원인은 미확정이다.
- Swift 시험 빌드와 `swift-check test [--filter …]`의 실제 로그는 `/private/tmp/ploc-concurrency-20261114.UVPGCK`에 있다. `full-first.log`, `final-full.log`, `full-pty-progress.log`, `progress-full.log`를 구분한다. 계측과 고장 주입은 제거했다. 이번 소스 수정은 시험 3개 파일이며 release 번들·Android 실기·실제 모델/서비스는 실행 범위 밖이었다.

## 2026-11-05 승인 지연 추적과 전체 동시 대조

첫 승인부터 기록하는 데 성공했다. 변경 전 보호 목록 402개와 Git 상태가 11월 4일 종료 기록과 일치했다. 시험에서만 writer 객체별 식별값을 표시하고, 같은 승인 작업의 네 지점에 프로세스 한정 task hash를 추가했다. 실행 준비 알림 뒤 전체 테스트를 해제하는 기존 절차, 250ms 기준, 생산자 1/4/8개, 우선순위, 저장 내구성 설정을 유지했다.

| 실행 | 표식 / 승인 연결 | 큐 경유 / 즉시 실행 | 생산자 1 / 4 / 8 승인 p99 (ms) | 시험 결과 |
|---|---|---|---|---|
| 작은 대조, Actor + Task + 앱 표식 | 800/800 · 96/96 | 79 / 17 | 9.40 / 16.65 / 15.99 | 2 통과 |
| 작은 대조, Actor + 앱 표식 | 800/800 · 96/96 | 79 / 17 | 10.56 / 17.45 / 10.16 | 2 통과 |
| 전체 동시, Actor + 앱 표식 | 800/800 · 96/96 | 26 / 70 | 35.38 / 6.80 / 13.04 | 547 통과 · 2 건너뜀 · 6 실패 (13 issues), 79.713초 |
| 같은 원본의 무계측 전체 동시 | 계측 제거 | — | 107.22 / 100.19 / 53.87 | 550 통과 · 2 건너뜀 · 3 실패 (6 issues), 74.739초 |

- **추적 검증.** 임시 Instruments 패키지는 attach한 PID의 Swift Actor 및 앱 PointsOfInterest를 요청한다. 같은 표식을 내는 두 합성 프로세스 중 대상 170행, 다른 PID 0행을 확인했다. 작은 대조의 원시 signpost는 28,425행에서 2,562행으로 줄었다. writer의 객체 주소·lifetime과 실제 스레드를 대조하고, 해당 writer의 enqueue/dequeue에서 런타임 task ID를 식별했다. 큐를 거치지 않은 건은 동일 스레드의 state 2와 tryLock/switch 스택을 요구했다. 별도로 Task 기록을 포함한 대조에서 승인 네 지점 384개 모두 해당 job_run의 ID와 일치했다. task hash는 한 실행 안의 일관성 확인에만 썼다. writer·task·thread 교체 및 gate·표식·dequeue 누락을 주입한 여섯 대조를 모두 거절했다.
- **전체 부하.** 원시 8,649행에 첫 gate, writer 3개, 메모리와 동일한 시각·스레드의 표식 800개가 남았다. 생산자 1의 최장 35.383ms는 진입 0.014ms, 본문 35.343ms, 본문 스레드 CPU 3.692ms였다. 생산자 4/8의 최장 건에서 enqueue→dequeue는 3.260/4.972ms였다. 이 수치로 과거 250.149292ms의 원인을 확정할 수 없다. 다음 초과 표본이 생기면 같은 승인 번호의 진입·본문·반환과 연결한다.
- **별도 실패.** 원시 계측에서 실패한 여섯 함수는 전부 11월 4일 실패 목록에 있었다. 원본을 복원한 뒤 관련 64개(3.390초)와 이 여섯 함수만 묶은 실행(9.792초)은 각각 통과했다. 무계측 전체에서는 병렬 XPC 화면, PTY 부분 쓰기, 프로세스 FD 수 검사가 실패했다. 11월 4일 실패 20개를 별도로 분류한 결과와 launcher 대조는 `/private/tmp/ploc-nov04-failures.IjGLZs/report.md`에 있다. 부모가 READY 쓰기 끝을 보유하면 launcher가 실패로 종료해도 읽는 쪽이 EOF를 받지 못하는 경우를 재현했다. 과거 실패의 FD 소유자는 확인되지 않았다.
- **XPC 시험 수정 후 최종 상태.** [파일 복원 시점](m7-a3-client-validation.md#2026-11-05-병렬-xpc-시험의-파일-복원-시점)을 수정한 최종 무계측 전체 동시는 555개 중 549 통과, 실제 CLI 2개 건너뜀, 4개 실패(4 issues), 69.702초다. 대상 XPC 시험은 33.016초에 통과했고 p99는 50.779/36.034/54.953ms였다. 실패한 PTY 대량 출력·부분 쓰기, 전역 FD 개수, 파일 보호 ctime 시험은 동일 빌드에서 각각 단독으로 실행해 네 개 모두 통과했다. Python 전체는 120개 중 118 통과, 2개 건너뜀이다. 현재 미해결은 동시 부하에서 이 네 검사가 실패한 원인과 과거 승인 지연 초과다.
- **자료.** `/private/tmp/ploc-p99-writer-20261105/`에 `check.py`, `negative-controls.json`, 실행별 `writer-check.json`, `suite-summary.json`, 로그를 보존했다. 패키지 소스와 독립 PID 대조는 `/private/tmp/ploc-p99-actor-instrument-20261105/`에 있다. 저장된 실행은 예를 들어 `python3 /private/tmp/ploc-p99-writer-20261105/check.py raw-full`로 다시 판정할 수 있다. 코드에서는 임시 p99 계측을 제거했다. 개인 자료 전송과 모델 호출은 없었다.

## 2026-11-04 남은 p99 — window 수집의 작은 성공과 전체 앞부분 유실

**Windowed 수집은 작은 대조의 첫 승인까지 보존했지만 전체 기본 동시에서는 앞부분이 잘렸다. 과거250.149292ms는 여전히 미해결이며 제품/시험 영구변경0이다.** 착수 시 직전 `ready-20261103/final-{hashes.json,status.txt}`402개/status를 직접 대조하고 현재 파일을 `/tmp/ploc-p99-loss-20261104/original/`에 새로 보호했다. 검증된 `Trait.prepare` 전체 실행 경계는 유지했고 준비 없는 실행·load만 지연·custom entrypoint 재시도는 하지 않았다.

### 근거와 한 변수 대조

- 설치 `xctrace record`는 `--window`를 지원하지만 buffer-size나 signpost-name 필터 옵션은 노출하지 않았다. [Apple WWDC18](https://developer.apple.com/videos/play/wwdc2018/405/)은 window 방식이 수집 중 signpost 전달 부담을 줄이는 원리를 설명한다. [Apple 도구 엔지니어 설명](https://developer.apple.com/forums/thread/745016)은 요청한 시간보다 작은 시스템 버퍼가 먼저 덮어써질 수 있어 window 길이가 완전성을 보장하지 않는다고 명시한다. 이 문서의 과거 Sonoma14.2.1 버그를 현재15.6.1의 원인으로 동일시하지 않는다.
- 직전 `boundary-small`과 같은 load+경량 digest2시험, Swift Actors/Swift Tasks/Points of Interest, helper PID attach,30초 수집 제한을 유지하고 **`--window 30s`만 추가**했다. 시험 전용 probe/trait를 사용했고 제품·Package·OS/계정 설정은 바꾸지 않았다. 기본 actor·우선순위·동시성·원본 fixture/body는 유지했다.
- 작은 대조의 준비와 표식 보존을 확인한 뒤 같은 설정으로 **기본 동시555개를1회** 관측했다. 전체 실행에서도 부하 종료 시 수집을 중단했다. 기록 이름 `window-small`/`window-full`은 서로 다른 실행이며 작은 성공을 전체 성공으로 확대하지 않는다.

| 실행 | 시험 결과 | 메모리/trace 대상 표식 | 완전 승인 / 같은 task 연결 | enqueue/dequeue 승인 | 유실 경고 | gate 표식 |
| --- | --- | --- | --- | --- | --- | --- |
| window-small | 2 PASS·1.151초·exit0 | 800/800 | 96/96 | 79 | 0 | 1 |
| window-full | 555개·533 PASS/실제CLI2 SKIP·20시험36 issues·100.957초·exit1 | 800/662 | 64/64 | 58 | 0 | 0 |

- 두 실행 모두 trace metadata start≤알림≤전체 해제≤첫 testStarted이며 준비/해제 직전 시작0개다. 해제→첫 시작은12.571/22.571ms다. XML ID 중복0, 내보낸 signpost의 PID는 각 해당 helper1개뿐이다. trace 저장은 모두exit0이다.
- 작은 실행은800개 모두 runtime `job_run`에 연결됐다. enqueue가 없는17승인도 같은 thread·state2·`tryLock`/switch 스택으로 확인했다. 열린job1개는 수집 종료 경계와 구분하며 모든 task lifetime 완전성을 주장하지 않는다. p99는13.590/13.474/16.689ms다.
- 전체는 **6.469107초 trace/요청30초 window인데 첫 raw signpost가XML 시간축4.002845초**다. 보존된 표식의 monotonic 시각으로 맞추면 전체 해제보다 약3.708초 뒤다. metadata wall 시작과 XML 시간축의 원점을 같다고 가정하지 않는다. 대상의 첫 보존 표식은XML 시간축4.196655초의 생산자1/output5/entered다. 빠진138개는 메모리 시각상 모두 이보다 앞선 연속 prefix이며 생산자1 승인32건의128표식+output0~4의10표식이다. gate도 없다. 완전성 검사 `boundary.py`는 의도대로exit1이었다. 경고0·trace metadata 시작·시험PASS만으로 보존을 보장할 수 없음을 확인했다.
- 이 앞부분 절단은 Apple이 설명한 window 버퍼 한계와 부합하지만 실제 내부 버퍼의 크기/덮어쓰기 원인을 직접 계측한 것은 아니다. window를30초보다 늘리면 해결된다고 하지 않는다. 원시 행 수는 작은28,466/전체283,601이며 두 실행의 수집 시간·시험 집합도 다르다.

### 남은 표본으로 확인한 범위와 별도 실패

- 전체 p99는19.124583/11.044625/19.584833ms, queued3/26/32·progressing32/32/32·peak32/128/256KiB다. 원본1/4/8×32KiB×16·32승인/userInitiated·전체byte·250ms 검사를 유지했다. 생산자1의 runtime 구간은 누락돼 메모리 수치만으로 복원하지 않는다.
- 보존된 생산자4 최대(승인10)는 진입5.129ms/본문5.890ms/반환0.025ms, enqueue→dequeue5.098750ms다. 생산자8 최대(승인3)는 진입16.124ms/본문3.435ms/반환0.022ms, enqueue→dequeue16.048250ms다. 본문 thread CPU는각3.215/2.611ms다. 표식과 원래 측정 경계가 달라 합은 정확히 같지 않으며, 원자적 삽입 전 enqueue부터의 시간을 순수 큐 체류/CPU 대기 전체로 단정하지 않는다. 과거250ms 사건의 원인 근거가 아니다.
- clock→메모리 기록 최대는작은0.040792/전체11.058042ms다. append/unlock 이후는 빠지므로 전체 계측 오버헤드 상한이 아니다. 전체 수집에는 열린job8개와 생산자1 유실이 있어 전 구간 task 완전성을 주장하지 않는다.
- 전체36 issues는 별도20시험이다. manifest3, spike drain7, InProcess 취소/dispatch4, CodexSession4, terminal/화면완료5, RemoteAdmission1, ClaudePTY1, CodexAdapter2, 큰snapshot1, quota완료3, 병렬projection4, terminal fast-exit1이다. 정확한 시험ID별 개수는 `window-full/coverage-audit.json`·`issues.json`·`testing.jsonl`에 보존했다. 관측 중 발생한 실패를 수집기 때문이라고 확정하거나 p99와 같은 원인으로 합치지 않았고, 다른 제품 수정을 추가하지 않았다.

### 복원·최종 검증·다음 조사 범위

- 이번 보호 사본으로 load시험을 복원하고 probe/trait2파일을 제거해 **402개 해시/status 동일**을 확인했다. pinned wrapper로 아래 관련64개를 재빌드해 **64 PASS·3.422초·exit0**, p999.856792/15.949666/10.500125ms다. 제품/시험/Package 영구변경0이고 이번 수정은문서4개뿐이다. 앱/service/parent fixture의 Testing 의존성0도 다시 확인했다.
- 기록된 두 runner의 PID/부모/프로세스그룹과 pinned 합성 실행파일에 해당하는 잔존 프로세스는0이다. 다른 앱의 인자·환경을 수집하지 않았다. release/Python/모바일/UI는 변경 대상이 없어 추가 실행하지 않았다. 최종 관련PASS로 전체20시험 실패나 과거p99를 해결 처리하지 않는다.
- **다음 후보:** 설치 SDK의 Base `os-signpost` 스키마는 subsystem/category/target-pid/dynamic-tracing-enabled-subsystems만 필터 속성으로 문서화한다. 사용자 schema의 `name`은 모델링된 테이블의 행 매칭이며 수집량 감소를 보장하는 원시 필터로 취급하지 않는다. Swift Actors의 기본 binding은 Actor와Task를 함께 요청한다. 따라서 원시 Actor category+자체POI만 요청하는 시험용 instrument가 후보이나 아직 빌드/수집 검증하지 않았다.
- **연결 선행조건:** window 기록의 `actor_lifetime` 타입명은 `<private>`다. 기존 `OutputLoadWriter` 이름 매칭으로 actor-only 연결을 시도한 오프라인 점검은작은0/96·전체0/64로 실패했다. 기존 `job_run` 기반96/64 연결 결과와 구분한다. 다음 작은 대조 전에 시험 전용 명시적 writer 식별 표식과 thread/task/actor 연결 검증부터 설계한다. 개인정보 설정을 바꾸거나 task 연결을 생략해 완전성을 주장하지 않는다. 이 후보 검증 전 같은 전체/window 반복·기준완화·사용자 정의 executor·host격리는 하지 않는다.
- 같은checkout/단일agent·pinned/live OFF·승인된 sandbox 밖 합성 검증, 단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·backup/권한·동기removexattr·소유자식/FD·timeout·기존미커밋을 보존했다. 실제CLI/auth/모델·개인자료/DB·USB/G6·OS/계정·서비스/비용·배포·commit/push/PR·비밀값 보류를 유지한다.

```sh
python3 /tmp/ploc-p99-loss-20261104/observe.py window-small --lean --window 30s \
  --filter 'RuntimeOutputLoadTests|digestUsesLengthFramingAndUTF8OrderingWithoutLocalProvenance'
python3 /tmp/ploc-p99-loss-20261104/observe.py window-full --lean --window 30s
/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter \
  'RuntimeOutputTests|RuntimeOutputLoadTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeBootstrapTests|InProcessRuntimeTests|RuntimeFileProtectionTests|storedBundleCopyAndReloadVerifyTheOriginalBytesWithoutSourceAccess|parallelWorktreeStaleFingerprintAndSymlinkStorageAreRejected'
```

위 두 관측 명령은 이번 실행 이력이며 현재 계측은 제거돼 그대로 재실행할 수 없다. 자료는 `/tmp/ploc-p99-loss-20261104/`: `research.json`, `observe.py`, `boundary.py`, `analyze-runtime.py`, 실행별 `execution.json`/`boundary-summary.json`/`coverage-audit.json`/`capture-runtime-{summary,linked,events}.json`/`capture-signposts.xml`/trace/log, `restoration.json`, `final-related.log`, `final-dependencies.json`, `remaining-owned-processes.json`. `actor-only-audit.json`은 실패한 오프라인 연결 후보이며 실제 Actor-only 수집 결과가 아니다. 새 보호기준은 `final-{hashes.json,status.txt}`다. 다음 작업도 현재 파일로 새 보호 사본을 만들고 과거 임시판을 덮어쓰지 않는다.

## 2026-11-04 남은 p99 — 전체 시험 전 준비 경계 검증과 시작 표식 유실

**실제 helper에서 전체 시험 실행 전 trace 준비를 기다리는 경계는 검증했다. 대상 표식 완전성은 미충족이므로 이번 기본 동시555개 실행은0회이며, 과거250.149292ms는 미해결이다.** 착수402개/status가 인계 기준과 일치했고 현재 파일을 `/tmp/ploc-p99-ready-20261103/original/`에 보호했다. 제품/시험 영구변경0, 임시계측 제거 후 관련64 PASS·4.302초·exit0이다.

### 공식 실행 경계와 음성 대조

- SwiftPM6.0.2의 [helper](https://github.com/swiftlang/swift-package-manager/blob/swift-6.0.2-RELEASE/Sources/swiftpm-testing-helper/Entrypoint.swift)는 번들을 dlopen한 뒤 main을 호출한다. 설치 CLI에 `--experimental-test-entry-point-path`가 있어 현재 생성 runner 사본으로 대조했지만, Darwin의 [BuildPlan+Test](https://github.com/swiftlang/swift-package-manager/blob/swift-6.0.2-RELEASE/Sources/Build/BuildPlan/BuildPlan%2BTest.swift)는 그 custom entrypoint를 선택하지 않았다. 실제 description도 기존 generated runner였고 준비 파일이 없었다. 첫3 PASS·1.741초를 준비 성공으로 세지 않는다. 실험적 옵션은 이후 실행에서 제거했다.
- [Trait.prepare](https://developer.apple.com/documentation/testing/trait/prepare(for:))의 공개 계약은 모든 시험 발견 후, 어떤 시험도 실행되기 전에 호출된다는 것이다. [Trait.swift](https://github.com/swiftlang/swift-testing/blob/swift-6.0.2-RELEASE/Sources/Testing/Traits/Trait.swift), Runner.Plan/Runner와 ABI EntryPoint의 `await Runner(configuration:) → await runner.run()`을 설치 SDK interface와 대조했다. 이 경계에 시험 전용 `P99TraceReadyTrait`를 넣었다. runtime/제품에는 Testing import·callback·executor 변경이 없다.
- trait는 load suite의 **계획 준비 단계**에서 전체 Runner의 진입을 막았다. fixture/body에 지연을 넣지 않았다. 실제 helper PID와 pinned swift-test 부모 관계를 확인한 뒤 attach하고, `--notify-tracing-started` 수신 후에만 PID가 맞는 go 파일로 전체 실행을 해제했다. 준비 제한30초는 관측 실패 종료용이며 기존 시험 timeout과250ms 기준은 그대로다. 준비 실패 시 helper가 exit78로 종료하도록 해 다른 시험이 먼저 실행되지 않게 했다.
- `trait-no-signal`: 원본 load와 서로 다른 suite의 Git 대표2시험을 선택하고 준비 신호를 보내지 않았다. 실제 준비 대기30.008488초, JSON runStarted/testStarted0개·wrapper exit1이었다. 별도 XCTest0개 메시지와 혼동하지 않는다.

### 작은 양성 대조와 수집 완전성 실패

첫 `small`은 Swift Concurrency+Points of Interest다. 이후 `small-lean`과 `boundary-small`은 템플릿 없이 Swift Actors/Swift Tasks/Points of Interest만 지정해 CPU time-sample/time-profile 수집을 제거했다. 1초 `/usr/bin/true` 구성 점검은 시험 결과가 아니다. Swift Actors만 지정해도 내부 의존성으로 Task category가 함께 수집됨을 TOC로 확인했다.

| 실행 | 선택/결과 | 해제→첫 testStarted(ms) | 메모리/trace 표식 | 완전 승인 | 유실 경고/메시지 합 |
| --- | --- | --- | --- | --- | --- |
| small | load+Git대표2·3 PASS·3.171초 | 49.366 | 800/796 | 95/96 | 28/49 |
| small-lean | 같은3·3 PASS·3.016초 | 99.602 | 800/797 | 95/96 | 28/48 |
| boundary-small | load+별도경량1·2 PASS·1.600초 | 30.136 | 800/796 | 95/96 | 28/48 |

- 세 실행 모두 **trace metadata start ≤ 준비 알림 ≤ 해제 ≤ 첫 testStarted**, 준비/해제 직전 시작 이벤트0개, gate signpost1개·trace 저장exit0이다. 첫 시험보다 trace start가 각각742.012/766.471/678.544ms 빨랐다. 이로써 늦은 attach 문제의 준비 경계는 확인됐으나 메시지 유실 문제까지 해결된 것은 아니다.
- 누락 표식은 모두 생산자1의 초기 출력0/1 또는 승인0의 before/entered다. 마지막 경량 대조도 output0 entered/body-end·output1 body-end·approval0 entered가 없다. XML ID 중복은0이며 메모리800개와 trace의 `(생산자, 종류, 번호, 단계)`를 대조했다. 단순 분석기 참조 충돌로 분류하지 않는다.
- 완전한 승인95건은 각78개 runtime enqueue/dequeue 쌍을 연결했다. 나머지17개를 부재만으로 fast path라 확정하지 않았다. 기존 단독79쌍/17 fast path와 별개다. 열린 job269/259/255개는 수집 경계와 유실이 섞여 있으며 전체 task lifetime 완전성을 주장하지 않는다. 대상 표식의 task 연결도795/793/792개로 불완전하다.
- p99는 각각11.471/14.154/36.023ms,11.475/12.373/11.699ms,9.176/12.189/14.314ms다. 작은 대조의 수단 점검이며 원래 기본 동시 부하 재현이나 과거250.149ms 해결이 아니다. 원본1/4/8생산자×32KiB×16·32승인/userInitiated·queued/progressing/전체byte·peak/250ms 검사를 유지했다.
- clock→메모리 기록 최대는5.315167/6.289916/0.845666ms다. signpost·thread CPU/ID·lock·스케줄링을 포함하고 append/unlock 이후는 빠지므로 전체 오버헤드 상한이 아니다. CPU 표본 제거가 유실을 해결하지 못했으며 계측 영향량도 확정하지 않는다. 이전 Thread State Trace 저장 실패·state4/빈 표본·11.657ms 공백과 enqueue가 원자적 삽입 전이라는 한계는 보존한다.

### 환경 복구·최종 검증·다음 경계

- 11월4일00시경 `/tmp`의 pinned wrapper·의존성 checkout 일부·workspace-state가 없어진 것을 확인했다. 원인은 조사하지 않았다. 이번 세션에서 직접 읽은 wrapper의 동일 내용으로 같은 경로에 복구했다. public dependency의 bare 조회는 계정 `safe.bareRepository=explicit`에 막혀, 합성 cache/repositories 경로만 `--git-dir`로 명시하는 임시 build용 Git shim을 사용했다. OS/계정 Git 설정을 바꾸지 않았다.
- `--only-use-versions-from-resolved-file`로 checkout을 복구했다. 직접 확인한 SwiftTerm1.20.0 revision `5d14406844143538cd8f8851d2d8a67c1fe443e5`, argument-parser1.8.2 revision `6a52f3251125d74daf04fcbd5e6f08a75d074382`는 기존 Package.resolved와 같다. Package.swift/Package.resolved 변경0이다. 이후 시험은 원래 pinned wrapper를 사용했고 shim은 빌드 복구에만 한정했다.
- 이번 보호 사본으로 load 시험1개를 복원하고 임시 probe/trait2개를 제거했다. 문서 수정 전 **402개 해시/status 동일**을 다시 확인했다. 아래 관련64개를 새로 빌드해 **64 PASS·4.302초·exit0**, p9910.305959/11.166375/9.631334ms였다. 앱/service/parent fixture의 Testing 의존성 없음도 계측/복원 뒤 확인했다. 제품/의존성/build 설정 영구변경이 없어 release/Python/모바일/UI는 새로 실행하지 않았다.
- **남은 작업:** 검증된 `Trait.prepare` 경계를 유지하면서 시작 시점 runtime/대상 표식 유실을 줄이거나 정확히 식별할 수 있는 수집 방법을 작은 근거 있는 대조로 확인한다. 필터/버퍼/준비 상태를 확인하기 전에 전체555개·같은 수집을 반복하지 않는다. trace 저장 성공/시험PASS/메모리800개를 trace 완전성으로 대체하지 않는다. 새 근거 없이 제품 최적화·사용자 정의 executor·host격리·기준완화·load만 지연하지 않는다. 지원된 수집 필터를 먼저 조사하는 것은 제안이며 아직 검증된 해법이 아니다.
- 승인된 same checkout/단일agent·pinned/live OFF·sandbox 밖 합성 검증과 모든 기존 내구성/보호/소유자식/FD 경계를 유지했다. 실제CLI/auth/모델·개인자료/DB·USB/G6·OS/계정·외부서비스/비용·배포·commit/push/PR·비밀값 보류를 유지한다.

```sh
/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter \
  'RuntimeOutputTests|RuntimeOutputLoadTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeBootstrapTests|InProcessRuntimeTests|RuntimeFileProtectionTests|storedBundleCopyAndReloadVerifyTheOriginalBytesWithoutSourceAccess|parallelWorktreeStaleFingerprintAndSymlinkStorageAreRejected'
```

자료는 `/tmp/ploc-p99-ready-20261103/`에 있다. `observe.py`, `P99TraceReadyTrait.swift`, `P99EnqueueProbe.swift`, `RuntimeOutputLoadTests.instrumented.swift`, `boundary.py`, `analyze-runtime.py`, 실행별 `execution.json`/`boundary-summary.json`/`capture-runtime-summary.json`/trace/log·원문 XML을 우선한다. `prepare.py`/`TraceRunner.swift`는 실패한 custom entrypoint를 포함하는 초기 시도이므로 그대로 재실행하지 않는다. 임시판을 현재 파일에 덮어쓰지 말고 현재 소스로 새 보호 사본부터 만든다. 새 보호기준은 `final-{hashes.json,status.txt}`다.

## 2026-11-02 남은 p99 — 기본 actor runtime 표식과 수집 준비 경계

**기본 actor의 runtime enqueue/dequeue를 단독 관측에서 식별했다. 과거250.149292ms와 기본 동시 부하의 진입 공백 원인은 여전히 미해결이며, 제품/시험 영구 변경은0이다.** 착수 시 `/tmp/ploc-p99-enqueue-20261102-handoff-{hashes.json,status.txt}`402개와 Git 상태가 직접 일치했다. 현재 파일로 새 보호 사본을 만든 뒤 시험 파일1개와 시험 전용 기록기만 임시 계측했다. 제품의 Testing import·사용자 정의 executor·전용 host를 추가하지 않았다.

### SDK·공식 소스에서 확인한 관측 경계

- 설치 compiler는 Apple Swift6.0.2, SDK의 concurrency export에는 global/main enqueue hook이 있으나 default actor enqueue hook은 확인되지 않았다. [Swift6.0.2 Actor.cpp](https://github.com/swiftlang/swift/blob/swift-6.0.2-RELEASE/stdlib/public/Concurrency/Actor.cpp)의 `DefaultActorImpl::enqueue`는 `actor_enqueue`를 **큐 원자적 갱신 전에** 기록한다. `drainOne`은 작업을 꺼낸 뒤 `actor_dequeue`를 기록한다. 두 표식 차이는 runtime enqueue 함수 진입→dequeue 관측 구간이며, 원자적 삽입이 끝난 뒤의 순수 큐 체류 시간은 아니다.
- 같은 소스의 `swift_task_switchImpl`에는 `tryAssumeThreadForSwitch → runOnAssumedThread` 경로가 있다. actor가 현재 스레드를 인수하면 enqueue 없이 계속 실행할 수 있다. 따라서 모든 `await`에 runtime enqueue가 있다고 가정하거나 `before-await`를 그 표식으로 바꾸지 않는다.
- [TracingSignpost.h](https://github.com/swiftlang/swift/blob/swift-6.0.2-RELEASE/stdlib/public/Concurrency/TracingSignpost.h)의 actor/task ID와 `job_run`을 사용했다. [Apple의 Swift Concurrency Instruments 설명](https://developer.apple.com/videos/play/wwdc2022/110350/)과 로컬 템플릿·schema를 대조했다. 실제 trace의 runtime은 `/usr/lib/swift/libswift_Concurrency.dylib`, UUID `33017264-73FF-36D0-B876-2B45899474E2`, 호스트 macOS15.6.1/Instruments16.0이다. compiler 버전만으로 호스트 runtime이 해당 공개 tag와 byte 동일하다고 주장하지 않는다. 아래 실제 표식/스택이 관측 근거다.

### 성공한 작은 관측 — 단독 실행에서의 직접 연결

SwiftPM의 실제 시험 프로세스는 `.xctest` 이름이 아니라 **`swiftpm-testing-helper`**다. pinned wrapper로 시작한 단독 load 시험에서 fixture 생성 전에 수집 시작 알림(`--notify-tracing-started`)을 기다렸다. 이 준비 대기는 기존 측정/생산자 시작 전의 임시 관측용이며, 기본 동시 부하를 재현한 실행이 아니다. 준비 제한30초는 관측 실패를 중단하는 경계로만 사용했고 기존 시험 timeout/250ms 기준을 변경하지 않았다. 실제 알림 뒤 원본 load를 실행했으며 별도 sampler timer/커널 thread 조회는 넣지 않았다.

- Swift Concurrency + Points of Interest, 대상 helper PID만 attach. trace의 process 목록은 helper와 kernel2개다. 표식800개(승인96건 포함), runtime 표식6,932개를 내보냈다. 수집 메시지 유실 경고는 없었다. 전체 프로세스 수명의 완전 수집을 의미하지 않으며 capture 경계에 열린 job1개가 있다.
- `job_run` 구간의 같은 스레드에 포함된 시험 표식800개를 모두 task ID에 연결했다. 승인96건의 before/entered task ID가 모두 같고, **79건은 같은 actor/task의 enqueue/dequeue 쌍**을 얻었다.
- **나머지17건**은 enqueue 부재만으로 fast path라 판정하지 않았다. 각 건의 before→entered 사이, 진입 스레드에서 해당 actor의 state2 표식과 `DefaultActorImpl::tryLock → swift_task_switchImpl` 스택이 각각1개 확인됐다. 이것이 큐를 거치지 않는 진입의 양성 근거다.
- 생산자4 승인9(0부터)의 원래 왕복29.093625ms에서 runtime enqueue→dequeue23.812291ms, dequeue→시험 entered 표식0.628084ms를 연결했다. enqueue/dequeue/entered는 같은 thread ID였지만, **중간 전체 시간 동안 그 스레드에 승인 task가 배정돼 있었다는 뜻은 아니다.** 다른 actor 작업, runtime 처리, scheduling 및 표식 비용을 분리하지 않았고 scheduler 대기로 환산하지 않는다.
- 단독 원래 p99는8.507833/29.093625/9.502875ms, queued15/32/32·progressing15/32/32·peak32/128/256KiB다. 전체byte·원본250ms 검사는PASS. 시험1개3.607초·exit0, trace저장exit0이다. 측정 표식 창은1.104초이며 준비 대기를 시험 전체 소요시간과 혼동하지 않는다.

### 기본 동시 실행과 수집 실패를 구분

| 실행 | 실제 시험 결과 | 수집의 판정 |
| --- | --- | --- |
| 대표 점검 | 3 PASS·1.106초 | 시험 전용 표식 빌드/동작 확인 |
| `full` | 555개·551 PASS/실제CLI2 SKIP·2시험2 issues·70.393초 | `.xctest` 이름을 찾은 PID 탐지 실패. runtime trace 없음 |
| `traced` | 555개·532 PASS/2 SKIP·21시험29 issues·183.546초 | helper attach + Thread State Trace 복합 수집. 정상 저장 실패/exit1, export는 `Document Missing Template Error`. runtime/thread 상태 근거로 사용 불가 |
| `scoped` | 위 단독1 PASS·3.607초 | 준비 알림 뒤 원본 load, runtime 표식 연결 성공 |
| `default` | 555개·550 PASS/2 SKIP·3시험6 issues·73.470초 | 사전 대기 없는 기본 동시, Thread State Trace 제거·load 완료 후 즉시 stop. trace저장exit0이나 **대상 승인 표식0개** |
| 최종 계측 제거 회귀 | 64 PASS·3.381초·exit0 | 현재 원본 재빌드, p998.679584/10.906000/9.135250ms |

- `default`의 load testEnded는16:30:50.479629 KST, trace 메타데이터 start는16:30:50.595 KST다. trace의 runtime행16,340개와 다른 task 표식이 있어도 대상 표식800개/OutputLoadWriter lifetime이 없으므로 승인 진입을 연결할 수 없다. attach 명령 출력은 **수집 준비 완료가 아니었다.** 유실 경고48개에 적힌 메시지 수의 합은90이며, 유실 없는 표본으로 취급하지 않는다. `job_run`의 열린496개도 capture 종료/유실과 구분되지 않아 완전성을 주장하지 않는다.
- `default` p99는56.860208/51.219500/73.065542ms, queued2/24/32·progressing32/32/32다. 이 PASS로250.149ms를 해결로 닫지 않는다. `full` p99는43.606583/71.318875/65.740208ms, `traced`는26.228459/59.042083/46.271917ms였다. 실패한 복합 수집의 본문 비겹침 공백8.643791ms에는 사용할 수 있는 runtime/thread trace가 없어 원인 미확정이다.
- `full`의 별도 실패는 terminal flood/부분stdin2개다. `default`는 대형 snapshot 준비 제한, 전역FD, 병렬 projection3개/6 issues다. `traced`의21개/29 issues에는 기존 종류 외에도 취소·child 종료·상태 대기 실패가 있어 도구 교란 가능성을 보존한다. 상세 event ID/issue는 각 `*-issues.json`에 저장했으며 자식 결과와 부모 전파를 중복 시험 수로 세지 않았다. 이번 p99 원인과 합치거나 최종64 PASS로 전체 실패를 해결했다고 하지 않는다.

### 계측 영향·복원·남은 작업

- 시험 표식은 clock/thread CPU/ID, signpost, NSLock/배열 기록을 포함한다. 첫 clock→기록 시각 최대는 `scoped`0.199041ms, `default`16.216708ms다. append/unlock 및 호출 이후 비용은 제외돼 전체 오버헤드 상한이 아니다. 수집 활성화 시 runtime 자체의 signpost·스택 수집·actor 큐 계수 순회와 별도 Instruments 프로세스 부하도 더해진다. 무계측 대비 순수 영향량을 추정하지 않는다.
- 준비 없이 실행한 trace들이 늦거나 실패해 단독 준비 경계로 수단을 검증했다. 단독의17개 fast path/79개 큐 경로를 과거 기본 동시 사건에 소급 적용하지 않는다. 기존 state4/빈 표본·11.657ms 무표본 공백 자료는 그대로 보존했다.
- 마지막 임시 계측을 제거한 뒤 **402개 해시/status가 착수와 동일**, 관련64개를 새로 빌드해PASS했다. 중간 복원 회귀64 PASS·3.417초와 최종3.381초를 구분한다. app/service/parent fixture의 `otool -L`에 Testing 의존성이 없는 것도 확인했다. 영구 변경은 이 문서와 맥락3개뿐이다. release/Python/모바일/수동UI는 제품 변경이 없어 추가 실행하지 않았다.
- **다음 미구현 경계:** 실제 helper의 **전체 시험 시작 전** 수집 준비를 확인해 기본 동시 작업의 상대적 시작을 임의로 바꾸지 않는 launcher/trace 시작 방법이 필요하다. 그 경계를 먼저 검증하고, 대상 actor/task를 한정해 표식 유실과 수집 비용을 확인한 뒤 기본 동시 공백을 관측한다. load 하나만 늦추고 이를 원래 기본 동시 재현으로 부르거나, 준비 없이 전체 시험/동일 timer를 반복하지 않는다. runtime enqueue→dequeue만으로 off-CPU 원인을 확정하지 않는다. 아직 제품 결함이 특정되지 않아 최적화·host격리·기준/timeout 완화를 추가하지 않았다.
- 원본32승인/userInitiated·1/4/8×32KiB×16·queued/progressing/전체byte·단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·backup/권한·동기removexattr·소유자식/FD 방어와 기존 미커밋을 유지했다. 단일agent/같은checkout/pinned wrapper/live OFF, 승인된 sandbox 밖 합성 검증이었다. 실제CLI/auth/모델·개인자료/DB·USB/G6·OS/계정 변경·외부서비스/비용·배포·Git게시·비밀값 보류는 유지한다.

자료 디렉터리는 `/tmp/ploc-p99-enqueue-20261102/`다. 공식 소스 `Actor.cpp`/`Tracing*.h`/`TracingSignpost.cpp`, 현재 사본 `*.original`, 시험 임시판 `RuntimeOutputLoadTests.instrumented.swift`/`P99EnqueueProbe*.swift`, 실행별 log/events/testing/trace, `scoped-{signposts.xml,runtime-events.json,runtime-linked.json,runtime-summary.json,fast-path.json}`, `default-*`, 분석기 `analyze-runtime.py`를 보관했다. `capability.trace`는 초기 wrapper만 기록한15초 종료 점검으로 시험 결과가 아니다. `instrument.py`는 첫 표식 위치 버전이므로 그대로 재실행하거나 과거 임시판으로 현재 파일을 덮어쓰지 않는다. 새 보호기준은 같은 디렉터리의 `final-{hashes.json,status.txt}`다.

최종 회귀 명령:

```sh
/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter \
  'RuntimeOutputTests|RuntimeOutputLoadTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeBootstrapTests|InProcessRuntimeTests|RuntimeFileProtectionTests|storedBundleCopyAndReloadVerifyTheOriginalBytesWithoutSourceAccess|parallelWorktreeStaleFingerprintAndSymlinkStorageAreRejected'
```

## 2026-11-02 남은 p99 — 승인 구간과 같은 스레드의 상태 연결

**과거 250.149292ms 초과는 미해결이며 이번 제품/시험 영구 변경은 0이다.** 착수 시 `state-20261102-handoff-{hashes.json,status.txt}`의402개와 Git 상태를 직접 대조했다. 이번 가설은 승인 진입/저장 지연 중 해당 작업 스레드가 실행 가능 상태이면서 CPU 시간을 적게 얻는 구간이 있다는 것이다. 직전 Git 반환 후 대기·testStarted·fixture 준비 큐를 CPU 부하 개수로 사용하지 않았다.

### 작은 관측과 실제 연결

- 현재 파일에서 새 보호 사본을 만들고 `RuntimeJournal`에는 해당 load 인스턴스에만 설정하는 단계 callback, load 시험에는 요청/await 직전/actor 진입/본문 끝/반환 시각·thread ID·thread CPU·QoS를 임시 추가했다. transaction의 보호 전/BEGIN/operation/보호 후/footprint/COMMIT 전후를 나눴다. 제품의 Testing import는 없고 수집기는 시험 전용 파일이다.
- 같은 합성 runner의 thread 목록만 `task_threads`로 읽어 `THREAD_IDENTIFIER_INFO`와 `THREAD_BASIC_INFO`를 연결했다. userInitiated Dispatch timer의 목표 주기는2ms다. 다른 앱/프로세스·개인자료·thread 이름/스택은 수집하지 않았다. Mach thread 권한과 목록 메모리는 매 표본 회수했다.
- 첫 빌드는 Darwin의 `mach_task_self_` C 전역 선언에 대한 Swift6 동시성 검사에서 중단됐다. 시험 실행 전 오류이므로 관측에서 제외했다. 시험 전용 `@preconcurrency import Darwin`으로 import 경계를 보정했다. 이후 대표3개 **PASS·1.492초·exit0**, 승인96건·3696표식/462회 수집을 확인하고 기본 동시를 한 번 실행했다. service/parent fixture/app의 Testing 의존성은 없다.

| 생산자 | 원래 p99(ms) | 최대 승인번호(0부터) | await 직전→actor 진입(ms) | 본문 wall / CPU(ms) | 본문 상태 표본 | 진입 대기 중 출력 본문 겹침 / 나머지(ms) |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 76.661750 | 31 | 0.006500 | 76.650833 / 4.577959 | state1 6개 | 0 / 0.006500 |
| 4 | 71.064458 | 29 | 26.841083 | 44.217292 / 3.685333 | state1 5개 | 25.132708 / 1.708375 |
| 8 | 35.401917 | 2 | 27.329542 | 8.066000 / 4.660333 | 없음 | 20.190917 / 7.138625 |

원래 elapsed는 기존 ContinuousClock 위치를 보존했고 분해 표식은 별도 uptime clock이다. 추가 표식 비용도 포함되므로 합을 원래 p99와 정확히 일치시키거나 이전 실행과의 차이를 개선 효과로 읽지 않는다. 승인 진입96건의 QoS는 모두25였다.

- **승인 본문의 직접 근거:** 생산자1 최대의 두 번째 COMMIT 구간은27.019292ms/CPU0.261667ms다. 같은 스레드의 state1 표본3개가21.841167ms 범위에 있었고 그 첫/끝 CPU 증가는0.080ms였다. 인접 두 표본 사이19.089292ms 동안 CPU 증가는0.018ms였다. 생산자4 최대의 operation 구간22.759500ms/CPU0.619750ms에서도 state1 표본2개를 얻었고, 그 사이5.292708ms에 CPU0.009ms 증가였다.
- [Apple XNU 상태 매핑](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/thread.c)과 [TH_RUN 정의](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/thread.h)에 따르면 state1은 실행 중뿐 아니라 run queue도 포함한다. **이번 승인 지연에 실행 가능 스레드의 CPU 배정 지연이 기여했다는 근거**다. 두 표본 사이 내내 같은 상태였다는 뜻은 아니며 wall−CPU 전체를 scheduler 대기로 배분하지 않는다. 실제 호스트 커널의 모든 세부 동작이나 과거250ms 순간을 직접 추적한 자료도 아니다.
- **다른 상태/빈 구간:** 생산자1 승인24의 operation35.177917ms/CPU0.697125ms에는 초반 state4(TH_STATE_UNINTERRUPTIBLE) 표본1개만 있다. 나머지34.693ms는 비어 있어 전체를 I/O 또는 scheduler로 환산하지 않는다. 파일 보호15.972ms 같은 긴 구간에도 표본이 없다.
- **actor 진입 공백은 미확정:** 출력 본문과 겹치지 않는 최대 공백은 생산자8 승인18의11.656917ms다. 그동안 수집기 자체의 표본이 없었고, 생산자별 최대 승인에 남은 공백에도 표본이 없다. 더 짧은 공백5.522ms/0.181ms에는 나중에 진입한 스레드의 state1 표본이 각각1개 있으나, 진입 전 그 스레드에 승인 task가 배정됐다는 근거는 없다. `before-await`는 runtime enqueue 표식이 아니고 `body-end` 뒤 actor 반환/정리가 남으므로 이 차이 전체를 빈 executor 또는 scheduler 대기로 단정하지 않는다.

### 계측 영향·검증·다음 경계

- 기본 동시의 승인96건/3696표식·1842회 수집은 약11.961초 창에 한정된다. 전체68초 실행의 모든 작업을 관측한 것이 아니다. 수집 주기 실제 중앙값3.978ms/p9519.677ms/최대79.053ms, 회당 thread 수 중앙값23/최대25였다. 2ms timer가 요청한 시각마다 실행됐다고 해석하지 않는다.
- 표식 첫 clock→CPU/thread 읽기 종료 최대3.327625ms, 기록 lock 획득 후 시각까지 최대3.330584ms다. 이는 clock·커널 조회·lock·스케줄링을 함께 포함하고 append/unlock 비용은 제외하므로 계측 전체 비용의 상한이 아니다. 수집 batch wall 중앙값0.085ms/최대28.707ms, 측정 CPU 합202.782ms다. 이 CPU 합도 배열 저장/최종 JSON dump를 포함하지 않는다. 수집기의 userInitiated QoS·커널 thread lock/조회가 대상 scheduling에 영향을 줄 수 있으며 무계측 대비 영향량은 이번 표본으로 확정하지 않는다. 목록/상태 조회·권한/메모리 회수 오류는0이다.
- **기본 동시:** 555개·551 PASS/실제CLI2 SKIP·별도2시험2 issues·68.277초·exit1. p99는 표와 같고 queued7/11/32·progressing32/32/32·peak32/128/256KiB다. 실패는 `actualPartialStdinWriteIsUnknownAndNeverReplayedAfterDrain`의 prefix byte 수와 `repeatedSpawnAndSpawnFailureDoNotLeakOSDescriptors`의 FD49>43이다. p99 원인과 합치거나 이전 ctime/terminal/병렬projection/비교대기 실패를 해결로 닫지 않는다.
- **복원/회귀:** 이번 착수 사본으로 임시2파일을 복원하고 시험 수집기1파일을 제거한 뒤402개 해시/status 동일을 확인했다. 재빌드한 기존 관련62개+Git대표2개 **64 PASS·3.384초·exit0**, p998.300792/11.124000/12.175958ms다. 파일보호2개/동기 removexattr 시험과 FD 회귀를 포함한다. service/parent fixture/app의 Testing 의존성 없음도 재확인했다. 문서 수정 전 다시402개/status 동일을 확인했다.
- **수정 판단:** 현재 관측은 실행 가능 상태의 지연 기여를 보여주지만 제거할 제품 결함이나 과거250.149ms의 원인을 특정하지 못했다. 제품/시험 영구 수정·host격리·전체PASS 반복·timeout/기준 완화는 하지 않았다. 다음은 actor enqueue/실행 전환을 식별할 관측 경계와 누락된 공백 표본 확보 방법을 먼저 검토하는 것이다. 같은 timer를 단순 반복하거나 나중에 진입한 스레드의 이전 상태를 task 상태로 대체하지 않는다. 이 단계는 미구현 후속이다.
- 원본250ms·32승인/userInitiated·생산자1/4/8×32KiB×16·queued/progressing/전체byte·단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·backup/권한·소유자식/FD 방어와 모든 기존 미커밋을 보존했다. 실행은 pinned wrapper·live OFF·승인된 sandbox 밖 합성 검증이다. 실제CLI/auth/모델·개인자료/DB·USB/G6·OS/계정·외부서비스/비용·배포·commit/push/PR·비밀값 보류를 유지했다. 영구 구현 변경이 없어 무계측 전체/release/Python/모바일/수동UI는 추가 실행하지 않았다.

```sh
/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter \
  'RuntimeOutputTests|RuntimeOutputLoadTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeBootstrapTests|InProcessRuntimeTests|RuntimeFileProtectionTests|storedBundleCopyAndReloadVerifyTheOriginalBytesWithoutSourceAccess|parallelWorktreeStaleFingerprintAndSymlinkStorageAreRejected'
```

기본 동시는 같은 wrapper의 `test --skip-build --event-stream-output-path /tmp/ploc-p99-state-20261102-full-testing.jsonl`이다. 현재 계측이 제거되어 단순 재실행으로 상태 기록이 생성되지는 않는다. 자료 접두사 `/tmp/ploc-p99-state-20261102-`: `baseline-{hashes.json,status.txt}`, 현재 사본 `*.original`/임시판 `*.instrumented`, `P99StateProbe.swift`, `build-rejected.log`, `check.log`/`full.log`, `check-{events,summary,linked}.json`/`full-{events,summary,linked}.json`, `analyze.py`, `final-related.log`. 새 보호기준은 같은 접두사의 `final-{hashes.json,status.txt}`다. 과거 임시판을 현재 파일에 덮어쓰지 않는다.

## 2026-11-02 남은 p99 — Git 정리와 호출 재개 구간 분해

**과거 250.149292ms 초과는 미해결이며 제품/시험 영구 변경은 0이다.** 착수 시 `stages2-20261102-final-{hashes.json,status.txt}`의402개와 현재 checkout을 직접 대조했다. 직전 `linked-stages.json`에서 최대 승인과 겹친 Git 종료 관측 이후 구간은 일부60~98ms였다. 이번 가설은 그 시간이 주로 결과 처리/FD 정리가 아니라 호출 task 재개 쪽에 있다는 것이다. 과거 실패의 정확한 승인번호/시각이 없다는 한계는 그대로다.

### 최소 계측과 대조

- 현재 `BoundedCommand`·`ComparisonGit`·출력 부하 시험3파일에만 임시 계측을 추가했다. 종료 관측/마지막 drain 뒤 → decode/검사 → terminationStatus → 결과 구성 → stdout/stderr close → worker 본문 마지막 defer → `.value` 재개를 나눴다. 새 기록기는 Foundation만 사용하고 시험ID callback은 시험에서 설치했다. service/parent fixture/app의 `Testing.framework` 의존성이 없음을 확인했다.
- 먼저 원래 출력 부하+직전 후보의 비교 입력/병렬 worktree 대표2개를 실행했다. **3 PASS·1.317초**이며 완료 Git34건의 종료 관측→호출 반환 최대는0.023959ms다. 기본 동시에서는 worker 본문 마지막 표식→`.value` 재개 중앙값이 bounded55.560ms/comparison41.551ms였다. 결과 처리/FD 정리와 구분됐지만 이 표식 뒤에 지역 객체 해제가 남을 수 있었다.
- 이 경계를 확인하려고 자식 처리 본문만 임시 내부 async 함수로 감싸고, 함수가 반환한 뒤 `callee-returned`를 기록했다. 생성·poll·취소·timeout·FD close·반환값·우선순위는 유지했다. 이 추가 함수 경계 자체가 실행을 교란할 수 있으므로 두 실행의 p99 차이를 개선/악화 효과로 해석하지 않는다. 계측 점검 **3 PASS·1.288초** 뒤 같은 기본 동시 부하를 한 번 대조했다. 두 전체 실행은 서로 다른 관측 경계를 검증한 것이며 무계측 전체PASS 반복은 하지 않았다.

### 함수 경계 대조에서 확인한 범위

출력 부하 종료 시 메모리 기록을 한 번 저장했다.11,405행/1,129개 span 중29개는 아직 종료 표식이 없다. 아래 통계는 그 시점까지 필요한 표식이 모두 있는 Git407/278건이며 전체68초의 모든 Git 호출 통계가 아니다.

| 경로 | 완료 표본 | 종료 관측→자식 처리 함수 반환 최대(ms) | 본문 마지막 defer→함수 반환 최대(ms) | 함수 반환→`.value` 재개 중앙값 / p95 / 최대(ms) |
| --- | --- | --- | --- | --- |
| BoundedCommand | 407 | 5.345 | 0.006 | 43.373 / 861.074 / 936.297 |
| ComparisonGit | 278 | 5.325 | 0.043 | 11.187 / 79.443 / 153.292 |

- **이 관측의 긴 후반 구간은 자식 처리 함수가 반환한 뒤에 집중됐다.** Git 결과 처리나 명시적 FD close가 그 전체 시간 동안 실행됐다고 셀 수 없다. 최종 task 완료 처리와 호출 재개 대기는 여전히 함께 포함되므로 전부 순수 scheduler 대기/CPU 포화라고 단정하지 않는다. 이 결과로 과거250ms 당시의 후보를 배제하지 않는다.
- 함수 경계 대조의 최대 승인과 `callee-returned`→`.value` 구간이 겹친 Git은 생산자별23/2/8건이다. 이 겹침은 동시 CPU 작업 개수가 아니다. 시험ID가 없는31개 span은 이 최대3승인과 교차0이다. 첫 대조에서는 시험ID 미확인 Git과의 교차가3/0/1건이므로 ID별 연결의 한계도 보존한다.
- 계측은 monotonic clock만 사용했다. 첫 시각→기록 lock 획득 후 두 번째 시각 차이는 첫 전체 최대15.177ms, 함수 경계 전체 최대7.835ms다. 후자의 `callee-returned` 표식에서는 최대0.000292ms였다. 이 차이에는 clock/lock/스케줄링이 포함되고 append/unlock 비용은 빠지므로 전체 계측 비용 상한이 아니다. 결과 처리 단계의5ms대 최대도 해당 표식의 기록 지연과 겹치므로 syscall 자체 비용으로 읽지 않는다.

| 함수 경계 대조 생산자 | 원래 p99(ms) | 최대 승인번호(0부터) | actor 진입 대기 / 승인 본문 / 반환(ms) | 진입 대기 중 출력 본문 겹침(ms) |
| --- | --- | --- | --- | --- |
| 1 | 104.422500 | 0 | 48.582 / 55.850 / 0.004 | 26.768 |
| 4 | 60.011791 | 29 | 47.032 / 12.985 / 0.011 | 46.950 |
| 8 | 48.745792 | 22 | 40.278 / 8.473 / 0.003 | 38.918 |

원래 p99와 분해 표식의 경계가 달라 합은 정확히 같지 않다. 생산자1 진입 대기 중 출력 본문과 겹치지 않은21.814ms도 관측했으나 그 전체를 scheduler로 확정하지 않는다. 이번에는 journal 내부를 추가 계측하지 않았으므로 승인 본문55.850ms를 세부 저장 단계에 배분할 근거가 없다.

### 검증·복원·남은 질문

- 첫 기본 동시: **555개·551 PASS/실제CLI2 SKIP·2시험2 issues·68.384초·exit1**, p99 **37.733/75.924/45.691ms**, queued5/10/32·progressing32/32/32. 실패는 terminal flood·부분 stdin의 자식 대기 실패이며 parent 전파를 중복 합산하지 않는다.
- 함수 경계 기본 동시: **555개·551 PASS/실제CLI2 SKIP·2시험7 issues·68.081초·exit1**, p99 **104.423/60.012/48.746ms**, queued8/25/32·progressing32/32/32. 실패는 부분 stdin1 issue·XPC 병렬 projection6 issues다. 별도 실패를 p99 원인과 합치거나 비재현된 다른 실패를 해결로 닫지 않는다.
- 두 실행 모두 원본32승인/userInitiated·생산자1/4/8×32KiB×16·250ms·전체byte·peak32/128/256KiB 검사를 유지했다. journal·단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·권한/backup·동기 removexattr 시험·소유자식/FD 방어는 수정하지 않았다. 임시3파일은 **이번 착수 사본**으로 복원하고 기록기를 제거했다. 문서 수정 전402개 해시/status 전부 일치를 확인했다.
- 재빌드 후 기존 관련62개+두 Git 경로 대표2개는 **64 PASS·3.483초·exit0**, p9918.056/11.231/10.210ms다. service/parent fixture/app의 Testing 의존성 없음도 최종 재확인했다. 영구 구현 변경이 없어 무계측 전체/release/Python/모바일/수동UI는 추가 실행하지 않았다.
- **다음 조사 경계:** 긴 Git 후반 구간을 실행 부하로 세는 가설은 이 관측에서 지지되지 않았다. 남은 p99에 대해서는 승인 자체의 actor 진입 공백/본문 지연과 그 순간의 executor/thread 상태를 직접 연결해야 한다. 이미 반환한 Git 호출 수나 testStarted만으로 부하를 정의하지 않는다. 이번 비초과 관측을 과거250.149ms 원인 해결로 사용하거나 추측 최적화·host격리·기준/timeout 완화·전체PASS 반복으로 닫지 않는다.

최종 회귀 명령은 다음과 같다. 위 기본 동시 관측은 같은 wrapper의 `test --skip-build --event-stream-output-path <각 실행의 testing.jsonl>`이다. 현재 checkout에는 계측이 제거되어 있으므로 단순 재실행으로 같은 단계 기록이 생성되지는 않는다.

```sh
/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter \
  'RuntimeOutputTests|RuntimeOutputLoadTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeBootstrapTests|InProcessRuntimeTests|RuntimeFileProtectionTests|storedBundleCopyAndReloadVerifyTheOriginalBytesWithoutSourceAccess|parallelWorktreeStaleFingerprintAndSymlinkStorageAreRejected'
```

자료 접두사 `/tmp/ploc-p99-return-20261102-`: `baseline-{hashes.json,status.txt}`, 현재 사본 `*.original`, 임시 버전 `*.unscoped`/`*.scoped`, `P99ReturnTrace.swift`, `check.log`/`scope-check.log`, `full.log`/`scope-full.log`와 각 `*-testing.jsonl`, `unscoped-{events,summary}.json`/`scoped-{events,summary}.json`, `analyze.py`/`analyze-scoped.py`, `final-related.log`. `events.json`은 마지막 계측 덤프이며 구분된 파일을 우선한다. 새 보호 기준은 같은 접두사의 `final-{hashes.json,status.txt}`다. 승인된 pinned wrapper·live opt-in OFF·같은 checkout/단일agent를 유지했고 실제CLI/auth/모델·개인자료/DB·USB/G6·OS/계정·외부서비스/비용·배포·Git 게시·비밀값 조회는 실행하지 않았다.

## 2026-11-02 남은 p99 — 실제 Git·저장 단계 연결

**250.149292ms 초과 원인은 아직 미해결이며 제품/시험 영구 변경은 없다.** 착수 `/tmp/ploc-p99-stages-20261102-handoff-{hashes.json,status.txt}` 402개/status를 직접 대조했다. 이번 질문은 승인 지연이 actor 진입 대기와 저장 본문 중 어디에 있고, 과거 출력상 후보가 그때 실제 어느 실행 단계에 있는가다. 과거 최대 승인번호/시각은 없으므로 새 관측으로 과거 사건을 소급 확정하지 않는다.

### 관측과 계측 오류의 분리

- 현재 파일 7개에 임시 계측을 추가하고 공용 메모리 기록기를 만들었다. 승인 요청/actor 본문/반환, 대상 journal의 보호→BEGIN→operation→보호→용량→COMMIT, 다른 journal transaction, Git 요청→worker→Process.run→자식 종료 관측→호출 반환, 비교 fixture 큐와 파일 쓰기를 연결했다. 시험 끝에 메모리 기록을 저장했으며 측정 중 파일 로그·추가 await/gate/sleep은 넣지 않았다.
- **첫 계측은 유효한 기본 동시 대조에서 제외한다.** 공용 기록기가 `Testing`을 import해 제품/helper에도 프레임워크 의존성이 생겼다. `otool -L`과 합성 health 직접 실행에서 `Testing.framework` 부재·exit -6을 확인했다. 첫 전체는555개/10 issues·69.345초였다. 첫 p99 77.961/40.743/39.848ms는 아래 결과와 섞지 않는다.
- 기록기의 시험ID 조회를 테스트에서 `@Sendable` callback으로 주입하도록 고쳤다. 제품의 `Testing` 참조를 제거하고 service/parent fixture/app 연결에 해당 의존성이 없는지 확인했다. 재빌드 후 load·crashedParent·serviceDiagnostic의3개 PASS·1.022초다. OS/계정/환경 경로를 바꿔 의존성을 우회하지 않았다.
- 보정 관측은 pinned wrapper, 기본 임시 경로, 기본 동시 실행을 사용했다. 11,318개 시각 기록/3,017개 작업 span과 승인96건을 연결했다. 시험 종료 시점 덤프라64개 span은 끝이 아직 관측되지 않았고,27개는 시험ID가 없었다(아래 최대3구간과는 교차0). 부모 runner의 공용 경로 계측이며 XPC 자식 내부/모든 파일 I/O를 망라하지 않는다.

### 보정 관측의 실제 결과

| 생산자 | 원래 p99(ms) | 최대 승인번호(0부터) | actor 진입 대기(ms) | 승인 본문(ms) | 반환 재개(ms) | 진입 대기 중 출력 본문과 겹침(ms) |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 67.105917 | 31 | 0.015 | 67.101 | 0.002 | 0 |
| 4 | 55.063875 | 9 | 6.191 | 48.883 | 0.004 | 6.159 |
| 8 | 30.891958 | 16 | 22.791 | 8.107 | 0.003 | 20.785 |

- 별도 계측 경계가 원래 측정식 바깥의 수µs를 포함하므로 분해 합계와 원래 p99는 정확히 같지 않다. 생산자1 최대의 대상 transaction에서 보호 전34.796ms·operation27.930ms, 생산자4에서는operation16.007ms·용량13.931ms·COMMIT16.740ms가 관측됐다. 이 구간은 계측/스케줄링 시간도 포함한다. syscall 자체 소요시간이나 CPU 실행시간으로 해석하지 않는다.
- 최대3구간과 수명이 겹친 과거 후보는105/107/116개다. 공용 fixture 준비 큐에서 구간 전체를 기다린 것은39/39/37개, 실제 준비 본문에 들어가 있던 것은각1개다. **이 PASS에서의 큐 대기를 과거250ms 후보 배제 근거로 쓰지 않는다.**
- 과거 후보의 Git 호출에서 같은 구간과 겹친 `Process.run` 단계는6/10/15건, 자식 종료 관측 전 구간은30/23/32건, 이미 종료를 관측한 뒤 결과 처리/cleanup/호출 task 재개까지의 구간은19/15/6건이었다. 서로 다른 단계에 같은 호출이 포함될 수 있어 합산하지 않는다. 자식 종료 전 구간도 polling sleep과 실제로 이미 종료된 시간을 포함할 수 있으므로 Git CPU 부하 개수가 아니다.
- 새 생산자1/4 최대 구간에는 과거 후보 밖의 quota/연결 시험 journal 작업도 겹쳤다. 과거 후보만으로 새 부하를 모두 설명할 수 없고, 비교 fixture 큐1개나 Git 호출 개수만을 원인으로 지목할 수 없다. 새 생산자8에서는 과거 후보 `shutdownInvalidatesBlockedApprovalAndNeverFlushesTail`의 control transaction2개도 겹쳤다.
- wall−monotonic 표본 차이의 전체 변동은6.989ms다. 두 clock을 연속 읽는 사이의 실행 지연도 들어가므로 동기화 오차/계측 비용 상한으로 쓰지 않는다. 최대3승인의 요청/반환 표본 차이는 최솟값 대비0.005ms 이내였고, 모든 작업 단계 교차 계산은 monotonic으로 했다. 세부 구간의 순수 제품 비용을 입증한 관측은 아니다.

보정 기본 동시 결과는 **555개·552 PASS/실제CLI2 SKIP·부분 stdin1실패/1 issue·70.787초·exit1**이다. 원래 queued5/25/32·progressing32/32/32·peak32/128/256KiB·전체byte·250ms 검사는PASS다. 실패는 `terminalInputResumesPartialWritesInOrderAndResizesPTY`이며 child의6초 대기 실패와 parent 전파를 중복 합산하지 않는다. p99 원인으로 합치거나 다른 과거 실패를 이번 비재현으로 닫지 않는다.

### 복원·검증·다음 경계

- 임시7파일을 **이번 착수 사본**으로 복원하고 새 기록기를 제거했다. 맥락 수정 전402개 해시/status가 모두 착수와 동일했다. 최종 재빌드 후 관련62 PASS·3.553초·exit0, 파일 보호2개 포함, p9912.954542/29.126333/26.109750ms다. 제품/helper의 `Testing` 의존성이 없는 것도 다시 확인했다.
- 영구 제품/시험 변경이 없어 무계측 전체PASS를 추가 수집하지 않았다. release/Python/모바일/수동UI도 재실행하지 않았다. 기본 동시 결과는 위 보정 **계측 실행**이며, 회귀PASS는 과거250.149ms 해결 근거가 아니다.
- **다음 질문:** Git의 종료 관측 뒤 결과 처리/FD cleanup/worker 반환/호출 task 재개가 아직 한 구간이다. 최신 `linked-stages.json`과 해당 호출 코드를 먼저 대조해, 이 구간이 동시 실행 부하인지 재개 대기인지 가설 하나를 검증할 작은 대조를 설계한다. 준비 큐 대기나 testStarted를 실행 부하로 세지 않는다. 스케줄링 영향이 의심돼도 단계별 wall 시간만으로 원인을 확정하지 않는다. 과거 실패 재현과의 연결 없이 최적화·host격리·전체직렬화·기준/timeout 완화·고정8journal/전체PASS 반복으로 닫지 않는다.
- 원본32승인/userInitiated·생산자1/4/8×32KiB×16·실제겹침·250ms/8MiB/전체byte, 단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·backup/권한·소유자식/FD 방어를 보존했다. QUALITY-042의 동기 `removexattr` 시험 수정도 동일하다. 단일agent/같은 checkout, 실제CLI/auth/모델·개인자료/DB·USB/G6·계정/OS·서비스/비용·배포·Git 게시·비밀값 보류를 유지한다.
- 자료 접두사는 `/tmp/ploc-p99-stages2-20261102-`다. 정상: `corrected-check.log`, `corrected-full.log`, `corrected-testing.jsonl`, `events.json`, `summary.json`, `linked-stages.json`, `final-related.log`. 첫 무효 실행: `check.log`, `full.log`, `full-testing.jsonl`, `invalid-events.json`, `invalid-summary.json`. 분석기 `analyze.py`/`link.py`, 현재 착수 사본 `*.original`, 보정 계측 `*.corrected`를 보관했다. **`instrument.py`는 처음 잘못된 Testing import 버전이므로 그대로 재실행하지 않는다.** 사본으로 현재 파일을 무조건 덮어쓰지 않는다.
- 새 보호기준은 `/tmp/ploc-p99-stages2-20261102-final-{hashes.json,status.txt}`다. 최종 차이는 이 문서와 맥락3개뿐이다. 정확한 컨텍스트 비율은 조회하지 못했으나 여러 조사/보정/검증 단계가 누적되어, 같은 checkout 새 local/xhigh 채팅에서 승인된 조사를 이어간다. 생성 뒤 원 채팅은 편집을 멈춘다.

## 2026-11-02 백업 제외 복구 시험 — 지연된 속성 해제와 동기 손상 주입

**시험의 손상 주입만 최소 수정했다. 제품 보호 코드는 착수와 byte 동일하며, p99 250.149292ms는 여전히 미해결이다.** 착수 `/tmp/ploc-backup-protection-20261102-handoff-hashes.json` 402개와 `handoff-status.txt` 일치를 직접 확인했다. 이전 로그의 실패 경로를 소급 확정하지 않고, 새 합성 관측으로 다음을 확인했다.

### 원인 근거와 범위

- 새 빌드 원본 단독2개는 PASS·0.069초였다. 경로별 API/xattr 출력 대조16개 사례와 실패 후에만 상세 조회하는 독립32개 사례도 PASS여서, 이 결과만으로 과거 실패를 닫지 않았다.
- SQLite 없는 API 대조에서 단일 키 제거·전체 캐시 제거·새 URL 모두 불일치가 관측됐다. 더 좁힌 대조는 `true → false` 설정 반환 후 **Foundation 조회 없이 `getxattr`만**5ms 동안 관측했다. 64회에서 실제 xattr 상태 전이125개를 기록했다. 따라서 URL 캐시만으로 설명할 수 없다. 공개 Backup Core API 대조에서도119개 전이를 관측했다. 이5ms는 진단 관측창이며 영구 시험/제품의 sleep·timeout이 아니다.
- 원래 손상 주입을 같은 journal에서128회 수행한 진단은 **복구1시험 실패·15 issues·0.395초**였다. 첫 반복의 DB/WAL/SHM, 이후 반복의 디렉터리까지 실패 경로를 확인했다. 제품 코드는 원본이었다.
- 시각 계측에서는 첫 반복에서 실패했다. 디렉터리 `false` 설정 반환→제품이 실제 false를 읽고 true로 설정→두 번째 보호 검사 true→commit 직후 xattr 존재→**0.298958ms 뒤 xattr 소실**을 확인했다. 최종 WAL 제외 조회가 false라1 issue·0.079초·exit1이었다. commit 직후와 실패 사이에는 새 설정 호출이 없었다. 이 재현의 직접 원인은 시험에서 발행한 속성 해제의 지연된 재변경과 제품 복구의 경합이다. OS 내부에서 수행한 프로세스/구현까지 식별한 것은 아니다.
- 디렉터리 제외가 하위 파일에 적용되므로 DB/WAL/SHM에 자체 xattr가 없어도 제외 조회는 true일 수 있다. 이 관측은 [Apple Backup Core의 상위 디렉터리 제외 설명](https://developer.apple.com/documentation/coreservices/1445043-csbackupsetitemexcluded)과 일치한다. [URL 캐시 제거 문서](https://developer.apple.com/documentation/foundation/nsurl/removecachedresourcevalue%28forkey%3A%29)는 캐시 동작의 근거이며, 지연된 실제 속성 변경의 근거는 위 로컬 관측이다.

### 최소 수정과 검증

`RuntimeFileProtectionTests.changedFileProtectionIsRecheckedAndRestoredBeforeCommit`의 false setter만 `removexattr(..., XATTR_NOFOLLOW)`로 교체했다. 자체 속성이 없는 상속 상태의 `ENOATTR`만 허용하고, 다른 오류는 즉시 실패시킨다. 원래의 실제 false 전제,0400 손상, 다음 commit의 네 경로 true/0600(디렉터리0700), retainedBytes8 검사를 모두 유지했다. 실패 메시지에 경로를 추가했다. `RuntimeJournal` 및 별도 ctime 시험은 변경하지 않았다.

| 실행 | 실제 결과 |
| --- | --- |
| 최소 수정 단독2개 | 2 PASS·0.085초·exit0 |
| 최소 수정의 독립 fixture32개 진단 + 기존 ctime 시험 | 2시험/복구32사례 PASS·0.468초·exit0 |
| 시험에서만 복구 transaction 생략한 음성 대조 | 1시험8 issues·0.056초·exit1: 제외4·권한3·retainedBytes1 모두 검출 |
| 임시 변경 제거·최종 관련 회귀 | 62 PASS·3.539초·exit0; 파일 보호2개 포함 |

최소 수정으로 **같은 journal을 빠르게128회 재사용**한 별도 진단은 손상 전제 조회에서1 issue·0.105초로 중단됐다. 이전 true 설정도 반환 뒤 재반영될 수 있어, 이 진단을 회귀 PASS로 세지 않는다. 원래 영구 시험은 독립 fixture에서 손상/복구를 한 번 검증하며, 손상이 적용되지 않았으면 여전히 즉시 실패한다. 일반적인 속성 변경의 비동기 동작까지 제품에서 해결했다고 주장하지 않는다.

관련62개의 p99는8.576417/11.529375/9.530458ms이며 원본250ms·겹침·전체byte 검사 PASS다. 이번 작업은 p99 해결이 아니며, 별도 ctime·부분stdin/전역FD/병렬projection·비교 상태 대기 실패를 닫지 않는다. 전체 동시/release/Python/모바일/수동UI는 시험 손상 주입만 바뀌어 재실행하지 않았다. 필요 시 전체 합성 검증 명령은 pinned `swift-check test`다.

### 재현 자료와 보존

- 최종 명령: `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test --filter 'RuntimeFileProtectionTests|RuntimeOutputTests|RuntimeOutputLoadTests|RuntimeApprovalTests|RuntimeApprovalJournalTests|RuntimeBootstrapTests|InProcessRuntimeTests'`. live opt-in OFF, 승인된 sandbox 밖 합성 실행이다.
- 로그 접두사 `/tmp/ploc-backup-protection-`: `baseline.log`, `observed.log`, `failure-only.log`, `api-probe.log`, `api-matrix.log`, `api-writer.log`, `raw-watch.log`, `core-watch.log`, `repeated-journal.log`, `timeline.log`, `fixed.log`, `fixed-repeated.log`, `fixed-independent.log`, `no-repair.log`, `final-related.log`. API 진단 소스는 같은 이름의 `.swift`, 제품/시험 착수·계측 사본은 `RuntimeJournal.swift.*`·`RuntimeFileProtectionTests.swift.*`다. 임시 파일을 그대로 제품 코드로 복사하지 않는다.
- 저장소의 임시 계측·반복·음성 대조 코드는 제거했다. 착수402개 중 의도한 시험1개/문서4개만 변경됐고 나머지397개 해시와 Git 상태 목록은 동일하다. 최종 기준은 `/tmp/ploc-backup-protection-20261102-final-{hashes.json,status.txt}`다. 기존 단일INSERT·WAL/FULL/fullfsync·receipt·DB identity·소유 자식/FD 방어, backup 제외/권한 검사·timeout·기준과 기존 미커밋을 보존했다. 단일 agent·같은 checkout이며 실제CLI/auth/모델·개인자료/DB·USB/G6·OS/계정 변경·외부서비스 변경/비용·배포·commit/push/PR·비밀값 접근0이다.

## 2026-11-01 남은 p99 — 실제 초과 로그의 후보 집합과 시각 관측

**250.149292ms 초과의 원인은 미해결이며 추가 제품/시험 수정은 없다.** 기존 실패 로그의 후보 집합과 한 번의 새 관측을 구분했다. 착수 `/tmp/ploc-p99-concurrency-20261101-handoff-hashes.json` 402개 및 `handoff-status.txt` 전부 일치를 확인했고, 임시 시험 계측 제거 뒤에도 402개 전부 byte 동일했다. 다른 실패를 p99 원인으로 합치지 않았다.

### 기존 250.149292ms 사건에서 확인되는 것과 없는 것

정본 로그는 `/tmp/ploc-p99-recurrence-parallel.log`다. 파일 보호 수정 **전** `/tmp/ploc-launcher-ready-parallel.log`의 276.333334ms 사건은 별도 코드 상태라 이번 후보 집계에 섞지 않았다.

| 원본 로그 행 | 확인 가능한 의미 |
| --- | --- |
| 346 | 원본 load 시험 시작 출력 |
| 890 | 생산자4의 승인 결과 출력. 코드상 이후 retained 확인·close·생산자8 fixture 준비가 이어짐 |
| 918 | 생산자8 승인32건이 모두 반환한 뒤 출력한 queued32/progressing32 |
| 941–946 | 생산자8 출력 task group까지 종료한 뒤 p99250.149292ms, 250ms 기대 실패, 시험8.481초·suite8.545초 |
| 1398 | 기본 동시555개·85.632초·10 issues. 다른 시험 실패를 포함한 전체 결과 |

- p99는 승인32개 중 최대값이다. **최대였던 승인 번호, 요청/actor 진입/반환 시각, 출력 작업과의 정확한 교집합이 없다.** 918→941행의 다른 시험들을 승인 지연의 원인으로 지정할 수 없다. 918행은 코드상 승인 측정이 끝난 뒤의 출력이다.
- 890→918행을 가로지르거나 그 사이에 시작한 test start/end **출력상의 후보**는 대상 포함123개(다른 시험122개)다. 890행에서 시작 출력만 있는 시험116개, 사이에 새로 시작7개, 양 경계를 가로지르는104개다. `Test run started`는 시험명으로 세지 않았고, 들여쓴 자식 runner 결과·skip을 중복 집계하지 않았다.
- 집계는 ComparisonEngine29·ComparisonStore14, ParallelWorkspace14·ParallelWorktree11, ComparisonInput8, 기타46, 대상load1이다. 정확한 명단/행/전체 소요시간은 `/tmp/ploc-p99-concurrency-old-candidates.json`에 있다.
- **이123개는 당시 실제 실행 중인 작업의 확정·배타 집합이 아니다.** 로그에 event timestamp/stream별 flush 정보가 없고, 시험 전체 구간에는 fixture 큐·actor·자식 대기가 포함된다. 출력 병합·버퍼링의 영향도 배제하지 못한다. 이 집합 밖 시험을 원인 후보에서 완전히 제거하거나 전체 소요시간을 승인1건의 구간으로 환산하지 않는다.

### 최소 관측과 실제 결과

질문은 **기존 후보 중 어떤 시험의 수명이 승인1건과 겹치며, 특히 비교 fixture의 준비 대기를 실행 부하와 구분할 수 있는가**다. 새 최적화나 고정8journal 부하를 추가하지 않았다.

- 설치된 Swift Testing의 `--event-stream-output-path`를 사용해 testStarted/testEnded의 시각/ID를 수집했다. 먼저 원본 load1개·1.020초PASS로 형식만 확인했다. 이 실행을 원인 재현/해결 근거로 세지 않는다.
- 임시로 `RuntimeOutputLoadTests.swift`에 승인 요청/반환·actor 승인/출력 본문 시작/종료 시각을 메모리에 보관하고 시험 끝에 출력했다. `ComparisonStoreTests.swift`의 공용 fixture에는 요청·준비 큐 본문 시작/종료·반환을 시험ID로 연결했다. 제어루프에 sleep/gate/추가 await를 넣지 않았다. 제품 계측0이다.
- 승인32/userInitiated·생산자1/4/8×32KiB×16·첫commit 이후 실제 queued/progressing·250ms·8MiB·전체byte 검사는 그대로다. pinned wrapper와 기본 fixture 임시 경로를 유지했으며 TMPDIR/환경 allowlist로 바꾸지 않았다. 과거 실행의 전체 환경 값을 보관한 근거는 없으므로 과거 환경과 완전 동일하다고 주장하지 않는다. 비밀값 재조회0이다.
- 시각 표본914개 중 승인96개 전부를 대응했다. 요청/본문 분해는 monotonic 시각, 시험 이벤트와의 교차는 `since1970` 시각을 사용했다. 함께 수집한 wall−monotonic 차이의 전체 변동은0.074ms 이내다. 이는 관측 연결의 확인값이며 계측 오버헤드 상한은 아니다. event stream 파일 쓰기·배열/시각 수집 영향은 있어 무계측 성능 비교로 쓰지 않는다.

| 생산자 | 원래 측정식 p99(ms) | 최대 승인 번호(0부터) | actor 진입 대기(ms) | 승인 본문(ms) | 반환 재개(ms) |
| --- | --- | --- | --- | --- | --- |
| 1 | 89.112292 | 17 | 48.987 | 40.116 | 0.011 |
| 4 | 56.262042 | 26 | 42.292 | 13.959 | 0.013 |
| 8 | 46.384917 | 0 | 11.925 | 34.456 | 0.005 |

- 별도 시각의 분해 합계에는 원래 측정 경계 바깥의 수µs도 포함되므로 원래 p99와 정확히 일치하는 값으로 제시하지 않는다. 생산자1 최대의 진입 대기48.987ms 중 출력 actor 본문과48.471ms가 겹쳤다. 기다리는 동안 actor가 아무 일도 하지 않았다고 해석하지 않는다. 본문 내부 SQL/속성조회/OS scheduling은 이번 관측으로 나누지 않았다.
- 생산자8 최대는 새 run 시작 후5.908170~5.954556초다. 이 구간에 시험 수명113개가 겹쳤으며, 기존 출력상 후보와 교집합112개(대상 포함)다. 그중37개는 공용 fixture 준비 큐 대기였고 실행 중인 준비 본문은1개(`preflightSelectionEvidenceCannotReplaceAMissingActualReport`)였다. 이1개가 원인이라는 뜻은 아니다.
- 교집합112개에서 관측된 fixture 큐 대기37개를 뺀75개(대상 포함)는 `/tmp/ploc-p99-concurrency-followup-candidates.json`에 보관했다. 여전히 actor/자식/주 실행 스레드에서 기다릴 수 있어75개를 실제 CPU/I/O 작업 개수로 해석하지 않는다. **이번 PASS의 큐 상태를 과거250ms 사건에 소급해37개를 배제하지 않는다.**
- 계측 기본 동시는 **555개·551 PASS/실제CLI2 SKIP·2시험2 issues·79.291초·exit1**이다. 대상p99·queued8/21/32·progressing32/32/32·peak32/128/256KiB·전체byte는PASS다. 다른 실패는 파일 보호 ctime 기대1건과 전역FD48>45 기대1건이다.

### 복원·검증과 분리한 새 실패

- 계측2파일을 착수 사본과 byte 동일하게 복원하고402개 전체 해시 일치를 확인했다. 원본 단일INSERT·내구성/receipt/DB identity·소유 자식/FD 방어, 모든 기존 미커밋을 보존했다. 추가 제품 수정/시험 기준 완화/host격리/전체직렬화0이다.
- 재빌드 뒤 관련62개는 **61 PASS·파일 보호 복구1실패(3 issues)·3.225초·exit1**이다. p99는7.377542/11.296583/9.936250ms이며 대상 검사는PASS다. `changedFileProtectionIsRecheckedAndRestoredBeforeCommit`의60행 백업 제외 속성 기대가 실패했다.
- 이 새 실패만 기존2개로 한 번 분리 실행했다. **1 PASS·동일 복구시험1실패(4 issues)·0.055초·exit1**이다. 따라서 이번 복구 실패를 전체 동시 부하만의 문제 또는 일시적 현상으로 닫지 않는다. 출력에는 실패한 각 경로가 없어 디렉터리/DB/WAL/SHM 중 어느 경로인지 확정하지 않았다. 같은 suite의 ctime 실패와도 동일 원인이라고 단정하지 않는다.
- 파일 보호 실패의 원인은 이번 p99 범위에서 조사·수정하지 않았다. 앞선 보호 수정은 보존하되, 과거PASS를 현재 회귀PASS로 제시하지 않는다. 기존 부분stdin/FD/병렬projection·비교 상태 대기도 별도 미해결이다.
- 제품/시험 영구 변경이 없고 원본 복원을 해시·재빌드로 확인했으므로, 계측 제거 뒤 전체 동시PASS를 추가 수집하지 않았다. 이번 전체 결과는 위 **계측 실행**뿐이다. release/Python/모바일/수동UI도 재실행하지 않았다.

### 자료·다음 경계

- 로그: `/tmp/ploc-p99-concurrency-{stream-check,build,full,final-related,protection-check}.log`, `full-events.jsonl`, `summary.json`. 임시 생성/분석 스크립트는 같은 접두사의 `instrument.py`, `analyze.py`, 시험 사본은 `RuntimeOutputLoadTests.swift.{original,instrumented}`·`ComparisonStoreTests.swift.{original,instrumented}`다. 생성기는 현재 착수해시와 기존 사본 부재를 검사하므로 재실행 시 덮어쓰지 말고 새 접두사/현재 보호기준으로 준비해야 한다.
- 전체 관측 명령: pinned `swift-check test --skip-build --event-stream-output-path /tmp/ploc-p99-concurrency-full-events.jsonl`. 관련 검증은 앞선62개 filter, 별도 검증은 `swift-check test --skip-build --filter RuntimeFileProtectionTests`다. live opt-in OFF, 승인된 sandbox 밖 합성 실행이며 실행한 runner는 종료/회수됐다.
- **판단:** 과거 실패 로그만으로 정확한 실패 구간을 복원할 수 없고 새 관측은 초과를 재현하지 못했다. 제품 수정의 인과 근거가 아직 없다. 다음 p99 관측은 위 후보의 실제 Git/출력/저장 실행 단계까지 연결해야 하며, testStarted만으로 부하를 구성하거나37개를 제거한 축소PASS로 닫지 않는다. 이미 관측한 기본 전체/고정8journal의 무가설 반복은 하지 않는다. 별도 재현된 파일 보호 복구 실패는 독립 작업으로 다룬다.

## 2026-11-01 남은 p99 — 생산자 단계 정렬 대조

**단계 정렬 대조는 성립했지만, 과거 무계측 250.149292ms 초과의 원인과 해법은 여전히 미해결이다. 제품/시험 영구 변경은 없다.** 착수 기준 `/tmp/ploc-p99-scheduler-20261101-handoff-hashes.json` 402개와 같은 접두사의 `handoff-status.txt`가 현재 checkout과 전부 일치함을 직접 확인했다. 이전 파일 보호 최소 수정과 다른 미커밋을 보존했다.

### 가설·설계·성립 조건

- 가설은 **같은 프로세스의 추가 journal 작업이 프로세스 밖에서 받는 공통 부하보다 승인 지연을 더 키우는가**다. 전체 suite를 반복해 PASS를 수집하지 않고, 동일 빌드의 소유 합성 runner A/B 두 개만 동시에 실행했다. 실제 CLI/모델/다른 앱/개인 DB는 사용하지 않았다.
- 양쪽 모두 원본 load 시험을 임시 별도 시험으로 복제했다. userInitiated 승인32회, 생산자1/4/8×32KiB×16, 첫 commit 뒤 다음 chunk queued부터 측정, queued/progressing 겹침, p99<250ms, queue≤8MiB, 전체 retained byte 검사를 그대로 유지했다. 제품의 INSERT/transaction/내구성/receipt/DB identity/소유자식·FD 코드는 수정하지 않았다.
- 각 생산자 단계에서 writer 초기화가 양쪽 모두 끝난 뒤, 외부 coordinator가 상속된 소켓 FD로 준비 완료를 받아 함께 시작시켰다. 이 준비 대기는 측정 전이며, 승인/생산자 루프에는 새로운 대기·sleep·throttle을 넣지 않았다. gate의 30초는 진단 준비 실패를 종료하기 위한 값이며 제품/원본 시험 timeout 변경이 아니다.
- 1회차는 A에만, 2회차는 B에만 정상 우선순위의 독립 journal8개×32KiB×32번(단계당8MiB)의 고정 추가 출력을 배치했다. 각 journal의 정확한1MiB retained도 검사했다. 출력 완료 뒤에도 무한히 부하를 유지하지 않았다. 양쪽은 같은 공통 시스템 부하를 받으면서 부하의 프로세스 배치만 서로 바꿨다.
- 요청 시작/반환과 actor 본문 시작/종료의 monotonic timestamp를 메모리에 수집했다. 원본 경과 시간 계산은 유지했고, 본문 timestamp/배열 기록에 따른 관측 영향은 존재한다. journal 내부 계측·thread sampling은 하지 않았다. 진단 runner의 환경은 최소 allowlist와 `TMPDIR=/private/tmp`로 고정했으므로, 원본 기본 동시 runner의 기본 임시 경로/전체 환경까지 동일한 재현은 아니다.

### 실제 결과

| 회차 | 생산자 | 추가 부하와 같은 프로세스의 p99(ms) | 다른 프로세스의 p99(ms) |
| --- | --- | --- | --- |
| 1, A에 부하 | 1 | 13.338208 | 12.221000 |
| 1, A에 부하 | 4 | 29.870167 | 34.886500 |
| 1, A에 부하 | 8 | 13.276958 | 14.799250 |
| 2, B에 부하 | 1 | 10.884167 | 11.321625 |
| 2, B에 부하 | 4 | 10.955667 | 11.024250 |
| 2, B에 부하 | 8 | 16.595250 | 17.871875 |

- A는1 PASS·2.796초·exit0, B는1 PASS·2.837초·exit0이다. 두 시험 각각 내부에서2회×3생산자 단계를 실행했다. 기존 전체 suite의 통과 건수에 합산하지 않는다.
- 6개 단계의 실제 시작 시차는0.003666~0.031958ms, 양쪽 승인 측정 범위의 겹침은185.964208~367.540291ms였다. 양쪽 출력 actor 본문 구간의 합집합끼리 겹친 시간도26.606126~300.960458ms로 모두 양수다. 그중 추가 부하의 출력 본문까지 겹친 시간은26.606126~44.836458ms다. 서로 다른 생산자 단계를 비교했던 이전 문제를 이번 고정 부하에서는 보완했다.
- 각32개 승인 중 상대 runner 출력과 겹친 요청은15~32개, 추가 부하 출력과 겹친 요청은17~20개다. 추가 부하가 모든 승인 동안 계속된 것은 아니다. 원본 queued/progressing 겹침·queue peak32/128/256KiB·전체 byte 검사도 모두 통과했다.
- **해석:** 이 고정 부하에서는 같은 프로세스인 쪽이 일관되게 느리지 않았다. 프로세스 격리가 해법이라는 근거를 얻지 못했다. 반대로 이 작은 부하가 전체555개 동시 실행의 작업 종류/경합을 재현한 것은 아니므로 프로세스 내부 경쟁을 일반적으로 배제할 수도 없다. 무부하 대조·CPU/스택/시스템 부하 계측이 없어 두 쪽의 지연을 모두 OS 스케줄링 또는 filesystem 탓으로 확정하지 않는다. 기존250.149292ms 한 건의 내부 단계도 소급 설명하지 않는다.

### 준비 실패·복원·자료

runner 직접 실행 준비 중 Mach-O bundle을 executable처럼 실행한 시도(exit126), helper에 bundle 디렉터리를 넘긴 시도(exit133)는 부하 대조가 아니다. 올바른 실행은 `swiftpm-testing-helper --test-bundle-path …xctest/Contents/MacOS/PlocDesktopPackageTests --testing-library swift-testing --filter P99PhaseAlignedDiagnosticTests`다. 최초 sandbox 안 실행은 백업 제외 속성의 XPC 접근 실패/`storageBlocked`로 첫 gate 전에 종료됐다. 이 준비 실패는 별도 보관했고, 이미 승인된 sandbox 밖 합성 실행으로 위 대조를 수행했다. OS/계정 설정을 바꾸지 않았다.

- 생성/실행/분석 사본: `/tmp/ploc-p99-aligned-{generate,run,analyze}.py`, `/tmp/ploc-p99-aligned-diagnostic.swift`. 원본 load 시험을 덮어쓰지 않고 임시 시험 파일1개만 추가했다가 사본과 byte 일치를 확인해 제거했다. 재현하려면 먼저 현재 미커밋을 보존하고 생성 스크립트의 대상 파일 부재 확인, pinned wrapper의 `test list` 빌드, 실행 스크립트 순서가 필요하다. 생성 스크립트는 기존 진단 파일을 덮어쓰지 않는다.
- 실제 로그: `/tmp/ploc-p99-aligned-{A,B}.log`, `ploc-p99-aligned-coordinator.{log,json}`, `ploc-p99-aligned-summary.json`. 준비 실패는 `ploc-p99-aligned-sandbox-preparation-*`, 빌드는 `ploc-p99-aligned-build.log`다. coordinator는 시작한 두 자식만 수거했고 실제 실행의 두 exit0/잔존0을 기록했다.
- 임시 시험 제거 직후 보호402개가 모두 착수와 byte 동일함을 확인했다. 제품 수정·기준 완화·host 격리·새 라이브러리/DB schema/build 설정 변경0이다. 비교 상태 대기·FD·부분 stdin·병렬 projection의 이전 실패를 이번 비재현으로 닫지 않는다.
- 다음 조사에서는 이 고정8journal 부하를 무작정 키우거나 같은 전체 PASS를 반복하지 않는다. 먼저 실제 초과가 있었던 기본 동시 실행의 동시 시험 집합/구간을 좁힐 관측 설계가 필요하다. 같은 임시 경로/환경을 유지하고, 그 후보 부하를 단계 정렬 대조에 넣어야 원본 실패와 연결할 근거가 생긴다. 현재는 추가 제품 수정 근거가 없다.

### 계측 제거 후 원본 검증

- 관련62 PASS·3.421초·exit0, p99는8.089833/14.204208/8.961209ms다(`/tmp/ploc-p99-aligned-final-related.log`). 명령은 pinned wrapper의 `test --filter 'InProcessRuntimeTests|RuntimeOutputTests|RuntimeFileProtectionTests|RuntimeBootstrapTests|RuntimeOutputLoadTests|RuntimeApprovalJournalTests|RuntimeApprovalTests'`다.
- 기본 동시는 같은 wrapper의 옵션 없는 `test`를1회 실행했다. **555개·550 PASS/실제CLI2 SKIP·별도3시험6 issues·79.163초·exit1**이다(`/tmp/ploc-p99-aligned-final-parallel.log`). p99는78.867458/37.303125/50.970459ms, queued 겹침7/6/32·progressing32/32/32·peak32/128/256KiB로 대상은PASS다. 전체 PASS 또는 간헐 초과 해결로 표현하지 않는다.
- 별도 실패는 `terminalInputResumesPartialWritesInOrderAndResizesPTY`의 소유 자식 대기1 issue(12.558초), `repeatedSpawnAndSpawnFailureDoNotLeakOSDescriptors`의 전역 FD254>251 기대1 issue(0.414초), `parallelRuntimeProjectionUsesEngineLanesAndRetainsPriorReview(useXPC: true)`의 오류/두 lane/needsReview 기대4 issues(34.805초)다. 부분 stdin의 자식 내부10.841초 실패와 부모의 exit 전파를 두 시험으로 중복 합산하지 않는다. 비교 상태 대기 등 기존 별도 실패도 비재현만으로 닫지 않는다.
- 제품 변경이 없어 release/Python/모바일/수동UI를 다시 실행하지 않았으며, 이전 세션의 통과를 이번 실행으로 표현하지 않는다. 이번 수정은 이 검증문서와 맥락3개뿐이다.

## 2026-11-01 남은 p99 — 스택·동시 프로세스·스레드 상태 대조

**250.149292ms 초과는 여전히 미해결이다. 이번에는 추가 제품/시험 수정을 남기지 않았다.** 착수 해시 `/tmp/ploc-p99-protection-20261101-handoff-hashes.json` 402개 전부 일치를 확인했다. 아래 계측은 원인 구분용이며 무계측 실패의 내부 단계를 소급 설명하지 않는다. 기존 파일 보호 최소 수정과 모든 미커밋은 보존했다.

### 가설과 실제 관측

1. **프로세스 내부 잠금 경합 가설:** 소유 합성 runner만 `/usr/bin/sample`로 표본 수집하고 journal 단계·CPU·thread ID를 기록했다. p99는 64.708417/77.805875/146.287375ms였다. load 관련 스택의 leaf 표본 184개는 JSON 인코딩 사용자 공간 76, 기타 사용자 공간 58, `fcntl` 23, `getxattr` 13, stat/getattr 13, 잠금 1개였다. 잠금 표본은 측정 뒤 `close→sqlite3Close→free_tiny` 경로였다. **승인 본문 심볼은 잡히지 않았고 `sample -mayDie`의 초기 심볼 준비 지연도 있으므로, 승인 잠금이나 전체 지연 원인을 배제할 자료는 아니다.** 출력 경로에서 한 잠금에 대기가 집중됐다는 근거를 얻지는 못했다.
2. **같은 머신에서 프로세스만 분리한 대조:** 같은 빌드·userInitiated·작업량·250ms 조건으로 기본 동시 runner와 별도 소유 runner를 겹쳐 실행했다. 첫 시도는 별도 runner의 `Testing.framework` 로딩 실패로 대조가 성립하지 않았다. 로컬 Xcode 경로 `DYLD_FRAMEWORK_PATH=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks`만 제공한 준비 확인은 단독 1 PASS·1.033초·p99 10.000083/11.140667/11.090542ms였다. 계정/OS 설정은 바꾸지 않았다.
3. **성립한 프로세스 대조:** 전체 쪽 p99 161.224000/87.961959/32.740291ms, 별도 쪽 20.473084/41.815750/120.931583ms·1 PASS·3.317초였다. 승인 측정 시각 범위는 전체 `760260832063500…760267984433083`, 별도 `760259251212500…760261774390916`(uptime ns)로 **0.942초 겹친다.** 전체 생산자1과 별도 생산자8 시기가 겹쳤고 생산자 단계가 서로 정렬되지 않았다. 따라서 동일 생산자 조건의 정량 효과 비교는 아니다. 별도 프로세스에도 지연이 나타났으므로 프로세스 격리만을 확정 해법으로 채택하지 않았다.
4. **실행 가능 상태 vs 실제 대기:** 출력/승인 본문이 실행되는 thread port만 임시 timer로 조회했다(`THREAD_BASIC_INFO`, 목표 주기1ms; 실제 간격은 부하에 따라 더 큼). 출력 encode 50.753ms/CPU1.991ms 중 4개 표본과 45.233ms/CPU1.857ms 중 4개 표본은 모두 state1이었다. 파일 보호 속성 조회 34.215ms/CPU0.235ms 중 3개 표본도 state1이었다. SQL 24.085ms/CPU0.177ms 구간에서는 종료 직전 state4 표본1개를 얻었다. p99는 56.822000/59.034542/55.384958ms였다.
5. SDK의 state1은 `TH_STATE_RUNNING`, state4는 `TH_STATE_UNINTERRUPTIBLE`이다. [Apple XNU thread.c](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/thread.c)의 매핑과 [thread.h](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/thread.h)의 `TH_RUN` 정의에 따르면 state1에는 run queue도 포함된다. **표본이 있는 일부 긴 구간에는 실행 가능하지만 CPU를 받지 못하는 스케줄링 지연이 기여했다는 근거가 추가됐다.** 전체 시간의 비율·모든 구간·실제250ms 초과의 원인은 확정하지 않는다. 빈 표본 구간, 샘플링 간격, probe의 우선순위/커널 조회에 따른 관측 영향을 남긴다. state4 한 표본으로 전체 SQL 지연을 filesystem 대기로 환산하지 않는다.

### 실행별 결과와 보존

| 실행 | 기본 동시 결과 | 별도 실패 |
| --- | --- | --- |
| 스택/단계 계측 | 555개·552 PASS/실제CLI2 SKIP·82.869초·exit1 | FD count 1 issue |
| 프로세스 대조 준비 실패 | 555개·552 PASS/실제CLI2 SKIP·80.411초·exit1 | 부분 stdin 대기 1 issue; 별도 runner 로딩 실패는 별개 |
| 준비 보정한 프로세스 대조 | 555개·553 PASS/실제CLI2 SKIP·79.486초·exit0 | 없음 |
| thread 상태 계측 | 555개·553 PASS/실제CLI2 SKIP·78.650초·exit0 | 없음 |

비교 상태 대기·FD·부분 stdin·병렬 projection 등 과거 실패를 위 PASS로 닫지 않는다. 신규 제품 최적화·host 격리 구현·기준/timeout 완화·생산자 sleep/throttle·전체 직렬화는 하지 않았다. 임시 계측을 제거하고 `RuntimeJournal.swift`와 원본 load 시험을 착수 사본으로 byte 동일하게 복원했다. 단일 INSERT, 실제 제어 우선순위, 첫 출력 commit 이후 queued/progressing 겹침, 승인32, 생산자1/4/8×32KiB×16, 250ms/8MiB/전체byte, WAL/FULL/fullfsync/receipt/DB identity/소유자식·FD 방어를 유지한다.

**다음 작은 대조:** 전체 PASS를 더 수집하거나 경로/인코딩 최적화를 추가하지 않는다. 먼저 스레드 상태 자료의 긴 구간과 원본 지연을 구분해 읽는다. 프로세스 내부 경쟁과 공통 시스템 부하를 더 나눌 필요가 있으면, 새 채팅에서 **관측 대상의 생산자 단계가 실제로 겹치는** 소규모 동일 부하 대조 하나를 설계한다. 앞선 대조의 단계 불일치를 보완하되 원본 생산/승인 측정 구간을 지연·축소해 통과시키지 않는다. 소유 합성 실행의 정보만 관찰하고, OS 설정·다른 앱·개인자료는 건드리지 않는다. 새로운 원인 근거 전에는 추가 제품 수정이 정당화되지 않는다.

로그: `/tmp/ploc-p99-stack-full.log`, `ploc-p99-stack-sample.txt`, `ploc-p99-stack-load-leaves.json`; `/tmp/ploc-p99-paired-{full,independent}.log`는 준비 실패, `ploc-p99-paired-launch-check.log`는 보정 확인, `ploc-p99-paired-valid-{full,independent}.log`는 성립한 대조다. `/tmp/ploc-p99-thread-state-{check,full}.log`는 상태 계측이다. 임시 사본은 `/tmp/ploc-p99-thread-state-RuntimeJournal.swift`와 `ploc-p99-thread-state-RuntimeOutputLoadTests.swift`, 착수 사본은 `/tmp/ploc-p99-stack-{RuntimeJournal.swift,RuntimeOutputLoadTests.swift}.original`이다. 제품에 임시 사본을 복사하기 전 현재 변경을 보존한다.

**계측 제거 후 실제 최종 검증:** 관련62 PASS·3.355초·exit0, p99 7.835792/11.927833/9.649459ms. 기본 동시555개·552 PASS/실제CLI2 SKIP·별도 부분 stdin 대기1실패·79.361초·exit1이다. 대상 p99는105.767917/64.574584/92.154083ms, queued 겹침7/16/30·progressing32/32/32·peak32/128/256KiB다. 로그는 `/tmp/ploc-p99-scheduler-final-{related,parallel}.log`. 부분 stdin 실패는 `terminalInputResumesPartialWritesInOrderAndResizesPTY`의 소유 child 대기1 issue이며 parent 전파를 별도 시험으로 중복 합산하지 않는다. 이번에는 제품/시험 영구 변경0이므로 release/Python/모바일/수동UI는 재실행하지 않았다. 이전 release exit0은 이전 세션의 결과다.

## 2026-11-01 승인 저장 p99 재초과 — 파일 보호 쓰기 후속

**반복 파일 보호 쓰기는 최소 수정·회귀로 확인했지만, p99 재초과의 해결은 아직 확정하지 않았다.** 이전 276.333334ms와 이번 수정 뒤 250.149292ms의 실제 실패를 이후 PASS로 지우지 않는다. 비교 상태 대기 실패는 별도 범위다.

### 조사와 최소 수정

- 착수 시 `/tmp/ploc-p99-recurrence-20261101-handoff-hashes.json` 401개가 모두 일치했다. 같은 checkout·단일 agent로 진행하며 기존 변경을 보존했다. fresh 단독은 1 PASS·1.447초, 생산자1/4/8 p99는 20.005750/16.281500/13.796000ms였다.
- 원본 임시 계측 전체는 553개·550 PASS/실제CLI2 SKIP·비교1실패·92.901초다. p99는 230.652750/104.176042/182.901583ms였다. 생산자1의 최대 왕복230.652ms는 actor 진입 대기219.449ms+본문11.202ms였고, 대기 중 출력의 event 인코딩87.225ms·쓰기124.061ms를 관측했다. actor가 아무 일도 하지 않은 219ms라고 해석하지 않는다.
- CPU/QoS 추가 계측 원본 전체는 553개·549 PASS/실제CLI2 SKIP·2실패·87.893초다. p99 184.837667/69.782084/136.876708ms. 생산자1의 승인본문178.589ms 중 transaction operation의 한 구간77.69ms/CPU0.46ms와 파일보호86.70ms/CPU0.49ms를 관측했다. 제어 실행 QoS는25였다. **경과시간과 CPU 차이만으로 syscall 대기·프로세스 내 lock·OS deschedule를 구분할 수 없으며, 이전276ms 초과의 유일 원인을 확정한 것은 아니다.** 별도 실패는 비교 상태 대기와 `storageReadFailureStillRevokesBlockedWriterDuringShutdown`의 pendingCount다.
- `RuntimeJournal.protectFiles`는 transaction 전후마다 이미0600인 파일에도 chmod하고 이미 설정된 백업 제외 속성에도 setResourceValues를 호출했다. [Apple 문서](https://developer.apple.com/documentation/foundation/nsurl/setresourcevalues(_:))는 속성 쓰기가 동기적이라고 명시한다. 최소 수정은 **lstat/소유자·종류·link·권한·DB identity 검사를 그대로 수행하고, 실제 값이 다를 때만 쓰는 것**이다. URL 속성 cache는 조회 전·수정 후 제거하여 매번 실제 값을 확인한다. 경로별 영구 cache는 없고 WAL/SHM 재생성도 기존 경로 검사에 들어간다. owner-only지만0600이 아닌 모드는 기존처럼0600으로 복구한다.
- 신규 `RuntimeFileProtectionTests`는 WAL의 작은 출력·승인 등록/claim에서 main DB·디렉터리의 mtime/ctime/inode를 관측한다. 원본은 불필요한 DB metadata 변경1 issue RED·0.077초다. 별도 시험은 네 경로의 백업 제외를 실제 false로 바꾸고 파일을0400으로 바꾼 뒤 다음 commit에서 true/0600(디렉터리0700) 복구·출력 보존을 확인한다. 수정 전부터 통과한 기존 보호 기능의 회귀다.
- 수정 뒤 관련62 PASS·3.232초, p99 7.916709/14.339417/9.915375ms다. 원본 load 시험의 승인32회·userInitiated·생산자1/4/8×32KiB×16·첫 commit 뒤 queued/progressing 겹침·250ms·8MiB·전체 byte 검사를 변경하지 않았다. 단일 INSERT·cursor 상한/rollback·FULL/fullfsync·receipt·DB identity·자식/FD 방어도 유지한다.

### 수정 뒤 동시 결과와 남은 조사

- **계측 없는 수정 뒤 기본 동시:** 555개·548 PASS/실제CLI2 SKIP·5시험10 issues·85.632초·exit1. p99 **81.921792/68.094750/250.149292ms**로 생산자8이 실제 재초과했다. 신규2개는 PASS다. 별도 실패는 `terminalInputResumesPartialWritesInOrderAndResizesPTY`, `terminalFloodYieldsAndDrainsBeforeExit`, `repeatedSpawnAndSpawnFailureDoNotLeakOSDescriptors`, `parallelRuntimeProjectionUsesEngineLanesAndRetainsPriorReview(useXPC:true)`다. 중첩 child의 실패 메시지는 전체 시험수에 중복 합산하지 않는다.
- 수정 뒤 SQL/identity/파일속성 세부 계측 전체는 **555개·553 PASS/실제CLI2 SKIP·81.277초·exit0**, p9991.929000/140.877416/44.705709ms다. 그래도 직전250.149ms 실패는 남는다. 생산자1의 속성 조회54.82ms/CPU0.17ms, 생산자4의 보호 validated→permissions53.09ms/CPU0.03ms, commit·actor 재개 대기 등 분산된 지연을 관측했다. 불필요한 쓰기 제거만으로 원인이 닫혔다고 하지 않는다.
- **세부 계측을 모두 제거한 최종 기본 동시:** 555개·553 PASS/실제CLI2 SKIP·실패0·81.495초·exit0. p99 **55.282250/98.856625/55.103084ms**, queued 겹침4/27/20·progressing32/32/32, peak32/128/256KiB다. 신규2개 suite는2.332초PASS다. 이번 전체 통과는 실제 결과지만 같은 수정의 앞선250.149ms 실패 원인을 확정하지 못했으므로 간헐 p99 해결로 확대하지 않는다. 임시 계측·로그는 제품/시험에서 모두 제거했다. release 결과는 아래에 기록하며 전체 순차·Python·모바일·수동 UI는 이번 범위에서 실행하지 않는다.
- **release 검증:** `PATH="/private/tmp/ploc-comparison-check.i5wbssl8/bin:$PATH" PLOC_SWIFT_SCRATCH_PATH=/private/tmp/ploc-comparison-check.i5wbssl8/build bash scripts/build-macos.sh`는3제품·앱/helper ad-hoc 서명/strict 검증 **exit0**이다. 로그는 `/tmp/ploc-p99-recurrence-build.log`, 산출물은 같은 scratch의 `PlocDesktop.app`이다. 서비스 등록/배포는 없다.
- **다음 조사:** 새 채팅은 아래 로그에서 actor 대기/작업 구간과 경과/CPU 시간을 먼저 재확인하고, syscall·OS scheduling·같은 프로세스의 작업 경합을 구분하는 작은 대조를 설계한다. 미관측250.149ms 한 건의 내부 단계는 추정하지 않는다. 추가 기본 동시 실행은 한 가설을 검증할 때만 수행한다. 과거 host 격리 prototype은 당시 기본 우선순위·출력 시작 동기화 전 코드로 실패했고 제거됐다(`/tmp/ploc-output-p99-isolation-prototype.swift`). 지금 격리가 해결책이라는 근거는 없으며 단순 재도입하지 않는다. 검사/timeout 완화·sleep/throttle·전체 직렬화·내구성 축소로 통과시키지 않는다.

로그는 `/tmp/ploc-p99-recurrence-` 접두사의 `fresh.log`, `trace.log`, `cpu-trace.log`, `protection-red.log`, `protection-green.log`, `parallel.log`(계측 없는250.149ms RED), `fixed-trace.log`(세부 계측PASS), `final-parallel.log`다. 로컬 계측 참고 사본은 `traced-RuntimeJournal.swift`, `traced-RuntimeOutputLoadTests.swift`이며 제품에 복사하기 전 현재 변경을 보존해야 한다. 원본 착수 사본은 `RuntimeJournal.swift.original`, `RuntimeOutputLoadTests.swift.original`, 최소 수정 사본은 `journal-fixed.swift`다.

실행은 `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check test [--filter …]`와 기존 pinned bin/cache를 사용했다. 실제CLI/auth/모델·개인 원문/DB·USB/G6·계정/OS·외부 서비스/비용·배포·Git 게시·비밀값 재조회/재출력 보류를 유지한다.

## 2026-11-01 승인 출력 projection 후속

대상은 `RuntimeWorkspaceProjectionTests.approvalProjectionReconnectDoesNotCreateAnotherProviderOrReplayDecision`의 승인 전 `BEFORE_APPROVAL` 출력이다. 이전 단독 실패를 이어 조사했고, 이번 첫 단독은 로컬/XPC 모두 PASS·2.158초였다. 임시 계측 1회와 추가 5회도 통과했으므로 이 실행들을 자연 재현 RED로 세지 않는다. 대신 실제 호출 흐름의 비동기 경계를 gate로 고정한 회귀에서 실패를 확인했다.

- 제공자는 `CodexProvider.receive`에서 출력 delta를 모으고, 승인 요청 처리 시 `flushOutput`의 저장 완료를 기다린 뒤 `registerApproval`을 호출한다. 저장 순서를 변경할 필요는 없었다.
- 화면 모델은 `tasks`/승인 목록을 먼저 공개한 뒤 이벤트를 읽었다. 관찰 polling과 명시 refresh가 겹치면 `runtimeOutputReading`이 두 번째 읽기를 건너뛰어, 승인 목록은 보이지만 출력은 아직 없는 상태로 반환할 수 있었다. 실제 임시 trace에서 중첩과 읽기 생략을 관측했다. 별도로 snapshot 이후 시작한 실행의 이벤트를 예전 active run으로 걸러 버리고 cursor만 전진시키는 경계와, 4페이지 예산 안에 승인 선행 출력에 도달하지 못하는 경계도 gate 회귀에서 실패했다.
- [AgentWorkspaceModel](../Sources/PlocDesktop/AgentWorkspaceModel.swift)은 같은 모델의 refresh를 순서대로 처리하며 각 호출이 새 snapshot을 읽는다. 출력 준비 뒤 task/출력/승인을 await 없이 반영한다. 이벤트는 해당 snapshot의 sequence까지만 소비하고, 4페이지 예산이 끝났으면 다음 refresh까지 새 승인 공개를 보류한다. 1MiB UI cache·회차당 4페이지·기존 polling/RPC/IPC timeout·provider/receipt/승인 저장 순서는 유지했다. 전체 suite 동시성은 제한하지 않았다.
- 취소는 해당 읽기에 전달하고, 실패/취소 뒤 후속 refresh가 다시 진행한다. **확인된 purge는 예외적으로 즉시 반영한다.** 출력 삭제 snapshot을 읽으면 화면의 원문/사본·cache·승인과 삭제 callback을 먼저 갱신해, 이후 이벤트 읽기가 실패해도 삭제된 사본이 남지 않는다.
- [RuntimeProjectionOutputTests](../tests/PlocDesktopTests/RuntimeProjectionOutputTests.swift)의 6개는 중첩/최신 snapshot·출력 중복 없음, 읽기 실패 후 부분 승인 미공개/복구, 새 실행 전환, 페이지 예산, 읽는 호출/대기 호출 취소, purge 뒤 읽기 오류를 검사한다. sleep 없이 transport gate를 사용하고 실제 client decode와 화면 모델을 실행한다. 기존 실제 합성 provider/XPC 시험의 출력 기대·동일 PID·재접속·승인 효과 정확히 1회·정확한 최종 응답은 수정하지 않았다.

검출 근거: 초기 원본 회귀 2개/3 issues RED·0.014초, 갱신 순서 수정 뒤 cursor/페이지 회귀 2 issues RED·0.013초, purge 보호 보완 전 4 issues RED·0.008초였다. 최종 6개를 원본 제품 코드에 대조하면 **5개 실패/10 issues·삭제 보호 1개 PASS·0.016초·exit1**이다. 수정 복원 뒤 신규 6개는 **PASS·0.009초**다. 중간 관련 56개/14.434초, cursor 보완 후 관련 58개/14.579초도 통과했다. 이 중간 결과를 최종 전체 결과로 대신하지 않는다.

최종 기본 동시는 **553개/548 PASS·실제 CLI 2 SKIP·3시험/3 issues·96.042초·exit1**이다. 기존 승인 출력 로컬/XPC는 2.361초, 신규 6개 suite는 4.660초 PASS다. p99는 1/4/8 생산자에서 88.364/81.771/95.235ms로 250ms 기준을 통과했고, handoff는 34.961초 PASS다. 전체 suite 통과나 모든 동시성 실패 해결을 주장하지 않는다.

별도 실패는 `registeredGateTimeoutAndClosedGateHaveNoEffect`의 launcher 준비/프로세스 정체성 확인, `previewAndExplicitNewComparisonKeepParentAndObserveSourceAtBoundaries`와 `syntheticProcessesReceiveIdenticalPromptButSeparateFixtureCwdsAndNoAmbientSecrets`의 합성 비교 상태 대기다. 이 3개와 관련 회귀를 함께 실행한 축소 동시 **62개는 61 PASS/별도 FD 1 issue·16.775초·exit1**이다. 앞선 3개는 모두 통과했고, `repeatedSpawnAndSpawnFailureDoNotLeakOSDescriptors`의 전역 FD 수 59≤57 기대만 실패했다. 전체 동시 실패와 원인을 합치지 않았고 제품/검사 수정도 하지 않았다. FD 단독은 **1 PASS·0.075초·exit0**이며 로그는 `fd-alone.log`다.

release 앱/RuntimeService/PTYLauncher **3제품·앱/helper ad-hoc 서명·strict 검증 exit0**이다(`build.log`). 명령은 `PATH="/private/tmp/ploc-comparison-check.i5wbssl8/bin:$PATH" PLOC_SWIFT_SCRATCH_PATH=/private/tmp/ploc-comparison-check.i5wbssl8/build bash scripts/build-macos.sh`다. 전체 순차/Python/모바일/수동 native UI는 이번 Swift 화면 projection 수정에서 새로 실행하지 않았다. 필요 시 프로젝트 기본 명령은 `swift test --no-parallel`, `python3 -m unittest discover -s tests -v`이며, 현재 환경의 합성 Swift 재검증은 위 pinned wrapper를 사용한다.

실행은 기존 pinned `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`의 `test --filter …`와 기본 `test`다. 로그 접두사는 `/tmp/ploc-approval-output-`이며 `baseline.log`, `trace.log`/`trace-1.log`~`trace-5.log`, `regression-red.log`, `cursor-red.log`, `purge-red.log`, `original-final-red.log`, `regression-final.log`, `related.log`, `related-final.log`, `parallel.log`를 구분한다. 임시 제품 trace는 제거했고 실제 CLI/모델/개인 자료/USB/계정/서비스/비용/Git 게시 보류를 유지했다.

최종 축소 filter는 `registeredGateTimeoutAndClosedGateHaveNoEffect|previewAndExplicitNewComparisonKeepParentAndObserveSourceAtBoundaries|syntheticProcessesReceiveIdenticalPromptButSeparateFixtureCwdsAndNoAmbientSecrets|RuntimeProjectionOutputTests|RuntimeWorkspaceProjectionTests|RuntimeOperationsTests|RuntimeOutputTests|RuntimeOutputLoadTests|RuntimeBootstrapTests`이며 로그는 `focused-final.log`다. 제품 변경은 화면 모델 1개, 신규 시험 1개다. build/CI·의존성·DB/public API·provider/receipt 변경은 없으며 기존 미커밋은 보존했다.

## 2026-11-01 출력 승인 p99 후속

대상은 `RuntimeOutputLoadTests.approvalCommitsStayResponsiveDuringOneFourEightProducerBursts`다. 생산자 1/4/8개·각 32KiB×16회, 승인 32회, p99 **250ms**, 대기 출력 8MiB, 최종 보존 byte 검사를 모두 유지했다. 다음은 합성 journal 시험 결과이며 전체 CLI/UI/네트워크 지연 보장이 아니다.

### 조사 근거와 변경

- 원본 단독 p99는 11.294/29.405/48.789ms로 통과했지만 기본 동시에서는 1,059.235/698.200ms와 444.617/1,040.194ms의 실패를 재현했다. 작업별 시각 계측에서 생산자 8개 승인 대기 1,020.732ms 중 journal actor 작업은 87.444ms, 작업이 실행되지 않은 구간은 933.288ms였다. 이 관측만으로 이전 handoff/DispatchIO와 같은 원인으로 합치지 않는다.
- 실제 XPC 제어 요청은 이미 `userInitiated`인데 시험의 승인 Task는 출력과 같은 기본 우선순위였다. 시험만 실제 제어 우선순위에 맞췄다. 이때 승인이 출력 시작 전에 끝나는 경우를 추가 검사로 잡았고, **첫 출력 commit 후 다음 chunk가 대기하는 시점**에 승인 측정을 시작하도록 했다. 생산자는 기다리거나 속도를 제한하지 않는다. 대기/진행 중 출력과 승인 겹침을 검사하고, 실패 시 시작 stream 종료·승인 Task 취소/합류·journal close를 수행한다.
- 우선순위와 겹침만 보정한 기본 동시에서도 287.186/255.644ms로 실패했다. 별도 계측에서 출력 본문 처리 합계는 생산자 4/8개에서 1,185.940/1,988.481ms였고, 이벤트의 첫/두 번째 인코딩 합계는 각각 429.038+568.837ms, 878.939+719.343ms였다. **인코딩 집계에는 제어 이벤트도 포함되므로 출력 전용 비율이나 p99의 정확한 기여율로 해석하지 않는다.** 단일 transaction 안에서 동일 출력 payload를 두 번 인코딩·쓰기 하는 비용은 코드와 SQLite 감사 회귀로 확인했다.
- [RuntimeJournal](../Sources/PlocRuntime/RuntimeJournal.swift)의 `append`는 기존 `BEGIN IMMEDIATE` 안에서 `sqlite_sequence`의 high-water mark 다음 값을 정하고, 최종 sequence를 가진 payload를 한 번 인코딩·INSERT한다. 임시 sequence=0 INSERT 후 UPDATE를 제거했다. 최대 Int64 다음 값은 저장 오류로 차단한다. [SQLite AUTOINCREMENT](https://sqlite.org/autoinc.html)·[쓰기 transaction](https://sqlite.org/lang_transaction.html)에 근거하며, 스키마/의존성/DB 분리·WAL/FULL/fullfsync·승인 저장 선행/receipt·quota·identity 검사를 변경하지 않았다.
- test host 분리만의 대조는 287.945/541.753ms로 실패해 폐기했다. 해당 전체 실행은 별도 대기가 남아 이 실행 소유 host만 중단했고 완료 결과로 집계하지 않는다. 임시 제품 계측·XPC 변이·host 격리 코드는 모두 제거했다.

### 회귀와 실제 결과

- 새 SQLite 감사 회귀는 원본에서 **1 test/10 issues RED·0.086초**였다. 256KiB의 8개 event가 INSERT 때 sequence=0이고 이후 8번 UPDATE되는 것을 잡았다. 수정 뒤 최종 cursor·단일 INSERT·전체 byte 보존을 통과한다. 추가 상한 회귀는 마지막 Int64 cursor 저장 뒤 승인 삽입 실패의 revision/approval rollback과 기존 receipt·output 보존을 검사한다. 기존 tail 삭제 후 cursor 재사용 방지·purge·quota·DB 교체 검사도 유지했다.
- XPC 우선순위 회귀를 승인 execute·receipt 조회까지 확장했다. 이 두 요청만 기본 우선순위로 낮춘 임시 변이는 **1 test/1 issue RED·0.007초**였고 제품 원본 복원 후 통과했다.
- 관련 **51 PASS·3.473초**. p99는 10.880/19.412/15.186ms였다.
- release3제품·앱/helper ad-hoc 서명과 strict 검증은 **exit0**이다. 기존 pinned bin을 PATH 앞에 두고 `PLOC_SWIFT_SCRATCH_PATH=/private/tmp/ploc-comparison-check.i5wbssl8/build bash scripts/build-macos.sh`를 실행했다. 전체 순차/Python/모바일/수동 UI는 이번 범위에서 새로 검증하지 않았다.
- 최종 기본 동시 **547개: 539 PASS·실제 CLI 2 SKIP·6시험/10 issues·96.949초·exit1**. 대상 p99는 아래와 같이 통과했고 신규 2개 회귀도 통과했다. 전체 suite 통과나 모든 동시성 문제 해결로 표현하지 않는다.

| 생산자 | p50(ms) | p95(ms) | p99(ms) | 대기 출력 peak | 대기 출력과 겹친 승인 / 출력 시작 후 미완료 구간 승인 |
| --- | --- | --- | --- | --- | --- |
| 1 | 15.896 | 72.250 | 85.095 | 32KiB | 5 / 32 |
| 4 | 26.814 | 113.556 | 137.235 | 128KiB | 18 / 32 |
| 8 | 7.650 | 22.766 | 26.207 | 224KiB | 6 / 32 |

남은 기본 동시 실패는 Codex burst 2 issues, 출력 page/truncation 관측 4, 전역 FD count 1, 부분 stdin 관측 1, 비교 상태 대기 1, 승인 출력 `BEFORE_APPROVAL` 관측 1이다. 범위를 넓혀 수정하지 않았다. 6개 축소 동시 실행에서는 p99·burst·출력 page·부분 stdin·비교가 통과하고 FD 1 issue만 남았다(1.902초). FD 단독은 0.073초 PASS다. 승인 출력 단독은 useXPC=false에서 1 issue/2.037초로 재현됐다. 서로 같은 원인이라고 단정하지 않는다. 기존 handoff는 최종 기본 동시 39.074초 PASS, 격리 worker 회귀도 PASS다.

로그는 `/tmp/ploc-output-p99-` 접두사의 `baseline.log`, `runtime-trace.log`, `full-trace.log`, `job-trace.log`, `isolated-control.log`(중단), `interactive-control.log`(겹침 보정 전), `interactive-overlap-full.log`(겹침 RED), `parallel-final.log`(제품 수정 전 287/256ms), `interactive-stage-trace.log`, `single-write-red.log`, `approval-priority-mutation.log`, `single-write-related.log`, `single-write-parallel.log`(최종 기본 동시), `separate-failures-check.log`, `fd-alone.log`, `approval-output-alone.log`, `build.log`다. `independent-control.log`는 SwiftPM lock 때문에 전체 실행 종료 후 시작돼 동시 대조 근거에서 제외했다.

실행은 기존 pinned wrapper `/private/tmp/ploc-comparison-check.i5wbssl8/swift-check`의 `test --filter …`와 기본 `test`를 사용했다. live opt-in OFF·승인된 sandbox 밖 합성 검증만 유지했다. 전체 suite 직렬화·timeout/RPC/IPC deadline 연장·기대 축소·재전송·실제 CLI/auth/모델/개인 원문/DB/USB/계정·외부 서비스·비용·배포·Git 게시는 하지 않았다.

## 구현 범위

- 별도 journal만 schema 5로 이전한다. `output_status`와 run별 event index를 추가하고, schema 4의 출력 byte 수를 migration transaction에서 한 번 계산한다. 원문 SQLite·legacy JSON은 수정하지 않는다.
- run별 `complete/partial/unknown/purged`, 보존/미보존 byte 수, 이유·삭제 command ID·WAL checkpoint 결과를 보존한다. raw byte와 resize는 기존 전역 event sequence를 유지한다.
- 기본 raw 한도는 run당 64 MiB, runtime 저장소 1 GiB, 제어 기록 reserve 16 MiB다. DB 할당 page·WAL·SHM과 미commit 쓰기의 보수적 WAL 여유를 계산한다. 과거에 할당한 DB free page도 파일 크기로 센다. 실제 빈 디스크 공간/OS 오류까지 무손실을 보장하는 예약은 아니다.
- 일반 입력/실행은 기존 256 receipt 한도를 유지한다. 중단·명시 삭제는 별도 여유를 포함한 512 receipt까지 기록할 수 있다. receipt와 재전송 방지 key를 삭제해 용량을 비우지 않는다.
- 출력 transaction이 한도를 넘으면 해당 chunk 전체를 rollback하고 제어 reserve에 누락 범위/이유를 기록한다. 새 입력/실행을 차단하고 producer를 중단한다. reserve에도 기록할 수 없으면 저장 오류로 차단하며 성공 ACK를 만들지 않는다. 종료가 확인된 quota 실패는 `failed + partial`이며 실제 프로세스 미확인 `unknown`과 구분한다.
- `purgeRunOutput`은 full scope·expectedRevision·같은 command ID의 receipt 재사용을 따른다. 실행/UNKNOWN·생존 또는 확인 불가능한 PID/PGID·입력/출력 reader lease가 있으면 거절한다. 작업 기록 확정에 걸친 reader는 시작 접수와 함께 잡고 확정/실패 뒤 해제한다.
- 명시 삭제는 출력 event를 **같은 sequence의 내용 없는 tombstone**으로 바꾸고 snapshot 응답·task 출력/응답·연결된 검토 요청문/경험 발췌·병렬 고정 응답을 비운다. task/run/receipt·출처 해시·불변 patch는 유지한다. 관련 후속 실행은 `outputContentUnavailable`로 차단하고, 오래된 task/manifest 저장으로 원문을 되살리는 것도 거절한다.
- 병렬 확인은 응답 원문 대신 ID/hash/지문을 메모리에 보유한다. 통합 직전에 현재 task를 재검사하고 reader를 확보한다. 삭제된 출처로 통합/재구성/통합 검토를 이어가지 않는다. 관련 현재/이전 검토의 저장 요청문도 비운다.
- 삭제와 tombstone/receipt/revision은 한 transaction이다. `secure_delete=ON`, WAL truncate를 시도하고 `complete/blocked/pending`을 표시한다. SQLite reader가 정리를 막으면 성공으로 꾸미지 않는다. 같은 삭제 command의 명시 재시도는 새 삭제/receipt 없이 checkpoint를 다시 확인한다.
- wire/XPC에 출력 읽기 lease를 추가했다. 연결별 소유권·disconnect/rehandshake·늦은 attach 해제를 유지한다. 이 추가만으로 고수준 workspace/parallel wire facade가 완성된 것은 아니다.
- 숨김 합성 UI에 종료된 run의 삭제 확인과 WAL 정리 상태를 추가했다. 화면/terminal cache도 tombstone에서 비운다. iOS는 공유 DTO 링크를 추가하고 schema 1~5 읽기/미래 6 차단·삭제 cache 무효화만 지원한다. 모바일 삭제 명령 UI·실제 Mac 연결은 추가하지 않았다.

## 재현과 검증

먼저 실패한 assertion/동작을 확인한 뒤 같은 회귀를 통과시켰다.

- 종료된 run의 purge가 `unsupported`인 실패 → scope/revision·영수증·tombstone 구현.
- raw journal 삭제 뒤 task/검토 prompt/경험 발췌가 남고, 오래된 task가 재저장되는 실패 → 사본 제거·출처 해시 유지·후속/재수화 차단.
- 병렬 manifest의 고정 응답이 남는 실패 → 응답 제거·hash/patch 보존·stale manifest 차단. 별도 실제 합성 lane 두 개의 확인 뒤 purge→통합 거절도 확인한다.
- run당 한도에서 chunk가 계속 저장되는 실패 → whole-chunk rollback·정확한 미보존 byte·제어 상태 저장.
- 한도 초과 후 자식이 종료돼도 UNKNOWN으로 남아 삭제가 불가능한 실패 → 확인된 종료와 출력 누락을 분리한다.
- 공간 부족으로 finalizer가 실패한 뒤 active workspace lease가 삭제를 막는 실패 → 종료가 확인된 quota 실패만 lease를 해제하고 명시 삭제 후 상태를 재검사한다.
- 256 receipt 뒤 삭제 영수증을 기록할 수 없는 실패 → 일반 입력과 중단/삭제의 count reserve 분리.
- terminal/iOS cache에 삭제된 문자열이 계속 남는 실패 → tombstone과 purged snapshot에서 cache 무효화.
- schema 5의 iOS 연결 거절 → 현재 호환 schema만 확대하고 미래 6 차단 유지.

정상/경계/실패 검사에는 schema 4→5 byte/ANSI 보존, active/UNKNOWN/실제 생존 PID 거절, 연결별 reader 탈취 거절·disconnect 해제, SQLite read transaction의 checkpoint 차단/재시도, purge 중 저장 오류의 원문/receipt/revision 원자 rollback이 포함된다. single M2/M3 재개·검토·수정 후 purge와 재개 0도 화면 모델로 확인한다.

`RuntimeOutputLoadTests`는 실제 SQLite journal을 한 actor에 두고 1/4/8 producer가 각 32 KiB chunk를 16회 보낸다. 각 producer는 commit을 기다린 뒤 다음 chunk를 보낸다. 동시에 승인 등록+claim 두 transaction의 왕복 지연 32개를 측정한다. p50/p95/p99와 대기 출력 최대치를 출력하고 초기 목표 250ms/8MiB를 검사한다. 이 값은 해당 로컬 journal 합성 부하의 관측이며 전체 CLI/RPC frame·UI·모바일 네트워크 지연이나 상시 우선순위 queue의 증명이 아니다. 별도 batching/DB 분리는 도입하지 않았다.

## 실행 명령과 결과

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel
swift test --package-path mobile/ios
bash mobile/ios/scripts/verify-ios-sdk.sh /private/tmp/ploc-output-ios-sdk
bash scripts/build-macos.sh
```

최종 Swift 전체는 **349개 집계/347 pass·실제 CLI 2 skip(186.534초)**다. 출력 suite 12개, load 1개, terminal purge 1개, 병렬 cached confirmation 차단 1개, workspace finalizer quota 1개가 추가됐고 기존 single M2/M3 화면 모델에도 purge·재개 0을 연결했다. 앞선 전체 347개(213.394초)는 마지막 migration counter/복구 보완 전 결과이며 최종 결과로 재사용하지 않는다.

최종 부하 관측은 다음과 같다. 대기량은 이 harness의 commit 대기 raw chunk만 센다.

| producer | p50(ms) | p95(ms) | p99(ms) | 대기 출력 peak |
| --- | --- | --- | --- | --- |
| 1 | 3.359 | 7.184 | 7.193 | 32 KiB |
| 4 | 7.866 | 21.520 | 28.053 | 128 KiB |
| 8 | 3.108 | 49.037 | 55.193 | 256 KiB |

Python 전체는 **120개 실행/118 pass·2 skip(0.788초)**, iOS 독립 package는 **25 pass(0.006초)**, iOS 17 Simulator target의 DTO/client/UI/예제 컴파일은 exit 0이다. release 앱 **42.30초**, helper **1.03초**, launcher **0.06초**와 기존 로컬 ad-hoc/strict 서명·추가 deep/strict 검증을 통과했다. helper 직접 AppKit/SwiftUI/SwiftTerm 링크는 0이며 합성 임시 경로의 잔존 프로세스도 0이다. 모델 호출·서비스 등록은 없다. 로그는 `/private/tmp/ploc-output-*.log`이며 최종 Swift는 `ploc-output-verification-final.log`, release는 `ploc-output-build.log`다.

## 남은 경계

- 고수준 single/parallel wire payload/XPC facade·일반 UI/전체 rollback gate와 개인 저장소 전환은 남는다. 실제 모델·서비스 등록·모바일 연결·인증서/계정/보안 설정·외부 relay/요금·Git 배포 작업은 실행하지 않았다.
- 삭제는 앱이 소유한 선택 run의 원문/알려진 사본 범위다. provider 로그·원래 legacy 파일·Git/worktree 파일·patch·사용자 수동 사본·APFS/외부/기존 백업을 지우지 않으며 물리적 완전 삭제를 주장하지 않는다. 다른 모델 응답 안에 재서술된 임의 문자열까지 추적/제거하는 기능은 아니다.
- 기존 legacy import task에는 새 runtime run row가 없으므로 이 UI의 삭제 대상이 아니다. 원본 보존 규칙을 유지한다. 초과 크기의 기존 저장소에 대한 일반 전환/복구와 모든 디스크 고장/전원 차단은 별도 gate다.
- 새 확인 dialog의 실제 native 조작은 이번 단위에서 아직 검증하지 않았다. 화면 모델/TerminalView·release compile 검증과 구분한다. 기존 현재 PID의 ‘이전 CLI 프로세스’ 안내 문제는 일반 UI 활성화 전 후속이다.
