local Craftwright = select(2, ...)

local LID = Craftwright.CONST.TEXT;
local function L(id)
    return Craftwright.LOCAL:GetText(id);
end

Craftwright.ChatOrderSortOrder = EnumUtil.MakeEnum("CustomerName", "CrafterName", "ProfessionName", "ItemName", "Time"); -- , "Sent");

CraftwrightTableConstants = {};
CraftwrightTableConstants.StandardPadding = 10;
CraftwrightTableConstants.NoPadding = 0;
-- Shared by the orders and analytics tables. Grows with the page width in OrderPage.xml.
CraftwrightTableConstants.TableWidth = 1351;
-- What both tables give up at the right while the graph is open, see SetGraphShown.
CraftwrightTableConstants.GraphWidth = 404;
CraftwrightTableConstants.Name = {
    Width = 100,
    Padding = CraftwrightTableConstants.NoPadding,
    FillCoefficient = 1.0,
    LeftCellPadding = CraftwrightTableConstants.StandardPadding,
    RightCellPadding = CraftwrightTableConstants.NoPadding
};
CraftwrightTableConstants.ItemName = {
    Width = 330,
    Padding = CraftwrightTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightTableConstants.NoPadding,
    RightCellPadding = CraftwrightTableConstants.NoPadding
};
CraftwrightTableConstants.CustomerName = {
    Width = 300,
    NarrowWidth = 190,
    Padding = CraftwrightTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightTableConstants.NoPadding,
    RightCellPadding = CraftwrightTableConstants.NoPadding
};
CraftwrightTableConstants.CrafterName = {
    Width = 200,
    NarrowWidth = 150,
    Padding = CraftwrightTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightTableConstants.NoPadding,
    RightCellPadding = CraftwrightTableConstants.NoPadding
};
CraftwrightTableConstants.ProfessionName = {
    Width = 170,
    NarrowWidth = 1, -- Hidden, to make room for the names. The item and the crafter tell it too.
    Padding = CraftwrightTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightTableConstants.NoPadding,
    RightCellPadding = CraftwrightTableConstants.NoPadding
};
CraftwrightTableConstants.Concentration = {
    Width = 160,
    NarrowWidth = 135,
    Padding = CraftwrightTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightTableConstants.NoPadding,
    RightCellPadding = CraftwrightTableConstants.NoPadding
};
CraftwrightTableConstants.Interaction = {
    Width = 80,
    NarrowWidth = 70,
    Padding = CraftwrightTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightTableConstants.NoPadding,
    RightCellPadding = CraftwrightTableConstants.NoPadding
};
CraftwrightTableConstants.Time = {
    Width = 60,
    NarrowWidth = 50,
    Padding = CraftwrightTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightTableConstants.NoPadding,
    RightCellPadding = CraftwrightTableConstants.NoPadding
};

CraftwrightCrafterListTableConstants = {};
CraftwrightCrafterListTableConstants.StandardPadding = 10;
CraftwrightCrafterListTableConstants.NoPadding = 0;
CraftwrightCrafterListTableConstants.CrafterName = {
    Width = 120,
    Padding = CraftwrightCrafterListTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightCrafterListTableConstants.NoPadding,
    RightCellPadding = CraftwrightCrafterListTableConstants.NoPadding
}

CraftwrightCrafterTableHeaderStringMixin = CreateFromMixins(TableBuilderElementMixin);

function CraftwrightCrafterTableHeaderStringMixin:OnClick()
    if not self.sortOrder then
        return;
    end

    self.owner:SetSortOrder(self.sortOrder);
    self:UpdateArrow();
end

function CraftwrightCrafterTableHeaderStringMixin:Init(owner, headerText, sortOrder, leftCellPadding)
    self:SetText(headerText);

    -- Only the text: the header is in the same box as the rows.
    for _, key in ipairs({ "Left", "Middle", "Right" }) do
        if self[key] then
            self[key]:SetAlpha(0);
        end
    end
    local highlight = self:GetHighlightTexture();
    if highlight then
        highlight:SetAlpha(0);
    end

    -- The rows start 5 further right than the headers.
    self.Text:ClearAllPoints();
    self.Text:SetPoint("LEFT", 5 + (leftCellPadding or 0), 0);

    self.owner = owner;
    self.sortOrder = sortOrder;
    self:UpdateArrow();
