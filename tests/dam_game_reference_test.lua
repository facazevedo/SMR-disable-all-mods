-- Read-only compatibility regression against an explicitly supplied ModTools
-- source of Surviving Mars Relaunched 1.2 (playset mod manager). The game's
-- own ModManagerPlayset methods run the playset; engine services around them
-- are stubbed. It does not replace in-game verification.
local game_source = assert(arg[1], "supply the installed game's ModTools/Src path")
local payload = arg[2] or "Mod/Code"

local function read_reference(path)
	local file = assert(io.open(game_source .. "/" .. path, "rb"))
	local source = file:read("*a"):gsub("\r\n", "\n")
	file:close()
	return source
end

local manager_source = read_reference("CommonLua/Libs/ModManager/ModManager.lua")
local mod_source = read_reference("CommonLua/Modding/Mod.lua")
local page_source = read_reference("CommonLua/Libs/ModManager/Classes/XDef/ModManagerMainContent.generated.lua")
local enable_source = read_reference("CommonLua/Libs/ModManager/Classes/XDef/ModManagerButtonEnable.generated.lua")
local subscribe_source = read_reference("CommonLua/Libs/ModManager/Classes/XDef/ModManagerButtonSubscribeBase.generated.lua")
local prompt_source = read_reference("CommonLua/Libs/ModManager/Classes/XDef/ModManagerPromptQuestion.generated.lua")

local function source_between(source, first, last_signature)
	local start = assert(source:find(first, 1, true), first)
	local last = assert(source:find(last_signature, start, true), last_signature)
	local finish = assert(source:find("\nend", last, true), last_signature)
	return source:sub(start, finish + 3)
end
local function load_engine(first, last_signature)
	local code = source_between(manager_source, first, last_signature or first)
	assert(load(code, "@game/" .. first))()
end

-- The structures the mod relies on.
assert(page_source:find("DefineClass.ModManagerMainContent", 1, true), "ModManagerMainContent class is gone")
assert(page_source:find("function ModManagerMainContent:Open(", 1, true), "ModManagerMainContent:Open is gone")
local count_label = page_source:find('Id = "idModsCount"', 1, true)
assert(count_label, "Installed Mods count label idModsCount is gone")
local row = page_source:sub(1, count_label):match(".*(XContextWindow:new%(%{.-LayoutMethod = \"HList\")")
assert(row, "the count label no longer sits in a horizontal row")
assert(page_source:find('"<count> mods subscribed"', 1, true), "the playset page count text changed")
assert(enable_source:find("playset.AsyncDisableMod", 1, true), "the Enable toggle no longer disables through the playset")
assert(manager_source:find("self.edited_playset = mod_manager.active_playset", 1, true),
	"the Mod Manager no longer edits the active playset in place")
assert(manager_source:find("active_playset:AsyncSyncEnabledMods(self.synced_playset)", 1, true),
	"closing the Mod Manager no longer syncs the playset")
-- Delete all mods repeats the game's own per-mod trash button.
assert(subscribe_source:find('return "delete"', 1, true) and subscribe_source:find('GetProvider() == "local"', 1, true),
	"the per-mod button no longer deletes local mods")
assert(subscribe_source:find("g_ModManager:QueueUninstall(action.mod_data)", 1, true), "the per-mod delete no longer queues an uninstall")
assert(subscribe_source:find("g_ModManager:UnsubscribeMod(action.mod_data)", 1, true), "the per-mod unsubscribe changed")
assert(manager_source:find("delete = { \"PrerequisiteDeleteConfirmed\", \"PrerequisiteDisabled\" }", 1, true),
	"deleting a mod no longer requires it to be disabled first")
assert(manager_source:find("ok_color = RGBA(242, 23, 72, 255)", 1, true), "the game's Delete prompt colors changed")
-- The warning reuses the game's own translated Warning, OK and Cancel.
for _, native in ipairs({ 'T(6899, "Warning")', 'T(6900, "OK")', 'T(1000909, "Cancel")' }) do
	assert(manager_source:find(native, 1, true), "the game no longer has " .. native)
end
assert(manager_source:find("function ModManager:QueueUnsubscribedUninstalls(provider)", 1, true),
	"unsubscribed Steam and Paradox mods are no longer uninstalled")
assert(manager_source:find("local function InternalQueueAdd", 1, true) and
	manager_source:find("Msg(mod_manager.thread_update)", 1, true), "queueing no longer wakes the mod manager thread")
for _, field in ipairs({ "<text>", "<cancel_text>", "context.cancel_text", "context.ok_color", "context.ok_rollover_color" }) do
	assert(prompt_source:find(field, 1, true), "ModManagerPromptQuestion no longer reads " .. field)
