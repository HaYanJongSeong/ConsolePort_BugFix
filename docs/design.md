# Design — ConsolePort_BugFix

## 목적

ConsolePort 계열 애드온을 쓰는 환경에서, 채팅 명령 없이도 SavedVariables 파일만
열어 최신 상태를 확인할 수 있게 한다. 기록은 별도 애드온으로 분리해 필요 없을 때
애드온 목록에서 끄면 완전히 멈추게 한다. `## RequiredDeps: ConsolePort` 로
ConsolePort 뒤에 로드된다.

## 저장 구조

`SavedVariables: CPBugFixDB` (계정 공통, 캐릭터별 아님). 파일명은
`ConsolePort_BugFix.lua` 이지만 전역/SV 이름은 `CPBugFixDB` 인 불일치가 있다.

```
CPBugFixDB = {
  diag = {
    version = <string>,          -- own addon version, e.g. '0.1.3'
    savedAt = <number>,          -- last write time()
    at = <number>,               -- alias of savedAt (backward compat)
    session = '<time>-<6chars>', -- one per load
    beats = <number>,            -- +1 per 2 s heartbeat
    loadedAddons = { [addonName] = { loaded = <bool>, version = <string|nil> } },
    bindings = { PAD1..PAD8, ALT-PAD4, ALT-PAD2, PAD4, PAD2 = <string|false> },
    units = { target, targetHostile, softenemy, softfriend, softinteract, mouseover = <bool> },
    hover = { frame, foci, parentChain, tooltip = <string|false> },
    smart = {
      cpeq = { version, castmode, bindingKey, step } | false,
      button = { type, step, macrotext, macroItem1, macroSpell1, shown, enabled, name } | false,
      clearButton = { ... } | false,
      binding = { pad4, altPad4, set },
      db = { mode, castmode, anchor, bindMode, bind, spellName, spellId, item, xhair } | false,
      bindPAD4, bindAltPAD4,      -- mirrors of binding.pad4/altPad4
      inCombat = <bool>,
    },
    smartAt = <number>,
  },
  errors = { { at = <number>, msg = <string> }, ... up to 5 },
}
```

- `diag`는 현재 로드의 최신 값만 유지한다. 첫 자체 `ADDON_LOADED`에서
  SavedVariables를 인수한 뒤 기존 `diag`를 같은 `CPBugFixDB`의 `previousDiag`에
  보존하고 새 `diag`를 만든다. 직전 스냅샷 한 개만 유지한다.
- `errors` 는 이 애드온 자체의 pcall 실패만 담는다(다른 애드온 오류를 가로채지 않음).
- `false` 는 "값을 읽을 수 없음/없음"을 뜻하며, Lua 가 `nil` 을 저장하지 않기 때문에
  키를 항상 파일에 남기려고 쓴다.

## 생존 판별

`session`과 `beats`는 스냅샷이 어느 로드에서 수집됐는지 보여 준다. 하트비트는
`beats`, `savedAt`, 스냅샷을 메모리에서 갱신한다. 디스크 저장은 WoW가 담당하므로
`savedAt`은 파일 저장 시각이 아니며 파일만으로 현재 기록 여부를 판별할 수 없다.

## 시점

| 시점 | 동작 |
| --- | --- |
| 파일 로드 직후 | 등록만 (`ensureFrame()`). 기록 금지 — 0.1.8(P10) |
| 자신의 `ADDON_LOADED` | `adoptSaved()` → `initOnce()`(세션 생성 + 스냅샷 1회 + hover 강제, 중복 실행 방지) → 큐·RPC |
| 초기화 후 감시 대상의 `ADDON_LOADED` | 강제 스냅샷 + hover 강제 (큐·RPC 재실행 없음) |
| `PLAYER_LOGIN` | 강제 스냅샷 + hover 강제 |
| 세션 첫 `PLAYER_ENTERING_WORLD` | 강제 스냅샷 + hover 강제 |
| 이후 `PLAYER_ENTERING_WORLD` | 기록하지 않음 |
| `PLAYER_LOGOUT` | 마지막 메모리 스냅샷 + hover 갱신. 하트비트·큐·RPC 재실행 없음 |

