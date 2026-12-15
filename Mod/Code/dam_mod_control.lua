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
local confirming_delete = false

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
	return operation_running == true or confirming_delete == true
end

function DAM_ModControl.Toggle()
	if DAM_Config.ENABLE_MOD_CONTROL ~= true then
		DAM_Debug.Warn("Control", "Toggle ignored because mod control is disabled", nil, "DEBUG_CONTROL")
		return false
	end
	if confirming_delete == true then
		DAM_Debug.Warn("Control", "Toggle ignored while the delete warning is open", nil, "DEBUG_CONTROL")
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

-- Delete all mods ------------------------------------------------------------
--
-- Each mod is removed exactly as the game's own per-mod button removes it
-- (ModManagerButtonSubscribeBase): the mod is disabled first, then a Steam or
-- Paradox mod is unsubscribed and a local mod is deleted from disk. The game's
-- mod manager queue performs the uninstall (ModManager:QueueUninstall). Every
-- source of this mod is kept, and so are developer mods, which the game's
-- button cannot delete either.

local function validate_delete_runtime()
	local missing = {}
	for _, method in ipairs({ "GetModData", "UnsubscribeMod", "QueueUninstall", "IsUninstallQueued" }) do
		if type(g_ModManager[method]) ~= "function" then
			missing[#missing + 1] = "g_ModManager:" .. method
		end
	end
	if type(CreateRealTimeThread) ~= "function" then
		missing[#missing + 1] = "CreateRealTimeThread"
	end
	if type(WaitDialog) ~= "function" then
		missing[#missing + 1] = "WaitDialog"
	end
	if type(T) ~= "function" then
		missing[#missing + 1] = "T"
	end
	if #missing > 0 then
		DAM_Debug.Error("Control", "Delete runtime API is unavailable", {
			missing = table.concat(missing, ", "),
		}, "DEBUG_CONTROL")
		return false
	end
	return true
end

local function source_key(provider, provider_id)
	return tostring(provider) .. "\0" .. tostring(provider_id)
end

-- Returns the mods to remove, each with the action the game's own button runs
-- for it, and the number of other mods that have to stay.
local function collect_delete_targets(playset)
	local targets = {}
	local kept_count = 0
	for _, entry in ipairs(playset.subscribed_mods) do
		local mod_data = g_ModManager:GetModData(entry.provider, entry.provider_id)
		local local_data, provider_data
		if mod_data then
			local_data, provider_data = GetLocalAndProvider(mod_data)
		end
		local mod_id = entry.id or (local_data and local_data.id)
		if mod_id == DAM_Config.MOD_ID then
			-- This mod stays, from every source.
		elseif mod_data ~= nil and g_ModManager:IsUninstallQueued(mod_data) then
			-- Already being deleted by an earlier press; the game removes it shortly.
		elseif mod_data == nil then
			kept_count = kept_count + 1
			DAM_Debug.Warn("Control", "Subscribed mod has no mod data and is kept", {
				mod_id = mod_id,
				provider = entry.provider,
			}, "DEBUG_CONTROL")
		elseif provider_data then
			targets[#targets + 1] = { entry = entry, action = "unsubscribe", mod_data = provider_data }
		elseif local_data and local_data:GetSource() ~= "developer" then
			targets[#targets + 1] = { entry = entry, action = "delete", mod_data = local_data }
		else
			kept_count = kept_count + 1
			DAM_Debug.Info("Control", "Developer mod is kept", { mod_id = mod_id }, "DEBUG_CONTROL")
		end
	end
	return targets, kept_count
end

-- Removes deleted mods from a pending "Reenable previous mods" snapshot.
local function prune_previous_mods(playset, removed_sources, removed_ids)
	if DAM_State.HasPreviousMods() ~= true then
		return true
	end
	local remembered, legacy_ids = DAM_State.GetPreviousMods()
	local remaining = {}
	for _, remembered_entry in ipairs(remembered) do
		if not removed_sources[source_key(remembered_entry.provider, remembered_entry.provider_id)] then
			remaining[#remaining + 1] = remembered_entry
		end
	end
	for _, mod_id in ipairs(legacy_ids) do
		local entry = mod_id ~= DAM_Config.MOD_ID and not removed_ids[mod_id] and find_entry_for_id(playset, mod_id)
		if entry then
			remaining[#remaining + 1] = entry
		end
	end
	if #remaining == 0 then
		return DAM_State.ClearPreviousMods()
	end
	if #legacy_ids == 0 and #remaining == #remembered then
		return true
	end
	return DAM_State.CapturePreviousMods(remaining)
end

local function delete_all_other_mods(playset)
	if playset ~= g_ModManager.active_playset then
		-- QueueUninstall checks the enabled state in the active playset.
		return false, "the Mod Manager is not editing the active playset"
	end
	local targets, kept_count = collect_delete_targets(playset)

	local failed_count = 0
	for _, target in ipairs(targets) do
		if set_entry_enabled(playset, target.entry, false) ~= true then
			target.failed = true
			failed_count = failed_count + 1
		end
	end

	local removed_sources, removed_ids = {}, {}
	local unsubscribed_count, deleted_count = 0, 0
	for _, target in ipairs(targets) do
		if not target.failed then
			local data = target.mod_data
			if target.action == "unsubscribe" then
				g_ModManager:UnsubscribeMod(data)
				unsubscribed_count = unsubscribed_count + 1
			else
				deleted_count = deleted_count + 1
			end
			-- An unsubscribed mod that is installed is uninstalled by the queue,
			-- as the game does for every installed mod that is not subscribed.
			if data:IsInstalled() and not g_ModManager:IsUninstallQueued(data) then
				g_ModManager:QueueUninstall(data)
			end
			ObjModified(data)
			removed_sources[source_key(target.entry.provider, target.entry.provider_id)] = true
			if target.entry.id then
				removed_ids[target.entry.id] = true
			end
		end
	end

	local pruned, prune_err = prune_previous_mods(playset, removed_sources, removed_ids)

	DAM_Debug.Info("Control", "Deleted all other mods", {
		deleted_count = deleted_count,
		failed_count = failed_count,
		kept_count = kept_count,
		unsubscribed_count = unsubscribed_count,
	}, "DEBUG_CONTROL")
	if failed_count > 0 then
		return false, string.format("%d mods could not be disabled and were kept", failed_count)
	end
	if pruned ~= true then
		return false, prune_err
	end
	return true
end

local function prompt_text(count)
	return DAM_Text.Get("delete_warning", { mods = DAM_Text.ModCount(count) })
end

-- Asks for confirmation with the game's own prompt, then deletes. parent is the
-- Mod Manager dialog. Returns true when the prompt was started.
function DAM_ModControl.DeleteAll(parent)
	if DAM_Config.ENABLE_MOD_CONTROL ~= true or DAM_Config.ENABLE_DELETE_ALL_BUTTON ~= true then
		DAM_Debug.Warn("Control", "Delete ignored because it is disabled", nil, "DEBUG_CONTROL")
		return false
	end
	if DAM_ModControl.IsBusy() then
		DAM_Debug.Warn("Control", "Delete ignored because another operation is running", nil, "DEBUG_CONTROL")
		return false
	end
	if validate_runtime() ~= true or validate_delete_runtime() ~= true then
		return false
	end

	local count = #collect_delete_targets(edited_playset())
	local prompt
	if count == 0 then
		prompt = {
			title = DAM_Text.Get("delete_nothing_title"),
			text = DAM_Text.Get("delete_nothing"),
			ok_text = DAM_Text.Get("ok"),
		}
	else
		prompt = {
			title = DAM_Text.Get("warning"),
			text = prompt_text(count),
			ok_text = DAM_Text.Get("ok"),
			cancel_text = DAM_Text.Get("cancel"),
			-- The colors of the game's own "Delete Mod?" prompt (PrerequisiteDeleteConfirmed).
			ok_color = RGBA(242, 23, 72, 255),
			ok_rollover_color = RGBA(252, 91, 121, 255),
		}
	end

	confirming_delete = true
	refresh_ui()
	CreateRealTimeThread(function()
		local ok, response = pcall(WaitDialog, "ModManagerPromptQuestion", parent, prompt)
		confirming_delete = false
		if ok ~= true then
			DAM_Debug.Error("Control", "Delete confirmation failed", { error = response }, "DEBUG_CONTROL")
			refresh_ui()
			return
		end
		if count == 0 or response ~= "ok" then
			refresh_ui()
			return
		end
		run_operation("delete_all", function()
			return delete_all_other_mods(edited_playset())
		end)
	end)
	return true
end

-- Unsubscribe mods from Steam or Paradox ----------------------------------------
--
-- Unsubscribes every mod of one provider (Steam or Paradox) that is not enabled
-- in the game. Mods cannot call the Steam or Paradox APIs: the game hides every
-- Steam*, OnSteam*, AsyncSteam*, Pdx* and AsyncPdx* global from them
-- (ModBlacklistPrefixes in SteamMods.lua and ParadoxMods.lua). Each mod is
-- unsubscribed the way the game's own Unsubscribe button does it:
-- ModManager:UnsubscribeMod removes it from the playset, and the game's uninstall
-- queue (ModManager:QueueUninstall) unsubscribes the account, one mod at a time
-- in the background (SteamModData:AsyncUninstall calls
-- AsyncSteamWorkshopUnsubscribeItem, ParadoxModData:AsyncUninstall
-- AsyncPdxUnsubscribeMods). Installed subscriptions the playset does not list are
-- included. Every source of this mod is kept, and so are the mods a pending
-- "Reenable previous mods" snapshot will enable again.

local UNSUBSCRIBE_PROVIDERS = { steam = true, paradox = true }

local function provider_manager(provider)
	if UNSUBSCRIBE_PROVIDERS[provider] ~= true or type(g_ModManager) ~= "table"
		or type(g_ModManager.GetProviderManager) ~= "function"
	then
		return nil
	end
	local manager = g_ModManager:GetProviderManager(provider)
	if type(manager) ~= "table" then
		return nil
	end
	return manager
end

function DAM_ModControl.IsProviderConnected(provider)
	local manager = provider_manager(provider)
	local connected = manager ~= nil and type(manager.IsLoggedIn) == "function" and manager:IsLoggedIn() and true or false
	DAM_Debug.Info("Control", "Provider connection checked", {
		connected = connected,
		manager_available = manager ~= nil,
		provider = provider,
	}, "DEBUG_CONTROL")
	return connected
end

local function validate_unsubscribe_runtime(provider)
	local missing = {}
	if provider_manager(provider) == nil then
		missing[#missing + 1] = "g_ModManager:GetProviderManager(" .. tostring(provider) .. ")"
	end
	for _, method in ipairs({ "GetModData", "UnsubscribeMod", "QueueUninstall", "IsUninstallQueued" }) do
		if type(g_ModManager) ~= "table" or type(g_ModManager[method]) ~= "function" then
			missing[#missing + 1] = "g_ModManager:" .. method
		end
	end
	if type(GetLocalAndProvider) ~= "function" then
		missing[#missing + 1] = "GetLocalAndProvider"
	end
	if #missing > 0 then
		DAM_Debug.Error("Control", "Unsubscribe runtime API is unavailable", {
			missing = table.concat(missing, ", "),
			provider = provider,
		}, "DEBUG_CONTROL")
		return false
	end
	return true
end

-- The playset the unsubscription edits. Outside the Mod Manager it is the active
-- playset; an open Mod Manager editing another playset is refused, because
-- QueueUninstall checks the enabled state in the active playset.
local function unsubscribe_playset()
	local manager = g_ModManager
	local playset = manager.active_playset
	if type(playset) ~= "table" or type(playset.subscribed_mods) ~= "table" then
		return nil, "the active playset is unavailable"
	end
	local context = manager.context
	if context and context.edited_playset and context.edited_playset ~= playset then
		return nil, "the Mod Manager is not editing the active playset"
	end
	return playset
end

-- Sources and ids a pending "Reenable previous mods" snapshot will enable again.
local function snapshot_keeps()
	local sources, ids = {}, {}
	if DAM_State.HasPreviousMods() == true then
		local remembered, legacy_ids = DAM_State.GetPreviousMods()
		for _, remembered_entry in ipairs(remembered) do
			sources[source_key(remembered_entry.provider, remembered_entry.provider_id)] = true
		end
		for _, mod_id in ipairs(legacy_ids) do
			ids[mod_id] = true
		end
	end
	return sources, ids
end

-- Returns the provider's mods to unsubscribe and the number of disabled ones kept.
local function collect_unsubscribe_targets(playset, provider)
	local keep_sources, keep_ids = snapshot_keeps()
	local targets, listed = {}, {}
	local kept_count = 0

	local function consider(mod_data, mod_id, key)
		if mod_id == DAM_Config.MOD_ID or keep_sources[key] or (mod_id ~= nil and keep_ids[mod_id]) then
			kept_count = kept_count + 1
		elseif not g_ModManager:IsUninstallQueued(mod_data) then
			targets[#targets + 1] = { mod_data = mod_data, mod_id = mod_id }
		end
	end

	for _, entry in ipairs(playset.subscribed_mods) do
		if entry.provider == provider then
			local key = source_key(entry.provider, entry.provider_id)
			listed[key] = true
			if not entry.is_enabled then
				local mod_data = g_ModManager:GetModData(entry.provider, entry.provider_id)
				local local_data = mod_data and GetLocalAndProvider(mod_data)
				local mod_id = entry.id or (local_data and local_data.id)
				if mod_data == nil then
					kept_count = kept_count + 1
					DAM_Debug.Warn("Control", "Subscribed mod has no mod data and is kept", {
						mod_id = mod_id,
						provider = provider,
					}, "DEBUG_CONTROL")
				else
					consider(mod_data, mod_id, key)
				end
			end
		end
	end

	-- Installed subscriptions the playset does not list are not in the game either.
	for _, mod_data in pairs(provider_manager(provider).mods_data or {}) do
		local key = source_key(provider, mod_data:GetProviderId())
		if not listed[key] and mod_data:IsInstalled() then
			local local_data = GetLocalAndProvider(mod_data)
			consider(mod_data, local_data and local_data.id, key)
		end
	end
	return targets, kept_count
end

-- Returns how many mods of the provider would be unsubscribed now, or nil and
-- the reason it cannot be counted.
function DAM_ModControl.CountProviderUnsubscribeTargets(provider)
	if validate_unsubscribe_runtime(provider) ~= true then
		return nil, "unsubscribe runtime API is unavailable"
	end
	local playset, err = unsubscribe_playset()
	if playset == nil then
		return nil, err
	end
	local targets = collect_unsubscribe_targets(playset, provider)
	return #targets
end

local function unsubscribe_provider_mods(provider)
	local playset, err = unsubscribe_playset()
	if playset == nil then
		return false, err
	end
	local targets, kept_count = collect_unsubscribe_targets(playset, provider)
	local queued_count, playset_only_count = 0, 0
	for _, target in ipairs(targets) do
		local data = target.mod_data
		g_ModManager:UnsubscribeMod(data)
		if data:IsInstalled() and not g_ModManager:IsUninstallQueued(data) then
			g_ModManager:QueueUninstall(data)
			queued_count = queued_count + 1
		else
			-- Not on disk: it only leaves the playset. For Paradox the game's account
			-- sync then unsubscribes it at the next sign-in, the playset being newer.
			playset_only_count = playset_only_count + 1
			DAM_Debug.Warn("Control", "Subscribed mod is not installed and only left the playset", {
				mod_id = target.mod_id,
				provider = provider,
			}, "DEBUG_CONTROL")
		end
		ObjModified(data)
	end
	DAM_Debug.Info("Control", "Unsubscribed provider mods that are not enabled", {
		kept_count = kept_count,
		playset_only_count = playset_only_count,
		provider = provider,
		queued_count = queued_count,
		target_count = #targets,
	}, "DEBUG_CONTROL")
	return true
end

-- Unsubscribes every mod of the provider that is not enabled in the game. The
-- caller has checked the connection and asked for confirmation.
function DAM_ModControl.UnsubscribeProviderMods(provider)
	if DAM_Config.ENABLE_MOD_CONTROL ~= true then
		DAM_Debug.Warn("Control", "Unsubscribe ignored because mod control is disabled", nil, "DEBUG_CONTROL")
		return false
	end
	if DAM_ModControl.IsBusy() then
		DAM_Debug.Warn("Control", "Unsubscribe ignored because another operation is running", {
			provider = provider,
		}, "DEBUG_CONTROL")
		return false
	end
	if validate_unsubscribe_runtime(provider) ~= true then
		return false
	end
	return run_operation("unsubscribe_" .. provider, function()
		return unsubscribe_provider_mods(provider)
	end)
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
