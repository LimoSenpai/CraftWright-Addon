-- A small window that explains the first steps. It opens by itself the first time someone
-- uses Craftwright, and with the button on the Chat Orders page after that.
local Craftwright = select(2, ...)

local function L(id)
    return Craftwright.LOCAL:GetText(id);
end

local MARGIN = 20;
local STEPS = { 'start.step1', 'start.step2', 'start.step3' };

local window = nil;

local function CreateWindow()
    local frame = CreateFrame("Frame", "Craftwright_GettingStarted", UIParent, "Craftwright_GettingStartedTemplate");
    local height = 42;

    local function Place(text, x, gap)
        text:SetPoint("TOPLEFT", x, -height);
        text:SetWidth(frame:GetWidth() - x - MARGIN);
        height = height + text:GetStringHeight() + gap;
    end

    frame.Intro:SetText(L('start.intro'));
    Place(frame.Intro, MARGIN, 18);

    frame.numbers = {};
    for i, step in ipairs(STEPS) do
        local number = frame:CreateFontString(nil, "ARTWORK", "Number14FontWhite");
        number:SetPoint("TOPLEFT", MARGIN, -height);
        number:SetText(i);
        number:SetTextColor(NORMAL_FONT_COLOR:GetRGB());
        table.insert(frame.numbers, number);

        local text = frame:CreateFontString(nil, "ARTWORK", "Number14FontWhite");
        text:SetJustifyH("LEFT");
        text:SetText(L(step));
        Place(text, MARGIN + 24, 12);
    end

    height = height + 6;
    frame.Commands:SetText(L('start.commands'));
    Place(frame.Commands, MARGIN, 14);

    frame.CraftScanButton:SetText(L('start.craftscan'));
    frame.CraftScanButton:FitToText();
    frame.CraftScanButton:SetScript("OnClick", Craftwright.ShowCraftScanNotes);
    frame.CraftScanButton:SetPoint("TOPLEFT", MARGIN, -height);
    height = height + frame.CraftScanButton:GetHeight() + MARGIN;

    frame:SetHeight(height);
    frame:SetTitle(L("Getting Started"));
    Craftwright.Frames.makeMovable(frame);
    table.insert(UISpecialFrames, "Craftwright_GettingStarted"); -- Make 'esc' close the window
    Craftwright.Events:Emit("SKIN_FRAME", "GettingStarted", frame);
    return frame;
end

function Craftwright.ToggleGettingStarted()
    if not window then
        window = CreateWindow(); -- Shown right away
    else
        window:SetShown(not window:IsShown());
    end
end

Craftwright_GettingStartedMixin = {};

function Craftwright_GettingStartedMixin:OnHide()
    -- New players have read this instead of the release notes.
    local settings = Craftwright.DB.settings;
    if type(settings.last_loaded_version) ~= 'string' then
        settings.last_loaded_version = Craftwright.CONST.CURRENT_VERSION;
    end
end

Craftwright_GettingStartedButtonMixin = {};

function Craftwright_GettingStartedButtonMixin:OnLoad()
    self:SetText(L("Getting Started"));
    self:FitToText();
end

function Craftwright_GettingStartedButtonMixin:OnClick()
    Craftwright.ToggleGettingStarted();
end
