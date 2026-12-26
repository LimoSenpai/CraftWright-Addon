local Craftwright = select(2, ...)

local LID = Craftwright.CONST.TEXT;
local function L(id)
    return Craftwright.LOCAL:GetText(id);
end

CraftwrightScannerMenuMixin = {}

CraftwrightPageButtonMixin = {}

function CraftwrightScannerMenuMixin:OnLoad()
    self.pulseLocks = {};
    self.previewUntil = 0;
    self.alertTime = 0;
end

-- This is our only always visible frame, so we give it a generic map of
-- callbacks so the entire addon can use it for event registrations that might
-- only fire on a visible frame.
local eventCallbacks = {}
function CraftwrightScannerMenuMixin:RegisterEventCallback(event, callback)
    local callbacks = Craftwright.Utils.saved(eventCallbacks, event, {});
    self:RegisterEvent(event);
    table.insert(callbacks, callback);
end

function CraftwrightScannerMenuMixin:UnregisterEventCallback(event, callback)
    local callbacks = eventCallbacks[event];
    if callbacks then
        for i, cb in ipairs(callbacks) do
            if cb == callback then
                table.remove(callbacks, i);
                return;
            end
        end
    end
end

function CraftwrightPageButtonMixin:OnEnter()
    GameTooltip:SetOwner(self, "ANCHOR_TOP");
    GameTooltip:SetText(Craftwright.Utils.PopulateBinds(LID.TOGGLE_CHAT_TOOLTIP, "CRAFTWRIGHT_TOGGLE"), 1, 1, 1);
    for _, click in ipairs(Craftwright.CONST.BUTTON_CLICKS) do
        local chosen = Craftwright.Utils.GetSetting("button_" .. click);
        for _, action in ipairs(Craftwright.CONST.BUTTON_CLICK_ACTIONS) do
            if action.key == chosen and chosen ~= "nothing" then
                GameTooltip:AddLine(string.format(L("button." .. click .. ".line"), L(action.name)));
            end
        end
    end
    GameTooltip:Show();
    self.PortraitBorder:SetAtlas("Soulbinds_Tree_Ring");
    self.GlowUp:Show()
end

function CraftwrightPageButtonMixin:OnLeave()
    GameTooltip:Hide();
    self.PortraitBorder:SetAtlas("Soulbinds_Tree_Ring_Disabled");
    self.GlowUp:Hide()
end

function CraftwrightPageButtonMixin:UpdateIcon(icon)
    -- Set the icon the most appropriate current profession - the one they are
    -- near the table for, the last profession they opened, or as a fallback,
    -- blacksmithing.
    local icon = icon or Craftwright.Utils.GetCurrentProfessionIcon();
    self.Portrait:SetTexture(icon or 4620670);
end

-- Purple stars that twinkle around the icon while someone asks for spark gear.
local SPARKLES = { -- x, y, size, and when it lights up
    { -24, 21, 36, 0 },
    { 23, -20, 32, 0.35 },
    { 25, 12, 22, 0.8 },
    { -19, -24, 26, 1.15 },
    { 9, 25, 28, 1.5 },
    { -26, -4, 20, 1.8 },
}
local SPARKLE_ROUND, SPARKLE_RISE, SPARKLE_FALL = 2.7, 0.3, 0.6 -- Seconds

