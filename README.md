# ConsolePort_BugFix

0.1.23: 12.1.x 로그인 후 `/cpbugfix quiet on|off`로 Lua 오류창 대체(기본 켬)를 전환한다. `/cpbugfix quiet`는 상태, `bugs`는 최근 5종, `bugs 1`은 첫 항목의 호출 경로를 표시한다. 기록을 끄면 기존 처리기로 복귀한다. 보호 동작 경고는 기록만 한다. 12.2의 SCRIPT_ERROR는 수집 전용이다.

`python scripts/incidents.py --stack`은 General.log와 최신 계정 저장본의 incidents(최근 20종)를 각각 JSON으로 출력한다. 두 출처는 중복될 수 있어 합산하지 않는다. 저장본 시각은 로그아웃·리로드 기준이며 외부 공유 전 개인정보를 지운다.

ConsolePort 애드온 스택용 **읽기 전용 진단 기록기**다. 게임 동작을 바꾸지 않고, 현재
스냅샷을 `CPBugFixDB.diag`에 기록한다. 필요 없으면 애드온 목록에서 이 애드온을 끄거나,
ConsolePort 설정의 `진단 기록`(`BugFixRecord`, 기본 켜짐)를 끄면 기록이 멈춘다(설정 끔 상태에서는 마지막
스냅샷이 그대로 남고 `status`는 그 값을 계속 읽는다). `## RequiredDeps: ConsolePort` 로
ConsolePort 뒤에 로드된다.

> WoW가 관리하는 계정 공통 SavedVariables 파일은
> `WTF/Account/<계정ID>/SavedVariables/ConsolePort_BugFix.lua`이며,
> 그 안의 전역 테이블 이름은 `CPBugFixDB`다.

## 살아 있는 기록인지 판별

마지막으로 저장된 기록이 어느 로드에서 수집됐는지 두 값으로 구분한다.

- `diag.session` — 이번 로드에서 한 번 생성되는 `"<time()>-<6자리 코드>"`.
- `diag.beats` — 로드 이후 2초마다 1씩 증가하는 카운터.

하트비트는 메모리만 갱신한다. 디스크의 SavedVariables는 WoW가 로그아웃·종료·
`/reload` 때 저장하므로 파일의 `beats`가 그대로여도 현재 기록이 멈췄다는 뜻은 아니다.
`diag.version`(자기 버전)과 `diag.savedAt`(마지막 기록 시각)도 함께 기록한다.

Smart 아이콘은 `diag.smart.icon`에 기록한다. `status`와 `dump`는 `recordedAt` 시점의 메모리 샘플을 보여준다. 디스크 파일은 WoW가 마지막으로 저장한 기록이며 실시간 상태가 아니다.

로그인이나 `/reload`로 애드온을 다시 불러오면 같은 SavedVariables 파일에서
기존 `diag`를 `CPBugFixDB.previousDiag` 한 칸에 보존하고 새 `diag`를 시작한다.
`PLAYER_LOGOUT`을 받으면 하트비트를 기다리지 않고 현재 스냅샷을 갱신한다.
이 이벤트만으로 `/reload`와 실제 로그아웃·종료를 구분하지 않으며 디스크 저장은 WoW가 맡는다.

## 기록 내용

`CPBugFixDB.diag` (현재 로드의 최신 스냅샷, 히스토리 배열 없음):

- `version` — 이 애드온 버전(현재 `0.1.17`).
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
  이름과 부모 체인은 `GetMouseFoci()`의 첫 항목을 기준으로 하며, 유효하지 않으면 `GetMouseFocus()`를 사용한다.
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

- 강제 기록(값 비교 없음): 애드온 자신의 `ADDON_LOADED`(`adoptSaved()` 직후,
  파일 스코프는 등록만), 초기화 후 감시 대상 애드온의 `ADDON_LOADED`, `PLAYER_LOGIN`,
  세션 첫 `PLAYER_ENTERING_WORLD`(로그인·`/reload` 직후), `PLAYER_LOGOUT`.
- SmartExtraButton이 늦게 로드되면 다음 하트비트 전에 `/cpbugfix dump`와
  `/cpbugfix cpeq`에 최신 정보가 반영된다. 큐·RPC는 다시 실행하지 않는다.
- 2초마다: `beats` +1 후 **무조건** 전체 스냅샷과 `smart`, `savedAt` 을 다시 쓴다
  (하트비트 때문에 어차피 값이 바뀌므로 비교하지 않는다).
- hover 는 별도 0.25초 폴링에서 **값이 바뀐 키만** 기록한다.
- `BugFixRecord` 가 꺼져 있으면 위 기록 시점 전체(강제 기록 포함)가 멈춘다: `diag`는
  마지막 값 그대로이고 오류도 새로 기록되지 않는다. 다시 켜면 회전 없이 같은 세션에서
  이어서 기록한다(다음 로드 때만 오늘날처럼 `previousDiag`로 회전한다).

## 명령