end

function CraftwrightCrafterTableHeaderStringMixin:UpdateArrow()
    local sortOrder, ascending = self.owner:GetSortOrder();
    if sortOrder == self.sortOrder then
        self.Arrow:Show();
        if ascending then
            self.Arrow:SetTexCoord(0, 1, 0, 1);
        else
            self.Arrow:SetTexCoord(0, 1, 1, 0);
        end
    else
        self.Arrow:Hide();
    end
end

CraftwrightTableBuilderMixin = {};

function CraftwrightTableBuilderMixin:AddColumnInternal(owner, sortOrder, leftCellPadding, cellTemplate, ...)
    local column = self:AddColumn();

    if sortOrder then
        local headerName = self:GetHeaderNameFromSortOrder(sortOrder);
        column:ConstructHeader("BUTTON", self.header_template or "CraftwrightCrafterTableHeaderStringTemplate", owner, headerName,
            sortOrder, leftCellPadding);
    end

    column:ConstructCells("FRAME", cellTemplate, owner, ...);

    return column;
end

function CraftwrightTableBuilderMixin:AddUnsortableColumnInternal(owner, headerText, leftCellPadding, cellTemplate, ...)
    local column = self:AddColumn();
    local sortOrder = nil;
    column:ConstructHeader("BUTTON", self.header_template or "CraftwrightCrafterTableHeaderStringTemplate", owner, headerText, sortOrder,
        leftCellPadding);
    column:ConstructCells("FRAME", cellTemplate, owner, ...);
    return column;
end

function CraftwrightTableBuilderMixin:AddFixedWidthColumn(owner, padding, width, leftCellPadding, rightCellPadding,
                                                        sortOrder, cellTemplate, ...)
    local column = self:AddColumnInternal(owner, sortOrder, leftCellPadding, cellTemplate, ...);
    column:SetFixedConstraints(width, padding);
    column:SetCellPadding(leftCellPadding, rightCellPadding);
    return column;
end

function CraftwrightTableBuilderMixin:AddFillColumn(owner, padding, fillCoefficient, leftCellPadding,
                                                  rightCellPadding, sortOrder, cellTemplate, ...)
    local column = self:AddColumnInternal(owner, sortOrder, leftCellPadding, cellTemplate, ...);
    column:SetFillConstraints(fillCoefficient, padding);
    column:SetCellPadding(leftCellPadding, rightCellPadding);
    return column;
end

function CraftwrightTableBuilderMixin:AddUnsortableFixedWidthColumn(owner, padding, width, leftCellPadding,
                                                                  rightCellPadding, headerText, cellTemplate, ...)
    local column = self:AddUnsortableColumnInternal(owner, headerText, leftCellPadding, cellTemplate, ...);
    column:SetFixedConstraints(width, padding);
    column:SetCellPadding(leftCellPadding, rightCellPadding);
    return column;
end

function CraftwrightTableBuilderMixin:AddUnsortableFillColumn(owner, padding, fillCoefficient, leftCellPadding,
                                                            rightCellPadding, headerText, cellTemplate, ...)
    local column = self:AddUnsortableColumnInternal(owner, headerText, leftCellPadding, cellTemplate, ...);
    column:SetFillConstraints(fillCoefficient, padding);
    column:SetCellPadding(leftCellPadding, rightCellPadding);
    return column;
end

CraftwrightOrderTableBuilderMixin = CreateFromMixins(CraftwrightTableBuilderMixin);

