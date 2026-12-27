-- Remembers the professions of all your characters, for the Professions tab.
--
-- The game only tells us about the character that is logged in, so everyone else
-- is shown as they were on their last visit. Concentration and cooldowns refill at
-- a steady pace, so for those we can work out where they are by now.
local Craftwright = select(2, ...)

Craftwright.Warband = {}
local Warband = Craftwright.Warband

-- ExpansionUpdateTag
-- The skill line of each profession in the current expansion, Midnight.
local CURRENT = {
    [164] = 2907, -- Blacksmithing
    [165] = 2915, -- Leatherworking
    [171] = 2906, -- Alchemy
    [182] = 2912, -- Herbalism
    [186] = 2916, -- Mining
    [197] = 2918, -- Tailoring
    [202] = 2910, -- Engineering
    [333] = 2909, -- Enchanting
    [393] = 2917, -- Skinning
    [755] = 2914, -- Jewelcrafting
    [773] = 2913, -- Inscription
}
Warband.CURRENT = CURRENT

-- ExpansionUpdateTag
-- Recipes that share one cooldown count as one.
local SHARED_COOLDOWNS = {
    [1230887] = 'transmute',
    [1230888] = 'transmute',
    [1230889] = 'transmute',
    [1230890] = 'transmute',
}

local DAY = 86400

-------------------------------------------------------------------------------
-- Saved data, in Craftwright.DB.warband: [name-realm] = {
--     class, level, seen = when they were last logged in,
--     professions = { [profession] = {
--         variant = the newest version they know, such as 'Midnight Alchemy',
--         current = whether that is the version of the current expansion,
--         skill, max_skill,
--         concentration = { amount, max, time = when we read it, per = seconds per point },
--         unspent = knowledge points they can spend,
--         trees = { { name, spent, max }, ... },
--         cooldowns = { [recipe] = { name, max = charges, per = seconds per charge,
--                                    start = when the first charge began to refill } },
--         patron = the Patron orders, see PatronOrders.lua,
--         needs = the concentration each recipe needs, see ConcentrationNeed.lua,
--     } },
-- }
-------------------------------------------------------------------------------

-- Returns how much there is by now, and when it was or will be full.
function Warband.GetConcentration(saved)
    local elapsed = GetServerTime() - saved.time
    local amount = math.min(saved.max, saved.amount + elapsed / saved.per)
    return amount, saved.time + (saved.max - saved.amount) * saved.per
end

-- Returns how many charges there are by now, and when the next one comes.
function Warband.GetCharges(cooldown)
    local charges = math.floor((GetServerTime() - cooldown.start) / cooldown.per)
    charges = math.max(0, math.min(charges, cooldown.max))
    if charges == cooldown.max then
        return charges
    end
    return charges, cooldown.start + (charges + 1) * cooldown.per
end

-------------------------------------------------------------------------------
-- Reading the current character
-------------------------------------------------------------------------------

local function Updated()
    Craftwright.Events:Emit('WARBAND_UPDATED')
end

-- certain: whether the game is sure to know the amount by now. Right after login,
-- 0 can also mean that it does not know yet.
local function ReadConcentration(data, skillLine, certain)
    local currencyID = C_TradeSkillUI.GetConcentrationCurrencyID(skillLine)
    local info = currencyID and currencyID ~= 0 and C_CurrencyInfo.GetCurrencyInfo(currencyID)
    if not info or issecretvalue(info.quantity) then
        return
    end
    if info.maxQuantity == 0 or info.rechargingCycleDurationMS == 0 then
        return
    end

    local old = data.concentration
    local expected = old and Warband.GetConcentration(old) or 0
    if info.quantity == 0 and expected >= 1 and not certain then
        return
    end
    if info.quantity >= info.maxQuantity and expected >= info.maxQuantity then
        return -- Still full. Keep the old reading, which knows since when.
    end

    data.concentration = {
        amount = info.quantity,
        max = info.maxQuantity,
        time = GetServerTime(),
        per = info.rechargingCycleDurationMS / 1000,
    }
end

-- The points in a specialization path and everything below it. The first rank of
-- a path only unlocks it, and does not cost a point.
local function CountPoints(configID, path)
    local spent, max = 0, 0
    local node = C_Traits.GetNodeInfo(configID, path)
    if node then
        spent = math.max(0, node.currentRank - 1)
        max = math.max(0, node.maxRanks - 1)
    end
    for _, child in ipairs(C_ProfSpecs.GetChildrenForPath(path)) do
        local childSpent, childMax = CountPoints(configID, child)
        spent = spent + childSpent
        max = max + childMax
    end
    return spent, max
