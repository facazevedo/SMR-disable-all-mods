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
	function data:GetSource() return self.source or (self.provider == "local" and "appdata" or self.provider) end
	function data:IsInstalled() return self.installed ~= false end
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
-- Like the game: unsubscribing removes the playset entry; an uninstall needs
-- the mod disabled in the active playset.
local uninstall_queue = {}
function g_ModManager:UnsubscribeMod(data)
	local list = self.active_playset.subscribed_mods
	for index = #list, 1, -1 do
		if list[index].provider == data:GetProvider() and list[index].provider_id == data:GetProviderId() then
			table.remove(list, index)
			return true
		end
	end
end
function g_ModManager:QueueUninstall(data)
	assert(data:IsInstalled(), "uninstall queued for a mod that is not installed")
	local entry = self.active_playset:FindModEntry(data)
	assert(not (entry and entry.is_enabled), "uninstall queued for an enabled mod")
	uninstall_queue[#uninstall_queue + 1] = data
end
function g_ModManager:IsUninstallQueued(data)
	for _, queued in ipairs(uninstall_queue) do
		if queued == data then
			return true
		end
	end
	return false
end

-- Threads run at once; WaitDialog answers with the scripted response.
function CreateRealTimeThread(callback, ...)
	callback(...)
end
local prompts = {}
local prompt_response = "cancel"
local prompt_check
local prompt_check_error
function WaitDialog(name, parent, context)
	prompts[#prompts + 1] = { name = name, parent = parent, context = context }
	if prompt_check then
		local ok, err = pcall(prompt_check)
		if not ok then
			prompt_check_error = err
		end
	end
	return prompt_response
end
-- Native translatable texts: T(id, text) or T{id, text, name = value}.
-- translate() renders one the way the game does, from the active language's
-- table (TranslationTable, filled from a mod's ModItemLocTable CSV) or the
-- English source, filling <name> placeholders.
TranslationTable = {}
function T(id, text)
	if type(id) == "table" then
		return { t_id = id[1], t_text = id[2], t_args = id }
	end
	return { t_id = id, t_text = text, t_args = {} }
end
local function translate(value)
	if type(value) ~= "table" or value.t_id == nil then
		return tostring(value)
	end
	local text = TranslationTable[value.t_id] or value.t_text
	return (text:gsub("<([%w_]+)>", function(name)
		local argument = value.t_args[name]
		return argument ~= nil and translate(argument) or "<" .. name .. ">"
	end))
end
function GetDialog(window) return "mod-manager-dialog" end
-- Untranslated text renders as itself.
function Untranslated(text)
	if type(text) == "table" then
		return text
	end
	return { t_id = "untranslated:" .. tostring(text), t_text = tostring(text), t_args = {} }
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

CurrentModDef = { id = "DisableAllMods", version = 15 }
ModsLoaded = { CurrentModDef }
CurrentModStorageTable = {}
local persistent_writes = 0
local persist_error = nil
function WriteModPersistentStorageTable()
	persistent_writes = persistent_writes + 1
	return persist_error
end

OnMsg = {}

load_code("dam_config.lua")
load_code("dam_text.lua")
load_code("dam_debug.lua")
load_code("dam_state.lua")
load_code("dam_mod_control.lua")
load_code("dam_ui.lua")
load_code("dam_options.lua")
load_code("dam_disable_guard.lua")
load_code("dam_lifecycle.lua")
load_code("DisableAllMods.lua")

assert(DAM_Config.DEBUG_LOGS == false, "publication build enabled the master debug logger")
assert(DAM_Config.DEBUG_CONTROL == false, "publication build enabled control logging")
assert(DAM_Config.DEBUG_STATE == false, "publication build enabled state logging")
assert(DAM_Config.DEBUG_UI == false, "publication build enabled UI logging")
assert(DAM_Config.DEBUG_OPTIONS == false, "publication build enabled options logging")
-- Without the options UI (not stubbed yet) the Mod Manager buttons still install.
assert(DAM_Options.ApplyModBehavior() == false, "options applied without the options UI API")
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
assert(translate(count_row[3]:GetText()) == "Disable all mods", "initial caption is wrong")
assert(count_row[3].Translate == true, "the button does not translate its caption")
local delete_button = count_row[4]
assert(delete_button and delete_button.Id == DAM_Config.DELETE_BUTTON_ID, "delete button is not right of the toggle")
assert(translate(delete_button:GetText()) == "Delete all mods", "delete button caption is wrong")
assert(delete_button.Translate == true, "the delete button does not translate its caption")
assert(delete_button.TextStyle == count_row[3].TextStyle and delete_button.Margins[1] == 30,
	"delete button does not match the toggle's style")
ModManagerMainContent.Open(page)
assert(#count_row == 4, "reopening the page duplicated the buttons")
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
assert(translate(button:GetText()) == "Reenable previous mods", "caption did not switch to restore")
assert(timestamp_changes == 1, "synced provider change was not stamped")
assert(modified[mod_data["paradox|1001"]], "disabled row was not refreshed")

assert(DAM_ModControl.Toggle() == true, "restore did not complete")
assert(enabled_ids() == "Alpha,DisableAllMods,Beta", "restore produced " .. enabled_ids())
assert(DAM_State.HasPreviousMods() == false, "restore left a snapshot")
assert(next(CurrentModStorageTable) == nil, "restore left persistent state")
assert(translate(button:GetText()) == "Disable all mods", "caption did not switch back")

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
assert(translate(button:GetText()) == "Disable all mods", "caption refreshed without an update")
DAM_UI.RefreshButtons()
assert(translate(button:GetText()) == "Reenable previous mods", "legacy snapshot did not offer restore")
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

-- Delete all mods --------------------------------------------------------------

local function delete_playset()
	mod_data = {}
	local list = {
		entry("Alpha", "local", "AppData/Mods/alpha/", true),
		entry("DisableAllMods", "local", "AppData/Mods/disable-all-mods/", true),
		entry("Beta", "paradox", "1001", true),
		entry("Gamma", "steam", "2002", false),
		entry("DisableAllMods", "paradox", "153351", false),
		entry("Dev", "local", "Mods/dev/", true),
		entry("Remote", "paradox", "3003", false),
	}
	mod_data["local|Mods/dev/"].source = "developer"
	mod_data["paradox|3003"].installed = false
	-- A Paradox mod on disk: its local data is linked to the provider data.
	local beta_local = new_mod_data("Beta", "local", "PdxMods/beta/")
	beta_local.linked_provider_data = mod_data["paradox|1001"]
	mod_data["paradox|1001"].linked_provider_data = beta_local
	playset = setmetatable({ subscribed_mods = list }, ModManagerPlayset)
	g_ModManager.active_playset = playset
	g_ModManager.context = { edited_playset = playset }
	uninstall_queue = {}
	prompts = {}
end
local function subscribed_ids()
	return ids_of(playset.subscribed_mods)
end

-- Cancelling the prompt changes nothing.
delete_playset()
CurrentModStorageTable = {}
prompt_response = "cancel"
assert(delete_button:Press() == nil, "delete button press failed")
assert(#prompts == 1 and prompts[1].name == "ModManagerPromptQuestion", "delete did not ask for confirmation")
assert(prompts[1].parent == "mod-manager-dialog", "the prompt is not owned by the Mod Manager dialog")
local prompt = prompts[1].context
assert(translate(prompt.title) == "Warning" and translate(prompt.ok_text) == "OK" and translate(prompt.cancel_text) == "Cancel",
	"the warning does not offer OK and Cancel")
-- "Warning", "OK" and "Cancel" are the game's own texts, so the game's language packs translate them.
assert(prompt.title.t_id == 6899 and prompt.ok_text.t_id == 6900 and prompt.cancel_text.t_id == 1000909,
	"the warning does not reuse the game's translated Warning, OK and Cancel")
local warning_text = translate(prompt.text)
assert(warning_text == "All mods will be deleted (except Disable All Mods): 4 mods. Local mods are permanently deleted from your local Mods folder, and Steam and Paradox mods are unsubscribed. This cannot be undone.",
	"the prompt does not count the mods or warn: " .. warning_text)
assert(translate(DAM_Text.ModCount(1)) == "1 mod", "one mod is not singular")

-- Every official language has a complete table, and the game's language picks it.
local function read_csv(path)
	local file = assert(io.open(path, "rb"))
	local data = file:read("a")
	file:close()
	assert(data:sub(1, 3) ~= "\239\187\191", path .. " starts with a byte order mark")
	local rows, row, field, i, quoted = {}, {}, {}, 1, false
	while i <= #data do
		local c = data:sub(i, i)
		if quoted then
			if c == '"' and data:sub(i + 1, i + 1) == '"' then field[#field + 1] = '"'; i = i + 1
			elseif c == '"' then quoted = false
			else field[#field + 1] = c end
		elseif c == '"' then quoted = true
		elseif c == "," then row[#row + 1] = table.concat(field); field = {}
		elseif c == "\n" then row[#row + 1] = table.concat(field); field = {}; rows[#rows + 1] = row; row = {}
		elseif c ~= "\r" then field[#field + 1] = c end
		i = i + 1
	end
	assert(#field == 0 and #row == 0, path .. " does not end with a line break")
	return rows
end
local function placeholders(text)
	local found = {}
	for name in text:gmatch("<([%w_]+)>") do found[#found + 1] = name end
	table.sort(found)
	return table.concat(found, ",")
end
local mod_messages = {}
for key, message in pairs(DAM_Text.Messages) do
	if message[1] >= 153351000000 then mod_messages[message[1]] = message[2] end
end
local official = { "Brazilian", "French", "German", "Polish", "Russian", "Schinese", "Spanish", "Turkish" }
local tables = {}
for _, language in ipairs(official) do
	local rows = read_csv(source_root .. "/../Localization/dam_" .. language .. ".csv")
	assert(rows[1][1] == "ID" and rows[1][2] == "Text" and rows[1][3] == "Translation", language .. " header is wrong")
	local seen, translations = {}, {}
	for index = 2, #rows do
		local id = tonumber(rows[index][1])
		local source = mod_messages[id]
		assert(source, language .. " has an unknown ID " .. tostring(rows[index][1]))
		assert(not seen[id], language .. " repeats ID " .. id)
		seen[id] = true
		assert(rows[index][2] == source, language .. " row " .. id .. " does not match the English source")
		local translation = rows[index][3]
		-- Some rows are the same in English (for example "1 mod"), so only emptiness is an error.
		assert(translation ~= nil and translation ~= "",
			language .. " row " .. id .. " is not translated")
		assert(placeholders(translation) == placeholders(source), language .. " row " .. id .. " changes the placeholders")
		translations[id] = translation
	end
	for id in pairs(mod_messages) do
		assert(seen[id], language .. " is missing ID " .. id)
	end
	tables[language] = translations
end
TranslationTable = tables.German
assert(translate(prompt.text) == "Alle Mods werden gelöscht (außer Disable All Mods): 4 Mods. Lokale Mods werden dauerhaft aus deinem lokalen Mods-Ordner gelöscht, und die Abos von Steam- und Paradox-Mods werden beendet. Dies kann nicht rückgängig gemacht werden.",
	"the German warning is wrong: " .. translate(prompt.text))
assert(translate(delete_button:GetText()) == "Alle Mods löschen", "the caption does not follow the game's language")
TranslationTable = tables.Polish
assert(translate(prompt.text):find("Liczba modów: 4%.") ~= nil, "the Polish warning does not show the count")
TranslationTable = {}
assert(prompt.ok_color and prompt.ok_color[1] == 242, "the prompt does not use the game's red Delete button")
assert(#uninstall_queue == 0 and subscribed_ids() == "Alpha,DisableAllMods,Beta,Gamma,DisableAllMods,Dev,Remote",
	"cancelling still removed mods")
assert(DAM_ModControl.IsBusy() == false, "cancelling left the operation busy")

-- While the prompt is open both buttons are disabled.
prompt_check = function()
	assert(DAM_ModControl.IsBusy() == true, "the prompt does not mark the operation busy")
	assert(delete_button.enabled == false and button.enabled == false, "buttons stay enabled during the prompt")
	assert(DAM_ModControl.Toggle() == false, "the toggle ran while the delete prompt was open")
end
DAM_ModControl.DeleteAll("mod-manager-dialog")
prompt_check = nil
assert(prompt_check_error == nil, tostring(prompt_check_error))
assert(DAM_State.HasPreviousMods() == false, "the toggle changed mods while the delete warning was open")
assert(delete_button.enabled == true and button.enabled == true, "buttons stayed disabled after the prompt")

-- Confirming removes every mod except this one, as the game's own button does.
delete_playset()
playset.subscribed_mods[1].is_enabled = true
assert(DAM_ModControl.Toggle() == true, "disable before delete did not complete")
assert(ids_of(DAM_State.GetPreviousMods()) == "Alpha,Beta,Dev", "snapshot before delete is wrong: " .. ids_of(DAM_State.GetPreviousMods()))
prompt_response = "ok"
delete_button:Press()
assert(subscribed_ids() == "Alpha,DisableAllMods,DisableAllMods,Dev",
	"provider mods were not unsubscribed, or this mod was: " .. subscribed_ids())
local queued = {}
for _, data in ipairs(uninstall_queue) do
	queued[#queued + 1] = data.provider .. ":" .. data.id
end
assert(table.concat(queued, ",") == "local:Alpha,paradox:Beta,steam:Gamma",
	"wrong uninstall queue: " .. table.concat(queued, ","))
assert(enabled_ids() == "DisableAllMods", "this mod was disabled or a deleted mod stayed enabled: " .. enabled_ids())
assert(playset.subscribed_mods[4].is_enabled == false, "the developer mod stays but is disabled by the earlier snapshot")
local remaining = DAM_State.GetPreviousMods()
assert(ids_of(remaining) == "Dev", "the snapshot still lists deleted mods: " .. ids_of(remaining))
assert(translate(button:GetText()) == "Reenable previous mods", "the kept developer mod can no longer be restored")
assert(DAM_ModControl.IsBusy() == false and delete_button.enabled == true, "delete left the operation busy")

-- Deleting every remembered mod clears the snapshot.
delete_playset()
mod_data["local|Mods/dev/"].source = "appdata"
assert(DAM_ModControl.Toggle() == true, "disable before full delete did not complete")
DAM_ModControl.DeleteAll("mod-manager-dialog")
assert(DAM_State.HasPreviousMods() == false, "deleting every remembered mod left a snapshot")
assert(translate(button:GetText()) == "Disable all mods", "the toggle still offers to reenable deleted mods")

-- Pressed again before the game has finished deleting, mods already queued
-- are not counted again, so with nothing else installed the prompt only informs.
local queued_before = #uninstall_queue
prompts = {}
DAM_ModControl.DeleteAll("mod-manager-dialog")
assert(#prompts == 1 and translate(prompts[1].context.text) == "There are no other mods to delete.", "no-op delete did not inform")
assert(prompts[1].context.cancel_text == nil, "the information prompt offers a choice")
assert(#uninstall_queue == queued_before, "a no-op delete queued an uninstall")
prompt_response = "cancel"

-- Options > Mods > Disable All Mods ----------------------------------------------

-- The game's options UI, as OptionsContentWindow, PropBool and MenuEntrySmall build it.
table.find = table.find or function(list, value)
	for index, item in ipairs(list) do
		if item == value then return index end
	end
end
table.remove_value = table.remove_value or function(list, value)
	local index = table.find(list, value)
	if index then table.remove(list, index) end
end
function IsKindOf(object, class) return type(object) == "table" and object.class == class end
function TTranslate(value) return translate(value) end
-- Texts concatenate like the game's T values.
local text_meta = {}
local function joined(text) return setmetatable({ t_id = "joined:" .. text, t_text = text, t_args = {} }, text_meta) end
text_meta.__concat = function(left, right) return joined(translate(left) .. translate(right)) end
function TLookupTag(tag) return joined(tag == "<bullet>" and "*" or tag) end
function TSort(list, field)
	-- Stable ascending sort by displayed text.
	for index = 2, #list do
		local item, position = list[index], index - 1
		while position >= 1 and translate(list[position][field]) > translate(item[field]) do
			list[position + 1] = list[position]
			position = position - 1
		end
		list[position + 1] = item
	end
end
function HasModsWithOptions() return false end
const = { clrWhite = 1, clrGray = 2 }
XScrollArea = { MouseWheelStep = 40 }

local function new_window(class, props, parent)
	local window = props or {}
	window.class = class
	window.window_state = "open"
	window.parent = parent
	function window:SetText(text) self.Text = text end
	function window:SetVisible(visible) self.Visible = visible end
	function window:SetDock(dock) self.Dock = dock end
	function window:SetEnabled(enabled) self.enabled = enabled end
	function window:SetLayoutVSpacing(spacing) self.spacing = spacing end
	function window:Open() self.opened = true end
	function window:ResolveId(id)
		for _, child in ipairs(self) do
			if child.Id == id then return child end
		end
	end
	function window:delete()
		self.window_state = "destroyed"
		if self.parent then
			for index = #self.parent, 1, -1 do
				if self.parent[index] == self then table.remove(self.parent, index) end
			end
		end
	end
	if parent then parent[#parent + 1] = window end
	return window
end
local function window_class(class)
	return { new = function(_, props, parent) return new_window(class, props, parent) end }
end
MenuEntrySmall = window_class("MenuEntrySmall")
InfopanelText = window_class("InfopanelText")
InfopanelSectionTitle = window_class("InfopanelSectionTitle")
InfopanelSection = { new = function(_, props, parent)
	local section = new_window("InfopanelSection", props, parent)
	section.idContent = new_window("XContentTemplate", {})
	return section
end }
XCheckButton = { new = function(_, props, parent)
	local checkbox = new_window("XCheckButton", props, parent)
	function checkbox:SetCheck(check) self.checked = check end
	return checkbox
end }

-- A list sorts its children by ZOrder (stable), as XWindow:SortChildren does.
local function new_list(host)
	local list = new_window("XList", { Id = "idList", content_window = true, host = host,
		ShowPartialItems = false, UniformRowHeight = true, MouseWheelStep = 10 })
	function list:SortChildren()
		for index = 2, #self do
			local item, position = self[index], index - 1
			while position >= 1 and (self[position].ZOrder or 1) > (item.ZOrder or 1) do
				self[position + 1] = self[position]
				position = position - 1
			end
			self[position + 1] = item
		end
		return false
	end
	function list:InvalidateMeasure() self.measured = (self.measured or 0) + 1 end
	return list
end
function GetParentOfKind(window, class)
	return class == "OptionsContentWindow" and window.content_window and "content-window" or nil
end
local base_get_dialog = GetDialog
function GetDialog(window)
	while type(window) == "table" do
		if window.host then return window.host end
		window = window.parent
	end
	return base_get_dialog(window)
end
local dialog_modes = {}
function SetDialogMode(window, mode, param)
	dialog_modes[#dialog_modes + 1] = { mode = mode, param = param }
end

-- The options object the page edits: the game's PropBool row sets its property.
OptionsObject = { properties = { { id = "MusicVolume", category = "Audio" } } }
OptionsObj = { SetProperty = function(self, id, value) self[id] = value end }
function ResolvePropObj(context) return context.obj end
function ResolveValue(context, id)
	local value = context.obj[id]
	if value == nil then value = OptionsObject[id] end
	return value
end
local function new_prop_row(list, prop)
	local row = new_window("PropBool", { prop_meta = { id = prop.id, name = prop.name }, context = { obj = OptionsObj },
		enabled = true }, list)
	row.idOn = new_window("XText", { Visible = true })
	row.idOff = new_window("XText", { Visible = true })
	function row:OnPropUpdate(context, prop_meta, value)
		self.idOn:SetVisible(value)
		self.idOff:SetVisible(not value)
	end
	function row:OnMouseButtonDown(pos, button)
		if button == "L" then
			local value = not ResolveValue(self.context, self.prop_meta.id)
			ResolvePropObj(self.context):SetProperty(self.prop_meta.id, value)
			self:OnPropUpdate(self.context, self.prop_meta, value)
		end
	end
	return row
end
-- The game builds a properties page from the option properties of its category.
local function open_properties_page(page_param)
	local list = new_list({ Mode = "properties", mode_param = page_param })
	for _, prop in ipairs(OptionsObject.properties) do
		if prop.category == page_param.id then
			new_prop_row(list, prop)
		end
	end
	return list
end

local questions, messages = {}, {}
local question_response = "cancel"
function WaitQuestion(parent, title, text, ok_text, cancel_text)
	questions[#questions + 1] = { parent = parent, title = title, text = translate(text), ok = ok_text, cancel = cancel_text }
	return question_response
end
function WaitMessage(parent, title, text, ok_text)
	messages[#messages + 1] = { parent = parent, title = translate(title), text = translate(text), ok = ok_text }
	return "ok"
end

-- Steam and Paradox provider managers.
local logged_in = { steam = false, paradox = false }
local provider_managers = {}
for _, provider in ipairs({ "steam", "paradox" }) do
	provider_managers[provider] = {
		mods_data = {},
		IsLoggedIn = function() return logged_in[provider] end,
	}
end
function g_ModManager:GetProviderManager(provider) return provider_managers[provider] end

-- No Mods category yet: the module adds the game's own "ModOptions" category.
OptionsCategories = { { id = "Audio", display_name = "Audio" } }
assert(DAM_Lifecycle.ApplyModBehavior() == true, "lifecycle apply with the options UI failed")
local mods_category = OptionsCategories[2]
assert(mods_category and mods_category.id == "ModOptions" and mods_category.DisableAllModsCreated,
	"the missing Mods category was not created as the game's ModOptions category")
assert(mods_category.no_edit() == false, "the Mods category is hidden although this mod lists options in it")
assert(#OptionsObject.properties == 3, "the two options were not added to the options object")
assert(DAM_Options.ApplyModBehavior() == true and #OptionsObject.properties == 3 and #OptionsCategories == 2,
	"applying twice duplicated the options or the category")

-- Options: the category row reads MODS.
local options_list = new_list({ Mode = "options" })
local category_row = new_window("MenuEntrySmall", { context = mods_category, Text = "MOD OPTIONS" }, options_list)
OnMsg.XWindowRecreated(options_list)
assert(category_row.Text ~= "MOD OPTIONS", "the category row was not relabelled Mods")

-- Options > Mods: one entry, kept with the other mods' entries in alphabetical order.
local mods_list = new_list({ Mode = "mod_choice" })
local placeholder = new_window("XText", { Id = "idNoModsText", Visible = true, Dock = "top" }, mods_list)
new_window("MenuEntrySmall", { Text = Untranslated("Zeta Mod") }, mods_list)
new_window("MenuEntrySmall", { Text = Untranslated("Copy & Paste") }, mods_list)
OnMsg.XWindowRecreated(mods_list)
OnMsg.XWindowRecreated(mods_list)
local function entry_names(list)
	local names = {}
	for _, row in ipairs(list) do
		if row.class == "MenuEntrySmall" then names[#names + 1] = translate(row.Text) end
	end
	return table.concat(names, ",")
end
assert(entry_names(mods_list) == "Copy & Paste,Disable All Mods,Zeta Mod",
	"the Mods list is not alphabetical or the entry was duplicated: " .. entry_names(mods_list))
assert(placeholder.Visible == false, "\"Mod options are not yet available.\" is still shown")
-- Another mod adding its entry later is sorted in too.
new_window("MenuEntrySmall", { Text = Untranslated("Mute Notifications") }, mods_list)
mods_list:SortChildren()
assert(entry_names(mods_list) == "Copy & Paste,Disable All Mods,Mute Notifications,Zeta Mod",
	"a later entry was not sorted: " .. entry_names(mods_list))
local mods_entry = mods_list:ResolveId(DAM_Config.MODS_ENTRY_ID)
mods_entry:OnPress()
local page_param = dialog_modes[#dialog_modes].param
assert(dialog_modes[#dialog_modes].mode == "properties" and page_param.id == DAM_Config.OPTIONS_PAGE_ID,
	"the entry does not open the Disable All Mods page")

-- Options > Mods > Disable All Mods: Info, then the Steam and Paradox options with check boxes.
local page_list = open_properties_page(page_param)
OnMsg.XWindowRecreated(page_list)
OnMsg.XWindowRecreated(page_list)
local order = {}
for _, row in ipairs(page_list) do
	order[#order + 1] = row.class == "PropBool" and translate(row.prop_meta.name) or translate(row.Text)
end
assert(table.concat(order, " | ") == "Info | Unsubscribe mods from Steam | Unsubscribe mods from Paradox",
	"the page order is wrong: " .. table.concat(order, " | "))
local steam_row, paradox_row = page_list[2], page_list[3]
local steam_checkbox = steam_row:ResolveId(DAM_Config.CHECKBOX_ID)
assert(steam_checkbox and steam_checkbox.checked == false and steam_row.idOn.Visible == false and steam_row.idOff.Visible == false,
	"the option is not shown as an unchecked box")
assert(OptionsObject.properties[2].default == false and OptionsObject.properties[2].storage == "none",
	"the options must be off by default and never stored")
local count_checkboxes = 0
for _, child in ipairs(steam_row) do
	if child.Id == DAM_Config.CHECKBOX_ID then count_checkboxes = count_checkboxes + 1 end
end
assert(count_checkboxes == 1, "recreating the page added a second check box")

-- Info describes the mod.
page_list[1]:OnPress()
local info_param = dialog_modes[#dialog_modes].param
assert(dialog_modes[#dialog_modes].mode == "items", "Info does not open its page")
local info_list = new_list({ Mode = "items", mode_param = info_param })
OnMsg.XWindowRecreated(info_list)
local panel = info_list:ResolveId(DAM_Config.INFO_PANEL_ID)
assert(panel, "the Info page shows no description")
local info_text = {}
for _, line in ipairs(panel.idContent) do info_text[#info_text + 1] = translate(line.Text) end
info_text = table.concat(info_text, "\n")
assert(info_text:find("Disable All Mods turns every other mod off", 1, true)
	and info_text:find("Unsubscribe mods from Steam: after a warning", 1, true)
	and info_text:find("Unsubscribe mods from Paradox: after a warning", 1, true), "the Info text is incomplete")
assert(info_list.ShowPartialItems == true, "the Info panel may be cut off")
-- The game reuses the list for the next page: the Info settings are given back.
info_list.host = { Mode = "options" }
OnMsg.XWindowRecreated(info_list)
assert(info_list.ShowPartialItems == false and info_list.UniformRowHeight == true and info_list.MouseWheelStep == 10,
	"leaving Info did not restore the list")

-- Unsubscribing: Steam and Paradox mods that are not enabled.
local function unsubscribe_playset()
	mod_data = {}
	local list = {
		entry("Alpha", "local", "AppData/Mods/alpha/", true),
		entry("DisableAllMods", "local", "AppData/Mods/disable-all-mods/", true),
		entry("SteamOn", "steam", "5001", true),
		entry("SteamOff", "steam", "5002", false),
		entry("DisableAllMods", "steam", "5003", false),
		entry("SteamRemembered", "steam", "5004", false),
		entry("PdxOff", "paradox", "6001", false),
		entry("PdxOn", "paradox", "6002", true),
	}
	playset = setmetatable({ subscribed_mods = list }, ModManagerPlayset)
	g_ModManager.active_playset = playset
	g_ModManager.context = nil
	uninstall_queue = {}
	provider_managers.steam.mods_data = {}
	for _, id in ipairs({ "5001", "5002", "5003", "5004" }) do
		provider_managers.steam.mods_data[id] = mod_data["steam|" .. id]
	end
	-- Installed on Steam but not in the game's list; and one not installed.
	provider_managers.steam.mods_data["5009"] = add_mod("SteamOrphan", "steam", "5009")
	provider_managers.steam.mods_data["5010"] = add_mod("SteamBrowse", "steam", "5010")
	mod_data["steam|5010"].installed = false
	provider_managers.paradox.mods_data = { ["6001"] = mod_data["paradox|6001"], ["6002"] = mod_data["paradox|6002"] }
	-- A pending "Reenable previous mods" snapshot remembers SteamRemembered.
	CurrentModStorageTable = {}
	assert(DAM_State.CapturePreviousMods({ list[6] }) == true, "snapshot setup failed")
	questions, messages = {}, {}
end
local function queued_ids()
	local ids = {}
	for _, data in ipairs(uninstall_queue) do ids[#ids + 1] = data.provider .. ":" .. data.id end
	return table.concat(ids, ",")
end

-- Not connected: the warning asks to connect, nothing changes, the option turns off.
unsubscribe_playset()
steam_row:OnMouseButtonDown(nil, "L")
assert(#messages == 1 and messages[1].text == "Steam is not connected. Start Steam, sign in, and start the game from Steam to unsubscribe mods from Steam.",
	"no connect-to-Steam warning")
assert(messages[1].title == "Warning", "the connect warning has no Warning title")
assert(#questions == 0 and #uninstall_queue == 0 and #playset.subscribed_mods == 8, "unsubscribed while not connected")
assert(OptionsObj[DAM_Config.STEAM_UNSUBSCRIBE_OPTION] == false and steam_checkbox.checked == false,
	"the option stayed on after the connect warning")
paradox_row:OnMouseButtonDown(nil, "L")
assert(#messages == 2 and messages[2].text == "You are not signed in to your Paradox account. Sign in to Paradox to unsubscribe mods from Paradox.",
	"no connect-to-Paradox warning")

-- Connected, Cancel: nothing changes.
logged_in.steam = true
messages = {}
question_response = "cancel"
steam_row:OnMouseButtonDown(nil, "L")
assert(#questions == 1, "turning the option on did not warn")
assert(translate(questions[1].title) == "Warning" and translate(questions[1].ok) == "OK" and translate(questions[1].cancel) == "Cancel",
	"the warning does not offer OK and Cancel")
assert(questions[1].text == "Disable All Mods will connect to your Steam account and sync it with the game: every Steam mod that is not enabled in the game is unsubscribed (2 mods). Disable All Mods and the mods that Reenable previous mods will enable again are kept. Keep the game running until they leave the Mod Manager. This cannot be undone.",
	"the Steam warning is wrong: " .. questions[1].text)
assert(#uninstall_queue == 0 and #playset.subscribed_mods == 8, "Cancel still unsubscribed")
assert(OptionsObj[DAM_Config.STEAM_UNSUBSCRIBE_OPTION] == false and steam_checkbox.checked == false, "Cancel left the option on")

-- Connected, OK: every Steam mod that is not enabled is unsubscribed through the game's queue.
question_response = "ok"
steam_row:OnMouseButtonDown(nil, "L")
assert(queued_ids() == "steam:SteamOff,steam:SteamOrphan" or queued_ids() == "steam:SteamOrphan,steam:SteamOff",
	"wrong Steam uninstall queue: " .. queued_ids())
assert(subscribed_ids() == "Alpha,DisableAllMods,SteamOn,DisableAllMods,SteamRemembered,PdxOff,PdxOn",
	"wrong mods left the playset: " .. subscribed_ids())
assert(DAM_State.HasPreviousMods() == true and ids_of(DAM_State.GetPreviousMods()) == "SteamRemembered",
	"the snapshot lost its remembered mod")
assert(OptionsObj[DAM_Config.STEAM_UNSUBSCRIBE_OPTION] == false and steam_checkbox.checked == false,
	"the option stayed on after the unsubscription")
assert(DAM_ModControl.IsBusy() == false, "the unsubscription left the operation busy")

-- Again: the queued mods are not counted twice, so there is nothing left.
questions = {}
steam_row:OnMouseButtonDown(nil, "L")
assert(#questions == 0 and messages[#messages].text == "There are no Steam mods to unsubscribe.", "no-op unsubscribe did not inform")

-- Paradox works the same way and leaves Steam alone.
logged_in.paradox = true
questions = {}
paradox_row:OnMouseButtonDown(nil, "L")
assert(#questions == 1 and questions[1].text:find("your Paradox account", 1, true) and questions[1].text:find("(1 mod)", 1, true),
	"the Paradox warning is wrong: " .. tostring(questions[1] and questions[1].text))
assert(queued_ids():find("paradox:PdxOff", 1, true) and not queued_ids():find("PdxOn", 1, true),
	"wrong Paradox uninstall queue: " .. queued_ids())
assert(OptionsObj[DAM_Config.PARADOX_UNSUBSCRIBE_OPTION] == false, "the Paradox option stayed on")

-- Turning the option off does nothing.
questions, messages = {}, {}
OptionsObj[DAM_Config.STEAM_UNSUBSCRIBE_OPTION] = true
steam_row:OnMouseButtonDown(nil, "L")
assert(#questions == 0 and #messages == 0, "turning the option off ran the unsubscription")

-- German: the page follows the game's language.
TranslationTable = tables.German
assert(translate(steam_row.prop_meta.name) == "Mods auf Steam deabonnieren", "the option name is not translated")
TranslationTable = {}
question_response = "cancel"
logged_in.steam, logged_in.paradox = false, false

-- Removing the options restores every window and the category.
assert(DAM_Options.RestoreVanillaBehavior() == true, "options restore failed")
assert(#OptionsObject.properties == 1 and OptionsObject[DAM_Config.STEAM_UNSUBSCRIBE_OPTION] == nil,
	"restore left the options on the options object")
assert(#OptionsCategories == 1, "restore left the Mods category this mod created")
assert(mods_list:ResolveId(DAM_Config.MODS_ENTRY_ID) == nil and entry_names(mods_list) == "Copy & Paste,Mute Notifications,Zeta Mod",
	"restore left the entry: " .. entry_names(mods_list))
assert(rawget(mods_list, "SortChildren") ~= nil and mods_list.SortChildren ~= nil, "restore broke the list")
assert(page_list:ResolveId(DAM_Config.INFO_ENTRY_ID) == nil and #page_list == 0, "restore left page rows")
assert(category_row.Text == "MOD OPTIONS", "restore left the category label")
assert(DAM_Options.RestoreVanillaBehavior() == true, "repeated options restore failed")

-- A Mods category created by another mod is shared and kept.
local shared = { id = "Mods", display_name = "Mods", no_edit = true }
OptionsCategories = { { id = "Audio", display_name = "Audio" }, shared }
assert(DAM_Options.ApplyModBehavior() == true, "options apply with a shared category failed")
assert(#OptionsCategories == 2 and shared.no_edit ~= true and shared.no_edit() == false, "the shared Mods category was not used")
local shared_list = new_list({ Mode = "properties", mode_param = shared })
OnMsg.XWindowRecreated(shared_list)
assert(shared_list:ResolveId(DAM_Config.MODS_ENTRY_ID), "no entry in the shared Mods category")
assert(DAM_Options.RestoreVanillaBehavior() == true and shared.no_edit == true and #OptionsCategories == 2,
	"restore did not give the shared category back unchanged")
assert(DAM_Lifecycle.ApplyModBehavior() == true, "reapply after the options checks failed")
CurrentModStorageTable = {}

-- A pending snapshot for the unload checks below.
delete_playset()
assert(DAM_ModControl.Toggle() == true, "disable before unload did not complete")
assert(DAM_State.HasPreviousMods() == true, "disable before unload left no snapshot")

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
	"DAM_ModControl", "DAM_State", "DAM_Debug", "DAM_Text", "DAM_Config", "DAM_Options" }) do
	assert(_G[name] == nil, "unload left " .. name .. " behind")
end
reload_handler()
assert(ModManagerMainContent.Open == vanilla_open, "reload after unload reinstalled the wrapper")

assert(button_deletes >= 1, "live button was never deleted")
assert(mod_log_calls == 0, "publication workflow emitted diagnostic or audit log messages")

print("dam_unit_test: PASS")
