-- How much concentration a craft is expected to need, for the Orders tab.
--
-- We do not calculate this ourselves. The game does, for any materials we name, but only
-- for the character that is logged in and with the profession open. So we ask then, and
-- keep the answers for when someone wants the item from another character.
--
-- How it works in the game: skill divided by difficulty decides the quality. Gear gets
-- quality 2, 3, 4 and 5 at 20%, 50%, 80% and 100%. Concentration lifts a craft by one
-- quality, never more, and gets cheaper the closer the skill is to it. Right after
-- reaching a quality, the next one costs the most. Materials of a higher quality add
-- skill. Crests, missives and embellishments add difficulty.
local Craftwright = select(2, ...)
local Warband = Craftwright.Warband

Craftwright.ConcentrationNeed = {}
local ConcentrationNeed = Craftwright.ConcentrationNeed

-------------------------------------------------------------------------------
-- Saved data, in the profession of a character (see Warband.lua): needs = {
--     [recipe] = {
--         time = when we asked the game,
--         top = the highest quality of the item. Without qualities there is only this and
--             the time, and the craft needs no concentration,
--         full, basic, cheap = { quality without concentration, concentration for the next }:
--             full:  the best materials, and what customers usually add
--             basic: the best materials and nothing else, if there is something to add
--             cheap: the cheapest materials, and what customers usually add
--         level = the item or currency that sets the item level in these, such as a
--             crest: { itemID = ... } or { currencyID = ... },
--     }, ...
-- }
-------------------------------------------------------------------------------

-------------------------------------------------------------------------------
-- Asking the game
-------------------------------------------------------------------------------

local function Ask(recipeID, reagents)
    local allocationItem, applyConcentration = nil, false -- True would give the result with it.
    return C_TradeSkillUI.GetCraftingOperationInfo(
        recipeID, reagents, allocationItem, applyConcentration)
end

local function ToReagentInfo(slot, reagent)
    return {
        reagent = reagent,
        dataSlotIndex = slot.dataSlotIndex,
        quantity = slot.quantityRequired,
    }
end

local function With(reagents, extra)
    local result = CopyTable(reagents)
    table.insert(result, extra)
    return result
end

local function ReagentQuality(reagent)
    return reagent.itemID and C_TradeSkillUI.GetItemReagentQualityByItemInfo(reagent.itemID) or 0
end

-- The required materials that have an influence, in their best and their cheapest quality.
local function GetMaterials(schematic)
    local best, cheapest = {}, {}
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        if
            slot.required
            and slot.dataSlotType == Enum.TradeskillSlotDataType.ModifiedReagent
            and slot.reagents[1]
        then
            local high, low = slot.reagents[1], slot.reagents[1]
            for _, reagent in ipairs(slot.reagents) do
                if ReagentQuality(reagent) > ReagentQuality(high) then
                    high = reagent
                elseif ReagentQuality(reagent) < ReagentQuality(low) then
                    low = reagent
                end
            end
            table.insert(best, ToReagentInfo(slot, high))
            table.insert(cheapest, ToReagentInfo(slot, low))
        end
    end
    return best, cheapest
end

local function GetItemLevel(recipeID, reagents)
    local output = C_TradeSkillUI.GetRecipeOutputItemData(recipeID, reagents)
    return output and output.hyperlink and C_Item.GetDetailedItemLevelInfo(output.hyperlink)
end

local function GetDifficulty(recipeID, reagents)
    local info = Ask(recipeID, reagents)
    return info and info.baseDifficulty + info.bonusDifficulty
end

local function SlotKey(slot)
    local ids = {}
    for _, reagent in ipairs(slot.reagents) do
        table.insert(ids, reagent.itemID and 'i' .. reagent.itemID or 'c' .. (reagent.currencyID or 0))
    end
    return table.concat(ids, ',')
end