function CraftwrightPageButtonMixin:CreateSparkles()
    self.sparkles = {};
    for _, info in ipairs(SPARKLES) do
        local x, y, size, delay = unpack(info);
        local star = self:CreateTexture(nil, "OVERLAY", nil, 2);
        star:SetTexture("Interface\\AddOns\\Craftwright\\Media\\sparkle.png");
        star:SetVertexColor(0.9, 0.75, 1); -- Lighter than the purple behind it
        star:SetBlendMode("ADD");
        star:SetSize(size, size);
        star:SetPoint("CENTER", x, y);
        star:SetAlpha(0);

        local twinkle = star:CreateAnimationGroup();
        twinkle:SetLooping("REPEAT");
        local rise = twinkle:CreateAnimation("Alpha");
        rise:SetFromAlpha(0);
        rise:SetToAlpha(1);
        rise:SetStartDelay(delay);
        rise:SetDuration(SPARKLE_RISE);
        local fall = twinkle:CreateAnimation("Alpha");
        fall:SetFromAlpha(1);
        fall:SetToAlpha(0);
        fall:SetStartDelay(delay + SPARKLE_RISE);
        fall:SetDuration(SPARKLE_FALL);
        -- Every star takes equally long, so they stay out of step.
        fall:SetEndDelay(SPARKLE_ROUND - delay - SPARKLE_RISE - SPARKLE_FALL);
        local grow = twinkle:CreateAnimation("Scale");
        grow:SetScaleFrom(0.4, 0.4);
        grow:SetScaleTo(1, 1);
        grow:SetStartDelay(delay);
        grow:SetDuration(SPARKLE_RISE + SPARKLE_FALL);

        table.insert(self.sparkles, twinkle);
    end
end

function CraftwrightPageButtonMixin:SetSparkling(sparkling)
    if sparkling and not self.sparkles then
        self:CreateSparkles();
    end
    for _, twinkle in ipairs(self.sparkles or {}) do
        if sparkling then
            twinkle:Play();
        else
            twinkle:Stop();
        end
    end
end

-------------------------------------------------------------------------------
-- When the button is on the screen
-------------------------------------------------------------------------------

local HIDING_INSTANCES = { party = true, raid = true, pvp = true, arena = true, scenario = true };
local PREVIEW_SECONDS = 10;

-- The player wants the button out of the way here, whatever else is going on.
function CraftwrightScannerMenuMixin:IsBlocked()
    if self.inCombat and Craftwright.Utils.GetSetting("button_hide_in_combat") then
        return true;
    end
    if Craftwright.Utils.GetSetting("button_hide_in_instances") then
        local _, instanceType = IsInInstance();
        return HIDING_INSTANCES[instanceType] or false;
    end
    return false;
end

function CraftwrightScannerMenuMixin:IsAlertRecent()
    return time() - self.alertTime < Craftwright.Utils.GetSetting("customer_timeout") * 60;
end

-- Is there an order the player hasn't looked at, and that is still in the list?
function CraftwrightScannerMenuMixin:HasNewOrder()
    if self.hasBanner then
        return true;
    end
    for _, enabled in pairs(self.pulseLocks) do
        if enabled then
            return self:IsAlertRecent();
        end
    end
    return false;
end

function CraftwrightScannerMenuMixin:ShouldBeShown()
    if self:IsBlocked() then
        return false;
    end
    if GetTime() < self.previewUntil then
        return true;
    end

    local visibility = Craftwright.Utils.GetSetting("button_visibility");
    if visibility == Craftwright.CONST.BUTTON_ALWAYS then
        return self.hasProxyOrder or not self.inCinematic;
    end
    if not self.isScanning and not self.hasProxyOrder then
        return false;
    end
    return visibility ~= Craftwright.CONST.BUTTON_FOR_ORDERS or self:HasNewOrder();
end

function CraftwrightScannerMenuMixin:RefreshVisibility()
    local shown = self:ShouldBeShown();
    if shown == self:IsShown() then
        return;
    end

    if not shown then
        -- Keep the banner for when we are back.
        if self.hasBanner and self:IsBlocked() then
            self.missedAlert = self.lastAlert;
        end
        self:Hide();
        return;
    end

    self:Show();
    for _, enabled in pairs(self.pulseLocks) do
        if enabled then
            self.PageButton.MinimapLoopPulseAnim:Play();
            break
        end
    end
    local missed = self.missedAlert;
    self.missedAlert = nil;
    if missed and missed.order == Craftwright.State.activeOrder and self:IsAlertRecent() then
        self:TriggerAlert(missed.text, missed.order);
    end
