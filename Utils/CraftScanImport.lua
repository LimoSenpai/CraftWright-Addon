-- Takes over the setup of CraftScan, the addon CraftWright is based on.
--
-- The game only lets us read the data of an addon that is running, so CraftScan has to be on
-- for it. We never write to it. The result goes into our saved data, followed by a reload, so
-- that the upgrades in Utils.lua run on it like on our own older data.
local Craftwright = select(2, ...)

local LID = Craftwright.CONST.TEXT
local STATES = Craftwright.CONST.RECIPE_STATES
local function L(id)
    return Craftwright.LOCAL:GetText(id)
end
local saved = Craftwright.Utils.saved

local Import = {}
Craftwright.CraftScanImport = Import

-------------------------------------------------------------------------------
-- Search words
-------------------------------------------------------------------------------

-- Some languages had search words in CraftScan that were wrong or missing, and have better
-- ones here. There, our words are added to those of the player, and not replaced by them.
local LOCALE = GetLocale()
local HAS_BETTER_WORDS = LOCALE ~= 'enUS' and LOCALE ~= 'enGB'
local HAS_BETTER_PROFESSION_WORDS = LOCALE == 'koKR' or LOCALE == 'ruRU'

-- These were in CraftScan's own ignore words by mistake, and hide real requests.
local BAD_EXCLUSIONS = {
    frFR = { ['lft'] = true },
    esES = { ['busco'] = true },
    esMX = { ['busco'] = true },
    zhCN = { ['求代工'] = true },
}

local function AddWords(result, seen, list, bad)
    for word in string.gmatch(list or '', '[^,]+') do
        word = word:gsub('^%s*(.-)%s*$', '%1')
        if LOCALE == 'koKR' then
            word = word:gsub('^.*기본.-:%s*', '') -- The name of the setting was in there.
        end
        local key = word:lower()
        if word ~= '' and not seen[key] and not (bad and bad[key]) then
            seen[key] = true
            table.insert(result, word)
        end
    end
end

local function MergeWords(theirs, defaults, bad)
    local result, seen = {}, {}
    AddWords(result, seen, theirs, bad)
    AddWords(result, seen, defaults)
    return table.concat(result, ', ')
end

local function ProfessionWords(theirs, ppID)
    if not HAS_BETTER_PROFESSION_WORDS or not theirs or theirs == '' then
        return theirs
    end
    local default = Craftwright.CONST.PROFESSION_DEFAULT_KEYWORDS[ppID]
    return MergeWords(theirs, default and L(default))
end

-------------------------------------------------------------------------------
-- Merging. dst is ours and src is CraftScan's. What the player set up here stays, unless
-- 'replace' is on.
-------------------------------------------------------------------------------

local function IsUnset(value, default)
    return value == nil or value == '' or value == default
end

local SKIP = {
    commission = true, -- For the 'Find Crafter' table, which we don't have
    auto_reply = true,
    rev = true, -- Counts changes for linked accounts
    primary_crafter = true, -- See ImportCharacter
    character_disabled = true,
}

-- Only plain values. Tables need more care.
local function MergeFields(dst, src, defaults, replace)
    for key, value in pairs(src) do
        if
            type(value) ~= 'table'
            and value ~= ''
            and not SKIP[key]
            and (replace or IsUnset(dst[key], defaults and defaults[key]))
        then
            dst[key] = value
        end
    end
end

local function IsDecided(state)
    return state == STATES.SCANNING_ON or state == STATES.SCANNING_OFF
end

local function MergeRecipe(dst, src, replace)
    local state = dst.scan_state
    MergeFields(dst, src, nil, replace)
    dst.enabled = nil -- Only in old data, where it stands for the state

    local theirs = src.scan_state or (src.enabled and STATES.SCANNING_ON)
    if
        IsDecided(theirs)
        and state ~= STATES.UNLEARNED
        and (replace or not IsDecided(state))
    then
        state = theirs
    end
    dst.scan_state = state or theirs
end

local function MergeProfession(dst, src, replace)
    MergeFields(dst, src, nil, replace)
    dst.concentration = dst.concentration or src.concentration
    local recipes = saved(dst, 'recipes', {})
    for recipeID, recipe in pairs(src.recipes or {}) do
        if recipes[recipeID] then
            MergeRecipe(recipes[recipeID], recipe, replace)
        else
            recipes[recipeID] = recipe
        end
    end
end

-- Older versions stored realms without their '.
local function FindCharacter(characters, name)
    if characters[name] then
        return name
    end
    for other in pairs(characters) do
        if other:gsub("'", '') == name:gsub("'", '') then
            return other
        end
    end
    return name
end

