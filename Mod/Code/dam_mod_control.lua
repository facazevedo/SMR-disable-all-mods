-- dam_mod_control.lua
-- Captures, disables, and restores the enabled entries of the game's mod
-- playset (Surviving Mars Relaunched 1.2 mod manager).
--
-- The Mod Manager dialog edits g_ModManager.active_playset in place
-- (ModManagerContext.edited_playset). Entries change through the playset's own
-- SetEntryEnabled, which stamps the change time for synced providers such as
-- Paradox. When the dialog closes, the game's ModManager:AsyncApplyPlayset
-- pushes the change to synced providers, saves the account, and reloads mods.
-- AccountStorage and SaveAccountStorage are unavailable to mod sandboxes and
-- are not used.

DAM_ModControl = {}

local operation_running = false

local function validate_runtime()
	local missing = {}
	local manager = g_ModManager
	if type(manager) ~= "table" then
		missing[#missing + 1] = "g_ModManager"
	elseif type(manager.active_playset) ~= "table" then
		missing[#missing + 1] = "g_ModManager.active_playset"
	end
	if type(ModManagerPlayset) ~= "table" then
		missing[#missing + 1] = "ModManagerPlayset"
	else
		for _, method in ipairs({ "SetEntryEnabled", "FindModEntry", "FindEnabledEntry" }) do
			if type(ModManagerPlayset[method]) ~= "function" then
				missing[#missing + 1] = "ModManagerPlayset:" .. method
			end
		end
	end
	if type(GetLocalAndProvider) ~= "function" then
		missing[#missing + 1] = "GetLocalAndProvider"
	end

	local available = #missing == 0
	DAM_Debug.Info("Control", "Runtime API availability checked", {
		available = available,
		missing_count = #missing,
	}, "DEBUG_CONTROL")
	if available ~= true then
		DAM_Debug.Error("Control", "Required runtime API is unavailable", {
			missing = table.concat(missing, ", "),
		}, "DEBUG_CONTROL")
	end
	return available
end

-- The playset the Mod Manager edits; outside the dialog, the active playset.
local function edited_playset()
	local manager = g_ModManager
	local context = manager.context
	return context and context.edited_playset or manager.active_playset
end

local function notify_entry(entry)
	local mod_data = g_ModManager:GetModData(entry.provider, entry.provider_id)
	if mod_data then
		ObjModified(mod_data)
		if mod_data.linked_provider_data then
			ObjModified(mod_data.linked_provider_data)
		end
	end
end

local function is_self(entry)
	return entry.id == DAM_Config.MOD_ID
end

local function set_entry_enabled(playset, entry, enabled)
	if (entry.is_enabled or false) == enabled then
		return true
	end
	playset:SetEntryEnabled(entry, enabled)
	notify_entry(entry)
	return (entry.is_enabled or false) == enabled
end

local function enabled_entries(playset)
	local result = {}
	for _, entry in ipairs(playset.subscribed_mods) do
		if entry.is_enabled then
			result[#result + 1] = entry
		end
	end
	return result
end

local function refresh_ui()
	if DAM_UI and type(DAM_UI.RefreshButtons) == "function" then
		DAM_UI.RefreshButtons()
	end
end

local function disable_all_other_mods()
	local playset = edited_playset()
	local remembered = {}
	for _, entry in ipairs(enabled_entries(playset)) do
		if not is_self(entry) then
			remembered[#remembered + 1] = entry
		end
	end

	local captured, capture_err = DAM_State.CapturePreviousMods(remembered)
	if captured ~= true then
		return false, capture_err
	end

	local disabled_count = 0
	for _, entry in ipairs(remembered) do
		if set_entry_enabled(playset, entry, false) == true then
			disabled_count = disabled_count + 1
		end
	end

	DAM_Debug.Info("Control", "Disabled enabled mods and preserved this mod", {
		disabled_count = disabled_count,
		remembered_count = #remembered,
		self_mod_id = DAM_Config.MOD_ID,
	}, "DEBUG_CONTROL")
	return true
end

-- A legacy snapshot names mod ids only: pick the subscribed entry the game
-- can load for that id, else the first subscribed entry with that id.
local function find_entry_for_id(playset, mod_id)
	local fallback
	for _, entry in ipairs(playset.subscribed_mods) do
		if entry.id == mod_id then
			local mod_data = g_ModManager:GetModData(entry.provider, entry.provider_id)
			if mod_data and GetLocalAndProvider(mod_data) then
				return entry
			end
			fallback = fallback or entry
		end
	end
	return fallback
end

local function resolve_restore_targets(playset)
	local remembered, legacy_ids = DAM_State.GetPreviousMods()
	local targets = {}
	local missing_count = 0
	for _, remembered_entry in ipairs(remembered) do
		local entry = playset:FindModEntry(remembered_entry)
		if entry then
			targets[#targets + 1] = entry
		else
			missing_count = missing_count + 1
			DAM_Debug.Warn("Control", "Remembered mod is no longer subscribed", {
				mod_id = remembered_entry.id,
				provider = remembered_entry.provider,
				title = remembered_entry.title,
			}, "DEBUG_CONTROL")
		end
	end
	for _, mod_id in ipairs(legacy_ids) do
		local entry = mod_id ~= DAM_Config.MOD_ID and find_entry_for_id(playset, mod_id)
		if entry then
			targets[#targets + 1] = entry
		elseif mod_id ~= DAM_Config.MOD_ID then
			missing_count = missing_count + 1
			DAM_Debug.Warn("Control", "Remembered legacy mod id is no longer subscribed", {
				mod_id = mod_id,
			}, "DEBUG_CONTROL")
		end
	end
	return targets, missing_count
end

-- Enables the remembered entries in place of the current selection. This mod's
-- own entry is left as it is: kept enabled from the button, and disabled by the
-- game when the player turned this mod off (see dam_disable_guard.lua).
local function restore_previous_mods_impl(playset)
	local targets, missing_count = resolve_restore_targets(playset)

	local failed_count = 0
	for _, entry in ipairs(enabled_entries(playset)) do
		if not is_self(entry) and set_entry_enabled(playset, entry, false) ~= true then
			failed_count = failed_count + 1
		end
	end

	local restored_count = 0
	local conflict_count = 0
	for _, entry in ipairs(targets) do
		if not is_self(entry) then
			-- Never enable two sources of the same mod id at once.
			local conflict = entry.id and not entry.is_enabled and playset:FindEnabledEntry(entry.id)
			if conflict then
				conflict_count = conflict_count + 1
				DAM_Debug.Warn("Control", "Skipped a second source of an enabled mod", {
					mod_id = entry.id,
					provider = entry.provider,
				}, "DEBUG_CONTROL")
			elseif set_entry_enabled(playset, entry, true) == true then
				restored_count = restored_count + 1
			else
				failed_count = failed_count + 1
			end
		end
	end

	if failed_count > 0 then
		return false, string.format("%d mod state changes failed", failed_count)
	end

	local cleared, clear_err = DAM_State.ClearPreviousMods()
	if cleared ~= true then
		return false, clear_err
	end

	DAM_Debug.Info("Control", "Restored previously enabled mods", {
		conflict_count = conflict_count,
		missing_count = missing_count,
		restored_count = restored_count,
		target_count = #targets,
	}, "DEBUG_CONTROL")
	return true
end

local function run_operation(name, callback)
	if operation_running == true then
		DAM_Debug.Warn("Control", "Operation ignored because another is running", {
			operation = name,
		}, "DEBUG_CONTROL")
		return false, "an operation is already running"
	end
	operation_running = true
	local ok, result, err = pcall(callback)
	operation_running = false
	refresh_ui()

	if ok ~= true then
		DAM_Debug.Error("Control", "Operation raised an engine error", {
			error = result,
			operation = name,
		}, "DEBUG_CONTROL")
		return false, result
	end
	if result ~= true then
		DAM_Debug.Error("Control", "Operation did not complete", {
			error = err,
			operation = name,
		}, "DEBUG_CONTROL")
	end
	return result, err
end

function DAM_ModControl.IsBusy()
	return operation_running == true
end

function DAM_ModControl.Toggle()
	if DAM_Config.ENABLE_MOD_CONTROL ~= true then
		DAM_Debug.Warn("Control", "Toggle ignored because mod control is disabled", nil, "DEBUG_CONTROL")
		return false
	end
	if validate_runtime() ~= true then
		return false
	end

	if DAM_State.HasPreviousMods() == true then
		return run_operation("restore", function()
			return restore_previous_mods_impl(edited_playset())
		end)
	end
	return run_operation("disable", disable_all_other_mods)
end

function DAM_ModControl.ValidateRuntime()
	return validate_runtime()
end

-- Called by the disable guard just before the game disables this mod in the
-- given playset: re-enable the remembered mods so they are not left disabled.
function DAM_ModControl.RestoreForModDisable(playset)
	if DAM_State.HasPreviousMods() ~= true then
		return true
	end
	if validate_runtime() ~= true then
		return false
	end
	return run_operation("restore_for_self_disable", function()
		return restore_previous_mods_impl(playset)
	end)
end
