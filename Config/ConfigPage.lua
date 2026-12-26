-- The Config window: what Craftwright looks for in chat, and how it replies.
--
-- The left side lists your professions with how many recipes are scanned, the right
-- side shows the page of what is selected there. The recipes are in RecipeList.lua.
--
-- Next to the profession window ("Attach CraftWright") it is docked: only the settings
-- of the recipe that is open over there.
local Craftwright = select(2, ...)

local C = Craftwright.CONST
local STATES = C.RECIPE_STATES
local LID = C.TEXT
local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

local AceConfig = LibStub('AceConfig-3.0')
local AceConfigCmd = LibStub('AceConfigCmd-3.0') -- handles slash -> options mapping

local configOption = {
    type = 'execute',
    name = 'Config',
    desc = 'Toggle the config page',
    func = function()
        CraftwrightConfigPage:ToggleVisibility()
    end,
}

local ordersOption = {
    type = 'execute',
    name = 'Orders',
    desc = 'Toggle the order page',
    func = function()
        Craftwright.ToggleOrdersPage()
    end,
}

local debugOption = {
    type = 'toggle',
    name = 'Debug',
    desc = 'Toggle debug mode (requires DevTool)',
    get = function()
        return Craftwright.Debug.IsEnabled()
    end,
    set = function(_, value)
        Craftwright.Debug.Enable(value)
    end,
}

-- Define your slash commands and subcommands
local options = {
    type = 'group',
    name = 'CraftWright',
    args = {
        config = configOption,
        c = configOption,
        orders = ordersOption,
        o = ordersOption,
        debug = debugOption,
        d = debugOption,
    },
}

-- Register the options table
AceConfig:RegisterOptionsTable('Craftwright', options)

-- Register the slash command to use the AceConfigCmd handler
AceConfigCmd:CreateChatCommand('craftwright', 'Craftwright')
AceConfigCmd:CreateChatCommand('cwr', 'Craftwright') -- /cw is a whisper command of the game

table.insert(UISpecialFrames, 'CraftwrightConfigPage')

local FULL_WIDTH = 1105
local DOCKED_WIDTH = 400

local function IsConcentrationDependent(recipeConfig)
    return C.RECIPE_STATES.SCANNING_ON == recipeConfig.scan_state
        and recipeConfig.required_concentration
        and recipeConfig.required_concentration ~= 0
end

local function HasRequiredConcentration(recipeConfig, profConfig)
    if not profConfig.concentration then
        return true -- Don't know concentration, so err on the side of scanning.
    end

    local concentration = Craftwright.ConcentrationData:Deserialize(profConfig.concentration)
    return recipeConfig.required_concentration <= concentration:GetCurrentAmount()
end

local function ConcentrationScanningSuffix(r, g, state)
    return ' - ' .. CreateColor(r, g, 0):WrapTextInColorCode(L(C.RECIPE_STATE_NAMES[state]))
end

local function ConcentrationScanningOnText()
    return L('Concentration Dependent')
        .. ConcentrationScanningSuffix(0, 1, C.RECIPE_STATES.SCANNING_ON)
end

local function ConcentrationScanningOffText()
    return L('Concentration Dependent')
        .. ConcentrationScanningSuffix(1, 0, C.RECIPE_STATES.SCANNING_OFF)
end

function Craftwright.RecipeStateName(recipeConfig, profConfig)
    if IsConcentrationDependent(recipeConfig) then
        if HasRequiredConcentration(recipeConfig, profConfig) then
            return ConcentrationScanningOnText()
        end
        return ConcentrationScanningOffText()
    end
    return L(C.RECIPE_STATE_NAMES[recipeConfig.scan_state])
end

-------------------------------------------------------------------------------
-- Changing the config
-------------------------------------------------------------------------------

Craftwright.Config = {}
local Config = Craftwright.Config

-- Pages other than the recipes: [key] = function that returns the frame, up to date.
Config.pages = {}

