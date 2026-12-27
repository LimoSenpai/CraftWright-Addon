local Craftwright = select(2, ...)

local LID = Craftwright.CONST.TEXT
local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

local saved = Craftwright.Utils.saved

Craftwright.MessageType = EnumUtil.MakeEnum('General', 'Whisper')

-- Split and normalize a comma separated list of strings
local function ParseStringList(list)
    if not list then
        return {}
    end

    local items = {}
    for token in string.gmatch(Craftwright.Config.SubstituteTags(list), '([^,]+)') do
        items[string.lower(token:gsub('^%s*(.-)%s*$', '%1'))] = true
    end
    return items
end

local MAX_WHISPER = 255

-- The last space that fits, but not one in the name of a link, because the game
-- refuses to send half a link. Rather after a whole sentence, if that does not
-- take more whispers.
local function FindSplit(response)
    local split = nil
    local sentenceSplit = nil
    local pos = 1
    while pos <= MAX_WHISPER do
        local space = response:find(' ', pos, true)
        if not space or space > MAX_WHISPER then
            break
        end
        local linkStart, linkEnd = response:find('|H.-|h.-|h', pos)
        if linkStart and linkStart < space then
            pos = linkEnd + 1
        else
            split = space
            pos = space + 1
            if response:find('^[.!?]', space - 1) then
                sentenceSplit = space
            end
        end
    end
    if sentenceSplit and #response - sentenceSplit <= MAX_WHISPER then
        return sentenceSplit
    end
    return split or MAX_WHISPER
end

-- Split a string on newlines, then further split each line to ensure
-- it fits in a whisper.
local function SplitResponse(raw_response)
    local result = {}
    for _, response in ipairs({ strsplit('\n', raw_response) }) do
        while #response > MAX_WHISPER do
            local split = FindSplit(response)
            table.insert(result, response:sub(1, split))
            response = response:sub(split + 1, #response)
        end
        table.insert(result, response)
    end
    return result
end
Craftwright.Utils.SplitResponse = SplitResponse

local function DelimitedHasMatchCheck(b, e, message)
    return b
        and e
        and (b == 1 or message:sub(b - 1, b - 1) == ' ' or (b > 2 and message:sub(b - 2, b - 1) == '|r'))
        and (e == #message or message:sub(e + 1, e + 1) == ' ' or message:sub(e + 1, e + 1) == '|')
end

local function PermissiveHasMatchCheck(b, e, message)
    return b and e
end

-- Support with or without caring about space delimiters so languages that don't
-- use spaces can disable the space checking.
local HasMatchCheck = DelimitedHasMatchCheck
function Craftwright.UpdateHasMatchStyle()
    if Craftwright.DB.settings.permissive_matching then
        HasMatchCheck = PermissiveHasMatchCheck
    else
        HasMatchCheck = DelimitedHasMatchCheck
    end
end

-- Given a string and a list of string tokens, return if the string
-- contains one of the tokens, delimited by spaces, start/end, or
-- the [] of an item link.]
local function HasMatch(message, tokens, secondary_keywords)
    local len = nil
    local numMatches = 0
    for token, _ in pairs(tokens) do
        local b, e = string.find(message, token)
        if HasMatchCheck(b, e, message) then
            if not len or len < #token then
                len = #token
            end
            numMatches = numMatches + 1
            if secondary_keywords then
                local secondary_tokens = ParseStringList(secondary_keywords)
                local secLen, secNum = HasMatch(message, secondary_tokens)
                numMatches = numMatches + secNum
            end
        end
    end
    return len, numMatches
end

local config = {}
local function resetConfig()
    config = {
        -- The message must match an inclusion and either a prof_keyword or an item
        exclusions = {},
        inclusions = {},
        prof_keywords = {},
        items = {},
    }
end

--[[
"characters": {
    "name-realm": {
        "professions": {
            <id>: {
                "recipes": {
                    "recipeID": {
                        "scan_state": <Craftwright.CONST.RECIPE_STATES>
                        "keywords": "<keywords>",
                        "greeting": "<greeting>",
                        "override": <true|false>
                    }
                },
                "keywords": "<keywords>",
                "greeting": "<greeting>"
            }
        }
    }

}
]]

Craftwright.Scanner = {}

Craftwright.Utils.GetOutputItems = function(recipeInfo)
    if recipeInfo.qualityItemIDs then
        -- If included, we already have the itemIDs we need.
        -- This appears to be how reagant style crafts, like
        -- gems are represented, and we get a separate itemID for
        -- each quality level. Armor pieces are not found here.
        return recipeInfo.qualityItemIDs
    else
        -- Things like recraft don't have an outputItemID, and we don't want to detect those anyway.
        local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeInfo.recipeID, false)
        if schematic.outputItemID then
            return { schematic.outputItemID }
        end
    end

    return nil
end

local RecipeCreatesEpicItem = function(recipeID)
    local recipeInfo = C_TradeSkillUI.GetRecipeInfo(recipeID)
    local items = Craftwright.Utils.GetOutputItems(recipeInfo)
    if items and #items == 1 then
        return Enum.ItemQuality.Epic == C_Item.GetItemQualityByID(items[1])
    end
    return false
end

function Craftwright.Scanner.RecipeScanningOn(profConfig, recipeConfig)
    if recipeConfig.scan_state == Craftwright.CONST.RECIPE_STATES.SCANNING_ON then
        if recipeConfig.required_concentration and profConfig.concentration then
            local concentration = Craftwright.ConcentrationData:Deserialize(profConfig.concentration)
            if concentration:GetCurrentAmount() < recipeConfig.required_concentration then
                return false, concentration:GetTimeUntil(recipeConfig.required_concentration)
            end
        end

        return true
    end

    return false
end

