-- The graph of when an item was requested. It opens at the right of the Orders tab when
-- you click an item in the analytics list, and the lists make room for it.
local Craftwright = select(2, ...)

local function L(id)
    return Craftwright.LOCAL:GetText(id);
end

Craftwright.RequestGraph = {}
local RequestGraph            = Craftwright.RequestGraph;

local panel                   = nil; -- Created when it is first opened
local canvas                  = nil;
local shown                   = nil; -- The item in the graph: itemID, times and the numbers of its row
local texturePool             = {}
local priorZoom               = {}

local SECONDS_PER_DAY         = 24 * 3600;
local WIDTH                   = 330;
local HEIGHT                  = 220;
local X_LABELS_W              = 46;
local Y_LABELS_H              = 46;

-- The canvas is a little larger than the plot, so that a drag can start beside it.
local CANVAS_W                = X_LABELS_W + WIDTH + 20;
local CANVAS_H                = Y_LABELS_H + HEIGHT + 10;

local PLOT_MIN_X              = X_LABELS_W;
local PLOT_MAX_X              = X_LABELS_W + WIDTH;
local PLOT_MIN_Y              = Y_LABELS_H;
local PLOT_MAX_Y              = Y_LABELS_H + HEIGHT;

local PLOT_MIN_X_LINE_SPACING = 52 -- A little more than the widest label, such as Dec '26

local function AcquireTexture(tracker)
    local texture;
    if #texturePool > 0 then
        texture = table.remove(texturePool)
        texture:ClearAllPoints();
        texture:SetVertexColor(1, 1, 1, 1)
        texture:Show();
    else
        texture = canvas:CreateTexture(nil, "BACKGROUND")
    end

    tracker.textures = tracker.textures or {};
    table.insert(tracker.textures, texture);

    return texture
end

local function ReleaseTextures(tracker)
    if tracker.textures then
        for _, texture in ipairs(tracker.textures) do
            texture:Hide()
            table.insert(texturePool, texture)
        end
        tracker.textures = nil;
    end
end

local textPool = {}

local function AcquireText(tracker)
    local text;
    if #textPool > 0 then
        text = table.remove(textPool)
        text:SetFontObject("GameFontHighlight");
        text:SetJustifyH("CENTER");
        text:ClearAllPoints();
        text:SetRotation(0)
        text:SetVertexColor(1, 1, 1, 1)
        text:Show();
    else
        text = canvas:CreateFontString(nil, "ARTWORK", "GameFontHighlight");
    end

    tracker.texts = tracker.texts or {};
    table.insert(tracker.texts, text);

    return text;
end

local function ReleaseTexts(tracker)
    if tracker.texts then
        for _, text in ipairs(tracker.texts) do
            text:Hide()
            table.insert(textPool, text)
        end
        tracker.texts = nil;
    end
end

-- The TSM axis label handling is very nice, so after my initial sloppy attempt,
-- hoisting the key bits.
local function Scale(value, fromStart, fromEnd, toStart, toEnd)
    assert(value >= min(fromStart, fromEnd) and value <= max(fromStart, fromEnd))
    return toStart + ((value - fromStart) / (fromEnd - fromStart)) * (toEnd - toStart)
end

local function GraphXStepFunc(prevValue, suggestedStep)
    local year, day, month, hour, min, sec = strsplit(",", date("%Y,%d,%m,%H,%M,%S", prevValue))
    local time_ = {};
    time_.year = tonumber(year)
    time_.day = tonumber(day)
    time_.month = tonumber(month)
    time_.hour = tonumber(hour)
    time_.min = tonumber(min)
    time_.sec = tonumber(sec)
    if suggestedStep > SECONDS_PER_DAY * 14 then
        time_.month = time_.month + 1
        time_.day = 1
        time_.hour = 0
        time_.min = 0
        time_.sec = 0
    elseif suggestedStep > SECONDS_PER_DAY / 6 then
        time_.day = time_.day + 1
        if time_.hour == 23 then
            -- add an extra hour to avoid DST issues
            time_.hour = 1
        else
            time_.hour = 0
        end
        time_.min = 0
        time_.sec = 0
    else
        time_.hour = time_.hour + 2
        time_.min = 0
        time_.sec = 0
    end
    local newValue = time(time_)
    assert(newValue > prevValue)
    return newValue
