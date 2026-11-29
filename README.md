# ConsolePort_BugFix

ConsolePort 애드온 스택용 **진단 기록기**다. 게임 동작을 바꾸지 않고, 최신 상태만
`CPBugFixDB.diag` 에 기록한다. 필요 없으면 애드온 목록에서 이 애드온을 끄면 기록이
멈춘다. 다른 애드온에 대한 의존성은 없다(단독 로드).

## 기록 내용

`CPBugFixDB.diag` (최신 스냅샷만 유지, 히스토리 배열 없음):

- `at` — 마지막 기록 시각(`time()`, 없으면 `GetTime()`).
- `loadedAddons` — `ConsolePort`, `ConsolePort_SmartExtraButton`, `ConsolePort_SoftTip`,
  `ConsolePort_CombatModeCrosshair`, `ExtraQuestButton`, `ConsolePort_BugFix` 의
  `{ loaded, version }`.
- `bindings` — `GetBindingAction` 으로 읽은 `PAD1`~`PAD8`, `ALT-PAD4`, `ALT-PAD2`,
  `PAD4`, `PAD2`. 읽을 수 없으면 `false`.
- `units` — `target`, `targetHostile`, `softenemy`, `softfriend`, `softinteract`,
  `mouseover`.
- `hover` — 마우스 아래 프레임 이름(`unnamed:<타입>` 폴백), `GetMouseFoci()` 상위 5개,
  프레임 + 부모 3단계 체인, 표시 중인 `GameTooltipTextLeft1` 첫 줄. 값이 없으면 `false`.
- `smart` — `ConsolePort_SmartExtraButton` 읽기 전용 요약: `CPEQ` 의
  `Version`/`GetCastMode()`/`GetBindingKey()`/`GetStep()` 계열(pcall), `CPEQButton`·
  `CPEQClearButton` 의 `type`/`step`/`macrotext`(앞 200자)/`IsShown`/`IsEnabled`/이름,
  `CPEQDB` 의 `mode`/`castmode`/`anchor`/`bindMode`/`bind`/`spell.name`/`spell.id`/
  `item`/`xhair`, `GetBindingAction('PAD4')`/`('ALT-PAD4')`, `InCombatLockdown()`.
  값이 없으면 `false`.

`CPBugFixDB.errors` — 이 애드온 자체 pcall 실패만 최근 5개 `{ at, msg }` 로 기록한다.

## 기록 시점

- 강제 기록(값 비교 없음): 애드온 자신의 `ADDON_LOADED`, `PLAYER_LOGIN`,
  세션 첫 `PLAYER_ENTERING_WORLD`(로그인·`/reload` 직후), 파일 로드 직후 1회.
- hover 는 0.25초 폴링에서 **값이 바뀐 키만** 기록한다.
- smart 는 2초 폴링에서 **값이 바뀐 경우에만** 다시 쓴다(문자열 시그니처 비교).

## 명령

```
/cpbugfix status   버전·기록 시각·오류 수·PAD4/유닛/hover 요약
/cpbugfix dump     현재 스냅샷 요약(10줄 이내)
/cpbugfix clear    diag 와 errors 초기화(사용자 요청 시)
```

## 저장 위치

`WTF/Account/<계정ID>/SavedVariables/CPBugFixDB.lua` (계정 공통 SavedVariables,
로그아웃·`/reload` 때 디스크에 기록).

## 개발·검증

```
luajit -b ConsolePort_BugFix.lua /dev/null
luajit tests/bugfix.lua
```

현재 기준: `passed=83 failed=0`.

배포:

```
scripts/deploy.sh
```

`Interface/AddOns/ConsolePort_BugFix` 로 복사하고 저장소/설치본 sha256 일치를
확인한다. 대상 경로는 `WOW_ADDONS` 환경변수로 바꿀 수 있다.
