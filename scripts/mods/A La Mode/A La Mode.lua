--[[
Title: A La Mode
Author: Wobin
Date: 15/12/2026
Repository: https://github.com/Wobin/ALaMode
--]]

local mod = get_mod("A la Mode")
mod.version = mod.get_metadata and mod:get_metadata("version") or "unknown"

local Color = Color
local math_floor = math.floor

local valid_weapons = mod:io_dofile("A La Mode/scripts/mods/A La Mode/data/weapon_info")

local weapon_colors = {}
local FILL_STYLE_ID = "alm_fill"
local DEFINITIONS_PATH = "scripts/ui/hud/elements/player_weapon/hud_element_player_weapon_definitions"
local current_weapons = {}

local swatch = function(name)
    local options = mod.weapon_options

    if options and options.swatch then
        return options.swatch(name)
    end

    local fn = name and rawget(Color, name)

    return fn and fn(255, true) or Color.white(255, true)
end

local get_colours = function(setting_id)
    if setting_id == "alm_weapon_selector" then
        return
    end

    local built = {}
    for weapon,defaults in pairs(valid_weapons)     do
        built[weapon] = { ( weapon:match("melee") and "slot_primary" or "slot_secondary"),
                                    mod:get(weapon .. "-color_1") or swatch(defaults[2]),
                                    mod:get(weapon .. "-color_2") or swatch(defaults[3]),
                                }
        if defaults[4] then
            built[weapon][4] = mod:get(weapon .. "-color_3") or swatch(defaults[4])
        end
        if defaults.tiers then
            local tiers = {}
            for i = 1, #defaults.tiers do
                tiers[i] = mod:get(weapon .. "-tier_" .. i) or swatch(defaults.tiers[i])
            end
            built[weapon].tiers = tiers
        end
        if defaults.blessed then
            local blessed = {}
            for i = 1, #defaults.blessed do
                blessed[i] = mod:get(weapon .. "-blessed_" .. i) or swatch(defaults.blessed[i])
            end
            built[weapon].blessed = blessed
        end
        built[weapon].gauge_enabled = defaults.gauge and mod:get(weapon .. "-gauge_enabled") ~= false
        if type(defaults.gauge) == "string" then
            built[weapon].gauge = mod:get(weapon .. "-gauge") or swatch(defaults.gauge)
        end
    end
    weapon_colors = built
    current_weapons = {}
end


mod.game_state = mod:persistent_table("gameState", {})

mod:hook_require(DEFINITIONS_PATH, function(definitions)
    local widget_definitions = definitions and definitions.widget_definitions
    local icon_definition = widget_definitions and widget_definitions.icon

    if not icon_definition or not icon_definition.style or icon_definition.style[FILL_STYLE_ID] then
        return
    end

    local base_style = icon_definition.style.icon
    local base_size = base_style and base_style.size

    if not base_size then
        return
    end

    local UIWidget = require("scripts/managers/ui/ui_widget")

    UIWidget.add_definition_pass(icon_definition, {
        pass_type = "texture_uv",
        style_id = FILL_STYLE_ID,
        value_id = "icon",
        style = {
            horizontal_alignment = "right",
            vertical_alignment = "center",
            size = { 0, base_size[2] },
            offset = { 0, 0, 5 },
            color = { 0, 255, 255, 255 },
            uvs = { { 1, 0 }, { 1, 1 } },
        },
    })
end)

local hide_fill = function(icon_widget)
    local fill_style = icon_widget.style[FILL_STYLE_ID]

    if fill_style and fill_style.color[1] ~= 0 then
        fill_style.color[1] = 0
        icon_widget.dirty = true
    end
end

