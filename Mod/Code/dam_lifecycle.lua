-- dam_lifecycle.lua
-- Idempotent high-level apply/restore lifecycle.

DAM_Lifecycle = {}

local MOD_ID = DAM_Config.MOD_ID
local applied = false
local unloaded = false

-- More than one installed copy of this mod (for example a Steam or Paradox
-- subscription next to a local copy) can be loaded at the same time under the
-- same id. Mod code writes its globals into the one shared global table and
-- ModsLoadCode runs the copies in ModsLoaded order, so the copy loaded last
-- owns every DAM_* global. Only that copy acts: the others install nothing and
-- ignore the ModsReloaded and ModUnloadLua messages, which every copy receives.
-- CurrentModDef is set per copy, in each copy's own mod environment.
local function resolve_active_copy()
	local last_copy = nil
	local copies = 0
	for _, mod_def in ipairs(ModsLoaded) do
		if mod_def.id == MOD_ID then
			last_copy = mod_def
			copies = copies + 1
		end
	end
	if last_copy == nil then
		DAM_Debug.Warn("Lifecycle", "This copy is not in ModsLoaded; acting as the only copy", {
			mod_id = MOD_ID,
		}, "DEBUG_LOGS")
		return true, copies
	end
	return last_copy == CurrentModDef, copies
end

local is_active_copy, loaded_copies = resolve_active_copy()
DAM_Debug.Info("Lifecycle", "Resolved the active loaded copy", {
	is_active_copy = is_active_copy,
	loaded_copies = loaded_copies,
	source = type(CurrentModDef) == "table" and tostring(CurrentModDef.source) or "unknown",
}, "DEBUG_LOGS")

local function restore_subsystem(callback)
	local ok, result = pcall(callback)
	return ok == true and result == true
end

function DAM_Lifecycle.ApplyModBehavior()
	if is_active_copy ~= true then
		DAM_Debug.Info("Lifecycle", "Apply skipped", {
			reason = "another_loaded_copy_is_active",
			loaded_copies = loaded_copies,
		}, "DEBUG_LOGS")
		return false
	end

	local guard_applied = DAM_DisableGuard.ApplyModBehavior()
	if guard_applied ~= true then
		return false
	end

	local ui_applied = DAM_UI.ApplyModBehavior()
	if ui_applied ~= true then
		DAM_DisableGuard.RestoreVanillaBehavior()
		return false
	end

	local was_applied = applied
	applied = true
	if was_applied ~= true then
		DAM_Debug.Info("Lifecycle", "Applied mod behavior", {
			control_enabled = DAM_Config.ENABLE_MOD_CONTROL,
			ui_enabled = DAM_Config.ENABLE_INSTALLED_MODS_BUTTON,
		}, "DEBUG_LOGS")
	else
		DAM_Debug.Info(
			"Lifecycle",
			"Revalidated mod behavior after game lifecycle event",
			nil,
			"DEBUG_LOGS"
		)
	end
	return true
end

-- Removes the button and both wrappers. The playset is left as the game last
-- applied it: by unload time the Mod Manager has already applied the selection
-- the player closed it with, and a pending snapshot stays stored for the next
-- time this mod is enabled.
function DAM_Lifecycle.RestoreVanillaBehavior()
	local ui_restored = restore_subsystem(DAM_UI.RestoreVanillaBehavior)
	local guard_restored = restore_subsystem(DAM_DisableGuard.RestoreVanillaBehavior)
	applied = false
	DAM_Debug.Info("Lifecycle", "Restored vanilla Mod Manager behavior", {
		guard_restored = guard_restored,
		ui_restored = ui_restored,
	}, "DEBUG_LOGS")
	return ui_restored == true and guard_restored == true
end

-- The handlers of an inactive copy return without touching any DAM_* global:
-- the active copy may already have cleared them.
function OnMsg.ModsReloaded()
	if is_active_copy == true and unloaded ~= true then
		DAM_Lifecycle.ApplyModBehavior()
	end
end

function OnMsg.ModUnloadLua(mod_id)
	if mod_id ~= MOD_ID or is_active_copy ~= true or unloaded == true then
		return
	end
	-- A copy from version 20 or earlier knows nothing of the active copy and
	-- tears the shared globals down from its own handler. Loaded before this
	-- copy, its handler runs first and leaves nothing to restore here. In the
	-- mod environment _G is the copy's own environment and rawget reads
	-- through it to the shared globals (Mod.lua safe_rawget), without the
	-- undefined-global assert.
	if rawget(_G, "DAM_Lifecycle") == nil then
		unloaded = true
		return
	end

	unloaded = true
	DAM_Lifecycle.RestoreVanillaBehavior()

	DAM_Main = nil
	DAM_Lifecycle = nil
	DAM_DisableGuard = nil
	DAM_UI = nil
	DAM_ModControl = nil
	DAM_State = nil
	DAM_Debug = nil
	DAM_Text = nil
	DAM_Config = nil
end
