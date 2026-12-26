-- Notices newly learned recipes, and asks in a small window whether to scan chat for them.
--
-- The game tells us which recipe it is, so the profession does not have to be opened. Only
-- when we don't know the profession yet, it has to be opened once.
local Craftwright = select(2, ...)

local C = Craftwright.CONST
local STATES = C.RECIPE_STATES
local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

local Config = Craftwright.Config

local MAX_ROWS = 8
local ROW_HEIGHT = 26

local learned = {} -- Recipes from the game's event that we have not looked at yet
local recipes = {} -- In the window: { recipeID, profID, name, icon, itemID }
local unopened = {} -- Professions to open first: { professionID, name, recipeIDs }
local firstTime = nil -- The profession that was opened for the first time, if the window is about that
local missed = false -- Whether the game kept a recipe secret
local window = nil

-------------------------------------------------------------------------------
-- What was learned
-------------------------------------------------------------------------------

local function GetCharacter()
    return Craftwright.DB.characters[Craftwright.GetPlayerName(true)]
end

local function GetRecipeConfig(profID, recipeID)
    local character = GetCharacter()
    local profConfig = character and character.professions[profID]
    return profConfig and profConfig.recipes and profConfig.recipes[recipeID]
end

-- Decor is saved with the current expansion, so the recipe can be in another version of
-- the profession than the game says.
local function FindRecipe(parentProfID, recipeID)
    for profID, profConfig in pairs(GetCharacter().professions) do
        if profConfig.parentProfID == parentProfID and GetRecipeConfig(profID, recipeID) then
            return profID, profConfig.recipes[recipeID]
        end
    end
end

local function AddToWindow(profID, recipeID)
    -- Not GetSetting, which takes 'off' for 'not set' and returns the default.
    if Craftwright.DB.settings.new_recipe_popup == false then
        return
    end
    for _, recipe in ipairs(recipes) do
        if recipe.recipeID == recipeID then
            return
        end
    end
    local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
    if info then
        local itemIDs = Craftwright.Utils.GetOutputItems(info)
        table.insert(recipes, {
            recipeID = recipeID,
            profID = profID,
            name = info.name,
            icon = info.icon,
            itemID = itemIDs and itemIDs[1],
        })
    end
end

local function AddUnopened(profInfo, recipeID)
    for _, profession in ipairs(unopened) do
        if profession.professionID == profInfo.parentProfessionID then
            table.insert(profession.recipeIDs, recipeID)
            return
        end
    end
    table.insert(unopened, {
        professionID = profInfo.parentProfessionID,
        name = Craftwright.Utils.ProfessionNameByID(profInfo.parentProfessionID),
        recipeIDs = { recipeID },
    })
end

local UpdateWindow

-- A recipe that the game did not list before. As when scanning the profession, only items
-- that bind matter, because nobody orders the others.
local function AddUnlisted(profID, recipeID)
    local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
    if not info or info.isRecraft or not info.hyperlink then
        return
    end
    local item = Item:CreateFromItemLink(info.hyperlink)
    if item:IsItemEmpty() then
        return
    end
    item:ContinueOnItemLoad(function()
        local bindType = select(14, C_Item.GetItemInfo(item:GetItemLink()))
        local profConfig = GetCharacter().professions[profID]
        if bindType == 0 or not profConfig or profConfig.recipes[recipeID] then
            return
        end
        profConfig.recipes[recipeID] = { scan_state = STATES.PENDING_REVIEW }
        AddToWindow(profID, recipeID)
        Config.UpdateProfession(Craftwright.GetPlayerName(true), profID, profConfig)
        UpdateWindow()
    end)
end