end

local function ReadKnowledge(data, skillLine)
    local currency = C_ProfSpecs.GetCurrencyInfoForSkillLine(skillLine)
    data.unspent = currency and currency.numAvailable or 0

    local configID = C_ProfSpecs.GetConfigIDForSkillLine(skillLine)
    if not configID or configID == 0 then
        return
    end
    local trees = {}
    for _, tab in ipairs(C_ProfSpecs.GetSpecTabIDsForSkillLine(skillLine)) do
        local info = C_ProfSpecs.GetTabInfo(tab)
        if info then
            local spent, max = CountPoints(configID, info.rootNodeID)
            table.insert(trees, { name = info.name, spent = spent, max = max })
        end
    end
    if #trees > 0 then
        data.trees = trees
    end
end

local function ReadCooldown(data, recipe)
    local id = recipe.recipeID
    local remaining, isDaily, charges, maxCharges = C_TradeSkillUI.GetRecipeCooldown(id)
    remaining = remaining or 0
    local hasCharges = maxCharges and maxCharges > 0
    -- Some daily cooldowns only show while they are running. Once we have seen one,
    -- not running means ready.
    local known = data.cooldowns and data.cooldowns[id]
    if not hasCharges and not isDaily and remaining == 0 and not known then
        return
    end

    local now = GetServerTime()
    local cooldown = { name = recipe.name }
    local spell = hasCharges and C_Spell.GetSpellCharges(id)
    if spell and spell.cooldownDuration > 0 then
        cooldown.max = maxCharges
        cooldown.per = spell.cooldownDuration
        if charges >= maxCharges then
            cooldown.start = now - maxCharges * cooldown.per
        else
            cooldown.start = now + remaining - (charges + 1) * cooldown.per
        end
    else -- All we know is when it is ready.
        cooldown.max = 1
        cooldown.per = math.max(remaining, 1)
        cooldown.start = remaining > 0 and now or 0
    end

    data.cooldowns = data.cooldowns or {}
    data.cooldowns[id] = cooldown
end

-- Skill, knowledge and concentration are known without opening the profession.
local waitingForCombat = false
local function ReadCharacter()
    if InCombatLockdown() then
        waitingForCombat = true
        return
    end

    local character = Craftwright.Utils.saved(Craftwright.DB.warband, Craftwright.GetPlayerName(true), {})
    character.class = select(2, UnitClass('player'))
    character.level = UnitLevel('player')
    character.seen = GetServerTime()
    character.professions = character.professions or {}

    local learned = {}
    for i = 1, 2 do
        local index = select(i, GetProfessions())
        if index then
            local name, _, skill, maxSkill, _, _, profession, _, _, _, variant = GetProfessionInfo(index)
            local skillLine = CURRENT[profession]
            if skillLine then
                learned[profession] = true
                local data = Craftwright.Utils.saved(character.professions, profession, {})
                data.variant = variant or name
                data.current = data.variant == Craftwright.Utils.ProfessionNameByID(skillLine)
                data.skill = skill
                data.max_skill = maxSkill
                if data.current then
                    ReadConcentration(data, skillLine)
                    ReadKnowledge(data, skillLine)
                end
            end
        end
    end
    for profession in pairs(character.professions) do
        if not learned[profession] then
            character.professions[profession] = nil
        end
    end
    Updated()
end

-- The profession whose window is open, if it is our own and up to date.
local function GetOpenProfession()
    if
        not C_TradeSkillUI.IsTradeSkillReady()
        or C_TradeSkillUI.IsTradeSkillGuild()
        or C_TradeSkillUI.IsTradeSkillLinked()
        or C_TradeSkillUI.IsNPCCrafting()
        or C_TradeSkillUI.IsRuneforging()
    then
        return
    end
    local info = C_TradeSkillUI.GetBaseProfessionInfo()
    local character = Craftwright.DB.warband[Craftwright.GetPlayerName(true)]
    local data = info and character and character.professions[info.professionID]
    if data and data.current then
        return data, CURRENT[info.professionID]
    end
end
Warband.GetOpenProfession = GetOpenProfession

