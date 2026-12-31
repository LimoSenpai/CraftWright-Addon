-- Remembers customers after their order has left the Chat Orders list, and how
-- much they tipped.
--
-- An entry is made as soon as an order is detected, so tips can be recorded
-- while the order is still listed. It is updated when the order leaves the list.
local Craftwright = select(2, ...)

local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

-- The oldest entries make room for new ones. Entries with a tip always stay, and
-- do not count, or new orders would have no room once there are enough of them.
local MAX_ENTRIES = 500
local MAX_TIP = 99999999

Craftwright.History = {}
local History = Craftwright.History

-------------------------------------------------------------------------------
-- Saved data
--   entries: oldest first. Each is { id, time, customer, guid, class, crafter,
--            itemID, recipeID, professionID, professionName, orderKey, greeted,
--            answered, tip (in gold), tip_from_order }
--   next_id: a number for the next entry
-------------------------------------------------------------------------------

local function Entries()
    return Craftwright.Utils.saved(Craftwright.DB.history, 'entries', {})
end

local function FindIndex(id)
    local entries = Entries()
    for i = #entries, 1, -1 do
        if entries[i].id == id then
            return i
        end
    end
end

-- Someone who keeps asking for the same thing without us ever talking to them
-- is one entry, not one per request.
local function FindRepeat(customer, orderKey)
    local entries = Entries()
    for i = #entries, 1, -1 do
        local entry = entries[i]
        if entry.customer == customer and entry.orderKey == orderKey then
            if not entry.greeted and not entry.answered and not entry.tip then
                return i
            end
            return nil
        end
    end
end

local function Prune()
    local entries = Entries()
    local count = 0
    for i = #entries, 1, -1 do
        if not entries[i].tip then
            count = count + 1
            if count > MAX_ENTRIES then
                table.remove(entries, i)
            end
        end
    end
end

local function NewEntry(order, response)
    local entries = Entries()
    local index = FindRepeat(order.customerName, order.responseID)
    local entry
    if index then
        entry = table.remove(entries, index) -- Moves to the end, as the newest
    else
        local history = Craftwright.DB.history
        history.next_id = (history.next_id or 0) + 1
        entry = {
            id = history.next_id,
            customer = order.customerName,
            orderKey = order.responseID,
        }
    end
    entry.time = response.time
    table.insert(entries, entry)
    response.history_id = entry.id
    Prune()
    return entry
end

-- Create or update the entry of an order that is currently listed.
function History:Record(order)
    local customerInfo = Craftwright.OrderToCustomerInfo(order)
    local response = customerInfo and customerInfo.responses and customerInfo.responses[order.responseID]
    if not response or not response.time then
        return
    end

    local entry
    if response.history_id then
        local index = FindIndex(response.history_id)
        if not index then
            return -- The user deleted it.
        end
        entry = Entries()[index]
    else
        entry = NewEntry(order, response)
    end

    entry.crafter = response.crafterName
    entry.itemID = response.itemID
    entry.recipeID = response.recipeID
    entry.professionID = response.parentProfID
    entry.professionName = response.professionName
    entry.greeted = response.greeting_sent or nil
    entry.answered = response.customer_answered or nil
    entry.guid = customerInfo.guid
    if not entry.class and customerInfo.guid then
        entry.class = select(2, GetPlayerInfoByGUID(customerInfo.guid))
    end
end

-- The user dismissed a listed order. If they never talked to the customer, they
-- were not interested, so it does not belong in the history either.
function History:OnDismiss(order)
    self:Record(order)
    local customerInfo = Craftwright.OrderToCustomerInfo(order)
    local response = customerInfo and customerInfo.responses and customerInfo.responses[order.responseID]
    local index = response and response.history_id and FindIndex(response.history_id)
    if index then
        local entry = Entries()[index]
        if not entry.greeted and not entry.answered and not entry.tip then
            table.remove(Entries(), index)
        end
    end
end

local function RecordListedOrders()
    for _, order in pairs(Craftwright.DB.listed_orders) do
        History:Record(order)
    end
end

-- What a customer ordered before: the entries where they answered or tipped, newest
-- first, and the tips together. Their orders that are still listed are not "before".
function History:GetPast(customer)
    local listed = {}
    for _, order in pairs(Craftwright.DB.listed_orders) do
        if order.customerName == customer then
            local response = Craftwright.OrderToResponse(order)
            if response and response.history_id then
                listed[response.history_id] = true
            end
        end
    end

    local past, tips = {}, 0
    local entries = Entries()
    for i = #entries, 1, -1 do
        local entry = entries[i]
        if entry.customer == customer and not listed[entry.id] and (entry.answered or entry.tip) then
            table.insert(past, entry)
            tips = tips + (entry.tip or 0)
        end
    end
    return past, tips
