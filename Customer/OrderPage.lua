local Craftwright = select(2, ...)

CraftwrightCrafterOrderListElementMixin = CreateFromMixins(TableBuilderRowMixin);

Craftwright.LIVE = {}
Craftwright.LIVE.customers = {}

local LID = Craftwright.CONST.TEXT;
local function L(id)
    return Craftwright.LOCAL:GetText(id);
end

local function SetTooltipWithTitle(tooltip, title, text)
    GameTooltip_SetTitle(tooltip, title);
    GameTooltip_AddNormalLine(tooltip, text);
end;

local function GetSortedProfessions()
    local result = {}
    for parentProfID, hex in pairs(Craftwright.CONST.PROFESSION_COLORS) do
        local profInfo = C_TradeSkillUI.GetProfessionInfoBySkillLineID(parentProfID);
        table.insert(result, {
            key = profInfo.professionName,
            name = Craftwright.Utils.ColorizeText(profInfo.professionName, hex),
            ppID = parentProfID,
        });
    end

    table.sort(result, function(lhs, rhs) return lhs.key < rhs.key; end)

    for _, profession in ipairs(result) do
        profession.key = nil;
    end

    return result;
end

function CraftwrightCrafterOrderListElementMixin:Init(elementData)
    self.order = elementData.order
    -- self.browseType = elementData.browseType;
    self.pageFrame = elementData.pageFrame;
    self.contextMenu = elementData.contextMenu;
end

local function removeOrder(orders, order)
    local customerInfo = Craftwright.OrderToCustomerInfo(order)
    local response = customerInfo.responses[order.responseID]
    local orderID = Craftwright.OrderToOrderID(order)

    if Craftwright.State.activeOrder == orders[orderID] then
        Craftwright.State.activeOrder = nil;
    end

    -- Wipe out any less granular reponses related to this one
    local response = customerInfo.responses[order.responseID];
    if not response then
        -- A less_granular child that was already wiped out. Nothing left to do.
        return
    end

    Craftwright.History:Record(order)

    if response.less_granular then
        for _, child in ipairs(response.less_granular) do
            customerInfo.responses[child] = nil
        end
    end
    customerInfo.responses[order.responseID] = nil

    -- I somehow managed to get a random empty entry in the responses table.
    -- Clear that out in case there's a bug somewhere creating them. No idea how
    -- it happened. Hopefully just something during development.
    for key, value in pairs(customerInfo.responses) do
        if not next(value) then
            customerInfo.responses[key] = nil;
        end
    end

    if not next(customerInfo.responses) then
        -- No more orders with this customer, so close out the frames related to them.
        local liveCustomerInfo = Craftwright.LIVE.customers[order.customerName]
        if liveCustomerInfo then
            if liveCustomerInfo.chatFrame then
                FCF_Close(liveCustomerInfo.chatFrame)
                liveCustomerInfo.chatFrame = nil
            end
            Craftwright.LIVE.customers[order.customerName] = nil
        end
        Craftwright.DB.customers[order.customerName] = nil
    end

    -- Remove ourselves from the global list of displayed orders
    orders[orderID] = nil
end

function Craftwright.GreetCustomer(button, order)
    CraftwrightScannerMenu:ClearAlert(order)

    local response = Craftwright.OrderToResponse(order)
    if button == "LeftButton" then
        if not response.greeting_sent then
            local message, orders = Craftwright.GetReply(order)
            Craftwright.Utils.SendResponses(message, order.customerName)
            for _, answered in ipairs(orders) do
                Craftwright.OrderToResponse(answered).greeting_sent = true
                CraftwrightScannerMenu:ClearAlert(answered)
            end
            -- TODO: More efficient way to update the display?
            CraftwrightCraftingOrderPage:ShowGeneric()
        else
            -- After sending the initial greeting, subsequent clicks open a chat with the customer.
            ChatFrame_SendTell(order.customerName, DEFAULT_CHAT_FRAME)
        end
    elseif button == "MiddleButton" then
        -- Middle button to begin chat without the generated greeting
        response.greeting_sent = true
        ChatFrame_SendTell(order.customerName, DEFAULT_CHAT_FRAME)
    elseif button == "RightButton" then
        Craftwright.DismissOrder(order);
    end
end

function Craftwright.DismissOrder(order)
    Craftwright.History:OnDismiss(order)
    removeOrder(Craftwright.DB.listed_orders, order)
    CraftwrightCraftingOrderPage:ShowGeneric()
end

function CraftwrightCrafterOrderListElementMixin:OnClick(button)
    Craftwright.GreetCustomer(button, self.order)
end

local chatTooltip = Craftwright.Utils.ChatHistoryTooltip:new();
function CraftwrightCrafterOrderListElementMixin:OnLineEnter()
    self.HighlightTexture:Show();

    -- If the request has a specific item, toss up the item tooltip just like
    -- the real crafting order page.
    local response = Craftwright.OrderToResponse(self.order)
    if response.recipeID then
        local reagents = {};
        local qualityIDs = C_TradeSkillUI.GetQualitiesForRecipe(response.recipeID);
        local qualityIdx = qualityIDs and #qualityIDs or 0;
        CraftwrightCraftingOrderPage:SetItemTooltipOwner(self);
        self.concentrationAdded = false;
        securecall(GameTooltip.SetRecipeResultItem, GameTooltip, response.recipeID, reagents, nil, nil, qualityIDs and qualityIDs[qualityIdx]);
        if not self.concentrationAdded then -- See AddTooltipPostCall below
            self:AddConcentration(GameTooltip);
            GameTooltip:Show();
        end
    end

    -- In addition, pop up a tooltip that looks like the chat window. We copy
    -- the chat window width (up to a limit that fits over the crafting window),
    -- and the primary chat window's font settings. This seems to make the text
    -- wrapping match and overall it looks pretty close to the real chat window
    -- to give an easy refresher on prior interactions without popping out the
    -- dedicated chat frame.
    chatTooltip:Show("CraftwrightChatHistoryTooltip", self, self.order,
        string.format(L("Chat History"), Craftwright.NameAndRealmToName(self.order.customerName)));
end

local ENOUGH = CreateColor(0.25, 0.88, 0.38);
local NOT_ENOUGH = CreateColor(1, 0.76, 0.28);

-- One line about what a craft needs. result: full, basic or cheap, see ConcentrationNeed.lua.
local function AddNeed(tooltip, name, info, result)
    if not result then return; end
    local cost, quality = Craftwright.ConcentrationNeed.GetCost(info.need, result);
    local isTop = quality == info.need.top;
    local text = cost == 0 and L("concentration.none") or string.format(L("concentration.about"), cost);
    if not isTop then
        text = string.format(L("concentration.only_quality"), quality, text);
    elseif info.amount and info.amount < cost then
        text = string.format(L("concentration.enough_in"), text,
            Craftwright.Utils.FormatDuration((cost - info.amount) * info.per));
    end
    local color = isTop and (not info.amount or info.amount >= cost) and ENOUGH or NOT_ENOUGH;
    tooltip:AddDoubleLine(name, text, 1, 1, 1, color:GetRGB());
end

local function GetReagentName(reagent)
    if reagent.currencyID then
        local info = C_CurrencyInfo.GetCurrencyInfo(reagent.currencyID);
        return info and info.name;
    end
    return C_Item.GetItemNameByID(reagent.itemID);
end

-- What the crafter has and what the craft is expected to need, below the item's tooltip.
function CraftwrightCrafterOrderListElementMixin:AddConcentration(tooltip)
    self.concentrationAdded = true;
    local customerInfo = Craftwright.OrderToCustomerInfo(self.order);
    local response = customerInfo and customerInfo.responses[self.order.responseID];
    local info = response and Craftwright.ConcentrationNeed.ForOrder(response);
    if not info then return; end

    tooltip:AddLine(" ");
    tooltip:AddDoubleLine(L("Concentration"),
        info.amount and string.format(L("overview.of"), info.amount, info.max) or L("concentration.unknown"),
        nil, nil, nil, 1, 1, 1);

    local need = info.need;
    if not need then
        tooltip:AddLine(L("concentration.not_read"), 0.6, 0.6, 0.6, true);
        return;
    elseif not need.top then
        tooltip:AddLine(L("concentration.no_quality"), 0.6, 0.6, 0.6, true);
        return;
    end

    tooltip:AddLine(string.format(L("concentration.needed"), need.top));
    if need.basic then
        local level = need.level and GetReagentName(need.level);
        local extras = level and string.format(L("concentration.with_level"), level) or L("concentration.with_extras");
        AddNeed(tooltip, string.format(L("concentration.best_with"), extras), info, need.full);
        AddNeed(tooltip, L("concentration.best_only"), info, need.basic);
        AddNeed(tooltip, string.format(L("concentration.cheap_with"), extras), info, need.cheap);
    else
        AddNeed(tooltip, L("concentration.best"), info, need.full);
        AddNeed(tooltip, L("concentration.cheap"), info, need.cheap);
    end
    local note = string.format(L("concentration.read_on"), date("%d %b", need.time));
    if need.basic then
        note = note .. " " .. L("concentration.extras");
    end
    tooltip:AddLine(note, 0.6, 0.6, 0.6, true);
end

function CraftwrightCrafterOrderListElementMixin:OnLineLeave()
    self.HighlightTexture:Hide();

    GameTooltip:Hide();
    chatTooltip:Hide();
    ResetCursor();
end

local function CreateAcceptLinkedAccountDialog()
    if not CraftwrightComm:HavePendingPeerRequest() then
        return;
    end

    local OnAccept = function(nickname)
        CraftwrightComm:AcceptPeerRequest(nickname);
    end
    local OnReject = function()
        CraftwrightComm:RejectPeerRequest();
    end
    Craftwright.Dialog.Show({
        key = "accept_linked_account",
        title = L("Accept Linked Account"),
        submit = L("Accept Linked Account"),
        OnAccept = OnAccept,
        OnReject = OnReject,
        elements = {
            {
                type = Craftwright.Dialog.Element.Text,
                text = string.format(L(LID.ACCOUNT_LINK_ACCEPT_DST_INFO),
                    CraftwrightComm:GetPendingPeerRequestCharacter(),
                    CraftwrightComm:GetPendingPeerRequestPermissions()),
            },
            {
                type = Craftwright.Dialog.Element.EditBox,
            },
        },
    })
end

CraftwrightCraftingOrderPageMixin = {} --CreateFromMixins(ProfessionsRecipeListPanelMixin);

function CraftwrightCraftingOrderPageMixin:InitOrderListTable()
    local orderList = self.BrowseFrame.OrderList;
    orderList:SetHeight(Craftwright.DB.settings.order_list_height or 200);

    local pad = 5;
    local spacing = 1;
    local view = CreateScrollBoxListLinearView(pad, pad, pad, pad, spacing);
    view:SetElementInitializer("CraftwrightCrafterOrderListElementTemplate", function(button, elementData)
        button:Init(elementData);
    end);
    ScrollUtil.InitScrollBoxListWithScrollBar(orderList.ScrollBox, orderList.ScrollBar, view);
end

function CraftwrightCraftingOrderPageMixin:GetDesiredPageWidth()
    return 1380;
end

local function UpdateAnalyticsEnabled()
    local enabled = Craftwright.DB.analytics.enabled;
    if enabled then
        CraftwrightCraftingOrderPage:EnableAnalytics()
    else
        CraftwrightCraftingOrderPage:DisableAnalytics()
    end
end

function CraftwrightCraftingOrderPageMixin:OnLoad()
    self:SetTitle(L("Craftwright"));
    Craftwright.Utils.onLoad(function()
        self:ResetSortOrder() -- self.InitButtons()
        self:InitOrderListTable()
        self:SetupOrderListTable()
        UpdateAnalyticsEnabled();
    end);
end

function CraftwrightCraftingOrderPageMixin:OnShow()
    CraftwrightScannerMenu:ClearPulses()
    self:ShowGeneric()

    local icon = Craftwright.Utils.GetCurrentProfessionIcon();
    self:SetPortraitToAsset(icon or 4620670);

    -- Since we are a UIPanel, Bliz tries to close all other windows, including
    -- the dialog we might try to open, so wait a sec then open any incoming
    -- requests.
    C_Timer.After(1, CreateAcceptLinkedAccountDialog);
end

function CraftwrightCraftingOrderPageMixin:OnHide()
    Craftwright.Views:OpenOrders()
end

