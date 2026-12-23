# Changelog

## 0.1.23 - 2026-12-21

- 버전 중복과 불필요한 이벤트 인자 제거. 큐 거부 처리 통합, RPC 응답은 출력 상한까지만 변환.

## 0.1.22

- Lua 오류창 대체 모드, 세션별 중복 집계와 수동 조회, 로그·저장본 읽기 도구 추가. 보호 동작 알림은 유지.

## 0.1.21 - 2026-12-14

- 프레임 접근 전에 `IsForbidden`을 검사한다. 접근 금지·검사 실패·보호 값이면 해당 객체를 건너뛰고 부모 탐색을 중단해 같은 접근 오류가 누적되지 않도록 했다.
- `dump`와 `diag.actionEvidence`에 Bar·Targeting·LAB의 실제 API 유무와 실제 `frame.OnEvent`와 `ActionBarActionButtonMixin.OnEvent` 일치 건수를 추가했다. 이벤트 등록표별 최대 512개, 공개 버튼명·슬롯 출처 예시 2개만 확인하며 Blizzard 버튼의 등록 슬롯·OnEvent·action 오염도 확인한다. 로그인·로그아웃 표본을 별도로 보존하며 하트비트에서는 재검사하지 않는다. 등록·출처는 오류 원인을 입증하지 않는다.

## 0.1.20 - 2026-12-14

- 통합 Extra의 CPSoftTip 버전과 FishAssist 로그 건수·마지막 이벤트·시각을 독립 애드온 정보와 분리했다. 공개 아이콘 API의 바인딩·후보 판정과 버튼 단계도 기록한다.
- 보호 값 검사 실패 시 읽기를 거부하고 예외 객체를 문자열화하지 않는다. 버튼 메서드 조회 실패가 다른 진단을 중단하지 않도록 했다.

## 0.1.19 - 2026-12-10

- `/cpbugfix fixb`의 `CPEQ_Clear`(계정 매크로, PAD2) 정규화를 확장했다: 누락된 `/stopspelltarget`·`/stopcasting`·`/cleartarget`는 그 순서대로 앞에 넣고, `/dismount [mounted]`가 없으면 마지막 줄에 추가한다. 이미 있는 dismount 줄은 중복·이동하지 않고 다른 줄의 내용과 순서는 유지한다. 전투 가드와 readback 검증은 그대로이며, 완성된 본문은 다시 실행해도 변하지 않는다(멱등). 슬래시 이름은 `fixb` 그대로다.

## 0.1.18 - 2026-12-10

- CP 패널 표시 한글화: `BugFixRecord`의 이름 '진단 기록', 그룹 헤드 '버그픽스'(desc도 한글). 동작·기본값·키는 변경 없음.

## 0.1.17 - 2026-12-09

- ConsolePort 네이티브 설정 `BugFixRecord`(Bool, 기본 `true`, 패널 그룹 `BugFix`)를 추가했다. 꺼져 있으면 하트비트·hover 폴링·강제 기록이 멈추고 마지막 `diag`가 그대로 남으며(`status`는 계속 읽는다) 오류도 새로 기록되지 않는다. 다시 켜면 회전 없이 같은 세션에서 이어서 기록한다.
- 로드 시점에 꺼져 있으면 저장된 `diag`를 `previousDiag`로 회전시키지 않고 그대로 둔다. 켜져 있는 로드의 회전 규칙은 종전과 같다.
- `/cpbugfix record on|off` 를 추가했다. 패널 콜백과 같은 적용 경로를 거쳐 ConsolePort 레지스트리에 쓰고, 변경은 채팅에 한 줄로 남긴다. 인자 없는 `record`는 현재 상태만 출력한다. 설정 쓰기이므로 RPC 화이트리스트에는 넣지 않았고, `clear`용 Button 설정도 추가하지 않았다(clear는 슬래시 전용 유지).
- ConsolePort가 없으면 기본값 `true`(이전의 항상 기록) 동작을 유지한다. 등록은 `CPAPI.LinkEnv` 우선, `GetData` 폴백으로 방어한다.
- 테스트: 목 ConsolePort 레지스트리로 페이로드 형태, 끄기/켜기 게이트, 슬래시 write-through, 패널 콜백, no-CP 폴백, 회전 유지까지 검증 — `passed=312 failed=0`.