end

function History:Delete(id)
    local index = FindIndex(id)
    if index then
        table.remove(Entries(), index)
    end
    self:Refresh()
end

-- tip: gold, or nil for none
function History:SetTip(id, tip)
    local index = FindIndex(id)
    if index then
        Entries()[index].tip = tip
        Entries()[index].tip_from_order = nil
    end
    self:Refresh()
end

-- Returns the tips of the last day, the last 7 days, and all time.
function History:GetTipTotals()
    local now = time()
    local day, week, all = 0, 0, 0
    for _, entry in ipairs(Entries()) do
        if entry.tip then
            local age = now - entry.time
            all = all + entry.tip
            if age < 7 * 86400 then
                week = week + entry.tip
            end
            if age < 86400 then
                day = day + entry.tip
            end
        end
    end
    return day, week, all
end

-- Turns what the user typed into gold: 5000, 5,000, 5.000, 5k, 1.5k, 2m, 500g.
-- Returns nil if it is empty or zero, and false if it makes no sense.
function History.ParseTip(text)
    text = text:lower():gsub('%s', ''):gsub('gold$', ''):gsub('g$', '')
    if text == '' then
        return nil
    end

    local gold
    local number, suffix = text:match('^([%d.,]+)([km])$')
    if number and not number:match('[.,]%d%d%d$') then -- 1.500k could be two things
        gold = tonumber((number:gsub(',', '.')))
        gold = gold and gold * (suffix == 'k' and 1000 or 1000000)
    elseif text:match('^%d+$') then
        gold = tonumber(text)
    else
        -- Thousands separators, which depend on where you are from.
        local first, groups = text:match('^(%d%d?%d?)([.,][%d.,]+)$')
        if first and groups:gsub('[.,]%d%d%d', '') == '' then
            gold = tonumber((text:gsub('[.,]', '')))
        end
    end

    if not gold or gold > MAX_TIP then
        return false
    end
    gold = math.floor(gold + 0.5)
    return gold > 0 and gold or nil
end

local function FormatGold(gold)
    return BreakUpLargeNumbers(gold) .. '|cffffd100g|r'
end

local function FormatAge(entry)
    local age = math.max(0, time() - entry.time)
    if age < 3600 then
        return string.format('%um', math.floor(age / 60))
    elseif age < 86400 then
        return string.format('%uh', math.floor(age / 3600))
    end
    return string.format('%ud', math.floor(age / 86400))
end

local function ItemName(entry)
    return entry.itemID and C_Item.GetItemNameByID(entry.itemID) or entry.professionName or ''
end

local function CustomerName(entry)
    local name = Craftwright.NameAndRealmToName(entry.customer)
    local color = entry.class and RAID_CLASS_COLORS[entry.class]
    return color and color:WrapTextInColorCode(name) or name
end

-------------------------------------------------------------------------------
-- Regulars
-------------------------------------------------------------------------------

local MAX_PAST_LINES = 3

