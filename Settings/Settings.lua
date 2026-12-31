-- The options. With LimoUI they are a page in its window, without it a window of our own.
-- What a customer gets to read, and which recipes are offered, is in the Config window.
local Craftwright = select(2, ...)

local C = Craftwright.CONST
local LID = C.TEXT
local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

-------------------------------------------------------------------------------
-- The options
--   key:      where it is saved in DB.settings. Its default is in Consts.lua.
--   type:     'switch', 'choice', 'slider', 'addons' or, without a key, 'crafter_sound' or 'button'
--   OnChange: called with the new value, after it was saved
-------------------------------------------------------------------------------

-- Turns a list of { value, text } into what a choice needs.
local function Choices(list)
    return function()
        return list
    end
end

local function GetSounds()
    local sounds = { { C.DEFAULT_SETTINGS.ping_sound, L('options.default_sound') } }
    local LSM = LibStub('LibSharedMedia-3.0', true)
    if not LSM then
        return sounds
    end
    for _, name in ipairs(LSM:List('sound')) do
        table.insert(sounds, { tostring(LSM:Fetch('sound', name)), name })
    end
    return sounds
end

-- The units are short, since there is little room next to a slider.
local function WithUnit(id)
    return function(value)
        return string.format(L(id), value)
    end
end

local function UpdateButton()
    CraftwrightScannerMenu:RefreshVisibility()
end

local function GetClickOptions()
    local actions = {}
    for _, action in ipairs(C.BUTTON_CLICK_ACTIONS) do
        table.insert(actions, { action.key, L(action.name) })
    end
    local options = {}
    for _, click in ipairs(C.BUTTON_CLICKS) do
        table.insert(options, {
            type = 'choice',
            key = 'button_' .. click,
            name = L('options.' .. click),
            tooltip = L('button.' .. click .. '.tooltip'),
            GetChoices = Choices(actions),
        })
    end
    return options
end