local function ReadOpenProfession()
    ReadCharacter()
    local data, skillLine = GetOpenProfession()
    if not data then
        return
    end
    ReadConcentration(data, skillLine, true)
    Craftwright.PatronOrders:Update()
    if C_Secrets.ShouldCooldownsBeSecret() then
        Updated()
        return
    end
    local perFrame = 25
    Craftwright.TimeSlice(C_TradeSkillUI.GetAllRecipeIDs(), perFrame, function(_, recipeID)
        if GetOpenProfession() ~= data then
            return -- Closed or changed by now
        end
        local recipe = C_TradeSkillUI.GetRecipeInfo(recipeID)
        if recipe and recipe.learned then
            local profession = C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
            if profession and profession.professionID == skillLine then
                ReadCooldown(data, recipe)
            end
        end
    end, Updated)
end

local function ReadAfterCrafting()
    local data, skillLine = GetOpenProfession()
    if not data then
        return
    end
    ReadConcentration(data, skillLine, true)
    if data.cooldowns and not C_Secrets.ShouldCooldownsBeSecret() then
        for recipeID in pairs(data.cooldowns) do
            local recipe = C_TradeSkillUI.GetRecipeInfo(recipeID)
            if recipe then
                ReadCooldown(data, recipe)
            end
        end
    end
    Updated()
end

local function OnConcentrationChanged(currencyID)
    local character = Craftwright.DB.warband[Craftwright.GetPlayerName(true)]
    for profession, data in pairs(character and character.professions or {}) do
        local skillLine = CURRENT[profession]
        if data.current and C_TradeSkillUI.GetConcentrationCurrencyID(skillLine) == currencyID then
            ReadConcentration(data, skillLine, true)
            Updated()
        end
    end
end

-- Many of the events come in bursts. Run once for all of them, a moment later.
local scheduled = {}
local function Soon(delay, func)
    if not scheduled[func] then
        scheduled[func] = true
        C_Timer.After(delay, function()
            scheduled[func] = nil
            func()
        end)
    end
end

Craftwright.Utils.onLoad(function()
    local frame = CreateFrame('Frame')
    frame:RegisterEvent('SKILL_LINES_CHANGED')
    frame:RegisterEvent('TRAIT_CONFIG_UPDATED')
    frame:RegisterEvent('TRAIT_TREE_CURRENCY_INFO_UPDATED')
    frame:RegisterEvent('PLAYER_LEVEL_UP')
    frame:RegisterEvent('PLAYER_REGEN_ENABLED')
    frame:RegisterEvent('CURRENCY_DISPLAY_UPDATE')
    frame:RegisterEvent('TRADE_SKILL_DATA_SOURCE_CHANGED')
    frame:RegisterEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT')
    frame:SetScript('OnEvent', function(_, event, ...)
        if event == 'CURRENCY_DISPLAY_UPDATE' then
            OnConcentrationChanged(...)
        elseif event == 'TRADE_SKILL_DATA_SOURCE_CHANGED' then
            Soon(1, ReadOpenProfession)
        elseif event == 'TRADE_SKILL_ITEM_CRAFTED_RESULT' then
            Soon(1, ReadAfterCrafting)
        elseif event == 'PLAYER_REGEN_ENABLED' then
            if waitingForCombat then
                waitingForCombat = false
                Soon(2, ReadCharacter)
            end
        else
            Soon(2, ReadCharacter)
        end
    end)
    Soon(5, ReadCharacter)
end)

-------------------------------------------------------------------------------
-- Looking at everyone
-------------------------------------------------------------------------------

local function IsOwn(character)
    return not character.sourceID or character.sourceID == Craftwright.DB.settings.my_uuid
end

-- Craftwright has kept track of concentration for longer than we have.
local function FromConfig(config)
    local saved = config and config.concentration
    if not saved or saved.maxQuantity == 0 or saved.rechargeTimePerPoint == 0 then
        return nil
    end
    return {
        amount = saved.amount,
        max = saved.maxQuantity,
        time = saved.lastUpdated,
        per = saved.rechargeTimePerPoint / 1000,
    }
end

local function BetterConcentration(ours, theirs)
    if not ours or not theirs then
        return ours or theirs
    end
    local now = GetServerTime()
    local _, ourFull = Warband.GetConcentration(ours)
    local _, theirFull = Warband.GetConcentration(theirs)
    if ourFull <= now and theirFull <= now then
        return ourFull <= theirFull and ours or theirs -- Both say full. Since when?
    end
    return ours.time >= theirs.time and ours or theirs
end

-- What a character has in one version of a profession, such as Midnight Alchemy. Returns
-- nil if we have never seen it. The second result is the saved data of the profession, if
-- that is the version of the current expansion.
function Warband.GetConcentrationOf(key, profession, skillLine)
    local config = Craftwright.DB.characters[key]
    local concentration = FromConfig(config and config.professions[skillLine])
    if CURRENT[profession] ~= skillLine then
        return concentration
    end
    local character = Craftwright.DB.warband[key]
    local data = character and character.professions and character.professions[profession]
    return BetterConcentration(data and data.concentration, concentration), data
