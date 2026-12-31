-- When customers ask: the requests of Analytics by weekday and hour, in a tab of
-- their own. The lighter a square, the more requests.
local Craftwright = select(2, ...)

local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

Craftwright.BusyTimes = {}
local BusyTimes = Craftwright.BusyTimes

local VIEW = 'busy_times'
local LABEL_WIDTH = 50
local CELL_HEIGHT = 40
local GAP = 3
local TOP = 40 -- Below the line that names the busiest hour

local NONE = 0.13 -- The gray of an hour without requests
local DARKEST = 0.25 -- How far the hour with the fewest requests is from that gray

-- [day][hour] = number of requests, with Monday as day 1 and hours from 0 to 23, in
-- the time of this computer. Also returns the highest number and its day and hour.
function BusyTimes.Count(seenItems)
    local counts = {}
    for day = 1, 7 do
        counts[day] = {}
        for hour = 0, 23 do
            counts[day][hour] = 0
        end
    end

    for _, item in pairs(seenItems or {}) do
        for _, entry in ipairs(item.times) do
            local t = date('*t', Craftwright.Analytics.GetTimeStamp(entry))
            local day = (t.wday + 5) % 7 + 1 -- The game starts the week on Sunday.
            counts[day][t.hour] = counts[day][t.hour] + 1
        end
    end

    local max, maxDay, maxHour = 0, nil, nil
    for day = 1, 7 do
        for hour = 0, 23 do
            if counts[day][hour] > max then
                max, maxDay, maxHour = counts[day][hour], day, hour
            end
        end
    end
    return counts, max, maxDay, maxHour
end

local function Hours(hour)
    return string.format('%02d:00 - %02d:00', hour, (hour + 1) % 24)
end

local function Day(day)
    return L('busy.day' .. day)
end

local function Requests(count)
    return string.format(L(count == 1 and 'busy.request' or 'busy.requests'), count)
end

-- A square for no requests is dark gray. With more requests it gets lighter, up to a
-- pale shade of the accent color.
local function CellColor(view, count, max)
    if count == 0 then
        return NONE, NONE, NONE
    end
    local share = DARKEST + (1 - DARKEST) * count / max
    local function Mix(accent)
        local light = accent + (1 - accent) * 0.6
        return NONE + (light - NONE) * share
    end
    return Mix(view.accent[1]), Mix(view.accent[2]), Mix(view.accent[3])
end

local function CreateCell(view, day, hour)
    local cell = CreateFrame('Frame', nil, view)
    cell:EnableMouse(true)
    cell.Color = cell:CreateTexture(nil, 'ARTWORK')
    cell.Color:SetAllPoints()
    cell:SetScript('OnEnter', function()
        GameTooltip:SetOwner(cell, 'ANCHOR_TOP')
        GameTooltip:SetText(Day(day) .. '  ' .. Hours(hour), 1, 1, 1)
        GameTooltip:AddLine(Requests(cell.count or 0))
        GameTooltip:Show()
    end)
    cell:SetScript('OnLeave', function()
        GameTooltip:Hide()
    end)
    return cell
end

local function Refresh(view)
    local enabled = Craftwright.DB.analytics.enabled
    local counts, max, maxDay, maxHour = BusyTimes.Count(enabled and Craftwright.DB.analytics.seen_items)

    if not enabled then
        view.Title:SetText(L('overview.no_analytics'))
    elseif max == 0 then
        view.Title:SetText(L('busy.nothing'))
    else
        view.Title:SetText(string.format(L('busy.busiest'), Day(maxDay), Hours(maxHour), Requests(max)))
    end

    local width = math.floor((view:GetWidth() - LABEL_WIDTH - 24) / 24)
    local shown = enabled and true or false
    for day = 1, 7 do
        local y = -TOP - (day - 1) * CELL_HEIGHT
        view.days[day]:SetShown(shown)
        view.days[day]:SetPoint('LEFT', view, 'TOPLEFT', 14, y - (CELL_HEIGHT - GAP) / 2)
        for hour = 0, 23 do
            local cell = view.cells[day][hour]
            cell.count = counts[day][hour]
            cell:SetShown(shown)
            cell:SetSize(width - GAP, CELL_HEIGHT - GAP)
            cell:SetPoint('TOPLEFT', LABEL_WIDTH + 12 + hour * width, y)
            cell.Color:SetColorTexture(CellColor(view, cell.count, max))
        end
    end
    for hour, label in pairs(view.hours) do
        label:SetShown(shown)
        label:SetPoint('TOPLEFT', LABEL_WIDTH + 12 + hour * width, -TOP - 7 * CELL_HEIGHT - 4)
    end
    view.Legend:SetShown(shown)
end

Craftwright.Views:Add(VIEW, L('Busy times'), function()
    local browse = CraftwrightCraftingOrderPage.BrowseFrame
    local view = CreateFrame('Frame', nil, browse)
    view:SetPoint('TOPLEFT', browse.CraftersPage, 'TOPLEFT')
    view:SetPoint('BOTTOMRIGHT', browse.CraftersPage, 'BOTTOMRIGHT')
    view.accent = { 1, 0.82, 0 }

    local background = view:CreateTexture(nil, 'BACKGROUND')
    background:SetPoint('TOPLEFT', 3, -3)
    background:SetPoint('BOTTOMRIGHT', -3, 3)
    background:SetColorTexture(0, 0, 0, 0.3)

    local function Text(font)
        return view:CreateFontString(nil, 'ARTWORK', font or 'GameFontHighlightSmall')
    end

    view.Title = Text('GameFontHighlight')
    view.Title:SetPoint('TOPLEFT', 14, -14)

    view.days, view.cells, view.hours = {}, {}, {}
    for day = 1, 7 do
        view.days[day] = Text()
        view.days[day]:SetText(Day(day))
        view.days[day]:SetTextColor(0.74, 0.74, 0.74)
        view.cells[day] = {}
        for hour = 0, 23 do
            view.cells[day][hour] = CreateCell(view, day, hour)
        end
    end
    for hour = 0, 21, 3 do
        view.hours[hour] = Text()
        view.hours[hour]:SetText(string.format('%02d:00', hour))
        view.hours[hour]:SetTextColor(0.74, 0.74, 0.74)
    end

    view.Legend = Text()
    view.Legend:SetPoint('TOPLEFT', 14, -TOP - 7 * CELL_HEIGHT - 28)
    view.Legend:SetText(L('busy.legend'))
    view.Legend:SetTextColor(0.6, 0.6, 0.6)

    function view:SetAccent(r, g, b)
        self.accent = { r, g, b }
        Refresh(self)
    end
    Craftwright.Events:Emit('SKIN_FRAME', 'BusyTimes', view)

    view:SetScript('OnShow', Refresh)
    view:SetScript('OnSizeChanged', Refresh)
    -- A new request, or analytics was cleared.
    hooksecurefunc(CraftwrightCraftingOrderPage, 'UpdateAnalytics', function()
        if view:IsVisible() then
            Refresh(view)
        end
    end)
    Refresh(view)
    return view
end, 'busy_times_tab')