## 0.1.16 - 2026-12-03

- 세션별 마지막 비어 있지 않은 Smart 페이로드와 슬롯별 마지막 `blocked` 관측을 보존한다.
- `blocked` 관측에 아이콘·슬롯 배경의 읽을 수 있는 RGB와 표시 상태를 기록한다. 빈 로그아웃 표본은 최신 스냅샷만 갱신한다.

## 0.1.15 - 2026-12-03

- 지원하는 LAB에서 Crossbar 준비 판정과 사유를 읽는다. 기존 테두리 서명과 공유 오버레이 관측은 별도로 기록한다.

## 0.1.14 - 2026-12-03

- 실제 Crossbar Y 슬롯 아이콘의 RGB·탈색·알파·표시 상태와 식별 가능한 퀘스트 준비 테두리를 기록한다.
- 기본/유효 바인딩을 나누고 직접 CPEQ·Crossbar·ConsolePort 프록시 경로 및 읽을 수 있는 프록시 속성을 기록한다. 최종 실행은 추정하지 않는다.
- 읽기 전용 수집과 로드당 직전 스냅샷 1개 보존을 오프라인 테스트로 검증한다.

## 0.1.13 - 2026-12-02

- Retail `GetMouseFoci()`의 첫 프레임으로 hover 이름과 부모 체인을 기록한다.
  첫 항목이 유효하지 않으면 `GetMouseFocus()`로 폴백하며 잘못된 항목은 건너뛴다.
- 전투 상태를 읽을 수 없으면 `click`을 거부한다. 오류 없이 반환한 `Click`은
  호출만 보고하며 게임 동작 성공을 뜻하지 않는다. RPC 재실행 방식은 바꾸지 않았다.

## 0.1.12 - 2026-12-02

- Refresh the current diagnostic snapshot on `PLAYER_LOGOUT` without waiting for the heartbeat. WoW still controls disk serialization.
- Preserve one prior snapshot as `CPBugFixDB.previousDiag` and start a fresh `diag` on every load, including `/reload`. Both use the same SavedVariables file.

## 0.1.11 - 2026-12-02

- Record the Smart icon snapshot in `diag.smart.icon` on the existing heartbeat. `status` and `dump` show the latest recorded sample; WoW still controls disk serialization.

## 0.1.10 - 2026-12-02 (refresh diagnostics for late-loading addons)

- Refresh the in-memory snapshot when a watched addon finishes loading after
  BugFix. SmartExtraButton's metadata and API are visible in `/cpbugfix dump`
  and `/cpbugfix cpeq` without waiting for the heartbeat.
- Refresh again at login and the first world entry after initialization.
  Queue and RPC replay still run on BugFix's own load event only. WoW owns
  SavedVariables writes to disk.

## 0.1.9 - 2026-11-30 (clear stale RPC results)

- When a new RPC result is recorded, clear the previous result in the other
  format: a single result clears `rpcResults`, and a batch clears `rpcResult`.
  `/cpbugfix rpc` now reports only the current results after either transition.
- Regression coverage checks both transitions with persisted results, including
  the SavedVariables fields and `/cpbugfix rpc` output.

## 0.1.8 - 2026-11-30 (adopt order: file scope must not record first)

- **P10 (Medium): `adoptSaved()` really adopts now.** The file scope used to run
  `ensureSession()` / `record(true)`, which created `db.diag` (and, on a failing
  read, `db.errors`) *before* the addon's own `ADDON_LOADED` merged the
  SavedVariables. That merge only adopts keys that are still nil, so the
  `diag` / `errors` / `queueLog` on disk were silently dropped on every load —
  exactly the opposite of what the comment claimed ("merge, then normalize").
- Fix: file scope now registers only (`ensureFrame()`); the bootstrap moved into
  `initOnce()`, called from our own `ADDON_LOADED` right behind `adoptSaved()`
  and guarded by `adopted` / `bootstrapped` so it can run exactly once. The
  heartbeat `OnUpdate` poll is skipped until the bootstrap ran, so no path can
  recreate `db.diag` before adoption.
- `initOnce()` performs the per-load normalization *after* the merge: the adopted
  `session` / `beats` belong to the previous load and are dropped, then
  `ensureSession()` mints this load's session and resets `beats` to 0.
