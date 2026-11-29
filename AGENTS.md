# AGENTS.md — ConsolePort_BugFix

## 역할

ConsolePort 애드온 스택의 **읽기 전용 진단 기록기**. 게임 동작(타겟, 바인딩, 매크로,
CVar, ConsolePort 설정)을 절대 바꾸지 않는다. 기록이 필요 없으면 애드온을 끄는 것이
유일한 중지 방법이다.

## 파일

- `ConsolePort_BugFix.toc` — Interface `120105, 120107, 16001`, `SavedVariables: CPBugFixDB`,
  `IconTexture`, 파일 목록. `RequiredDeps: ConsolePort` 로 ConsolePort 뒤에 로드.
- `ConsolePort_BugFix.lua` — 파일명은 `ConsolePort_BugFix.lua`(폴더·toc·lua 동일)이고
  SV 전역은 `CPBugFixDB` 다. 기록 로직(`diag.beats`/`diag.session` 하트비트),
  채팅 명령 핸들러, 오프라인 큐, RPC 브리지를 모두 담는다.
  요청·응답 경로는 `WTF/Account/<계정ID>/SavedVariables/CPBugFixDB.lua`.
- `tests/bugfix.lua` — 게임 없이 도는 스텁 하네스(명령·큐 검증 포함).
- `scripts/deploy.sh` — 테스트 → 백업 → 복사 → sha256 검증.
- `docs/design.md` — 필드·시점 결정.

## 규칙

1. 모든 클라이언트 읽기는 `pcall` 로 감싼다. 실패는 `CPBugFixDB.errors` 최근 5개에만
   남기고 스냅샷 값은 `false` 로 둔다.
2. `issecretvalue`/`canaccessvalue` 로 시크릿 값을 걸러 절대 저장·`tostring` 하지 않는다.
3. 프레임을 만들거나 수정·훅하지 않는다. 이벤트용 `CPBugFixEvents` 프레임 1개만 허용.
4. `SetBinding`, `SetCVar`, `SetAttribute`, `RunMacro` 등 쓰기 API를 추가하지 않는다.
5. 필드는 최신 값만 유지한다(히스토리 배열 금지). `errors` 만 5개 상한.
   `beats` 는 2초마다 증가하는 카운터, `session` 은 로드당 1회 생성한다.
6. 채팅 명령: `state`/`key`/`macro`/`cpeq`/`status`/`dump` 는 읽기 전용이다.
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
   (기준 `passed=202 failed=0`, 줄어들지 말 것) → `scripts/deploy.sh` →
   저장소/설치본 `sha256sum` 일치 확인 → commit → push.
10. 강제 푸시·게임 실행·`/reload`·WTF 편집·ConsolePort 설정 변경 금지.
11. 버전을 올릴 때 `.toc` 와 `M.Version` 을 함께 고치고 CHANGELOG 에 적는다.

## 금지

- 게임 동작 변경, 다른 애드온 상태 변경, 파일 기록 이외의 부작용.
- 진단 목적의 전역 error 핸들러 교체, 훅 설치.
