-- The Professions tab of the Chat Orders page: a box for each crafting profession
-- with its best crafter, and below them the details of the one you click.
local Craftwright = select(2, ...)
local Warband = Craftwright.Warband
local PatronOrders = Craftwright.PatronOrders

local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

local CRAFTING = { 171, 164, 333, 202, 773, 755, 165, 197 } -- From A to Z, in English
local GATHERING = { 182, 186, 393 }

local COLUMNS = 4
local GAP = 8
local CARDS_LEFT, CARDS_TOP = 12, -36
local ROWS_TOP, ROW_GAP = -40, 8
local MAX_REQUESTS = 4 -- Fewer if there are several Patron orders: nothing scrolls.
local MAX_PATRON_ORDERS = 3

local STATES = Craftwright.CONST.RECIPE_STATES

-------------------------------------------------------------------------------
-- Texts
-------------------------------------------------------------------------------

local GOOD = CreateColor(0.25, 0.8, 0.4) -- EUISkin.lua turns this into the accent color.
local WARNING = CreateColor(1, 0.76, 0.28)
local MUTED = CreateColor(0.65, 0.65, 0.65)

local function Good(text)
    return GOOD:WrapTextInColorCode(text)
end

local function Warning(text)
    return WARNING:WrapTextInColorCode(text)
end

local function Muted(text)
    return MUTED:WrapTextInColorCode(text)
end

local function CharacterName(character)
    local color = character.class and RAID_CLASS_COLORS[character.class]
    return color and color:WrapTextInColorCode(character.name) or character.name
end

local FormatDuration = Craftwright.Utils.FormatDuration

-- 0 is today, 1 is yesterday.
local function DaysAgo(timestamp)
    local today = date('*t')
    local midnight = time({ year = today.year, month = today.month, day = today.day, hour = 0 })
    return math.max(0, math.ceil((midnight - timestamp) / 86400))
end

local function Since(timestamp)
    local days = DaysAgo(timestamp)
    if days >= 7 then
        return string.format(L('overview.for_days'), days)
    elseif days == 1 then
        return string.format(L('overview.since'), L('yesterday'))
    end
    return string.format(L('overview.since'), date(days == 0 and '%H:%M' or '%a', timestamp))
end

-------------------------------------------------------------------------------
-- What there is to do
-------------------------------------------------------------------------------

local function IsScanned(crafter)
    local options = crafter.options
    return options and options.scanning_enabled and not options.character_disabled
end

local function GetRecipes(crafter, state)
    local recipeIDs = {}
    for recipeID, recipe in pairs(crafter.config and crafter.config.recipes or {}) do
        if recipe.scan_state == state then
            table.insert(recipeIDs, recipeID)
        end
    end
    return recipeIDs
end

-- The most urgent thing besides concentration, which has its own line, and Patron
-- orders, which are next to this.
local function ToDo(crafter, hasPatronOrders)
    local ready = #Warband.GetCooldowns(crafter, true)
    if ready > 0 then
        return Good(string.format(L('overview.cooldowns_ready'), ready))
    end
    if (crafter.unspent or 0) > 0 then
        return string.format(L('overview.unspent'), crafter.unspent)
    end
    local notScanned = IsScanned(crafter) and #GetRecipes(crafter, STATES.PENDING_REVIEW) or 0
    if notScanned > 0 then
        return string.format(L('overview.not_scanned'), notScanned)
    end
    if hasPatronOrders then
        return ''
    end
    return Muted(crafter.seen and L('Nothing else to do') or L('Log in once to see more'))
end

-- The character, other than the current one, with the most waiting for them.
local function FindNextUp()
    local now = GetServerTime()
    local me = Craftwright.GetPlayerName(true)
    local characters = {}
    for _, profession in ipairs(CRAFTING) do
        for _, crafter in ipairs(Warband:GetCrafters(profession)) do
            if crafter.own and crafter.current and crafter.key ~= me then
                local entry = characters[crafter.key]
                if not entry then
                    entry = { crafter = crafter, score = 0, full = {}, ready = 0, unspent = 0 }
                    characters[crafter.key] = entry
                end

                if crafter.concentration then
                    local _, fullAt = Warband.GetConcentration(crafter.concentration)
                    if fullAt <= now then
                        table.insert(entry.full, { profession = profession, at = fullAt })
                        entry.score = entry.score + 3 + math.min(7, (now - fullAt) / 86400)
                    end
                end
                local ready = #Warband.GetCooldowns(crafter, true)
                entry.ready = entry.ready + ready
                entry.score = entry.score + 2 * ready
                if (crafter.unspent or 0) > 0 then
                    entry.unspent = entry.unspent + crafter.unspent
                    entry.score = entry.score + 1
                end
            end
        end
    end

    local best = nil
    for key, entry in pairs(characters) do
        if
            entry.score > 0
            and (
                not best
                or entry.score > best.score
                or (entry.score == best.score and key < best.crafter.key)
            )
        then
            best = entry
        end
    end
    return best