local function OnRecipeLearned(recipeID)
    local profInfo = C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
    local parentProfID = profInfo and profInfo.parentProfessionID
    -- The keywords tell the crafting professions from those that only gather.
    if not parentProfID or not C.PROFESSION_DEFAULT_KEYWORDS[parentProfID] then
        return
    end

    local char, character = Craftwright.GetPlayerName(true), GetCharacter()
    local options = character and character.parent_professions[parentProfID]
    if options and options.character_disabled then
        return
    end
    -- If the crafter is turned off, recipes are still noticed, but there is nothing to ask.
    local ask = not options or options.scanning_enabled

    local profConfig = character and character.professions[profInfo.professionID]
    if not options or not profConfig or not profConfig.recipes then
        if ask then
            AddUnopened(profInfo, recipeID)
        end
        return
    end

    local profID, recipeConfig = FindRecipe(parentProfID, recipeID)
    if not recipeConfig then
        AddUnlisted(profInfo.professionID, recipeID)
    elseif recipeConfig.scan_state == STATES.UNLEARNED then
        -- A new rank of a recipe we already had keeps its state.
        recipeConfig.scan_state = STATES.PENDING_REVIEW
        if ask then
            AddToWindow(profID, recipeID)
        end
        Config.UpdateProfession(char, profID, character.professions[profID])
    end
end

-- The professions that a character said 'Not now' to, so we don't ask twice
local function GetAsked()
    local asked = Craftwright.Utils.saved(Craftwright.DB.settings, 'asked_professions', {})
    return Craftwright.Utils.saved(asked, Craftwright.GetPlayerName(true), {})
end

-- The first time a crafter opens a profession, nothing is scanned yet. Ask about everything
-- they have learned in the current expansion.
local function AskFirstTime()
    local info = C_TradeSkillUI.GetBaseProfessionInfo()
    local parentProfID = info and info.professionID
    local character = GetCharacter()
    local options = character and character.parent_professions[parentProfID]
    if
        not options
        or options.character_disabled
        or not options.scanning_enabled
        or GetAsked()[parentProfID]
    then
        return
    end

    local new = {}
    for profID, profConfig in pairs(character.professions) do
        if profConfig.parentProfID == parentProfID then
            for recipeID, recipeConfig in pairs(profConfig.recipes or {}) do
                local state = recipeConfig.scan_state
                if state == STATES.SCANNING_ON or state == STATES.SCANNING_OFF then
                    return -- It was set up before, or imported.
                elseif
                    state == STATES.PENDING_REVIEW and Craftwright.Utils.IsCurrentExpansion(profID)
                then
                    table.insert(new, { profID = profID, recipeID = recipeID })
                end
            end
        end
    end
    for _, recipe in ipairs(new) do
        AddToWindow(recipe.profID, recipe.recipeID)
    end
    if #new > 0 and #recipes > 0 then
        firstTime = parentProfID
        table.sort(recipes, function(a, b)
            return a.name < b.name
        end)
    end
end

-- Once a profession was opened, its recipes are known.
local function OnProfessionScanned()
    for i = #unopened, 1, -1 do
        local remaining = {}
        for _, recipeID in ipairs(unopened[i].recipeIDs) do
            local profInfo = C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
            local character = GetCharacter()
            if not character or not character.professions[profInfo.professionID] then
                table.insert(remaining, recipeID) -- Another profession was opened.
            else
                local profID, recipeConfig = FindRecipe(profInfo.parentProfessionID, recipeID)
                if recipeConfig and recipeConfig.scan_state == STATES.PENDING_REVIEW then
                    AddToWindow(profID, recipeID)
                end
            end
        end
        unopened[i].recipeIDs = remaining
        if #remaining == 0 then
            table.remove(unopened, i)
        end
    end
    AskFirstTime()
    UpdateWindow()
end

-- Looks for recipes that were learned while the game kept them secret.
local function FindMissed()
    missed = false
    local character = GetCharacter()
    for _, profConfig in pairs(character and character.professions or {}) do
        local unlearned = {}
        for recipeID, recipeConfig in pairs(profConfig.recipes or {}) do
            if recipeConfig.scan_state == STATES.UNLEARNED then
                table.insert(unlearned, recipeID)
            end
        end
        local perFrame = 25
        Craftwright.TimeSlice(unlearned, perFrame, function(_, recipeID)
            local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
            if info and info.learned then
                OnRecipeLearned(recipeID)
            end
        end, UpdateWindow)
    end
