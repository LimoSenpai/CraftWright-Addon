-- Recognizes gear that is made with a spark: the epic armor and weapons that
-- customers want for endgame content.
--
-- What sets their recipes apart is a required slot that the customer fills with an
-- item of their choice. This does not look for a certain spark, since there is a new
-- one every season.
local Craftwright = select(2, ...)

local SPARK_COLOR = CreateColor(0.78, 0.5, 1)
Craftwright.CONST.SPARK_COLOR = SPARK_COLOR

local SPARK_ICON = '|TInterface\\AddOns\\Craftwright\\Media\\spark.png:14:14:0:0:64:64:0:64:0:64:199:128:255|t'

-- The type of a slot the customer can choose an item for (Enum.CraftingReagentType)
local CHOICE = 0

local NOT_GEAR = {
    [''] = true,
    INVTYPE_NON_EQUIP_IGNORE = true,
    INVTYPE_PROFESSION_TOOL = true,
    INVTYPE_PROFESSION_GEAR = true,
    INVTYPE_BAG = true,
}

local function HasRequiredChoice(schematic)
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        if slot.required and slot.reagentType == CHOICE then
            -- PvP gear has such a slot as well, but takes a currency there.
            local first = slot.reagents and slot.reagents[1]
            if first and first.itemID then
                return true
            end
        end
    end
    return false
end

local known = {}
local loading = {}
local notify = false

local function OnItemLoaded(recipeID, itemID)
    known[recipeID] = C_Item.GetItemQualityByID(itemID) == Enum.ItemQuality.Epic
    if known[recipeID] and not notify then
        notify = true
        C_Timer.After(0.2, function() -- Usually several at once
            notify = false
            Craftwright.Events:Emit('SPARK_GEAR_LOADED')
        end)
    end
end

-- The first time, this can be false because the game has not loaded the item yet.
-- SPARK_GEAR_LOADED follows if it turns out to be spark gear.
function Craftwright.IsSparkGear(recipeID)
    if not recipeID then
        return false
    end
    if known[recipeID] ~= nil then
        return known[recipeID]
    end
    if loading[recipeID] then
        return false
    end

    local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
    local itemID = schematic and schematic.outputItemID
    if not itemID then
        known[recipeID] = false
        return false
    end
    local _, _, _, slot = C_Item.GetItemInfoInstant(itemID)
    if not slot or NOT_GEAR[slot] or not HasRequiredChoice(schematic) then
        known[recipeID] = false
        return false
    end

    local quality = C_Item.GetItemQualityByID(itemID)
    if quality then
        known[recipeID] = quality == Enum.ItemQuality.Epic
        return known[recipeID]
    end
    loading[recipeID] = true
    Item:CreateFromItemID(itemID):ContinueOnItemLoad(function()
        OnItemLoaded(recipeID, itemID)
    end)
    return known[recipeID] or false
end

-- Puts the spark mark in front of the text if the recipe makes spark gear.
function Craftwright.AddSparkMark(recipeID, text)
    return Craftwright.IsSparkGear(recipeID) and SPARK_ICON .. ' ' .. text or text
end
