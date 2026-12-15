local OPTIONS_VIEW = "dmf_options_view"
local OPTIONS_CLASS = "DMFOptionsView"
local BUILD_ROW = "_create_settings_widget_from_config"
local ICON_ROOT = "content/ui/materials/icons/weapons/hud/"
local GRID_WIDTH = 1000
local VALUE_WIDTH = 500
local INDENTATION = 40
local ROW_HEIGHT = 106
local ROW_SPACING = 20
local ICON_WIDTH = 256
local ICON_HEIGHT = 96
local ICON_INSET = (VALUE_WIDTH - ICON_WIDTH) / 2
local LABEL_GAP = 20
local FILL_DURATION = 1.5
local FILL_HOLD = 0.5
local STATE_FRACTION = 2 / 3

local math_min = math.min

return function(mod, valid_weapons, gauge_style)
    local weapon_by_group = {}
    local requested = {}

    for key in pairs(valid_weapons) do
        weapon_by_group[key .. "-group"] = key
    end

    local function item_icon(key)
        if not Managers.backend then
            return nil
        end

        local MasterItems = require("scripts/backend/master_items")
        local item = MasterItems.has_data() and MasterItems.item_exists(key) and MasterItems.get_item(key)
        local icon = item and item.hud_icon

        return icon ~= "" and icon or nil
    end

    local function icon_of(key)
        local icon = item_icon(key) or ICON_ROOT .. key:match("[^/]+$")

        return Application.can_get_resource("package", icon) and icon or nil
    end

    local function icon_ready(icon)
        local status = mod:package_status(icon)

        if not status then
            requested[icon] = true
            mod:load_package(icon)
        end

        return status == "loaded"
    end

    local function active_row(view, rows)
        local picker = view._color_picker
        local picked_entry = picker and picker._entry
        local hovered, focused

        for i = 1, #rows do
            local content = rows[i].content
            local hotspot = content.hotspot

            if content.drag_active or picked_entry and content.entry == picked_entry then
                return content
            end

            if hotspot and hotspot.is_hover then
                hovered = content
            elseif hotspot and (hotspot.is_focused or hotspot.is_selected) then
                focused = content
            end
        end

        return hovered or focused
    end

    local function gauge_base_id(key)
        return key .. (valid_weapons[key].gauge_cooldown and "-color_3" or "-color_1")
    end

    local function shows_state_gauge(key, setting_id)
        return (setting_id == key .. "-color_2" or setting_id == key .. "-color_3")
            and gauge_style.follows_state(valid_weapons[key])
            and mod:get(key .. "-gauge_enabled") ~= false
    end

    local function tier_fraction(key, setting_id)
        local tiers = valid_weapons[key].tiers
        local tier = tiers and tonumber(setting_id:match("%-tier_(%d+)$"))

        if not tier or mod:get(key .. "-gauge_enabled") == false then
            return nil
        end

        return tier / #tiers
    end

    local function row_colour(rows, setting_id)
        for i = 1, #rows do
            local content = rows[i].content

            if content.entry.setting_id == setting_id then
                return content.preview_color
            end
        end

        return nil
    end

    local function copy_rgb(from, to)
        for channel = 2, 4 do
            to[channel] = from[channel]
        end
    end

    local function build_row(view, config, suffix, icon, rows, key)
        local UIWidget = require("scripts/managers/ui/ui_widget")
        local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
        local width = GRID_WIDTH - INDENTATION * (config.indentation_level or 0)
        local resting_colour = Color.terminal_text_body(255, true)
        local gauge_id = key .. "-gauge"
        local base_id = gauge_base_id(key)
        local elapsed = 0
        local fill_width = 0
        local fill_colour
        local label_style = table.clone(UIFontSettings.header_2)

        label_style.text_vertical_alignment = "bottom"
        label_style.size = { width - ICON_INSET - ICON_WIDTH - LABEL_GAP, ROW_HEIGHT }

        local definition = UIWidget.create_definition({
            {
                pass_type = "text",
                value_id = "text",
                value = "",
                style = label_style,
            },
            {
                pass_type = "texture",
                value = icon,
                style = {
                    horizontal_alignment = "right",
                    vertical_alignment = "center",
                    color = Color.terminal_text_body(255, true),
                    offset = { -ICON_INSET, 0, 3 },
                    size = { ICON_WIDTH, ICON_HEIGHT },
                },
                visibility_function = function()
                    return icon_ready(icon)
                end,
                change_function = function(content, style, animations, dt)
                    local row = active_row(view, rows)
                    local setting_id = row and row.entry.setting_id
                    local colour = row and row.preview_color
                    local fraction, dimmed

                    if setting_id == gauge_id then
                        elapsed = (elapsed + (dt or 0)) % (FILL_DURATION + FILL_HOLD)
                        fraction = math_min(elapsed / FILL_DURATION, 1)
                    else
                        elapsed = 0
                        dimmed = setting_id and shows_state_gauge(key, setting_id)
                        fraction = dimmed and STATE_FRACTION or setting_id and tier_fraction(key, setting_id)
                    end

                    if fraction then
                        fill_width = gauge_style.fill_width(ICON_WIDTH, fraction)
                        fill_colour = colour
                        colour = dimmed and colour or row_colour(rows, base_id)
                    else
                        fill_width = 0
                    end

                    copy_rgb(colour or resting_colour, style.color)

                    if dimmed then
                        for channel = 2, 4 do
                            style.color[channel] = gauge_style.dim(style.color[channel])
                        end
                    end
                end,
            },
            {
                pass_type = "texture_uv",
                value = icon,
                style = {
                    horizontal_alignment = "right",
                    vertical_alignment = "center",
                    color = { 255, 255, 255, 255 },
                    offset = { -ICON_INSET, 0, 4 },
                    size = { 0, ICON_HEIGHT },
                    uvs = { { 1, 0 }, { 1, 1 } },
                },
                visibility_function = function()
                    return fill_width > 0 and icon_ready(icon)
                end,
                change_function = function(content, style)
                    style.size[1] = fill_width
                    style.uvs[1][1] = 1 - fill_width / ICON_WIDTH
                    copy_rgb(fill_colour, style.color)
                end,
            },
        }, "settings_grid_content_pivot", nil, { width, ROW_HEIGHT })

        local name = "widget_" .. suffix
        local widget = view:_create_widget(name, definition)

        widget.type = "group_header"
        widget.content.text = config.display_name

        return widget, {
            horizontal_alignment = "right",
            spacing_before = ROW_SPACING,
            size = { GRID_WIDTH, ROW_HEIGHT },
            name = name,
        }
    end

    mod:hook_safe(CLASS.BaseView, "init", function(self)
        local original = self.__class_name == OPTIONS_CLASS and self[BUILD_ROW]

        if not original then
            return
        end

        local rows_by_weapon = {}

        local function rows_of(key)
            rows_by_weapon[key] = rows_by_weapon[key] or {}

            return rows_by_weapon[key]
        end

        self[BUILD_ROW] = function(view, config, category, suffix, ...)
            local key = config.widget_type == "group_header" and weapon_by_group[config.setting_id]
            local icon = key and icon_of(key)

            if icon then
                return build_row(view, config, suffix, icon, rows_of(key), key)
            end

            local widget, alignment = original(view, config, category, suffix, ...)
            local weapon = config.widget_type == "color" and config.setting_id and config.setting_id:match("^(.+)%-[^%-]+$")

            if widget and weapon and valid_weapons[weapon] then
                local rows = rows_of(weapon)

                rows[#rows + 1] = widget
            end

            return widget, alignment
        end
    end)

    return {
        unload = function()
            if not next(requested) or not Managers.package then
                return
            end

            local ui_manager = Managers.ui

            if ui_manager and ui_manager:view_active(OPTIONS_VIEW) then
                ui_manager:close_view(OPTIONS_VIEW, true)
            end

            for icon in pairs(requested) do
                mod:unload_package(icon)
            end

            requested = {}
        end,
    }
end