end

-- Takes the arguments of the events in RegisterEnableDisableCallback.
function CraftwrightScannerMenuMixin:UpdateFrameVisibility(event)
    self.isScanning = Craftwright.Utils.IsScanningEnabled(event);
    self.inCinematic = event == "CINEMATIC_START" or event == "PLAY_MOVIE";
    self.hasProxyOrder = false;
    self:RefreshVisibility();
end

-- A linked account found an order, which counts wherever we are.
function CraftwrightScannerMenuMixin:ShowForProxyOrder()
    self.hasProxyOrder = true;
    self:RefreshVisibility();
end

function CraftwrightScannerMenuMixin:OnBannerEnded()
    self.hasBanner = false;
    self:RefreshVisibility();
end

-- Show the button for a moment, so you can see what a setting does to it.
function CraftwrightScannerMenuMixin:Preview()
    self.previewUntil = GetTime() + PREVIEW_SECONDS;
    self:RefreshVisibility();

    if self.previewTimer then
        self.previewTimer:Cancel();
    end
    self.previewTimer = C_Timer.NewTimer(PREVIEW_SECONDS, function()
        self.previewTimer = nil;
        if self:IsShown() and self.PageButton:IsMouseOver() then
            self:Preview(); -- They may be dragging it.
        else
            self.previewUntil = 0;
            self:RefreshVisibility();
        end
    end);
end

function CraftwrightScannerMenuMixin:SetPulseLock(lock, enabled)
    self.pulseLocks[lock] = enabled;
end

function CraftwrightScannerMenuMixin:TriggerPulseLock(lock)
    local enabled = true;
    self:SetPulseLock(lock, enabled)
    self:RefreshVisibility();
    self.PageButton.MinimapLoopPulseAnim:Play();
end

function CraftwrightScannerMenuMixin:HidePulse(lock)
    self:SetPulseLock(lock, false);
    local enabled = false;
    for k, v in pairs(self.pulseLocks) do
        if (v) then
            enabled = true;
            break
        end
    end

    -- If there are no other reasons to show the pulse, hide it
    if (not enabled) then
        self.PageButton.MinimapLoopPulseAnim:Stop();
    end
    self:RefreshVisibility();
end

function CraftwrightScannerMenuMixin:ClearPulses()
    for k, v in pairs(self.pulseLocks) do
        self.pulseLocks[k] = false;
    end
    self.isSparkAlert = false;
    self.PageButton.MinimapLoopPulseAnim:Stop();
    self.PageButton.MinimapAlertAnim:Stop()
    self.hasBanner = false;
    self.missedAlert = nil;
    self:RefreshVisibility();
end

local bannerDirection = nil;
local function UpdateBannerDirection()
    local setting = Craftwright.Utils.GetSetting("banner_direction");

    -- Flip the anchors so the pop-out goes in the desired direction. This will
    -- usually be a no-op unless the setting has changed.
    if setting ~= bannerDirection then
        if bannerDirection ~= nil or setting == Craftwright.CONST.RIGHT then
            Craftwright.Frames.flipTextureHorizontally(CraftwrightScannerMenu.PageButton.AlertBG)
        end
        local isLeft = setting == Craftwright.CONST.LEFT;
        local point = isLeft and "RIGHT" or "LEFT";
        local relativePoint = isLeft and "LEFT" or "RIGHT";

        CraftwrightScannerMenu.PageButton.AlertBG:ClearAllPoints();
        CraftwrightScannerMenu.AlertBGButton:ClearAllPoints();
        CraftwrightScannerMenu.PageButton.AlertText:ClearAllPoints();

        CraftwrightScannerMenu.PageButton.AlertBG:SetPoint(point, CraftwrightScannerMenuButton, "CENTER");
        CraftwrightScannerMenu.AlertBGButton:SetPoint(point, CraftwrightScannerMenuButton, "CENTER");
        CraftwrightScannerMenu.PageButton.AlertText:SetPoint(point, CraftwrightScannerMenuButton, relativePoint,
            isLeft and -8 or 8, 0);

        -- The banner starts at the middle of the icon. Leave the clicks on the icon to
        -- the icon, or a right click there would dismiss the customer.
        CraftwrightScannerMenu.AlertBGButton:SetHitRectInsets(isLeft and 0 or 17, isLeft and 22 or 0, 0, 0);

        -- Avoid the wrong justification being cached. Seems to only matter in
        -- testing with the same message repeatedly.
        CraftwrightScannerMenu.PageButton.AlertText:SetText("");
        CraftwrightScannerMenu.PageButton.AlertText:SetJustifyH(point);
    end
    bannerDirection = setting;
