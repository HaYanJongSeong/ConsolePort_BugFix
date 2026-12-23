-- ConsolePort_BugFix: diagnostics recorder for the ConsolePort addon stack.
--
-- RECORDING ONLY. This file never changes game behaviour: it does not touch a
-- binding, macro, CVar, ConsolePort setting, unit, or frame other than the one
-- event frame it creates for itself. Every client read is pcall guarded and
-- secret values are dropped. Disable the addon in the addon list, or turn
-- the ConsolePort setting BugFixRecord off, to stop recording.
--
-- SavedVariables: CPBugFixDB (account-wide)
--   CPBugFixDB.previousDiag = previous load's snapshot (one slot)
--   CPBugFixDB.diag      = current load's snapshot (no history array)
--                          + session/beats heartbeat so a fresh file proves the
--                            addon is actually loaded and writing right now
--   CPBugFixDB.errors    = last 5 { at, msg } entries from this addon's own pcall
--                          failures
--   CPBugFixDB.queue     = up to 10 '/cpbugfix ...' strings, run once on the
--                          addon's own ADDON_LOADED, then emptied
--   CPBugFixDB.queueLog  = last 20 { at, cmd, ok, reason } entries
--   CPBugFixDB.rpc       = { id, cmd } request or an array of requests, run on
--                          the addon's own ADDON_LOADED (never cleared here)
--   CPBugFixDB.rpcResult / rpcResults = { id, ok, at, lines, reason } result(s)
--   CPBugFixDB.rpcDone   = true once a request batch has been processed
--   ConsolePort setting 'BugFixRecord' (Bool, default true, CP panel group
--   'BugFix'; stored by ConsolePort, not here): when false the sampler
--   (heartbeat, hover poll and forced records) stops updating diag and the
--   last snapshot stays as-is. '/cpbugfix record on|off' writes through the
--   same registry path.
--
-- File location:
--   WTF/Account/<accountID>/SavedVariables/ConsolePort_BugFix.lua

-- WoW passes (addonName, env) to every addon file; the ConsolePort
-- integration below hands them to CPAPI.LinkEnv (FishAssist pilot idiom).
local ADDON_NAME_ARG, ADDON_ENV_ARG = ...

local M = {}
_G.CPBugFix = M
M.Version = '0.1.23'

-- 0.1.7: events the registration guard had to skip. Counted by
-- RegisterEventSafe() (declared next to ensureFrame() below) and reported as
-- `eventsSkipped=<n>` on one line of /cpbugfix status.
local eventsSkipped = 0

local MAX_ERRORS = 5
local HEARTBEAT_SECONDS = 2
local SESSION_CODE_LEN = 6
local HOVER_FOCI_MAX = 5
local HOVER_POLL_SECONDS = 0.25
local SMART_MACRO_MAX = 200
local SMART_DUMP_MACRO_MAX = 60
local STATE_MACRO_MAX = 80
local MAX_QUEUE = 10
local MAX_QUEUE_LOG = 20
local MAX_RPC_LINES = 20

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
--
-- LOAD ORDER (the reason for the split below): the client runs this file's
-- scope FIRST, loads CPBugFixDB from disk SECOND and fires ADDON_LOADED THIRD.
-- So _G.CPBugFixDB is still empty right here. Publishing our empty table now
-- and adopting the parsed file table later is what adoptSaved() does: reading
-- the SavedVariables at file scope used to leave every write in an orphan
-- table that nothing ever saved back to disk.
local db = {}
_G.CPBugFixDB = db

-- 0.1.8: set by adoptSaved(), read by initOnce() and the OnUpdate poll.
-- Nothing writes into `db` before this is true, so the nil-key merge below is
-- the first thing that ever touches a SavedVariables key.
local adopted = false

-- 0.1.17: the one user setting, ConsolePort native 'BugFixRecord' (Bool,
-- default true, panel group 'BugFix'). `settings.record` is the in-memory
-- cache the sampler gates on; when ConsolePort is present its registry is
-- the source of truth (synced by initCPIntegration below), and this default
-- preserves the pre-0.1.17 always-record behaviour when CP is absent.
-- applyRecordSetting / writeRecordSetting are assigned by the ConsolePort
-- integration block further down (after `say` exists); dispatch() reaches
-- them through these forward declarations.
local settings = { record = true }
local function recordEnabled() return settings.record == true end
local applyRecordSetting
local writeRecordSetting

-- Merge the client-loaded SavedVariables into OUR table, then put our table
-- back as the global so the client saves the table this addon writes to.
-- `db` is never reassigned: every function below closes over it.
-- ORDER (0.1.8, P10): db.diag / db.errors / db.queueLog are still nil here --
-- ensureSession() and record() were moved out of file scope into initOnce(),
-- which runs from our own ADDON_LOADED only after this function returns. So
-- the merge really adopts what is on disk, and THEN the normalization runs, so
-- a stale saved value cannot survive it either. Before 0.1.8 the file scope
-- recorded first, the nil-key merge found every key already filled, and every
-- stored value was silently dropped on each load.
local function adoptSaved()
	local saved = rawget(_G, 'CPBugFixDB')
	if type(saved) == 'table' and saved ~= db then
		for k, v in pairs(saved) do
			if db[k] == nil then db[k] = v end
		end
	end
	_G.CPBugFixDB = db
	if type(db.errors) ~= 'table' then db.errors = {} end
	if type(db.queue) ~= 'table' then db.queue = {} end
	if type(db.queueLog) ~= 'table' then db.queueLog = {} end
	-- Adopted at last: initOnce() rotates the snapshot only after the merge.
	adopted = true
end

-- A value may come back as a "secret" in restricted contexts. Such values are
-- never stored or tostring'd.
local function readable(v)
	if type(v) == 'nil' then return false end
	local isSecret = rawget(_G, 'issecretvalue')
	local canAccess = rawget(_G, 'canaccessvalue')
	if type(isSecret) == 'function' then
		local ok, secret = pcall(isSecret, v)
		if not ok or secret ~= false then return false end
	end
	if type(canAccess) == 'function' then
		local ok, access = pcall(canAccess, v)
		if not ok or access ~= true then return false end
	end
	return true
end

local function now()
	local f = rawget(_G, 'time')
	if type(f) == 'function' then
		local ok, v = pcall(f)
		if ok and readable(v) and type(v) == 'number' then return v end
	end
	local gt = rawget(_G, 'GetTime')
	if type(gt) == 'function' then
		local ok, v = pcall(gt)
		if ok and readable(v) and type(v) == 'number' then return v end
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
			if ok and readable(v) and type(v) == 'number' then idx = v end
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

local function text(v)
	if not readable(v) or type(v) ~= 'string' or v == '' then return nil end
	return v
end

-- Never invoke error-object metamethods or stringify restricted payloads.
local function errorText(v)
	if readable(v) and (type(v) == 'string' or type(v) == 'number') then return tostring(v) end
	return '[unavailable]'
end

