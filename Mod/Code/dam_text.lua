-- dam_text.lua
-- Every text the mod shows, as native translatable texts. The game translates
-- them into its active language from the tables in Localization/ (one per
-- official language, registered as ModItemLocTable items); English is the
-- source text. "Warning", "OK" and "Cancel" reuse the game's own translations.

DAM_Text = {}

-- Stable IDs: they are the keys of the rows in Localization/dam_<Language>.csv.
local messages = {
	disable_all = { 153351000101, "Disable all mods" },
	reenable_previous = { 153351000102, "Reenable previous mods" },
	delete_all = { 153351000103, "Delete all mods" },
	delete_warning = { 153351000104, "All mods will be deleted (except Disable All Mods): <mods>. Local mods are permanently deleted from your local Mods folder, and Steam and Paradox mods are unsubscribed. This cannot be undone." },
	mod_count_one = { 153351000105, "1 mod" },
	mod_count = { 153351000106, "<count> mods" },
	delete_nothing_title = { 153351000107, "Delete All Mods" },
	delete_nothing = { 153351000108, "There are no other mods to delete." },
	-- Options > Mods > Disable All Mods.
	mods = { 153351000109, "Mods" },
	info = { 153351000110, "Info" },
	unsubscribe_steam = { 153351000111, "Unsubscribe mods from Steam" },
	unsubscribe_paradox = { 153351000112, "Unsubscribe mods from Paradox" },
	info_intro = { 153351000113, "Disable All Mods turns every other mod off and back on in one step, to help you find the mod that causes a problem." },
	info_buttons = { 153351000114, "Mod Manager > Installed Mods" },
	info_disable = { 153351000115, "Disable all mods: disables every other mod and remembers which ones were enabled." },
	info_reenable = { 153351000116, "Reenable previous mods: enables the remembered mods again." },
	info_delete = { 153351000117, "Delete all mods: after a warning, deletes every other mod. Local mods are deleted from your local Mods folder, and Steam and Paradox mods are unsubscribed." },
	info_changes = { 153351000118, "Changes apply when you close the Mod Manager." },
	info_options = { 153351000119, "Options" },
	info_unsubscribe_steam = { 153351000120, "Unsubscribe mods from Steam: after a warning, unsubscribes your Steam account from every Steam mod that is not enabled in the game." },
	info_unsubscribe_paradox = { 153351000121, "Unsubscribe mods from Paradox: after a warning, unsubscribes your Paradox account from every Paradox mod that is not enabled in the game." },
	unsubscribe_warning = { 153351000122, "Disable All Mods will connect to your <provider> account and sync it with the game: every <provider> mod that is not enabled in the game is unsubscribed (<mods>). Disable All Mods and the mods that Reenable previous mods will enable again are kept. Keep the game running until they leave the Mod Manager. This cannot be undone." },
	unsubscribe_nothing = { 153351000123, "There are no <provider> mods to unsubscribe." },
	connect_steam = { 153351000124, "Steam is not connected. Start Steam, sign in, and start the game from Steam to unsubscribe mods from Steam." },
	connect_paradox = { 153351000125, "You are not signed in to your Paradox account. Sign in to Paradox to unsubscribe mods from Paradox." },
	-- The game's own texts (ModManager.lua).
	warning = { 6899, "Warning" },
	ok = { 6900, "OK" },
	cancel = { 1000909, "Cancel" },
}

DAM_Text.Messages = messages

-- Returns the translatable text for key; arguments fill its <placeholders>.
function DAM_Text.Get(key, arguments)
	local message = messages[key]
	assert(message, "unknown text " .. tostring(key))
	if not arguments then
		return T(message[1], message[2])
	end
	local text = { message[1], message[2] }
	for name, value in pairs(arguments) do
		text[name] = value
	end
	return T(text)
end

-- "N mods" for the delete warning, with the singular form for one mod.
function DAM_Text.ModCount(count)
	if count == 1 then
		return DAM_Text.Get("mod_count_one")
	end
	return DAM_Text.Get("mod_count", { count = count })
end