-- The color of switches that are on. EUISkin.lua sets it to the accent color.
Config.accent = CreateColor(1, 0.82, 0)

-- Call after any change, with the crafter if it is about one, to apply it.
function Config.OnConfigChange(configInfo)
    if configInfo then
        CraftwrightComm:ShareCharacterModification(
            configInfo.char,
            configInfo.profConfig.parentProfID
        )
    end

    -- TODO - Need to replicate tags

    Craftwright.Scanner.LoadConfig()
end

-- Turns scanning on or off for some recipes of one crafter.
function Config.SetScanning(char, profID, recipeIDs, on)
    local profConfig = Craftwright.DB.characters[char].professions[profID]
    for _, recipeID in ipairs(recipeIDs) do
        local recipeConfig = profConfig.recipes[recipeID]
        if recipeConfig and recipeConfig.scan_state ~= STATES.UNLEARNED then
            recipeConfig.scan_state = on and STATES.SCANNING_ON or STATES.SCANNING_OFF
        end
    end

    Config.OnConfigChange({ char = char, profConfig = profConfig })
    Craftwright.Events:Emit('UPDATE_RECIPE_LABEL')
    Craftwright.Events:Emit('SCANNING_CHANGED')
end

-- Call when recipes were added, learned or changed by something other than SetScanning.
function Config.UpdateProfession(char, profID, profConfig)
    Craftwright.Events:Emit('UPDATE_RECIPE_LABEL')
    Craftwright.Events:Emit('RECIPES_CHANGED')
end

-- Call when a profession or character was removed.
function Config.RemoveMissingProfessionNodes(char)
    Craftwright.Events:Emit('RECIPES_CHANGED')
end

-- Returns how many recipes are scanned, and how many could be.
function Config.CountRecipes(profConfig)
    local on, learned = 0, 0
    for _, recipeConfig in pairs(profConfig.recipes or {}) do
        if recipeConfig.scan_state ~= STATES.UNLEARNED then
            learned = learned + 1
            if recipeConfig.scan_state == STATES.SCANNING_ON then
                on = on + 1
            end
        end
    end
    return on, learned
end

-- Saves what is being typed, before its text box goes away.
function Config.CommitEdits()
    local focus = GetCurrentKeyBoardFocus()
    if focus then
        focus:ClearFocus()
    end
end

-------------------------------------------------------------------------------
-- The list on the left
-------------------------------------------------------------------------------

CraftwrightConfigNavMixin = {}

function CraftwrightConfigNavMixin:Init(data)
    self.data = data
    self.Label:SetText(data.label)
    self:Update()
end

function CraftwrightConfigNavMixin:Update()
    local data = self.data
    local current = CraftwrightConfigPage.current
    if current == 'tags' then
        current = 'replies' -- Where its button is
    end
    local selected = data.key ~= nil and data.key == current
    local r, g, b = Config.accent:GetRGB()
    self.Selected:SetShown(selected)
    self.Selected:SetColorTexture(r, g, b, 0.15)
    self.Bar:SetShown(selected)
    self.Bar:SetColorTexture(r, g, b, 1)
    self.Count:SetText(data.GetCount and data.GetCount() or '')
    self.Highlight:SetShown(data.OnClick ~= nil)

    if data.caption then
        self.Label:SetTextColor(r, g, b)
    else
        local shade = data.paused and 0.5 or 1
        self.Label:SetTextColor(shade, shade, shade)
    end
end

function CraftwrightConfigNavMixin:OnClick()
    if self.data.OnClick then
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        self.data.OnClick()
    end
end

local function ByLabel(lhs, rhs)
    local cmp = strcmputf8i(lhs.label, rhs.label)
    if cmp == 0 then
        return lhs.key < rhs.key
    end
    return cmp < 0
end

