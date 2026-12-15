-- dam_config.lua
-- Central configuration and explicit feature/debug flags.

DAM_Config = {
	MOD_ID = "DisableAllMods",
	MOD_DISPLAY_NAME = "Disable All Mods",

	ENABLE_MOD_CONTROL = true,
	ENABLE_INSTALLED_MODS_BUTTON = true,
	ENABLE_DELETE_ALL_BUTTON = true,
	-- The Options > Mods > Disable All Mods page (Info and the two unsubscribe options).
	ENABLE_MODS_OPTIONS = true,

	-- Publication defaults: all diagnostic and operation-audit output is silent.
	DEBUG_LOGS = false,
	DEBUG_CONTROL = false,
	DEBUG_STATE = false,
	DEBUG_UI = false,
	DEBUG_OPTIONS = false,

	-- Texts are in dam_text.lua, translated through Localization/.
	BUTTON_ID = "idDisableAllModsPreviousToggle",
	DELETE_BUTTON_ID = "idDisableAllModsDeleteAll",

	-- Options > Mods > Disable All Mods.
	OPTIONS_PAGE_ID = "DisableAllMods",
	STEAM_UNSUBSCRIBE_OPTION = "DisableAllModsUnsubscribeSteam",
	PARADOX_UNSUBSCRIBE_OPTION = "DisableAllModsUnsubscribeParadox",
	MODS_ENTRY_ID = "idDisableAllModsModsEntry",
	INFO_ENTRY_ID = "idDisableAllModsInfoEntry",
	INFO_PANEL_ID = "idDisableAllModsInfoPanel",
	CHECKBOX_ID = "idDisableAllModsCheckbox",
}