function CraftwrightOrderTableBuilderMixin:GetHeaderNameFromSortOrder(sortOrder)
    if sortOrder == Craftwright.ChatOrderSortOrder.ItemName then
        return PROFESSIONS_COLUMN_HEADER_ITEM;
    elseif sortOrder == Craftwright.ChatOrderSortOrder.CrafterName then
        return L("Crafter Name");
    elseif sortOrder == Craftwright.ChatOrderSortOrder.ProfessionName then
        return L("Profession");
        -- elseif sortOrder == CraftwrightSortOrder.Time then
        -- return CreateAtlasMarkup("auctionhouse-icon-clock", 16, 16, 2, -2);
        -- elseif sortOrder == CraftwrightSortOrder.ItemName then
        -- return AUCTION_HOUSE_BROWSE_HEADER_NAME;
    elseif sortOrder == Craftwright.ChatOrderSortOrder.CustomerName then
        return L("Customer Name");
    elseif sortOrder == Craftwright.ChatOrderSortOrder.Time then
        return CreateAtlasMarkup("auctionhouse-icon-clock", 16, 16, 2, -2);
    end
end

CraftwrightTableCellTextMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightTableCellTextMixin:SetText(text)
    self.Text:SetText(text);
end

CraftwrightCrafterTableCellNameMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightCrafterTableCellNameMixin:Populate(rowData, dataIndex)
    local order = rowData;
    local text = order:GetName();
    CraftwrightTableCellTextMixin.SetText(self, text);
end

CraftwrightCrafterTableCellItemNameMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightCrafterTableCellItemNameMixin:Populate(rowData, dataIndex)
    local response = Craftwright.OrderToResponse(rowData.order);

    if not response.itemID then
        self.Icon:SetTexture(C_TradeSkillUI.GetTradeSkillTexture(response.professionID))
        self.Text:SetText(Craftwright.Utils.ColorizeProfessionName(response.parentProfID, response.professionName))
        return
    end

    local item = Item:CreateFromItemID(response.itemID);
    item:ContinueOnItemLoad(function()
        if item:GetItemID() ~= response.itemID then
            -- Callback from a previous async request
            return;
        end
        local icon = item:GetItemIcon();
        self.Icon:SetTexture(icon);

        local qualityColor = item:GetItemQualityColor().color;
        local itemName = qualityColor:WrapTextInColorCode(item:GetItemName());
        local count = response.quantity and response.quantity .. "x " or "";
        self.Text:SetText(count .. Craftwright.AddSparkMark(response.recipeID, itemName));
    end);
end

CraftwrightCrafterTableCellTimeMixin = CreateFromMixins(TableBuilderCellMixin);

local function UpdateAge(self, response)
    local age = math.floor(time() - response.time)
    local text;
    if (age < 60) then
        text = string.format("%us", math.floor(age / 5) * 5)
    elseif (age < 3600) then
        text = string.format("%um", math.floor(age / 60))
    else
        text = string.format("%uh", math.floor(age / 3600))
    end

    CraftwrightTableCellTextMixin.SetText(self, text);
end

function CraftwrightCrafterTableCellTimeMixin:Populate(rowData, dataIndex)
    local order = rowData.order;
    local response = Craftwright.OrderToResponse(order);
    local liveResponse = Craftwright.OrderToLiveResponse(order, true)
    liveResponse.updateAge = function()
        UpdateAge(self, response)
    end
    UpdateAge(self, response)
end

CraftwrightCrafterTableCellCustomerNameMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightCrafterTableCellCustomerNameMixin:Populate(rowData, dataIndex)
    local order = rowData.order
    local customerInfo = Craftwright.OrderToCustomerInfo(order)
    CraftwrightTableCellTextMixin.SetText(self, Craftwright.ColorizePlayerName(order.customerName, customerInfo.guid))
end

CraftwrightCrafterTableCellCrafterNameMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightCrafterTableCellCrafterNameMixin:Populate(rowData, dataIndex)
    local response = Craftwright.OrderToResponse(rowData.order);
    CraftwrightTableCellTextMixin.SetText(self,
        Craftwright.ColorizeCrafterName(response.crafterName));
end

CraftwrightCrafterTableCellProfessionNameMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightCrafterTableCellProfessionNameMixin:Populate(rowData, dataIndex)
    local response = Craftwright.OrderToResponse(rowData.order);
    CraftwrightTableCellTextMixin.SetText(self, CraftwrightCraftingOrderPage.graphShown and "" or
        Craftwright.Utils.ColorizeProfessionName(response.parentProfID, response.professionName))

    -- We can dig into the crafting order APIs, but they require you to be
    -- standing next to the table 'IsNearProfessionSpellFocus' to work.
    -- We can also only request orders for the current player. Given that you
    -- have to be standing where the menu is available on the character where it
    -- is available, this doesn't seem worth the effort, but leaving this stub
    -- here for now.

    -- The best we could do is put a button on our page to move you over to the
    -- the crafting page so you can hit the craft button.

    -- Going to follow the route of my weakaura, and simply scan chat for
    -- 'Personal order placed', and send a ping for it.

    --if profession and C_CraftingOrders.ShouldShowCraftingOrderTab() and C_TradeSkillUI.IsNearProfessionSpellFocus(profession) then
    local testCraftingOrderApis = false
    if testCraftingOrderApis and response.crafterName == Craftwright.GetPlayerName() then
        local function SendOrderRequest(request)
            -- Sort orders added to request in the send in case search orders changed from a cached request
            request.primarySort = {
                sortType = Enum.CraftingOrderSortType.ItemName,
                reversed = false,
            }
            ;
            request.secondarySort = {
                sortType = Enum.CraftingOrderSortType.TimeRemaining,
                reversed = false,
            };

            if self.requestCallback then
                self.requestCallback:Cancel();
            end
            self.requestCallback = C_FunctionContainers.CreateCallback(function(...)
                local craftingOrders = C_CraftingOrders.GetCrafterOrders()
                Craftwright.Utils.printTable("craftingOrders", craftingOrders)
            end);
            request.callback = self.requestCallback;
            C_CraftingOrders.RequestCrafterOrders(request);
        end


        local request =
        {
            orderType = Enum.CraftingOrderType.Personal,
            --selectedSkillLineAbility = response.professionID,
            searchFavorites = false,
            initialNonPublicSearch = false,
            offset = 0,
            forCrafter = true,
            profession = C_TradeSkillUI.GetProfessionInfoBySkillLineID(response.professionID).profession
        };
        SendOrderRequest(request);
    end
end

CraftwrightCrafterTableCellConcentrationMixin = CreateFromMixins(TableBuilderCellMixin);

local ENOUGH = CreateColor(0.25, 0.88, 0.38);
local NOT_ENOUGH = CreateColor(1, 0.76, 0.28);
local MUTED = CreateColor(0.6, 0.6, 0.6);

-- What the crafter has, and what the craft is expected to need: "655 / ~312"
function Craftwright.DescribeConcentration(response)
    local info = Craftwright.ConcentrationNeed.ForOrder(response);
    if not info then
        return "";
    end
    local amount = info.amount and tostring(info.amount) or "?";
    if not response.recipeID then
        return amount; -- They only asked for the profession.
    elseif not info.need then
        return amount .. MUTED:WrapTextInColorCode(" / ?");
    end

    if info.amount then
        local color = info.isTop and info.amount >= info.cost and ENOUGH or NOT_ENOUGH;
        amount = color:WrapTextInColorCode(amount);
    end
    local text = amount .. MUTED:WrapTextInColorCode(info.cost > 0 and " / ~" .. info.cost or " / 0");
    if not info.isTop then
        text = text .. " " .. NOT_ENOUGH:WrapTextInColorCode(string.format(L("concentration.quality_short"), info.quality))
            .. Craftwright.ConcentrationNeed.QualityIcon(response.recipeID, info.quality);
    end
    return text;
end

local concentrationCells = {}; -- [cell] = true

function CraftwrightCrafterTableCellConcentrationMixin:Populate(rowData, dataIndex)
    concentrationCells[self] = true;
    self.order = rowData.order;
    self:Update();
