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
	_G.LibStub = nil
	-- 0.1.17: CP globals are absent unless opts.cp installs the mock.
	_G.ConsolePort = nil
	_G.CPAPI = nil
	_G.ConsolePortSettings = nil
	_G.INTERFACE_LABEL = nil
	_G.SlashCmdList = {}
	_G.SLASH_CPBUGFIX1 = nil
	for _, name in ipairs({ 'TestButton', 'TestCheck', 'FakeFrame', 'NoClick' }) do
		_G[name] = nil
	end
	if opts.buttons then
		for name, btn in pairs(opts.buttons) do _G[name] = btn end
	end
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
	_G.GetMacroIndexByName = function(name)
		if stub.macroThrow then error('macro boom') end
		return (stub.macros or {})[name]
	end
	_G.GetMacroBody = function(index)
		if stub.bodyThrow then error('body boom') end
		return (stub.bodies or {})[index]
	end
	_G.SetBinding = function() error('SetBinding must never be called') end
	_G.SetCVar = function() error('SetCVar must never be called') end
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
		if h.modernOnly then _G.GetMouseFocus = nil end
		_G.GetMouseFoci = h.foci and function() return h.foci end or nil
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
	_G.InCombatLockdown = opts.combatRead or function() return opts.inCombat == true end
	if opts.noCombatAPI then _G.InCombatLockdown = nil end
	-- 0.1.7 event registration guard (C_EventUtils.IsEventValid).
	if opts.invalidEvents then
		_G.C_EventUtils = {
			IsEventValid = function(e) return opts.invalidEvents[e] ~= true end,
		}
	else
		_G.C_EventUtils = nil
	end
	-- opts.sv is NOT installed here: see loadMod, which loads it after the
	-- file scope ran (that is the client's SavedVariables load order).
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
	stub.macros = opts.macros
	stub.bodies = opts.bodies
	stub.macroThrow = opts.macroThrow
	stub.bodyThrow = opts.bodyThrow
	local frames = {}
	local scripts = {}
	_G.CreateFrame = function(kind, name)
		local f = { kind = kind, name = name, events = {}, scripts = {} }
		function f:RegisterEvent(e)
			if opts.eventThrow and opts.eventThrow[e] then
				error('RegisterEvent rejected ' .. tostring(e))
			end
			self.events[e] = true
		end
		function f:SetScript(s, fn) scripts[s] = fn; self.scripts[s] = fn end
		frames[#frames + 1] = f
		return f
	end
	-- 0.1.17: mock ConsolePort native-settings registry (FishAssist pilot
	-- idiom): AddVariables captures the payload, the db callable reads
	-- saved-or-default and writes dispatch RegisterSafeCallback handlers
	-- with (owner, value). opts.cpSaved seeds the registry store;
	-- opts.cpStoreShared carries it across a simulated reload.
	local cpMock = nil
	if opts.cp then
		cpMock = { store = opts.cpStoreShared or {}, defaults = {},
			callbacks = {}, writes = {}, vars = nil }
		if opts.cpSaved then
			for k, v in pairs(opts.cpSaved) do cpMock.store[k] = v end
		end
		local DataMock = {
			Bool = function(v)
				return { ctor = 'Bool', val = v, Get = function(self) return self.val end }
			end,
		}
		local cpHead, cpMain, cpSort = '', '', 0
		local function DefineMock(v1, v2, startIndex)
			if type(v1) == 'string' then
				cpHead, cpMain, cpSort = v1, v2, startIndex or 0
				return nil
			end
			cpSort = cpSort + 1
			v1.sort, v1.head, v1.main = cpSort, cpHead, cpMain
			return v1
		end
		local cpdb = setmetatable({ Data = DataMock }, { __call = function(self, path, val)
			if type(path) ~= 'string' then return nil end
			local key = path:match('^Settings/(.+)$')
			if not key then return nil end
			if val ~= nil then
				cpMock.store[key] = val
				cpMock.writes[#cpMock.writes + 1] = { key = key, value = val }
				for _, cb in ipairs(cpMock.callbacks['Settings/' .. key] or {}) do
					pcall(cb.fn, cb.owner, val)
				end
				return val
			end
			if cpMock.store[key] ~= nil then return cpMock.store[key] end
			return cpMock.defaults[key]
		end })
		function cpdb:RegisterSafeCallback(event, fn, owner)
			cpMock.callbacks[event] = cpMock.callbacks[event] or {}
			cpMock.callbacks[event][#cpMock.callbacks[event] + 1] = { fn = fn, owner = owner }
		end
		_G.ConsolePort = {
			AddVariables = function(self, vars)
				cpMock.vars = vars
				for k, entry in pairs(vars) do cpMock.defaults[k] = entry[1]:Get() end
			end,
			GetData = function(self) return cpdb end,
		}
		_G.ConsolePortSettings = cpMock.store
		_G.INTERFACE_LABEL = 'Interface'
		if not opts.cpNoAPI then
			_G.CPAPI = {
				LinkEnv = function(name, env)
					env = env or {}
					env.db = cpdb
					return DefineMock, DataMock, env, cpdb, name, nil
				end,
			}
		end
		cpMock.db = cpdb
	end
	local chunk = assert(loadfile('ConsolePort_BugFix.lua'))
	-- SavedVariables load-sequence simulation: the client runs this file's
	-- scope FIRST (no saved data exists yet), loads the SavedVariables file
	-- SECOND -- which replaces our fresh table with the parsed one, exactly
	-- like a real orphan-table bug -- and fires ADDON_LOADED THIRD.
	chunk()
	if opts.sv then _G.CPBugFixDB = opts.sv end
	local M = _G.CPBugFix
	local T = { frames = frames, scripts = scripts, M = M, prints = prints }
	if cpMock then
		T.cp = cpMock
		T.cpWrite = function(key, val) return cpMock.db('Settings/' .. key, val) end
	end
	function T.out() return table.concat(prints, '\n') end
	function T.clearPrints() for i = #prints, 1, -1 do prints[i] = nil end end
	function T.fire(event, arg1)
		local f = frames[1]
		return scripts.OnEvent(f, event, arg1)
	end
	function T.update(dt) return scripts.OnUpdate(frames[1], dt) end
	function T.cmd(msg) return _G.SlashCmdList.CPBUGFIX(msg) end
	-- With a seed the harness stops right after the loader step: those
	-- scenarios drive the ADDON_LOADED sequence themselves (they assert both
	-- the un-adopted seed and the adopted table). Without a seed the addon's
	-- own ADDON_LOADED is dispatched here, so loadMod returns a fully
	-- initialized addon -- the same state a fresh install ends up in.
	if not opts.sv then T.fire('ADDON_LOADED', 'ConsolePort_BugFix') end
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

	check(M ~= nil and M.Version == '0.1.23', 'A: module loaded, version 0.1.17')
	check(#T.frames == 1, 'A: exactly one frame is created')
	local f = T.frames[1]
	check(f.events.ADDON_LOADED and f.events.PLAYER_LOGIN
		and f.events.PLAYER_ENTERING_WORLD and f.events.PLAYER_LOGOUT,
		'A: required events registered')
	check(f.scripts.OnEvent ~= nil and f.scripts.OnUpdate ~= nil,
		'A: event and poll scripts installed')

	check(type(_G.CPBugFixDB) == 'table', 'A: CPBugFixDB SavedVariables created')
	check(type(_G.CPBugFixDB.diag) == 'table', 'A: diag table exists')
	local d = _G.CPBugFixDB.diag
	check(d.at == 100, 'A: load snapshot has at=100')
	check(d.version == '0.1.23', 'A: diag.version is 0.1.17')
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
	hover.foci[1] = fr('OtherButton', 'Button', top)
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
	T.clearPrints()
	T.cmd('dump')
	local out = T.out()
	local lines = 1
	for _ in out:gmatch('\n') do lines = lines + 1 end
	check(out:find('CPBugFix dump:', 1, true) ~= nil and lines <= 11,
		'E: /cpbugfix dump prints a <=11 line summary')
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
do
	local T, M = loadMod({ cpeq = { Version = '0.13.11', GetIconSnapshot = function()
		return { appliedBindingKey = 'PAD4', candidateAutoEligible = false, candidateAutoReason = 'manual' }
	end }, button = { GetAttribute = function(_, k) if k == 'step' then return 2 end end }, versions = { ExtraQuestButton = '120107.74' } })
	_G.CPSoftTip = { Version = '0.6.9' }
	local entry = { t = 10, event = 'db-ready', msg = 'private' }
	_G.ConsolePort_FishAssistDB = { log = { entry } }
	M.SnapshotSmart()
	local s = M.GetDiag().smart
	check(s.cpeq.bindingKey == 'PAD4' and s.cpeq.step == 2, 'merged Extra uses icon and button fallbacks')
	check(s.icon.candidateAutoEligible == false and s.icon.candidateAutoReason == 'manual', 'candidate reason retained')
	check(s.fishLog.count == 1 and s.fishLog.event == 'db-ready' and s.fishLog.t == 10 and not s.fishLog.msg, 'fish summary excludes raw messages')
	T.clearPrints(); T.cmd('dump')
	check(T.out():find('SoftTip=0.6.9', 1, true) and T.out():find('EQB=120107.74', 1, true) and T.out():find('FishLog=1', 1, true), 'merged module dump')
	_G.canaccessvalue = function(v) if v == 'db-ready' then error('blocked') end return true end
	M.SnapshotSmart()
	check(M.GetDiag().smart.fishLog.event == false and entry.event == 'db-ready', 'access probe failure drops event without mutation')
	_G.CPSoftTip, _G.ConsolePort_FishAssistDB, _G.canaccessvalue = nil, nil, nil
	local calls = 0
	local payload = setmetatable({}, { __tostring = function() calls = calls + 1; error('unsafe') end })
	_G.GetBindingAction = function() error(payload) end
	local ok = pcall(M.Snapshot)
	local errors = M.GetDB().errors
	check(ok and calls == 0 and #errors == 5 and errors[5].msg == '[unavailable]', 'opaque errors cannot break logging')
	_G.issecretvalue = function(v) return v == 'private' end
	_G.GetBindingAction = function() error('private', 0) end
	M.Snapshot()
	check(errors[5].msg == '[unavailable]', 'secret errors are redacted')
	_G.GetBindingAction = nil
	_G.CPEQ.GetCastMode = function() error('cast failure', 0) end
	M.SnapshotSmart()
	check(errors[5].msg == 'cast failure' and M.GetDiag().smart.cpeq.castmode == false, 'accessor failure logged without losing snapshot')
	_G.CPEQButton = setmetatable({}, { __index = function() error(payload) end })
	M.SnapshotSmart()
	check(M.GetDiag().smart.button.name == false and calls == 0, 'protected button lookup preserves smart snapshot')
end

do
	local accesses, secret = 0, {}
	local function blocked(probe)
		return setmetatable({ IsForbidden = probe }, { __index = function(_, key)
			if key == 'IsForbidden' then error('probe lookup denied') end
			accesses = accesses + 1
			error('forbidden object access: ' .. key)
		end })
	end
	local denied = blocked(function() return true end)
	local failed = blocked(function() error('probe failed') end)
	local hidden = blocked(function() return secret end)
	local child = { IsForbidden = function() return false end, GetName = function() return 'Child' end,
		GetObjectType = function() return 'Button' end, GetParent = function() return denied end }
	local list = { child, denied, failed, hidden, blocked(nil), blocked(secret), secret }
	local T, M = loadMod({ hover = { foci = list, focus = failed }, button = denied,
		isSecret = function(v) return v == secret end })
	_G.ActionBarButtonEventsFrame = { frames = list }
	_G.GameTooltip = hidden
	_G.CPB_PAD4 = failed
	for i = 1, 8 do M.Snapshot(); M.Record(true) end
	check(M.GetDiag().hover.parentChain == 'Child(Button)' and M.GetDiag().hover.foci == 'Child',
		'F: hover chain stops before forbidden parent and omits inaccessible foci')
	_G.GetMouseFoci = function() return { denied } end
	for i = 1, 8 do M.SnapshotHover(false) end
	check(accesses == 0 and M.GetDiag().hover.frame == false, 'F: zero forbidden member reads including legacy fallback')
	check(#M.GetDB().errors == 0, 'F: repeated denied probes record zero errors')
	_G.GetMouseFocus = function() error('unrelated focus failure', 0) end
	M.SnapshotHover(false)
	check(#M.GetDB().errors == 1 and M.GetDB().errors[1].msg == 'unrelated focus failure',
		'F: unrelated failures remain visible')
	_G.ActionBarButtonEventsFrame, _G.CPB_PAD4 = nil, nil
end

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

	local focus = fr()
	function focus:GetName() return 'Focus' end
	function focus:GetParent() return fr() end
	local T4 = loadMod({ hover = { modernOnly = true, foci = { focus } } })
	local modern = _G.CPBugFixDB.diag.hover
	check(modern.frame == 'Focus' and modern.foci == 'Focus'
		and modern.parentChain == 'Focus(Button)>SecretName(Button)',
		'F: GetMouseFoci alone supplies the hover frame and parent chain')

	local unreadable = setmetatable({}, { __index = function() error('bad focus') end })
	local T5 = loadMod({ hover = { foci = { unreadable, 42, focus }, focus = fr() },
		sv = { rpc = { id = 'foci', cmd = '/cpbugfix state' } } })
	T5.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local malformed = _G.CPBugFixDB.diag.hover
	check(malformed.frame == 'SecretName' and malformed.foci == 'Focus',
		'F: malformed first focus falls back to legacy without promoting later foci')
	check(_G.CPBugFixDB.rpcDone == true, 'F: malformed focus does not strand bootstrap RPC')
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
	local out = T5.out()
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

--------------------------------------------------------------------------------
-- I: read-only utility commands (state / key / macro / cpeq / no-arg)
--------------------------------------------------------------------------------
local function newButton(name, kind, clicks)
	local b = { name = name, kind = kind or 'Button', clicks = clicks }
	function b:GetObjectType() return self.kind end
	function b:GetName() return self.name end
	function b:Click(which) self.clicks[#self.clicks + 1] = which end
	return b
end

do
	local longMacro = string.rep('A', 120)
	local api = { Version = '0.7.0' }
	function api.GetCastMode() return 'soft' end
	function api.GetBindingKey() return 'PAD4' end
	function api.GetStep() return 3 end
	local cpeqdb = { mode = 'item', bindMode = 'pad4', bind = true,
		item = 'QuestItem', spell = { name = 'Fireball', id = 133 } }
	local smartButton = newButton('CPEQButton', 'Button', {})
	function smartButton:GetAttribute(key)
		if key == 'type' then return 'macro' end
		if key == 'macrotext' then return longMacro end
		if key == 'step' then return 2 end
		return nil
	end
	function smartButton:IsShown() return true end
	function smartButton:IsEnabled() return true end
	local T, M = loadMod({
		cpeq = api, cpeqdb = cpeqdb,
		button = smartButton,
		bindings = { PAD4 = 'CLICK CPEQButton',
			['ALT-PAD4'] = 'CLICK CPEQButton', PAD2 = 'CLICK Other' },
		macros = { CPEQ_Y = 4, Other = 7 },
		bodies = { [4] = '/cast Fireball|n/petattack', [7] = '/use 6948' },
	})

	T.clearPrints(); T.cmd('state')
	local out = T.out()
	check(out:find('CPBugFix state:', 1, true) ~= nil, 'I: state prints one summary line')
	check(#T.prints == 1, 'I: state is a single line')
	check(out:find('v=0.1.23', 1, true) ~= nil and out:find('beats=0', 1, true) ~= nil,
		'I: state shows version and beats')
	check(out:find('PAD4=CLICK CPEQButton', 1, true) ~= nil
		and out:find('ALT-PAD4=CLICK CPEQButton', 1, true) ~= nil,
		'I: state shows PAD4/ALT-PAD4 actions')
	check(out:find('macro=' .. string.rep('A', 80), 1, true) ~= nil
		and out:find('...', 1, true) ~= nil,
		'I: state clips CPEQButton macrotext to the first 80 chars')
	check(out:find('bindMode=pad4', 1, true) ~= nil
		and out:find('spell=Fireball', 1, true) ~= nil
		and out:find('item=QuestItem', 1, true) ~= nil,
		'I: state shows bindMode/spell/item')

	T.clearPrints(); T.cmd('key')
	check(T.out():find('key PAD4 = CLICK CPEQButton', 1, true) ~= nil,
		'I: key defaults to PAD4')
	T.clearPrints(); T.cmd('key ALT-PAD4')
	check(T.out():find('key ALT-PAD4 = CLICK CPEQButton', 1, true) ~= nil,
		'I: key reads an explicit key')
	T.clearPrints(); T.cmd('key PAD8')
	check(T.out():find('key PAD8 = none', 1, true) ~= nil,
		'I: a missing binding reads none')

	T.clearPrints(); T.cmd('macro')
	check(T.out():find('macro CPEQ_Y index=4 body=/cast Fireball|n/petattack', 1, true) ~= nil,
		'I: macro defaults to CPEQ_Y with index and body')
	T.clearPrints(); T.cmd('macro Other')
	check(T.out():find('macro Other index=7 body=/use 6948', 1, true) ~= nil,
		'I: macro reads a named macro')
	T.clearPrints(); T.cmd('macro Missing')
	check(T.out():find('macro Missing index=none body=none', 1, true) ~= nil,
		'I: a missing macro degrades cleanly')

	T.clearPrints(); T.cmd('cpeq')
	check(#T.prints <= 5 and T.out():find('CPBugFix cpeq:', 1, true) ~= nil,
		'I: cpeq summary is at most 5 lines')
	check(T.out():find('bindMode=pad4', 1, true) ~= nil
		and T.out():find('PAD4=CLICK CPEQButton', 1, true) ~= nil,
		'I: cpeq summary carries smart fields')

	T.clearPrints(); T.cmd('')
	check(T.out():find('CPBugFix: version=0.1.23', 1, true) ~= nil,
		'I: no argument keeps the status summary')
	check(#T.frames == 1, 'I: read-only commands create no extra frames')
	check(_G.CPBugFixDB.diag.at == 100, 'I: read-only commands do not rewrite the snapshot')

	local T2, M2 = loadMod({ macroThrow = true, bodyThrow = true })
	T2.clearPrints(); T2.cmd('macro')
	check(T2.out():find('macro CPEQ_Y index=none body=none', 1, true) ~= nil,
		'I: a throwing macro API degrades cleanly')
end

--------------------------------------------------------------------------------
-- J: click (only an existing button, only out of combat, one LeftButton)
--------------------------------------------------------------------------------
do
	local clicks = {}
	local T, M = loadMod({ buttons = {
		TestButton = newButton('TestButton', 'Button', clicks),
		TestCheck = newButton('TestCheck', 'CheckButton', clicks),
	} })
	local fake = { kind = 'Frame' }
	function fake:GetObjectType() return self.kind end
	_G.FakeFrame = fake
	local noclick = { kind = 'Button' }
	function noclick:GetObjectType() return self.kind end
	_G.NoClick = noclick

	T.clearPrints(); T.cmd('click TestButton')
	check(#clicks == 1 and clicks[1] == 'LeftButton',
		'J: click calls LeftButton exactly once')
	check(T.out():find('called TestButton:Click(LeftButton)', 1, true) ~= nil
		and T.out():find('action not verified', 1, true) ~= nil,
		'J: a non-throwing Click reports the call, not a successful action')
	check(#T.frames == 1, 'J: click creates no frame')
	T.clearPrints(); T.cmd('click TestCheck')
	check(#clicks == 2, 'J: a CheckButton is clickable')
	T.clearPrints(); T.cmd('click FakeFrame')
	check(#clicks == 2 and T.out():find('not a button', 1, true) ~= nil,
		'J: a non-button frame is refused')
	T.clearPrints(); T.cmd('click NoClick')
	check(#clicks == 2 and T.out():find('not a button', 1, true) ~= nil,
		'J: a button without Click is refused')
	T.clearPrints(); T.cmd('click Missing')
	check(#clicks == 2 and T.out():find('not a button', 1, true) ~= nil,
		'J: a missing button is refused')
	T.clearPrints(); T.cmd('click')
	check(T.out():find('buttonName> required', 1, true) ~= nil,
		'J: click requires a button name')

	local clicks2 = {}
	local T2, M2 = loadMod({ inCombat = true, buttons = {
		TestButton = newButton('TestButton', 'Button', clicks2),
	} })
	T2.clearPrints(); T2.cmd('click TestButton')
	check(#clicks2 == 0 and T2.out():find('in combat', 1, true) ~= nil,
		'J: click in combat is refused with a message')

	for _, case in ipairs({
		{ label = 'missing', noCombatAPI = true },
		{ label = 'throwing', combatRead = function() error('combat boom') end },
		{ label = 'nil', combatRead = function() return nil end },
		{ label = 'non-boolean', combatRead = function() return 0 end },
		{ label = 'secret', isSecret = function(v) return v == false end },
	}) do
		local calls = {}
		case.buttons = { TestButton = newButton('TestButton', 'Button', calls) }
		case.sv = {
			queue = { '/cpbugfix click TestButton' },
			rpc = { id = case.label, cmd = '/cpbugfix click TestButton' },
		}
		local T3 = loadMod(case)
		T3.fire('ADDON_LOADED', 'ConsolePort_BugFix')
		T3.clearPrints(); T3.cmd('click TestButton')
		local db = _G.CPBugFixDB
		check(#calls == 0 and T3.out():find('combat state unavailable', 1, true) ~= nil
			and db.queueLog[1].ok == false and db.rpcResult.ok == false
			and db.rpcResult.reason == 'combat state unavailable',
			'J: slash, queue and RPC refuse ' .. case.label .. ' combat state')
	end
end

--------------------------------------------------------------------------------
-- K: offline command queue
--------------------------------------------------------------------------------
do
	local sv = { queue = {
		'/cpbugfix state',
		'/cpbugfix key PAD4',
		'SetBinding("PAD4","CLICK Foo")',
		'/console foo bar',
		'/cpbugfix bogus',
		42,
	} }
	local T, M = loadMod({ sv = sv, bindings = { PAD4 = 'CLICK CPEQButton' } })
	T.fire('ADDON_LOADED', 'SomeOtherAddon')
	check(#_G.CPBugFixDB.queue == 6,
		'K: a foreign ADDON_LOADED does not run the queue')
	T.clearPrints()
	T.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local out = T.out()
	check(out:find('CPBugFix state:', 1, true) ~= nil, 'K: queue runs state')
	check(out:find('key PAD4 = CLICK CPEQButton', 1, true) ~= nil,
		'K: queue runs key')
	check(out:find('rejected SetBinding', 1, true) ~= nil,
		'K: a non-/cpbugfix string is rejected')
	check(out:find('rejected /console', 1, true) ~= nil,
		'K: a foreign slash command is rejected')
	check(out:find('command not allowed: bogus', 1, true) ~= nil,
		'K: an unknown /cpbugfix command is rejected')
	check(#_G.CPBugFixDB.queue == 0, 'K: the queue is emptied after the pass')
	local log = _G.CPBugFixDB.queueLog
	check(#log == 6, 'K: every queued entry is logged')
	check(log[1].at == 100 and log[1].cmd == '/cpbugfix state'
		and log[1].ok == true, 'K: a log entry carries at/cmd/ok')
	check(log[3].ok == false and type(log[3].reason) == 'string',
		'K: rejected entries log a reason')

	local q = {}
	for i = 1, 12 do q[i] = '/cpbugfix status' end
	local seed = {}
	for i = 1, 22 do seed[i] = { at = i, cmd = 'old' .. i } end
	local T2, M2 = loadMod({ sv = { queue = q, queueLog = seed } })
	T2.clearPrints()
	T2.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	check(#_G.CPBugFixDB.queueLog == 20, 'K: queueLog is capped at 20')
	check(_G.CPBugFixDB.queueLog[1].cmd == 'old13',
		'K: the oldest log entries are dropped first')
	local commands = 0
	for _, line in ipairs(T2.prints) do
		if line:find('CPBugFix: version=', 1, true) == 1 then commands = commands + 1 end
	end
	check(commands == 10, 'K: exactly 10 queued commands are executed')
	check(#_G.CPBugFixDB.queue == 0, 'K: an oversized queue is emptied too')
end

--------------------------------------------------------------------------------
-- L: RPC request/response bridge
--------------------------------------------------------------------------------
do
	local sv = { rpc = { id = 's1', cmd = '/cpbugfix state' } }
	local T, M = loadMod({ sv = sv, bindings = { PAD4 = 'CLICK CPEQButton' } })
	T.fire('ADDON_LOADED', 'SomeOtherAddon')
	check(_G.CPBugFixDB.rpcResult == nil,
		'L: a foreign ADDON_LOADED does not process rpc')
	T.clearPrints()
	T.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local r = _G.CPBugFixDB.rpcResult
	check(type(r) == 'table' and r.id == 's1' and r.ok == true,
		'L: a single request writes rpcResult with id and ok')
	check(r.at == 100 and type(r.lines) == 'table' and #r.lines >= 1,
		'L: a result has at and lines')
	check(type(r.lines[1]) == 'string'
		and r.lines[1]:find('CPBugFix state:', 1, true) ~= nil,
		'L: result lines carry the command output')
	check(T.out():find('CPBugFix state:', 1, true) ~= nil,
		'L: the same output is printed to chat')
	check(_G.CPBugFixDB.rpcDone == true, 'L: rpcDone is set after processing')
	check(type(_G.CPBugFixDB.rpc) == 'table' and _G.CPBugFixDB.rpc.id == 's1',
		'L: rpc is not cleared')
	check(_G.CPBugFixDB.rpcResults == nil,
		'L: a single request uses rpcResult only')

	local sv2 = { rpc = {
		{ id = 'bad1', cmd = 'SetBinding("PAD4","CLICK X")' },
		{ id = 'bad2', cmd = '/console foo bar' },
		{ id = 'bad3', cmd = '/cpbugfix setbinding PAD4' },
	} }
	local T2, M2 = loadMod({ sv = sv2 })
	T2.clearPrints()
	T2.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local arr = _G.CPBugFixDB.rpcResults
	check(type(arr) == 'table' and #arr == 3,
		'L: multiple requests write rpcResults in order')
	check(arr[1].id == 'bad1' and arr[2].id == 'bad2' and arr[3].id == 'bad3',
		'L: response ids match the requests in order')
	check(arr[1].ok == false and arr[1].reason:find('not a /cpbugfix', 1, true) ~= nil,
		'L: a raw SetBinding string is refused with a reason')
	check(arr[2].ok == false and arr[2].reason:find('not a /cpbugfix', 1, true) ~= nil,
		'L: a foreign slash command is refused with a reason')
	check(arr[3].ok == false and arr[3].reason:find('command not allowed', 1, true) ~= nil,
		'L: an unlisted /cpbugfix command is refused')
	check(_G.CPBugFixDB.rpcResult == nil,
		'L: multiple requests do not set rpcResult')
	check(_G.CPBugFixDB.rpcDone == true, 'L: rpcDone is set for a batch too')

	local clicks = {}
	local sv3 = { rpc = { id = 'c1', cmd = '/cpbugfix click TestButton' } }
	local T3, M3 = loadMod({ sv = sv3, buttons = {
		TestButton = newButton('TestButton', 'Button', clicks),
	} })
	T3.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	check(#clicks == 1 and clicks[1] == 'LeftButton',
		'L: click is allowed through rpc out of combat')
	check(_G.CPBugFixDB.rpcResult.ok == true, 'L: rpc click reports ok')

	local clicks2 = {}
	local sv4 = { rpc = { id = 'c2', cmd = '/cpbugfix click TestButton' } }
	local T4, M4 = loadMod({ sv = sv4, inCombat = true, buttons = {
		TestButton = newButton('TestButton', 'Button', clicks2),
	} })
	T4.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local r4 = _G.CPBugFixDB.rpcResult
	check(#clicks2 == 0 and r4.ok == false, 'L: click is refused in combat through rpc')
	check(type(r4.reason) == 'string' and r4.reason:find('in combat', 1, true) ~= nil,
		'L: the combat refusal reason is recorded')

	local src = {}
	for i = 1, 19 do src[i] = 'line' .. i end
	local capped = M.CollectLines(src, 'some reason')
	check(#capped == 20 and capped[20] == 'CPBugFix rpc: some reason',
		'L: the reason line is included inside the cap')
	local big = {}
	for i = 1, 30 do big[i] = 'line' .. i end
	local cappedBig = M.CollectLines(big, 'some reason')
	check(#cappedBig == 20 and cappedBig[20] == 'line20',
		'L: result lines are capped at 20')

	local T5, M5 = loadMod({})
	T5.clearPrints(); T5.cmd('rpc')
	check(T5.out():find('CPBugFix rpc: done=', 1, true) ~= nil,
		'L: /cpbugfix rpc shows a status summary')
	check(T5.out():find('no requests and no results', 1, true) ~= nil,
		'L: /cpbugfix rpc degrades cleanly with no data')
	local sv6 = { rpc = { id = 'ok1', cmd = '/cpbugfix key PAD4' },
		rpcDone = false, rpcResult = { id = 'stale', ok = true, at = 1, lines = { 'old' } } }
	local T6, M6 = loadMod({ sv = sv6, bindings = { PAD4 = 'CLICK CPEQButton' } })
	T6.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	check(_G.CPBugFixDB.rpcResult.id == 'ok1',
		'L: a new request replaces a stale result')
	T6.clearPrints(); T6.cmd('rpc')
	check(T6.out():find('id=ok1', 1, true) ~= nil,
		'L: /cpbugfix rpc reflects the current result')

	local singleToBatch = { rpc = {
		{ id = 'batch1', cmd = '/cpbugfix state' },
		{ id = 'batch2', cmd = '/cpbugfix state' },
	}, rpcDone = false, rpcResult = r }
	local T7 = loadMod({ sv = singleToBatch })
	T7.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	check(_G.CPBugFixDB.rpcResult == nil,
		'L: a new batch clears the persisted single result')
	T7.clearPrints(); T7.cmd('rpc')
	local batchOut = T7.out()
	check(batchOut:find('result[1] id=batch1', 1, true) ~= nil
		and batchOut:find('result[2] id=batch2', 1, true) ~= nil,
		'L: rpc status shows both new batch results in their slots')
	check(batchOut:find('result id=s1', 1, true) == nil,
		'L: rpc status omits the persisted single result after a batch')

	local batchToSingle = { rpc = { id = 'single', cmd = '/cpbugfix state' },
		rpcDone = false, rpcResults = arr }
	local T8 = loadMod({ sv = batchToSingle })
	T8.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	check(_G.CPBugFixDB.rpcResults == nil,
		'L: a new single request clears the persisted batch results')
	T8.clearPrints(); T8.cmd('rpc')
	local singleOut = T8.out()
	check(singleOut:find('result id=single', 1, true) ~= nil,
		'L: rpc status shows the new single result')
	check(singleOut:find('result[', 1, true) == nil,
		'L: rpc status omits the persisted batch results after a single request')
end


-- M: version = toc ## Version = _G.CPBugFix.Version; status first line -------
do
	local TESTS_DIR = (arg and arg[0] and arg[0]:match('^(.*)[/\\]')) or 'tests'
	local ROOTDIR = TESTS_DIR:match('^(.*)[/\\]') or '.'
	local tocFile = io.open(ROOTDIR .. '/ConsolePort_BugFix.toc', 'r')
	check(tocFile ~= nil, 'M: toc is readable')
	local tocVer
	if tocFile then
		for line in tocFile:lines() do
			tocVer = line:match('^##%s*Version:%s*(%S+)')
			if tocVer then break end
		end
		tocFile:close()
	end
	local T, M = loadMod({})
	check(M ~= nil and M.Version == '0.1.23', 'M: code version is 0.1.17')
	check(_G.CPBugFix ~= nil and _G.CPBugFix.Version == M.Version,
		'M: _G.CPBugFix.Version exposes the code version')
	check(tocVer == M.Version,
		'M: toc Version (' .. tostring(tocVer) .. ') == code Version (' ..
		tostring(M.Version) .. ')')
	T.cmd('status')
	check((T.prints[1] or ''):find('version=' .. tostring(M.Version), 1, true) ~= nil,
		'M: /cpbugfix status first line carries version=' .. tostring(M.Version))
end

--------------------------------------------------------------------------------
-- N: SavedVariables load-sequence simulation (orphan-table regression) --------
-- Real order: file scope runs (fresh empty table published as the global),
-- then the client loads CPBugFixDB.lua -- which REPLACES _G.CPBugFixDB with
-- the parsed table, i.e. the orphan situation -- then ADDON_LOADED fires.
-- The addon must adopt the parsed values into its own table and point the
-- global back at that table, so what it writes is what gets saved.
--------------------------------------------------------------------------------
do
	local seed = {
		queue = { '/cpbugfix state', '/cpbugfix key PAD4' },
		errors = { { at = 1, msg = 'from the previous session' } },
		queueLog = { { at = 1, cmd = 'old1', ok = true } },
		rpc = { id = 'n1', cmd = '/cpbugfix state' },
		diag = { at = 1, marker = 'stale snapshot' },
		keepMe = 'inherited',
	}
	local T, M = loadMod({ sv = seed })
	check(rawget(_G, 'CPBugFixDB') == seed,
		'N: the loader replaced the global with the parsed file table')

	T.fire('ADDON_LOADED', 'SomeOtherAddon')
	check(rawget(_G, 'CPBugFixDB') == seed and rawget(_G, 'CPBugFixDB').keepMe
		== 'inherited', 'N: a foreign ADDON_LOADED adopts nothing')

	T.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local g = rawget(_G, 'CPBugFixDB')
	check(g ~= seed, 'N: the global is our table, not the parsed file table')
	check(type(g) == 'table' and g.diag == M.GetDiag(),
		'N: _G.CPBugFixDB is the very table the addon writes to (db == global)')
	check(g.keepMe == 'inherited', 'N: saved values are merged into db')
	check(type(g.errors) == 'table' and #g.errors == 1
		and g.errors[1].msg == 'from the previous session',
		'N: saved errors survive the adoption')
	check(type(g.queue) == 'table' and #g.queue == 0,
		'N: the saved queue was inherited, then run and emptied')
	check(type(g.queueLog) == 'table' and #g.queueLog == 3,
		'N: the queue pass is logged in the adopted table')
	check(g.rpcResult ~= nil and g.rpcResult.id == 'n1',
		'N: the saved rpc request was adopted and processed')
	check(g.previousDiag == seed.diag, 'N: the saved diag table is adopted as previous')
	check(g.previousDiag.marker == 'stale snapshot' and g.diag.marker == nil,
		'N: the saved snapshot survives unchanged without leaking into current diag')
	check(type(g.diag) == 'table' and type(g.diag.session) == 'string'
		and g.diag.beats == 0 and g.diag.at == 100,
		'N: bootstrap after the merge builds a fresh live snapshot')
	check(g.diag.session:find('^100%-......$') ~= nil,
		'N: the adopted session is replaced by a per-load session')
	check(type(g.errors) == 'table' and #g.errors == 1,
		'N: the saved errors are adopted, not dropped by a pre-created table')

	-- Proof the addon writes into the global table: a heartbeat lands there.
	local before = g.diag.beats or 0
	T.update(2.5)
	check((g.diag.beats or 0) > before,
		'N: heartbeat writes reach _G.CPBugFixDB (no orphan table)')
end

--------------------------------------------------------------------------------
-- O: 0.1.7 -- event registration guard ----------------------------------------
-- An event this client does not know (or refuses to register) must cost
-- exactly that event: file scope completes and the addon still initializes.
--------------------------------------------------------------------------------
do
	-- O1: C_EventUtils.IsEventValid returns false for one event.
	local T, M = loadMod({
		loaded = { ConsolePort_BugFix = true },
		invalidEvents = { PLAYER_LOGIN = true },
	})
	check(M ~= nil and M.Version == '0.1.23',
		'O1: file scope completed despite a rejected event (version 0.1.17)')
	local f = T.frames[1]
	check(f.events.PLAYER_LOGIN == nil,
		'O1: the event IsEventValid rejects is not registered')
	check(f.events.ADDON_LOADED == true and f.events.PLAYER_ENTERING_WORLD == true,
		'O1: the remaining events are registered')
	check(f.scripts.OnEvent ~= nil and f.scripts.OnUpdate ~= nil,
		'O1: event and poll scripts are still installed')
	check(type(_G.CPBugFixDB) == 'table' and type(_G.CPBugFixDB.diag) == 'table',
		'O1: load still produced CPBugFixDB with a snapshot')
	T.clearPrints(); T.cmd('status')
	check(T.out():find('eventsSkipped=1', 1, true) ~= nil,
		'O1: /cpbugfix status exposes eventsSkipped=1')

	-- O2: RegisterEvent itself throws for one event (pcall failure).
	local T2, M2 = loadMod({
		loaded = { ConsolePort_BugFix = true },
		eventThrow = { PLAYER_ENTERING_WORLD = true },
	})
	check(M2 ~= nil and M2.Version == '0.1.23',
		'O2: file scope completed despite a throwing RegisterEvent')
	local f2 = T2.frames[1]
	check(f2.events.PLAYER_ENTERING_WORLD == nil,
		'O2: the event RegisterEvent throws on is not registered')
	check(f2.events.ADDON_LOADED == true and f2.events.PLAYER_LOGIN == true,
		'O2: the remaining events are registered')
	check(type(_G.CPBugFixDB) == 'table' and _G.CPBugFixDB.diag ~= nil,
		'O2: load still produced CPBugFixDB with a snapshot')
	T2.clearPrints(); T2.cmd('status')
	check(T2.out():find('eventsSkipped=1', 1, true) ~= nil,
		'O2: /cpbugfix status exposes eventsSkipped=1')
end


--------------------------------------------------------------------------------
-- P: 0.1.8 -- file scope must not write before adoption (P10 regression) ------
-- Before 0.1.8 the file scope ran ensureSession()/record(true), which created
-- db.diag (and, on a failing read, db.errors) BEFORE adoptSaved(). That merge
-- only adopts keys that are still nil, so the diag/errors/queueLog stored on
-- disk were ignored on every load. Now nothing is written until our own
-- ADDON_LOADED has adopted the file table, and the bootstrap runs once.
--------------------------------------------------------------------------------
do
	local seed = {
		diag = { at = 1, session = '999-abcdef', beats = 7,
			marker = 'from the previous session' },
		errors = { { at = 1, msg = 'old error' } },
		queueLog = { { at = 1, cmd = 'old1', ok = true } },
		keepMe = 'inherited',
	}
	local T, M = loadMod({ sv = seed })

	-- File scope: registration only. The parsed table is still the global and
	-- our table has no diag/errors/queueLog of its own yet.
	check(rawget(_G, 'CPBugFixDB') == seed,
		'P: file scope leaves the parsed SavedVariables table alone')
	check(M.GetDiag() == nil,
		'P: file scope does not pre-create db.diag (the P10 root cause)')
	check(M.GetDB().errors == nil and M.GetDB().queueLog == nil,
		'P: file scope does not pre-create db.errors / db.queueLog')
	check(seed.diag.at == 1 and seed.diag.beats == 7
		and seed.diag.session == '999-abcdef',
		'P: file scope wrote nothing into the saved diag')

	T.fire('ADDON_LOADED', 'SomeOtherAddon')
	check(M.GetDiag() == nil,
		'P: a foreign ADDON_LOADED does not bootstrap the recorder')

	T.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local g = rawget(_G, 'CPBugFixDB')
	check(g == M.GetDB(), 'P: the global is our table after adoption')
	check(g.previousDiag == seed.diag and M.GetDiag() ~= seed.diag,
		'P: the saved diag is adopted as-is in a separate slot')
	check(g.previousDiag.marker == 'from the previous session'
		and g.previousDiag.at == 1 and g.previousDiag.beats == 7
		and g.previousDiag.session == '999-abcdef',
		'P: the saved diag content is unchanged')
	check(g.diag.at == 100 and g.diag.marker == nil, 'P: the live snapshot starts fresh')
	check(type(g.diag.session) == 'string'
		and g.diag.session:find('^100%-......$') ~= nil,
		'P: the fresh snapshot gets a per-load session')
	check(g.diag.beats == 0, 'P: the fresh snapshot starts with zero beats')
	check(#g.errors == 1 and g.errors[1].msg == 'old error',
		'P: the saved errors are adopted')
	check(#g.queueLog == 1 and g.queueLog[1].cmd == 'old1',
		'P: the saved queueLog is adopted')
	check(g.keepMe == 'inherited', 'P: unrelated saved keys are adopted')

	-- Idempotence: a repeated own ADDON_LOADED must not run the bootstrap
	-- twice (a second session code would break the per-load identity).
	local session = g.diag.session
	stub.now = 300
	T.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	check(g.diag.session == session and g.previousDiag == seed.diag,
		'P: initOnce neither restarts the session nor rotates again')
	check(g.diag.at == 300, 'P: a repeated own ADDON_LOADED still records')
	check(g.diag.beats == 0 and #g.errors == 1 and #g.queueLog == 1,
		'P: a repeated own ADDON_LOADED does not duplicate adopted data')

	-- The heartbeat writes into the adopted table, not an orphan.
	T.update(2.5)
	check(g.diag.beats == 1,
		'P: the heartbeat starts only after adoption and lands in the global')
	check(rawget(_G, 'CPBugFixDB') == g,
		'P: the global is still our table after the heartbeat')
end

--------------------------------------------------------------------------------
-- Q: /reload, with SmartExtraButton finishing after BugFix
--------------------------------------------------------------------------------
do
	local smart = 'ConsolePort_SmartExtraButton'
	local loaded, versions = {}, {}
	local seed = {
		diag = { at = 1, session = '1-abcdef', beats = 9,
			loadedAddons = { [smart] = { loaded = true, version = '0.7.0' } },
			smart = { cpeq = { version = '0.7.0' } } },
		rpc = { id = 'replay', cmd = '/cpbugfix cpeq' },
		rpcDone = true,
		rpcResult = { id = 'replay', at = 1, lines = { 'old 0.7.0' } },
	}
	local T, M = loadMod({ sv = seed, loaded = loaded, versions = versions })
	T.fire('ADDON_LOADED', smart)
	T.fire('PLAYER_LOGIN')
	T.fire('PLAYER_ENTERING_WORLD', false)
	T.fire('PLAYER_LOGOUT')
	check(M.GetDiag() == nil and _G.CPBugFixDB == seed,
		'Q: events before adoption leave the parsed snapshot alone')
	T.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local db = _G.CPBugFixDB
	local d, r = db.diag, db.rpcResult
	local session = d.session
	check(db.previousDiag == seed.diag and d ~= seed.diag and d.smart.cpeq == false,
		'Q: bootstrap preserves the persisted snapshot separately from live data')
	check(r.at == 100 and r.lines[1]:find('version=none', 1, true) ~= nil,
		'Q: persisted RPC intentionally replays at bootstrap before Smart loads')

	stub.now = 101
	loaded[smart], versions[smart] = true, '0.7.1'
	_G.CPEQ = { Version = '0.7.1', GetCastMode = function() return 'late-cast' end }
	T.fire('ADDON_LOADED', smart)
	check(d.at == 101 and d.smartAt == 101 and d.loadedAddons[smart].loaded
		and d.loadedAddons[smart].version == '0.7.1',
		'Q: watched ADDON_LOADED immediately captures newly loaded TOC metadata')
	check(type(d.smart.cpeq) == 'table' and d.smart.cpeq.version == '0.7.1',
		'Q: watched ADDON_LOADED immediately captures the late CPEQ API')
	check(d.session == session and d.beats == 0 and db.rpcResult == r,
		'Q: late capture neither restarts the session nor replays RPC')
	T.clearPrints()
	T.cmd('dump')
	T.cmd('cpeq')
	check(T.out():find('SXB=0.7.1', 1, true) ~= nil
		and T.out():find('CPBugFix cpeq: version=0.7.1 cast=late-cast', 1, true) ~= nil,
		'Q: actual slash diagnostics show fresh TOC and API versions before heartbeat')

	stub.now = 102
	_G.CPEQ.GetBindingKey = function() return 'PAD4' end
	T.fire('PLAYER_LOGIN')
	check(d.at == 102 and d.smart.cpeq.bindingKey == 'PAD4',
		'Q: login captures API state that became available after addon load')
	stub.now = 103
	_G.CPEQ.GetStep = function() return 2 end
	T.fire('PLAYER_ENTERING_WORLD', true)
	check(d.at == 103 and d.smart.cpeq.step == 2 and db.rpcResult == r,
		'Q: first reload PEW refreshes again without replaying RPC')

	stub.now = 104
	versions[smart], _G.CPEQ.Version = '0.7.2', '0.7.2'
	check(d.smart.cpeq.version == '0.7.1' and d.beats == 0,
		'Q: the last recorded version is stale before logout, with no heartbeat')
	T.fire('PLAYER_LOGOUT')
	check(d.savedAt == 104 and d.smartAt == 104
		and d.smart.cpeq.version == '0.7.2' and d.loadedAddons[smart].version == '0.7.2',
		'Q: logout records the current TOC and API versions before heartbeat')
	check(d.session == session and d.beats == 0 and db.rpcResult == r
		and db.previousDiag.smart.cpeq.version == '0.7.0',
		'Q: logout leaves the session, heartbeat, RPC and prior snapshot unchanged')

	local T2 = loadMod({ sv = db, loaded = loaded, versions = versions })
	stub.now = 105
	T2.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local nextDB = _G.CPBugFixDB
	check(nextDB.previousDiag == d and nextDB.previousDiag.smart.cpeq.version == '0.7.2',
		'Q: next load retains the just-saved logout snapshot as its only previous snapshot')
	check(nextDB.diag ~= d and nextDB.diag.session ~= session
		and nextDB.diag.version == '0.1.23' and nextDB.diag.savedAt == 105,
		'Q: next load starts a new current snapshot with its own version and session')
end

-- R: Smart icon reads use the regular recorder; commands show the captured data.
do
	local T, M = loadMod({ isSecret = function(v) return v == 'SECRET' end })
	local supplied = { anchor = 'ActualSlot', slotShown = true, slotVisible = false,
		hideReason = 'no-texture', appliedItem = 'item:42', candidate = 'item:43',
		texture = 'SECRET', extraField = 'ignore' }
	_G.CPEQ = { GetIconSnapshot = function() return supplied end }
	T.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local d = M.GetDiag()
	local icon = d.smart.icon
	check(type(icon) == 'table', 'R: icon stored in latest diag.smart')
	if type(icon) == 'table' then
		check(icon.anchor == 'ActualSlot' and icon.slotShown == true
			and icon.slotVisible == false and icon.appliedItem == 'item:42'
			and icon.candidate == 'item:43' and icon.texture == nil and icon.extraField == nil,
			'R: scalar allowlist preserves false and drops secrets')
		supplied.anchor = 'LaterSlot'
		T.clearPrints()
		T.cmd('status')
		T.cmd('dump')
		local out = T.out()
		check(out:find('anchor=ActualSlot', 1, true) and not out:find('LaterSlot', 1, true)
			and out:find('slotVisible=false', 1, true), 'R: commands report recorded, not resampled')
		T.update(2)
		check(d.beats == 1 and d.smart.icon.anchor == 'LaterSlot', 'R: normal heartbeat refreshes icon')
		_G.CPEQ.GetIconSnapshot = function() error('unavailable') end
		T.update(2)
		check(d.beats == 2 and d.smart.icon == false, 'R: broken provider drops stale icon without blocking heartbeat')
	end
end

-- S: Crossbar render reads and effective route are observed independently.
do
	local T, M = loadMod({ isSecret = function(v) return v == 'SECRET' end })
	local slotName = 'ConsolePortGroupCrossbar_PAD4'
	local glow = {
		GetTextureFilePath = function() return 'Interface/Buttons/UI-ActionButton-Border' end,
		GetDrawLayer = function() return 'OVERLAY', 1 end,
		GetBlendMode = function() return 'ADD' end,
		GetVertexColor = function() return 1, 0.8, 0.25 end,
		IsShown = function() return true end,
		IsVisible = function() return false end,
	}
	_G[slotName] = {
		icon = {
			GetTexture = function() return 42 end,
			GetVertexColor = function() return 0.4, 'SECRET', 0.4 end,
			IsDesaturated = function() return false end,
			GetAlpha = function() return 0.7 end,
			GetEffectiveAlpha = function() return 0.35 end,
			IsShown = function() return true end,
			IsVisible = function() return true end,
		},
		GetRegions = function(self) return self.icon, glow end,
	}
	_G[slotName].__LBGoverlay = {
		IsShown = function() return true end,
		IsVisible = function() return false end,
		GetEffectiveAlpha = function() return 0 end,
	}
	local state, reason = 'ready', 'ready'
	local lab = {}
	local getter = function(self, button)
		assert(self == lab and button == _G[slotName])
		return state, reason
	end
	lab.GetSmartCrossbarGlowState = getter
	_G.LibStub = { GetLibrary = function(self, major, silent)
		assert(self == _G.LibStub and major == 'LibActionButton-1.0' and silent == true)
		return lab, 171
	end }
	local proxyName = 'ConsolePortLayerProxy1'
	_G[proxyName] = { GetAttribute = function(_, attr)
		if attr == 'type' then return 'click' end
		if attr == 'clickbutton' then return { GetName = function() return slotName end } end
		if attr == 'action' then error('SECRET') end
		if attr == 'type1' then return 'SECRET' end
	end }
	local direct = 'CLICK CPEQButton:LeftButton'
	local route = direct
	_G.GetBindingAction = function(key, effective)
		if key == 'PAD4' then return effective and route or 'BASE_PAD4' end
		if key == 'ALT-PAD4' then return effective and 'CLICK '..slotName..':LeftButton' or '' end
	end
	T.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local d = M.GetDiag()
	local crossbar = d.smart.crossbar or {}
	local slot = crossbar[slotName] or {}
	local icon = slot.icon or {}
	local ready = slot.readinessGlow or {}
	local input = d.smart.input or {}
	check(icon.texture == 42 and icon.r == 0.4 and icon.g == nil and icon.b == 0.4
		and icon.desaturated == false and icon.alpha == 0.7 and icon.effectiveAlpha == 0.35
		and icon.shown and icon.visible, 'S: real icon fields are typed, independent and sanitized')
	check(ready.shown == true and ready.visible == false, 'S: matching readiness region is observed')
	local cached, overlay = slot.labGlow or {}, slot.sharedOverlayGlow or {}
	check(cached.state == 'ready' and cached.reason == 'ready' and cached.minor == 171
		and cached.visible == nil and overlay.shown == true and overlay.visible == false
		and overlay.effectiveAlpha == 0, 'S: cached readiness does not imply overlay visibility')
	lab.GetSmartCrossbarGlowState = nil
	M.SnapshotSmart()
	local unpatched = d.smart.crossbar[slotName]
	check(unpatched.labGlow == nil and unpatched.readinessGlow and unpatched.sharedOverlayGlow,
		'S: unpatched LAB retains both independent observations')
	lab.GetSmartCrossbarGlowState = function() error('SECRET') end
	M.SnapshotSmart()
	check(d.smart.crossbar[slotName].labGlow == nil, 'S: failing LAB accessor is isolated')
	lab.GetSmartCrossbarGlowState = getter
	state, reason = 'unknown', 'SECRET'
	M.SnapshotSmart()
	check(d.smart.crossbar[slotName].labGlow == nil, 'S: unreadable LAB reason is not saved')
	state, reason = 'unknown', 'not-evaluated'
	M.SnapshotSmart()
	cached = d.smart.crossbar[slotName].labGlow or {}
	check(cached.state == 'unknown' and cached.reason == 'not-evaluated',
		'S: explicit unknown differs from API unavailable')
	check((input.PAD4 or {}).route == 'direct' and input.PAD4.base == 'BASE_PAD4'
		and input.PAD4.effective == direct and (input['ALT-PAD4'] or {}).route == 'crossbar',
		'S: effective direct and Crossbar commands are distinct')
	route = 'CLICK '..proxyName..':LeftButton'
	state, reason = 'blocked', 'out-of-range'
	_G[slotName].icon.IsVisible = function() error('SECRET') end
	T.fire('PLAYER_LOGOUT')
	local db = _G.CPBugFixDB
	local pad4 = (db.diag.smart.input or {}).PAD4 or {}
	local proxy = pad4.proxy or {}
	check(pad4.route == 'consoleport-proxy' and proxy.type == 'click' and proxy.clickbutton == slotName
		and proxy.type1 == nil and proxy.action == nil and pad4.winner == nil,
		'S: actual readable proxy attributes, no inferred winner')
	local current = ((db.diag.smart.crossbar or {})[slotName] or {}).icon or {}
	check(current.visible == nil and current.shown == true, 'S: failed getter leaves only its field unknown')
	local leak = false
	for _, err in ipairs(db.errors) do if err.msg:find('SECRET', 1, true) then leak = true end end
	check(not leak, 'S: new readers never serialize exception payloads')
	local logoutSlot = db.diag.smart.crossbar[slotName]
	local logoutGlow = logoutSlot.labGlow or {}
	check(logoutGlow.state == 'blocked' and logoutGlow.reason == 'out-of-range',
		'S: final LAB decision is sampled at logout')
	_G[slotName], _G[proxyName] = nil, nil
	local T2 = loadMod({ sv = db })
	T2.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local saved = _G.CPBugFixDB
	check(saved.previousDiag == d and (saved.previousDiag.smart.input or {}).PAD4 == pad4
		and (((saved.previousDiag.smart.crossbar or {})[slotName] or {}).icon or {}).texture == 42
		and saved.previousDiag.smart.crossbar[slotName].labGlow == logoutGlow
		and saved.previousDiag.smart.crossbar[slotName].sharedOverlayGlow.visible == false
		and not (saved.diag.smart.crossbar or {})[slotName],
		'S: pre-serialization logout snapshot rotates with render and route fields intact')
end

-- T: A later empty sample must not erase evidence from this session.
do
	local T, M = loadMod({})
	local slotName = 'ConsolePortGroupCrossbar_PAD4'
	local function region(r, g, b, visible)
		return {
			GetVertexColor = function() return r, g, b end,
			IsVisible = function() return visible end,
		}
	end
	_G[slotName] = { icon = region(1, 1, 1, false), SlotBackground = region(0.8, 0.25, 0.25, true) }
	local state, reason = 'blocked', 'out-of-range'
	local smart = { candidateActive = true, candidate = 'item:42', appliedItem = 'item:42' }
	_G.CPEQ = { GetIconSnapshot = function() return smart end }
	_G.LibStub = { GetLibrary = function()
		return { GetSmartCrossbarGlowState = function() return state, reason end }, 171
	end }
	T.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local d = M.GetDiag()
	local first = (d.lastBlockedSlots or {})[slotName] or {}
	local bg = first.slotBackground or {}
	check(bg.r == 0.8 and bg.g == 0.25 and bg.b == 0.25 and bg.visible == true,
		'T: captures actual background RGB and visibility when blocked')
	_G[slotName].icon = region(1, 1, 1, true)
	reason = 'unusable'
	T.update(2)
	local payload = d.lastSmartPayload or {}
	local blocked = (d.lastBlockedSlots or {})[slotName] or {}
	check(payload.appliedItem == 'item:42' and payload.beat == 1 and blocked.beat == 1
		and (blocked.labGlow or {}).reason == 'unusable' and (blocked.icon or {}).r == 1
		and (blocked.icon or {}).visible == true,
		'T: latest active payload and actual blocked icon sample replace earlier evidence')
	smart = { candidateActive = false, candidate = 'item:43', appliedItem = '', appliedAction = 0 }
	state, reason = 'unknown', 'no-smart-payload'
	T.fire('PLAYER_LOGOUT')
	check(d.smart.crossbar[slotName].labGlow.reason == 'no-smart-payload'
		and d.lastSmartPayload == payload and (d.lastBlockedSlots or {})[slotName] == blocked,
		'T: empty logout refreshes current state without overwriting retained evidence')
	local T2 = loadMod({ sv = _G.CPBugFixDB })
	T2.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local saved = _G.CPBugFixDB
	check(saved.previousDiag.lastSmartPayload == payload
		and (saved.previousDiag.lastBlockedSlots or {})[slotName] == blocked
		and saved.diag.lastSmartPayload == nil and saved.diag.lastBlockedSlots == nil,
		'T: reload rotates evidence to previous session and starts empty')
end

--------------------------------------------------------------------------------
-- U: 0.1.17 -- ConsolePort native setting BugFixRecord gates the sampler ------
-- Payload shape (Cursor idiom), record=false freezes diag (heartbeat, hover
-- poll, forced records; no new errors), record=true resumes without a new
-- rotation, slash record writes through the same registry path, the panel
-- callback path applies live, and the no-CP fallback keeps recording.
--------------------------------------------------------------------------------
do
	-- U-a: registration payload + default-true recording.
	local T, M = loadMod({ cp = true })
	check(T.cp ~= nil and T.cp.vars ~= nil, 'U-a: AddVariables payload captured')
	local nvars = 0
	for _ in pairs(T.cp.vars or {}) do nvars = nvars + 1 end
	check(nvars == 1, 'U-a: exactly one registered var')
	local e = T.cp.vars and T.cp.vars.BugFixRecord or nil
	check(e ~= nil and e[1] ~= nil and e[1].ctor == 'Bool' and e[1].val == true,
		'U-a: BugFixRecord is Data.Bool(true)')
	check(e ~= nil and e.name == '진단 기록'
		and type(e.desc) == 'string' and e.desc ~= '',
		'U-a: BugFixRecord carries Korean name 진단 기록 and desc')
	check(e ~= nil and e.head == '버그픽스' and e.main == 'Interface'
		and type(e.sort) == 'number',
		'U-a: BugFixRecord is stamped head=버그픽스 main=Interface with a sort')
	local d = _G.CPBugFixDB.diag
	check(d.at == 100 and d.beats == 0, 'U-a: default record=true snapshots at load')
	T.update(2)
	check(d.beats == 1, 'U-a: default record=true heartbeat advances beats')

	-- U-b: record=false saved in the registry at load -> adopted diag stays
	-- as-is (no rotation), sampler frozen, status still reads the last
	-- snapshot; record=true resumes in place; the next load rotates as today.
	local seed = {
		diag = { at = 1, session = '999-abcdef', beats = 7, marker = 'saved' },
		errors = { { at = 1, msg = 'old error' } },
	}
	local T2 = loadMod({ cp = true, cpSaved = { BugFixRecord = false }, sv = seed })
	T2.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local g = _G.CPBugFixDB
	check(g.diag == seed.diag and g.diag.at == 1 and g.diag.beats == 7
		and g.diag.session == '999-abcdef' and g.diag.marker == 'saved',
		'U-b: record=false at load keeps the saved diag as-is (no rotation)')
	check(g.previousDiag == nil,
		'U-b: record=false at load does not rotate into previousDiag')
	stub.now = 200
	T2.update(2)
	T2.update(2)
	check(g.diag.at == 1 and g.diag.beats == 7 and g.diag.hover == nil,
		'U-b: heartbeat ticks do not update diag while record=false')
	check(#g.errors == 1, 'U-b: no errors are recorded while record=false')
	T2.clearPrints()
	T2.cmd('status')
	check(T2.out():find('session=999%-abcdef', 1) ~= nil,
		'U-b: status still reads the last saved snapshot while off')
	T2.cpWrite('BugFixRecord', true)
	stub.now = 300
	T2.update(2)
	check(g.diag.at == 300 and g.diag.beats == 8
		and g.diag.session == '999-abcdef' and g.previousDiag == nil,
		'U-b: record=true resumes in place (no invented rotation)')
	check(#g.errors == 1, 'U-b: resuming adds no errors')
	local resumed = g.diag
	local T2b = loadMod({ cp = true, cpStoreShared = T2.cp.store, sv = g })
	T2b.fire('ADDON_LOADED', 'ConsolePort_BugFix')
	local g2 = _G.CPBugFixDB
	check(g2.previousDiag == resumed and g2.diag ~= resumed
		and g2.diag.session ~= '999-abcdef' and g2.diag.beats == 0
		and g2.diag.at == 100,
		'U-b: the next load with record=true rotates current/previous as today')

	-- U-c: mid-session slash toggle writes through the registry; the sampler
	-- freezes (heartbeat, hover poll, forced records) and resumes without a
	-- burst or a new session.
	local T3, M3 = loadMod({ cp = true })
	local d3 = _G.CPBugFixDB.diag
	local session3 = d3.session
	T3.clearPrints()
	T3.cmd('record off')
	check(T3.out():find('record=false', 1, true) ~= nil,
		'U-c: slash record off is logged')
	local w3 = T3.cp.writes[#T3.cp.writes]
	check(T3.cp.store.BugFixRecord == false and w3 ~= nil
		and w3.key == 'BugFixRecord' and w3.value == false,
		'U-c: slash record off writes through the registry (spy)')
	stub.now = 200
	T3.update(2)
	T3.update(0.25)
	check(d3.at == 100 and d3.beats == 0,
		'U-c: heartbeat and hover poll do not update diag while off')
	stub.now = 250
	T3.fire('PLAYER_LOGIN')
	check(d3.at == 100, 'U-c: forced records are gated while off')
	stub.bindingThrow = true
	T3.update(2)
	check(#_G.CPBugFixDB.errors == 0,
		'U-c: failing reads record no errors while off')
	stub.bindingThrow = false
	local nwrites = #T3.cp.writes
	T3.clearPrints()
	T3.cmd('record bogus')
	check(T3.cp.store.BugFixRecord == false and #T3.cp.writes == nwrites,
		'U-c: an invalid record argument leaves the registry unchanged')
	check(T3.out():find('record on|off', 1, true) ~= nil,
		'U-c: an invalid record argument prints the expected form')
	T3.clearPrints()
	T3.cmd('record')
	check(T3.out():find('record=false', 1, true) ~= nil
		and #T3.cp.writes == nwrites,
		'U-c: bare record reports the current state without writing')
	T3.clearPrints()
	T3.cmd('record on')
	check(T3.out():find('record=true', 1, true) ~= nil
		and T3.cp.store.BugFixRecord == true,
		'U-c: slash record on writes through and is logged')
	stub.now = 300
	T3.update(2)
	check(d3.at == 300 and d3.beats == 1 and d3.session == session3,
		'U-c: resuming continues the same session with one heartbeat step')

	-- U-d: hover poll freezes and resumes (change-only writes preserved).
	local function fr(name, kind)
		local f = { name = name, kind = kind }
		function f:GetName() return self.name end
		function f:GetObjectType() return self.kind end
		function f:GetParent() return nil end
		return f
	end
	local hoverA, hoverB = fr('HoverA', 'Button'), fr('HoverB', 'Button')
	local hover = { focus = hoverA, tooltipText = 'tip' }
	local T4 = loadMod({ cp = true, hover = hover })
	local d4 = _G.CPBugFixDB.diag
	check(d4.hover.frame == 'HoverA', 'U-d: forced load records the hover frame')
	T4.cmd('record off')
	hover.focus = hoverB
	T4.update(0.25)
	check(d4.hover.frame == 'HoverA',
		'U-d: the hover poll writes nothing while record=false')
	T4.cmd('record on')
	T4.update(0.25)
	check(d4.hover.frame == 'HoverB',
		'U-d: the hover poll resumes writing when record=true')

	-- U-e: panel callback path (registry write -> handler) applies live.
	local T5 = loadMod({ cp = true })
	local d5 = _G.CPBugFixDB.diag
	T5.clearPrints()
	T5.cpWrite('BugFixRecord', false)
	check(T5.out():find('record=false', 1, true) ~= nil,
		'U-e: a panel toggle is debug-logged')
	stub.now = 200
	T5.update(2)
	check(d5.at == 100 and d5.beats == 0,
		'U-e: record=false via callback freezes the sampler')
	T5.cpWrite('BugFixRecord', true)
	stub.now = 300
	T5.update(2)
	check(d5.at == 300 and d5.beats == 1,
		'U-e: record=true via callback resumes the sampler')

	-- U-f: no-CP fallback records exactly as before; slash toggles the
	-- in-memory gate only.
	local T6 = loadMod({})
	check(_G.ConsolePort == nil, 'U-f: no ConsolePort global in no-CP env')
	local d6 = _G.CPBugFixDB.diag
	check(d6.at == 100, 'U-f: no-CP load snapshots as before')
	T6.update(2)
	check(d6.beats == 1, 'U-f: no-CP heartbeat records as before')
	T6.cmd('record off')
	stub.now = 200
	T6.update(2)
	check(d6.at == 100 and d6.beats == 1,
		'U-f: slash record off gates without CP')
	T6.cmd('record on')
	T6.update(2)
	check(d6.beats == 2, 'U-f: slash record on resumes without CP')

	-- U-g: CP present but CPAPI.LinkEnv absent -> GetData fallback registers.
	local T7 = loadMod({ cp = true, cpNoAPI = true })
	check(T7.cp.vars ~= nil and T7.cp.vars.BugFixRecord ~= nil
		and T7.cp.vars.BugFixRecord.head == '버그픽스',
		'U-g: registration works via the GetData fallback without CPAPI')
	check(_G.CPBugFixDB.diag.at == 100,
		'U-g: fallback path records with the default')
end

--------------------------------------------------------------------------------
-- V: 0.1.19 -- '/cpbugfix fixb' normalizes CPEQ_Clear (PAD2 -> account macro):
-- missing stop/clear lines are prepended in order, a missing
-- '/dismount [mounted]' is appended as the last line, an existing dismount
-- line is never duplicated or moved, other lines keep content/order, the
-- combat guard and readback check are unchanged, and a complete body is
-- left byte-for-byte alone (idempotent).
--------------------------------------------------------------------------------
do
	local function fixbLoad(body, opts)
		opts = opts or {}
		local T = loadMod({ macros = { CPEQ_Clear = 1 }, inCombat = opts.inCombat })
		local state = { body = body, edits = 0, editArgs = nil }
		_G.GetMacroInfo = function(idx)
			if idx ~= 1 then return nil end
			return 'CPEQ_Clear', 'INV_Misc_QuestionMark', state.body
		end
		_G.EditMacro = function(idx, name, icon, newBody)
			state.edits = state.edits + 1
			state.editArgs = { idx, name, icon, newBody }
			state.body = newBody
			return idx
		end
		return T, state
	end
	local function countLine(bodyText, line)
		local n = 0
		for l in (bodyText .. '\n'):gmatch('([^\n]*)\n') do
			if l:match('^%s*(.-)%s*$'):lower() == line then n = n + 1 end
		end
		return n
	end

	-- V-a: '/cleartarget' only -> all four lines in order; rerun identical.
	local Ta, sa = fixbLoad('/cleartarget')
	Ta.cmd('fixb')
	local repairedA = '/stopspelltarget\n/stopcasting\n/cleartarget\n/dismount [mounted]'
	check(sa.body == repairedA,
		'V-a: cleartarget-only body gains the stop lines before and dismount after')
	check(sa.edits == 1 and sa.editArgs[1] == 1 and sa.editArgs[2] == nil
		and sa.editArgs[3] == nil and sa.editArgs[4] == repairedA,
		'V-a: exactly one body-only EditMacro call')
	check(Ta.out():find('CPEQ_Clear updated and verified', 1, true) ~= nil,
		'V-a: readback-verified update is reported')
	Ta.cmd('fixb')
	check(sa.body == repairedA and sa.edits == 1,
		'V-a: second run is byte-identical and edits nothing more')

	-- V-b: current live Miriam shape (stops + cleartarget, dismount missing).
	local Tb, sb = fixbLoad('/stopspelltarget\n/stopcasting\n/cleartarget')
	Tb.cmd('fixb')
	check(sb.body == repairedA and sb.edits == 1,
		'V-b: dismount appended as last line to the stop/clear body')

	-- V-c: already complete -> unchanged byte-for-byte, no edit, twice.
	local Tc, sc = fixbLoad(repairedA)
	Tc.cmd('fixb')
	check(sc.body == repairedA and sc.edits == 0,
		'V-c: complete body is left byte-for-byte unchanged (no edit)')
	Tc.cmd('fixb')
	check(sc.body == repairedA and sc.edits == 0,
		'V-c: second run on a complete body is identical')
	check(Tc.out():find('already has stop, clear, and dismount lines', 1, true) ~= nil,
		'V-c: complete body reports no change needed')

	-- V-d: dismount present mid-body -> not duplicated, not moved; the other
	-- lines keep their content and relative order around it.
	local Td, sd = fixbLoad('/cleartarget\n/dismount [mounted]\n/customline')
	Td.cmd('fixb')
	check(sd.body == '/stopspelltarget\n/stopcasting\n/cleartarget\n/dismount [mounted]\n/customline',
		'V-d: mid-body dismount stays put, other lines preserved in order')
	check(countLine(sd.body, '/dismount [mounted]') == 1,
		'V-d: dismount line is not duplicated')

	-- V-e: combat guard still blocks everything (no edit, body untouched).
	local Te, se = fixbLoad('/cleartarget', { inCombat = true })
	Te.cmd('fixb')
	check(se.body == '/cleartarget' and se.edits == 0,
		'V-e: in combat the body is untouched and EditMacro is never called')
	check(Te.out():find('not allowed in combat', 1, true) ~= nil,
		'V-e: combat guard message unchanged')
end

do
	local T, M = loadMod({ isSecret = function(v) return v == 'CPSecret' end })
	local e = M.GetDiag().actionEvidence
	check(not e.presentation and not e.reticle and not e.labProvider and not e.buttons, 'W: missing features')
	local function handler() end
	_G.ConsolePortBarManager = { SetSmartCrossbarPresentation = handler }
	_G.ConsolePortTargetingHandler = { GetReticleTooltipFailure = handler }
	_G.LibStub = function(major, silent)
		assert(major == 'LibActionButton-1.0' and silent)
		return { SetCrossbarPresentationProvider = handler }, 171
	end
	local function other() end
	_G.ActionBarActionButtonMixin = { OnEvent = handler }
	_G.ActionButtonMixin = { OnEvent = other }
	local function button(name, fn)
		return { GetName = function() return name end, OnEvent = fn,
			GetScript = function() return fn == handler and other or handler end }
	end
	local array = { button('CPB_PAD4', handler), button('CPSecret', handler), button('Other', handler),
		button('LAB2', 'CPSecret') }
	local map = { arbitrary = button('CPEQButton', handler) }
	_G.ActionBarButtonEventsFrame = { frames = array }
	_G.ActionBarActionEventsFrame = { frames = map }
	_G.issecurevariable = function(t, k)
		if t == array and k == 1 then return false, 'ConsolePort_Bar' end
		return false, 'CPSecret'
	end
	e = M.Snapshot().actionEvidence
	check(e.presentation and e.reticle and e.labProvider and e.labMinor == 171, 'W: effective APIs')
	check(e.buttons.scanned == 4 and e.buttons.relevant == 2 and e.buttons.matches == 1
		and e.actions.matches == 1, 'W: array and map values, secret name and method, dispatch differs from GetScript')
	T.clearPrints(); T.cmd('dump')
	check(T.out():find('CPB_PAD4@tainted:ConsolePort_Bar', 1, true) and T.out():find('CPEQButton@tainted', 1, true)
		and not T.out():find('CPSecret', 1, true), 'W: slot provenance, secret source omitted')
	array[1], array[2] = button('ActionButton1', other), button('MultiBarBottomLeftButton2', handler)
	array[3], array[4] = button('ActionButton3', handler), button('ActionButton4', handler)
	_G.issecurevariable = function(t, k)
		if t == array and k == 1 then return false, 'SlotOwner' end
		if t == array[2] and k == 'OnEvent' then return false, 'EventOwner' end
		if t == array[3] and k == 'action' then return false, 'ActionOwner' end
		return true
	end
	T.fire('PLAYER_LOGIN')
	e = M.GetDiag().actionEvidenceLogin
	check(e.buttons.nativeTainted == 3 and e.buttons.matches == 2 and e.buttons.relevant == 3
		and e.buttons.samples[2]:find('OnEvent=tainted:EventOwner', 1, true), 'W: native slot, method and action provenance')
	_G.ActionBarActionButtonMixin = nil
	for i = 1, 600 do array[i] = button('LAB' .. i, handler) end
	M.Record(false)
	check(M.GetDiag().actionEvidence == e, 'W: heartbeat does not rescan')
	T.fire('PLAYER_LOGOUT')
	local last = M.GetDiag().actionEvidenceLogout
	check(last.mixin == 'ActionButtonMixin' and last.buttons.matches == 0 and M.GetDiag().actionEvidenceLogin == e,
		'W: fallback only when primary absent; logout preserves login')
	_G.ActionBarActionButtonMixin = { OnEvent = handler }
	local r = M.Snapshot().actionEvidence.buttons
	check(r.scanned == 512 and r.capped and r.matches == 512 and #r.samples == 2, 'W: scan and sample caps')
end

do
 local handler, old = nil, function() end
 handler = old
 _G.geterrorhandler = function() return handler end
 _G.seterrorhandler = function(fn) handler = fn end
 _G.debugstack = function() return 'Test.lua:9' end
 local T = loadMod({})
 T.fire('PLAYER_LOGIN')
 check(handler ~= old, 'quiet enabled')
 for i=1,2000 do handler('Demo.lua:42: test') end
 local q = CPBugFixDB.incidents or {}
 check(#q == 1 and q[1].count == 2000 and q[1].stack == 'Test.lua:9', 'aggregate')
 T.cmd('bugs'); check(T.out():find('Demo.lua',1,true) ~= nil, 'manual read')
 for i=1,50 do handler('err'..i) end
 check(#q == 20, 'bounded')
 T.cmd('quiet off'); check(handler == old, 'restore')
 T.cmd('quiet on'); T.cmd('record off'); check(handler == old, 'record gate restores')
 T.cmd('record on'); check(handler ~= old, 'resume')
 local before=q[1]; _G.issecretvalue=function(v) return v=='private' end
 handler('private'); check(q[1]==before, 'secret skipped')
 _G.issecretvalue=nil
 T.scripts.OnEvent(T.frames[1],'ADDON_ACTION_BLOCKED','Demo','Cast')
 check(q[1].msg=='Demo: Cast','blocked provenance')
 local other=function() end; handler=other; T.cmd('quiet off'); check(handler==other,'respect other handler')
 _G.geterrorhandler, _G.seterrorhandler = nil,nil
end
realPrint(('RESULT passed=%d failed=%d'):format(passed, failed))
if failed > 0 then os.exit(1) end
