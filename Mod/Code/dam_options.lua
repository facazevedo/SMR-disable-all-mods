-- dam_options.lua
-- Owns the Options > Mods > Disable All Mods page: an Info entry and the
-- options "Unsubscribe mods from Steam" and "Unsubscribe mods from Paradox".
--
-- Several mods share the Options > Mods category: each one finds a category
-- called Mods (or the game's own "ModOptions" category, which it creates when it
-- is missing), adds one entry for itself, and keeps the entries in alphabetical
-- order of their displayed names. This module does the same and does not
-- interfere with the others: it never replaces a game UI class, it changes only
-- the windows it creates or decorates, and every change is restored on unload.
--
-- The page lists two properties of the game's OptionsObject (category
-- OPTIONS_PAGE_ID), shown by the game's PropBool rows with a check box added.
-- They are one-time actions, never stored (storage "none" matches no options
-- table in OptionsObject.lua): turning one on asks for confirmation, runs the
-- unsubscription (DAM_ModControl) and turns the option off again.
--
-- Engine hooks used: OnMsg.DialogSetMode and OnMsg.XWindowRecreated (wired in
-- dam_lifecycle.lua), as Copy & Paste and Mute Notifications do.

DAM_Options = {}

local PAGE_ID = DAM_Config.OPTIONS_PAGE_ID
local OPTION_STORAGE = "none"

local page = {
	id = PAGE_ID,
	display_name = Untranslated(DAM_Config.MOD_DISPLAY_NAME),
	caps_name = Untranslated(string.upper(DAM_Config.MOD_DISPLAY_NAME)),
}
local info_page = { name = DAM_Text.Get("info"), items = {} }

-- option id -> provider, option and info texts
local unsubscribe_options = {
	{
		id = DAM_Config.STEAM_UNSUBSCRIBE_OPTION,
		provider = "steam",
		provider_name = "Steam",
		label = "unsubscribe_steam",
		connect = "connect_steam",
		sort_key = 10,
	},
	{
		id = DAM_Config.PARADOX_UNSUBSCRIBE_OPTION,
		provider = "paradox",
		provider_name = "Paradox",
		label = "unsubscribe_paradox",
		connect = "connect_paradox",
		sort_key = 20,
	},
}
local option_by_id = {}
for _, option in ipairs(unsubscribe_options) do
	option_by_id[option.id] = option
end

local info_sections = {
	{ "info_buttons", "info_disable", "info_reenable", "info_delete", "info_changes" },
	{ "info_options", "info_unsubscribe_steam", "info_unsubscribe_paradox" },
}

local active = false
local properties = false -- option id -> property added to OptionsObject.properties
local category_state = false
local flow_running = false
local lists = setmetatable({}, { __mode = "k" }) -- Mods list -> { sort, row, placeholder }
local labels = setmetatable({}, { __mode = "k" }) -- category row -> { original, text }
local option_rows = setmetatable({}, { __mode = "k" }) -- decorated PropBool row -> true
local owned_windows = setmetatable({}, { __mode = "k" }) -- windows this module created
local info_lists = setmetatable({}, { __mode = "k" }) -- list -> settings changed for the Info panel

local function valid(window)
	return type(window) == "table" and window.window_state ~= "destroying" and window.window_state ~= "destroyed"
end

local function mods_caps()
	return T{ "<uppercase(mods)>", mods = DAM_Text.Get("mods") }
end

local function display_text(value)
	if type(value) == "string" then
		return value
	end
	if value == nil or value == false then
		return ""
	end
	return TTranslate(value, nil)
end