local function recordError(msg)
	local list = db.errors
	if type(list) ~= 'table' then
		list = {}
		db.errors = list
	end
	list[#list + 1] = { at = now(), msg = errorText(msg) }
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
-- An unavailable permission probe is not a diagnostic error. Plain Lua
-- objects without this widget API remain supported. Never cache permission.
local function accessibleObject(obj)
	local kind = type(obj)
	if (kind ~= 'table' and kind ~= 'userdata') or not readable(obj) then return false end
	local ok, probe = pcall(function() return obj.IsForbidden end)
	if not ok then return false end
	if type(probe) == 'nil' then return true end
	if not readable(probe) or type(probe) ~= 'function' then return false end
	local success, forbidden = pcall(probe, obj)
	return success and readable(forbidden) and forbidden == false
end

local function lookupMethod(obj, method)
	local ok, fn = safeCall(function() return obj[method] end)
	if ok and type(fn) == 'function' and readable(fn) then return fn end
end

local function objectMethod(obj, method)
	if not accessibleObject(obj) then return nil end
	return lookupMethod(obj, method)
end

local function readField(obj, method)
	local fn = objectMethod(obj, method)
	if not fn then return nil end
	local ok, v = safeCall(fn, obj)
	if not ok or not readable(v) then return nil end
	return v
end

local function frameLabel(f)
	if not accessibleObject(f) then return nil end
	local nameFn = lookupMethod(f, 'GetName')
	local typeFn = lookupMethod(f, 'GetObjectType')
	if not nameFn and not typeFn then return nil end
	local _, name = safeCall(nameFn, f)
	local _, obj = safeCall(typeFn, f)
	obj = text(obj) or 'Frame'
	return text(name) or 'unnamed:' .. obj, obj
end

local function parentChain(f, label, obj)
	local parts = {}
	for i = 1, 4 do -- the hovered frame plus three parent steps
		if not label then break end
		parts[#parts + 1] = label .. '(' .. obj .. ')'
		if i == 4 then break end
		f = readField(f, 'GetParent')
		label, obj = frameLabel(f)
	end
	if #parts == 0 then return nil end
	return table.concat(parts, '>')
end

local function mouseFoci()
	local getFoci = rawget(_G, 'GetMouseFoci')
	if type(getFoci) ~= 'function' then return nil end
	local ok, list = safeCall(getFoci)
	if not ok or not readable(list) or type(list) ~= 'table' then return nil end
	local parts, first, firstLabel, firstType = {}
	for i = 1, HOVER_FOCI_MAX do
		local f = rawget(list, i)
		local label, obj = frameLabel(f)
		if i == 1 and label then first, firstLabel, firstType = f, label, obj end
		if label then parts[#parts + 1] = label end
	end
	return first, firstLabel, firstType, #parts > 0 and table.concat(parts, ',') or nil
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
	-- 0.1.17 gate: with recording off the poll must not even create diag.
	if not recordEnabled() then return end
	local d = ensureDiag()
	local h = d.hover
	if type(h) ~= 'table' then
		h = {}
		d.hover = h
	end
	local focus, label, obj, fociText = mouseFoci()
	if not label then
		local _, legacy = safeCall(rawget(_G, 'GetMouseFocus'))
		focus = legacy
		label, obj = frameLabel(focus)
	end
	local frameName = hoverField(label)
	local foci = hoverField(fociText)
	local chain = hoverField(parentChain(focus, label, obj))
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
	local ok, v = safeCall(function() return t[key] end)
	if not ok or not readable(v) then return false end
	local tv = type(v)
	if tv == 'string' or tv == 'number' or tv == 'boolean' then return v end
	return false
end

-- Read one frame attribute, pcall guarded, secret filtered. 'macrotext' is
-- clipped to SMART_MACRO_MAX characters.
local function attrValue(btn, name)
	if not accessibleObject(btn) then return false end
	local okf, fn = safeCall(function() return btn.GetAttribute end)
	if not okf or not readable(fn) or type(fn) ~= 'function' then return false end
	local ok, v = safeCall(fn, btn, name)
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
	if not readable(btn) then return false end
	local out = {}
	out.type = attrValue(btn, 'type')
	out.step = attrValue(btn, 'step')
	out.macrotext = attrValue(btn, 'macrotext')
	out.macroItem1 = attrValue(btn, 'macroItem1')
	out.macroSpell1 = attrValue(btn, 'macroSpell1')
	out.shown = readBool(objectMethod(btn, 'IsShown'), btn)
	out.enabled = readBool(objectMethod(btn, 'IsEnabled'), btn)
	out.name = readText(objectMethod(btn, 'GetName'), btn) or false
	return out
end

-- Only documented CPEQ accessors are called. No db / global-field poking.
local function cpeqSummary()
	local api = rawget(_G, 'CPEQ')
	if not readable(api) then return false end
	local out = {}
	local okv, version = safeCall(function() return api.Version end)
	out.version = (okv and readable(version) and type(version) == 'string')
		and version or false
	local function call(name)
		local okf, fn = safeCall(function() return api[name] end)
		if not okf or not readable(fn) or type(fn) ~= 'function' then return false end
		local okc, v = safeCall(fn)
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
	local oks, spell = safeCall(function() return t.spell end)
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

-- 공개 API에서 알려진 스칼라만 복사한다. 구버전이면 false.
local ICON_FIELDS = {
	'version', 'iconEnabled', 'refreshPending', 'anchor', 'anchorPoint',
	'slot', 'slotSource', 'source', 'texture', 'hideReason',
	'slotShown', 'slotVisible', 'slotStrata', 'slotLevel', 'slotEffectiveAlpha',
	'overlayShown', 'overlayVisible', 'overlayStrata', 'overlayLevel', 'overlayEffectiveAlpha',
	'candidate', 'candidateActive', 'candidateAutoEligible', 'candidateAutoReason', 'appliedCandidate', 'appliedItem', 'appliedSpell', 'appliedAction',
	'buttonType', 'buttonShown', 'buttonVisible', 'driver', 'driverState',
	'bindingKey', 'appliedBindingKey', 'bindingPending', 'bindingBase', 'bindingEffective',
}

local function smartIcon()
	local api = rawget(_G, 'CPEQ')
	if not readable(api) or type(api) ~= 'table' then return false end
	local ok, fn = safeCall(function() return api.GetIconSnapshot end)
	if not ok or not readable(fn) then return false end
	local got, icon = safeCall(fn)
	if not got or not readable(icon) or type(icon) ~= 'table' then return false end
	local out = {}
	for _, key in ipairs(ICON_FIELDS) do
		local read, v = safeCall(function() return icon[key] end)
		if read and readable(v) then
			local t = type(v)
			if t == 'string' or t == 'number' or t == 'boolean' then out[key] = v end
		end
	end
	return out
end

-- Verified retail Manager candidates and LAB texture field. Neither frame
-- visibility nor a binding command proves which secure action consumed input.
local CROSSBAR_Y = 'ConsolePortGroupCrossbar_PAD4'
local CLUSTER_Y = 'CPB_PAD4'

-- Use a fixed error message: restricted APIs may throw an unreadable payload.
local function observe(fn, ...)
	if type(fn) ~= 'function' or not readable(fn) then return nil end
	local ok, a, b, c = pcall(fn, ...)
	if not ok then recordError('crossbar/input: read failed'); return nil end
	if not readable(a) then a = nil end
	if not readable(b) then b = nil end
	if not readable(c) then c = nil end
	return a, b, c
end

local function observedMember(obj, key)
	if not accessibleObject(obj) then return nil end
	return observe(function() return obj[key] end)
end

local function observedCall(obj, method, ...)
	return observe(observedMember(obj, method), obj, ...)
end

local function scalar(v)
	local t = type(v)
	if t == 'string' then return v:sub(1, SMART_MACRO_MAX) end
	if t == 'number' and v == v and v > -math.huge and v < math.huge then return v end
	if t == 'boolean' then return v end
end

local function regionSummary(region)
	local r, g, b = observedCall(region, 'GetVertexColor')
	return {
		texture = scalar(observedCall(region, 'GetTexture')),
		r = scalar(r), g = scalar(g), b = scalar(b),
		desaturated = scalar(observedCall(region, 'IsDesaturated')),
		alpha = scalar(observedCall(region, 'GetAlpha')),
		effectiveAlpha = scalar(observedCall(region, 'GetEffectiveAlpha')),
		shown = scalar(observedCall(region, 'IsShown')),
		visible = scalar(observedCall(region, 'IsVisible')),
	}
end

-- Keep the legacy quest-ready border signature separate from both the
-- LAB cached decision and the live shared overlay.
local function readinessRegion(slot)
	local get = observedMember(slot, 'GetRegions')
	if type(get) ~= 'function' or not readable(get) then return nil end
	local function inspect(...)
		local matched
		for i = 1, select('#', ...) do
			local region = select(i, ...)
			local layer, sublevel = observedCall(region, 'GetDrawLayer')
			if layer == 'OVERLAY' and sublevel == 1 and observedCall(region, 'GetBlendMode') == 'ADD' then
				local path = observedCall(region, 'GetTextureFilePath')
				if type(path) ~= 'string' then path = observedCall(region, 'GetTexture') end
				if type(path) == 'string' and path:lower():gsub('\\', '/') == 'interface/buttons/ui-actionbutton-border' then
					local r, g, b = observedCall(region, 'GetVertexColor')
					if r == 1 and type(g) == 'number' and math.abs(g - 0.8) < 0.001 and b == 0.25 then
						if matched then return nil end -- ambiguous signature
						matched = region
					end
				end
			end
		end
		return matched and regionSummary(matched)
	end
	return observe(function() return inspect(get(slot)) end)
end

-- ConsolePort uses the same LibStub major (retail baseline minor 171).
-- Check the optional method, not the minor: the patch does not bump it.
local function labGlowSummary(lab, minor, slot)
	local state, reason = observedCall(lab, 'GetSmartCrossbarGlowState', slot)
	if state ~= 'ready' and state ~= 'blocked' and state ~= 'unknown' then return nil end
	if type(reason) ~= 'string' then return nil end
	return { state = state, reason = scalar(reason), minor = type(minor) == 'number' and scalar(minor) or nil }
end

local function sharedOverlaySummary(slot)
	-- Deployed LibButtonGlow uses this frame for both proc and Crossbar glow.
	local overlay = observedMember(slot, '__LBGoverlay')
	if not overlay then return nil end
	return {
		shown = scalar(observedCall(overlay, 'IsShown')),
		visible = scalar(observedCall(overlay, 'IsVisible')),
		effectiveAlpha = scalar(observedCall(overlay, 'GetEffectiveAlpha')),
	}
end

local function crossbarSummary()
	local out = {}
	local lab, minor = observedCall(rawget(_G, 'LibStub'), 'GetLibrary', 'LibActionButton-1.0', true)
	for _, name in ipairs({ CROSSBAR_Y, CLUSTER_Y }) do
		local slot = rawget(_G, name)
		if accessibleObject(slot) then
			local icon = observedMember(slot, 'icon')
			local labGlow = labGlowSummary(lab, minor, slot)
			local background = labGlow and labGlow.state == 'blocked'
				and observedMember(slot, 'SlotBackground')
			out[name] = {
				shown = scalar(observedCall(slot, 'IsShown')),
				visible = scalar(observedCall(slot, 'IsVisible')),
				icon = icon and regionSummary(icon),
				slotBackground = background and regionSummary(background) or nil,
				readinessGlow = readinessRegion(slot),
				labGlow = labGlow,
				sharedOverlayGlow = sharedOverlaySummary(slot),
			}
		end
	end
	return out
end

local PROXY_ATTRIBUTES = { 'type', 'type1', 'type2', 'action', 'action1', 'action2',
	'clickbutton', 'clickbutton1', 'clickbutton2' }

local function proxySummary(name)
	local obj = rawget(_G, name)
	local get = observedMember(obj, 'GetAttribute')
	if type(get) ~= 'function' then return nil end
	local out = {}
	for _, attr in ipairs(PROXY_ATTRIBUTES) do
		local value = observe(get, obj, attr)
		if attr:match('^clickbutton') and (type(value) == 'table' or type(value) == 'userdata') then
			value = observedCall(value, 'GetName')
		end
		out[attr] = scalar(value)
	end
	return out
end

local function inputSummary(icon)
	local out = {}
	local get = rawget(_G, 'GetBindingAction')
	local function capture(key)
		if type(key) ~= 'string' or #key > 40 or not key:match('^[A-Z0-9%-]+$') or out[key] then return end
		local base, effective = observe(get, key, false), observe(get, key, true)
		local row = { route = 'unknown' }
		if type(base) == 'string' then row.base = scalar(base) end
		if type(effective) == 'string' then
			row.effective = scalar(effective)
			local target, button = effective:match('^CLICK ([%w_]+):([%w_]+)$')
			if target then row.target, row.mouseButton = scalar(target), scalar(button) end
			if effective == '' then row.route = 'unbound'
			elseif target == 'CPEQButton' then row.route = 'direct'
			elseif target == CROSSBAR_Y or target == CLUSTER_Y then row.route = 'crossbar'
			elseif target and target:match('^ConsolePortLayerProxy%d+$') then
				row.route = 'consoleport-proxy'
				row.proxy = proxySummary(target)
			else row.route = 'other' end
		end
		out[key] = row
	end
	capture('PAD4')
	capture('ALT-PAD4')
	if icon then capture(icon.bindingKey); capture(icon.appliedBindingKey) end
	return out
end

-- A persisted log is evidence only, not proof FishAssist is running.
local function fishLogSummary()
	local fish = rawget(_G, 'ConsolePort_FishAssistDB')
	if not readable(fish) or type(fish) ~= 'table' then return false end
	local ok, log = safeCall(function() return fish.log end)
	if not ok or not readable(log) or type(log) ~= 'table' then return false end
	local got, count = safeCall(function() return #log end)
	if not got or not readable(count) or type(count) ~= 'number' then return false end
	local out = { count = count }
	if count > 0 then
		local found, entry = safeCall(function() return log[count] end)
		if found then
			out.event = text(tableScalar(entry, 'event')) or false
			out.t = tableScalar(entry, 't')
		end
	end
	return out
end

local function buildSmart()
	local s = {}
	s.cpeq = cpeqSummary()
	s.icon = smartIcon()
	s.softTipVersion = text(tableScalar(rawget(_G, 'CPSoftTip'), 'Version')) or false
	s.fishLog = fishLogSummary()
	if s.cpeq and not s.cpeq.bindingKey and s.icon then
		s.cpeq.bindingKey = text(s.icon.appliedBindingKey) or text(s.icon.bindingKey) or false
	end
	s.crossbar = crossbarSummary()
	s.input = inputSummary(s.icon)
	s.button = buttonSummary(rawget(_G, 'CPEQButton'))
	if s.cpeq and not s.cpeq.step and s.button then s.cpeq.step = s.button.step end
	s.clearButton = buttonSummary(rawget(_G, 'CPEQClearButton'))
	s.binding = bindingSummary()
	s.db = cpeqDBSummary()
	-- Flat mirrors kept for older readers of diag.smart.
	s.bindPAD4 = s.binding.pad4
	s.bindAltPAD4 = s.binding.altPad4
	s.inCombat = readBool(rawget(_G, 'InCombatLockdown'))
	return s
end

local function hasPayloadValue(v)
	v = scalar(v)
	return (type(v) == 'string' and v ~= '') or (type(v) == 'number' and v > 0)
end

local function copySample(row)
	if type(row) ~= 'table' then return nil end
	local out = {}
	for key, value in pairs(row) do out[key] = scalar(value) end
	return out
end

-- Observation only: manually select a live hostile hard target. This does not
-- test soft-only, cursor, or confirm input; no cast/macro is executed here.
local function questItemProbe(s, id)
	local icon = s.icon
	local subject = 'item:' .. id
	if not icon or (icon.appliedItem ~= subject and icon.appliedItem ~= id)
		or icon.appliedBindingKey ~= 'PAD4' or icon.buttonVisible ~= true then return end
	local button = rawget(_G, 'CPEQButton')
	local function attr(key) return observedCall(button, 'GetAttribute', key) end
	if attr('useAction') ~= false or attr('mode') ~= 'item' or attr('hasSecondary') ~= false then return end
	local step, macroRoute = attr('step')
	if step == 1 and attr('macroItem1') == table.concat({
		'/use [@target,harm,exists,nodead] ' .. subject,
		'/use [@softenemy,exists,harm,nodead] ' .. subject,
		'/use [@softinteract,exists] ' .. subject,
		'/use ' .. subject,
	}, '\n') then
		macroRoute = 'soft-hard-target-first'
	elseif step == 2 and attr('macroItem2') == '/stopspelltarget\n/use [@target] ' .. subject then
		macroRoute = 'explicit-hard-target'
	else return end
	local unit = 'target'
	if observe(UnitExists, unit) ~= true or observe(UnitCanAttack, 'player', unit) ~= true
		or observe(UnitIsDeadOrGhost, unit) ~= false then return end
	local guid = observe(UnitGUID, unit)
	local npc = type(guid) == 'string' and tonumber(guid:match('^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-[0-9a-fA-F]+$'))
	if not npc then return end
	local hp, maxHp = scalar(observe(UnitHealth, unit)), scalar(observe(UnitHealthMax, unit))
	local range = observe(observedMember(C_Item, 'IsItemInRange'), id, unit)
	local row = {
		itemID = id, unit = unit, route = 'hard-target-only', macroRoute = macroRoute, npcID = npc,
		health = hp, maxHealth = maxHp, y = {},
	}
	if type(range) == 'boolean' then row.inItemRange = range end
	if type(hp) == 'number' and type(maxHp) == 'number' and hp > 0 and hp <= maxHp then
		row.healthPct = hp / maxHp * 100
	end
	if id == 36847 then
		if npc ~= 26283 and range ~= false then
			row.case = 'wrong'
		elseif npc == 26283 and row.healthPct and row.healthPct < 35 then
			if range == true then row.case = 'good'
			elseif range == false then row.case = 'outOfRange' end
		end
		if not row.case then return end
		row.expectedCheckRangeTrue = row.case == 'good'
		row.expectedCheckRangeFalse = row.case ~= 'wrong'
	end
	for _, name in ipairs({ CROSSBAR_Y, CLUSTER_Y }) do
		local slot = s.crossbar[name]
		row.y[name] = slot and {
			visible = slot.visible,
			sharedOverlay = copySample(slot.sharedOverlayGlow),
			overlayStatus = slot.visible == true and (slot.sharedOverlayGlow and 'observed' or 'no-readable-overlay')
				or 'not-visible',
			lab = copySample(slot.labGlow),
		} or { overlayStatus = 'widget-unavailable' }
	end

	local function query(fn, ...)
		if not readable(fn) or type(fn) ~= 'function' then return nil, 'unavailable' end
		local ok, result = pcall(fn, ...)
		if not ok then return nil, 'error' end
		if not readable(result) or type(result) ~= 'boolean' then return nil, 'not-readable-boolean' end
		return result, 'ok'
	end
	local getSlots = observedMember(C_Container, 'GetContainerNumSlots')
	local getBagID = observedMember(C_Container, 'GetContainerItemID')
	local getLocationID = observedMember(C_Item, 'GetItemID')
	local canUse = observedMember(C_QuestItemUse, 'CanUseQuestItemOnObject')
	row.status = 'no-verified-bag-location'
	local reagentBag = observedMember(observedMember(Enum, 'BagIndex'), 'ReagentBag')
	for bag = 0, reagentBag == 5 and 5 or 4 do
		local slots = observe(getSlots, bag)
		if type(slots) == 'number' and slots >= 1 and slots <= 200 then
			for slot = 1, slots do
				if observe(getBagID, bag, slot) == id then
					local loc = observedCall(ItemLocation, 'CreateFromBagAndSlot', bag, slot)
					if loc and observe(getLocationID, loc) == id then
						row.bag, row.slot, row.status = bag, slot, 'verified'
						row.checkRangeTrue, row.checkRangeTrueStatus = query(canUse, loc, unit, true)
						row.checkRangeFalse, row.checkRangeFalseStatus = query(canUse, loc, unit, false)
						return row
					end
				end
			end
		end
	end
	return row
end

local function retainFrostGem(d, s)
	local row = questItemProbe(s, 36847)
	if not row then return end
	row.at, row.beat = d.smartAt, d.beats
	local samples = d.frostGemQuestItemUse or {}
	local previous = samples[row.case]
	-- Keep at most one row per case. A subsequent failed API read cannot
	-- erase an actual result, e.g. while leaving the area before logout.
	if not previous or previous.checkRangeTrueStatus ~= 'ok' or row.checkRangeTrueStatus == 'ok' then
		samples[row.case] = row
	end
	d.frostGemQuestItemUse = samples
end

local function retainSilkWyrm(d, s)
	local row = questItemProbe(s, 250919)
	if not row then return end
	row.at, row.beat = d.smartAt, d.beats
	row.questID, row.spellID = 91388, 1251647
	-- Descriptive 10-point buckets, not a rule about a valid target or HP.
	row.healthBinLowPct = row.healthPct and math.min(90, math.floor(row.healthPct / 10) * 10)
	local rows = d.silkWyrmQuestItemUse or {}
	d.silkWyrmQuestItemUse = rows
	local failed
	for i, old in ipairs(rows) do
		if old.checkRangeTrueStatus ~= 'ok' then failed = failed or i end
		if old.npcID == row.npcID and old.healthBinLowPct == row.healthBinLowPct
			and old.inItemRange == row.inItemRange then
			if row.checkRangeTrueStatus ~= 'ok' and old.checkRangeTrueStatus == 'ok' then return end
			if old.checkRangeTrueStatus ~= 'ok' or (old.checkRangeTrue == row.checkRangeTrue
				and old.checkRangeFalse == row.checkRangeFalse) then
				table.remove(rows, i)
				break
			end
		end
	end
	if #rows >= 24 then
		if not failed and row.checkRangeTrueStatus ~= 'ok' then return end
		table.remove(rows, failed or 1)
	end
	rows[#rows + 1] = row
end

local function retainSmartEvidence(d, s)
	local at, beat = d.smartAt, d.beats
	local icon = s.icon
	if type(icon) == 'table' and (hasPayloadValue(icon.appliedCandidate)
		or hasPayloadValue(icon.appliedItem) or hasPayloadValue(icon.appliedSpell)
		or hasPayloadValue(icon.appliedAction)
		or (icon.candidateActive == true and hasPayloadValue(icon.candidate))) then
		local row = { at = at, beat = beat }
		for _, key in ipairs({ 'candidate', 'candidateActive', 'candidateAutoEligible', 'candidateAutoReason', 'appliedCandidate',
			'appliedItem', 'appliedSpell', 'appliedAction', 'bindingKey', 'appliedBindingKey' }) do
			row[key] = scalar(icon[key])
		end
		d.lastSmartPayload = row
	end
	-- One actual sample per known slot, independent of the retained payload.
	-- LAB supplies a cached decision, not a tint marker or rendered pixels.
	for name, slot in pairs(s.crossbar) do
		if slot.labGlow and slot.labGlow.state == 'blocked' then
			d.lastBlockedSlots = d.lastBlockedSlots or {}
			d.lastBlockedSlots[name] = {
				at = at, beat = beat, shown = slot.shown, visible = slot.visible,
				labGlow = copySample(slot.labGlow), icon = copySample(slot.icon),
				slotBackground = copySample(slot.slotBackground),
				sharedOverlayGlow = copySample(slot.sharedOverlayGlow),
			}
		end
	end
end

-- Always rewritten in memory. The heartbeat changes diag.at/diag.beats on
-- every 2 s tick, so value comparison would save nothing. The client owns
-- SavedVariables serialization.
local function snapshotSmart()
	if not recordEnabled() then return end
	local d = ensureDiag()
	local ok, s = pcall(buildSmart)
	if not ok then
		recordError('smart: ' .. errorText(s))
		return
	end
	d.smart = s
	d.smartAt = now()
	retainSmartEvidence(d, s)
	if not pcall(retainFrostGem, d, s) then recordError('frost gem: probe failed') end
	if not pcall(retainSilkWyrm, d, s) then recordError('silk wyrm: probe failed') end
end

-- Registry membership and slot provenance are observations, not attribution.
-- Iterate values for both the dense button array and the keyed action map.
local function slotEvidence(obj, key)
	local probe = rawget(_G, 'issecurevariable')
	if type(probe) ~= 'function' or not readable(probe) then return 'unknown' end
	-- Some clients reject non-string registry keys. Never coerce a key.
	local ok, secure, source = pcall(probe, obj, key)
	if not ok or not readable(secure) or type(secure) ~= 'boolean' then return 'unknown' end
	if secure then return 'secure' end
	if readable(source) and type(source) == 'string' and #source <= 48 and source:match('^[%w_%-]+$') then
		return 'tainted:' .. source, true
	end
	return 'tainted', true
end

local function registryEvidence(global, handler)
	local frames = observedMember(rawget(_G, global), 'frames')
	if type(frames) ~= 'table' then return false end
	local r = { scanned = 0, relevant = 0, matches = 0, nativeTainted = 0, samples = {}, capped = false }
	local key
	while r.scanned < 512 do
		local ok, k, button = pcall(next, frames, key)
		if not ok or not readable(k) then
			r.incomplete = not ok or type(k) ~= 'nil'
			return r
		end
		key = k
		r.scanned = r.scanned + 1
		local name = observedCall(button, 'GetName')
		if type(name) == 'string' and #name <= 64 and name:match('^[%w_]+$') then
			local addon = name:match('^ConsolePort') or name:match('^CP') or name:match('^LAB')
				or name:match('^LibActionButton')
			local native = name:match('^ActionButton%d+$') or name:match('^MultiBar%w+Button%d+$')
				or name:match('^OverrideActionBarButton%d+$') or name:match('^ExtraActionButton%d+$')
				or name:match('^PetActionButton%d+$') or name:match('^StanceButton%d+$')
			if addon or native then
				local method = observedMember(button, 'OnEvent')
				local match = handler and rawequal(method, handler)
				local slot, ts = slotEvidence(frames, key)
				local event, te = slotEvidence(button, 'OnEvent')
				local action, ta = slotEvidence(button, 'action')
				local flagged = native and (ts or te or ta)
				if flagged then r.nativeTainted = r.nativeTainted + 1 end
				if addon or flagged then
					r.relevant = r.relevant + 1
					if match then r.matches = r.matches + 1 end
					if (match or flagged) and #r.samples < 2 then
						r.samples[#r.samples + 1] = name .. '@' .. slot .. '/OnEvent=' .. event .. '/action=' .. action
					end
				end
			end
		end
	end
	r.capped = true
	return r
end

local function actionEvidence()
	local manager = rawget(_G, 'ConsolePortBarManager')
	local targeting = rawget(_G, 'ConsolePortTargetingHandler')
	local stub = rawget(_G, 'LibStub')
	local lab, minor
	if type(observedMember(stub, 'GetLibrary')) == 'function' then
		lab, minor = observedCall(stub, 'GetLibrary', 'LibActionButton-1.0', true)
	elseif readable(stub) then
		lab, minor = observe(function() return stub('LibActionButton-1.0', true) end)
	end
	local mixin = 'ActionBarActionButtonMixin'
	local handler = observedMember(rawget(_G, mixin), 'OnEvent')
	if type(handler) ~= 'function' then
		mixin = 'ActionButtonMixin'
		handler = observedMember(rawget(_G, mixin), 'OnEvent')
	end
	if type(handler) ~= 'function' then handler = nil end
	return {
		presentation = type(observedMember(manager, 'SetSmartCrossbarPresentation')) == 'function',
		reticle = type(observedMember(targeting, 'GetReticleTooltipFailure')) == 'function',
		lab = type(lab) == 'table', labMinor = type(minor) == 'number' and scalar(minor) or false,
		labProvider = type(observedMember(lab, 'SetCrossbarPresentationProvider')) == 'function',
		handler = handler ~= nil, mixin = handler and mixin or false, at = now(),
		buttons = registryEvidence('ActionBarButtonEventsFrame', handler),
		actions = registryEvidence('ActionBarActionEventsFrame', handler),
	}
end

local function snapshot(skipEvidence)
	local d = ensureDiag()
	d.version = M.Version
	d.savedAt = now()
	d.at = d.savedAt
	d.loadedAddons = scanAddons()
	d.bindings = scanBindings()
	d.units = scanUnits()
	if not skipEvidence then d.actionEvidence = observe(actionEvidence) or false end
	return d
end

local function record(forceHover, event)
	-- 0.1.17 gate: the single recording entry point. When off, no snapshot,
	-- smart or hover sample is taken and no read can record an error; the
	-- existing diag is returned untouched (slash status keeps reading it).
	if not recordEnabled() then return db.diag end
	local capture = event == 'PLAYER_LOGIN' or event == 'PLAYER_LOGOUT'
	local d = snapshot(not capture and ensureDiag().actionEvidence ~= nil)
	if capture then
		local key = event == 'PLAYER_LOGIN' and 'actionEvidenceLogin' or 'actionEvidenceLogout'
		d[key] = d.actionEvidence
	end
	snapshotSmart()
	snapshotHover(forceHover == true)
	return d
end

-- 0.1.8 -- BOOTSTRAP (initOnce) ---------------------------------------------
-- The first session/snapshot is written here, not at file scope: recording at
-- file scope created db.diag (and, on a failing read, db.errors) BEFORE
-- adoptSaved() ran, and that merge only adopts keys that are still nil -- so
-- the diag/errors/queueLog on disk were ignored on every load (P10).
-- initOnce() is called from our own ADDON_LOADED right behind adoptSaved() and
-- is idempotent, so the heartbeat, PLAYER_LOGIN and PLAYER_ENTERING_WORLD
-- paths can never run the bootstrap twice.
local bootstrapped = false

local function initOnce()
	if bootstrapped or not adopted then return end
	-- 0.1.17: recording off at load keeps the adopted snapshot as-is -- no
	-- rotation, no new session, no sample. The bootstrap still counts as
	-- done so the (gated) poll, queue and RPC paths stay alive; turning the
	-- setting back on resumes in place and the next load rotates as before.
	if not recordEnabled() then
		bootstrapped = true
		return
	end
	-- Rotate once after adoption, then build the live snapshot from scratch.
	local previous = db.diag
	db.previousDiag = type(previous) == 'table' and next(previous) and previous or nil
	db.diag = {}
	ensureSession()
	record(true)
	bootstrapped = true
end

--------------------------------------------------------------------------------
-- Commands (chat only)                                                       --
--------------------------------------------------------------------------------

local function say(...)
	if print then print(...) end
end

local function oneline(v)
	if v == nil or v == false then return 'none' end
	local s = tostring(v):gsub('\n', '|n')
	return s
end

-- Every handler returns an array of single-line strings. Nothing wraps print:
-- chat output and RPC result collection both consume these lines directly.
local function emit(lines)
	for i = 1, #lines do say(lines[i]) end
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

-- 상태 출력은 재조회하지 않고 같은 하트비트 레코드를 사용한다.
local function smartIconLines(lines, d, prefix)
	local icon = type(d.smart) == 'table' and d.smart.icon
	local base = prefix .. ' smartIcon(recordedAt=' .. oneline(d.smartAt) .. '): '
	if type(icon) ~= 'table' then
		lines[#lines + 1] = base .. 'unavailable'
		return lines
	end
	local row = {}
	for _, key in ipairs(ICON_FIELDS) do
		local v = icon[key]
		row[#row + 1] = key .. '=' .. (v == nil and 'unknown' or oneline(tostring(v)))
		if #row == 6 then
			lines[#lines + 1] = base .. table.concat(row, ' ')
			row = {}
		end
	end
	if #row > 0 then lines[#lines + 1] = base .. table.concat(row, ' ') end
	return lines
end

local USAGE = 'CPBugFix: /cpbugfix state | key | macro | cpeq | click | rpc | status | dump | clear | record | fixb (manual only)'

local function statusLines()
	local d = db.diag
	if type(d) ~= 'table' or d.at == nil then
		return {
			('CPBugFix: version=%s no snapshot yet (recording starts at login)'):format(M.Version),
			('CPBugFix: eventsSkipped=%d'):format(eventsSkipped),
		}
	end
	local h = type(d.hover) == 'table' and d.hover or {}
	local b = type(d.bindings) == 'table' and d.bindings or {}
	local u = type(d.units) == 'table' and d.units or {}
	return smartIconLines({
		('CPBugFix: version=%s at=%s errors=%d'):format(
			M.Version, tostring(d.at), #(db.errors or {})),
		('CPBugFix: session=%s beats=%s savedAt=%s'):format(
			oneline(d.session), tostring(d.beats or 0), tostring(d.savedAt)),
		('CPBugFix: PAD4=%s PAD2=%s ALT-PAD4=%s'):format(
			oneline(b.PAD4), oneline(b.PAD2), oneline(b['ALT-PAD4'])),
		('CPBugFix: target=%s hostile=%s softenemy=%s softfriend=%s softinteract=%s mouseover=%s'):format(
			tostring(u.target), tostring(u.targetHostile), tostring(u.softenemy),
			tostring(u.softfriend), tostring(u.softinteract), tostring(u.mouseover)),
		'CPBugFix: hover=' .. oneline(h.frame) .. ' tooltip=' .. oneline(h.tooltip),
		('CPBugFix: eventsSkipped=%d'):format(eventsSkipped),
	}, d, 'CPBugFix:')
end

local function evidenceLine(e)
	if type(e) ~= 'table' then return 'action evidence unavailable' end
	local function counts(r)
		if type(r) ~= 'table' then return '?' end
		return ('%s/%d/%d%s nativeTainted=%d %s'):format(e.handler and tostring(r.matches) or '?', r.relevant,
			r.scanned, (r.capped or r.incomplete) and '+' or '', r.nativeTainted or 0, table.concat(r.samples, ','))
	end
	return ('evidence only: presentation=%s reticle=%s LAB=%s minor=%s provider=%s OnEvent/relevant/scanned buttons=%s actions=%s'):format(
		tostring(e.presentation), tostring(e.reticle), tostring(e.lab), tostring(e.labMinor),
		tostring(e.labProvider), counts(e.buttons), counts(e.actions))
end

local function dumpLines()
	local d = db.diag
	if type(d) ~= 'table' or d.at == nil then
		return { 'CPBugFix dump: no snapshot yet' }
	end
	local h = type(d.hover) == 'table' and d.hover or {}
	local smart = type(d.smart) == 'table' and d.smart or {}
	local fish = type(smart.fishLog) == 'table' and smart.fishLog or {}
	local addons = type(d.loadedAddons) == 'table' and d.loadedAddons or {}
	local b = type(d.bindings) == 'table' and d.bindings or {}
	local u = type(d.units) == 'table' and d.units or {}
	local errs = db.errors or {}
	local lastErr = errs[#errs]
	return smartIconLines({
		('CPBugFix dump: at=%s errors=%d v=%s beats=%s session=%s'):format(
			tostring(d.at), #errs, tostring(d.version), tostring(d.beats or 0),
			oneline(d.session)),
		('CPBugFix dump: addons ConsolePort=%s SXB=%s standaloneSoftTip=%s CMC=%s EQB=%s Extra SoftTip=%s FishLog=%s lastEvent=%s'):format(
			oneline(addons.ConsolePort and addons.ConsolePort.version),
			oneline(addons.ConsolePort_SmartExtraButton and addons.ConsolePort_SmartExtraButton.version),
			oneline(addons.ConsolePort_SoftTip and addons.ConsolePort_SoftTip.version),
			oneline(addons.ConsolePort_CombatModeCrosshair and addons.ConsolePort_CombatModeCrosshair.version),
			oneline(addons.ExtraQuestButton and addons.ExtraQuestButton.version),
			oneline(smart.softTipVersion), oneline(fish.count), oneline(fish.event)),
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
		'CPBugFix dump: ' .. evidenceLine(d.actionEvidence),
		'CPBugFix dump: lastError=' .. (lastErr and oneline(lastErr.msg) or 'none'),
	}, d, 'CPBugFix dump:')
end

local function clearLines()
	db.diag = {}
	db.errors = {}
	return { 'CPBugFix: diag and errors cleared' }
end

-- One-line read-only state summary.
local function stateLines()
	local d = db.diag
	if type(d) ~= 'table' or d.at == nil then
		return { 'CPBugFix state: no snapshot yet' }
	end
	local b = type(d.bindings) == 'table' and d.bindings or {}
	local smart = type(d.smart) == 'table' and d.smart or {}
	local btn = type(smart.button) == 'table' and smart.button or {}
	local cdb = type(smart.db) == 'table' and smart.db or {}
	local macro = text(btn.macrotext) or 'none'
	if #macro > STATE_MACRO_MAX then macro = macro:sub(1, STATE_MACRO_MAX) .. '...' end
	local spell = oneline(cdb.spellName)
	if spell == 'none' then spell = oneline(cdb.spellId) end
	return {
		('CPBugFix state: v=%s beats=%s PAD4=%s ALT-PAD4=%s macro=%s bindMode=%s spell=%s item=%s'):format(
			tostring(d.version or M.Version), tostring(d.beats or 0),
			oneline(b.PAD4), oneline(b['ALT-PAD4']), macro,
			oneline(cdb.bindMode), spell, oneline(cdb.item)),
	}
end

local function keyLines(arg)
	local key = (arg ~= '' and arg) or 'PAD4'
	local ok, action = safeCall(rawget(_G, 'GetBindingAction'), key)
	local v = false
	if ok and readable(action) then
		if type(action) == 'string' then v = action
		elseif type(action) == 'number' then v = tostring(action) end
	end
	return { ('CPBugFix: key %s = %s'):format(key, oneline(v)) }
end

local function macroLines(arg)
	local name = (arg ~= '' and arg) or 'CPEQ_Y'
	local idx = false
	local okIdx, v = safeCall(rawget(_G, 'GetMacroIndexByName'), name)
	if okIdx and readable(v) and (type(v) == 'number' or type(v) == 'string') then
		idx = v
	end
	local body = false
	if idx ~= false then
		local okBody, b = safeCall(rawget(_G, 'GetMacroBody'), idx)
		if okBody and readable(b) and type(b) == 'string' then body = b end
	end
	body = shorten(body, SMART_MACRO_MAX)
	return { ('CPBugFix: macro %s index=%s body=%s'):format(
		name, oneline(idx), oneline(body)) }
end

local function cpeqLines()
	local d = db.diag
	local s = type(d) == 'table' and d.smart or false
	if type(s) ~= 'table' then return { 'CPBugFix cpeq: no snapshot yet' } end
	local c = type(s.cpeq) == 'table' and s.cpeq or {}
	local b = type(s.button) == 'table' and s.button or {}
	local cdb = type(s.db) == 'table' and s.db or {}
	local bind = type(s.binding) == 'table' and s.binding or {}
	local macro = text(b.macrotext) or 'none'
	if #macro > STATE_MACRO_MAX then macro = macro:sub(1, STATE_MACRO_MAX) .. '...' end
	local spell = oneline(cdb.spellName)
	if spell == 'none' then spell = oneline(cdb.spellId) end
	return {
		('CPBugFix cpeq: version=%s cast=%s key=%s step=%s'):format(
			oneline(c.version), oneline(c.castmode), oneline(c.bindingKey), oneline(c.step)),
		('CPBugFix cpeq: button=%s shown=%s enabled=%s name=%s'):format(
			oneline(b.type), oneline(b.shown), oneline(b.enabled), oneline(b.name)),
		'CPBugFix cpeq: macro=' .. macro,
		('CPBugFix cpeq: mode=%s bindMode=%s bind=%s spell=%s item=%s'):format(
			oneline(cdb.mode), oneline(cdb.bindMode), oneline(cdb.bind), spell, oneline(cdb.item)),
		('CPBugFix cpeq: PAD4=%s ALT-PAD4=%s set=%s combat=%s'):format(
			oneline(bind.pad4), oneline(bind.altPad4), oneline(bind.set), oneline(s.inCombat)),
	}
end

-- A frame is clickable here only when it reports a button object type. Nothing
-- is changed except one LeftButton click on that existing button.
local function isButton(obj)
	if not accessibleObject(obj) then return false end
	local okf, fn = pcall(function() return obj.GetObjectType end)
	if not okf or not readable(fn) or type(fn) ~= 'function' then return false end
	local ok, t = pcall(fn, obj)
	if not ok or not readable(t) or type(t) ~= 'string' then return false end
	local okc, click = pcall(function() return obj.Click end)
	if not okc or not readable(click) or type(click) ~= 'function' then return false end
	return t == 'Button' or t == 'CheckButton'
end

local function clickCombatState()
	local ok, inCombat = safeCall(rawget(_G, 'InCombatLockdown'))
	if not ok or type(inCombat) ~= 'boolean' or not readable(inCombat) then return nil end
	return inCombat
end

local function clickLines(arg)
	local name = arg or ''
	if name == '' then
		return { 'CPBugFix: click <buttonName> required' }, false, 'missing button name'
	end
	local inCombat = clickCombatState()
	if inCombat ~= false then
		local reason = inCombat and 'in combat' or 'combat state unavailable'
		return { 'CPBugFix: click ' .. name .. ' rejected (' .. reason .. ')' }, false, reason
	end
	local obj = rawget(_G, name)
	if not isButton(obj) then
		return { 'CPBugFix: click ' .. name .. ' rejected (not a button)' }, false, 'not a button'
	end
	local okc, err = pcall(function() obj:Click('LeftButton') end)
	if not okc then
		return { 'CPBugFix: click ' .. name .. ' failed: ' .. errorText(err) }, false, 'click failed'
	end
	return { 'CPBugFix: called ' .. name .. ':Click(LeftButton) (action not verified)' }, true, nil
end

-- Normalise one {id,cmd} request or an array of them.
local function rpcRequests()
	local r = db.rpc
	if type(r) ~= 'table' then return nil end
	if r[1] ~= nil then
		local out = {}
		for i = 1, #r do
			if type(r[i]) == 'table' then out[#out + 1] = r[i] end
		end
		return out
	end
	if type(r.cmd) == 'string' or r.id ~= nil then return { r } end
	return nil
end

local function rpcId(req)
	if type(req) ~= 'table' then return '' end
	local id = req.id
	if type(id) == 'string' or type(id) == 'number' then return tostring(id) end
	return ''
end

-- Read-only view of the request/response state.
local function rpcLines()
	local reqs = rpcRequests() or {}
	local out = {
		('CPBugFix rpc: done=%s pending=%d'):format(
			tostring(db.rpcDone == true), #reqs),
	}
	if type(db.rpc) == 'table' and #reqs > 0 then
		local ids = {}
		for i = 1, math.min(#reqs, 5) do ids[#ids + 1] = rpcId(reqs[i]) end
		out[#out + 1] = 'CPBugFix rpc: request ids=' .. table.concat(ids, ',')
	end
	local one = db.rpcResult
	if type(one) == 'table' then
		out[#out + 1] = ('CPBugFix rpc: result id=%s ok=%s at=%s lines=%d'):format(
			rpcId(one), tostring(one.ok == true), tostring(one.at), #(one.lines or {}))
	end
	local many = db.rpcResults
	if type(many) == 'table' then
		for i = 1, #many do
			local r = many[i]
			if type(r) == 'table' then
				out[#out + 1] = ('CPBugFix rpc: result[%d] id=%s ok=%s at=%s lines=%d'):format(
					i, rpcId(r), tostring(r.ok == true), tostring(r.at), #(r.lines or {}))
			end
		end
	end
	if #out == 1 then
		out[#out + 1] = 'CPBugFix rpc: no requests and no results'
	end
	return out
end

-- 0.1.17: '/cpbugfix record on|off' toggles the BugFixRecord setting through
-- the same apply + registry write path as the ConsolePort panel callback.
-- A bare 'record' only reports the current state. This is a setting write,
-- so it stays off the read-only RPC whitelist (and the offline queue list).
local function recordLines(arg)
	local a = (tostring(arg or ''):match('^%s*(%S*)') or ''):lower()
	if a == '' then
		return { ('CPBugFix: record=%s'):format(tostring(settings.record)) }, true, nil
	end
	if a ~= 'on' and a ~= 'off' then
		return { 'CPBugFix: record on|off required' }, false,
			'invalid record argument: ' .. a
	end
	local v = a == 'on'
	if applyRecordSetting then
		applyRecordSetting(v, 'slash')
	else
		settings.record = v
	end
	if writeRecordSetting then writeRecordSetting(v) end
	return { ('CPBugFix: record=%s source=slash'):format(tostring(v)) }, true, nil
end

local function dispatch(msg)
	local s = tostring(msg or '')
	local cmd = s:match('^%s*(%S*)') or ''
	local arg = s:match('^%s*%S+%s*(.-)%s*$') or ''
	cmd = cmd:lower()
	if cmd == '' or cmd == 'status' then
		return { ok = true, lines = statusLines() }
	elseif cmd == 'dump' then
		return { ok = true, lines = dumpLines() }
	elseif cmd == 'clear' then
		return { ok = true, lines = clearLines() }
	elseif cmd == 'state' then
		return { ok = true, lines = stateLines() }
	elseif cmd == 'key' then
		return { ok = true, lines = keyLines(arg) }
	elseif cmd == 'macro' then
		return { ok = true, lines = macroLines(arg) }
	elseif cmd == 'cpeq' then
		return { ok = true, lines = cpeqLines() }
	elseif cmd == 'rpc' then
		return { ok = true, lines = rpcLines() }
	elseif cmd == 'record' then
		local lines, ok, reason = recordLines(arg)
		return { ok = ok, lines = lines, reason = reason }
	elseif cmd == 'click' then
		local lines, ok, reason = clickLines(arg)
		return { ok = ok, lines = lines, reason = reason }
	end
	local reason = 'unknown command: ' .. cmd
	return { ok = false, reason = reason, lines = { 'CPBugFix: ' .. reason, USAGE } }
end

-- Accept a full '/cpbugfix ...' string from an offline queue or an RPC request.
local function parseRequest(raw)
	if type(raw) ~= 'string' then return nil, 'not a string' end
	local head = raw:match('^%s*(%S+)')
	if not head or head:lower() ~= '/cpbugfix' then
		return nil, 'not a /cpbugfix command'
	end
	local rest = raw:match('^%s*%S+%s*(.-)%s*$') or ''
	return rest, nil
end

local function slash(msg)
	local text = tostring(msg or '')
	-- Manual slash only; queue and RPC go through dispatch instead.
	if text:lower():match('^%s*screenshot%s*$') then
		if type(Screenshot) == 'function' then
			Screenshot()
		else
			say('CPBugFix: Screenshot() is unavailable')
		end
		return
	end
	local r = dispatch(text)
	emit(r.lines)
end

-- Offline queue: only '/cpbugfix ...' strings are run, at most MAX_QUEUE. The
-- queue is emptied after the pass; results are printed one line at a time and
-- appended to queueLog (cap MAX_QUEUE_LOG).
local QUEUE_CMDS = {
	state = true, key = true, macro = true, cpeq = true, click = true,
	status = true, dump = true, clear = true,
}

local function queueRun()
	local q = db.queue
	if type(q) ~= 'table' then return end
	local n = math.min(#q, MAX_QUEUE)
	for i = 1, n do
		local raw = q[i]
		local rest, err = parseRequest(raw)
		local cmd = rest and (rest:match('^%s*(%S*)') or ''):lower()
		local lines, okRun, reason
		if cmd and QUEUE_CMDS[cmd] then
			local r = dispatch(rest)
			okRun, reason, lines = r.ok, r.reason, r.lines
		else
			okRun = false
			reason = cmd and ('command not allowed: ' .. cmd) or err or 'not a /cpbugfix command'
			lines = { 'CPBugFix queue: rejected ' .. tostring(raw) .. ' (' .. reason .. ')' }
		end
		emit(lines)
		local log = db.queueLog
		log[#log + 1] = { at = now(), cmd = tostring(raw), ok = okRun, reason = reason }
		while #log > MAX_QUEUE_LOG do table.remove(log, 1) end
	end
	db.queue = {}
end

-- RPC whitelist: only read-only /cpbugfix commands, plus click when out of
-- combat. Everything else (SetBinding, CVar, other slash commands) is refused.
local RPC_CMDS = {
	state = true, key = true, macro = true, cpeq = true,
	status = true, dump = true,
}

local function rpcAllowed(rest)
	local cmd = (tostring(rest):match('^%s*(%S*)') or ''):lower()
	if RPC_CMDS[cmd] then return true, nil end
	if cmd == 'click' then
		local inCombat = clickCombatState()
		if inCombat == nil then return false, 'combat state unavailable' end
		if inCombat then
			return false, 'click not allowed while in combat'
		end
		return true, nil
	end
	return false, 'command not allowed: ' .. (cmd == '' and '(empty)' or cmd)
end

-- Build at most MAX_RPC_LINES output lines from a handler's lines plus an
-- optional reason. Shared by the RPC runner and the offline test harness.
local function collectLines(src, reason)
	local lines = {}
	local n = math.min(src and #src or 0, MAX_RPC_LINES)
	for j = 1, n do lines[j] = tostring(src[j]) end
	if reason and n < MAX_RPC_LINES then lines[n + 1] = 'CPBugFix rpc: ' .. tostring(reason) end
	return lines
end

-- rpc is intentionally NOT cleared: the caller reads rpcResult/rpcResults back
-- from the SavedVariables file after the next login.
local function rpcRun()
	local reqs = rpcRequests()
	if not reqs or #reqs == 0 then return end
	local results = {}
	for i = 1, #reqs do
		local req = reqs[i]
		local rest, parseErr = parseRequest(type(req) == 'table' and req.cmd or nil)
		local r
		if not rest then
			r = { ok = false, reason = parseErr or 'invalid request' }
		else
			local allowed, why = rpcAllowed(rest)
			if not allowed then
				r = { ok = false, reason = why }
			else
				r = dispatch(rest)
			end
		end
		local lines = collectLines(r.lines, r.reason)
		emit(lines)
		results[i] = {
			id = rpcId(req), ok = r.ok == true, at = now(),
			lines = lines, reason = r.reason,
		}
	end
	if #results == 1 then
		db.rpcResult = results[1]
		db.rpcResults = nil
	else
		db.rpcResults = results
		db.rpcResult = nil
	end
	db.rpcDone = true
end

M.status = function() emit(statusLines()) end
M.dump = function() emit(dumpLines()) end
M.clear = function() emit(clearLines()) end
M.slash = slash
M.Dispatch = dispatch
M.ParseRequest = parseRequest
M.QueueRun = queueRun
M.RpcRun = rpcRun
M.RpcLines = rpcLines
M.CollectLines = collectLines

--------------------------------------------------------------------------------
-- ConsolePort native settings (0.1.17) ----------------------------------------
-- One Bool datapoint, 'BugFixRecord' (default true), in panel group 'BugFix'.
-- Idioms follow the ConsolePort_FishAssist pilot and the installed CP
-- sources: CPAPI.LinkEnv (ConsolePort/Utils/Utils.lua) resolves Define/Data
-- and the db callable accessor db('Settings/BugFixRecord') backed by the
-- ConsolePortSettings SavedVariables (ConsolePort/Model/Data/Data.lua);
-- ConsolePort:AddVariables + Data.Bool (ConsolePort/API.lua,
-- ConsolePort_Cursor/Database.lua); db:RegisterSafeCallback handlers
-- receiving (owner, value). Guarded: without ConsolePort/AddVariables the
-- addon keeps its own default (record=true -- the pre-0.1.17 behaviour).
-- CP is a RequiredDeps (toc) but the guard stays. There is no legacy own-SV
-- setting to seed: this setting did not exist before 0.1.17 and its default
-- is the old behaviour. No Button datapoint for `clear`: clearing stays a
-- slash-only action.
--------------------------------------------------------------------------------

local cpDB, cpData, cpDefine
local cpReady, cpRegistered, cpCallbacksRegistered = false, false, false

-- Resolve the CP db object + datapoint constructors (LinkEnv idiom first,
-- GetData fallback for CP builds without CPAPI.LinkEnv) -- pilot cpInit().
local function cpInit()
	if cpReady then return true end
	local cp = rawget(_G, 'ConsolePort')
	if type(cp) ~= 'table' or type(cp.AddVariables) ~= 'function' then
		return false
	end
	local cpdb, Data, Define
	local cpapi = rawget(_G, 'CPAPI')
	if type(cpapi) == 'table' and type(cpapi.LinkEnv) == 'function' then
		local name = ADDON_NAME_ARG
		if type(name) ~= 'string' or name == '' then name = 'ConsolePort_BugFix' end
		local env = ADDON_ENV_ARG
		if type(env) ~= 'table' then env = {} end
		local ok, def, dat, _env, d = pcall(cpapi.LinkEnv, name, env)
		if ok and type(dat) == 'table' then
			Define, Data, cpdb = def, dat, d
		end
	end
	if type(cpdb) ~= 'table' and type(cp.GetData) == 'function' then
		local ok, d = pcall(function() return cp:GetData() end)
		if ok then cpdb = d end
	end
	if type(cpdb) ~= 'table' then return false end
	if type(Data) ~= 'table' and type(cpdb.Data) == 'table' then Data = cpdb.Data end
	if type(Data) ~= 'table' then return false end
	cpDB, cpData, cpDefine = cpdb, Data, Define
	cpReady = true
	return true
end

-- Local Define fallback mirroring CPAPI.Define semantics (head/main/sort
-- stamping) for CP builds where LinkEnv is unavailable -- pilot idiom.
local cpHead, cpMain, cpSort = '', '', 0
local function cpLocalDefine(v1, v2, startIndex)
	if type(v1) == 'string' then
		cpHead, cpMain, cpSort = v1, v2, startIndex or 0
		return nil
	end
	cpSort = cpSort + 1
	v1.sort = cpSort
	v1.head = cpHead
	v1.main = cpMain
	return v1
end

local function registerCPVariables()
	if cpRegistered or not cpReady then return false end
	local cp = rawget(_G, 'ConsolePort')
	local Data = cpData
	if not cp or not Data then return false end
	local define = cpDefine or cpLocalDefine
	local mainLabel = rawget(_G, 'INTERFACE_LABEL')
	if type(mainLabel) ~= 'string' then mainLabel = 'Interface' end
	define('버그픽스', mainLabel, 2) -- 0.13.2: Korean head (panel keeps Smart + BugFix only)
	local vars = {
		BugFixRecord = define({ Data.Bool(true);
			name = '진단 기록';
			desc = '진단 스냅샷 기록(heartbeat·호버 샘플·강제 기록) 켜기/끄기. 끄면 샘플러가 멈추고 마지막 스냅샷은 그대로 유지되며 /cpbugfix status로 계속 읽을 수 있습니다.';
		});
	}
	local ok, r = pcall(cp.AddVariables, cp, vars)
	if ok then
		cpRegistered = true
		return true
	end
	recordError('cp-register: ' .. errorText(r))
	return false
end

-- Single apply path for a setting change (slash, CP callback): updates the
-- cache the sampler gates on and debug-logs the toggle. Equal values are a
-- no-op, which also dedupes the callback echo of a slash write-through.
-- The slash source stays silent here because the slash handler's own
-- returned line is the log entry for that path.
-- 오류창 대체 모드. 진단 스냅샷과 별도로 최근 20종만 보관한다.
local quiet = {active=false}
local function cleanText(s, limit)
 if not readable(s) or type(s) ~= 'string' then return '' end
 return (s:sub(1,limit):gsub('[%c|]', ' '))
end
local function incident(kind, msg, stack)
 if not adopted or not recordEnabled() then return end
 msg = cleanText(msg, 640)
 if msg == '' then return end
 local q = db.incidents
 if type(q) ~= 'table' then q = {}; db.incidents = q end
 local stamp = now() or 0
 local session = db.diag and db.diag.session or 'login'
 for i,r in ipairs(q) do
  if r.msg == msg and r.kind == kind and r.session == session then
   r.count, r.last = r.count+1, stamp
   if i > 1 then table.remove(q,i); table.insert(q,1,r) end
   return
  end
 end
 if type(stack)=='nil' and type(debugstack)=='function' then
  local ok,s = pcall(debugstack, 3, 14, 3)
  if ok then stack = s end
 end
 table.insert(q,1,{kind=kind,msg=msg,stack=cleanText(stack,1800),session=session,
  first=stamp,last=stamp,count=1})
 while #q>20 do table.remove(q) end
end
local function popupHandler(msg)
 if quiet.busy then return end
 quiet.busy=true
 local ok=pcall(incident,'Lua',msg)
 quiet.busy=false
 if not ok and quiet.old then pcall(quiet.old,msg) end
end
function quiet.sync()
 if not quiet.ready or C_ScriptErrors or not geterrorhandler or not seterrorhandler then return end
 local current=geterrorhandler()
 if db.quiet~=false and recordEnabled() then
  if not quiet.active and current~=popupHandler and type(current)=='function' then
   quiet.old=current
   seterrorhandler(popupHandler)
  end
 elseif current==popupHandler and quiet.old then
  seterrorhandler(quiet.old)
 end
 quiet.active=geterrorhandler()==popupHandler
 local ui=ScriptErrorsFrame
 if ui and ui.IsEventRegistered then
  if quiet.active and ui:IsEventRegistered('LUA_WARNING') then
   ui:UnregisterEvent('LUA_WARNING'); quiet.warning=true
  elseif not quiet.active and quiet.warning then
   ui:RegisterEvent('LUA_WARNING'); quiet.warning=nil
  end
 end
end
function quiet.command(text)
 local arg = text:match('^%s*quiet%s*(%a*)%s*$')
 if arg then
  if arg=='on' or arg=='off' then db.quiet=arg=='on' end
  pcall(quiet.sync)
  say(quiet.active and '오류창 차단 중' or '오류창 차단 꺼짐')
  return true
 end
 local num=text:match('^%s*bugs%s*(%d*)%s*$')
 if not num then return false end
 local q=db.incidents or {}
 local n=tonumber(num)
 if n and q[n] then
  local r=q[n]; say(cleanText(r.msg,640)); say(cleanText(r.stack,1800))
 elseif n or #q==0 then say('해당 오류 기록 없음')
 else
  for i=1,math.min(#q,5) do
   local r=q[i]; say(('%d. [%s ×%d] %s'):format(i,r.kind,r.count,cleanText(r.msg,180)))
  end
 end
 return true
end

applyRecordSetting = function(value, source)
	if not readable(value) or type(value) ~= 'boolean' then return false end
	if settings.record == value then return true end
	settings.record = value
	pcall(quiet.sync)
	if source ~= 'slash' then
		say('CPBugFix: record=' .. tostring(value) .. ' source=' .. tostring(source))
	end
	return true
end

writeRecordSetting = function(value)
	if not cpReady or not cpDB then return false end
	local ok, r = pcall(cpDB, 'Settings/BugFixRecord', value)
	if not ok then
		recordError('cp-write: ' .. errorText(r))
		return false
	end
	return true
end

local function registerCPCallbacks()
	if cpCallbacksRegistered or not cpReady then return false end
	local cpdb = cpDB
	local reg = nil
	if type(cpdb.RegisterSafeCallback) == 'function' then
		reg = 'RegisterSafeCallback'
	elseif type(cpdb.RegisterCallback) == 'function' then
		reg = 'RegisterCallback'
	end
	if not reg then return false end
	local function handler(owner, value)
		local v = value
		if not readable(v) and cpDB then
			local ok, rv = pcall(cpDB, 'Settings/BugFixRecord')
			if ok then v = rv end
		end
		applyRecordSetting(v, 'cp-callback')
	end
	local ok, r = pcall(cpdb[reg], cpdb, 'Settings/BugFixRecord', handler, M)
	if not ok then
		recordError('cp-callback: ' .. errorText(r))
		return false
	end
	cpCallbacksRegistered = true
	return true
end

-- Register vars + callbacks, then sync the cache FROM the registry
-- (ConsolePort is the source of truth when present). There is no seeding
-- pass: no own-SV setting existed before 0.1.17. Runs on our own
-- ADDON_LOADED (before initOnce reads the gate) and again at PLAYER_LOGIN,
-- mirroring the pilot.
local function initCPIntegration(_reason)
	if not cpInit() then return false end
	registerCPVariables()
	registerCPCallbacks()
	local ok, val = pcall(cpDB, 'Settings/BugFixRecord')
	if ok and readable(val) and type(val) == 'boolean' then
		settings.record = val
	end
	return true
end

--------------------------------------------------------------------------------
-- Event frame (the only frame this addon creates)                             --
--------------------------------------------------------------------------------

local frame
local firstWorld = true

local function handleEvent(event, arg1, arg2, arg3)
 if event=='PLAYER_LOGIN' then quiet.ready=true end
 if event=='SCRIPT_ERROR' then return incident('Lua',arg2,arg3) end
 if event=='LUA_WARNING' then return incident(event,arg1) end
 if event=='ADDON_ACTION_BLOCKED' or event=='ADDON_ACTION_FORBIDDEN' then
  return incident(event,cleanText(arg1,100)..': '..cleanText(arg2,180))
 end
	if event == 'ADDON_LOADED' then
		if arg1 == 'ConsolePort_BugFix' then
			-- By now the client has loaded CPBugFixDB from disk: adopt those
			-- values into OUR table and point the global back at it BEFORE any
			-- record / queue / rpc work runs on top of them.
			adoptSaved()
			-- 0.1.17: sync the BugFixRecord gate before initOnce() reads it.
			initCPIntegration('addon-loaded')
			if bootstrapped then
				-- Not the first pass: the bootstrap already ran, but our own
				-- ADDON_LOADED still forces a snapshot (design: forced record).
				record(true)
			else
				initOnce()
			end
			queueRun()
			rpcRun()
		elseif bootstrapped then
			-- A watched addon may finish loading after our initial snapshot.
			-- Refresh diagnostics only; queue/RPC belong to our own load event.
			for _, name in ipairs(ADDONS) do
				if arg1 == name then
					record(true)
					break
				end
			end
		end
		return
	end
	if not bootstrapped then return end
	if event == 'PLAYER_LOGIN' or event == 'PLAYER_LOGOUT' then
		-- Update memory only; the client owns SavedVariables serialization.
		if event == 'PLAYER_LOGIN' then initCPIntegration('player-login'); pcall(quiet.sync) end
		record(true, event)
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

-- 0.1.7 -- EVENT REGISTRATION GUARD ---------------------------------------
-- Same pattern as ConsolePort_SoftTip's EventValid/RegisterEventSafe, copied
-- into this file on purpose (these addons share no module).
--
-- Registration runs at FILE SCOPE, not inside our own ADDON_LOADED: a handler
-- can only ever fire for events registered before the client fires them, and
-- ADDON_LOADED fires right after this file's scope. A throw here would abort
-- file scope before ensureSession()/record() ran. One event name this client
-- does not know must cost exactly that one event.

-- A "secret" (restricted) value cannot be compared; treat it as unknown and
-- let RegisterEvent itself decide.
local function EventValid(event)
	local ok, api = pcall(function()
		return C_EventUtils and C_EventUtils.IsEventValid
	end)
	if not ok or not api then return true end
	local ok2, valid = pcall(api, event)
	if not ok2 or not readable(valid) then return true end
	return valid ~= false
end

-- Returns false and bumps eventsSkipped instead of throwing. The pcall covers
-- the method lookup too, so even a frame without RegisterEvent cannot throw
-- from file scope.
local function RegisterEventSafe(f, event)
	if not EventValid(event) then
		eventsSkipped = eventsSkipped + 1
		return false
	end
	local ok = pcall(function() return f.RegisterEvent(f, event) end)
	if not ok then
		eventsSkipped = eventsSkipped + 1
		return false
	end
	return true
end

local function ensureFrame()
	if frame then return frame end
	if type(rawget(_G, 'CreateFrame')) ~= 'function' then return nil end
	frame = CreateFrame('Frame', 'CPBugFixEvents')
	RegisterEventSafe(frame, 'ADDON_LOADED')
	RegisterEventSafe(frame, 'PLAYER_LOGIN')
	RegisterEventSafe(frame, 'PLAYER_LOGOUT')
	RegisterEventSafe(frame, 'PLAYER_ENTERING_WORLD')
	if C_ScriptErrors or geterrorhandler then
  RegisterEventSafe(frame, C_ScriptErrors and 'SCRIPT_ERROR' or 'LUA_WARNING')
  RegisterEventSafe(frame, 'ADDON_ACTION_BLOCKED')
  RegisterEventSafe(frame, 'ADDON_ACTION_FORBIDDEN')
 end
	frame:SetScript('OnEvent', function(_, event, ...)
		local ok, err = pcall(handleEvent, event, ...)
		if not ok then
			recordError('event ' .. tostring(event) .. ': ' .. errorText(err))
		end
	end)
	local elapsed = 0
	local heartbeat = 0
	frame:SetScript('OnUpdate', function(_, dt)
		-- 0.1.8: no write reaches `db` before initOnce() has adopted the file
		-- table -- a pre-adoption poll would recreate db.diag and reopen P10.
		if not bootstrapped then return end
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
			-- 0.1.17 gate: the accumulator is consumed either way (no burst
			-- beats on re-enable), but beats/diag only move while recording.
			if recordEnabled() then
				local d = ensureSession()
				d.beats = (d.beats or 0) + steps
				local ok, err = pcall(record, false)
				if not ok then recordError('heartbeat: ' .. errorText(err)) end
			end
		end
		if elapsed < HOVER_POLL_SECONDS then return end
		elapsed = 0
		local ok, err = pcall(snapshotHover, false)
		if not ok then recordError('hover: ' .. errorText(err)) end
	end)
	return frame
end

-- Slash command. Registering a chat command writes no saved data by itself.
local function fixb()
	local combat = clickCombatState()
	if combat ~= false then
		return combat and 'not allowed in combat' or 'combat state unavailable'
	end

	local target = 'CPEQ_Clear'
	local okIndex, index = safeCall(rawget(_G, 'GetMacroIndexByName'), target)
	if not okIndex then return 'macro lookup unavailable' end
	if type(index) ~= 'number' or not readable(index) or index < 1 or index % 1 ~= 0 then
		return target .. ' not found'
	end
	local getInfo = rawget(_G, 'GetMacroInfo')
	if type(getInfo) ~= 'function' then return 'GetMacroInfo unavailable' end
	local okInfo, name, icon, body = pcall(getInfo, index)
	if not okInfo or not readable(name) or name ~= target then return target .. ' not found by exact name' end
	if type(body) ~= 'string' or not readable(body) or not body:find('%S')
		or body:find('%z') or body:gsub('\r\n', ''):find('\r', 1, true) then
		return 'invalid ' .. target .. ' body'
	end

	local present = {}
	for line in (body .. '\n'):gmatch('([^\n]*)\n') do
		present[line:match('^%s*(.-)%s*$'):lower()] = true
	end
	-- 0.1.19: also guarantee '/cleartarget' and '/dismount [mounted]' (PAD2
	-- dismount broke when the latter was absent). Missing stop/clear lines
	-- are prepended in that order; an existing '/dismount [mounted]' anywhere
	-- is left exactly where it is, a missing one is appended as the last
	-- line. Every other line keeps its content and relative order, so a
	-- second run on the result is byte-identical (and edits nothing).
	local prefix = {}
	for _, line in ipairs({ '/stopspelltarget', '/stopcasting', '/cleartarget' }) do
		if not present[line] then prefix[#prefix + 1] = line end
	end
	local newline = body:match('\r?\n') or '\n'
	local updated = #prefix > 0 and (table.concat(prefix, newline) .. newline .. body) or body
	if not present['/dismount [mounted]'] then
		updated = updated:sub(-1) == '\n' and (updated .. '/dismount [mounted]')
			or (updated .. newline .. '/dismount [mounted]')
	end
	if #updated > 255 then return target .. ' would exceed 255 bytes' end
	if updated == body then return target .. ' already has stop, clear, and dismount lines' end

	-- Same body-only signature as Blizzard_MacroUI. No create/binding fallback.
	local okEdit = safeCall(rawget(_G, 'EditMacro'), index, nil, nil, updated)
	if not okEdit then return 'EditMacro unavailable or blocked; check ' .. target end
	local okAfter, afterName, afterIcon, afterBody = pcall(getInfo, index)
	if not okAfter or not readable(afterName) or not readable(afterIcon) or not readable(icon)
		or not readable(afterBody) or afterName ~= name or afterIcon ~= icon or afterBody ~= updated then
		return 'EditMacro readback mismatch; inspect ' .. target .. ' before retrying'
	end
	return target .. ' updated and verified'
end

if type(rawget(_G, 'SlashCmdList')) == 'table' then
	_G.SLASH_CPBUGFIX1 = '/cpbugfix'
	_G.SlashCmdList['CPBUGFIX'] = function(msg)
		local text = tostring(msg or ''):lower()
		if quiet.command(text) then return end
		if text:match('^%s*fixb%s*$') then
			say('CPBugFix fixb: ' .. fixb())
		else
			slash(msg)
		end
	end
end

-- KEPT AT FILE SCOPE, deliberately NOT inside the ADDON_LOADED handler: the
-- handler cannot run before this file has registered ADDON_LOADED, and
-- session/record work below must exist from load. Every registration goes
-- through RegisterEventSafe() (0.1.7) because a throw here would abort file
-- scope before ensureSession()/record() ran.
ensureFrame()
-- 0.1.8 (P10): ensureSession() / record(true) used to run here. They are now
-- initOnce(), called from our own ADDON_LOADED after adoptSaved(), because a
-- file-scope record created db.diag first and made the nil-key merge skip the
-- stored diag/errors/queueLog on every load. Registration itself stays at file
-- scope: a handler cannot run before its event is registered, and a throw here
-- would abort file scope before the bootstrap ran.

M.Snapshot = function() return snapshot() end
M.SnapshotHover = function(force) snapshotHover(force) end
M.SnapshotSmart = function() snapshotSmart() end
M.Record = function(force) return record(force) end
M.GetDB = function() return db end
M.GetDiag = function() return db.diag end
