-- Remembers the Patron orders of your characters, for the Professions tab.
--
-- The game only lists them at a crafting table, and only for the character that is
-- logged in. So we keep what we saw last, until the orders run out.
local Craftwright = select(2, ...)
local Warband = Craftwright.Warband

Craftwright.PatronOrders = {}
local PatronOrders = Craftwright.PatronOrders

local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

-- ExpansionUpdateTag
-- Rewards that give knowledge.
local KNOWLEDGE = {
    [246320] = 'flicker', [246321] = 'glimmer', -- Alchemy
    [246322] = 'flicker', [246323] = 'glimmer', -- Blacksmithing
    [246324] = 'flicker', [246325] = 'glimmer', -- Enchanting
    [246326] = 'flicker', [246327] = 'glimmer', -- Engineering
    [246328] = 'flicker', [246329] = 'glimmer', -- Inscription
    [246330] = 'flicker', [246331] = 'glimmer', -- Jewelcrafting
    [246332] = 'flicker', [246333] = 'glimmer', -- Leatherworking
    [246334] = 'flicker', [246335] = 'glimmer', -- Tailoring
}

-- The orders worth pointing out: you do not have to add any materials, or they
-- give knowledge. You have to know the recipe.
local function IsGood(order)
    return order.learned and (order.supplied or order.knowledge ~= nil)
end

-------------------------------------------------------------------------------
-- Saved data, in the profession of a character (see Warband.lua): patron = {
--     time = when we saw the list,
--     orders = { {
--         id, item,
--         expires = server time,
--         supplied = whether the patron provides all materials,
--         knowledge = the Glimmer or Flicker among the rewards, if any,
--         learned = whether they know the recipe,
--         hard = whether the quality is out of reach without concentration, or
--             better materials than the cheapest where some are missing,
--     }, ... },
-- }
-------------------------------------------------------------------------------

local function FindKnowledge(rewards)
    for _, reward in ipairs(rewards or {}) do
        local itemID = reward.itemLink and C_Item.GetItemInfoInstant(reward.itemLink)
        if itemID and KNOWLEDGE[itemID] then
            return itemID
        end
    end
end

-- What goes into the craft: what the patron provides, and the cheapest of the rest.
-- As in the profession window, only materials that come in qualities count.
local function GetReagents(order)
    local provided = {}
    for _, reagent in ipairs(order.reagents) do
        provided[reagent.slotIndex] = provided[reagent.slotIndex] or {}
        table.insert(provided[reagent.slotIndex], reagent.reagentInfo)
    end

    local reagents = {}
    local schematic = C_TradeSkillUI.GetRecipeSchematic(order.spellID, order.isRecraft)
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        if slot.dataSlotType == Enum.TradeskillSlotDataType.ModifiedReagent then
            if provided[slot.slotIndex] then
                tAppendAll(reagents, provided[slot.slotIndex])
            elseif slot.required and slot.reagents[1] then
                table.insert(reagents, {
                    reagent = slot.reagents[1],
                    dataSlotIndex = slot.dataSlotIndex,
                    quantity = slot.quantityRequired,
                })
            end
        end
    end
    return reagents
end

local function IsHard(order)
    if order.minQuality <= 1 or order.isRecraft then
        return false
    end
    local applyConcentration = false
    local result = C_TradeSkillUI.GetCraftingOperationInfo(
        order.spellID, GetReagents(order), nil, applyConcentration)
    return result ~= nil and result.craftingQuality < order.minQuality
end

local function ReadOrder(order)
    local recipe = C_TradeSkillUI.GetRecipeInfo(order.spellID)
    local learned = recipe and recipe.learned or false
    return {
        id = tostring(order.orderID),
        item = order.itemID,
        expires = GetServerTime() + order.expirationTime - C_CraftingOrders.GetCraftingOrderTime(),
        supplied = order.reagentState == Enum.CraftingOrderReagentsType.All,
        knowledge = FindKnowledge(order.npcOrderRewards),
        learned = learned,
        hard = learned and IsHard(order),
    }
end

-- The profession whose window is open, if it shows the recipes of this expansion.
-- The game lists the orders of the expansion you are looking at.
local function GetOpenProfession()
    local data, skillLine = Warband.GetOpenProfession()
    local shown = data and C_TradeSkillUI.GetChildProfessionInfo()
    if shown and shown.professionID == skillLine then
        return data, skillLine, shown.profession
    end
end

