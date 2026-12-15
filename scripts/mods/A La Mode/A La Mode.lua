--[[
Title: A La Mode
Author: Wobin
Date: 16/12/2026
Repository: https://github.com/Wobin/ALaMode
--]]

local mod = get_mod("A la Mode")
mod.version = mod.get_metadata and mod:get_metadata("version") or "unknown"

local math_floor = math.floor

local valid_weapons = mod:io_dofile("A La Mode/scripts/mods/A La Mode/data/weapon_info")

local weapon_colors = {}
local FILL_STYLE_ID = "alm_fill"
local DEFINITIONS_PATH = "scripts/ui/hud/elements/player_weapon/hud_element_player_weapon_definitions"
local OPTIONS_VIEW = "dmf_options_view"
local SELECTOR_ID = "alm_weapon_selector"
local MAX_PENDING_FRACTION = 0.99
local current_weapons = {}
local live_elements = setmetatable({}, { __mode = "k" })
local logged = {}
local swatch = mod.weapon_options.swatch
local gauge_style = mod:io_dofile("A La Mode/scripts/mods/A La Mode/gauge_style")
local options_icons = mod:io_dofile("A La Mode/scripts/mods/A La Mode/options_icons")(mod, valid_weapons, gauge_style)

local log_once = function(key, message)
    if not logged[key] then
        logged[key] = true
        mod:info(message)
    end
end

local build_colours = function(weapon, defaults)
    local built = {
        weapon:match("melee") and "slot_primary" or "slot_secondary",
        mod:get(weapon .. "-color_1") or swatch(defaults[2]),
        mod:get(weapon .. "-color_2") or swatch(defaults[3]),
    }

    if defaults[4] then
        built[4] = mod:get(weapon .. "-color_3") or swatch(defaults[4])
    end

    if defaults.tiers then
        local tiers = {}

        for i = 1, #defaults.tiers do
            tiers[i] = mod:get(weapon .. "-tier_" .. i) or swatch(defaults.tiers[i])
        end

        built.tiers = tiers
    end

    if defaults.blessed then
        local blessed = {}

        for i = 1, #defaults.blessed do
            blessed[i] = mod:get(weapon .. "-blessed_" .. i) or swatch(defaults.blessed[i])
        end

        built.blessed = blessed
    end

    if defaults.gauge then
        built.gauge_enabled = mod:get(weapon .. "-gauge_enabled") ~= false
    end

    if type(defaults.gauge) == "string" then
        built.gauge = mod:get(weapon .. "-gauge") or swatch(defaults.gauge)
    end

    return built
end

local get_colours = function(setting_id)
    if setting_id == SELECTOR_ID then
        return
    end

    local changed_weapon = setting_id and setting_id:match("^(.+)%-[^%-]+$")
    local changed_defaults = changed_weapon and valid_weapons[changed_weapon]

    if changed_defaults then
        weapon_colors[changed_weapon] = build_colours(changed_weapon, changed_defaults)
    else
        local built = {}

        for weapon, defaults in pairs(valid_weapons) do
            built[weapon] = build_colours(weapon, defaults)
        end

        weapon_colors = built
    end

    current_weapons = {}
end

mod.game_state = mod:persistent_table("gameState", {})

