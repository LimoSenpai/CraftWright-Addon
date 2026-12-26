local Craftwright = select(2, ...)

function Craftwright.MakeTextWhite(text)
    return "|cFFFFFFFF" .. text .. "|r";
end

function Craftwright.GameTooltip_AddWhite(left)
    GameTooltip:AddLine(left, 255, 255, 255, true)
end

function Craftwright.GameTooltip_AddDoubleWhite(left, right)
    GameTooltip:AddDoubleLine(left, right, 255, 255, 255, 255, 255, 255)
end