-- The usage of this method is *very* inefficient. On any profession
-- configuration change, we reload the whole thing. AddonUsage shows that
-- during config changes, we shoot up to #1 on memory usage of any addon.
-- Tossing a manual 'collectgarbage()' call into resetConfig() makes it so we
-- stay low at all times, but makes every button click hang for a second.
--
-- This config should change very rarely, so was more concerned with correctness
-- over efficiency, and didn't want to code special case updates for each
-- different button option.
local loadInProgress = false
local needsReload = false
function Craftwright.Scanner.LoadConfig()
    if loadInProgress then
        needsReload = true
        return
    end
    resetConfig()

    config.exclusions = ParseStringList(Craftwright.DB.settings.exclusions)
    config.inclusions = ParseStringList(Craftwright.DB.settings.inclusions)

    -- Sort professions so that when we scan for generic keyword matches, we
    -- find the local charcter first, then the primary crafter. We ignore
    -- duplicate recipes, so this gives priority to the local character, then
    -- the primary crafter, then other crafters in alphabetical order than can
    -- make the item.
    local parentProfessions = {}
    for crafter, crafterConfig in pairs(Craftwright.DB.characters) do
        for parentProfID, parentProf in pairs(crafterConfig.parent_professions) do
            if not parentProf.character_disabled then
                local professions = {}
                for profID, prof in pairs(crafterConfig.professions) do
                    if prof.parentProfID == parentProfID then
                        table.insert(professions, {
                            profID = profID,
                            profession = prof,
                        })
                    end
                end
                table.insert(parentProfessions, {
                    crafter = crafter,
                    parentProfID = parentProfID,
                    parentProfession = parentProf,
                    professions = professions,
                })
            end
        end
    end

    local playerNameWithRealm = Craftwright.GetPlayerName(true)
    table.sort(parentProfessions, function(lhs, rhs)
        if lhs.crafter == playerNameWithRealm then
            if rhs.crafter ~= playerNameWithRealm then
                return true
            end
        elseif rhs.crafter == playerNameWithRealm then
            return false
        end
        if lhs.parentProfession.primary_crafter then
            if not rhs.parentProfession.primary_crafter then
                return true
            end
        elseif rhs.parentProfession.primary_crafter then
            return false
        end
        return lhs.crafter < rhs.crafter
    end)

    local concentrationMinTime = 0
    local waitGroup = Craftwright.WaitGroup(function()
        loadInProgress = false
        if needsReload then
            -- A config change was made while we were processing the last config
            -- change. Restart.
            needsReload = false
            C_Timer.After(0, Craftwright.Scanner.LoadConfig)
            return
        end

        -- Very unlikely to matter, but if the user is logged on as they reach a
        -- concentration threshold, reload the config to scan for that recipe.
        --
        -- This can be heavy weight work with a large config, so we only do it if
        -- scanning is enabled (currently just IsResting()), so we don't lock up
        -- someone's UI in a dungeon.
        if concentrationMinTime ~= 0 then
            local function LoadIfScanning()
                if not Craftwright.Utils.IsScanningEnabled() then
                    C_Timer.After(60, LoadIfScanning)
                else
                    Craftwright.Scanner.LoadConfig()
                end
            end
            C_Timer.After(concentrationMinTime + 1, LoadIfScanning)
        end
    end)

    -- Flatten the keywords, storing the path back to their source so we can
    -- find the greeting after getting a match.
    --
    -- Convert recipeIDs to itemIDs, which is what we will find in chat message
    -- links.
    for _, entry in ipairs(parentProfessions) do
        local crafter = entry.crafter
        local parentProf = entry.parentProfession
        local parentProfID = entry.parentProfID
        local professions = entry.professions

        local keywords = parentProf.keywords
            or L(Craftwright.CONST.PROFESSION_DEFAULT_KEYWORDS[parentProfID])
        table.insert(config.prof_keywords, {
            keywords = ParseStringList(keywords),
            exclusions = ParseStringList(parentProf.exclusions or ''),
            crafter = crafter,
            parentProfID = parentProfID,
        })

        for _, pEntry in ipairs(professions) do
            local prof = pEntry.profession
            if prof.recipes then
                local profID = pEntry.profID

                local function ProcessRecipe(recipeID, recipe)
                    local scanningOn, timeToScanningOn =
                        Craftwright.Scanner.RecipeScanningOn(prof, recipe)
                    if scanningOn then
                        -- Look up the itemIDs associated with the recipe
                        local recipeInfo = C_TradeSkillUI.GetRecipeInfo(recipeID)
                        local itemIDs = Craftwright.Utils.GetOutputItems(recipeInfo)
                        if itemIDs then
                            for _, itemID in ipairs(itemIDs) do
                                if not config.items[itemID] then
                                    config.items[itemID] = {
                                        crafter = crafter,
                                        profID = profID,
                                        recipeID = recipeID,
                                    }
                                end
                            end
                        end
                    elseif
                        timeToScanningOn
                        and (concentrationMinTime == 0 or timeToScanningOn < concentrationMinTime)
                    then
                        concentrationMinTime = timeToScanningOn
                    end
                end

                local perFrame = 1000
                waitGroup:Add()
                Craftwright.TimeSlice(prof.recipes, perFrame, ProcessRecipe, function()
                    waitGroup:Done()
                end)
            end
        end
    end
    waitGroup:Close()
end

local function ParentProfessionConfig(crafterInfo)
    local crafterConfig = Craftwright.DB.characters[crafterInfo.crafter]
    local profConfig = crafterConfig.professions[crafterInfo.profID]
    return crafterConfig.parent_professions[profConfig.parentProfID]
end

local function IsScanningEnabled(crafterInfo)
    local ppConfig = ParentProfessionConfig(crafterInfo)
    return ppConfig.scanning_enabled
end

local function RecipeIdForKeywords(message, profConfig)
    local recipeConfigs = profConfig.recipes
    if not recipeConfigs then
        return nil
    end

    local len = nil
    local num = 0
    local result = nil
    for id, recipeConfig in pairs(recipeConfigs) do
        if
            Craftwright.Scanner.RecipeScanningOn(profConfig, recipeConfig) and recipeConfig.keywords
        then
            local matchLen, numMatches = HasMatch(
                message,
                ParseStringList(recipeConfig.keywords),
                recipeConfig.secondary_keywords
            )
            if matchLen then
                if
                    not len
                    or len < matchLen
                    or (len == matchLen and num < numMatches)
                    -- All else being equal, prioritize the epic spark-level craft.
                    or (num == numMatches and RecipeCreatesEpicItem(id))
                then
                    len = matchLen
                    num = numMatches
                    result = id
                end
            end
        end
    end
    return result
end

local function GetRequestID(message, crafterInfo, profConfig)
    local recipeID = crafterInfo.recipeID
    if not recipeID then
        recipeID = RecipeIdForKeywords(message, profConfig)
        if not recipeID then
            return nil
        end
    end

    local recipeInfo = C_TradeSkillUI.GetRecipeInfo(recipeID)
    if recipeInfo then
        return recipeInfo
    end

    return nil
end

-- There does not appear to be any reverse look up from itemID to whether the
-- item is crafted or not. The onyl option I've found is the reverse direction,
-- but then we'd need a mapping of every craftable item in the game to determine
-- if a given itemID is crafted. Instead, we're going to depend on the fact that
-- players don't really have easy access to item links that don't have a
-- crafting 'quality' embedded in the link itself. (We generate such links, but
-- without an addon all items clicked from a profession or the order page have a
-- quality.)
local function GetItemIDsFromQualityLinks(inputString)
    local itemIDs = nil

    local pattern = 'item:(%d+)'
    local qualityPattern = 'professions%-chaticon%-quality%-tier'
    for itemLink in string.gmatch(inputString, '(item:[%d:]+%|h%b[])') do
        local itemIDStr = itemLink:match(pattern)
        if itemIDStr then
            local itemID = tonumber(itemIDStr)
            local crafterInfo = config.items[itemID]
            if crafterInfo or string.find(itemLink, qualityPattern) then
                if not itemIDs then
                    itemIDs = {}
                end

                if crafterInfo then
                    local profConfig =
                        Craftwright.DB.characters[crafterInfo.crafter].professions[crafterInfo.profID]
                    table.insert(itemIDs, { itemID = itemID, ppID = profConfig.parentProfID })
                else
                    table.insert(itemIDs, itemID)
                end
            end
        end
    end

    return itemIDs
