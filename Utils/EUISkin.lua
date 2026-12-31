-- Paints Craftwright in the EllesmereUI (EUI) look through EUI's public skinning
-- API (EllesmereUI/SKINNING_API.md). Without EUI, or with the look turned off in our
-- options or in EUI's, nothing here runs and Craftwright keeps the Blizzard look.
--
-- No color is hardcoded where EUI has one: the accent is read live, so it
-- follows EUI's accent setting (e.g. the class color of the current character).
--
-- Windows that are built on demand announce themselves with a 'SKIN_FRAME'
-- event. Everything else exists by the time we log in.
local Craftwright = select(2, ...)

local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

local S = nil -- EUI's skinning functions, handed to us when it is ready.

-- The window background: dark stone, lit in the accent color under the title and
-- in the bottom corners. Tune the look here. The art itself is made by
-- scripts/make_craftwright_textures.py in the workspace.
local MEDIA = 'Interface\\AddOns\\Craftwright\\Media\\'
local PANE = { 0, 0, 0, 0.28 } -- The boxes that hold the lists: r, g, b, opacity
local GLOW_TOP, GLOW_CORNER = 0.12, 0.22 -- Opacity
local TITLE_HEIGHT = 25 -- EUI's dark title strip, which we leave alone

-- What we have already painted, kept outside the frames themselves.
local done = setmetatable({}, { __mode = 'k' })
local function Once(frame)
    if not frame or done[frame] then
        return false
    end
    done[frame] = true
    return true
end

-------------------------------------------------------------------------------
-- Accent color
-------------------------------------------------------------------------------

local accentPainters = {}

local function PaintAccents()
    local r, g, b = S.GetAccentColor()
    for _, paint in ipairs(accentPainters) do
        paint(r, g, b)
    end
end

-- Run now, and again whenever the accent color changes.
local function WithAccent(paint)
    table.insert(accentPainters, paint)
    paint(S.GetAccentColor())
end

local function AccentText(fontString)
    if Once(fontString) then
        WithAccent(function(r, g, b)
            fontString:SetTextColor(r, g, b)
        end)
    end
end

-- Recolor Blizzard's gold art. It has to lose its own color first.
local function AccentTexture(texture)
    if Once(texture) then
        texture:SetDesaturated(true)
        WithAccent(function(r, g, b)
            texture:SetVertexColor(r, g, b, 1)
        end)
    end
end

-------------------------------------------------------------------------------
-- Building blocks
-------------------------------------------------------------------------------

local function Gray(texture)
    if texture then
        texture:SetDesaturated(true)
    end
end

local function FlatHighlight(texture, row)
    if Once(texture) then
        texture:SetColorTexture(1, 1, 1, 0.08)
        texture:SetBlendMode('BLEND')
        texture:SetAlpha(1)
        texture:ClearAllPoints()
        texture:SetAllPoints(row)
    end
end

-- A dark bordered box behind a frame's content.
local function Box(parent, left, top, right, bottom)
    local box = CreateFrame('Frame', nil, parent)
    box:SetFrameLevel(parent:GetFrameLevel())
    box:SetPoint('TOPLEFT', left or 0, top or 0)
    box:SetPoint('BOTTOMRIGHT', right or 0, bottom or 0)
    S.Panel(box, { inset = true })
    return box
end

-- EUI keeps clearing the art on frames it has painted. So everything we draw
-- ourselves goes on a frame of its own, at the same level.
local function Layer(parent)
    local layer = CreateFrame('Frame', nil, parent)
    layer:SetFrameLevel(parent:GetFrameLevel())
    layer:SetAllPoints(parent)
    return layer
end

-- A see-through bordered box for the lists, so the window background shows.
local function Pane(parent, left, top, right, bottom)
    local pane = CreateFrame('Frame', nil, parent)
    pane:SetFrameLevel(parent:GetFrameLevel())
    pane:SetPoint('TOPLEFT', left or 0, top or 0)
    pane:SetPoint('BOTTOMRIGHT', right or 0, bottom or 0)
    S.Panel(pane, { noBg = true })

    local fill = Layer(pane):CreateTexture(nil, 'BACKGROUND', nil, -3)
    fill:SetColorTexture(unpack(PANE))
    fill:SetAllPoints()