end

function CraftwrightCrafterTableCellConcentrationMixin:Update()
    local customerInfo = Craftwright.OrderToCustomerInfo(self.order);
    local response = customerInfo and customerInfo.responses[self.order.responseID];
    CraftwrightTableCellTextMixin.SetText(self, response and Craftwright.DescribeConcentration(response) or "");
end

-- It refills all the time, and goes down when you craft.
function Craftwright.UpdateConcentrationCells()
    for cell in pairs(concentrationCells) do
        if cell:IsVisible() then
            cell:Update();
        end
    end
end
Craftwright.Events:Register("WARBAND_UPDATED", Craftwright.UpdateConcentrationCells);
C_Timer.NewTicker(30, Craftwright.UpdateConcentrationCells);

CraftwrightCrafterTableCellInteractionMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightCrafterTableCellInteractionMixin:Populate(rowData, dataIndex)
    self.order = rowData.order;
    local response = Craftwright.OrderToResponse(rowData.order);
    if response.greeting_sent then
        self.PlayerIcon:SetAtlas("common-icon-checkmark")
    else
        self.PlayerIcon:SetAtlas("common-icon-redx")
    end

    if response.customer_answered then
        self.CustomerIcon:SetAtlas("common-icon-checkmark")
    else
        self.CustomerIcon:SetAtlas("common-icon-redx")
    end

    -- Link ourselves to the response. This allows all chat bubble icons with a
    -- single customer to act in unison.
    Craftwright.OrderToLiveResponse(self.order, true).interactionFrame = self
end

CraftwrightChatPopOutButtonMixin = {}

local function PopulateChatHistory(order, chatFrame)
    local customerInfo = Craftwright.OrderToCustomerInfo(order)

    local accessID = ChatHistory_GetAccessID("WHISPER", order.customerName);
    for _, item in ipairs(customerInfo.chat_history) do
        -- With Prat, this leads to a double timestamp because they hook
        -- AddMessage to add the timestamp, and our message already includes a
        -- timestamp. Tried what they do by calling historyBuffer:PushBack, but
        -- that leads to scrollframe getting upset. I'm fine with the double
        -- timestamp for now.
        if item.args then
            chatFrame:AddMessage(item.message, unpack(item.args))
        else
            chatFrame:AddMessage(item.message)
        end
    end
    chatFrame:ResetAllFadeTimes()
end

function CraftwrightChatPopOutButtonMixin:OnClick(button)
    local order = self:GetParent().order;

    local liveCustomerInfo = Craftwright.OrderToLiveCustomerInfo(order, true)
    local liveResponses = Craftwright.OrderToLiveResponses(order, true)

    if button == "RightButton" or liveCustomerInfo.chatFrame then
        -- Right click only closes. Left click toggles
        if liveCustomerInfo and liveCustomerInfo.chatFrame then
            FCF_Close(liveCustomerInfo.chatFrame)
        end
    else
        if liveCustomerInfo and liveCustomerInfo.chatFrame then
            liveCustomerInfo.chatFrame:Clear();
            PopulateChatHistory(order, liveCustomerInfo.chatFrame)
            FCF_SelectDockFrame(liveCustomerInfo.chatFrame)
            return
        end

        local chatFrame = FCF_OpenTemporaryWindow("WHISPER", order.customerName, nil, true)
        PopulateChatHistory(order, chatFrame)
        liveCustomerInfo.chatFrame = chatFrame
        for _, response in pairs(liveResponses) do
            response.interactionFrame.Chat.SelectedHighlight:Show()
        end

        -- Handle close events triggered outside our control as well.
        hooksecurefunc("FCF_Close", function(frame)
            if frame == liveCustomerInfo.chatFrame then
                liveCustomerInfo.chatFrame = nil
                for _, response in pairs(liveResponses) do
                    response.interactionFrame.Chat.SelectedHighlight:Hide()
                end
            end
        end)
    end
end
