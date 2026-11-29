# Changelog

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