```
/cpbugfix                 인자 없음 = status 와 동일
/cpbugfix state           한 줄: version, beats, PAD4/ALT-PAD4 액션,
                          CPEQButton macrotext 앞 80자, bindMode/spell/item
/cpbugfix key [키]        GetBindingAction(키) 결과(기본 PAD4)
/cpbugfix macro [이름]    GetMacroIndexByName/GetMacroBody 결과(기본 CPEQ_Y)
/cpbugfix cpeq            diag.smart 요약(최대 5줄)
/cpbugfix click <버튼명>  _G[버튼명]이 버튼이고 비전투 상태가 확인되면 Click('LeftButton') 1회 호출.
                          전투 중이면 거부 메시지. 다른 프레임·보호 설정 변경 없음.
/cpbugfix rpc             rpc/rpcResult 상태 요약(읽기 전용)
/cpbugfix status          버전·기록 시각·세션·beats·오류 수·PAD4/유닛/hover 요약
/cpbugfix dump            현재 스냅샷 요약(10줄 이내, beats/session 포함)
/cpbugfix clear           diag 와 errors 초기화(사용자 요청 시)
/cpbugfix record on|off   BugFixRecord 켜기/끄기(콘솔포트 설정에도 그대로 반영).
                           인자 없음은 현재 상태만 출력
/cpbugfix fixb            비전투 중 CPEQ_Clear 매크로 정규화(0.1.19): 누락된
                          /stopspelltarget·/stopcasting·/cleartarget는 순서대로 앞에 넣고,
                          /dismount [mounted]가 없으면 마지막 줄에 추가한다(이미 있으면
                          중복·이동 없음). 다른 줄은 그대로 두고 readback으로 검증한다.
```

## ConsolePort 설정

- `BugFixRecord` — Bool, 기본값 `true`. ConsolePort 설정 패널의 `BugFix` 그룹에
  `Record Diagnostics` 로 등록된다. 값이 바뀌면 즉시 적용되고 채팅에 한 줄로 남는다.
- 꺼져 있으면 하트비트·hover 폴링·강제 기록이 모두 멈춰 `diag`가 마지막 스냅샷으로
  고정된다. 애드온 로드 시점에 꺼져 있어도 저장된 `diag`를 회전시키지 않고 그대로 둔다.
- `/cpbugfix record on|off` 는 같은 경로(적용 후 ConsolePort 레지스트리 쓰기)로 동작하므로
  패널 표시도 함께 바뀐다. 설정 쓰기이므로 RPC 화이트리스트에는 넣지 않았다.
  `clear`용 Button 설정은 제공하지 않는다(clear는 슬래시 전용으로 유지).
- ConsolePort가 없으면 기본값 `true`(이전처럼 항상 기록)를 쓴다. 슬래시 토글은 그 세션의
  메모리 게이트만 바꾼다.

`state`/`key`/`macro`/`cpeq`/`rpc`/`status`/`dump` 는 읽기 전용이다. `click` 은 위 조건에서만
실행되는 유일한 프레임 조작 명령이고, `record` 는 자기 설정(`BugFixRecord`)만 바꾸는
설정 명령이다. `fixb` 는 비전투 중에 `CPEQ_Clear` 본문만 정규화하는 매크로 수정 명령으로,
완성된 본문에서는 아무것도 바꾸지 않는다(멱등). 모든 클라이언트 읽기는 pcall·시크릿 가드를 거친다. `SetBinding`/`SetCVar`는
어떤 명령에서도 호출하지 않으며, ConsolePort 설정은 `record`가 자기 키 하나를 쓰는 경우만
호출한다.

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

`click` 은 큐에서도 전투 중이거나 전투 상태를 읽을 수 없으면 거부된다. 큐는 로그인 시점에 한 번만 실행되므로
재실행이 필요하면 다시 로그인한다.

## RPC 왕복 프로토콜(MCP 느낌)

**파일명은 `ConsolePort_BugFix.lua`(애드온 폴더·toc·lua 모두 같은 이름)이고,
SavedVariables 전역은 `CPBugFixDB` 다.** 따라서 요청과 응답은 모두
`WTF/Account/<계정ID>/SavedVariables/ConsolePort_BugFix.lua` 안의 `CPBugFixDB` 테이블에
쓴다.

게임이 꺼진 상태에서 요청을 넣는다(단일 요청 또는 배열):

```lua
CPBugFixDB = CPBugFixDB or {}
CPBugFixDB.rpc = { id = 'req-001', cmd = '/cpbugfix state' }
-- 또는 여러 개:
-- CPBugFixDB.rpc = {
--   { id = 'req-001', cmd = '/cpbugfix state' },
--   { id = 'req-002', cmd = '/cpbugfix cpeq' },
-- }
```

다음 로그인 시 애드온 자신의 `ADDON_LOADED` 에서 화이트리스트 검사 후 실행하고,
응답은 같은 파일에 기록된다. **왕복에는 재로그인이 필요하다.** 파일을 읽기 전에
게임을 종료하거나 `/reload` 해야 SV 가 디스크에 기록된다(이 애드온은 `/reload` 를
직접 실행하지 않는다).

