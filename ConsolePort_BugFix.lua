-- ConsolePort_BugFix: diagnostics recorder for the ConsolePort addon stack.
--
-- RECORDING ONLY. This file never changes game behaviour: it does not touch a
-- binding, macro, CVar, ConsolePort setting, unit, or frame other than the one
-- event frame it creates for itself. Every client read is pcall guarded and
-- secret values are dropped. Disable the addon in the addon list to stop
-- recording.
--
-- SavedVariables: CPBugFixDB (account-wide)
--   CPBugFixDB.diag   = newest snapshot only (no history array)
--                        + session/beats heartbeat so a fresh file proves the
--                          addon is actually loaded and writing right now
--   CPBugFixDB.errors = last 5 { at, msg } entries from this addon's own pcall
--                       failures
--
-- File location:
--   WTF/Account/<accountID>/SavedVariables/CPBugFixDB.lua

local M = {}
_G.CPBugFix = M
M.Version = '0.1.3'

local MAX_ERRORS = 5
local HEARTBEAT_SECONDS = 2
local SESSION_CODE_LEN = 6
local HOVER_FOCI_MAX = 5
local HOVER_POLL_SECONDS = 0.25
local SMART_MACRO_MAX = 200
local SMART_DUMP_MACRO_MAX = 60

local ADDONS = {
	'ConsolePort',
	'ConsolePort_SmartExtraButton',
	'ConsolePort_SoftTip',
	'ConsolePort_CombatModeCrosshair',
	'ExtraQuestButton',
	'ConsolePort_BugFix',
}

local BINDINGS = {
	'PAD1', 'PAD2', 'PAD3', 'PAD4', 'PAD5', 'PAD6', 'PAD7', 'PAD8',
	'ALT-PAD4', 'ALT-PAD2',
}

local UNITS = { 'target', 'softenemy', 'softfriend', 'softinteract', 'mouseover' }

-- db is OUR OWN SavedVariables. Never a ConsolePort db.
local db = rawget(_G, 'CPBugFixDB')
if type(db) ~= 'table' then
	db = {}
	_G.CPBugFixDB = db
end
if type(db.diag) ~= 'table' then db.diag = {} end
if type(db.errors) ~= 'table' then db.errors = {} end

local function now()
	local f = rawget(_G, 'time')
	if type(f) == 'function' then
		local ok, v = pcall(f)
		if ok and type(v) == 'number' then return v end
	end
	local gt = rawget(_G, 'GetTime')
	if type(gt) == 'function' then
		local ok, v = pcall(gt)
		if ok and type(v) == 'number' then return v end
	end
	return nil
end

-- Always return the diag table, creating it when absent (e.g. after /cpbugfix clear).
local function ensureDiag()
	local d = db.diag
	if type(d) ~= 'table' then
		d = {}
		db.diag = d
	end
	return d
end

