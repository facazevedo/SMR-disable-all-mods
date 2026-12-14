-- dam_disable_guard.lua
-- Restores the remembered mods when the player disables this mod while a
-- snapshot is pending.
--
-- In the 1.2 Mod Manager, the Enable toggle disables a mod through
-- ModManagerPlayset:AsyncDisableMod(mod_data, dialog), which also disables
-- the mods that depend on it. The wrapper re-enables the remembered mods in
-- the same playset first, so closing the Mod Manager applies both changes
-- together. The mod is unloaded later, when the game reloads mods.

DAM_DisableGuard = {}

local MOD_ID = DAM_Config.MOD_ID
local original_disable = false
local disable_wrapper = false

local function is_this_mod(mod_data)
	if type(mod_data) ~= "table" or type(mod_data.GetProvider) ~= "function" then
		return false
	end
	local local_data = GetLocalAndProvider(mod_data)
	return local_data ~= nil and local_data.id == MOD_ID
end

function DAM_DisableGuard.ApplyModBehavior()
	if disable_wrapper and ModManagerPlayset and ModManagerPlayset.AsyncDisableMod == disable_wrapper then
		return true
	end
	if type(ModManagerPlayset) ~= "table"
		or type(ModManagerPlayset.AsyncDisableMod) ~= "function"
		or type(GetLocalAndProvider) ~= "function"
	then
		DAM_Debug.Warn("Guard", "Playset disable method is unavailable", nil, "DEBUG_CONTROL")
		return false
	end

	local captured_disable = ModManagerPlayset.AsyncDisableMod
	original_disable = captured_disable
	disable_wrapper = function(playset, mod_data, ...)
		if is_this_mod(mod_data) then
			local restored, err = DAM_ModControl.RestoreForModDisable(playset)
			if restored ~= true then
				DAM_Debug.Error("Guard", "Remembered mods were not restored before self-disable", {
					error = err,
				}, "DEBUG_CONTROL")
			end
		end
		return captured_disable(playset, mod_data, ...)
	end
	ModManagerPlayset.AsyncDisableMod = disable_wrapper
	return true
end

function DAM_DisableGuard.RestoreVanillaBehavior()
	if disable_wrapper and type(ModManagerPlayset) == "table"
		and ModManagerPlayset.AsyncDisableMod == disable_wrapper
	then
		ModManagerPlayset.AsyncDisableMod = original_disable
	end
	original_disable = false
	disable_wrapper = false
	return true
end