end

-- glowSize: how far the light reaches into the window
local function Backdrop(frame, glowSize)
    local layer = Layer(frame)

    local stone = layer:CreateTexture(nil, 'BACKGROUND', nil, -5)
    stone:SetTexture(MEDIA .. 'stone.png', 'REPEAT', 'REPEAT')
    stone:SetHorizTile(true)
    stone:SetVertTile(true)
    stone:SetPoint('TOPLEFT', 2, -TITLE_HEIGHT)
    stone:SetPoint('BOTTOMRIGHT', -2, 2)

    local top = layer:CreateTexture(nil, 'BACKGROUND', nil, -4)
    top:SetColorTexture(1, 1, 1, 1)
    top:SetPoint('TOPLEFT', stone)
    top:SetPoint('TOPRIGHT', stone)
    top:SetHeight(glowSize / 3)

    local left = layer:CreateTexture(nil, 'BACKGROUND', nil, -4)
    left:SetTexture(MEDIA .. 'corner-glow.png')
    left:SetPoint('BOTTOMLEFT', stone)
    left:SetSize(glowSize, glowSize)

    local right = layer:CreateTexture(nil, 'BACKGROUND', nil, -4)
    right:SetTexture(MEDIA .. 'corner-glow.png')
    right:SetTexCoord(1, 0, 0, 1) -- Mirrored
    right:SetPoint('BOTTOMRIGHT', stone)
    right:SetSize(glowSize, glowSize)

    local line = layer:CreateTexture(nil, 'BACKGROUND', nil, -3)
    line:SetPoint('TOPLEFT', stone)
    line:SetPoint('TOPRIGHT', stone)
    PixelUtil.SetHeight(line, 1, 1)

    WithAccent(function(r, g, b)
        top:SetGradient('VERTICAL', CreateColor(r, g, b, 0), CreateColor(r, g, b, GLOW_TOP))
        left:SetVertexColor(r, g, b, GLOW_CORNER)
        right:SetVertexColor(r, g, b, GLOW_CORNER)
        line:SetColorTexture(r, g, b, 0.4)
    end)
end

local function Button(button)
    if button then
        S.Button(button)
        S.StateButtonLabel(button)
    end
end

local function Tab(tab)
    if tab then
        S.Tab(tab)
        S.SetTabSelection(tab, false) -- They open other windows, so none is ever 'active'.
    end
end

-- 'inset' is the gap between the clickable frame and the visible box.
local function CheckBox(checkBox, inset)
    if not Once(checkBox) then
        return
    end
    for _, getter in ipairs({ 'GetNormalTexture', 'GetPushedTexture', 'GetHighlightTexture' }) do
        local texture = checkBox[getter](checkBox)
        if texture then
            texture:SetAlpha(0)
        end
    end
    Box(checkBox, inset, -inset, -inset, inset)
    AccentTexture(checkBox:GetCheckedTexture())
end

local function Window(frame)
    if not Once(frame) then
        return
    end
    S.Shell(frame)
    Backdrop(frame, 260)
    if frame.NineSlice then
        S.FadeNineSlice(frame.NineSlice)
    end
    if frame.Bg then
        frame.Bg:SetAlpha(0)
    end
    if frame.PortraitContainer then
        frame.PortraitContainer:SetAlpha(0)
    end
    if frame.TitleContainer then
        S.White(frame.TitleContainer.TitleText)
    end
    S.CloseButton(frame.CloseButton or frame.ClosePanelButton)
end

local INPUT_ART = {
    'TopLeftTex',
    'TopRightTex',
    'TopTex',
    'BottomLeftTex',
    'BottomRightTex',
    'BottomTex',
    'LeftTex',
    'RightTex',
    'MiddleTex',
}

