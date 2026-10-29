# Master Plan — ploc-desktop

> Last Updated: 2026-10-30

## Current State

2026-10-30 후속 요청: **현재까지 작업을 로컬 커밋하고, 연결한 휴대폰에서 필요한 G6 검증을 지금 수행**한다. ADB에서 연결된 Android 물리 기기1대가 `device` 상태임을 확인했다(모델 SM_S908N, serial은 공유 문서에 남기지 않음). 기존 폰 검증 보류는 이번 요청 범위에서 해제됐다. Ploc 앱의 QR·기기 지문/승인·Keystore 서명·기기별 read/respond/interrupt·동일 LAN·단절/재생성 후 receipt 조회·호스트 재시작/OFF·회수를 합성 작업으로 검증한다. 실제 설치 CLI/모델·개인 프로젝트·외부 서비스/OS 보안/계정·배포/push/PR은 여전히 실행하지 않는다. 폰의 Ploc 앱 밖 개인 화면/카메라 원영상은 수집하지 않고 관련 없는 앱 데이터·설정을 바꾸지 않는다.

현재 checkout의 누적 소스/문서/합성 fixture를 checkpoint commit한다. 기존 G0~G5 결과는 [정본](../m7-mobile-workspace-implementation.md), 새 실기 결과는 별도 G6 검증 기록에 실제 수행 범위만 작성한다. 구현·검토 맥락이 길게 누적된 경계여서 커밋 뒤 같은 프로젝트/local/xhigh 새 채팅에 인계하고 원 채팅은 구현을 멈춘다. 정확한 컨텍스트 비율은 조회하지 못해 주장하지 않는다.

