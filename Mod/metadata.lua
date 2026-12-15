return PlaceObj('ModDef', {
	'title', "Disable All Mods",
	'description', "<style ModManagerHeading1>Disable All Mods</style>\nDisable all mods while <style ModManagerDetailsBold>remembering</style> which ones were active.\n\nThis is useful when you have many active mods and need to isolate a specific one for testing or debugging.\n\n• <style ModManagerDetailsBold>To disable them</style>: Mod Manager → Installed Mods → Disable all mods\n• <style ModManagerDetailsBold>To restore the previously enabled mods</style>: Mod Manager → Installed Mods → Reenable previous mods\n• <style ModManagerDetailsBold>To delete every other mod</style>: Mod Manager → Installed Mods → Delete all mods. After you confirm the warning, all mods except Disable All Mods are deleted, as with each mod's trash button: local mods are permanently deleted from your local Mods folder and Steam and Paradox mods are unsubscribed.\n\nChanges apply when you close the Mod Manager.\n\nNote: This mod will be merged into an upcoming utility pack.\n\n• [IMPORTANT] Quit and restart the game after enabling this mod to clear cached data.\n• Tested on Surviving Mars Relaunched 1.2 on Windows 11.\n• <style ModManagerDetailsBold>Please complain!</style> I can't fix what I don't know is broken: <h OpenUrl https://smr-mods-feedback.fredware.app>Anonymous feedback</h> or <h OpenUrl https://github.com/facazevedo/surviving-mars-relaunched-mods/issues>GitHub issues</h>.",
	'short_description', "Disable and reenable every other active mod.",
	'tags', set( "TagInterface" ),
	'image', "Mod/DisableAllMods/Images/final_composed_preview.jpg",
	'last_changes', "Fixed an error when more than one copy of Disable All Mods is installed (for example a Steam or Paradox subscription and a local copy): only one copy runs now, and deleting or disabling either copy no longer shows \"Attempt to use an undefined global 'DAM_Lifecycle'\".",
	'id', "DisableAllMods",
	'author', "fredware",
	'version', 21,
	'lua_revision', 350453,
	'saved_with_revision', 411514,
	'code', {
		"Code/dam_config.lua",
		"Code/dam_text.lua",
		"Code/dam_debug.lua",
		"Code/dam_state.lua",
		"Code/dam_mod_control.lua",
		"Code/dam_ui.lua",
		"Code/dam_disable_guard.lua",
		"Code/dam_lifecycle.lua",
		"Code/DisableAllMods.lua",
	},
	'loctables', {
		{
			filename = "Mod/DisableAllMods/Localization/dam_Brazilian.csv",
			language = "Brazilian",
		},
		{
			filename = "Mod/DisableAllMods/Localization/dam_French.csv",
			language = "French",
		},
		{
			filename = "Mod/DisableAllMods/Localization/dam_German.csv",
			language = "German",
		},
		{
			filename = "Mod/DisableAllMods/Localization/dam_Polish.csv",
			language = "Polish",
		},
		{
			filename = "Mod/DisableAllMods/Localization/dam_Russian.csv",
			language = "Russian",
		},
		{
			filename = "Mod/DisableAllMods/Localization/dam_Schinese.csv",
			language = "Schinese",
		},
		{
			filename = "Mod/DisableAllMods/Localization/dam_Spanish.csv",
			language = "Spanish",
		},
		{
			filename = "Mod/DisableAllMods/Localization/dam_Turkish.csv",
			language = "Turkish",
		},
	},
	'saved', 1797264232,
	'code_hash', -7898085956618374527,
	'data_size', 2295556,
	'pdx_id', 153351,
	'pdx_version', "5",
	'steam_id', "3774857377",
})