-- A multi-line text input (InputScrollFrameTemplate).
local function Input(input)
    if not Once(input) then
        return
    end
    for _, key in ipairs(INPUT_ART) do
        if input[key] then
            input[key]:SetTexture(nil)
        end
    end
    Box(input, -5, 5, 5, -5)
    if input.ScrollBar then
        S.ScrollBar(input.ScrollBar)
    end

    -- Craftwright marks invalid input by turning the art we just removed red.
    local icon = input.ValidationIcon
    if icon then
        local invalid = input:CreateTexture(nil, 'BORDER')
        invalid:SetColorTexture(1, 0, 0, 0.2)
        invalid:SetPoint('TOPLEFT', -5, 5)
        invalid:SetPoint('BOTTOMRIGHT', 5, -5)
        invalid:SetShown(icon.error ~= nil)
        hooksecurefunc(icon, 'Error', function()
            invalid:Show()
        end)
        hooksecurefunc(icon, 'Clear', function()
            invalid:Hide()
        end)
    end
end

local function EachRow(scrollBox, paint)
    ScrollUtil.AddInitializedFrameCallback(scrollBox, function(_, row)
        paint(row)
    end, nil, false)
    if scrollBox:HasView() then
        scrollBox:ForEachFrame(function(row)
            paint(row)
        end)
    end
end

-------------------------------------------------------------------------------
-- Chat Orders window
-------------------------------------------------------------------------------

local function OrderRow(row)
    FlatHighlight(row.HighlightTexture, row)
    local selected = row.SelectedTexture -- Only in the analytics list
    if Once(selected) then
        WithAccent(function(r, g, b)
            selected:SetColorTexture(r, g, b, 0.15)
        end)
    end
end

local function CrafterRow(row)
    if Once(row) then
        FlatHighlight(row.HoverBackground, row)
        CheckBox(row.EnabledCheckBox, 2)
        S.SquareIcon(row.ProfessionIcon, row)
    end
end

local function ItemCell(cell)
    if Once(cell) then
        cell.IconBorder:SetAlpha(0)
        S.SquareIcon(cell.Icon, cell)
    end
end

local function TableHeaders(list)
    for _, header in ipairs({ list.HeaderContainer:GetChildren() }) do
        if header.Arrow then
            AccentTexture(header.Arrow)
        end
    end
end

local function OrderTable(list)
    list.Background:SetAlpha(0)
    S.FadeNineSlice(list.NineSlice)
    S.ScrollBar(list.ScrollBar)
    S.White(list.ResultsText, 0.6, 0.6, 0.6)
    Pane(list)
    EachRow(list.ScrollBox, OrderRow)
end

