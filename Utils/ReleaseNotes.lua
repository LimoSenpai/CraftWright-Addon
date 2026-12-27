-- The release notes: the change you picked on top, and a short list of all changes below
-- it. Nothing scrolls, so keep the titles to a few words.
local Craftwright = select(2, ...)

local function L(id)
    return Craftwright.LOCAL:GetText(id);
end

Craftwright.CONST.CURRENT_VERSION = 'v1.1.0';

-- Linked accounts only talk to each other if this is the same on both. Raise it when the
-- messages between them change, not with every release.
Craftwright.CONST.COMM_VERSION = 'v0.2.0';

local function CompareVersions(version1, version2)
    local function extractVersion(version)
        local numbers = {}
        for num in version:gmatch("%d+") do
            table.insert(numbers, tonumber(num))
        end
        return numbers
    end

    local v1 = extractVersion(version1);
    local v2 = extractVersion(version2);
    for i = 1, 3 do
        local n1, n2 = v1[i] or 0, v2[i] or 0;
        if n1 < n2 then return -1 end
        if n1 > n2 then return 1 end
    end
    return 0
end

-------------------------------------------------------------------------------
-- The notes
--   The newest version first. In each, put what matters most at the top: that is
--   what people see when the window opens.
--   group: 'craftscan', 'new', 'improved', 'fixed' or 'more'
--   id:    'news.<id>' is the title and 'news.<id>.text' the details, in Locales
--   icon:  a game icon, or a file in Media. Without one it gets that of its group.
-------------------------------------------------------------------------------

local MEDIA = 'Interface\\AddOns\\Craftwright\\Media\\';
local ICONS = 'Interface\\Icons\\';

local RELEASES = {
    {
        version = 'v1.1.0',
        { group = 'new', id = 'concentration', icon = ICONS .. 'Trade_Engineering' },
        { group = 'new', id = 'worth_learning', icon = ICONS .. 'INV_Scroll_03' },
        { group = 'new', id = 'multi_item', icon = ICONS .. 'INV_Letter_15' },
        { group = 'new', id = 'patron_updated', icon = ICONS .. 'INV_Misc_Note_01' },
        { group = 'fixed', id = 'button_orders' },
        { group = 'fixed', id = 'concentration_window' },
        { group = 'more', id = 'chat_functions' },
        { group = 'more', id = 'red_anvil', icon = MEDIA .. 'minimap.tga' },
    },
    {
        version = 'v1.0.0',
        { group = 'craftscan', id = 'cs_import', icon = ICONS .. 'INV_Misc_GroupNeedMore' },
        { group = 'craftscan', id = 'cs_new' },
        { group = 'craftscan', id = 'cs_changed', icon = ICONS .. 'INV_Misc_Gear_01' },
        { group = 'new', id = 'recipe_popup', icon = ICONS .. 'INV_Scroll_03' },
        { group = 'new', id = 'auto_tips', icon = ICONS .. 'INV_Misc_Coin_01' },
        { group = 'new', id = 'sound_all', icon = ICONS .. 'INV_Misc_Bell_01' },
        { group = 'improved', id = 'customers_stay' },
        { group = 'fixed', id = 'default_sound' },
        { group = 'fixed', id = 'search_words' },
    },
    {
        version = 'v0.5.0',
        { group = 'new', id = 'crafters', icon = ICONS .. 'INV_Misc_GroupNeedMore' },
        { group = 'new', id = 'graph', icon = ICONS .. 'INV_Misc_Spyglass_03' },
        { group = 'improved', id = 'full_width' },
        { group = 'improved', id = 'headers' },
        { group = 'fixed', id = 'graph_zoom' },
        { group = 'fixed', id = 'statistics_menu' },
        { group = 'more', id = 'addon_list', icon = 'Interface\\AddOns\\Craftwright\\icon.tga' },
    },
    {
        version = 'v0.4.0',
        { group = 'new', id = 'options', icon = ICONS .. 'INV_Misc_Gear_01' },
    },
    {
        version = 'v0.3.1',
        { group = 'new',      id = 'login_reminder', icon = ICONS .. 'INV_Misc_Note_01' },
        { group = 'new',      id = 'clicks',         icon = ICONS .. 'INV_Misc_Gear_01' },
        { group = 'new',      id = 'tip_text',       icon = ICONS .. 'INV_Misc_Coin_01' },
        { group = 'improved', id = 'look_plain' },
        { group = 'fixed',    id = 'all_items' },
    },
    {
        version = 'v0.3.0',
        { group = 'new',      id = 'patron',      icon = ICONS .. 'INV_Misc_Note_01' },
        { group = 'new',      id = 'patron_open', icon = ICONS .. 'INV_Scroll_03' },
        { group = 'new',      id = 'button_show', icon = ICONS .. 'INV_Misc_Spyglass_03' },
        { group = 'new',      id = 'minimap',     icon = MEDIA .. 'minimap.tga' },
        { group = 'improved', id = 'button_size' },
        { group = 'improved', id = 'attach' },
        { group = 'more',     id = 'game_12_1_7' },
    },
    {
        version = 'v0.2.0',
        { group = 'new',  id = 'orders',      icon = ICONS .. 'INV_Letter_15' },
        { group = 'new',  id = 'config',      icon = ICONS .. 'INV_Misc_Gear_01' },
        { group = 'new',  id = 'spark',       icon = MEDIA .. 'spark.png', purple = true },
        { group = 'new',  id = 'history',     icon = ICONS .. 'INV_Misc_Coin_01' },
        { group = 'new',  id = 'professions', icon = ICONS .. 'Trade_Engineering' },
        { group = 'new',  id = 'analytics',   icon = ICONS .. 'INV_Misc_Spyglass_03' },
        { group = 'new',  id = 'accounts',    icon = ICONS .. 'INV_Misc_GroupNeedMore' },
        { group = 'more', id = 'learned',     icon = ICONS .. 'INV_Scroll_03' },
        { group = 'more', id = 'look' },
        { group = 'more', id = 'credits',     icon = ICONS .. 'INV_Misc_Note_01' },
    },
};
Craftwright.CONST.RELEASES = RELEASES;