end
assert(mod_source:find('Msg("ModUnloadLua", mod_def.id)', 1, true), "ModUnloadLua is no longer sent")
assert(mod_source:find('Msg("ModsReloaded", has_data)', 1, true), "ModsReloaded is no longer sent")
assert(mod_source:find('rawset(env, "WriteModPersistentStorageTable"', 1, true), "persistent storage writer is gone")
assert(mod_source:find('rawset(env, "CurrentModStorageTable"', 1, true), "persistent storage table is gone")
-- Several loaded copies of the mod (dam_lifecycle.lua): each copy has its own
-- CurrentModDef, the copies run in ModsLoaded order, and their globals share
-- one table, so the last copy run owns them.
assert(mod_source:find('rawset(env, "CurrentModDef", self)', 1, true), "CurrentModDef is no longer set per copy")
assert(mod_source:find("for _, mod in ipairs(ModsLoaded) do\n\t\tlocal loading_errors = mod:LoadCode()", 1, true),
	"mod code no longer runs in ModsLoaded order")
assert(mod_source:find("\trawset(original_G, key, value)\nend", 1, true), "mod globals are no longer shared")
assert(mod_source:find("env._G = env", 1, true) and mod_source:find("env.rawget = safe_rawget", 1, true)
	and mod_source:find("\t\treturn rawget(original_G, key)", 1, true),
	"rawget(_G, name) no longer reads the shared globals from a mod")
local blacklist = mod_source:sub(mod_source:find("ModEnvBlacklist = {", 1, true), mod_source:find("\n}\n", mod_source:find("ModEnvBlacklist = {", 1, true), true))
for _, name in ipairs({ "g_ModManager", "ModManagerPlayset", "ModManagerMainContent", "GetLocalAndProvider",
	"XTextButton", "GetDialogMode", "GetDialog", "ObjModified", "CreateRealTimeThread", "WaitDialog", "T",
	"ModsLoaded" }) do
	assert(not blacklist:find("\n\t" .. name .. " = true", 1, true), name .. " is hidden from mods")
end
assert(blacklist:find("\n\tAccountStorage = true", 1, true), "expected AccountStorage to stay hidden from mods")

-- Engine helpers the real playset methods use.
function table.find(list, key, value)
	if value == nil then
		for index = 1, #list do
			if list[index] == key then return index end
		end
		return
	end
	for index = 1, #list do
		if type(list[index]) == "table" and list[index][key] == value then return index end
	end