local function OrdersPage(page)
    Window(page)

    Button(page.SettingsButton)
    Button(page.ConfigButton)
    Button(page.ReleaseNotesButton)
    Button(page.GettingStartedButton)

    local browse = page.BrowseFrame
    Button(browse.AddonToggleButton)
    Button(browse.ResetAnalyticsButton)
    Button(browse.CustomExplanationsButton)
    CheckBox(browse.BusyCheckButton, 2)
    S.White(browse.BusyCheckButton.Text)
    for _, tab in ipairs(browse.viewTabs) do
        S.Tab(tab)
        S.SetTabSelection(tab, tab.selected)
        hooksecurefunc(tab, 'SetSelected', function(_, selected)
            S.SetTabSelection(tab, selected)
        end)
    end

    -- There is no portrait in this look, so the tabs start further left.
    browse.viewTabs[1]:SetPoint('BOTTOMLEFT', browse, 'TOPLEFT', 6, -57)

    -- The Crafters tab: crafters and linked accounts, and the bar above the orders.
    local crafters, accounts = browse.CraftersPage.CrafterList, browse.CraftersPage.LinkedAccountList
    local bar = browse.AllCraftersBar
    for _, box in ipairs({ crafters, accounts, bar }) do
        box.Background:SetAlpha(0)
        S.FadeNineSlice(box.NineSlice)
        Pane(box)
    end

    for _, all in ipairs({ crafters.CrafterListAllButton, bar }) do
        AccentText(all.CrafterName)
        FlatHighlight(all.HoverBackground, all)
        CheckBox(all.EnabledCheckBox, 2)
        -- The 'some are on' dash is only created when the row is first set up.
        AccentTexture(all.EnabledCheckBox.indeterminate_texture)
        hooksecurefunc(all, 'Setup', function()
            AccentTexture(all.EnabledCheckBox.indeterminate_texture)
        end)
    end
    for _, key in ipairs({ 'Scan', 'Crafter', 'Profession', 'Banner', 'Sound', 'Warband' }) do
        S.White(crafters[key .. 'Header'], 0.74, 0.74, 0.74) -- Like the headers of the lists
    end
    S.ScrollBar(crafters.ScrollBar)
    EachRow(crafters.ScrollBox, CrafterRow)

    AccentText(accounts.Title)
    S.ScrollBar(accounts.ScrollBar)
    EachRow(accounts.ScrollBox, function(row)
        FlatHighlight(row.HoverBackground, row)
    end)
    Button(accounts.LinkAccountButton)
    for _, proxy in ipairs({ accounts.ProxyReceiveEnabled, accounts.ProxySendEnabled }) do
        CheckBox(proxy, 2)
        S.White(proxy.Text)
    end

    -- Right: orders and analytics. The cells are made as rows show up.
    OrderTable(browse.OrderList)
    OrderTable(browse.AnalyticsTable)
    hooksecurefunc(CraftwrightCrafterTableCellItemNameMixin, 'Populate', ItemCell)
    hooksecurefunc(CraftwrightAnalyticsCellItemNameMixin, 'Populate', ItemCell)
    hooksecurefunc(CraftwrightHistoryCellItemMixin, 'Populate', ItemCell)

    -- The headers of the analytics are only made once they are turned on.
    local function PaintHeaders()
        TableHeaders(browse.OrderList)
        TableHeaders(browse.AnalyticsTable)
    end
    PaintHeaders()
    hooksecurefunc(page, 'EnableAnalytics', PaintHeaders)
    page:HookScript('OnShow', function()
        PaintAccents()
        PaintHeaders()
    end)

    -- Bottom: one tab per profession of the current character.
    local i = 1
    while _G['CraftwrightOpenChatOrdersButton' .. i] do
        Tab(_G['CraftwrightOpenChatOrdersButton' .. i])
        i = i + 1
    end
end

-------------------------------------------------------------------------------
-- Config window
-------------------------------------------------------------------------------

local function InfoIcon(info)
    if info then
        Gray(info.I)
        Gray(info.H)
    end
end

-- The option panels are nested frames of the same few templates, so walk them.
local function Options(frame)
    for _, child in ipairs({ frame:GetChildren() }) do
        local isField = child.Expression or child.Slider or child.Act
        if child.Title then
            if isField then
                S.White(child.Title)
            else
                AccentText(child.Title)
            end
        end
        InfoIcon(child.Info)

        if child.Expression then
            Input(child.Expression)
        elseif child.Act then
            CheckBox(child.Act, 5)
        elseif child.Slider then
            local thumb = child.Slider.Slider and child.Slider.Slider.Thumb
            if thumb then
                AccentTexture(thumb)
            end
        elseif child.Track then
            S.ScrollBar(child)
        elseif child:IsObjectType('Button') and child.Left and child.Middle and child.Right then
            Button(child)
        elseif not child.ScrollTarget then -- The rows of a list are handled by EachRow
            Options(child)
        end
    end
end

local function TagRow(row)
    if Once(row) then
        Gray(row.HeaderDivider)
        AccentText(row.KeyRegion.Key)
        Input(row.Value.Expression)
    end
end

local function ConfigPage(page)
    Window(page)

    for _, key in ipairs({ 'MaximizeButton', 'MinimizeButton' }) do
        local button = page.MaximizeMinimize[key]
        if button then
            Gray(button:GetNormalTexture())
            Gray(button:GetPushedTexture())
            Gray(button:GetHighlightTexture())
        end
    end

    for _, pane in ipairs({ page.Menu, page.Options }) do
        pane.Background:SetAlpha(0)
        S.FadeNineSlice(pane.NineSlice)
        Pane(pane)
    end
    S.ScrollBar(page.Menu.ScrollBar)
    WithAccent(function(r, g, b)
        page:SetAccent(r, g, b)
    end)