end

-- Return array with the front n elements removed.
local function RemoveFront(array, n)
    local result = {}
    for i = n + 1, #array, 1 do
        table.insert(result, array[i])
    end
    return result
end

local function RemoveBack(array, n)
    for _ = 1, n do
        table.remove(array)
    end
end

Craftwright.Analytics = {}

function Craftwright.Analytics.GetTimeStamp(timeEntry)
    if type(timeEntry) == 'table' then
        return timeEntry.t
    end
    return timeEntry
end

local function ClearAnalyticsForItem_(itemID, range)
    local timeout = range.seconds
    local recent = range.recent
    local items = Craftwright.DB.analytics.seen_items
    local itemInfo = items[itemID]
    local now = time()
    for i, timeInfo in ipairs(itemInfo.times) do
        if Craftwright.Analytics.GetTimeStamp(timeInfo) + timeout > now then
            if recent then
                local count = #itemInfo.times - i + 1
                if count == 0 then
                    -- Don't need to refresh the display
                    return false
                end

                RemoveBack(itemInfo.times, count)
            else
                local count = i - 1
                if count == 0 then
                    -- Don't need to refresh the display
                    return false
                end

                itemInfo.times = RemoveFront(itemInfo.times, i - 1)
            end
            if #itemInfo.times == 0 then
                items[itemID] = nil
            end
            return true
        end
    end
    if not recent then
        items[itemID] = nil
        return true
    end
end

-- Remove entries older than timeout for the given itemID. If itemID is nil,
-- apply to all itemIDs.
function Craftwright.Analytics:ClearAnalyticsForItem(itemID, range)
    local timeout = range.seconds

    local items = Craftwright.DB.analytics.seen_items
    if timeout == nil then
        if itemID == nil then
            items = {}
        else
            items[itemID] = nil
        end
        return true
    end

    if itemID then
        return ClearAnalyticsForItem_(itemID, range)
    end

    local result = false
    for itemID, itemInfo in pairs(items) do
        if ClearAnalyticsForItem_(itemID, range) then
            result = true
        end
    end
    return result
end

-- If the same customer requests the same item repeatedly, that indicates a
-- supply gap in the market, so we try to track and highlight it. Duplicate
-- requests within 15 seconds are ignored completely - they're just impatient.
-- For an hour after their first request, if they keep requesting the same
-- thing, we count them.
local ANALYTICS_IGNORE_DUPLICATE_INTERVAL = 15
local ANALYTICS_RESET_DUPLICATE_INTERVAL = 3600

local function CleanRecentAnalytics()
    if not Craftwright.DB.analytics.seen_items then
        return
    end

    local timeout = ANALYTICS_RESET_DUPLICATE_INTERVAL
    local now = time()
    for _, itemInfo in pairs(Craftwright.DB.analytics.seen_items) do
        for i, timeInfo in ipairs(itemInfo.times) do
            if type(timeInfo) == 'table' and timeInfo.t + timeout < now then
                if timeInfo.c ~= nil then
                    -- Save the count, but erase the customer to save some space.
                    timeInfo['customer'] = nil
                else
                    -- No duplicates from this customer, so replace the dictionary with the raw time.
                    itemInfo.times[i] = timeInfo.t
                end
            end
        end
    end

    -- On login and every hour after that, clean up any recent records to save space.
    C_Timer.After(timeout, CleanRecentAnalytics)
end

local function AddTimeToAnalytics(customer, item)
    -- For recent requests, we track the customer, allowing us to detect
    -- duplicate requests for the same item from the same person. This helps us
    -- find items that are difficult to get crafted, which might indicate a good
    -- item to invest in learning to craft.
    local times = item.times

    --  Track repeat requests for up to an hour. This aligns with our 'peak per
    --  hour', so duplicate requests don't artificially inflate the peak requests.
    local timeout = ANALYTICS_RESET_DUPLICATE_INTERVAL
    local now = time()
    for i = #times, 1, -1 do
        local entry = times[i]
        if type(entry) == 'table' then
            if entry.t + ANALYTICS_IGNORE_DUPLICATE_INTERVAL > now then
                -- Ignore it. Same customer spamming a request before they had a chance to get any replies.
                Craftwright.Utils.printTable('Ignoring very recent request', true)
                return
            end

            if entry.t + timeout < now then
                Craftwright.Utils.printTable('Starting a new bucket', true)
                break
            end

            if entry.customer == customer then
                entry.c = (entry.c or 1) + 1
                Craftwright.Utils.printTable('Incrementing bucket', entry)
                CraftwrightCraftingOrderPage:UpdateAnalytics()
                return
            end
        else
            -- After an hour, a garbage collector converts entries from
            -- dictionaries to values if they don't contain a duplicate request
            -- count, so hitting a non-dictionary value means we are done
            -- looking for recent orders.
            break
        end
    end
    table.insert(item.times, { t = time(), customer = customer })

    CraftwrightCraftingOrderPage:UpdateAnalytics()
end

local function AddItemToAnalytics(customer, itemID, parentProfID)
    if not Craftwright.DB.analytics.enabled then
        return
    end

    local seen = saved(Craftwright.DB.analytics, 'seen_items', {})
    local item = saved(seen, itemID, { times = {}, ppID = parentProfID })
    AddTimeToAnalytics(customer, item)
    if not item.ppID then
        item.ppID = parentProfID
    end
end

local function AddMessageToAnalytics(customer, message)
    if not Craftwright.DB.analytics.enabled then
        return
    end

    local itemIDs = GetItemIDsFromQualityLinks(message)
    if not itemIDs then
        return
    end

    local seen = saved(Craftwright.DB.analytics, 'seen_items', {})
    for _, itemID in ipairs(itemIDs) do
        if type(itemID) == 'table' then
            AddItemToAnalytics(customer, itemID.itemID, itemID.ppID)
        else
            local item = saved(seen, itemID, { times = {} })
            AddTimeToAnalytics(customer, item)
        end
    end
end

-- Because we can't reverse look up from item link to crafting profession, we do
-- the translation when a profession is opened scan any saved items and see if
-- they are related to this profession.
local function UpdateAnalyticsProfIDs(parentProfID)
    if not Craftwright.DB.analytics.enabled then
        return
    end

    if not Craftwright.DB.analytics.seen_items then
        return
    end

    local ppInfo = C_TradeSkillUI.GetBaseProfessionInfo()

    local itemIDs = nil
    for itemID, itemInfo in pairs(Craftwright.DB.analytics.seen_items) do
        if not itemInfo.ppID then
            if not itemIDs then
                itemIDs = {}
                -- On the first analytics item without profession info, grab the
                -- full list, convert it to all itemIDs created by the
                -- profession, then check if we have a match.
                local recipes = C_TradeSkillUI.GetAllRecipeIDs()
                for _, id in pairs(recipes) do
                    local recipeInfo = C_TradeSkillUI.GetRecipeInfo(id)
                    local recipeItemIDs = Craftwright.Utils.GetOutputItems(recipeInfo)
                    if recipeItemIDs then
                        for _, itemID in ipairs(recipeItemIDs) do
                            itemIDs[itemID] = true
                        end
                    end
                end
            end

            if itemIDs[itemID] then
                itemInfo.ppID = ppInfo.professionID
            end
        end
    end