-- Returns the groups of each column.
local function GetColumns()
    local button = {
        name = L('options.button'),
        {
            type = 'choice',
            key = 'button_visibility',
            name = L('options.button.show'),
            tooltip = L('button.show.tooltip'),
            GetChoices = Choices({
                { C.BUTTON_WHILE_SCANNING, L('button.show.scanning') },
                { C.BUTTON_FOR_ORDERS, L('button.show.orders') },
                { C.BUTTON_ALWAYS, L('button.show.always') },
            }),
            OnChange = UpdateButton,
        },
    }
    tAppendAll(button, GetClickOptions())
    tAppendAll(button, {
        {
            type = 'slider',
            key = 'alert_icon_scale',
            name = L('options.button.size'),
            tooltip = L('button.size.tooltip'),
            min = 25,
            max = 200,
            step = 5,
            Format = function(value)
                return value .. ' %'
            end,
            OnChange = function()
                Craftwright.ResizeAlertIcon()
            end,
        },
        {
            type = 'switch',
            key = 'button_hide_in_combat',
            name = L('options.button.hide_in_combat'),
            tooltip = L('button.hide_in_combat.tooltip'),
            OnChange = UpdateButton,
        },
        {
            type = 'switch',
            key = 'button_hide_in_instances',
            name = L('options.button.hide_in_instances'),
            tooltip = L('button.hide_in_instances.tooltip'),
            OnChange = UpdateButton,
        },
        {
            type = 'switch',
            key = 'minimap_button',
            name = L('minimap.show'),
            tooltip = L('minimap.show.tooltip'),
            OnChange = function()
                Craftwright.UpdateMinimapButton()
            end,
        },
    })

    local addons = {
        name = L('options.other_addons'),
        {
            type = 'switch',
            key = 'hide_addon_toggle_button',
            name = L(LID.HIDE_ADDON_TOGGLE_BUTTON_LABEL),
            tooltip = L(LID.HIDE_ADDON_TOGGLE_BUTTON_TOOLTIP),
            OnChange = function()
                Craftwright.UpdateAddonToggleButton()
            end,
        },
        {
            type = 'addons',
            key = 'disabled_addon_whitelist',
            name = L(LID.ADDON_WHITELIST_LABEL),
            tooltip = L(LID.ADDON_WHITELIST_TOOLTIP),
        },
        {
            type = 'button',
            name = L('import.option'),
            tooltip = L('import.option.tooltip'),
            text = L('import.option.button'),
            OnClick = function()
                Craftwright.CraftScanImport.Open()
            end,
        },
    }

    local alerts = {
        name = L('options.alerts'),
        {
            type = 'choice',
            key = 'ping_sound',
            name = L(LID.PING_SOUND_LABEL),
            tooltip = L(LID.PING_SOUND_TOOLTIP),
            missing = L('options.default_sound'),
            GetChoices = GetSounds,
            Preview = Craftwright.Utils.PlayAlertSound,
        },
        {
            type = 'crafter_sound',
            name = '', -- Depends on the crafters
            tooltip = L('options.crafter_sound.tooltip'),
        },
        {
            type = 'choice',
            key = 'banner_direction',
            name = L(LID.BANNER_SIDE_LABEL),
            tooltip = L(LID.BANNER_SIDE_TOOLTIP),
            GetChoices = Choices({ { C.LEFT, L('Left') }, { C.RIGHT, L('Right') } }),
        },
        {
            type = 'slider',
            key = 'banner_timeout',
            name = L(LID.BANNER_TIMEOUT_LABEL),
            tooltip = L(LID.BANNER_TIMEOUT_TOOLTIP),
            min = 1,
            max = 60,
            step = 1,
            Format = WithUnit('options.seconds'),
        },
        {
            type = 'slider',
            key = 'customer_timeout',
            name = L(LID.CUSTOMER_TIMEOUT_LABEL),
            tooltip = L(LID.CUSTOMER_TIMEOUT_TOOLTIP),
            min = 1,
            max = 10,
            step = 1,
            Format = WithUnit('options.minutes'),
        },
        {
            type = 'switch',
            key = 'permissive_matching',
            name = L('Permissive keyword matching'),
            tooltip = L(LID.PERMISSIVE_MATCH_SETTING),
            OnChange = function()
                Craftwright.UpdateHasMatchStyle()
            end,
        },
        {
            type = 'switch',
            key = 'login_reminder',
            name = L('reminder.show'),
            tooltip = L('reminder.show.tooltip'),
        },
        {
            type = 'switch',
            key = 'new_recipe_popup',
            name = L('new_recipes.show'),
            tooltip = L('new_recipes.show.tooltip'),
        },
    }

    local windows = {
        name = L('options.windows'),
        {
            type = 'switch',
            key = 'show_chat_orders_tab',
            name = L('Show chat orders tab'),
            tooltip = L(LID.SHOW_CHAT_ORDER_TAB),
            OnChange = function()
                Craftwright.UpdateShowChatOrdersTab()
            end,
        },
        {
            type = 'switch',
            key = 'worth_learning_tab',
            name = L('worth.tab.show'),
            tooltip = L('worth.tab.show.tooltip'),
            OnChange = function()
                Craftwright.Views:UpdateTabs()
            end,
        },
        {
            type = 'switch',
            key = 'busy_times_tab',
            name = L('busy.tab.show'),
            tooltip = L('busy.tab.show.tooltip'),
            OnChange = function()
                Craftwright.Views:UpdateTabs()
            end,
        },
        {
            type = 'slider',
            key = 'show_button_height',
            name = L('Show button height'),
            tooltip = L('attach_button.move.tooltip'),
            min = 0,
            max = 650,
            step = 5,
            Format = WithUnit('options.pixels'),
            OnChange = function()
                Craftwright.Events:Emit('BUTTON_HEIGHT')
            end,
        },
        {
            type = 'switch',
            key = 'collapse_chat_context',
            name = L('Collapse chat context menu'),
            tooltip = L(LID.COLLAPSE_CHAT_CONTEXT_TOOLTIP),
        },
    }
    if EllesmereUI and EllesmereUI.RegisterSkin then
        table.insert(windows, {
            type = 'switch',
            key = 'ellesmereui_look',
            name = L('look.ellesmereui'),
            tooltip = L('look.ellesmereui.tooltip'),
            OnChange = function(value)
                Craftwright.Events:Emit('LOOK_CHANGED', value)
            end,
        })
    end

    return { { button, addons }, { alerts, windows } }