-- What customers usually put into an optional slot. Many recipes have the same slots, so
-- each is only looked at once.
--   If it sets the item level, the one for the highest: a Myth crest, for example.
--   Otherwise, one that makes the craft the least difficult. That is a missive or an
--   embellishment of the better quality.
-- Returns nil if the game does not know the item yet, and false if nothing there matters.
-- lastTry: whether to do without the item level in that case.
local usual = {} -- [SlotKey] = { reagent = ..., setsLevel = ... } or false
local function GetUsual(recipeID, materials, slot, lastTry)
    local key = SlotKey(slot)
    if usual[key] ~= nil then
        return usual[key]
    end

    local baseLevel = GetItemLevel(recipeID, materials)
    local baseDifficulty = GetDifficulty(recipeID, materials)
    if not baseDifficulty or not (baseLevel or lastTry) then
        return nil
    end

    local highest, highestLevel = nil, baseLevel
    local easiest, easiestDifficulty = nil, nil
    for _, reagent in ipairs(slot.reagents) do
        local reagents = With(materials, ToReagentInfo(slot, reagent))
        local level = GetItemLevel(recipeID, reagents)
        local difficulty = GetDifficulty(recipeID, reagents)
        if not difficulty or not (level or lastTry) then
            return nil
        end
        if level and baseLevel and level > highestLevel then
            highest, highestLevel = reagent, level
        end
        local added = difficulty - baseDifficulty
        if added > 0 and (not easiest or added < easiestDifficulty) then
            easiest, easiestDifficulty = reagent, added
        end
    end

    local reagent = highest or easiest
    local result = reagent and { reagent = reagent, setsLevel = highest ~= nil } or false
    if baseLevel then
        usual[key] = result
    end
    return result
end

local function IsLocked(slot, recipe)
    local id = slot.slotInfo and slot.slotInfo.mcrSlotID
    return id and C_TradeSkillUI.GetReagentSlotStatus(id, recipe.recipeID, recipe.skillLineAbilityID)
end

-- Returns what customers usually add, and the reagent among it that sets the item level.
-- Returns nil if the game does not know the item yet.
local function GetExtras(recipe, schematic, materials, lastTry)
    local extras, level = {}, nil
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        if
            not slot.required
            and slot.reagentType == Enum.CraftingReagentType.Modifying
            and slot.dataSlotType == Enum.TradeskillSlotDataType.ModifiedReagent
            and slot.reagents[1]
            and not IsLocked(slot, recipe)
        then
            local pick = GetUsual(recipe.recipeID, materials, slot, lastTry)
            if pick == nil then
                return nil
            elseif pick then
                table.insert(extras, ToReagentInfo(slot, pick.reagent))
                if pick.setsLevel then
                    level = { itemID = pick.reagent.itemID, currencyID = pick.reagent.currencyID }
                end
            end
        end
    end
    return extras, level
end

local function AskFor(recipeID, materials, extras)
    local reagents = CopyTable(materials)
    tAppendAll(reagents, extras)
    local info = Ask(recipeID, reagents)
    return info and { info.craftingQuality, info.concentrationCost }
end

-- Returns nil if the game does not know everything yet.
local function ReadNeed(recipe, lastTry)
    local recipeID = recipe.recipeID
    local now = GetServerTime()
    local info = Ask(recipeID, {})
    if not info then
        return nil
    elseif not info.isQualityCraft then
        return { time = now }
    end

    local qualities = C_TradeSkillUI.GetQualitiesForRecipe(recipeID)
    if not qualities or #qualities == 0 then
        return nil
    end

    local isRecraft = false
    local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, isRecraft)
    local best, cheapest = GetMaterials(schematic)
    local extras, level = GetExtras(recipe, schematic, best, lastTry)
    if not extras then
        if schematic.outputItemID then
            C_Item.RequestLoadItemDataByID(schematic.outputItemID)
        end
        return nil
    end

    local need = {
        time = now,
        top = #qualities,
        full = AskFor(recipeID, best, extras),
        basic = #extras > 0 and AskFor(recipeID, best, {}) or nil,
        cheap = AskFor(recipeID, cheapest, extras),
        level = level,
    }
    return need.full and need.cheap and need or nil
end

-------------------------------------------------------------------------------
-- Keeping it up to date
-------------------------------------------------------------------------------

local MAX_TRIES = 4 -- The game loads items it has not seen before. Then we ask again.
local RETRY_DELAY = 2