local function Save()
    local data, skillLine = GetOpenProfession()
    if not data then
        return
    end
    local orders = {}
    for _, order in ipairs(C_CraftingOrders.GetCrafterOrders()) do
        local profession = C_TradeSkillUI.GetProfessionInfoByRecipeID(order.spellID)
        if
            order.orderType ~= Enum.CraftingOrderType.Npc
            or not profession
            or profession.professionID ~= skillLine
        then
            return -- Something else was requested in the meantime.
        end
        table.insert(orders, ReadOrder(order))
    end
    data.patron = { time = GetServerTime(), orders = orders }
    Craftwright.Events:Emit('WARBAND_UPDATED')
end

-------------------------------------------------------------------------------
-- Getting the list from the game
-------------------------------------------------------------------------------

local MIN_AGE = 60 -- Do not ask again within this many seconds.

local callback = nil -- The game does not keep it alive for us.

local function Request(profession, offset)
    if callback then
        callback:Cancel()
    end
    callback = C_FunctionContainers.CreateCallback(function(result, orderType, _, expectMoreRows)
        callback = nil
        if result ~= Enum.CraftingOrderResult.Ok or orderType ~= Enum.CraftingOrderType.Npc then
            return
        end
        local _, _, current = GetOpenProfession()
        if current ~= profession or ProfessionsFrame.OrdersPage:IsVisible() then
            return
        end
        local count = #C_CraftingOrders.GetCrafterOrders()
        if expectMoreRows and count > offset then
            Request(profession, count)
        else
            Save()
        end
    end)
    C_CraftingOrders.RequestCrafterOrders({
        orderType = Enum.CraftingOrderType.Npc,
        searchFavorites = false,
        initialNonPublicSearch = true, -- Ignores the filters of the recipe list.
        primarySort = { sortType = Enum.CraftingOrderSortType.ItemName, reversed = false },
        secondarySort = { sortType = Enum.CraftingOrderSortType.Tip, reversed = true },
        forCrafter = true,
        offset = offset,
        profession = profession,
        callback = callback,
    })
end

-- Called when a profession was opened. The game's own order page asks for itself, and
-- we must not get in its way.
function PatronOrders:Update()
    local data, _, profession = GetOpenProfession()
    if
        not data
        or not profession
        or ProfessionsFrame.OrdersPage:IsVisible()
        or not C_CraftingOrders.ShouldShowCraftingOrderTab()
        or not C_TradeSkillUI.IsNearProfessionSpellFocus(profession)
        or (data.patron and GetServerTime() - data.patron.time < MIN_AGE)
    then
        return
    end
    C_CraftingOrders.OpenCrafterCraftingOrders()
    Request(profession, 0)
end

-- The player looked at the orders. A search or a filter only shows some of them.
local function OnOrdersShown(page, _, orderType, displayBuckets, expectMoreRows)
    local request = page.lastRequest
    if
        orderType == Enum.CraftingOrderType.Npc
        and orderType == page.orderType
        and not displayBuckets
        and not expectMoreRows
        and request
        and request.initialNonPublicSearch
        and not request.selectedSkillLineAbility
        and not request.searchFavorites
    then
        Save()
    end
end

local function OnFulfilled(orderID)
    local character = Craftwright.DB.warband[Craftwright.GetPlayerName(true)]
    for _, data in pairs(character and character.professions or {}) do
        local orders = data.patron and data.patron.orders or {}
        for i = #orders, 1, -1 do
            if orders[i].id == tostring(orderID) then
                table.remove(orders, i)
                Craftwright.Events:Emit('WARBAND_UPDATED')
            end
        end
    end
end

Craftwright.Utils.onLoad(function()
    hooksecurefunc(ProfessionsFrame.OrdersPage, 'OrderRequestCallback', OnOrdersShown)

    local frame = CreateFrame('Frame')
    frame:RegisterEvent('CRAFTINGORDERS_FULFILL_ORDER_RESPONSE')
    frame:SetScript('OnEvent', function(_, _, result, orderID)
        if result == Enum.CraftingOrderResult.Ok then
            OnFulfilled(orderID)
        end
    end)
end)

-------------------------------------------------------------------------------
-- Opening the game's own list
-------------------------------------------------------------------------------

local MAX_WAIT = 3 -- Seconds for the profession to open

local ticker = nil -- Runs while we wait for that.

local function StopWaiting()
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
end

local function ShowError(text)
    UIErrorsFrame:AddMessage(text, 1, 0.1, 0.1)