Retail 12.1.5.70961의 [생성 API 문서](https://github.com/Gethe/wow-ui-source/blob/ab5cb850a3f65e742959e379c4689353a2f4549f/Interface/AddOns/Blizzard_APIDocumentationGenerated/SystemDocumentation.lua)는
`PLAYER_LOGOUT`을 인자 없는 동기 이벤트로 정의한다. 안전 등록하며 `/reload`와
실제 로그아웃·종료를 구분하지 않는다. 해당 빌드의 실제 이벤트 전달·저장 순서는
게임에서 확인하지 않았다. 두 스냅샷은 같은 클라이언트 관리 SavedVariables에 저장된다.
| 2초 하트비트 | `beats` +1, 스냅샷·`smart`·`savedAt` 무조건 재기록 |
| 0.25초 OnUpdate | hover 4키 중 변경된 키만 기록 |
| `BugFixRecord` 끔 | 위 기록 전부 정지(`diag` 고정, 오류 미기록). 켜면 회전 없이 재개 |

## 안전성

- 모든 클라이언트 읽기는 `pcall`. 실패 시 `errors` 에 남기고 필드는 `false`.
- `issecretvalue`/`canaccessvalue` 로 시크릿 값 차단. 프레임 이름·툴팁 텍스트 포함.
- 프레임 생성은 `CPBugFixEvents` 1개뿐이며, 다른 프레임을 만들거나 이동·표시·숨김·
  훅하지 않는다.
- `SetBinding`, `SetCVar`, `SetAttribute`, 매크로 실행 등 쓰기 API 없음.
- 슬래시 명령은 채팅 출력과 `clear`(사용자 명시 요청) 외에 부작용이 없다.

## 폐기한 대안

- ConsolePort_SmartExtraButton 안에 유지: 기록이 필요 없는 사용자도 항상 기록하게
  되므로 분리했다.
- `RequiredDeps` 없음: 0.1.2 에서 ConsolePort 뒤에 묶기 위해
  `RequiredDeps: ConsolePort` 로 바꿨다.
- 히스토리 배열: 현재 스냅샷과 직전 스냅샷 한 개만 유지한다.
- smart 서명 비교 후 조건부 쓰기: 하트비트가 매 2초 값을 바꾸므로 이득이 없어
  무조건 쓰기로 바꿨다.

### Smart 아이콘 기록

`CPBugFixDB.diag.smart.icon`은 Smart의 공개 API가 반환한 스칼라만 복사한다. API가 없거나 실패하면 `false`다. `status`와 `dump`의 `recordedAt`은 `diag.smartAt`과 같으며, 명령 실행 시점에 다시 읽지 않는다. `version`은 샘플을 제공한 Smart 런타임 버전이다. `diag`는 게임 실행 중 메모리에서 갱신되고, 디스크의 SavedVariables는 WoW가 마지막으로 직렬화한 기록이다. 강제 저장하지 않는다.

## Retained Smart and blocked evidence (0.1.16)

`diag.lastSmartPayload` keeps one non-empty Smart payload sample per session.
A merely indexed inactive candidate is not a payload. `diag.lastBlockedSlots`
keeps one blocked sample per known Y slot, with cached LAB state and reason,
slot visibility, icon and background properties, and the sampled shared overlay.
Each row has its own `at` and `beat`; rows need not come from the same sample.
The deployed getter does not expose a tint marker. RGB values are texture vertex
colors, not rendered pixels.

An empty logout snapshot still replaces `diag.smart` but does not erase retained
rows. The first load rotates those rows with `previousDiag` and starts fresh.
The 2-second poll and existing lifecycle snapshots can miss state changes between
samples. After a frame delay, one current sample serves the advanced beat count;
there is no backfill of past visual states.

## Crossbar glow evidence (0.1.15)

Look up the same `LibActionButton-1.0` registry entry as ConsolePort via
`LibStub:GetLibrary(major, true)` (retail baseline minor 171). The prepared LAB
patch adds `LAB:GetSmartCrossbarGlowState(button)` without changing the minor;
feature-detect the method. Its two returns are the last evaluated state
(`ready`, `blocked`, or `unknown`) and a reason string. `labGlow` records those
returns and the reported minor. An absent API is not `unknown/not-evaluated`.

`readinessGlow` keeps the legacy border observation below. `sharedOverlayGlow`
reads `shown`, `visible`, and `effectiveAlpha` from the deployed LibButtonGlow
`button.__LBGoverlay` when present. Stock procs and Crossbar readiness share that
frame; neither its presence nor the cached LAB decision establishes what caused
it to show or whether glow pixels were drawn.

## Record gate setting (0.1.17)

One ConsolePort native setting: `BugFixRecord`, `Data.Bool(true)`, registered
with `ConsolePort:AddVariables` under panel head `BugFix`
(`define('BugFix', INTERFACE_LABEL, 2)`), following the FishAssist pilot:
`CPAPI.LinkEnv` first (Define/Data/db), `ConsolePort:GetData()` fallback,
`db('Settings/BugFixRecord')` reads/writes backed by `ConsolePortSettings`,
and a `RegisterSafeCallback('Settings/BugFixRecord', ...)` handler receiving
`(owner, value)`. Registration is guarded: without CP/AddVariables the
in-memory default `true` preserves the pre-0.1.17 always-record behaviour
(CP is a RequiredDeps, per the toc, but the guard stays). There is no legacy
own-SV setting to seed — the setting did not exist before 0.1.17.

The gate sits at the recording entry points, not in the readers: `record()`
returns the existing `diag` untouched, `snapshotHover()`/`snapshotSmart()`
return before creating anything, and the heartbeat tick consumes its
accumulator but skips `ensureSession()`/`beats`/`record()` while off, so no
sample is written, no read runs, and no new `errors` entry can appear. Slash
`status`/`dump` keep reading the last snapshot. `/cpbugfix record on|off`
applies through the same path as the panel callback and then writes the
registry value, so the panel reflects the slash change; the toggle is
debug-logged as one chat line (`CPBugFix: record=<bool> source=<source>`),
with the callback echo of a slash write deduped by the equal-value no-op.

Rotation is unchanged for loads that start with recording on. A load that
starts with recording off does not rotate: the adopted `diag` stays as-is
(no `previousDiag` move, no new session), and turning the setting back on
resumes in place — the next load with recording on rotates as before. No new
rotation was invented for the toggle itself.

Rejected for this release: a `Button` datapoint that would run `clear` from
the panel (clear stays slash-only), and adding `record` to the offline-queue
or read-only RPC whitelists (it is a setting write, reachable by direct
slash and the CP panel only).

## Crossbar render and input evidence (0.1.14)

Miriam retail source inspected read-only: `ConsolePort_Bar/Controller/Manager/Manager.lua`
(SHA-256 `704b94312aae5d13ef124eb7183bd3a65996fdc38eec271e3a9067ec381ef876`)
and deployed `ConsolePort/Libs/External/LibActionButton-1.0/LibActionButton-1.0.lua`
(SHA-256 `00acedd8d5a20713a57ce803ca30660a733738dab6f4078c679dfd3e6d359573`).
Manager accepts the named Group and Cluster Y widgets; LAB draws on `button.icon`.
Record both slots independently rather than equating a visible slot or the Smart
presentation provider with the effective input binding. The readiness region is
anonymous and held in a private LAB weak map. A unique region with the deployed
border path, OVERLAY/1, ADD blend and gold RGB is reported as a signature match;
no match, ambiguity or unreadable signature leaves it absent, not `false`.
This does not identify a native proc glow or guarantee provider ownership.

Use `GetBindingAction(key, false/true)` directly for base/effective commands.
`ConsolePort/Controller/Layers.lua` constructs `ConsolePortLayerProxyN` buttons
and wires tap behavior in secure scripts. Raw `GetAttribute` observations are not
an execution trace; missing attributes are not synthesized from those scripts.
Target frames are converted to readable names; no frame reference or raw read
exception enters the new fields. Recording uses existing snapshot timing,
including `PLAYER_LOGOUT`; it does not trigger reload or serialize to disk.