-- Adds what the customer ordered and tipped before to a tooltip, if anything.
function History:AddPastToTooltip(tooltip, customer)
    local past, tips = self:GetPast(customer)
    if #past == 0 then
        return
    end

    local title = tips > 0 and string.format(L('regular.title_tips'), #past, FormatGold(tips))
        or string.format(L('regular.title'), #past)
    tooltip:AddLine(title, 1, 0.82, 0)
    for i = 1, math.min(#past, MAX_PAST_LINES) do
        local entry = past[i]
        local tip = entry.tip and FormatGold(entry.tip) .. '    ' or ''
        tooltip:AddDoubleLine(ItemName(entry), tip .. FormatAge(entry), 1, 1, 1, 0.7, 0.7, 0.7)
    end
    GameTooltip_AddBlankLineToTooltip(tooltip)
end

-------------------------------------------------------------------------------
-- Recording a tip
-------------------------------------------------------------------------------

local function ShowTipDialog(entry, text)
    Craftwright.Dialog.Show({
        key = 'history_tip_' .. entry.id,
        title = L('Record tip'),
        submit = L('Save'),
        elements = {
            {
                type = Craftwright.Dialog.Element.Text,
                text = string.format(L('history.tip.description'), CustomerName(entry), ItemName(entry)),
            },
            {
                type = Craftwright.Dialog.Element.EditBox,
                initial_text = text or (entry.tip and tostring(entry.tip)) or '',
                allowEmpty = true,
                Validator = function(_, value)
                    if History.ParseTip(value) == false then
                        return { error = L('history.tip.invalid') }
                    end
                end,
            },
        },
        OnAccept = function(value)
            local tip = History.ParseTip(value)
            if tip == false then
                -- Clicking the button does not validate the text first, so ask
                -- again. This dialog has to close before we can.
                C_Timer.After(0, function()
                    ShowTipDialog(entry, value)
                end)
                return
            end
            History:SetTip(entry.id, tip)
        end,
    })
end

-------------------------------------------------------------------------------
-- Tips of finished crafting orders
-------------------------------------------------------------------------------

-- A crafting order can be open for days before it is finished. Older entries
-- are from another time the customer needed the item.
local MAX_REQUEST_AGE = 7 * 86400

-- Chat always has the realm behind the name, but the game leaves it out of an
-- order if it is our own.
local function FullName(name, realm)
    if realm and realm ~= '' then
        name = name .. '-' .. realm
    elseif not name:find('-', 1, true) then
        name = name .. '-' .. GetNormalizedRealmName()
    end
    return (name:gsub('%s', ''))
end

local function OrderCustomer(order)
    if order.customerGuid then
        local name, realm = select(6, GetPlayerInfoByGUID(order.customerGuid))
        if name and name ~= '' then
            return FullName(name, realm)
        end
    end
    return order.customerName and FullName(order.customerName)
end

-- The entry a finished order belongs to: the newest one for this item, or else
-- for its profession if the customer did not name an item. One without a tip
-- goes first. If there is none, the customer ordered the item more than once.
local function FindEntryOfOrder(order)
    local customer = OrderCustomer(order)
    local profession = C_TradeSkillUI.GetProfessionInfoByRecipeID(order.spellID)
    local professionID = profession and (profession.parentProfessionID or profession.professionID)
    local oldest = time() - MAX_REQUEST_AGE

    local best, bestRank
    local entries = Entries()
    for i = #entries, 1, -1 do
        local entry = entries[i]
        local sameCustomer = entry.guid and entry.guid == order.customerGuid
            or customer and FullName(entry.customer) == customer
        if sameCustomer and entry.time >= oldest then
            local rank
            if entry.itemID == order.itemID or entry.recipeID == order.spellID then
                rank = 1
            elseif not entry.itemID and entry.professionID == professionID then
                rank = 2
            end
            if rank and entry.tip then
                rank = rank + 2
            end
            if rank and (not bestRank or rank < bestRank) then
                best, bestRank = entry, rank
            end
        end
    end
    return best
end

local function OnOrderFinished(order)
    RecordListedOrders()

    -- What the crafter gets, in gold. The game keeps a part of the commission.
    local tip = math.floor((order.tipAmount - order.consortiumCut) / 10000 + 0.5)
    local entry = tip > 0 and FindEntryOfOrder(order)
    -- Never touch what the user entered.
    if not entry or (entry.tip and not entry.tip_from_order) then
        return
    end
    entry.tip = (entry.tip or 0) + tip
    entry.tip_from_order = true
    History:Refresh()
end

Craftwright.Utils.onLoad(function()
    -- The order is gone by the time we hear that it is finished.
    local finishing = nil
    hooksecurefunc(C_CraftingOrders, 'FulfillOrder', function()
        finishing = C_CraftingOrders.GetClaimedOrder()
    end)

    local frame = CreateFrame('Frame')
    frame:RegisterEvent('CRAFTINGORDERS_FULFILL_ORDER_RESPONSE')
    frame:SetScript('OnEvent', function(_, _, result, orderID)
        local order = finishing
        if not order or tostring(order.orderID) ~= tostring(orderID) then
            return
        end
        finishing = nil
        if result == Enum.CraftingOrderResult.Ok and order.orderType ~= Enum.CraftingOrderType.Npc then
            OnOrderFinished(order)
        end
    end)
end)

-------------------------------------------------------------------------------
-- Table
-------------------------------------------------------------------------------

local SortOrder = EnumUtil.MakeEnum('Item', 'Customer', 'Crafter', 'Tip', 'Time')

CraftwrightHistoryTableBuilderMixin = CreateFromMixins(CraftwrightTableBuilderMixin)

function CraftwrightHistoryTableBuilderMixin:GetHeaderNameFromSortOrder(sortOrder)
    if sortOrder == SortOrder.Item then
        return PROFESSIONS_COLUMN_HEADER_ITEM
    elseif sortOrder == SortOrder.Customer then
        return L('Customer Name')
    elseif sortOrder == SortOrder.Crafter then
        return L('Crafter Name')
    elseif sortOrder == SortOrder.Tip then
        return L('Tip')
    end
    return CreateAtlasMarkup('auctionhouse-icon-clock', 16, 16, 2, -2)
end

CraftwrightHistoryCellItemMixin = CreateFromMixins(TableBuilderCellMixin)

function CraftwrightHistoryCellItemMixin:Populate(rowData)
    local entry = rowData.entry
    self.itemID = entry.itemID

    self.Icon:SetTexture(C_TradeSkillUI.GetTradeSkillTexture(entry.professionID))
    self.Text:SetText(Craftwright.Utils.ColorizeProfessionName(entry.professionID, entry.professionName))
    if not entry.itemID then
        return
    end

    local item = Item:CreateFromItemID(entry.itemID)
    item:ContinueOnItemLoad(function()
        if self.itemID ~= entry.itemID then
            return -- This cell shows another entry by now.
        end
        self.Icon:SetTexture(item:GetItemIcon())
        self.Text:SetText(item:GetItemQualityColor().color:WrapTextInColorCode(item:GetItemName()))
    end)
end

CraftwrightHistoryCellCustomerMixin = CreateFromMixins(TableBuilderCellMixin)

function CraftwrightHistoryCellCustomerMixin:Populate(rowData)
    self.Text:SetText(CustomerName(rowData.entry))
end

CraftwrightHistoryCellCrafterMixin = CreateFromMixins(TableBuilderCellMixin)

function CraftwrightHistoryCellCrafterMixin:Populate(rowData)
    self.Text:SetText(Craftwright.ColorizeCrafterName(rowData.entry.crafter))
end

CraftwrightHistoryCellRepliesMixin = CreateFromMixins(TableBuilderCellMixin)

function CraftwrightHistoryCellRepliesMixin:Populate(rowData)
    local entry = rowData.entry
    self.PlayerIcon:SetAtlas(entry.greeted and 'common-icon-checkmark' or 'common-icon-redx')
    self.CustomerIcon:SetAtlas(entry.answered and 'common-icon-checkmark' or 'common-icon-redx')
end

CraftwrightHistoryCellTipMixin = CreateFromMixins(TableBuilderCellMixin)

function CraftwrightHistoryCellTipMixin:Populate(rowData)
    local tip = rowData.entry.tip
    self.Text:SetText(tip and FormatGold(tip) or '|cff808080-|r')
end

CraftwrightHistoryCellTimeMixin = CreateFromMixins(TableBuilderCellMixin)

function CraftwrightHistoryCellTimeMixin:Populate(rowData)
    self.Text:SetText(FormatAge(rowData.entry))
end

CraftwrightHistoryRowMixin = CreateFromMixins(TableBuilderRowMixin)

function CraftwrightHistoryRowMixin:Init(elementData)
    self.entry = elementData.entry
end

function CraftwrightHistoryRowMixin:OnClick(button)
    local entry = self.entry
    if button == 'LeftButton' then
        ChatFrameUtil.SendTell(entry.customer, DEFAULT_CHAT_FRAME)
        return
    end

    MenuUtil.CreateContextMenu(self, function(_, rootDescription)
        rootDescription:CreateTitle(CustomerName(entry))
        rootDescription:CreateButton(entry.tip and L('Change tip') or L('Record tip'), function()
            ShowTipDialog(entry)
        end)
        rootDescription:QueueDivider()
        rootDescription:CreateButton(L('Delete from history'), function()
            History:Delete(entry.id)
        end)
    end)
end

function CraftwrightHistoryRowMixin:OnLineEnter()
    local entry = self.entry
    self.HighlightTexture:Show()

    GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
    if entry.itemID then
        GameTooltip:SetItemByID(entry.itemID)
        GameTooltip:AddLine(' ')
    else
        GameTooltip:SetText(entry.professionName)
    end
    GameTooltip:AddLine(date('%d %b %Y, %H:%M', entry.time), 1, 1, 1)
    if entry.tip_from_order then
        GameTooltip:AddLine(L('history.tip.from_order'), 1, 1, 1)
    end
    GameTooltip:AddLine(L('history.help.whisper'))
    GameTooltip:AddLine(L('history.help.menu'))
    GameTooltip:Show()
end

function CraftwrightHistoryRowMixin:OnLineLeave()
    self.HighlightTexture:Hide()
    GameTooltip:Hide()
end

local function Compare(sortOrder, lhs, rhs)
    if sortOrder == SortOrder.Item then
        return strcmputf8i(ItemName(lhs), ItemName(rhs))
    elseif sortOrder == SortOrder.Customer then
        return strcmputf8i(lhs.customer, rhs.customer)
    elseif sortOrder == SortOrder.Crafter then
        return strcmputf8i(lhs.crafter, rhs.crafter)
    elseif sortOrder == SortOrder.Tip then
        return (lhs.tip or 0) - (rhs.tip or 0)
    end
    return lhs.time - rhs.time
end

CraftwrightHistoryTableMixin = {}

function CraftwrightHistoryTableMixin:OnLoad()
    self.sortOrder = SortOrder.Time
    self.ascending = false

    local pad = 5
    local spacing = 1
    local view = CreateScrollBoxListLinearView(pad, pad, pad, pad, spacing)
    view:SetElementInitializer('CraftwrightHistoryRowTemplate', function(row, elementData)
        row:Init(elementData)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(self.ScrollBox, self.ScrollBar, view)
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(self.ScrollBox, self.ScrollBar, nil, nil)

    local function Same(elementData)
        return elementData
    end
    local builder = CreateTableBuilder(nil, CraftwrightHistoryTableBuilderMixin)
    self.tableBuilder = builder
    ScrollUtil.RegisterTableBuilder(self.ScrollBox, builder, Same)
    builder:SetDataProvider(Same)
    builder:Reset()
    builder:SetColumnHeaderOverlap(2)
    builder:SetHeaderContainer(self.HeaderContainer)
    builder:SetTableMargins(-3, 5)
    builder:SetTableWidth(CraftwrightTableConstants.TableWidth)

    builder:AddFillColumn(self, 0, 1.0, 8, 0, SortOrder.Item, 'CraftwrightHistoryCellItemTemplate')
    builder:AddFixedWidthColumn(self, 0, CraftwrightTableConstants.CustomerName.Width, 0, 0,
        SortOrder.Customer, 'CraftwrightHistoryCellCustomerTemplate')
    builder:AddFixedWidthColumn(self, 0, CraftwrightTableConstants.CrafterName.Width, 0, 0,
        SortOrder.Crafter, 'CraftwrightHistoryCellCrafterTemplate')
    builder:AddUnsortableFixedWidthColumn(self, 0, CraftwrightTableConstants.Interaction.Width, 0, 0,
        L('Replies'), 'CraftwrightHistoryCellRepliesTemplate')
    builder:AddFixedWidthColumn(self, 0, 150, 0, 0, SortOrder.Tip, 'CraftwrightHistoryCellTipTemplate')
    builder:AddFixedWidthColumn(self, 0, 80, 0, 0, SortOrder.Time, 'CraftwrightHistoryCellTimeTemplate')
    builder:Arrange()
end

function CraftwrightHistoryTableMixin:GetSortOrder()
    return self.sortOrder, self.ascending
end

function CraftwrightHistoryTableMixin:SetSortOrder(sortOrder)
    if self.sortOrder == sortOrder then
        self.ascending = not self.ascending
    else
        self.sortOrder = sortOrder
        -- Names from A to Z, but the biggest tips and the newest orders first.
        self.ascending = sortOrder ~= SortOrder.Tip and sortOrder ~= SortOrder.Time
    end
    for header in self.tableBuilder:EnumerateHeaders() do
        if header.sortOrder then
            header:UpdateArrow()
        end
    end
    self:Refresh()
end

function CraftwrightHistoryTableMixin:Refresh()
    RecordListedOrders()

    local entries = {}
    for _, entry in ipairs(Entries()) do
        table.insert(entries, entry)
    end
    table.sort(entries, function(lhs, rhs)
        local cmp = Compare(self.sortOrder, lhs, rhs)
        if cmp == 0 then
            return lhs.id > rhs.id
        end
        if self.ascending then
            return cmp < 0
        end
        return cmp > 0
    end)

    local dataProvider = CreateDataProvider()
    for _, entry in ipairs(entries) do
        dataProvider:Insert({ entry = entry })
    end
    self.ScrollBox:SetDataProvider(dataProvider, ScrollBoxConstants.RetainScrollPosition)

    self.ResultsText:SetText(L('history.empty'))
    self.ResultsText:SetShown(#entries == 0)

    local day, week, all = History:GetTipTotals()
    self.Totals:SetText(
        string.format(L('history.totals'), FormatGold(day), FormatGold(week), FormatGold(all))
    )
end

local historyTable = nil

function History:Refresh()
    if historyTable and historyTable:IsShown() then
        historyTable:Refresh()
    end
end

Craftwright.Views:Add('history', L('Order History'), function()
    historyTable = CreateFrame(
        'Frame',
        nil,
        CraftwrightCraftingOrderPage.BrowseFrame,
        'CraftwrightHistoryTableTemplate'
    )
    Craftwright.Events:Emit('SKIN_FRAME', 'HistoryTable', historyTable)
    return historyTable
end)