local function getOrderName(response)
    if response.itemID then
        local item = Item:CreateFromItemID(response.itemID);
        return item:GetItemName()
    else
        return response.professionName;
    end
end

local function ApplySortOrder(sortOrder, lhsOrder, rhsOrder)
    -- Craftwright.ChatOrderSortOrder = EnumUtil.MakeEnum("CustomerName", "CrafterName", "ProfessionName", "ItemName", "Interaction"); -- , "Sent");
    local lhs = Craftwright.OrderToResponse(lhsOrder);
    local rhs = Craftwright.OrderToResponse(rhsOrder);
    if sortOrder == Craftwright.ChatOrderSortOrder.ItemName then
        local lhsName = getOrderName(lhs)
        local rhsName = getOrderName(rhs)
        return SortUtil.CompareUtf8i(lhsName, rhsName)
    elseif sortOrder == Craftwright.ChatOrderSortOrder.CustomerName then
        return SortUtil.CompareUtf8i(lhsOrder.customerName, rhsOrder.customerName)
    elseif sortOrder == Craftwright.ChatOrderSortOrder.CrafterName then
        return SortUtil.CompareUtf8i(lhs.crafterName, rhs.crafterName)
    elseif sortOrder == Craftwright.ChatOrderSortOrder.ProfessionName then
        return SortUtil.CompareUtf8i(lhs.professionName, rhs.professionName)
    elseif sortOrder == Craftwright.ChatOrderSortOrder.Time then
        local now = time()
        local lhsAge = math.floor(now - lhs.time)
        local rhsAge = math.floor(now - rhs.time)
        return SortUtil.CompareNumeric(lhsAge, rhsAge)
    end
    return 0;
end

-- Customers who talk to us stay longer, because it takes a while to get the materials and
-- place the order.
local CONVERSATION_TIMEOUT = 30 * 60
-- After they left the list, a whisper brings them back for this long.
local RETURN_TIMEOUT = 24 * 3600

local function IsExpired(customerInfo, response, now, timeout)
    if customerInfo.has_whispered then
        timeout = math.max(timeout, CONVERSATION_TIMEOUT)
    end
    -- Our own whispers count as well, so they have time to answer.
    return now - math.max(response.time, customerInfo.last_whisper or 0) > timeout
end

-- Orders are taken apart when they leave the list, so keep what they were made of.
local function RememberCustomer(order, customerInfo)
    local past = Craftwright.Utils.saved(Craftwright.DB.realm, 'past_customers', {})
    local entry = past[order.customerName]
    if not entry or entry.last_whisper ~= customerInfo.last_whisper then
        local info = {}
        for key, value in pairs(customerInfo) do
            info[key] = value
        end
        info.responses = {}
        for id, response in pairs(customerInfo.responses) do
            info.responses[id] = response
        end
        entry = { last_whisper = customerInfo.last_whisper, info = info, orders = {} }
        past[order.customerName] = entry
    end
    table.insert(entry.orders, order)
end

function Craftwright.ForgetPastCustomer(customer)
    local past = Craftwright.DB.realm.past_customers
    if past then
        past[customer] = nil
    end
end

-- Puts the orders of a customer who left the list back into it. Returns whether there were any.
function Craftwright.RestorePastCustomer(customer)
    local past = Craftwright.DB.realm.past_customers
    local entry = past and past[customer]
    if not entry then
        return false
    end
    past[customer] = nil
    if Craftwright.DB.customers[customer] or time() - entry.last_whisper > RETURN_TIMEOUT then
        return false
    end
    Craftwright.DB.customers[customer] = entry.info
    for _, order in ipairs(entry.orders) do
        Craftwright.DB.listed_orders[Craftwright.OrderToOrderID(order)] = order
    end
    return true
end

local function PurgePastCustomers(now)
    for customer, entry in pairs(Craftwright.DB.realm.past_customers or {}) do
        if now - entry.last_whisper > RETURN_TIMEOUT then
            Craftwright.ForgetPastCustomer(customer)
        end
    end
end

local function PurgeOldOrders()
    local orders = Craftwright.DB.listed_orders

    local now = time()
    local old = {}
    local timeout = Craftwright.Utils.GetSetting('customer_timeout') * 60;
    for orderID, order in pairs(orders) do
        local response = Craftwright.OrderToResponse(order)
        if not response or IsExpired(Craftwright.OrderToCustomerInfo(order), response, now, timeout) then
            table.insert(old, order)
            if response and Craftwright.OrderToCustomerInfo(order).last_whisper then
                RememberCustomer(order, Craftwright.OrderToCustomerInfo(order))
            end
        end
    end
    PurgePastCustomers(now)

    for _, order in ipairs(old) do
        removeOrder(orders, order)
    end

    return #old ~= 0
end

local function UpdateCells()
    for customer, customerInfo in pairs(Craftwright.LIVE.customers) do
        for _, response in pairs(customerInfo.responses) do
            if response.updateAge then
                response.updateAge()
            end
        end
    end

    if PurgeOldOrders() then
        CraftwrightCraftingOrderPage:ShowGeneric()
    else
        C_Timer.After(5, UpdateCells)
    end
end

local function SortItemsByComparator(items, keys, comparator)
    table.sort(items, function(lhs, rhs)
        local cmp = comparator(keys.primarySort.order, lhs, rhs);

        if cmp ~= 0 then
            if keys.primarySort.ascending then
                return cmp < 0
            else
                return cmp > 0
            end
        end

        if keys.secondarySort then
            cmp = comparator(keys.secondarySort.order, lhs, rhs);
            if keys.secondarySort.ascending then
                return cmp < 0
            else
                return cmp > 0
            end
        end

        return false;
    end);
end

function CraftwrightCraftingOrderPageMixin:DisableAnalytics()
    Craftwright.RequestGraph.Close();
    self.BrowseFrame.AnalyticsTable:Hide();
    self.BrowseFrame.ResizeButton:Hide();

    self.BrowseFrame.OrderList:SetHeight(self.BrowseFrame.CraftersPage:GetHeight());
end

function CraftwrightCraftingOrderPageMixin:EnableAnalytics()
    self.BrowseFrame.AnalyticsTable:Init();
    self.BrowseFrame.AnalyticsTable:Show();
    self.BrowseFrame.ResizeButton:Show();

    self.BrowseFrame.OrderList:SetHeight(Craftwright.DB.settings.order_list_height or 250)
end

-- columns: the constants of the fixed columns, in the order they are in the table. The
-- first column takes the space that is left.
local function ResizeTable(list, builder, columns, narrow)
    for i, column in ipairs(builder:GetColumns()) do
        local constants = columns[i - 1];
        if constants then
            column:SetFixedConstraints(narrow and constants.NarrowWidth or constants.Width, 0);
        end
    end
    local TC = CraftwrightTableConstants;
    builder:SetTableWidth(TC.TableWidth - (narrow and TC.GraphWidth or 0));
    builder:Arrange();

    -- Setting the data again lays out the rows that are on the screen.
    local scrollBox = list.ScrollBox;
    local dataProvider = scrollBox:GetDataProvider();
    if dataProvider then
        scrollBox:SetDataProvider(dataProvider, ScrollBoxConstants.RetainScrollPosition);
    end
end

-- Makes room for the graph at the right of both lists, or takes it back.
function CraftwrightCraftingOrderPageMixin:SetGraphShown(shown)
    local browse = self.BrowseFrame;
    if self.graphShown ~= shown then
        self.graphShown = shown;
        local right = shown and -CraftwrightTableConstants.GraphWidth or 0;
        browse.OrderList:SetPoint("TOPRIGHT", browse.CraftersPage, "TOPRIGHT", right, 0);
        browse.AnalyticsTable:SetPoint("BOTTOMRIGHT", browse.CraftersPage, "BOTTOMRIGHT", right, 0);

        local TC, ATC = CraftwrightTableConstants, CraftwrightAnalyticsTableConstants;
        ResizeTable(browse.OrderList, self.tableBuilder,
            { TC.CustomerName, TC.CrafterName, TC.ProfessionName, TC.Concentration, TC.Interaction, TC.Time }, shown);
        for header in self.tableBuilder:EnumerateHeaders() do
            if header.sortOrder == Craftwright.ChatOrderSortOrder.ProfessionName then
                header:SetShown(not shown); -- See NarrowWidth
            end
        end
        ResizeTable(browse.AnalyticsTable, browse.AnalyticsTable.tableBuilder,
            { ATC.ProfessionName, ATC.TotalSeen, ATC.TotalSeenFiltered, ATC.AveragePerDay, ATC.PeakPerHour,
                ATC.MedianPerCustomer, ATC.MedianPerCustomerFiltered }, shown);
    end
    browse.AnalyticsTable.ScrollBox:ForEachFrame(function(row)
        row:UpdateSelected();
    end)
end

-- The item tooltip of a row opens beside it. While the graph is there, it opens over the
-- other list instead, so that it covers neither the graph nor the rows around this one.
function CraftwrightCraftingOrderPageMixin:SetItemTooltipOwner(row)
    if not self.graphShown then
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT");
        return;
    end
    local browse = self.BrowseFrame;
    GameTooltip:SetOwner(row, "ANCHOR_NONE");
    GameTooltip:ClearAllPoints();
    if row.AddRequestSummary then -- A row of the analytics list
        GameTooltip:SetPoint("BOTTOMRIGHT", browse.OrderList, "BOTTOMRIGHT", -4, 4);
    else
        GameTooltip:SetPoint("TOPRIGHT", browse.AnalyticsTable, "TOPRIGHT", -4, -4);
    end
end

function CraftwrightCraftingOrderPageMixin:UpdateAnalytics()
    if not self:IsShown() then return end
    self.BrowseFrame.AnalyticsTable:Refresh();
end

function CraftwrightCraftingOrderPageMixin:ShowGeneric()
    local scrollBox = self.BrowseFrame.OrderList.ScrollBox;
    scrollBox:Show();

    local dataProvider = CreateDataProvider();
    scrollBox:SetDataProvider(dataProvider);

    local orders = {}
    for _, order in pairs(Craftwright.DB.listed_orders) do
        table.insert(orders, order)
    end

    SortItemsByComparator(orders, self, ApplySortOrder);

    if #orders == 0 then
        self.BrowseFrame.OrderList.ResultsText:SetText(PROFESSIONS_CUSTOMER_NO_ORDERS);
        self.BrowseFrame.OrderList.ResultsText:Show();
    else
        self.BrowseFrame.OrderList.ResultsText:Hide();
    end

    for i, order in ipairs(orders) do
        dataProvider:Insert({
            order = order,
            pageFrame = self,
            contextMenu = self.BrowseFrame.OrderList.ContextMenu
        });
    end
    scrollBox:SetDataProvider(dataProvider);

    ScrollUtil.AddManagedScrollBarVisibilityBehavior(scrollBox, self.BrowseFrame.OrderList.ScrollBar, nil, nil);

    Craftwright.History:Refresh()

    C_Timer.After(5, UpdateCells)
end

function CraftwrightCraftingOrderPageMixin:SortOrderIsValid(sortOrder)
    return sortOrder == Craftwright.ChatOrderSortOrder.ItemName or sortOrder == Craftwright.ChatOrderSortOrder.CustomerName
end

function CraftwrightCraftingOrderPageMixin:ResetSortOrder()
    self.primarySort = {
        order = Craftwright.ChatOrderSortOrder.Time,
        ascending = false
    };

    self.secondarySort = nil;

    if self.tableBuilder then
        for frame in self.tableBuilder:EnumerateHeaders() do
            frame:UpdateArrow();
        end
    end
end

function CraftwrightCraftingOrderPageMixin:GetSortOrder()
    return self.primarySort.order, self.primarySort.ascending;
end

function CraftwrightCraftingOrderPageMixin:SetSortOrder(sortOrder)
    if self.primarySort.order == sortOrder then
        self.primarySort.ascending = not self.primarySort.ascending;
    else
        self.secondarySort = CopyTable(self.primarySort);
        self.primarySort = {
            order = sortOrder,
            ascending = true
        };
    end

    if self.tableBuilder then
        for frame in self.tableBuilder:EnumerateHeaders() do
            frame:UpdateArrow();
        end
    end

    self:ShowGeneric()
    -- if self.lastRequest then
    -- self.lastRequest.offset = 0; -- Get a fresh page of sorted results
    -- self:SendOrderRequest(self.lastRequest);
    -- end
end

