# Changelog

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