local function HasPrimaryCrafter(characters, ppID)
    for _, config in pairs(characters) do
        local ppConfig = (config.parent_professions or {})[ppID]
        if ppConfig and ppConfig.primary_crafter then
            return true
        end
    end
    return false
end

local function RemoveUnused(config)
    local function Clean(entry)
        entry.commission = nil
        entry.auto_reply = nil
    end
    for ppID, ppConfig in pairs(config.parent_professions or {}) do
        Clean(ppConfig)
        ppConfig.rev = nil
        ppConfig.keywords = ProfessionWords(ppConfig.keywords, ppID)
    end
    for _, profConfig in pairs(config.professions or {}) do
        Clean(profConfig)
        for _, recipe in pairs(profConfig.recipes or {}) do
            Clean(recipe)
        end
    end
end

local function ImportCharacter(characters, name, src, replace, uuid)
    RemoveUnused(src)
    name = FindCharacter(characters, name)

    -- There is one per profession, and ours stays.
    for ppID, ppConfig in pairs(src.parent_professions or {}) do
        if ppConfig.primary_crafter and HasPrimaryCrafter(characters, ppID) then
            ppConfig.primary_crafter = nil
        end
    end

    local dst = characters[name]
    if not dst then
        src.sourceID = uuid
        characters[name] = src
        return
    end

    local parents = saved(dst, 'parent_professions', {})
    local skipped = {}
    for ppID, ppConfig in pairs(src.parent_professions or {}) do
        local mine = parents[ppID]
        if not mine then
            parents[ppID] = ppConfig
        elseif mine.character_disabled or ppConfig.character_disabled then
            skipped[ppID] = true -- Removed by the player in one of the two
        else
            MergeFields(mine, ppConfig, Craftwright.CONST.DEFAULT_PPCONFIG, replace)
            mine.primary_crafter = mine.primary_crafter or ppConfig.primary_crafter
            mine.rev = (mine.rev or 0) + 1
        end
    end

    local professions = saved(dst, 'professions', {})
    for profID, profConfig in pairs(src.professions or {}) do
        if not skipped[profConfig.parentProfID] then
            if professions[profID] then
                MergeProfession(professions[profID], profConfig, replace)
            else
                professions[profID] = profConfig
            end
        end
    end
end

-- Characters of linked accounts come back when the accounts are linked again.
local function IsOwn(config, src)
    return not config.sourceID or config.sourceID == (src.settings or {}).my_uuid
end

local function TimeOf(entry)
    return type(entry) == 'table' and entry.t or entry
end

-- The lists of times start with the oldest. Both addons see the same messages while they run
-- side by side, so only what is older than our first one is new.
local function ImportStatistics(dst, src)
    if dst.enabled == nil then
        dst.enabled = src.enabled
    end
    if not src.seen_items then
        return
    end
    local items = saved(dst, 'seen_items', {})
    for itemID, item in pairs(src.seen_items) do
        local mine = items[itemID]
        if not mine then
            items[itemID] = item
        else
            mine.ppID = mine.ppID or item.ppID
            local first = mine.times and mine.times[1] and TimeOf(mine.times[1])
            local times = {}
            for _, entry in ipairs(item.times or {}) do
                if not first or TimeOf(entry) < first then
                    table.insert(times, entry)
                end
            end
            for _, entry in ipairs(mine.times or {}) do
                table.insert(times, entry)
            end
            mine.times = times
        end
    end
end

-- Connected realms share a made-up ID, which is not the same in both addons. Other realms are
-- stored by their name.
local function GetRealmKey(dst, src, key)
    local ids = saved(dst, 'connected_realms', {})
    local names = {}
    for name, id in pairs(src.connected_realms or {}) do
        if id == key then
            table.insert(names, name)
        end
    end
    if #names == 0 then
        return ids[Craftwright.Utils.ShortenRealmName(key)] or key
    end

    local id = nil
    for _, name in ipairs(names) do
        id = id or ids[name]
    end
    if not id then
        dst.realm_id_seed = (dst.realm_id_seed or 0) + 1
        id = '_' .. dst.realm_id_seed
    end
    for _, name in ipairs(names) do
        ids[name] = ids[name] or id
    end
    return id
end

-- Options that both addons have, and that mean the same in both
local OPTIONS = {
    'ping_sound',
    'banner_direction',
    'banner_timeout',
    'customer_timeout',
    'alert_icon_scale',
    'show_button_height',
    'hide_addon_toggle_button',
    'permissive_matching',
    'show_chat_orders_tab',
    'collapse_chat_context',
    'tag.autocomplete_enabled',
}