-- Returns the professions as entries of the list: of this expansion, and older ones.
local function GetProfessionEntries()
    local current, older = {}, {}
    local seen = {}
    for char, charConfig in pairs(Craftwright.DB.characters) do
        for profID, profConfig in pairs(charConfig.professions) do
            local ppConfig = charConfig.parent_professions[profConfig.parentProfID]
            if ppConfig and not ppConfig.character_disabled and profConfig.recipes then
                local isCurrent = Craftwright.Utils.IsCurrentExpansion(profID)
                local label = Craftwright.Utils.ProfessionNameByID(
                    isCurrent and profConfig.parentProfID or profID
                )
                table.insert(isCurrent and current or older, {
                    key = char .. ':' .. profID,
                    label = label,
                    char = char,
                    profID = profID,
                    profConfig = profConfig,
                    ppConfig = ppConfig,
                    paused = not ppConfig.scanning_enabled,
                })
                seen[label] = (seen[label] or 0) + 1
            end
        end
    end

    for _, list in ipairs({ current, older }) do
        for _, entry in ipairs(list) do
            -- The crafter only matters here if there are several.
            entry.title = entry.label
            if seen[entry.label] > 1 then
                entry.label = entry.label .. ' - ' .. Craftwright.NameAndRealmToName(entry.char, true)
            end
        end
        table.sort(list, ByLabel)
    end
    return current, older
end

local function FormatCount(on, learned)
    return string.format('%d / %d', on, learned)
end

-------------------------------------------------------------------------------
-- The window
-------------------------------------------------------------------------------

local ALL = 'all'

CraftwrightConfigPageMixin = {}