local run = 0 -- Counts up, so that an older run stops when a new one begins.

local function ReadRecipes(recipeIDs, try)
    run = run + 1
    local thisRun = run
    local data, skillLine = Warband.GetOpenProfession()
    if not data or InCombatLockdown() then
        return
    end

    local again = {}
    local perFrame = 4
    Craftwright.TimeSlice(recipeIDs, perFrame, function(_, recipeID)
        if thisRun ~= run or Warband.GetOpenProfession() ~= data then
            return -- Closed or changed by now
        end
        local recipe = C_TradeSkillUI.GetRecipeInfo(recipeID)
        local profession = recipe and recipe.learned
            and C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
        if not profession or profession.professionID ~= skillLine then
            return
        end
        local need = ReadNeed(recipe, try == MAX_TRIES)
        if need then
            data.needs = data.needs or {}
            data.needs[recipeID] = need
        else
            table.insert(again, recipeID)
        end
    end, function()
        if thisRun ~= run then
            return
        end
        Craftwright.Events:Emit('WARBAND_UPDATED')
        if #again > 0 and try < MAX_TRIES then
            C_Timer.After(RETRY_DELAY, function()
                if thisRun == run then
                    ReadRecipes(again, try + 1)
                end
            end)
        end
    end)
end

-- The events come in bursts, and the character is not up to date right away.
local scheduled = false
local function ReadSoon()
    if scheduled then
        return
    end
    scheduled = true
    C_Timer.After(2, function()
        scheduled = false
        if Warband.GetOpenProfession() then
            ReadRecipes(C_TradeSkillUI.GetAllRecipeIDs(), 1)
        end
    end)
end

Craftwright.Utils.onLoad(function()
    local frame = CreateFrame('Frame')
    frame:RegisterEvent('TRADE_SKILL_DATA_SOURCE_CHANGED')
    -- What changes the skill of the character:
    frame:RegisterEvent('SKILL_LINES_CHANGED')
    frame:RegisterEvent('TRAIT_CONFIG_UPDATED')
    frame:RegisterEvent('PROFESSION_EQUIPMENT_CHANGED')
    frame:SetScript('OnEvent', ReadSoon)
end)

-------------------------------------------------------------------------------
-- Looking it up
-------------------------------------------------------------------------------

-- The icon the game shows for a quality of what a recipe makes, with a space before it.
function ConcentrationNeed.QualityIcon(recipeID, quality)
    local info = C_TradeSkillUI.GetRecipeItemQualityInfo(recipeID, quality)
    return info and ' ' .. Professions.GetChatIconMarkupForQuality(info, false) or ''
end

-- result: full, basic or cheap from the saved data.
-- Returns the concentration to spend, and the quality this gives.
function ConcentrationNeed.GetCost(need, result)
    if not need.top or result[1] >= need.top then
        return 0, need.top
    end
    return result[2], result[1] + 1
end

-- For the crafter of an order. Returns nil if the profession has no concentration.
--     amount, max: what the crafter has by now. Nil if we have never seen it
--     per: seconds until there is one more
--     need: the saved data. Nil if we have not asked the game about this recipe yet
--     cost, quality: what we expect the craft to need, and the quality this gives
--     isTop: whether that is the highest quality
function ConcentrationNeed.ForOrder(response)
    local currencyID = C_TradeSkillUI.GetConcentrationCurrencyID(response.professionID)
    if not currencyID or currencyID == 0 then
        return nil
    end

    local result = { recipeID = response.recipeID }
    local concentration, data = Warband.GetConcentrationOf(
        response.crafterFullName, response.parentProfID, response.professionID)
    if concentration then
        result.amount = math.floor(Warband.GetConcentration(concentration))
        result.max = concentration.max
        result.per = concentration.per
    end

    local need = response.recipeID and data and data.needs and data.needs[response.recipeID]
    if need then
        result.need = need
        result.cost, result.quality = 0, need.top
        if need.top then
            result.cost, result.quality = ConcentrationNeed.GetCost(need, need.full)
        end
        result.isTop = result.quality == need.top
    end
    return result
end