- A repeated own `ADDON_LOADED` still forces a snapshot (documented behaviour)
  but never mints a second session or duplicates adopted data.
- `queue` / `rpc` handling is untouched: the offline queue still runs in the
  same `ADDON_LOADED` pass, after adoption.
- Tests: new section P (file scope writes nothing, saved `diag`/`errors`/
  `queueLog` adopted, `initOnce` idempotent, heartbeat lands in the global) and
  section N updated for the adopted `diag` — `passed=224 failed=0` (0.1.7의 202).

## 0.1.7 - 2026-11-29 (event registration guard)

- All three `RegisterEvent` calls now go through a local `RegisterEventSafe`
  (`Secret` / `EventValid` / `RegisterEventSafe`, copied into this file from
  ConsolePort_SoftTip's `C_EventUtils.IsEventValid` +
  `pcall(frame.RegisterEvent, ...)` pattern; no shared module). An event this
  client does not know, or refuses to register, is skipped silently instead
  of throwing.
- Why it matters: registration runs at file scope, deliberately **not** inside
  the addon's own `ADDON_LOADED` handler (that handler cannot run before the
  events are registered, so the file-scope placement is kept and commented).
  A throw there aborted file scope before `ensureSession()` / `record()` and
  killed the addon.
- The skipped count is reported as `eventsSkipped=<n>` on one line of
  `/cpbugfix status` (both the "no snapshot yet" and the normal branch).
- TOC `## Interface` stays `120105, 120107, 16001`, now identical to
  ConsolePort_SoftTip and ConsolePort_SmartExtraButton.
- Tests: 2 event-guard regression scenarios (O1 `IsEventValid` false, O2
  `RegisterEvent` throw) — `passed=202 failed=0` (0.1.6의 191).

## 0.1.6 - 2026-11-29

- Expose `CPBugFix.Version` explicitly (`_G.CPBugFix.Version`) and print `version=` on the first line of `/cpbugfix status`; a test asserts the toc `## Version` equals `M.Version`.
- Adopt `CPBugFixDB` in the addon's own `ADDON_LOADED` instead of at file scope (orphan-table bug): the client loads the SavedVariables after the file ran, so the file-scope table was never the one on disk; values are merged into our table, the global is restored to it, and normalization runs after the merge.

## 0.1.5 - 2026-11-29

- Add an RPC request/response bridge for file-based round trips with the calling
  session. `CPBugFixDB.rpc` is a `{ id, cmd }` request or an array of them; on the
  addon's own `ADDON_LOADED` each request is whitelist checked, run, and its
  output collected into result lines (max 20) that are also printed to chat.
  - Single request → `CPBugFixDB.rpcResult`; multiple → `CPBugFixDB.rpcResults`
    in request order. Each result is `{ id, ok, at, lines, reason }`.
  - `CPBugFixDB.rpcDone = true` marks a processed batch. `rpc` is never cleared
    by the addon.
  - Whitelist: `/cpbugfix` + state/key/macro/cpeq/status/dump; click only when
    `InCombatLockdown()` is false. SetBinding, CVars, foreign slash commands and
    unknown `/cpbugfix` commands get `ok=false` with a reason.
  - `/cpbugfix rpc` prints a read-only status summary.
- Command handlers return line arrays; `collectLines` caps RPC output at 20 lines
  and includes the refusal reason. `print` is never wrapped.
- README/AGENTS document the protocol: addon file is `ConsolePort_BugFix.lua`,
  SavedVariables global is `CPBugFixDB`, request/response paths, and that a round
  trip needs re-login plus a SavedVariables disk write.
- Tests: 174 checks.

## 0.1.4 - 2026-11-29

- Add chat utility commands for fast in-game inspection/manipulation from the
  calling session. Game behaviour is unchanged: no binding, CVar, macro or
  ConsolePort setting is written.
  - `/cpbugfix state` — one line: version, beats, PAD4/ALT-PAD4 actions,
    CPEQButton macrotext (first 80 chars), bindMode/spell/item.
  - `/cpbugfix key [key]` — `GetBindingAction(key)`, default PAD4.
  - `/cpbugfix macro [name]` — `GetMacroIndexByName`/`GetMacroBody`, default CPEQ_Y.
  - `/cpbugfix cpeq` — `diag.smart` summary, at most 5 lines.
  - `/cpbugfix click <name>` — one `LeftButton` click only when `_G[name]` is a
    Button/CheckButton and `InCombatLockdown()` is false; otherwise a rejection
    message. No other frame or protected setting is touched.
  - `/cpbugfix` with no argument still shows the status summary.