end

-- The banner starts at the middle of the icon and its text at the icon's edge. Make it
-- fit the text, with some room at the end where its picture fades out.
local MIN_BANNER_WIDTH = 250;
local function UpdateBannerWidth()
    local button = CraftwrightScannerMenu.PageButton;
    local width = math.max(MIN_BANNER_WIDTH, button:GetWidth() / 2 + 8 + button.AlertText:GetStringWidth() + 40);
    button.AlertBG:SetWidth(width);
    CraftwrightScannerMenu.AlertBGButton:SetWidth(width);
end

local bannerTimeout = nil;
local function UpdateAlertDuration()
    local setting = Craftwright.Utils.GetSetting("banner_timeout");
    if setting ~= bannerTimeout then
        local animation = CraftwrightScannerMenu.PageButton.MinimapAlertAnim;
        animation.AlertTextFade:SetStartDelay(setting);
        animation.AlertBGFade:SetStartDelay(setting);
        animation.AlertLightFade:SetStartDelay(setting);
        animation.AlertBGShrink:SetStartDelay(setting);
    end
    bannerTimeout = setting;
end

function CraftwrightScannerMenuMixin:TriggerAlert(text, order)
    -- A banner that was kept until now is as old as its order.
    local isNew = not self.lastAlert or self.lastAlert.order ~= order;
    self.lastAlert = { text = text, order = order };
    if isNew then
        self.alertTime = time();
        -- The order leaves the list then, so the button may have to go too.
        C_Timer.After(Craftwright.Utils.GetSetting("customer_timeout") * 60 + 1, function()
            self:RefreshVisibility();
        end);
    end
    if self:IsBlocked() then
        self.missedAlert = self.lastAlert;
        return;
    end
    self.hasBanner = true;
    self:RefreshVisibility();

    UpdateBannerDirection();
    UpdateAlertDuration();
    self.PageButton:UpdateIcon();
    self.PageButton.AlertText:SetText(text);
    UpdateBannerWidth();

    -- Purple if they ask for spark gear, which people want most.
    local response = Craftwright.OrderToResponse(order);
    self.isSparkAlert = response ~= nil and Craftwright.IsSparkGear(response.recipeID);
    if self.isSparkAlert then
        self.PageButton.AlertBG:SetVertexColor(Craftwright.CONST.SPARK_COLOR:GetRGB());
    else
        self.PageButton.AlertBG:SetVertexColor(1, 1, 1);
    end

    self.PageButton.MinimapAlertAnim:Play();
    self.hasBanner = true; -- Playing it again may have ended the previous one.
    self:RefreshVisibility();
    self.PageButton:SetSparkling(self.isSparkAlert);
end

function CraftwrightScannerMenuMixin:ClearAlert(order)
    if order == Craftwright.State.activeOrder then
        Craftwright.State.activeOrder = nil;
        self:ClearPulses()
        self.AlertBGButton.HighlightTexture:Hide()
    end
end

