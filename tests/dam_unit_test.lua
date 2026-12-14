-- Host regression test for the Surviving Mars Relaunched 1.2 (playset mod
-- manager) implementation. Engine services are stubbed; the game-reference
-- test runs the same code against the game's own playset methods.
local source_root = arg[1] or "Mod/Code"

local function load_code(name)
	local chunk, err = loadfile(source_root .. "/" .. name)
	assert(chunk, err)
	return chunk()
end

local function ids_of(list)
	local result = {}
	for index = 1, #list do
		result[#result + 1] = tostring(list[index].id or list[index].title)
	end
	return table.concat(result, ",")
end

local mod_log_calls = 0
function ModLog()
	mod_log_calls = mod_log_calls + 1
end
function box(...) return { ... } end
function RGBA(...) return { ... } end

-- Mod data and the playset --------------------------------------------------

local function new_mod_data(id, provider, provider_id)
	local data = { id = id, provider = provider, provider_id = provider_id }
	function data:GetProvider() return self.provider end
	function data:GetProviderId() return self.provider_id end
	return data
end

local mod_data = {}
local function add_mod(id, provider, provider_id)
	local data = new_mod_data(id, provider, provider_id)
	mod_data[provider .. "|" .. provider_id] = data
	return data
end

function GetLocalAndProvider(data)
	if data:GetProvider() == "local" then
		return data, data.linked_provider_data
	end
	return data.linked_provider_data, data
end

local modified = {}
function ObjModified(object)
	modified[object] = (modified[object] or 0) + 1
end

local timestamp_changes = 0
local disable_calls = 0
ModManagerPlayset = {}
ModManagerPlayset.__index = ModManagerPlayset
function ModManagerPlayset:SetEntryEnabled(entry, is_enabled)
	assert((entry.is_enabled or false) ~= is_enabled, "SetEntryEnabled called without a change")
	entry.is_enabled = is_enabled
	if entry.provider ~= "local" then
		timestamp_changes = timestamp_changes + 1
	end
end
function ModManagerPlayset:FindModEntry(mod)
	local provider, provider_id = mod.provider, mod.provider_id
	if type(mod.GetProvider) == "function" then
		provider, provider_id = mod:GetProvider(), mod:GetProviderId()
	end
	for _, entry in ipairs(self.subscribed_mods) do
		if entry.provider == provider and entry.provider_id == provider_id then
			return entry
		end
	end
end
function ModManagerPlayset:FindEnabledEntry(mod_id)
	for _, entry in ipairs(self.subscribed_mods) do
		if entry.is_enabled and entry.id == mod_id then
			return entry
		end
	end
end
-- Vanilla disables the mod itself (and its dependents, none here).
function ModManagerPlayset:AsyncDisableMod(data)
	disable_calls = disable_calls + 1
	local entry = self:FindModEntry(data)
	if entry and entry.is_enabled then
		self:SetEntryEnabled(entry, false)
	end
	return true
end
local vanilla_disable = ModManagerPlayset.AsyncDisableMod

local function entry(id, provider, provider_id, enabled)
	add_mod(id, provider, provider_id)
	return { id = id, provider = provider, provider_id = provider_id, title = id, is_enabled = enabled }
end

local playset
local function reset_playset()
	playset = setmetatable({
		subscribed_mods = {
			entry("Alpha", "local", "AppData/Mods/alpha/"),
			entry("DisableAllMods", "local", "AppData/Mods/disable-all-mods/"),
			entry("Beta", "paradox", "1001", true),
			entry("Gamma", "steam", "2002", false),
		},
	}, ModManagerPlayset)
	playset.subscribed_mods[1].is_enabled = true
	playset.subscribed_mods[2].is_enabled = true
	g_ModManager.active_playset = playset
	g_ModManager.context = { edited_playset = playset }
end

g_ModManager = {}
function g_ModManager:GetModData(provider, provider_id)
	return mod_data[provider .. "|" .. provider_id]
end
reset_playset()

local function enabled_ids()
	local result = {}
	for _, e in ipairs(playset.subscribed_mods) do
		if e.is_enabled then
			result[#result + 1] = e
		end
	end
	return ids_of(result)
end

-- Mod Manager page ----------------------------------------------------------

local button_deletes = 0
XTextButton = {}
function XTextButton:new(props, parent)
	local button = props
	button.parent = parent
	button.window_state = "open"
	function button:SetText(text) self.Text = text end
	function button:GetText() return self.Text end
	function button:SetEnabled(enabled) self.enabled = enabled end
	function button:Press() return self:OnPress(false) end
	function button:delete()
		button_deletes = button_deletes + 1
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

local function new_page(mode)
	local count_row = { { Id = "idFiltersCount" }, { Id = "idModsCount" } }
	for index = 1, #count_row do
		count_row[index].parent = count_row
	end
	return { mode = mode, { Id = "idAboveList", count_row } }, count_row
end
function GetDialogMode(window)
	while window and not window.mode do
		window = window.parent
	end
	return window and window.mode
end

local vanilla_open_calls = 0
ModManagerMainContent = {}
function ModManagerMainContent:Open()
	vanilla_open_calls = vanilla_open_calls + 1
end
local vanilla_open = ModManagerMainContent.Open

-- Persistent storage ----------------------------------------------------------

CurrentModDef = { version = 15 }
CurrentModStorageTable = {}
local persistent_writes = 0
local persist_error = nil
function WriteModPersistentStorageTable()
	persistent_writes = persistent_writes + 1
	return persist_error
end

OnMsg = {}

load_code("dam_config.lua")
load_code("dam_debug.lua")
load_code("dam_state.lua")
load_code("dam_mod_control.lua")
load_code("dam_ui.lua")
load_code("dam_disable_guard.lua")
load_code("dam_lifecycle.lua")
load_code("DisableAllMods.lua")

assert(DAM_Config.DEBUG_LOGS == false, "publication build enabled the master debug logger")
assert(DAM_Config.DEBUG_CONTROL == false, "publication build enabled control logging")
assert(DAM_Config.DEBUG_STATE == false, "publication build enabled state logging")
assert(DAM_Config.DEBUG_UI == false, "publication build enabled UI logging")
assert(AccountStorage == nil, "test must preserve the real mod sandbox restriction")
assert(SaveAccountStorage == nil, "test must not expose the blacklisted account save API")
assert(ModManagerMainContent.Open ~= vanilla_open, "page Open wrapper was not installed")
assert(ModManagerPlayset.AsyncDisableMod ~= vanilla_disable, "self-disable guard was not installed")
assert(DAM_ModControl.ValidateRuntime() == true, "runtime validation failed with the playset API present")

-- Button placement and idempotence.
local page, count_row = new_page("playset")
ModManagerMainContent.Open(page)
assert(vanilla_open_calls == 1, "wrapper did not call the vanilla Open")
assert(count_row[3] and count_row[3].Id == DAM_Config.BUTTON_ID, "button is not after the mod count")
assert(count_row[3].TextStyle == "ModManagerText", "button does not use the count's text style")
assert(count_row[3].Background[4] == 0 and count_row[3].RolloverBackground[4] == 0, "button background is not transparent")
assert(count_row[3].Margins[1] == 30, "button spacing changed")
assert(count_row[3].TextColor[1] ~= count_row[3].RolloverTextColor[1], "button has no hover text color")
assert(count_row[3]:GetText() == DAM_Config.BUTTON_DISABLE_TEXT, "initial caption is wrong")
ModManagerMainContent.Open(page)
assert(#count_row == 3, "reopening the page duplicated the button")
local browse_page, browse_row = new_page("browse")
ModManagerMainContent.Open(browse_page)
assert(#browse_row == 2, "button was added to the Browse page")
assert(DAM_Lifecycle.ApplyModBehavior() == true, "idempotent apply failed")
assert(DAM_UI.ApplyModBehavior() == true, "idempotent UI apply failed")
ModManagerMainContent.Open(new_page("playset"))
assert(vanilla_open_calls == 4, "reapply wrapped Open twice")
local button = count_row[3]

-- Disable all, then restore.
assert(DAM_ModControl.Toggle() == true, "disable did not complete")
assert(enabled_ids() == "DisableAllMods", "disable left other mods enabled: " .. enabled_ids())
assert(DAM_State.HasPreviousMods() == true, "disable did not store a snapshot")
local remembered = DAM_State.GetPreviousMods()
assert(ids_of(remembered) == "Alpha,Beta", "snapshot holds the wrong mods: " .. ids_of(remembered))
assert(remembered[2].provider == "paradox" and remembered[2].provider_id == "1001", "snapshot lost the mod source")
assert(button:GetText() == DAM_Config.BUTTON_RESTORE_TEXT, "caption did not switch to restore")
assert(timestamp_changes == 1, "synced provider change was not stamped")
assert(modified[mod_data["paradox|1001"]], "disabled row was not refreshed")

assert(DAM_ModControl.Toggle() == true, "restore did not complete")
assert(enabled_ids() == "Alpha,DisableAllMods,Beta", "restore produced " .. enabled_ids())
assert(DAM_State.HasPreviousMods() == false, "restore left a snapshot")
assert(next(CurrentModStorageTable) == nil, "restore left persistent state")
assert(button:GetText() == DAM_Config.BUTTON_DISABLE_TEXT, "caption did not switch back")

-- Mods enabled after the snapshot are disabled on restore.
assert(DAM_ModControl.Toggle() == true, "second disable did not complete")
playset:SetEntryEnabled(playset.subscribed_mods[4], true)
assert(DAM_ModControl.Toggle() == true, "restore after a manual enable did not complete")
assert(enabled_ids() == "Alpha,DisableAllMods,Beta", "restore kept a mod enabled after the snapshot")

-- A remembered mod that is no longer subscribed is skipped.
assert(DAM_ModControl.Toggle() == true, "third disable did not complete")
table.remove(playset.subscribed_mods, 3)
assert(DAM_ModControl.Toggle() == true, "restore with an unsubscribed mod did not complete")
assert(enabled_ids() == "Alpha,DisableAllMods", "unsubscribed restore produced " .. enabled_ids())
assert(DAM_State.HasPreviousMods() == false, "unsubscribed restore left a snapshot")

-- A schema 1 snapshot (mod ids from version 14) is restored by id.
reset_playset()
playset.subscribed_mods[1].is_enabled = false
playset.subscribed_mods[3].is_enabled = false
CurrentModStorageTable.schema_version = 1
CurrentModStorageTable.restore_available = true
CurrentModStorageTable.previous_load_order = { "Alpha", "DisableAllMods", "Beta", "Removed" }
assert(button:GetText() == DAM_Config.BUTTON_DISABLE_TEXT, "caption refreshed without an update")
DAM_UI.RefreshButtons()
assert(button:GetText() == DAM_Config.BUTTON_RESTORE_TEXT, "legacy snapshot did not offer restore")
assert(DAM_ModControl.Toggle() == true, "legacy restore did not complete")
assert(enabled_ids() == "Alpha,DisableAllMods,Beta", "legacy restore produced " .. enabled_ids())
assert(next(CurrentModStorageTable) == nil, "legacy restore left persistent state")

-- A failed snapshot write changes nothing.
local writes_before = persistent_writes
persist_error = "disk full"
assert(DAM_ModControl.Toggle() ~= true, "disable succeeded although the snapshot write failed")
assert(enabled_ids() == "Alpha,DisableAllMods,Beta", "failed snapshot still disabled mods")
assert(next(CurrentModStorageTable) == nil, "failed snapshot left partial state")
assert(persistent_writes == writes_before + 1, "unexpected write attempts")
persist_error = nil

-- Disabling this mod while a snapshot is pending restores the remembered mods.
local self_data = mod_data["local|AppData/Mods/disable-all-mods/"]
assert(DAM_ModControl.Toggle() == true, "disable before self-disable did not complete")
assert(playset:AsyncDisableMod(self_data) == true, "vanilla self-disable failed")
assert(enabled_ids() == "Alpha,Beta", "self-disable produced " .. enabled_ids())
assert(DAM_State.HasPreviousMods() == false, "self-disable left a snapshot")

-- Disabling this mod without a snapshot only disables it.
playset:SetEntryEnabled(playset.subscribed_mods[2], true)
writes_before = persistent_writes
assert(playset:AsyncDisableMod(self_data) == true, "plain self-disable failed")
assert(enabled_ids() == "Alpha,Beta", "plain self-disable produced " .. enabled_ids())
assert(persistent_writes == writes_before, "plain self-disable wrote persistent state")

-- Disabling another mod is untouched.
playset:SetEntryEnabled(playset.subscribed_mods[2], true)
assert(DAM_ModControl.Toggle() == true, "disable before other-mod check did not complete")
playset:SetEntryEnabled(playset.subscribed_mods[1], true)
assert(playset:AsyncDisableMod(mod_data["local|AppData/Mods/alpha/"]) == true, "disabling another mod failed")
assert(DAM_State.HasPreviousMods() == true, "disabling another mod consumed the snapshot")

-- Restore lifecycle and unload.
assert(DAM_Lifecycle.RestoreVanillaBehavior() == true, "restore lifecycle failed")
assert(ModManagerMainContent.Open == vanilla_open, "restore left the page wrapper")
assert(ModManagerPlayset.AsyncDisableMod == vanilla_disable, "restore left the disable guard")
assert(#count_row == 2, "restore did not delete the live button")
assert(DAM_Lifecycle.RestoreVanillaBehavior() == true, "repeated restore failed")
assert(DAM_Lifecycle.ApplyModBehavior() == true, "reapply failed")
assert(ModManagerMainContent.Open ~= vanilla_open, "reapply did not wrap Open")

local unload_handler = OnMsg.ModUnloadLua
local reload_handler = OnMsg.ModsReloaded
unload_handler("SomeOtherMod")
assert(DAM_Main ~= nil, "another mod's unload tore this mod down")
local snapshot_before_unload = DAM_State.HasPreviousMods()
unload_handler("DisableAllMods")
assert(ModManagerMainContent.Open == vanilla_open, "unload left the page wrapper")
assert(ModManagerPlayset.AsyncDisableMod == vanilla_disable, "unload left the disable guard")
assert(snapshot_before_unload == true and CurrentModStorageTable.restore_available == true,
	"unload must keep a pending snapshot for the next enable")
for _, name in ipairs({ "DAM_Main", "DAM_Lifecycle", "DAM_DisableGuard", "DAM_UI",
	"DAM_ModControl", "DAM_State", "DAM_Debug", "DAM_Config" }) do
	assert(_G[name] == nil, "unload left " .. name .. " behind")
end
reload_handler()
assert(ModManagerMainContent.Open == vanilla_open, "reload after unload reinstalled the wrapper")

assert(button_deletes >= 1, "live button was never deleted")
assert(mod_log_calls == 0, "publication workflow emitted diagnostic or audit log messages")

print("dam_unit_test: PASS")
