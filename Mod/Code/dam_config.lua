-- dam_config.lua
-- Central configuration and explicit feature/debug flags.

DAM_Config = {
	MOD_ID = "DisableAllMods",
	MOD_DISPLAY_NAME = "Disable All Mods",

	ENABLE_MOD_CONTROL = true,
	ENABLE_INSTALLED_MODS_BUTTON = true,
	ENABLE_DELETE_ALL_BUTTON = true,

	-- Publication defaults: all diagnostic and operation-audit output is silent.
	DEBUG_LOGS = false,
	DEBUG_CONTROL = false,
	DEBUG_STATE = false,
	DEBUG_UI = false,

	BUTTON_ID = "idDisableAllModsPreviousToggle",
	BUTTON_DISABLE_TEXT = "Disable all mods",
	BUTTON_RESTORE_TEXT = "Reenable previous mods",

	DELETE_BUTTON_ID = "idDisableAllModsDeleteAll",
	DELETE_BUTTON_TEXT = "Delete all mods",
	DELETE_PROMPT_TITLE = "Warning",
	DELETE_PROMPT_TEXT = "All mods will be deleted (except Disable All Mods): %s. Local mods are permanently deleted from your local Mods folder, and Steam and Paradox mods are unsubscribed. This cannot be undone.",
	DELETE_PROMPT_OK = "OK",
	DELETE_PROMPT_CANCEL = "Cancel",
	DELETE_NOTHING_TITLE = "Delete All Mods",
	DELETE_NOTHING_TEXT = "There are no other mods to delete.",
	DELETE_NOTHING_OK = "OK",
}