function CraftwrightCraftingOrderPageMixin:SetupOrderListTable()
    if not self.tableBuilder then
        self.tableBuilder = CreateTableBuilder(nil, CraftwrightOrderTableBuilderMixin);
        local function ElementDataTranslator(elementData)
            return elementData;
        end
        ScrollUtil.RegisterTableBuilder(self.BrowseFrame.OrderList.ScrollBox, self.tableBuilder, ElementDataTranslator);

        local function ElementDataProvider(elementData)
            return elementData;
        end
        self.tableBuilder:SetDataProvider(ElementDataProvider);
    end

    self.tableBuilder:Reset();
    self.tableBuilder:SetColumnHeaderOverlap(2);
    self.tableBuilder:SetHeaderContainer(self.BrowseFrame.OrderList.HeaderContainer);
    self.tableBuilder:SetTableMargins(-3, 5);
    self.tableBuilder:SetTableWidth(CraftwrightTableConstants.TableWidth);

    local PTC = CraftwrightTableConstants;

    self.tableBuilder:AddFillColumn(self, PTC.NoPadding, 1.0, 8, PTC.ItemName.RightCellPadding,
        Craftwright.ChatOrderSortOrder.ItemName, "CraftwrightCrafterTableCellItemNameTemplate");

    self.tableBuilder:AddFixedWidthColumn(self, PTC.NoPadding, PTC.CustomerName.Width, PTC.CustomerName.LeftCellPadding,
        PTC.CustomerName.RightCellPadding, Craftwright.ChatOrderSortOrder.CustomerName,
        "CraftwrightCrafterTableCellCustomerNameTemplate");

    self.tableBuilder:AddFixedWidthColumn(self, PTC.NoPadding, PTC.CrafterName.Width, PTC.CrafterName.LeftCellPadding,
        PTC.CrafterName.RightCellPadding, Craftwright.ChatOrderSortOrder.CrafterName,
        "CraftwrightCrafterTableCellCrafterNameTemplate");

    self.tableBuilder:AddFixedWidthColumn(self, PTC.NoPadding, PTC.ProfessionName.Width,
        PTC.ProfessionName.LeftCellPadding, PTC.ProfessionName.RightCellPadding,
        Craftwright.ChatOrderSortOrder.ProfessionName,
        "CraftwrightCrafterTableCellProfessionNameTemplate");

    self.tableBuilder:AddUnsortableFixedWidthColumn(self, PTC.NoPadding, PTC.Concentration.Width,
        PTC.Concentration.LeftCellPadding, PTC.Concentration.RightCellPadding, L("Concentration"),
        "CraftwrightCrafterTableCellConcentrationTemplate");

    self.tableBuilder:AddUnsortableFixedWidthColumn(self, PTC.NoPadding, PTC.Interaction.Width,
        PTC.Interaction.LeftCellPadding, PTC.Interaction.RightCellPadding, L("Replies"),
        "CraftwrightCrafterTableCellInteractionTemplate");

    self.tableBuilder:AddFixedWidthColumn(self, PTC.NoPadding, PTC.Time.Width, PTC.Time.LeftCellPadding,
        PTC.Time.RightCellPadding, Craftwright.ChatOrderSortOrder.Time, "CraftwrightCrafterTableCellTimeTemplate");

    -- AddUnsortableFixedWidthColumn

    -- self.tableBuilder:AddFixedWidthColumn(self, PTC.NoPadding, PTC.Tip.Width, PTC.Tip.LeftCellPadding,
    -- PTC.Tip.RightCellPadding, CraftwrightSortOrder.Tip, "CraftwrightCrafterTableCellActualCommissionTemplate");
    -- self.tableBuilder:AddFixedWidthColumn(self, PTC.NoPadding, PTC.Reagents.Width, PTC.Reagents.LeftCellPadding,
    -- PTC.Reagents.RightCellPadding, CraftwrightSortOrder.Reagents, "CraftwrightCrafterTableCellReagentsTemplate");
    -- self.tableBuilder:AddFixedWidthColumn(self, PTC.NoPadding, PTC.Expiration.Width, PTC.Expiration.LeftCellPadding,
    -- PTC.Expiration.RightCellPadding, CraftwrightSortOrder.Expiration,
    -- "CraftwrightCrafterTableCellExpirationTemplate");

    self.tableBuilder:Arrange();
end

local function ParentProfessionConfig(crafterInfo)
    return Craftwright.DB.characters[crafterInfo.name].parent_professions[crafterInfo.parentProfessionID];
end

-- States: 0 - all unchecked
--         1 - all checked
--         2 - indeterminate

local function ForEachProfession(op)
    local allTrue = true;
    local allFalse = true;
    for _, crafterConfig in pairs(Craftwright.DB.characters) do
        for _, ppConfig in pairs(crafterConfig.parent_professions) do
            if not ppConfig.character_disabled then
                local result = op(ppConfig);
                if result then
                    allFalse = false;
                else
                    allTrue = false;
                end
            end
        end
    end
    return allTrue and 1 or allFalse and 0 or 2;
end

local function ForEachCrafterFrame(op)
    local scrollBox = CraftwrightCraftingOrderPage.BrowseFrame.CraftersPage.CrafterList.ScrollBox
    if not scrollBox:HasView() then
        return -- The Crafters tab was not open yet
    end
    for _, frame in pairs(scrollBox:GetFrames()) do
        op(frame)
    end
end

-- We re-use the same template for the header that we use for the rows. The
-- callbacks check if they are the header and act on the whole list if so.
-- There is a second header above the orders. Both show the same state.
local allState = {} -- By ppconfig_key
local function IsAll(self)
    return self:GetParent().isAll
end

local function UpdateAllCheckBox(checkbox)
    local stateBefore = allState[checkbox.ppconfig_key];
    local state =
        ForEachProfession(function(ppConfig)
            return ppConfig[checkbox.ppconfig_key];
        end);
    allState[checkbox.ppconfig_key] = state;
    checkbox:UpdateAllCheckBoxDisplay();
    if stateBefore == 2 and state ~= 2 then
        -- If we're applying the remote state, it has already taken the snapshot
        -- for us, so we skip that step here.
        if not CraftwrightComm.applying_remote_state then
            checkbox:RememberAllUserState();
        end
    end
end

local function InitAllCheckBox(checkbox)
    if not checkbox.checked_texture then
        checkbox.indeterminate_texture = checkbox:CreateTexture();
        checkbox.indeterminate_texture:SetSize(12, 12);
        checkbox.indeterminate_texture:SetAllPoints(checkbox);
        checkbox.indeterminate_texture:SetAtlas(checkbox.indeterminate_atlas);
        checkbox.indeterminate_texture:Hide();

        checkbox.checked_texture = checkbox:GetCheckedTexture();
    end

    UpdateAllCheckBox(checkbox);
end

Craftwright_CrafterToggleMixin = {}

-- The checkbox of each setting, to find the one that belongs to a checkbox in another row.
local CHECKBOX_OF = {
    scanning_enabled = 'EnabledCheckBox',
    visual_alert_enabled = 'VisualAlertCheckBox',
    sound_alert_enabled = 'SoundAlertCheckBox',
    local_alerts_only = 'LocalAlertCheckBox',
}

function Craftwright_CrafterToggleMixin:UpdateAllCheckBoxDisplay()
    local state = allState[self.ppconfig_key];
    self.indeterminate_texture:Hide();
    if state == 0 then
        self:SetChecked(false);
    elseif state == 1 then
        self:SetCheckedTexture(self.checked_texture);
        self:SetChecked(true);
    else
        self.indeterminate_texture:Show();
        self:SetCheckedTexture(self.indeterminate_texture);
        self:SetChecked(true);
    end
end

function Craftwright_CrafterToggleMixin:RememberAllUserState()
    -- Remember the most recent user specified state so we can restore it when
    -- clicking through to the indeterminate state.
    ForEachProfession(function(ppConfig)
        ppConfig[self.ppconfig_key .. "_last"] = ppConfig[self.ppconfig_key];
    end)
end

function Craftwright_CrafterToggleMixin:OnClick(button)
    if IsAll(self) then
        if allState[self.ppconfig_key] == 2 then
            -- Moving from indeterminate to all disabled. Remember the user
            -- configured states of each box so we can click back to
            -- indeterminate to restore it.
            self:RememberAllUserState();
            allState[self.ppconfig_key] = 0;
        elseif allState[self.ppconfig_key] == 1 then
            local rememberedState = ForEachProfession(function(ppConfig) return ppConfig[self.ppconfig_key .. "_last"]; end);
            if rememberedState == 2 then
                allState[self.ppconfig_key] = 2;
            else
                allState[self.ppconfig_key] = 0;
            end
        else
            allState[self.ppconfig_key] = 1;
        end

        if allState[self.ppconfig_key] ~= 2 then
            -- Manually moving everything to all on or all off.
            local checked = allState[self.ppconfig_key] == 1;
            ForEachProfession(function(ppConfig)
                ppConfig[self.ppconfig_key] = checked;
            end)

            ForEachCrafterFrame(function(frame)
                frame[CHECKBOX_OF[self.ppconfig_key]]:SetChecked(checked);
            end)

            -- Push only the ppConfig of all characters across
            CraftwrightComm:ShareAllPpCharacterModifications();
        else
            -- When moving to the indeterminate state manually, reapply the last
            -- user state.
            ForEachProfession(function(ppConfig)
                ppConfig[self.ppconfig_key] = ppConfig[self.ppconfig_key .. "_last"];
            end)

            -- And update the display to match the saved config.
            ForEachCrafterFrame(function(frame)
                frame[CHECKBOX_OF[self.ppconfig_key]]:InitState();
            end)

            -- Push only the ppConfig of all characters across
            CraftwrightComm:ShareAllPpCharacterModifications();
        end

        self:UpdateAllCheckBoxDisplay();
    else
        local crafterInfo = self:GetParent().crafterInfo;
        ParentProfessionConfig(crafterInfo)[self.ppconfig_key] = self:GetChecked();
        local allButton = CraftwrightCraftingOrderPage.BrowseFrame.CraftersPage.CrafterList.CrafterListAllButton;
        UpdateAllCheckBox(allButton[CHECKBOX_OF[self.ppconfig_key]])

        local ppChangeOnly = true;
        CraftwrightComm:ShareCharacterModification(crafterInfo.name, crafterInfo.parentProfessionID, ppChangeOnly);
    end
    Craftwright.Settings:Refresh(); -- They say how many crafters have sound on.
    if GameTooltip:IsShown() then
        self:SetTooltip();
    end
end

-- Returns how many crafters have sound on, and how many there are.
function Craftwright.CountCraftersWithSound()
    local on, total = 0, 0;
    ForEachProfession(function(ppConfig)
        total = total + 1;
        if ppConfig.sound_alert_enabled then
            on = on + 1;
        end
    end)
    return on, total;
end

-- The same as a click on the check box for all crafters.
function Craftwright.SetSoundForAllCrafters(on)
    ForEachProfession(function(ppConfig)
        ppConfig.sound_alert_enabled = on;
    end)
    ForEachCrafterFrame(function(frame)
        frame.SoundAlertCheckBox:InitState();
    end)
    local browse = CraftwrightCraftingOrderPage.BrowseFrame;
    for _, all in ipairs({ browse.CraftersPage.CrafterList.CrafterListAllButton, browse.AllCraftersBar }) do
        if all.SoundAlertCheckBox.checked_texture then -- Otherwise it was not on the screen yet
            UpdateAllCheckBox(all.SoundAlertCheckBox);
        end
    end
    CraftwrightComm:ShareAllPpCharacterModifications();
end

function Craftwright_CrafterToggleMixin:InitState()
    self:SetChecked(ParentProfessionConfig(self:GetParent().crafterInfo)[self.ppconfig_key])
end

function Craftwright_CrafterToggleMixin:SetTooltip()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
    if self:GetChecked() then
        SetTooltipWithTitle(GameTooltip, L(self.enabled_tooltip), L(self.tooltip_details));
    else
        SetTooltipWithTitle(GameTooltip, L(self.disabled_tooltip), L(self.tooltip_details));
    end
    GameTooltip:Show();
end

function Craftwright_CrafterToggleMixin:OnEnter()
    self:GetParent().HoverBackground:Show();
    self:SetTooltip();
end

function Craftwright_CrafterToggleMixin:OnLeave()
    self:GetParent().HoverBackground:Hide();
    GameTooltip:Hide();
end