end

local function DescribeNextUp()
    local entry = FindNextUp()
    if not entry then
        return Muted(L('overview.nobody_waiting'))
    end

    table.sort(entry.full, function(lhs, rhs)
        return lhs.at < rhs.at
    end)
    local parts = {}
    for i, full in ipairs(entry.full) do
        local name, since = Craftwright.Utils.ProfessionNameByID(full.profession), Since(full.at)
        local other = entry.full[i + 1]
        if other and Since(other.at) == since then
            name = string.format(L('overview.and'), name, Craftwright.Utils.ProfessionNameByID(other.profession))
            entry.full[i + 1] = nil -- A character has two at most, so this was the last.
        end
        table.insert(parts, string.format(L('overview.profession_full'), name, since))
    end
    if entry.ready > 0 then
        table.insert(parts, string.format(L('overview.cooldowns_ready'), entry.ready))
    end
    if entry.unspent > 0 then
        table.insert(parts, string.format(L('overview.unspent'), entry.unspent))
    end
    return string.format(
        '%s   %s   %s',
        Good(L('Next up')),
        CharacterName(entry.crafter),
        table.concat(parts, ', ')
    )
end

local PATRON_STALE = 24 * 60 * 60 -- Seconds, after which the list should be looked at again

-- The crafters whose Patron orders we have not seen for a day.
local function GetStalePatrons(crafters)
    local stale = {}
    for _, crafter in ipairs(crafters) do
        if crafter.current and crafter.patron and GetServerTime() - crafter.patron.time >= PATRON_STALE then
            table.insert(stale, crafter)
        end
    end
    return stale
end

-- So that you know to point at it.
local function PatronInfoMark()
    return CreateSimpleTextureMarkup('Interface\\FriendsFrame\\InformationIcon', 14, 14)
end