local GROUPS = { 'craftscan', 'new', 'improved', 'fixed', 'more' };
local GROUP_ICONS = {
    craftscan = ICONS .. 'INV_Letter_15',
    new = ICONS .. 'INV_Letter_15',
    improved = ICONS .. 'INV_Misc_Gear_01',
    fixed = ICONS .. 'INV_Misc_Wrench_01',
    more = ICONS .. 'INV_Misc_Wrench_01',
};

-------------------------------------------------------------------------------
-- The window
-------------------------------------------------------------------------------

local MARGIN = 16;
local STAGE_TOP = 38;
local TEXT_TOP = 40; -- Of the details, inside the stage
local MIN_TEXT = 56; -- Leaves room for the icon
local HEADER_HEIGHT, ROW_HEIGHT, GROUP_GAP = 18, 20, 12;
local FOOTER_HEIGHT = 34;

local window = nil;

Craftwright_ReleaseNotesMixin = {}

function Craftwright_ReleaseNotesMixin:OnLoad()
    self.headers = {};
    self.rows = {};
    self.Stage.Back:SetText("<");
    self.Stage.Next:SetText(">");
    self.Stage.Back:SetScript("OnClick", function() self:Select(self.selected - 1); end);
    self.Stage.Next:SetScript("OnClick", function() self:Select(self.selected + 1); end);
    self.Older:SetText(L("Older version"));
    self.Older:SetScript("OnClick", function() self:ShowRelease(self.release + 1); end);
    self.Newer:SetText(L("Newer version"));
    self.Newer:SetScript("OnClick", function() self:ShowRelease(self.release - 1); end);
end

function Craftwright_ReleaseNotesMixin:OnHide()
    Craftwright.DB.settings.last_loaded_version = Craftwright.CONST.CURRENT_VERSION;
end

-- A tinted box with a line at its left, behind the group that is new. Its textures are on a
-- frame of their own, since EllesmereUI clears the art of a window it has painted.
function Craftwright_ReleaseNotesMixin:GetNewBox()
    if not self.NewBox then
        local box = CreateFrame("Frame", nil, self);
        box:SetFrameLevel(self:GetFrameLevel()); -- Below the rows
        box.Fill = box:CreateTexture(nil, "BACKGROUND");
        box.Fill:SetAllPoints();
        box.Fill:SetColorTexture(1, 0.82, 0, 0.08);
        box.Line = box:CreateTexture(nil, "BORDER");
        box.Line:SetPoint("TOPLEFT");
        box.Line:SetPoint("BOTTOMLEFT");
        box.Line:SetWidth(2);
        box.Line:SetColorTexture(1, 0.82, 0, 1);
        self.NewBox = box;
    end
    return self.NewBox;
end

function Craftwright_ReleaseNotesMixin:GetHeader(index)
    if not self.headers[index] then
        self.headers[index] = self:CreateFontString(nil, "ARTWORK", "GameFontNormal");
    end
    return self.headers[index];
end

function Craftwright_ReleaseNotesMixin:GetRow(index)
    if not self.rows[index] then
        local row = CreateFrame("Button", nil, self, "Craftwright_ReleaseNotesRowTemplate");
        row:SetScript("OnClick", function() self:Select(index); end);
        self.rows[index] = row;
    end
    return self.rows[index];
end

function Craftwright_ReleaseNotesMixin:Select(index)
    -- Goes around, so 'Next' always does something.
    local count = #self.entries;
    index = (index - 1) % count + 1;
    self.selected = index;

    local entry = self.entries[index];
    local stage = self.Stage;
    local color = entry.purple and Craftwright.CONST.SPARK_COLOR or HIGHLIGHT_FONT_COLOR;
    stage.Icon:SetTexture(entry.icon or GROUP_ICONS[entry.group]);
    stage.Icon:SetVertexColor(color:GetRGB());
    stage.Title:SetText(L('news.' .. entry.id));
    stage.Text:SetText(L('news.' .. entry.id .. '.text'));
    stage.Position:SetText(string.format("%d / %d", index, count));

    for i = 1, count do
        self.rows[i].Selected:SetShown(i == index);
    end