- 단일 요청 → `CPBugFixDB.rpcResult`
- 여러 요청 → `CPBugFixDB.rpcResults` 배열(요청 순서)
- 새 결과를 저장할 때 다른 형식의 이전 결과는 지운다.
- 공통 완료 플래그 → `CPBugFixDB.rpcDone = true`

```lua
CPBugFixDB.rpcResult = {
  id = 'req-001',
  ok = true,              -- false 면 reason 에 거부 사유
  at = <time()>,
  lines = { '<출력 1줄>', '<출력 2줄>' },  -- 최대 20줄
  reason = nil,
}
CPBugFixDB.rpcDone = true
```

- 허용: `/cpbugfix` 로 시작하는 `state`, `key`, `macro`, `cpeq`, `status`, `dump`.
  `click` 은 `InCombatLockdown()` 에서 읽을 수 있는 `false` 를 반환할 때만 허용.
  `click` 결과의 `ok = true` 는 `Click` 호출이 오류 없이 반환됐다는 뜻이며, 게임 동작 성공은 확인하지 않는다.
- 거부: `SetBinding`, CVar, 다른 슬래시 명령, 허용 목록 밖의 `/cpbugfix` 명령,
  전투 중이거나 전투 상태를 읽을 수 없을 때의 `click`. `ok = false` 와 `reason` 이 기록된다.
- `rpc` 는 처리 후에도 **지우지 않는다**(요청을 확인할 수 있게). 따라서 다음 로그인
  에도 같은 요청이 다시 실행된다. 중복 실행을 원하지 않으면 응답을 읽은 뒤
  `CPBugFixDB.rpc = nil` 로 정리한다.
- `/cpbugfix rpc` 는 현재 `rpc`와 `rpcResult` 또는 `rpcResults` 상태만 읽어 채팅에 요약한다.

## 저장 위치

`WTF/Account/<계정ID>/SavedVariables/ConsolePort_BugFix.lua` (계정 공통
SavedVariables, 로그아웃·`/reload` 때 WoW가 디스크에 기록).

## 개발·검증

```
luajit -b ConsolePort_BugFix.lua /dev/null
luajit tests/bugfix.lua
```

현재 기준: `passed=312 failed=0`.

배포:

```
scripts/deploy.sh
```

`Interface/AddOns/ConsolePort_BugFix` 로 복사하고 저장소/설치본 sha256 일치를
확인한다. 대상 경로는 `WOW_ADDONS` 환경변수로 바꿀 수 있다.

### Crossbar 렌더링과 입력 경로

- `diag.smart.crossbar`: Retail Y 슬롯(`ConsolePortGroupCrossbar_PAD4`, `CPB_PAD4`)별
  실제 LAB 아이콘 텍스처, RGB, 탈색, 알파, 표시 상태를 기록한다. `readinessGlow`는
  기존 퀘스트 준비 테두리 서명과 일치할 때만 기록한다. `labGlow`는 지원하는 LAB에서
  마지막 판정(`state`, `reason`)과 라이브러리 부 버전(`minor`)을 기록한다. 실제 표시 여부는
  이 판정으로 추정하지 않는다. `sharedOverlayGlow`에는 관측 가능한 공유 오버레이의
  표시 상태와 유효 알파를 따로 기록한다. 어떤 효과가 오버레이를 켰는지는 알 수 없다.
- `diag.lastSmartPayload`: 적용된 페이로드 값이나 활성 후보가 있는 마지막 Smart 표본 한 개.
- `diag.lastBlockedSlots`: 슬롯별 마지막 `blocked` 표본 한 개. 사유와 당시의 아이콘·배경
  RGB 및 표시 상태를 남긴다. LAB의 비공개 틴트 값이나 렌더링된 픽셀은 기록하지 않는다.
  두 기록의 `at`/`beat`는 각각의 표본 시점이다. 빈 로그아웃 표본으로 지우지 않고, 다음 로드 때
  `previousDiag`로 옮긴 뒤 새 세션의 기록을 시작한다. 2초 주기와 기존 수명주기 이벤트 사이에
  나타났다 사라진 상태는 놓칠 수 있다. 지연 후 과거 표본을 재구성하지 않는다.
- `diag.smart.input`: PAD4, ALT-PAD4 및 읽을 수 있는 Smart 적용/설정 키의 기본·유효
  바인딩을 분리한다. 유효 명령이 직접 CPEQ 클릭, Crossbar 슬롯 클릭,
  `ConsolePortLayerProxyN` 클릭인지 구분한다. 프록시는 읽을 수 있는 실제 속성만
  기록한다. 이 값은 해당 버튼으로 향하는 바인딩의 관측값이며 최종 실행 결과가 아니다.
- 누락 필드는 읽기 불가·미지원·미확인을 뜻한다. `shown=false`/`visible=false`는
  실제로 거짓을 읽은 경우다. WoW가 저장하며 다음 로드에서 `previousDiag`로 회전한다.
