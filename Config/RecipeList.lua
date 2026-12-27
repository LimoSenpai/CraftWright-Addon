-- The recipes page of the Config window: every recipe with a switch, spark gear
-- first. The settings of a recipe, or of its profession, open below its row.
local Craftwright = select(2, ...)

local STATES = Craftwright.CONST.RECIPE_STATES
local SPARK_COLOR = Craftwright.CONST.SPARK_COLOR
local LID = Craftwright.CONST.TEXT
local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

local Config = Craftwright.Config

-------------------------------------------------------------------------------
-- The recipes
-------------------------------------------------------------------------------

-- What never changes about a recipe
local static = {}
local function GetStatic(recipeID)
    if not static[recipeID] then
        local recipeInfo = C_TradeSkillUI.GetRecipeInfo(recipeID)
        if not recipeInfo then
            return nil
        end
        static[recipeID] = {
            name = recipeInfo.name,
            itemIDs = Craftwright.Utils.GetOutputItems(recipeInfo) or {},
        }
    end
    return static[recipeID]
end

-- How often people asked for the recipe in chat, according to the analytics.
local function CountRequests(itemIDs)
    local count = 0
    for _, itemID in ipairs(itemIDs) do
        local seen = Craftwright.DB.analytics.seen_items
        if seen and seen[itemID] then
            count = count + #seen[itemID].times
        end
    end
    return count
end

local function IsOn(recipe)
    return recipe.config.scan_state == STATES.SCANNING_ON
end

local function IsLearned(recipe)
    return recipe.config.scan_state ~= STATES.UNLEARNED
end

-- Learned before unlearned, then the most requested ones, then by name.
local function CompareRecipes(lhs, rhs)
    if IsLearned(lhs) ~= IsLearned(rhs) then
        return IsLearned(lhs)
    end
    if lhs.asked ~= rhs.asked then
        return lhs.asked > rhs.asked
    end
    local cmp = strcmputf8i(lhs.name, rhs.name)
    if cmp == 0 then
        return lhs.key < rhs.key
    end
    return cmp < 0
end

-- Turns scanning on or off for recipes that can belong to several crafters.
local function SetScanning(recipes, on)
    local byProfession = {}
    for _, recipe in ipairs(recipes) do
        if IsLearned(recipe) and IsOn(recipe) ~= on then
            local owner = recipe.owner
            byProfession[owner.key] = byProfession[owner.key] or { owner = owner, recipeIDs = {} }
            table.insert(byProfession[owner.key].recipeIDs, recipe.recipeID)
        end
    end
    for _, change in pairs(byProfession) do
        Config.SetScanning(change.owner.char, change.owner.profID, change.recipeIDs, on)
    end
end

local function AllOn(recipes)
    for _, recipe in ipairs(recipes) do
        if IsLearned(recipe) and not IsOn(recipe) then
            return false
        end
    end
    return true
end

local function AnyLearned(recipes)
    for _, recipe in ipairs(recipes) do
        if IsLearned(recipe) then
            return true
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------

CraftwrightSwitchMixin = {}

function CraftwrightSwitchMixin:SetOn(on)
    self:SetChecked(on)
    self.Knob:ClearAllPoints()
    local shade = 1
    if on then
        self.Knob:SetPoint('RIGHT', -2, 0)
        local r, g, b = Config.accent:GetRGB()
        self.Track:SetVertexColor(r, g, b)
        -- A white knob disappears on a very light color, such as Priest's or Rogue's.
        if 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.85 then
            shade = 0.15
        end
    else
        self.Knob:SetPoint('LEFT', 2, 0)
        self.Track:SetVertexColor(0.35, 0.35, 0.35)
    end
    self.Knob:SetVertexColor(shade, shade, shade)
end

function CraftwrightSwitchMixin:OnClick()
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    self:SetOn(self:GetChecked())
    self:GetParent():OnSwitch(self:GetChecked())
end

CraftwrightRecipeRowMixin = {}

function CraftwrightRecipeRowMixin:Init(data)
    self.recipe = data.recipe
    self.list = data.list
    self:Update()
end

