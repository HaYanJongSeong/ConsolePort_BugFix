# ConsolePort_BugFix

ConsolePort 애드온 스택용 **읽기 전용 진단 기록기**다. 게임 동작을 바꾸지 않고, 최신
상태만 `CPBugFixDB.diag` 에 기록한다. 필요 없으면 애드온 목록에서 이 애드온을 끄면
기록이 멈춘다. `## RequiredDeps: ConsolePort` 로 ConsolePort 뒤에 로드된다.

> **파일명과 전역명 불일치:** 애드온 폴더·`.toc`·`.lua` 이름은 `ConsolePort_BugFix`
> 이지만 SavedVariables 전역명은 `CPBugFixDB` 다. 따라서 SavedVariables 파일은
> `WTF/Account/<계정ID>/SavedVariables/CPBugFixDB.lua` 이고, 그 안의 전역 테이블도
> `CPBugFixDB` 다. `ConsolePort_BugFix.lua` 라는 SavedVariables 파일은 생기지 않는다.

## 살아 있는 기록인지 판별

디스크의 SV 파일만 보고 "지금 이 애드온이 로드되어 기록 중인지"를 알 수 있게 두 값을
넣는다.

- `diag.session` — 이번 로드에서 한 번 생성되는 `"<time()>-<6자리 코드>"`.
- `diag.beats` — 로드 이후 2초마다 1씩 증가하는 카운터.

같은 파일을 몇 초 간격으로 두 번 읽었을 때 `beats` 가 증가하고 `session` 이 그대로면
살아 있는 기록이다. `beats` 가 멈춰 있으면 애드온이 꺼졌거나 로드되지 않은 것이다.
`diag.version`(자기 버전)과 `diag.savedAt`(마지막 기록 시각)도 함께 기록한다.

## 기록 내용

`CPBugFixDB.diag` (최신 스냅샷만 유지, 히스토리 배열 없음):

- `version` — 이 애드온 버전(현재 `0.1.4`).
- `savedAt` / `at` — 마지막 기록 시각(`time()`, 없으면 `GetTime()`).
- `session` — 로드별 세션 식별자(`"<time>-<6자리>"`).
- `beats` — 2초 하트비트 카운터.
- `loadedAddons` — `ConsolePort`, `ConsolePort_SmartExtraButton`, `ConsolePort_SoftTip`,
  `ConsolePort_CombatModeCrosshair`, `ExtraQuestButton`, `ConsolePort_BugFix` 의
  `{ loaded, version }`.
- `bindings` — `GetBindingAction` 으로 읽은 `PAD1`~`PAD8`, `ALT-PAD4`, `ALT-PAD2`,
  `PAD4`, `PAD2`. 읽을 수 없으면 `false`.
- `units` — `target`, `targetHostile`, `softenemy`, `softfriend`, `softinteract`,
  `mouseover`.
- `hover` — 마우스 아래 프레임 이름(`unnamed:<타입>` 폴백), `GetMouseFoci()` 상위 5개,
  프레임 + 부모 3단계 체인, 표시 중인 `GameTooltipTextLeft1` 첫 줄. 값이 없으면 `false`.
- `smart` — ConsolePort/SmartExtraButton 읽기 전용 요약(모두 pcall·시크릿 가드):
  - `cpeq` — `CPEQ.Version`, `GetCastMode()`, `GetBindingKey()`, `GetStep()` 계열.
  - `button` — `_G.CPEQButton` 의 `GetAttribute('type'|'step'|'macrotext'|'macroItem1'|
    'macroSpell1')`, `IsShown`, `IsEnabled`, `GetName`. `macrotext` 는 앞 200자.
  - `clearButton` — `_G.CPEQClearButton` 을 같은 방식으로 요약.
  - `binding` — `GetBindingAction('PAD4')`, `GetBindingAction('ALT-PAD4')`,
    `GetCurrentBindingSet()`.
  - `db` — `CPEQDB` 의 `mode`/`castmode`/`anchor`/`bindMode`/`bind`/
    `spell.name`/`spell.id`/`item`/`xhair`.
  - `bindPAD4`/`bindAltPAD4` — `binding.pad4`/`binding.altPad4` 의 평면 별칭(구버전 호환).
  - `inCombat` — `InCombatLockdown()`.
  - 버튼·`CPEQ`·`CPEQDB` 가 없으면 해당 키는 `false`.

