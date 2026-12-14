-- dam_state.lua
-- Owns the supported per-mod persistent snapshot of the previously enabled mods.
--
-- Schema 2 (game 1.2 playset mod manager) remembers each enabled playset entry
-- by its source: { id, provider, provider_id, title }. Schema 1 snapshots from
-- earlier versions remembered mod ids only; they are still read so a snapshot
-- taken before the update can be restored.

DAM_State = {}

local STORAGE_SCHEMA_VERSION = 2
local LEGACY_SCHEMA_VERSION = 1

local function copy_entry(source)
	if type(source) ~= "table" then
		return nil
	end
	local provider = source.provider
	local provider_id = source.provider_id
	if type(provider) ~= "string" or provider_id == nil then
		return nil
	end
	return {
		id = type(source.id) == "string" and source.id or nil,
		provider = provider,
		provider_id = provider_id,
		title = type(source.title) == "string" and source.title or nil,
	}
end

local function copy_entries(source)
	local result = {}
	if type(source) == "table" then
		for index = 1, #source do
			local entry = copy_entry(source[index])
			if entry then
				result[#result + 1] = entry
			end
		end
	end
	return result
end

local function copy_ids(source)
	local result = {}
	if type(source) == "table" then
		for index = 1, #source do
			if type(source[index]) == "string" then
				result[#result + 1] = source[index]
			end
		end
	end
	return result
end

local function copy_table(source)
	local result = {}
	if type(source) == "table" then
		for key, value in pairs(source) do
			result[key] = value
		end
	end
	return result
end

local function replace_table(target, source)
	for key in pairs(target) do
		target[key] = nil
	end
	for key, value in pairs(source) do
		target[key] = value
	end
end

local function storage()
	if type(CurrentModStorageTable) ~= "table" then
		DAM_Debug.Error("State", "Persistent storage table is unavailable", nil, "DEBUG_STATE")
		return nil
	end
	return CurrentModStorageTable
end

local function persist(operation)
	if type(WriteModPersistentStorageTable) ~= "function" then
		DAM_Debug.Error("State", "Persistent storage writer is unavailable", {
			operation = operation,
		}, "DEBUG_STATE")
		return false, "WriteModPersistentStorageTable is unavailable"
	end

	local err = WriteModPersistentStorageTable()
	if err then
		DAM_Debug.Error("State", "Persistent state write failed", {
			error = err,
			operation = operation,
		}, "DEBUG_STATE")
		return false, err
	end
	return true
end

function DAM_State.HasPreviousMods()
	local data = storage()
	if data == nil or data.restore_available ~= true then
		return false
	end
	if data.schema_version == STORAGE_SCHEMA_VERSION then
		return type(data.previous_entries) == "table"
	end
	if data.schema_version == LEGACY_SCHEMA_VERSION then
		return type(data.previous_load_order) == "table"
	end
	return false
end

-- Returns the remembered playset entries (schema 2) and the remembered ids of a
-- legacy schema 1 snapshot; one of the two lists is always empty.
function DAM_State.GetPreviousMods()
	if DAM_State.HasPreviousMods() ~= true then
		return {}, {}
	end
	local data = CurrentModStorageTable
	if data.schema_version == STORAGE_SCHEMA_VERSION then
		return copy_entries(data.previous_entries), {}
	end
	return {}, copy_ids(data.previous_load_order)
end

function DAM_State.CapturePreviousMods(entries)
	local data = storage()
	if data == nil then
		return false, "persistent storage is unavailable"
	end

	local old_data = copy_table(data)
	replace_table(data, {
		schema_version = STORAGE_SCHEMA_VERSION,
		restore_available = true,
		previous_entries = copy_entries(entries),
	})

	local ok, err = persist("capture_previous_mods")
	if ok ~= true then
		replace_table(data, old_data)
		return false, err
	end

	DAM_Debug.Info("State", "Captured previously enabled mods", {
		count = #data.previous_entries,
		schema_version = STORAGE_SCHEMA_VERSION,
	}, "DEBUG_STATE")
	return true
end

function DAM_State.ClearPreviousMods()
	local data = storage()
	if data == nil then
		return false, "persistent storage is unavailable"
	end

	local old_data = copy_table(data)
	replace_table(data, {})

	local ok, err = persist("clear_previous_mods")
	if ok ~= true then
		replace_table(data, old_data)
		return false, err
	end

	DAM_Debug.Info("State", "Cleared previously enabled mods", nil, "DEBUG_STATE")
	return true
end

function DAM_State.GetButtonText()
	if DAM_State.HasPreviousMods() == true then
		return DAM_Text.Get("reenable_previous")
	end
	return DAM_Text.Get("disable_all")
end