end

-------------------------------------------------------------------------------
-- Alert icon and banner
-------------------------------------------------------------------------------

local function AlertIcon(menu)
    local button = menu.PageButton

    -- Square icon instead of the round one with a ring.
    button.PortraitBorder:SetAlpha(0)
    button.GlowUp:SetAlpha(0)
    button:GetNormalTexture():SetAlpha(0)
    button:GetPushedTexture():SetAlpha(0)
    button.Portrait:RemoveMaskTexture(button.CircleMask)
    button.Portrait:ClearAllPoints()
    button.Portrait:SetPoint('CENTER')
    button.Portrait:SetSize(40, 40)
    S.SquareIcon(button.Portrait, button)

    -- A colored rim with a dark edge around the icon, and some depth on it.
    local edge = button:CreateTexture(nil, 'BACKGROUND', nil, 3)
    edge:SetColorTexture(0, 0, 0, 1)
    edge:SetPoint('CENTER')
    edge:SetSize(48, 48)
    local rim = button:CreateTexture(nil, 'BACKGROUND', nil, 4)
    rim:SetColorTexture(1, 1, 1, 1)
    rim:SetPoint('CENTER')
    rim:SetSize(46, 46)
    local shade = button:CreateTexture(nil, 'ARTWORK', nil, 1)
    shade:SetTexture(MEDIA .. 'icon-shade.png')
    shade:SetAllPoints(button.Portrait)

    local hover = button:GetHighlightTexture()
    hover:SetColorTexture(1, 1, 1, 0.15)
    hover:SetBlendMode('BLEND')
    hover:ClearAllPoints()
    hover:SetAllPoints(button.Portrait)

    -- The pulses are round. Make them a soft light around the square icon.
    for _, glow in ipairs({ button.LoopingGlow, button.CircleGlow }) do
        glow:SetTexture(MEDIA .. 'icon-glow.png')
        glow:SetDrawLayer('BACKGROUND', 1)
        glow:SetSize(96, 96)
    end

    -- The banner is stone that fades out behind the end of the text, with light
    -- from the icon and two thin lines on top.
    local light = button.AlertLight
    local hoverLight = menu.AlertBGButton.HighlightTexture
    button.AlertBG:SetTexture(MEDIA .. 'banner.png')
    light:SetTexture(MEDIA .. 'banner-light.png')
    hoverLight:SetTexture(MEDIA .. 'banner-light.png')
    hoverLight:SetAlpha(0.6)
    hoverLight:ClearAllPoints()
    hoverLight:SetAllPoints(button.AlertBG)

    -- Everything is in the accent color, or in purple for spark gear.
    Gray(button.SoftButtonGlow)
    Gray(button.SideToastGlow)
    local colored = { button.LoopingGlow, button.CircleGlow, button.SoftButtonGlow, button.SideToastGlow, light }
    local function Paint()
        local r, g, b = S.GetAccentColor()
        if menu.isSparkAlert then
            r, g, b = Craftwright.CONST.SPARK_COLOR:GetRGB()
        end
        for _, texture in ipairs(colored) do
            texture:SetVertexColor(r, g, b, 1)
        end
        rim:SetGradient('VERTICAL', CreateColor(r * 0.45, g * 0.45, b * 0.45, 1), CreateColor(r, g, b, 1))
    end
    WithAccent(Paint)
    hooksecurefunc(menu, 'ClearPulses', Paint)

    -- The banner starts at the middle of the icon and its text at the icon's edge.
    -- Fit the clickable area to the text, and let the stone reach further.
    hooksecurefunc(menu, 'TriggerAlert', function()
        local width = button:GetWidth() / 2 + 8 + button.AlertText:GetStringWidth() + 10
        menu.AlertBGButton:SetSize(width, 46)
        button.AlertBG:SetSize(width / 0.78, 46)
        button.AlertBG:SetVertexColor(1, 1, 1)

        -- The pictures have the icon on the right.
        local toLeft = Craftwright.Utils.GetSetting('banner_direction') == Craftwright.CONST.LEFT
        for _, texture in ipairs({ button.AlertBG, light, hoverLight }) do
            texture:SetTexCoord(toLeft and 0 or 1, toLeft and 1 or 0, 0, 1)
        end
        Paint()
    end)