end
Craftwright.Events:Register('TRADESKILL_OPENED', function()
    local ppInfo = C_TradeSkillUI.GetBaseProfessionInfo()
    Craftwright.DoOnceForTag(ppInfo.professionID, UpdateAnalyticsProfIDs)
end)

-- How many they want of each linked item: '2x [Ring]', 'x2 [Ring]', '2 [Ring]' or
-- '[Ring] x2'. Returns { [itemID] = count } for those who want more than one.
local MAX_QUANTITY = 20 -- A bare number above this is more likely an item level or such.
local TIMES = { '[xX]', '\195\151' } -- The letter, and the multiplication sign

local function ToCount(digits)
    local count = tonumber(digits)
    return count and count >= 2 and count <= MAX_QUANTITY and count or nil
end

local function CountBefore(text)
    for _, times in ipairs(TIMES) do
        local digits = text:match('%f[%w](%d+)%s*' .. times .. '%s*$') or text:match('%f[%w]' .. times .. '%s*(%d+)%s*$')
        if digits then
            return ToCount(digits)
        end
    end
    -- A number on its own, not part of 'q5', '+5' or '1-2'.
    local digits = text:match('^%s*(%d+)%s+$') or text:match('[%s:,](%d+)%s+$')
        or text:match('%f[%w](%d+)%s+of%s*$')
    return digits and ToCount(digits)
end

-- isLast: no other item follows, so '2x' can only mean the one before it.
local function CountAfter(text, isLast)
    for _, times in ipairs(TIMES) do
        local digits = text:match('^%s*' .. times .. '%s*(%d+)%f[%W]')
            or (isLast and text:match('^%s*(%d+)%s*' .. times .. '%f[%W]'))
        if digits then
            return ToCount(digits)
        end
    end
end