local function ImportSettings(dst, src, replace)
    for _, key in ipairs(OPTIONS) do
        local value, default = src[key], Craftwright.CONST.DEFAULT_SETTINGS[key]
        if value ~= nil and value ~= default and (replace or IsUnset(dst[key], default)) then
            dst[key] = value
        end
    end

    for key, default in pairs({
        inclusions = L(LID.GLOBAL_INCLUSION_DEFAULT),
        exclusions = L(LID.GLOBAL_EXCLUSION_DEFAULT),
    }) do
        if src[key] and (replace or IsUnset(dst[key], default)) then
            local bad = key == 'exclusions' and BAD_EXCLUSIONS[LOCALE] or nil
            dst[key] = MergeWords(src[key], HAS_BETTER_WORDS and default or nil, bad)
        end
    end

    -- Texts by name: the general replies, the prepared explanations and the tags. Players that
    -- are ignored are stored the same way.
    for _, key in ipairs({ 'greeting', 'explanations', 'substitution_tags', 'ignored' }) do
        if type(src[key]) == 'table' and next(src[key]) then
            local mine = saved(dst, key, {})
            MergeFields(mine, src[key], nil, replace)
            if mine.rev then
                mine.rev = mine.rev + 1
            end
        end
    end

    -- Which addons stay on when the others are turned off
    if type(src.disabled_addon_whitelist) == 'table' then
        local mine = dst.disabled_addon_whitelist
        mine = type(mine) == 'table' and mine or {}
        for _, name in ipairs(src.disabled_addon_whitelist) do
            if name ~= 'None' and not tContains(mine, name) then
                table.insert(mine, name)
            end
        end
        if #mine > 0 then
            dst.disabled_addon_whitelist = mine
        end
    end
end

-- dst: our saved data. src: CraftScan's, which stays as it is.
function Import.Run(dst, src, replace)
    src = Craftwright.Utils.DeepCopy(src)
    local settings = saved(dst, 'settings', {})
    ImportSettings(settings, src.settings or {}, replace)

    local realms = saved(dst, 'realms', {})
    for key, realm in pairs(src.realms or {}) do
        local mine = saved(realms, GetRealmKey(dst, src, key), {})
        local characters = saved(mine, 'characters', {})
        for name, config in pairs(realm.characters or {}) do
            if config.professions and IsOwn(config, src) then
                ImportCharacter(characters, name, config, replace, settings.my_uuid)
            end
        end
        ImportStatistics(saved(mine, 'analytics', {}), realm.analytics or {})
    end
end

-- Returns how many crafters there are, and for how many recipes scanning is on.
function Import.Count(db)
    local crafters, recipes = 0, 0
    for _, realm in pairs(db.realms or {}) do
        for _, config in pairs(realm.characters or {}) do
            if IsOwn(config, db) and config.professions and next(config.professions) then
                crafters = crafters + 1
                for _, profConfig in pairs(config.professions) do
                    for _, recipe in pairs(profConfig.recipes or {}) do
                        if recipe.scan_state == STATES.SCANNING_ON or recipe.enabled then
                            recipes = recipes + 1
                        end
                    end
                end
            end
        end
    end
    return crafters, recipes
end

-------------------------------------------------------------------------------
-- The window
--   'found':    CraftScan is on, and can be imported
--   'empty':    CraftScan is on, but was never set up
--   'off':      it is installed, but not turned on for this character
--   'outdated': it is turned on, but the game does not load it
--   'missing':  it is not installed
--   'done':     right after an import
-------------------------------------------------------------------------------

local ADDON = 'CraftScan'
local WIDTH, MARGIN = 460, 20

local window = nil

local function GetState()
    if C_AddOns.IsAddOnLoaded(ADDON) and type(CraftScan_DB) == 'table' then
        return Import.Count(CraftScan_DB) > 0 and 'found' or 'empty'
    elseif not C_AddOns.DoesAddOnExist(ADDON) then
        return 'missing'
    elseif C_AddOns.GetAddOnEnableState(ADDON, UnitGUID('player')) == 0 then
        return 'off'
    end
    return 'outdated'
end

-- Is there something here that the import could replace?
local function HasOwnSetup()
    local settings = Craftwright.DB.settings
    local _, recipes = Import.Count(Craftwright_DB)
    return recipes > 0
        or next(settings.greeting or {}) ~= nil
        or settings.inclusions ~= L(LID.GLOBAL_INCLUSION_DEFAULT)
        or settings.exclusions ~= L(LID.GLOBAL_EXCLUSION_DEFAULT)
end

-- What has to be known after the reload
local function Remember(state, firstSteps, crafters, recipes)
    Craftwright.DB.settings.craftscan_import = {
        state = state,
        first_steps = firstSteps,
        crafters = crafters,
        recipes = recipes,
    }
end

CraftwrightImportMixin = {}

