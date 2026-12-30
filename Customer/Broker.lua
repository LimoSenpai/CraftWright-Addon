-- The entry for data broker displays, such as the plugins of EllesmereUI DataBars.
local ADDON = ...
local Craftwright = select(2, ...)

Craftwright.Utils.onLoad(function()
    LibStub('LibDataBroker-1.1'):NewDataObject(ADDON, {
        type = 'launcher',
        label = 'CraftWright',
        icon = 'Interface\\AddOns\\' .. ADDON .. '\\icon.tga',
        OnClick = Craftwright.LauncherClick,
        OnTooltipShow = function(tooltip)
            tooltip:AddLine('CraftWright', 1, 1, 1)
            Craftwright.AddLauncherTooltip(tooltip)
        end,
    })
end)