end

-------------------------------------------------------------------------------
-- Windows and buttons that are built on demand
-------------------------------------------------------------------------------

local onDemand = {}
local waiting = {} -- Built before EUI was ready.

if EllesmereUI then
    Craftwright.Events:Register('SKIN_FRAME', function(kind, frame)
        if S then
            onDemand[kind](frame)
        else
            waiting[frame] = kind
        end
    end)
end

function onDemand.Dialog(dialog)
    if Once(dialog) then
        S.Panel(dialog)
        Backdrop(dialog, 100)
        if dialog.NineSlice then
            S.FadeNineSlice(dialog.NineSlice)
        end
        if dialog.Bg then
            dialog.Bg:SetAlpha(0)
        end
        S.White(dialog.TitleContainer.TitleText)
        S.CloseButton(dialog.ClosePanelButton)
        Button(dialog.SubmitButton)
    end

    -- The contents come from pools, so each time can bring new ones.
    local Element = Craftwright.Dialog.Element
    for _, frame in ipairs(dialog.frames) do
        if frame.type == Element.DefaultButton then
            Button(frame)
        elseif frame.type == Element.CheckButton then
            CheckBox(frame, 2)
        elseif frame.type == Element.EditBox then
            if frame.EditBox then -- Multi-line
                Input(frame)
            elseif Once(frame) then
                S.EditBox(frame)
                frame:SetTextInsets(6, 6, 0, 0)
                frame.InvalidInput:SetAlpha(1) -- Hidden along with the input's art
            end
        end
    end
end

function onDemand.GettingStarted(frame)
    Window(frame)
    for _, number in ipairs(frame.numbers) do
        AccentText(number)
    end
    Button(frame.CraftScanButton)
end

function onDemand.OptionsWindow(frame)
    Window(frame)
    Button(frame.DefaultsButton)
    for _, box in ipairs(frame.groups) do
        box.Background:SetAlpha(0)
        S.FadeNineSlice(box.NineSlice)
        Pane(box)
        AccentText(box.Title)
    end
    for _, row in ipairs(frame.rows) do
        if row.Dropdown then
            S.Dropdown(row.Dropdown)
        elseif row.Button then
            Button(row.Button)
        elseif row.Slider then
            AccentTexture(row.Slider.Slider and row.Slider.Slider.Thumb)
            S.White(row.Slider.RightText)
        end
    end
    -- The switches take the accent color when they are drawn.
    WithAccent(function()
        frame:Refresh()
    end)
end

function onDemand.Import(frame)
    Window(frame)
    Button(frame.MainButton)
    Button(frame.LaterButton)
    CheckBox(frame.TurnOff, 4)
    CheckBox(frame.Replace, 4)
end

function onDemand.LoginReminder(frame)
    Window(frame)
end

function onDemand.NewRecipes(frame)
    Window(frame)
    Button(frame.ScanButton)
    Button(frame.LaterButton)
end

-- Runs again for each version you look at, since that can add rows.
function onDemand.ReleaseNotes(frame)
    Window(frame)
    local stage = frame.Stage
    if Once(stage) then
        stage.Background:SetAlpha(0)
        S.FadeNineSlice(stage.NineSlice)
        Pane(stage)
        AccentText(stage.Title)
        Button(stage.Back)
        Button(stage.Next)
        Button(frame.Older)
        Button(frame.Newer)
    end
    -- What is new stays yellow. The same header can be another group in the next release.
    for _, header in ipairs(frame.headers) do
        if not header.isNew then
            header:SetTextColor(S.GetAccentColor())
        end
    end
    for _, list in ipairs({ frame.rows, frame.addonRows }) do
        for _, row in ipairs(list) do
            if Once(row) then
                WithAccent(function(r, g, b)
                    row.Selected:SetColorTexture(r, g, b, 0.15)
                end)
            end
        end
    end