local function AddClearAnalytics(rootDescription, itemID)
    local intervals = {
        { L("1 minute"),    60 },
        { L("15 minutes "), 15 * 60 },
        { L("1 hour"),      60 * 60 },
        { L("1 day"),       24 * 60 * 60 },
        { L("1 week "),     7 * 24 * 60 * 60 },
        { L("30 days"),     30 * 24 * 60 * 60 },
        { L("180 days"),    180 * 24 * 60 * 60 },
        { L("1 year"),      365 * 24 * 60 * 60 },
    };

    local recentData = rootDescription:CreateButton(L("Clear recent data"));
    recentData:CreateTitle(L("Newer than"))
    recentData:QueueDivider();
    local function ClearItem(clearInfo)
        if Craftwright.Analytics:ClearAnalyticsForItem(itemID, clearInfo) then
            CraftwrightCraftingOrderPage:UpdateAnalytics()
        end
    end
    for _, interval in ipairs(intervals) do
        recentData:CreateButton(interval[1], ClearItem, { seconds = interval[2], recent = true });
    end

    local oldData = rootDescription:CreateButton(L("Clear old data"));
    oldData:CreateTitle(L("Older than"))
    oldData:QueueDivider();
    for i = #intervals, 1, -1 do
        local interval = intervals[i];
        oldData:CreateButton(interval[1], ClearItem, { seconds = interval[2], recent = false });
    end
end

CraftwrightAnalyticsTableListElementMixin = CreateFromMixins(TableBuilderRowMixin);

function CraftwrightAnalyticsTableListElementMixin:OnClick(button)
    if button == "LeftButton" then
        Craftwright.RequestGraph:Toggle(self.item);
    end

    if button == "RightButton" then
        MenuUtil.CreateContextMenu(self, function(owner, rootDescription)
            rootDescription:CreateTitle(owner.item.name);

            local professionAssignment = rootDescription:CreateButton("Assign Profession");
            local professions = GetSortedProfessions();
            for _, profession in ipairs(professions) do
                professionAssignment:CreateRadio(profession.name,
                    function(ppID) return Craftwright.DB.analytics.seen_items[owner.item.itemID].ppID == ppID; end,
                    function(ppID)
                        Craftwright.DB.analytics.seen_items[owner.item.itemID].ppID = ppID;
                        CraftwrightCraftingOrderPage:UpdateAnalytics()
                    end,
                    profession.ppID);
            end

            AddClearAnalytics(rootDescription, owner.item.itemID);
        end);
    end
end

function CraftwrightAnalyticsTableListElementMixin:OnLineEnter()
    self.HighlightTexture:Show();
    CraftwrightCraftingOrderPage:SetItemTooltipOwner(self);
    GameTooltip:SetItemByID(self.item.itemID); -- Adds our request summary, see below
    GameTooltip:Show();
end

function CraftwrightAnalyticsTableListElementMixin:OnLineLeave()
    self.HighlightTexture:Hide();
    GameTooltip:Hide();
end