end

-------------------------------------------------------------------------------
-- The window
-------------------------------------------------------------------------------

CraftwrightNewRecipeRowMixin = {}

function CraftwrightNewRecipeRowMixin:Init(recipe, hasSwitch)
    self.recipe = recipe
    local on = GetRecipeConfig(recipe.profID, recipe.recipeID).scan_state == STATES.SCANNING_ON
    self.Icon:SetTexture(recipe.icon)
    self.Name:SetText(Craftwright.AddSparkMark(recipe.recipeID, recipe.name))
    if Craftwright.IsSparkGear(recipe.recipeID) then
        self.Name:SetTextColor(C.SPARK_COLOR:GetRGB())
    else
        self.Name:SetTextColor(1, 1, 1)
    end
    self.Switch:SetShown(hasSwitch)
    self.Switch:SetOn(on)
end

function CraftwrightNewRecipeRowMixin:OnSwitch(on)
    local recipe = self.recipe
    Config.SetScanning(Craftwright.GetPlayerName(true), recipe.profID, { recipe.recipeID }, on)
end

function CraftwrightNewRecipeRowMixin:OnEnter()
    if self.recipe.itemID then
        GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
        GameTooltip:SetItemByID(self.recipe.itemID)
        GameTooltip:Show()
    end
end

function CraftwrightNewRecipeRowMixin:OnLeave()
    GameTooltip:Hide()
end

local function ScanAll()
    local byProfession = {}
    for _, recipe in ipairs(recipes) do
        byProfession[recipe.profID] = byProfession[recipe.profID] or {}
        table.insert(byProfession[recipe.profID], recipe.recipeID)
    end
    recipes = {} -- First, since every change updates the window.
    firstTime = nil
    for profID, recipeIDs in pairs(byProfession) do
        Config.SetScanning(Craftwright.GetPlayerName(true), profID, recipeIDs, true)
    end
    UpdateWindow()
end

-- The recipes stay as 'Not scanned yet' in the Config window.
local function Dismiss()
    if #recipes > 0 then
        recipes = {}
        if firstTime then
            GetAsked()[firstTime] = true
            firstTime = nil
        end
    else
        table.remove(unopened, 1)
    end
    UpdateWindow()
end

local function CreateWindow()
    window = CreateFrame('Frame', 'Craftwright_NewRecipes', UIParent, 'CraftwrightNewRecipesTemplate')
    window.rows = {}
    window.ClosePanelButton:SetScript('OnClick', Dismiss)
    window.LaterButton:SetScript('OnClick', Dismiss)
    window.ScanButton:SetScript('OnClick', function()
        if #recipes > 0 then
            ScanAll()
        else
            local professionID = unopened[1].professionID
            Craftwright.OpenProfession(professionID)
            -- If it is open already, all it needs is another look.
            if ProfessionsFrame:IsShown() then
                Craftwright.Events:Emit('TRADESKILL_OPENED')
            end
        end
    end)
    -- 'Esc' does not close it: it would go away along with the trainer or the profession
    -- window, before you have seen it.
    Craftwright.Frames.makeMovable(window, 'new_recipes_position')
    Craftwright.Events:Emit('SKIN_FRAME', 'NewRecipes', window)
end

local function SetButtons(action, later)
    window.ScanButton:SetShown(action ~= nil)
    window.ScanButton:SetText(action or '')
    window.ScanButton:SetWidth(math.max(100, window.ScanButton:GetTextWidth() + 30))
    window.LaterButton:SetText(L(later))
end