end

-- Unlike Utils.GetSetting, this knows 'off' from 'not set'.
local function GetValue(option)
    local value = Craftwright.DB.settings[option.key]
    if value == nil then
        value = C.DEFAULT_SETTINGS[option.key]
    end
    return value
end

local function SetValue(option, value)
    if value == GetValue(option) then
        return
    end
    Craftwright.DB.settings[option.key] = value
    if option.OnChange then
        option.OnChange(value)
    end
end

-- The addons that can be picked for an option of type 'addons', and which of them are.
local function AddonList(key)
    local list = {}
    local function GetSelected()
        local selected = Craftwright.DB.settings[key]
        return type(selected) == 'table' and selected or {}
    end
    function list.IsSelected(name)
        return tContains(GetSelected(), name)
    end
    function list.Toggle(name)
        local selected = GetSelected()
        Craftwright.DB.settings[key] = selected
        if tContains(selected, name) then
            tDeleteItem(selected, name)
        else
            table.insert(selected, name)
        end
    end
    function list.GetChoices()
        local choices, found = {}, {}
        for i = 1, C_AddOns.GetNumAddOns() do
            local name = C_AddOns.GetAddOnInfo(i)
            if name ~= 'Craftwright' then
                table.insert(choices, { name, name })
                found[name] = true
            end
        end
        -- List addons that were deleted, so they can be taken out.
        for _, name in ipairs(GetSelected()) do
            if not found[name] then
                table.insert(choices, { name, L('DELETED ') .. name })
            end
        end
        return choices
    end
    function list.Text()
        return string.format(L(LID.MULTI_SELECT_BUTTON_TEXT), #GetSelected())
    end
    return list
end

-- What the button for the alert sound of the crafters does, and what its line says.
local function ToggleCrafterSounds()
    local on, total = Craftwright.CountCraftersWithSound()
    Craftwright.SetSoundForAllCrafters(on < total)
end

local function GetCrafterSounds()
    local on, total = Craftwright.CountCraftersWithSound()
    local isOnForAll = total > 0 and on == total
    local text = L(isOnForAll and 'options.crafter_sound.turn_off' or 'options.crafter_sound.turn_on')
    local isOffForAll = total > 0 and on == 0
    local name = isOffForAll and L('options.crafter_sound.off') or string.format(L('options.crafter_sound.on'), on, total)
    return name, text, isOffForAll, total
end

-------------------------------------------------------------------------------
-- A line of the window: the name of an option, and what changes it
-------------------------------------------------------------------------------

local CONTROL_WIDTH = 205
local SLIDER_WIDTH = 135 -- The value is to the right of it
local MENU_HEIGHT = 400 -- Longer menus scroll

CraftwrightOptionRowMixin = {}

function CraftwrightOptionRowMixin:OnEnter()
    GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
    GameTooltip:SetText(self.option.name, 1, 1, 1)
    GameTooltip:AddLine(self.option.tooltip, nil, nil, nil, true)
    GameTooltip:Show()
end

function CraftwrightOptionRowMixin:OnLeave()
    GameTooltip:Hide()
end

-- CraftwrightSwitchTemplate calls this.
function CraftwrightOptionRowMixin:OnSwitch(on)
    SetValue(self.option, on)
end

local create = {}

function create.switch(row)
    local switch = CreateFrame('CheckButton', nil, row, 'CraftwrightSwitchTemplate')
    switch:SetPoint('RIGHT', -10, 0)
    row.Switch = switch
    row.Refresh = function()
        switch:SetOn(GetValue(row.option) and true or false)
    end
    return switch
end

local function CreateDropdown(row, setup)
    local dropdown = CreateFrame('DropdownButton', nil, row, 'WowStyle1DropdownTemplate')
    dropdown:SetPoint('RIGHT', -10, 0)
    dropdown:SetWidth(CONTROL_WIDTH - 10)
    dropdown:SetupMenu(function(_, menu)
        menu:SetScrollMode(MENU_HEIGHT)
        setup(menu)
    end)
    row.Dropdown = dropdown
    row.Refresh = function()
        dropdown:GenerateMenu() -- Also updates its text
    end
    return dropdown
end

function create.choice(row)
    local option = row.option
    local function IsSelected(value)
        return value == GetValue(option)
    end
    local function Select(value)
        SetValue(option, value)
        if option.Preview then
            option.Preview(value)
            return MenuResponse.Refresh -- Stay open, to try the next one
        end
        return MenuResponse.Close
    end

    local dropdown = CreateDropdown(row, function(menu)
        for _, choice in ipairs(option.GetChoices()) do
            menu:CreateRadio(choice[2], IsSelected, Select, choice[1])
        end
    end)
    if option.missing then
        dropdown:SetDefaultText(option.missing)
    end
    return dropdown
end

-- Which addons stay on when the others are turned off
function create.addons(row)
    local list = AddonList(row.option.key)
    local dropdown = CreateDropdown(row, function(menu)
        for _, choice in ipairs(list.GetChoices()) do
            menu:CreateCheckbox(choice[2], list.IsSelected, list.Toggle, choice[1])
        end
    end)
    dropdown:SetSelectionText(list.Text)
    return dropdown
end

-- Says for how many crafters the alert sound is on, since nothing plays for the others.
function create.crafter_sound(row)
    local button = CreateFrame('Button', nil, row, 'UIPanelButtonTemplate')
    button:SetPoint('RIGHT', -10, 0)
    button:SetSize(CONTROL_WIDTH - 10, 22)
    button:SetMotionScriptsWhileDisabled(true)
    button:SetScript('OnClick', function()
        ToggleCrafterSounds()
        row.Refresh()
    end)
    row.Button = button
    row.Refresh = function()
        local name, text, isOffForAll, total = GetCrafterSounds()
        button:SetEnabled(total > 0)
        button:SetText(text)
        row.option.name = name
        row.Label:SetTextColor((isOffForAll and ORANGE_FONT_COLOR or HIGHLIGHT_FONT_COLOR):GetRGB())
        row.Label:SetText(name)
    end
    return button
end

function create.button(row)
    local button = CreateFrame('Button', nil, row, 'UIPanelButtonTemplate')
    button:SetPoint('RIGHT', -10, 0)
    button:SetSize(CONTROL_WIDTH - 10, 22)
    button:SetText(row.option.text)
    button:SetScript('OnClick', row.option.OnClick)
    row.Button = button
    row.Refresh = nop
    return button
end

function create.slider(row)
    local option = row.option
    local slider = CreateFrame('Frame', nil, row, 'MinimalSliderWithSteppersTemplate')
    slider:SetPoint('LEFT', row, 'RIGHT', -CONTROL_WIDTH, 0)
    slider:SetSize(SLIDER_WIDTH, 20)
    row.Slider = slider

    local function Round(value)
        return math.floor(value + 0.5)
    end
    local formatters = {
        [MinimalSliderWithSteppersMixin.Label.Right] = function(value)
            return option.Format(Round(value))
        end,
    }
    local isRefreshing = false
    row.Refresh = function()
        isRefreshing = true
        local steps = (option.max - option.min) / option.step
        slider:Init(GetValue(option), option.min, option.max, steps, formatters)
        isRefreshing = false
    end
    row.Refresh()
    slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
        if not isRefreshing then
            SetValue(option, Round(value))
        end
    end, row)
    return slider