function CraftwrightConfigPageMixin:OnLoad()
    Craftwright.Frames.ConfigPage = self

    self:SetMovable(true)
    self:EnableMouse(true)
    self:RegisterForDrag('LeftButton')
    self:SetScript('OnDragStart', self.StartMoving)
    self:SetScript('OnDragStop', self.StopMovingOrSizing)
    self:SetUserPlaced(true)

    self:SetTitle(L('Craftwright'))
    ButtonFrameTemplate_HidePortrait(self)

    self.current = ALL
    self.showAll = false -- Also older expansions and recipes that are not learned
    self.professions = {}
    self.isMenuCollapsed = false
    self.MaximizeMinimize:Hide()

    local view = CreateScrollBoxListLinearView(6, 6, 6, 4, 0)
    view:SetElementExtentCalculator(function(_, data)
        return data.caption and 32 or 24
    end)
    view:SetElementInitializer('CraftwrightConfigNavTemplate', function(row, data)
        row:Init(data)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(self.Menu.ScrollBox, self.Menu.ScrollBar, view)
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(
        self.Menu.ScrollBox,
        self.Menu.ScrollBar,
        nil,
        nil
    )

    self.tethered = false
    Craftwright.Events:Register('OPEN_RECIPE', function(char, profID, recipeID)
        self:SelectRecipe(char, profID, recipeID)
    end)
    Craftwright.Events:Register('TETHER_CHANGED', function(tethered)
        self.tethered = tethered
    end)
    Craftwright.Events:Register('SCANNING_CHANGED', function()
        self:UpdateCounts()
    end)
    Craftwright.Events:Register({ 'RECIPES_CHANGED', 'SPARK_GEAR_LOADED' }, function()
        if self:IsShown() then
            self:Rebuild()
        end
    end)

    -- Only visible while docked.
    self.MaximizeMinimize:SetOnMaximizedCallback(function()
        Craftwright.Events:Emit('TETHER_CHANGED', false)
        self:SetMenuCollapsed(false)
    end)
    self.MaximizeMinimize:SetOnMinimizedCallback(function() end)

    self:RegisterEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT')
    self:RegisterEvent('TRADE_SKILL_DATA_SOURCE_CHANGED')
end

function CraftwrightConfigPageMixin:OnEvent(event, ...)
    if event == 'TRADE_SKILL_ITEM_CRAFTED_RESULT' then
        local resultData = ...
        if resultData.concentrationSpent and resultData.concentrationSpent ~= 0 then
            Craftwright.Events:Emit('CONCENTRATION_UPDATED')
        end
    elseif event == 'TRADE_SKILL_DATA_SOURCE_CHANGED' then
        Craftwright.Events:Emit('TRADESKILL_OPENED')
    end
end

function CraftwrightConfigPageMixin:OnShow()
    self:Rebuild()
end

function CraftwrightConfigPageMixin:OnHide()
    Craftwright.Events:Emit('TETHER_CHANGED', false)
end

function CraftwrightConfigPageMixin:ToggleVisibility()
    if self:IsShown() then
        self:Hide()
    else
        self:SetMenuCollapsed(false)
        self:Show()
    end
end

-- Reads everything again and redraws the window.
function CraftwrightConfigPageMixin:Rebuild()
    Config.CommitEdits()

    local current, older = GetProfessionEntries()
    self.professions = current
    if self.showAll then
        self.professions = {}
        tAppendAll(self.professions, current)
        tAppendAll(self.professions, older)
    end

    local byKey = {}
    for _, entry in ipairs(self.professions) do
        byKey[entry.key] = entry
    end
    if self.current ~= ALL and not Config.pages[self.current] and not byKey[self.current] then
        self.current = ALL
    end

    self:FillMenu(current, older)
    self:ShowPage(byKey[self.current])
end

function CraftwrightConfigPageMixin:FillMenu(current, older)
    local menu = CreateDataProvider()
    local function AddPage(key, label)
        menu:Insert({
            key = key,
            label = label,
            OnClick = function()
                self:Open(key)
            end,
        })
    end
    local function AddProfessions(caption, list)
        if #list > 0 then
            menu:Insert({ caption = true, label = caption })
        end
        for _, entry in ipairs(list) do
            entry.GetCount = function()
                return FormatCount(Config.CountRecipes(entry.profConfig))
            end
            entry.OnClick = function()
                self:Open(entry.key)
            end
            menu:Insert(entry)
        end
    end

    menu:Insert({
        key = ALL,
        label = L('config.all_recipes'),
        GetCount = function()
            return FormatCount(self:CountAll())
        end,
        OnClick = function()
            self:Open(ALL)
        end,
    })
    AddProfessions(L('Professions'), current)
    if self.showAll then
        AddProfessions(L('config.older_expansions'), older)
    end
    menu:Insert({ caption = true, label = L('config.every_crafter') })
    AddPage('replies', L('config.replies'))
    AddPage('keywords', L('config.chat_keywords'))
    menu:Insert({
        label = L(self.showAll and 'config.hide_older' or 'config.show_older'),
        paused = true, -- Gray, since it is rarely needed
        OnClick = function()
            self.showAll = not self.showAll
            self:Rebuild()
        end,
    })

    self.Menu.ScrollBox:SetDataProvider(menu, ScrollBoxConstants.RetainScrollPosition)
end

function CraftwrightConfigPageMixin:CountAll()
    local on, learned = 0, 0
    for _, entry in ipairs(self.professions) do
        local entryOn, entryLearned = Config.CountRecipes(entry.profConfig)
        on, learned = on + entryOn, learned + entryLearned
    end
    return on, learned
end

function CraftwrightConfigPageMixin:UpdateCounts()
    if not self:IsShown() then
        return
    end
    self.Menu.ScrollBox:ForEachFrame(function(row)
        row:Update()
    end)
    if self.RecipeList and self.RecipeList:IsShown() then
        self.RecipeList:Update()
    end
end

function CraftwrightConfigPageMixin:SetAccent(r, g, b)
    Config.accent:SetRGB(r, g, b)
    self:UpdateCounts()
end

-- key: 'all', a key of Config.pages, or that of a profession
function CraftwrightConfigPageMixin:Open(key)
    if key ~= self.current and self.RecipeList then
        self.RecipeList:Reset()
    end
    self.current = key
    self:Rebuild()
end

function CraftwrightConfigPageMixin:ShowPage(entry)
    if self.page then
        self.page:Hide()
    end

    if Config.pages[self.current] and not self.isMenuCollapsed then
        self.page = Config.pages[self.current]()
    else
        if not self.RecipeList then
            self.RecipeList =
                CreateFrame('Frame', nil, self.Options, 'CraftwrightRecipeListTemplate')
            Craftwright.Events:Emit('SKIN_FRAME', 'RecipeList', self.RecipeList)
        end
        self.page = self.RecipeList
        self.RecipeList:Open(entry and { entry } or self.professions, entry == nil, self.showAll)
    end
    self.page:Show()
    Craftwright.Events:Emit('SKIN_FRAME', 'ConfigFields', self.page)
end

-------------------------------------------------------------------------------
-- Docking to the profession window
-------------------------------------------------------------------------------

function CraftwrightConfigPageMixin:AnchorToProfessionPage()
    local profFrame = _G['ProfessionsFrame']
    if not profFrame or not profFrame:IsShown() then
        return
    end

    self:ClearAllPoints()
    self:SetPoint('TOPLEFT', profFrame, 'TOPRIGHT', 0, 0)
    self:SetPoint('BOTTOMLEFT', profFrame, 'BOTTOMRIGHT', 0, 0)

    -- Ensure we stay behind Blizzard
    self:SetFrameLevel(math.max(0, profFrame:GetFrameLevel() - 1))
    profFrame:Raise()

    -- TSM seems to be breaking the auto-hide based on parenthood, so we
    -- manually hide the config page when the Schematic form is hidden.
    if not self.hideHooked then
        self.hideHooked = true
        ProfessionsFrame.CraftingPage.SchematicForm:HookScript('OnHide', function()
            if self.tethered then
                self:Hide()
            end
        end)
    end
end

-- collapsed: docked, so without the list on the left
function CraftwrightConfigPageMixin:SetMenuCollapsed(collapsed)
    if self.isMenuCollapsed == collapsed then
        return
    end
    self.isMenuCollapsed = collapsed

    self.Menu:SetShown(not collapsed)
    self.MaximizeMinimize:SetShown(collapsed)
    if collapsed then
        self.MaximizeMinimize:Minimize()
    else
        self.MaximizeMinimize:Maximize()
    end

    self.Options:ClearAllPoints()
    if collapsed then
        self.Options:SetPoint('TOPLEFT', self, 'TOPLEFT', 4, -28)
        self.Options:SetPoint('BOTTOMRIGHT', self, 'BOTTOMRIGHT', -4, 4)
    else
        -- It no longer has the height of the profession window.
        self:ClearAllPoints()
        self:SetPoint('CENTER')
        self:SetHeight(658)
        self.Options:SetPoint('TOPLEFT', self.Menu, 'TOPRIGHT', 0, 0)
        self.Options:SetPoint('BOTTOMRIGHT', self, 'BOTTOMRIGHT', -4, 4)
    end
    self:SetWidth(collapsed and DOCKED_WIDTH or FULL_WIDTH)

    if self.RecipeList then
        self.RecipeList:Reset()
    end
    if not collapsed and self:IsShown() then
        self:Rebuild()
    end
end

function CraftwrightConfigPageMixin:SelectRecipe(char, profID, recipeID)
    local docked = ProfessionsFrame.CraftingPage.SchematicForm:IsShown()
    self:SetMenuCollapsed(docked)
    if docked then
        self:AnchorToProfessionPage()
    end

    self.showAll = self.showAll or not Craftwright.Utils.IsCurrentExpansion(profID)
    self.current = char .. ':' .. profID
    if self:IsShown() then
        self:Rebuild()
    else
        self:Show()
    end
    self.RecipeList:OpenRecipe(recipeID, docked)
end
