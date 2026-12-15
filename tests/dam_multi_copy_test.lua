-- Two installed copies of the mod loaded at once under the same id (for
-- example a Paradox or Steam subscription next to a local copy), as the game
-- does it (CommonLua/Modding/Mod.lua, CommonLua/Core/cthreads.lua):
-- * each copy runs in its own mod environment holding its own CurrentModDef;
--   reading a missing global asserts, and new globals go to the shared table;
-- * ModsLoadCode runs the copies in ModsLoaded order;
-- * OnMsg handlers accumulate, and Msg calls every one of them, reporting the
--   errors of each (procall);
-- * deleting one copy sends ModUnloadLua with the shared id, then reloads Lua,
--   which clears the handlers and runs the remaining copy again.
--
-- Optional second argument: the Code folder of version 20 or earlier, to check
-- a fixed copy loaded together with an older one.
local source_root = arg[1] or "Mod/Code"
local old_source_root = arg[2]
local MOD_ID = "DisableAllMods"
local FILES = {
	"dam_config.lua", "dam_text.lua", "dam_debug.lua", "dam_state.lua", "dam_mod_control.lua",
	"dam_ui.lua", "dam_options.lua", "dam_disable_guard.lua", "dam_lifecycle.lua", "DisableAllMods.lua",
}

-- Engine services -------------------------------------------------------------

local mod_log_calls = 0
function ModLog() mod_log_calls = mod_log_calls + 1 end
function box(...) return { ... } end
function RGBA(...) return { ... } end
function T(id, text)
	if type(id) == "table" then
		return { t_id = id[1], t_text = id[2] }
	end
	return { t_id = id, t_text = text }
end
function WriteModPersistentStorageTable() end
function Untranslated(text) return { untranslated = text } end
function GetLocalAndProvider(data) return data, nil end
function GetDialog() return "mod-manager-dialog" end
function GetDialogMode(window)
	while window and not window.mode do
		window = window.parent
	end
	return window and window.mode
end