mod:hook_require(DEFINITIONS_PATH, function(definitions)
    local widget_definitions = definitions and definitions.widget_definitions
    local icon_definition = widget_definitions and widget_definitions.icon

    if not icon_definition or not icon_definition.style then
        log_once("definitions", "Weapon icon definition has changed; gauges are unavailable.")

        return
    end

    if icon_definition.style[FILL_STYLE_ID] then
        return
    end

    local base_style = icon_definition.style.icon
    local base_size = base_style and base_style.size

    if not base_size then
        log_once("definitions", "Weapon icon definition has changed; gauges are unavailable.")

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
            strict_lifetime = true,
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

local restore_icons = function()
    for element in pairs(live_elements) do
        local widgets = element._widgets_by_name
        local icon_widget = widgets and widgets.icon
        local background = widgets and widgets.background

        if icon_widget and background then
            local icon_style = icon_widget.style.icon
            local from = icon_style.default_color
            local to = background.style.line.highlight_color
            local progress = element._wield_anim_progress or 0

            hide_fill(icon_widget)

            for i = 2, 4 do
                icon_style.color[i] = (to[i] - from[i]) * progress + from[i]
            end

            icon_widget.dirty = true
        end

        live_elements[element] = nil
    end
end

local cooldown_fraction = function(element, slot, tweak_data)
    local duration = (tweak_data.cooldown or 0) + (tweak_data.active_duration or 0)
    local data = element._data
    local player = data and data.player
    local player_unit = player and player.player_unit
    local weapon_extension = player_unit and ScriptUnit.has_extension(player_unit, "weapon_system")
    local weapons = weapon_extension and weapon_extension._weapons
    local weapon = weapons and weapons[slot]
    local special = weapon and weapon.weapon_special_implementation
    local recovery_time = special and special._next_charge_recovery_time

    if not recovery_time then
        log_once("cooldown", "Weapon special cooldown data was not found; cooldown gauges are unavailable.")

        return
    end

    if duration <= 0 or not Managers.time:has_timer("gameplay") then
        return
    end

    local fraction = 1 - (recovery_time - Managers.time:time("gameplay")) / duration

    return fraction < 0 and 0 or fraction > MAX_PENDING_FRACTION and MAX_PENDING_FRACTION or fraction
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

            live_elements[self] = true

            local tier_pending
            local dimmed
            local weapon_template = self._weapon_template
            local tweak_data = weapon_template and weapon_template.weapon_special_tweak_data
            local max_charges = fill_style and current_weapon_colours.gauge_enabled and tweak_data and (tweak_data.max_charges or tweak_data.max_num_charges)
            local live_max_charges = max_charges and self._slot_component.max_num_special_charges

            if live_max_charges and live_max_charges > 0 then
                max_charges = live_max_charges
            end

            if tiers then
                local cost = tweak_data and tweak_data.num_charges_to_consume_on_activation
                local charges = self._slot_component.num_special_charges

                if not cost or cost <= 0 or not charges then
                    hide_fill(icon_widget)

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
                        hide_fill(icon_widget)

                        return
                    end

                    buff_active = buff_extension:has_buff_using_buff_template(buff_name)
                end

                if buff_name and not blessed then
                    special_active = buff_active
                else
                    special_active = self._slot_component.special_active

                    if special_active == nil then
                        hide_fill(icon_widget)

                        return
                    end
                end

                local current_num_activations = self._slot_component.num_special_charges
                local inactive = current_weapon_colours[2]
                local active = current_weapon_colours[3]
                local cooldown = current_weapon_colours[4]
                local is_cooldown

                if current_weapon.gauge_heat then
                    local overheat_state = self._slot_component.overheat_state

                    is_cooldown = overheat_state == "lockout" or overheat_state == "soft_lockout"
                else
                    is_cooldown = cooldown and not special_active and current_num_activations == 0
                end

                if blessed and buff_active then
                    target_color = special_active and blessed[2] or blessed[1]
                else
                    target_color = is_cooldown and cooldown or (special_active and active or inactive)
                end

                local gauge_color = current_weapon_colours.gauge

                if current_weapon.gauge_heat then
                    local heat = self._slot_component.overheat_current_percentage

                    if gauge_color and fill_style and current_weapon_colours.gauge_enabled and heat and heat > 0 then
                        fill_fraction = heat > 1 and 1 or heat
                        fill_color = gauge_color
                    end
                elseif current_weapon.gauge_cooldown then
                    if gauge_color and max_charges and current_num_activations == 0 then
                        fill_fraction = cooldown_fraction(self, slot, tweak_data)
                        fill_color = gauge_color
                    end
                elseif gauge_color and max_charges and max_charges > 0 and current_num_activations then
                    fill_fraction = current_num_activations / max_charges

                    if fill_fraction > 1 then
                        fill_fraction = 1
                    end

                    fill_color = gauge_color
                end

                if fill_fraction and (special_active or is_cooldown) and gauge_style.follows_state(current_weapon) then
                    dimmed = gauge_style.fill_width(icon_style.size[1], fill_fraction) > 0
                    fill_color = target_color
                end
            end

            local color_changed = false
            for i = 2, 4 do 
                local channel = dimmed and gauge_style.dim(target_color[i]) or target_color[i]

                if icon_style.color[i] ~= channel then
                    icon_style.color[i] = channel
                    color_changed = true
                end
            end
            if color_changed then
                icon_widget.dirty = true
            end

            if fill_fraction then
                local fill_changed = false
                local fill_style_color = fill_style.color
                local fill_size = fill_style.size
                local icon_size = icon_style.size
                local width = gauge_style.fill_width(icon_size[1], fill_fraction)
                local alpha = icon_style.color[1]

                if tier_pending then
                    alpha = alpha * 0.5
                end

                if fill_size[1] ~= width or fill_size[2] ~= icon_size[2] then
                    fill_size[1] = width
                    fill_size[2] = icon_size[2]
                    fill_style.uvs[1][1] = 1 - width / icon_size[1]
                    fill_changed = true
                end

                if fill_style_color[1] ~= alpha then
                    fill_style_color[1] = alpha
                    fill_changed = true
                end

                for i = 2, 4 do
                    if fill_style_color[i] ~= fill_color[i] then
                        fill_style_color[i] = fill_color[i]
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

local wielded_weapon_name = function()
    local player_manager = Managers.player
    local player = player_manager and player_manager:local_player_safe(1)
    local player_unit = player and player.player_unit
    local unit_data = player_unit and ScriptUnit.has_extension(player_unit, "unit_data_system")
    local inventory = unit_data and unit_data:read_component("inventory")
    local slot = inventory and inventory.wielded_slot

    if slot == "slot_primary" or slot == "slot_secondary" then
        return inventory[slot]
    end
end

mod:hook(CLASS.UIManager, "open_view", function(func, self, view_name, ...)
    if view_name == OPTIONS_VIEW then
        local weapon_name = wielded_weapon_name()

        if weapon_name and valid_weapons[weapon_name] then
            mod:set(SELECTOR_ID, weapon_name)
        end
    end

    return func(self, view_name, ...)
end)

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

mod.on_disabled = restore_icons

mod.on_unload = function()
    restore_icons()
    options_icons.unload()
    mod.initialized = false
    current_weapons = {}
    weapon_colors = {}
end

mod.on_setting_changed = get_colours
mod.on_settings_reset = get_colours