function CraftwrightImportMixin:OnLoad()
    self:SetTitle(L('import.title'))
    self.texts = {}
    self.TurnOff.Label:SetText(L('import.turn_off'))
    self.Replace.Label:SetText(L('import.replace'))
    for _, check in ipairs({ self.TurnOff, self.Replace }) do
        check.Label:SetWidth(WIDTH - 2 * MARGIN - 30)
        check:SetHitRectInsets(0, -check.Label:GetStringWidth() - 6, 0, 0)
    end
    self.LaterButton:SetScript('OnClick', function()
        self:Hide()
    end)
    self.MainButton:SetScript('OnClick', function()
        self:OnMainClick()
    end)
end

function CraftwrightImportMixin:SetState(state, crafters, recipes)
    self.state = state
    if state == 'found' then
        crafters, recipes = Import.Count(CraftScan_DB)
    end

    local paragraphs = { string.format(L('import.' .. state), crafters, recipes) }
    if state == 'found' then
        table.insert(paragraphs, L('import.taken'))
        table.insert(paragraphs, L('import.not_taken'))
    end

    local height = 42
    for i = 1, math.max(#paragraphs, #self.texts) do
        local text = self.texts[i]
        if not text then
            text = self:CreateFontString(nil, 'ARTWORK', 'GameFontHighlight')
            text:SetJustifyH('LEFT')
            text:SetSpacing(3)
            text:SetWidth(WIDTH - 2 * MARGIN)
            self.texts[i] = text
        end
        text:SetText(paragraphs[i] or '')
        text:SetPoint('TOPLEFT', MARGIN, -height)
        if paragraphs[i] then
            height = height + text:GetStringHeight() + 14
        end
    end

    self.TurnOff:SetShown(state == 'found')
    self.TurnOff:SetChecked(true)
    self.Replace:SetShown(state == 'found' and HasOwnSetup())
    self.Replace:SetChecked(false)
    for _, check in ipairs({ self.TurnOff, self.Replace }) do
        if check:IsShown() then
            check:SetPoint('TOPLEFT', MARGIN - 4, -height)
            height = height + math.max(24, check.Label:GetStringHeight()) + 6
        end
    end

    local main = (state == 'found' and L('import.start')) or (state == 'off' and L('import.enable'))
    self.MainButton:SetShown(main ~= false)
    if main then
        self.MainButton:SetText(main)
        self.MainButton:FitToText()
    end
    self.LaterButton:SetText(main and L('import.later') or CLOSE)
    self.LaterButton:FitToText()
    self:SetSize(WIDTH, height + 48)
end

function CraftwrightImportMixin:OnMainClick()
    if self.state == 'off' then
        -- Only for this character, and off again after the import
        C_AddOns.EnableAddOn(ADDON, UnitGUID('player'))
        Remember('enabled', self.firstSteps)
    else
        local crafters, recipes = Import.Count(CraftScan_DB)
        Import.Run(Craftwright_DB, CraftScan_DB, self.Replace:IsShown() and self.Replace:GetChecked())
        if self.TurnOff:GetChecked() then
            C_AddOns.DisableAddOn(ADDON) -- For all characters
        end
        Remember('done', self.firstSteps, crafters, recipes)
    end
    self.isReloading = true
    ReloadUI()
end

function CraftwrightImportMixin:OnHide()
    if self:IsShown() or self.isReloading then
        return -- Only the whole interface is hidden, as in a cutscene.
    end
    if self.firstSteps then
        self.firstSteps = nil
        Craftwright.ToggleGettingStarted()
    end
end

-- state: only if it is not the current one. firstSteps: 'Getting Started' comes after it.
local function Open(state, firstSteps, crafters, recipes)
    if not window then
        window = CreateFrame('Frame', 'Craftwright_Import', UIParent, 'CraftwrightImportTemplate')
        Craftwright.Frames.makeMovable(window)
        table.insert(UISpecialFrames, 'Craftwright_Import') -- Make 'esc' close the window
        Craftwright.Events:Emit('SKIN_FRAME', 'Import', window)
    end
    window.firstSteps = firstSteps
    window:SetState(state or GetState(), crafters, recipes)
    window:Show()
    window:Raise()
end

function Import.Open()
    if not (window and window:IsShown()) then
        Open()
    end
end

-- Goes on after the reload, and offers the import to new players who come from CraftScan.
-- Returns whether the window opened. 'Getting Started' then waits for it.
function Import.OpenAtLogin()
    local settings = Craftwright.DB.settings
    local before = settings.craftscan_import
    if before then
        settings.craftscan_import = nil
        Open(before.state == 'done' and 'done' or nil, before.first_steps, before.crafters, before.recipes)
        return true
    end

    if type(settings.last_loaded_version) ~= 'string' then
        local state = GetState()
        if state == 'found' or state == 'off' or state == 'outdated' then
            Open(state, true)
            return true
        end
    end
    return false
end
