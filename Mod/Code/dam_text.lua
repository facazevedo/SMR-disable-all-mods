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
