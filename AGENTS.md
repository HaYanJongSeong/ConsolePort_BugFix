# AGENTS.md — ConsolePort_BugFix

## 역할

ConsolePort 애드온 스택의 **읽기 전용 진단 기록기**. 게임 동작(타겟, 바인딩, 매크로,
CVar, ConsolePort 설정)을 절대 바꾸지 않는다. 기록을 멈추려면 애드온을 끄거나
ConsolePort 설정 `BugFixRecord`(0.1.17, 기본 켜짐)를 끈다 — 그 경우 마지막 `diag`는
그대로 남고 새 오류도 기록되지 않는다.

## 파일

- `ConsolePort_BugFix.toc` — Interface `120105, 120107, 16001`, `SavedVariables: CPBugFixDB`,
  `IconTexture`, 파일 목록. `RequiredDeps: ConsolePort` 로 ConsolePort 뒤에 로드.
- `ConsolePort_BugFix.lua` — 파일명은 `ConsolePort_BugFix.lua`(폴더·toc·lua 동일)이고
  SV 전역은 `CPBugFixDB` 다. 기록 로직(`diag.beats`/`diag.session` 하트비트),
  채팅 명령 핸들러, 오프라인 큐, RPC 브리지를 모두 담는다.
  요청·응답 경로는 `WTF/Account/<계정ID>/SavedVariables/ConsolePort_BugFix.lua`.
- `tests/bugfix.lua` — 게임 없이 도는 스텁 하네스(명령·큐 검증 포함).
- `scripts/deploy.sh` — 테스트 → 복사 → sha256 검증(백업 사본 없음 — git 이력이 기록).
- `docs/design.md` — 필드·시점 결정.

## 규칙

1. 모든 클라이언트 읽기는 `pcall` 로 감싼다. 실패는 `CPBugFixDB.errors` 최근 5개에만
   남기고 스냅샷 값은 `false` 로 둔다.
2. `issecretvalue`/`canaccessvalue` 로 시크릿 값을 걸러 절대 저장·`tostring` 하지 않는다.
3. 프레임을 만들거나 수정·훅하지 않는다. 이벤트용 `CPBugFixEvents` 1개만 허용. 오류창 대체 모드에서는 `ScriptErrorsFrame`의 LUA_WARNING 등록 전환만 예외다.
4. `SetBinding`, `SetCVar`, `SetAttribute`, `RunMacro` 등 쓰기 API를 추가하지 않는다.
5. 진단은 현재 `diag`와 직전 `previousDiag` 한 개만 유지한다(히스토리 배열 금지).
   `errors`는 5개 상한이다.
   `beats` 는 2초마다 증가하는 카운터, `session` 은 로드당 1회 생성한다.
6. 채팅 명령: `state`/`key`/`macro`/`cpeq`/`status`/`dump` 는 읽기 전용이다.
    `record on|off`(0.1.17)는 자기 설정 `BugFixRecord` 만 바꾸며 패널 콜백과 같은
    적용·레지스트리 쓰기 경로를 탄다. RPC 화이트리스트에는 넣지 않는다.
   핸들러는 print 를 감싸지 않고 문자열 배열을 반환하며, `emit` 이 채팅에 한 줄씩
   출력한다. `click` 은 `_G[name]` 이 Button/CheckButton 이고 `InCombatLockdown()` 이
   false 일 때 `Click('LeftButton')` 1회만 허용한다. 다른 프레임 변경·보호 설정
   변경·`SetBinding`/`SetCVar` 호출은 금지한다.
7. 오프라인 큐: `CPBugFixDB.queue` 는 최대 10개. 자기 `ADDON_LOADED` 에서만 실행하고,
   `/cpbugfix` 접두사 + 허용 명령만 통과시킨다. 실행 후 큐를 비우고
   `queueLog` 에 `{at,cmd,ok,reason}` 최대 20개를 남긴다.
8. RPC 프로토콜: 요청은 `CPBugFixDB.rpc` = `{ id, cmd }` 또는 그 배열. 자기
   `ADDON_LOADED` 에서 화이트리스트(state/key/macro/cpeq/status/dump, click 은
   전투 중이 아닐 때만) 검사 후 실행. 단일 결과는 `rpcResult`, 여러 결과는
   `rpcResults` 배열에 `{ id, ok, at, lines(<=20), reason }` 로 쓴다. `rpcDone =
   true` 를 기록하고 `rpc` 는 지우지 않는다. 왕복에는 재로그인과 SV 디스크 기록이
   필요하다. `SetBinding`/CVar/기타 슬래시/전투 중 click 은 `ok=false` + `reason`.
   `/cpbugfix rpc` 는 상태만 읽는다.
9. 개발 루프: `luajit -b ConsolePort_BugFix.lua /dev/null` → `luajit tests/bugfix.lua`
   (기준 `passed=312 failed=0`, 줄어들지 말 것). 게시·설치 검증은 아래 릴리스 절차를 따른다.
10. 강제 푸시·게임 실행·`/reload`·WTF 편집 금지. ConsolePort 설정은 자기 키
    `BugFixRecord` 하나만 쓴다(0.1.17 `record` 명령·패널 콜백 경로).
11. 버전을 올릴 때 `.toc` 와 Lua의 `M.Version` 대입을 함께 고치고 `CHANGELOG.md`에 적는다.

## 릴리스마다 확인

1. 테스트가 통과하고 게시 승인을 받은 뒤, GitHub `origin`
   (`HaYanJongSeong/ConsolePort_BugFix`)이 **비공개**인지 확인하고 릴리스 커밋을
   푸시한다. 원격 브랜치의 커밋이 릴리스 커밋과 같은지 확인한다.
   비공개 여부를 확인할 수 없으면 푸시하지 않는다.
2. 배포 승인을 받은 뒤 Miriam과 Steam Deck 각각의 `Interface/AddOns/ConsolePort_BugFix`
   설치본에서 `.lua`와 `.toc`의 `sha256sum`을 릴리스 소스와 비교한다. 양쪽이 모두
   일치해야 설치 검증 완료로 기록한다. 접속 실패·경로 미확인·해시 불일치는 검증 미완료로 남긴다.
3. 릴리스 버전, 원격 커밋 ID, 파일별 해시와 두 기기의 확인 결과를 기록한다.
   설치 확인을 위해 게임을 실행하거나 `/reload`하지 않는다. 폰에는 저장소나 설치본을 복사하지 않는다.

## 금지

- 게임 동작 변경, 다른 애드온 상태 변경, 파일 기록 이외의 부작용.
- 진단용 훅 및 핸들러 교체 금지. 사용자 요청으로 추가한 0.1.22 오류창 대체 모드만 예외: 12.1.x에서 자신의 처리기와 LUA_WARNING 등록만 복원하고 타 처리기를 덮어 복구하지 않는다.