end

function onDemand.RequestGraph(panel)
    panel.Background:SetAlpha(0)
    S.FadeNineSlice(panel.NineSlice)
    Pane(panel)
    S.CloseButton(panel.CloseButton)
    for _, button in ipairs(panel.ranges) do
        Button(button)
        WithAccent(function(r, g, b)
            button.Selected.Underline:SetColorTexture(r, g, b, 1)
        end)
    end
end

function onDemand.HistoryTable(list)
    OrderTable(list)
    TableHeaders(list)
end

function onDemand.WorthLearning(view)
    S.ScrollBar(view.ScrollBar)
end

function onDemand.BusyTimes(view)
    WithAccent(function(r, g, b)
        view:SetAccent(r, g, b)
    end)
end

function onDemand.Overview(overview)
    overview.Background:SetAlpha(0)
    S.FadeNineSlice(overview.NineSlice)
    Pane(overview)
    for _, card in ipairs(overview.cards) do
        card.Background:SetAlpha(0)
        S.FadeNineSlice(card.NineSlice)
        Pane(card)
        S.SquareIcon(card.Icon, card)
    end
    Button(overview.Details.ScanButton)
    Button(overview.Details.PatronButton)
    WithAccent(function(r, g, b)
        overview:SetAccent(r, g, b)
    end)
end

-- A page of the Config window
function onDemand.ConfigFields(page)
    Options(page)
    if page.KeyHeader and Once(page) then -- The substitution tags
        AccentText(page.KeyHeader)
        AccentText(page.ValueHeader)
        S.White(page.DeleteTagHelp, 0.6, 0.6, 0.6)
        Gray(page.HeaderDivider)
        Gray(page.FooterDivider)
        InfoIcon(page.HeaderInfo)
        EachRow(page.ScrollBox, TagRow)
    end
end

function onDemand.RecipeList(list)
    S.EditBox(list.Search)
    list.Search.searchIcon:SetAlpha(1) -- Hidden along with the art of the box
    EachRow(list.ScrollBox, function(row)
        if row.Keywords then -- The settings of a recipe or profession
            Options(row)
        elseif row.Button then
            Button(row.Button)
        end
    end)
end

onDemand.Button = Button
onDemand.Tab = Tab

-------------------------------------------------------------------------------

local function Apply(skin)
    S = skin
    S.OnLooksChanged(PaintAccents)

    -- One broken piece should not take the others down with it.
    for _, piece in ipairs({
        { OrdersPage, CraftwrightCraftingOrderPage },
        { ConfigPage, CraftwrightConfigPage },
        { AlertIcon, CraftwrightScannerMenu },
    }) do
        xpcall(piece[1], CallErrorHandler, piece[2])
    end

    for frame, kind in pairs(waiting) do
        xpcall(onDemand[kind], CallErrorHandler, frame)
    end
    waiting = nil
end

-- This file is last in the .toc, so by now the other files have set up theirs.
Craftwright.Utils.onLoad(function()
    if not (EllesmereUI and EllesmereUI.RegisterSkin) then
        return
    end

    -- GetSetting would turn 'false' into the default.
    local isOn = Craftwright.DB.settings.ellesmereui_look ~= false
    if isOn then
        EllesmereUI.RegisterSkin('CraftWright', Apply)
    end

    StaticPopupDialogs['CRAFTWRIGHT_RELOAD_LOOK'] = {
        text = L('look.reload'),
        button1 = L('look.reload.now'),
        button2 = L('look.reload.later'),
        OnAccept = function()
            ReloadUI()
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }

    -- EUI can't take its look off again, so a change needs a reload.
    Craftwright.Events:Register('LOOK_CHANGED', function(value)
        if value ~= isOn then
            StaticPopup_Show('CRAFTWRIGHT_RELOAD_LOOK')
        else
            StaticPopup_Hide('CRAFTWRIGHT_RELOAD_LOOK')
        end
    end)
end)