function CraftwrightRecipeRowMixin:Update()
    local recipe = self.recipe
    local learned = IsLearned(recipe)

    self.Switch:SetShown(learned)
    self.Switch:SetOn(IsOn(recipe))

    local name = recipe.name
    if IsOn(recipe) and not Craftwright.Scanner.RecipeScanningOn(recipe.owner.profConfig, recipe.config) then
        name = name .. '  |cff999999' .. L('config.waiting_for_concentration') .. '|r'
    end
    self.Name:SetText(name)
    if not learned then
        self.Name:SetTextColor(0.5, 0.5, 0.5)
    elseif recipe.spark then
        self.Name:SetTextColor(SPARK_COLOR:GetRGB())
    else
        self.Name:SetTextColor(1, 1, 1)
    end

    self.Crafter:SetText(
        self.list.showCrafters and Craftwright.NameAndRealmToName(recipe.owner.char, true) or ''
    )
    if not learned then
        self.Asked:SetText(L('config.not_learned'))
    elseif recipe.asked > 0 then
        self.Asked:SetText(string.format(L('config.asked'), recipe.asked))
    else
        self.Asked:SetText('')
    end
end

function CraftwrightRecipeRowMixin:OnSwitch(on)
    SetScanning({ self.recipe }, on)
end

function CraftwrightRecipeRowMixin:OnClick()
    self.list:Toggle(self.recipe)
end

function CraftwrightRecipeRowMixin:OnEnter()
    if self.recipe.itemID then
        GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
        GameTooltip:SetItemByID(self.recipe.itemID)
        GameTooltip:Show()
    end
end

function CraftwrightRecipeRowMixin:OnLeave()
    GameTooltip:Hide()
end

-- The title above a group of recipes. Spark gear can be switched as a group.
CraftwrightRecipeGroupMixin = {}

function CraftwrightRecipeGroupMixin:Init(data)
    self.recipes = data.recipes
    self.Mark:SetShown(data.spark)
    self.Mark:SetVertexColor(SPARK_COLOR:GetRGB())
    self.Label:SetText(data.label)
    self.Label:ClearAllPoints()
    self.Label:SetPoint('BOTTOMLEFT', data.spark and 28 or 8, 8)
    if data.spark then
        self.Label:SetTextColor(SPARK_COLOR:GetRGB())
    else
        self.Label:SetTextColor(0.65, 0.65, 0.65)
    end
    self.hasSwitch = data.spark and AnyLearned(data.recipes)
    self:Update()
end

function CraftwrightRecipeGroupMixin:Update()
    self.Button:SetShown(self.hasSwitch)
    if self.hasSwitch then
        self.Button:SetText(L(AllOn(self.recipes) and 'config.turn_off' or 'config.turn_on'))
        self.Button:FitToText()
    end
end

function CraftwrightRecipeGroupMixin:OnButtonClick()
    SetScanning(self.recipes, not AllOn(self.recipes))
end

-- A line of text that opens something, or just says something.
CraftwrightRecipeLinkMixin = {}

function CraftwrightRecipeLinkMixin:Init(data)
    self.OnLinkClick = data.OnClick
    self.Highlight:SetShown(data.OnClick ~= nil)
    self.Text:SetText(data.label)
end

function CraftwrightRecipeLinkMixin:Update() end

function CraftwrightRecipeLinkMixin:OnClick()
    if self.OnLinkClick then
        self.OnLinkClick()
    end
end

-------------------------------------------------------------------------------
-- Settings of a recipe or profession. BasicTemplates.lua reads and saves the
-- values through these functions.
-------------------------------------------------------------------------------

CraftwrightConfigFieldsMixin = {}

local DEFAULTS = {
    keywords = '',
    secondary_keywords = '',
    exclusions = '',
    greeting = '',
    omit_general = false,
    omit_profession = false,
    required_concentration = 0,
}

-- 'item.greeting' is the text of the field, 'greeting' the name of the setting.
local function SettingName(keyword)
    return keyword:match('%.(.+)$')
end

function CraftwrightConfigFieldsMixin:GetConfigValue(keyword)
    local name = SettingName(keyword)
    return self:GetSettings(name)[name] or DEFAULTS[name]
end

function CraftwrightConfigFieldsMixin:UpdateConfigValue(keyword, value)
    local name = SettingName(keyword)
    self:GetSettings(name)[name] = value
end

function CraftwrightConfigFieldsMixin:OnConfigChange()
    Config.OnConfigChange(self.owner)
    Craftwright.Events:Emit('SCANNING_CHANGED') -- The required concentration affects it
end