`CPBugFixDB.errors` — 이 애드온 자체 pcall 실패만 최근 5개 `{ at, msg }` 로 기록한다.

## 기록 시점

- 강제 기록(값 비교 없음): 파일 로드 직후, 애드온 자신의 `ADDON_LOADED`,
  `PLAYER_LOGIN`, 세션 첫 `PLAYER_ENTERING_WORLD`(로그인·`/reload` 직후).
- 2초마다: `beats` +1 후 **무조건** 전체 스냅샷과 `smart`, `savedAt` 을 다시 쓴다
  (하트비트 때문에 어차피 값이 바뀌므로 비교하지 않는다).
- hover 는 별도 0.25초 폴링에서 **값이 바뀐 키만** 기록한다.

## 명령

```
/cpbugfix                 인자 없음 = status 와 동일
/cpbugfix state           한 줄: version, beats, PAD4/ALT-PAD4 액션,
                          CPEQButton macrotext 앞 80자, bindMode/spell/item
/cpbugfix key [키]        GetBindingAction(키) 결과(기본 PAD4)
/cpbugfix macro [이름]    GetMacroIndexByName/GetMacroBody 결과(기본 CPEQ_Y)
/cpbugfix cpeq            diag.smart 요약(최대 5줄)
/cpbugfix click <버튼명>  _G[버튼명]이 버튼이고 전투 중이 아니면 LeftButton 1회.
                          전투 중이면 거부 메시지. 다른 프레임·보호 설정 변경 없음.
/cpbugfix status          버전·기록 시각·세션·beats·오류 수·PAD4/유닛/hover 요약
/cpbugfix dump            현재 스냅샷 요약(10줄 이내, beats/session 포함)
/cpbugfix clear           diag 와 errors 초기화(사용자 요청 시)
```

`state`/`key`/`macro`/`cpeq`/`status`/`dump` 는 읽기 전용이다. `click` 만 유일한
조작 명령이며 위 조건에서만 실행된다. 모든 클라이언트 읽기는 pcall·시크릿 가드를
거친다. `SetBinding`/`SetCVar`/ConsolePort 설정은 어떤 명령에서도 호출하지 않는다.

## 오프라인 명령 큐

게임을 끈 상태에서 SavedVariables 파일에 명령을 넣어두면 다음 로그인(애드온 자신의
`ADDON_LOADED`)에 자동으로 실행된다.

```lua
CPBugFixDB = CPBugFixDB or {}
CPBugFixDB.queue = {
  '/cpbugfix state',
  '/cpbugfix key PAD4',
  '/cpbugfix macro CPEQ_Y',
  '/cpbugfix cpeq',
}
```

- 최대 10개까지만 실행한다. 문자열이 아니거나 `/cpbugfix` 로 시작하지 않는 항목,
  허용 목록(state/key/macro/cpeq/status/dump/click/clear) 밖의 명령은 거부한다.
- 결과는 채팅에 한 줄씩 출력하고, 실행 후 `queue` 는 빈 배열로 비운다.
- `CPBugFixDB.queueLog` 에 `{ at, cmd, ok, reason }` 를 최근 20개까지 남긴다.

`click` 은 큐에서도 전투 중이면 거부된다. 큐는 로그인 시점에 한 번만 실행되므로
재실행이 필요하면 다시 로그인한다.

## 저장 위치

`WTF/Account/<계정ID>/SavedVariables/CPBugFixDB.lua` (계정 공통 SavedVariables,
로그아웃·`/reload` 때 디스크에 기록). 위의 파일명 불일치 설명을 참고한다.

## 개발·검증

```
luajit -b ConsolePort_BugFix.lua /dev/null
luajit tests/bugfix.lua
```

현재 기준: `passed=149 failed=0`.

배포:

```
scripts/deploy.sh
```

`Interface/AddOns/ConsolePort_BugFix` 로 복사하고 저장소/설치본 sha256 일치를
확인한다. 대상 경로는 `WOW_ADDONS` 환경변수로 바꿀 수 있다.