end

local function ShowTab()
    local frame, page = ProfessionsFrame, ProfessionsFrame.OrdersPage
    if not frame.isCraftingOrdersTabEnabled then
        ShowError(PROFESSIONS_ORDERS_MUST_BE_NEAR_TABLE)
        return
    end
    page:SetCraftingOrderType(Enum.CraftingOrderType.Npc)
    page:ClearCachedRequests() -- Or it would repeat the last search.
    if page:IsVisible() then
        page:StartDefaultSearch()
    else
        frame:SetTab(frame.craftingOrdersTabID)
    end
end

-- Returns whether the profession was open.
local function TryShowTab(profession)
    local data, skillLine = Warband.GetOpenProfession()
    local info = ProfessionsFrame.professionInfo
    if
        not data
        or not ProfessionsFrame:IsShown()
        or C_TradeSkillUI.IsDataSourceChanging()
        or C_TradeSkillUI.GetBaseProfessionInfo().professionID ~= profession
        or not info
        or info.parentProfessionID ~= profession
    then
        return false
    end
    if info.professionID ~= skillLine then -- It opened with an older expansion.
        C_TradeSkillUI.SetProfessionChildSkillLineID(skillLine)
        local useLastSkillLine = false
        ProfessionsFrame:SetProfessionInfo(Professions.GetProfessionInfo(), useLastSkillLine)
    end
    ShowTab()
    return true
end

-- Whether the current character has this profession, in this expansion.
function PatronOrders:CanOpen(profession)
    local character = Craftwright.DB.warband[Craftwright.GetPlayerName(true)]
    local data = character and character.professions[profession]
    return data and data.current or false
end

-- Returns why the list can't be opened right now, if so. The game can only be trusted to
-- know about crafting tables and orders while a profession is open. Without one, we open
-- it and see.
function PatronOrders:GetObstacle(profession)
    if InCombatLockdown() then
        return ERR_NOT_IN_COMBAT
    elseif not ProfessionsFrame:IsShown() then
        return nil
    end
    -- If the game does not say which one it is, we find out once it is open.
    local id = C_TradeSkillUI.GetProfessionInfoBySkillLineID(profession).profession
        or C_TradeSkillUI.GetProfessionInfoBySkillLineID(Warband.CURRENT[profession]).profession
    if id and not C_TradeSkillUI.IsNearProfessionSpellFocus(id) then
        return PROFESSIONS_ORDERS_MUST_BE_NEAR_TABLE
    end
end

-- Only works from a click, like opening a profession.
function PatronOrders:Open(profession)
    local obstacle = self:GetObstacle(profession)
    if obstacle then
        ShowError(obstacle)
        return
    end

    StopWaiting()
    Craftwright.OpenProfession(profession)
    if TryShowTab(profession) then
        return -- It was open already, behind our page.
    end
    -- The window and its contents arrive one after the other, in no certain order.
    local interval = 0.1
    local triesLeft = MAX_WAIT / interval
    ticker = C_Timer.NewTicker(interval, function()
        triesLeft = triesLeft - 1
        if TryShowTab(profession) then
            StopWaiting()
        elseif triesLeft <= 0 then
            StopWaiting()
            ShowError(L('overview.patron.failed'))
        end
    end)
end

-------------------------------------------------------------------------------
-- Looking at everyone
-------------------------------------------------------------------------------

function PatronOrders.IsGlimmer(order)
    return KNOWLEDGE[order.knowledge] == 'glimmer'
end

-- Returns the good orders of these crafters that have not run out: { order, crafter }.
-- Those with knowledge come first, then those that run out first.
function PatronOrders:GetGood(crafters)
    local good = {}
    for _, crafter in ipairs(crafters) do
        for _, order in ipairs(crafter.patron and crafter.patron.orders or {}) do
            if IsGood(order) and order.expires > GetServerTime() then
                table.insert(good, { order = order, crafter = crafter })
            end
        end
    end
    local function Rank(order)
        return not order.knowledge and 3 or self.IsGlimmer(order) and 1 or 2
    end
    table.sort(good, function(lhs, rhs)
        lhs, rhs = lhs.order, rhs.order
        if Rank(lhs) ~= Rank(rhs) then
            return Rank(lhs) < Rank(rhs)
        end
        if lhs.expires ~= rhs.expires then
            return lhs.expires < rhs.expires
        end
        return lhs.id < rhs.id
    end)
    return good
end
