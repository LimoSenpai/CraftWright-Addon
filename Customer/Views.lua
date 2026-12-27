-- The Chat Orders page shows one view at a time: the orders with the analytics below
-- them, or one of the views that other files add here. Each has a tab at the top.
local Craftwright = select(2, ...)

local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

Craftwright.Views = {}
local Views = Craftwright.Views

local ORDERS = 'orders'
Views.CRAFTERS = 'crafters'

local views = { { key = ORDERS, title = L('Orders') } }
local current = ORDERS

-- Create: makes the frame of the view. Called the first time it is opened.
-- setting: the tab is only there while this setting is on.
function Views:Add(key, title, Create, setting)
    table.insert(views, { key = key, title = title, Create = Create, setting = setting })
end

local function ShowOrders(shown)
    local browse = CraftwrightCraftingOrderPage.BrowseFrame
    local analytics = Craftwright.DB.analytics.enabled and true or false
    browse.OrderList:SetShown(shown)
    browse.AnalyticsTable:SetShown(shown and analytics)
    browse.ResizeButton:SetShown(shown and analytics)
    -- Turning analytics on or off would bring back the tables we just hid.
    browse.ResetAnalyticsButton:SetShown(shown)
    browse.AllCraftersBar:SetShown(shown)
end

function Views:Open(key)
    if key == current then
        return
    end
    current = key

    ShowOrders(key == ORDERS)
    local browse = CraftwrightCraftingOrderPage.BrowseFrame
    browse.BusyCheckButton:SetShown(key ~= Views.CRAFTERS)
    browse.CustomExplanationsButton:SetShown(key ~= Views.CRAFTERS)
    for _, view in ipairs(views) do
        local open = view.key == key
        if open and view.Create and not view.frame then
            view.frame = view.Create()
        end
        if view.frame then
            view.frame:SetShown(open)
        end
        view.tab:SetSelected(open)
    end
end

function Views:IsOpen(key)
    return key == current
end

function Views:OpenOrders()
    self:Open(ORDERS)
end

-- Lines up the tabs that are turned on, and the addon toggle button after them.
function Views:UpdateTabs()
    local browse = CraftwrightCraftingOrderPage.BrowseFrame
    local last = nil
    for _, view in ipairs(views) do
        local shown = not view.setting or Craftwright.DB.settings[view.setting] ~= false
        view.tab:SetShown(shown)
        if shown then
            view.tab:ClearAllPoints()
            if last then
                view.tab:SetPoint('LEFT', last, 'RIGHT', 2, 0)
            else
                view.tab:SetPoint('BOTTOMLEFT', browse, 'TOPLEFT', 64, -57) -- Beside the portrait
            end
            last = view.tab
        elseif view.key == current then
            self:OpenOrders()
        end
    end
    browse.AddonToggleButton:SetPoint('LEFT', last, 'RIGHT', 12, 0)
end

Craftwright_ViewTabMixin = {}

function Craftwright_ViewTabMixin:Init(view)
    self.view = view
    view.tab = self
    self.Text:SetText(view.title)
    self:SetWidth(self.Text:GetStringWidth() + 32)
    self:SetSelected(view.key == current)
end

function Craftwright_ViewTabMixin:SetSelected(selected)
    self.selected = selected
    self.Underline:SetShown(selected)
end

function Craftwright_ViewTabMixin:OnClick()
    PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
    Views:Open(self.view.key)
end

Craftwright.Utils.onLoad(function()
    local browse = CraftwrightCraftingOrderPage.BrowseFrame
    browse.viewTabs = {}
    for i, view in ipairs(views) do
        local tab = CreateFrame('Button', nil, browse, 'Craftwright_ViewTabTemplate')
        tab:Init(view)
        browse.viewTabs[i] = tab
    end
    Views:UpdateTabs()
end)
