-- Offline host-stub harness for ConsolePort_BugFix.
-- Run from the addon root:  luajit tests/bugfix.lua
--
-- No game, no WTF, no real frames. Stubs CreateFrame (events/scripts), time,
-- C_AddOns, GetBindingAction, unit APIs, mouse-focus APIs and GameTooltip.

local passed, failed = 0, 0
local function check(cond, msg)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		io.stderr:write('FAIL: ' .. tostring(msg) .. '\n')
	end
end

local prints = {}
local realPrint = print

local stub = {}

local function resetGlobals(opts)
	opts = opts or {}
	prints = {}
	_G.print = function(...)
		local parts = {}
		for i = 1, select('#', ...) do parts[#parts + 1] = tostring((select(i, ...))) end
		prints[#prints + 1] = table.concat(parts, ' ')
	end
	_G.time = function() return stub.now or 100 end
	_G.GetTime = nil
	_G.CPBugFixDB = nil
	_G.CPBugFix = nil
	_G.SlashCmdList = {}
	_G.SLASH_CPBUGFIX1 = nil
	_G.C_AddOns = {
		IsAddOnLoaded = function(name) return (stub.loaded or {})[name] == true end,
		GetAddOnMetadata = function(name, field)
			if field ~= 'Version' then return nil end
			return (stub.versions or {})[name]
		end,
	}
	_G.GetAddOnMetadata = nil
	_G.IsAddOnLoaded = nil
	_G.GetBindingAction = function(key)
		if stub.bindingThrow then error('bind boom') end
		return (stub.bindings or {})[key]
	end
	_G.GetCurrentBindingSet = function()
		if stub.bindingSetThrow then error('set boom') end
		return stub.bindingSet
	end
	_G.UnitExists = function(unit)
		if stub.unitThrow then error('unit boom') end
		return (stub.units or {})[unit] == true
	end
	_G.UnitCanAttack = function(a, b)
		return (stub.hostile or {})[b or a] == true
	end
	if opts.hover then
		local h = opts.hover
		_G.GetMouseFocus = h.throwFocus and function() error('focus boom') end
			or function() return h.focus end
		if h.foci then _G.GetMouseFoci = function() return h.foci end end
		if h.tooltipText ~= nil then
			_G.GameTooltip = _G.GameTooltip or {}
			_G.GameTooltip.IsShown = function() return h.tooltipShown ~= false end
			_G.GameTooltipTextLeft1 = { GetText = function() return h.tooltipText end }
		end
	else
		_G.GetMouseFocus = nil
		_G.GetMouseFoci = nil
		_G.GameTooltip = nil
		_G.GameTooltipTextLeft1 = nil
	end
	if opts.isSecret then _G.issecretvalue = opts.isSecret else _G.issecretvalue = nil end
	_G.canaccessvalue = nil
	_G.CPEQ = opts.cpeq
	_G.CPEQButton = opts.button
	_G.CPEQClearButton = opts.clearButton
	_G.CPEQDB = opts.cpeqdb
	_G.InCombatLockdown = function() return opts.inCombat == true end
end

local function loadMod(opts)
	resetGlobals(opts)
	stub.now = 100
	stub.loaded, stub.versions, stub.bindings, stub.units = opts.loaded,
		opts.versions, opts.bindings, opts.units
	stub.hostile = opts.hostile
	stub.bindingThrow = opts.bindingThrow
	stub.bindingSet = opts.bindingSet
	stub.bindingSetThrow = opts.bindingSetThrow
	local frames = {}
	local scripts = {}
	_G.CreateFrame = function(kind, name)
		local f = { kind = kind, name = name, events = {}, scripts = {} }
		function f:RegisterEvent(e) self.events[e] = true end
		function f:SetScript(s, fn) scripts[s] = fn; self.scripts[s] = fn end
		frames[#frames + 1] = f
		return f
	end
	local chunk = assert(loadfile('ConsolePort_BugFix.lua'))
	chunk()
	local M = _G.CPBugFix
	local T = { frames = frames, scripts = scripts, M = M, prints = prints }
	function T.fire(event, arg1)
		local f = frames[1]
		return scripts.OnEvent(f, event, arg1)
	end
	function T.update(dt) return scripts.OnUpdate(frames[1], dt) end
	function T.cmd(msg) return _G.SlashCmdList.CPBUGFIX(msg) end
	return T, M
end

--------------------------------------------------------------------------------
-- A: load, forced record, field layout
--------------------------------------------------------------------------------
do
	local versions = {
		ConsolePort = '1.2.3',
		ConsolePort_SmartExtraButton = '0.7.0',
		ConsolePort_BugFix = '0.1.1',
	}
	local loaded = { ConsolePort = true, ConsolePort_SmartExtraButton = true,
		ConsolePort_BugFix = true }
	local bindings = { PAD4 = 'CLICK CPEQButton', PAD2 = 'CLICK ExtraActionButton1',
		['ALT-PAD4'] = 'CLICK CPEQButton', ['ALT-PAD2'] = 'CLICK Foo' }
	local units = { target = true, softenemy = true, softfriend = false,
		softinteract = true, mouseover = false }
	local T, M = loadMod({ loaded = loaded, versions = versions,
		bindings = bindings, units = units, hostile = { target = true } })

	check(M ~= nil and M.Version == '0.1.3', 'A: module loaded, version 0.1.3')
	check(#T.frames == 1, 'A: exactly one frame is created')
	local f = T.frames[1]
	check(f.events.ADDON_LOADED and f.events.PLAYER_LOGIN
		and f.events.PLAYER_ENTERING_WORLD, 'A: required events registered')
	check(f.scripts.OnEvent ~= nil and f.scripts.OnUpdate ~= nil,
		'A: event and poll scripts installed')

	check(type(_G.CPBugFixDB) == 'table', 'A: CPBugFixDB SavedVariables created')
	check(type(_G.CPBugFixDB.diag) == 'table', 'A: diag table exists')
	local d = _G.CPBugFixDB.diag
	check(d.at == 100, 'A: load snapshot has at=100')
	check(d.version == '0.1.3', 'A: diag.version is 0.1.3')
	check(d.savedAt == 100, 'A: diag.savedAt is the record time')
	check(type(d.session) == 'string' and #d.session == 10,
		'A: diag.session is "<time>-<6 chars>"')
	check(d.session:find('^100%-......$') ~= nil, 'A: diag.session embeds time() and 6 chars')
	check(d.beats == 0, 'A: diag.beats starts at 0 at load')
	check(type(d.loadedAddons) == 'table', 'A: loadedAddons exists')
	check(d.loadedAddons.ConsolePort.loaded == true
		and d.loadedAddons.ConsolePort.version == '1.2.3',
		'A: ConsolePort version and loaded state recorded')
	check(d.loadedAddons.ConsolePort_SmartExtraButton.version == '0.7.0',
		'A: SmartExtraButton version recorded')
	check(d.loadedAddons.ConsolePort_SoftTip.loaded == false
		and d.loadedAddons.ConsolePort_SoftTip.version == nil,
		'A: an absent addon is loaded=false, version=nil')
	check(d.loadedAddons.ExtraQuestButton ~= nil
		and d.loadedAddons.ConsolePort_BugFix ~= nil,
		'A: every watched addon has an entry')
	check(d.bindings.PAD4 == 'CLICK CPEQButton' and d.bindings.PAD1 == false,
		'A: bindings record actions, missing keys as false')
	for i = 1, 8 do check(d.bindings['PAD' .. i] ~= nil, 'A: PAD' .. i .. ' key present') end
	check(d.bindings['ALT-PAD4'] == 'CLICK CPEQButton'
		and d.bindings['ALT-PAD2'] == 'CLICK Foo', 'A: ALT-PAD keys recorded')
	check(d.units.target == true and d.units.targetHostile == true,
		'A: target/units recorded')
	check(d.units.softenemy == true and d.units.softfriend == false
		and d.units.softinteract == true and d.units.mouseover == false,
		'A: soft units and mouseover recorded')
	check(type(d.hover) == 'table', 'A: hover table exists')
	check(d.hover.frame == false and d.hover.foci == false
		and d.hover.parentChain == false and d.hover.tooltip == false,
		'A: hover keys exist as false with no mouse APIs')
	check(type(_G.CPBugFixDB.errors) == 'table' and #_G.CPBugFixDB.errors == 0,
		'A: errors starts empty')
end

--------------------------------------------------------------------------------
-- B: forced record points (own ADDON_LOADED / PLAYER_LOGIN / first PEW)
--------------------------------------------------------------------------------
do
	local T, M = loadMod({ loaded = { ConsolePort_BugFix = true } })
	local d = _G.CPBugFixDB.diag
	check(d.at == 100, 'B: load snapshot at=100')

	stub.now = 200
	T.fire('ADDON_LOADED', 'SomeOtherAddon')
	check(d.at == 100, 'B: a foreign ADDON_LOADED does not record')
	T.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	check(d.at == 200, 'B: own ADDON_LOADED forces a record')

	stub.now = 300
	T.fire('PLAYER_LOGIN')
	check(d.at == 300, 'B: PLAYER_LOGIN forces a record')

	stub.now = 400
	T.fire('PLAYER_ENTERING_WORLD')
	check(d.at == 400, 'B: the first PEW forces a record')

	stub.now = 500
	T.fire('PLAYER_ENTERING_WORLD')
	check(d.at == 400, 'B: a later PEW does not re-record')
end

--------------------------------------------------------------------------------
-- C: hover recorded only when it changes on the 0.25 s poll
--------------------------------------------------------------------------------
do
	local function fr(name, kind, up)
		local f = { name = name, kind = kind, up = up }
		function f:GetName() return self.name end
		function f:GetObjectType() return self.kind end
		function f:GetParent() return self.up end
		return f
	end
	local top = fr('Parent', 'Frame')
	local mid = fr(nil, 'Button', top)
	local focus = fr('SupportButton', 'Button', mid)
	local hover = {
		focus = focus,
		foci = { focus, mid, top, fr(nil, 'Frame'), fr('Fourth', 'Frame'),
			fr('Fifth', 'Frame') },
		tooltipText = 'Dungeon support',
	}
	local T, M = loadMod({ hover = hover })
	local d = _G.CPBugFixDB.diag
	check(d.hover.frame == 'SupportButton', 'C: forced load records the hover frame')
	check(d.hover.foci == 'SupportButton,unnamed:Button,Parent,unnamed:Frame,Fourth',
		'C: foci joins the top 5 labels')
	check(d.hover.parentChain == 'SupportButton(Button)>unnamed:Button(Button)>Parent(Frame)',
		'C: parent chain stores the frame plus three steps')
	check(d.hover.tooltip == 'Dungeon support', 'C: tooltip first line recorded')

	-- Count hover writes through a proxy.
	local store, writes = {}, {}
	for k, v in pairs(d.hover) do store[k] = v end
	d.hover = setmetatable({}, {
		__index = function(_, k) return store[k] end,
		__newindex = function(_, k, v) writes[k] = (writes[k] or 0) + 1; store[k] = v end,
	})
	T.update(0.1)
	check(next(writes) == nil, 'C: under 0.25 s nothing is written')
	T.update(0.2)
	check(next(writes) == nil, 'C: an unchanged hover writes nothing')
	hover.focus = fr('OtherButton', 'Button', top)
	T.update(0.25)
	check(writes.frame == 1 and store.frame == 'OtherButton',
		'C: a changed hover frame is written once')
	T.update(0.25)
	check(writes.frame == 1, 'C: an unchanged frame is not rewritten')
end

--------------------------------------------------------------------------------
-- D: errors capped at 5 and only own pcall failures
--------------------------------------------------------------------------------
do
	local T, M = loadMod({ bindingThrow = true })
	for _ = 1, 7 do M.Snapshot() end
	local errs = _G.CPBugFixDB.errors
	check(#errs == 5, 'D: errors are capped at the last 5')
	local last = errs[#errs]
	check(type(last) == 'table' and type(last.at) == 'number'
		and tostring(last.msg):find('bind boom', 1, true) ~= nil,
		'D: an error entry carries {at, msg} from a pcall failure')
	check(_G.CPBugFixDB.diag.bindings.PAD4 == false,
		'D: a failed read leaves the field false')
end

--------------------------------------------------------------------------------
-- E: clear, status and dump
--------------------------------------------------------------------------------
do
	local T, M = loadMod({ loaded = { ConsolePort_BugFix = true } })
	local d = _G.CPBugFixDB.diag
	check(d.at ~= nil, 'E: snapshot exists before clear')
	T.cmd('status')
	check((T.prints[#T.prints] or ''):find('CPBugFix:', 1, true) ~= nil,
		'E: /cpbugfix status prints a summary')
	T.cmd('dump')
	local out = T.prints[#T.prints] or ''
	local lines = 1
	for _ in out:gmatch('\n') do lines = lines + 1 end
	check(out:find('CPBugFix dump:', 1, true) ~= nil and lines <= 10,
		'E: /cpbugfix dump prints a <=10 line summary')
	T.cmd('clear')
	check(next(_G.CPBugFixDB.diag) == nil, 'E: clear empties diag')
	check(#_G.CPBugFixDB.errors == 0, 'E: clear empties errors')
	T.cmd('dump')
	check((T.prints[#T.prints] or ''):find('no snapshot yet', 1, true) ~= nil,
		'E: dump after clear degrades cleanly')
	T.cmd('bogus')
	check((T.prints[#T.prints] or ''):find('status | dump | clear', 1, true) ~= nil,
		'E: an unknown command prints usage')
end

--------------------------------------------------------------------------------
-- F: secret values and missing APIs are tolerated
--------------------------------------------------------------------------------
do
	local function fr()
		local f = { kind = 'Button' }
		function f:GetName() return 'SecretName' end
		function f:GetObjectType() return self.kind end
		function f:GetParent() return nil end
		return f
	end
	local T, M = loadMod({ hover = { focus = fr(), tooltipText = 'SecretTip' },
		isSecret = function(v)
			return v == 'SecretName' or v == 'SecretTip'
		end })
	local d = _G.CPBugFixDB.diag
	check(d.hover.frame == 'unnamed:Button', 'F: a secret name falls back to unnamed:<type>')
	check(d.hover.tooltip == false, 'F: a secret tooltip is dropped to false')

	local T2, M2 = loadMod({})
	check(_G.CPBugFixDB.diag.loadedAddons.ConsolePort.loaded == false,
		'F: missing APIs degrade to false, not errors')
	check(#_G.CPBugFixDB.errors == 0, 'F: missing APIs record no error')

	local T3, M3 = loadMod({ hover = { throwFocus = true } })
	local ok = pcall(M3.SnapshotHover, true)
	check(ok and _G.CPBugFixDB.diag.hover.frame == false,
		'F: a throwing GetMouseFocus is pcall guarded')
end

--------------------------------------------------------------------------------
-- G: SmartExtraButton diagnostic (diag.smart)
--------------------------------------------------------------------------------
do
	local function newButton(name, attrs)
		local b = {}
		function b:GetAttribute(key)
			if key == 'type' then return attrs.type end
			if key == 'step' then return attrs.step end
			if key == 'macrotext' then return attrs.macrotext end
			if key == 'macroItem1' then return attrs.macroItem1 end
			if key == 'macroSpell1' then return attrs.macroSpell1 end
			return nil
		end
		function b:IsShown() return attrs.shown end
		function b:IsEnabled() return attrs.enabled end
		function b:GetName() return name end
		return b
	end

	-- G1: absent CPEQ / button / CPEQDB is safe (false, no crash).
	local T, M = loadMod({})
	local d = _G.CPBugFixDB.diag
	check(type(d.smart) == 'table', 'G: diag.smart exists with no addons')
	check(d.smart.cpeq == false, 'G: absent CPEQ -> smart.cpeq=false')
	check(d.smart.button == false, 'G: absent CPEQButton -> smart.button=false')
	check(d.smart.clearButton == false, 'G: absent CPEQClearButton -> smart.clearButton=false')
	check(d.smart.db == false, 'G: absent CPEQDB -> smart.db=false')
	check(d.smart.binding == nil or type(d.smart.binding) == 'table',
		'G: smart.binding table exists')
	check(d.smart.binding and d.smart.binding.pad4 == false
		and d.smart.binding.altPad4 == false and d.smart.binding.set == false,
		'G: absent binding APIs -> binding fields false')
	check(d.smart.inCombat == false, 'G: InCombatLockdown read as false')
	check(type(d.smartAt) == 'number', 'G: smartAt timestamp recorded')

	-- G2: full CPEQ / button / CPEQDB summary.
	local longMacro = string.rep('M', 250)
	local api = { Version = '0.7.0' }
	function api.GetCastMode() return 'soft' end
	function api.GetBindingKey() return 'PAD4' end
	function api.GetStep() return 2 end
	_G.CPEQ = api
	local cpeqdb = {
		mode = 'item', castmode = 'soft', anchor = 'cursor',
		bindMode = 'pad4', bind = true, item = 'QuestItem',
		xhair = true, spell = { name = 'Fireball', id = 133 },
	}
	local T2, M2 = loadMod({
		cpeq = api,
		button = newButton('CPEQButton', { type = 'macro', step = 1,
			macrotext = longMacro, macroItem1 = 'item:6948',
			macroSpell1 = 'spell:133', shown = true, enabled = false }),
		clearButton = newButton('CPEQClearButton', { type = 'macro', step = 2,
			macrotext = '/cast Clear', shown = false, enabled = true }),
		cpeqdb = cpeqdb,
		bindings = { PAD4 = 'CLICK CPEQButton', ['ALT-PAD4'] = 'CLICK CPEQButton' },
		bindingSet = 2,
		inCombat = true,
	})
	local s = _G.CPBugFixDB.diag.smart
	check(s.cpeq.version == '0.7.0' and s.cpeq.castmode == 'soft',
		'G: CPEQ version and GetCastMode read')
	check(s.cpeq.bindingKey == 'PAD4' and s.cpeq.step == 2,
		'G: CPEQ GetBindingKey and GetStep read')
	check(s.button.type == 'macro' and s.button.step == 1,
		'G: button type/step attributes recorded')
	check(type(s.button.macrotext) == 'string' and #s.button.macrotext == 200,
		'G: macrotext clipped to 200 chars')
	check(s.button.shown == true and s.button.enabled == false,
		'G: button shown/enabled recorded')
	check(s.button.macroItem1 == 'item:6948' and s.button.macroSpell1 == 'spell:133',
		'G: button macroItem1/macroSpell1 recorded')
	check(s.button.name == 'CPEQButton', 'G: button name recorded')
	check(s.clearButton.type == 'macro' and s.clearButton.name == 'CPEQClearButton',
		'G: clear button summarised the same way')
	check(s.db.mode == 'item' and s.db.anchor == 'cursor'
		and s.db.bindMode == 'pad4' and s.db.bind == true,
		'G: CPEQDB mode/anchor/bindMode/bind read')
	check(s.db.spellName == 'Fireball' and s.db.spellId == 133,
		'G: CPEQDB spell name/id read')
	check(s.db.item == 'QuestItem' and s.db.xhair == true,
		'G: CPEQDB item/xhair read')
	check(s.binding.pad4 == 'CLICK CPEQButton' and s.binding.altPad4 == 'CLICK CPEQButton',
		'G: binding PAD4 / ALT-PAD4 actions read')
	check(s.binding.set == 2, 'G: GetCurrentBindingSet recorded')
	check(s.bindPAD4 == 'CLICK CPEQButton' and s.bindAltPAD4 == 'CLICK CPEQButton',
		'G: flat binding mirrors kept for compatibility')
	check(s.inCombat == true, 'G: in-combat state read')

	-- G3: a secret macrotext is dropped.
	local secretButton = newButton('CPEQButton', { type = 'macro', step = 1,
		macrotext = 'SECRET', shown = true, enabled = true })
	local T3, M3 = loadMod({
		cpeq = api,
		button = secretButton,
		cpeqdb = cpeqdb,
		isSecret = function(v) return v == 'SECRET' end,
	})
	check(_G.CPBugFixDB.diag.smart.button.macrotext == false,
		'G: a secret macrotext is ignored')

	-- G4: the 2 s poll always rewrites smart (heartbeat bumps at the same tick)
	-- and the beats counter increases even when no diagnostic value changed.
	local dbT = { mode = 'item', castmode = 'soft' }
	local T4, M4 = loadMod({ cpeq = api, cpeqdb = dbT, bindingSet = 3 })
	local d4 = _G.CPBugFixDB.diag
	local first = d4.smart
	local session = d4.session
	local savedAt = d4.savedAt
	check(first.db.mode == 'item', 'G: initial smart snapshot stored')
	check(d4.beats == 0, 'G: beats 0 before the first heartbeat')
	T4.update(1.9)
	check(d4.smart == first and d4.beats == 0,
		'G: under 2 s nothing is rewritten and beats stay 0')
	M4.SnapshotSmart()
	check(d4.smart ~= first and d4.smart.db.mode == 'item',
		'G: a direct snapshot rewrites even unchanged values')
	local second = d4.smart
	stub.now = 160
	T4.update(0.2)
	check(d4.beats == 1, 'G: 2 s heartbeat increments beats once')
	check(d4.smart ~= second, 'G: heartbeat rewrites smart unconditionally')
	check(d4.savedAt ~= savedAt, 'G: heartbeat refreshes savedAt')
	local third = d4.smart
	T4.update(2.0)
	check(d4.beats == 2 and d4.smart ~= third,
		'G: every 2 s tick writes again without value changes')
	check(d4.session == session, 'G: diag.session stays fixed for the load')
	dbT.mode = 'spell'
	T4.update(2.0)
	check(d4.smart.db.mode == 'spell', 'G: the poll still picks up changed CPEQDB')

	-- G5: dump carries one smart= line.
	local T5, M5 = loadMod({ cpeq = api, cpeqdb = cpeqdb })
	T5.cmd('dump')
	local out = T5.prints[#T5.prints] or ''
	check(out:find('smart=', 1, true) ~= nil and out:find('cpeq=0.7.0', 1, true) ~= nil,
		'G: /cpbugfix dump shows a smart= summary line')
	check(out:find('beats=', 1, true) ~= nil and out:find('session=', 1, true) ~= nil,
		'G: /cpbugfix dump shows beats and session')
end

--------------------------------------------------------------------------------
-- H: heartbeat / session liveness fields
--------------------------------------------------------------------------------
do
	local T, M = loadMod({})
	local d = _G.CPBugFixDB.diag
	check(d.beats == 0 and type(d.session) == 'string',
		'H: beats and session at load')
	local s1 = d.session

	-- No writes before 2 s.
	stub.now = 200
	T.update(1.0)
	check(d.beats == 0 and d.savedAt == 100, 'H: no beat before 2 s')
	T.update(1.0)
	check(d.beats == 1 and d.savedAt == 200, 'H: first beat at 2 s, savedAt refreshed')
	check(d.session == s1, 'H: session does not change per beat')

	T.update(2.0)
	check(d.beats == 2, 'H: beat count accumulates')
	T.update(4.0)
	check(d.beats == 4, 'H: a multi-second delta counts whole beats')
	check(#_G.CPBugFixDB.errors == 0, 'H: heartbeat writes no errors')

	-- A second load gets a new session identifier.
	local T2, M2 = loadMod({})
	local s2 = _G.CPBugFixDB.diag.session
	check(type(s2) == 'string' and s2 ~= s1, 'H: a new load starts a new session')
	check(_G.CPBugFixDB.diag.beats == 0, 'H: a new load resets beats')

	-- Secret session-like values never leak: GetCurrentBindingSet secret -> false.
	local T3, M3 = loadMod({
		bindingSet = 'HIDDEN',
		isSecret = function(v) return v == 'HIDDEN' end,
	})
	check(_G.CPBugFixDB.diag.smart.binding.set == false,
		'H: a secret GetCurrentBindingSet is dropped')
end

realPrint(('RESULT passed=%d failed=%d'):format(passed, failed))
if failed > 0 then os.exit(1) end
