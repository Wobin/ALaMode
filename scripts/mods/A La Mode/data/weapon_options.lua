local mod = get_mod("A la Mode")

local M = {}

local function swatch(name)
	local fn = name and rawget(Color, name)

	if fn then
		return fn(255, true)
	end

	return Color.white(255, true)
end

M.swatch = swatch

local function localized(loc_key)
	local ok, text = pcall(Localize, loc_key)

	if ok and type(text) == "string" and text ~= "" and text ~= loc_key and string.sub(text, 1, 1) ~= "<" then
		return text
	end

	return nil
end

local function display_name(key, data)
	local bare = string.match(key, "[^/]+$") or key
	local family = localized(data[1])

	if not family then
		return bare
	end

	local mark = localized("loc_weapon_mark_" .. bare)
	local pattern = localized("loc_weapon_pattern_" .. bare)
		or localized("loc_weapon_pattern_" .. string.gsub(bare, "_m%d+$", "_m1"))

	if pattern and mark then
		return family .. " (" .. pattern .. " " .. mark .. ")"
	elseif pattern or mark then
		return family .. " (" .. (pattern or mark) .. ")"
	end

	return family
end

local function make_unique(entries)
	local count = {}

	for i = 1, #entries do
		local label = entries[i].label

		count[label] = (count[label] or 0) + 1
	end

	for i = 1, #entries do
		local entry = entries[i]

		if count[entry.label] > 1 then
			entry.label = entry.label .. " [" .. (string.match(entry.key, "[^/]+$") or entry.key) .. "]"
		end
	end
end

M.build = function(valid_weapons)
	local entries = {}

	for key, data in pairs(valid_weapons) do
		entries[#entries + 1] = { key = key, data = data, label = display_name(key, data) }
	end

	make_unique(entries)

	table.sort(entries, function(a, b)
		if a.label == b.label then
			return a.key < b.key
		end

		return a.label < b.label
	end)

	local blocks, options = {}, { localize = false }

	options[1] = { text = mod:localize("alm_select_weapon"), value = "none", show_widgets = {} }

	for i = 1, #entries do
		local entry = entries[i]
		local key, data = entry.key, entry.data

		local sub = {
			{
				setting_id = key .. "-color_1",
				type = "color",
				title = "alm_color_normal",
				localize = true,
				default_value = swatch(data[2]),
				has_alpha = false,
			},
			{
				setting_id = key .. "-color_2",
				type = "color",
				title = "alm_color_active",
				localize = true,
				default_value = swatch(data[3]),
				has_alpha = false,
			},
		}

		local tiers = data.tiers

		if tiers then
			sub[2] = nil

			for tier = 1, #tiers do
				sub[#sub + 1] = {
					setting_id = key .. "-tier_" .. tier,
					type = "color",
					title = "alm_color_tier_" .. tier,
					localize = true,
					default_value = swatch(tiers[tier]),
					has_alpha = false,
				}
			end
		end

		if data[4] then
			sub[#sub + 1] = {
				setting_id = key .. "-color_3",
				type = "color",
				title = "alm_color_cooldown",
				localize = true,
				default_value = swatch(data[4]),
				has_alpha = false,
			}
		end

		if data.gauge then
			sub[#sub + 1] = {
				setting_id = key .. "-gauge_enabled",
				type = "checkbox",
				title = "alm_gauge_enabled",
				localize = true,
				default_value = true,
			}
		end

		if type(data.gauge) == "string" then
			sub[#sub + 1] = {
				setting_id = key .. "-gauge",
				type = "color",
				title = "alm_color_gauge",
				localize = true,
				default_value = swatch(data.gauge),
				has_alpha = false,
			}
		end

		local blessed = data.blessed

		if blessed then
			for index = 1, #blessed do
				sub[#sub + 1] = {
					setting_id = key .. "-blessed_" .. index,
					type = "color",
					title = "alm_color_blessed_" .. index,
					localize = true,
					default_value = swatch(blessed[index]),
					has_alpha = false,
				}
			end
		end

		blocks[i] = {
			setting_id = key .. "-group",
			type = "group",
			title = entry.label,
			localize = false,
			sub_widgets = sub,
		}

		options[i + 1] = { text = entry.label, value = key, show_widgets = { i } }
	end

	local stored = mod:get("alm_weapon_selector")

	if stored ~= nil then
		local known = false

		for i = 1, #options do
			if options[i].value == stored then
				known = true
				break
			end
		end

		if not known then
			mod:set("alm_weapon_selector", "none")
		end
	end

	M.entries = entries

	return {
		setting_id = "alm_weapon_selector",
		type = "dropdown",
		title = "alm_weapon_selector",
		default_value = "none",
		options = options,
		sub_widgets = blocks,
	}
end

return M