function Craftwright.Scanner.GetQuantities(message)
    local ids = {}
    -- Put a mark in place of each link, so that the digits and names inside don't count.
    -- The matcher gives us the message in lower case, so take both.
    local text = message:gsub('|[Hh]item:(%d+)[^|]*|h%[.-%]|h', function(itemID)
        table.insert(ids, tonumber(itemID))
        return '\1'
    end)
    text = text:gsub('|[Cc]%x%x%x%x%x%x%x%x', ''):gsub('|[Cc][Nn][^:|]*:', ''):gsub('|[Rr]', '')

    local parts = {} -- The text around the links
    for part in (text .. '\1'):gmatch('([^\1]*)\1') do
        table.insert(parts, part)
    end

    local quantities = {}
    local takenByPrevious = false
    for i, itemID in ipairs(ids) do
        local before = not takenByPrevious and CountBefore(parts[i]) or nil
        local after = not before and CountAfter(parts[i + 1], i == #ids) or nil
        takenByPrevious = after ~= nil
        quantities[itemID] = before or after
    end
    return quantities
end

-- Returns the crafterInfo, itemID and recipeInfo of the match. If the message
-- links more items that we can craft, a list with the same for each of them
-- follows.
local function GetCrafterForMessage(customer, message, overrides)
    message = string.lower(message)

    if not overrides or not overrides.forceCrafterInfo then
        if HasMatch(message, config.exclusions) then
            return nil
        end

        if not HasMatch(message, config.inclusions) then
            return nil
        end

        if not CraftwrightComm.applying_remote_state then
            -- Don't add to analytics based on proxied orders. The 'now' might
            -- be slightly off because of the messaging. We don't want that to
            -- create duplicates if both characters see the same message at the
            -- same time. Instead, analytics can be separately sync'ed between
            -- accounts, with a merge of timestamps to avoid creating
            -- duplicates.

            -- We originally piggy backed on the matching below for analytics, but
            -- analytics supports multiple items in a request while the matching
            -- below does not.
            AddMessageToAnalytics(customer, message)
        end
    end

    -- Determine the profession via the item links or keywords in the message. A
    -- message can link several items, and each one that we can craft counts.
    local itemFound = false
    local first = nil
    local others = nil
    local seenRecipes = {}
    local quantities = Craftwright.Scanner.GetQuantities(message)
    for itemIDStr in string.gmatch(message, 'item:(%d+):') do
        itemFound = true
        local itemID = tonumber(itemIDStr)
        local crafterInfo = config.items[itemID]
        if crafterInfo then
            local profConfig =
                Craftwright.DB.characters[crafterInfo.crafter].professions[crafterInfo.profID]
            -- Each quality of an item has its own ID, but they are one order.
            if IsScanningEnabled(crafterInfo) and not seenRecipes[crafterInfo.recipeID] then
                seenRecipes[crafterInfo.recipeID] = true
                local match = {
                    crafterInfo = crafterInfo,
                    itemID = itemID,
                    recipeInfo = GetRequestID(message, crafterInfo, profConfig),
                    quantity = quantities[itemID],
                }
                if not first then
                    first = match
                else
                    others = others or {}
                    table.insert(others, match)
                end
            end
        end
    end

    if first then
        return first.crafterInfo, first.itemID, first.recipeInfo, others, first.quantity
    end

    if itemFound and (not overrides or not overrides.forceCrafterInfo) then
        return nil
    end

    local bestMatch = nil

    local function FindBestCrafter(crafterInfo)
        -- For profession keywords, we store the parent profession ID,
        -- and need to determine which expansion's profession we should
        -- report. We check the sub-configurations for a recipe match, and if
        -- not found, return the largest profession ID, which presumable refers
        -- to the latest expansion.
        local crafterConfig = Craftwright.DB.characters[crafterInfo.crafter]
        local ppConfig = crafterConfig.parent_professions[crafterInfo.parentProfID]
        if ppConfig.scanning_enabled then
            local maxProfID = 0
            for pID, pConfig in pairs(crafterConfig.professions) do
                if pConfig.parentProfID == crafterInfo.parentProfID then
                    local recipeInfo = GetRequestID(message, crafterInfo, pConfig)
                    if recipeInfo then
                        return { crafter = crafterInfo.crafter, profID = pID }, nil, recipeInfo
                    end

                    if pID > maxProfID then
                        maxProfID = pID
                    end
                end
            end

            local profID = maxProfID
            if profID ~= nil and not bestMatch then
                bestMatch = { crafter = crafterInfo.crafter, profID = profID }
            end -- Keep looking for other crafters with keywords that match something specific.
        end
    end

    for _, crafterInfo in ipairs(config.prof_keywords) do
        if
            HasMatch(message, crafterInfo.keywords)
            and not HasMatch(message, crafterInfo.exclusions)
        then
            local crafterInfo, itemID, recipeInfo = FindBestCrafter(crafterInfo)
            if crafterInfo then
                return crafterInfo, itemID, recipeInfo
            end
        end
    end

    if not bestMatch and overrides and overrides.forceCrafterInfo then
        local crafterInfo, itemID, recipeInfo = FindBestCrafter(overrides.forceCrafterInfo)
        if crafterInfo then
            return crafterInfo, itemID, recipeInfo
        end
    end

    return bestMatch
end

-- Joins sentences, and leaves out those that were already said.
local function MakeGreetingBuilder()
    local sentences = {}
    local said = {}

    local function Greeting(text, context)
        if not text or text == '' then
            return
        end
        -- Start by substituting tags, then substitute context. This allows tags
        -- to include context.
        text = Craftwright.Utils.FString(Craftwright.Config.SubstituteTags(text), context)
        if text ~= '' and not said[text] then
            said[text] = true
            table.insert(sentences, text)
        end
    end

    local function FinalGreeting()
        return table.concat(sentences, ' ')
    end

    return Greeting, FinalGreeting
end

Craftwright.OrderToCustomerInfo = function(order)
    local customers = Craftwright.DB.customers
    if not customers then
        return nil
    end
    return customers[order.customerName]
end

Craftwright.OrderToResponse = function(order)
    local customers = Craftwright.DB.customers
    return customers[order.customerName].responses[order.responseID]
end

Craftwright.OrderToLiveCustomerInfo = function(order, default)
    local customers = saved(Craftwright.LIVE, 'customers', default and {})
    if not customers then
        return nil
    end
    return saved(customers, order.customerName, default and {})
end

Craftwright.OrderToLiveResponses = function(order, default)
    local customerInfo = Craftwright.OrderToLiveCustomerInfo(order, default)
    if not customerInfo then
        return nil
    end
    return saved(customerInfo, 'responses', default and {})
end

Craftwright.OrderToLiveResponse = function(order, default)
    local responses = Craftwright.OrderToLiveResponses(order, default)
    if not responses then
        return nil
    end
    return saved(responses, order.responseID, default and {})
end

Craftwright.OrderToOrderID = function(order)
    return order.customerName .. '-' .. order.responseID
end

Craftwright.GetUnitName = function(unit, forceRealm)
    if Craftwright.State.realmID or forceRealm then
        local realm = Craftwright.Utils.ShortenRealmName(GetRealmName())
        return unit .. '-' .. realm
    end
    return unit
end

Craftwright.GetPlayerName = function(forceRealm)
    return Craftwright.GetUnitName(UnitName('player'), forceRealm)
end

local function ShortenedRealmForDisplay(name)
    local dash = string.find(name, '-')
    if dash then
        return name:sub(1, dash + 3)
    end
    return name
end

Craftwright.NameAndRealmToName = function(name, forDisplay)
    if Craftwright.State.realmID then
        if forDisplay then
            return ShortenedRealmForDisplay(name)
        end
        return name -- On cross-realm servers, never remove realm names.
    end
    return name:match('^([^-]+)')
end

Craftwright.ColorizePlayerName = function(name, guid)
    name = Craftwright.NameAndRealmToName(name)
    local _, class = GetPlayerInfoByGUID(guid)
    local cc = RAID_CLASS_COLORS[class]
    if cc then
        return cc:WrapTextInColorCode(name)
    end
    return name
end

local GetCrafterNameColor = function(name)
    if name ~= Craftwright.GetPlayerName() and name ~= Craftwright.GetPlayerName(true) then
        return CreateColor(1, 1, 1, 1)
    end
    return CreateColor(0, 1, 0, 1)
end

Craftwright.GetCrafterNameColor = function(name)
    return GetCrafterNameColor(name)
end

Craftwright.ColorizeCrafterName = function(name)
    local color = GetCrafterNameColor(name)
    return color:WrapTextInColorCode(Craftwright.NameAndRealmToName(name, true))
end

-- With the whole realm name. We store it without spaces, and the game only tells us the
-- proper name of the realm we are on, so other connected realms stay as they are stored.
Craftwright.ColorizeFullCrafterName = function(name)
    local character, realm = name:match('^([^-]+)-(.+)$')
    local text = name
    if realm and realm == Craftwright.Utils.ShortenRealmName(GetRealmName()) then
        text = character .. '-' .. GetRealmName()
    end
    return GetCrafterNameColor(name):WrapTextInColorCode(text)
end

local lastChatFrameMessages = {}
local lastChatFrameIndex = 0 -- Incremented to 1 before use
local CHAT_FRAME_BUFFER_SIZE = 10

local function MakeChatHistoryEntry(customer)
    -- We've hacked together the ChatFrame and the CHAT_MSG_ events, but they
    -- are not guaranteed to line up with eachother because we depend on the
    -- message appearing on ChatFrame1 but it could appear on any (or no) chat
    -- frame. We listen to all channels even if they aren't displayed in any
    -- window. If we didn't see the message in a window, then we won't have any
    -- history on it, so we return the raw text without the nice formatting from
    -- the chat window.

    -- You can test this out by leaving 'Say' chat, then saying an order for
    -- yourself.
    local function DoIt(index)
        local lastChatFrameMessage = lastChatFrameMessages[index]
        if string.find(lastChatFrameMessage.message, Craftwright.NameAndRealmToName(customer)) then
            return {
                message = lastChatFrameMessage.message,
                args = lastChatFrameMessage.args,
            }
        end
        return nil
    end

    -- We add entries to the circular buffer in increasing order, so start at
    -- the last added entry and work our way backwards to find the customer's
    -- message with formatting.
    if lastChatFrameIndex then
        for i = lastChatFrameIndex, 1, -1 do
            local result = DoIt(i)
            if result then
                return result
            end
        end

        for i = 2, lastChatFrameIndex - 1, 1 do
            local result = DoIt(i)
            if result then
                return result
            end
        end
    end

    return nil
end

local function MakeChatHistoryEntryDefault(customer, message)
    local found = MakeChatHistoryEntry(customer)
    if found then
        return found
    end
    return {
        message = message,
        args = nil,
    }
end

local function GetGreeting(tag)
    -- We support configured or internationalized greetings. They use the
    -- same naming pattern, so we can look them up by tag.
    local greeting = Craftwright.DB.settings.greeting
    if not greeting then
        return L(LID[tag])
    end
    return greeting[tag] or L(LID[tag])
end

Craftwright.Utils.GetGreeting = GetGreeting

local function GetProfessionLink(profInfo)
    local spellSkillIndex = C_SpellBook.GetSkillLineIndexByID(profInfo.parentProfessionID)
    if not spellSkillIndex then
        return profInfo.parentProfessionName -- They no longer have it
    end
    local skillLineInfo = C_SpellBook.GetSpellBookSkillLineInfo(spellSkillIndex)
    local offset = skillLineInfo.itemIndexOffset
    local skillSpellID =
        select(2, C_SpellBook.GetSpellBookItemType(offset + 1, Enum.SpellBookSpellBank.Player))
    return C_Spell.GetSpellTradeSkillLink(skillSpellID)
end

-- Builds one greeting for all crafts that a customer asked for. Computes
-- alt_craft based on the *current* logged-in character so the message stays
-- accurate when the player logs into the crafter character after the
-- notification was created.
-- crafts: a list of { crafter (full name), profID, itemID, itemLink, recipeID,
--         greeting (replaces the saved one of the recipe, to preview another) }
local function BuildGreetingForCrafts(crafts)
    local infos = {}
    for _, craft in ipairs(crafts) do
        local profInfo = C_TradeSkillUI.GetProfessionInfoBySkillLineID(craft.profID)
        local profConfig = Craftwright.DB.characters[craft.crafter].professions[craft.profID]
        local recipeConfig = craft.recipeID and profConfig.recipes[craft.recipeID] or nil
        local crafter = Craftwright.NameAndRealmToName(craft.crafter)
        table.insert(infos, {
            craft = craft,
            crafter = crafter,
            alt_craft = crafter ~= Craftwright.GetPlayerName(),
            profInfo = profInfo,
            profConfig = profConfig,
            recipeConfig = recipeConfig,
            item = craft.itemLink
                or (craft.itemID and select(2, C_Item.GetItemInfo(craft.itemID)))
                or L(LID.GREETING_LINK_BACKUP),
            omit_general = profConfig.omit_general or (recipeConfig and recipeConfig.omit_general),
        })
    end

    -- Names the items of all infos that the filter accepts.
    local function MakeContext(info, filter)
        local items = {}
        for _, other in ipairs(infos) do
            if other == info or (filter and other.craft.itemID and filter(other)) then
                table.insert(items, other.item)
            end
        end
        local profName = info.profInfo.parentProfessionName
        return {
            crafter = info.crafter,
            item = table.concat(items, ', '),
            profession = profName,
            profession_link = info.alt_craft and profName or GetProfessionLink(info.profInfo),
        }
    end

    local function GetGeneralGreeting(info)
        if info.alt_craft then
            return GetGreeting(info.craft.itemID and 'GREETING_ALT_CAN_CRAFT_ITEM' or 'GREETING_ALT_HAS_PROF')
        end
        return GetGreeting(info.craft.itemID and 'GREETING_I_CAN_CRAFT_ITEM' or 'GREETING_I_HAVE_PROF')
    end

    -- 'I have Blacksmithing' says nothing new next to an item made with it.
    local function IsCoveredByItem(info)
        if info.craft.itemID then
            return false
        end
        for _, other in ipairs(infos) do
            if
                other.craft.itemID
                and other.crafter == info.crafter
                and other.profInfo.parentProfessionID == info.profInfo.parentProfessionID
            then
                return true
            end
        end
        return false
    end

    local Greeting, FinalGreeting = MakeGreetingBuilder()

    -- One sentence for all items of the same crafter.
    local crafterDone = {}
    for _, info in ipairs(infos) do
        if not info.omit_general then
            if not info.craft.itemID then
                if not IsCoveredByItem(info) then
                    Greeting(GetGeneralGreeting(info), MakeContext(info))
                end
            elseif not crafterDone[info.crafter] then
                crafterDone[info.crafter] = true
                Greeting(
                    GetGeneralGreeting(info),
                    MakeContext(info, function(other)
                        return other.crafter == info.crafter and not other.omit_general
                    end)
                )
            end
        end
    end

    if Craftwright.State.isBusy then
        Greeting(GetGreeting('GREETING_BUSY'), MakeContext(infos[1]))
    end

    for _, info in ipairs(infos) do
        local function AddGeneralGreeting(context)
            if info.omit_general then
                local General, FinalGeneral = MakeGreetingBuilder()
                General(GetGeneralGreeting(info), context)
                context.general_greeting = FinalGeneral()
            end
            return context
        end

        if not info.recipeConfig or not info.recipeConfig.omit_profession then
            Greeting(
                info.profConfig.greeting,
                AddGeneralGreeting(MakeContext(info, function(other)
                    return other.crafter == info.crafter
                        and other.craft.profID == info.craft.profID
                        and not (other.recipeConfig and other.recipeConfig.omit_profession)
                end))
            )
        end

        if info.recipeConfig then
            Greeting(
                info.craft.greeting or info.recipeConfig.greeting,
                AddGeneralGreeting(MakeContext(info))
            )
        end
    end

    local any_alt_craft = false
    for _, info in ipairs(infos) do
        if info.alt_craft then
            any_alt_craft = true
            Greeting(GetGreeting('GREETING_ALT_SUFFIX'), MakeContext(info))
        end
    end

    -- Always the end of the reply, and only once.
    Greeting(GetGreeting('GREETING_TIP'), MakeContext(infos[1]))

    return FinalGreeting(), any_alt_craft
end

local function BuildRawGreeting(crafterFullName, profID, itemID, itemLink, recipeID, itemGreeting)
    return BuildGreetingForCrafts({
        {
            crafter = crafterFullName,
            profID = profID,
            itemID = itemID,
            itemLink = itemLink,
            recipeID = recipeID,
            greeting = itemGreeting,
        },
    })
end
Craftwright.Utils.BuildGreeting = BuildRawGreeting

-- If the player has logged into the crafter character since the notification
-- was saved, the stored message may say "my alt X can craft this" even though
-- we are now playing X. Rebuild it so it uses the first-person greeting.
Craftwright.RebuildResponseMessage = function(order)
    local response = Craftwright.OrderToResponse(order)
    if not response or response.greeting_sent or not response.crafterFullName then
        return
    end
    local crafter = Craftwright.NameAndRealmToName(response.crafterFullName)
    local currentAltCraft = crafter ~= Craftwright.GetPlayerName()
    if currentAltCraft == response.alt_craft then
        return
    end
    local greeting, newAltCraft =
        BuildRawGreeting(response.crafterFullName, response.professionID, response.itemID, nil, response.recipeID)
    response.message = SplitResponse(greeting)
    response.alt_craft = newAltCraft
end

-- The orders of a customer that we did not reply to yet, in the order in which
-- they asked for them.
local function GetOpenOrders(customer)
    local orders = {}
    for _, order in pairs(Craftwright.DB.listed_orders) do
        if order.customerName == customer then
            local response = Craftwright.OrderToResponse(order)
            if response and response.crafterFullName and not response.greeting_sent then
                table.insert(orders, order)
            end
        end
    end
    table.sort(orders, function(lhs, rhs)
        local l, r = Craftwright.OrderToResponse(lhs), Craftwright.OrderToResponse(rhs)
        if l.time ~= r.time then
            return l.time < r.time
        end
        if (l.position or 1) ~= (r.position or 1) then
            return (l.position or 1) < (r.position or 1)
        end
        return lhs.responseID < rhs.responseID
    end)
    return orders
end

-- The whispers to send for an order, and the orders they are about. Everything
-- the customer still waits for goes into one reply, so we don't spam them.
function Craftwright.GetReply(order)
    local orders = GetOpenOrders(order.customerName)
    if #orders < 2 then
        Craftwright.RebuildResponseMessage(order)
        return Craftwright.OrderToResponse(order).message, { order }
    end

    local crafts = {}
    for _, open in ipairs(orders) do
        local response = Craftwright.OrderToResponse(open)
        table.insert(crafts, {
            crafter = response.crafterFullName,
            profID = response.professionID,
            itemID = response.itemID,
            recipeID = response.recipeID,
        })
    end
    return SplitResponse((BuildGreetingForCrafts(crafts))), orders
end

local function GetResponseID(crafterInfo, recipeInfo)
    return recipeInfo and recipeInfo.recipeID or crafterInfo.profID
end

-- request: shared by all orders from one message, so that what belongs to the
-- message, like the banner, happens only once.
--   positions:            responseID -> which item of the message it is
--   openOrders:           how many orders our reply to the customer will cover
--   recorded:             the message is in the chat history
--   alerted, soundPlayed: the player was told about it
local function handleResponse(message, customer, crafterInfo, itemID, recipeInfo, item, overrides, request)
    -- At this point, we have everything we need to generate a response to the message.
    local itemLink = item and item:GetItemLink() or nil

    -- TODO - Want to make the item look 5*, but this doesn't send through chat.
    --if itemLink then
    --local tier5 = Professions.GetChatIconMarkupForQuality(5, true, 0);
    --itemLink = itemLink .. " " .. tier5;
    --end

    -- We keep a history of our customers to avoid spamming the same person repeatedly.
    local customerInfo = Craftwright.DB.customers[customer]

    -- Be as specific as possible about what we're responding to.
    local profID = crafterInfo.profID
    local recipeID = recipeInfo and recipeInfo.recipeID
    local responseID = GetResponseID(crafterInfo, recipeInfo)

    local responses = saved(customerInfo, 'responses', {})
    local response = saved(responses, responseID, {})
    local firstInteraction = not next(response)
    local quantity = request.quantities[responseID]
    -- A later message without a number does not take it back once we have replied.
    if quantity or not response.greeting_sent then
        response.quantity = quantity
    end
    if response.greeting_sent then
        -- We already messaged the customer about this craft
        if quantity then
            CraftwrightCraftingOrderPage:ShowGeneric() -- The list shows how many.
        end
        return
    end

    local profInfo = C_TradeSkillUI.GetProfessionInfoBySkillLineID(profID)
    local profConfig = Craftwright.DB.characters[crafterInfo.crafter].professions[profID]

    local crafter = Craftwright.NameAndRealmToName(crafterInfo.crafter)
    local greeting, alt_craft = BuildRawGreeting(crafterInfo.crafter, profID, itemID, itemLink, recipeID)

    response.message = SplitResponse(greeting)
    local chat_history = saved(customerInfo, 'chat_history', {})
    local isFirstOfMessage = not request.recorded
    if isFirstOfMessage then
        request.recorded = true
        table.insert(chat_history, MakeChatHistoryEntryDefault(customer, message))
    end

    -- Save the request at higher granularities as well so that we don't
    -- respond to someone a second time for something more generic. E.g. we
    -- responded to 'lf bs <item>', they didn't take the offer, then they
    -- requested 'lf bs'. We don't want to message that person again after
    -- they rejected us offering the exact item they wanted.
    if not responses[profID] then
        responses[profID] = response
        local children = saved(response, 'less_granular', {})
        table.insert(children, profID)
    end

    local now = time()

    local customerStartedInteraction = overrides and overrides.customerStartedInteraction

    response.crafterName = crafter
    response.crafterFullName = crafterInfo.crafter
    response.alt_craft = alt_craft
    response.professionID = profID
    response.parentProfID = profInfo.parentProfessionID
    response.professionName = profInfo.parentProfessionName
    response.itemID = itemID
    response.recipeID = recipeID
    response.time = now
    response.position = request.positions[responseID]
    response.responseID = responseID
    response.greeting_sent = customerStartedInteraction
    if customerStartedInteraction then
        response.customer_answered = true
    end

    if firstInteraction then
        local order = {
            customerName = customer,
            responseID = responseID,
        }
        Craftwright.DB.listed_orders[Craftwright.OrderToOrderID(order)] = order
        Craftwright.History:Record(order)

        local ppConfig = ParentProfessionConfig(crafterInfo)

        local isAlertFiltered = (
            ppConfig.local_alerts_only and Craftwright.GetPlayerName(true) ~= crafterInfo.crafter
        )
        if ppConfig.visual_alert_enabled and not isAlertFiltered and not request.alerted then
            request.alerted = true
            Craftwright.State.activeOrder = order

            FlashClientIcon()

            if not customerStartedInteraction then
                -- The reply covers the other open orders of the customer as well.
                local more = request.openOrders > 1 and ' +' .. (request.openOrders - 1) or ''
                CraftwrightScannerMenu:TriggerAlert(
                    string.format(
                        '%s\n%s%s (%s)',
                        Craftwright.ColorizePlayerName(customer, customerInfo.guid),
                        itemLink and (response.quantity and response.quantity .. 'x ' or '')
                                .. Craftwright.AddSparkMark(recipeID, itemLink)
                            or Craftwright.Utils.ColorizeProfessionName(
                                profInfo.parentProfessionID,
                                profInfo.parentProfessionName
                            ),
                        more,
                        Craftwright.ColorizeCrafterName(crafter)
                    ),
                    order
                )

                if not CraftwrightCraftingOrderPage:IsShown() then
                    CraftwrightScannerMenu:TriggerPulseLock('scanned')
                end
            end
        end

        if ppConfig.sound_alert_enabled and not isAlertFiltered and not request.soundPlayed then
            request.soundPlayed = true
            Craftwright.Utils.PlayAlertSound(Craftwright.Utils.GetSetting('ping_sound'))
        end

        CraftwrightCraftingOrderPage:ShowGeneric()
    end

    -- The other account finds all the orders in the message by itself.
    if isFirstOfMessage then
        CraftwrightComm:ShareCustomerOrder(
            message,
            customer,
            customerInfo.guid,
            chat_history[#chat_history]
        )
    end
end

local function HandleMatch(message, customer, crafterInfo, itemID, recipeInfo, overrides, request)
    if itemID or recipeInfo then
        if not itemID then
            -- We didn't find an item in the message, but if the message
            -- matched an item by keyword, we can still find it.
            local itemIDs = Craftwright.Utils.GetOutputItems(recipeInfo)
            itemID = itemIDs and itemIDs[1]
        end

        if itemID then
            local item = Item:CreateFromItemID(itemID)
            item:ContinueOnItemLoad(function()
                handleResponse(message, customer, crafterInfo, itemID, recipeInfo, item, overrides, request)
            end)
            return
        end
    end

    handleResponse(message, customer, crafterInfo, itemID, recipeInfo, nil, overrides, request)
end

function Craftwright.OnMessage(event, message, customer, customerGuid, overrides)
    if not message or not customer then
        return false
    end

    local ignored = Craftwright.DB.settings.ignored and Craftwright.DB.settings.ignored[customer]
    if ignored then
        return false
    end

    local customerInfo = Craftwright.DB.customers[customer]

    if event == 'CHAT_MSG_WHISPER_INFORM' then
        if customerInfo then
            customerInfo.last_whisper = time()
            local chat_history = saved(customerInfo, 'chat_history', {})
            table.insert(chat_history, MakeChatHistoryEntryDefault(customer, message))
        end
        return false
    end

    if event == 'CHAT_MSG_WHISPER' then
        if customerInfo then
            customerInfo.last_whisper = time()
            customerInfo.has_whispered = true
            local chat_history = saved(customerInfo, 'chat_history', {})
            table.insert(chat_history, MakeChatHistoryEntryDefault(customer, message))

            for _, response in pairs(customerInfo.responses) do
                if response.greeting_sent then
                    response.customer_answered = true
                end
            end
            CraftwrightCraftingOrderPage:ShowGeneric()
            FlashClientIcon()
            return false
        end
        if not overrides then
            overrides = {}
        end

        -- If they are whispering us about a craft, we want to match it and get
        -- it in our table so we can keep track of them, but we don't need a big
        -- alert. We'll still flash the client icon so you know to tab back in.
        overrides.customerStartedInteraction = true
    end

    local crafterInfo, itemID, recipeInfo, others, quantity =
        GetCrafterForMessage(customer, message, overrides)
    if not crafterInfo then
        -- Not a request, but it may be someone we talked to earlier.
        if event == 'CHAT_MSG_WHISPER' and Craftwright.RestorePastCustomer(customer) then
            return Craftwright.OnMessage(event, message, customer, customerGuid)
        end
        return false
    end

    local customerInfo = saved(Craftwright.DB.customers, customer, {})
    customerInfo.guid = customerGuid
    if event == 'CHAT_MSG_WHISPER' then
        customerInfo.last_whisper = time()
        customerInfo.has_whispered = true
    end
    Craftwright.ForgetPastCustomer(customer) -- Their new order counts now.

    local request = { positions = {}, openOrders = 0, quantities = {} }
    local open = {}
    for _, order in ipairs(GetOpenOrders(customer)) do
        open[order.responseID] = true
    end
    local function AddToRequest(position, crafterInfo, recipeInfo, quantity)
        local responseID = GetResponseID(crafterInfo, recipeInfo)
        request.quantities[responseID] = quantity
        local response = customerInfo.responses and customerInfo.responses[responseID]
        request.positions[responseID] = position
        if not response or not response.greeting_sent then
            open[responseID] = true
        end
    end
    AddToRequest(1, crafterInfo, recipeInfo, quantity)
    for i, match in ipairs(others or {}) do
        AddToRequest(i + 1, match.crafterInfo, match.recipeInfo, match.quantity)
    end
    for _ in pairs(open) do
        request.openOrders = request.openOrders + 1
    end

    HandleMatch(message, customer, crafterInfo, itemID, recipeInfo, overrides, request)
    for _, match in ipairs(others or {}) do
        HandleMatch(
            message,
            customer,
            match.crafterInfo,
            match.itemID,
            match.recipeInfo,
            overrides,
            request
        )
    end

    return false
end

local function OnMessage_(self, event, ...)
    local message, customer = ...

    if issecretvalue(message) then return end

    local customerGuid = select(12, ...)
    Craftwright.OnMessage(event, message, customer, customerGuid)
end

local frame = CreateFrame('frame')

-- Can't unhook, so we disable it without the table allocation at least.
local registered = false
local disableHook = false

local function InsertChatFrame(message, args)
    if #lastChatFrameMessages < CHAT_FRAME_BUFFER_SIZE then
        table.insert(lastChatFrameMessages, {})
    end
    lastChatFrameIndex = lastChatFrameIndex % CHAT_FRAME_BUFFER_SIZE + 1 -- Wow this looks weird. Thanks Lua 1-basedness
    local currentChatFrame = lastChatFrameMessages[lastChatFrameIndex]

    currentChatFrame.message = message
    currentChatFrame.args = args
end
local function CaptureChatMessage(chatFrame, message, ...)
    if disableHook then
        return
    end

    -- For Prat integration, we grab the historyBuffer value, which has
    -- the timestamp separately added. 'message' does not include it.
    InsertChatFrame(chatFrame.historyBuffer:GetEntryAtIndex(1).message, SafePack(...))
end

function Craftwright.InjectLastChatFrameMessage(customer, message, last)
    -- If we didn't see the same message, append it to our history and return
    -- that we should continue processing it. Otherwise, this account has
    -- already seen it so we can stop working.
    local found = MakeChatHistoryEntry(customer)
    if not found or found.message ~= last.message then
        Craftwright.Utils.printTable('Inserting', last.message)
        InsertChatFrame(last.message, last.args)
        return true
    else
        Craftwright.Utils.printTable('Filtering', last.message)
        Craftwright.Utils.printTable('Because', found.message)
    end
    return false
end

local function UpdateScannerEventRegistry(...)
    -- For our chat history feature, we want to replicate what we saw in the
    -- chat window. The CHAT_MSG events give us the message text, but not what
    -- appeared in the window. I haven't found any way to correlate a CHAT_MSG
    -- with the history buffer of the chat windows. Instead, we record each
    -- AddMessage call on the main window, and then when we process a CHAT_MSG
    -- event that matches, we grab the last message recorded here to get the
    -- full ChatFrame format.
    if Craftwright.Utils.IsScanningEnabled(...) then
        disableHook = false

        if not registered then
            frame:RegisterEvent('CHAT_MSG_SAY')
            frame:RegisterEvent('CHAT_MSG_PARTY')
            frame:RegisterEvent('CHAT_MSG_CHANNEL')
            frame:RegisterEvent('CHAT_MSG_GUILD')
            frame:RegisterEvent('CHAT_MSG_WHISPER')
            frame:RegisterEvent('CHAT_MSG_WHISPER_INFORM')
            registered = true
        end
    else
        disableHook = true
        if registered then
            registered = false
            frame:UnregisterEvent('CHAT_MSG_SAY')
            frame:UnregisterEvent('CHAT_MSG_PARTY')
            frame:UnregisterEvent('CHAT_MSG_CHANNEL')
            frame:UnregisterEvent('CHAT_MSG_GUILD')
            frame:UnregisterEvent('CHAT_MSG_WHISPER')
            frame:UnregisterEvent('CHAT_MSG_WHISPER_INFORM')
        end
    end
end

Craftwright.Utils.onLoad(function()
    Craftwright.Scanner.LoadConfig()

    frame:SetScript('OnEvent', OnMessage_)

    Craftwright.Utils.RegisterEnableDisableCallback(UpdateScannerEventRegistry)
    hooksecurefunc(_G.ChatFrame1, 'AddMessage', CaptureChatMessage)
    UpdateScannerEventRegistry()

    CleanRecentAnalytics()
end)