end

local function GraphFormatX(timestamp, suggestedStep)
    if suggestedStep > SECONDS_PER_DAY * 14 then
        return date("%b '%y", timestamp)
    elseif suggestedStep > SECONDS_PER_DAY * 2 then
        return date("%b %d", timestamp)
    elseif suggestedStep > SECONDS_PER_DAY / 6 then
        return date("%a", timestamp)
    else
        if GetCVar("timeMgrUseMilitaryTime") == "1" then
            return date("%H:%M", timestamp)
        else
            return strtrim(date("%I %p", timestamp), "0")
        end
    end
end

-- The first one stands for everything we have.
local RANGES = {
    { label = L("graph.all") },
    { label = "1Y",          duration = 365 * SECONDS_PER_DAY },
    { label = "6M",          duration = 180 * SECONDS_PER_DAY },
    { label = "3M",          duration = 90 * SECONDS_PER_DAY },
    { label = "1M",          duration = 30 * SECONDS_PER_DAY },
    { label = "1W",          duration = 7 * SECONDS_PER_DAY },
    { label = "1D",          duration = SECONDS_PER_DAY },
}
local selectedRange = RANGES[1]; -- nil after zooming by hand

local BUCKETS = {
    {
        seconds = 60,
        label = "1 Minute Bins",
    },
    {
        seconds = 300,
        label = "5 Minute Bins",
    },
    {
        seconds = 600,
        label = "10 Minute Bins",
    },
    {
        seconds = 1800,
        label = "30 Minute Bins",
    },
    {
        seconds = 3600,
        label = "1 Hour Bins",
    },
    {
        seconds = 6 * 3600,
        label = "6 Hour Bins",
    },
    {
        seconds = 12 * 3600,
        label = "12 Hour Bins",
    },
    {
        seconds = 24 * 3600,
        label = "24 Hour Bins",
    },
    {
        seconds = 7 * 24 * 3600,
        label = "1 Week Bins",
    },
}

