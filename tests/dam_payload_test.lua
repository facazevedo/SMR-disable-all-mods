local payload_root = arg[1] or "Mod"

function PlaceObj(class_name, properties, children)
	local result = children or {}
	result.class = class_name
	for index = 1, #(properties or {}), 2 do
		result[properties[index]] = properties[index + 1]
	end
	return result
end

-- The 1.2 Mod Editor writes tags with the game's set() constructor.
function set(...)
	local result = {}
	for index = 1, select("#", ...) do
		result[select(index, ...)] = true
	end
	return result
end

local function load_payload_file(relative_path)
	local path = payload_root .. "/" .. relative_path
	local chunk, err = loadfile(path)
	assert(chunk, err)
	return chunk()
end

local function file_exists(relative_path)
	local file = io.open(payload_root .. "/" .. relative_path, "rb")
	if file == nil then
		return false
	end
	file:close()
	return true
end

local metadata = load_payload_file("metadata.lua")
local items = load_payload_file("items.lua")

assert(metadata.class == "ModDef", "metadata.lua did not return a ModDef")
assert(metadata.id == "DisableAllMods", "metadata.lua has the wrong mod id")
assert(metadata.author == "fredware", "metadata.lua has the wrong author")
assert(metadata.version == 24, "metadata.lua has the wrong canonical version")
assert(metadata.saved_with_revision == 411514, "metadata.lua has the wrong editor save revision")
-- Saved games must not require this interface-only mod (see dam_game_reference_test.lua).
assert(metadata.optional_mod == true, "metadata.lua does not mark the mod optional for saved games")
assert(
	metadata.image == "Mod/DisableAllMods/Images/final_composed_preview.jpg",
	"metadata.lua has the wrong mounted preview path"
)
assert(type(metadata.tags) == "table" and metadata.tags.TagInterface == true, "metadata.lua lost the Interface tag")
assert(type(metadata.code) == "table", "metadata.lua has no code load-order list")
assert(type(items) == "table", "items.lua did not return a mod-item list")

-- Every official language of the game besides English (its Local/*.fpk packs).
local OFFICIAL_LANGUAGES = { "Brazilian", "French", "German", "Polish", "Russian", "Schinese", "Spanish", "Turkish" }

local code_items, loc_items = {}, {}
for index = 1, #items do
	local item = items[index]
	if item.class == "ModItemLocTable" then
		loc_items[#loc_items + 1] = item
	else
		assert(#loc_items == 0, "items.lua lists a code item after the translation tables")
		code_items[#code_items + 1] = item
	end
end
assert(#code_items == #metadata.code, "items.lua and metadata.lua code counts differ")

assert(type(metadata.loctables) == "table" and #metadata.loctables == #OFFICIAL_LANGUAGES,
	"metadata.lua does not register a table for every official language")
assert(#loc_items == #OFFICIAL_LANGUAGES, "items.lua does not hold a ModItemLocTable for every official language")
for index, language in ipairs(OFFICIAL_LANGUAGES) do
	local path = "Mod/DisableAllMods/Localization/dam_" .. language .. ".csv"
	assert(metadata.loctables[index].language == language and metadata.loctables[index].filename == path,
		"metadata.lua loctable " .. index .. " is not " .. language)
	assert(loc_items[index].language == language and loc_items[index].filename == path,
		"items.lua loctable " .. index .. " is not " .. language)
	assert(file_exists("Localization/dam_" .. language .. ".csv"), "missing translation table for " .. language)
end

local names = {}
local code_files = {}
for index = 1, #code_items do
	local item = code_items[index]
	assert(item.class == "ModItemCode", "items.lua contains a non-code item")
	assert(type(item.name) == "string" and item.name ~= "", "code item has no name")
	assert(names[item.name] == nil, "duplicate code item name: " .. item.name)
	names[item.name] = true

	local code_file = item.CodeFileName
	assert(type(code_file) == "string" and code_file ~= "", "code item has no file")
	assert(code_files[code_file] == nil, "duplicate code item file: " .. code_file)
	code_files[code_file] = true
	assert(code_file == metadata.code[index], "items.lua load order differs from metadata.lua")
	assert(file_exists(code_file), "missing code file: " .. code_file)
end

assert(file_exists("Images/final_composed_preview.jpg"), "missing packaged preview image")
assert(file_exists("Images/icon_output_package.zip"), "missing packaged icon archive")

print("dam_payload_test: PASS")