end

local function SpentKnowledge(crafter)
    local spent = 0
    for _, tree in ipairs(crafter.trees or {}) do
        spent = spent + tree.spent
    end
    return spent
end

local function CompareCrafters(lhs, rhs)
    local function Rank(crafter)
        local options = crafter.options
        if not crafter.current then
            return 4
        elseif options and options.character_disabled then
            return 3
        end
        return options and options.primary_crafter and 1 or 2
    end
    if Rank(lhs) ~= Rank(rhs) then
        return Rank(lhs) < Rank(rhs)
    end
    if (lhs.skill or 0) ~= (rhs.skill or 0) then
        return (lhs.skill or 0) > (rhs.skill or 0)
    end
    if SpentKnowledge(lhs) ~= SpentKnowledge(rhs) then
        return SpentKnowledge(lhs) > SpentKnowledge(rhs)
    end
    return lhs.key < rhs.key
end

-- Everyone who has a profession, the best crafter first. Besides the saved data of
-- the profession, each has:
--     key, name, class
--     own: false for the crafters of a linked account
--     seen: whether they have logged in since we keep track
--     options, config: what Craftwright has saved about the profession as a whole, and
--         about the version of the current expansion
function Warband:GetCrafters(profession)
    local crafters = {}

    local function Add(key, class, data)
        crafters[key] = CreateFromMixins(data)
        crafters[key].key = key
        crafters[key].name = key:match('^[^-]+')
        crafters[key].class = class
        crafters[key].own = true
        return crafters[key]
    end

    for key, character in pairs(Craftwright.DB.warband) do
        local data = character.professions[profession]
        if data then
            Add(key, character.class, data).seen = true
        end
    end

    for key, character in pairs(Craftwright.DB.characters) do
        local options = character.parent_professions[profession]
        -- Craftwright does not notice when someone drops a profession, but we do.
        local dropped = Craftwright.DB.warband[key] and not crafters[key]
        if options and not dropped then
            local config = character.professions[CURRENT[profession]]
            local crafter = crafters[key] or Add(key, nil, { current = config ~= nil })
            crafter.own = IsOwn(character)
            crafter.options = options
            crafter.config = config
            crafter.concentration = BetterConcentration(crafter.concentration, FromConfig(config))
        end
    end

    local sorted = {}
    for _, crafter in pairs(crafters) do
        table.insert(sorted, crafter)
    end
    table.sort(sorted, CompareCrafters)
    return sorted
end

-- The cooldowns with at least one charge, or all of them, by name.
function Warband.GetCooldowns(crafter, onlyReady)
    local cooldowns, shared = {}, {}
    for recipeID, cooldown in pairs(crafter.cooldowns or {}) do
        local group = SHARED_COOLDOWNS[recipeID]
        if not (group and shared[group]) and (not onlyReady or Warband.GetCharges(cooldown) > 0) then
            if group then
                shared[group] = true
            end
            table.insert(cooldowns, cooldown)
        end
    end
    table.sort(cooldowns, function(lhs, rhs)
        return lhs.name < rhs.name
    end)
    return cooldowns
end

-- Characters that could learn another profession. Low level ones and those that
-- have not been around for a long time do not count.
function Warband:GetFreeSlots()
    local slots = {}
    for key, character in pairs(Craftwright.DB.warband) do
        local free = 2
        for _ in pairs(character.professions) do
            free = free - 1
        end
        local active = GetServerTime() - character.seen < 90 * DAY
        if free > 0 and active and character.level >= GetMaxLevelForPlayerExpansion() then
            table.insert(slots, { name = key:match('^[^-]+'), class = character.class, free = free })
        end
    end
    table.sort(slots, function(lhs, rhs)
        return lhs.name < rhs.name
    end)
    return slots
end

-- The names of our crafters that have not logged in since we keep track.
function Warband:GetUnseen()
    local names = {}
    for key, character in pairs(Craftwright.DB.characters) do
        if IsOwn(character) and not Craftwright.DB.warband[key] then
            table.insert(names, key:match('^[^-]+'))
        end
    end
    table.sort(names)
    return names
end

-- For characters that no longer exist. Anyone else is back with their next login.
function Warband:Forget(key)
    Craftwright.DB.warband[key] = nil
    Updated()
end