- Refactor command handlers to return arrays of single-line strings. `emit` prints
  them one line at a time; nothing wraps the global `print`.
- Add the offline command queue: `CPBugFixDB.queue` holds up to 10 `/cpbugfix ...`
  strings, run on the addon's own `ADDON_LOADED`. Only whitelisted commands are
  accepted; the queue is emptied after the pass and `CPBugFixDB.queueLog` keeps
  the last 20 `{ at, cmd, ok, reason }` entries.
- README/AGENTS document the command list and the offline queue protocol.
- Tests: 149 checks.

## 0.1.3 - 2026-11-29

- Add liveness fields so a SavedVariables file alone shows whether the recorder
  is loaded and writing right now:
  - `diag.session` — one `"<time()>-<6 chars>"` identifier per load.
  - `diag.beats` — counter incremented by the 2 s heartbeat.
  - `diag.version` — own addon version; `diag.savedAt` — last write time.
- The 2 s poll now bumps `beats` and rewrites the full snapshot and `smart`
  unconditionally (no value comparison), so `savedAt`/`beats` advance while the
  addon is alive. hover keeps its 0.25 s change-only polling.
- Extend `diag.smart` (all pcall/secret guarded, read-only):
  - `button` also records `macroItem1`/`macroSpell1` attributes.
  - new `binding` table: `pad4`, `altPad4`, `set` (`GetCurrentBindingSet()`);
    flat `bindPAD4`/`bindAltPAD4` mirrors kept for compatibility.
- `diag.smart` is rewritten on every heartbeat instead of only on change.
- `/cpbugfix status` and `dump` show `beats`/`session`.
- README documents the filename/global mismatch (`ConsolePort_BugFix.lua` file
  vs `CPBugFixDB` SavedVariables global) and the liveness check.
- Tests: 108 checks.

## 0.1.2 - 2026-11-29

- Group under ConsolePort: `## RequiredDeps: ConsolePort` added to the toc.

## 0.1.1 - 2026-11-29

- Add read-only `CPBugFixDB.diag.smart`: `CPEQ` version/castmode/bindingKey/step,
  `CPEQButton`/`CPEQClearButton` type/step/macrotext (first 200 chars)/shown/
  enabled/name, `CPEQDB` mode/castmode/anchor/bindMode/bind/spell/item/xhair,
  `GetBindingAction('PAD4')`/`('ALT-PAD4')` and `InCombatLockdown()`.
- Refresh smart at the forced record points and on a 2 s poll only when the
  signature changes; add a one-line `smart=` summary to `/cpbugfix dump`.
- Tests: 83 checks.

## 0.1.0 - 2026-11-29 (initial split from ConsolePort_SmartExtraButton)

- New standalone diagnostics recorder: `CPBugFixDB.diag` snapshot with `at`,
  `loadedAddons` (version + loaded state for ConsolePort, SmartExtraButton,
  SoftTip, CombatModeCrosshair, ExtraQuestButton, BugFix), `bindings`
  (PAD1..PAD8, ALT-PAD4, ALT-PAD2, PAD4, PAD2), `units` (target,
  targetHostile, softenemy, softfriend, softinteract, mouseover) and `hover`
  (frame, top-5 foci, frame + 3 parent steps, tooltip first line).
- Forced records at the addon's own `ADDON_LOADED`, `PLAYER_LOGIN` and the
  first `PLAYER_ENTERING_WORLD`; hover is polled every 0.25 s and written only
  when a value changes.
- `CPBugFixDB.errors` keeps the last 5 `{at, msg}` entries from this addon's
  own pcall failures.
- Slash commands: `/cpbugfix status`, `/cpbugfix dump`, `/cpbugfix clear`.
- No `RequiredDeps`; disable the addon in the addon list to stop recording.
- Tests: 56 checks. Recording moved out of ConsolePort_SmartExtraButton 0.7.0.