-- click: one of BUTTON_CLICKS
local function DoClickAction(click)
    local action = Craftwright.Utils.GetSetting("button_" .. click);
    if action == "config" then
        Craftwright.Frames.ConfigPage:ToggleVisibility();
    elseif action == "options" then
        GameTooltip:Hide();
        Craftwright.Settings:Toggle();
    elseif action ~= "nothing" then
        Craftwright.ToggleView(action);
    end
end

function CraftwrightPageButtonMixin:OnClick(button)
    -- The key binding has no button. It may have Shift in it, so ask about that last.
    if button == "RightButton" then
        DoClickAction(IsShiftKeyDown() and "shift_right_click" or "right_click");
    elseif button == "LeftButton" and IsShiftKeyDown() then
        DoClickAction("shift_left_click");
    else
        Craftwright.ToggleOrdersPage();
    end
end

CraftwrightBannerMixin = {}

function CraftwrightBannerMixin:OnClick(button)
    if Craftwright.State.activeOrder then
        Craftwright.GreetCustomer(button, Craftwright.State.activeOrder)
        self:GetParent():ClearAlert(Craftwright.State.activeOrder)
    end
end

local bannerTooltip = Craftwright.Utils.ChatHistoryTooltip:new();
function CraftwrightBannerMixin:OnEnter()
    if Craftwright.State.activeOrder then
        bannerTooltip:Show("CraftwrightChatHistoryBannerTooltip", self, Craftwright.State.activeOrder,
            string.format(L("Customer Request"), Craftwright.NameAndRealmToName(Craftwright.State.activeOrder.customerName)),
            true);
        self.HighlightTexture:Show()
    end
end

function CraftwrightBannerMixin:OnLeave()
    bannerTooltip:Hide();
    self.HighlightTexture:Hide()
end

function Craftwright.UpdateAlertIconScale()
    local scale = Craftwright.DB.settings.alert_icon_scale or
        Craftwright.CONST.DEFAULT_SETTINGS.alert_icon_scale;
    CraftwrightScannerMenu:SetScale(scale / 100);
end

-- Grow and shrink around the middle. Once the button was dragged, its position is
-- measured from the edge of the screen, and it would move away with the scale.
function Craftwright.ResizeAlertIcon()
    local button = CraftwrightScannerMenu.PageButton;
    local x, y = button:GetCenter();
    local oldScale = button:GetEffectiveScale();
    Craftwright.UpdateAlertIconScale();
    if x and button:IsUserPlaced() then
        local ratio = oldScale / button:GetEffectiveScale();
        button:ClearAllPoints();
        button:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * ratio, y * ratio);
    end
    CraftwrightScannerMenu:Preview();
end

Craftwright.Utils.onLoad(function()
    local frame = CraftwrightScannerMenu
    frame:SetParent(UIParent);
    Craftwright.Frames.MainButton = frame.PageButton;
    Craftwright.Frames.makeMovable(frame.PageButton)

    Craftwright.UpdateAlertIconScale();

    frame:SetScript("OnEvent", function(self, event, ...)
        local callbacks = eventCallbacks[event];
        if callbacks then
            for _, callback in ipairs(callbacks) do
                callback(event, ...)
            end
        end
    end)

    local function DoUpdateFrameVisibility(...)
        frame:UpdateFrameVisibility(...);
    end

    Craftwright.Utils.RegisterEnableDisableCallback(DoUpdateFrameVisibility)

    -- Our frames aren't protected, so they can be shown and hidden in combat.
    frame.inCombat = InCombatLockdown();
    frame:RegisterEventCallback("PLAYER_REGEN_DISABLED", function()
        frame.inCombat = true;
        frame:RefreshVisibility();
    end)
    frame:RegisterEventCallback("PLAYER_REGEN_ENABLED", function()
        frame.inCombat = false;
        frame:RefreshVisibility();
    end)
    frame:RegisterEventCallback("PLAYER_ENTERING_WORLD", function()
        frame:RefreshVisibility();
    end)

    frame.PageButton:UpdateIcon();

    DoUpdateFrameVisibility();
end)