local function CreateBuckets(data, start, end_)
    local startIndex = 0;
    local endIndex = 0;
    for i in ipairs(data) do
        local timestamp = Craftwright.Analytics.GetTimeStamp(data[i]);
        if startIndex == 0 and timestamp >= start then
            startIndex = i;
        end
        if timestamp > end_ then
            endIndex = i - 1;
            break;
        end
    end
    if endIndex == 0 and Craftwright.Analytics.GetTimeStamp(data[#data]) <= end_ then
        endIndex = #data;
    end
    -- The range can also fall between two requests, which leaves the end before the start.
    if startIndex == 0 or endIndex < startIndex then
        return;
    end

    local DESIRED_BUCKETS = 60;
    local duration = end_ - start;
    local desiredBucketSize = duration / DESIRED_BUCKETS;
    local bucketInfo = BUCKETS[#BUCKETS];

    for _, bi in ipairs(BUCKETS) do
        if desiredBucketSize < bi.seconds then
            bucketInfo = bi;
            break;
        end
    end

    local buckets = {}
    for i = startIndex, endIndex, 1 do
        local entry = data[i];
        local timestamp, count
        if type(entry) == "table" then
            count = entry.c or 1;
            timestamp = entry.t;
        else
            count = 1;
            timestamp = entry;
        end

        local bucketIndex = math.floor((timestamp - start) / bucketInfo.seconds);

        local bucket = buckets[bucketIndex];
        if not bucket then
            buckets[bucketIndex] = {
                c = 0,
                cs = 0,
            }
            bucket = buckets[bucketIndex];
        end
        bucket.c = bucket.c + count;
        bucket.cs = bucket.cs + 1;
    end

    local max = 0;
    local bucketArray = {}
    for bucketIndex, count in pairs(buckets) do
        if count.c > max then max = count.c; end
        table.insert(bucketArray, { bucket = bucketIndex, count = count.c, intensity = count.c / count.cs, })
    end

    table.sort(bucketArray, function(a, b) return a.bucket > b.bucket end)

    return bucketArray, bucketInfo, max;
end

local function CreateVerticalLine(length, width)
    local line = AcquireTexture(canvas);
    line:SetColorTexture(1, 1, 1);
    line:SetSize(width, length);
    return line;
end

local function CreateHorizontalLine(length, width)
    local line = AcquireTexture(canvas);
    line:SetColorTexture(1, 1, 1);
    line:SetSize(length, width);
    return line;
end

local function WhiteToGreenGradient(value, maxValue)
    local cappedValue = math.max(1, math.min(value, maxValue));

    local factor = (cappedValue - 1) / (maxValue - 1)

    -- Calculate the RGB components
    local red = 1 - factor  -- Decrease red from 1 to 0
    local green = 1         -- Green is always fully on
    local blue = 1 - factor -- Decrease blue from 1 to 0

    return red, green, blue
end

local function AcquireVerticalText()
    -- If we just return a rotated text, its horizontal position depends on the
    -- length of the text. Anchoring it to a small texture lets us move the
    -- texture around and the text stays centered right on it.
    local position = AcquireTexture(canvas);
    position:SetSize(10, 10);
    position:SetVertexColor(1, 1, 1, 0)

    local text = AcquireText(canvas);
    text:SetPoint("CENTER", position, "CENTER")
    text:SetRotation(math.rad(90))
    return text, position
end

local function UpdateCursorLabelText(label, timestamp)
    label:SetText(date("%I:%M %p %b %d, %Y", timestamp))
end

local function DrawPlot(data, start, end_)
    local buckets, bucketInfo, max = CreateBuckets(data, start, end_);
    if not buckets then
        local text = AcquireText(canvas);
        text:SetText(L("graph.empty"));
        text:SetVertexColor(0.6, 0.6, 0.6, 1);
        text:SetPoint("CENTER", canvas, "BOTTOMLEFT", X_LABELS_W + WIDTH / 2, Y_LABELS_H + HEIGHT / 2);
        return;
    end

    local duration = end_ - start;

    local yIntervals = math.min(5, max);
    local yInterval = math.ceil(max / yIntervals);
    max = yInterval * yIntervals;
    do -- Setup the Y axis tick marks and labels
        for i = 0, yIntervals, 1 do
            local xLine = CreateHorizontalLine(WIDTH + 3, 1)
            local ratio = i / yIntervals;
            xLine:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", X_LABELS_W - 3, Y_LABELS_H + ratio * HEIGHT)
            xLine:SetVertexColor(1, 1, 1, 0.2)

            local text = AcquireText(canvas);
            local value = i * yInterval;
            text:SetText(value);
            text:SetPoint("RIGHT", canvas, "BOTTOMLEFT", X_LABELS_W - 5, Y_LABELS_H + ratio * HEIGHT)
        end
        local yAxisLabel, yAxisLabelPosition = AcquireVerticalText();
        yAxisLabel:SetText(L("Request Count"));
        yAxisLabelPosition:SetPoint("CENTER", canvas, "BOTTOMLEFT", 14, Y_LABELS_H + HEIGHT / 2)
    end

    do
        local xSuggestedStep  = Scale(PLOT_MIN_X_LINE_SPACING, 0, WIDTH, 0, end_ - start);
        local prevXAxisOffset = nil;
        local xAxisValue      = GraphXStepFunc(start, xSuggestedStep);
        while xAxisValue <= end_ do
            local xAxisOffset = Scale(xAxisValue, start, end_, 0, WIDTH)
            if not prevXAxisOffset or (xAxisOffset - prevXAxisOffset) > PLOT_MIN_X_LINE_SPACING then
                local yLine = CreateVerticalLine(HEIGHT + 3, 1)
                yLine:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", X_LABELS_W + xAxisOffset, Y_LABELS_H - 3)
                yLine:SetVertexColor(1, 1, 1, 0.2)

                local text = AcquireText(canvas);
                text:SetText(GraphFormatX(Scale(xAxisOffset, 0, WIDTH, start, end_), xSuggestedStep));
                text:SetPoint("TOP", canvas, "BOTTOMLEFT", X_LABELS_W + xAxisOffset, Y_LABELS_H - 5)

                prevXAxisOffset = xAxisOffset
            end
            xAxisValue = GraphXStepFunc(xAxisValue, xSuggestedStep)
        end

        local xAxisLabel = AcquireText(canvas);
        xAxisLabel:SetText(L(bucketInfo.label));
        xAxisLabel:SetPoint("BOTTOM", canvas, "BOTTOMLEFT", X_LABELS_W + WIDTH / 2, 2)
    end

    do
        local nBuckets = duration / bucketInfo.seconds;
        for _, entry in ipairs(buckets) do
            local texture = AcquireTexture(canvas);
            texture:SetAtlas("CircleMaskScalable");

            local y = Scale(entry.count, 0, max, 0, HEIGHT);
            local x = Scale(entry.bucket, 0, nBuckets, 0, WIDTH);
            texture:SetPoint("CENTER", canvas, "BOTTOMLEFT", X_LABELS_W + x, Y_LABELS_H + y);
            texture:SetSize(10, 10)
            local r, g, b = WhiteToGreenGradient(entry.intensity, 3);
            texture:SetVertexColor(r, g, b, 1)
        end
    end
end

local curStart = nil;
local curEnd = nil;
local function SavePriorZoom()
    table.insert(priorZoom, {
        start = curStart,
        end_ = curEnd,
        range = selectedRange,
    });
end

local function UpdateRangeButtons()
    for _, button in ipairs(panel.ranges) do
        button.Selected:SetShown(button.range == selectedRange);
    end
end

local function PlotDataRange(start, end_)
    ReleaseTextures(canvas);
    ReleaseTexts(canvas);
    UpdateRangeButtons();

    local xAxis = CreateHorizontalLine(WIDTH, 1)
    xAxis:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", X_LABELS_W, Y_LABELS_H)

    local yAxis = CreateVerticalLine(HEIGHT, 1)
    yAxis:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", X_LABELS_W, Y_LABELS_H)

    if end_ - start < 60 then
        start = start - 30;
        end_ = end_ + 30;
    end
    curStart = start;
    curEnd = end_;

    DrawPlot(shown.times, start, end_);

    do
        local cursorLine = CreateVerticalLine(HEIGHT + 3, 1)
        cursorLine:SetVertexColor(0.678, 0.847, 0.902, 1)
        cursorLine:Hide();
        canvas.cursorLine = cursorLine;

        local selectedArea = CreateVerticalLine(HEIGHT + 3, 1)
        selectedArea:SetVertexColor(0.678, 0.847, 0.902, 0.1)
        selectedArea:SetBlendMode("BLEND");
        selectedArea:Hide();
        canvas.selectedArea = selectedArea;
    end

    UpdateCursorLabelText(panel.CursorLabel, end_);
end

-- Start and end of a range. 'All' goes from the first to the last request.
local function GetRange(range)
    if range.duration then
        local now = time();
        return now - range.duration, now;
    end
    local times = shown.times;
    return Craftwright.Analytics.GetTimeStamp(times[1]), Craftwright.Analytics.GetTimeStamp(times[#times]);
end

-- Draws the selected range, or what was zoomed to by hand.
local function Redraw()
    if selectedRange then
        PlotDataRange(GetRange(selectedRange));
    else
        PlotDataRange(curStart, curEnd);
    end
end

local function SelectRange(range)
    if selectedRange ~= range then
        SavePriorZoom();
    end
    selectedRange = range;
    Redraw();
end

local xDragStart = nil;
local MIN_DRAG = 5; -- A shorter drag is a click, not a zoom.

-- Returns nil while the frame has no place on the screen.
local function GetPosition(frame)
    local mouseX, mouseY = GetCursorPosition();
    local scale = frame:GetEffectiveScale();
    local frameLeft = frame:GetLeft();
    local frameBottom = frame:GetBottom();
    if not frameLeft or not frameBottom then return nil; end

    local localX = (mouseX / scale) - frameLeft;
    local localY = (mouseY / scale) - frameBottom;

    return math.min(math.max(localX, PLOT_MIN_X), PLOT_MAX_X), math.min(math.max(localY, 0), CANVAS_H);
end

local function CalculateXDate(xPos)
    local x = xPos - X_LABELS_W;
    local ratio = x / WIDTH;
    return ratio * (curEnd - curStart) + curStart;
end

local function OnPlotMouseDown(self, button)
    if button ~= "LeftButton" then return; end
    xDragStart = GetPosition(self);
end

local function OnPlotMouseUp(self, button)
    if button == "RightButton" then
        local entry = table.remove(priorZoom);
        if entry then
            selectedRange, curStart, curEnd = entry.range, entry.start, entry.end_;
            Redraw();
        end
        return;
    end

    if xDragStart ~= nil then
        local x = GetPosition(self);
        local dragStart = xDragStart;
        xDragStart = nil;
        self.selectedArea:Hide();
        if not x or math.abs(x - dragStart) < MIN_DRAG then return; end

        SavePriorZoom();
        selectedRange = nil;
        PlotDataRange(CalculateXDate(math.min(x, dragStart)), CalculateXDate(math.max(x, dragStart)));
    end
end

local function OnMouseMove(self)
    local x, y = GetPosition(self);
    if not x then return; end

    if y > PLOT_MIN_Y and y < PLOT_MAX_Y then
        self.cursorLine:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", x, PLOT_MIN_Y - 3);
        self.cursorLine:Show();
        UpdateCursorLabelText(panel.CursorLabel, CalculateXDate(x));

        if xDragStart ~= nil and x ~= xDragStart then
            local lhs = math.min(x, xDragStart);
            local rhs = math.max(x, xDragStart);
            self.selectedArea:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", lhs, PLOT_MIN_Y - 3);
            self.selectedArea:SetWidth(rhs - lhs);
            self.selectedArea:Show();
        end
    else
        self.selectedArea:Hide();
        self.cursorLine:Hide();
        UpdateCursorLabelText(panel.CursorLabel, curEnd);
    end
end

local function StopMouse(self)
    self:SetScript("OnUpdate", nil);
    self.selectedArea:Hide();
    self.cursorLine:Hide();
    UpdateCursorLabelText(panel.CursorLabel, curEnd);
end

-------------------------------------------------------------------------------
-- The panel
-------------------------------------------------------------------------------

local function UpdateNumbers()
    local times = shown.times;
    local last = Craftwright.Analytics.GetTimeStamp(times[#times]);
    local values = {
        shown.totalSeen,
        shown.totalSeenFiltered,
        string.format("%.2f", shown.averagePerDay),
        shown.peakPerHour,
        date("%d %b, %H:%M", last),
    };
    for i, row in ipairs(panel.numbers) do
        row.Value:SetText(values[i]);
    end
end

local function CreatePanel()
    local browse = CraftwrightCraftingOrderPage.BrowseFrame;
    -- As a child of the list, it hides along with it when you open another tab.
    panel = CreateFrame("Frame", nil, browse.AnalyticsTable, "CraftwrightRequestGraphTemplate");
    panel:SetPoint("TOPRIGHT", browse.CraftersPage, "TOPRIGHT");
    panel:SetPoint("BOTTOMRIGHT", browse.CraftersPage, "BOTTOMRIGHT");
    panel:SetWidth(CraftwrightTableConstants.GraphWidth - 6); -- The gap beside the lists
    panel.CloseButton:SetScript("OnClick", RequestGraph.Close);
    panel.Hint:SetText(L("graph.hint"));

    canvas = panel.Canvas;
    canvas:SetSize(CANVAS_W, CANVAS_H);
    canvas:SetScript("OnMouseDown", OnPlotMouseDown);
    canvas:SetScript("OnMouseUp", OnPlotMouseUp);
    canvas:SetScript("OnEnter", function(self)
        self:SetScript("OnUpdate", OnMouseMove);
    end)
    canvas:SetScript("OnLeave", StopMouse);
    canvas:SetScript("OnHide", function(self)
        xDragStart = nil;
        StopMouse(self);
    end)

    panel.ranges = {};
    for i, range in ipairs(RANGES) do
        local button = CreateFrame("Button", nil, panel, "CraftwrightRequestGraphRangeTemplate");
        button:SetPoint("TOPLEFT", 14 + (i - 1) * 53, -36);
        button:SetText(range.label);
        button.range = range;
        button:SetScript("OnClick", function()
            SelectRange(range);
        end)
        panel.ranges[i] = button;
    end

    panel.numbers = {};
    for i, key in ipairs({ "requests", "repeats", "average", "peak", "last" }) do
        local row = CreateFrame("Frame", nil, panel, "CraftwrightRequestGraphNumberTemplate");
        local y = -10 - (i - 1) * 26;
        row:SetPoint("TOPLEFT", panel.Separator, "BOTTOMLEFT", 6, y);
        row:SetPoint("TOPRIGHT", panel.Separator, "BOTTOMRIGHT", -6, y);
        row.Name:SetText(L("graph." .. key));
        panel.numbers[i] = row;
    end
    panel.numbers[2].Dot:Show(); -- The color of the dots with repeat requests

    Craftwright.Events:Emit("SKIN_FRAME", "RequestGraph", panel);
end

function RequestGraph:IsShownFor(itemID)
    return shown ~= nil and shown.itemID == itemID;
end

-- Opens the graph, moves it to another item, or closes it if it already shows this one.
function RequestGraph:Toggle(info)
    if #info.times == 0 then return; end
    if self:IsShownFor(info.itemID) then
        self.Close();
        return;
    end

    if not panel then
        CreatePanel();
    end
    shown = info; -- The range or zoom stays, so that you can compare items
    xDragStart = nil;

    local item = Item:CreateFromItemID(info.itemID); -- Loaded, or it would not be in the list
    panel.Title:SetText(item:GetItemQualityColor().color:WrapTextInColorCode(info.name));
    UpdateNumbers();
    Redraw();
    panel:Show();
    CraftwrightCraftingOrderPage:SetGraphShown(true);
end

function RequestGraph.Close()
    if not shown then return; end
    shown = nil;
    priorZoom = {};
    selectedRange = selectedRange or RANGES[1]; -- A zoom by hand ends here, a range stays
    panel:Hide();
    CraftwrightCraftingOrderPage:SetGraphShown(false);
end

-- The list was counted again, because of a new request or because data was cleared.
function RequestGraph:Update(items)
    if not shown then return; end
    local seen = Craftwright.DB.analytics.seen_items;
    if not (seen and seen[shown.itemID]) then
        self.Close();
        return;
    end
    for _, info in ipairs(items) do
        if info.itemID == shown.itemID then
            shown = info;
            UpdateNumbers();
            Redraw();
            return;
        end
    end
end