-- rawget: in the mod environment reading a missing global raises an error, and
-- rawget reads through to the shared globals (Mod.lua safe_rawget).
local function validate_runtime()
	local missing = {}
	for _, name in ipairs({ "OptionsCategories", "OptionsObject", "MenuEntrySmall", "XCheckButton",
		"XScrollArea", "InfopanelSection", "InfopanelText", "InfopanelSectionTitle", "const" })
	do
		if type(rawget(_G, name)) ~= "table" then
			missing[#missing + 1] = name
		end
	end
	for _, name in ipairs({ "GetDialog", "GetParentOfKind", "SetDialogMode", "ResolveValue", "ResolvePropObj",
		"IsKindOf", "TTranslate", "TSort", "TLookupTag", "WaitQuestion", "WaitMessage", "CreateRealTimeThread",
		"HasModsWithOptions" })
	do
		if type(rawget(_G, name)) ~= "function" then
			missing[#missing + 1] = name
		end
	end
	local options_object = rawget(_G, "OptionsObject")
	if type(options_object) == "table" and type(options_object.properties) ~= "table" then
		missing[#missing + 1] = "OptionsObject.properties"
	end
	local available = #missing == 0
	DAM_Debug.Info("Options", "Options UI API availability checked", {
		available = available,
		missing_count = #missing,
	}, "DEBUG_OPTIONS")
	if available ~= true then
		DAM_Debug.Error("Options", "Options UI API is unavailable", {
			missing = table.concat(missing, ", "),
		}, "DEBUG_OPTIONS")
	end
	return available
end

-- Option properties -------------------------------------------------------------

-- Option objects cache a deep copy of their properties (OptionsObject:GetProperties).
local function refresh_options_objects()
	for _, obj in ipairs({ rawget(_G, "OptionsObj"), rawget(_G, "OptionsObjOriginal") }) do
		if type(obj) == "table" then
			rawset(obj, "props_cache", false)
			for _, option in ipairs(unsubscribe_options) do
				rawset(obj, option.id, nil)
			end
		end
	end
end

local function install_properties()
	properties = properties or {}
	local added = 0
	for _, option in ipairs(unsubscribe_options) do
		local prop = properties[option.id]
		if not prop or not table.find(OptionsObject.properties, prop) then
			prop = {
				id = option.id,
				name = DAM_Text.Get(option.label),
				category = PAGE_ID,
				storage = OPTION_STORAGE,
				editor = "bool",
				default = false,
				SortKey = option.sort_key,
			}
			properties[option.id] = prop
			OptionsObject.properties[#OptionsObject.properties + 1] = prop
			added = added + 1
		end
		rawset(OptionsObject, option.id, false)
	end
	if added > 0 then
		refresh_options_objects()
		DAM_Debug.Info("Options", "Added option properties", { added = added, page = PAGE_ID }, "DEBUG_OPTIONS")
	end
end

local function remove_properties()
	if not properties then
		return
	end
	for _, option in ipairs(unsubscribe_options) do
		local prop = properties[option.id]
		if prop then
			table.remove_value(OptionsObject.properties, prop)
		end
		rawset(OptionsObject, option.id, nil)
	end
	properties = false
	refresh_options_objects()
end

-- Shared Mods category ------------------------------------------------------------

local function native_hidden()
	return not HasModsWithOptions()
end

local function find_shared_category()
	local native
	local mods_label = string.lower(display_text(DAM_Text.Get("mods")))
	for _, candidate in ipairs(OptionsCategories) do
		if candidate.id == "ModOptions" then
			native = candidate
		else
			local name = string.lower(display_text(candidate.display_name))
			if string.lower(candidate.id or "") == "mods" or name == "mods" or name == mods_label then
				return candidate, false
			end
		end
	end
	if native then
		return native, false
	end
	native = {
		id = "ModOptions",
		display_name = DAM_Text.Get("mods"),
		caps_name = mods_caps(),
		no_edit = native_hidden,
		DisableAllModsCreated = true,
	}
	OptionsCategories[#OptionsCategories + 1] = native
	return native, true
end

-- Gives the category back. A category this module created stays while another
-- mod still shows it (its visibility callback is no longer ours) or a loaded
-- mod has native options.
local function release_category()
	local state = category_state
	if not state then
		return
	end
	state.enabled = false
	local category = state.category
	if category.no_edit == state.no_edit then
		category.no_edit = state.original
		if category.DisableAllModsCreated and native_hidden() then
			table.remove_value(OptionsCategories, category)
		end
	end
	category_state = false
end

local function install_category()
	local chosen, created = find_shared_category()
	if category_state and category_state.category == chosen and chosen.no_edit == category_state.no_edit then
		return chosen
	end
	release_category()
	local state = { category = chosen, original = chosen.no_edit, enabled = true, created = created }
	state.no_edit = function(...)
		if state.enabled == true then
			return false
		end
		if type(state.original) == "function" then
			return state.original(...)
		end
		return state.original
	end
	chosen.no_edit = state.no_edit
	category_state = state
	DAM_Debug.Info("Options", "Registered the shared Mods category", {
		category = chosen.id,
		created = created,
	}, "DEBUG_OPTIONS")
	return chosen
end

-- Alphabetical Mods list ----------------------------------------------------------

local function is_mods_list(host)
	local category = category_state and category_state.category
	return host ~= nil and category ~= nil and (host.Mode == "mod_choice" and category.id == "ModOptions"
		or host.Mode == "properties" and host.mode_param == category)
end

-- A to Z by displayed name, like every other mod sharing the Mods list. TSort is
-- stable, so names that compare equal keep their order and repeated sorts by any
-- mod are idempotent. The selected and focused rows are kept.
local function sort_mods(list, original)
	local before = {}
	for index, row in ipairs(list) do
		before[index] = row
	end
	local focused = list[list.focused_item]
	local selected = {}
	for _, index in ipairs(list.selection or {}) do
		if before[index] then
			selected[before[index]] = true
		end
	end
	local changed = original(list)

	local entries, slots = {}, {}
	for index, row in ipairs(list) do
		if IsKindOf(row, "MenuEntrySmall") and (not row.Dock or row.Dock == "ignore") then
			entries[#entries + 1] = { row = row, text = Untranslated(TTranslate(row.Text, row.context)) }
			slots[#slots + 1] = index
		end
	end
	TSort(entries, "text", true)
	for index, slot in ipairs(slots) do
		changed = changed or list[slot] ~= entries[index].row
		list[slot] = entries[index].row
	end

	local selection, focus = {}, false
	for index, row in ipairs(list) do
		if selected[row] then
			selection[#selection + 1] = index
		end
		if row == focused then
			focus = index
		end
	end
	list.selection, list.focused_item = selection, focus
	return changed
end

-- Wraps SortChildren of this list instance only; the wrapper calls the previous
-- one, so the hooks of other mods on the same list keep running.
local function keep_sorted(list, state)
	if state.sort and list.SortChildren == state.sort.wrapper then
		return
	end
	if state.sort then
		state.sort.enabled = false
	end
	local hook = { enabled = true, original = list.SortChildren, field = rawget(list, "SortChildren") }
	hook.wrapper = function(self)
		if hook.enabled == true and active == true and is_mods_list(GetDialog(self)) then
			return sort_mods(self, hook.original)
		end
		return hook.original(self)
	end
	state.sort = hook
	list.SortChildren = hook.wrapper
end

-- Unsubscribe flow ----------------------------------------------------------------

local function reset_option(row, option)
	local obj = valid(row) and ResolvePropObj(row.context) or rawget(_G, "OptionsObj")
	if type(obj) == "table" and type(obj.SetProperty) == "function" then
		obj:SetProperty(option.id, false)
	end
	if valid(row) and type(row.OnPropUpdate) == "function" then
		row:OnPropUpdate(row.context, row.prop_meta, false)
	end
end

local function run_unsubscribe_flow(option, row)
	local parent = valid(row) and GetDialog(row) or nil
	local provider_name = Untranslated(option.provider_name)
	if DAM_ModControl.IsProviderConnected(option.provider) ~= true then
		WaitMessage(parent, DAM_Text.Get("warning"), DAM_Text.Get(option.connect), DAM_Text.Get("ok"))
		return "not_connected"
	end
	local count, count_err = DAM_ModControl.CountProviderUnsubscribeTargets(option.provider)
	if count == nil then
		return "count_failed", count_err
	end
	if count == 0 then
		WaitMessage(parent, DAM_Text.Get(option.label),
			DAM_Text.Get("unsubscribe_nothing", { provider = provider_name }), DAM_Text.Get("ok"))
		return "nothing"
	end
	local response = WaitQuestion(parent, DAM_Text.Get("warning"), DAM_Text.Get("unsubscribe_warning", {
		provider = provider_name,
		mods = DAM_Text.ModCount(count),
	}), DAM_Text.Get("ok"), DAM_Text.Get("cancel"))
	if response ~= "ok" then
		return "cancelled"
	end
	-- The connection may have been lost while the warning was open.
	if DAM_ModControl.IsProviderConnected(option.provider) ~= true then
		WaitMessage(parent, DAM_Text.Get("warning"), DAM_Text.Get(option.connect), DAM_Text.Get("ok"))
		return "not_connected"
	end
	if DAM_ModControl.UnsubscribeProviderMods(option.provider) ~= true then
		return "unsubscribe_failed"
	end
	return "unsubscribed"
end

local function start_unsubscribe_flow(option, row)
	if flow_running == true then
		DAM_Debug.Warn("Options", "Unsubscribe ignored because a warning is already open", {
			option = option.id,
		}, "DEBUG_OPTIONS")
		reset_option(row, option)
		return
	end
	flow_running = true
	CreateRealTimeThread(function()
		local ok, result, err = pcall(run_unsubscribe_flow, option, row)
		flow_running = false
		reset_option(row, option)
		if ok ~= true then
			DAM_Debug.Error("Options", "Unsubscribe flow raised an engine error", {
				error = result,
				option = option.id,
			}, "DEBUG_OPTIONS")
			return
		end
		DAM_Debug.Info("Options", "Unsubscribe flow finished", {
			error = err,
			option = option.id,
			result = result,
		}, "DEBUG_OPTIONS")
	end)
end

-- Page rows -----------------------------------------------------------------------

-- Shows the option's value as a check box instead of the On/Off text, and runs
-- the unsubscription when the player turns the option on (mouse, or the
-- gamepad's A button, which PropBool routes through OnMouseButtonDown).
local function decorate_option_row(row, option)
	if option_rows[row] then
		return
	end
	option_rows[row] = true
	local checkbox = XCheckButton:new({
		Id = DAM_Config.CHECKBOX_ID,
		Text = "",
		HandleMouse = false,
		HandleKeyboard = false,
		IconColor = const.clrWhite,
		DisabledIconColor = const.clrGray,
		VAlign = "center",
	}, row)
	owned_windows[checkbox] = true
	local original_update = row.OnPropUpdate
	row.OnPropUpdate = function(self, context, prop_meta, value)
		original_update(self, context, prop_meta, value)
		self.idOn:SetVisible(false)
		self.idOff:SetVisible(false)
		checkbox:SetCheck(value == true)
		checkbox:SetEnabled(self.enabled)
	end
	local original_press = row.OnMouseButtonDown
	row.OnMouseButtonDown = function(self, pos, button)
		local result = original_press(self, pos, button)
		if button == "L" and ResolveValue(self.context, option.id) == true then
			start_unsubscribe_flow(option, self)
		end
		return result
	end
	row:OnPropUpdate(row.context, row.prop_meta, ResolveValue(row.context, option.id))
	checkbox:Open()
end

local function add_info_entry(list)
	if list:ResolveId(DAM_Config.INFO_ENTRY_ID) then
		return
	end
	local row = MenuEntrySmall:new({
		Id = DAM_Config.INFO_ENTRY_ID,
		Margins = box(10, 0, 0, 0),
		ZOrder = -1,
		TextStyle = "ListItem3R",
		OnPress = function(self)
			SetDialogMode(self, "items", info_page)
		end,
	}, list)
	owned_windows[row] = true
	row:SetText(DAM_Text.Get("info"))
	row:Open()
	list:SortChildren()
end

-- The Info page: one panel in the game's info panel style.
local function show_info(list)
	if list:ResolveId(DAM_Config.INFO_PANEL_ID) then
		return
	end
	if not info_lists[list] then
		info_lists[list] = { partial = list.ShowPartialItems, uniform = list.UniformRowHeight, step = list.MouseWheelStep }
	end
	list.ShowPartialItems = true
	list.UniformRowHeight = false
	list.MouseWheelStep = XScrollArea.MouseWheelStep
	local panel = InfopanelSection:new({
		Id = DAM_Config.INFO_PANEL_ID,
		Title = page.display_name,
		Icon = "",
		Margins = box(8, 8, 8, 0),
		MaxWidth = 560,
		HandleMouse = false,
		HandleKeyboard = false,
	}, list)
	owned_windows[panel] = true
	local content = panel.idContent
	content:SetLayoutVSpacing(5)
	InfopanelText:new({ Text = DAM_Text.Get("info_intro") }, content)
	local bullet = TLookupTag("<bullet>") .. Untranslated(" ")
	for _, section in ipairs(info_sections) do
		InfopanelSectionTitle:new({ Text = DAM_Text.Get(section[1]), Margins = box(2, 7, 0, 0) }, content)
		for index = 2, #section do
			InfopanelText:new({ Text = bullet .. DAM_Text.Get(section[index]) }, content)
		end
	end
	panel:Open()
	DAM_Debug.Info("Options", "Opened the Info page", nil, "DEBUG_OPTIONS")
end

local function restore_info_list(list)
	local saved = info_lists[list]
	if not saved then
		return
	end
	if valid(list) then
		list.ShowPartialItems = saved.partial
		list.UniformRowHeight = saved.uniform
		list.MouseWheelStep = saved.step
	end
	info_lists[list] = nil
end

local function set_category_label(row)
	local saved = labels[row] or { original = row.Text }
	saved.text = mods_caps()
	labels[row] = saved
	row:SetText(saved.text)
end

local function add_mods_entry(list)
	local state = lists[list] or {}
	lists[list] = state
	if not valid(state.row) then
		state.row = MenuEntrySmall:new({
			Id = DAM_Config.MODS_ENTRY_ID,
			Margins = box(10, 0, 0, 0),
			TextStyle = "ListItem3R",
			OnPress = function(self)
				SetDialogMode(self, "properties", page)
			end,
		}, list)
		owned_windows[state.row] = true
		state.row:SetText(page.display_name)
		state.row:Open()
		DAM_Debug.Info("Options", "Added the Disable All Mods entry to the Mods list", {
			category = category_state.category.id,
		}, "DEBUG_OPTIONS")
	end
	-- "Mod options are not yet available." is wrong once this entry is listed.
	local placeholder = list:ResolveId("idNoModsText")
	if valid(placeholder) and state.placeholder ~= placeholder then
		state.placeholder, state.was_visible, state.dock = placeholder, placeholder.Visible, placeholder.Dock
		placeholder:SetVisible(false)
		placeholder:SetDock("ignore")
	end
	keep_sorted(list, state)
	list:SortChildren()
	list:InvalidateMeasure()
end

-- Public interface ----------------------------------------------------------------

function DAM_Options.ApplyModBehavior()
	if DAM_Config.ENABLE_MODS_OPTIONS ~= true then
		DAM_Debug.Info("Options", "Mods options are disabled by configuration", nil, "DEBUG_OPTIONS")
		return false
	end
	if validate_runtime() ~= true then
		return false
	end
	install_properties()
	install_category()
	active = true
	return true
end

-- Called for every dialog mode change: the options menu opening re-checks the
-- shared category, which another mod may have created since.
function DAM_Options.DialogModeChanged(dialog, mode)
	if active ~= true or mode ~= "options" or type(dialog) ~= "table" or type(dialog.ResolveId) ~= "function" then
		return
	end
	if dialog:ResolveId("idOriginalModOptions") then
		install_properties()
		install_category()
	end
end

-- Called for every recreated window: decorates the options lists this module owns entries in.
function DAM_Options.ContentRecreated(list)
	if active ~= true or not valid(list) or list.Id ~= "idList" or not GetParentOfKind(list, "OptionsContentWindow") then
		return
	end
	local host = GetDialog(list)
	if not host then
		return
	end
	if host.Mode == "items" and host.mode_param == info_page then
		show_info(list)
		return
	end
	restore_info_list(list)
	local category = category_state and category_state.category
	if host.Mode == "options" then
		for _, row in ipairs(list) do
			if category and row.context == category then
				set_category_label(row)
			end
		end
	elseif is_mods_list(host) then
		add_mods_entry(list)
	elseif host.Mode == "properties" and host.mode_param == page then
		for _, row in ipairs(list) do
			local option = row.prop_meta and option_by_id[row.prop_meta.id]
			if option and IsKindOf(row, "PropBool") then
				decorate_option_row(row, option)
			end
		end
		add_info_entry(list)
	end
end

function DAM_Options.RestoreVanillaBehavior()
	active = false
	for list in pairs(info_lists) do
		restore_info_list(list)
	end
	for window in pairs(owned_windows) do
		if valid(window) then
			window:delete()
		end
		owned_windows[window] = nil
	end
	for row in pairs(option_rows) do
		-- The decorated game rows hold this module's closures: delete them, the
		-- game creates new rows when the page is shown again.
		if valid(row) then
			row:delete()
		end
		option_rows[row] = nil
	end
	for list, state in pairs(lists) do
		local hook = state.sort
		if hook then
			hook.enabled = false
			if valid(list) and list.SortChildren == hook.wrapper then
				list.SortChildren = hook.field
			end
		end
		if valid(list) then
			local has_entries = false
			for _, row in ipairs(list) do
				if IsKindOf(row, "MenuEntrySmall") then
					has_entries = true
					break
				end
			end
			if not has_entries and valid(state.placeholder) then
				state.placeholder:SetVisible(state.was_visible)
				state.placeholder:SetDock(state.dock)
			end
			list:InvalidateMeasure()
		end
		lists[list] = nil
	end
	for row, saved in pairs(labels) do
		if valid(row) and row.Text == saved.text then
			row:SetText(saved.original)
		end
		labels[row] = nil
	end
	remove_properties()
	release_category()
	flow_running = false
	DAM_Debug.Info("Options", "Removed the Disable All Mods options", nil, "DEBUG_OPTIONS")
	return true
end
