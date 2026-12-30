local Rotation = {}

local rad, sin, cos = math.rad, math.sin, math.cos

---@param coords vector3
---@param rotation vector3
---@param offset vector3
---@return vector3
function Rotation.toWorld(coords, rotation, offset)
    local sx, cx = sin(rad(rotation.x)), cos(rad(rotation.x))
    local sy, cy = sin(rad(rotation.y)), cos(rad(rotation.y))
    local sz, cz = sin(rad(rotation.z)), cos(rad(rotation.z))

    local x1, z1 = cy * offset.x + sy * offset.z, -sy * offset.x + cy * offset.z
    local y2, z2 = cx * offset.y - sx * z1, sx * offset.y + cx * z1

    return vec3(coords.x + cz * x1 - sz * y2, coords.y + sz * x1 + cz * y2, coords.z + z2)
end

---@param pitch number
---@param yaw number
---@return vector3
function Rotation.direction(pitch, yaw)
    local p, z = rad(pitch), rad(yaw)

    return vec3(-sin(z) * cos(p), cos(z) * cos(p), sin(p))
end

---@param from number
---@param to number
---@return number
function Rotation.delta(from, to)
    return (to - from + 540.0) % 360.0 - 180.0
end

return Rotation