-- With the icon of the best knowledge among the rewards. Those orders come first.
local function DescribePatronCount(good, stale)
    if #good == 0 then
        -- All done, but there may be new ones by now.
        return stale and Warning(L('overview.patron.check')) .. ' ' .. PatronInfoMark() or ''
    end
    local text = Good(string.format(L('overview.patron.count'), #good))
    local knowledge = good[1].order.knowledge
    local icon = knowledge and C_Item.GetItemIconByID(knowledge)
    if icon then
        text = text .. ' ' .. CreateSimpleTextureMarkup(icon, 14, 14)
    end
    -- One mark is enough: the '!' takes the place of the 'i' when the list is old.
    local mark = stale and CreateSimpleTextureMarkup('Interface\\GossipFrame\\AvailableQuestIcon', 14, 14)
    return text .. ' ' .. (mark or PatronInfoMark())
end

-------------------------------------------------------------------------------
-- The reminder at login, a small window
-------------------------------------------------------------------------------

-- The characters whose concentration is full, one per line, the one that has been full
-- the longest first. The second result is whether that includes anyone but the current character.
local function DescribeFull()
    local now = GetServerTime()
    local me = Craftwright.GetPlayerName(true)
    local characters, sorted, others = {}, {}, false
    for _, profession in ipairs(CRAFTING) do
        for _, crafter in ipairs(Warband:GetCrafters(profession)) do
            local fullAt = nil
            if crafter.own and crafter.current and crafter.concentration then
                fullAt = select(2, Warband.GetConcentration(crafter.concentration))
            end
            if fullAt and fullAt <= now then
                local entry = characters[crafter.key]
                if not entry then
                    entry = { crafter = crafter, at = fullAt, professions = {} }
                    characters[crafter.key] = entry
                    table.insert(sorted, entry)
                end
                entry.at = math.min(entry.at, fullAt)
                table.insert(entry.professions, Craftwright.Utils.ProfessionNameByID(profession))
                others = others or crafter.key ~= me
            end
        end
    end
    table.sort(sorted, function(lhs, rhs)
        if lhs.at ~= rhs.at then
            return lhs.at < rhs.at
        end
        return lhs.crafter.key < rhs.crafter.key
    end)

    local parts = {}
    for _, entry in ipairs(sorted) do
        table.insert(
            parts,
            string.format('%s (%s)', CharacterName(entry.crafter), table.concat(entry.professions, ', '))
        )
    end
    return table.concat(parts, '\n'), others
end

local function CreateLoginReminder()
    local window = CreateFrame(
        'Frame',
        'Craftwright_LoginReminder',
        UIParent,
        'CraftwrightLoginReminderTemplate'
    )
    window:SetTitle(L('reminder.title'))

    Craftwright.Frames.makeMovable(window, 'login_reminder_position')

    table.insert(UISpecialFrames, 'Craftwright_LoginReminder') -- Make 'esc' close the window
    Craftwright.Events:Emit('SKIN_FRAME', 'LoginReminder', window)
    return window
end

local function ShowLoginReminder()
    -- Not GetSetting, which takes 'off' for 'not set' and returns the default.
    if Craftwright.DB.settings.login_reminder == false then
        return
    end
    -- Once a day for each character, so that relogging does not bring it back.
    local me, today = Craftwright.GetPlayerName(true), date('%Y-%m-%d')
    -- In the settings, since Craftwright.DB itself is not saved.
    local shown = Craftwright.Utils.saved(Craftwright.DB.settings, 'login_reminder_shown', {})
    if shown[me] == today then
        return
    end

    local full, others = DescribeFull()
    if full == '' then
        return
    end

    local window = CreateLoginReminder()
    window.Full:SetText(full)
    window.NextUp:SetText(others and DescribeNextUp() or '')
    local height = 36 + window.Full:GetStringHeight() + 14
    if others then
        height = height + 10 + window.NextUp:GetStringHeight()
    end
    window:SetHeight(height)
    window:Show()
    shown[me] = today
end

-- Only at login, not after a /reload or a loading screen. By then Warband.lua has read
-- the current character.
local loginFrame = CreateFrame('Frame')
loginFrame:RegisterEvent('PLAYER_ENTERING_WORLD')
loginFrame:SetScript('OnEvent', function(self, _, isInitialLogin)
    self:UnregisterAllEvents()
    if isInitialLogin then
        C_Timer.After(8, ShowLoginReminder)
    end
end)

-------------------------------------------------------------------------------
-- The box of a profession
-------------------------------------------------------------------------------

CraftwrightOverviewCardMixin = {}

function CraftwrightOverviewCardMixin:OnLoad()
    self.outline = {}
    for _, side in ipairs({
        { 'TOPLEFT', 'TOPRIGHT', PixelUtil.SetHeight },
        { 'BOTTOMLEFT', 'BOTTOMRIGHT', PixelUtil.SetHeight },
        { 'TOPLEFT', 'BOTTOMLEFT', PixelUtil.SetWidth },
        { 'TOPRIGHT', 'BOTTOMRIGHT', PixelUtil.SetWidth },
    }) do
        local line = self:CreateTexture(nil, 'OVERLAY')
        line:SetColorTexture(1, 0.82, 0)
        line:SetPoint(side[1])
        line:SetPoint(side[2])
        side[3](line, 1, 1)
        line:Hide()
        table.insert(self.outline, line)
    end
end

function CraftwrightOverviewCardMixin:Init(profession)
    self.profession = profession
    self.Icon:SetTexture(C_TradeSkillUI.GetTradeSkillTexture(profession))
    self.Name:SetText(Craftwright.Utils.ColorizedProfessionNameByID(profession))
end

function CraftwrightOverviewCardMixin:OnClick()
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    self:GetParent():Select(self.profession)
end

-- Explains the number of Patron orders.
function CraftwrightOverviewCardMixin:OnEnter()
    local all = Warband:GetCrafters(self.profession)
    local good = PatronOrders:GetGood(all)
    local stale = GetStalePatrons(all)
    if #good == 0 and #stale == 0 then
        return
    end
    local crafters, counts = {}, {}
    for _, entry in ipairs(good) do
        local key = entry.crafter.key
        if not counts[key] then
            counts[key] = { good = 0, knowledge = 0, supplied = 0 }
            table.insert(crafters, entry.crafter)
        end
        local count = counts[key]
        count.good = count.good + 1
        count.knowledge = count.knowledge + (entry.order.knowledge and 1 or 0)
        count.supplied = count.supplied + (entry.order.supplied and 1 or 0)
    end

    GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
    GameTooltip:SetText(L(#good > 0 and 'Recommended Patron orders' or 'overview.patron.check'))
    for _, crafter in ipairs(crafters) do
        local count = counts[crafter.key]
        GameTooltip:AddDoubleLine(CharacterName(crafter), count.good, 1, 1, 1, 1, 1, 1)
        if count.knowledge > 0 then
            GameTooltip:AddLine(string.format(L('overview.patron.knowledge'), count.knowledge), 1, 1, 1)
        end
        if count.supplied > 0 then
            GameTooltip:AddLine(string.format(L('overview.patron.supplied'), count.supplied), 1, 1, 1)
        end
        GameTooltip:AddLine(string.format(
            L('overview.patron.last_updated'), FormatDuration(GetServerTime() - crafter.patron.time)), 1, 0.82, 0)
    end
    if #stale > 0 then
        GameTooltip:AddLine(' ')
        for _, crafter in ipairs(stale) do
            GameTooltip:AddDoubleLine(CharacterName(crafter), string.format(
                L('overview.patron.last_updated'), FormatDuration(GetServerTime() - crafter.patron.time)),
                1, 1, 1, 1, 0.82, 0)
        end
        GameTooltip:AddLine(L('overview.patron.stale'), 1, 0.76, 0.28, true)
    end
    GameTooltip:Show()
end

function CraftwrightOverviewCardMixin:OnLeave()
    GameTooltip:Hide()
end

function CraftwrightOverviewCardMixin:SetSelected(selected)
    for _, line in ipairs(self.outline) do
        line:SetShown(selected)
    end
end

function CraftwrightOverviewCardMixin:Refresh()
    local crafters = Warband:GetCrafters(self.profession)
    local crafter = crafters[1]
    local current = crafter and crafter.current
    self.Crafter:SetText(crafter and CharacterName(crafter) or Warning(L('Nobody')))

    local learning = current and crafter.skill and crafter.skill < crafter.max_skill
    self.Skill:SetText(
        learning and Muted(string.format('%d / %d', crafter.skill, crafter.max_skill)) or ''
    )
    local patron = PatronOrders:GetGood(crafters)
    local stale = #GetStalePatrons(crafters) > 0
    self.Patron:SetText(DescribePatronCount(patron, stale))
    self.ToDo:SetText(current and ToDo(crafter, #patron > 0 or stale) or '')

    local concentration = current and crafter.concentration
    self.Bar:SetShown(concentration and true or false)
    self.Status:SetText('')
    self.Amount:SetText('')
    if concentration then
        local amount, fullAt = Warband.GetConcentration(concentration)
        local remaining = fullAt - GetServerTime()
        self.Bar:SetMinMaxValues(0, concentration.max)
        self.Bar:SetValue(amount)
        self.Bar:SetStatusBarColor((remaining > 0 and GOOD or WARNING):GetRGB())
        self.Amount:SetText(Muted(math.floor(amount)))
        if remaining > 0 then
            self.Status:SetText(Muted(string.format(L('overview.full_in'), FormatDuration(remaining))))
        else
            self.Status:SetText(Warning(string.format(L('overview.full'), Since(fullAt))))
        end
    elseif crafter and not current then
        self.Status:SetText(Muted(L('Only an older expansion')))
    end
end

-------------------------------------------------------------------------------
-- Details of the selected profession
-------------------------------------------------------------------------------

local function DescribeConcentration(crafter)
    local concentration = crafter.concentration
    if not concentration then
        return nil
    end
    local amount, fullAt = Warband.GetConcentration(concentration)
    local text = string.format(L('overview.of'), math.floor(amount), concentration.max)
    local remaining = fullAt - GetServerTime()
    if remaining > 0 then
        return text .. ', ' .. string.format(L('overview.full_in_short'), FormatDuration(remaining))
    end
    return string.format(
        '%s, %s%s',
        text,
        Warning(string.format(L('overview.full_short'), Since(fullAt))),
        Muted(string.format(L('overview.lost'), math.floor(-remaining / concentration.per)))
    )
end

local function DescribeKnowledge(crafter)
    if not crafter.seen then
        return Muted(string.format(L('overview.unseen'), crafter.name))
    end
    local parts = {}
    local trees = CopyTable(crafter.trees or {})
    table.sort(trees, function(lhs, rhs)
        return lhs.spent > rhs.spent
    end)
    for _, tree in ipairs(trees) do
        if tree.spent > 0 then
            table.insert(parts, string.format('%s %s', tree.name, Muted(tree.spent .. '/' .. tree.max)))
        end
    end
    if #parts == 0 then
        table.insert(parts, Muted(L('No points spent yet')))
    end
    if (crafter.unspent or 0) > 0 then
        table.insert(parts, Good(string.format(L('overview.unspent'), crafter.unspent)))
    end
    return table.concat(parts, '    ') -- Some of the names have a comma in them.
end

local function DescribeCooldowns(crafter)
    local lines = {}
    for _, cooldown in ipairs(Warband.GetCooldowns(crafter)) do
        local charges, nextAt = Warband.GetCharges(cooldown)
        local wait = nextAt and FormatDuration(nextAt - GetServerTime())
        local text
        if cooldown.max == 1 then
            text = wait and Muted(string.format(L('overview.ready_in'), wait)) or Good(L('ready'))
        else
            text = string.format(L('overview.charges'), charges, cooldown.max)
            text = charges > 0 and Good(text) or Muted(text)
            if wait then
                text = text .. Muted(string.format(L('overview.next_in'), wait))
            end
        end
        table.insert(lines, cooldown.name .. '  ' .. text)
    end
    return #lines > 0 and table.concat(lines, '\n') or nil
end

local function DescribeScanning(crafter)
    local options = crafter.options
    if not crafter.config or not crafter.config.recipes then
        return Muted(string.format(L('overview.open_profession'), crafter.name))
    elseif not IsScanned(crafter) then
        return Muted(string.format(L('overview.scanning_off'), crafter.name))
    end
    local text = string.format(L('overview.scanned'), #GetRecipes(crafter, STATES.SCANNING_ON))
    local notScanned = #GetRecipes(crafter, STATES.PENDING_REVIEW)
    if notScanned > 0 then
        text = text .. ', ' .. Warning(string.format(L('overview.learned_but_off'), notScanned))
    end
    return text
end

local function DescribeOthers(crafters)
    local parts = {}
    for i = 2, #crafters do
        local crafter = crafters[i]
        local note = crafter.variant
        if crafter.current then
            note = crafter.skill and string.format('%d / %d', crafter.skill, crafter.max_skill)
        end
        table.insert(parts, CharacterName(crafter) .. (note and Muted(' (' .. note .. ')') or ''))
    end
    return #parts > 0 and table.concat(parts, ', ') or nil
end

-------------------------------------------------------------------------------
-- What people asked for in chat
-------------------------------------------------------------------------------

local outputs = {} -- [recipe] = the items it makes. Looked up once, they never change.

local function GetRequests(profession)
    local requests = {}
    for itemID, item in pairs(Craftwright.DB.analytics.seen_items or {}) do
        local count = #item.times
        if item.ppID == profession and count > 0 then
            local last = item.times[count]
            table.insert(requests, {
                itemID = itemID,
                count = count,
                last = type(last) == 'table' and last.t or last,
            })
        end
    end
    table.sort(requests, function(lhs, rhs)
        if lhs.count ~= rhs.count then
            return lhs.count > rhs.count
        end
        return lhs.last > rhs.last
    end)
    return requests
end

-- [item] = what the crafter who gets closest to making it has to say
local function GetAnswers(crafters)
    local rank = {
        [STATES.SCANNING_ON] = 1,
        [STATES.SCANNING_OFF] = 1,
        [STATES.PENDING_REVIEW] = 2,
        [STATES.UNLEARNED] = 3,
    }
    local answers = { Good(L('you can make it')), Warning(L('learned, but not scanned')), Warning(L('not learned')) }
    local best = {}
    for _, crafter in ipairs(crafters) do
        for recipeID, recipe in pairs(crafter.config and crafter.config.recipes or {}) do
            for _, itemID in ipairs(outputs[recipeID] or {}) do
                best[itemID] = math.min(best[itemID] or #answers, rank[recipe.scan_state] or #answers)
            end
        end
    end
    for itemID, i in pairs(best) do
        best[itemID] = answers[i]
    end
    return best
end

-------------------------------------------------------------------------------
-- The page
-------------------------------------------------------------------------------

-- The recipes that the button turned on, so that it can undo that: [config] = { recipe, ... }
local turnedOn = {}

CraftwrightOverviewMixin = {}

function CraftwrightOverviewMixin:OnLoad()
    self.rows = {}
    self.cards = {}
    for i, profession in ipairs(CRAFTING) do
        local card = CreateFrame('Button', nil, self, 'CraftwrightOverviewCardTemplate')
        local column, row = (i - 1) % COLUMNS, math.floor((i - 1) / COLUMNS)
        card:SetPoint(
            'TOPLEFT',
            CARDS_LEFT + column * (card:GetWidth() + GAP),
            CARDS_TOP - row * (card:GetHeight() + GAP)
        )
        card:Init(profession)
        self.cards[i] = card
    end

    local button = self.Details.ScanButton
    button:SetScript('OnClick', function()
        self:ToggleScanning()
    end)
    button:SetScript('OnEnter', function()
        GameTooltip:SetOwner(button, 'ANCHOR_RIGHT')
        GameTooltip:SetText(L('Chat scanning'))
        GameTooltip:AddLine(L('overview.turn_on.tooltip'), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript('OnLeave', function()
        GameTooltip:Hide()
    end)

    local patronButton = self.Details.PatronButton
    patronButton:SetText(L('Patron orders'))
    patronButton:SetScript('OnClick', function()
        PatronOrders:Open(self.selected)
    end)
    patronButton:SetScript('OnEnter', function()
        GameTooltip:SetOwner(patronButton, 'ANCHOR_RIGHT')
        GameTooltip:SetText(L('Patron orders'))
        GameTooltip:AddLine(L('overview.patron.open.tooltip'), 1, 1, 1, true)
        local obstacle = PatronOrders:GetObstacle(self.selected)
        if obstacle then
            GameTooltip:AddLine(obstacle, 1, 0.1, 0.1, true)
        end
        GameTooltip:Show()
    end)
    patronButton:SetScript('OnLeave', function()
        GameTooltip:Hide()
    end)

    Craftwright.Events:Register('WARBAND_UPDATED', function()
        if self:IsShown() then
            self:Refresh()
        end
    end)

    -- Start with a profession of the current character.
    self.selected = CRAFTING[1]
    for _, profession in ipairs(Craftwright.CONST.PROFESSIONS) do
        if tContains(CRAFTING, profession.professionID) then
            self.selected = profession.professionID
            break
        end
    end
end

function CraftwrightOverviewMixin:OnShow()
    self:Refresh()
    self.ticker = C_Timer.NewTicker(30, function()
        self:Refresh()
    end)
end

function CraftwrightOverviewMixin:OnHide()
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
    wipe(turnedOn)
end

function CraftwrightOverviewMixin:SetAccent(r, g, b)
    GOOD:SetRGB(r, g, b)
    for _, card in ipairs(self.cards) do
        for _, line in ipairs(card.outline) do
            line:SetColorTexture(r, g, b)
        end
    end
    if self:IsShown() then
        self:Refresh()
    end
end

function CraftwrightOverviewMixin:Select(profession)
    self.selected = profession
    self:Refresh()
end

function CraftwrightOverviewMixin:Refresh()
    self.NextUp:SetText(DescribeNextUp())
    for _, card in ipairs(self.cards) do
        card:Refresh()
        card:SetSelected(card.profession == self.selected)
    end
    self:RefreshFooter()
    self:RefreshDetails()
end

function CraftwrightOverviewMixin:RefreshFooter()
    local unseen = Warband:GetUnseen()

    local parts = { Muted(L('Gathering')) }
    for _, profession in ipairs(GATHERING) do
        local names = {}
        for _, crafter in ipairs(Warband:GetCrafters(profession)) do
            table.insert(names, CharacterName(crafter) .. ' ' .. Muted(crafter.current and crafter.skill or 0))
        end
        if #names == 0 then
            -- Someone we have not seen yet may still turn out to have it.
            names[1] = #unseen > 0 and Muted(L('nobody so far')) or Warning(L('nobody'))
        end
        local name = Craftwright.Utils.ProfessionNameByID(profession)
        table.insert(parts, Muted(name .. ':') .. ' ' .. table.concat(names, ', '))
    end
    self.Gathering:SetText(table.concat(parts, '    '))

    if #unseen > 0 then
        self.Slots:SetText(Muted(string.format(L('overview.unseen'), table.concat(unseen, ', '))))
        return
    end
    local slots = {}
    for _, slot in ipairs(Warband:GetFreeSlots()) do
        table.insert(slots, CharacterName(slot) .. (slot.free > 1 and Muted(' x' .. slot.free) or ''))
    end
    self.Slots:SetText(
        #slots > 0 and Muted(L('Free slots')) .. '    ' .. table.concat(slots, ', ') or ''
    )
end

function CraftwrightOverviewMixin:RefreshDetails()
    local crafters = Warband:GetCrafters(self.selected)
    local crafter = crafters[1]
    self.crafter = crafter

    local title = Craftwright.Utils.ColorizedProfessionNameByID(self.selected)
    if crafter then
        title = title .. '   ' .. CharacterName(crafter)
        if crafter.current and crafter.skill then
            title = title .. Muted(string.format(L('overview.skill'), crafter.skill, crafter.max_skill))
        end
    end
    self.Details.Title:SetText(title)
    self.Details.PatronButton:SetShown(PatronOrders:CanOpen(self.selected))

    self.rowCount = 0
    self.rowTop = ROWS_TOP
    if crafter and crafter.current then
        self:AddRow('Concentration', DescribeConcentration(crafter))
        self:AddRow('Knowledge', DescribeKnowledge(crafter))
        self:AddRow('Cooldowns', DescribeCooldowns(crafter))
    end
    self:AddRow('Patron orders', self:DescribePatronOrders(crafters))
    self:AddRow('Asked for in chat', self:DescribeRequests(crafters))
    local scanning = crafter and self:AddRow('Chat scanning', DescribeScanning(crafter))
    self:RefreshScanButton(scanning)
    self:AddRow('Also have it', DescribeOthers(crafters))
    for i = self.rowCount + 1, #self.rows do
        self.rows[i]:Hide()
    end
end

function CraftwrightOverviewMixin:AddRow(label, value)
    if not value then
        return nil
    end
    self.rowCount = self.rowCount + 1
    local row = self.rows[self.rowCount]
    if not row then
        row = CreateFrame('Frame', nil, self.Details, 'CraftwrightOverviewRowTemplate')
        self.rows[self.rowCount] = row
    end
    row:SetPoint('TOPLEFT', 0, self.rowTop)
    row:SetPoint('TOPRIGHT', 0, self.rowTop)
    row.Label:SetText(Muted(L(label)))
    row.Value:SetText(value)
    row:SetHeight(row.Value:GetStringHeight())
    row:Show()
    self.rowTop = self.rowTop - row:GetHeight() - ROW_GAP
    return row
end

function CraftwrightOverviewMixin:RefreshLater()
    if self:IsShown() then
        self:RefreshDetails()
    end
end

function CraftwrightOverviewMixin:GetItemName(itemID)
    local name = C_Item.GetItemNameByID(itemID)
    if not name then
        Item:CreateFromItemID(itemID):ContinueOnItemLoad(function()
            self:RefreshLater()
        end)
        return Muted('...')
    end
    local color = ITEM_QUALITY_COLORS[C_Item.GetItemQualityByID(itemID)]
    return color and color.color:WrapTextInColorCode(name) or name
end

function CraftwrightOverviewMixin:DescribePatronOrders(crafters)
    local checked, first = nil, nil
    for _, crafter in ipairs(crafters) do
        if crafter.own and crafter.current then
            first = first or crafter
            -- The one seen longest ago, so that we don't promise too much.
            if crafter.patron and (not checked or crafter.patron.time < checked.time) then
                checked = crafter.patron
            end
        end
    end
    if not checked then
        return first and Muted(string.format(L('overview.patron.unseen'), first.name))
    end

    local good = PatronOrders:GetGood(crafters)
    local ago = FormatDuration(GetServerTime() - checked.time)
    if #good == 0 then
        return Muted(L('No recommended orders') .. ', ' .. string.format(L('overview.patron.checked'), ago))
    end

    local lines = { Muted(string.format(L('overview.patron.updated'), #good, ago)) }
    for i, entry in ipairs(good) do
        if i == MAX_PATRON_ORDERS and #good > MAX_PATRON_ORDERS then
            table.insert(lines, Muted(string.format(L('overview.more_items'), #good - i + 1)))
            break
        end
        local order = entry.order
        local notes = {}
        if order.knowledge then
            table.insert(notes, Good(PatronOrders.IsGlimmer(order) and L('Glimmer') or L('Flicker')))
        end
        if order.supplied then
            table.insert(notes, Good(L('no materials needed')))
        end
        if order.hard then
            table.insert(notes, Warning(L('overview.patron.hard')))
        end
        table.insert(notes, Muted(string.format(
            L('overview.patron.left'), FormatDuration(order.expires - GetServerTime()))))
        local text = self:GetItemName(order.item) .. '  ' .. table.concat(notes, ', ')
        if entry.crafter ~= crafters[1] then
            text = CharacterName(entry.crafter) .. ': ' .. text
        end
        table.insert(lines, text)
    end
    return table.concat(lines, '\n')
end

-- To know whether we can make a requested item, we need to know what our recipes make.
function CraftwrightOverviewMixin:LoadOutputs(crafters)
    local missing = {}
    for _, crafter in ipairs(crafters) do
        for recipeID in pairs(crafter.config and crafter.config.recipes or {}) do
            if not outputs[recipeID] then
                missing[recipeID] = true
            end
        end
    end
    if self.loading or not next(missing) then
        return
    end

    self.loading = true
    local perFrame = 10
    Craftwright.TimeSlice(missing, perFrame, function(recipeID)
        local recipe = C_TradeSkillUI.GetRecipeInfo(recipeID)
        outputs[recipeID] = recipe and Craftwright.Utils.GetOutputItems(recipe) or {}
    end, function()
        self.loading = false
        self:RefreshLater()
    end)
end

function CraftwrightOverviewMixin:DescribeRequests(crafters)
    local patronOrders = math.min(#PatronOrders:GetGood(crafters), MAX_PATRON_ORDERS)
    local maxRequests = MAX_REQUESTS - patronOrders -- With the line above the orders
    if not Craftwright.DB.analytics.enabled then
        return Muted(L('overview.no_analytics'))
    end
    local requests = GetRequests(self.selected)
    if #requests == 0 then
        return Muted(L('Nothing yet'))
    end

    self:LoadOutputs(crafters)
    local answers = GetAnswers(crafters)
    local lines = {}
    for i, request in ipairs(requests) do
        if i == maxRequests and #requests > maxRequests then
            table.insert(lines, Muted(string.format(L('overview.more_items'), #requests - i + 1)))
            break
        end
        local text = string.format('%s  %dx', self:GetItemName(request.itemID), request.count)
        local answer = answers[request.itemID]
        table.insert(lines, answer and text .. ', ' .. answer or text)
    end
    return table.concat(lines, '\n')
end

-------------------------------------------------------------------------------
-- Turning on scanning for everything a crafter has learned
-------------------------------------------------------------------------------

function CraftwrightOverviewMixin:RefreshScanButton(row)
    local button = self.Details.ScanButton
    local crafter = self.crafter
    local canUndo = crafter and turnedOn[crafter.config]
    local canTurnOn = crafter
        and IsScanned(crafter)
        and #GetRecipes(crafter, STATES.PENDING_REVIEW) > 0
    button:SetShown(row and (canUndo or canTurnOn) and true or false)
    if button:IsShown() then
        button:SetText(canUndo and L('Undo') or L('Turn on'))
        button:ClearAllPoints()
        button:SetPoint('LEFT', row.Value, 'LEFT', row.Value:GetStringWidth() + 12, 0)
    end
end

function CraftwrightOverviewMixin:ToggleScanning()
    local crafter = self.crafter
    local config = crafter.config
    if turnedOn[config] then
        for _, recipeID in ipairs(turnedOn[config]) do
            local recipe = config.recipes[recipeID]
            if recipe and recipe.scan_state == STATES.SCANNING_ON then
                recipe.scan_state = STATES.PENDING_REVIEW
            end
        end
        turnedOn[config] = nil
    else
        turnedOn[config] = GetRecipes(crafter, STATES.PENDING_REVIEW)
        for _, recipeID in ipairs(turnedOn[config]) do
            config.recipes[recipeID].scan_state = STATES.SCANNING_ON
        end
    end

    -- Update the Config window, linked accounts, and the scanner.
    Craftwright.Config.UpdateProfession(crafter.key, Warband.CURRENT[self.selected], config)
    Craftwright.Config.OnConfigChange({ char = crafter.key, profConfig = config })
    self:Refresh()
end

Craftwright.Views:Add('professions', L('Professions'), function()
    local overview = CreateFrame(
        'Frame',
        nil,
        CraftwrightCraftingOrderPage.BrowseFrame,
        'CraftwrightOverviewTemplate'
    )
    Craftwright.Events:Emit('SKIN_FRAME', 'Overview', overview)
    Craftwright.Events:Register('SCANNING_CHANGED', function() -- In the Config window
        if overview:IsVisible() then
            overview:Refresh()
        end
    end)
    return overview
end)