end
function table.keys(source)
	local result = {}
	for key in pairs(source) do result[#result + 1] = key end
	return result
end
function T(id, text)
	if type(id) == "table" then return id[2] end
	return text or id
end
function WaitDialog() error("the test playset must not prompt") end
local modified = {}
function ObjModified(object) modified[object] = true end
function IsKindOf(object, class)
	return type(object) == "table" and object.__kinds ~= nil and object.__kinds[class] == true
end
terminal = { desktop = {} }

load_engine("function GetLocalAndProvider(mod_data)")
ModManagerPlayset = {}
ModManagerPlayset.__index = ModManagerPlayset
load_engine("function ModManagerPlayset:SetTimestampChange(timestamp)")
load_engine("function ModManagerPlayset:GetTimestampChange()")
load_engine("function ModManagerPlayset:OnEntryChanged(entry)")
load_engine("function ModManagerPlayset:SetEntryEnabled(entry, is_enabled, no_timestamp)")
load_engine("function ModManagerPlayset:SetModEnabled(mod_data, is_enabled, no_timestamp)")
load_engine("function ModManagerPlayset:FindEnabledEntry(mod_id)")
load_engine("local function InternalFindDependents(mod_data, target, reaches, dependents)",
	"function ModManagerPlayset:AsyncDisableMod(mod_data, dialog)")
load_engine("function ModManagerPlayset:FindModEntryIndex(mod, provider, provider_id)")
load_engine("function ModManagerPlayset:FindModEntry(...)")
load_engine("function ModManagerPlayset:IsModEnabled(...)")
local vanilla_disable = ModManagerPlayset.AsyncDisableMod

local registry = {}
local function provider_data(id, provider, provider_id)
	local data = {
		id = provider == "local" and id or nil,
		provider = provider,
		provider_id = provider_id,
		__kinds = { ProviderModData = true },
	}
	function data:GetProvider() return self.provider end
	function data:GetProviderId() return self.provider_id end
	function data:AsyncRequestFullMetadata() end
	function data:GetModDependencies() return {} end
	function data:IsKindOf(class) return IsKindOf(self, class) end
	registry[provider .. "|" .. provider_id] = data
	return data
end
-- A Paradox mod is installed as a local copy linked to its provider data.
local beta_remote = provider_data("Beta", "paradox", "1001")
local beta_local = provider_data("Beta", "local", "PdxMods/pdx_1001_1/")
beta_local.linked_provider_data, beta_remote.linked_provider_data = beta_remote, beta_local
provider_data("Alpha", "local", "AppData/Mods/alpha/")
local self_data = provider_data("DisableAllMods", "local", "AppData/Mods/disable-all-mods/")

g_ModManager = {
	provider_managers = { ["local"] = { sync_playset = false }, paradox = { sync_playset = true } },
}
function g_ModManager:GetProviderManager(provider) return self.provider_managers[provider] end
function g_ModManager:GetModData(provider, provider_id) return registry[provider .. "|" .. provider_id] end

local playset = setmetatable({
	metadata = { timestamp_change = 100 },
	subscribed_mods = {
		{ id = "Alpha", provider = "local", provider_id = "AppData/Mods/alpha/", title = "Alpha", is_enabled = true },
		{ id = "DisableAllMods", provider = "local", provider_id = "AppData/Mods/disable-all-mods/", title = "Disable All Mods", is_enabled = true },
		{ id = "Beta", provider = "paradox", provider_id = "1001", title = "Beta", is_enabled = true },
	},
}, ModManagerPlayset)
g_ModManager.active_playset = playset
g_ModManager.context = { edited_playset = playset }

-- Page stubs: the count row is a horizontal list holding idModsCount.
local function new_page(mode)
	local count_row = { { Id = "idFiltersCount" }, { Id = "idModsCount" } }
	for index = 1, #count_row do count_row[index].parent = count_row end
	return { mode = mode, { Id = "idAboveList", count_row } }, count_row
end
function GetDialog(window)
	while window and not window.mode do window = window.parent end
	return window
end
function GetDialogMode(window)
	while window and not window.mode do window = window.parent end
	return window and window.mode
end
XTextButton = {}
function XTextButton:new(props, parent)
	props.parent = parent
	props.window_state = "open"
	function props:SetText(text) self.Text = text end
	function props:GetText() return self.Text end
	function props:SetEnabled() end
	function props:delete()
		self.window_state = "destroying"
		for index = #self.parent, 1, -1 do
			if self.parent[index] == self then table.remove(self.parent, index) end
		end
	end
	parent[#parent + 1] = props
	return props
end
ModManagerMainContent = { Open = function() end }
local vanilla_open = ModManagerMainContent.Open
function box(...) return { ... } end
function RGBA(...) return { ... } end

CurrentModDef = { id = "DisableAllMods", version = 15 }
ModsLoaded = { CurrentModDef }
CurrentModStorageTable = {}
function WriteModPersistentStorageTable() end
function Untranslated(text) return { untranslated = text } end
local log_count = 0
function ModLog() log_count = log_count + 1 end
OnMsg = {}

-- Mod code runs in a sandbox without the account storage API, as in game.
-- As CreateLuaModEnv does, _G is the sandbox itself and rawget reads through
-- it to the shared globals except hidden ones (Mod.lua safe_rawget).
local HIDDEN = { AccountStorage = true, SaveAccountStorage = true }
local real_rawget = rawget
local sandbox
sandbox = setmetatable({}, {
	__index = function(_, key)
		if HIDDEN[key] then
			return nil
		end
		return _G[key]
	end,
	__newindex = _G,
})
rawset(sandbox, "_G", sandbox)
rawset(sandbox, "rawget", function(t, key)
	local value = real_rawget(t, key)
	if value == nil and t == sandbox and not HIDDEN[key] then
		return real_rawget(_G, key)
	end
	return value
end)
assert(load("return rawget(_G, 'AccountStorage')", "=hidden", "t", sandbox)() == nil, "the sandbox exposes AccountStorage")
for _, name in ipairs({
	"dam_config", "dam_text", "dam_debug", "dam_state", "dam_mod_control", "dam_ui", "dam_options",
	"dam_disable_guard", "dam_lifecycle", "DisableAllMods",
}) do
	assert(loadfile(payload .. "/" .. name .. ".lua", "t", sandbox))()
end
assert(DAM_ModControl.ValidateRuntime(), "current runtime API validation failed")

local page, count_row = new_page("playset")
ModManagerMainContent.Open(page)
assert(count_row[3] and count_row[3].Id == DAM_Config.BUTTON_ID, "button is not after the current count")
assert(count_row[4] and count_row[4].Id == DAM_Config.DELETE_BUTTON_ID, "Delete all mods is not right of Disable all mods")

local function enabled()
	local result = {}
	for _, entry in ipairs(playset.subscribed_mods) do
		if entry.is_enabled then result[#result + 1] = entry.id end
	end
	return table.concat(result, ",")
end

assert(DAM_ModControl.Toggle() == true, "disable failed on the real playset methods")
assert(enabled() == "DisableAllMods", "disable produced " .. enabled())
assert(playset:GetTimestampChange() ~= 100, "the Paradox change was not stamped for sync")
assert(modified[beta_remote] and modified[beta_local], "the Paradox row was not refreshed")
assert(DAM_ModControl.Toggle() == true, "restore failed on the real playset methods")
assert(enabled() == "Alpha,DisableAllMods,Beta", "restore produced " .. enabled())

assert(DAM_ModControl.Toggle() == true, "disable before self-disable failed")
assert(playset:AsyncDisableMod(self_data, terminal.desktop) == true, "vanilla self-disable failed")
assert(enabled() == "Alpha,Beta", "self-disable produced " .. enabled())
assert(next(CurrentModStorageTable) == nil, "self-disable left a pending snapshot")

OnMsg.ModUnloadLua("DisableAllMods")
assert(ModManagerMainContent.Open == vanilla_open, "unload left the page wrapper")
assert(ModManagerPlayset.AsyncDisableMod == vanilla_disable, "unload left the playset wrapper")
assert(#count_row == 2, "unload left the buttons on the page")
assert(log_count == 0, "publication defaults emitted debug output")

-- Saved games do not require this mod: metadata.lua sets optional_mod, the game
-- records it in the save's mod list (GetLoadedModsSavegameData), and the game's
-- own GetMissingMods never reports it once it is disabled or uninstalled.
local savegame_source = read_reference("CommonLua/SavegameMetadata.lua")
assert(savegame_source:find("optional = mod.optional_mod,", 1, true), "saves no longer record optional mods")
assert(savegame_source:find("GetMissingMods(metadata.active_mods, missing_mods_list)", 1, true),
	"loading a save no longer checks its mods with GetMissingMods")
assert(read_reference("CommonLua/UI/SaveLoadUI.lua"):find("GetMissingMods(data.active_mods)", 1, true),
	"the load menu no longer marks missing mods with GetMissingMods")
assert(load(source_between(savegame_source, "function GetMissingMods(active_mods, missing_mods)",
	"function GetMissingMods(active_mods, missing_mods)"), "@game/GetMissingMods"))()

function PlaceObj(class_name, properties)
	local result = { class = class_name }
	for index = 1, #properties, 2 do result[properties[index]] = properties[index + 1] end
	return result
end
function set(...)
	local result = {}
	for index = 1, select("#", ...) do result[select(index, ...)] = true end
	return result
end
local metadata = assert(loadfile(payload .. "/../metadata.lua"))()
function table.find_value(list, key, value)
	local index = table.find(list, key, value)
	return index and list[index]
end
function table.copy(source)
	local result = {}
	for key, value in pairs(source) do result[key] = value end
	return result
end
function g_ModManager:GetAllModData() return {} end
function GetModBlacklistedReason() end
Platform = { developer = false }
ModMinLuaRevision = 350453
max_int = math.maxinteger
ModsLoaded = {}

local function saved_entry(id, provider_id, optional)
	return { id = id, title = id, provider = "local", provider_id = provider_id, version = metadata.version,
		lua_revision = metadata.lua_revision, optional = optional }
end
-- A save made with this version, the mod since uninstalled.
assert(GetMissingMods({ saved_entry("DisableAllMods", "AppData/Mods/gone/", metadata.optional_mod) }) == nil,
	"a save reports Disable All Mods missing after it is uninstalled")
-- A save made before this version, the mod installed but disabled: the installed ModDef decides.
self_data.optional_mod, self_data.version = metadata.optional_mod, metadata.version
assert(GetMissingMods({ saved_entry("DisableAllMods", "AppData/Mods/disable-all-mods/", nil) }) == nil,
	"a save reports Disable All Mods missing while it is installed but disabled")
-- Control: a mod that is not optional is still reported, so the check above is meaningful.
local missing = GetMissingMods({ saved_entry("Gamma", "AppData/Mods/gamma/", nil) })
assert(missing and #missing == 1 and missing[1].id == "Gamma", "the game no longer reports missing mods")

print("dam_game_reference_test: PASS (engine services stubbed; no in-game verification)")