-- Six-character code for diag.session. math.random is pcall guarded so a
-- restricted global cannot abort load; the fallback is time-derived.
local function randomCode(n)
	local chars = 'abcdefghijklmnopqrstuvwxyz0123456789'
	local out = {}
	local rnd = rawget(_G, 'math')
	rnd = type(rnd) == 'table' and rnd.random or nil
	local seed = now() or 0
	for i = 1, n do
		local idx
		if type(rnd) == 'function' then
			local ok, v = pcall(rnd, 1, #chars)
			if ok and type(v) == 'number' then idx = v end
		end
		idx = idx or (((seed + i * 7) % #chars) + 1)
		out[i] = chars:sub(idx, idx)
	end
	return table.concat(out)
end

-- diag.session is created once per load; diag.beats starts at 0 and is bumped
-- by the 2 s heartbeat. Together they let a reader tell a live recorder from a
-- stale SavedVariables file.
local function ensureSession()
	local d = ensureDiag()
	if type(d.session) ~= 'string' or d.session == '' then
		d.session = tostring(now() or 0) .. '-' .. randomCode(SESSION_CODE_LEN)
	end
	if type(d.beats) ~= 'number' then d.beats = 0 end
	return d
end

-- A value may come back as a "secret" in restricted contexts. Such values are
-- never stored or tostring'd.
local function readable(v)
	if v == nil then return false end
	local isSecret = rawget(_G, 'issecretvalue')
	local canAccess = rawget(_G, 'canaccessvalue')
	if type(isSecret) == 'function' then
		local ok, secret = pcall(isSecret, v)
		if ok and secret then return false end
	end
	if type(canAccess) == 'function' then
		local ok, access = pcall(canAccess, v)
		if ok and access == false then return false end
	end
	return true
end

local function text(v)
	if type(v) ~= 'string' or v == '' then return nil end
	if not readable(v) then return nil end
	return v
end

local function recordError(msg)
	local list = db.errors
	if type(list) ~= 'table' then
		list = {}
		db.errors = list
	end
	list[#list + 1] = { at = now(), msg = tostring(msg) }
	while #list > MAX_ERRORS do table.remove(list, 1) end
end

-- pcall reader: a failing client API is recorded in CPBugFixDB.errors and the
-- snapshot value becomes false. It never aborts the snapshot.
local function safeCall(fn, ...)
	if type(fn) ~= 'function' then return false, nil end
	local ok, v = pcall(fn, ...)
	if not ok then
		recordError(v)
		return false, nil
	end
	return true, v
end

local function readBool(fn, ...)
	local ok, v = safeCall(fn, ...)
	if not ok or not readable(v) then return false end
	return v == true
end

local function readText(fn, ...)
	local ok, v = safeCall(fn, ...)
	if not ok or not readable(v) then return nil end
	if type(v) ~= 'string' and type(v) ~= 'number' then return nil end
	return tostring(v)
end

local function addonVersion(name)
	local cAddOns = rawget(_G, 'C_AddOns')
	local fn = cAddOns and cAddOns.GetAddOnMetadata
	if type(fn) == 'function' then
		local v = readText(fn, name, 'Version')
		if v then return v end
	end
	return readText(rawget(_G, 'GetAddOnMetadata'), name, 'Version')
end

local function addonLoaded(name)
	local cAddOns = rawget(_G, 'C_AddOns')
	local fn = cAddOns and cAddOns.IsAddOnLoaded
	if type(fn) == 'function' then
		local ok, v = safeCall(fn, name)
		if ok and readable(v) then return v == true end
	end
	return readBool(rawget(_G, 'IsAddOnLoaded'), name)
end

local function scanAddons()
	local out = {}
	for _, name in ipairs(ADDONS) do
		out[name] = {
			loaded = addonLoaded(name),
			version = addonVersion(name),
		}
	end
	return out
end

local function scanBindings()
	local out = {}
	for _, key in ipairs(BINDINGS) do
		out[key] = readText(rawget(_G, 'GetBindingAction'), key) or false
	end
	return out
end

local function scanUnits()
	local out = {}
	for _, unit in ipairs(UNITS) do
		out[unit] = readBool(rawget(_G, 'UnitExists'), unit)
	end
	out.targetHostile = readBool(rawget(_G, 'UnitCanAttack'), 'player', 'target')
	return out
end

-- Mouse-hover snapshot. Every read is pcall guarded and secret strings are
-- dropped. Nothing creates, moves, shows or hides a frame.
local function callText(fn, ...)
	local ok, v = safeCall(fn, ...)
	if not ok then return nil end
	return text(v)
end

local function frameLabel(f)
	if f == nil or not readable(f) then return nil end
	local name = callText(f.GetName, f)
	if name then return name end
	local obj = callText(f.GetObjectType, f) or 'Frame'
	return 'unnamed:' .. obj
end

local function readField(obj, method)
	if obj == nil or not readable(obj) then return nil end
	local fn = obj[method]
	if type(fn) ~= 'function' then return nil end
	local ok, v = safeCall(fn, obj)
	if not ok or not readable(v) then return nil end
	return v
end

local function parentChain(f)
	local parts = {}
	local cur = f
	for _ = 1, 4 do -- the hovered frame plus three parent steps
		if cur == nil or not readable(cur) then break end
		local label = frameLabel(cur)
		local obj = text((readField(cur, 'GetObjectType'))) or 'Frame'
		parts[#parts + 1] = (label or 'unnamed:' .. obj) .. '(' .. obj .. ')'
		cur = readField(cur, 'GetParent')
	end
	if #parts == 0 then return nil end
	return table.concat(parts, '>')
end

local function fociText()
	local getFoci = rawget(_G, 'GetMouseFoci')
	if type(getFoci) ~= 'function' then return nil end
	local ok, list = safeCall(getFoci)
	if not ok or not readable(list) or type(list) ~= 'table' then return nil end
	local parts = {}
	for i = 1, math.min(#list, HOVER_FOCI_MAX) do
		local label = frameLabel(list[i])
		if label then parts[#parts + 1] = label end
	end
	if #parts == 0 then return nil end
	return table.concat(parts, ',')
end

local function tooltipText()
	local tip = rawget(_G, 'GameTooltip')
	if not readable(tip) then return nil end
	if readField(tip, 'IsShown') ~= true then return nil end
	local fs = rawget(_G, 'GameTooltipTextLeft1')
	return text((readField(fs, 'GetText')))
end

-- A missing value is stored as false so every key exists in the saved file.
local function hoverField(v)
	if v == nil then return false end
	return v
end

local function forceHover(h, frame, foci, chain, tip)
	h.frame = frame
	h.foci = foci
	h.parentChain = chain
	h.tooltip = tip
end

local function writeChanged(h, key, value)
	if h[key] ~= value then h[key] = value end
end

local function snapshotHover(force)
	local d = ensureDiag()
	local h = d.hover
	if type(h) ~= 'table' then
		h = {}
		d.hover = h
	end
	local ok, focus = safeCall(rawget(_G, 'GetMouseFocus'))
	local frameName = hoverField(frameLabel(ok and focus or nil))
	local foci = hoverField(fociText())
	local chain = hoverField(parentChain(focus))
	local tip = hoverField(tooltipText())
	if force then
		forceHover(h, frameName, foci, chain, tip)
	else
		writeChanged(h, 'frame', frameName)
		writeChanged(h, 'foci', foci)
		writeChanged(h, 'parentChain', chain)
		writeChanged(h, 'tooltip', tip)
	end
end

--------------------------------------------------------------------------------
-- SmartExtraButton diagnostic (read-only)                                     --
--------------------------------------------------------------------------------

-- Scalar read from a plain Lua table without indexing a nil/foreign object.
local function tableScalar(t, key)
	if type(t) ~= 'table' or not readable(t) then return false end
	local ok, v = pcall(function() return t[key] end)
	if not ok or not readable(v) then return false end
	local tv = type(v)
	if tv == 'string' or tv == 'number' or tv == 'boolean' then return v end
	return false
end

-- Read one frame attribute, pcall guarded, secret filtered. 'macrotext' is
-- clipped to SMART_MACRO_MAX characters.
local function attrValue(btn, name)
	if btn == nil or not readable(btn) then return false end
	local okf, fn = pcall(function() return btn.GetAttribute end)
	if not okf or type(fn) ~= 'function' then return false end
	local ok, v = pcall(fn, btn, name)
	if not ok or not readable(v) then return false end
	local tv = type(v)
	if tv == 'string' then
		if name == 'macrotext' and #v > SMART_MACRO_MAX then
			v = v:sub(1, SMART_MACRO_MAX)
		end
		return v
	elseif tv == 'number' or tv == 'boolean' then
		return v
	end
	return false
end

local function buttonSummary(btn)
	if btn == nil or not readable(btn) then return false end
	local out = {}
	out.type = attrValue(btn, 'type')
	out.step = attrValue(btn, 'step')
	out.macrotext = attrValue(btn, 'macrotext')
	out.macroItem1 = attrValue(btn, 'macroItem1')
	out.macroSpell1 = attrValue(btn, 'macroSpell1')
	out.shown = readBool(btn.IsShown, btn)
	out.enabled = readBool(btn.IsEnabled, btn)
	out.name = readText(btn.GetName, btn) or false
	return out
end

-- Only documented CPEQ accessors are called. No db / global-field poking.
local function cpeqSummary()
	local api = rawget(_G, 'CPEQ')
	if api == nil or not readable(api) then return false end
	local out = {}
	local okv, version = pcall(function() return api.Version end)
	out.version = (okv and readable(version) and type(version) == 'string')
		and version or false
	local function call(name)
		local okf, fn = pcall(function() return api[name] end)
		if not okf or type(fn) ~= 'function' then return false end
		local okc, v = pcall(fn)
		if not okc or not readable(v) then return false end
		local tv = type(v)
		if tv == 'string' or tv == 'number' or tv == 'boolean' then return v end
		return false
	end
	out.castmode = call('GetCastMode')
	out.bindingKey = call('GetBindingKey')
	-- GetStep() is not exported in 0.7.0; try GetStep / GetStepState / GetCurrentStep.
	out.step = false
	for _, name in ipairs({ 'GetStep', 'GetStepState', 'GetCurrentStep' }) do
		local v = call(name)
		if v ~= false then out.step = v; break end
	end
	return out
end

-- Only the named scalars from CPEQDB are read.
local function cpeqDBSummary()
	local t = rawget(_G, 'CPEQDB')
	if type(t) ~= 'table' or not readable(t) then return false end
	local out = {}
	for _, key in ipairs({ 'mode', 'castmode', 'anchor', 'bindMode', 'bind',
		'item', 'xhair' }) do
		out[key] = tableScalar(t, key)
	end
	local oks, spell = pcall(function() return t.spell end)
	if oks and readable(spell) and type(spell) == 'table' then
		out.spellName = tableScalar(spell, 'name')
		out.spellId = tableScalar(spell, 'id')
	else
		out.spellName = false
		out.spellId = false
	end
	return out
end

-- Binding view for the CPEQ button, read-only.
local function bindingSummary()
	local out = {}
	out.pad4 = readText(rawget(_G, 'GetBindingAction'), 'PAD4') or false
	out.altPad4 = readText(rawget(_G, 'GetBindingAction'), 'ALT-PAD4') or false
	local ok, v = safeCall(rawget(_G, 'GetCurrentBindingSet'))
	if not ok or not readable(v) then
		out.set = false
	else
		local tv = type(v)
		out.set = (tv == 'number' or tv == 'string') and v or false
	end
	return out
end

local function buildSmart()
	local s = {}
	s.cpeq = cpeqSummary()
	s.button = buttonSummary(rawget(_G, 'CPEQButton'))
	s.clearButton = buttonSummary(rawget(_G, 'CPEQClearButton'))
	s.binding = bindingSummary()
	s.db = cpeqDBSummary()
	-- Flat mirrors kept for older readers of diag.smart.
	s.bindPAD4 = s.binding.pad4
	s.bindAltPAD4 = s.binding.altPad4
	s.inCombat = readBool(rawget(_G, 'InCombatLockdown'))
	return s
end

-- Always rewritten. The heartbeat changes diag.at/diag.beats on every 2 s tick,
-- so value comparison would save nothing; an unconditional write makes a fresh
-- SavedVariables file proof that the recorder is alive.
local function snapshotSmart()
	local d = ensureDiag()
	local ok, s = pcall(buildSmart)
	if not ok then
		recordError('smart: ' .. tostring(s))
		return
	end
	d.smart = s
	d.smartAt = now()
end

local function snapshot()
	local d = ensureDiag()
	d.version = M.Version
	d.savedAt = now()
	d.at = d.savedAt
	d.loadedAddons = scanAddons()
	d.bindings = scanBindings()
	d.units = scanUnits()
	return d
end

local function record(forceHover)
	local d = snapshot()
	snapshotSmart()
	snapshotHover(forceHover == true)
	return d
end

--------------------------------------------------------------------------------
-- Commands (chat only)                                                       --
--------------------------------------------------------------------------------

local function say(...)
	if print then print(...) end
end

local function oneline(v)
	if v == nil or v == false then return 'none' end
	return tostring(v):gsub('\n', '|n')
end

local function status()
	local d = db.diag
	if type(d) ~= 'table' or d.at == nil then
		say('CPBugFix: no snapshot yet (recording starts at login)')
	else
		local h = type(d.hover) == 'table' and d.hover or {}
		local b = type(d.bindings) == 'table' and d.bindings or {}
		local u = type(d.units) == 'table' and d.units or {}
		say(('CPBugFix: v%s at=%s errors=%d'):format(
			M.Version, tostring(d.at), #(db.errors or {})))
		say(('CPBugFix: session=%s beats=%s savedAt=%s'):format(
			oneline(d.session), tostring(d.beats or 0), tostring(d.savedAt)))
		say(('CPBugFix: PAD4=%s PAD2=%s ALT-PAD4=%s'):format(
			oneline(b.PAD4), oneline(b.PAD2), oneline(b['ALT-PAD4'])))
		say(('CPBugFix: target=%s hostile=%s softenemy=%s softfriend=%s softinteract=%s mouseover=%s'):format(
			tostring(u.target), tostring(u.targetHostile), tostring(u.softenemy),
			tostring(u.softfriend), tostring(u.softinteract), tostring(u.mouseover)))
		say('CPBugFix: hover=' .. oneline(h.frame) .. ' tooltip=' .. oneline(h.tooltip))
	end
end

local function shorten(v, max)
	if type(v) ~= 'string' then return v end
	if #v > max then return v:sub(1, max) .. '...' end
	return v
end

-- One-line SmartExtraButton summary for /cpbugfix dump.
local function smartLine(s)
	if type(s) ~= 'table' then return 'none' end
	local c = type(s.cpeq) == 'table' and s.cpeq or {}
	local b = type(s.button) == 'table' and s.button or {}
	local d = type(s.db) == 'table' and s.db or {}
	return ('cpeq=%s cast=%s key=%s step=%s btn=%s enabled=%s macro=%s mode=%s bind=%s combat=%s'):format(
		oneline(c.version), oneline(c.castmode), oneline(c.bindingKey),
		oneline(c.step), oneline(b.shown), oneline(b.enabled),
		oneline(shorten(b.macrotext, SMART_DUMP_MACRO_MAX)),
		oneline(d.mode), oneline(s.bindPAD4), oneline(s.inCombat))
end

local function dump()
	local d = db.diag
	if type(d) ~= 'table' or d.at == nil then
		say('CPBugFix dump: no snapshot yet')
		return
	end
	local h = type(d.hover) == 'table' and d.hover or {}
	local addons = type(d.loadedAddons) == 'table' and d.loadedAddons or {}
	local b = type(d.bindings) == 'table' and d.bindings or {}
	local u = type(d.units) == 'table' and d.units or {}
	local errs = db.errors or {}
	local lastErr = errs[#errs]
	local lines = {
		('CPBugFix dump: at=%s errors=%d v=%s beats=%s session=%s'):format(
			tostring(d.at), #errs, tostring(d.version), tostring(d.beats or 0),
			oneline(d.session)),
		('CPBugFix dump: addons ConsolePort=%s SXB=%s SoftTip=%s CMC=%s EQB=%s'):format(
			oneline(addons.ConsolePort and addons.ConsolePort.version),
			oneline(addons.ConsolePort_SmartExtraButton and addons.ConsolePort_SmartExtraButton.version),
			oneline(addons.ConsolePort_SoftTip and addons.ConsolePort_SoftTip.version),
			oneline(addons.ConsolePort_CombatModeCrosshair and addons.ConsolePort_CombatModeCrosshair.version),
			oneline(addons.ExtraQuestButton and addons.ExtraQuestButton.version)),
		'CPBugFix dump: bind PAD4=' .. oneline(b.PAD4)
			.. ' PAD2=' .. oneline(b.PAD2)
			.. ' ALT-PAD4=' .. oneline(b['ALT-PAD4'])
			.. ' ALT-PAD2=' .. oneline(b['ALT-PAD2']),
		('CPBugFix dump: units target=%s hostile=%s softenemy=%s softfriend=%s'):format(
			tostring(u.target), tostring(u.targetHostile),
			tostring(u.softenemy), tostring(u.softfriend)),
		('CPBugFix dump: units softinteract=%s mouseover=%s'):format(
			tostring(u.softinteract), tostring(u.mouseover)),
		'CPBugFix dump: hover=' .. oneline(h.frame) .. ' chain=' .. oneline(h.parentChain),
		'CPBugFix dump: smart=' .. smartLine(d.smart),
		'CPBugFix dump: tooltip=' .. oneline(h.tooltip),
		'CPBugFix dump: lastError=' .. (lastErr and oneline(lastErr.msg) or 'none'),
	}
	say(table.concat(lines, '\n'))
end

local function clear()
	db.diag = {}
	db.errors = {}
	say('CPBugFix: diag and errors cleared')
end

local function slash(msg)
	local cmd = tostring(msg or ''):lower():match('^%s*(%S*)') or ''
	if cmd == 'status' then
		status()
	elseif cmd == 'dump' then
		dump()
	elseif cmd == 'clear' then
		clear()
	else
		say('CPBugFix: /cpbugfix status | dump | clear')
	end
end

M.status = status
M.dump = dump
M.clear = clear
M.slash = slash

--------------------------------------------------------------------------------
-- Event frame (the only frame this addon creates)                             --
--------------------------------------------------------------------------------

local frame
local firstWorld = true

local function handleEvent(_, event, arg1)
	if event == 'ADDON_LOADED' then
		if arg1 == 'ConsolePort_BugFix' then
			record(true)
		end
		return
	end
	if event == 'PLAYER_LOGIN' then
		record(true)
		return
	end
	if event == 'PLAYER_ENTERING_WORLD' then
		-- The first PEW of a session follows login or /reload.
		if firstWorld then
			firstWorld = false
			record(true)
		end
	end
end

local function ensureFrame()
	if frame then return frame end
	if type(rawget(_G, 'CreateFrame')) ~= 'function' then return nil end
	frame = CreateFrame('Frame', 'CPBugFixEvents')
	frame:RegisterEvent('ADDON_LOADED')
	frame:RegisterEvent('PLAYER_LOGIN')
	frame:RegisterEvent('PLAYER_ENTERING_WORLD')
	frame:SetScript('OnEvent', function(f, event, arg1)
		local ok, err = pcall(handleEvent, f, event, arg1)
		if not ok then
			recordError('event ' .. tostring(event) .. ': ' .. tostring(err))
		end
	end)
	local elapsed = 0
	local heartbeat = 0
	frame:SetScript('OnUpdate', function(_, dt)
		local delta = tonumber(dt) or 0
		elapsed = elapsed + delta
		heartbeat = heartbeat + delta
		if heartbeat >= HEARTBEAT_SECONDS then
			local steps = 1
			local mathlib = rawget(_G, 'math')
			if type(mathlib) == 'table' and type(mathlib.floor) == 'function' then
				local okf, v = pcall(mathlib.floor, heartbeat / HEARTBEAT_SECONDS)
				if okf and type(v) == 'number' and v >= 1 then steps = v end
			end
			heartbeat = heartbeat - steps * HEARTBEAT_SECONDS
			local d = ensureSession()
			d.beats = (d.beats or 0) + steps
			local ok, err = pcall(record, false)
			if not ok then recordError('heartbeat: ' .. tostring(err)) end
		end
		if elapsed < HOVER_POLL_SECONDS then return end
		elapsed = 0
		local ok, err = pcall(snapshotHover, false)
		if not ok then recordError('hover: ' .. tostring(err)) end
	end)
	return frame
end

-- Slash command. Registering a chat command writes no saved data by itself.
if type(rawget(_G, 'SlashCmdList')) == 'table' then
	_G.SLASH_CPBUGFIX1 = '/cpbugfix'
	_G.SlashCmdList['CPBUGFIX'] = function(msg) slash(msg) end
end

ensureFrame()
-- Create session/beats before the first snapshot, then write once so the
-- SavedVariables file always exists from load.
ensureSession()
record(true)

M.Snapshot = function() return snapshot() end
M.SnapshotHover = function(force) snapshotHover(force) end
M.SnapshotSmart = function() snapshotSmart() end
M.Record = function(force) return record(force) end
M.GetDB = function() return db end
M.GetDiag = function() return db.diag end
M.Version = '0.1.3'
