-- The items that customers ask for and none of your characters can make.
--
-- Three places show them, to find out which one works best:
--   A: a tab of its own
--   B: a line in the details of the 'Professions' tab, see Overview.lua
--   C: a switch that leaves only these in the request list below the orders
local Craftwright = select(2, ...)

local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

Craftwright.WorthLearning = {}
local WorthLearning = Craftwright.WorthLearning

local VIEW = 'worth_learning'
local ROWS = 20 -- Nothing scrolls, the rest is not worth it anyway.
local ROW_HEIGHT = 24

local outputs = {} -- [recipe] = the items it makes. Looked up once, they never change.
local loading = false

-- [item] = true for everything that any of your characters has learned to make.
-- Returns nil while we are still looking the recipes up.
local function GetKnown()
    local known, missing = {}, {}
    for _, character in pairs(Craftwright.DB.characters or {}) do
        for _, profession in pairs(character.professions or {}) do
            for recipeID, recipe in pairs(profession.recipes or {}) do
                if recipe.scan_state ~= Craftwright.CONST.RECIPE_STATES.UNLEARNED then
                    if not outputs[recipeID] then
                        missing[recipeID] = true
                    end
                    for _, itemID in ipairs(outputs[recipeID] or {}) do
                        known[itemID] = true
                    end
                end
            end
        end
    end

    if not next(missing) then
        return known
    end
    if not loading then
        loading = true
        local perFrame = 10
        Craftwright.TimeSlice(missing, perFrame, function(recipeID)
            local recipe = C_TradeSkillUI.GetRecipeInfo(recipeID)
            outputs[recipeID] = recipe and Craftwright.Utils.GetOutputItems(recipe) or {}
        end, function()
            loading = false
            C_Timer.After(0, function() -- Small lists finish right away, inside this call.
                Craftwright.Events:Emit('WORTH_LEARNING_CHANGED')
            end)
        end)
    end
    return nil
end

-- The requested items nobody can make, the most requested first: { itemID, ppID,
-- count, last }. Only those of one profession, if given. Nil while loading.
function WorthLearning.Get(profession)
    local known = GetKnown()
    if not known then
        return nil
    end
    local items = {}
    for itemID, item in pairs(Craftwright.DB.analytics.seen_items or {}) do
        local count = #item.times
        if not known[itemID] and count > 0 and (not profession or item.ppID == profession) then
            local last = item.times[count]
            table.insert(items, {
                itemID = itemID,
                ppID = item.ppID,
                count = count,
                last = type(last) == 'table' and last.t or last,
            })
        end
    end
    table.sort(items, function(lhs, rhs)
        if lhs.count ~= rhs.count then
            return lhs.count > rhs.count
        end
        return lhs.last > rhs.last
    end)
    return items
end

-- The seen items for the request list, after the switch (C).
function WorthLearning.FilterSeenItems(seenItems)
    if not Craftwright.DB.analytics.only_missing then
        return seenItems
    end
    local known = GetKnown()
    local filtered = {}
    for itemID, item in pairs(seenItems) do
        if known and not known[itemID] then
            filtered[itemID] = item
        end
    end
    return filtered
end

-------------------------------------------------------------------------------
-- A: the tab
-------------------------------------------------------------------------------

local function Ago(timestamp)
    return string.format(L('worth.ago'), Craftwright.Utils.FormatDuration(time() - timestamp))
end

local function CreateRow(view, index)
    local row = CreateFrame('Frame', nil, view)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint('TOPLEFT', 12, -36 - (index - 1) * ROW_HEIGHT)
    row:SetPoint('TOPRIGHT', -12, -36 - (index - 1) * ROW_HEIGHT)
    row:EnableMouse(true)

    row.Icon = row:CreateTexture(nil, 'ARTWORK')
    row.Icon:SetSize(16, 16)
    row.Icon:SetPoint('LEFT', 2, 0)

    local function Text(left, width)
        local text = row:CreateFontString(nil, 'ARTWORK', 'GameFontHighlight')
        text:SetPoint('LEFT', left, 0)
        text:SetWidth(width)
        text:SetJustifyH('LEFT')
        text:SetWordWrap(false)
        return text
    end
    row.Item = Text(24, 480)
    row.Profession = Text(520, 220)
    row.Asked = Text(750, 90)
    row.Last = Text(850, 160)

    row:SetScript('OnEnter', function()
        GameTooltip:SetOwner(row, 'ANCHOR_RIGHT')
        GameTooltip:SetItemByID(row.itemID)
        GameTooltip:Show()
    end)
    row:SetScript('OnLeave', function()
        GameTooltip:Hide()
    end)
    return row
end