XTextButton = {}
function XTextButton:new(props, parent)
	local button = props
	button.parent = parent
	button.window_state = "open"
	function button:SetText(text) self.Text = text end
	function button:SetEnabled(enabled) self.enabled = enabled end
	function button:delete()
		self.window_state = "destroying"
		for index = #self.parent, 1, -1 do
			if self.parent[index] == self then
				table.remove(self.parent, index)
			end
		end
	end
	parent[#parent + 1] = button
	return button
end

ModManagerPlayset = {}
function ModManagerPlayset:SetEntryEnabled() end
function ModManagerPlayset:FindModEntry() end
function ModManagerPlayset:FindEnabledEntry() end
function ModManagerPlayset:AsyncDisableMod() return true end
local vanilla_disable = ModManagerPlayset.AsyncDisableMod
g_ModManager = { active_playset = setmetatable({ subscribed_mods = {} }, { __index = ModManagerPlayset }) }

ModManagerMainContent = {}
function ModManagerMainContent:Open() end
local vanilla_open = ModManagerMainContent.Open

local function new_page()
	local count_row = { { Id = "idFiltersCount" }, { Id = "idModsCount" } }
	for index = 1, #count_row do
		count_row[index].parent = count_row
	end
	return { mode = "playset", { Id = "idAboveList", count_row } }, count_row
end

-- Static message handlers, as in cthreads.lua.
local handlers
local handler_errors
local function reset_handlers()
	handlers = {}
	handler_errors = {}
	OnMsg = setmetatable({}, { __newindex = function(_, message, func)
		local list = handlers[message] or {}
		list[#list + 1] = func
		handlers[message] = list
	end })
end
local function Msg(message, ...)
	for _, func in ipairs(handlers[message] or {}) do
		local ok, err = pcall(func, ...)
		if not ok then
			handler_errors[#handler_errors + 1] = tostring(err)
		end
	end
end

-- Mod environments, as CreateLuaModEnv and ModEnvMeta build them.
local function new_copy(source, code_root)
	local mod_def = { id = MOD_ID, source = source, code_root = code_root or source_root }
	mod_def.env = setmetatable({
		CurrentModDef = mod_def,
		CurrentModStorageTable = {},
	}, {
		__index = function(_, key)
			local value = rawget(_G, key)
			if value ~= nil then
				return value
			end
			error("Attempt to use an undefined global '" .. tostring(key) .. "'", 2)
		end,
		__newindex = function(_, key, value)
			rawset(_G, key, value)
		end,
	})
	return mod_def
end

local function load_code(mod_def)
	for _, name in ipairs(FILES) do
		assert(loadfile(mod_def.code_root .. "/" .. name, "t", mod_def.env))()
	end
end

-- ReloadLua: handlers are rebuilt from the code of every loaded mod.
local function reload_lua(loaded)
	reset_handlers()
	ModsLoaded = loaded
	for _, mod_def in ipairs(ModsLoaded) do
		if mod_def.id == MOD_ID then
			load_code(mod_def)
		end
	end
	Msg("ModsReloaded")
end

local MOD_GLOBALS = { "DAM_Main", "DAM_Lifecycle", "DAM_DisableGuard", "DAM_UI",
	"DAM_ModControl", "DAM_State", "DAM_Debug", "DAM_Text", "DAM_Config" }

local function assert_torn_down(context)
	assert(#handler_errors == 0, context .. ": unload raised " .. tostring(handler_errors[1]))
	assert(ModManagerMainContent.Open == vanilla_open, context .. ": unload left a page wrapper")
	assert(ModManagerPlayset.AsyncDisableMod == vanilla_disable, context .. ": unload left a disable wrapper")
	for _, name in ipairs(MOD_GLOBALS) do
		assert(rawget(_G, name) == nil, context .. ": unload left " .. name .. " behind")
	end
end

local function assert_applied_once(context)
	assert(#handler_errors == 0, context .. ": load raised " .. tostring(handler_errors[1]))
	assert(ModManagerMainContent.Open ~= vanilla_open, context .. ": page Open is not wrapped")
	assert(ModManagerPlayset.AsyncDisableMod ~= vanilla_disable, context .. ": disable is not wrapped")
	local page, count_row = new_page()
	ModManagerMainContent.Open(page)
	assert(#count_row == 4, context .. ": the page has " .. (#count_row - 2) .. " mod buttons, not 2")
end

-- Each case loads both copies, then removes one of them.
local function run_case(removed_index, context)
	local paradox_copy = new_copy("paradox")
	local local_copy = new_copy("appdata")
	local other_mod = { id = "CopyAndPaste" }
	local both = { local_copy, other_mod, paradox_copy }

	reload_lua(both)
	assert_applied_once(context .. ", both copies loaded")
	-- Reloading with both copies still loaded keeps one set of wrappers.
	Msg("ModsReloaded")
	assert_applied_once(context .. ", ModsReloaded again")

	-- The game sends ModUnloadLua once, with the shared id, for the removed copy.
	Msg("ModUnloadLua", MOD_ID)
	assert_torn_down(context)

	local remaining = removed_index == 1 and paradox_copy or local_copy
	reload_lua({ other_mod, remaining })
	assert_applied_once(context .. ", remaining copy reloaded")

	Msg("ModUnloadLua", MOD_ID)
	assert_torn_down(context .. ", remaining copy unloaded")
end

run_case(3, "Paradox copy deleted")
run_case(1, "local copy deleted")

-- An older copy loaded first wraps the page itself and, from its own handler,
-- tears the shared globals down before the fixed copy's handler runs. The
-- game reloads Lua right after, which rebuilds the wrapped classes, so only
-- the absence of errors and the cleared globals are checked here.
if old_source_root then
	local old_copy = new_copy("paradox", old_source_root)
	local fixed_copy = new_copy("appdata")
	reload_lua({ old_copy, fixed_copy })
	assert(#handler_errors == 0, "old copy first: load raised " .. tostring(handler_errors[1]))
	Msg("ModUnloadLua", MOD_ID)
	assert(#handler_errors == 0, "old copy first: unload raised " .. tostring(handler_errors[1]))
	for _, name in ipairs(MOD_GLOBALS) do
		assert(rawget(_G, name) == nil, "old copy first: unload left " .. name .. " behind")
	end
	print("dam_multi_copy_test: older copy loaded first: PASS")
end

assert(mod_log_calls == 0, "publication defaults emitted debug output")

print("dam_multi_copy_test: PASS")
