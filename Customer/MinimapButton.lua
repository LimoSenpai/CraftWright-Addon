local Craftwright = select(2, ...)

local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

-- An optional button at the edge of the minimap, off by default.

local BUTTON_SIZE = 31
local EDGE_GAP = 5 -- Between the edge of the minimap and the middle of the button

local button = nil

-- EllesmereUI collects the buttons at the minimap and places them itself.
local function IsPlacedByEllesmereUI()
    return _EBS_ManagesAddonButton ~= nil and _EBS_ManagesAddonButton(button)
end

local function UpdatePosition()
    -- Other addons may also have moved the button into a window of their own.
    if button:GetParent() ~= Minimap or IsPlacedByEllesmereUI() then
        return
    end

    local angle = math.rad(Craftwright.Utils.GetSetting('minimap_button_angle'))
    local x, y = math.cos(angle), math.sin(angle)
    -- Addons that change the shape of the minimap provide this function.
    local shape = GetMinimapShape and GetMinimapShape() or 'ROUND'
    if shape ~= 'ROUND' then
        -- Push it out from the circle to the edge of the square.
        local scale = 1 / math.max(math.abs(x), math.abs(y))
        x, y = x * scale, y * scale
    end

    button:ClearAllPoints()
    button:SetPoint(
        'CENTER',
        Minimap,
        'CENTER',
        x * (Minimap:GetWidth() / 2 + EDGE_GAP),
        y * (Minimap:GetHeight() / 2 + EDGE_GAP)
    )
end

local function FollowCursor()
    local centerX, centerY = Minimap:GetCenter()
    local cursorX, cursorY = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    local angle = math.deg(math.atan2(cursorY / scale - centerY, cursorX / scale - centerX))
    Craftwright.DB.settings.minimap_button_angle = angle % 360
    UpdatePosition()
end

local function StopDragging(self)
    self:SetScript('OnUpdate', nil)
    self:UnlockHighlight()
end

local function OnDragStart(self)
    GameTooltip:Hide()
    self:LockHighlight()
    self:SetScript('OnUpdate', FollowCursor)
end

-- Shared with the data broker entry.
function Craftwright.LauncherClick(_, mouseButton)
    GameTooltip:Hide()
    if mouseButton ~= 'RightButton' then
        Craftwright.ToggleOrdersPage()
    else
        Craftwright.Settings:Toggle()
    end
end

function Craftwright.AddLauncherTooltip(tooltip)
    tooltip:AddLine(L('minimap.click'))
    tooltip:AddLine(L('minimap.right_click'))
end

local function OnEnter(self)
    if self:GetScript('OnUpdate') then
        return -- Being dragged
    end
    GameTooltip:SetOwner(self, 'ANCHOR_LEFT')
    GameTooltip:SetText(L('Craftwright'), 1, 1, 1)
    Craftwright.AddLauncherTooltip(GameTooltip)
    if not IsPlacedByEllesmereUI() then
        GameTooltip:AddLine(L('minimap.drag'))
    end
    GameTooltip:Show()
end

local function OnLeave()
    GameTooltip:Hide()
end

local function CreateButton()
    -- Addons that collect minimap buttons find it by its parent and name.
    button = CreateFrame('Button', 'CraftwrightMinimapButton', Minimap)
    button:Hide()
    button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
    button:SetFrameStrata('MEDIUM')
    button:SetFrameLevel(8)
    button:RegisterForClicks('LeftButtonUp', 'RightButtonUp')
    button:RegisterForDrag('LeftButton')
    button:SetHighlightTexture(136477) -- UI-Minimap-ZoomButton-Highlight

    local background = button:CreateTexture(nil, 'BACKGROUND')
    background:SetTexture(136467) -- UI-Minimap-Background
    background:SetSize(24, 24)
    background:SetPoint('CENTER')

    button.icon = button:CreateTexture(nil, 'ARTWORK')
    button.icon:SetTexture('Interface\\AddOns\\Craftwright\\Media\\minimap.tga')
    button.icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    button.icon:SetSize(18, 18)
    button.icon:SetPoint('CENTER')

    local border = button:CreateTexture(nil, 'OVERLAY')
    border:SetTexture(136430) -- MiniMap-TrackingBorder
    border:SetSize(50, 50)
    border:SetPoint('TOPLEFT')

    button:SetScript('OnClick', Craftwright.LauncherClick)
    button:SetScript('OnEnter', OnEnter)
    button:SetScript('OnLeave', OnLeave)
    button:SetScript('OnDragStart', OnDragStart)
    button:SetScript('OnDragStop', StopDragging)
    button:SetScript('OnHide', StopDragging)
    Minimap:HookScript('OnSizeChanged', UpdatePosition)
end

function Craftwright.UpdateMinimapButton()
    local shown = Craftwright.Utils.GetSetting('minimap_button')
    if shown then
        UpdatePosition()
    end
    button:SetShown(shown)
    if _EBS_RelayoutAddonButtons then
        _EBS_RelayoutAddonButtons()
    end
end

Craftwright.Utils.onLoad(function()
    -- Also while it is turned off, so that addons that look for minimap buttons
    -- once after login already know it when it is turned on.
    CreateButton()
    Craftwright.UpdateMinimapButton()
end)