end

function CraftwrightOptionRowMixin:Init(option)
    self.option = option
    self:EnableMouseMotion(true) -- Only for the tooltip, so the window can be dragged here

    local control = create[option.type](self)
    control:HookScript('OnEnter', function()
        self:OnEnter()
    end)
    control:HookScript('OnLeave', function()
        self:OnLeave()
    end)

    self.Label:SetPoint('LEFT', 10, 0)
    self.Label:SetPoint('RIGHT', option.type == 'switch' and -52 or -CONTROL_WIDTH - 8, 0)
    self.Label:SetText(option.name)
    self.Refresh()
end

-------------------------------------------------------------------------------
-- The window
-------------------------------------------------------------------------------

local MARGIN, TOP, FOOTER = 14, 34, 44
local GAP = 10 -- Between the boxes
local COLUMN_WIDTH = 410
local TITLE_HEIGHT, ROW_HEIGHT = 32, 30

local window = nil

CraftwrightOptionsMixin = {}

function CraftwrightOptionsMixin:OnLoad()
    self.groups, self.rows = {}, {}

    local columns = GetColumns()
    local height = 0
    for i, groups in ipairs(columns) do
        local x, y = MARGIN + (i - 1) * (COLUMN_WIDTH + GAP), TOP
        for _, group in ipairs(groups) do
            y = y + self:AddGroup(group, x, y) + GAP
        end
        height = math.max(height, y - GAP)
    end
    self:SetSize(#columns * (COLUMN_WIDTH + GAP) - GAP + 2 * MARGIN, height + FOOTER)

    self:SetTitle(L('options.title'))
    self.DefaultsButton:SetText(L('options.defaults'))
    self.DefaultsButton:FitToText()
    self.DefaultsButton:SetScript('OnClick', function()
        StaticPopup_Show('CRAFTWRIGHT_DEFAULT_OPTIONS')
    end)
end

-- Returns its height.
function CraftwrightOptionsMixin:AddGroup(group, x, y)
    local box = CreateFrame('Frame', nil, self, 'CraftwrightOptionGroupTemplate')
    local height = TITLE_HEIGHT + #group * ROW_HEIGHT + 6
    box:SetPoint('TOPLEFT', x, -y)
    box:SetSize(COLUMN_WIDTH, height)
    box.Title:SetText(group.name)
    table.insert(self.groups, box)

    for i, option in ipairs(group) do
        local row = CreateFrame('Frame', nil, box, 'CraftwrightOptionRowTemplate')
        row:SetPoint('TOPLEFT', 4, -TITLE_HEIGHT - (i - 1) * ROW_HEIGHT)
        row:SetPoint('RIGHT', -4, 0)
        row:SetHeight(ROW_HEIGHT)
        row:Init(option)
        table.insert(self.rows, row)
    end
    return height
end

function CraftwrightOptionsMixin:OnShow()
    self:Raise() -- In front of our other windows
    self:Refresh()
end

function CraftwrightOptionsMixin:Refresh()
    for _, row in ipairs(self.rows) do
        row.Refresh()
    end
end

local function RestoreDefaults()
    for _, groups in ipairs(GetColumns()) do
        for _, group in ipairs(groups) do
            for _, option in ipairs(group) do
                -- The list of addons is the player's own work, so it stays.
                if option.key and option.type ~= 'addons' then
                    SetValue(option, C.DEFAULT_SETTINGS[option.key])
                end
            end
        end
    end
    Craftwright.Settings:Refresh()
end

Craftwright.Settings = {}

function Craftwright.Settings:Open()
    if LimoUI_TogglePage then
        LimoUI_TogglePage('Craftwright') -- Also closes it again
        return
    end
    if not window then
        window = CreateFrame('Frame', 'Craftwright_Options', UIParent, 'CraftwrightOptionsTemplate')
        Craftwright.Frames.makeMovable(window)
        table.insert(UISpecialFrames, 'Craftwright_Options') -- Make 'esc' close the window
        Craftwright.Events:Emit('SKIN_FRAME', 'OptionsWindow', window)
    end
    window:Show()
end

function Craftwright.Settings:Toggle()
    if window and window:IsShown() then
        window:Hide()
    else
        self:Open()
    end
end

-- Call when something else changed an option.
function Craftwright.Settings:Refresh()
    if window and window:IsShown() then
        window:Refresh()
    end
    if LimoUI_Refresh then
        LimoUI_Refresh() -- Does nothing if its window is closed
    end
end

-------------------------------------------------------------------------------
-- The same options as a page in LimoUI, which draws it itself
-------------------------------------------------------------------------------

local function ToPageOption(option)
    local page = { type = option.type, name = option.name, tooltip = option.tooltip }
    if option.type == 'addons' then
        local list = AddonList(option.key)
        page.type = 'multi'
        page.choices, page.get, page.text = list.GetChoices, list.IsSelected, list.Text
        page.set = list.Toggle -- Only called with the other state
    elseif option.type == 'crafter_sound' then
        page.type = 'button'
        page.name = function()
            local name, _, isOffForAll = GetCrafterSounds()
            return isOffForAll and ORANGE_FONT_COLOR:WrapTextInColorCode(name) or name
        end
        page.text = function()
            local _, text = GetCrafterSounds()
            return text
        end
        page.onClick = ToggleCrafterSounds
    elseif option.type == 'button' then
        page.text, page.onClick = option.text, option.OnClick
    else
        page.get = function()
            local value = GetValue(option)
            if option.type == 'switch' then
                return value and true or false
            end
            return value
        end
        page.set = function(value)
            SetValue(option, value)
            if option.Preview then
                option.Preview(value)
            end
        end
        page.min, page.max, page.step, page.format = option.min, option.max, option.step, option.Format
        if option.type == 'choice' then
            page.choices = function()
                local choices = option.GetChoices()
                if not option.missing then
                    return choices
                end
                -- A saved sound that is gone still has to be shown as something.
                local value = GetValue(option)
                for _, choice in ipairs(choices) do
                    if choice[1] == value then
                        return choices
                    end
                end
                local all = { { value, option.missing } }
                tAppendAll(all, choices)
                return all
            end
        end
    end
    -- LimoUI offers the reload itself, so it is not asked for here.
    if option.key == 'ellesmereui_look' then
        page.reload = true
        page.set = function(value)
            Craftwright.DB.settings[option.key] = value
        end
    end
    return page
end

local function AddLimoUIPage()
    local groups = {}
    for _, column in ipairs(GetColumns()) do
        for _, group in ipairs(column) do
            local options = {}
            for _, option in ipairs(group) do
                table.insert(options, ToPageOption(option))
            end
            table.insert(groups, { title = group.name, options = options })
        end
    end
    -- Our own windows have these two: at the bottom of the options, and on Chat Orders.
    table.insert(groups[#groups].options, {
        type = 'button',
        name = L('news.title.all'),
        text = L('Release Notes'),
        onClick = Craftwright_ReleaseNotesButtonMixin.OnClick,
    })
    table.insert(groups[#groups].options, {
        type = 'button',
        name = L('options.title'),
        text = L('options.defaults'),
        onClick = function()
            StaticPopup_Show('CRAFTWRIGHT_DEFAULT_OPTIONS')
        end,
    })

    LimoUIPages = LimoUIPages or {}
    LimoUIPages.Craftwright = {
        open = function()
            Craftwright.ToggleOrdersPage()
        end,
        groups = groups,
    }
end

-------------------------------------------------------------------------------
-- The page in the game's own options, which only leads here
-------------------------------------------------------------------------------

Craftwright.Utils.onLoad(function()
    StaticPopupDialogs['CRAFTWRIGHT_DEFAULT_OPTIONS'] = {
        text = L('options.defaults.confirm'),
        button1 = YES,
        button2 = NO,
        OnAccept = RestoreDefaults,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }

    local page = CreateFrame('Frame')
    page:Hide()
    -- The game calls these on every page.
    page.OnCommit = nop
    page.OnDefault = nop
    page.OnRefresh = nop

    local text = page:CreateFontString(nil, 'ARTWORK', 'GameFontHighlight')
    text:SetPoint('TOPLEFT', 16, -16)
    text:SetText(L('options.moved'))

    local button = CreateFrame('Button', nil, page, 'UIPanelButtonTemplate')
    button:SetPoint('TOPLEFT', text, 'BOTTOMLEFT', 0, -12)
    button:SetSize(120, 22)
    button:SetText(L('options.open'))
    button:FitToText()
    button:SetScript('OnClick', function()
        -- The game doesn't let addons close its options in combat.
        if not InCombatLockdown() then
            HideUIPanel(SettingsPanel)
        end
        Craftwright.Settings:Open()
    end)

    Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(page, L('Craftwright')))

    AddLimoUIPage()
end)