function CraftwrightAnalyticsTableListElementMixin:AddRequestSummary(tooltip)
    local times = self.item.times;
    if #times == 0 then return; end

    local last = date("%d %b, %H:%M", Craftwright.Analytics.GetTimeStamp(times[#times]));
    tooltip:AddLine(" ");
    if #times == 1 then
        tooltip:AddLine(string.format(L("Requested once, on %s"), last), 1, 1, 1);
    else
        tooltip:AddLine(string.format(L("Requested %d times, last on %s"), #times, last), 1, 1, 1);
    end
    tooltip:AddLine(L("Left click: Show the graph"));
end

function CraftwrightAnalyticsTableListElementMixin:Init(elementData)
    self.item = elementData.item;
    self.pageFrame = elementData.pageFrame;
    self.contextMenu = elementData.contextMenu;
    self:UpdateSelected();
end

function CraftwrightAnalyticsTableListElementMixin:UpdateSelected()
    self.SelectedTexture:SetShown(Craftwright.RequestGraph:IsShownFor(self.item.itemID));
end

local function GetHoveredAnalyticsRow()
    local owner = GameTooltip:GetOwner();
    return owner and owner.AddRequestSummary and owner;
end

local function GetHoveredOrder()
    local owner = GameTooltip:GetOwner();
    return owner and owner.AddConcentration and owner;
end

-- The game rebuilds an item's tooltip whenever more of its data arrives, which
-- drops lines added from the outside. This runs on every rebuild.
TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
    local row = tooltip == GameTooltip and GetHoveredAnalyticsRow();
    if row then
        row:AddRequestSummary(tooltip);
    end
    local order = tooltip == GameTooltip and GetHoveredOrder();
    if order then
        order:AddConcentration(tooltip);
    end
end)

-- Comparing with your equipped item is no help here, and it would cover the list.
for _, comparison in ipairs(GameTooltip.shoppingTooltips) do
    comparison:HookScript("OnShow", function(self)
        if GetHoveredAnalyticsRow() then
            self:Hide();
        end
    end)
end

CraftwrightAnalyticsTableMixin = {}

local analyticsInitialized = false
function CraftwrightAnalyticsTableMixin:Init()
    if not Craftwright.DB.analytics.enabled or analyticsInitialized then return; end

    self:ResetSortOrder();

    local pad = 5;
    local spacing = 1;
    local view = CreateScrollBoxListLinearView(pad, pad, pad, pad, spacing);
    view:SetElementInitializer("CraftwrightAnalyticsTableListElementTemplate", function(button, elementData)
        button:Init(elementData);
    end);
    ScrollUtil.InitScrollBoxListWithScrollBar(self.ScrollBox, self.ScrollBar, view);

    if not self.tableBuilder then
        self.tableBuilder = CreateTableBuilder(nil, CraftwrightAnalyticsTableBuilderMixin);
        local function ElementDataTranslator(elementData)
            return elementData;
        end
        ScrollUtil.RegisterTableBuilder(self.ScrollBox, self.tableBuilder, ElementDataTranslator);

        local function ElementDataProvider(elementData)
            return elementData;
        end
        self.tableBuilder:SetDataProvider(ElementDataProvider);
    end

    self.tableBuilder:Reset();
    self.tableBuilder:SetColumnHeaderOverlap(2);
    self.tableBuilder:SetHeaderContainer(self.HeaderContainer);
    self.tableBuilder:SetTableMargins(-3, 5);
    self.tableBuilder:SetTableWidth(CraftwrightTableConstants.TableWidth);

    local ATC = CraftwrightAnalyticsTableConstants;

    self.tableBuilder:AddFillColumn(self, ATC.NoPadding, 1.0, 8, ATC.ItemName.RightCellPadding,
        Craftwright.AnalyticsTableSortOrder.ItemName, "CraftwrightAnalyticsCellItemNameTemplate");

    self.tableBuilder:AddFixedWidthColumn(self, ATC.NoPadding, ATC.ProfessionName.Width,
        ATC.ProfessionName.LeftCellPadding,
        ATC.ProfessionName.RightCellPadding, Craftwright.AnalyticsTableSortOrder.ProfessionName,
        "CraftwrightAnalyticsTableCellProfessionNameTemplate");

    self.tableBuilder:AddFixedWidthColumn(self, ATC.NoPadding, ATC.TotalSeen.Width, ATC.TotalSeen.LeftCellPadding,
        ATC.TotalSeen.RightCellPadding, Craftwright.AnalyticsTableSortOrder.TotalSeen,
        "CraftwrightAnalyticsTableCellTotalSeenTemplate");

    self.tableBuilder:AddFixedWidthColumn(self, ATC.NoPadding, ATC.TotalSeenFiltered.Width,
        ATC.TotalSeenFiltered.LeftCellPadding,
        ATC.TotalSeenFiltered.RightCellPadding, Craftwright.AnalyticsTableSortOrder.TotalSeenFiltered,
        "CraftwrightAnalyticsTableCellTotalSeenFilteredTemplate");

    self.tableBuilder:AddFixedWidthColumn(self, ATC.NoPadding, ATC.AveragePerDay.Width, ATC.AveragePerDay
        .LeftCellPadding,
        ATC.AveragePerDay.RightCellPadding, Craftwright.AnalyticsTableSortOrder.AveragePerDay,
        "CraftwrightAnalyticsTableCellAveragePerDayTemplate");

    self.tableBuilder:AddFixedWidthColumn(self, ATC.NoPadding, ATC.PeakPerHour.Width, ATC.PeakPerHour.LeftCellPadding,
        ATC.PeakPerHour.RightCellPadding, Craftwright.AnalyticsTableSortOrder.PeakPerHour,
        "CraftwrightAnalyticsTableCellPeakPerHourTemplate");

    self.tableBuilder:AddFixedWidthColumn(self, ATC.NoPadding, ATC.MedianPerCustomer.Width,
        ATC.MedianPerCustomer.LeftCellPadding,
        ATC.MedianPerCustomer.RightCellPadding, Craftwright.AnalyticsTableSortOrder.MedianPerCustomer,
        "CraftwrightAnalyticsTableCellMedianPerCustomerTemplate");

    self.tableBuilder:AddFixedWidthColumn(self, ATC.NoPadding, ATC.MedianPerCustomerFiltered.Width,
        ATC.MedianPerCustomerFiltered.LeftCellPadding,
        ATC.MedianPerCustomerFiltered.RightCellPadding, Craftwright.AnalyticsTableSortOrder.MedianPerCustomerFiltered,
        "CraftwrightAnalyticsTableCellMedianPerCustomerFilteredTemplate");

    self.tableBuilder:Arrange();

    analyticsInitialized = true
end

function CraftwrightAnalyticsTableMixin:SortOrderIsValid(sortOrder)
    return true;
end

function CraftwrightAnalyticsTableMixin:ResetSortOrder()
    self.primarySort = {
        order = Craftwright.AnalyticsTableSortOrder.TotalSeen,
        ascending = false
    };

    self.secondarySort = nil;

    if self.tableBuilder then
        for frame in self.tableBuilder:EnumerateHeaders() do
            frame:UpdateArrow();
        end
    end
end

function CraftwrightAnalyticsTableMixin:GetSortOrder()
    return self.primarySort.order, self.primarySort.ascending;
end

function CraftwrightAnalyticsTableMixin:SetSortOrder(sortOrder)
    if self.primarySort.order == sortOrder then
        self.primarySort.ascending = not self.primarySort.ascending;
    else
        self.secondarySort = CopyTable(self.primarySort);
        self.primarySort = {
            order = sortOrder,
            ascending = true
        };
    end

    if self.tableBuilder then
        for frame in self.tableBuilder:EnumerateHeaders() do
            frame:UpdateArrow();
        end
    end

    self:Refresh()
end

function CraftwrightAnalyticsTableMixin:OnShow()
    self:Refresh();
end

local function ApplyAnalyticsSortOrder(sortOrder, lhsItem, rhsItem)
    if sortOrder == Craftwright.AnalyticsTableSortOrder.ItemName then
        return SortUtil.CompareUtf8i(lhsItem.name, rhsItem.name);
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.ProfessionName then
        return SortUtil.CompareUtf8i(lhsItem.profession, rhsItem.profession);
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.TotalSeen then
        return SortUtil.CompareNumeric(lhsItem.totalSeen, rhsItem.totalSeen);
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.TotalSeenFiltered then
        return SortUtil.CompareNumeric(lhsItem.totalSeenFiltered, rhsItem.totalSeenFiltered);
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.AveragePerDay then
        return SortUtil.CompareNumeric(lhsItem.averagePerDay, rhsItem.averagePerDay);
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.PeakPerHour then
        return SortUtil.CompareNumeric(lhsItem.peakPerHour, rhsItem.peakPerHour);
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.MedianPerCustomer then
        return SortUtil.CompareNumeric(lhsItem.medianPerCustomer, rhsItem.medianPerCustomer);
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.MedianPerCustomerFiltered then
        return SortUtil.CompareNumeric(lhsItem.medianPerCustomerFiltered, rhsItem.medianPerCustomerFiltered);
    end
    return 0;
end

local function GetTimeStamp(timeEntry)
    return Craftwright.Analytics.GetTimeStamp(timeEntry);
end

local function CalculateAveragePerDay(times)
    local totalTimes = #times;
    local timeSpan = GetTimeStamp(times[totalTimes]) - GetTimeStamp(times[1]);
    local numberOfDays = math.max(1, timeSpan / 86400);
    return totalTimes / numberOfDays;
end

local function CalculateMedianPerCustomer(times)
    local indices = {}
    local n = #times;
    for i = 1, n do
        indices[i] = i
    end

    table.sort(indices, function(lhs, rhs)
        local lhsValue = type(times[lhs]) == "table" and times[lhs].c or 1;
        local rhsValue = type(times[rhs]) == "table" and times[rhs].c or 1;
        return lhsValue < rhsValue;
    end)

    -- Ignoring full correctness for simplicity, median is half way ignoring odd/even count.
    local medianPerCustomer = times[indices[math.ceil(n / 2)]]

    -- Count the number of entries that included a repeat count, then get the
    -- median of those. We're sorted low-high with raw timestamps first. Walk
    -- until we hit the first entry with a count. We likely have far more single
    -- requests than repeats, so walk in reverse.
    local begin = 1;
    for i = #indices, 1, -1 do
        if type(times[indices[i]]) ~= "table" then
            begin = i + 1;
            break;
        end
    end

    local filteredTotal = n - begin;
    local medianPerCustomerFiltered = times[indices[math.ceil(filteredTotal / 2) + begin]]

    return type(medianPerCustomer) == "table" and medianPerCustomer.c or 1,
        type(medianPerCustomerFiltered) == "table" and medianPerCustomerFiltered.c or 1;
end

local function CalculatePeakPerHour(times)
    local peakHour = nil;
    local peakCount = 0;
    local j = 1;
    for i = 1, #times do
        local windowStart = GetTimeStamp(times[i]);
        local windowEnd = windowStart + 3600;

        -- Move to the end of the 1 hour window after i.
        while j <= #times and GetTimeStamp(times[j]) <= windowEnd do
            j = j + 1;
        end

        local count = j - i;
        if count > peakCount then
            peakCount = count;
            peakHour = windowStart;
        end
    end
    return peakCount, peakHour;
end

local function CountDuplicates(array)
    local count = 0
    for _, value in ipairs(array) do
        if type(value) == "table" and value.c and value.c > 1 then
            count = count + 1
        end
    end
    return count
end

local function TableSize(tbl)
    local count = 0
    for _, _ in pairs(tbl) do
        count = count + 1
    end
    return count
end

function CraftwrightAnalyticsTableMixin:Refresh()
    if not Craftwright.DB.analytics.enabled then return; end

    self.ScrollBox:Show();

    local seenItems = Craftwright.DB.analytics.seen_items;
    if not seenItems or not next(seenItems) then
        Craftwright.RequestGraph:Update({});
        self.ResultsText:SetText(L("No analytics data"));
        self.ResultsText:Show();
        return;
    else
        self.ResultsText:Hide();
    end

    local items = {}
    for itemID, itemInfo in pairs(seenItems) do
        local item = Item:CreateFromItemID(itemID);
        item:ContinueOnItemLoad(function()
            local peakPerHour, peakHour = CalculatePeakPerHour(itemInfo.times);
            local medianPerCustomer, medianPerCustomerFiltered = CalculateMedianPerCustomer(itemInfo.times);
            table.insert(items, {
                itemID = itemID,
                times = itemInfo.times,
                name = item:GetItemName(),
                profession = itemInfo.ppID and Craftwright.Utils.ColorizedProfessionNameByID(itemInfo.ppID) or "Unknown",
                totalSeen = #itemInfo.times,
                totalSeenFiltered = CountDuplicates(itemInfo.times),
                averagePerDay = CalculateAveragePerDay(itemInfo.times),
                peakPerHour = peakPerHour,
                peakHour = peakHour,
                medianPerCustomer = medianPerCustomer,
                medianPerCustomerFiltered = medianPerCustomerFiltered,
            })
        end)
    end

    local dataProvider = CreateDataProvider();
    self.ScrollBox:SetDataProvider(dataProvider);
    local function OnAllItemsLoaded()
        if #items ~= TableSize(seenItems) then
            -- Wait for all item links to be asynchronously loaded.
            C_Timer.After(0, OnAllItemsLoaded)
            --return;
        end

        SortItemsByComparator(items, self, ApplyAnalyticsSortOrder);

        for _, item in ipairs(items) do
            dataProvider:Insert({
                item = item,
                pageFrame = self,
            });
        end
        self.ScrollBox:SetDataProvider(dataProvider);
        Craftwright.RequestGraph:Update(items);
    end

    OnAllItemsLoaded();
end

local function EscapeCSV(str)
    if str:find('[,"]') then
        -- Double up any existing quotes
        str = str:gsub('"', '""')
        -- Enclose the entire string in double quotes
        str = '"' .. str .. '"'
    end
    return str
end

Craftwright_ResetAnalyticsButtonMixin = {}

function Craftwright_ResetAnalyticsButtonMixin:OnLoad()
    self:SetText(L("Analytics Options"))
    self:FitToText();

    Craftwright.Utils.onLoad(function()
        self:SetupMenu(function(owner, rootDescription)
            do
                local function IsSelected()
                    return Craftwright.DB.analytics.enabled;
                end

                local function SetSelected()
                    Craftwright.DB.analytics.enabled = not Craftwright.DB.analytics.enabled;
                    UpdateAnalyticsEnabled();
                end

                rootDescription:CreateCheckbox(L("Gather Analytics"), IsSelected, SetSelected);
            end
            rootDescription:CreateTitle(L("Reset Data"));
            AddClearAnalytics(rootDescription);
            rootDescription:QueueDivider();
            rootDescription:QueueTitle(L("Export"));
            rootDescription:CreateButton(L("Export CSV"), function()
                local seenItems = Craftwright.DB.analytics.seen_items;
                if not seenItems or not next(seenItems) then return; end

                local csv = "itemID,name,time,count,wowhead" .. "\n";
                for itemID, entry in pairs(seenItems) do
                    local item = Item:CreateFromItemID(itemID);
                    local name = EscapeCSV(item:GetItemName());
                    for _, time in ipairs(entry.times) do
                        local t = type(time) == "table" and time.t or time;
                        local c = type(time) == "table" and time.c or 1;
                        csv = csv ..
                            string.format("%d,%s,%d,%d,https://www.wowhead.com/item=%d/", itemID, name, t,
                                c, itemID) ..
                            "\n";
                    end
                end
                Craftwright.Utils.DumpCopyableText(csv);
            end)
        end);
    end)
end

Craftwright_ResizeOrderListButtonMixin = {}

function Craftwright_ResizeOrderListButtonMixin:OnLoad()
    self:EnableMouse(true)
    self:RegisterForDrag("LeftButton")
end

function Craftwright_ResizeOrderListButtonMixin:OnMouseDown()
    self.isDragging = true

    self.startY = select(2, GetCursorPosition())
    self.startHeight = self:GetParent().OrderList:GetHeight()
    self:GetParent().OrderList:SetScript("OnUpdate", function()
        if self.isDragging then
            local currentY = select(2, GetCursorPosition())
            local offsetY = self.startY - currentY;
            local newHeight = math.min(450, math.max(self.startHeight + offsetY, 100))
            self:GetParent().OrderList:SetHeight(newHeight)
            Craftwright.DB.settings.order_list_height = newHeight;
        end
    end)
end

function Craftwright_ResizeOrderListButtonMixin:OnMouseUp()
    self.isDragging = false
    self:GetParent().OrderList:SetScript("OnUpdate", nil);
    ResetCursor()
end

function Craftwright:GetSortedCrafters()
    local crafterRows = {}
    for name, info in pairs(Craftwright.DB.characters) do
        for parentProfessionID, ppInfo in pairs(info.parent_professions) do
            if not ppInfo.character_disabled then
                table.insert(crafterRows, {
                    name = name,
                    parentProfessionID = parentProfessionID,
                })
            end
        end
    end

    -- Sort characters so all primary crafters appear first, then alphabetically within the two groups.
    table.sort(crafterRows, function(lhs, rhs)
        local lhsPpConfig = Craftwright.DB.characters[lhs.name].parent_professions[lhs.parentProfessionID];
        local rhsPpConfig = Craftwright.DB.characters[rhs.name].parent_professions[rhs.parentProfessionID];

        local secondarySort = function()
            if lhs.name ~= rhs.name then
                return lhs.name < rhs.name
            end

            local lhsProfInfo = C_TradeSkillUI.GetProfessionInfoBySkillLineID(lhs.parentProfessionID);
            local rhsProfInfo = C_TradeSkillUI.GetProfessionInfoBySkillLineID(rhs.parentProfessionID);

            return lhsProfInfo.professionName < rhsProfInfo.professionName
        end

        if lhsPpConfig.primary_crafter then
            if rhsPpConfig.primary_crafter then
                return secondarySort()
            end
            return true;
        end

        if rhsPpConfig.primary_crafter then
            return false;
        end

        return secondarySort()
    end)
    return crafterRows;
end

Craftwright_CrafterListMixin = {}

function Craftwright_CrafterListMixin:SetupCrafterList()
    self.CrafterListAllButton:Setup();

    local topPadding = 3;
    local leftPadding = 4;
    local rightPadding = 2;
    local spacing = 5;
    local view = CreateScrollBoxListLinearView(topPadding, 0, leftPadding, rightPadding, spacing);

    local function FrameInitializer(frame, crafterInfo)
        local crafterName = Craftwright.ColorizeFullCrafterName(crafterInfo.name)
        frame.CrafterName:SetText(crafterName)
        -- As wide as the name, so that the star follows it, but clear of the profession.
        frame.CrafterName:SetWidth(math.min(frame.CrafterName:GetUnboundedStringWidth() + 1, 260))
        frame.crafterInfo = crafterInfo
        frame.EnabledCheckBox:InitState()
        frame.SoundAlertCheckBox:InitState()
        frame.VisualAlertCheckBox:InitState()
        frame.LocalAlertCheckBox:InitState()
        frame.ProfessionIcon:SetTexture(C_TradeSkillUI.GetTradeSkillTexture(crafterInfo.parentProfessionID))
        frame:RegisterForClicks("AnyUp");

        local profInfo = C_TradeSkillUI.GetProfessionInfoBySkillLineID(crafterInfo.parentProfessionID);
        frame.ProfessionName:SetText(Craftwright.Utils.ColorizeProfessionName(profInfo.professionID,
            profInfo.professionName))

        if Craftwright.DB.characters[crafterInfo.name].parent_professions[crafterInfo.parentProfessionID].primary_crafter then
            frame.PrimaryCrafterIcon:Show();
        else
            frame.PrimaryCrafterIcon:Hide();
        end
        frame.LinkedAccountIcon:Init(frame.crafterInfo);
    end

    view:SetElementFactory(function(factory)
        factory("CraftwrightCrafterListElementTemplate", FrameInitializer);
    end);

    ScrollUtil.InitScrollBoxListWithScrollBar(self.ScrollBox, self.ScrollBar, view);

    -- Highly unlikely to ever need a scroll bar, so hide it unless needed.
    -- Tested one time with 20 dummy characters in the config and the scroll
    -- bar did appear and was usable.
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(self.ScrollBox, self.ScrollBar, nil,
        nil);


    local crafterRows = Craftwright.GetSortedCrafters();
    local dataProvider = CreateDataProvider(crafterRows)
    self.ScrollBox:SetDataProvider(dataProvider, ScrollBoxConstants.RetainScrollPosition);
end

function Craftwright_CrafterListMixin:OnLoad()
    self.ScanHeader:SetText(L('crafters.scan'))
    self.CrafterHeader:SetText(L('crafters.crafter'))
    self.ProfessionHeader:SetText(L('Profession'))
    self.BannerHeader:SetText(L('crafters.banner'))
    self.SoundHeader:SetText(L('crafters.sound'))
    self.WarbandHeader:SetText(L('crafters.other_characters'))
end

function Craftwright_CrafterListMixin:OnShow()
    self:SetupCrafterList();
end

CraftwrightCrafterListElementMixin = {}

function CraftwrightCrafterListElementMixin:OnEnter()
    self.HoverBackground:Show();
end

function CraftwrightCrafterListElementMixin:OnLeave()
    self.HoverBackground:Hide();
end

function Craftwright.OnCrafterListModified()
    -- Refresh the list and the bar above the orders to display the change.
    local browse = CraftwrightCraftingOrderPage.BrowseFrame;
    browse.CraftersPage.CrafterList:SetupCrafterList();
    browse.AllCraftersBar:Setup();

    -- Reload the scanner data to apply the change.
    Craftwright.Scanner.LoadConfig()
end

-- Provide common properties for our various confirmations.
local function SetupPopupDialog(key, config)
    local popup = {
        button2 = "Cancel",
        OnCancel = nil,
        hasEditBox = true,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3, -- Avoid UI taint issues by using a higher index
        EditBoxOnEnterPressed = function(self)
            local parent = self:GetParent()
            parent:GetButton1():Click() -- Simulate a click on the Confirm button
        end,
        EditBoxOnEscapePressed = function(self)
            local parent = self:GetParent()
            parent:GetButton2():Click() -- Simulate a click on the Cancel button
        end,
    };
    for key, value in pairs(config) do
        popup[key] = value;
    end
    StaticPopupDialogs[key] = popup;
end

function Craftwright.RemoveChildProfessions(charConfig, ppID)
    local pConfigs = charConfig.professions;
    for profID, config in pairs(pConfigs) do
        if config.parentProfID == ppID then
            pConfigs[profID] = nil;
        end
    end
end

-- The confirmation dialog to 'disable' a profession for a specific character.
SetupPopupDialog("CRAFTWRIGHT_CONFIRM_CONFIG_DELETE", {
    text = L(LID.DELETE_CONFIG_TOOLTIP_TEXT) .. '\n\n' .. L(LID.DELETE_CONFIG_CONFIRM),
    button1 = "Delete",
    OnAccept = function(self, crafterInfo)
        local userInput = self.EditBox:GetText()
        if string.lower(userInput) == "delete" then
            local charConfig = Craftwright.DB.characters[crafterInfo.name];

            -- Flag the profession as disabled. We don't fully delete it
            -- because we want to remember that the user disabled it so
            -- we don't keep re-enabling it when they open the
            -- profession window.
            local parentProfID = crafterInfo.parentProfessionID;

            -- Wipe the ppConfig to a clean slate.
            local rev = charConfig.parent_professions[parentProfID].rev;
            charConfig.parent_professions[parentProfID] = Craftwright.Utils.DeepCopy(Craftwright.CONST.DEFAULT_PPCONFIG);
            local ppConfig = charConfig.parent_professions[parentProfID];
            ppConfig.rev = rev; -- The revision needs to persist through disable/enable cycles so we know which side wins.
            ppConfig.character_disabled = true;

            -- Delete all details about the expansion level professions.
            Craftwright.RemoveChildProfessions(charConfig, parentProfID);

            -- Send the modification to any linked accounts.
            local ppChangeOnly = true;
            CraftwrightComm:ShareCharacterModification(crafterInfo.name, parentProfID, ppChangeOnly);

            Craftwright.Config.RemoveMissingProfessionNodes(crafterInfo.name)
            Craftwright.OnCrafterListModified();
            Craftwright.Events:Emit('CHARACTER_DISABLED', crafterInfo.name, parentProfID)
        else
            print("CraftWright confirmation failed.")
        end
    end
})

-- The confirmation dialog to 'cleanup' a profession for a specific character.
SetupPopupDialog("CRAFTWRIGHT_CONFIRM_CONFIG_CLEANUP", {
    text = L(LID.CLEANUP_CONFIG_TOOLTIP_TEXT) .. '\n\n' .. L(LID.CLEANUP_CONFIG_CONFIRM),
    button1 = "Cleanup",
    OnAccept = function(self, crafterInfo)
        local userInput = self.EditBox:GetText()
        if string.lower(userInput) == "cleanup" then
            local charConfig = Craftwright.DB.characters[crafterInfo.name];

            -- Fully delete the parent profession and all references to it
            local parentProfID = crafterInfo.parentProfessionID;
            charConfig.parent_professions[parentProfID] = nil;

            local pConfigs = charConfig.professions;
            for profID, config in pairs(pConfigs) do
                if config.parentProfID == parentProfID then
                    pConfigs[profID] = nil;
                end
            end

            Craftwright.Warband:Forget(crafterInfo.name)
            Craftwright.Config.RemoveMissingProfessionNodes(crafterInfo.name)
            Craftwright.OnCrafterListModified();
        else
            print("CraftWright confirmation failed.")
        end
    end
})

Craftwright_PrimaryCrafterIconMixin = {}

function Craftwright_PrimaryCrafterIconMixin:OnShow()
    local linkedAccount = self:GetParent().LinkedAccountIcon;
    linkedAccount:ClearAllPoints()
    linkedAccount:SetPoint("LEFT", self, "RIGHT", 2, 0)
end

function Craftwright_PrimaryCrafterIconMixin:OnHide()
    local linkedAccount = self:GetParent().LinkedAccountIcon;
    if linkedAccount then
        linkedAccount:ClearAllPoints()
        linkedAccount:SetPoint("LEFT", self:GetParent().CrafterName, "RIGHT", 2, 0)
    end
end

Craftwright_LinkedAccountIconMixin = {}

function Craftwright_LinkedAccountIconMixin:Init(crafterInfo)
    -- GetParent() doesn't return during OnLoad, so we have a manual init call
    -- to receive the crafterInfo directly.
    local charConfig = Craftwright.DB.characters[crafterInfo.name];
    if charConfig.sourceID and charConfig.sourceID ~= Craftwright.DB.settings.my_uuid then
        self:Show();
    else
        self:Hide();
    end
end

function Craftwright_LinkedAccountIconMixin:OnEnter()
    local crafter = self:GetParent().crafterInfo.name;
    local sourceID = Craftwright.DB.characters[crafter].sourceID;
    local nickname = Craftwright.DB.realm.linked_accounts[sourceID].nickname;

    GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
    GameTooltip:SetText(string.format(L(LID.REMOTE_CRAFTER_SUMMARY), nickname));
    GameTooltip:Show()
end

function Craftwright_LinkedAccountIconMixin:OnLeave()
    GameTooltip:Hide()
end

Craftwright_ProxyEnabledMixin = {}

function Craftwright_ProxyEnabledMixin:OnShow()
    local value = Craftwright.DB.settings[self.key] or false;
    self:SetChecked(value);
    self.Text:SetText(L(self.key));
end

function Craftwright_ProxyEnabledMixin:OnClick()
    Craftwright.DB.settings[self.key] = not Craftwright.DB.settings[self.key];

    -- If disabled out in the world, we need a kick to hide the button.
    CraftwrightScannerMenu:UpdateFrameVisibility();
end

function Craftwright_ProxyEnabledMixin:OnEnter()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
    GameTooltip:SetText(L(LID[self.tooltip]), 1, 1, 1, 1, true)
    GameTooltip:Show()
end

function Craftwright_ProxyEnabledMixin:OnLeave()
    GameTooltip:Hide()
end

Craftwright_LinkAccountButtonMixin = {}

function Craftwright_LinkAccountButtonMixin:Reset()
    self:SetText(L("Link Account"));
    self:FitToText();
end

function Craftwright_LinkAccountButtonMixin:OnShow()
    self:Reset();
end

function Craftwright_LinkAccountButtonMixin:OnLoad()
    self:Reset();
end

function Craftwright_LinkAccountButtonMixin:OnClick()
    local Validator = function(fullcontrol, analytics, character, nickname)
        return fullcontrol == true or analytics == true;
    end

    local OnAccept = function(fullcontrol, analytics, character, nickname)
        if not Craftwright.State.realmID and string.find(character, "-") == nil then
            -- On non-connected realms, hardcode the realm to our own to
            -- avoid auto-complete on whisper sending to our own characters
            -- on other realms.
            character = Craftwright.GetUnitName(character, true, true);
        end
        local permissions = {};
        if fullcontrol then
            table.insert(permissions, CraftwrightComm.Permissions.Full);
        elseif analytics then
            table.insert(permissions, CraftwrightComm.Permissions.Analytics);
        end
        CraftwrightComm:SendHandshake(character, nickname, permissions);
    end
    local elements = {
        {
            type = Craftwright.Dialog.Element.Text,
            text = L(LID.ACCOUNT_LINK_DESC),
        },
        {
            type = Craftwright.Dialog.Element.Text,
            text = L(LID.ACCOUNT_LINK_PERMISSIONS_DESC),
        },
        {
            type = Craftwright.Dialog.Element.CheckButton,
            default = true,
            text = L(CraftwrightComm.PermissionStrings[CraftwrightComm.Permissions.Full].name),
            description = L(CraftwrightComm.PermissionStrings[CraftwrightComm.Permissions.Full].desc),
        },
        {
            type = Craftwright.Dialog.Element.CheckButton,
            text = L(CraftwrightComm.PermissionStrings[CraftwrightComm.Permissions.Analytics].name),
            description = L(CraftwrightComm.PermissionStrings[CraftwrightComm.Permissions.Analytics].desc),
        },
        {
            type = Craftwright.Dialog.Element.Text,
            text = L(LID.ACCOUNT_LINK_PROMPT_CHARACTER),
            padding = 10,
        },
        {
            type = Craftwright.Dialog.Element.EditBox,
        },
        {
            type = Craftwright.Dialog.Element.Text,
            text = L(LID.ACCOUNT_LINK_PROMPT_NICKNAME),
            padding = 10,
        },
        {
            type = Craftwright.Dialog.Element.EditBox,
        },
    }
    Craftwright.Dialog.Show({
        key = "link_account",
        title = L("Link Account"),
        submit = L("Link Account"),
        Validator = Validator,
        OnAccept = OnAccept,
        elements = elements,
    })
end

function Craftwright.OnPendingPeerAdded()
    CraftwrightCraftingOrderPage.BrowseFrame.CraftersPage.LinkedAccountList.LinkAccountButton:Reset();

    if CraftwrightCraftingOrderPage:IsShown() then
        CreateAcceptLinkedAccountDialog();
    end
end

function Craftwright.OnPendingPeerAccepted()
    CraftwrightCraftingOrderPage.BrowseFrame.CraftersPage.LinkedAccountList:Init();
end

Craftwright_LinkedAccountListMixin = {}

function Craftwright_LinkedAccountListMixin:OnShow()
    self:Init();
end

local function FormatTimeAgo(pastTime)
    local currentTime = time()
    local diff = currentTime - pastTime

    if diff < 60 then
        return diff .. "s"
    elseif diff < 3600 then
        local minutes = math.floor(diff / 60)
        return minutes .. "m"
    else
        local hours = math.floor(diff / 3600)
        return hours .. "h"
    end
end

function Craftwright_LinkedAccountListMixin:Init()
    -- If there are linked accounts, show additional controls for them.
    -- Otherwise, we only show the button to create a link.
    local linked = Craftwright.DB.realm.linked_accounts;
    local showList = linked ~= nil and next(linked) ~= nil;

    self.Title:SetText(L("Linked Accounts"));
    self.EmptyText:SetText(L('crafters.no_accounts'));
    self.EmptyText:SetShown(not showList);
    self.ProxyReceiveEnabled:SetShown(showList);
    self.ProxySendEnabled:SetShown(showList);
    self.ScrollBox:SetShown(showList);
    self.ScrollBar:SetShown(showList);

    if not showList then
        return;
    end

    local topPadding = 3;
    local leftPadding = 4;
    local rightPadding = 2;
    local spacing = 1;
    local view = CreateScrollBoxListLinearView(topPadding, 0, leftPadding, rightPadding, spacing);

    local function FrameInitializer(frame, linkedAccount)
        frame.linkedAccount = linkedAccount;
        frame.AccountName:SetText(linkedAccount.info.nickname);
        frame.UpdateDisplay = function(frame)
            local linkedAccount = frame.linkedAccount;
            local connectedTo, lastSeen = CraftwrightComm:LinkState(linkedAccount.sourceID);
            frame.LinkState:SetText(connectedTo and
                string.format(L(LID.LINK_ACTIVE), Craftwright.NameAndRealmToName(connectedTo, true),
                    FormatTimeAgo(lastSeen)) or
                FRIENDS_LIST_OFFLINE);

            frame.StatusIcon:SetTexture(connectedTo and FRIENDS_TEXTURE_ONLINE or FRIENDS_TEXTURE_OFFLINE);
        end
        frame.UpdateDisplay(frame);
    end

    view:SetElementFactory(function(factory)
        factory("Craftwright_LinkedAccountListElementTemplate", FrameInitializer);
    end);

    ScrollUtil.InitScrollBoxListWithScrollBar(self.ScrollBox, self.ScrollBar, view);

    -- Highly unlikely to ever need a scroll bar, so hide it unless needed.
    -- Tested one time with 20 dummy characters in the config and the scroll
    -- bar did appear and was usable.
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(self.ScrollBox, self.ScrollBar, nil,
        nil);

    local linkedAccounts = {}
    for sourceID, info in pairs(Craftwright.DB.realm.linked_accounts) do
        table.insert(linkedAccounts, {
            sourceID = sourceID,
            info = info
        });
    end

    -- Sort characters so all primary crafters appear first, then alphabetically within the two groups.
    table.sort(linkedAccounts, function(lhs, rhs)
        return lhs.info.nickname < rhs.info.nickname;
    end)

    local dataProvider = CreateDataProvider(linkedAccounts)
    self.ScrollBox:SetDataProvider(dataProvider, ScrollBoxConstants.RetainScrollPosition);

    local function UpdateDisplay()
        if CraftwrightCraftingOrderPage:IsShown() then
            for _, frame in pairs(CraftwrightCraftingOrderPage.BrowseFrame.CraftersPage.LinkedAccountList.ScrollBox:GetFrames()) do
                frame.UpdateDisplay(frame);
            end

            C_Timer.After(5, self.UpdateDisplay)
        end
    end

    if self.UpdateDisplay then
        self.UpdateDisplay:Cancel();
    end
    self.UpdateDisplay = C_FunctionContainers.CreateCallback(UpdateDisplay);
    UpdateDisplay();
end

Craftwright_LinkedAccountListElementMixin = {}

function Craftwright_LinkedAccountListElementMixin:OnClick()
    local linkedAccountID = self.linkedAccount.sourceID;
    local linkedAccount = self.linkedAccount.info;
    MenuUtil.CreateContextMenu(owner, function(owner, rootDescription)
        local hasFull = Craftwright.Utils.Contains(linkedAccount.permissions, CraftwrightComm.Permissions.Full);
        local hasAnalytics = Craftwright.Utils.Contains(linkedAccount.permissions, CraftwrightComm.Permissions.Analytics);

        local crafterList = {}
        for char, charConfig in pairs(Craftwright.DB.characters) do
            if charConfig.sourceID == linkedAccountID then
                table.insert(crafterList, Craftwright.NameAndRealmToName(char));
            end
        end


        do
            rootDescription:CreateTitle(linkedAccount.nickname);
            rootDescription:QueueDivider();

            if hasFull then
                rootDescription:QueueTitle(
                    L(CraftwrightComm.PermissionStrings[CraftwrightComm.Permissions.Full].name));
            else
                for _, perm in ipairs(linkedAccount.permissions) do
                    rootDescription:QueueTitle(L(CraftwrightComm.PermissionStrings[perm].name));
                end
            end
        end
        do
            rootDescription:QueueDivider();
            rootDescription:QueueTitle(L("Backup characters"));
            local OnClick = function(char)
                for i, backup_char in ipairs(linkedAccount.backup_chars) do
                    if char == backup_char then
                        table.remove(linkedAccount.backup_chars, i)
                        break;
                    end
                end
            end

            for _, char in ipairs(linkedAccount.backup_chars) do
                local popoutButton = rootDescription:CreateButton(char);
                popoutButton:CreateButton(L("Remove"), OnClick, char);
            end

            do
                local OnClick = function()
                    local function AddChar(char)
                        if not Craftwright.State.realmID and string.find(char, "-") == nil then
                            -- Normalize adding the current realm onto
                            -- non-connected realms that don't provide it.
                            char = Craftwright.GetUnitName(char, true);
                        end

                        table.insert(Craftwright.DB.realm.linked_accounts[linkedAccountID].backup_chars, char);
                    end
                    Craftwright.Dialog.Show({
                        key = "add_backup_char",
                        title = L("Add character"),
                        submit = L("Add character"),
                        OnAccept = AddChar,
                        elements = {
                            {
                                type = Craftwright.Dialog.Element.Text,
                                text = string.format(L(LID.ACCOUNT_LINK_ADD_CHAR)),
                            },
                            {
                                type = Craftwright.Dialog.Element.EditBox,
                            },
                        },
                    });
                end

                local button = rootDescription:CreateButton(L("Add"), OnClick, nil)
            end
        end
        if hasFull or hasAnalytics then
            rootDescription:QueueDivider();
            do
                local function OnClick()
                    CraftwrightComm:ShareAnalytics(linkedAccountID);
                end

                rootDescription:CreateButton(L("Sync Analytics"), OnClick, nil)
            end
            do
                local function OnClick()
                    CraftwrightComm:ShareAnalytics(linkedAccountID, true);
                end

                rootDescription:CreateButton(L("Sync Recent Analytics"), OnClick, nil)
            end
        end
        rootDescription:QueueDivider();
        do
            local function DoRename(nickname)
                linkedAccount.nickname = nickname;
                CraftwrightCraftingOrderPage.BrowseFrame.CraftersPage.LinkedAccountList:Init();
            end

            local OnClick = function()
                Craftwright.Dialog.Show({
                    key = "rename_linked_account",
                    title = L("Rename account"),
                    submit = L("Rename account"),
                    OnAccept = DoRename,
                    elements = {
                        {
                            type = Craftwright.Dialog.Element.Text,
                            text = L("New name"),
                        },
                        {
                            type = Craftwright.Dialog.Element.EditBox,
                        },
                    },
                });
            end

            rootDescription:CreateButton(L("Rename account"), OnClick, nil)
        end

        do
            local function DoDelete()
                for char, charConfig in pairs(Craftwright.DB.characters) do
                    if charConfig.sourceID == linkedAccountID then
                        Craftwright.DB.characters[char] = nil;
                    end
                end
                Craftwright.DB.realm.linked_accounts[linkedAccountID] = nil;

                CraftwrightCraftingOrderPage.BrowseFrame.CraftersPage.LinkedAccountList:Init();
                Craftwright.OnCrafterListModified();
            end

            local OnClick = function()
                Craftwright.Dialog.Show({
                    key = "delete_linked_account",
                    title = L("Delete Linked Account"),
                    submit = L("Delete Linked Account"),
                    OnAccept = DoDelete,
                    elements = {
                        {
                            type = Craftwright.Dialog.Element.Text,
                            text = string.format(L(LID.ACCOUNT_LINK_DELETE_INFO), linkedAccount.nickname,
                                table.concat(crafterList, "\n")),
                        },
                    },
                });
            end

            rootDescription:CreateButton(L("Unlink account"), OnClick, nil)
        end
    end);
end

function Craftwright_LinkedAccountListElementMixin:OnEnter()
    self.HoverBackground:Show();
end

function Craftwright_LinkedAccountListElementMixin:OnLeave()
    self.HoverBackground:Hide();
end

function Craftwright.OnLinkedAccountStateChange()
    if CraftwrightCraftingOrderPage.BrowseFrame.CraftersPage.LinkedAccountList:IsVisible() then
        CraftwrightCraftingOrderPage.BrowseFrame.CraftersPage.LinkedAccountList:Init();
    end
end

local function ProcessPrimaryCrafterUpdate(crafterInfo, ppConfig)
    -- We can only have one primary crafter for a given profession, so walk the
    -- list and turn off the others.
    if not ppConfig.primary_crafter then
        return
    end

    for char, charConfig in pairs(Craftwright.DB.characters) do
        if char ~= crafterInfo.name then
            for parentProfID, parentProfConfig in pairs(charConfig.parent_professions) do
                if parentProfID == crafterInfo.parentProfessionID and parentProfConfig.primary_crafter then
                    parentProfConfig.primary_crafter = false;

                    local ppChangeOnly = true;
                    CraftwrightComm:ShareCharacterModification(char, parentProfID, ppChangeOnly);

                    return; -- There can only be one.
                end
            end
        end
    end
end

local function SetTooltipWithTitleFromData(tooltip, elementDescription)
    local data = elementDescription:GetData();
    SetTooltipWithTitle(tooltip, data.tooltipTitle or MenuUtil.GetElementText(elementDescription), data.tooltipText);
end;

-- We only register for RightButton on the individual character rows, not the
-- 'All Crafters' row, so we don't need to filter it out.
function CraftwrightCrafterListElementMixin:OnClick(button)
    if button == 'LeftButton' then
        self.EnabledCheckBox:SetChecked(not self.EnabledCheckBox:GetChecked())
        self.EnabledCheckBox:OnClick()
        return
    end

    -- Create a context menu to operate on the character's saved
    -- configuration. This allows easily cleanup of an alt army. Any
    -- destructive operations have confirmations since it is easy to
    -- accidentally click something in a context menu.
    local profInfo = C_TradeSkillUI.GetProfessionInfoBySkillLineID(self.crafterInfo.parentProfessionID);
    local profName = Craftwright.Utils.ColorizeProfessionName(profInfo.professionID,
        profInfo.professionName);
    local crafter = Craftwright.NameAndRealmToName(self.crafterInfo.name);

    local charConfig = Craftwright.DB.characters[self.crafterInfo.name];
    local ppConfig = charConfig.parent_professions[self.crafterInfo.parentProfessionID];

    MenuUtil.CreateContextMenu(owner, function(owner, rootDescription)
        local isRemoteCrafter = charConfig.sourceID and charConfig.sourceID ~= Craftwright.DB.settings.my_uuid;
        do
            local title = rootDescription:CreateTitle(Craftwright.NameAndRealmToName(self.crafterInfo.name));
            if isRemoteCrafter then
                title:SetTooltip(function(tooltip)
                    --GameTooltip_SetTitle(tooltip, data.tooltipTitle or MenuUtil.GetElementText(elementDescription));
                    GameTooltip_AddNormalLine(tooltip, L(LID.REMOTE_CRAFTER_TOOLTIP));
                end);
            end
        end
        do
            local onClick = function()
                StaticPopup_Show("CRAFTWRIGHT_CONFIRM_CONFIG_DELETE", profName, crafter, self.crafterInfo)
            end
            local data = {
                tooltipText = string.format(L(LID.DELETE_CONFIG_TOOLTIP_TEXT), profName, crafter)
            };
            local button = rootDescription:CreateButton(L("Disable"), onClick, data)

            if isRemoteCrafter then
                button:SetEnabled(false);
            else
                button:SetTooltip(SetTooltipWithTitleFromData);
            end
        end
        do
            local onClick = function()
                StaticPopup_Show("CRAFTWRIGHT_CONFIRM_CONFIG_CLEANUP", profName, crafter, self.crafterInfo)
            end
            local data = {
                tooltipText = string.format(L(LID.CLEANUP_CONFIG_TOOLTIP_TEXT), profName, crafter),
            };
            local button = rootDescription:CreateButton(L("Cleanup"), onClick, data)
            button:SetTooltip(SetTooltipWithTitleFromData);
        end
        do
            local IsSelected = function()
                return ppConfig.primary_crafter;
            end
            local SetSelected = function()
                ppConfig.primary_crafter = not ppConfig.primary_crafter;
                ProcessPrimaryCrafterUpdate(self.crafterInfo, ppConfig)
                Craftwright.OnCrafterListModified();

                local ppChangeOnly = true;
                CraftwrightComm:ShareCharacterModification(self.crafterInfo.name, self.crafterInfo.parentProfessionID,
                    ppChangeOnly);
            end
            local data = {
                tooltipText = string.format(L(LID.PRIMARY_CRAFTER_TOOLTIP), crafter, profName),
            };
            local button = rootDescription:CreateCheckbox(L("Primary Crafter"), IsSelected, SetSelected, data)
            button:SetTooltip(SetTooltipWithTitleFromData);
        end
    end);
end

Craftwright_CrafterListAllButtonMixin = { isAll = true }

function Craftwright_CrafterListAllButtonMixin:Setup()
    for _, key in pairs(CHECKBOX_OF) do
        InitAllCheckBox(self[key])
    end
    self.CrafterName:SetText(L("All crafters"))
end

function Craftwright_CrafterListAllButtonMixin:OnEnter()
    self.HoverBackground:Show();
end

function Craftwright_CrafterListAllButtonMixin:OnLeave()
    self.HoverBackground:Hide();
end

function Craftwright_CrafterListAllButtonMixin:OnClick()
    self.EnabledCheckBox:SetChecked(not self.EnabledCheckBox:GetChecked())
    self.EnabledCheckBox:OnClick()
end

-- The row 'All crafters' as a small bar above the orders
Craftwright_AllCraftersBarMixin = {}

function Craftwright_AllCraftersBarMixin:OnShow()
    self:Setup()

    local x = 6
    local function Place(region, gap)
        region:ClearAllPoints()
        region:SetPoint('LEFT', x, 0)
        x = x + region:GetWidth() + gap
    end
    Place(self.EnabledCheckBox, 2)
    self.CrafterName:SetWidth(self.CrafterName:GetUnboundedStringWidth() + 1)
    Place(self.CrafterName, 14)
    Place(self.VisualAlertCheckBox, 2)
    Place(self.SoundAlertCheckBox, 2)
    Place(self.LocalAlertCheckBox, 6)
    self:SetWidth(x)

    self.HoverBackground:ClearAllPoints()
    self.HoverBackground:SetAllPoints()
end

Craftwright.Views:Add(Craftwright.Views.CRAFTERS, L('Crafters'), function()
    return CraftwrightCraftingOrderPage.BrowseFrame.CraftersPage
end)

Craftwright_AddonToggleButtonMixin = {}

function Craftwright_AddonToggleButtonMixin:OnClick(button)
    Craftwright.Utils.ToggleSavedAddons()
    self:SetButtonText()
end

function Craftwright_AddonToggleButtonMixin:SetButtonText()
    self:SetText(Craftwright.Utils.AddonsAreSaved() and L(LID.RENABLE_ADDONS) or L(LID.DISABLE_ADDONS))
end

function Craftwright_AddonToggleButtonMixin:OnEnter()
    if not Craftwright.Utils.AddonsAreSaved() then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
        GameTooltip:SetText(L(LID.DISABLE_ADDONS_TOOLTIP), 1, 1, 1, 1, true)
        GameTooltip:Show()
    end
end

function Craftwright_AddonToggleButtonMixin:OnLeave()
    GameTooltip:Hide()
end

function Craftwright.UpdateAddonToggleButton()
    local page = Craftwright.Frames.OrdersPage
    if page then
        page.BrowseFrame.AddonToggleButton:SetShown(not Craftwright.DB.settings.hide_addon_toggle_button)
    end
end

Craftwright_TabButtonMixin = {}

function Craftwright_TabButtonMixin:UpdateTabWidth()
    self:SetWidth(self.Text:GetStringWidth() + 25);
end

function Craftwright_TabButtonMixin:OnShow()
    self:SetTabSelected(false);
    self.Text:SetPoint("CENTER", self, "CENTER", 0, -3);
end

function Craftwright_TabButtonMixin:Init()
    self:HandleRotation();
    self:SetButtonText();
    self:UpdateTabWidth();
end

-- Our page takes the place of the profession window. That one stays open, out of
-- sight, so it comes back as it was: addons can't always open it again.
local AWAY = -20000; -- EllesmereUI leaves windows alone that are this far off the screen.
local parked = nil; -- Where the profession window belongs while it is out of sight

local function ParkProfessionWindow()
    if parked or (InCombatLockdown() and ProfessionsFrame:IsProtected()) then
        return
    end
    if CraftwrightConfigPage.tethered then
        CraftwrightConfigPage:Hide();
    end

    local points = {};
    for i = 1, ProfessionsFrame:GetNumPoints() do
        points[i] = { ProfessionsFrame:GetPoint(i) };
    end
    local clamped = ProfessionsFrame:IsClampedToScreen();
    ProfessionsFrame:SetClampedToScreen(false);
    ProfessionsFrame:ClearAllPoints();
    ProfessionsFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", AWAY, 0);
    parked = { points = points, clamped = clamped };
end

local function UnparkProfessionWindow()
    if not parked then
        return
    end
    local old = parked;
    parked = nil;
    ProfessionsFrame:ClearAllPoints();
    for _, point in ipairs(old.points) do
        ProfessionsFrame:SetPoint(unpack(point));
    end
    ProfessionsFrame:SetClampedToScreen(old.clamped);
end

function Craftwright.ShowOrdersPage()
    local page = Craftwright.Frames.OrdersPage;
    if page:IsShown() then
        return
    end
    local left, top = ProfessionsFrame:GetLeft(), ProfessionsFrame:GetTop();
    if not ProfessionsFrame:IsShown() or not left or not top then
        ShowUIPanel(page);
        return
    end

    -- Not with ShowUIPanel, which would rearrange both windows.
    local scale = ProfessionsFrame:GetEffectiveScale() / page:GetEffectiveScale();
    ParkProfessionWindow();
    page:SetClampedToScreen(true);
    page:ClearAllPoints();
    page:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * scale, top * scale);
    page:Show();
    page:Raise();
end

function Craftwright.HideOrdersPage()
    local page = Craftwright.Frames.OrdersPage;
    HideUIPanel(page);
    page:Hide();
end

function Craftwright.ToggleOrdersPage()
    if Craftwright.Frames.OrdersPage:IsShown() then
        Craftwright.HideOrdersPage();
    else
        Craftwright.ShowOrdersPage();
    end
end

-- One of the other tabs of the same page, such as 'professions'
function Craftwright.ToggleView(key)
    local page = Craftwright.Frames.OrdersPage;
    if page:IsShown() and Craftwright.Views:IsOpen(key) then
        Craftwright.HideOrdersPage();
        return
    end
    Craftwright.ShowOrdersPage();
    if page:IsShown() then
        Craftwright.Views:Open(key);
    end
end

local openingProfession = false; -- Close our page once the profession window is there.

Craftwright.Utils.onLoad(function()
    CraftwrightCraftingOrderPage:HookScript("OnHide", function()
        openingProfession = false;
        UnparkProfessionWindow();
    end);
    ProfessionsFrame:HookScript("OnHide", UnparkProfessionWindow);
    ProfessionsFrame:HookScript("OnShow", function()
        if openingProfession then
            Craftwright.HideOrdersPage();
        end
    end);

    -- In combat we may not be allowed to move it back, so do it right before.
    CraftwrightScannerMenu:RegisterEventCallback("PLAYER_REGEN_DISABLED", function()
        if parked then
            UnparkProfessionWindow();
            CraftwrightCraftingOrderPage:Raise();
        end
    end);
end);

-- Closes our page and opens a profession of the current character in its place. The
-- game only allows it from a click.
function Craftwright.OpenProfession(professionID)
    local isOpen = ProfessionsFrame:IsShown();
    local current = isOpen and C_TradeSkillUI.GetBaseProfessionInfo();
    if current and current.professionID == professionID then
        Craftwright.HideOrdersPage(); -- It is right behind us.
    elseif InCombatLockdown() then
        UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1, 0.1, 0.1);
    else
        openingProfession = not isOpen;
        C_TradeSkillUI.OpenTradeSkill(professionID);
        if isOpen then
            Craftwright.HideOrdersPage();
        end
    end
end

Craftwright_OpenProfessionButtonMixin = {}

function Craftwright_OpenProfessionButtonMixin:OnClick(button)
    self:SetTabSelected(false);
    self.Text:SetPoint("CENTER", self, "CENTER", 0, 0);
    Craftwright.OpenProfession(self.profession.professionID);
end

function Craftwright_OpenProfessionButtonMixin:SetButtonText()
    local professionInfo = C_TradeSkillUI.GetProfessionInfoBySkillLineID(self.profession.professionID);
    self:SetText(professionInfo.professionName);
    self:UpdateTabWidth();
end

Craftwright_OpenChatOrdersButtonMixin = {}

function Craftwright_OpenChatOrdersButtonMixin:OnClick(button)
    Craftwright.ShowOrdersPage();
end

function Craftwright_OpenChatOrdersButtonMixin:SetButtonText()
    self.Text:SetText(L(LID.CHAT_ORDERS));
end

Craftwright_OpenSettingsButtonMixin = {}

function Craftwright_OpenSettingsButtonMixin:OnLoad()
    self:SetText(L("Open Settings"))
    self:FitToText();
end

function Craftwright_OpenSettingsButtonMixin:OnClick(button)
    if button == "LeftButton" then
        Craftwright.Settings:Toggle();
    else
        MenuUtil.CreateContextMenu(self, function(owner, rootDescription)
            rootDescription:CreateButton(L("Reset Alert Icon"), function()
                CraftwrightScannerMenu.PageButton:ClearAllPoints();
                CraftwrightScannerMenu.PageButton:SetPoint("CENTER", UIParent, "CENTER", 0, 0);

                CraftwrightScannerMenu:ClearAllPoints();
                CraftwrightScannerMenu:SetPoint("CENTER", UIParent, "CENTER", 0, 0);

                Craftwright.DB.settings.alert_icon_scale = Craftwright.CONST.DEFAULT_SETTINGS.alert_icon_scale;
                Craftwright.UpdateAlertIconScale();
                CraftwrightScannerMenu:Preview();
                Craftwright.Settings:Refresh();
            end)
        end);
    end
end

Craftwright_OpenConfigButtonMixin = {}

function Craftwright_OpenConfigButtonMixin:OnLoad()
    self:SetText(L("Config"))
    self:FitToText();
end

function Craftwright_OpenConfigButtonMixin:OnClick(button)
    Craftwright.Frames.ConfigPage:ToggleVisibility()
end

Craftwright_BusyCheckButtonMixin = {}

function Craftwright_BusyCheckButtonMixin:OnLoad()
    self.Text:SetText(L(LID.BUSY_RIGHT_NOW));
end

function Craftwright_BusyCheckButtonMixin:OnClick()
    Craftwright.State.isBusy = self:GetChecked();
end

function Craftwright_BusyCheckButtonMixin:OnEnter()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
    GameTooltip:AddLine(string.format(L(LID.BUSY_HELP), Craftwright.Utils.GetGreeting("GREETING_BUSY")), 1, 1, 1, true);
    GameTooltip:SetMinimumWidth(350);
    GameTooltip:Show();
end

function Craftwright_BusyCheckButtonMixin:OnLeave()
    GameTooltip:Hide();
end

local openChatOrdersFrame = nil
function Craftwright.UpdateShowChatOrdersTab()
    if openChatOrdersFrame then
        if Craftwright.DB.settings.show_chat_orders_tab == false then
            openChatOrdersFrame:Hide()
        else
            openChatOrdersFrame:Show()
        end
    end
end

Craftwright.Utils.onLoad(function()
    local frame = CraftwrightCraftingOrderPage
    frame:EnableMouse(true);

    Craftwright.Frames.OrdersPage = frame
    table.insert(UISpecialFrames, "CraftwrightCraftingOrderPage"); -- Make 'esc' close the frame
    UIPanelWindows["CraftwrightCraftingOrderPage"] = { area = "doublewide", pushable = 1, whileDead = 1 }

    Craftwright.UpdateAddonToggleButton()
    frame.BrowseFrame.AddonToggleButton:SetButtonText();
    frame.BrowseFrame.CustomExplanationsButton:Init();

    frame.BrowseFrame.CraftersPage.LinkedAccountList:Init();

    local lastButton = nil;
    for i, profession in ipairs(Craftwright.CONST.PROFESSIONS) do
        local profButton = CreateFrame("Button", "CraftwrightOpenChatOrdersButton" .. i, frame,
            "Craftwright_OpenProfessionButtonTemplate");
        profButton.profession = profession;
        if lastButton then
            profButton:SetPoint("TOPLEFT", lastButton, "TOPRIGHT", 2, 0);
        else
            profButton:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 2, 2);
        end
        profButton:Init();
        lastButton = profButton;
    end

    PurgeOldOrders()

    local initialized = false;
    ProfessionsFrame:HookScript("OnShow", function()
        if not initialized then
            openChatOrdersFrame = CreateFrame("Button", "CraftwrightOpenChatOrdersButton", ProfessionsFrame,
                "Craftwright_OpenChatOrdersButtonTemplate");
            openChatOrdersFrame:Init();
            Craftwright.Events:Emit("SKIN_FRAME", "Tab", openChatOrdersFrame);

            Craftwright.UpdateShowChatOrdersTab()

            initialized = true;
        end

        -- CraftScan puts its own tab in the same place. It is loaded before us, so it is there by now.
        local other = _G["OpenChatOrdersButton"];
        local isTaken = other and other:IsShown() and other:GetParent() == ProfessionsFrame;
        openChatOrdersFrame:ClearAllPoints();
        openChatOrdersFrame:SetPoint("TOPLEFT", isTaken and other or ProfessionsFrame.TabSystem, "TOPRIGHT", 2, 0);

        -- As tall as Blizzard's tabs next to it
        for _, tab in ipairs({ ProfessionsFrame.TabSystem:GetChildren() }) do
            if tab:IsShown() and tab:IsObjectType("Button") then
                openChatOrdersFrame:SetHeight(tab:GetHeight());
                break
            end
        end
    end)
end)
