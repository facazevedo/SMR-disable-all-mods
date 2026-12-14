-- dam_ui.lua
-- Adds one namespaced button immediately after the Installed Mods count.
--
-- Surviving Mars Relaunched 1.2 builds the Mod Manager page in code
-- (ModManagerMainContent, generated from an XDef), so there is no template to
-- extend. ModManagerMainContent:Open is wrapped instead: before the page opens,
-- the button is added next to the "N mods subscribed" label (idModsCount) of
-- the Installed Mods ("playset") page. The wrapper is idempotent and removed
-- on mod unload.

DAM_UI = {}

local COUNT_LABEL_ID = "idModsCount"
local PLAYSET_MODE = "playset"
local MAX_SEARCH_DEPTH = 16

local original_open = false
local open_wrapper = false
local live_buttons = setmetatable({}, { __mode = "k" })

local HEADER_ACTION_TEXT_COLOR = RGBA(173, 173, 173, 255)
local HEADER_ACTION_ROLLOVER_TEXT_COLOR = RGBA(246, 246, 246, 255)
local TRANSPARENT = RGBA(0, 0, 0, 0)

local function find_window(root, id, depth)
	if type(root) ~= "table" or depth > MAX_SEARCH_DEPTH then
		return nil
	end
	for index = 1, #root do
		local child = root[index]
		if type(child) == "table" then
			if child.Id == id then
				return child
			end
			local found = find_window(child, id, depth + 1)
			if found then
				return found
			end
		end
	end
	return nil
end

local function is_live(button)
	return type(button) == "table" and button.window_state ~= "destroying" and button.window_state ~= "destroyed"
end

function DAM_UI.UpdateButton(button)
	if not is_live(button) then
		return
	end
	button:SetText(DAM_State.GetButtonText())
	button:SetEnabled(DAM_ModControl.IsBusy() ~= true)
end

function DAM_UI.RefreshButtons()
	for button in pairs(live_buttons) do
		if is_live(button) then
			DAM_UI.UpdateButton(button)
		else
			live_buttons[button] = nil
		end
	end
end

local function attach_button(content)
	if GetDialogMode(content) ~= PLAYSET_MODE then
		return false
	end
	local label = find_window(content, COUNT_LABEL_ID, 1)
	local parent = label and label.parent
	if parent == nil then
		DAM_Debug.Error("UI", "Installed Mods count label was not found", {
			anchor_id = COUNT_LABEL_ID,
		}, "DEBUG_UI")
		return false
	end
	if find_window(parent, DAM_Config.BUTTON_ID, 1) then
		return true
	end

	-- The count row is a horizontal list holding the filter and mod counts;
	-- a new child is laid out directly after the mod count.
	local button = XTextButton:new({
		Id = DAM_Config.BUTTON_ID,
		Margins = box(30, 0, 0, 0),
		Padding = box(0, 0, 0, 0),
		VAlign = "center",
		FoldWhenHidden = true,
		Background = TRANSPARENT,
		RolloverBackground = TRANSPARENT,
		PressedBackground = TRANSPARENT,
		FocusedBackground = TRANSPARENT,
		MouseCursor = "CommonAssets/UI/Cursors/Win11HandCursor.tga",
		TextStyle = "ModManagerText",
		TextColor = HEADER_ACTION_TEXT_COLOR,
		RolloverTextColor = HEADER_ACTION_ROLLOVER_TEXT_COLOR,
		Translate = false,
		Text = DAM_State.GetButtonText(),
		OnPress = function(self, gamepad)
			DAM_ModControl.Toggle()
		end,
	}, parent)
	live_buttons[button] = true
	DAM_UI.UpdateButton(button)

	DAM_Debug.Info("UI", "Added toggle after Installed Mods count", {
		anchor_id = COUNT_LABEL_ID,
		button_id = DAM_Config.BUTTON_ID,
	}, "DEBUG_UI")
	return true
end

function DAM_UI.ApplyModBehavior()
	if DAM_Config.ENABLE_INSTALLED_MODS_BUTTON ~= true then
		DAM_Debug.Info("UI", "Installed Mods button is disabled by configuration", nil, "DEBUG_UI")
		return false
	end
	if open_wrapper and ModManagerMainContent and ModManagerMainContent.Open == open_wrapper then
		return true
	end
	if type(ModManagerMainContent) ~= "table"
		or type(ModManagerMainContent.Open) ~= "function"
		or type(XTextButton) ~= "table"
		or type(GetDialogMode) ~= "function"
	then
		DAM_Debug.Warn("UI", "Mod Manager page class is unavailable", nil, "DEBUG_UI")
		return false
	end

	local captured_open = ModManagerMainContent.Open
	original_open = captured_open
	open_wrapper = function(self, ...)
		local ok, err = pcall(attach_button, self)
		if ok ~= true then
			DAM_Debug.Error("UI", "Adding the Installed Mods toggle failed", {
				error = err,
			}, "DEBUG_UI")
		end
		return captured_open(self, ...)
	end
	ModManagerMainContent.Open = open_wrapper
	return true
end

function DAM_UI.RestoreVanillaBehavior()
	for button in pairs(live_buttons) do
		if is_live(button) and type(button.delete) == "function" then
			button:delete()
		end
		live_buttons[button] = nil
	end

	if open_wrapper and type(ModManagerMainContent) == "table"
		and ModManagerMainContent.Open == open_wrapper
	then
		ModManagerMainContent.Open = original_open
		DAM_Debug.Info("UI", "Removed Installed Mods toggle", {
			button_id = DAM_Config.BUTTON_ID,
		}, "DEBUG_UI")
	end
	original_open = false
	open_wrapper = false
	return true
end