2026-10-30 **새 Mac 연결 작업 공간·Android LAN 공유의 G0~G5 코드·합성 검증을 완료했다.** [구현/실제 검증 정본](../m7-mobile-workspace-implementation.md)·[REMOTE-029](decisions.md#remote-029-새-연결-작업-공간과-android-영속-접수-조회)를 따른다. Phase0 뒤 runtime/pairing/Android worker3개를 같은 checkout에서 독립 병렬 수행하고 owner가 Mac 단일 엔진·등록/공유/기기별 권한 UI를 통합했다. 기존 저장소를 이전하지 않으며 새 Codex 단일 작업만 지원한다. 영속 pending은 본문/secret 없이 조회만 복구한다. **G6/native UI·폰/Keystore/LAN·설치 CLI/모델·개인 프로젝트·서비스/배포/Git는 미실행**이다. 루트 Swift415 집계(실제CLI2 skip)·최종 owner12·pairing34·Android62+20·Python120(2 skip)+driver2·iOS25, TLS loopback 효과1/모델0, release/로컬 strict 서명·minos14.0·문서/ctx/공백/기존 변경 보존을 확인했다. 최초 동시 Swift의 지연/전역FD/출력 timeout 실패도 기록했고 명시 --no-parallel 전체를 통과했다.

아래 10-29의 계획·구현 미착수 문구는 당시 이력이며 현재 상태를 덮지 않는다.


2026-10-29 사용자 후속: **상세 계획의 Claude 검토를 마치고 새 xhigh 세션 병렬 구현으로 인계한다.** [REMOTE-028](decisions.md#remote-028-claude-계획-검토-후-새-세션-병렬-구현)·[계획 §14](../m7-mobile-workspace-implementation-plan.md#14-claude-검토-보완과-병렬-구현-계약)·[검토 원문](../m7-mobile-workspace-claude-review.md)을 따른다. 실제 Claude CLI의 최초 READY_WITH_FIXES(P1 4건/P2)를 보완하고 **재검토 READY·구현 시작 차단 없음**을 확인했다. 추가5개(중단 권한 거절 효과0/누적quota와 응답 여유/전체 오류·접수 판정/typed admission/availability 편집 인계)는 §14.5의 Phase0 계약이다. 제품 구현·새 build/test/실기는 아직 없고50개 구현 체크박스는 미실행이다. 같은 checkout의 기존 미커밋 변경을 보존해 공통 계약 고정→독립 worker3개→owner 순차 통합을 진행한다. 원 채팅은 새 세션 생성 뒤 수정을 멈춘다.

2026-10-29 사용자 후속: **지금 Android 연결 시험이 불가능하므로 다음 개발 단위의 상세 계획만 작성한다.** [REMOTE-027](decisions.md#remote-027-android-실기-보류-중-다음-개발-단위-계획)·[구현 계획](../m7-mobile-workspace-implementation-plan.md)을 따른다. 새 연결 작업 공간의 공통 엔진/Codex 등록 실행·Mac 단일 owner·기기별 공유 권한/최종 접수 경계·기존 LAN 계약 확장·Android pending 복구를10개 순차 task로 구체화했다. 합성 G0~G5와 실기 G6는 모두 예정이며 제품 구현/새 build/test/실기는 하지 않았다. 기존 legacy/병렬·개인 기록과 모든 미커밋 변경을 보존한다. LAN 첫 출시안은 권고이며 기존 정식 원격 목표 전체를 바꾼 결정이 아니다.

2026-10-29 사용자 후속: **직전 남은 확인(실제 폰 QR 속도·초점 비교)은 일단 보류하며 Android 앱의 마켓 출시를 목표로 한다.** [REMOTE-026](decisions.md#remote-026-qr-추가-실기-보류와-android-마켓-출시-목표)를 따른다. 현재 질문은 지금 더 필요한 작업의 검토·우선순위 제안이며 제품 코드/출시 설정 변경·모델/개인 프로젝트 활성화·계정/서명 키 준비·스토어 게시를 실행하라는 승인은 아니다. 누적된 구현·검증 뒤 새 요청이 들어온 경계에서 같은 checkout의 새 채팅으로 출시 준비 검토를 인계한다. 기존 미커밋 변경과 실제 검증 이력을 보존하며, 이전 채팅은 이 인계 뒤 파일 수정을 멈춘다. Google Play를 우선 가정하되 개발자 계정 유형/개설일·출시 국가·과금·최종 제품 범위는 미확정이다.

2026-10-29 **Android 모바일 UX의 상세 설계·구현·합성 검증을 완료했다.** [상세 설계/실행 계획](../../mobile/android/UI_UX_IMPLEMENTATION.md)·[이번 실제 결과/실기 한계](../../mobile/android/IMPLEMENTATION.md#모바일-ux-상세-설계구현합성-검증--2026-10-29)·[REMOTE-025](decisions.md#remote-025-작업-목록상세와-전경-조회qr-단계-ux)를 따른다. 작업 목록+이어서 보기/상단 연결 관리·작업별 요청·원문 출력·상태별 주 행동, 단일 전경 polling/직렬화·120초 승인 deadline·secret 수명·QR 스캔 단계/시간 진단을 구현했다. pending 중 인증/단절·receipt ID/hash/run·이모지 경계 실패 회귀를 보완했다. 현재 JVM37+12 pass·87 Android task 실제 실행30초/APK/lint 오류0 경고3, UI3개×390/320dp·1.3/2.0 dark9회 pass, 실제 Mac–에뮬레이터 E2E2/자식 효과1회, Swift11 pass다. 물리 폰 카메라 속도/초점 A/B·TalkBack 음성 순서는 미검증이며 이전 PNG/loopback 기준을 개선 효과로 쓰지 않는다. 폰 화면 읽기 거부·모델/개인 프로젝트/서비스/비용/Git 보류와 기존 checkout을 보존했다. 아래 인계·미구현 표현은 당시 이력이다.

2026-10-29 사용자 요청에 따라 **추가 UI/UX·참고 서비스 검토를 마치고 새 세션의 상세 설계·구현으로 인계**한다. [최신 2차 검토·작업 순서](../../mobile/android/UI_UX_REVIEW.md)와 [REMOTE-024](decisions.md#remote-024-모바일-ux-재검토-뒤-새-세션에서-상세-설계구현)를 따른다. HAPI 공개 목록/상세와 Happy 공식 모바일/스토어 화면·Claude 복구 문서·Android 지침을 확인해 **작업 목록 기반+이어서 보기, 상단 연결 관리, 상태별 주 행동**을 추천했다. 상세 state/오류/취소·계측·검증 설계와 제품 코드 변경/속도 개선은 아직이며 새 채팅에서 구체화하고 구현한다. 현재 채팅은 인계 뒤 작업을 멈춘다. 이전 [조사·시안·기준값](../../mobile/android/UI_UX_DESIGN.md)의 Swift11·Android31+2 통과, PNG 해독 p50 2.171ms·loopback state p50 6.842ms는 보존하되 이번 재검토의 새 테스트/폰 성능으로 표시하지 않는다. 기존 미커밋 checkout과 휴대폰 화면 읽기 거부·인증/receipt·모델/개인 프로젝트·서비스/비용/Git 보류를 유지한다.

2026-10-28 **실제 휴대폰 카메라/LAN·Mac QR/기기 창의 첫 실기를 마쳤다.** SM-S908N(Android16/API36)에서 QR 표시 축소에 따른 해독 실패를 재현해 정수 픽셀 격자로 수정했고, 같은 휴대폰의 스캔·합성 요청/승인·조회 복구·회수 후 입력 차단을 사용자 조작으로 확인했다. Mac은 직접 버튼 조작과 저장소의 run1/exited·receipt2·효과1·최종 grant0을 확인했다. Swift11 통과·번들 빌드·실제 Mac 스크린샷 일반 ZXing 해독 성공, 호스트/임시 키·QR 정리를 마쳤다. [실제 근거/남은 실기](../../mobile/android/IMPLEMENTATION.md#실제-휴대폰mac-창-검증-완료--2026-10-28). 휴대폰 화면은 사용자 선택대로 읽지 않았다. 일반 앱/개인 프로젝트·영속 outbox·LTE/relay/푸시·모델/서비스/비용/Git 보류는 유지한다. 아래 10-26의 실기 미완료는 당시 이력이다.

2026-10-26 **실기 확인 준비만 재검증했으며 휴대폰·Mac 화면 검증은 미완료다.** 새 세션에서 Mac 잠금과 ADB 연결 기기 0개를 확인하고 사용자에게 기기 지정/직접 잠금 해제를 요청했다. Swift9·Android JVM31+ViewModel2 실제 재실행, APK/lint·Mac bundle·UI 진입 TLS/정상 종료를 통과했다. 제품 소스 수정 없이 [실제 결과와 재개 조건](../../mobile/android/IMPLEMENTATION.md#새-세션에서-실제-확인한-준비-상태--2026-10-26)·[실기 절차](../../mobile/android/README.md#실제-휴대폰mac-창-검증-절차)를 기록했다. 화면 도구/기기 설치·모델/서비스·commit/push/PR은 실행하지 않았다.

2026-10-26 **같은 네트워크의 회원가입 없는 Mac–Android QR·기기 인증과 실제 합성 연결을 구현했다.** 별도 `mobile/mac-pairing` 호스트가 공통 엔진을 읽고, Android는 TLS 인증서 pin·Keystore 기기 키·Mac 명시 승인·회수·receipt 조회 복구를 사용한다. [실행/실제 범위/검증](../../mobile/android/IMPLEMENTATION.md), [Mac 실행](../../mobile/mac-pairing/README.md)을 따른다. 현재 schema 6으로 Swift9·Kotlin31·ViewModel2·실제 Android 계측2 통과, 합성 자식 효과1회·재시작/회수/유실 조회 복구를 확인했다. Mac 앱 번들·native UI 진입점 TLS/정상 drain도 통과했다.

Mac 시각 검증은 잠금으로 미완료이고 실제 휴대폰 카메라·Wi-Fi/LTE·일반 앱/개인 프로젝트·relay/푸시·영속 모바일 outbox는 남는다. 실제 모델/OS 보안 설정/서비스 등록/외부 비용/commit·push·PR 없음. 병렬 Mac 채팅 종료를 확인한 뒤 이 참조만 추가했으며 기존 엔진·루트 Package·공유 fixture는 수정하지 않았다. 아래 모바일/페어링 미구현 기록은 당시 이력이다.

2026-10-25 **workspace client·정확한 paging/status·두 저장소 호환 archive를 구현했다.** 숨김 합성 모드의 기존 단일/병렬 화면은 RuntimeWorkspaceClient→RuntimeHost facade로 명령을 전달한다. 로컬 repository 등록·256 KiB byte page·scope/revision/cursor·호출별 원래 오류 ID·root/lane 단일 handshake와 실제 소유 엔진의 Quit drain을 연결했다. [실제 범위·실패·검증](../m7-a3-client-validation.md).

최종 Swift **372 집계/370 pass·실제 CLI 2 skip(211.580초), 실패 0**, Python120/118 pass·2skip(0.767초), iOS25 pass(0.005초)·SDK exit0이다. 큰 전체 snapshot 대신 원문 없는 scope/status를 사용하며 정본의 전체 목표/응답/patch를 보존한다. 합성 runtime fixture 잔존 프로세스 0이다. release 앱33.52초/helper1.03초/launcher0.06초·기존 strict 및 추가 deep/strict 서명·helper 직접 UI 의존성 0도 확인했다.

**일반 앱/개인 저장소는 legacy이고 G4 전체 gate는 열려 있다.** Mac 잠금으로 native UI 도구가 접근하지 못해 사용자에게 해제를 요청했다. 새 삭제 dialog·일반 화면·닫기/재열기·명시 Quit의 이번 native 확인은 미완료다. 자동 두 lane 시작 중 형제 출력의 revision 변경은 명시 거절·사람 재실행이며 대형 저장소 목록/선택 문서만 읽는 UI·성능도 후속이다. 아래 wire만 구현/직접 engine UI/1 MiB만 지원한다는 문구는 당시 이력이다.

2026-10-25 **고수준 단일/병렬 명령과 XPC facade의 첫 구현을 추가했다.** RuntimeOperationsHost는 로컬 repository UUID와 저장된 lane/이전 통합 index를 받으며, 호출자의 command ID/hash/scope/revision을 task/run 접수까지 전달한다. 별도 journal schema 6의 실행 없는 operation receipt·병렬 durable intent/확인과 UNKNOWN 재시도 시 재적용 0을 구현했다. [실제 범위/실패/최종 검증](../m7-a3-wire-validation.md).

최종 Swift **360 집계/358 pass·실제 CLI 2 skip(189.937초), 실패 0**, Python120/118 pass·2skip(0.784초), iOS25 pass(0.010초)·SDK exit0이다. 이전 run 경험/feedback receipt가 최신 run을 가리키는 회귀를 RED→수정해 양쪽 facade로 확인했다. quota·PTY 출력·Python RPC 준비 시점을 분리한 fixture와 초기 실패 이력은 새 검증 문서에 기록한다. 최종 release 앱15.57초/helper0.58초/launcher0.06초·기존 strict 서명도 통과했다.

추가 deep/strict 서명·helper 직접 UI 링크 0·합성 runtime root의 잔존 프로세스 0을 확인했다. 여러 실제 구현·회귀·검증을 마친 작업 경계에서 아래 ‘고수준 wire 이후 일반 UI·rollback’을 새 채팅으로 이어간다. 정확한 컨텍스트 비율은 조회할 수 없어 주장하지 않는다.

일반 UI와 개인 저장소는 계속 legacy다. 현재 숨김 UI도 trusted engine API를 사용하므로 **다음은 큰 projection의 paging/summary·일반 UI/client 연결·전체 rollback/native gate**다. wire projection은 base64/envelope 포함 1 MiB 초과 시 명시 실패한다. 현재 active PID의 이전 프로세스 안내는 회귀로 수정했고 native 실제 삭제 dialog·전체 전환 gate는 아직이다. 아래 이전 wire/schema 5 문구는 당시 이력이다.

2026-10-25 **A3 출력 첫 gate를 구현·합성 검증했다.** 별도 journal schema 5의 purge/tombstone·reader lease·64 MiB/run·1 GiB/16 MiB 제어 reserve·명령/삭제 receipt 여유와 알려진 사본/cache 삭제를 연결했다. 원문/출처 hash/patch 보존·stale 저장/후속 차단·quota 후 명시 복구를 확인한다. [정확한 범위/실패/한계](../m7-a3-output-validation.md).

최종 Swift **349 집계/347 pass·실제 CLI 2 skip(186.534초)**, Python120/118 pass·2 skip(0.788초), iOS25 pass(0.006초)·SDK exit0이다. release 앱42.30초/helper1.03초/launcher0.06초·기존 strict 및 deep/strict 서명·helper 직접 UI 링크0·합성 잔존 프로세스0이다. 1/4/8 producer의 journal 승인 commit p99는 **7.193/28.053/55.193ms**, 대기 chunk peak는 32/128/256 KiB다. 전체 CLI/UI/모바일 지연이나 물리적 완전 삭제의 증명은 아니다.

**남은 작업은 고수준 single/parallel wire payload/XPC facade → 일반 UI/전체 rollback gate다.** 새 삭제 dialog의 native 조작·현재 active PID의 이전 프로세스 안내 회귀도 일반 활성화 전 확인한다. 일반 앱/개인 저장소는 계속 legacy다. 아래 schema4/출력 미구현 문구는 당시 이력이며 최신 실제 범위는 위 문서를 따른다.

2026-10-25 **A3 병렬 group/lane/integration 정본과 숨김 합성 UI를 구현·검증했다.** `RuntimeParallelEngine`과 주입한 `ParallelManifestStore`가 공통 host/journal의 stage·revision·event, 독립 lane 실행/확인·통합/이전 검토·전체 multi-store import/hash/정렬 lock·새 경로 호환 archive를 소유한다. 별도 journal만 schema 4이며 일반 앱/개인 저장소는 기존 경로다. [실제 범위/실패/최종 결과](../m7-a3-parallel-validation.md).

큰 binary patch의 wire 한도 혼용·다른 lane 이벤트 제거로 생긴 terminal sequence gap·동시 lane 검증·worktree 권한 문제를 재현해 보완했다. 최종 Swift **333 집계/331 pass·실제 CLI 2 skip(207.086초)**, Python120/118 pass·2 skip(0.767초), iOS24 pass(0.006초)·SDK exit0, release 앱40.02초/helper1.05초/launcher0.06초·strict 서명·helper UI 직접 링크0이다. 기존 PTY partial 시험의 무관한 지연 출력을 제거한 뒤 같은 UNKNOWN/재전송0 회귀 5회와 전체를 통과했다. native 두 lane 승인/실제 PTY `END`·통합/검토/이전 기록·같은 PID/run3 재열기·Quit 후 앱/자식0을 확인했다.

**A3 전체/일반 전환 gate는 아직이다.** 고수준 wire/XPC facade·출력 purge/tombstone/읽기 lease·총 1 GiB/control reserve/부하 지연과 전체 rollback/일반 UI gate가 남는다. archive는 원래 worktree 절대 경로를 보존하며 자동 downgrade가 아니다. native에서 현재 run PID에도 ‘이전 CLI 프로세스’ 안내가 붙는 기존 UX를 관찰했으며 일반 활성화 전 회귀가 필요하다. 아래 단일만 구현/병렬 차단 문구는 당시 이력이다. 여러 구현·실패 경계·네이티브 검증을 마친 작업 경계에서 새 채팅으로 남은 요청을 이어간다. 정확한 컨텍스트 비율은 조회할 수 없어 주장하지 않는다.


2026-10-25 **A3 첫 단위인 단일 작업의 숨김 합성 UI를 엔진 정본에 연결했다.** RuntimeWorkspaceEngine이 실행·저장·정확한 재개/검토/수정·Git/경험·workspace lease·종료를 소유한다. 별도 journal만 schema 3으로 이전했고 단일 tasks.json 불변 import/hash/lock·DB/marker 재조정·새 경로 호환 export를 구현했다. 새 로그/승인/TerminalView projection과 입력 lease 경합을 검증한다. [실제 범위/실패/검증](../m7-a3-workspace-validation.md).

준비 대기 중 원본 변경·이전 터미널 callback의 새 lease 입력·승인 대기 로그 누락·승인 taskID 불일치를 assertion RED→최소 수정→같은 회귀 통과로 고정했다. Claude snapshot은 4096 byte 미리보기이며 task 정본에는 정확 cursor에서 읽은 전체 응답(합성 100000 byte)을 저장한다. 최신 전체 Swift는 **323개 집계/321 pass·2 live skip(138.171초)**이고 Python 120개/118 pass·2 skip(0.781초), iOS 23 pass(0.005초)·SDK exit 0이다. 최종 release 앱/helper/launcher·기존 ad-hoc strict 서명, helper 직접 UI 링크 0, 합성 native 승인/닫기 요청·재열기/자동 PTY/실제 END 입력·명시 Quit 수거도 확인했다. 최초 native 준비 중 attach 오류는 지연 auth 회귀로 재현해 수정했고 재빌드 뒤 같은 화면에서 검증했다. 세부는 새 검증 문서를 따른다.

**A3 전체/G4a·G4b gate와 개인 저장소 전환은 미완료다.** 일반 앱은 legacy 경로를 유지하고 숨김 옵션에서는 병렬 화면을 차단한다. 다음은 고수준 wire/XPC façade·병렬 group/lane/integration 정본과 multi-store import/rollback·출력 purge/총 예산이다. 창 닫기 유지/명시 Quit drain은 숨김 in-process 경로이며 앱 완전 종료 뒤 유지나 잠금/잠자기를 보장하지 않는다. 아래 A2 이후 기록은 당시 이력이다.

2026-10-25 **A2 Claude engine-owned PTY와 TerminalView projection을 합성 경로에 구현했다.** 정확한 session UUID/응답 cursor를 GO 전 저장하고 auth/settings/ReviewSandbox·현재 cursor 뒤 응답 읽기를 보존한다. actor가 실제 PTY/단독 입력 lease/sequence·최종 syscall을 소유하며 raw 키를 구조화 승인으로 노출하지 않는다. 연결별 회수·부분 입력 UNKNOWN·replay DSR/DA/resize/clipboard/link 효과 0·SIGINT 무시/자식 잔존·저장 실패·재진입 경합을 회귀로 확인했다. [실제 범위/실패/검증](../m7-a2-claude-validation.md).

이번 최종 Swift 전체는 **311개 집계/309 pass·2 live skip(115.648초)**, 새 PTY/화면/연결 회귀는 14개 함수다. Python 118 pass·2 skip(120개,0.758초), iOS 23 pass(0.005초)·iOS SDK exit 0과 합성 프로세스 잔존 0을 확인했다. release 앱/helper/launcher build·기존 로컬 ad-hoc/strict 서명·문서/맥락/공백 검사도 통과했다. 세부는 새 검증 문서를 따른다.

일반 앱의 AgentWorkspaceModel/ParallelWorkspaceModel과 개인 저장소는 **아직 이전하지 않았다.** 다음은 A3 실행/저장/승인 정본·새 projection 연결·Codex assistant reset/item metadata·legacy import/hash manifest/단일 writer/rollback·출력 purge/전체 예산이다. Claude snapshot 응답은 4096 byte 미리보기이며 전체 응답 원문과 정확한 cursor를 보존한다. A3에서 미리보기를 전체 응답으로 사용하지 않는다.

PTY 구현과 여러 실패/경합·검증을 마친 작업 경계에서 새 채팅으로 남은 A3 요청을 인계한다. 정확한 컨텍스트 비율은 조회할 수 없어 주장하지 않는다. 같은 checkout의 미커밋/untracked 전부와 기존 서비스·실제 모델·개인 데이터·외부 비용·계정/보안·Git 보류를 유지한다. 아래 ‘Claude PTY 이후 A3’가 최신 인계다.

2026-10-25 **A2 Codex headless provider를 별도 합성 경로에 구현·검증**했다. 한 provider actor가 RPC·scope/승인 registry·실제 stdio/송신 큐/최종 syscall을 소유한다. 정확한 session ID 저장 후 turn/start, 구독/read-only/MCP·running turn 방어, 만료/명시 interrupt, provider item 근거 observed, 실행 중 output event 저장을 연결했다. turn 응답 전 승인 노출과 승인 대기 중 출력 누락을 assertion RED→수정→같은 회귀 통과로 고정했다. 실제 stdin 부분 쓰기 뒤 UNKNOWN·재시작 replay 0도 확인했다. [구현/실패/실제 결과](../m7-a2-codex-validation.md).

이번 실제 검증: **Swift 297개 집계/295 pass·2 live skip(110.154초), Python 120개/118 pass·2 skip(0.794초), iOS 23 pass(0.005초)·iOS 17 Simulator SDK exit 0, release 앱/helper/launcher·로컬 strict 서명 통과**다. 새 Codex suite는 11개 함수이며 전체 안에서 7.937초다. 합성 fixture/test 프로세스 잔존 0. 기존 앱 CodexSession/RPC/Claude PTY와 개인 저장소는 전환하지 않았다. 다음은 **Claude engine-owned PTY → A3 단일/병렬 UI·저장 정본·legacy import/rollback**이다. 출력은 현재 text delta event이며 assistant reset/item metadata UI projection·purge/전체 예산도 남아 있다.

여러 단계의 실제 Codex 구현·경쟁 조건 재현·전체 검증을 마친 작업 경계에서 새 채팅에 남은 요청을 인계한다. 정확한 컨텍스트 비율은 조회할 수 없어 주장하지 않는다. 아래 ‘Codex provider 이후’ 최신 인계가 우선이며 과거 ‘Codex 미이전’은 당시 상태다. 같은 checkout의 모든 기존 변경과 실제 모델/개인 데이터/서비스/계정·보안/외부 비용/commit·push·PR 보류를 유지한다.

2026-10-25 **A2의 승인 첫 단위와 독립 iOS 합성 클라이언트를 구현**했다. full scope/typed wire ID·durable pending/claim/receipt·원본 target hash·최종 writer 재검사·부분 전달 UNKNOWN·secret 비저장·재시작 무효화·저장 오류 중 drain을 추가했다. 실제 allowlist 합성 자식 stdin/결과 파일의 1회 효과를 확인했다. 새 승인 집중 17개 통과(최종 0.626초), 최종 Swift 전체 286개 집계/284개 통과·실제 CLI 2개 skip(123.695초), Python 120개 실행/118개 통과·2개 skip(1.196초), iOS 코디네이터 재검증 23개 통과(0.006초)·iOS 17 Simulator SDK 계약/client/SwiftUI/예제 컴파일 exit 0이다. release 앱/helper/launcher·기존 로컬 ad-hoc/strict 서명·runtime 직접 UI 의존성 0도 확인했다. [실제 범위/실패 재현/검증](../m7-a2-approval-validation.md)을 따른다.

**CodexSession/RPC 전체 headless 이전·Claude PTY·A3 단일/병렬 UI·개인 저장소 이전은 아직 아니다.** 현재 앱은 기존 실행/저장 경로를 유지한다. iOS는 같은 DTO/fixture를 참조한 UI 라이브러리·예제 App 소스·메모리 합성 transport이며 relay/E2EE/grant/실제 Mac 연결은 없다. [iOS 실행/검증](../../mobile/ios/README.md). Android·Kotlin 우선을 유지하고 iOS 전용 subagent 1개가 독립 디렉터리만 구현했다. 원문 DB/JSON·기존 미커밋 변경과 서비스 전용 보류를 보존했다.

여러 승인/저장/종료 실패 보완과 iOS 통합 검토가 누적돼 검증된 작업 경계에서 작은 문서 인계로 다음 채팅에 A2 나머지→A3를 넘긴다. 정확한 컨텍스트 비율은 조회할 수 없어 주장하지 않는다. 아래 ‘A2 승인 이후’ 인계가 우선이며 이전 ‘새 소스 없음’ 문구는 인계 당시 이력이다.

2026-10-25 후속 직접 요청: “좋아, 다음 단계인 CLI 어댑터·승인·앱 UI 이전을 이어서 구현해줘. 실제 모델 호출 없이 합성 테스트로 검증하고, 새 세션이 필요하면 인계해서 진행해줘. 만약 ios도 병렬 작업 가능하면 병렬로 개발해줘도 좋아.” **A2/A3 실제 구현·합성 검증 재개가 명시 승인됐다.** Android·Kotlin 우선은 유지하며, 독립 작업으로 분리 가능한 iOS 클라이언트 개발의 병렬 agent 실행은 이번 요청에서 조건부 허용됐다. 이전 인계의 일괄 병렬 금지를 iOS 독립 작업에도 다시 적용하지 않는다. 외부 AI 리뷰·실제 모델·개인 데이터 전환·서비스 설치·외부 배포/요금·보안/계정 설정·commit/push/PR의 보류는 유지한다.

이전 A1 구현·실패 보완·전체 검증으로 대화가 길어져 작업 경계에서 같은 checkout의 새 채팅으로 인계한다. 정확한 컨텍스트 사용률은 조회할 수 없어 비율을 주장하지 않는다. 원 채팅은 이번 요청을 맥락 문서에 기록한 뒤 소스 구현을 멈춘다. 수신 채팅은 아래 ‘CLI·승인·UI 이전’ 인계를 읽고 계획만 작성하거나 같은 방향 승인을 다시 요구하지 말고 실제 구현을 이어간다. 이번 후속 요청에서는 A2/A3/iOS 소스 수정·새 회귀 실행이 아직 없다.

2026-10-25 요청에 따라 **인증서 없는 앱 내부 공통 엔진 우선으로 계획을 변경하고 A1 첫 단위를 구현**했다. 사용자는 자체 모바일을 **Android·Kotlin 우선**으로 선택했다. `InProcessRuntimeHost`가 별도 합성 SQLite journal·명령/receipt/revision/event·GO 전 저장·중단/drain·재시작 UNKNOWN을 소유한다. [실제 범위/검증/다음 단위](../m7-a1-inprocess-validation.md), [변경한 계획 A1~S](../m7-r1-implementation-plan.md)를 따른다. 최종 Swift 전체 269개 집계 중 267개 통과/2개 skip(127.859초), 집중 36개 통과·Python 118개 통과/2개 skip(120개 실행), release 앱/helper build·ad-hoc/strict 서명·UI 직접 의존성 0·문서/맥락/공백 검사를 확인했다. 서비스 등록·실제 CLI/모바일 성공을 뜻하지 않는다.

기존 앱 UI/Codex/Claude 실행·개인 DB/JSON은 아직 새 엔진으로 전환하지 않았다. 자체 모바일/페어링·암호화 중계도 미구현이다. 다음은 A2 제공자 어댑터·구조화 승인/출력/복구 → A3 단일/병렬 UI·저장/앱 수명 전환이다. 앱 내부 구현에 기존 G0.5 인증서/live gate를 다시 적용하지 않는다. 후속 서비스 S의 서명/등록 gate·보류와 기존 결과는 보존하며 실제 CLI/모델·개인 데이터 전환·외부 서비스/비용·보안/계정 설정·commit/push/PR은 실행하지 않았다. 같은 checkout의 기존 미커밋 변경을 보존하고 병렬 agent/외부 AI 리뷰 없이 수행했다.

아래의 G1 보류/인증서 선행 문구는 당시 서비스 경로의 이력이다. 현재 앱 내부 방향과 실제 구현 범위는 위 최신 상태를 우선한다.

2026-10-24 최신 요청의 **P2 재검토와 허용된 다음 보완을 완료**했다. 새 checkout의 `.build` 부재로 lock/preflight 진입 실패, 최초 소유권 확인 뒤 교체된 디렉터리를 삭제 대상으로 수용하는 P2 2건을 합성 재현했다. 결과를 먼저 알린 뒤 기존 P2 범위에서 고정 회귀·최소 수정했다. 이번 Python 전체 120개 실행 중 118개 통과/2개 skip·Swift bootstrap/익명 drain 집중 19개 통과다. [최신 결과·모바일 상태](../m7-r1-g05-validation.md)를 따른다. 같은 checkout에서 순차 수행했고 기존 변경은 보존했다. 자체 모바일/중계/페어링(R2/R3)은 미구현이며 R1 G0/G0.5 기반만 있다. 인증서·실제 등록·G1 보류는 유지한다. 아래 전체 Swift/release 결과는 이전 작업의 검증이다.

2026-10-24 새 채팅에서 남은 **P2 F3~F7 수정·무등록 검증을 완료**했다. cleanup의 관측/기록/취소 오류와 해제를 분리하고, 현재 helper lifetime/실제 ACK 대응·atomic evidence/손상 원문 보존·부분 파일 제거 체크포인트·엄격한 응답 schema를 보완했다. 최신 전체 Python 116개 중 114개 통과/2개 skip, Swift 252개 집계 중 250개 통과/2개 skip·실패 0을 확인했다. release/문서/종료 확인과 실패 재현 세부는 [최신 G0.5 기록](../m7-r1-g05-validation.md)을 따른다. 같은 checkout의 기존 변경을 보존했다. 실제 서비스 등록/해제·인증서 준비·G1 보류는 유지하며 다음 live 단계는 사용자 재개 요청 이후다. 아래 P1 및 인계 기록은 당시 이력이다.

2026-10-24 최신 구현 요청으로 controller 소유 프로세스의 timeout/중단 수거와 등록 응답 오류 뒤 cleanup 책임을 수정하고, 같은 fixture를 사용하는 실제 익명 XPC drain 시험을 추가했다. 실패 재현→수정 후 집중 검증과 최종 전체 Swift 250개 통과/2개 skip(집계 252)·Python 83개 통과/2개 skip(85개 실행), release fixture/앱/helper 빌드를 확인했다. [최신 G0.5 기록](../m7-r1-g05-validation.md)에 범위를 구분했다. 소유 child 수거 단언·전용 label/시험 프로세스·spike 파일 부재를 확인했다. 실제 서비스 등록·인증서 준비·G1 보류는 유지하고, 아래 ‘보완 미구현’은 이전 검토 시점이다.

2026-10-24 추가 요청으로 인증서 없이 가능한 G0.5 검증 범위를 [정본](../m7-r1-g05-validation.md)에 정리하고, 새 채팅 두 개에서 독립 작업을 병렬 완료했다. [최종 회귀](../m7-r1-g05-offline-regression.md)는 Swift 247개 통과/2개 skip·Python 73개 통과/2개 skip·실패 0이다. [harness 검토](../m7-r1-g05-offline-audit.md)는 모의 관찰 50건에서 P1 2건/P2 5건의 보완점을 기록했다. 우선 후보는 controller timeout 수거와 등록 응답 오류 시 cleanup 보장, 이후 익명 XPC drain 시험 seam이다. 수정 구현은 하지 않았으며 공유 소스/테스트를 보존하고 보고서만 추가했다. 실제 서비스 등록과 G1 보류는 유지한다.

2026-10-24 사용자 선택: **인증서 준비를 지금 보류한다.** 이에 의존하는 G0.5 실제 등록/재등록·drain ACK 검증도 사용자의 재개 요청 전까지 보류한다. 현재 수정사항·검증 결과를 보존하고 G1로 넘어가지 않는다.

2026-10-24 G0.5 후속 수정: 기존 Apple 발급 identity의 서명 사전 검사, 명시 rg 경로/자식 PATH·누락 실패, client drain ACK 단언을 추가했다.
실제 bundled rg 경로의 로컬 탐색 성공과 누락/상대 경로 실패를 확인했다. **유효 코드 서명 identity 0개로 실제 LaunchAgent 재등록·수정 drain ACK는 미실행이며 G0.5 gate는 미통과다.**
실제 prepare는 등록 전에 실패했고 새 시험 root/번들 생성 0·정확한 label/시험 프로세스 부재를 확인했다. 사용자의 Apple Development identity 준비가 다음 필수 단계다. [최신 근거·재개 명령](../m7-r1-g05-validation.md)을 따른다.
이번 전체 Swift 248개 통과 뒤 FIFO 보완의 최신 집중 22개 통과, Python 75개 실행/2개 skip, 최신 release 빌드·서명 검사를 확인했다. 최종 전체 249개 또는 실제 drain ACK 통과로 확대하지 않는다.
전용 등록/합성 검증/해제는 최신 요청에 계속 포함한다. 신규 인증서 발급·계정/신뢰 설정 변경은 자동 수행하지 않았다. G1 이후·모델 호출·개인 데이터 전환·보안 우회·commit/push/PR은 하지 않는다.

2026-10-22 G0.5 전용 합성 등록·서명·환경 시험을 2회 수행하고 모두 해제·정리했다. **G0.5 gate는 미통과이며 G1 이후를 보류한다.**
1차에서 프로세스 간 양방향 서명·UID 비교·다른 client/앱 재빌드 거절·true 실행을 확인했으나 drain ACK가 유실됐다.
응답 순서를 수정한 2차는 register/status `enabled` 이후 OS `Launch Constraint Violation`으로 helper 기동 자체가 차단됐다. 이 환경의 ad-hoc 재등록 안정성은 미확정이다.
git/node 탐색 성공·rg 부재, Swift 전체 245개 통과·Python 68개 실행/2개 skip을 확인했다. 마지막 서명·검증과 세부 미실행은 [G0.5 실제 결과](../m7-r1-g05-validation.md)를 따른다.
두 실행 모두 unregister `notRegistered`·label/프로세스 잔존 0·전용 root/번들 제거를 확인했다. BTM의 과거 항목/OS 진단 기록을 초기화하지 않았다.
기존 앱/개인 저장소·DB·M1~M6/G0 변경을 보존했고 모델 호출·설정 변경·commit/push/PR 없이 이번 G0.5 범위에서 멈춘다. 아래 인계 전 상태는 과거 이력이다.

2026-10-22 사용자 후속 요청 “좋아 다음 작업 이어서 해줘. 새 세션 필요하면 열도”에 따라 **G0.5 합성 등록·서명·환경 spike**를 다음 작업으로 진행한다.
직전 결과에서 안내하고 [G0 기록](../m7-r1-g0-validation.md#미실행과-다음-단계)에 준비한 전용 시험 등록/해제 범위의 진행 승인이다. OS의 별도 사용자 허용은 직접 선택해야 한다.
긴 G0 구현 세션의 작업 경계에서 같은 checkout의 새 채팅으로 인계한다. 이 시점에는 G0.5 코드/등록 실행은 아직 없으며 원 채팅은 인계 문서 저장 후 구현을 멈춘다.
아래 G0.5 승인 전 표기는 당시 이력이며, 최신 인계의 허용 범위와 제한을 우선한다.

2026-10-22 후속 요청의 **M7-R1 G0 무모델 실행 기반**을 같은 checkout에 구현했다.
RuntimeHost/최소 coordinator·동일 프로세스 익명 XPC·단일 writer·C launcher readiness/GO·합성 stdio/PTY를 추가했다.
기준선 Swift 227개, 새 집중 테스트 15개, 최종 순차 전체 242개 통과(실제 구독 2개 skip). [G0 실제 결과·범위](../m7-r1-g0-validation.md)를 따른다.
서비스 단독/release 앱 build·helper/앱 서명·직접 UI 의존성 제외와 shell/ctx/공백 검사를 통과했다.
앱 실행·개인 저장소/DB는 전환하지 않았다. G0.5 등록/서명/환경 spike는 별도 승인 전이며 G1 이후 이전·모델 호출도 미착수다.
아래 구현 미승인/보류·새 세션 인계 표기는 당시 이력이다.

2026-10-22 사용자 요청으로 [M7-R1 상세 설계](../m7-r1-runtime-design.md)와 [실행 계획](../m7-r1-implementation-plan.md)을 작성했다.
R0 실기·합성 13개·고정 버전 대조군·Orca 정적 분석을 구분하며 LaunchAgent/XPC·단일 소유권·세대/승인·journal/UNKNOWN·기존 앱 전환·등록/rollback·G0~G6 gate를 구체화했다.
사용자의 문서 전송 승인 뒤 로컬 Claude 1턴 검토를 완료하고 Bridge completed/원문을 확인했다. 판정은 revise, P1 4건·P2 4건을 판단해 설계/계획을 보완했다. [검토·반영 기록](../m7-r1-claude-review.md)을 따르며 수정본 재검토/구현 승인을 뜻하지 않는다.
G0.5 조기 등록 spike·writer actor 내부 최종 검사·민감 출력 purge/백업 제외·고아/legacy 감지·G4a/b 분리를 추가했다. 제품 구현·서비스 설치·R1 CLI 실기·commit/push/PR은 하지 않았다.

2026-10-22 M7-R0 후속으로 무모델 합성 transport 13개와 Codex 0.163.0·Claude 2.1.306 대조군 각 1턴을 확인했다.
정확한 응답·정상 종료·실행 전후/최종 지문 일치와 소유 CLI/probe/caffeinate 종료를 확인했다. 제품 코드는 수정하지 않았다.
사용자가 Orca 코드 분석을 제안해 재잠금 요청을 취소했고 잠금 후 반복은 미실행으로 남겼다. 지금 Mac/휴대폰 조작은 필요 없다.
Orca 고정 소스/테스트 18개에서 중복 claim·현재 세대·journal receipt·UNKNOWN·재접속/attach 처리를 대조했다. 소스는 1.4.214, 설치 앱은 1.4.224이며 외부 테스트는 실행하지 않았다.
합성 guard·정적 분석을 제품 E2E 방어 성공으로 확대하지 않는다. 기존 1차 실기와 함께 R1 상세 설계의 입력으로 사용하며 구현은 계속 보류한다. [후속 근거](../m7-r0-validation-results.md#2026-10-22-후속--합성-승인-검증과-고정-버전-반복).

2026-10-21~22 사용자 요청의 M7-R0 1차 핵심 실기를 종료했다. 제품 구현은 하지 않았다.
잠금 확인 뒤 두 원본 CLI의 새 프로세스/세션·실제 승인 거절/1회 허용·정확한 ID 재개와 모바일 30초 단절 후 출력 복구를 각각 1회 확인했다.
사용자는 마지막 응답까지 Mac 잠금 유지·로컬 입력 미사용을 확인했다. 기존 Orca가 부모/transport로 남아 있어 서비스 독립성은 미검증이다.
Orca 모바일 직접 Claude 시작과 Codex 모바일 셸 명령 시작도 확인했다. Codex 에이전트 선택 메뉴는 미확인, 기본 Claude bypass는 승인 근거에서 제외했다.
실행 도중 재부팅/임시 root 유실·CLI 버전 차이·빈 승인 입력을 성공으로 합치지 않았다. 소유 CLI/probe와 임시 caffeinate 종료를 확인했다.
[R0 결과·한계·후속](../m7-r0-validation-results.md)을 따른다. 늦은/중복 승인·고정 버전 추가 반복이 남아 전체 R0 체크는 열어 둔다.
아래 문서 승인 시점 상태는 과거 이력이다. R1~R4 구현은 아직 승인/착수하지 않았다.

2026-10-21 모바일 원격 작업 설계와 M7-R0~R4 로드맵을 사용자 승인으로 문서 반영했다.
한 번 연결한 휴대폰의 LTE/5G 새 세션·양방향 리뷰/수정·다른 제공자 구현 인계·로그인 후 잠긴 Mac 실행이 목표다.
Mac 사용자 실행 서비스/암호화 중계/기기 grant를 분리한다. [설계/조사](../remote-access-design.md), [R0 실행 계획](../remote-access-validation-plan.md)을 따른다.
당시 승인은 문서/계획만이었고, 당시 작업에서는 구현·probe/실제 구독 호출·잠금/휴대폰 조작·서비스 설치를 하지 않았다.
다음 신규 실행 후보는 Orca 기준선과 독립 CLI/PTY를 구분하는 R0다. 기존 M5/M6 후속·M4 사람 가치·M0 배포 인증은 별도로 유지한다.
이번 문서 검증은 shell 구문·ctx 상태·diff 공백과 9개 문서의 내부 링크 143개/코드 fence 검사를 통과했다.
Swift/Python 테스트·앱 빌드·실제 CLI/모바일 검증은 이번 원격 문서 작업에서 실행하지 않았다.

2026-10-18 사용자 승인으로 M1 로컬 CLI 실행·검토를 구현했다. Codex app-server의 앱 승인과 Claude 원본 CLI 터미널을 연결했다.
작업/실행/정확한 세션 ID·실행 전/현재 Git 변경을 보존하며 중단·명시적 재개·결과 미확인 복구를 제공한다.
두 제공자의 실제 구독 합성 시작/재개와 Claude `.app` 승인/중단을 확인했다. [M1 구현·검증·제한](../m1-implementation.md)을 따른다.
기존 구독 확인 없이 실행하지 않으며 API 과금 경로로 자동 전환하지 않는다.
2026-10-20 M2의 양방향 구현→검토→원래 세션 수정과 자동 맥락 구성을 구현했다.
Claude 구현·수정은 기존 CLAUDE.md·skills·MCP·hooks를 사용하고, 검토는 읽기 전용/도구 제한을 적용한다.
[M2 계약·검증·제한](../m2-implementation.md)을 따른다.
M3의 응답 기반 경험 초안·사용자 확인/수정·같은 프로젝트 다음 작업의 조건부 재사용을 구현했다.
별도 요약 호출 없이 출처를 연결하고 제안/제외·도움 여부·판단 수정을 작업 안에서 제공한다.
Swift 168개·Python 63개 통과/2개 skip·release 앱과 합성 Claude→Codex 초안/재사용 흐름을 확인했다.
[M3 계약·검증·제한](../m3-implementation.md)을 따르며 실제 성장/대체 가치(M4)와 유료 배포 인증은 별도다.
2026-10-20~21 M4 1차로 작은 실제 코드 프로젝트의 구현→검토→수정과 다음 작업 경험 전달을 앱에서 점검했다.
검토 응답 전달 누락·결과 가독성·출처 왕복 입력 유실·재시작 뒤 프로젝트 재입력을 개선했다.
최종 Swift 177개·Python 63개 통과/2개 skip·release 앱/서명과 작은 프로젝트 16개 테스트 독립 통과를 확인했다.
[M4 관찰·검증·남은 사용자 검증](../m4-validation.md)을 따른다. 에이전트 조작 파일럿이며 실제 사람의 부담/성장·대체 가치는 미완료다.
배포 판단은 [M0 조건](../m0-runtime-validation.md)을 따른다.
2026-10-21 사용자 승인으로 M5 worktree 격리·Codex/Claude 병렬 실행·별도 통합 검토를 구현했다.
작업별 세션/승인/경험 저장소, 확인한 결과의 불변 patch, 충돌 수동 해결, 통합 취소/새 공간 복구를 연결했다.
최종 Swift 202개·Python 63개 통과/2개 skip·release 앱 빌드/서명 검증 통과.
원본 자동 반영·commit·공간 삭제는 하지 않는다. [M5 계약·검증·제한](../m5-implementation.md)을 따른다.
네이티브 화면/실제 구독 병렬 검증은 Mac 잠금으로 미완료다. M4 사람 사용 검증을 대체하지 않는다.
2026-10-21 UI 비교·Claude 제안 교차 검토 후 M6-A 상태/다음 행동·비활성 이유·Claude 단일 입력/종료 확인·통합 재구성 진입점을 구현했다.
Swift 1차 207개·로컬 후속 검토 보완 208개 통과. Python 1차 63개 통과/2개 skip·release 앱 빌드/서명 검증 통과.
[M6-A 계약·검증·남은 화면 확인](../m6a-implementation.md)을 따른다. 당시 보류했던 화면 검증은 후속 사용자 요청으로 해제해 U1/U2 합성 화면을 확인했다. 전체 실제 구독/사람 사용 검증은 남아 있다.
로컬 후속 검토에서 이전 PID에 의한 통합 검토 무반응을 수정했다.
2026-10-21 로컬 Claude가 Cross Review Bridge 요청 `20efafdb-02aa-43de-a281-2667062bf87f`를 완료했다. 별도 소스 첨부 CLI 호출은 실행하지 않았다.
Claude는 Swift 208개 통과를 보고했으며 F1(Medium)·F2~F5(Low 범주)와 미검증 U1/U2를 제시했다. 이는 리뷰 보고이며 재현·수정 완료가 아니다.

### Claude M6-A 로컬 피드백 반영 — 2026-10-21

- 새 세션에서 위 Bridge 요청의 `completed` 상태와 `claude-code-local` 원문을 직접 확인했다. 새 모델 호출·소스 외부 전송 없이 로컬 코드만 수정했다.
- F1: 선택 작업의 모든 실행 PID로 재개·검토를 차단하고 단일/병렬 화면에 이유를 연결했다. F2: 명시적 변경 갱신은 실행이 없는 최신 기록에만 허용하고 수집 중 새 실행·통합을 막는다. 과거 `after` 근거는 보존한다.
- F3: 세션 ID·실행 제한을 반영해 재개 안내를 분기한다. F4: 복구한 저장 오류의 원인/표시 문구만 해제하며 이후 일반 실행 오류는 유지한다. F5: 병렬 기록 재읽기 버튼은 저장 기록 문제에만 표시한다.
- F1~F4의 실패→통과 회귀 재현과 병렬 PID 안내를 포함한 새 테스트 8개를 추가했다. 최종 `swift test` 216개 통과. 실제 구독 테스트는 기본 비활성이다. Python은 수정 범위 밖이어서 재실행하지 않았다.
- release 최종 빌드/서명과 맥락 검증 결과는 [M6-A 결과](../m6a-implementation.md)를 따른다. U1(이전 통합 검토 접근)·U2(PID 재사용/권한)는 backlog에 남겼으며 네이티브 재현은 하지 않았다.
- 기존 M1~M6 미커밋 변경은 보존했다. commit/push/PR/배포·DB migration·계정/전역 설정 변경은 없다. 이 단계 당시 화면 검증은 사용자 요청으로 보류했다.
- Swift/Git fixture는 `env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all swift test`, release는 같은 env의 `bash scripts/build-macos.sh`를 사용한다. 샌드박스 안 첫 Swift 시도는 기본 컴파일 캐시 쓰기 권한으로 중단되어 승인된 로컬 실행으로 검증했다.

### U1/U2 코드·화면 후속 — 2026-10-21

- U1은 재구성 뒤 이전 검토 접근 경로가 없음을 확인해 보존 경로에서 읽기 전용 기록 창을 연결했다. 응답·로그·저장된 Git 변경을 열며 손상/빈 기록과 출처 불일치를 처리한다.
- U2는 선택 JSON 시작 시각으로 PID 재사용을 구분하고 EPERM/식별 실패를 차단한다. 기존 JSON은 호환하며 시작 정보 없는 생존 PID는 보수적으로 막는다. PID와 ‘이전 PID 다시 확인’을 표시하며 자동 종료·기록 삭제·강제 해제는 하지 않는다.
- 새 회귀 6개와 기존 CLI 시작 시 식별 정보 보존을 검증했다. 최종 Swift 순차 222개·release 빌드/서명 통과. 병렬 전체의 기존 burst 테스트 1회 timeout과 단독 통과를 구분하며 [M6-A U1/U2 결과·한계](../m6a-implementation.md)를 따른다.
- 사용자가 화면 검증 보류를 해제했다. 개인 DB와 분리한 합성 임시 저장소에서 이전 검토 응답/당시 diff 열람, 생존 PID 차단, 시작 시각 불일치 시 오차단 해제, 합성 프로세스 종료 후 재확인을 실제 UI로 확인했다. 실제 구독의 전체 병렬 흐름·1280×800·사람 사용 검증은 미완료다.
- 첫 전체 실행에서 기존 fixture가 PID만 교체하고 시작 정보는 유지해 새 경계가 PID 재사용으로 판정했다. 이 실패 경로에서 실제 Codex의 합성 통합 검토 turn이 1회 시작되고 중단된 것을 로컬 메타데이터로 확인했다. fixture의 PID/시작 정보를 맞추고 관련 부정 테스트 CLI를 가짜 경로로 고정했다. 이를 의도한 실제 구독 검증으로 계산하지 않는다.
- commit/push/PR/배포·DB migration·새 의존성·계정/전역 설정 변경은 없다. 기존 미커밋 변경을 보존했다.

P1 수집 검증 도구와 D1a/D1b SwiftUI·SQLite 로컬 앱이 구현돼 있다. Codex·Claude Code JSONL 가져오기,
추출 텍스트 검색·연속 읽기·긴 메시지 전체 펼침·해시 검증 원문 이동·재시작 복원이 가능하다.
v1 원문을 보존하는 v2 migration과 리비전 선택·색인 실패 복구를 검증했다.
2026-10-07 당시 Swift 119개(화면 모델 7개 포함)/Python OS·helper 통합 포함 65개 및 release 빌드 통과.
D1a는 `fd0ab12`에 커밋했고, D1b의 [계약·결과](../claude-source-contract.md)를 추가했다.
D1b의 네이티브 화면 확인은 Mac 잠금으로 보류 중이다.
회고 분석·Ploc 로그인/저장·실제 원본 UI 대조·제품 가치 확인은 미완료다.

## Active Tasks

### M7 앱 내부 엔진 — 2026-10-25

A1/A2와 [A3 단일 작업 합성 UI](../m7-a3-workspace-validation.md)를 구현/검증했다. 개인 저장소/일반 앱 모드는 유지한다. 다음은 병렬 group/lane/integration 정본·multi-store import/rollback·고수준 wire/XPC·출력 purge/총 예산이며 아래 최신 인계를 따른다.

### 새 채팅 인계 — G0.5 남은 P2 (2026-10-24)

이 인계는 수신 채팅에서 F3~F7 구현과 검증을 마쳤다. 최신 결과는 Current State와 [검증 정본](../m7-r1-g05-validation.md)을 따른다. 아래는 인계 당시 요청/제약이다.

- 최신 사용자 요청: “남은 P2도 새 채팅에서 이어서 수정하고 검증해줘. cleanup의 관측·기록 오류와 이전 helper ACK 재사용 문제부터 진행해줘.” F3/F4를 우선하고 F5/F6/F7은 이미 보완된 부분을 현재 코드로 확인하며 순차 처리한다.
- 정본: [무등록 감사 F3~F7](../m7-r1-g05-offline-audit.md), [P1/익명 XPC 최신 구현·검증](../m7-r1-g05-validation.md). 주 대상은 `tools/runtime_spike.py`, `tests/test_runtime_spike.py`; helper 세대 식별에 필요할 때만 `tests/fixtures/runtime/spike/SpikeMain.swift`와 해당 시험을 최소 수정한다. 감사 행 번호는 이전 버전이므로 현재 코드로 재확인한다.
- F3: 소유권을 검증한 전용 시험에서 관측/로그/취소 오류가 확인 가능한 해제 시도를 건너뛰지 않도록 단계별 결과를 모은다. F4: ACK를 현재 helper lifetime에 대응시키고 다른 root·같은 root 이전 helper·실패/재시도/중복 ACK를 구분한다. 실제 OS 호출은 mock이며 기존의 사용자 승인 대기는 보존한다.
- 이어서 F5 손상 evidence/나머지 오류 보존, F6 안전한 부분 제거 재시도, F7 응답 schema 나머지를 작은 회귀 단위로 처리한다. 이미 수정한 primary/cleanup 오류 group·ready Bool 검사를 되돌리지 않는다. 경로/소유권 검증을 약화하거나 오래된 ACK를 성공 근거로 사용하지 않는다.
- 실기는 금지: 인증서/키체인/계정/신뢰 변경, 실제 register/unregister·spike prepare/run/cleanup·수동 bootstrap/보안 우회·G1·실제 CLI/모델·개인 DB/원문 전환·commit/push/PR. named requirement/UID·launcher/true allowlist·무등록 익명 XPC 경계 유지. 새 worktree/fork/병렬 agent를 만들지 않는다.
- 직전 실제 결과: Swift 집계 252개 중 250개 통과/2개 skip·Python 85개 중 83개 통과/2개 skip, release fixture/앱/helper·문서/공백 검사 통과. 전용 label/프로세스/spike 파일 부재 확인. 새 P2 변경 뒤 필요한 검증을 실제로 재실행하고 생성한 소유 child/FD/임시 파일만 정리한다.

### 새 세션 인계 — G0.5 서명·rg·drain 후속 (2026-10-24)

- 인계 수신 후 위 후속 수정을 완료했다. 아래는 인계 당시 조사 범위이며, 현재 차단 조건은 Apple 발급 identity 부재다. 새 인증서를 사용자가 준비한 뒤 전용 전체 실기 및 정리 후 재등록을 검증한다. 과거 내부 drain 기록·로컬 환경 진단을 실제 ACK 성공으로 계산하지 않는다.
- 최신 요청: “남은 G0.5 문제 이어서 해결해줘. 보안 설정 우회 없이 서명 문제와 rg 탐색을 해결하고 drain 응답까지 다시 검증해줘. 새 세션 필요하면 열어도 돼.” 조사만이 아니라 최소 수정·실제 재검증·시험 해제까지 요청한 것이다.
- 정본: [G0.5 실제 결과](../m7-r1-g05-validation.md), [실행 계획 Task 0.5](../m7-r1-implementation-plan.md#task-05--합성-등록서명환경-spike-g05-별도-설치-승인), [runtime 설계](../m7-r1-runtime-design.md), decisions/backlog. 코드·git status를 다시 읽고 같은 checkout의 M1~M6/G0/G0.5 미커밋 변경을 모두 보존한다. fork·worktree·병렬 agent·commit/push/PR은 만들지 않는다.
- 코드 위치: `Sources/PlocRuntime/RuntimeDevelopmentIdentity.swift`, `RuntimeLaunchEnvironment.swift`, `OwnedProcess.swift`; `tests/fixtures/runtime/spike/SpikeMain.swift`; `scripts/validate-runtime-local.sh`; `tools/runtime_spike.py`; `tests/PlocRuntimeTests/RuntimeSigningTests.swift`. 기존 앱/PlocRuntimeService의 실행 경로는 전환하지 않았다.
- 과거 관측: 첫 등록에서 별도 프로세스 양방향 requirement·UID 비교·서명/재빌드 거절·true 실행 성공, drain 내부 기록은 있으나 ACK 유실. 응답 전 listener.invalidate를 제거한 수정본은 2차 등록 `enabled` 뒤 helper가 OS Launch Constraint Violation으로 기동 거절되어 ACK 수정 검증은 미완료다. amfid ad-hoc/unknown certificate chain 진단과 launchd 17ms 종료를 확인했고 BTM cache의 정확한 원인은 미확정이다.
- 과거 rg: 명시 PATH에서 git/node=true, rg=false. agent가 쓰던 rg는 ChatGPT 앱 bundled 경로였다. shell rc/부모 PATH를 암묵적으로 상속하거나 개인 환경 전체를 dump하지 말고, 현재 설치 경로·실제 실행 파일을 다시 조사해 명시적 탐색/설정과 누락 실패를 검증한다. 새 설치·계정/신뢰 설정 변경이 필요하면 먼저 구체안을 준비한다.
- 서명: 공식 문서·SDK·현재 로컬 코드와 진단을 근거로 원인을 좁힌다. 기존 사용 가능한 서명 방식의 적용을 검토하되 인증서/개인키를 출력·복제·외부 전송하지 않는다. BTM reset, SIP/Gatekeeper 해제, label 교체나 수동 bootstrap으로 차단을 우회하지 않는다. 새 인증서 발급·계정/전역 신뢰 설정 변경이 불가피하면 필요한 사용자 조치만 구체적으로 요청한다.
- 재검증: `.build/PlocRuntimeSpike.app`, 기존 `dev.nemory.ploc-desktop.runtime-spike` label, 새 0700 UUID 임시 root, 합성 launcher와 `/usr/bin/true` 경계를 유지한다. 수정 코드·해제 수단을 먼저 준비한 뒤 register/status/실제 handshake/거절/재빌드/drain ACK/unregister를 확인한다. requiresApproval은 사용자가 직접 선택한다. 내부 drain 기록만으로 ACK 수신을 주장하지 않는다.
- 마무리: 소유 child 수거·unregister·label/PID 소멸·해당 시험 파일 정리와 실패/미실행을 구분한다. 서비스 및 OS의 과거 BTM/진단 기록을 삭제한 것으로 과장하지 않는다. G0.5 결과 뒤 멈추고 G1을 자동 시작하지 않는다.
- 과거 검증(2026-10-22): 전체 Swift 245개, 최신 집중 18개 통과; Python 68개 실행/2개 skip; release 앱/helper 서명·shell/ctx/공백·문서 8개/링크 164개 검사 통과. 당시 label/관측 PID/runtime 프로세스 0·전용 root 3개/번들/비교 빌드 제거. 현재 상태/테스트로 재사용하지 말고 필요 범위에서 새로 확인한다.
- 로컬 근거가 남아 있으면 `.build/runtime-spike-evidence.json`, `/private/tmp/ploc-g05-run.log`, `ploc-g05-run-2.log`, `ploc-g05-startup-failure.log`를 읽는다. 임시 로그 유실은 재현 근거 부재로 기록하며 다른 앱/서비스를 변경하지 않는다.

### M7-R1 G0.5 결과 — 2026-10-22

- 전용 시험 코드·빌드/관리 harness·서명/환경 회귀를 추가했다. [검증 기록](../m7-r1-g05-validation.md)에 성공한 하위 검사, drain ACK 실패, OS 서명 기동 차단과 정리를 분리했다.
- 다음 선행 작업: ad-hoc 재빌드/재등록의 OS 제약과 안정적인 서명 방식 검토, 의존 도구 rg 탐색 정책 결정. 현재 gate를 PASS로 바꾸거나 G1로 넘어가지 않는다.
- 수정된 drain ACK·requiresApproval·다른 OS 사용자·실제 CLI/TCC/잠금은 미검증이다. 기존 체크박스/계획을 실제 결과로 대체하지 않는다.

### 새 세션 인계 — M7-R1 G0.5 합성 등록·서명·환경 (2026-10-22)

- 최신 요청: 다음 작업을 이어서 수행하고 필요하면 새 세션을 열 것. 앞서 안내한 G0.5를 진행하며 같은 checkout을 사용한다. 문서 승인만으로 되돌려 다시 묻지 않는다. 실제 OS requiresApproval이 나오면 사용자의 직접 설정 선택을 요청하고 우회하지 않는다.
- 정본: 이 문서, decisions/backlog, [G0 구현·실제 검증](../m7-r1-g0-validation.md), [실행 계획 Task 0.5](../m7-r1-implementation-plan.md#task-05--합성-등록서명환경-spike-g05-별도-설치-승인), [R1 설계](../m7-r1-runtime-design.md), [Claude 1차 검토/반영](../m7-r1-claude-review.md). 수정본 Claude 재검토는 하지 않았다.
- `superpowers:executing-plans`로 조사 → 구현 → 검증 → 해제/정리한다. 기존 M1~M6/G0와 문서 미커밋 변경을 보존하고 git status/코드를 직접 확인한다. 새 worktree/fork/병렬 agent·commit/push/PR은 하지 않는다.
- G0의 실제 결과: baseline 227개, 집중 15개, 최종 순차 전체 Swift 242개 통과/실제 구독 2개 skip. 서비스 단독/release 앱 빌드·helper/앱 서명·UI 직접 의존성 제외·C 엄격 구문·shell/ctx/공백·문서 9개/링크 195개 검사를 통과했다. 마지막 launcher/parent fixture/service 잔존 0. 이는 새 G0.5 결과가 아니다.
- G0 소스: `Sources/PlocRuntimeProtocol`, `PlocRuntime`, `PlocRuntimeService`, `PlocProcessSupport`, `PlocPTYLauncher`, `tests/PlocRuntimeTests`, `tests/fixtures/runtime-parent`. G0 listener는 동일 PID 익명 전용이며 주입 서명 정책은 실제 서명 검증이 아니다. production 우회로 재사용하지 않는다.
- 허용 시험: `.build/PlocRuntimeSpike.app`, `dev.nemory.ploc-desktop.runtime-spike` label, 매회 새 `/private/tmp/ploc-runtime-spike-<UUID>`, `/usr/bin/true`만 실행하는 합성 helper. `SMAppService.agent(plistName:)` register/status/handshake/unregister와 별도 client/helper의 양방향 실제 requirement·UID·다른 cdhash/identifier·재빌드 거절을 확인한다. 번들 자체의 변조 보호나 출시 인증 성공으로 과장하지 않는다.
- child 환경은 기존 허용 목록과 명시 PATH로 구성한다. shell rc/모델/API key/provider override 전달 0, git/rg/node 탐색 성공·실패를 확인하고 환경 값/개인 경로 전체를 공유 문서에 dump하지 않는다. 기존 CommandExecutionPolicy/명시 합성 allowlist와 실제 CLI fallback 차단을 유지한다.
- 종료: 신규 접수 중단 → 소유 child 수거 → 해당 SMAppService unregister → 등록 상태/label/소유 PID 소멸 확인 → 해당 시험 root/번들만 정리. unregister 실패·권한/플랫폼 한계는 실제 결과로 보고하고 잔존 등록을 성공으로 감추지 않는다. 다른 label/앱/계정 설정을 건드리지 않는다.
- 승인 밖: G1 이후 대규모 이전·개인 DB/저장소 전환·실제 Codex/Claude 모델 호출·전역 계정 설정·Mac 잠금/휴대폰 조작·새 외부 의존성·배포. G0.5 결과를 정리한 뒤 멈춘다.

### M7-R1 G0 구현·검증 — 2026-10-22

- [구현/검증 기록](../m7-r1-g0-validation.md): v1/1 MiB/handshake 경계·주입 UID/서명 거절·XPC 왕복·동일/다른 프로세스 writer 충돌을 확인했다.
- stdio/PTY 모두 GO 전 효과 0, 실제 부모 SIGKILL 전 GO 미전달 때 효과 0·launcher 소멸을 확인했다. 전용 PGID·PID 시작 시각·boot ID, timeout/exec 실패·FD 상속/반복 수거도 검사했다.
- 서비스는 `bootstrapOnly` health/handshake 진단만 제공한다. 후속 기능은 notReady/unsupported이며 성공 receipt를 반환하지 않는다. 익명 listener의 실제 프로세스 간 서명 검증이나 LaunchAgent 실행 성공을 주장하지 않는다.
- 기존 미커밋 M1~M6 작업을 보존했다. 실제 CLI·원문/DB·계정 설정·서비스 등록·commit/push/PR은 실행하지 않았다.
- 다음은 G0.5 별도 설치 승인이다. 전용 spike label/번들·임시 root·drain/unregister/잔존 확인 제안은 G0 기록에 준비했다. 승인 전 G1~G4 확장도 보류한다.

### 새 세션 인계 — M7-R1 G0 구현·검증 (2026-10-22)

- 최신 사용자 요청: “좋아 다음 단계 해줘”. 직전 안내의 다음 단계인 [실행 계획 Task 0](../m7-r1-implementation-plan.md#4-task-0--로컬-실행-기반-최소-검증-g0)을 구현하고 검증한다. 승인된 작업을 다시 묻지 않는다.
- 읽을 정본: 이 문서·decisions·backlog, [R1 상세 설계](../m7-r1-runtime-design.md), [실행 계획](../m7-r1-implementation-plan.md), [Claude 검토·반영 기록](../m7-r1-claude-review.md). Claude 판정은 revise였고 지적을 반영한 수정본의 재검토는 하지 않았다.
- 같은 `/Users/hyun/dev/ploc-desktop` checkout의 기존 M1~M6 및 문서 미커밋 변경을 모두 보존한다. 원 채팅은 인계 뒤 파일 수정/실험을 멈춘다. 새 worktree/fork·기존 변경 되돌리기·commit/push/PR은 하지 않는다.
- `superpowers:executing-plans`로 G0만 순서대로 수행한다. 먼저 Package/build·CLI 실행 정책·lock·테스트 패턴을 읽고 baseline 순차 Swift 테스트를 실행한다. SwiftTerm 1.20.0은 이미 있는 의존성이며 새 외부 의존성을 추가하지 않는다.
- 구현 범위: runtime 계약/RuntimeHost·최소 coordinator·service handshake/health·동일 프로세스 익명 XPC·단일 writer 경계·작은 C launcher와 OwnedProcess의 readiness/GO gate·합성 stdio/PTY tests. 미구현 후속 동작은 unsupported/notReady로 명시하고 성공 receipt를 꾸미지 않는다. 현재 앱 실행 흐름·개인 저장소/DB는 전환하지 않는다.
- 실패 검증: 주입된 UID/서명 정책·protocol major·payload 한도 거절, 이중 writer 차단, GO 전 효과 0, 부모 종료/timeout 때 exec 0, 전용 PGID/PID 시작 정보·FD/자식 수거. 다른 프로세스의 실제 코드 서명/LaunchAgent 등록 성공은 G0.5이며 G0 합성 결과로 대신하지 않는다.
- 테스트는 `CommandExecutionPolicy`와 합성 실행 파일 allowlist를 유지한다. 실제 Codex/Claude로 fallback하지 않는다. 익명 XPC endpoint는 같은 프로세스 객체로만 전달하며 pipe 직렬화·Swift fork child의 Foundation 호출·private API를 사용하지 않는다.
- 검증: 기존 Git fixture 환경으로 `swift test --no-parallel`, 새 `RuntimeBootstrapTests`, `swift build --product PlocRuntimeService`, 서비스 `otool -L`의 AppKit/SwiftUI/SwiftTerm 직접 의존 제외. 변경에 맞는 앱 build/맥락 검사도 실행하고 실제 수·실패·미실행을 기록한다. 과거 Swift 222개 통과를 현재 결과로 복사하지 않는다.
- G0 완료 뒤 결과를 정리하고 멈춘다. G0.5의 합성 서비스 등록은 정확한 label/번들·해제 절차를 준비한 뒤 별도 설치 승인이 필요하다. G1~G4 확장·실제 모델 호출·계정/전역 설정 변경·Mac 잠금/휴대폰 조작·배포는 진행하지 않는다.
- 직전 문서 작업 검증: 8개 문서/로컬 링크 156개·fence/공백·민감 패턴, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check` 통과. 제품 테스트/앱 build는 문서 작업에서 재실행하지 않았다. 이번 인계에서도 G0 구현 완료를 주장하지 않는다.

### M7-R1 설계·실행 계획과 Claude 검토 — 2026-10-22

- 당시 사용자 요청은 상세 설계/실행 계획과 Claude 검토였다. 당시 제품 구현·서비스 설치·계정/전역 설정·commit/push/PR/배포는 승인되지 않았다. 후속 G0 요청은 위 최신 인계를 따른다.
- 같은 checkout의 기존 미커밋 변경을 보존하고 두 R1 문서를 작성했다. 현재 SwiftTerm 1.20.0·MainActor stdio·뷰 소유 PTY·JSON/lease 코드를 직접 대조했다.
- Bridge 요청 `2e2368b1-b410-413c-81aa-ee1aebd85abc`, target Claude, PLAN_AND_PROPOSAL. 자동 승인 검토가 인계 승인을 인정하지 않아 현재 사용자의 명시적 문서 전송 승인을 받은 뒤 제출했다.
- 승인된 첨부는 R1 두 문서와 공유용 R0 결과다. Bridge 파일 첨부의 12000자 제한을 확인해 subject에 두 문서 전문을 넣었다. 원시 개인 로그·세션/기기 ID·인증 파일은 전달하지 않는다.
- Claude CLI 2.1.306/도구 비활성/기존 구독 1턴으로 검토를 마쳤다. 실제 원문과 completed를 확인했고 중요 지적 8건의 판단/반영은 [검토 기록](../m7-r1-claude-review.md)에 보존했다. 다른 리뷰는 조작하지 않았다. 수정본의 Claude 재검토는 하지 않았다.
- 문서 8개/로컬 링크 156개·fence/공백·민감 패턴 검사와 shell/ctx/diff 검증 통과. 제품 변경이 없어 Swift/Python 제품 테스트·앱 build는 재실행하지 않았다.
- 후속 사용자 요청으로 G0 구현·검증을 진행한다. 이후는 조기 설치 승인 G0.5, G1~G6 순서다. 지금 Mac/휴대폰 조작이나 서비스 설치는 필요 없다.

### 새 세션 인계 — M7-R0 늦은·중복 승인과 고정 버전 반복 (2026-10-22)

- 최신 사용자 요청: “남은 M7-R0 검증도 마저 진행해줘. 늦은·중복 승인과 고정 버전 반복부터 확인하고, 제품 구현은 아직 하지 마. 다시 Mac을 잠그거나 휴대폰을 조작해야 할 때 알려줘.”
- 인계 수신 후 무모델 합성 13개·고정 버전 대조군 각 1턴과 Orca 소스 대조를 마쳤다. 사용자 피드백으로 재잠금 반복은 시작 전 보류했다. 아래 ‘아직 하지 않았다’는 인계 시점 이력이며 현재 결과는 문서 상단과 R0 결과를 따른다.
- 이전 실기·문서 작업이 길게 누적돼 AGENTS의 새 세션 선호에 따라 같은 checkout에서 이 요청을 인계한다. 이 원 세션은 인계 뒤 파일 수정/실험을 멈춘다. 이번 요청에서는 문서/작업 트리만 확인했고 새 probe·모델 호출·Mac 잠금·휴대폰 조작은 아직 하지 않았다.
- 읽을 정본: `docs/m7-r0-validation-results.md`, `docs/remote-access-validation-plan.md`, `docs/remote-access-design.md`, 이 문서/decisions/backlog. 1차 핵심 성공과 남은 전체 gate를 구분한다. 다른 테스트 CLI 경계 작업의 과거 인계와 이 실행 요청을 혼동하지 않는다.
- 제품 코드·서비스/중계 설치·계정/전역 설정·새 의존성·commit/push/PR/배포는 범위 밖이다. 기존 미커밋 변경을 모두 보존한다. probe/합성 근거는 저장소 밖 보호된 사용자 캐시에, 공유 결과/현황만 기존 문서에 남긴다.
- 기존 근거는 `~/Library/Caches/PlocRemoteR0/` 하위 전용 root의 manifest/evidence/probe에 있다. 인증 파일/Keychain/token은 읽거나 복제하지 않는다. 이전 실험은 소유 CLI/probe/caffeinate 종료까지 확인했고 사용자에게 평소 PC 사용을 허용했다. 지금 잠겼다고 가정하지 않는다.
- 1차 관측: 두 CLI 잠금 후 새 세션·실제 거절/1회 허용·정확한 ID 재개·출력 재접속 각 1회. Orca 직접 Claude 메뉴 시작, Codex 모바일 셸 명령 시작은 확인했지만 Codex 메뉴 경로는 미확인이다. Claude 기본 Orca launcher가 bypass였으므로 manual PTY 승인 시험과 구분한다.
- Codex request ID `0`이 서로 다른 프로세스에서 반복됐다. 늦은/중복/다른 연결 세대 입력의 차단·도구 부수효과를 먼저 합성 transport에서 검사하고, 실험 guard의 성공을 미구현 제품의 보안 검증으로 승격하지 않는다. Claude raw PTY의 과거 키를 새 승인에 재전송하지 않는다.
- 고정 버전은 현재 설치 경로/실제 실행 파일/버전/해시를 먼저 관찰해 선택하고 매 실행 전후 동일성을 확인한다. 전역 업그레이드/다운그레이드·자동 업데이트 설정 변경 없이 할 수 있는 방법을 택한다. 1차는 Codex 새 probe 메타 0.160.0→마지막 TUI 0.163.0, Claude 준비 2.1.304→manual 화면 2.1.306 차이가 있어 반복 근거로 부족했다.
- Orca 운용은 `orca-cli` 스킬의 버전 지침을 다시 확인하고 `/usr/local/bin/orca` 하나를 사용한다. 로컬 runtime 접근 EPERM은 sandbox 경계일 수 있으므로 앱 재시작 대신 승인된 로컬 CLI 실행으로 확인한다. handle/runtime은 재목록으로 검증하며 이전 handle에 입력을 재전송하지 않는다.
- 실행 흐름: 현재 상태/버전/계획 확인 → 무모델 합성 늦은·중복 승인 검증 → 고정 버전 합성 대조군/반복 준비 → 필요 시 사용자에게 Mac 잠금·LTE/5G·실제 승인 선택 안내 → 결과/세션/부수효과·정리 확인 → 기존 결과/로드맵 갱신. 실제 승인/폴더 신뢰는 사람이 수행하며 자동 yes는 보내지 않는다.

### 새 세션 인계 — 전체 테스트 CLI 경계와 burst timeout

- 사용자 요청: “테스트에서 실제 Codex·Claude가 다시 호출되지 않도록 전체 테스트의 CLI 경계를 점검하고, 병렬 실행에서 난 burst 테스트 timeout 원인도 확인해서 필요한 최소 수정과 검증까지 진행해줘.”
- 이전 구현·화면 검증이 누적돼 AGENTS의 새 세션 선호 규칙에 따라 이 작업 경계에서 인계한다. 원 세션은 인계 뒤 파일을 수정하지 않는다. 현재 요청에서는 문서/코드 검색만 했으며 제품·테스트 수정이나 테스트 실행은 하지 않았다.
- 현재 checkout의 대량 M1~M6/U1/U2 미커밋 변경을 모두 보존한다. 이전 이후 새로 발견된 `docs/remote-access-design.md`, `docs/remote-access-validation-plan.md`는 별도 기존 변경이므로 건드리지 않는다. commit/push/PR/배포·DB migration·계정/전역 설정 변경은 하지 않는다.
- 실제 CLI/모델 호출 금지: 일반·부정 테스트의 예상 밖 경로도 실제 실행 파일로 fallback하지 않도록 전체 Core/Desktop/Python/스크립트 경계를 먼저 감사한다. `LiveCLITests`는 `PLOC_M1_LIVE=1` opt-in suite지만 이것만으로 일반 테스트의 fallback을 막지 못한다. 이번에는 live opt-in을 실행하지 않는다.
- 시작점: `CLIConfiguration.executable`은 override가 없으면 PATH/사용자 설치 위치를 탐색한다. `AgentWorkspaceModel.init`은 UserDefaults의 CLI 경로도 읽는다. `ParallelWorkspaceModel.install`이 child를 만들고 경로를 전달한다. 직접 `CodexSession`/`CodexRPCConnection`/`ClaudeTerminalSession`/인증용 `BoundedCommand` 실행과 tests/tools/scripts도 함께 확인한다. 파일별 fake 경로 지정만 믿지 말고 실패/복원/재개 경로의 실행 차단을 회귀 검증한다.
- `codexKeepsBurstOutputWhenConsumerIsSlowerThanPipe`는 `tests/PlocDesktopTests/CodexSessionTests.swift:59` 부근. 가짜 Python CLI가 delta 500개를 0.0003초 간격으로 출력하고 MainActor의 `onOutput`에서 `Thread.sleep(0.002)`를 호출한다. `codexWait`는 5초 deadline이다. 병렬 MainActor 부하/대기 경쟁은 가설이며 아직 확정하지 않았다. `Sources/PlocDesktop/CodexRPCConnection.swift`의 AsyncThrowingStream/출력 budget/reader/종료 경로도 확인한다. 단순 timeout 증가·전체 직렬화로 원인 해결을 대신하지 않는다.
- 직전 실제 결과: 전체 순차 `swift test --no-parallel` 222개 통과(124초), 기본 병렬 전체의 기존 burst 1회 timeout, 단독 burst 통과, release 빌드/ad-hoc 서명/strict 검증 통과. 이번 요청의 새 검증 결과가 아니다. `/private/tmp/ploc-u1-u2-swift-serial.log`, `/private/tmp/ploc-u-burst-recheck.log`, `/private/tmp/ploc-u1-u2-release.log`에 이전 로그가 있다.
- 이전 실패 fixture가 PID만 교체하고 옛 시작 시각을 유지해 의도치 않은 실제 Codex 합성 통합 검토 turn이 1회 시작/중단됐다. 이후 fixture를 맞추고 관련 부정 테스트 3곳만 가짜 CLI로 고정했다. 전체 테스트 경계가 보장됐다는 뜻은 아니며 이를 이번 요청에서 해결한다. 자세한 경위는 `docs/m6a-implementation.md` U1/U2 후속을 따른다. 개인 원문·인증 파일·로그를 공유 문서에 복사하지 않는다.
- 실행 환경의 Git fixture 검증은 `env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all swift test`를 사용했다. sandbox 기본 Swift 시도는 compiler cache 권한으로 실패해 승인된 로컬 exec에서 검증했다. 새 검증은 CLI 차단 경계를 확보한 뒤 수행한다. 현재 화면 검증 보류는 해제돼 있으나 이번 범위의 우선순위는 CLI 안전 경계와 병렬 회귀다.

- [x] D1a: Codex 기록 로컬 검색·연속 읽기·불변 근거 이동. [실행 단위](../plan.md)의 순서와 검증 기준을 따른다.
- [x] D1b: Claude Code 단일 파일 실험 어댑터·공통 검색/원문·소스 구분·회귀 검증.
- [x] 제품 방향·순차 실행 MVP·M0~M5 로드맵 문서 반영.
- [x] M0 1차: 공식 조건·로컬 CLI·합성 구독 실행/승인/중단/재개 검증과 결과 기록.
- [x] M0 후속: Orca 공개 구현 대조, Claude 원본 CLI 호스팅 조건·Codex 배포 인증 경계 구분.
- [x] M1: 설치된 CLI/기존 구독, 순차 실행·승인·중단·정확한 세션 재개·Git 결과 검토·로컬 복구 구현.
- [ ] M1 후속 배포: 유료 배포 인증·외부 서명/공증·CLI 버전별 호환성·실제 사용 확대 검증.
- [x] M2: 자동 맥락 전달·양방향 읽기 전용 검토·원래 구현 세션 수정·전달 내역 보존.
- [x] M3: 경험 초안·확인/수정·조건부 재사용·포함 이유/제외·적용 피드백/당시 스냅샷 보존.
- [x] M4 1차: 작은 실제 코드 작업의 실행/검토/수정·초안 확인·조건부 전달과 사용 중 마찰 수정.
- [ ] M4 후속: 타인 사용의 가치·사람의 확인 부담·자발적 재사용/판단 변화 검증.
- [x] M5 구현: 작업별 worktree/세션/경험 분리·병렬 실행·확인된 patch 통합·충돌/중단 복구·독립 읽기 전용 검토.
- [ ] M5 후속: 실제 구독의 두 lane·탭 전환·개별 중단/재개·통합/검토 네이티브 검증. 구독 사용량을 쓰는 의도적 실행은 별도 확인한다.
- [x] M6-A 구현: 제공자별 상태 안내·다음 행동·비활성 이유·Claude 단일 입력/종료 확인·저장/통합 복구 진입점.
- [x] M6-A U1/U2: 이전 검토 기록 열람·프로세스 식별·PID 재확인 코드와 합성 네이티브 화면 확인.
- [ ] M6 후속: 전체 상태의 실제 화면/1280×800 조작·현재 UI와 저충실도 사용자 과제 비교. 공통 탐색 M6-B는 이 관찰로 범위를 결정한다.

- [x] M7 방향·상세 설계·Orca 조사 근거·R0~R4 로드맵과 잠긴 Mac 기술 검증 계획 문서 반영. 구현/실기 완료를 뜻하지 않는다.
- [x] M7-R0 1차 핵심 실기: 두 원본 CLI 잠금 후 새 세션·실제 거절/1회 허용·정확한 ID 재개·출력 재접속. [결과/한계](../m7-r0-validation-results.md).
- [x] M7-R0 후속 분석: 무모델 guard 13개·고정 버전 잠금 전 대조군 각 1턴·Orca 고정 소스/테스트 대조. 실제 제품 방어/외부 테스트 PASS를 뜻하지 않음.
- [ ] M7-R0 전체 실기 gate: 고정 버전 잠금 후 반복은 사용자 피드백으로 보류, Orca Codex 메뉴와 미확인 경계 유지. 코드로 해소할 수 없는 구체적인 환경 차이 때만 추가 실기를 요청.
- [ ] M7-R1~R4: R0 결과와 단계별 별도 승인 후 실행 서비스 분리·중계/페어링·모바일 전체 흐름·운영/배포 검증.
- [x] M7-R1 G0.5 시험 수행·해제: 전용 합성 시험 2회, 서명/환경 관측과 실제 실패 기록, unregister/label/PID/시험 파일 정리.
- [ ] M7-R1 G0.5 통과: ad-hoc 재등록의 Launch Constraint Violation, 수정된 drain ACK, rg 탐색 정책을 해소한 뒤 재판정.

## Next Actions

### 연결된 물리 Android G6 인계 — 2026-10-30

- 사용자 요청: “좋아. 일단 휴대폰 연결했어. 지금까지 작업은 커밋해두고, 핸드폰 연결이 필요한 검증들은 지금 수행해줘”. 같은 checkout의 HEAD와 git status를 직접 확인한다. 새 worktree/fork/중복 동시 수정은 하지 않는다. 원 채팅은 checkpoint commit 후 새 local/xhigh 채팅만 생성하고 구현을 멈춘다.
- [현재 구현/실기 한계](../m7-mobile-workspace-implementation.md), [계획 G6](../m7-mobile-workspace-implementation-plan.md), [Android 절차](../../mobile/android/README.md)와 실제 코드를 읽고 연결한 물리 기기를 명시 선택한다. `/Users/hyun/Library/Android/sdk/platform-tools/adb devices -l`은 sandbox에서5037 listener 차단으로 실패했고, 승인된 범위의 `require_escalated`에서는 기기1대/device를 확인했다. serial은 매번 직접 확인하고 repo에 기록하지 않는다.
- 기존 `mobile/android/scripts/verify-ui.py`와 `mobile/mac-pairing/scripts/verify-android.py`는 전용 emulator-only 방어가 있다. 물리 기기에 그대로 실행하거나 그 방어를 삭제하지 않는다. 물리 기기용 합성 검증을 안전하게 분리하고 기존 app data/Keystore/네트워크 설정을 보존한다. Ploc UI만 확인하고 휴대폰 다른 앱/카메라 원영상·광범위 logcat 수집은 하지 않는다. 실제 모델 호출은 금지한다.
- `--connected-synthetic` host/전용0700 temp와 같은 엔진의 합성 실행을 사용한다. adb reverse/loopback은 Keystore/USB 시험으로만 보고 실LAN 성공으로 세지 않는다. 실제 LAN이 막히거나 QR 물리 스캔/잠금 해제/OS 권한 수락처럼 사람이 해야 하는 부분만 구체적으로 요청하고, 가능한 독립 검증을 계속한다. Ploc APK update install은 이번 검증에 필요한 범위에서 허용되며 uninstall/pm clear/휴대폰 전역 설정 변경은 하지 않는다.
- 기존 검증 scratch `/private/tmp/ploc-connected.n6hDDd/{owner,pairing,ios,logs}`와 release bundle `owner/PlocDesktop.app`, PairingHost `pairing/arm64-apple-macosx/debug/PairingHost`가 있다. 새 검증 scratch도 분리한다. Swift 명령은 명시 --scratch-path, 전체는 --no-parallel. Android JBR/SDK와 기존 pinned dependency 유지. 이번 물리 검증의 결과/실패·원인/남은 G6를 기록하고, 추가 구현은 최소 수정·검증한다. 현재 로컬 커밋만 승인됐으며 push/PR/배포를 하지 않는다.

### 새 연결 공간 구현 이후 — 2026-10-30

- [구현 기록](../m7-mobile-workspace-implementation.md)의 실제 전체 회귀/release/loopback/문서 검증을 마쳤다. 기존50개 계획 항목은 G0~G5의 해당 구현·합성 근거로 갱신했다. 과거 계획 인계는 [계획 §14](../m7-mobile-workspace-implementation-plan.md#14-claude-검토-보완과-병렬-구현-계약)에 남긴다.
- 다음 제품 확인은 사용자 재개 후 **G6: 새 native Mac 등록·공유·창/Quit/QR 배치·Android 폰/Keystore/동일 LAN·허용한 CLI**다. 현재는 자동 진행하지 않는다. Android AAB/계정/배포·LTE/relay·잠자기·앱 종료 후 실행·여러 공간은 열린 후속 범위다.

### Android 마켓 출시 준비 검토 — 2026-10-29

- 코드·기존 APK·공식 정책의 [출시 준비 검토](../../mobile/android/IMPLEMENTATION.md#마켓-출시-준비-검토--2026-10-29)를 기록했다. **권고 순서는 일반 Mac 실제 작업/공유 권한 통합 → 단일 작업 조회·지원 응답 → 프로세스 종료 뒤 receipt 조회 복구 → Android AAB/서명·Mac 배포·개인정보/심사 경로 → 출시 전 검증**이다. 같은 LAN·Mac 실행/깨어 있음 범위의 첫 출시안이며 아직 확정/구현 승인이 아니다. LTE/푸시/계정/결제/서비스 등록은 선행 필수로 두지 않는다.
- 이번 읽기 검사에서 기존 debug APK target36·AndroidX native ELF PT_LOAD 16KiB·`zipalign -c -P 16 4` exit0을 확인했다. 최종 release/AAB·16KB 기기 실행·build/test/실기는 재실행하지 않았다. 현재 합성 host/일반 앱 legacy 경계·메모리 pending·앱 개인정보 링크 부재·심사자의 LAN/120초 QR 접근이 출시 전 공백이다. 계정별12명/14일 조건과 공식16KB 업데이트 차단일2027-02-01 등은 상세 검토의 공식 링크를 따른다.
- [REMOTE-026](decisions.md#remote-026-qr-추가-실기-보류와-android-마켓-출시-목표)의 이번 범위는 위 분석과 제안까지다. 기능 구현·빌드/CI 변경·외부 계정/서명 키·요금/게시를 실행하지 않았으며 보류 경계를 유지한다.
- 직전 남은 실제 폰 QR 속도·초점 A/B는 사용자 재개 전까지 보류다. 이를 출시 전 검증 면제로 바꾸지 않는다. 계정별 테스트 조건·현재 target API·네이티브 라이브러리 조건 등 변동 가능한 사실은 공식 Google/Android 문서와 실제 artifact를 근거로 구분한다.

### 모바일 UX 구현 이후 — 2026-10-29

- [상세 설계](../../mobile/android/UI_UX_IMPLEMENTATION.md)·[최신 실제 결과](../../mobile/android/IMPLEMENTATION.md#모바일-ux-상세-설계구현합성-검증--2026-10-29)를 기준으로 사용자 직접 조작의 실제 폰 카메라/동일 Wi-Fi 구간 시간, AUTO/CONTINUOUS10회씩 비교, 권한/취소·만료/회전·TalkBack 음성 순서를 확인한다. Compose·전경 갱신·스캔 계측 구현과 합성 검증은 마쳤다.
- 원본 PNG·loopback 기준은 실제 휴대폰 성능/개선 효과와 구분한다. 시험용 호스트·키/QR·전용 AVD는 정리됐다. 새 실기에는 새0700 합성 저장소/QR이 필요하다. 인증/승인·receipt, 기존 checkout·폰 화면 읽기 거부와 모델/개인 프로젝트·서비스/비용/Git 보류를 유지한다.

### Android 실기 이후 — 2026-10-28

- [최신 구현/검증](../../mobile/android/IMPLEMENTATION.md)과 [Mac 실행](../../mobile/mac-pairing/README.md)을 읽는다. 실제 LAN TLS·기기 키·합성 작업/승인·재시작·유실 조회·회수는 구현/검증된 상태다.
- SM-S908N 실제 카메라/LAN과 Mac QR·기기 버튼의 직접 조작을 마쳤다. 추가 실기는 카메라 권한 거부/취소·만료 QR·실제 휴대폰의 호스트 재시작 복구·다른 모델/화면 배율이다. 마지막 회수 시험과 Mac 임시 키/QR 정리로 이번 연결은 종료했으므로 새 시험에는 새 합성 저장소·QR을 사용한다.
- 별도 합성 호스트에서 일반 앱/개인 프로젝트로의 통합·권한, 모바일 영속 명령 원장, relay/LTE/푸시는 후속 범위다. 실제 모델·OS 보안/계정 설정·서비스 등록·외부 비용·Git 보류를 유지한다.

### 다음 확인 — client 이후 native·병렬 UX gate (2026-10-25)

- 먼저 [client 검증](../m7-a3-client-validation.md), REMOTE-022, 실제 소스/테스트와 git status를 읽고 같은 checkout의 미커밋/untracked를 전부 보존한다. client/page/status/호환 archive를 새로 구현해야 한다는 아래 인계는 이전 상태다.
- Mac 잠금 해제 뒤 새 release의 숨김 합성 옵션과 별도 임시 저장소로 삭제 확인창·단일/병렬 일반 화면·실행 중 창 닫기/재열기 같은 PID·명시 Quit 수거를 확인한다. 이번에는 CUA가 Mac 잠금을 보고해 앱을 실행/조작하지 않았다. 실제 모델·개인 저장소·보안/계정·서비스/요금·Git 보류는 유지한다.
- 자동 두 lane 시작의 전역 revision 경합은 명시 거절 상태다. 원래 ID/hash·준비 뒤 최종 revision 검사를 완화하거나 새 ID로 자동 재전송하지 않는다. 사용자가 실패한 lane을 명시 실행하는 현재 경계와 후속 UX를 구분한다.
- 큰 정확 문서는 page로 지원하나 client 전체 조립 128 MiB/문서 64 MiB/4096문서 한도와 host의 반복 encode/hash 비용은 남는다. 목록 summary/선택 문서만 조회하는 UI·지속 갱신 성능은 후속 gate다. 원문/patch를 조용히 자르지 않는다.
- 전체 호환 archive는 두 facade 접수 중 명령/실행/통합/UNKNOWN/미해소 PID 0·새 경로 decode/readback·원본/두 revision 최종 검사·실패 시 runtime 유지까지 구현했다. raw output은 기존 export 계약대로 제외하며 원래 journal/receipt는 보존한다. 모드 전환 UI·legacy writer 활성화·개인 저장소 rollback을 완료했다고 표현하지 않는다.
- 새 검증 로그는 `/private/tmp/ploc-client-full-final.log`, `ploc-client-python-final.log`, `ploc-client-ios-final.log`, `ploc-client-ios-sdk-final.log`, `ploc-client-build.log`다. 최종 수정 전 Swift369 통과 로그는 `ploc-client-full.log`이며 최종 결과로 재사용하지 않는다. native는 pending이며 새 코디네이터 채팅을 아직 만들지 않았다.

### 새 채팅 인계 — 고수준 wire 이후 일반 UI·rollback (2026-10-25)

- 직접 요청은 REMOTE-014다. CLI 어댑터·승인·앱 UI 이전을 실제 모델 없이 계속 구현하고 필요하면 새 세션으로 인계한다. 이 코디네이터는 고수준 wire 구현·실패 보완·검증/기록 후 인계하며 이후 소스/문서를 수정하지 않는다. 같은 checkout의 미커밋/untracked 전부를 보존하고 fork/worktree/core 병렬 agent·별도 iOS 채팅을 만들지 않는다.
- 시작은 git status, Current State, REMOTE-021~020, [새 wire 검증](../m7-a3-wire-validation.md), [계획 A3·Task1~5](../m7-r1-implementation-plan.md)와 실제 소스/테스트다. **문서 길이만으로 다시 인계하거나 계획만 쓰지 말고 RuntimeWorkspaceClient/큰 projection 처리와 UI의 facade mutation 연결부터 작은 실제 구현**을 한다. G0.5 서비스 인증서/live gate는 앱 내부 구현의 선행 조건이 아니다.
- `RuntimeOperationsHost`와 RuntimeHost/XPC 계약은 단일 start/resume/review/fix/diff/경험·feedback, 병렬 create/confirm/integrate/rebuild/continue, lane 실행/엔진 소유 통합 검토와 이전 통합 index 읽기를 지원한다. 실제 UI model은 아직 기존 trusted engine API다. wire에 executable/argv/env·임의 파일 read/write를 넣지 않는다.
- 현재 `workspaceState`는 task/group JSON Data projection이며 envelope/base64 포함 1 MiB 초과를 `payloadTooLarge`로 거절한다. 큰 원문/patch를 조용히 자르거나 무한 reply로 만들지 말고 bounded summary/paging·snapshot revision/cursor 대응을 먼저 고정 회귀로 설계한다. raw journal·assistant 전체 응답·출처 hash/patch는 정본에 보존한다. repository UUID 등록은 현재 facade 초기화의 로컬 map이므로 UI 폴더 선택의 trusted local 등록 경계를 함께 정한다.
- 원래 command ID·전체 sorted hash·storage/epoch/workspace/revision과 준비 뒤 최종 검사를 유지한다. 새 UUID wrapper/메모리 receipt cache·timeout 뒤 자동 재실행은 금지다. 실행 없는 task 수정은 receipt/revision/event와 원자 저장한다. 병렬 operation의 `receipt.runID`는 group anchor이고 `taskID/groupID`가 binding이다. 생성 group ID는 command ID다. 미완료 intent는 재시작 UNKNOWN이며 같은 ID는 조회만 한다. 병렬 확인은 원문 없는 task/run/provider/hash/지문이다.
- UI/client의 같은 단일/병렬 회귀를 in-process/XPC에 적용하고, source import/hash/정렬 lock·marker·생존/UNKNOWN·quota/저장 실패·재개/검토/수정/M5 통합·경험/feedback·출처 왕복을 유지한다. 두 UI/전체 rollback gate 전 개인 저장소를 자동 활성화하지 않는다. rollback은 실행/통합 0 → 새 경로 호환 archive/readback → 원본 불변·실패 시 mode 유지이며 자동 downgrade/원본 덮어쓰기가 아니다.
- 현재 PID 경고는 AgentWorkspaceModel의 활성 소유 run만 제외하도록 수정했고 이전/UNKNOWN 차단은 유지한다. 새 삭제 dialog의 실제 native 클릭·일반 single/parallel 화면·닫기/재열기 같은 PID·명시 Quit 수거는 후속이다. 창 닫기 유지/명시 Quit drain은 in-process이며 앱 완전 종료 후 유지·잠금/잠자기·실제 모바일 연결을 보장하지 않는다.
- 합성 XPC handler는 caller의 TaskLocal을 상속하지 않는다. 테스트 주입 adapter 안에서 정확 fixture/launcher만 로컬 허용하며 CommandExecutionPolicy/process_guard/live opt-in 방어를 완화하지 않는다. 작은 quota 회귀는 migration WAL을 사전 초기화로 분리하고 finalizer 실패/lease 해제를 기다린다. PTY 원문 비저장 회귀는 UTF-8 꼬리/ACK commit 뒤 새 snapshot으로 다음 키를 보내며 재전송하지 않는다. RPC 경계 시험은 Python 입력 루프 준비 marker 뒤 원래 0.5초 timeout으로 시작한다. production timeout은 변경하지 않았다.
- 초기 전체의 burst timeout 한 번과 세 번째 전체의 Python cold-start 이전 timeout을 구분한다. 첫 burst를 product 버그 수정으로 단정하지 않는다. 오류 진단은 fixture 최종 state/승인 개수/실패 이유를 포함하며 로그 `/private/tmp/ploc-wire-verification-initial.log`, `...-second.log`, `...-third.log`와 최종 `ploc-wire-verification-final.log`를 보존한다. 최종 실제 결과는 위 새 검증 문서다. 새 변경 뒤 과거 통과를 재사용하지 않는다.
- iOS는 공유 Foundation DTO 5개·schema 1~6 읽기/미래 7 차단·purged cache 제거 25개와 SDK 컴파일을 유지한다. Android/Kotlin 우선이며 새 iOS agent는 필요 없다. 실제 Codex/Claude/모델/API fallback·개인 원문/DB/credential·인증서/키체인/계정/보안 설정·서비스 register/unregister·외부 relay/요금/공개 listener·commit/push/PR은 계속 보류한다.

### 새 채팅 인계 — 출력 gate 이후 고수준 wire·일반 UI (2026-10-25)

- 최신 직접 요청은 REMOTE-014다. ‘CLI 어댑터·승인·앱 UI 이전을 실제 모델 없이 계속 구현하고 필요하면 새 세션으로 인계’한다. 이번 코디네이터는 출력 실제 구현·실패 보완·전체 합성 검증을 마치고 인계 뒤 소스/문서 수정을 멈춘다. 같은 checkout의 모든 기존 미커밋/untracked를 보존한다. fork/worktree/core 병렬 agent·별도 iOS 채팅은 만들지 않는다.
- 먼저 git status, [출력 검증](../m7-a3-output-validation.md), REMOTE-020~018, [계획 A3·Task1~5](../m7-r1-implementation-plan.md), runtime 설계와 실제 API/테스트를 대조한다. 문서 길이만으로 재인계하거나 계획만 쓰지 말고 **trusted local single/parallel의 고수준 wire payload/XPC facade부터 작은 실제 구현**을 한다. 기존 G0.5 인증서/live gate는 앱 내부 구현의 선행 조건이 아니다.
- 고수준 facade는 command ID·payload hash·scope/revision·같은 receipt·run/task binding·dispatch intent의 durable 원자성을 유지해야 한다. 단순 wire→engine.start 호출 뒤 메모리 receipt cache를 붙여 새 UUID로 재실행하게 만들지 않는다. CLI 경로/argv/env·임의 파일 읽기 API를 wire에 넣지 않는다. 먼저 같은 ID 재시도/다른 payload·stale revision·GO 전 저장 오류·기존 UI 재개/검토/수정과 병렬 통합을 합성 RED로 고정한다.
- 현재 host의 wire는 기존 low-level synthetic start/승인/terminal·새 purge와 output reader lease를 처리한다. workspace의 resume/review/fix/experience/feedback/diff·parallel operation의 고수준 payload/facade는 아직 unsupported다. WorkspaceEngine/ParallelEngine은 trusted in-process 정본이다. 일반 앱/개인 저장소는 legacy이며 두 UI/전체 rollback gate 전에 자동 활성화하지 않는다.
- 출력은 별도 schema 5의 `output_status`·64 MiB/run/1 GiB/16 MiB reserve·일반 receipt256/stop-purge512를 쓴다. raw whole-chunk rollback/partial·새 입력 차단/producer 중단, 확인된 quota 종료와 UNKNOWN 구분, source hash/patch/receipt 보존·같은 sequence tombstone, 알려진 prompt/experience/parallel 응답 사본과 cache 삭제를 구현했다. finalizer reader는 접수 때 확보하며 quota 확정 실패 뒤 종료가 확인되면 명시 purge가 가능하다. SQLite reader의 WAL 정리 차단은 blocked이며 같은 command의 재시도로 확인한다.
- purge는 선택 run과 알려진 사본 범위다. provider 로그/원래 legacy 파일/Git·worktree·patch/기존 백업/APFS/다른 모델의 재서술을 자동 삭제하지 않는다. legacy import task에는 runtime run row가 없어 이번 UI의 삭제 대상이 아니다. 전체 CLI/UI/모바일 부하·모든 디스크 고장·초과 크기 기존 저장소의 일반 전환은 후속이다.
- 최종 실제 Swift349/347 pass·실제CLI2skip(186.534초), Python120/118 pass·2skip(0.788초), iOS25pass(0.006초)·SDK exit0. 1/4/8 producer journal 승인 p99=7.193/28.053/55.193ms·대기 chunk peak32/128/256KiB다. release/서명 결과와 전체 상세는 출력 검증 문서를 따른다. 새로운 변경 뒤 과거 결과를 재사용하지 않는다.
- 로그 `/private/tmp/ploc-output-*.log`, 최종 전체 `ploc-output-verification-final.log`, release `ploc-output-build.log`, iOS `ploc-output-ios-final.log`·SDK `ploc-output-ios-sdk.log`. 이번 삭제 dialog는 모델/TerminalView로 검증했고 native 실제 클릭은 미검증이다. 이전 관찰인 현재 active PID의 ‘이전 CLI 프로세스’ 안내를 일반 UI gate에서 RED→최소수정한다. 창 닫기 유지/명시 Quit drain은 in-process이며 완전 종료 후 유지/잠금/잠자기/실제 모바일 연결은 보장하지 않는다.
- iOS는 독립 package가 이미 끝났고 schema1~5 읽기/미래6 차단·purged event/snapshot cache 제거25개를 유지한다. Android/Kotlin 우선·공유 DTO/fixture/iOS 소스를 보존하고 새 iOS agent를 만들지 않는다.
- 실제 Codex/Claude/모델/API 과금 fallback·개인 원문/DB/credential·인증서/키체인/계정/보안 설정·서비스 register/unregister/spike·외부 relay/요금/공개 listener·commit/push/PR은 보류한다. 모든 live opt-in을 해제하고 기존 CommandExecutionPolicy/process_guard/정확 allowlist를 유지한다. 이미 승인된 방향을 다시 확인하지 않는다.

### 새 채팅 인계 — 병렬 정본 이후 출력·고수준 계약 gate (2026-10-25)

- 최신 직접 요청은 REMOTE-014다. CLI 어댑터·승인·앱 UI 이전을 실제 모델 없이 계속 구현하고 필요하면 새 세션으로 인계한다. 이번에는 **G4b의 실제 저장·실행 정본/숨김 UI·전체 import/호환 archive를 구현**하고 합성 실패/전체 회귀/네이티브 확인을 마쳤다. 원 코디네이터는 인계 뒤 소스/문서 수정을 멈춘다. 같은 checkout의 미커밋/untracked를 전부 보존한다. fork/worktree/core 병렬 agent·별도 iOS 채팅은 만들지 않는다.
- 먼저 git status, [새 병렬 검증](../m7-a3-parallel-validation.md), REMOTE-019~016, [계획 A3·Task1~5](../m7-r1-implementation-plan.md), runtime 설계와 실제 소스를 대조한다. 문서 길이만으로 또 인계하거나 계획만 남기지 말고 **남은 출력 purge/tombstone·읽기 lease·총 예산/control reserve·부하 지연 gate부터 작은 실제 구현**을 진행한다. 이어 고수준 single/parallel wire payload/XPC facade와 일반 UI/rollback gate를 연결한다. 서비스 G0.5 인증서 보류를 앱 내부 구현의 선행 조건으로 적용하지 않는다.
- `RuntimeParallelEngine`/`RuntimeParallelSource`/`ParallelManifestStore`·host/journal schema4를 추가했다. group manifest/revision/event를 atomic 저장하며 모든 lane/review는 하나의 host/journal에 있다. 기존 `RuntimeWorkspaceEngine`을 workspace별 scoped projection/lease/finalizer로 재사용한다. UI lane model은 주입받은 engine만 사용한다. 다른 lane event는 내용 없는 cursor로 남겨 전역 sequence를 보존하며 TerminalView gap을 만들지 않는다. 단일 host는 별도 workspace journal 패턴을 유지한다.
- importer는 group manifest+모든 legacy lane·현재/이전 review tasks를 정렬 lock/해시 아래 한 transaction으로 가져온다. source 전체64MiB·알 수 없는 store/symlink/읽기 오류·중복 ID/불변 patch/미해소 PID를 차단한다. DB-marker 재조정·GO 직전 원본 전체 재검사를 보존한다. 호환 archive는 quiescent 때 새 root+incomplete marker/readback/raw output 제외이며 **원래 worktree 절대 경로를 보존하므로 즉시 다른 위치의 실행 가능한 downgrade로 확대하지 않는다.**
- manager는 JSON default와 주입 store를 분리했다. 새 소유 worktree만0700으로 보호한다. 설정한 합성 fixture가 clean repo에 추적돼 lane의 동일 상대 경로/동일 hash여야 한다. 복사/installed CLI fallback/launcher 또는 CommandExecutionPolicy allowlist 완화는 없다. apply 뒤 cursor 저장 오류 재현에서 old 공간에는 patch0만 유지되고 재시작 자동 patch1 적용0·새 공간 복구를 확인했다.
- 고수준 API는 trusted in-process이며 wire/XPC·모바일 전체 mutation은 아직 unsupported다. iOS는 schema1~4를 허용하고 미래5는 차단하는 회귀24개를 보존한다. Android/Kotlin 우선·기존 iOS package/공유 DTO/fixture를 유지하고 새 iOS agent를 만들지 않는다. 기존 live opt-in을 모두 해제한다.
- 이번 최종 실제: Swift333/331 pass·CLI2skip(207.086초), 새 RuntimeParallelTests9개/26.027초·UI1개/13.918초, Python120/118 pass·2skip(0.767초), iOS24pass(0.006초)·SDK exit0. release 앱40.02초/helper1.05초/launcher0.06초·strict 서명·helper 직접UI링크0. native 승인·자동PTY/END·두 확인/통합/검토/재구성/이전 기록·같은PID/run3 재열기·Quit후앱/자식0이다. 새로운 변경 뒤 과거 통과를 재사용하지 않는다.
- 이전 최종 전체333개는 기존 PTY partial 시험에서 staleRevision1건이었다. 해당 fixture의 client 필요 표시 뒤 무관한 UTF-8 tail 지연을 제거하고 UNKNOWN/재전송0 단언은 유지해 5회+최종전체 통과했다. 제품 revision 검사/자동 raw 재전송 금지를 약화하지 않았다. native에서 현재 active run에도 ‘이전 CLI 프로세스’ 안내가 나오는 UX를 관찰했다. 다음 일반 UI gate에서 별도 RED→최소수정으로 고친다.
- 로그 `/private/tmp/ploc-g4b-*.log`, 최신 전체 `ploc-g4b-verification-final.log`, release `ploc-g4b-build.log`, native 수거 `ploc-g4b-native-result.json`. 창 닫기 유지/명시 Quit drain은 in-process 범위이며 완전 종료 후 유지·잠금/잠자기/모바일 실연결은 보장하지 않는다.
- 실제 Codex/Claude/모델·API 과금 fallback·개인 원문/DB/credential·인증서/키체인/계정·보안 설정·서비스 register/unregister/spike·외부 relay/요금/공개 listener·commit/push/PR은 계속 보류한다. 일반 모드/개인 저장소는 legacy다. 두 UI/전체 rollback 검증 전 자동 전환하지 않는다.


### 새 채팅 인계 — A3 단일 작업 이후 병렬·저장 gate (2026-10-25)

- 최신 직접 요청은 REMOTE-014다. CLI 어댑터·승인·앱 UI 이전을 실제 모델 없이 계속 구현하고 새 세션이 필요하면 인계한다. 이 채팅은 **단일 작업의 실행/저장 정본·숨김 UI를 실제 구현**하고 실패 경합/전체 검증/네이티브 UI 확인까지 마쳤다. 원 코디네이터는 인계 뒤 소스/문서 수정을 멈춘다. 같은 checkout의 모든 미커밋/untracked를 보존하며 fork/worktree/core 병렬 agent·별도 iOS 채팅을 만들지 않는다.
- 먼저 git status, [A3 실제 범위](../m7-a3-workspace-validation.md), REMOTE-018/017/016, [계획 A3·Task 1~5](../m7-r1-implementation-plan.md), runtime 설계와 실제 소스/테스트를 대조한다. 문서 길이만으로 다시 인계하거나 계획만 작성하지 말고 **G4b 병렬 group/lane/integration의 저장·실행 정본 이전**을 실제 구현한다. 앱 내부 구현에 서비스 G0.5 인증서 gate를 적용하지 않는다.
- 새 RuntimeWorkspaceEngine/RuntimeSyntheticWorkspace/RuntimeLegacySource·host/journal schema 3이 단일 task 실행/정확 resume/review/fix·경험/diff·lease·종료를 소유한다. UI 선택/초안은 AgentWorkspaceModel에 남겼다. 시작 task/run binding·receipt/revision/event는 같은 transaction이다. Codex reset/item metadata·실제 taskID approval scope를 보존한다. Claude는 snapshot 4096 byte와 별개로 정확 cursor의 전체 응답을 작업 정본에 저장한다.
- importer는 **단일 tasks.json만** 다룬다. 원본 hash/같은 legacy lock/DB-marker reconciliation·GO 직전 재검사·새 export root/readback을 구현했다. 병렬 multi-store 전체 원자 import/정렬 lock·rollback은 아직 아니다. ParallelWorktreeManager의 readManifest/save를 주입할 ParallelManifestStore와 engine-owned group manifest transaction·이전 통합 읽기·불변 patch/충돌/새 공간 복구를 연결해야 한다.
- 일반 모드/개인 저장소는 legacy 경로다. hidden synthetic launch 옵션에서만 단일 UI가 엔진에 연결되고 **병렬 화면은 명시 차단**된다. G4b 구현/검증 뒤 이 차단을 조건부로 옮긴다. 현재 adapter는 CLI fixture가 해당 temporary 작업 공간 안에 있어야 하므로 worktree lane의 fixture 경계/allowlist를 약화하지 말고 적절히 설계한다.
- 고수준 workspace 동작은 trusted in-process API다. `resumeRun`/experience/parallel wire payload·XPC facade는 아직 unsupported이며 완료로 표현하지 않는다. 출력 purge/tombstone/read lease·총 1 GiB 예산/control reserve·부하 latency gate도 남았다. 두 UI gate/원본 보존/rollback 전 개인 저장소를 자동 활성화하지 않는다.
- 창 닫기는 숨김 모드 앱/실행 유지, 명시 Quit는 in-process drain/수거/저장이다. 새 TerminalView는 process를 만들지 않는다. callbacks를 원래 lease에 고정했고 늦은 attach/이전 입력/UNKNOWN 자동 재전송을 차단한다. 실행 preparing 단계는 attach를 미루고 running 변화에서 자동 연결한다. 앱 완전 종료 뒤 유지·잠금/잠자기·relay/E2EE/grant/모바일 실연결은 보장하지 않는다.
- 이번 실제 최종: Swift **323 집계/321 pass·실제 CLI 2 skip(138.171초)**, UI 집중4 pass(4.487초), scope/Codex 집중16 pass(12.798초), Python120/118 pass·2 skip(0.781초), iOS23 pass(0.005초)·SDK exit0. release 앱16.88초/helper0.19초/launcher0.06초·기존 strict 서명·helper 직접UI링크0. native 승인 x1·같은PID/run1 재열기·수정한 자동 PTY/END 1회·Quit/자식 잔존0을 확인했다. 새로운 변경 뒤 과거 결과를 재사용해 통과를 주장하지 않는다.
- 로그 `/private/tmp/ploc-a3-*.log`, 최종 전체 `ploc-a3-verification-final.log`, release `ploc-a3-build-final.log`. 기존 PTY fixture가 EOF 0 byte에도 빈 효과 파일을 만드는 문제는 입력 차단 단언을 유지한 채 EOF 즉시 종료로 보완/5회 통과했다. 제품 raw 키 전달 실패로 확대하지 않는다.
- Android·Kotlin 우선과 기존 iOS 독립 package/DTO/fixture/예제는 보존한다. iOS agent는 이미 종료됐고 다시 생성하지 않는다. 실제 Codex/Claude/모델·API 과금 fallback·개인 DB/원문/credential·인증서/키체인/계정·보안 설정·실제 등록/spike·외부 relay/요금/공개 listener·commit/push/PR은 계속 보류한다. CommandExecutionPolicy/process_guard·정확한 합성 launcher/CLI allowlist와 모든 live opt-in 해제를 유지한다.

### 새 채팅 인계 — Claude PTY 이후 A3 앱·저장 정본 (2026-10-25)

- 최신 사용자 직접 요청/승인은 REMOTE-014다. **CLI 어댑터·승인·앱 UI 이전을 실제 모델 없이 계속 구현하고 필요하면 새 세션으로 인계**한다. 같은 `/Users/hyun/dev/ploc-desktop` checkout의 모든 기존 미커밋/untracked를 보존한다. 원 코디네이터는 인계 직전에 소스/문서 수정을 멈추며 새 fork/worktree/core 병렬 agent·별도 iOS 채팅은 만들지 않는다. iOS 독립 개발은 이전 완료돼 재생성하지 않는다.
- 먼저 git status, [Claude 실제 범위/검증](../m7-a2-claude-validation.md), [Codex 실제 범위/검증](../m7-a2-codex-validation.md), [현재 계획 A3·Task 1~5](../m7-r1-implementation-plan.md), runtime 설계와 실제 AgentWorkspaceModel/ParallelWorkspaceModel/저장·테스트를 대조한다. 문서 길이만 보고 다시 인계하지 말고 **A3의 실제 실행/저장 정본 이전부터 구현**한다. 인증서/서비스 G0.5 gate는 앱 내부 구현의 선행 조건이 아니다.
- 새 Claude 경로는 `ClaudeRuntimeExecution`/`ClaudePTYAdapter`/`RuntimeTerminalProjection`, host의 terminal attach/input/release·publish callback·durable session/cursor·preview, journal terminal intent/receipt/event, OwnedProcess ioctl/identity signal/waitpid다. 한 adapter actor의 최종 lease/sequence 검사 뒤 syscall 전 await는 없다. wire `terminalLeases` capability·연결별 소유·disconnect/rehandshake/attach 저장 오류 경합을 검증했다. raw input은 HMAC/receipt만 저장하고 PTY echo는 출력의 별도 원문 경계다. 실제 앱 legacy ClaudeTerminalSession은 아직 대체하지 않았다.
- A3에서 `AgentWorkspaceModel`/`ParallelWorkspaceModel`의 실행/저장/승인 정본을 엔진으로 옮기고 UI 선택/초안을 projection으로 분리한다. hidden synthetic opt-in부터 연결한다. Codex 현재 journal은 text delta뿐이므로 assistant reset/item metadata·최종 응답 projection을 보존한다. Claude `assistantResponse`는 최대 4096 byte/`assistantResponseTruncated` 미리보기이며 전체 응답은 보존된 `claudeResponseCursor`의 정확한 원문으로 이어 읽는다. 이를 경험 추출용 전체 응답으로 잘못 쓰지 않는다.
- Task 1의 legacy import/hash manifest/단일 writer/rollback·출력 purge/전체 예산과 단일/병렬 M2/M3/M5/M6 회귀를 연결한다. 별도 sidecar schema 2/원문 DB/legacy JSON을 유지한다. 두 UI gate와 원문 보존/rollback 검증 전 개인 저장소에 자동 활성화하지 않는다. 창 닫기/UI detach는 실행 유지, 명시 Quit/drain은 in-process 소유 종료다. 서비스가 없는 상태에서 앱 완전 종료 후 유지나 잠금/잠자기 지원을 보장하지 않는다.
- 실제 결과와 명령/실패 이력은 새 Claude 검증 문서와 `/private/tmp/ploc-claude-*.log`를 따른다. 새 변경 뒤 적절히 다시 검증한다. 공유 DTO 변경 시 root/iOS tests·SDK를 모두 확인한다. Android/Kotlin 우선과 기존 iOS 합성 23개/실제 relay·E2EE·grant·Mac 연결 미구현을 유지한다.
- 실제 Codex/Claude/모델·API fallback·개인 원문/DB/credential·인증서/키체인/보안/계정 설정·register/unregister/spike 실기·외부 relay/요금/공개 listener·commit/push/PR은 계속 보류한다. process_guard·CommandExecutionPolicy·정확한 합성 launcher/CLI allowlist와 모든 live opt-in 해제를 유지한다.


### 새 채팅 인계 — Codex provider 이후 Claude PTY·A3 (2026-10-25)

- 최신 직접 요청은 REMOTE-014다. **실제 모델 없이 CLI 어댑터·승인·앱 UI 이전을 계속 구현하고 필요하면 새 세션으로 인계**한다. 이번 채팅은 승인 전용 writer 이후 실제 Codex provider/stdio/host 통합·실패 보완·검증을 완료했고, 인계 뒤 소스/문서 수정을 멈춘다. 같은 checkout의 미커밋/untracked를 모두 보존한다. 새 fork/worktree·core 병렬 agent 없이 이어간다. iOS agent는 이전에 종료됐고 23개 회귀를 보존한다.
- 시작: `git status --short`, [Codex 실제 범위/검증](../m7-a2-codex-validation.md), [이전 A2 승인](../m7-a2-approval-validation.md), [계획 A2/A3·Task 1~5](../m7-r1-implementation-plan.md), [runtime 설계](../m7-r1-runtime-design.md)와 실제 소스를 대조한다. 문서 길이만 보고 다시 인계하지 말고 **ClaudeTerminalSession → engine-owned PTY/live output/단일 입력 lease/replay·resize/복구**부터 실제 구현한다. auth/정확 session UUID/ReviewSandbox/ClaudeResponseReader cursor와 기존 fixture를 유지한다. raw 키는 의미적 승인으로 노출하지 않는다.
- 현재 새 코드는 `CodexProvider`/`CodexRuntimeExecution`/`CodexApprovalRegistry`, host의 RuntimeExecutionContext callback·session 저장·정확 interrupt/observed/live output, `OwnedProcess` incremental read/nonblocking write다. 실제 FD/queue와 최종 승인검사는 같은 actor에 있으며 기존 승인 actor는 합성 시험/공통 registry용이다. 앱 legacy CodexSession/RPC는 A3 전까지 유지한다. provider는 allowlist 임시 root 전용이며 실제 CLI/개인 저장소를 활성화하지 않는다. DTO는 `providerSessionID` 선택 필드만 추가했고 sidecar schema 2/원문 DB는 유지한다.
- 이어 A3 실행/저장/승인 정본·UI projection(assistant reset/item metadata 포함)·legacy hash manifest/단일 writer/rollback, 단일/병렬 M2/M3/M5/M6 회귀를 연결한다. Task 1의 purge/총 예산·import와 모든 service gate 완료로 확대하지 않는다. 창 닫기·명시 Quit/drain·UI detach·잠금·잠자기는 별도다. 두 UI gate/rollback 검증 전 개인 저장소에 자동 활성화하지 않는다.
- 최신 로그는 `/private/tmp/ploc-codex-*.log`: Swift 297 집계/295 pass·2 live skip(110.154초), Codex11개(전체 안 7.937초), Python118 pass·2 skip(120개,0.794초), iOS23 pass(0.005초)/iOS SDK exit0, release 앱3.09초/helper8.04초/launcher0.06초·기존 ad-hoc strict 서명. 새 변경 뒤 다시 검증한다. 실제 모델/API fallback·개인 원문/DB/credential·인증서/키체인/보안·계정 설정·실제 register/unregister/spike·relay/요금/공개 listener·commit/push/PR은 보류한다. CommandExecutionPolicy/process_guard·합성 정확 allowlist·live opt-in 해제를 유지한다. 앱 내부 경로에 G0.5 인증서 gate를 다시 적용하지 않는다.

### 새 채팅 인계 — A2 승인 이후 Codex·Claude·A3 이전 (2026-10-25)

- 사용자 최신 요청/승인은 REMOTE-014와 위 Current State다. 이 채팅은 실제 승인 단위·iOS 개발과 합성 검증을 완료한 뒤 인계한다. 수신 채팅은 문서 길이만으로 다시 인계하지 말고 **CodexSession/RPC headless 실제 이전**부터 구현한다. 같은 checkout의 기존 M1~M6/G0/G0.5/A1/A2/iOS 미커밋 변경을 보존하고 새 fork/worktree를 만들지 않는다. 원 코디네이터와 iOS agent는 소스 수정을 멈춘다.
- `git status --short` → [A2 검증/제한](../m7-a2-approval-validation.md) → [계획 A2/A3·Task 1~5](../m7-r1-implementation-plan.md) → [설계 §5~9](../m7-r1-runtime-design.md) → 관련 실제 소스/테스트 순으로 읽는다. A1부터 재구현하지 않는다.
- 현재 `RuntimeApprovalContracts`/command·receipt·snapshot/event는 Foundation-only다. `RuntimeJournal`은 별도 sidecar schema 2로 pending/claim/choice metadata/epoch HMAC digest/receipt/event/revision을 저장한다. `InProcessRuntimeHost`에 trusted `registerApproval`과 scoped `answerApproval`, 최종 writer 호출/settle·종료 drain을 연결했다. `CodexApprovalWriter`는 원본 method+params/질문·secret projection/동일 connection-turn/typedID·매 flush의 monotonic deadline을 확인하는 **승인 전용 actor**다. `OwnedProcessApprovalSink`는 allowlist 합성 자식만 연결한다. 이 actor를 전체 CodexAdapter라고 해석하지 않는다.
- 다음 핵심: 기존 `Sources/PlocDesktop/CodexSession.swift`/`CodexRPCConnection.swift`의 구독·read-only/MCP·정확한 thread/turn·bounded frame/queue/timeout을 UI 없는 provider actor로 옮긴다. **검사 뒤 다른 actor hop을 만들지 않도록 새 approval writer 로직과 실제 FD/queue를 같은 provider actor에 통합**한다. 단순 두 actor 직렬 연결로 최종 검사 완료를 주장하지 않는다. 현재는 RuntimeExecution이 prompt/session을 소유하지 않는다. durable session 저장 후 turn/start·running turn 중복 금지·지원 불가/late/close/취소·부분 write/burst/timeout을 기존 fixture로 고정한다. 원본 approval 등록 실패 때 provider turn/승인도 안전하게 해제하는 수명 계약을 추가한다. 만료 후 정확한 turn interrupt/observed provider 근거 연결도 남았다.
- 이어 Claude PTY/live output/단일 입력 lease/replay·resize·DSR/장치 질의/정확 재개·복구 → A3 실행/저장/승인 정본과 UI projection 분리·legacy import/hash manifest/단일 writer/rollback → 단일·병렬 M2/M3/M5 회귀 순서다. 원문 DB migration과 개인 저장소 자동 전환은 하지 않는다. 창 닫기·명시 Quit/drain·UI detach·화면 잠금·잠자기를 구분한다.
- iOS는 `mobile/ios` 독립 package의 client/UI 라이브러리·예제 App 소스까지 개발했다. 공유 DTO 3개/JSON fixture를 symlink로 사용하고 작은 로컬 build plugin이 fixture를 DerivedSources에 포함한다. coordinator 검토의 4096 byte 한도·.running만 승인·UTF-8 split 손상도 고쳤다. [README](../../mobile/ios/README.md)와 23개 테스트를 보존한다. 같은 화면 macOS native hosting PNG를 확인했으나 iOS 실기/Simulator 실행은 아니다. relay/grant/E2EE/실제 host 연결/서명 설치는 없다. iOS agent는 종료됐고 새 core 병렬 agent는 필요 없다. 공유 계약 변경 시 root/iOS 테스트를 둘 다 실행한다.
- 이번 실제 로그는 `/private/tmp/ploc-a2-*.log`다. Swift 286개 집계/284 pass·2 live skip(123.695초), 새 승인 집중17개(0.603초), Python118 pass·2 skip(120개,1.196초), coordinator iOS23개(0.006초)/iOS SDK exit0을 과거 A1 결과와 구분한다. 최종 build/문서 결과는 A2 검증 문서에 기록한다. 합성 root/child/FD는 시험에서 수거하고 live opt-in은 모두 해제했다.
- 보류: 실제 Codex/Claude/모델·API fallback·개인 DB/원문/credential·인증서/키체인/계정/보안 설정·실제 서비스 register/unregister·spike 실기·외부 relay/요금/공개 listener·commit/push/PR. 앱 내부 개발을 기존 G0.5 인증서/live gate로 다시 막지 않는다. 서비스 경로의 기존 gate/보류는 유지한다. 방향 재승인이나 계획만 작성하고 종료하지 않는다.

### 새 채팅 인계 — CLI·승인·UI 이전과 선택적 iOS 병렬 개발 (2026-10-25)

- 최신 요청은 Current State/REMOTE-014다. 같은 checkout `/Users/hyun/dev/ploc-desktop`에서 기존 M1~M6/G0/G0.5/A1의 미커밋 변경을 보존한다. 새 fork/worktree·별도 사용자 소유 iOS 채팅을 자동 만들지 않는다. 새 코디네이터 채팅은 전체 대화 복제 없이 이 문서·decisions/backlog·A1 검증/현재 계획을 읽는다. 인계한 원 채팅은 소스/계획 구현을 중단한다.
- 먼저 `git status --short`, `docs/m7-a1-inprocess-validation.md`, `docs/m7-r1-implementation-plan.md`의 A2/A3 및 기존 Task 1~5, `docs/m7-r1-runtime-design.md`, 관련 소스/회귀를 대조한다. 기존 서비스 G0.5 인증서/live gate로 앱 내부 구현을 다시 막지 않는다. 구조/저장/공개 API/build 영향은 먼저 짧게 설명하고 조사→계획 보완→작은 실제 구현→정상/경계/실패 합성 검증→문서 정리까지 수행한다.
- 현 구현: `InProcessRuntimeHost`/`RuntimeJournal`/`SyntheticRuntimeExecution`은 명시 임시 root의 합성 실행·명령/receipt/revision/event·GO gate·수거/drain·재시작 UNKNOWN까지다. 1 workspace, run 64개/receipt 256개, 수거 timeout 5초, 출력은 수거 후 각 1 MiB/32 KiB chunk/256 KiB page다. 실제 CLI/prompt·승인·live PTY·UI·개인 writer 전환에 그대로 활성화할 준비가 된 전체 엔진이 아니다. `RuntimeCoordinator`는 계속 G0 bootstrap이다.
- A2: 기존 `Sources/PlocDesktop/CodexSession.swift`/`CodexRPCConnection.swift`의 구독 확인·정확한 세션/turn·read-only/MCP 경계·bounded I/O를 보존해 UI 없는 provider writer로 옮긴다. 기존 fixture/CLIExecutionBoundaryTests를 먼저 고정한다. approval full scope/typed wire ID/대상 해시/만료·durable claim/receipt·저장 후 및 최종 writer 검사·취소/세대/부분 write 경합·secret 비저장·재전송 금지를 실제 합성 adapter 경계에서 검증한다. 이어 ClaudeTerminalSession의 AppKit 뷰 소유 PTY를 engine 소유로 옮기고 replay/입력 lease/resize/live 출력·장치 질의·정확한 재개·예산/복구를 구현한다. raw PTY 키를 모바일의 의미적 승인으로 가장하지 않는다.
- A3: `AgentWorkspaceModel`/`ParallelWorkspaceModel`의 실행·저장·승인과 UI 선택/초안을 분리하고 단일/병렬·검토/수정·경험/인계 기존 기능을 보존한다. import manifest/단일 writer·원문 보존/rollback을 합성 저장소에서 검증하며 개인 DB/원문은 전환하지 않는다. 원문 SQLite migration은 하지 않는다. 마지막 창 닫기·명시 앱 종료/drain·UI detach·잠금·잠자기를 구분한다. 개인 저장소에 자동 활성화하지 않는 합성/명시 경로에서 UI 이전을 검증한다.
- iOS 병렬 조건: Android·Kotlin 우선을 유지한다. 현재 repo에 모바일 소스가 없고 `PlocRuntimeProtocol` 안에는 macOS XPC도 있으므로 iOS에서 전체 target을 바로 import 가능하다고 가정하지 않는다. 새 코디네이터가 공통 DTO/JSON fixture·범위를 먼저 정한 뒤, iOS SDK/시뮬레이터 빌드 가능성과 핵심 엔진 변경과의 독립성을 확인하면 **iOS 전용 디렉터리와 테스트만 맡는 subagent** 1개로 병렬 개발한다. core/Package/공유 contract/맥락 문서는 코디네이터만 수정한다. 계약 변경은 agent 간 조율 후 순차 통합한다. 단순 조사만 위임하고 개발 완료로 표시하지 않는다. 독립적인 클라이언트 상태/화면/합성 transport 테스트까지 구현할 수 있으면 진행하며, 막히는 의존성을 구체적으로 보고한다. 아직 relay/기기 grant/E2EE가 없으므로 mock을 실제 페어링/모바일 연결 성공으로 표현하지 않는다.
- 금지/보류: 실제 Codex/Claude·모델 호출·API 과금 fallback·개인 DB/원문/credential 사용·인증서 준비/키체인·보안/계정 설정·실제 서비스 register/unregister·spike prepare/run/cleanup·외부 relay 배포/요금·공개 listener·commit/push/PR. `process_guard`·CommandExecutionPolicy·정확한 합성 launcher/fixture allowlist를 유지하고 모든 live opt-in을 해제한다. iOS simulator/합성 검증은 실제 기기 설치·서명 계정 변경과 구분한다.
- 직전 A1 실제 검증(이번 후속 변경 검증 아님): 최종 Swift 269개 집계/267개 통과/실제 CLI 2개 skip(127.859초), 집중 36개 통과(새 A1 17+기존 G0/익명 drain 19, 4.667초), Python 120개 실행/118개 통과/2개 skip(0.812초), release 앱 3.12초/helper 3.10초/launcher 0.06초·로컬 ad-hoc/strict 서명, runtime 직접 UI 의존성 0, 문서 11개/로컬 링크 283개·shell/ctx/diff 검사. 새 변경 후 적절한 검증을 다시 실행하고 결과를 분리한다. 원시 로그는 `/private/tmp/ploc-a1-*.log`며 개인 로그를 공유 맥락에 복사하지 않는다.

### 다음 구현 — A2 제공자 어댑터·승인·출력

- 먼저 A1 검증/현재 코드·git status를 읽고 기존 미커밋 변경을 보존한다. Android·Kotlin 우선 선택과 앱 내부 우선 승인은 유지하며 인증서 준비를 다시 선행 조건으로 삼지 않는다.
- [현재 계획](../m7-r1-implementation-plan.md)의 A2와 기존 Task 2/3부터 진행한다. CodexSession/RPC의 구독·읽기 전용 검토·bounded I/O를 UI 없는 provider writer로 옮기고, 승인 scope/세대/typed wire ID/최종 검사·저장/취소/부분 전달 경합을 합성 테스트로 검증한다. 이어 Claude PTY와 live 출력/복구/예산을 연결한다.
- A3의 단일/병렬·경험/인계·legacy import/rollback 검증 전 앱과 개인 저장소를 새 엔진에 전환하지 않는다. 원문 DB schema는 유지한다. 실제 모델 호출·개인 데이터 전환·외부 배포/요금·보류된 서비스 실기는 별도 확인한다.
- 모바일 연결/잠금 중 동작 완료로 표현하지 않는다. 다음 실제 모바일 구현은 Android·Kotlin이며 UI 프레임워크·검증된 암호화 구현/키 보관·기기 grant/회수·중계 운영은 R2/R3 설계에서 정한다.


### 새 채팅 인계 — 인증서 없는 앱 내부 실행과 모바일 연결 (2026-10-25)

이 인계는 수신 채팅에서 계획 변경과 A1 공통 엔진 구현까지 수행했다. 현재 결과/남은 A2~S는 문서 상단과 [A1 검증](../m7-a1-inprocess-validation.md)을 따른다. 아래는 인계 당시 상태/경계다.

- 최신 사용자 요청과 승인 범위는 Current State 및 [REMOTE-013](decisions.md#remote-013-인증서-없는-앱-내부-실행과-향후-서비스-분리)를 따른다. 같은 checkout에서 기존 M1~M6/G0/G0.5/P2 미커밋 변경을 보존한다. 새 worktree/fork/병렬 agent/외부 AI 리뷰는 만들지 않는다. 인계 후 원 채팅의 파일 수정은 중단한다.
- 먼저 `git status --short`, 이 문서, decisions/backlog, [모바일 설계](../remote-access-design.md), [R1 설계](../m7-r1-runtime-design.md)·[실행 계획](../m7-r1-implementation-plan.md), Package/README와 관련 코드·테스트를 읽는다. 조사 → 계획 수정 → 작고 검증 가능한 구현 → 검증 → 문서 갱신까지 진행한다. 사용자 승인된 방향을 다시 물으며 문서만 작성하고 끝내지 않는다.
- 현재 `PlocRuntimeProtocol/RuntimeHost.swift`는 공통 execute/query/snapshot/events/terminal 계약을 제공하지만 `PlocRuntime/RuntimeCoordinator.swift`는 handshake/health 외 notReady/unsupported인 G0 bootstrap이다. 실제 CodexSession/ClaudeTerminalSession·저장·승인·M2/M3/M5 조정은 아직 PlocDesktop 쪽이다. 모바일·relay·페어링은 미구현이다. 기존 인터페이스 이름만으로 공통 엔진/모바일이 완성됐다고 표현하지 않는다.
- 목표 구조: UI에 직접 모바일 명령을 연결하지 않고 공통 실행 엔진/명령·이벤트 계약을 유지한다. 먼저 앱 내부에서 같은 엔진을 소유하고, 향후 별도 프로세스/XPC로 옮길 수 있게 host 수명·transport·UI projection을 분리한다. 기존 세션/원문/저장 단일 writer·실행 세대/늦은 승인·취소·출력 budget·결과 미확인/중복 실행 방지·기기 권한 경계를 보존한다. 기존 DB/schema/public API/build 영향은 먼저 짧게 설명하고 최소 범위로 처리한다.
- 기존 R1→R2→R3 순서와 ‘G0.5 live gate 전 G1 금지’를 앱 내부 경로에 맞춰 계획/로드맵에서 명시적으로 재정리한다. 서비스 전용 서명·등록 gate는 후속으로 보존하며 성공 처리/삭제/우회하지 않는다. 앱 종료 시 원격 접수 종료/실행 정리와 복귀 시 상태 조회를 정의한다. 창 닫기·앱 완전 종료·화면 잠금·잠자기/로그아웃은 구분하며 잠금 중 동작을 실기 전 보장하지 않는다.
- 사용자는 향후 Ploc 모바일 앱도 만들 계획이라고 했다. 특정 OS/프레임워크·중계 공급자/리전/비용·암호화 프로토콜은 아직 확정하지 않았다. 이를 임의로 확정하거나 Orca/Codex 모바일 앱에 Ploc를 직접 연결하는 것으로 해석하지 않는다. 필요한 선택이 있으면 초기에 핵심 질문만 하되 독립적인 공통 엔진/합성 검증 작업은 계속한다. 외부 중계 배포·계정/요금/공개 listener·개인 원문 자동 공유를 요청 없이 실행하지 않는다.
- 범위/다음 구현 단위를 코드로 결정한다. 최종 모바일의 명령·출력·승인/재접속 전체 목표를 유지하면서 합성 시험 가능한 단위로 나누어 실제 구현한다. 단순 등록 gate 비활성화나 mock 성공을 실기 완료로 주장하지 않는다. 실제 CLI/모델/개인 DB·원문 전환·서비스 설치·보안 설정·commit/push/PR은 기존 보류를 유지한다. `process_guard`·CommandExecutionPolicy·합성 launcher/true allowlist도 유지한다.
- 직전 실제 결과(이 요청의 새 검증 아님): P2 재검토에서 2개 회귀 재현→고정 회귀/수정, Python 전체 120개 실행/118개 통과/2개 skip(0.813초), Swift bootstrap/익명 drain 집중 19개 통과(2.055초), shell 3개·AST 2개·문서 5개/151 링크·공백 검사. [검증 정본](../m7-r1-g05-validation.md). 과거 전체 Swift 250개 통과/2개 skip·release/서명 결과는 별도 이전 작업이다. 이번 새 구현 후 관련 실제 검증을 다시 실행한다.
- 앞선 설명의 공식 근거: [Orca 모바일](https://www.onorca.dev/docs/mobile)은 기본 데스크톱 수명에 의존하며 [별도 서버/서비스 모드](https://www.onorca.dev/docs/remote-servers)가 있다. [Codex 원격 안내](https://learn.chatgpt.com/docs/remote-connections)는 로컬 호스트 앱 종료/잠자기 시 원격 중단을 명시한다. 이를 Ploc 구현 성공이나 현재 설치 앱 내부와 동일하다는 근거로 확대하지 않는다. 최신 외부 API/라이브러리를 실제 도입한다면 공식 문서를 다시 확인한다.

### 새 채팅 인계 — P2 재검토와 다음 작업 (2026-10-24)

이 인계는 수신 채팅에서 완료했다. 추가 P2 2건의 재현·고정 회귀·수정을 마쳤으며 최신 검증과 모바일 상태는 Current State/[검증 정본](../m7-r1-g05-validation.md)을 따른다. 다음 실제 의존 단계는 보류 재개/identity 준비 뒤의 G0.5 live 검증이며 G1 이후로 자동 진행하지 않는다. 아래는 인계 당시 요청/경계다.

- 인계 당시 요청은 P2 수정 재검토·다음 작업 시작·모바일 구현 상태 확인이었다. 먼저 `git status --short`, [P2 검증 정본](../m7-r1-g05-validation.md), [원 감사 F3~F7](../m7-r1-g05-offline-audit.md), decisions/backlog를 읽고 현재 호출 흐름·테스트로 검토한다. 기존 M1~M6/G0/G0.5 미커밋 변경과 다른 보고서는 모두 보존한다. 이 인계만 새 채팅으로 전환하며 fork/worktree/병렬 agent를 만들지 않는다.
- 검토 대상: `tools/runtime_spike.py`, `tests/test_runtime_spike.py`, `tests/fixtures/runtime/spike/SpikeMain.swift`, `tests/PlocRuntimeTests/RuntimeSpikeDrainTests.swift`, `scripts/validate-runtime-local.sh`. untracked 파일도 많아 base branch diff만으로 이번 P2 전체를 판단하지 않는다. F3 단계별 오류/취소와 ownership, F4 lifetime/ACK 재시도, F5 atomic/손상 원문/lock/오류 트리, F6 체크포인트·삭제 재개·교체된 경로, F7 schema·exit·승인 대기 코드 3을 집중 확인한다.
- 이번 요청에서는 아직 새 회귀 실행/결함 재현/코드 수정이 없다. 직전 실제 결과만 존재한다: Python 116개 실행 중 114개 통과/2개 skip(0.723초), Swift 252개 집계 중 250개 통과/2개 skip(141.518초), 익명 XPC 3개 함수 통과, release fixture 5.73초·앱/helper build/서명 통과, shell/AST/문서 4개·125링크/공백 검사, 전용 label/시험 프로세스/임시 artifact 0. 이를 새 검토의 무결점 증거로 재사용하지 않는다. 상세 실패→통과 기록과 한계는 검증 정본, 비공유 로그는 `/private/tmp/ploc-g05-p2-*.log`다.
- review는 버그·회귀·검증 누락을 먼저 근거/재현과 함께 보고한다. 사용자 지시상 검토는 임의 수정과 구분한다. “다음 작업 시작”에 따라 현 gate 안에서 가능한 구체적 다음 작업을 도출하고 착수하되, 보류 해제가 필요한 경우 먼저 구체적인 영향/준비 결과를 제시해 확인한다. 검토만 하고 일반적인 제안으로 끝내지 말고 가능한 다음 작업까지 연결한다.
- 모바일 답변: Ploc 자체 모바일 연결/페어링·중계(R2)와 모바일 UI/명령·출력/승인·재접속(R3)은 아직 구현되지 않았다. 이전 R0 실기는 Orca transport 비교 검증이다. R1은 Mac 실행 기반 G0와 G0.5 합성 harness까지이며 live gate 미통과, G1 이후 durable 상태/승인/CLI adapter/앱 이전도 남아 있다. [R1 계획](../m7-r1-implementation-plan.md), [모바일 설계](../remote-access-design.md)와 실제 Sources를 대조한다.
- 기존 보류: 인증서 발급/준비·키체인/계정/신뢰/OS 보안 변경·실제 SMAppService register/unregister·spike CLI prepare/run/cleanup·launchctl bootstrap/bootout·BTM reset·보안 우회·G1 이후·실제 모델/개인 DB·commit/push/PR. 현재 요청만으로 이를 전부 해제했다고 해석하지 않는다. 읽기 전용 상태 확인, 무등록 mock/익명 XPC·합성 fixture 검증은 가능하다. 필요할 때 사용자에게 핵심 보류 조건의 재개 여부만 확인한다.
- 다음 채팅에서 질문/명확화가 필요하면 조사·검토 등 독립 작업을 계속한다. 기존 보안/서비스 실행 경계를 유지하고 실제 개인 데이터/키를 출력·외부 전송하지 않는다. 외부 AI 리뷰나 병렬 작업도 자동 호출하지 않는다. 실제 검증과 다음 상태를 같은 context 문서에 갱신한다.

G0.5는 사용자가 인증서 준비를 명시적으로 보류한 상태다. [최신 결과](../m7-r1-g05-validation.md)와 기존 미커밋 변경을 보존한다. 시험 등록/프로세스/전용 임시 파일은 없다.
인증서 없이 가능한 P1과 [무등록 감사](../m7-r1-g05-offline-audit.md)의 P2 F3~F7 및 재검토 2건은 고정 회귀와 익명 XPC 범위에서 수정·검증했다. 최신 Python 118개 통과/2개 skip, Swift 집중 19개 통과다. 이전 전체 Swift는 250개 통과/2개 skip이며 이번 전체 실행 결과로 합치지 않는다. 실제 LaunchAgent ACK·재등록·해제는 미검증이며 자동으로 재개하지 않는다.
사용자가 재개를 요청하고 Apple Development identity가 준비된 뒤 같은 label/번들에서 prepare → run → ACK/해제 확인 → 새 root 재등록 반복을 진행한다. rg는 명시 경로를 전달한다. G0.5 gate가 해결되기 전 G1 이후·실제 모델 호출·재잠금은 시작하지 않는다.

1. U1/U2 합성 네이티브 확인을 바탕으로 전체 상태/1280×800·승인/터미널/충돌 복구 검증을 확대한다. 실제 구독의 두 lane 검증은 사용량 발생을 별도 확인하며 가짜 CLI·합성 화면 확인과 구분한다.
2. M4 후속: 개발자 2~3명의 자기 프로젝트에서 1주 사용하며 확인/폐기 부담·자발적 재방문·실제 요청/검증 변화·기존 CLI로 돌아간 이유를 관찰한다. 개인 기록을 공유 fixture에 넣지 않는다.
3. 전달 누락·검토 품질·중단/승인 마찰·CLI 기록 위치/버전별 호환성과 추가 사용량을 검증한다.
4. 유료 배포 인증·외부 서명/공증을 별도로 확정한다.

D1b 네이티브/실제 원본 대조는 계속 미완료다. D1c 수집 확대·D2 빈도 분석은 실행 통합의 선행 조건에서 제외했다.
Ploc 서비스의 과거 검색 실패 trace/평가셋 조사도 후속 범위로 보존한다.

## Constraints

- 기존 `docs/ux-memory-design.md`의 D0-Ploc 인증/재시도 계약 통과 전 D3/D4 네트워크 구현을 시작하지 않는다.
- Ploc 서버 스키마·공개 API·배포·개인 기록은 변경하지 않는다. 로컬 앱 v2는 D1a 범위로 적용했다.
- M0의 기존 구독 실험과 배포 허용을 분리한다. API 과금 fallback·토큰 복제·임의 OAuth 제공은 하지 않는다.
- M1~M5 실행·맥락·경험과 병렬 그룹 기록은 기존 SQLite와 분리한 로컬 JSON이다. DB migration은 없다. 사용자 범위 밖 원문은 전송하지 않는다.
- ctx-kit 설치는 완료; 자동 Git hook·commit·push 없음. 설치 검증 명령은 [사용법](../ctx-kit.md).
- M7은 R1 G0/G0.5 기반만 구현했고 R2/R3 원격 연결은 설계 단계다. 로그인 후 화면 잠금과 잠자기/로그아웃/재부팅 후 첫 로그인 전을 구분한다.
  CLI 인증 복제·원격 잠금 해제·기존 원문 자동 공유·공개 listener·영구 전원/계정 설정 변경은 하지 않는다.

## Source Documents

- [현재 실행 방법](../../README.md) · [M0 실행 검증](../m0-runtime-validation.md)
- [M7 원격 작업 설계](../remote-access-design.md) · [M7-R0 기술 검증 실행 계획](../remote-access-validation-plan.md)
- [M7-R1 상세 설계](../m7-r1-runtime-design.md) · [실행 계획](../m7-r1-implementation-plan.md) · [Claude 검토](../m7-r1-claude-review.md)
- [제품 목적](../product.md) · [아키텍처](../architecture.md) · [전체 계획](../plan.md)
- [D0~D6 회고·검색 설계](../ux-memory-design.md)
- [P2 구현과 미검증 항목](../p2-macos-experiment.md)