mod.init = function()
    get_colours()
    mod:hook_safe(CLASS.HudElementPlayerWeapon,"update", function(self)                  
        local slot = self._slot_name
        if not current_weapons[slot] then
            current_weapons[slot] = {}
        end
        local slot_cache = current_weapons[slot]
        if slot_cache.weapon_name ~= self._weapon_name then
            slot_cache.weapon_name = self._weapon_name
            slot_cache.weapon = valid_weapons[self._weapon_name]
            slot_cache.weapon_colours = weapon_colors[self._weapon_name]
        end
        
        local current_weapon = slot_cache.weapon
        local current_weapon_colours = slot_cache.weapon_colours
        
        if current_weapon and current_weapon_colours and slot == current_weapon_colours[1] then
            local target_color
            local tiers = current_weapon_colours.tiers
            local icon_widget = self._widgets_by_name.icon
            local icon_style = icon_widget.style.icon
            local fill_style = icon_widget.style[FILL_STYLE_ID]
            local fill_fraction
            local fill_color
            local tier_pending
            local weapon_template = self._weapon_template
            local tweak_data = weapon_template and weapon_template.weapon_special_tweak_data
            local max_charges = fill_style and current_weapon_colours.gauge_enabled and tweak_data and (tweak_data.max_charges or tweak_data.max_num_charges)

            if tiers then
                local cost = tweak_data and tweak_data.num_charges_to_consume_on_activation
                local charges = self._slot_component.num_special_charges

                if not cost or cost <= 0 or not charges then
                    return
                end

                local tier = math_floor(charges / cost)

                if tier > #tiers then
                    tier = #tiers
                end

                if max_charges and max_charges > 0 then
                    fill_fraction = charges / max_charges

                    if fill_fraction > 1 then
                        fill_fraction = 1
                    end

                    fill_color = tiers[tier > 0 and tier or 1]
                    tier_pending = tier == 0
                    target_color = current_weapon_colours[2]
                else
                    target_color = tier > 0 and tiers[tier] or current_weapon_colours[2]
                end
            else
                local special_active
                local buff_active
                local buff_name = current_weapon.buff
                local blessed = current_weapon_colours.blessed

                if buff_name then
                    local data = self._data
                    local player = data and data.player
                    local player_unit = player and player.player_unit
                    local buff_extension = player_unit and ScriptUnit.has_extension(player_unit, "buff_system")

                    if not buff_extension then
                        return
                    end

                    buff_active = buff_extension:has_buff_using_buff_template(buff_name)
                end

                if buff_name and not blessed then
                    special_active = buff_active
                else
                    special_active = self._slot_component.special_active

                    if special_active == nil then
                        return
                    end
                end

                local current_num_activations = self._slot_component.num_special_charges
                local inactive = current_weapon_colours[2]
                local active = current_weapon_colours[3]
                local cooldown = current_weapon_colours[4]
                local is_cooldown = cooldown and not special_active and current_num_activations == 0

                if blessed and buff_active then
                    target_color = special_active and blessed[2] or blessed[1]
                else
                    target_color = is_cooldown and cooldown or (special_active and active or inactive)
                end

                local gauge_color = current_weapon_colours.gauge

                if gauge_color and max_charges and max_charges > 0 and current_num_activations and (special_active or not current_weapon.gauge_active_only) then
                    fill_fraction = current_num_activations / max_charges

                    if fill_fraction > 1 then
                        fill_fraction = 1
                    end

                    fill_color = gauge_color
                end
            end

            local color_changed = false
            for i = 2, 4 do 
                if icon_style.color[i] ~= target_color[i] then
                    icon_style.color[i] = target_color[i]
                    color_changed = true
                end
            end
            if color_changed then
                icon_widget.dirty = true
            end

            if fill_fraction then
                local fill_changed = false
                local fill_colour = fill_style.color
                local fill_size = fill_style.size
                local icon_size = icon_style.size
                local width = icon_size[1] * fill_fraction
                local alpha = icon_style.color[1]

                if tier_pending then
                    alpha = alpha * 0.5
                end

                if fill_size[1] ~= width or fill_size[2] ~= icon_size[2] then
                    fill_size[1] = width
                    fill_size[2] = icon_size[2]
                    fill_style.uvs[1][1] = 1 - fill_fraction
                    fill_changed = true
                end

                if fill_colour[1] ~= alpha then
                    fill_colour[1] = alpha
                    fill_changed = true
                end

                for i = 2, 4 do
                    if fill_colour[i] ~= fill_color[i] then
                        fill_colour[i] = fill_color[i]
                        fill_changed = true
                    end
                end

                if fill_changed then
                    icon_widget.dirty = true
                end
            else
                hide_fill(icon_widget)
            end
        elseif slot_cache.weapon_name then
            hide_fill(self._widgets_by_name.icon)
        end
    end)            
    mod.initialized = true    
end

mod.on_game_state_changed = function(status, state_name)        
    if not mod.initialized and status == "enter" and state_name == "GameplayStateRun" then            
        mod:init()
    end    
    mod.game_state.status = status
    mod.game_state.state_name = state_name        
end

mod.on_all_mods_loaded = function()
    mod:info(mod.version)
    if mod.game_state.status and mod.game_state.state_name then        
        mod.on_game_state_changed(mod.game_state.status, mod.game_state.state_name)
    end
    if get_mod("Needle Dial") then
        mod:echo("Please uninstall Needle Dial. A La Mode is the replacement mod")
    end
end

mod.on_unload = function()
    mod.initialized = false
    current_weapons = {}
    weapon_colors = {}
end

mod.on_setting_changed = get_colours
mod.on_settings_reset = get_colours