-- Returns the height of the rows.
local function ShowRecipes()
    local many = #recipes > 1
    window:SetTitle(L(many and 'new_recipes.title_many' or 'new_recipes.title'))
    window.Message:SetText(L(many and 'new_recipes.ask_many' or 'new_recipes.ask'))
    if firstTime then
        local name = Craftwright.Utils.ProfessionNameByID(firstTime)
        window:SetTitle(name)
        window.Message:SetText(string.format(L('new_recipes.ask_first'), #recipes))
    end

    local allOn = true
    for i, recipe in ipairs(recipes) do
        local config = GetRecipeConfig(recipe.profID, recipe.recipeID)
        allOn = allOn and config.scan_state == STATES.SCANNING_ON
        if i <= MAX_ROWS then
            local row = window.rows[i]
            if not row then
                row = CreateFrame('Frame', nil, window, 'CraftwrightNewRecipeRowTemplate')
                row:SetPoint('TOPLEFT', window.Message, 'BOTTOMLEFT', 0, -8 - (i - 1) * ROW_HEIGHT)
                window.rows[i] = row
            end
            row:Init(recipe, many)
            row:Show()
        end
    end

    if allOn then
        SetButtons(nil, 'new_recipes.close')
    else
        SetButtons(L(many and 'new_recipes.scan_all' or 'new_recipes.scan'), 'new_recipes.later')
    end

    local height = 8 + math.min(#recipes, MAX_ROWS) * ROW_HEIGHT
    if #recipes > MAX_ROWS then
        window.More:SetText(string.format(L('new_recipes.more'), #recipes - MAX_ROWS))
        window.More:SetPoint('TOPLEFT', window.Message, 'BOTTOMLEFT', 0, -height - 4)
        window.More:Show()
        height = height + 20
    end
    return height
end

UpdateWindow = function()
    -- They can be gone by now, such as when the crafter was removed.
    for i = #recipes, 1, -1 do
        local config = GetRecipeConfig(recipes[i].profID, recipes[i].recipeID)
        if not config or config.scan_state == STATES.UNLEARNED then
            table.remove(recipes, i)
        end
    end

    if #recipes == 0 then
        firstTime = nil
    end

    local isOn = Craftwright.DB.settings.new_recipe_popup ~= false
    if not isOn or (#recipes == 0 and #unopened == 0) then
        if window then
            window:Hide()
        end
        return
    end
    if InCombatLockdown() and not (window and window:IsShown()) then
        return -- PLAYER_REGEN_ENABLED brings us back.
    end

    if not window then
        CreateWindow()
    end
    for _, row in ipairs(window.rows) do
        row:Hide()
    end
    window.More:Hide()

    local height = 0
    if #recipes > 0 then
        height = ShowRecipes()
    else
        local name = unopened[1].name
        window:SetTitle(L('new_recipes.title_many'))
        window.Message:SetText(string.format(L('new_recipes.unopened'), name))
        SetButtons(string.format(L('new_recipes.open'), name), 'new_recipes.later')
    end
    window:SetHeight(36 + window.Message:GetStringHeight() + height + 48)
    window:Show()
end

-------------------------------------------------------------------------------

Craftwright.Utils.onLoad(function()
    local frame = CreateFrame('Frame')
    frame:RegisterEvent('NEW_RECIPE_LEARNED')
    frame:RegisterEvent('PLAYER_REGEN_ENABLED')
    frame:SetScript('OnEvent', function(_, event, recipeID)
        if event == 'PLAYER_REGEN_ENABLED' then
            if missed then
                FindMissed()
            end
            UpdateWindow()
        elseif issecretvalue(recipeID) then
            missed = true
        else
            table.insert(learned, recipeID)
            if #learned == 1 then
                C_Timer.After(0.5, function() -- A trainer can teach several at once.
                    local new = learned
                    learned = {}
                    for _, id in ipairs(new) do
                        OnRecipeLearned(id)
                    end
                    UpdateWindow()
                end)
            end
        end
    end)

    Craftwright.Events:Register('PROFESSION_SCAN_COMPLETE', OnProfessionScanned)
    -- Turned on or off in the Config window or the Professions tab, or known as spark gear by now
    Craftwright.Events:Register({ 'SCANNING_CHANGED', 'RECIPES_CHANGED', 'SPARK_GEAR_LOADED' }, function()
        if window and window:IsShown() then
            UpdateWindow()
        end
    end)
end)