local function Refresh(view)
    local items = Craftwright.DB.analytics.enabled and WorthLearning.Get()
    local message = not Craftwright.DB.analytics.enabled and L('overview.no_analytics')
        or not items and L('worth.loading')
        or #items == 0 and L('worth.nothing')
    view.Message:SetText(message or '')
    view.Header:SetShown(not message)

    local shown = message and 0 or math.min(#items, ROWS)
    for i = 1, shown do
        local data = items[i]
        local row = view.rows[i] or CreateRow(view, i)
        view.rows[i] = row
        row.itemID = data.itemID
        row.Profession:SetText(data.ppID and Craftwright.Utils.ColorizedProfessionNameByID(data.ppID) or '?')
        row.Asked:SetText(data.count .. 'x')
        row.Last:SetText(Ago(data.last))
        local item = Item:CreateFromItemID(data.itemID)
        item:ContinueOnItemLoad(function()
            if row.itemID == data.itemID then
                row.Icon:SetTexture(item:GetItemIcon())
                row.Item:SetText(item:GetItemQualityColor().color:WrapTextInColorCode(item:GetItemName()))
            end
        end)
        row:Show()
    end
    for i = shown + 1, #view.rows do
        view.rows[i]:Hide()
    end
end

Craftwright.Views:Add(VIEW, L('Worth learning'), function()
    local browse = CraftwrightCraftingOrderPage.BrowseFrame
    local view = CreateFrame('Frame', nil, browse)
    view:SetPoint('TOPLEFT', browse.CraftersPage, 'TOPLEFT')
    view:SetPoint('BOTTOMRIGHT', browse.CraftersPage, 'BOTTOMRIGHT')
    view.rows = {}

    local background = view:CreateTexture(nil, 'BACKGROUND')
    background:SetPoint('TOPLEFT', 3, -3)
    background:SetPoint('BOTTOMRIGHT', -3, 3)
    background:SetColorTexture(0, 0, 0, 0.3)

    view.Header = CreateFrame('Frame', nil, view)
    view.Header:SetPoint('TOPLEFT', 12, -10)
    view.Header:SetPoint('TOPRIGHT', -12, -10)
    view.Header:SetHeight(22)
    for _, column in ipairs({ { 24, 'Item' }, { 520, 'Profession' }, { 750, 'worth.asked' }, { 850, 'worth.last' } }) do
        local text = view.Header:CreateFontString(nil, 'ARTWORK', 'GameFontHighlightSmall')
        text:SetPoint('LEFT', column[1], 0)
        text:SetTextColor(0.74, 0.74, 0.74)
        text:SetText(L(column[2]))
    end
    local line = view.Header:CreateTexture(nil, 'ARTWORK')
    line:SetPoint('BOTTOMLEFT')
    line:SetPoint('BOTTOMRIGHT')
    line:SetHeight(1)
    line:SetColorTexture(1, 1, 1, 0.12)

    view.Message = view:CreateFontString(nil, 'ARTWORK', 'GameFontHighlight')
    view.Message:SetPoint('TOP', 0, -40)

    view:SetScript('OnShow', Refresh)
    Craftwright.Events:Register('WORTH_LEARNING_CHANGED', function()
        if view:IsVisible() then
            Refresh(view)
        end
    end)
    Refresh(view)
    return view
end)

-------------------------------------------------------------------------------
-- C: the switch above the lists
-------------------------------------------------------------------------------

Craftwright.Utils.onLoad(function()
    local browse = CraftwrightCraftingOrderPage.BrowseFrame
    local check = CreateFrame('CheckButton', nil, browse, 'UICheckButtonTemplate')
    browse.OnlyMissingCheck = check
    check:SetSize(22, 22)

    local label = check:CreateFontString(nil, 'ARTWORK', 'GameFontNormal')
    label:SetPoint('LEFT', check, 'RIGHT', 2, 0)
    label:SetText(L('worth.only'))
    check.Label = label
    check:SetPoint('RIGHT', browse.CustomExplanationsButton, 'LEFT', -(label:GetStringWidth() + 14), 0)
    check:SetChecked(Craftwright.DB.analytics.only_missing and true or false)

    check:SetScript('OnClick', function(self)
        Craftwright.DB.analytics.only_missing = self:GetChecked() and true or false
        CraftwrightCraftingOrderPage:UpdateAnalytics()
    end)
    check:SetScript('OnEnter', function(self)
        GameTooltip:SetOwner(self, 'ANCHOR_TOP')
        GameTooltip:SetText(L('worth.only.tooltip'), 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    check:SetScript('OnLeave', function()
        GameTooltip:Hide()
    end)
    Craftwright.Events:Register('WORTH_LEARNING_CHANGED', function()
        if Craftwright.DB.analytics.only_missing then
            CraftwrightCraftingOrderPage:UpdateAnalytics()
        end
    end)
    Craftwright.Events:Emit('SKIN_FRAME', 'OnlyMissing', check)
end)
