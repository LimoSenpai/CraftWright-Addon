local Craftwright = select(2, ...)

Craftwright.LOCAL = {}

-- Swap this with the real implementation so anything not localized will stand
-- out as not ~'s.
--[[
---@param ID Craftwright.LOCALIZATION_IDS
function Craftwright.LOCAL:GetText(ID)
    local result = Craftwright.L[ID]
    if result then
        return string.rep("~", #result)
    end
    return nil;
end
]]

function Craftwright.LOCAL:Exists(ID)
    return Craftwright.L[ID] ~= nil
end

function Craftwright.LOCAL:GetText(ID)
    return Craftwright.L[ID] or ID
end