end

function Craftwright_ReleaseNotesMixin:ShowRelease(index)
    local release = RELEASES[index];
    self.release = index;
    self:SetTitle(string.format(L('news.title'), release.version:sub(2)));
    self.Older:SetShown(RELEASES[index + 1] ~= nil);
    self.Newer:SetShown(RELEASES[index - 1] ~= nil);

    -- Sorted by group, so 'Next' follows the list from top to bottom.
    self.entries = {};
    local groups = {};
    for _, group in ipairs(GROUPS) do
        local first = #self.entries + 1;
        for _, entry in ipairs(release) do
            if entry.group == group then
                table.insert(self.entries, entry);
            end
        end
        if #self.entries >= first then
            table.insert(groups, { name = group, first = first, last = #self.entries });
        end
    end

    -- The stage fits the longest text, so nothing moves when you pick another one.
    local textHeight = MIN_TEXT;
    for _, entry in ipairs(self.entries) do
        self.Stage.Text:SetText(L('news.' .. entry.id .. '.text'));
        textHeight = math.max(textHeight, self.Stage.Text:GetStringHeight());
    end
    self.Stage:SetHeight(TEXT_TOP + textHeight + 12);

    -- Two columns. Each group goes where there is more room.
    local top = STAGE_TOP + self.Stage:GetHeight() + 14;
    local width = (self:GetWidth() - 3 * MARGIN) / 2;
    local heights = { 0, 0 };
    local newBox = self:GetNewBox();
    newBox:Hide();
    for i, group in ipairs(groups) do
        local column = heights[1] <= heights[2] and 1 or 2;
        local x = MARGIN + (column - 1) * (width + MARGIN);
        local y = heights[column];

        local header = self:GetHeader(i);
        header:SetPoint("TOPLEFT", x + 8, -(top + y));
        header:SetText(L('news.' .. group.name));
        header:Show();
        if group.name == 'new' then
            newBox:ClearAllPoints();
            newBox:SetPoint("TOPLEFT", x, -(top + y - 6));
            newBox:SetSize(width, HEADER_HEIGHT + (group.last - group.first + 1) * ROW_HEIGHT + 10);
            newBox:Show();
        end
        y = y + HEADER_HEIGHT;

        for index = group.first, group.last do
            local row = self:GetRow(index);
            row:SetPoint("TOPLEFT", x, -(top + y));
            row:SetSize(width, ROW_HEIGHT);
            row.Label:SetText(L('news.' .. self.entries[index].id));
            row:Show();
            y = y + ROW_HEIGHT;
        end
        heights[column] = y + GROUP_GAP;
    end
    for i = #groups + 1, #self.headers do
        self.headers[i]:Hide();
    end
    for i = #self.entries + 1, #self.rows do
        self.rows[i]:Hide();
    end

    local footer = #RELEASES > 1 and FOOTER_HEIGHT or 6;
    self:SetHeight(top + math.max(heights[1], heights[2]) + footer);
    self:Select(1);
    Craftwright.Events:Emit("SKIN_FRAME", "ReleaseNotes", self);
end

-- Without a version, it opens the newest one.
local function ShowReleaseNotes(version)
    if not window then
        window = CreateFrame("Frame", "Craftwright_ReleaseNotes", UIParent, "Craftwright_ReleaseNotesTemplate");
        Craftwright.Frames.makeMovable(window);
        table.insert(UISpecialFrames, "Craftwright_ReleaseNotes"); -- Make 'esc' close the window
    end
    local index = 1;
    for i, release in ipairs(RELEASES) do
        if release.version == version then
            index = i;
        end
    end
    window:ShowRelease(index);
    window:Show();
    window:Raise();
end

-- CraftWright compared to CraftScan, for people who come from there.
function Craftwright.ShowCraftScanNotes()
    ShowReleaseNotes('v1.0.0');
end

function Craftwright.NotifyRecentChanges()
    local lastLoadedVersion = Craftwright.Utils.GetSetting('last_loaded_version');
    if type(lastLoadedVersion) ~= 'string' then
        -- Nothing is news to someone who is new. They get the first steps instead.
        Craftwright.ToggleGettingStarted();
    elseif CompareVersions(RELEASES[1].version, lastLoadedVersion) > 0 then
        ShowReleaseNotes();
    end
end

Craftwright_ReleaseNotesButtonMixin = {};

function Craftwright_ReleaseNotesButtonMixin:OnLoad()
    self:SetText(L("Release Notes"))
    self:FitToText();
end

function Craftwright_ReleaseNotesButtonMixin:OnClick()
    if window and window:IsShown() then
        window:Hide();
    else
        ShowReleaseNotes();
    end
end