function CraftwrightConfigFieldsMixin:GetDisplayValue(keyword)
    return Config.SubstituteTags(self:GetConfigValue(keyword))
end

function CraftwrightConfigFieldsMixin:IncludeContextInAutoComplete(keyword)
    return SettingName(keyword) == 'greeting'
end

function CraftwrightConfigFieldsMixin:InstructionsAccepted(tag)
    Config.AutoCreateFromDefault(tag)
end

function CraftwrightConfigFieldsMixin:Validate(keyword, value, reporter)
    Config.PopulateSubstitutionTagTooltip(value, reporter)
end

-- Let the mouse wheel scroll the list while over a text box that has no more text.
local function SetupText(fields, field, keyword, list)
    Craftwright.SetupTextInput(fields, field, keyword)
    if not field.scrollsList then
        field.scrollsList = true
        Craftwright.Utils.SetupParentChildScrolling(field.Expression, list.ScrollBox)
    end
end

-- Places fields in one or two columns. Returns the height they need.
local function PlaceFields(parent, fields, y, height, wide)
    local x = wide and 46 or 8
    local width = wide and (parent.width - x - 16) / 2 or parent.width - x - 8
    for i, field in ipairs(fields) do
        local column = wide and (i - 1) % 2 or 0
        local line = wide and math.floor((i - 1) / 2) or i - 1
        field:ClearAllPoints()
        field:SetSize(width, height)
        field:SetPoint('TOPLEFT', x + column * (width + 8), -y - line * height)
        field:Show()
    end
    return height * (wide and math.ceil(#fields / 2) or #fields)
end

local TEXT_HEIGHT = 72
local PREVIEW_HEIGHT = 58
local LINK_HEIGHT = 26

-------------------------------------------------------------------------------
-- Settings of a recipe
-------------------------------------------------------------------------------

CraftwrightRecipeSettingsMixin = CreateFromMixins(CraftwrightConfigFieldsMixin)

-- Not called GetHeight, as that is a function of every frame.
function CraftwrightRecipeSettingsMixin.CalculateHeight(wide, more)
    local height = (wide and 1 or 2) * TEXT_HEIGHT + PREVIEW_HEIGHT + LINK_HEIGHT + 16
    if more then
        height = height + (wide and 2 or 3) * TEXT_HEIGHT
    end
    return height
end

function CraftwrightRecipeSettingsMixin:GetSettings()
    return self.recipe.config
end

function CraftwrightRecipeSettingsMixin:Init(data)
    local recipe, list, wide = data.recipe, data.list, data.wide
    self.recipe = recipe
    self.owner = recipe.owner
    self.list = list
    self.width = data.width
    self.tabGroup = CreateTabGroup()
    self.item = recipe.itemID and Item:CreateFromItemID(recipe.itemID)

    SetupText(self, self.Keywords, 'item.keywords', list)
    SetupText(self, self.Greeting, 'item.greeting', list)
    local y = 4 + PlaceFields(self, { self.Keywords, self.Greeting }, 4, TEXT_HEIGHT, wide)

    self.Preview:ClearAllPoints()
    self.Preview:SetPoint('TOPLEFT', wide and 56 or 18, -y - 6)
    self.Preview:SetPoint('TOPRIGHT', -18, -y - 6)
    self.Preview:SetHeight(PREVIEW_HEIGHT - 12)
    y = y + PREVIEW_HEIGHT

    self.MoreButton:ClearAllPoints()
    self.MoreButton:SetPoint('TOPLEFT', wide and 46 or 8, -y)
    self.MoreButton.Text:SetText(L(list.more and 'config.less_options' or 'config.more_options'))
    y = y + LINK_HEIGHT

    self.SecondaryKeywords:SetShown(list.more)
    self.RequiredConcentration:SetShown(list.more)
    self.Omit:SetShown(list.more)
    if list.more then
        SetupText(self, self.SecondaryKeywords, 'item.secondary_keywords', list)
        self.RequiredConcentration.Info.ExtendTooltip = function(tooltipKeyword)
            self:ExtendConcentrationTooltip(tooltipKeyword)
        end
        Craftwright.SetupSlider(self, self.RequiredConcentration, 'item.required_concentration')
        Craftwright.SetupCheckBox(self, self.Omit.General, 'item.omit_general')
        Craftwright.SetupCheckBox(self, self.Omit.Profession, 'item.omit_profession')
        PlaceFields(self, {
            self.SecondaryKeywords,
            self.RequiredConcentration,
            self.Omit,
        }, y, TEXT_HEIGHT, wide)
    end

    self.previewed = nil
    self:RefreshPreview()
end

function CraftwrightRecipeSettingsMixin:Update() end

-- Shows what the customer gets, also while the reply is being typed.
function CraftwrightRecipeSettingsMixin:RefreshPreview()
    local recipe = self.recipe
    local text = self.Greeting.Expression.EditBox:GetText()
    local link = self.item and self.item:GetItemLink() or nil
    local state = table.concat({
        text,
        link or '',
        tostring(recipe.config.omit_general),
        tostring(recipe.config.omit_profession),
    }, '\n')
    if state == self.previewed then
        return
    end
    self.previewed = state
    self.Preview.Text:SetText(
        '|cff999999'
            .. L('config.preview')
            .. '|r '
            .. Craftwright.Utils.BuildGreeting(
                recipe.owner.char,
                recipe.owner.profID,
                recipe.itemID,
                link or '[' .. recipe.name .. ']',
                recipe.recipeID,
                text
            )
    )
end

function CraftwrightRecipeSettingsMixin:OnUpdate()
    self:RefreshPreview()
end

function CraftwrightRecipeSettingsMixin:OnMoreClick()
    self.list.more = not self.list.more
    self.list:Rebuild()
end

function CraftwrightRecipeSettingsMixin:ExtendConcentrationTooltip(tooltipKeyword)
    local required = self.recipe.config.required_concentration
    local saved = self.owner.profConfig.concentration
    if not required or required == 0 or not saved then
        return
    end

    local concentration = Craftwright.ConcentrationData:Deserialize(saved)
    local time, readyNow = concentration:GetFormattedTimerUntil(required)
    local current = concentration:GetCurrentAmount()
    GameTooltip:AddLine(' ')
    if readyNow then
        GameTooltip:AddLine(string.format(L(tooltipKeyword .. '.ready'), current), 0, 1, 0, true)
    else
        GameTooltip:AddLine(
            string.format(L(tooltipKeyword .. '.cooldown'), current, time),
            1,
            0,
            0,
            true
        )
    end
end

local function Tag(text)
    return '{' .. text .. '}'
end

-- What to suggest in an empty text box. Tab accepts it.
function CraftwrightRecipeSettingsMixin:GetInstructions(keyword)
    if not self.item or not self.item:IsItemDataCached() then
        return nil
    end

    if keyword == 'item.keywords' then
        -- The slot, such as {Wrist}, and the last word of the item. That is
        -- usually what people say in chat.
        local last = self.item:GetItemName():match('([^%s]+)$')
        local slot = _G[self.item:GetInventoryTypeName()]
        if slot and slot ~= '' then
            return Tag(slot) .. ', ' .. last
        end
        return last
    elseif keyword == 'item.secondary_keywords' then
        local quality = self.item:GetItemQuality()
        if Craftwright.IsDecor(self.recipe.itemID) then
            return Tag(L('decor'))
        elseif quality == Enum.ItemQuality.Uncommon then
            return Tag('pvp') -- Green gear is PvP gear
        elseif quality == Enum.ItemQuality.Rare then
            return Tag(ITEM_QUALITY3_DESC)
        elseif quality == Enum.ItemQuality.Epic then
            return Tag(ITEM_QUALITY4_DESC)
        end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Settings of a profession
-------------------------------------------------------------------------------

CraftwrightProfessionSettingsMixin = CreateFromMixins(CraftwrightConfigFieldsMixin)

CraftwrightProfessionSettingsMixin.HEIGHT = 2 * TEXT_HEIGHT + 8

-- These are for the profession as a whole, the others for one expansion of it.
local WHOLE_PROFESSION = { keywords = true, exclusions = true }

function CraftwrightProfessionSettingsMixin:GetSettings(name)
    return WHOLE_PROFESSION[name] and self.owner.ppConfig or self.owner.profConfig
end

function CraftwrightProfessionSettingsMixin:Init(data)
    self.owner = data.owner
    self.width = data.width
    self.tabGroup = CreateTabGroup()

    SetupText(self, self.Keywords, 'prof.keywords', data.list)
    SetupText(self, self.Greeting, 'prof.greeting', data.list)
    SetupText(self, self.Exclusions, 'prof.exclusions', data.list)
    PlaceFields(self, { self.Keywords, self.Greeting, self.Exclusions }, 0, TEXT_HEIGHT, true)

    Craftwright.SetupCheckBox(self, self.OmitGeneral, 'prof.omit_general')
    self.OmitGeneral:ClearAllPoints()
    self.OmitGeneral:SetPoint('TOPLEFT', self.Exclusions, 'TOPRIGHT', 14, -26) -- The free place next to it
end

function CraftwrightProfessionSettingsMixin:Update() end

function CraftwrightProfessionSettingsMixin:GetInstructions(keyword)
    if keyword == 'prof.keywords' then
        -- What is used while this is empty
        return L(Craftwright.CONST.PROFESSION_DEFAULT_KEYWORDS[self.owner.profConfig.parentProfID])
    end
    return nil
end

-------------------------------------------------------------------------------
-- The page
-------------------------------------------------------------------------------

CraftwrightRecipeListMixin = {}

function CraftwrightRecipeListMixin:OnLoad()
    self:Reset()

    local view = CreateScrollBoxListLinearView(0, 10, 0, 4, 0)
    view:SetElementExtentCalculator(function(_, data)
        return data.height
    end)
    view:SetElementFactory(function(factory, data)
        factory(data.template, function(frame)
            frame:Init(data)
        end)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(self.ScrollBox, self.ScrollBar, view)
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(self.ScrollBox, self.ScrollBar, nil, nil)

    self.Search.Instructions:SetText(L('config.search'))
    self.Search:HookScript('OnTextChanged', function()
        local text = strtrim(self.Search:GetText()):lower()
        if text ~= self.filter then
            self.filter = text
            self:Rebuild()
        end
    end)
end

-- Forget what was open and searched for.
function CraftwrightRecipeListMixin:Reset()
    self.openKey = nil -- The recipe whose settings are open
    self.more = false
    self.professionOpen = false
    self.only = nil -- While docked: the only recipe to show
    self.filter = ''
    self.Search:SetText('')
end

-- owners: the professions to list. showCrafters: they are a mix of all crafters.
function CraftwrightRecipeListMixin:Open(owners, showCrafters, showUnlearned)
    self.owners = owners
    self.showCrafters = showCrafters
    self.showUnlearned = showUnlearned
    self:Rebuild()
end

-- Shows a certain recipe, for the button in the profession window.
function CraftwrightRecipeListMixin:OpenRecipe(recipeID, docked)
    local owner = self.owners[1]
    self.openKey = owner.key .. ':' .. recipeID
    self.only = docked and recipeID or nil
    self:Rebuild()
    if not docked then
        self:ScrollToOpen()
    end
end

function CraftwrightRecipeListMixin:Toggle(recipe)
    if self.only then
        return
    end
    Config.CommitEdits()
    self.openKey = self.openKey ~= recipe.key and recipe.key or nil
    self:Rebuild()
    self:ScrollToOpen()
end

function CraftwrightRecipeListMixin:ScrollToOpen()
    local data = self.ScrollBox:FindElementDataByPredicate(function(data)
        return data.template == 'CraftwrightRecipeSettingsTemplate'
    end)
    if data then
        self.ScrollBox:ScrollToElementData(data, ScrollBoxConstants.AlignNearest)
    end
end

function CraftwrightRecipeListMixin:CollectRecipes()
    local recipes = {}
    for _, owner in ipairs(self.owners) do
        for recipeID, config in pairs(owner.profConfig.recipes) do
            local learned = config.scan_state ~= STATES.UNLEARNED
            if learned or self.showUnlearned or self.only == recipeID then
                local info = GetStatic(recipeID)
                if info then
                    table.insert(recipes, {
                        key = owner.key .. ':' .. recipeID,
                        owner = owner,
                        recipeID = recipeID,
                        config = config,
                        name = info.name,
                        itemID = info.itemIDs[1],
                        asked = CountRequests(info.itemIDs),
                        spark = Craftwright.IsSparkGear(recipeID),
                    })
                end
            end
        end
    end
    table.sort(recipes, CompareRecipes)
    return recipes
end

function CraftwrightRecipeListMixin:IsMatch(recipe)
    if self.only then
        return recipe.recipeID == self.only
    end
    if self.filter == '' then
        return true
    end
    local text = recipe.name .. ' ' .. Craftwright.NameAndRealmToName(recipe.owner.char, true)
    return text:lower():find(self.filter, 1, true) ~= nil
end

function CraftwrightRecipeListMixin:Rebuild()
    if not self.owners then
        return
    end

    local docked = self.only ~= nil
    local single = not self.showCrafters and self.owners[1] or nil
    self.recipes = self:CollectRecipes()

    self.Header:SetShown(not docked)
    self.Search:SetShown(not docked)
    self.ScrollBox:SetPoint('TOPLEFT', 12, docked and -8 or -96)

    local page = CraftwrightConfigPage
    local width = page:GetWidth() - 8 - 12 - 28 - 4
    if not page.isMenuCollapsed then
        width = width - page.Menu:GetWidth()
    end
    local items = CreateDataProvider()
    local function Insert(template, height, data)
        data.template, data.height, data.list, data.width = template, height, self, width
        items:Insert(data)
    end

    if single and not docked and self.filter == '' then
        Insert('CraftwrightRecipeLinkTemplate', 26, {
            label = (self.professionOpen and '-  ' or '+  ')
                .. string.format(L('config.profession_settings'), single.title),
            OnClick = function()
                Config.CommitEdits()
                self.professionOpen = not self.professionOpen
                self:Rebuild()
            end,
        })
        if self.professionOpen then
            Insert(
                'CraftwrightProfessionSettingsTemplate',
                CraftwrightProfessionSettingsMixin.HEIGHT,
                { owner = single }
            )
        end
    end

    local groups = { spark = {}, other = {} }
    for _, recipe in ipairs(self.recipes) do
        if self:IsMatch(recipe) then
            table.insert(recipe.spark and groups.spark or groups.other, recipe)
        end
    end
    local function InsertGroup(recipes, spark)
        if #recipes == 0 then
            return
        end
        if not docked and (spark or #groups.spark > 0) then
            Insert('CraftwrightRecipeGroupTemplate', 38, {
                recipes = recipes,
                spark = spark,
                label = L(spark and 'config.spark_gear' or 'config.everything_else'),
            })
        end
        for _, recipe in ipairs(recipes) do
            Insert('CraftwrightRecipeRowTemplate', 28, { recipe = recipe })
            if recipe.key == self.openKey then
                Insert(
                    'CraftwrightRecipeSettingsTemplate',
                    CraftwrightRecipeSettingsMixin.CalculateHeight(not docked, self.more),
                    { recipe = recipe, wide = not docked }
                )
            end
        end
    end
    InsertGroup(groups.spark, true)
    InsertGroup(groups.other, false)
    if #groups.spark + #groups.other == 0 then
        Insert('CraftwrightRecipeLinkTemplate', 40, {
            label = L(self.filter ~= '' and 'config.no_match' or 'config.no_recipes'),
        })
    end

    self.ScrollBox:SetDataProvider(items, ScrollBoxConstants.RetainScrollPosition)
    self:UpdateHeader()
end

function CraftwrightRecipeListMixin:UpdateHeader()
    local single = not self.showCrafters and self.owners[1] or nil
    local on, learned = 0, 0
    for _, owner in ipairs(self.owners) do
        local ownerOn, ownerLearned = Config.CountRecipes(owner.profConfig)
        on, learned = on + ownerOn, learned + ownerLearned
    end

    local header = self.Header
    header.Title:SetText(single and single.title or L('config.all_recipes'))
    local summary = string.format(L('config.summary'), on, learned)
    if single then
        summary = Craftwright.NameAndRealmToName(single.char, true) .. ', ' .. summary
        if single.paused then
            summary = summary .. '  |cffff8040' .. L('config.paused') .. '|r'
        end
    end
    header.Summary:SetText(summary)

    header.AllButton:SetShown(single ~= nil and learned > 0)
    header.AllButton:SetText(L(on == learned and 'config.turn_all_off' or 'config.turn_all_on'))
    header.AllButton:FitToText()
end

-- Something was switched on or off: same recipes, new numbers.
function CraftwrightRecipeListMixin:Update()
    self.ScrollBox:ForEachFrame(function(frame)
        frame:Update()
    end)
    self:UpdateHeader()
end

function CraftwrightRecipeListMixin:OnAllClick()
    SetScanning(self.recipes, not AllOn(self.recipes))
end
