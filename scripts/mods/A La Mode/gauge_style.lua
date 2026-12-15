local DIM = 0.5
local math_floor = math.floor

local M = {}

M.dim = function(channel)
    return math_floor(channel * DIM + 0.5)
end

M.fill_width = function(icon_width, fraction)
    return math_floor(icon_width * fraction + 0.5)
end

M.follows_state = function(weapon)
    return type(weapon.gauge) == "string" and not weapon.gauge_cooldown
end

return M
