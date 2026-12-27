-- The items that customers ask for and none of your characters can make.
--
-- They have a tab of their own, and a button leaves only these in the request list
-- below the orders.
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
-- count, last }. Nil while loading.
function WorthLearning.Get()
    local known = GetKnown()
    if not known then
        return nil
    end
    local items = {}
    for itemID, item in pairs(Craftwright.DB.analytics.seen_items or {}) do
        local count = #item.times
        if not known[itemID] and count > 0 then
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

-- The seen items for the request list, after the button.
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
-- The tab
-------------------------------------------------------------------------------

local function Ago(timestamp)
    return string.format(L('worth.ago'), Craftwright.Utils.FormatDuration(time() - timestamp))
end

-------------------------------------------------------------------------------
-- Sorting by a column
-------------------------------------------------------------------------------

local COLUMNS = { -- x, title, what it sorts by, whether the first click goes from the top
    { 24, 'Item', 'name', true },
    { 520, 'Profession', 'profession', true },
    { 750, 'worth.asked', 'count', false },
    { 850, 'worth.last', 'last', false },
}

local function GetSort()
    local sort = Craftwright.DB.analytics.worth_sort
    if sort then
        return sort.key, sort.ascending
    end
    return 'count', false
end

local function Value(data, key)
    if key == 'name' then
        return (C_Item.GetItemNameByID(data.itemID) or ''):lower()
    elseif key == 'profession' then
        return data.ppID and Craftwright.Utils.ProfessionNameByID(data.ppID) or ''
    end
    return data[key]
end

function WorthLearning.Sort(items, key, ascending)
    local values = {}
    for _, data in ipairs(items) do
        values[data] = Value(data, key)
    end
    table.sort(items, function(lhs, rhs)
        local a, b = values[lhs], values[rhs]
        if a ~= b then
            if ascending then
                return a < b
            end
            return a > b
        end
        if lhs.count ~= rhs.count then
            return lhs.count > rhs.count
        end
        return lhs.itemID < rhs.itemID
    end)
end

-- Sorting by name needs the names of all items, not only of those on screen.
local requested = {}
local function LoadNames(view, items, Refresh)
    for _, data in ipairs(items) do
        local itemID = data.itemID
        if not requested[itemID] and not C_Item.GetItemNameByID(itemID) then
            requested[itemID] = true
            Item:CreateFromItemID(itemID):ContinueOnItemLoad(function()
                if view:IsVisible() and GetSort() == 'name' then
                    Refresh(view)
                end
            end)
        end
    end
end

local function CreateHeader(view, column, Refresh)
    local x, title, key, ascendingFirst = unpack(column)
    local header = CreateFrame('Button', nil, view.Header)
    header:SetPoint('LEFT', x, 0)

    local text = header:CreateFontString(nil, 'ARTWORK', 'GameFontHighlightSmall')
    text:SetPoint('LEFT')
    text:SetTextColor(0.74, 0.74, 0.74)
    text:SetText(L(title))
    header:SetSize(text:GetStringWidth() + 16, 20)

    header.Arrow = header:CreateTexture(nil, 'ARTWORK')
    header.Arrow:SetAtlas('auctionhouse-ui-sortarrow', true)
    header.Arrow:SetPoint('LEFT', text, 'RIGHT', 3, 0)
    header.key = key

    header:SetScript('OnEnter', function()
        text:SetTextColor(1, 1, 1)
    end)
    header:SetScript('OnLeave', function()
        text:SetTextColor(0.74, 0.74, 0.74)
    end)
    header:SetScript('OnClick', function()
        local current, ascending = GetSort()
        if current == key then
            ascending = not ascending
        else
            ascending = ascendingFirst
        end
        Craftwright.DB.analytics.worth_sort = { key = key, ascending = ascending }
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        Refresh(view)
    end)
    return header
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

    local key, ascending = GetSort()
    for _, header in ipairs(view.headers) do
        header.Arrow:SetShown(header.key == key)
        header.Arrow:SetRotation(ascending and math.pi or 0)
    end
    if not message then
        if key == 'name' then
            LoadNames(view, items, Refresh)
        end
        WorthLearning.Sort(items, key, ascending)
    end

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
    view.headers = {}
    for _, column in ipairs(COLUMNS) do
        table.insert(view.headers, CreateHeader(view, column, Refresh))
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
-- The button above the lists
-------------------------------------------------------------------------------

local button = nil

-- Only with analytics on, and only above the orders. The line under it shows that the
-- request list is filtered.
function WorthLearning.UpdateButton()
    if not button then
        return
    end
    local browse = CraftwrightCraftingOrderPage.BrowseFrame
    local shown = Craftwright.DB.analytics.enabled and Craftwright.Views:IsOpen('orders') and true or false
    button:SetShown(shown)
    button.Underline:SetShown(Craftwright.DB.analytics.only_missing and true or false)

    -- Sits between these two, without leaving a gap while it is away.
    browse.CustomExplanationsButton:ClearAllPoints()
    browse.CustomExplanationsButton:SetPoint('RIGHT', shown and button or browse.ResetAnalyticsButton, 'LEFT', -5, 0)
end

Craftwright.Utils.onLoad(function()
    local browse = CraftwrightCraftingOrderPage.BrowseFrame
    button = CreateFrame('Button', nil, browse, 'UIPanelButtonTemplate')
    button:SetText(L('worth.button'))
    button:SetSize(button:GetTextWidth() + 24, 22)
    button:SetPoint('RIGHT', browse.ResetAnalyticsButton, 'LEFT', -5, 0)

    button.Underline = button:CreateTexture(nil, 'OVERLAY')
    button.Underline:SetPoint('BOTTOMLEFT', 2, 0)
    button.Underline:SetPoint('BOTTOMRIGHT', -2, 0)
    button.Underline:SetHeight(2)
    button.Underline:SetColorTexture(1, 0.82, 0)

    button:SetScript('OnClick', function()
        Craftwright.DB.analytics.only_missing = not Craftwright.DB.analytics.only_missing
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        WorthLearning.UpdateButton()
        CraftwrightCraftingOrderPage:UpdateAnalytics()
    end)
    button:SetScript('OnEnter', function(self)
        GameTooltip:SetOwner(self, 'ANCHOR_TOP')
        GameTooltip:SetText(L('worth.button.tooltip'), 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript('OnLeave', function()
        GameTooltip:Hide()
    end)
    Craftwright.Events:Register('WORTH_LEARNING_CHANGED', function()
        if Craftwright.DB.analytics.only_missing then
            CraftwrightCraftingOrderPage:UpdateAnalytics()
        end
    end)
    Craftwright.Events:Emit('SKIN_FRAME', 'WorthButton', button)
    WorthLearning.UpdateButton()
end)
